local _,A=...
local N=A.N
local L=A.L
local UnitGUID=A.safe.UnitGUID
local slots={
    HEAD={1},NECK={2},SHOULDER={3},BODY={4},CHEST={5},ROBE={5},WAIST={6},
    LEGS={7},FEET={8},WRIST={9},HAND={10},FINGER={11,12},TRINKET={13,14},
    CLOAK={15},WEAPON={16,17},["2HWEAPON"]={16,17},WEAPONMAINHAND={16},
    WEAPONOFFHAND={17},SHIELD={17},HOLDABLE={17},RANGED={18},RANGEDRIGHT={18},
    THROWN={18},RELIC={18},TABARD={19}
}
function A.equipped(id)
    if A.demo then return "18832,0" end
    local get=C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    if not get or not GetInventoryItemID then return end
    local _,_,_,loc=get(id)
    local pair=loc and slots[loc:match("^INVTYPE_(.+)$")]
    if not pair then return end
    local first=GetInventoryItemID("player",pair[1]) or 0
    local second=pair[2] and GetInventoryItemID("player",pair[2]) or 0
    return first..","..second
end
function A.parseGear(text)
    if type(text)~="string" then return end
    local x,y=text:match("^(%d+),(%d+)$")
    if x and #x<=8 and #y<=8 then return tonumber(x),tonumber(y) end
end

-- Parse localized format strings, including reordered %2$d tokens.
local cached,pattern,order
local function rollPattern(fmt)
    if fmt==cached then return end
    cached,pattern,order=fmt,"^",{}
    fmt=fmt:gsub("(%d*%$?d)|1[^;|]*;[^;|]*;","%1\1")
    fmt=A.safe.grammar(fmt)
    local i=1
    while i<=#fmt do
        local c=fmt:sub(i,i)
        if c=="%" then
            local field,kind=fmt:sub(i):match("^%%([1-4]?)%$?([sd])")
            if not field then pattern=nil return end
            order[#order+1]=tonumber(field) or #order+1
            pattern=pattern..(kind=="s" and "(.+)" or "(%d+)")
            i=i+(field=="" and 2 or 4)
        elseif c=="\1" then pattern,i=pattern.."[^%d%s]*",i+1
        else
            pattern=pattern..c:gsub("([%^%$%(%)%.%[%]%*%+%-%?])","%%%1")
            i=i+1
        end
    end
    pattern=pattern.."$"
    if #order~=4 then pattern=nil end
end
-- System chat carries bounds, but no item or round ID. Give each window
-- within one decision a distinct range, with equal odds and a 1–100 score.
A.rollLimit=8
function A.validRollSeconds(seconds)
    return seconds==10 or seconds==20 or seconds==30
end

-- This log belongs to the host's character. Keep independent snapshots:
-- the live round is pruned on roster changes and replaced on a runoff.
-- Local IDs include the host GUID. Only the time and serial are needed
-- inside a single character's save. Copy and decision IDs are distinct.
local historyLimit=40
local scopes={open=true,slot=true,main=true,reserve=true,picked=true}
local delivered={Delivered=true,Bank=true,DE=true}
local outcomes={Open=true,Closed=true,Interrupted=true,Held=true,Pending=true,Cancelled=true}
local rejections={Duplicate=true,["Wrong range"]=true,["Not eligible"]=true,Unavailable=true,Late=true}
function A.rollKey(id)
    if type(id)=="string" then return id:match("^oxr%-.+%-(%d+%-%d+)$") end
end
local function numberIn(value,low,high)
    return type(value)=="number" and value>=low and value<=high and value%1==0
end
local function savedKey(key)
    return type(key)=="string" and #key<=40 and key:match("^%d+%-%d+$")
end
local function savedNames(values,scores,limit)
    local names,count={},0
    for name,value in pairs(values) do
        count=count+1
        assert(count<=(limit or 40) and type(name)=="string" and name~="" and A.clean(name,100)==name)
        if scores then assert(numberIn(value,1,100)) else assert(value==true) end
        names[name]=value
    end
    return names
end
-- Rebuild from permitted fields on login. A damaged entry must not break
-- loot handling or inject data into the history viewer.
local function restoreRoll(e)
    assert(savedKey(e.id) and (e.copy==nil or savedKey(e.copy)))
    assert(numberIn(e.item,1,99999999) and numberIn(e.at,0,1e12))
    assert(e.source=="Master" or e.source=="Bag")
    assert(scopes[e.scope] and A.validRollSeconds(e.seconds) and (outcomes[e.outcome] or delivered[e.outcome]))
    assert(type(e.rounds)=="table" and #e.rounds>=1 and #e.rounds<=A.rollLimit)
    local row={id=e.id,copy=e.copy,item=e.item,title=A.clean(e.title,256),boss=A.clean(e.boss,256),
        source=e.source,scope=e.scope,seconds=e.seconds,at=e.at,rounds={},
        quality=numberIn(e.quality,0,8) and e.quality or nil,slot=numberIn(e.slot,1,999) and e.slot or nil,
        outcome=e.outcome=="Open" and N"Interrupted" or e.outcome}
    if delivered[row.outcome] or row.outcome=="Pending" then
        row.player=A.clean(e.player,100)
        assert(row.player~="")
    end
    for i=1,#e.rounds do
        local w=e.rounds[i]
        assert(numberIn(w.at,0,1e12))
        local window={seats=savedNames(w.seats),scores=savedNames(w.scores,true),
            at=w.at,rejected={},removed=savedNames(w.removed or {},false,80)}
        for n in pairs(window.removed) do assert(window.seats[n] or window.scores[n]) end
        for reason,count in pairs(w.rejected) do
            assert(rejections[reason] and numberIn(count,1,99999))
            window.rejected[reason]=count
        end
        if numberIn(w.omitted,1,99999) then window.omitted=w.omitted end
        row.rounds[i]=window
    end
    return row
end
function A.initRollHistory()
    local saved,rows=A.db.rollHistory,{}
    if type(saved)=="table" then
        for i=math.max(1,#saved-historyLimit+1),#saved do
            local ok,row=pcall(restoreRoll,saved[i])
            if ok then rows[#rows+1]=row end
        end
    end
    A.db.rollHistory=rows
end
local function currentRoll(r)
    if not r or r.host~=A.me or not r.rollNo then return end
    local rows=A.db.rollHistory
    local e=rows and rows[#rows]
    if e and e.outcome=="Open" and e.id==A.rollKey(r.viewId or r.id) then return e end
end
local function copyRoll(d)
    local key=d and A.rollKey(d.id)
    local rows=A.db.rollHistory
    if not key or not rows then return end
    for i=#rows,1,-1 do
        local e=rows[i]
        if e.copy==key and e.item==d.item then return e end
    end
end
function A.rollDelivery(row)
    local e=copyRoll(row)
    if e and delivered[e.outcome] and e.player==row.player then return e end
end
-- The cleared copy can arrive after leadership changes. Remember only
-- that particular in-flight handoff, never the last roll for the item.
local interruptedPickup=setmetatable({},{__mode="k"})
function A.finishRoll(outcome)
    local e=currentRoll(A.active)
    if not e then return end
    e.outcome=outcome
    if A.pending and A.pending.d==A.drop then interruptedPickup[A.pending]=e.id end
end
-- Assignment, confirmed delivery and cancellation are separate events.
-- A held master's copy may be assigned later without another roll. Never
-- revive an abandoned decision just because the same item was reopened.
function A.holdRollDelivery(d)
    local e=copyRoll(d)
    if e and (e==currentRoll(A.active) or e.outcome=="Held" or
        A.pending and e.outcome=="Interrupted" and e.id==interruptedPickup[A.pending]) then
        e.outcome=d.award and N"Pending" or N"Held"
        e.player=d.award and d.award.player
    end
end
function A.cancelRollDelivery(d)
    local e=copyRoll(d)
    if e and (e.outcome=="Pending" or e.outcome=="Held") then e.outcome,e.player=N"Cancelled",nil end
end
function A.deliverRoll(d,award)
    local e=copyRoll(d)
    if e and e.outcome=="Pending" and e.player==award.player then
        e.outcome=(award.response=="Bank" or award.response=="DE") and award.response or N"Delivered"
    end
end
local function logWindow(r)
    local e=currentRoll(r)
    if r.rollNo==1 then
        local prior=copyRoll(A.drop)
        if prior and prior.outcome=="Held" then prior.outcome=N"Closed" end
        local rows=A.db.rollHistory or {}
        A.db.rollHistory=rows
        e={id=A.rollKey(r.viewId or r.id),copy=A.drop and A.rollKey(A.drop.id),item=r.item,title=r.title,source=r.source,
            quality=r.quality,slot=r.lootSlot,boss=r.boss,at=time(),scope=r.rollScope or "open",
            seconds=r.rollSeconds,rounds={},outcome=N"Open"}
        rows[#rows+1]=e
        if #rows>historyLimit then table.remove(rows,1) end
    end
    if not e then return end
    local w={at=time(),seats={},scores={},removed={},rejected={}}
    local count=0
    for n in pairs(r.finalists or r.rollSeats or A.units) do
        w.seats[n]=true
        count=count+1
        if count==40 then break end
    end
    e.rounds[r.rollNo]=w
end
function A.removeRollScore(r,n)
    local e=currentRoll(r)
    local w=e and e.rounds[r.rollNo]
    if w and (w.seats[n] or w.scores[n]) then w.removed[n]=true end
end
local function acceptScore(r,name,score)
    r.scores[name]=score
    local e=currentRoll(r)
    local w=e and e.rounds[r.rollNo]
    if not w then return end
    -- For open rolls, replacements can push the number of different
    -- scorers above raid capacity. Prefer the current roster on overflow.
    local count,old=0,nil
    for n in pairs(w.scores) do
        count=count+1
        if w.removed[n] then old=n end
    end
    if w.scores[name] or count>=40 then
        if w.scores[name] then old=name end
        w.omitted=math.min(99999,(w.omitted or 0)+1)
        if not old then return end
        w.scores[old]=nil
        if not w.seats[old] then w.removed[old]=nil end
    end
    w.scores[name],w.removed[name]=score,nil
end
local function rejectScore(r,reason)
    local e=currentRoll(r)
    local w=e and e.rounds[r.rollNo]
    if not w then return end
    w.rejected[reason]=math.min(99999,(w.rejected[reason] or 0)+1)
    if A.rail and A.rail.tab=="RollResults" then A.invalidate() end
end

local function offset(r) return ((r.rollNo or 1)-1)*100 end
function A.rollCommand(r)
    local base=offset(r)
    return base==0 and "/roll" or "/roll "..(base+1).." "..(base+100)
end
function A.rollTop(r)
    local high,count=0,0
    for _,score in pairs(r.scores) do
        if score>high then high,count=score,1
        elseif score==high then count=count+1 end
    end
    return high,count
end
function A.rollTrail(r,n)
    local past=r.rollPast and r.rollPast[n]
    if not past then return r.scores[n] and tostring(r.scores[n]) end
    return table.concat(past," → ")..(r.scores[n] and " → "..r.scores[n] or "")
end
-- Only the host has the physical copy and the game's current candidate list.
-- Use a fresh scan for each call and result. Never reuse a candidate index.
local function checkCopy(r)
    local d=A.drop
    if not d or d.source~=r.source or d.item~=r.item or r.rollDrop and d~=r.rollDrop then
        return false,L["Loot changed. Review the current copy."]
    end
    if d.source=="Bag" then
        if A.demo then return true end
        if r.rollDrop and d.guid~=r.rollBagGuid then return false,L["Original bag item changed."] end
        return A.checkHeld(d)
    end
    if d.source~="Master" or d.slot~=r.lootSlot or not A.masterCopy(d) then
        return false,L["Loot slot changed or locked. Reopen loot."]
    end
    if A.demo then return true end
    A.scanCandidates(r,d)
    if not r.eligible then return false,L["Wait for the game to confirm this slot."] end
    return true
end
-- Use the authored rows for this exact drop. Ranked lists, even tier 1,
-- do not grant a reserve. One unresolved SR makes a partial list unsafe.
local function reserveNames()
    if not A.freshPriorities() then return nil,L["Import fresh reserves for this raid."] end
    local claims,hard,issue=A.dropClaims(A.drop)
    if issue or A.drop.splitScope~=A.splitScope() then return nil,L["Check the loot list for this raid group."] end
    if hard then return nil,L["Hard reserved. Review the item first."] end
    local names={}
    for _,claim in ipairs(claims) do
        if claim.origin=="LC" then return nil,L["Council pick. Review the item first."] end
        if claim.origin=="SR" then
            local n=A.resolve(claim.name)
            if not n then return nil,L["Unmatched reserve. Check the roster."] end
            names[n]=true
        end
    end
    if not next(names) then return nil,L["No soft reserves for this item."] end
    return names
end
-- Keep identity evidence off the public list and the wire. A confirmation
-- belongs to the exact decision, including replacements under the same name.
local previews=setmetatable({},{__mode="k"})
function A.rollPreview(r,scope,picks)
    local seats,issues,guids={},{},{}
    if not r or r~=A.active or r.host~=A.me or not A.liveHost() or A.pending or
        r.source=="Group" or r.rollNo or r.rolling then
        return seats,issues,L["Check the current decision."]
    end
    if scope=="slot" and r.source~="Master" then return seats,issues,L["Requires a master loot slot."] end
    if scope~=nil and scope~="slot" and scope~="main" and scope~="reserve" and scope~="picked" then
        return seats,issues,L["Unknown roll rule."]
    end
    if scope then
        local ok,why=checkCopy(r)
        if not ok then return seats,issues,why end
    end
    local chosen,loot
    if scope=="reserve" then
        local names,why=reserveNames()
        if why then return seats,issues,why end
        chosen,loot=names,A.db.loot
    elseif scope=="picked" then
        chosen={}
        if type(picks)=="table" then
            for n,guid in pairs(picks) do chosen[n]=guid end
        end
    end
    for n,u in pairs(A.units) do
        local why=scope and A.unavailable(n,r) or nil
        local reply=r.replies[n]
        if not why then
            if scope=="main" and reply~="MS" and reply~="BIS" then why=reply or N"No reply"
            elseif scope=="reserve" then
                if not chosen[n] then why=N"No reserve" elseif reply=="Pass" then why="Pass" end
            elseif scope=="picked" then
                if not chosen[n] then why=N"Not selected"
                elseif chosen[n]~=(A.demo or UnitGUID(u)) then why=N"Player changed" end
            end
        end
        if why then issues[n]=why
        else
            seats[n]=true
            if not A.demo then guids[n]=UnitGUID(u) end
        end
    end
    if not next(seats) then return seats,issues,scope=="picked" and L["Select a player who can roll."] or L["Nobody here can roll."] end
    previews[seats]={round=r,id=r.id,scope=scope,drop=A.drop,bagGuid=A.drop and A.drop.guid,
        guids=guids,picks=scope=="picked" and chosen or nil,loot=loot}
    return seats,issues
end
local function stillCurrent(old,seats)
    local a,b=previews[old],previews[seats]
    if not a or a.round~=b.round or a.id~=b.id or a.scope~=b.scope or a.drop~=b.drop
        or a.bagGuid~=b.bagGuid or a.loot~=b.loot then return false end
    for n in pairs(old) do if not seats[n] then return false end end
    for n in pairs(seats) do if not old[n] or a.guids[n]~=b.guids[n] then return false end end
    return true
end
function A.rollAllowed(r,n)
    return (not r.rollScope or r.rollSeats[n]==true) and (not r.finalists or r.finalists[n]==true)
end
local function liveSeat(r,n)
    if not r.rollScope then return true end
    if not A.liveMember(n) then return false end
    if r.host~=A.me then return true end
    return (A.demo or r.rollGuids[n]==UnitGUID(A.units[n])) and checkCopy(r) and not A.unavailable(n,r)
end
local function rollBlock(r,n)
    if not r or r.source=="Group" or not r.rollClock then return N"Unavailable" end
    if not r.rolling or GetTime()>=r.rollClock.deadline then return N"Late" end
    if not A.rollAllowed(r,n) then return N"Not eligible" end
    if r.scores[n] then return N"Duplicate" end
    if A.pending or not liveSeat(r,n) then return N"Unavailable" end
end
function A.captureRoll(text)
    local r=A.active
    if not r or r.host~=A.me or not r.rollClock or not A.host() or not RANDOM_ROLL_RESULT or type(text)~="string" then return end
    rollPattern(RANDOM_ROLL_RESULT)
    if not pattern then return end
    local fields={}
    for i,v in ipairs({A.safe.grammar(text):match(pattern)}) do fields[order[i]]=v end
    local result,low,high=tonumber(fields[2]),tonumber(fields[3]),tonumber(fields[4])
    local base=offset(r)
    if not result or not low or not high or result<low or result>high then return end
    local name=A.safe.named(fields[1])
    local unit=name and A.units[name]
    if not unit or A.unitName(unit)~=name or not A.liveHost() then return end
    if low~=base+1 or high~=base+100 then
        if r.rolling then rejectScore(r,N"Wrong range") end
        return
    end
    local why=rollBlock(r,name)
    if why then return rejectScore(r,why) end
    local guid=UnitGUID(unit)
    if not guid or r.rollGuids[name] and r.rollGuids[name]~=guid then
        return rejectScore(r,"Unavailable")
    end
    r.rollGuids[name]=guid
    acceptScore(r,name,result-base)
    A.publish()
end
-- A newer snapshot must not restart a peer's clock. Also close the local
-- window if the host's final packet goes missing.
function A.armRoll(r,previous)
    if not r or not r.rolling then return end
    if previous and (previous.viewId or previous.id)==(r.viewId or r.id)
        and previous.rollNo==r.rollNo and previous.rollClock then
        r.rollClock=previous.rollClock
        if GetTime()>=r.rollClock.deadline then r.rolling=nil end
        return
    end
    local seconds=r.rollSeconds or 30
    local left=r.host==A.me and seconds or r.rollEnd and math.min(seconds,r.rollEnd-GetServerTime()) or seconds
    local clock={deadline=GetTime()+left}
    r.rollClock=clock
    if left<=0 then r.rolling=nil return end
    C_Timer.After(left,function()
        local current=A.active
        if not current or current.rollClock~=clock or not current.rolling then return end
        current.rolling,current.rollEnd=nil,nil
        if current.host==A.me and A.liveHost() then A.publish() else A.syncChanged("round") end
    end)
end
function A.startRolls(expected,scope,preview,seconds)
    local r=A.active
    if not r or expected and r~=expected or A.pending or not A.liveHost() or r.host~=A.me or
        r.source=="Group" or r.rolling or (r.rollNo or 0)>=A.rollLimit then return end
    local high,count=A.rollTop(r)
    if count==1 then return end
    if seconds==nil then seconds=r.rollSeconds or 30 end
    if not A.validRollSeconds(seconds) or r.rollNo and seconds~=(r.rollSeconds or 30) then return end
    if r.rollNo then
        if preview or scope~=nil and scope~=r.rollScope then return end
        if r.rollScope then
            local ok,why=checkCopy(r)
            if not ok then A.notice(why) return end
            if not next(r.rollSeats) then A.notice(L["Nobody is left who can roll."]) return end
            for n in pairs(r.finalists or r.rollSeats) do
                if (count==0 or r.scores[n]==high) and (A.unavailable(n,r) or
                    not A.demo and UnitGUID(A.units[n])~=r.rollGuids[n]) then
                    A.notice(L["Some players can no longer roll. Check the list."])
                    return
                end
            end
        end
    elseif scope~=nil or preview then
        local prior=previews[preview]
        local seats,_,why=A.rollPreview(r,scope,prior and prior.picks)
        if why then A.notice(why) return end
        if preview and not stillCurrent(preview,seats) then
            A.notice(L["Players changed. Review the roll again."])
            return
        end
        if scope then
            r.rollScope,r.rollSeats,r.rollGuids=scope,seats,previews[seats].guids
            previews[seats]=nil
            r.rollDrop,r.rollBagGuid=A.drop,A.drop.guid
        end
    end
    if count>1 then
        local finalists={}
        local ahead=A.plus.ahead(r)
        if ahead and #ahead==1 then return end
        for n,score in pairs(r.scores) do
            if score==high and (not ahead or ahead[n]) then
                local u=A.units[n]
                if not A.demo and (not u or A.unitName(u)~=n or UnitGUID(u)~=r.rollGuids[n]) then
                    A.notice(L["Roster changed. Check the tied players first."])
                    return
                end
                finalists[n]=true
            end
        end
        r.rollPast=r.rollPast or {}
        for n,score in pairs(r.scores) do
            local past=r.rollPast[n] or {}
            past[#past+1]=score
            r.rollPast[n]=past
        end
        r.finalists,r.scores=finalists,{}
    elseif r.finalists and not next(r.finalists) then return end
    r.councilSeconds,r.councilEnd=nil,nil
    r.rollGuids=r.rollGuids or {}
    r.rollNo=(r.rollNo or 0)+1
    r.rolling,r.rollSeconds,r.rollEnd=true,seconds,GetServerTime()+seconds
    A.armRoll(r)
    logWindow(r)
    A.publish()
    local label=r.finalists and L["Tied players only"] or r.rollScope=="main" and L["MS + BIS only"] or
        r.rollScope=="slot" and L["Only players who can loot it"] or r.rollScope and N"Selected roll" or L["First roll per player"]
    A.notice(label.."    /    "..A.rollCommand(r).."    /    "..L["Scores shown as 1–100"],r.rollClock)
    return true
end
function A.rollSent(r) return A.sentRoll==r.id..":"..(r.rollNo or 1) end
function A.tieRoll(expected)
    local r=A.active
    if rollBlock(r,A.me) or expected and r.rollClock~=expected or A.rollSent(r) or not A.liveController(r.host) then return end
    if r.hostGuid and UnitGUID(A.units[r.host])~=r.hostGuid then return end
    local base=offset(r)
    if A.demo then acceptScore(r,A.me,math.random(1,100))
    elseif RandomRoll then RandomRoll(base+1,base+100)
    else A.notice(L("Use {1} in chat.",A.rollCommand(r))) return end
    A.sentRoll=r.id..":"..(r.rollNo or 1)
    A.refresh()
end
