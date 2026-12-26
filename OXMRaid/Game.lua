local _, A = ...
local L=A.L
local N=A.N
local UnitName,UnitGUID,UnitClass,UnitIsConnected,UnitIsGroupLeader,UnitIsGroupAssistant,GetLootSlotLink,GetMasterLootCandidate=A.safe.UnitName,A.safe.UnitGUID,A.safe.UnitClass,A.safe.UnitIsConnected,A.safe.UnitIsGroupLeader,A.safe.UnitIsGroupAssistant,A.safe.GetLootSlotLink,A.safe.GetMasterLootCandidate
local waiting={}
-- raw: the English stand-in for a name that gets stored or sent.
function A.itemName(id,raw)
    local get=C_Item and (C_Item.GetItemNameByID or C_Item.GetItemInfo) or GetItemInfo
    local name=get and get(id)
    if name then waiting[id]=nil return name end
    if (waiting[id] or 0)<=GetTime() and C_Item and C_Item.RequestLoadItemDataByID then
        waiting[id]=GetTime()+30
        C_Item.RequestLoadItemDataByID(id)
    end
    return raw and L("Item {1}",id) or L("Item {1}",id)
end
function A.loaded(id,ok)
    if waiting[id] and ok then waiting[id]=nil A.invalidate() end
end

local function unitName(unit)
    local n,r=UnitName(unit)
    if not n then return end
    local realm=GetNormalizedRealmName and GetNormalizedRealmName() or ""
    if A.forever then
        if r and r~="" and r~=realm and not n:find("[ %-]") then n=n.." "..r end
    elseif r and r~="" and r~=realm then n=n.."-"..r end
    return A.name(n)
end
function A.resolve(name)
    if not name or #name>100 then return end
    local key=A.key(name)
    local exact=A.byName[key]
    if A.forever then return exact or nil end
    local base,realm=key:match("^([^%-]+)%-(.+)$")
    if realm and realm==A.key(GetNormalizedRealmName()) then return A.byName[base] or nil end
    if base then return exact or nil end
    return A.short[key] or nil
end
function A.host() return A.me and A.me==A.controller end

local function lootAuthority(leader)
    local method=GetLootMethod or (C_PartyInfo and C_PartyInfo.GetLootMethod)
    if not method then return false,nil end
    local mode,p,r=method()
    local masterEnum=Enum and Enum.LootMethod and Enum.LootMethod.Masterlooter or 2
    if mode~="master" and mode~=masterEnum then return false,leader end
    if r and r>0 then return true,unitName("raid"..r) end
    if p==0 then return true,unitName("player") end
    if p and p>0 then return true,unitName("party"..p) end
    return true,nil
end

-- Permissions can change before the corresponding roster event reaches us.
local members={}
function A.liveMember(name)
    if A.demo then return A.units[name]~=nil end
    local state,unit=members[name],A.units[name]
    return state and state.identity and unit and UnitGUID(unit)==state.identity and unitName(unit)==name
end
-- Only for retaining previously accepted state across a missing GUID.
-- Never use this for permission checks, new messages or delivery.
function A.resolvingMember(name)
    local state,unit=members[name],A.units[name]
    return state and state.identity and unit and not UnitGUID(unit) and unitName(unit)==name
end
function A.liveController(name)
    if not name or A.controller~=name then return false end
    if A.demo then return true end
    local unit=name==A.me and "player" or A.units[name]
    if not A.liveMember(name) then return false end
    local master,controller=lootAuthority(A.leader)
    if master and A.leader then
        local lead=A.units[A.leader]
        if not A.liveMember(A.leader) or not UnitIsGroupLeader(lead) then return false end
    end
    return master==A.master and controller==name and (master or UnitIsGroupLeader(unit))
end
function A.liveHost()
    return A.liveController(A.me)
end

function A.liveOfficer(name)
    if not A.officers[name] then return false end
    if A.demo then return true end
    local unit=A.units[name]
    if not A.liveMember(name) then return false end
    if UnitIsGroupLeader(unit) or UnitIsGroupAssistant(unit) then return true end
    local master,controller=lootAuthority(A.leader)
    return master and controller==name
end

-- A transient nil is not a new character. Remember the last known identity
-- across that gap, but refuse live actions until the game can confirm it.
local absent,absentRound
local function updateMembers(units,officers)
    local changed,replaced=false,nil
    -- Roster removal and insertion may arrive as two separate events.
    -- Keep only the host's missing seats for the current open decision.
    local r=A.active
    local decision=r and r.host==A.me and (r.viewId or r.id) or nil
    if decision~=absentRound then absent,absentRound=nil,decision end
    for name,u in pairs(A.units) do
        local state=members[name]
        if not state then
            state={identity=absent and absent[name]}
            if absent then absent[name]=nil end
            members[name]=state
            changed=true
        end
        local guid=UnitGUID(u)
        if guid and state.identity and guid~=state.identity then
            replaced=replaced or {}
            replaced[name]=true
        end
        if guid then state.identity=guid end
        local _,class=UnitClass(u)
        local offline=_G.UnitIsConnected and not UnitIsConnected(u)
        if not units or units[name]~=u or officers[name]~=A.officers[name]
            or state.guid~=guid or state.class~=class or state.offline~=offline then changed=true end
        state.guid,state.class,state.offline=guid,class,offline
    end
    for name,state in pairs(members) do
        if not A.units[name] then
            if decision and state.identity then
                absent=absent or {}
                absent[name]=state.identity
            end
            members[name]=nil
            changed=true
        end
    end
    return changed,replaced
end
function A.roster(rosterEvent)
    if A.demo then return end
    A.rosterLater=A.guid~=nil and A.safe.hidden() or nil
    if A.rosterLater then return end
    local units,officers,me,guid=A.units,A.officers,A.me,A.guid
    local shared,received=A.shared,A.received
    A.me,A.guid=unitName("player"),UnitGUID("player")
    local previous,lead,master=A.controller,A.leader,A.master
    local priorId=members[previous] and members[previous].identity
    A.units,A.officers,A.byName,A.short,A.leader={},{},{},{},nil
    local function register(unit)
        local n=unitName(unit)
        if not n then return end
        local key=A.key(n)
        local short=key:match("^[^%-]+")
        if A.short[short]==nil or A.short[short]==n then A.short[short]=n else A.short[short]=false end
        A.byName[key],A.units[n]=n,unit
        if UnitIsGroupLeader(unit) then A.leader=n end
        if UnitIsGroupLeader(unit) or UnitIsGroupAssistant(unit) then A.officers[n]=true end
    end
    register("player")
    for i=1,GetNumGroupMembers() do register((IsInRaid() and "raid" or "party")..i) end
    A.master,A.controller=lootAuthority(A.leader)
    if A.controller then A.officers[A.controller]=true end
    local changed,replaced=updateMembers(units,officers)
    A.checkBagVoteRoster()
    -- Preserve the list identity used by the rail, map and loot views.
    -- Continue the permission, receipt and roster checks on every event.
    if rosterEvent==true and not changed and me==A.me and guid==A.guid
        and previous==A.controller and lead==A.leader and master==A.master then
        A.units=units
    end
    local sameLeader=lead~=nil and lead==A.leader and not (replaced and replaced[lead])
    local turnover=replaced and (replaced[previous] or replaced[lead])
    if previous~=A.controller or lead~=A.leader or master~=A.master or turnover then
        A.clearNext()
        local interrupted=A.active or select(2,next(A.drops))
        if A.sweep then
            A.sweep.invalid=true
            A.sweep.recheck=nil
            local p=A.pending
            local waiting=p and not p.cleared and A.window and A.sweep[p.d.slot]
            if waiting then waiting.unsettled=true end
            if A.window and A.master and A.host() then
                for _,row in ipairs(A.sweep) do
                    if row.council and not row.removed and not row.unsettled then
                        A.sweep.recheck={}
                        break
                    end
                end
            end
        end
        if previous~=A.controller or lead~=A.leader or turnover then A.sweepImport=nil end
        local promotion=A.resetSync(sameLeader,previous,priorId,lead~=A.leader and not turnover,turnover)
        A.finishRoll("Interrupted")
        A.active,A.drop,A.choice,A.drops=nil,nil,nil,{}
        if A.pending then
            -- A cleared self-loot is already on its way to our bags. Finish
            -- watching that local GUID without closing the new host's round.
            if A.pending.cleared then A.pending.detached=true
            else
                A.pending=nil
                A.notice(L["The master looter changed before the game confirmed. Check who got the item in game."])
            end
        elseif A.sweep and A.sweep.recheck then
            A.notice(L["Leadership changed. Recheck loot to start a fresh vote."],nil,A.sweep.recheck)
        elseif interrupted then
            if A.master and A.host() and interrupted.source=="Master" then A.notice(L["Leadership changed. Reopen loot for a fresh vote."])
            else A.notice(L["Leadership changed. The previous loot decision was closed."]) end
        end
        if IsInGroup() then A.request(promotion) end
    end
    if A.councilWaiting then
        A.restoreCouncil(true)
        if not A.councilWaiting and A.host() then A.publish() end
    end
    if A.syncRoster then A.syncRoster(replaced,officers) end
    if not changed and rosterEvent==true and me==A.me and guid==A.guid
        and previous==A.controller and lead==A.leader and master==A.master
        and shared==A.shared and received==A.received then
        local view=A.rail and A.rail.tab
        if view=="Import" or view=="Note" then return end
        if view=="Plan" then
            -- Roster pages also compare game subgroups via GetRaidRosterInfo.
            local plan=A.received or A.db.plan
            local p=plan and plan.pages[A.page or 1]
            if p and not p.roster then return end
        end
    end
    A.refresh()
end

local function newDrop(link,src,boss)
    local id=link and tonumber(link:match("item:(%d+)"))
    if not id then return end
    return {id=A.id(),item=id,title=A.clean(link:match("%[(.-)%]") or (L("Item {1}",id)),256),
        source=src,link=link,instance=GetInstanceInfo(),boss=boss,splitScope=A.splitScope()}
end
local function bagGUID(bag,slot)
    if not ItemLocation or not C_Item or not C_Item.GetItemGUID then return end
    local loc=ItemLocation:CreateFromBagAndSlot(bag,slot)
    if not C_Item.DoesItemExist or C_Item.DoesItemExist(loc) then return C_Item.GetItemGUID(loc) end
end
A.bagGUID=bagGUID
A.unitName=unitName
-- Use the cheaper ID lookup when available. On clients without it, an
-- occupied slot with no details must keep the inventory check pending.
local function partialBagSlot(b,s,info)
    if C_Container.GetContainerItemID then
        local id=C_Container.GetContainerItemID(b,s)
        return id,info and not id
    end
    return nil,info or (ItemLocation and C_Item and C_Item.DoesItemExist
        and C_Item.DoesItemExist(ItemLocation:CreateFromBagAndSlot(b,s)))
end
A.partialBagSlot=partialBagSlot
local function bags(item,watch,link)
    local result,incomplete,newCopies={},false,0
    if not C_Container then return result,true end
    for b=0,NUM_BAG_SLOTS or 4 do
        for s=1,C_Container.GetContainerNumSlots(b) do
            local info=C_Container.GetContainerItemInfo(b,s)
            local id=info and info.itemID
            if not id then
                local occupied
                id,occupied=partialBagSlot(b,s,info)
                if occupied then incomplete=true end
            end
            if id==item then
                local g=bagGUID(b,s)
                if watch and not watch.before[g] and info and info.hyperlink==link then newCopies=newCopies+1 end
                if type(g)~="string" or g=="" or result[g] then incomplete=true
                else result[g]=info and info.hyperlink or true end
            end
        end
    end
    return result,incomplete,newCopies
end
A.bagGUIDs=bags
-- Classic item strings have five enchant/gem fields before the random
-- suffix. Missing or empty suffixes are equivalent to zero. Later fields
-- such as viewer level need not match between a receipt and a loot link.
function A.itemSuffix(link)
    if type(link)~="string" then return end
    return tonumber(link:match("item:%d+:[^:|]*:[^:|]*:[^:|]*:[^:|]*:[^:|]*:(%-?%d+)")) or 0
end
local function knownGUID(guid)
    for _,d in pairs(A.db.held) do if d.guid==guid then return true end end
    for _,d in ipairs(A.db.history) do if d.guid==guid then return true end end
end
-- Once two new copies have been observed, one disappearing later cannot
-- establish which copy came from this award. Leave it for manual selection.
function A.newBagCopy(d,watch)
    if watch.ambiguousBag then return end
    local match
    local current,incomplete,newCopies=bags(d.item,watch,d.link)
    if newCopies>1 then watch.ambiguousBag=true return end
    for guid,link in pairs(current) do
        if not watch.before[guid] and link==true then incomplete=true end
        if not watch.before[guid] and link==d.link then
            if watch.observed and watch.observed~=guid then watch.ambiguousBag=true return end
            watch.observed=guid
            match=guid
        end
    end
    if match and not incomplete and not knownGUID(match) then return match end
end
-- A review is a short-lived bag filter, never a delayed award or a retry.
-- Keep the original deadline across /reload and isolate Practice's database.
local reviews,reviewDB={},nil
local function validReview(t,now)
    return not A.demo and reviewDB==A.db and t.host==A.guid and now>=t.at and now-t.at<90
end
function A.pickupReview(t)
    local now=GetServerTime()
    for _,v in ipairs(reviews) do
        if (not t or t==v) and validReview(v,now) then return v end
    end
end
function A.pickupReviews()
    local list,now={},GetServerTime()
    for _,v in ipairs(reviews) do
        if validReview(v,now) then list[#list+1]=v end
    end
    return list
end
-- Latch ambiguity before requesting the next pickup. A late copy from
-- the previous request could arrive even after its review is dismissed.
function A.overlapPickup(d)
    local now=GetServerTime()
    for _,v in ipairs(reviews) do
        if v.link==d.link and validReview(v,now) then return true end
    end
end
local function refreshReview()
    if A.rail and (A.rail.tab=="Bags" or A.rail.tab=="Loot" or A.rail.tab=="Hold") then A.invalidate() end
end
function A.dismissPickup(t)
    if not t then return end
    for i,v in ipairs(reviews) do
        if t==v then
            table.remove(reviews,i)
            if not A.demo and reviewDB==A.db then refreshReview() end
            return
        end
    end
end
local function appendReview(t)
    if type(t)~="table" or type(t.host)~="string" or t.host~=A.guid or type(t.at)~="number"
        or type(t.item)~="number" or t.item<1 or t.item>2147483647 or t.item%1~=0
        or type(t.before)~="table" or type(t.link)~="string" or #t.link>1024
        or tonumber(t.link:match("item:(%d+)"))~=t.item then return end
    local left=t.at+90-GetServerTime()
    if not (left>0 and left<=90) then return end
    local before,n={},0
    for guid,value in pairs(t.before) do
        n=n+1
        if n>512 or type(guid)~="string" or #guid<1 or #guid>128 or value~=true then return end
        before[guid]=true
    end
    local row={host=A.guid,item=t.item,link=t.link,before=before,at=t.at,ambiguous=t.ambiguous==true or nil}
    reviews[#reviews+1]=row
    C_Timer.After(left,function() A.dismissPickup(row) end)
    return row
end
function A.restorePickup(first,more)
    reviews,reviewDB={},A.db
    appendReview(first)
    if type(more)=="table" then
        for i=1,math.min(#more,256) do appendReview(more[i]) end
    end
    if #reviews>0 then refreshReview() end
    return A.pickupReview()
end
function A.savePickups()
    local list=A.pickupReviews()
    A.db.reviewPickup=#list>0 and table.remove(list,1) or nil
    A.db.morePickups=#list>0 and list or nil
end
function A.deferPickup(d,watch)
    if A.demo or not watch.before then return end
    if reviewDB~=A.db then reviews,reviewDB={},A.db end
    if watch.deferred then return A.pickupReview(watch.deferred) end
    local before={}
    for guid in pairs(watch.before) do before[guid]=true end
    watch.deferred=appendReview({host=A.guid,item=d.item,link=d.link,at=GetServerTime(),before=before,
        ambiguous=watch.ambiguousBag})
    refreshReview()
    return watch.deferred
end
function A.bagChoices(t)
    local result,seen={},{}
    if A.demo or not C_Container or not A.host() then return result end
    local filters
    if t then
        local selected={}
        if t.link then selected[t]=true else for _,v in ipairs(t) do selected[v]=true end end
        filters={}
        for _,v in ipairs(A.pickupReviews()) do
            if selected[v] then
                local matches=filters[v.link] or {}
                matches[#matches+1]=v
                filters[v.link]=matches
            end
        end
        if not next(filters) then return result end
    end
    for _,d in pairs(A.db.held) do if d.guid then seen[d.guid]=true end end
    for _,d in ipairs(A.db.history) do if d.guid then seen[d.guid]=true end end
    for bag=0,NUM_BAG_SLOTS or 4 do
        for slot=1,C_Container.GetContainerNumSlots(bag) do
            local item=C_Container.GetContainerItemInfo(bag,slot)
            if item and item.stackCount==1 and not item.isLocked and item.hyperlink and item.itemID
                and (not filters or filters[item.hyperlink]) then
                local guid=bagGUID(bag,slot)
                if guid and guid~="" and not seen[guid] then
                    local match
                    if filters then
                        -- Prefer the most recent matching snapshot, keeping older
                        -- reviews available for copies already in that snapshot.
                        local matches=filters[item.hyperlink]
                        for i=#matches,1,-1 do
                            local v=matches[i]
                            if item.itemID==v.item and not v.before[guid] then match=v break end
                        end
                    end
                    if not filters or match then
                        seen[guid]=true
                        result[#result+1]={bag=bag,slot=slot,id=item.itemID,guid=guid,quality=item.quality,bound=item.isBound,
                            review=match,title=A.clean(item.hyperlink:match("%[(.-)%]") or A.itemName(item.itemID,true),256)}
                    end
                end
            end
        end
    end
    table.sort(result,function(a,b)
        if (a.quality or -1)~=(b.quality or -1) then return (a.quality or -1)>(b.quality or -1) end
        if a.bag~=b.bag then return a.bag<b.bag end
        return a.slot<b.slot
    end)
    return result
end
function A.fromBag(b,s,expected,t)
    if A.demo or not A.liveHost() or not C_Container or not b or not s or b<0 or b>(NUM_BAG_SLOTS or 4)
        or s<1 or s>C_Container.GetContainerNumSlots(b) then return false,L["Use /oxr bag <bag 0-4> <slot> as master looter."] end
    local info=C_Container.GetContainerItemInfo(b,s)
    local guid=info and bagGUID(b,s)
    if expected and expected~=guid then return false,L["Bag slot changed. Select the item again."] end
    if not guid or guid=="" or info.isLocked or info.stackCount~=1 then return false,L["Select a single bag item with a unique ID."] end
    if t and (t~=A.pickupReview(t) or not expected or t.before[guid] or info.itemID~=t.item or info.hyperlink~=t.link) then
        return false,L["Pickup changed or expired. Check your bags."]
    end
    if (A.pending and A.pending.before and A.pending.d.item==info.itemID)
        or (A.drop and A.drop.before and A.drop.item==info.itemID) then
        return false,L["Wait for the current bag match to finish."]
    end
    for _,d in pairs(A.db.held) do if d.guid==guid then return false,L["Already queued."] end end
    for _,e in ipairs(A.db.history) do if e.guid==guid then return false,L["Already awarded."] end end
    local d=newDrop(info.hyperlink,"Bag",A.recorder.itemBoss(info.itemID))
    if not d then return false,L["Item link unavailable."] end
    d.guid,d.quality=guid,info.quality
    A.db.held[d.id]=d
    A.dismissPickup(t)
    A.watchTrades()
    return true,L("{1} queued. Check in game who you can trade it to.",d.title)
end
-- Keep only the latest window, outside SavedVariables. No drop IDs for trash.
-- Scan first. LootSlot can synchronously clear a slot or end the window.
local function slotInfo(slot)
    local texture,name,_,currency,quality,locked,quest,questID,activeQuest,coin=GetLootSlotInfo(slot)
    local link=GetLootSlotLink(slot)
    local item=link and tonumber(link:match("item:(%d+)"))
    local reason
    if coin or (currency and currency~=0) then reason=L["Currency or coins"]
    elseif not item or item<=0 then reason=L["No item link"]
    elseif locked then reason=L["Locked"]
    elseif type(quality)~="number" or quality<0 or quality>8 or quality%1~=0 then reason=L["Unknown quality"]
    elseif quest or activeQuest or (questID and questID>0) then reason=L["Quest item"] end
    return reason,link,item,quality,name,texture
end
local function threshold()
    local t=GetLootThreshold and GetLootThreshold()
    if type(t)=="number" and t>=0 and t<=8 and t%1==0 then return t end
end
A.lootThreshold=threshold
-- Validate the actual copy at both ends of a vote. The game can reuse
-- a slot or update its threshold before we receive the roster event.
function A.masterCopy(d)
    if not A.master or not A.window or not d.slot or A.drops[d.slot]~=d then return false end
    if A.demo then return true end
    local scan=A.sweep
    local row=scan and scan[d.slot]
    -- A roster replacement can invalidate filter overrides while leaving
    -- the master's existing physical slots available for a new decision.
    if not row or row.removed or row.unsettled or not scan.threshold
        or scan.threshold~=threshold() or d.slot>GetNumLootItems() then return false end
    local why,link,item,quality=slotInfo(d.slot)
    return not why and link==d.link and item==d.item and quality==d.quality and quality>=scan.threshold
end

-- Local bookmarks only. Opening a ballot still uses the normal host checks.
-- Two indistinguishable item links may belong to different physical slots.
local staged={}
function A.clearNext()
    staged={}
    A.sheets.clear(false)
end
local function liveQueue()
    if not A.demo and A.master and A.window and A.sweep and not A.sweep.invalid and A.liveHost() then return true end
    A.clearNext()
    return false
end
local function liveSlot(d)
    local row=type(d)=="table" and type(d.slot)=="number" and A.sweep[d.slot]
    return row and row.state=="Master" and row.dropId==d.id and d.id and d.source=="Master" and not d.award
        and row.link==d.link and row.item==d.item and row.quality==d.quality and A.masterCopy(d)
end
local function liveEntry(entry)
    local d=entry.drop
    return entry.sweep==A.sweep and entry.slot==d.slot and entry.id==d.id and entry.item==d.item
        and entry.link==d.link and entry.quality==d.quality and liveSlot(d)
end
local function collectVotes()
    local drops={}
    -- Compact in place, returning only a snapshot of the order to the picker.
    for _,entry in ipairs(staged) do
        if liveEntry(entry) then
            drops[#drops+1]=entry.drop
            staged[#drops]=entry
        else
            A.sheets.retire(entry.drop)
        end
    end
    for i=#staged,#drops+1,-1 do staged[i]=nil end
    return drops
end
function A.queuedVotes()
    if #staged==0 or not liveQueue() then return {} end
    return collectVotes()
end
function A.nextVote()
    if #staged==0 or not liveQueue() then return nil end
    -- The regular loot view only needs to check the first available slot.
    while staged[1] do
        if liveEntry(staged[1]) then return staged[1].drop end
        A.sheets.retire(table.remove(staged,1).drop)
    end
    return nil
end
function A.dequeueVote(drop)
    if drop and A.dequeueBagVote(drop) then return true end
    for i,entry in ipairs(staged) do
        if entry.drop==drop then
            table.remove(staged,i)
            A.sheets.retire(drop)
            return true
        end
    end
    return false
end
-- Without a live round, a click must identify the loot window it came from.
function A.canPlanVotes(sweep)
    return sweep~=nil and sweep==A.sweep and liveQueue() and not A.active and not A.drop
        and not A.pending and not A.recovery and not A.checkingVote and not A.checkingRules()
        and not A.loadingCouncil and not A.councilReview and not (A.hostRules and A.hostRules.review)
        and next(A.drops)~=nil and sweep.threshold~=nil and sweep.threshold==threshold()
end
local function canQueue(round,sweep)
    if round==nil then return A.canPlanVotes(sweep) end
    return (sweep==nil or sweep==A.sweep) and liveQueue() and not A.pending and round==A.active
        and round.host==A.me and round.source=="Master" and liveSlot(A.drop)
        and round.lootSlot==A.drop.slot and round.item==A.drop.item
end
local function otherSlot(drop)
    return type(drop)=="table" and (not A.drop or drop.slot~=A.drop.slot and drop.id~=A.drop.id) and liveSlot(drop)
end
local function appendVote(drop)
    staged[#staged+1]={drop=drop,sweep=A.sweep,slot=drop.slot,id=drop.id,item=drop.item,link=drop.link,quality=drop.quality}
end
local queueError=N"Check the master looter and current loot window."
function A.queueNext(drop,round,sweep)
    if not canQueue(round,sweep) then return false,queueError end
    if not otherSlot(drop) then return false,L["Choose another available master loot slot."] end
    for _,d in ipairs(collectVotes()) do
        if d==drop then return true end
    end
    appendVote(drop)
    return true
end
function A.promoteVote(drop,round,sweep)
    if not canQueue(round,sweep) then return false,queueError end
    for i,d in ipairs(collectVotes()) do
        if d==drop then
            if i>1 then table.insert(staged,1,table.remove(staged,i)) end
            return true,L("Slot {1} is next.",d.slot)
        end
    end
    return false,L["Select a slot from the vote order."]
end
-- This filter checks the imported list only. The queue still checks each live
-- slot, and only the council can decide who receives a copy.
local function preassigned(drop)
    if not A.freshPriorities() or drop.splitScope~=A.splitScope() then return false end
    local claims,hard,issue=A.dropClaims(drop)
    return not hard and not issue and claims[1]~=nil and claims[1].origin=="LC"
end
function A.canQueuePick(drop)
    return type(drop)=="table" and drop.source=="Master" and not drop.award and A.drops[drop.slot]==drop
        and preassigned(drop)
end
function A.canBagPick(drop)
    return type(drop)=="table" and drop.source=="Bag" and not drop.award and A.db.held[drop.id]==drop
        and preassigned(drop)
end
function A.queueRemaining(round,sweep,lcOnly)
    if not canQueue(round,sweep) then return false,queueError end
    if lcOnly and not A.freshPriorities() then return false,L["Import fresh loot priorities for this raid."] end
    local seen,added={},0
    for _,d in ipairs(collectVotes()) do seen[d]=true end
    -- The sweep is dense even when cleared or filtered slots leave holes in A.drops.
    for slot in ipairs(A.sweep) do
        local d=A.drops[slot]
        if d and d.slot==slot and not seen[d] and (not lcOnly or A.canQueuePick(d)) and otherSlot(d) then
            appendVote(d)
            added=added+1
        end
    end
    if added==0 then return true,lcOnly and L["No more council picks to queue."] or L["No more available slots to queue."] end
    return true,L("{1} {1|slot added to the vote queue.|slots added to the vote queue.}",added)
end

-- GetItemInfo can be cold even when a loot slot already has a link.
-- Read on demand, including at the final click. Never cache a miss.
local function binding(id)
    local get=C_Item and C_Item.GetItemInfo or GetItemInfo
    if not get then return end
    local ok,name,_,quality,_,_,_,_,_,_,_,_,class,sub,bind=pcall(get,id)
    if ok and name then return bind,class,sub,quality end
end
A.lootFilters={
    {key="boe",title=N"BoE gear",skip=N"Skip BoE gear",detail=N"Weapons and armor that bind on equip"},
    {key="materials",title=N"Trade goods",skip=N"Skip trade goods",detail=N"Crafting materials and components"},
    {key="recipes",title=N"Recipes",skip=N"Skip recipes",detail=N"Unbound or bind-on-use recipes"},
    {key="consumables",title=N"Consumables",skip=N"Skip consumables",detail=N"Food, potions and other consumables"}
}
function A.freshPriorities()
    return A.db.loot and not A.db.stale and A.sweepImport==A.db.loot
end

-- Only the purpose is saved. Recipients, rotation and delivery still belong
-- to Handoffs. Never attach a local suggestion to a drop or shared round.
local function routeKey(id)
    return type(id)=="number" and id>0 and id<=99999999 and id%1==0
end
local function routeKind(kind) return kind=="Bank" or kind=="DE" end
function A.routeId(text)
    if type(text)=="string" then return A.itemInput(text) end
end
function A.itemRoute(id)
    local routes=A.db.itemRoutes
    local kind=routeKey(id) and type(routes)=="table" and routes[id]
    if routeKind(kind) then return kind end
end
function A.routeRows()
    local rows={}
    if type(A.db.itemRoutes)=="table" then
        for id,kind in pairs(A.db.itemRoutes) do
            if routeKey(id) and routeKind(kind) then rows[#rows+1]={id=id,kind=kind} end
        end
        table.sort(rows,function(a,b) return a.id<b.id end)
    end
    return rows
end
function A.initItemRoutes()
    local rows=A.routeRows()
    A.db.itemRoutes={}
    for i=1,math.min(#rows,200) do
        local row=rows[i]
        A.db.itemRoutes[row.id]=row.kind
    end
end
function A.setItemRoute(id,kind,old)
    if not routeKey(id) then return false,L["Enter one item ID or link."] end
    if kind~=nil and not routeKind(kind) then return false,L["Choose Bank or DE."] end
    if A.itemRoute(id)~=old then return false,L["Route changed. Check this item again."] end
    if old==kind then return false,L["Route unchanged."] end
    if not old and #A.routeRows()>=200 then return false,L["Remove a route first. Limit 200."] end
    if type(A.db.itemRoutes)~="table" then A.db.itemRoutes={} end
    A.db.itemRoutes[id]=kind
    return true,kind and (L("Saved #{1} for {2}.",id,kind)) or (L("Removed route for #{1}.",id))
end

function A.skipProtection(id,quality)
    local claims,hard=A.claims(id)
    if hard then return A.hardLabel(id,L["Hard reserve"]),true end
    for _,claim in ipairs(claims) do
        if claim.origin=="LC" then return A.db.stale and N"Update picks" or N"Council pick",true end
    end
    if #claims>0 then return L("{1} {1|wish|wishes}",#claims),true end
    if quality==nil then quality=select(4,binding(id)) end
    if quality and quality>=5 then return N"Legendary+" end
end

function A.skipText()
    local ids={}
    for id in pairs(A.db.skipItems or {}) do ids[#ids+1]=id end
    table.sort(ids)
    return table.concat(ids,", ")
end

-- Keep this below the editor's limit so even a truncated paste fails closed.
A.skipPasteLimit=32768
local function skipInput(text)
    if type(text)~="string" then return nil,L["Paste item IDs or links."] end
    if #text>A.skipPasteLimit then return nil,L["Paste up to 32 KB of item IDs or links."] end
    local ids,count,duplicates,pos={},0,0,1
    while true do
        local first=text:find("[^%s,;]",pos)
        if not first then break end
        local last
        if text:sub(first,first)=="|" then
            -- Links can have spaces and punctuation inside the display name.
            -- Let itemInput validate the complete link, including color codes.
            local _,finish=text:find("|h%[[^|]+%]|h",first)
            last=finish
            if last and text:sub(last+1,last+2)=="|r" then last=last+2 end
        else
            last=(text:find("[%s,;]",first) or #text+1)-1
        end
        local id=last and A.itemInput(text:sub(first,last))
        if not id or last<#text and not text:sub(last+1,last+1):find("[%s,;]") then
            return nil,L("Invalid item ID or link at entry {1}.",(count+duplicates+1))
        end
        if ids[id] then duplicates=duplicates+1
        else
            count=count+1
            if count>200 then return nil,L["Paste up to 200 distinct item IDs."] end
            ids[id]=true
        end
        pos=last+1
    end
    if count==0 then return nil,L["Paste at least one item ID or link."] end
    return ids,duplicates
end

function A.previewSkips(text,mode)
    if mode~="add" and mode~="remove" and mode~="replace" then return nil,L["Choose Add, Remove or Replace."] end
    local input,duplicates=skipInput(text)
    if not input then return nil,duplicates end
    local db,loot,stale=A.db,A.db.loot,A.db.stale
    local before,after,ids={},{},{}
    local preview={rows={},added=0,removed=0,total=0,duplicates=duplicates,before=0,protected=0}
    for id in pairs(db.skipItems or {}) do
        before[id],ids[id]=true,true
        preview.before=preview.before+1
        if mode~="replace" then after[id]=true end
    end
    for id in pairs(input) do
        ids[id]=true
        if mode=="remove" then after[id]=nil else after[id]=true end
    end
    for _ in pairs(after) do preview.total=preview.total+1 end
    if preview.total>200 then return nil,L["Skip list would exceed 200 items."] end
    for id in pairs(ids) do
        local change
        if after[id] then
            if before[id] then change=N"Keep"
            else change=N"Add" preview.added=preview.added+1 end
        elseif before[id] then
            change=N"Remove"
            preview.removed=preview.removed+1
        else change=N"Absent" end
        local reason=A.skipProtection(id)
        if reason and after[id] then preview.protected=preview.protected+1 end
        preview.rows[#preview.rows+1]={id=id,change=change,reason=reason}
    end
    table.sort(preview.rows,function(a,b)
        local left,right=before[a.id]~=after[a.id],before[b.id]~=after[b.id]
        if left~=right then return left end
        return a.id<b.id
    end)
    local applied=false
    function preview.valid(draft)
        if applied or draft~=text or A.db~=db or db.loot~=loot or db.stale~=stale then return false end
        local count=0
        for id,enabled in pairs(db.skipItems or {}) do
            if not enabled or not before[id] then return false end
            count=count+1
        end
        return count==preview.before
    end
    function preview.apply(draft)
        if not preview.valid(draft) then return false,L["Skip list or priorities changed. Preview again."] end
        if preview.added+preview.removed==0 then return false,L["No changes to the skip list."] end
        -- Item data can arrive after preview. Recheck on click, never on every redraw.
        for _,row in ipairs(preview.rows) do
            if A.skipProtection(row.id)~=row.reason then return false,L["Item protection changed. Preview again."] end
        end
        applied=true
        db.skipItems=after
        return true,L("Skip list saved. Added {1}, removed {2}.",preview.added,preview.removed)
    end
    return preview
end

local function skipReason(id,quality,master,retryFilters)
    if quality>=5 then return end
    local manual=not retryFilters and A.db.skipItems and A.db.skipItems[id]
    local filters=retryFilters or master and A.db.filters
    if not manual and not (filters and next(filters) and A.freshPriorities()) then return end
    local claims,hard=A.claims(id)
    if hard or #claims>0 then return end
    local bind,class,_,cached=binding(id)
    if cached and cached~=quality then return end
    if manual then return L["Skipped by item ID"] end
    if not cached or bind==nil or class==nil then return nil,true end
    if bind~=0 and bind~=2 and bind~=3 then return end
    if bind==2 and (class==2 or class==4) and filters.boe then return L["Filter"].." • "..L["BoE gear"] end
    if class==7 and filters.materials then return L["Filter"].." • "..L["Trade goods"] end
    if class==9 and filters.recipes then return L["Filter"].." • "..L["Recipes"] end
    if class==0 and filters.consumables then return L["Filter"].." • "..L["Consumables"] end
end
-- Snapshot this character's intake choice for the entire loot window.
-- Rechecks and priority imports must respect the same decision.
function A.queueMode()
    local mode=A.db.queueMode
    if mode==nil or mode=="auto" then return "auto" end
    return mode=="ask" and "ask" or "off"
end
local function queueMaster(slot,row)
    row.pendingFilters=nil
    if row.filtered and row.state~="Review" then row.override=true end
    local d=newDrop(row.link,"Master")
    d.boss,d.instance,d.splitScope=row.boss,A.sweep.instance,A.sweep.splitScope
    d.slot,d.quality=slot,row.quality
    row.dropId=d.id
    A.drops[slot]=d
    row.state,row.reason,row.filtered=N"Master",L["Queued for council"],nil
end
local function routeMaster(scan,slot,row)
    row.state,row.filtered,row.override,row.pendingFilters=N"Skipped",nil,nil,nil
    if scan.mode=="off" then
        row.reason=L["Loot queue off"]
        return
    end
    local reason,pending=skipReason(row.item,row.quality,true)
    row.reason=reason
    if row.reason then row.filtered=true
    elseif scan.mode=="ask" then
        row.state,row.reason,row.filtered=N"Review",L["Waiting for approval"],true
        if pending then
            -- Settings edited after this scan apply to the next window only.
            row.pendingFilters={}
            for key,enabled in pairs(A.db.filters) do row.pendingFilters[key]=enabled end
            row.reason=L["Check the item again"]
        end
    else
        queueMaster(slot,row)
        return true
    end
end
-- A recheck is valid for one uninterrupted tenure and one open window.
-- Only reconsider originally eligible master slots. Never retry a pickup.
function A.recheckLoot(ticket)
    local scan=A.sweep
    if not ticket or not scan or ticket~=scan.recheck or not scan.invalid or not A.window
        or A.demo or A.pending or A.active or not A.master or not A.liveHost()
        or not scan.threshold or scan.threshold~=threshold() or scan.instance~=GetInstanceInfo() then
        return false,L["Loot changed. Reopen the window as master looter."]
    end
    scan.recheck,scan.invalid=nil,nil
    local queued=0
    for slot,row in ipairs(scan) do
        if row.council then
            local why,link,item,quality
            if slot<=GetNumLootItems() then why,link,item,quality=slotInfo(slot) end
            row.state,row.filtered=N"Skipped",nil
            if row.unsettled then
                row.reason=L["Check in game who got this"]
            elseif why or row.removed or row.link~=link or row.item~=item or row.quality~=quality then
                row.reason=L["Slot changed • reopen loot"]
                row.council=nil
            elseif routeMaster(scan,slot,row) then
                queued=queued+1
            end
        end
    end
    A.sweepChanged(true)
    if queued>0 then return true end
    if scan.mode=="ask" and A.filteredCount(scan)>0 then return true,L["Review remaining drops in Loot check."] end
    return true,L["Nothing queued. See Loot check for details."]
end
function A.filteredCount(scan)
    if not scan or scan~=A.sweep or scan.invalid or not A.window then return 0,0,0 end
    local n,ready,pending=0,0,0
    for _,row in ipairs(scan) do
        if row.filtered then
            n=n+1
            if row.state=="Review" then
                ready=ready+1
                if row.pendingFilters then pending=pending+1 end
            end
        end
    end
    return n,ready,pending
end
-- Only rebuild the local queue. A later award goes through the normal live
-- candidate, slot and authority checks, even for two identical links.
local function restoreFiltered(scan,onlySlot,claimedOnly)
    if A.filteredCount(scan)==0 or A.demo or not A.master or not A.liveHost()
        or (A.pending and not claimedOnly) or not scan.threshold or scan.threshold~=threshold()
        or scan.instance~=GetInstanceInfo() then return 0,L["Reopen loot as master looter."] end
    local reviewOnly=scan.mode=="ask" and not onlySlot and not claimedOnly
    local restored,changed,filtered,waiting=0,0,0,0
    for slot,row in ipairs(scan) do
        if row.filtered and (not onlySlot or slot==onlySlot) and not (A.pending and A.pending.d.slot==slot)
            and (not reviewOnly or row.state=="Review") and (not claimedOnly or row.state~="Review") then
            local why,link,item,quality
            if slot<=GetNumLootItems() then why,link,item,quality=slotInfo(slot) end
            if row.council and not why and not row.removed and not row.unsettled and not A.drops[slot]
                and row.link==link and row.item==item
                and quality==row.quality and quality>=scan.threshold then
                -- Retry only on explicit bulk approval. Never pull a queued item
                -- back out of an active round when the item cache fills.
                local reason,pending,claimed
                if reviewOnly and row.pendingFilters and scan.splitScope==A.splitScope() then
                    reason,pending=skipReason(item,quality,true,row.pendingFilters)
                elseif claimedOnly then
                    local claims,hard=A.claims(item)
                    claimed=hard or #claims>0
                end
                if reason then
                    row.state,row.reason,row.pendingFilters=N"Skipped",reason,nil
                    filtered=filtered+1
                elseif pending then
                    waiting=waiting+1
                elseif not claimedOnly or claimed then
                    if claimedOnly and scan.mode=="ask" then
                        row.state,row.reason=N"Review",L["Waiting for approval"]
                    else
                        queueMaster(slot,row)
                    end
                    restored=restored+1
                end
            else
                row.state,row.filtered,row.reason=N"Skipped",nil,L["Slot changed • reopen loot"]
                changed=changed+1
            end
        end
    end
    if restored+changed+filtered>0 then A.sweepChanged(true) end
    if changed>0 then return restored,L("{1} queued. Reopen loot to check changed slots.",restored) end
    if waiting+filtered>0 then
        local text=L("{1} queued, {2} filtered.",restored,filtered)
        if waiting>0 then text=text.." "..L("Waiting for data on {1}. Try Queue ready again.",waiting) end
        return restored,text
    end
    if onlySlot then return restored,restored==1 and L("Slot {1} queued for review.",onlySlot) or L["Slot no longer skipped."] end
    return restored,L("{1} queued for review. Check Loot for council decisions.",restored)
end
function A.restoreFiltered(scan,onlySlot)
    return restoreFiltered(scan,onlySlot,false)
end
function A.restoreClaimed()
    return restoreFiltered(A.sweep,nil,true)
end
local function restriction(id,junk,roll,expectedQuality)
    local bind,class,sub,quality=binding(id)
    if quality and quality>=5 then return L["Legendary or higher"] end
    if expectedQuality and quality and quality~=expectedQuality then return L["Check item quality"] end
    if junk and quality and quality>1 then return L["Check item quality"] end
    if class==12 or bind==4 or bind==5 then return N"Quest item" end
    if class==17 or (class==15 and sub==2) then return N"Companion pet" end
    if class==9 and (roll or junk or bind==1) then return N"Recipe" end
    if type(class)~="number" or class<0 or (class==15 and not sub) or bind==nil then return N"Unknown binding" end
    if bind==1 then
        if junk or (class~=2 and class~=4) then return L["Binds on pickup"] end
        return nil,L["Binds on pickup. Check raid trading rules first."]
    end
    if bind~=0 and bind~=2 and bind~=3 then return N"Restricted binding" end
end

local function routeBag(r,d)
    if not r.bagRoster or r.bagRoster~=A.councilRoster() or A.tradeOpen() or d.slot
        or type(d.link)~="string" or tonumber(d.link:match("item:(%d+)"))~=d.item
        or type(d.guid)~="string" or d.guid=="" or d.partner or d.returnedFrom or d.tradeConflict or d.receipt then return end
    for _,other in pairs(A.db.held) do
        if other~=d and other.guid==d.guid then return end
    end
    local ok,_,slot=A.checkHeld(d)
    if not ok or tonumber(slot.link:match("item:(%d+)"))~=d.item or select(2,A.tradeWindow(slot)) then return end
    local info=C_Container.GetContainerItemInfo(slot.bag,slot.slot)
    return info and (info.quality==nil or info.quality==d.quality) and A.bagGUID(slot.bag,slot.slot)==d.guid
end

function A.roundRoute(r)
    local kind=r and A.itemRoute(r.item)
    if not kind then return end
    local d=A.drop
    if r~=A.active or not d or r.call or r.gameRoll or r.rollNo or r.rolling or d.roll or d.award
        or A.pending or r.item~=d.item or r.source~=d.source or (d.source~="Master" and d.source~="Bag") then
        return nil,L["Check round"]
    end
    if r.host~=A.me or not A.liveHost() then return nil,L["Master looter only"] end
    if not A.db.loot then return nil,L["Import priorities"] end
    if not A.freshPriorities() or r.stale then return nil,L["Refresh priorities"] end
    -- Check the import itself, including claims for people outside the raid.
    local claims,hard,issue=A.dropClaims(d)
    if issue or r.splitIssue or d.splitScope~=A.splitScope() then return nil,L["Check raid group"] end
    if hard or r.hard then return nil,L["Hard reserve"] end
    if #claims>0 or r.preassigned or next(r.tiers) then return nil,L["On a player's list"] end
    if r.conflict then return nil,L["Last one not handed over yet"] end
    if A.db.skipItems and A.db.skipItems[d.item] then return nil,L["Skipped by ID"] end
    local q=d.quality
    if type(q)~="number" or q<0 or q%1~=0 or r.quality~=q then return nil,L["Check quality"] end
    if q>=5 then return nil,L["Legendary+"] end
    local reason=restriction(d.item,false,false,q)
    if reason then return nil,reason end
    if d.source=="Master" then
        if d.slot~=r.lootSlot or not A.masterCopy(d) or r.unconfirmed then return nil,L["Check slot"] end
    elseif not routeBag(r,d) then return nil,L["Check bag"] end
    return kind
end

local function holdReason(scan,id)
    local loot=A.db.loot
    if scan.splitScope~=A.splitScope() or loot and loot.splitChanged then return L["Raid group changed"] end
    local key=tostring(id)
    if loot and loot.hard[key] then return N"Hard reserve" end
    if loot and loot.items[key] and #loot.items[key]>0 then return L["On a player's list"] end
    if A.db.skipItems and A.db.skipItems[id] then return L["Skipped by item ID"] end
    if scan.bypass then return L["This corpse was skipped"] end
    if scan.auto then return N"Game auto-loot" end
    if not A.db.junk then return L["Junk loot is off"] end
    local grouped=IsInGroup()
    if grouped then
        if not A.liveHost() then return L["Master looter only"] end
        if not loot then return L["Import raid priorities"] end
        if A.db.stale or A.sweepImport~=loot then return L["Refresh raid priorities"] end
    end
    if scan.grouped~=grouped or scan.priorities~=loot then return L["Group or priorities changed"] end
    return restriction(id,true)
end
local function attempt(scan,slot,row)
    if slot>GetNumLootItems() then row.state,row.reason=N"Skipped",L["Slot no longer available"] return end
    local reason,link,_,quality=slotInfo(slot)
    if reason or row.removed or link~=row.link or quality~=row.quality or threshold()~=scan.threshold then
        row.state,row.reason=N"Skipped",L["Slot or threshold changed"]
        return
    end
    reason=holdReason(scan,row.item)
    if reason then row.state,row.reason=N"Skipped",reason return end
    row.state,row.reason=N"Requested",L["Waiting for the game"]
    scan.requests=scan.requests+1
    local ok,result=pcall(LootSlot,slot)
    if (not ok or result==false) and not row.removed then
        row.state,row.reason=N"Failed",L["Loot request rejected"]
    end
end
local sweepSerial=0
function A.lootOpened(auto)
    if A.demo then return end
    if A.window then return end
    A.suspendBagVotes()
    A.sheets.clear(true)
    A.clearNext()
    if A.pending and A.pending.closed then
        local p=A.pending
        A.pending=nil
        if p.quiet then A.invalidate() else A.close("Interrupted") end
        A.notice(A.deferPickup(p.d,p) and L["Unconfirmed pickup. Choose Review pickup in Loot."]
            or L["The loot window closed before the game confirmed. Check who got the item in game."])
    end
    A.window=true
    A.drops={}
    local scan={threshold=threshold(),auto=auto,grouped=IsInGroup(),priorities=A.db.loot,requests=0,cleared=0}
    sweepSerial=sweepSerial+1
    scan.serial=sweepSerial
    scan.mode=A.queueMode()
    scan.instance,scan.splitScope=GetInstanceInfo(),A.splitScope()
    scan.bypass,A.pausePickup=A.pausePickup,nil
    A.sweep=scan
    for slot=1,GetNumLootItems() do
        local reason,link,item,quality,name,texture=slotInfo(slot)
        local title=link and link:match("%[(.-)%]") or name
        if not title or title=="" then title=item and L("Item {1}",item) or L["Other loot"] end
        local row={title=A.clean(title,256),link=link,item=item,quality=quality,state=N"Skipped",boss=item and A.recorder.slotBoss(slot)}
        if type(texture)=="number" and texture>0 then row.texture=texture end
        scan[slot]=row
        if not reason then
            row.council=scan.mode~="off" and scan.threshold and quality>=scan.threshold and A.master
            local master=row.council and A.liveHost()
            if not scan.threshold then reason=L["Unknown threshold"]
            elseif master then
                routeMaster(scan,slot,row)
                reason=row.reason
            elseif scan.mode=="off" and quality>=scan.threshold and A.master then reason=L["Loot queue off"]
            elseif skipReason(item,quality,false) then reason=L["Skipped by item ID"]
            elseif quality>1 or quality>=scan.threshold then reason=L["Outside junk range"]
            else
                reason=holdReason(scan,item)
                if not reason then row.state=N"Ready" end
            end
        end
        row.reason=reason
    end
    for slot=#scan,1,-1 do
        if A.sweep~=scan or scan.invalid or not A.window then return end
        local row=scan[slot]
        if row.state=="Ready" then attempt(scan,slot,row) end
    end
    if A.sweep~=scan or not A.window then return end
    scan.priorities=nil
    A.sweepChanged()
    if next(A.drops) or A.filteredCount(scan)>0 then A.offerLoot() end
end

function A.rollStart(id,duration,waiting)
    if type(id)~="number" or id<0 then return end
    A.waitingRolls=A.waitingRolls or {}
    local pending=A.waitingRolls
    if waiting and pending[id]~=waiting then return end
    pending[id]=nil
    local link=GetLootRollItemLink(id)
    if not link then
        waiting=waiting or {since=GetTime(),attempt=0,splitScope=A.splitScope()}
        if waiting.attempt<4 then
            waiting.attempt=waiting.attempt+1
            pending[id]=waiting
            C_Timer.After(.1*waiting.attempt,function()
                if A.waitingRolls==pending and not A.demo then A.rollStart(id,duration,waiting) end
            end)
        end
        return
    end
    local d=newDrop(link,"Roll")
    if not d then return end
    d.boss=A.recorder.itemBoss(d.item,true)
    if waiting then d.splitScope=waiting.splitScope end
    local ms=GetLootRollTimeLeft and GetLootRollTimeLeft(id)
    if not ms and type(duration)=="number" then
        ms=duration>0 and duration<=300 and duration*1000 or duration
        if waiting then ms=ms-(GetTime()-waiting.since)*1000 end
    end
    if not ms or ms<=0 then return end
    local old=A.rolls[id]
    if old and old.link==link and old.deadline>GetTime()
        and math.abs(old.deadline-GetTime()-ms/1000)<=5 then return end
    local sent=A.db.rolled and A.db.rolled[id]
    if sent and sent.item==d.item and sent.expires>GetServerTime()
        and math.abs(sent.expires-GetServerTime()-ms/1000)<=5 then return end
    d.deadline=GetTime()+ms/1000
    d.roll=id
    if GetLootRollItemInfo then d.quality=select(4,GetLootRollItemInfo(id)) end
    A.group.started(d)
    A.rolls[id]=d
    A.offerLoot()
    local delay=ms/1000
    C_Timer.After(delay+1,function()
        if A.rolls[id]==d then A.rolls[id]=nil A.syncChanged("round") end
        A.group.finish(d)
    end)
end
function A.roll(d,choice)
    if A.rolls[d.roll]~=d or not (choice==0 or choice==1 or choice==2 or choice==3) then return false,L["Roll ended."] end
    if not A.demo then
        if GetLootRollItemLink(d.roll)~=d.link or GetTime()>=d.deadline or (GetLootRollTimeLeft and (GetLootRollTimeLeft(d.roll) or 0)<=0) then return false,L["Roll expired."] end
        local need,greed,shard=select(6,GetLootRollItemInfo(d.roll))
        if (choice==1 and not need) or (choice==2 and not greed) or (choice==3 and not shard) then return false,L["Roll type unavailable."] end
        local ok,result=pcall(RollOnLoot,d.roll,choice)
        if not ok or result==false then return false,L["Game refused the roll. Check the game window."] end
    end
    d.submitted=choice
    A.group.submitted(d)
    if A.rolls[d.roll]==d then A.rolls[d.roll]=nil end
    if A.selectedRoll==d.roll then A.selectedRoll=nil end
    return true,L["Roll sent. The game picks the winner."]
end

-- The game decides tradability. Never recommend collecting a legendary
-- for redistribution, even if a cached base item has a lower quality.
function A.directOnly(d)
    if not d or A.demo or d.source=="Bag" then return end
    local q=d.quality
    if q and q>=5 then return L("Legendary or higher  #{1}. Award directly.",d.item) end
    if not q or q<0 then return L("Unknown quality  #{1}. Award directly.",d.item) end
    local reason,warning=restriction(d.item,false,d.roll)
    if reason then return reason.."  "..L("#{1}. Award directly.",d.item) end
    return nil,warning
end
-- Host-only preview. Candidate indexes are sparse and vary by slot.
-- An empty API result is inconclusive. Never trust a cached index for GiveMasterLoot.
function A.scanCandidates(r,d)
    if not d or d.source~="Master" or not d.slot or A.demo or r.host~=A.me then return end
    r.eligible=nil
    r.unconfirmed=true
    if not _G.GetMasterLootCandidate or not A.window or A.drops[d.slot]~=d then return end
    local eligible={}
    for i=1,40 do
        local raw=GetMasterLootCandidate(d.slot,i)
        local name=raw and A.resolve(raw)
        if name then eligible[name]=true end
    end
    if next(eligible) then r.eligible,r.unconfirmed=eligible,nil end
end
function A.recheckCandidates(slot)
    if A.rail and (A.rail.tab=="Hold" or A.rail.tab=="Copies") then A.invalidate() end
    local r,d=A.active,A.drop
    if not r or not d or r.call or r.host~=A.me or (slot and d.slot~=slot) then return end
    A.scanCandidates(r,d)
    A.invalidate()
end
function A.unavailable(name,r)
    local u=A.units[name]
    if not A.liveMember(name) then return N"Check name" end
    if not A.demo and _G.UnitIsConnected and not UnitIsConnected(u) then return N"Offline" end
    if r and r.eligible and not r.eligible[name] then return N"Not eligible" end
    if r and r.unconfirmed then return N"Check slot" end
end

-- A slot clearing alone does not identify a winner. Require a separate
-- operator check before writing history, and a new bag GUID before deferring.
local function handoff(d,name,later,award,quiet)
    if not A.masterCopy(d) then return false,L["Loot slot changed or locked. Reopen loot."] end
    local candidate,before
    if not A.demo then
        if name==A.me and (not C_Container or not C_Item or not C_Item.GetItemGUID or not ItemLocation) then
            return false,L["This client cannot track personal bag items."]
        end
        if not _G.GetMasterLootCandidate then return false,L["This game version cannot show who may get the item."] end
        for i=1,40 do
            local n=GetMasterLootCandidate(d.slot,i)
            if n and A.resolve(n)==name then candidate=i break end
        end
        if not candidate then
            A.recheckCandidates(d.slot)
            return false,L["This player cannot get this item."]
        end
        if name==A.me then
            local incomplete
            before,incomplete=bags(d.item)
            if incomplete then return false,L["Wait for existing copies in your bags to load."] end
        end
    end
    local p={d=d,award=award,later=later,before=before,quiet=quiet,ambiguousBag=before and A.overlapPickup(d)}
    A.pending=p
    if A.demo then
        A.cleared(d.slot)
    else
        A.beginReceipt(p)
        local ok,result=pcall(GiveMasterLoot,d.slot,candidate)
        if not ok or result==false then A.pending=nil return false,L["The game refused to give out the item."] end
        C_Timer.After(6,function()
            if A.pending==p then
                A.pending=nil
                if p.cleared and not p.detached and not p.quiet then A.close("Interrupted") end
                A.notice(p.cleared and A.deferPickup(p.d,p) and L["Bag match failed. Choose Review pickup in Loot."]
                    or L["No loot confirmation. Check the game before retrying."])
                A.refresh()
            end
        end)
    end
    return true,A.demo and L["Practice only. Item given out."] or L["Waiting for loot confirmation."]
end

-- Collection starts no council round, so completion cannot close or publish one.
function A.holdDrop(d,scan,slot,priorities,warning)
    if A.demo or not A.liveHost() or A.unavailable(A.me) or A.active or A.pending or A.tradeOpen() then
        return false,L["Check the master looter and finish the current decision or trade."]
    end
    if A.checkingRules() then return false,L["Checking the voting rules with the previous master looter."] end
    if A.councilReview or A.loadingCouncil then return false,L["Voting waits. Check who votes in Settings."] end
    if not d or d.source~="Master" or not slot or slot~=d.slot or scan~=A.sweep or A.drops[slot]~=d then
        return false,L["Loot changed. Check the queue again."]
    end
    local _,hard,issue=A.dropClaims(d)
    if issue or hard or priorities~=A.db.loot then return false,L["Check the reserves in the loot queue."] end
    local why,caution=A.directOnly(d)
    if why then return false,why end
    if warning~=caution then return false,L["Binding changed. Check this item again."] end
    return handoff(d,A.me,true,nil,true)
end

function A.give(name,later,reason,reserveCopy,rotationRevision)
    local d=A.drop
    if not d or d.roll or not A.liveHost() or A.pending or not A.active or A.active.host~=A.me then return false,L["No open master or bag item."] end
    -- Only the Handoffs review supplies a revision, even for a fixed list.
    -- Choosing Bank or DE in the regular Award dialog stays independent.
    if rotationRevision~=nil and (later or (reason~="Bank" and reason~="DE")
        or A.handoffRevision(reason)~=rotationRevision) then return false,L["Check the bank / disenchant list again."] end
    if later then
        local why=A.directOnly(d)
        if why then return false,why end
        name=A.me
    end
    if not name or A.unavailable(name) then return false,L["Choose a connected raid member."] end
    local award,why
    if not later then
        award,why=A.awardInfo(name,reason,reserveCopy)
        if not award then return false,why end
        if rotationRevision~=nil then
            local guid=A.demo and A.handoffGUID(name) or award.recipientGUID
            local ok,msg=A.checkHandoff(reason,A.active,d,name,guid,true)
            if not ok then return false,msg end
            if A.handoffRotates(reason) then
                award.handoff={kind=reason,revision=rotationRevision,name=name,guid=guid}
            end
        end
    end
    if d.source=="Bag" then
        if later or d.award or A.db.held[d.id]~=d then return false,L["Check the item in Loot before awarding it."] end
        if not A.demo then
            local ok,msg=A.checkHeld(d,name)
            if not ok then return false,msg end
        end
        d.award,d.partner=award,nil
        A.owed.changed()
        A.holdRollDelivery(d)
        A.close()
        if name==A.me then return true,L["You keep this one. Choose Check it in Loot to save the award."] end
        return true,L("Trade it to {1}. Then choose Check it in Loot to save the award.",name)
    end
    return handoff(d,name,later,award)
end
function A.checkBags(saving)
    local p=A.pending
    if not p or not (p.later or p.before) then return end
    if not p.cleared then
        if not saving and p.before then A.newBagCopy(p.d,p) end
        return
    end
    local match=A.demo and p.d.id or A.newBagCopy(p.d,p)
    if not match then
        if saving then return A.deferPickup(p.d,p) end
        return
    end
    local d=p.d
    d.source,d.guid,d.slot=p.later and "Bag" or "Verify",match,nil
    if not p.later then d.award=p.award end
    A.db.held[d.id]=d
    if not p.quiet then A.holdRollDelivery(d) end
    A.pending=nil
    if saving then return end
    if p.later then A.watchTrades() end
    if not p.quiet and not p.detached then A.close() else A.invalidate() end
    A.notice(L(p.later and "{1} is in your bags. Check its trade timer." or "{1} received. Choose Check it in Loot.",d.title))
end
function A.cleared(slot)
    A.dequeueVote(A.drops[slot])
    local scan=A.sweep
    local row=scan and A.window and scan[slot]
    if row and not row.removed then
        row.removed=true
        if row.filtered then
            row.state,row.filtered,row.reason=N"Skipped",nil,L["Slot removed after skip"]
            A.sweepChanged(true)
        elseif row.state=="Requested" then
            row.state,row.reason=N"Cleared",L["Slot removed after request"]
            scan.cleared=scan.cleared+1
            A.sweepChanged()
        end
    end
    local d=A.drops[slot]
    if not d and not A.window and A.pending and A.pending.closed and A.pending.d.slot==slot then
        d=A.pending.d
        A.pending.closed=nil
    end
    if not d then return end
    A.drops[slot]=nil
    local p=A.pending
    if p and p.d==d then
        -- Keep the origin after clearance for local review. It is never a
        -- live loot slot or evidence that a specific player got the item.
        d.originSlot=slot
        if p.later or p.before then
            p.cleared=true
            A.checkBags()
        else
            d.source,d.award,d.slot="Verify",p.award,nil
            if not A.demo then A.watchReceipt(p) end
            A.db.held[d.id]=d
            A.holdRollDelivery(d)
            A.pending=nil
            A.close()
            if not A.demo then A.reportReceipt(d) end
        end
    elseif A.drop==d then A.close("Interrupted") end
    A.syncChanged("round",true)
    A.bagsChanged()
end
function A.verify(d,manual)
    if A.db.held[d.id]~=d or not d.award then return false,L["Nothing left to hand over."] end
    if A.recipientChanged(d.award) then return false,L["Player changed. Check the character in game. No award saved."] end
    if d.receipt and d.receipt~=d.award.player then
        return false,L("Loot went to {1} instead of {2}. No award saved.",d.receipt,d.award.player)
    end
    if d.direct and not d.receipt then
        if A.waitingReceipt(d) then return false,L["Waiting for loot chat. Check again in a few seconds."] end
        if not manual then return false,L["Check in game who got it."],"missingReceipt" end
        d.award.manual=true
    end
    if (d.source=="Bag" or d.guid) and not A.demo then
        if not C_Container or not C_Item or not C_Item.GetItemGUID or not ItemLocation then
            return false,L["This game version cannot check your bags."]
        end
        if d.returnedFrom then return false,L["Item returned after trade. Check the copy in Trades."] end
        if d.award.partnerChanged then return false,L["Trade partner changed. No award saved."] end
        if d.tradeConflict then return false,L("The trade with {1} is unclear. No award saved.",d.tradeConflict) end
        if d.partner and d.partner~=d.award.player then return false,L("Wrong trade partner: {1}. No award saved.",d.partner) end
        for _,e in ipairs(A.db.history) do
            if e.guid and e.guid==d.guid then return false,L["This copy was already recorded."] end
        end
        local held,uncertain=A.locateHeld(d)
        if uncertain then return false,L["Bag data incomplete. Wait for the item to load."] end
        if d.award.player~=A.me and held then return false,L["Item is still in your bags."] end
        if d.award.player~=A.me and (not d.partner or d.award.nameOnly) then
            if A.inTrade(d) then return false,L["Wait for the current trade to finish."] end
            if not manual then return false,L["The addon did not see a trade. Ask the player if they have it."],"unobserved" end
            d.award.manual=true
        end
        if d.award.player==A.me and not held then return false,L["Original bag item missing."] end
    end
    if not A.record(d,d.award) then return false,L["Already saved."] end
    return true,L["Award saved."]
end
function A.lootClosed()
    A.clearNext()
    if A.window and A.sweep then
        A.sweep.recheck=nil
        A.sweep.priorities=nil
        for _,row in ipairs(A.sweep) do
            if row.state=="Requested" then row.state,row.reason=N"Unconfirmed",L["Loot closed too early"]
            elseif row.state=="Ready" then row.state,row.reason=N"Skipped",L["Window closed early"] end
        end
        A.sweepChanged()
    end
    A.window=false
    A.drops={}
    if A.pending then
        if not A.pending.cleared then
            local p=A.pending
            p.closed=true
            C_Timer.After(.6,function()
                if A.pending==p and p.closed then
                    A.pending=nil
                    if p.quiet then A.invalidate() else A.close("Interrupted") end
                    A.notice(A.deferPickup(p.d,p) and L["No slot confirmation. Choose Review pickup in Loot."]
                        or L["The game did not confirm. Check in game who got the last item."])
                end
            end)
        end
        return
    end
    if A.drop and A.drop.source=="Master" then A.close("Interrupted")
    else A.syncChanged("round") end
end
