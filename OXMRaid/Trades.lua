local _,A=...
local N=A.N
local L=A.L
local UnitGUID=A.safe.UnitGUID
local trade
local revision=0
local function partner()
    local name=A.unitName("NPC")
    if name and name~="" then return name,UnitGUID("NPC") end
    local label=TradeFrameRecipientNameText
    if label and label.GetText then
        local text=label:GetText()
        if text then return (A.resolve((text:gsub("%s*%(%*%)$","")))) end
    end
end
local function refreshPartner(t,name,guid)
    if guid=="" then guid=nil end
    -- Keep the first known ID even when a later update has only a name.
    -- A conflicting observation invalidates this entire open window.
    if trade==t and ((name and name~=t.who) or guid~=t.whoGUID) then
        revision=revision+1
        A.invalidate()
    end
    t.whoGUID=guid
    if not name then return end
    if (t.who and name~=t.who) or (guid and t.firstGUID and guid~=t.firstGUID) then
        t.partnerChanged=true
    end
    t.firstGUID=t.firstGUID or guid
    t.who=name
end
local function identified(t,award)
    return t.whoGUID and t.whoGUID==award.recipientGUID and not t.partnerChanged
end

-- One bag traversal for the entire manifest, even with multiple recipients.
-- An item with an unreadable GUID must not be mistaken for an outgoing copy.
local function scan(wanted,returnsOnly)
    local found,unknown={},{}
    if A.demo or not C_Container or not C_Container.GetContainerNumSlots or not C_Container.GetContainerItemInfo
        or not C_Item or not C_Item.GetItemGUID or not ItemLocation then return found,wanted end
    for b=0,NUM_BAG_SLOTS or 4 do
        for s=1,C_Container.GetContainerNumSlots(b) do
            local info,id
            if returnsOnly and C_Container.GetContainerItemID then
                -- Only a positive match matters. Avoid full records for
                -- unrelated slots on each bag update.
                id=C_Container.GetContainerItemID(b,s)
            else
                info=C_Container.GetContainerItemInfo(b,s)
                id=info and info.itemID
            end
            if id and wanted[id] then
                local g=A.bagGUID(b,s)
                if type(g)~="string" or g=="" or found[g] then unknown[id]=true
                elseif returnsOnly then found[g]={item=id}
                else
                    found[g]={bag=b,slot=s,item=id,link=info.hyperlink,bound=info.isBound,
                        locked=info.isLocked or info.stackCount~=1}
                end
            elseif not id and not returnsOnly then
                -- An unloaded slot is not evidence that a copy left the bag.
                local partial,occupied=A.partialBagSlot(b,s,info)
                if partial and wanted[partial] then unknown[partial]=true
                elseif occupied then
                    for item in pairs(wanted) do unknown[item]=true end
                end
            end
        end
    end
    return found,unknown
end
-- The original transfer cannot prove delivery once its GUID is back in
-- our inventory. Preserve the first partner even if the copy leaves again.
local function returned(d,slot)
    if not d.partner or not d.award or not slot or slot.item~=d.item then return end
    d.returnedFrom,d.partner=d.returnedFrom or d.partner,nil
    A.owed.changed()
    return true
end
function A.checkReturns(found)
    if A.demo then return end
    local wanted
    if not found then
        for _,d in pairs(A.db.held) do
            if d.partner and d.guid and d.award then
                wanted=wanted or {}
                wanted[d.item]=true
            end
        end
        if not wanted then return end
        found=scan(wanted,true)
    end
    local changed
    for _,d in pairs(A.db.held) do
        if returned(d,found[d.guid]) then changed=true end
    end
    if changed then
        A.refreshPriorities()
        A.notice(L["Traded item back in bags. Open Trades and check the return."])
        A.invalidate()
    end
end
function A.locateHeld(d)
    local items,unknown=scan({[d.item]=true})
    if d.partner and A.db.held[d.id]==d then A.checkReturns(items) end
    return items[d.guid],unknown[d.item]
end
function A.inTrade(d)
    return trade and trade.before[d.guid]~=nil
end
function A.tradeOpen() return trade~=nil end
function A.removeMissing(d)
    if A.demo or d.source~="Bag" or A.db.held[d.id]~=d or d.award or A.drop==d or (trade and trade.copies[d.item]) then
        return false,L["Check the item in Loot before removing it."]
    end
    local item,unknown=A.locateHeld(d)
    if item or unknown then return false,L["Bag changed. Check the original copy."] end
    A.cancelRollDelivery(d)
    A.dequeueBagVote(d)
    A.db.held[d.id]=nil
    return true,L["Missing entry removed. History unchanged."]
end
function A.checkHeld(d,recipient)
    if A.db.held[d.id]~=d or d.award then return false,L["Check the item in Loot before awarding it."] end
    if trade and trade.copies[d.item] then return false,L["Finish the current trade first."] end
    local item,unknown=A.locateHeld(d)
    if unknown then return false,L["Bag data incomplete. Wait for the item to load."] end
    if not item then return false,L["Original bag item missing."] end
    if item.locked or not item.link or A.itemSuffix(item.link)~=A.itemSuffix(d.link) then
        return false,L["Bag item locked or changed. Check the original copy."]
    end
    if recipient and recipient~=A.me then
        local _,block=A.tradeWindow(item)
        if block then return false,L("{1}. Check in game or keep this copy.",block) end
        if A.bagGUID(item.bag,item.slot)~=d.guid then return false,L["Bag changed. Check the original copy."] end
    end
    return true,nil,item
end

-- Keep the game's own localized duration. No assumed lifetime, no wall-clock
-- countdown when the character is offline, no inference of trade eligibility.
local function plain(s)
    return (s:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("%s+"," "):match("^%s*(.-)%s*$"))
end
local function timerText(text)
    if not text then return end
    local format=plain(BIND_TRADE_TIME_REMAINING)
    local before,after=format:match("^(.-)%%1%$s(.*)$")
    if not before then before,after=format:match("^(.-)%%s(.*)$") end
    if not before or before..after=="" then return end
    local line=plain(text)
    if line:sub(1,#before)~=before or (#after>0 and line:sub(-#after)~=after) then return end
    local duration=line:sub(#before+1,#line-#after)
    if #duration>0 and #duration<=64 and duration:find("[1-9]") then return A.clean(duration,64) end
end
local tip
local function readTimer(b,s)
    if C_TooltipInfo and C_TooltipInfo.GetBagItem then
        local data=C_TooltipInfo.GetBagItem(b,s)
        for _,line in ipairs(data and data.lines or {}) do
            local value=timerText(line.leftText)
            if value then return value end
        end
        return
    end
    if not tip then tip=CreateFrame("GameTooltip","OXMRaidTradeScan",UIParent,"GameTooltipTemplate") end
    tip:SetOwner(UIParent,"ANCHOR_NONE")
    tip:ClearLines()
    tip:SetBagItem(b,s)
    for i=1,tip:NumLines() do
        local label=_G["OXMRaidTradeScanTextLeft"..i]
        local value=label and timerText(label:GetText())
        if value then return value end
    end
end
function A.tradeTimer(slot)
    if not slot or not BIND_TRADE_TIME_REMAINING or (InCombatLockdown and InCombatLockdown()) then return end
    local ok,value=pcall(readTimer,slot.bag,slot.slot)
    if tip and tip.Hide then tip:Hide() end
    if ok then return value end
end

-- A positive binding signal wins over a conflicting negative one. A timer
-- indicates a window only, never eligibility for a particular recipient.
local function locationBound(slot)
    return C_Item.IsBound(ItemLocation:CreateFromBagAndSlot(slot.bag,slot.slot))
end
function A.tradeWindow(slot)
    local duration=A.tradeTimer(slot)
    if duration then return duration end
    local bound=slot.bound
    if bound~=true and C_Item and C_Item.IsBound and ItemLocation then
        local ok,value=pcall(locationBound,slot)
        if ok and type(value)=="boolean" then bound=value end
    end
    if bound==true then return nil,L["Bound, no timer"] end
    if bound~=false then return nil,L["Binding unknown"] end
end

-- Held copies outlive a corpse window. Keep this order outside the loot
-- sweep, saved drops and published round. A new window or ballot retires
-- the picker token, while a different group retires the order as well.
local order,owner,plan={},nil,nil
local tradeVisible
local function resetBagVotes()
    order,owner,plan={},nil,nil
    A.sheets.clear(true)
end
function A.checkBagVoteRoster()
    if owner and owner~=A.councilRoster() then resetBagVotes() end
end
function A.suspendBagVotes()
    plan=nil
end
function A.dequeueBagVote(drop)
    plan=nil
    for i,entry in ipairs(order) do
        if entry.drop==drop then
            table.remove(order,i)
            A.sheets.retire(drop)
            return true
        end
    end
    return false
end
local function held(d)
    return d and d.source=="Bag" and not d.award and A.db.held[d.id]==d
end
local function capture(d)
    return {drop=d,id=d.id,guid=d.guid,item=d.item,link=d.link,quality=d.quality}
end
local function unchanged(entry)
    local d=entry.drop
    return held(d) and d.id==entry.id and d.guid==entry.guid and d.item==entry.item
        and d.link==entry.link and d.quality==entry.quality
end
function A.bagVotePlan(round)
    local roster=A.councilRoster()
    if owner and owner~=roster then resetBagVotes() end
    local active,d=A.active,A.drop
    if not roster or A.demo or A.window or A.pending or A.recovery or A.checkingVote or tradeVisible or A.tradeOpen()
        or A.checkingRules() or A.loadingCouncil or A.councilReview or (A.hostRules and A.hostRules.review)
        or (not active and d) or (active and (active.host~=A.me or active.source~="Bag"
            or active.bagRoster~=roster or not held(d) or d.item~=active.item)) then
        plan=nil
        return
    end
    if plan and (plan.round~=active or (plan.current and (plan.current.drop~=d or not unchanged(plan.current)))) then
        plan=nil
    end
    -- WoW suppresses binding timers during combat. Pause the existing
    -- picker without treating every bound item as expired.
    if round~=active or (InCombatLockdown and InCombatLockdown()) then return end
    for _,other in pairs(A.db.held) do
        if other~=d and held(other) then
            owner=roster
            plan=plan or {token={},round=round,current=d and capture(d),copies={}}
            return plan.token
        end
    end
    plan=nil
    order={}
    A.sheets.clear(true)
end
-- A cheap display hint for the live ballot. Never inspect tooltips on
-- every incoming vote. The picker and all mutations use a fresh scan.
function A.hasBagVotes(token,round)
    return #order>0 and token~=nil and token==A.bagVotePlan(round)
end
local function inspectBagVote(row,unknown,duplicates)
    local d,slot=row.drop,row.location
    if not unchanged(plan.copies[d]) or type(d.guid)~="string" or d.guid=="" or duplicates[d.guid]
        or d.partner or d.returnedFrom or d.tradeConflict or d.receipt or d.roll or d.slot then return N"Check copy" end
    if unknown[d.item] then return N"Check bags" end
    if not slot then return N"Missing" end
    if slot.locked then return N"Locked" end
    if slot.item~=d.item or not slot.link or not d.link or tonumber(slot.link:match("item:(%d+)"))~=d.item
        or tonumber(d.link:match("item:(%d+)"))~=d.item or A.itemSuffix(slot.link)~=A.itemSuffix(d.link) then
        return N"Changed"
    end
    local duration,block=A.tradeWindow(slot)
    if A.bagGUID(slot.bag,slot.slot)~=d.guid then return N"Changed" end
    row.duration=duration
    return block
end
function A.bagVoteRows(token,round)
    if not token or token~=A.bagVotePlan(round) then return {},{} end
    local rows,wanted,seen,duplicates={},{},{},{}
    for _,d in pairs(A.db.held) do
        if d.guid then
            if seen[d.guid] then duplicates[d.guid]=true end
            seen[d.guid]=true
        end
        if d~=A.drop and held(d) then
            plan.copies[d]=plan.copies[d] or capture(d)
            rows[#rows+1]={drop=d}
            wanted[d.item]=true
        end
    end
    table.sort(rows,function(a,b) return a.drop.id<b.drop.id end)
    local found,unknown=scan(wanted)
    local eligible,queued={},{}
    for _,row in ipairs(rows) do
        local d=row.drop
        row.location=found[d.guid]
        row.issue=inspectBagVote(row,unknown,duplicates)
        if not row.issue then eligible[d]=true end
    end
    for _,entry in ipairs(order) do
        if eligible[entry.drop] and unchanged(entry) then
            queued[#queued+1]=entry.drop
            order[#queued]=entry
        else
            A.sheets.retire(entry.drop)
        end
    end
    for i=#order,#queued+1,-1 do order[i]=nil end
    plan.rows=rows
    return rows,queued
end
function A.bagVotes(token,round,rows)
    if not A.hasBagVotes(token,round) then return {} end
    if rows and rows==plan.rows then
        local queued={}
        for i,entry in ipairs(order) do queued[i]=entry.drop end
        return queued
    end
    return select(2,A.bagVoteRows(token,round))
end

local changedOrder=N"Check the bag copies and vote order again."
function A.changeBagVotes(token,round,verb,drop,expected)
    local rows,queued=A.bagVoteRows(token,round)
    if #rows==0 then return false,changedOrder end
    local positions={}
    for i,d in ipairs(queued) do positions[d]=i end
    local pos=positions[drop]
    if verb=="clear" then
        if type(expected)~="table" or #expected~=#queued then return false,changedOrder end
        for i,d in ipairs(queued) do if expected[i]~=d then return false,changedOrder end end
        order={}
        A.sheets.clear(true)
        return true,L["Bag vote order cleared."]
    elseif verb=="remove" or verb=="promote" then
        if not pos then return false,changedOrder end
        local entry=table.remove(order,pos)
        if verb=="remove" then
            A.sheets.retire(drop)
            return true,L["Removed from vote order."]
        end
        table.insert(order,1,entry)
        return true,L("{1} is next.",drop.title)
    elseif verb=="add" then
        for _,row in ipairs(rows) do
            if row.drop==drop and not row.issue then
                if not pos then order[#order+1]=plan.copies[drop] end
                return true,L["Added to vote order."]
            end
        end
    elseif verb=="all" or verb=="lc" then
        if type(expected)~="table" then return false,changedOrder end
        if verb=="lc" and not A.freshPriorities() then return false,L["Import fresh loot priorities for this raid."] end
        local shown,added={},0
        for _,row in ipairs(expected) do
            if row.drop and not row.issue then shown[row.drop]=true end
        end
        for _,row in ipairs(rows) do
            local d=row.drop
            if shown[d] and not row.issue and not positions[d] and (verb=="all" or A.canBagPick(d)) then
                order[#order+1]=plan.copies[d]
                added=added+1
            end
        end
        return true,L("{1} {1|copy added to vote order.|copies added to vote order.}",added)
    end
    return false,changedOrder
end
function A.startBagVote(token,drop)
    if not drop or not order[1] or order[1].drop~=drop or A.bagVotes(token,nil)[1]~=drop then
        return false,changedOrder
    end
    return A.open(drop)
end

-- Only classify complete durations in known client formats. This hint never
-- participates in the eligibility or receipt checks.
local units
local function registerUnit(format,seconds)
    if type(format)~="string" then return end
    local token=plain(format):gsub("%%1%$d","%%d"):match("^%%d%s*(.+)$")
    if not token then return end
    local forms=token:match("^|4([^;]+);$") or token
    for form in forms:gmatch("[^:]+") do
        local key=form:lower()
        if not key:find("[%d|%%]") then
            units[key]=(not units[key] or units[key]==seconds) and seconds or -1
        end
    end
end
function A.tradeSeconds(duration)
    if not duration then return end
    if not units then
        units={}
        for unit,seconds in pairs({HOUR=3600,MINUTE=60,SECOND=1}) do
            registerUnit(_G[unit.."S_ABBR"],seconds)
            registerUnit(_G[unit.."_ONELETTER_ABBR"],seconds)
            registerUnit(_G[unit.."S"],seconds)
        end
        local locale=GetLocale and GetLocale()
        if not locale or locale=="enUS" or locale=="enGB" then
            registerUnit("%d |4h:hr:hrs:hour:hours;",3600)
            registerUnit("%d |4m:min:mins:minute:minutes;",60)
            registerUnit("%d |4s:sec:secs:second:seconds;",1)
        end
    end
    local rest=plain(duration:gsub("\194\160"," ")):lower()
    local total,last=0,math.huge
    while #rest>0 do
        local n,key,tail=rest:match("^(%d+)%s*([^%d%s]+)%s*(.*)$")
        local unit=units[key]
        if not unit or unit<=0 or unit>=last or #n>3 or (last<math.huge and tonumber(n)>=60) then return end
        total,last,rest=total+tonumber(n)*unit,unit,tail
    end
    if total>0 then return total end
end
function A.tradeAlert(text,d)
    local icon=d and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(d.item)
    if A.toast and A.toast(text,{icon=type(icon)=="number" and icon or "handshake",color=d and A.W.itemColor(d.item,d.quality),
        seconds=12,onClick=function() A.show("Trades") end}) then return end
    print("|cffffad44OXM|r  "..text:gsub("\n"," · ").."  /oxr trades")
end

-- When the time to trade a copy runs out, as last read from the game. Reads of
-- a text such as "22 min" drift by up to a minute, which must not reorder rows.
local ends={}
local function noteEnd(guid,duration)
    local seconds=A.tradeSeconds(duration)
    local at=seconds and GetTime()+seconds
    A.owed.noteEnd(guid,seconds)
    local old=ends[guid]
    if not at then ends[guid]={retry=GetTime()+30}
    elseif not old or not old.at or math.abs(old.at-at)>90 then ends[guid]={at=at} end
end
local function byUrgency(a,b)
    if a.order~=b.order then return a.order<b.order end
    local x,y=ends[a.drop.guid],ends[b.drop.guid]
    x,y=x and x.at or math.huge,y and y.at or math.huge
    if x~=y then return x<y end
    if a.player~=b.player then return (a.player or "")<(b.player or "") end
    return a.drop.id<b.drop.id
end
-- The page needs every timer once, also for rows further down.
function A.sortByTime(rows)
    if InCombatLockdown and InCombatLockdown() then return rows end
    for _,r in ipairs(rows) do
        local known=ends[r.drop.guid]
        if r.location and not r.location.locked and r.player~=A.me and (not known or known.retry and known.retry<=GetTime()) then
            noteEnd(r.drop.guid,A.tradeTimer(r.location))
        end
    end
    table.sort(rows,byUrgency)
    return rows
end

-- One local observer per character. Read a few tooltips at a time, checking
-- the same physical copy before and after each tooltip read.
local observer,warned=nil,{}
local function candidate(d)
    return d.source=="Bag" and d.guid and not d.partner and not d.returnedFrom and not d.tradeConflict and not d.receipt
        and (not d.award or d.award.player~=A.me) and warned[d.guid]~=3
end
function A.watchTrades(wake)
    if A.demo or not A.db.tradeAlerts then observer=nil return end
    if observer and not wake then return end
    local db=A.db
    local token={}
    observer=token
    local function active()
        return observer==token and A.db==db and db.tradeAlerts and not A.demo
    end
    local function sweep()
        if not active() then return end
        local wanted,queue={},{}
        for _,d in pairs(db.held) do
            if candidate(d) then
                wanted[d.item]=true
                queue[#queue+1]=d
            end
        end
        if #queue==0 or not BIND_TRADE_TIME_REMAINING then observer=nil return end
        if trade or (InCombatLockdown and InCombatLockdown()) then C_Timer.After(10,sweep) return end
        local items,unknown=scan(wanted)
        local i,due=1,{}
        local function batch()
            if not active() then return end
            if trade or (InCombatLockdown and InCombatLockdown()) then C_Timer.After(10,sweep) return end
            for j=i,math.min(i+2,#queue) do
                local d=queue[j]
                local slot=items[d.guid]
                if db.held[d.id]==d and candidate(d) and slot and not unknown[d.item] and slot.item==d.item
                    and not slot.locked and slot.link and A.itemSuffix(slot.link)==A.itemSuffix(d.link)
                    and A.bagGUID(slot.bag,slot.slot)==d.guid then
                    local duration=A.tradeTimer(slot)
                    local seconds=A.tradeSeconds(duration)
                    if seconds then noteEnd(d.guid,duration) end
                    if seconds and seconds<=1800 then
                        due[#due+1]={drop=d,slot=slot,seconds=seconds,duration=duration}
                    end
                end
            end
            i=i+3
            if i<=#queue then C_Timer.After(0.15,batch) return end
            local count,first=0,nil
            for _,r in ipairs(due) do
                local d=r.drop
                local tier=r.seconds<=60 and 3 or r.seconds<=600 and 2 or 1
                if db.held[d.id]==d and candidate(d) and (warned[d.guid] or 0)<tier
                    and A.bagGUID(r.slot.bag,r.slot.slot)==d.guid then
                    warned[d.guid]=tier
                    count=count+1
                    if not first or first.seconds>r.seconds then first=r end
                end
            end
            if first then
                local to=first.drop.award and first.drop.award.player
                A.tradeAlert((to and L("Trade {1} to {2}",first.drop.title,to) or L("Decide who gets {1}",first.drop.title)).."\n"..first.duration..(count>1 and "  "..L("(+{1} more)",(count-1)) or ""),first.drop)
            end
            C_Timer.After(20,sweep)
        end
        batch()
    end
    C_Timer.After(1,sweep)
end

function A.tradeRows()
    local rows,wanted={},{}
    for _,d in pairs(A.db.held) do
        if d.source=="Bag" and d.guid then
            rows[#rows+1]={drop=d,item=d.item,title=d.title,boss=d.boss,id=d.guid,player=d.award and d.award.player}
            wanted[d.item]=true
        end
    end
    if #rows==0 then return rows end
    local items,unknown=scan(wanted)
    A.checkReturns(items)
    for _,r in ipairs(rows) do
        local d=r.drop
        r.location=items[d.guid]
        if A.recipientChanged(d.award) then r.state,r.order=N"Player changed",1
        elseif d.returnedFrom then r.state,r.order=N"Check return",1
        elseif d.tradeConflict then r.state,r.order=d.award and d.award.partnerChanged and N"Partner changed" or L["Check who got it"],1
        elseif d.partner and d.partner~=r.player then r.state,r.order=N"Wrong partner",1
        elseif trade and trade.complete and trade.items[d.item] and A.inTrade(d) then r.state,r.order=N"Checking bags",2
        elseif unknown[d.item] then r.state,r.order=N"Check bags",2
        elseif d.partner and d.award.nameOnly then r.state,r.order=L["Confirm in game"],2
        elseif d.partner and not r.location then r.state,r.order=N"Handed over?",3
        elseif not r.location then r.state,r.order=r.player and N"Missing" or N"Remove missing",2
        elseif r.location.locked then r.state,r.order=N"Locked",5
        elseif not r.player then r.state,r.order=N"Open council",7
        elseif r.player==A.me then r.state,r.order=N"Check yours",3
        elseif trade and not trade.closed and trade.who==r.player then
            if trade.partnerChanged then r.state,r.order=N"Reopen trade",2
            elseif A.recipientChanged(d.award,trade.firstGUID) then r.state,r.order=N"Player changed",1
            elseif not identified(trade,d.award) then r.state,r.order=N"Check partner",2
            else r.state,r.order=N"Current partner",4 end
        else r.state,r.order=N"To trade",6 end
    end
    table.sort(rows,byUrgency)
    return rows
end

-- A slot link is not a GUID. If identical copies might have different
-- destinations, warn even when this partner is one of the intended winners.
local function outgoing()
    local result={}
    for i=1,(MAX_TRADE_ITEMS or 7)-1 do
        local link=GetTradePlayerItemLink(i)
        local id=link and tonumber(link:match("item:(%d+)"))
        if id then
            local group=result[id] or {count=0}
            local suffix=A.itemSuffix(link)
            group.count=group.count+1
            group[suffix]=(group[suffix] or 0)+1
            result[id]=group
        end
    end
    return result
end
local function assess(t,items)
    if t.partnerChanged then return "stop",L["Trade partner changed. Cancel and reopen the trade before accepting."] end
    local ambiguous,matched,wrong,mixed,nameOnly
    for id,slots in pairs(items) do
        if t.copies[id] then
            for suffix,n in pairs(slots) do
                if suffix~="count" then
                    local same,other,unset=0,0,0
                    local first,decision,differs
                    for guid,link in pairs(t.copies[id]) do
                        local entry=t.before[guid]
                        if A.itemSuffix(link)==suffix then
                            if not entry or not entry.award or entry.drop.award~=entry.award or A.db.held[entry.drop.id]~=entry.drop then
                                unset=unset+1
                            elseif entry.drop.returnedFrom or entry.drop.tradeConflict then
                                return "stop",L["The last trade of this item is unclear. Check it in Trades before accepting."]
                            elseif entry.award.player==t.who then
                                if A.recipientChanged(entry.award,t.firstGUID) then
                                    return "stop",L["Player changed. Check the character before trading."]
                                end
                                same=same+1
                                if not identified(t,entry.award) then nameOnly=true end
                                local kind=(entry.award.reserveCopy or "").."/"..(entry.award.response or "")
                                if decision and decision~=kind then differs=true end
                                decision=kind
                            else
                                other=other+1
                                first=first or entry.award.player
                            end
                        end
                    end
                    if not t.who then return "stop",L["Unknown trade partner. Check who you are trading with before accepting."] end
                    if not t.unknown[id] and other>0 and same+unset<n then
                        wrong=other==1 and L("Wrong partner! Trading with {1}. Expected {2}.",t.who,first) or L("Wrong partner! Trading with {1}. Expected another player.",t.who)
                    elseif same==0 or other+unset>0 or same<n or t.unknown[id] then ambiguous=true
                    elseif differs and n<same then mixed=true
                    else matched=true end
                end
            end
        end
    end
    if wrong then return "stop",wrong end
    if nameOnly then return "check",L["The game does not show who this is. Check the player and the trade in game."] end
    if ambiguous then return "check",L("Check the exact copy and player before accepting with {1}.",t.who) end
    if mixed then return "check",L["Same player, different awards. Check the bag slot and award reason before accepting."] end
    if matched then return "match",L("Right player: {1}. Check the items in the trade window.",t.who) end
end
function A.tradeStatus()
    if trade and not trade.closed then return trade.level,trade.message,trade.who,trade.session end
end
local function review(t,items)
    t.outgoing=items
    local level,message=assess(t,items)
    if level~=t.level or message~=t.message then
        local warning=level=="stop" or level=="check"
        if warning then
            A.notice(message)
            if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(message,1,.35,.22) end
        elseif t.level then A.notice(message or L["Review the updated trade window."]) end
        t.level,t.message=level,message
        A.invalidate()
    end
end
-- A name-only trade is useful for warnings but cannot authorize a pickup.
-- Bind the click to one open window and the award captured when it opened.
function A.offerKey(d,onClick)
    local t=trade
    if not t or t.closed or t.accepted or t.adding or A.demo or t.unknown[d.item]
        or t.level=="stop" or t.level=="check" or t.outgoing[d.item]
        or not (TradeFrame and TradeFrame.IsShown and TradeFrame:IsShown() and GetTradePlayerItemInfo
            and GetTradePlayerItemLink and C_Container and C_Container.PickupContainerItem and ClickTradeButton
            and GetCursorInfo and ClearCursor and InCombatLockdown and IsModifierKeyDown)
        or InCombatLockdown() then return end
    local entry,award=t.before[d.guid],d.award
    if not entry or entry.drop~=d or not award or entry.award~=award or d.partner or d.returnedFrom or d.tradeConflict or A.db.held[d.id]~=d
        or not award.recipientGUID or award.recipientGUID=="" or award.player==A.me or award.player~=t.who
        or A.recipientChanged(award) or not A.liveMember(t.who) then return end
    local name,guid=partner()
    if onClick and (name~=t.who or guid~=t.whoGUID) then
        refreshPartner(t,name,guid)
        review(t,outgoing())
        return
    end
    if name==t.who and guid==t.whoGUID and guid==award.recipientGUID then
        return "Trade/"..revision.."/"..d.guid.."/"..guid
    end
end
local function freeSlot(id)
    local free
    -- Never click the non-traded enchant slot or replace an existing offer.
    for i=1,math.min(6,(MAX_TRADE_ITEMS or 7)-1) do
        local link=GetTradePlayerItemLink(i)
        if link then
            local offered=tonumber(link:match("item:(%d+)"))
            if not offered or offered==id then return end
        elseif GetTradePlayerItemInfo(i) then return
        elseif not free then free=i end
    end
    return free
end
local function blocked()
    return IsModifierKeyDown() or (SpellIsTargeting and SpellIsTargeting())
end
function A.stageTrade(d,key)
    local changed=L["Trade changed. Check the player and items."]
    if not key or key~=A.offerKey(d,true) then return false,changed end
    local t=trade
    local item,unknown=A.locateHeld(d)
    if unknown or not item or item.locked or not item.link or A.itemSuffix(item.link)~=A.itemSuffix(d.link)
        or select(2,A.tradeWindow(item)) then return false,L["Check the bag copy and trade timer."] end
    local slot=freeSlot(d.item)
    if not slot then return false,L["Check for a free slot or an existing copy."] end
    if blocked() or GetCursorInfo() then return false,L["Clear the cursor and release modifier keys first."] end
    if key~=A.offerKey(d,true) or A.bagGUID(item.bag,item.slot)~=d.guid then return false,changed end
    if t.picking then return false,changed end
    t.picking=true
    local ok=pcall(C_Container.PickupContainerItem,item.bag,item.slot)
    t.picking=nil
    local kind,id=GetCursorInfo()
    if ok and kind=="item" and id==d.item and not blocked() and key==A.offerKey(d,true) and slot==freeSlot(d.item) then
        t.adding,t.addingItem=key,d.item
        ok=pcall(ClickTradeButton,slot)
        if ok and not GetCursorInfo() then
            -- Allow the server to acknowledge a placement before another click.
            C_Timer.After(2,function()
                if trade==t and t.adding==key then t.adding=nil revision=revision+1 A.invalidate() end
            end)
            return true,L["Check the items and player in the trade window before accepting."]
        end
        t.adding=nil
    end
    if GetCursorInfo()=="item" then ClearCursor() end
    return false,L["Could not add that copy. Check the trade window and bags."]
end
-- Finalize only a server-confirmed trade. A reload drops pending timers
-- just as opening another window replaces the last inventory snapshot.
function A.settleTrade()
    if trade and trade.reconcile then trade.reconcile(true) end
end
function A.tradeShow()
    -- Even if trade tracking is unavailable, suspend until TRADE_CLOSED.
    tradeVisible=true
    if plan then A.invalidate() end
    A.suspendBagVotes()
    A.settleTrade()
    revision=revision+1
    if A.checkingVote then A.checkingVote=nil A.invalidate() end
    trade=nil
    if not next(A.db.held) or not GetTradePlayerItemLink then return end
    local wanted={}
    for _,d in pairs(A.db.held) do
        if d.source=="Bag" and d.guid then wanted[d.item]=true end
    end
    if not next(wanted) then return end
    local found,unknown=scan(wanted)
    A.checkReturns(found)
    local t={before={},copies={},items={},unknown=unknown,session=revision}
    refreshPartner(t,partner())
    for id in pairs(wanted) do t.copies[id]={} end
    for guid,item in pairs(found) do
        if not item.link then unknown[item.item]=true end
        t.copies[item.item][guid]=item.link or true
    end
    for _,d in pairs(A.db.held) do
        if d.source=="Bag" and d.guid and (found[d.guid] or unknown[d.item]) then
            t.before[d.guid]={drop=d,award=d.award}
        end
    end
    trade=t
    review(t,outgoing())
    A.invalidate()
end
function A.tradeChanged()
    local t=trade
    if not t or t.closed then return end
    refreshPartner(t,partner())
    t.items={}
    revision=revision+1
    local items=outgoing()
    if t.adding and items[t.addingItem] then t.adding=nil end
    review(t,items)
    A.invalidate()
end
function A.tradeUpdate(mine,theirs)
    local t=trade
    if not t or t.closed then return end
    refreshPartner(t,partner())
    local items=outgoing()
    review(t,items)
    local accepted=mine==1 or theirs==1 or mine==true or theirs==true
    if t.accepted~=accepted then revision=revision+1 A.invalidate() end
    t.accepted=accepted
    t.items=accepted and items or {}
end
function A.tradeClosed()
    tradeVisible=nil
    local t=trade
    if not t then
        if owner then A.invalidate() end
        return
    end
    t.closed=true
    A.invalidate()
    C_Timer.After(2,function() if trade==t and not t.complete then trade=nil A.invalidate() end end)
end
function A.tradeMessage(code,msg)
    if not trade or trade.complete or not ((LE_GAME_ERR_TRADE_COMPLETE and code==LE_GAME_ERR_TRADE_COMPLETE)
        or (ERR_TRADE_COMPLETE and msg==ERR_TRADE_COMPLETE)) then return end
    tradeVisible=nil
    local t=trade
    t.complete,t.closed=true,true
    A.invalidate()
    for id in pairs(t.items) do
        if not t.copies[id] then t.items[id]=nil end
    end
    if not t.who or not next(t.items) then trade=nil return end
    local db=A.db
    local function reconcile(last)
        if trade~=t or db~=A.db or A.demo then return end
        local pending=false
        local now,unknown=scan(t.items)
        for item,expected in pairs(t.items) do
            local missing={}
            -- Include unqueued copies too. One outgoing slot cannot identify
            -- two missing items, even if only one was awaiting a trade.
            for guid in pairs(t.copies[item] or {}) do
                if not now[guid] then missing[#missing+1]=guid end
            end
            local matches=not unknown[item] and not t.unknown[item] and #missing==expected.count
            if matches then
                local removed={}
                for _,guid in ipairs(missing) do
                    local suffix=A.itemSuffix(t.copies[item][guid])
                    if not expected[suffix] then matches=false break end
                    removed[suffix]=(removed[suffix] or 0)+1
                    if removed[suffix]>expected[suffix] then matches=false break end
                end
            end
            if matches then
                for _,guid in ipairs(missing) do
                    local entry=t.before[guid]
                    local d=entry and entry.drop
                    if d and entry.award and A.db.held[d.id]==d and d.award==entry.award and not d.tradeConflict and not d.partner then
                        if t.partnerChanged then
                            d.tradeConflict=t.who
                            d.award.partnerChanged=true
                        else
                            d.partner=t.who
                            d.award.nameOnly=d.partner==d.award.player and (not t.whoGUID or not d.award.recipientGUID) or nil
                        end
                        A.owed.changed()
                        if d.partner==d.award.player and A.recipientChanged(d.award,t.firstGUID) then d.award.changedIdentity=true end
                        if d.award.changedIdentity or d.partner~=d.award.player then A.refreshPriorities(d.item) end
                        A.notice(t.partnerChanged and L["Trade partner changed. Check in game who got it. No award saved."]
                            or d.returnedFrom and L("Returned copy traded again to {1}. Check the return in Trades.",t.who)
                            or d.award.changedIdentity and L["Player changed. Check the trade in the queue."]
                            or d.award.nameOnly and L("The game does not show who this is. Ask {1} if they have the item.",t.who)
                            or d.partner==d.award.player and L("Traded to {1}. Choose Check it in Loot to save the award.",t.who)
                            or L("Wrong partner! Traded to {1} instead of {2}. Check the item.",t.who,d.award.player))
                        A.invalidate()
                    end
                end
                t.items[item]=nil
            else
                -- A partial bag refresh may hide more than one copy, or
                -- temporarily hide the wrong variant. Keep the offer intact.
                pending=true
            end
        end
        -- A late removal could otherwise be credited to a subsequent partner.
        -- Keep only matching unresolved copies on hold, including across reload.
        if last and pending then
            for guid,entry in pairs(t.before) do
                local d=entry.drop
                local expected=t.items[d.item]
                local link=t.copies[d.item][guid] or d.link or true
                if expected and entry.award and A.db.held[d.id]==d and d.award==entry.award
                    and not d.partner and not d.tradeConflict and (link==true or expected[A.itemSuffix(link)]) then
                    d.tradeConflict=t.who
                    A.owed.changed()
                    if t.partnerChanged then d.award.partnerChanged=true end
                    A.refreshPriorities(d.item)
                    A.notice(t.partnerChanged and L["Trade partner changed. Check in game who got it. No award saved."]
                        or L("Trade with {1} did not match an item. Check who got it in Trades.",t.who))
                end
            end
        end
        if last or not pending then trade=nil A.invalidate() end
    end
    t.reconcile=reconcile
    reconcile()
    if trade==t then
        C_Timer.After(.5,function() reconcile() end)
        C_Timer.After(1.5,function() reconcile() end)
        C_Timer.After(3,function() reconcile(true) end)
    end
end
-- Session reset on login and on both sides of a practice drill.
function A.clearTrade()
    trade,tradeVisible=nil,nil
    resetBagVotes()
end
