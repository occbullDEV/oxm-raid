-- Item tooltips: the ones the site asks for, and items just seen in a loot,
-- vendor or quest window. Read only while the player is idle in the open
-- world, a few per second, and never from bags or other players.
local _,D=...
local read,text,num,whole,plain=D.read,D.text,D.num,D.whole,D.plain
local function pick(space,name) return type(space)=="table" and space[name] or _G[name] end

local GetTime,GetFramerate,clock=GetTime,GetFramerate,debugprofilestop
local InCombatLockdown,IsInInstance,UnitIsDeadOrGhost=InCombatLockdown,IsInInstance,UnitIsDeadOrGhost
local UnitGUID,UnitLevel=UnitGUID,UnitLevel
local Request=C_Item and C_Item.RequestLoadItemDataByID
local Cached=C_Item and C_Item.IsItemDataCachedByID
local ItemInfo,ItemStats=pick(C_Item,"GetItemInfo"),pick(C_Item,"GetItemStats")
local ItemSpell=pick(C_Item,"GetItemSpell")
local Hyperlink=C_TooltipInfo and C_TooltipInfo.GetHyperlink
local LoadSpell=C_Spell and C_Spell.RequestLoadSpellData
local SpellCached=C_Spell and C_Spell.IsSpellDataCached
local SpellText=C_Spell and C_Spell.GetSpellDescription or GetSpellDescription

local perSecond,perSession,perDay=5,600,2000
local frameMs,openJobs,queueLimit=2,20,300
local loadSeconds,spellSeconds,gapSeconds,extraTries=10,4,2,3
local loginSeconds,fightSeconds,screenSeconds,minimumRate=60,20,10,30

-- The site's list -------------------------------------------------------------
-- One base64 string, so nothing from the site can run as code. Every field is
-- still checked: a damaged list means no list.
local function base64(s)
    local value={}
    for i=1,64 do value[("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"):byte(i)]=i-1 end
    s=s:gsub("=+$","")
    assert(#s%4~=1 and not s:find("[^%w+/]"),"base64")
    local out={}
    for i=1,#s,4 do
        local a,b,c,d=s:byte(i,i+3)
        local n=value[a]*262144+value[b]*4096+(c and value[c] or 0)*64+(d and value[d] or 0)
        out[#out+1]=string.char(math.floor(n/65536))
        if c then out[#out+1]=string.char(math.floor(n/256)%256) end
        if d then out[#out+1]=string.char(n%256) end
    end
    return table.concat(out)
end
-- Only what the list needs: objects, lists, numbers, plain strings.
local function json(s)
    local pos=1
    local function next(pattern)
        local a,b,found=s:find(pattern,pos)
        if a then pos=b+1 end
        return found
    end
    local function value(depth)
        assert(depth<6,"depth")
        next("^%s*()")
        local c=s:sub(pos,pos)
        if c=='"' then return assert(next('^"([^"\\%c]*)"'),"string") end
        if c=="{" or c=="[" then
            local t,close=nil,c=="{" and "}" or "]"
            t={}
            pos=pos+1
            if next("^%s*(["..(close=="]" and "%]" or close).."])") then return t end
            repeat
                local key=#t+1
                if close=="}" then key=assert(next('^%s*"([^"\\%c]*)"%s*:'),"key") end
                t[key]=value(depth+1)
                local mark=assert(next("^%s*([,}%]])"),"list")
                assert(mark=="," or mark==close,"list")
            until mark==close
            return t
        end
        local word=next("^(%-?%d[%d%.eE+%-]*)")
        if word then return assert(tonumber(word),"number") end
        word=assert(next("^(%l+)"),"value")
        assert(word=="true" or word=="false" or word=="null","value")
        if word=="null" then return nil end
        return word=="true"
    end
    local t=value(1)
    assert(not s:find("%S",pos),"end")
    return t
end
-- Seconds since 1970, from a number or an ISO date in UTC.
local function epoch(v)
    if type(v)=="number" then return v>1e11 and v/1000 or v end
    local y,m,d,h,n,s=tostring(v):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)%.?%d*Z$")
    y,m=assert(tonumber(y),"date"),tonumber(m)
    if m<=2 then y,m=y-1,m+12 end
    local days=365*y+math.floor(y/4)-math.floor(y/100)+math.floor(y/400)+math.floor((153*(m-3)+2)/5)+d-1-719468
    return days*86400+h*3600+n*60+s
end
local list
function D.readWanted()
    local source=OXMRaidWanted
    OXMRaidWanted=nil
    if type(source)~="string" or source=="" or #source>300000 then return end
    local t=json(base64(assert(source:match("^oxw1:(.+)$"),"format")))
    assert(type(t)=="table" and t.v==1,"version")
    list=t
    return t
end

local order={d=1,n=2,p=3,b=4,h=5,r=6}
local again={d=true,r=true}
-- Which part of the list this character takes. The number comes from the
-- character's GUID, stays in this function and is never saved or shown.
local function shareTest(share)
    local guid=text(read(UnitGUID,"player"))
    if not guid then return end
    local g=0
    for i=1,#guid do g=(g*31+guid:byte(i))%2147483647 end
    return function(id)
        local x=(g*48271+id*69621)%2147483647
        x=(x*48271)%2147483647
        return x%1000<share
    end
end
local function readKey(id,bonus)
    return bonus and bonus~="" and id..":"..bonus or tostring(id)
end
-- Entries are ids or "+difference" to the one before, both with optional bonus ids.
local walk,mine,mineAt,mineTotal,mineRead,expires
local function openList()
    local t=list
    list,walk,mine,mineAt,mineTotal,mineRead=nil,nil,{},1,0,0
    if not t or t.build~=D.build or type(t.items)~="table" then return end
    local share=num(t.share)
    expires=epoch(t.expires)
    if not share or expires<=D.now() then return end
    local test=shareTest(share)
    if not test then list=t return end
    local groups={}
    for _,group in ipairs(t.items) do
        if type(group)=="table" and order[group[1]] and type(group[2])=="string" then groups[#groups+1]=group end
    end
    table.sort(groups,function(a,b) return order[a[1]]<order[b[1]] end)
    walk={groups=groups,at=1,last=0,test=test,had={},count=0}
end
local function walkList()
    local w=walk
    for _=1,200 do
        local group=w.groups[w.at]
        if not group or w.count>=6000 then walk=nil return end
        w.next=w.next or group[2]:gmatch("[^,]+")
        local entry=w.next()
        if not entry then w.at,w.next,w.last=w.at+1,nil,0
        else
            w.count=w.count+1
            local plus,id,bonus=entry:match("^(%+?)(%d+):?([%d:]*)$")
            id=whole(tonumber(id))
            if id and plus=="+" then id=whole(w.last+id) end
            if id and id>0 then
                w.last=id
                local key,reason=readKey(id,bonus),group[1]
                if not w.had[key] and (reason=="d" or w.test(id)) then
                    w.had[key]=true
                    mineTotal=mineTotal+1
                    local day=D.seen.i[key]
                    if day and not (again[reason] and day<D.day()) then mineRead=mineRead+1
                    elseif D.seen.u[key]~=D.day() then mine[#mine+1]={id=id,bonus=bonus,key=key,via="w"} end
                end
            end
        end
    end
end

-- Items seen in a window ------------------------------------------------------
local queue,known,jobs,given={},{},{},{}
local wake
local function enqueue(id,bonus,via)
    local key=readKey(id,bonus)
    if known[key] or given[key] or D.seen.i[key] or D.seen.u[key]==D.day() or #queue>=queueLimit then return end
    known[key]=true
    queue[#queue+1]={id=id,bonus=bonus,key=key,via=via}
    wake()
end
-- Only the id and the bonus ids are taken from a link. Never the enchant,
-- the gems, the unique id or who made it.
local function parts(link)
    local fields,body={},link:match("item:([%-%d:]+)")
    if not body then return end
    for f in (body..":"):gmatch("([^:]*):") do fields[#fields+1]=f end
    local count=whole(tonumber(fields[13]),20) or 0
    local bonus={}
    for i=1,count do bonus[i]=whole(tonumber(fields[13+i])) end
    return whole(tonumber(fields[1])),#bonus==count and table.concat(bonus,":") or ""
end
function D.see(link,via)
    local opt=D.options()
    link=text(link)
    if not link or not opt.scan or not opt.collect or not wake then return end
    local id,bonus=parts(link)
    if id and id>0 then enqueue(id,bonus,via) end
end

-- One tooltip -----------------------------------------------------------------
local function globalText(name,fallback) return text(_G[name]) or fallback end
local waitingTexts={globalText("RETRIEVING_ITEM_INFO","Retrieving item information"),globalText("RETRIEVING_DATA","Retrieving data")}
local triggers={globalText("ITEM_SPELL_TRIGGER_ONUSE","Use:"),globalText("ITEM_SPELL_TRIGGER_ONEQUIP","Equip:"),
    globalText("ITEM_SPELL_TRIGGER_ONPROC","Chance on hit:")}
local emptySet="^"..globalText("ITEM_SET_BONUS_GRAY","(%d) Set: %s"):gsub("[%(%)%.%+%-%*%?%[%]%^%$]","%%%0")
    :gsub("%%%d?%$?d","%%d+"):gsub(" ?%%%d?%$?s","%%s*").."$"
local sellPrefix=globalText("SELL_PRICE","Sell Price")
local sellType=Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.SellPrice or 11

local tip
local function hiddenTip(link)
    if not tip then
        tip=CreateFrame("GameTooltip","OXMRaidDataTip",nil,"GameTooltipTemplate")
        tip:Hide()
    end
    tip:ClearLines()
    tip:SetOwner(WorldFrame,"ANCHOR_NONE")
    tip:SetHyperlink(link)
    local lines={}
    local money=whole(plain(tip.shownMoneyFrames)) or 0
    for i=1,whole(read(tip.NumLines,tip),200) or 0 do
        local left,right=_G["OXMRaidDataTipTextLeft"..i],_G["OXMRaidDataTipTextRight"..i]
        local l=left and left:GetText()
        local r=right and right:IsShown() and right:GetText() or nil
        if D.secret(l) or D.secret(r) then tip:Hide() return end
        -- The sell price is a picture on an otherwise empty line.
        if not (money>0 and not r and (not l or not l:find("%S"))) then lines[#lines+1]={leftText=l,rightText=r} end
    end
    tip:Hide()
    return lines
end
local function clientLines(link)
    if not Hyperlink then
        local ok,lines=pcall(hiddenTip,link)
        return ok and lines or nil
    end
    local data=read(Hyperlink,link)
    return type(data)=="table" and plain(data.lines) or nil
end
local function linkOf(job)
    if job.bonus=="" then return "item:"..job.id end
    local _,count=job.bonus:gsub("%d+","")
    return ("item:%d::::::::%s::::%d:%s"):format(job.id,whole(read(UnitLevel,"player")) or "",count,job.bonus)
end
-- The fields of a record, the spells its lines name, or nil and the reason.
local function render(job)
    local link=linkOf(job)
    local name,clean,quality,level,required,_,_,_,slot,icon,_,class,subclass,bind,_,set=read(ItemInfo,link)
    name,quality,level=text(name),whole(quality),num(level)
    class,subclass,icon=whole(class),whole(subclass),whole(icon)
    if not name or not quality or not level or not class or not subclass or not icon then return nil,"info" end
    local lines=clientLines(link)
    if type(lines)~="table" or #lines==0 then return nil,"lines" end
    local out,spells,trigger={},{},false
    local _,used=read(ItemSpell,job.id)
    used=whole(used)
    if used==0 then used=nil end
    spells[1]=used
    for i=1,#lines do
        local line=plain(lines[i])
        if type(line)~="table" then return nil,"hidden" end
        if D.secret(line.leftText) or D.secret(line.rightText) or D.secret(line.type) or D.secret(line.spellID) then return nil,"hidden" end
        local left,right=text(line.leftText) or "",text(line.rightText) or ""
        local kind,spell=whole(line.type),whole(line.spellID)
        for _,wait in ipairs(waitingTexts) do if left:find(wait,1,true) then return nil,"loading" end end
        if spell and spell>0 then spells[#spells+1]=spell else spell=nil end
        local short=left:gsub("%s+$","")
        for _,t in ipairs(triggers) do
            if short==t then return nil,"effect",spells end
            if left:sub(1,#t)==t then trigger=true end
        end
        if left:find(emptySet) then return nil,"effect",spells end
        local price=kind==sellType or left:sub(1,#sellPrefix)==sellPrefix or left:find("|A:coin%-") or left:find("MoneyFrame",1,true)
        if not price then
            -- Lines are joined first and the field is escaped once more, so a
            -- line break inside a text stays apart from the end of a line.
            out[#out+1]=table.concat({kind or "",D.escape(left),D.escape(right),spell or ""},"\31")
        end
    end
    if text(lines[1].leftText)==nil then return nil,"lines" end
    -- The client leaves the effect out until it knows the spell.
    if used and not trigger and text(read(SpellText,used)) then return nil,"effect",spells end
    local values=read(ItemStats,text(clean) or link)
    if values~=nil and type(values)~="table" then return nil,"stats" end
    local stats={}
    for k,v in pairs(values or {}) do
        k,v=text(k),num(v)
        if not k or not v then return nil,"hidden" end
        stats[#stats+1]=k.."="..D.escape(v)
    end
    table.sort(stats)
    set=whole(set)
    return {job.id,job.bonus,name,quality,level,whole(required) or 0,class,subclass,text(slot) or "",whole(bind) or 0,icon,
        set and set>0 and set or "",table.concat(stats,";"),table.concat(out,"\n")},spells
end

-- Spells load on their own. Without one the effect is missing or half there.
local spellState={}
local function spellReady(id)
    if spellState[id]=="ready" then return true end
    local ready
    if SpellCached then ready=read(SpellCached,id)==true
    else ready=text(read(SpellText,id))~=nil end
    if ready then spellState[id]="ready" end
    return ready
end
local function spellsReady(job,spells,force)
    local all=true
    for i=1,math.min(#(spells or {}),12) do
        local id=spells[i]
        -- After a bad read the client's word that it knows the spell is not enough.
        if force then spellState[id]=nil end
        if force or not spellReady(id) then
            all=false
            if spellState[id]~="asked" then
                spellState[id]="asked"
                if LoadSpell then pcall(LoadSpell,id) end
            end
        end
    end
    if all then job.spellAt=nil end
    return all
end

-- The reader ------------------------------------------------------------------
local tokens,sessionCount,readCount,running,ticking,pausedAt,reason=0,0,0,false,false,nil,nil
local loginAt,fightAt,screenAt=nil,nil,nil
local loading,windows=false,{}
local requestDay
local function budget()
    if requestDay and requestDay~=D.day() then D.requests=0 end
    requestDay=D.day()
    return sessionCount<perSession and (D.requests or 0)<perDay
end
local function finish(job,at)
    table.remove(jobs,at)
    known[job.key]=nil
    given[job.key]=true
    if job.via=="w" then mineRead=(mineRead or 0)+1 end
end
local function cached(id)
    if Cached then return read(Cached,id)==true end
    return text((read(ItemInfo,id)))~=nil
end
local function retry(job,at,now,why,spells)
    job.tries=(job.tries or 0)+1
    if job.tries>extraTries then finish(job,at) return end
    job.first,job.spellAt=nil,nil
    job.at=now+job.tries
    spellsReady(job,spells,true)
    if why=="loading" or why=="info" then job.force,job.state=true,"ask" end
end
local function step(job,at,now)
    if job.at and now<job.at then return end
    if job.state=="ask" then
        if not job.force and cached(job.id) then job.state="read"
        elseif not budget() then
            table.remove(jobs,at)
            known[job.key]=nil
        elseif tokens>=1 then
            tokens=tokens-1
            sessionCount,D.requests=sessionCount+1,(D.requests or 0)+1
            job.state,job.sent,job.answer,job.force,job.at="wait",now,nil,nil,nil
            pcall(Request,job.id)
        end
        return
    end
    if job.state=="wait" then
        if job.answer==true or job.answer==nil and cached(job.id) then job.state="read"
        elseif job.answer==false or now-job.sent>=loadSeconds then
            job.misses=(job.misses or 0)+1
            if job.misses<2 then job.state,job.force,job.at="ask",true,job.sent+loadSeconds
            else
                -- Not an error: the server does not hand this item out yet.
                if D.add("u",job.id) then D.seen.u[job.key]=D.day() end
                finish(job,at)
            end
        end
        return
    end
    local fields,spells,named=render(job)
    if not fields then return retry(job,at,now,spells,named) end
    if not spellsReady(job,spells) then
        job.first,job.spellAt=nil,job.spellAt or now
        if now-job.spellAt>=spellSeconds then retry(job,at,now,"spell",spells) end
        return
    end
    -- Two equal reads, two seconds apart. Late text shows up in between.
    local all=table.concat(fields,"\31")
    if job.first~=all then
        if job.first then
            job.tries=(job.tries or 0)+1
            if job.tries>extraTries then finish(job,at) return end
        end
        job.first,job.at=all,now+gapSeconds
        return
    end
    fields[#fields+1]=job.via
    if D.add("i",unpack(fields)) then D.seen.i[job.key],readCount=D.day(),readCount+1 end
    finish(job,at)
end

-- Every reason to leave the player alone.
local function busy(now)
    if not D.options().scan or not D.options().collect then return "off" end
    if D.full() then return "full" end
    if not loginAt or now-loginAt<loginSeconds then return "starting" end
    if plain(InCombatLockdown())~=false or fightAt and now-fightAt<fightSeconds then return "combat" end
    if loading or screenAt and now-screenAt<screenSeconds then return "loading" end
    if next(windows) then return "window" end
    if plain((IsInInstance()))~=false then return "instance" end
    if plain(UnitIsDeadOrGhost("player"))~=false then return "dead" end
    if (num(GetFramerate()) or 0)<minimumRate then return "slow" end
end
local function work() return #jobs>0 or budget() and (#queue>0 or list~=nil or walk~=nil or mine~=nil and mineAt<=#mine) end
local function nextJob(now)
    if #queue>0 then return table.remove(queue,1) end
    while mine and mineAt<=#mine do
        if expires<=D.now() then mine,mineAt={},1 return end
        local job=mine[mineAt]
        mineAt=mineAt+1
        if not known[job.key] and not given[job.key] then known[job.key]=true return job end
        if given[job.key] then mineRead=mineRead+1 end
    end
end
local driver=CreateFrame("Frame")
driver:Hide()
local function pause(why,now)
    reason=why
    if not running then return end
    running,pausedAt=false,now
    driver:Hide()
end
local cursor=0
local function onUpdate(_,elapsed)
    local now=GetTime()
    local why=busy(now)
    if why then return pause(why,now) end
    if not work() then return pause(nil,now) end
    local start=clock()
    tokens=math.min(1,tokens+math.min(elapsed or 0,.2)*perSecond)
    if walk then walkList() elseif list then openList() end
    -- One at a time as requests free up, so the most wanted go first.
    if tokens>=1 and #jobs<openJobs and budget() then
        local job=nextJob(now)
        if job then job.state=job.state or "ask" jobs[#jobs+1]=job end
    end
    for _=1,#jobs do
        if clock()-start>=frameMs or #jobs==0 then return end
        cursor=cursor%#jobs+1
        step(jobs[cursor],cursor,now)
    end
end
driver:SetScript("OnUpdate",function(...)
    local before=D.fault
    D.fault=nil
    D.guard("reader",onUpdate,...)
    -- A fault here would repeat every frame. Stop for this session.
    if D.fault then jobs,queue,list,walk,mine={},{},nil,nil,nil driver:Hide() running=false else D.fault=before end
end)
local function tick()
    ticking=false
    if not work() then reason=nil return end
    local now=GetTime()
    local why=busy(now)
    if why=="off" or why=="full" then reason=why return end
    if why then pause(why,now)
    elseif not running then
        -- Waiting times start over where they stopped.
        local gone=pausedAt and now-pausedAt or 0
        for _,job in ipairs(jobs) do
            for _,k in ipairs({"at","sent","spellAt"}) do if job[k] then job[k]=job[k]+gone end end
        end
        running,reason,pausedAt=true,nil,nil
        driver:Show()
    end
    ticking=true
    D.after(1,tick)
end
function wake()
    if loginAt and not ticking then ticking=true D.after(1,tick) end
end

local function saveQueue()
    D.pending={}
    local function keep(job) if job.via~="w" and #D.pending<queueLimit then D.pending[#D.pending+1]=job.via..job.key end end
    for _,job in ipairs(jobs) do keep(job) end
    for _,job in ipairs(queue) do keep(job) end
end
function D.items()
    if not (GetTime and GetFramerate and clock and InCombatLockdown and IsInInstance and UnitIsDeadOrGhost and UnitGUID
        and Request and ItemInfo and ItemStats and ItemSpell and SpellText and (Hyperlink or CreateFrame and WorldFrame)) then
        wake=nil
        return
    end
    local core=function(event,fn) D.on("core",event,fn) end
    loginAt=GetTime()
    core("PLAYER_REGEN_DISABLED",function() pause("combat",GetTime()) end)
    core("PLAYER_REGEN_ENABLED",function() fightAt=GetTime() end)
    local function screen(on)
        loading,windows,screenAt=on,{},GetTime()
        if on then pause("loading",screenAt) end
    end
    core("LOADING_SCREEN_ENABLED",function() screen(true) end)
    core("LOADING_SCREEN_DISABLED",function() screen(false) end)
    core("PLAYER_ENTERING_WORLD",function() windows,screenAt={},GetTime() end)
    for open,close in pairs({LOOT_OPENED="LOOT_CLOSED",MERCHANT_SHOW="MERCHANT_CLOSED",TRADE_SHOW="TRADE_CLOSED",
        MAIL_SHOW="MAIL_CLOSED",AUCTION_HOUSE_SHOW="AUCTION_HOUSE_CLOSED",BANKFRAME_OPENED="BANKFRAME_CLOSED",
        GUILDBANKFRAME_OPENED="GUILDBANKFRAME_CLOSED"}) do
        core(open,function() windows[open]=true pause("window",GetTime()) end)
        core(close,function() windows[open]=nil end)
    end
    local function answer(id,ok)
        id=whole(id)
        if not id or #jobs==0 then return end
        ok=plain(ok)
        if ok==nil then return end
        for _,job in ipairs(jobs) do if job.id==id and job.state=="wait" then job.answer=ok==true end end
    end
    core("ITEM_DATA_LOAD_RESULT",answer)
    core("SPELL_DATA_LOAD_RESULT",function(id,ok)
        id=whole(id)
        if id and plain(ok)==true and spellState[id]=="asked" then spellState[id]="ready" end
    end)
    D.saveQueue=saveQueue
    for _,entry in ipairs(D.pending) do
        local id,bonus=entry:match("^%a(%d+):?([%d:]*)$")
        if id then enqueue(tonumber(id),bonus,entry:sub(1,1)) end
    end
    D.pending={}
end
function D.wake()
    if not wake then return end
    if not D.options().scan or not D.options().collect then
        pause("off",GetTime())
        for _,job in ipairs(jobs) do known[job.key]=nil end
        for _,job in ipairs(queue) do known[job.key]=nil end
        -- A list job that was started goes back to be read later.
        for _,job in ipairs(jobs) do if job.via=="w" and mine then mine[#mine+1]={id=job.id,bonus=job.bonus,key=job.key,via="w"} end end
        jobs,queue={},{}
        return
    end
    wake()
end
function D.scanStatus(s)
    s.wanted,s.wantedRead=mineTotal or 0,mineRead or 0
    s.read,s.waiting,s.requests=readCount,#queue+#jobs,D.requests or 0
    s.running,s.paused=running,reason
    s.available=wake~=nil
end
