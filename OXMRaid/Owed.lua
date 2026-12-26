local _,A=...
local L=A.L
-- Items a player has won but not received yet. The holder of a copy whispers
-- the winner a full list of what is still owed, so a correction, a handover or
-- a cancelled award is simply a newer list without that item. The winner keeps
-- the list across /reload, and it runs out by itself.
local UnitGUID,UnitIsConnected=A.safe.UnitGUID,A.safe.UnitIsConnected
local O={}
A.owed=O
-- One message holds six items. Ended ones stay on the page for ten minutes.
local perHolder,maxHolders,maxSeen,grace,keep=6,5,30,600,86400
local none,unknown=0,1 -- Instead of an end time: no limit, not readable yet.
local retry={6,20,60}
local sent,nextRead,ran,waits={},{},{},{}
local timer
local function combat() return InCombatLockdown~=nil and InCombatLockdown() end
local function whole(v,low,high) return type(v)=="number" and v>=low and v<=high and v%1==0 end
local function checksum(guid,rev,total,body) return A.wire.hash(guid.."/"..rev.."/"..total.."/"..body) end
local function soon(delay)
    local at=GetTime()+delay
    if timer and timer.at<=at then return end
    local t={at=at}
    timer=t
    C_Timer.After(delay,function() if timer==t then timer=nil O.check() end end)
end
function O.changed() soon(.5) end
local function repaint()
    if A.rail and A.rail.tab=="Tonight" then A.invalidate() end
end

-- Holder ------------------------------------------------------------------
-- Bank and disenchant copies belong to nobody, so there is no winner to tell.
local function owes(d)
    local a=type(d)=="table" and d.award
    return a and d.source=="Bag" and d.guid and type(a.player)=="string" and a.player~=A.me
        and a.response~="Bank" and a.response~="DE" and not d.partner and not d.tradeConflict
end
-- The game rounds its text to minutes. Small steps are not a change.
local function setEnd(d,at)
    if d.tradeEnds and d.tradeEnds>none and math.abs(d.tradeEnds-at)<=90 then return end
    d.tradeEnds=at
    return true
end
-- The reminders already read the same timers. Nobody has to read them twice.
function O.noteEnd(guid,seconds)
    if A.demo or not seconds then return end
    for _,d in pairs(A.db.held) do
        if d.guid==guid and owes(d) then
            nextRead[guid]=GetTime()+300
            if setEnd(d,GetServerTime()+seconds) then O.changed() end
        end
    end
end
local function readEnd(d)
    nextRead[d.guid]=GetTime()+20
    local slot,partial=A.locateHeld(d)
    if not slot or partial or slot.locked then return end
    local duration,block=A.tradeWindow(slot)
    local seconds=A.tradeSeconds(duration)
    local now=GetServerTime()
    if seconds then setEnd(d,now+seconds)
    elseif not duration and not block then d.tradeEnds=none
    elseif block and d.tradeEnds and d.tradeEnds>none and d.tradeEnds-now<=120 then d.tradeEnds=math.min(d.tradeEnds,now)
    else return end
    -- Near the end the game decides, otherwise the clock is good enough.
    if d.tradeEnds==none or d.tradeEnds-now>120 or d.tradeEnds<=now then nextRead[d.guid]=GetTime()+300 end
end
-- True while more timers wait. A few at a time, never during a fight.
local function readEnds()
    if combat() or A.tradeOpen() then return false end
    local n=0
    for _,d in pairs(A.db.held) do
        if owes(d) and (nextRead[d.guid] or 0)<=GetTime() then
            if n==3 then return true end
            n=n+1
            readEnd(d)
        end
    end
    return false
end
local function lists()
    local now,all=GetServerTime(),{}
    for _,d in pairs(A.db.held) do
        if owes(d) and whole(d.item,1,99999999) then
            local ends=d.tradeEnds or unknown
            local over=ends>unknown and ends<=now
            if not over or now-ends<grace then
                local list=all[d.award.player] or {}
                all[d.award.player]=list
                list[#list+1]={item=d.item,quality=whole(d.quality,0,8) and d.quality or 9,key=A.wire.hash(tostring(d.id)),
                    ends=ends,over=over,guid=d.award.recipientGUID}
            end
        end
    end
    return all
end
local function pack(list)
    table.sort(list,function(a,b)
        local x,y=a.ends>unknown and a.ends or math.huge,b.ends>unknown and b.ends or math.huge
        if x~=y then return x<y end
        return a.key<b.key
    end)
    local body,over="",""
    for i=1,math.min(perHolder,#list) do
        local e=list[i]
        body=body..e.item.."."..e.quality.."."..e.key.."."..e.ends..";"
        over=over..(e.over and "x" or "-")
    end
    return body,math.min(99,#list),over
end
local function transmit(name,guid,s)
    if not s.msg then
        local rev=A.wire.revision()
        s.rev,s.msg=rev,("owed:%.0f:%d:%.0f:%s"):format(rev,s.total,checksum(guid,("%.0f"):format(rev),s.total,s.body),s.body)
    end
    s.tries=s.tries+1
    s.next=GetTime()+retry[s.tries]
    -- A place in the queue belongs to a player, not to a raid seat that moves.
    if not s.lane then
        local used={}
        for _,other in pairs(sent) do if other.lane then used[other.lane]=true end end
        for i=1,40 do if not used[i] then s.lane=i break end end
    end
    if not s.lane then return end
    A.wire.send("owed"..s.lane,{target=name,msg=s.msg,quiet=true,valid=function()
        return sent[guid]==s and not s.acked and A.liveMember(name) and UnitGUID(A.units[name])==guid
    end})
end
local function deliver()
    local told=A.db.owedTo
    local all,here,now=lists(),{},GetServerTime()
    local wait
    for name,unit in pairs(A.units) do
        local guid=name~=A.me and A.liveMember(name) and UnitGUID(unit)
        if guid then
            here[guid]=true
            local list={}
            -- The same name on another character is somebody else.
            for _,e in ipairs(all[name] or {}) do if not e.guid or e.guid==guid then list[#list+1]=e end end
            if #list>0 or told[guid] then
                local body,total,over=pack(list)
                local digest=total..":"..body..over
                local s=sent[guid]
                if not s or s.digest~=digest then
                    s={digest=digest,body=body,total=total,tries=0,next=0,lane=s and s.lane}
                    sent[guid]=s
                end
                if total>0 then told[guid]=now end
                if not s.acked then
                    if UnitIsConnected and _G.UnitIsConnected and not UnitIsConnected(unit) then s.tries,s.next=0,0
                    elseif s.tries<#retry then
                        if s.next<=GetTime() then transmit(name,guid,s) end
                        wait=math.min(wait or math.huge,s.next-GetTime())
                    end
                end
            end
        end
    end
    for guid in pairs(sent) do if not here[guid] or not told[guid] then sent[guid]=nil end end
    for guid,at in pairs(told) do if now-at>keep then told[guid]=nil end end
    return wait
end
function O.receipt(sender,msg)
    local rev=msg:match("^owedok:(%d+)$")
    local guid=UnitGUID(A.units[sender])
    local s=guid and sent[guid]
    if not s or not s.rev or rev~=("%.0f"):format(s.rev) then return end
    s.acked=GetTime()
    if s.total==0 then A.db.owedTo[guid]=nil end
end
-- Every login, /reload and /oxr sync greets the group. No extra request needed.
function O.hello(sender)
    local guid=UnitGUID(A.units[sender])
    local s=guid and sent[guid]
    if s and (not s.acked or GetTime()-s.acked>20) then s.acked,s.tries,s.next=nil,0,0 end
    if s then soon(1) end
end

-- Winner ------------------------------------------------------------------
-- Votes this player saw. Someone who passed on master loot may still hold
-- copies from them.
function O.ran(sender,item)
    local guid=A.units[sender] and UnitGUID(A.units[sender])
    if not guid or not item then return end
    ran[guid]=ran[guid] or {}
    ran[guid][item]=true
end
local function parse(body,count)
    local items,keys,limit={},{},GetServerTime()+keep
    for i=1,count do
        local item,quality,key,ends,pos=body:match("^(%d+)%.(%d)%.(%d+)%.(%d+);()")
        if not item or #item>8 or #key>10 or #ends>10 then return end
        item,quality,ends=tonumber(item),tonumber(quality),tonumber(ends)
        if item<1 or ends>limit or keys[key] then return end
        keys[key]=true
        items[i]={item=item,quality=quality~=9 and quality or nil,key=key,ends=ends}
        body=body:sub(pos)
    end
    if body=="" then return items end
end
local function room(book)
    local n,oldest=0,nil
    for guid,f in pairs(book) do
        n=n+1
        if #f.items==0 and (not oldest or f.at<book[oldest].at) then oldest=guid end
    end
    if n<maxHolders then return true end
    if oldest then book[oldest]=nil return true end
end
function O.receive(sender,msg)
    local rev,total,check,body=msg:match("^owed:(%d+):(%d+):(%d+):([%d%.;]*)$")
    if not rev or #rev>15 or #total>2 or #check>10 then return end
    local guid,book=UnitGUID(A.units[sender]),A.db.owed
    if not guid or tonumber(check)~=checksum(A.guid,rev,tonumber(total),body) then return end
    local n=tonumber(rev)
    -- A number far ahead would lock out everything that follows.
    if n<1 or n>(GetServerTime()+600)*1000 then return end
    local items=parse(body,math.min(perHolder,tonumber(total)))
    if not items then return end
    local from=book[guid]
    if from and n<from.rev then return end
    local old,seen={},{}
    for _,e in ipairs(from and from.items or {}) do old[e.key]=e end
    for _,key in ipairs(from and from.seen or {}) do seen[key]=true end
    if not A.liveController(sender) then
        local known={}
        for _,e in ipairs(items) do
            if old[e.key] and old[e.key].item==e.item or ran[guid] and ran[guid][e.item] then known[#known+1]=e end
        end
        if #known<#items then total=#known end
        if not from and #known==0 then return end
        items=known
    end
    if not from or n>from.rev then
        if not from then
            if not room(book) then return end
            from={seen={}}
            book[guid]=from
        end
        for _,e in ipairs(items) do
            local prior=old[e.key]
            e.at=prior and prior.at or GetServerTime()
            e.told=prior and prior.told or seen[e.key] or nil
            e.warned=prior and prior.warned or 0
        end
        from.name,from.rev,from.at,from.items,from.more=sender,n,GetServerTime(),items,math.max(0,tonumber(total)-#items)
        repaint()
        soon(.2)
    end
    A.wire.send("owedok",{target=sender,msg="owedok:"..rev,quiet=true,valid=function()
        return A.liveMember(sender) and UnitGUID(A.units[sender])==guid
    end})
end
local function prune()
    local now,changed=GetServerTime(),false
    for guid,f in pairs(A.db.owed) do
        for i=#f.items,1,-1 do
            local ends=f.items[i].ends
            if ends>unknown and now-ends>=grace then table.remove(f.items,i) changed=true end
        end
        if now-f.at>keep then A.db.owed[guid]=nil changed=true end
    end
    return changed
end
-- "here", "offline" or "away". Only the same character counts.
local function state(guid,name)
    local unit=A.units[name]
    if not unit or UnitGUID(unit)~=guid or not IsInGroup() then return "away" end
    return _G.UnitIsConnected and not UnitIsConnected(unit) and "offline" or "here"
end
function O.rows()
    local rows,now={},GetServerTime()
    if A.demo or type(A.db.owed)~="table" then return rows,0 end
    local more=0
    for guid,f in pairs(A.db.owed) do
        if #f.items>0 then more=more+f.more end
        for _,e in ipairs(f.items) do
            local left=e.ends>unknown and e.ends-now or nil
            if not left or left>-grace then
                rows[#rows+1]={item=e.item,quality=e.quality,key=e.key,entry=e,from=f.name,guid=guid,left=left,
                    free=e.ends==none,over=left~=nil and left<=0,state=state(guid,f.name)}
            end
        end
    end
    table.sort(rows,function(a,b)
        local x,y=a.left or math.huge,b.left or math.huge
        if a.over~=b.over then return b.over end
        if x~=y then return x<y end
        return a.key<b.key
    end)
    return rows,more
end
-- first: at the start of a sentence.
function O.length(seconds,first)
    local m=math.floor(seconds/60)
    if m<1 then return L[first and "Under 1 min" or "under 1 min"] end
    if m<60 then return L("{1} min",m) end
    return L(m%60>0 and "{1} h {2} min" or "{1} h",math.floor(m/60),m%60)
end
function O.where(r)
    if r.state=="offline" then return L("{1} is offline right now.",r.from) end
    if r.state=="away" then return L("{1} is not in your group right now.",r.from) end
end
function O.tip(r)
    local text=r.over and L("The time to trade this is over. Ask {1} about it.",r.from)
        or L("{1} has it for you.",r.from)..(r.left and " "..L("{1} left to trade.",O.length(r.left,true)) or r.free and " "..L["There is no time limit."] or "")
    local where=O.where(r)
    if where then text=text.."\n"..where end
    if not r.over and r.state=="here" then text=text.."\n"..L["Click to trade, or to whisper from further away."] end
    return text
end
-- Trading and whispering are up to the game. Say so when it refuses.
function O.open(r)
    local name=A.itemName(r.item)
    if r.over then return A.notice(L("The time to trade {1} is over. Ask {2} about it.",name,r.from)) end
    if r.state=="offline" then return A.notice(O.where(r).." "..L["You can trade once they are back."]) end
    if combat() then return A.notice(L("You cannot trade during a fight. {1} has {2}.",r.from,name)) end
    local unit=r.state=="here" and A.units[r.from]
    if unit and TradeFrame and TradeFrame.IsShown and TradeFrame:IsShown() then return A.notice(L["Finish the open trade first."]) end
    if unit and InitiateTrade and CheckInteractDistance then
        local ok,close=pcall(CheckInteractDistance,unit,2)
        if ok and A.safe.plain(close) and pcall(InitiateTrade,unit) then
            return A.notice(L("Asked {1} to trade. They have {2}.",r.from,name))
        end
    end
    local tell=ChatFrameUtil and ChatFrameUtil.SendTell or ChatFrame_SendTell
    local locked=C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()
    if tell and not locked and pcall(tell,r.from) then
        return A.notice((O.where(r) or L("{1} is too far away to trade.",r.from)).." "..L["Write them a whisper."])
    end
    A.notice((O.where(r) or L("{1} has {2}.",r.from,name)).." "..L["Go to them and open a trade."])
end
-- Names load late after a login. A number helps nobody, so wait a little.
local function named(e)
    local name=A.itemName(e.item)
    if name~=L("Item {1}",e.item) or (waits[e.key] or 0)>=5 then return name end
    waits[e.key]=(waits[e.key] or 0)+1
end
local function show(text,r)
    local get=C_Item and C_Item.GetItemIconByID or GetItemIcon
    local icon=A.safe.plain(get and get(r.item))
    if A.toast(text,{icon=type(icon)=="number" and icon or "handshake",color=A.W.itemColor(r.item,r.quality),
        seconds=12,onClick=function() A.show("Tonight") end}) then return end
    print("|cffffad44OXM|r  "..text.."  /oxr tonight")
end
local function tier(left) return left and (left<=600 and 2 or left<=1800 and 1) or 0 end
-- Returns true when something has to wait a moment.
local function announce()
    if combat() then return end
    local fresh,due,names,wait={},{},{},false
    for _,r in ipairs((O.rows())) do
        local e=r.entry
        if not r.over then
            if not e.told then
                local name=named(e)
                if not name or e.ends==unknown and GetServerTime()-e.at<8 then wait=true
                else names[r],fresh[#fresh+1]=name,r end
            elseif A.db.tradeAlerts and tier(r.left)>e.warned then
                names[r],due[#due+1]=A.itemName(e.item),r
            end
        end
    end
    -- One message per holder, however many items a boss left behind.
    local first={}
    for _,r in ipairs(fresh) do
        local e,g=r.entry,first[r.guid]
        if g then g.n=g.n+1 else g={r=r,n=1} first[r.guid]=g first[#first+1]=g end
        e.told,e.warned=true,math.max(e.warned,tier(r.left))
        local seen=A.db.owed[r.guid].seen
        seen[#seen+1]=e.key
        while #seen>maxSeen do table.remove(seen,1) end
    end
    for _,g in ipairs(first) do
        local r=g.r
        local left=r.left and O.length(r.left)
        show(g.n>1 and L(left and "{1} and {2} more are yours. {3} has them, {4} left to trade." or "{1} and {2} more are yours. {3} has them.",names[r],g.n-1,r.from,left)
            or L(left and "{1} is yours. {2} has it, {3} left to trade." or "{1} is yours. {2} has it.",names[r],r.from,left),r)
    end
    if due[1] then
        for _,r in ipairs(due) do r.entry.warned=tier(r.left) end
        local r=due[1]
        local where=O.where(r)
        show(L("{1} left to get {2} from {3}.",O.length(r.left,true),names[r],r.from)
            ..(#due>1 and " "..L("{1} more {1|item is|items are} waiting.",#due-1) or "")..(where and " "..where or ""),r)
    end
    return wait
end

function O.check()
    if A.demo or not A.me or not A.guid or type(A.db.owed)~="table" then return end
    local wait
    if IsInGroup() then
        if readEnds() then return soon(.15) end
        wait=deliver()
    end
    if prune() then repaint() end
    if announce() then wait=math.min(wait or 20,1) end
    local busy=next(A.db.owedTo)
    for _,f in pairs(A.db.owed) do if #f.items>0 then busy=true repaint() break end end
    if not busy then for _,d in pairs(A.db.held) do busy=busy or owes(d) end end
    if busy then soon(math.max(.5,math.min(wait or 20,20))) end
end
-- A damaged save costs the list, never the addon.
function O.init()
    local clean,now,n={},GetServerTime(),0
    for guid,f in pairs(type(A.db.owed)=="table" and A.db.owed or {}) do
        if type(guid)=="string" and type(f)=="table" and type(f.name)=="string" and whole(f.rev,1,(now+600)*1000)
            and whole(f.at,1,now+600) and type(f.items)=="table" and n<maxHolders then
            local items,seen={},{}
            for _,e in ipairs(f.items) do
                if #items<perHolder and type(e)=="table" and whole(e.item,1,99999999) and type(e.key)=="string" and whole(e.ends,0,now+keep)
                    and (e.quality==nil or whole(e.quality,0,8)) then
                    items[#items+1]={item=e.item,quality=e.quality,key=e.key,ends=e.ends,told=e.told==true or nil,
                        warned=whole(e.warned,0,2) and e.warned or 0,at=whole(e.at,1,now) and e.at or now}
                end
            end
            for _,key in ipairs(type(f.seen)=="table" and f.seen or {}) do
                if type(key)=="string" and #seen<maxSeen then seen[#seen+1]=key end
            end
            clean[guid],n={name=f.name,rev=f.rev,at=f.at,items=items,seen=seen,more=whole(f.more,0,99) and f.more or 0},n+1
        end
    end
    local told={}
    for guid,at in pairs(type(A.db.owedTo)=="table" and A.db.owedTo or {}) do
        if type(guid)=="string" and whole(at,1,now+600) then told[guid]=at end
    end
    A.db.owed,A.db.owedTo=clean,told
    sent,nextRead,ran,waits,timer={},{},{},{},nil
    -- Bags, names and the group arrive a moment after the login.
    soon(4)
end
