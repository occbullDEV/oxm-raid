-- Game facts for oxm.gg: item tooltips, where items come from, vendors, quests,
-- recipes and creatures. This file is the store. Collect.lua watches windows the
-- player opens, Items.lua reads tooltips while the player is idle. Nothing is
-- sent from here: the OXM Sync app reads the saved file.
local _,D=...
local limits={i=2000,s=2000,m=1500,q=1000,r=1000,n=1500,u=1000}
-- What a saved line costs besides its text: quotes, comma, line break.
local lineCost=6
local byteLimit,rowLimit=1572864,16384
local contextLimit=16

-- Every game function is looked up once. What a client lacks stays nil, and
-- the collector that needs it stays off.
local issecretvalue,issecrettable=issecretvalue,issecrettable
local GetServerTime,GetBuildInfo,GetLocale=GetServerTime,GetBuildInfo,GetLocale
local UnitClass,UnitLevel,UnitName=UnitClass,UnitLevel,UnitName
local InCombatLockdown=InCombatLockdown
local After=C_Timer and C_Timer.After
local type,pcall,select,tostring,tonumber,floor=type,pcall,select,tostring,tonumber,math.floor

-- WoW Forever can hand out values an addon may hold but not compare, join or
-- use as a key. Ask first, before anything else touches the value.
local function secret(v)
    return issecretvalue and issecretvalue(v) or type(v)=="table" and issecrettable and issecrettable(v) or false
end
local function plain(v)
    if secret(v) then return nil end
    return v
end
D.secret,D.plain=secret,plain
local function cleaned(ok,...)
    if not ok then return end
    local n=select("#",...)
    if n<2 then return plain((...)) end
    local t={...}
    for i=1,n do t[i]=plain(t[i]) end
    return unpack(t,1,n)
end
-- Call a game function. Hidden values and errors come back as nil.
local function read(fn,...)
    if not fn then return end
    return cleaned(pcall(fn,...))
end
D.read=read
local function text(v)
    v=plain(v)
    return type(v)=="string" and v~="" and v or nil
end
local function num(v)
    v=plain(v)
    return type(v)=="number" and v==v and v>-1e15 and v<1e15 and v or nil
end
local function whole(v,max)
    v=num(v)
    return v and v>=0 and v<=(max or 2147483647) and v%1==0 and v or nil
end
D.text,D.num,D.whole=text,num,whole

-- Creature-0-server-instance-zone-id-spawn. Players and pets never match.
function D.source(guid)
    guid=text(guid)
    if not guid or #guid>120 then return end
    if guid:find("^Item%-") then return "item",nil end
    local kind,id=guid:match("^(%a+)%-%w+%-%w+%-%w+%-%w+%-(%d+)%-%x+$")
    id=whole(tonumber(id))
    if not id or id<1 then return end
    if kind=="Creature" or kind=="Vehicle" then return "npc",id end
    if kind=="GameObject" then return "object",id end
end
function D.item(link)
    link=text(link)
    local id=link and whole(tonumber(link:match("item:(%d+)")))
    return id and id>0 and id or nil
end
-- Creatures and quests can carry the name of the player who sees them.
function D.impersonal(v)
    v=text(v)
    if not v then return end
    local me=text((read(UnitName,"player")))
    if not me or v:lower():find(me:lower(),1,true) then return end
    return v
end

local escapes={["%"]="%25",["\t"]="%09",["\n"]="%0A",["\r"]="%0D",["\31"]="%1F"}
local function escape(v)
    if type(v)=="number" then return v%1==0 and ("%.0f"):format(v) or ("%.14g"):format(v) end
    return (tostring(v):gsub("[%%\t\n\r\31]",escapes))
end
D.escape=escape

local save,bytes,full,context,build
local function now() return whole(read(GetServerTime),1e11) or 0 end
D.now=now
function D.day() return floor(now()/86400) end

local function newId()
    local chars,id="abcdefghijklmnopqrstuvwxyz0123456789",{}
    local salt=floor(((num(read(debugprofilestop)) or 0)*1000)%36)
    for i=1,12 do
        local n=(math.random(0,35)+salt)%36+1
        id[i]=chars:sub(n,n)
    end
    return table.concat(id)
end

-- Level and class change what some tooltips say, so they belong to a record.
local function currentContext()
    if context then return context end
    local version,number,_,interface=read(GetBuildInfo)
    version,number,interface=text(version),text(number),whole(interface)
    local locale=text(read(GetLocale))
    local _,_,class=read(UnitClass,"player")
    class=whole(class)
    local level=whole(read(UnitLevel,"player"))
    if not version or not number or not interface or not locale or not class or not level or level<1 then return end
    local key=table.concat({escape(version.."."..number),interface,escape(locale),class,level},"\t")
    for i,c in ipairs(save.c) do if c==key then context=i return i end end
    save.c[#save.c+1]=key
    bytes=bytes+#key+lineCost
    context=#save.c
    return context
end

-- One fact as one string. False: nothing was stored.
function D.add(kind,...)
    if not save or not save.opt.collect then return false end
    local at,ctx=now(),currentContext()
    if at==0 or not ctx then return false end
    local row={save.seq+1,ctx,at}
    for i=1,select("#",...) do
        local v=select(i,...)
        row[i+3]=v==nil and "" or escape(v)
    end
    row=table.concat(row,"\t")
    if #row>rowLimit then return false end
    if bytes+#row+lineCost>byteLimit then full=true return false end
    save.seq=save.seq+1
    local list=save[kind]
    list[#list+1]=row
    bytes=bytes+#row+lineCost
    while #list>limits[kind] do bytes=bytes-#table.remove(list,1)-lineCost end
    return true
end
function D.full() return full end

-- A damaged file loses the damaged lines, never causes an error.
local function rows(old,limit,contexts,acked)
    local kept={}
    if type(old)~="table" then return kept,0 end
    local highest,first=0,1
    for i=1,#old do
        local row=old[i]
        if type(row)=="string" and #row<=rowLimit then
            local seq,ctx,rest=row:match("^(%d+)\t(%d+)\t%d+\t()")
            seq,ctx=whole(tonumber(seq),1e15),tonumber(ctx)
            if rest and seq and contexts[ctx] then
                if seq>highest then highest=seq end
                if seq>acked then kept[#kept+1]=row end
            end
        end
    end
    if #kept>limit then
        first=#kept-limit+1
        for i=1,limit do kept[i]=kept[i+first-1] end
        for i=#kept,limit+1,-1 do kept[i]=nil end
    end
    return kept,highest
end
-- Forget contexts no record uses, so a character's levels do not pile up.
local function pruneContexts()
    if #save.c<=contextLimit then return end
    local used,list,moved={},{},{}
    for kind in pairs(limits) do
        for _,row in ipairs(save[kind]) do used[tonumber(row:match("^%d+\t(%d+)"))]=true end
    end
    for i,c in ipairs(save.c) do if used[i] then list[#list+1]=c moved[i]=#list end end
    if #list==#save.c then return end
    for kind in pairs(limits) do
        local t=save[kind]
        for i,row in ipairs(t) do
            local seq,ctx,rest=row:match("^(%d+)\t(%d+)(\t.*)$")
            t[i]=seq.."\t"..moved[tonumber(ctx)]..rest
        end
    end
    save.c=list
end

-- Remembered between sessions, so nothing is read twice in one build:
-- i items, u items the server withheld, m vendors, n creatures, q quests, r recipes.
-- Each maps an id to the day it was recorded.
local memory={i={},u={},m={},n={},q={},r={}}
D.seen=memory
local daily={m=true,n=true,u=true}
local function pack(t,today)
    local byDay,list={},{}
    for key,day in pairs(t) do
        if not today or day==today then
            if not byDay[day] then byDay[day]={} end
            byDay[day][#byDay[day]+1]=key
        end
    end
    for day,keys in pairs(byDay) do
        table.sort(keys)
        list[#list+1]=day.."="..table.concat(keys,",")
    end
    return table.concat(list,";")
end
local function unpackSeen(t,s,today)
    if type(s)~="string" then return end
    for day,keys in s:gmatch("(%d+)=([^;]*)") do
        day=tonumber(day)
        if day<=D.day() and (not today or day==today) then
            for key in keys:gmatch("[^,]+") do t[key]=day end
        end
    end
end
D.pending={}
local function remember()
    if not save then return end
    if D.saveQueue then D.saveQueue() end
    local s={b=build,r=D.requests or 0,d=D.day(),q=table.concat(D.pending,",")}
    for name,t in pairs(memory) do s["k"..name]=pack(t,daily[name] and D.day() or nil) end
    save.seen=s
end
local function recall(s)
    for name in pairs(memory) do memory[name]={} end
    D.requests,D.pending=0,{}
    if type(s)~="table" then return end
    if s.d==D.day() then D.requests=whole(s.r) or 0 end
    if s.b~=build then return end
    for name,t in pairs(memory) do unpackSeen(t,s["k"..name],daily[name] and D.day() or nil) end
    if type(s.q)=="string" then
        for entry in s.q:gmatch("[lvq]%d[%d:]*") do D.pending[#D.pending+1]=entry end
    end
end

local function recount()
    bytes=0
    for _,c in ipairs(save.c) do bytes=bytes+#c+lineCost end
    for kind in pairs(limits) do
        for _,row in ipairs(save[kind]) do bytes=bytes+#row+lineCost end
    end
    full=bytes>=byteLimit
end
local function init(acks)
    local old=OXMRaidFacts
    if type(old)~="table" or old.v~=1 then old={} end
    local opt=type(old.opt)=="table" and old.opt or {}
    save={v=1,sid=type(old.sid)=="string" and #old.sid==12 and old.sid:match("^[a-z0-9]+$") or nil,
        seq=whole(old.seq,1e15) or 0,opt={scan=opt.scan~=false,collect=opt.collect~=false},c={}}
    local contexts={}
    if type(old.c)=="table" then
        for i=1,#old.c do
            local c=old.c[i]
            contexts[i]=type(c)=="string" and #c<=200 and c:find("^[^\t]+\t%d+\t%a+\t%d+\t%d+$")~=nil or false
            save.c[i]=contexts[i] and c or ""
        end
    end
    local acked=save.sid and type(acks)=="table" and whole(acks[save.sid],1e15) or 0
    -- A confirmed number this store never reached: the file is an older copy.
    -- Its numbers were used before, so it goes on under a new name.
    if acked>save.seq then acked,save.sid=0,nil end
    save.sid=save.sid or newId()
    for kind,limit in pairs(limits) do
        local kept,highest=rows(old[kind],limit,contexts,acked)
        save[kind]=kept
        if highest>save.seq then save.seq=highest end
    end
    pruneContexts()
    context=nil
    local version,number=read(GetBuildInfo)
    D.build=text(version) and text(number) and version.."."..number or nil
    build=(D.build or "").."/"..(text(read(GetLocale)) or "")
    recall(old.seen)
    recount()
    OXMRaidFacts=save
end

-- Events. A fault here must never cost anyone a window or show an error.
local frame=CreateFrame("Frame")
local handlers,groups={},{collect={},core={}}
local function guard(where,fn,...)
    local ok,a=pcall(fn,...)
    if ok then return a end
    D.fault=(where..": "..tostring(a)):sub(1,200)
end
D.guard=guard
function D.on(group,event,fn)
    if not handlers[event] then handlers[event]={} end
    handlers[event][#handlers[event]+1]={group=group,fn=fn}
    groups[group][event]=true
end
-- Events a client does not know raise an error there and are skipped.
local function listen(group,on)
    for event in pairs(groups[group]) do
        if on then
            if event=="UNIT_SPELLCAST_SUCCEEDED" then pcall(frame.RegisterUnitEvent,frame,event,"player")
            else pcall(frame.RegisterEvent,frame,event) end
        elseif not (group=="collect" and groups.core[event]) then pcall(frame.UnregisterEvent,frame,event) end
    end
end
function D.after(seconds,fn)
    After(seconds,function() guard("timer",fn) end)
end
-- Work through a list in small steps, one per frame. step(i) false = stop.
function D.steps(count,perFrame,step,done)
    local i=0
    local function go()
        for _=1,perFrame do
            i=i+1
            if i>count then done() return end
            if step(i)==false then return end
        end
        D.after(0,go)
    end
    go()
end
-- Only an open loot window may be read during a fight.
function D.quiet() return not full and InCombatLockdown~=nil and plain(InCombatLockdown())==false end

frame:SetScript("OnEvent",function(_,event,...)
    if event=="PLAYER_LOGIN" then
        local list=guard("list",D.readWanted)
        guard("start",init,type(list)=="table" and list.acks or nil)
        if not save or not After then return end
        for _,part in ipairs({"collect","items"}) do if D[part] then guard(part,D[part]) end end
        listen("core",true)
        if save.opt.collect then listen("collect",true) end
        guard("items",D.wake)
        return
    end
    for _,h in ipairs(handlers[event] or {}) do
        if h.group=="core" or save.opt.collect then guard(event,h.fn,...) end
    end
end)
frame:RegisterEvent("PLAYER_LOGIN")
D.on("core","PLAYER_LEVEL_UP",function() D.after(1,function() context=nil end) end)
D.on("core","PLAYER_LOGOUT",remember)

-- For the settings page of the main addon. No other global exists.
OXMRaidData={
    status=function()
        if not save then return {ready=false} end
        local counts,total={},0
        for kind in pairs(limits) do counts[kind]=#save[kind] total=total+#save[kind] end
        local s={ready=true,scan=save.opt.scan,collect=save.opt.collect,records=total,counts=counts,bytes=bytes,
            full=full==true,build=D.build,fault=D.fault}
        if D.scanStatus then D.scanStatus(s) end
        return s
    end,
    setScan=function(on)
        if not save then return false end
        save.opt.scan=on==true
        guard("items",D.wake)
        return true
    end,
    setCollect=function(on)
        if not save then return false end
        save.opt.collect=on==true
        listen("collect",save.opt.collect)
        if D.reset then guard("reset",D.reset) end
        guard("items",D.wake)
        return true
    end,
}
function D.options() return save and save.opt or {} end
