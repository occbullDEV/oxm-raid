-- What happened tonight: boss pulls, corpses and the combat log switch.
-- Written to an account-wide save the OXM Sync app reads. Nothing is sent
-- from here, and nothing here decides about loot.
local _,A=...
local R={}
A.recorder=R
local pullLimit,dropLimit,itemLimit=300,3000,60
local chestSeconds,corpseSeconds,tonightSeconds=300,7200,36000
local save,byCorpse
local current,ticking
-- The last won encounter and the creatures that belonged to it.
local won
local bossByNpc,bossByCorpse,lastSource={},{},{}
local lastCast,window
-- The same corpse can be looted, skinned and picked. Each is its own record.
local function corpseKey(guid,action) return guid.."/"..action end

-- Modern engines can hand out values an addon may pass on but not compare.
local function plain(v)
    if v==nil or issecretvalue and issecretvalue(v) then return end
    return v
end
local function text(v)
    v=plain(v)
    return type(v)=="string" and v~="" and v or nil
end
local function amount(v)
    v=plain(v)
    return type(v)=="number" and v==v and v>-math.huge and v<math.huge and v or nil
end
local function read(fn,...)
    if not fn then return end
    local ok,a,b=pcall(fn,...)
    if ok then return a,b end
end
local function whole(v,max)
    v=amount(v)
    return v and v>=0 and v<=(max or 2147483647) and v%1==0 and v or nil
end

local function settings()
    local db=OXMRaidDB
    if type(db)~="table" then return {} end
    if type(db.recorder)~="table" then db.recorder={} end
    return db.recorder
end
local function enabled(kind)
    local v=settings()[kind]
    if kind=="log" then return v==true end
    return v~=false
end

local function place()
    local name,kind,difficulty,_,_,_,_,id=GetInstanceInfo()
    return text(kind),whole(id),whole(difficulty),text(name)
end
local function inInstance()
    local kind,id,difficulty=place()
    return (kind=="raid" or kind=="party"),id,difficulty,kind
end

-- Creature-0-server-instance-zone-id-spawn. Chests use the same layout.
local function source(guid)
    guid=text(guid)
    if not guid or #guid>120 then return end
    local kind,id=guid:match("^(%a+)%-%w+%-%w+%-%w+%-%w+%-(%d+)%-%x+$")
    id=tonumber(id)
    if not id or id<1 or id>2147483647 then return end
    if kind=="Creature" or kind=="Vehicle" then return "npc",id,guid end
    if kind=="GameObject" then return "object",id,guid end
end

local function trim(list,limit,index)
    while #list>limit do
        local old=table.remove(list,1)
        local key=index and corpseKey(old.g,old.a)
        if key and index[key]==old then index[key]=nil end
    end
end
local function rows(list,limit,valid)
    local result={}
    if type(list)~="table" then return result end
    for i=1,#list do
        if type(list[i])=="table" and valid(list[i]) then result[#result+1]=list[i] end
    end
    trim(result,limit)
    return result
end
function R.init()
    local old=OXMRaidSync
    if type(old)~="table" or old.v~=1 then old={} end
    save={v=1,pulls=rows(old.pulls,pullLimit,function(p)
            return type(p.e)=="number" and type(p.a)=="number" and type(p.b)=="number" and type(p.n)=="string"
        end),drops=rows(old.drops,dropLimit,function(d)
            return type(d.g)=="string" and type(d.t)=="number" and type(d.l)=="string" and type(d.a)=="string"
        end)}
    save.language=type(old.language)=="string" and old.language or nil
    OXMRaidSync=save
    byCorpse={}
    -- Forever hands out corpse ids per session. An old one can come back on
    -- another corpse, so only a reload may continue an earlier record.
    for _,d in ipairs(save.drops) do
        if math.abs(GetServerTime()-d.t)<corpseSeconds then byCorpse[corpseKey(d.g,d.a)]=d end
    end
    save.realm=text(read(GetRealmName)) or text(read(GetNormalizedRealmName))
    save.region=text(read(GetCurrentRegionName))
        or ({"US","KR","EU","TW","CN"})[amount(read(GetCurrentRegion)) or 0]
    local version,number,_,interface=GetBuildInfo()
    version,number=text(version),text(number)
    save.build=version and (version..(number and "."..number or "")) or tostring(interface)
    current,lastCast,window,won=nil,nil,nil,nil
    bossByNpc,bossByCorpse,lastSource={},{},{}
    -- A reload between the kill and the loot must not lose the boss.
    local kill=type(OXMRaidDB)=="table" and OXMRaidDB.lastKill
    if type(kill)=="table" and type(kill.at)=="number" and type(kill.n)=="string" and type(kill.e)=="number"
        and type(kill.npcs)=="table" and math.abs(GetServerTime()-kill.at)<corpseSeconds then
        won=kill
        for id in pairs(kill.npcs) do bossByNpc[id]=kill end
    end
end

-- Which boss a source belongs to. A corpse counts by its creature id, a
-- chest only right after the kill in the same instance. Never by the clock
-- for a corpse, so trash after a boss stays trash.
local function bossOf(guid)
    local kind,id=source(guid)
    if not kind then return end
    local known=bossByCorpse[guid]
    if known then return known end
    local boss
    if kind=="npc" then
        boss=bossByNpc[id]
        if not boss and won and text(read(UnitGUID,"target"))==guid and text(read(UnitName,"target"))==won.n then
            boss=won
            won.npcs[id],bossByNpc[id]=true,won
        end
    elseif won then
        local inside,instance=inInstance()
        local age=GetServerTime()-won.at
        if inside and instance==won.i and age>=0 and age<=chestSeconds then boss=won end
    end
    bossByCorpse[guid]=boss
    return boss
end
local function deadTarget()
    local guid=text(read(UnitGUID,"target"))
    if guid and plain(read(UnitIsDead,"target"))==true then return guid end
end
local function sources(slot)
    local list
    if GetLootSourceInfo then list={pcall(GetLootSourceInfo,slot)} end
    if not list or not list[1] or not text(list[2]) then
        local guid=deadTarget()
        return guid and {true,guid,1} or {}
    end
    return list
end
-- The boss for one slot of the open window. Stacks from several corpses
-- only have one when all of them agree.
function R.slotBoss(slot)
    if window and window.cast then return end
    local list,boss=sources(slot),nil
    for i=2,#list,2 do
        local found=bossOf(list[i])
        if not found or boss and boss~=found then return end
        boss=found
    end
    return boss and boss.n
end
-- For copies without a loot slot. A bag item only when every copy seen came
-- from the same boss, a group roll only from the window opened just now.
function R.itemBoss(item,roll)
    local seen=item and lastSource[item]
    if not seen then return end
    local age=GetTime()-seen.at
    if roll then return age<=10 and seen.last or nil end
    return age<=corpseSeconds and not seen.mixed and seen.last or nil
end

local function gatherSpell(id)
    local get=C_Spell and C_Spell.GetSpellName or GetSpellInfo
    return get and text(read(get,id))
end
local gathering
-- Skinning, mining and the like open a second window on the same corpse.
-- Compare names, so every rank and client language is covered.
local actions={[8613]="s",[921]="p",[2575]="other",[2366]="other",[13262]="other",[31252]="other"}
local function castDone(spell)
    spell=amount(spell)
    -- An unreadable spell could be any of them. The window stays undecided.
    if not spell then lastCast={at=GetTime(),action="other"} return end
    if not gathering then
        gathering={}
        for id,action in pairs(actions) do
            gathering[id]=action
            local name=gatherSpell(id)
            if name then gathering[name]=action end
        end
    end
    local name=gathering[spell]==nil and gatherSpell(spell)
    if name then gathering[spell]=gathering[name] or false end
    if gathering[spell] then lastCast,window={at=GetTime(),action=gathering[spell]},nil end
end

local function itemClass(id)
    local get=C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    if not get then return end
    local ok,_,_,_,_,_,class=pcall(get,id)
    return ok and amount(class) or nil
end
local function parse(line)
    local items,n={},0
    for id,count in line:gmatch("(%d+):(%d+)") do
        id=tonumber(id)
        if not items[id] then n=n+1 end
        items[id]=tonumber(count)
    end
    return items,n
end
local function store(guid,action,found,boss,coins,instance,difficulty)
    local key=corpseKey(guid,action)
    local entry=byCorpse[key]
    local items,n={},0
    if entry then items,n=parse(entry.l) end
    for id,count in pairs(found) do
        if items[id] or n<itemLimit then
            if not items[id] then n=n+1 end
            items[id]=math.max(items[id] or 0,math.min(count,1000000))
        end
    end
    local ids={}
    for id in pairs(items) do ids[#ids+1]=id end
    table.sort(ids)
    for i,id in ipairs(ids) do ids[i]=id..":"..items[id] end
    if not entry then
        entry={g=guid,i=instance or 0,d=difficulty or 0,t=GetServerTime(),a=action,
            n=math.max(1,whole(read(GetNumGroupMembers),40) or 1)}
        byCorpse[key]=entry
        save.drops[#save.drops+1]=entry
        trim(save.drops,dropLimit,byCorpse)
    end
    entry.e=entry.e or boss and boss.e or nil
    entry.l=table.concat(ids,";")
    if coins then entry.w=1 end
end
-- k kill, c chest, s skinning, p pickpocket. Anything else is not stored.
local function actionOf(kind,guid,target,dead)
    local cast=window.cast
    if kind=="object" then return not cast and "c" or nil end
    if cast=="p" then return "p" end
    -- A window on a living or unreadable target cannot be a corpse.
    if guid==target and dead~=true then return end
    if cast then return cast=="s" and "s" or nil end
    return "k"
end
local function looted(opened)
    if plain(read(IsFishingLoot)) then return end
    -- Decide once per window. The game reports it twice, and the second time
    -- the cast may already look too old.
    if not window then
        window={cast=lastCast and GetTime()-lastCast.at<1.5 and lastCast.action or nil}
        lastCast=nil
    end
    local inside,instance,difficulty=inInstance()
    local target=text(read(UnitGUID,"target"))
    local dead=target and plain(read(UnitIsDead,"target"))
    local count=whole(read(GetNumLootItems),500) or 0
    local found,action,unclear,coins={},{},{},{}
    for slot=1,count do
        local _,_,_,currency,_,_,quest,questId,_,coin=GetLootSlotInfo(slot)
        local kind=GetLootSlotType and amount(read(GetLootSlotType,slot))
        local link=text(read(GetLootSlotLink,slot))
        local item=link and whole(tonumber(link:match("item:(%d+)")))
        local thing=not plain(coin) and (kind==nil or kind==1) and (amount(currency) or 0)==0
        local wanted=thing and item and item>0 and not plain(quest) and (amount(questId) or 0)==0 and itemClass(item)~=12
        local list=sources(slot)
        for i=2,#list,2 do
            local from,_,guid=source(list[i])
            local act=from and (from=="npc" or inside) and actionOf(from,guid,target,dead)
            if act then
                action[guid]=act
                local items=found[guid] or {}
                found[guid]=items
                if wanted then
                    local n=whole(list[i+1],1000000) or 1
                    items[item]=(items[item] or 0)+math.max(1,n)
                elseif thing and not item then unclear[guid]=true
                elseif not thing then coins[guid]=true end
            end
        end
        if item and thing then
            local boss=R.slotBoss(slot)
            local seen=lastSource[item]
            if seen and GetTime()-seen.at>corpseSeconds then seen=nil end
            lastSource[item]={at=GetTime(),last=boss or false,mixed=seen and (seen.mixed or seen.last~=(boss or false)) or nil}
        end
    end
    if opened and count==0 then
        local guid=deadTarget()
        if guid and source(guid)=="npc" and not window.cast then found[guid],action[guid]={},"k" end
    end
    -- The game can start a group roll before it shows this window.
    for _,d in pairs(A.demo and {} or A.rolls or {}) do
        if not d.boss then d.boss=R.itemBoss(d.item,true) end
    end
    if not save or not enabled("drops") then return end
    for guid,items in pairs(found) do
        local act=action[guid]
        if next(items) or act=="k" and not unclear[guid] or byCorpse[corpseKey(guid,act)] then
            store(guid,act,items,(act=="k" or act=="c") and bossOf(guid) or nil,coins[guid],instance,difficulty)
        end
    end
end

-- One health sample per second. Units are fixed strings, no new tables.
local bossUnits={"boss1","boss2","boss3","boss4","boss5"}
local raidTargets={}
for i=1,40 do raidTargets[i]="raid"..i.."target" end
local function unitPercent(unit)
    local hp,max=amount(read(UnitHealth,unit)),amount(read(UnitHealthMax,unit))
    if hp and max and hp>0 and max>0 and hp<=max then return hp/max*100 end
end
local function unitNpc(unit)
    local kind,id=source(read(UnitGUID,unit))
    if kind=="npc" then return id end
end
local function sample()
    local p=current
    if not p then return end
    local named,lowest,any
    for _,unit in ipairs(bossUnits) do
        if plain(read(UnitExists,unit)) then
            local id=unitNpc(unit)
            if id then any,p.npcs[id]=true,true end
            local percent=unitPercent(unit)
            if percent then
                if text(read(UnitName,unit))==p.n then named=math.min(named or 100,percent) end
                lowest=math.min(lowest or 100,percent)
            end
        end
    end
    lowest=named or lowest
    if not any then
        local unit=text(read(UnitName,"target"))==p.n and "target"
        for i=1,unit and 0 or 40 do
            if text(read(UnitName,raidTargets[i]))==p.n then unit=raidTargets[i] break end
        end
        local id=unit and unitNpc(unit)
        if id then
            p.npcs[id]=true
            lowest=unitPercent(unit)
        end
    end
    if lowest and lowest<(p.h or 101) then p.h=lowest end
end
local function tick()
    ticking=nil
    if not current then return end
    sample()
    ticking=true
    C_Timer.After(1,tick)
end
-- Only newer engines list the bosses when the fight ends.
local function finalPercent(units)
    if type(units)~="table" or issecretvalue and issecretvalue(units) then return end
    local lowest
    for _,u in pairs(units) do
        local v=type(u)=="table" and amount(u.remainingHealthPercent)
        if v and v>0 and v<=100 then lowest=math.min(lowest or 100,v) end
    end
    return lowest
end
local function present()
    local names,raid,n={},IsInRaid(),GetNumGroupMembers()
    local function add(unit)
        if #names>=40 or UnitIsConnected and plain(read(UnitIsConnected,unit))==false then return end
        local name=text(read(A.unitName,unit))
        if name and name~=UNKNOWNOBJECT and #name<=60 then names[#names+1]=name end
    end
    if not raid then add("player") end
    for i=1,raid and n or math.max(0,n-1) do add((raid and "raid" or "party")..i) end
    return names
end
local function started(id,name,difficulty,size)
    current=nil
    id=whole(id)
    name=text(name) or id and A.encounters[id]
    local inside,instance,mode=inInstance()
    if not inside or not id or id<1 or not name then return end
    current={e=id,n=name:sub(1,100),d=whole(difficulty) or mode or 0,s=whole(size,100) or 0,i=instance or 0,
        a=GetServerTime(),npcs={}}
    sample()
    if not ticking then
        ticking=true
        C_Timer.After(1,tick)
    end
end
local function ended(id,name,difficulty,size,success,units)
    local p=current
    if not p or p.e~=amount(id) then current=nil return end
    sample()
    current=nil
    success=amount(success)==1
    local now=GetServerTime()
    if success then
        won={e=p.e,n=p.n,i=p.i,at=now,npcs=p.npcs}
        for npc in pairs(p.npcs) do bossByNpc[npc]=won end
        if type(OXMRaidDB)=="table" then OXMRaidDB.lastKill=won end
    end
    if not save or not enabled("pulls") then return end
    local h
    if not success then
        h=p.h or finalPercent(units)
        h=h and math.max(.1,math.floor(h*10+.5)/10)
    end
    save.pulls[#save.pulls+1]={e=p.e,n=p.n,d=p.d,s=p.s,i=p.i,a=p.a,b=math.max(p.a,now),k=success,h=h,
        x=not A.demo and A.splitScope() or nil,p=present()}
    trim(save.pulls,pullLimit)
    if A.invalidate then A.invalidate() end
end

-- The game limits this call to 5 per 10 seconds for all addons together,
-- also when only asking. A nil answer means try again later. The state is
-- remembered here, so drawing a page never asks the game.
local logging,retrying
local logCheck
local function logCall(...)
    local ok,state=pcall(LoggingCombat,...)
    state=ok and plain(state)
    if type(state)=="boolean" then logging=state return state end
    if ok and not retrying then
        retrying=true
        C_Timer.After(11,function() retrying=nil logCheck() end)
    end
end
function logCheck()
    if not LoggingCombat or type(OXMRaidDB)~="table" then return end
    local s=settings()
    local kind=place()
    local want=enabled("log") and kind=="raid"
    if want then
        local state=logCall()
        if state==false and logCall(true) then s.logOurs=true end
    elseif s.logOurs then
        -- Running back from the graveyard is not leaving the raid.
        if enabled("log") and plain(read(UnitIsDeadOrGhost,"player")) then return end
        if logCall(false)==false then s.logOurs=nil end
    end
end
local function askLogging()
    local s=settings()
    if s.log~=nil or s.logAsked or not LoggingCombat or not R.onAskLogging or A.demo or place()~="raid" then return end
    -- Only an answer settles it. Leaving the raid first asks again next time.
    R.onAskLogging(function(answer) R.set("log",answer==true) end)
end

function R.set(kind,on)
    if kind~="pulls" and kind~="drops" and kind~="log" then return false end
    settings()[kind]=on==true
    if kind=="log" then
        settings().logAsked=true
        logCheck()
    end
    if A.invalidate then A.invalidate() end
    return true
end
function R.enabled(kind) return enabled(kind) end
function R.logging()
    return {available=LoggingCombat~=nil,enabled=enabled("log"),active=logging==true,ours=settings().logOurs==true}
end
function R.status()
    return {pulls=save and #save.pulls or 0,drops=save and #save.drops or 0,
        recordPulls=enabled("pulls"),recordDrops=enabled("drops"),
        current=current and {name=current.n,since=current.a,percent=current.h} or nil,
        lastPull=save and save.pulls[#save.pulls] and save.pulls[#save.pulls].b,
        lastDrop=save and save.drops[#save.drops] and save.drops[#save.drops].t,logging=R.logging(),fault=R.fault}
end
local function view(p)
    return {name=p.n,encounter=p.e,kill=p.k==true,percent=p.h,duration=math.max(0,p.b-p.a),at=p.a,
        difficulty=p.d,size=p.s,instance=p.i,splitScope=p.x,players=p.p}
end
function R.pulls(limit)
    local list={}
    if not save then return list end
    for i=#save.pulls,math.max(1,#save.pulls-(limit or pullLimit)+1),-1 do list[#list+1]=view(save.pulls[i]) end
    return list
end
-- One row per boss since this evening, in the order they were first pulled.
-- The save is shared by the whole account. With a name, only pulls where that
-- character was seen count. A list the game kept hidden excludes nobody.
local function took(p,name)
    if not name or type(p.p)~="table" or #p.p==0 then return true end
    for _,n in ipairs(p.p) do if type(n)=="string" and A.same(n,name) then return true end end
    return false
end
function R.tonight(name)
    local list,byBoss={},{}
    local from=GetServerTime()-tonightSeconds
    for _,p in ipairs(save and save.pulls or {}) do
        if p.a>=from and took(p,name) then
            local key=p.e.."/"..tostring(p.d)
            local row=byBoss[key]
            if not row then
                row={name=p.n,encounter=p.e,difficulty=p.d,pulls=0,kills=0}
                byBoss[key]=row
                list[#list+1]=row
            end
            row.pulls=row.pulls+1
            row.last,row.length,row.instance=p.b,math.max(0,p.b-p.a),p.i
            if p.k then row.kills=row.kills+1
            elseif p.h then row.best=math.min(row.best or 100,p.h) end
        end
    end
    return list
end

local handlers={
    ENCOUNTER_START=started,ENCOUNTER_END=ended,
    LOOT_READY=function() looted(false) end,
    LOOT_OPENED=function() looted(true) end,
    LOOT_CLOSED=function() window=nil end,
    UNIT_SPELLCAST_SUCCEEDED=function(_,_,spell) castDone(spell) end,
    PLAYER_ENTERING_WORLD=function(login)
        if A.forever and login==true then byCorpse,bossByCorpse={},{} end
        -- Zoning out mid-pull means the end is not seen. Drop the pull.
        current=nil
        logCheck()
        askLogging()
    end,
}
R.events={"ENCOUNTER_END","LOOT_READY"}
-- A fault here must never cost anyone a loot window.
function R.event(event,...)
    local fn=handlers[event]
    if not fn then return end
    local ok,reason=pcall(fn,...)
    if not ok then R.fault=event..": "..tostring(reason) end
end

-- The plan page for a pull: by encounter id, by the name the game shows,
-- then by the English name for clients in another language.
function A.encounterPage(id,name)
    local plan=A.received or A.db.plan
    if not plan then return end
    id,name=amount(id),text(name)
    local base=id and id%50000
    local function same(a,b) return a and b and a~="" and a:lower()==b:lower() end
    if base then
        for i,p in ipairs(plan.pages) do
            if type(p.encounter)=="number" and p.encounter%50000==base then return i,p end
        end
    end
    local english=id and (A.encounters[id] or A.encounters[base])
    for _,wanted in ipairs({name or false,english or false}) do
        for i,p in ipairs(plan.pages) do
            if wanted and (same(p.title,wanted) or type(p.boss)=="string" and same(p.boss,wanted)) then return i,p end
        end
    end
end
