local _,A=...
local L=A.L
local UnitGUID=A.safe.UnitGUID
local G={}
A.group=G

-- Group loot remains a personal game action. A call never invokes RollOnLoot
-- on receipt. Every peer must find the same live roll, item and deadline.
function G.validate(r,sender,localName)
    assert(type(r.gameRoll)=="number" and r.gameRoll>=0 and r.gameRoll<=2147483647 and r.gameRoll%1==0)
    assert(type(r.ends)=="number" and math.abs(GetServerTime()-r.ends)<900)
    if r.call then r.call=localName(r.call,sender) end
    assert(r.collect==nil or (r.collect==true and r.call==sender))
end
function G.match(r)
    if not r or r.source~="Group" then return end
    local d=A.rolls[r.gameRoll]
    if not d or d.ambiguous or d.item~=r.item or d.deadline<=GetTime() then return end
    if math.abs(d.deadline-GetTime()-(r.ends-GetServerTime()))>5 then return end
    return d
end
function G.canOpen(d)
    return not A.demo and not A.master and A.liveHost() and A.me==A.leader and
        A.rolls[d.roll]==d and d.deadline>GetTime()+2 and not d.ambiguous and
        GetLootRollItemLink(d.roll)==d.link
end
local function active()
    local d=A.drop
    if d and d.roll and A.active and A.active.source=="Group" and A.host() then return d end
end
local function stop(d,message)
    if active()~=d then return end
    A.close()
    A.notice(message)
end

-- Loot chat has no slot or GUID. Only watch a live master request and a
-- short window after its clearance. Keep attempts out of SavedVariables so
-- a timeout, retry or reload cannot inherit an old pending observation.
local watching={}
local function sameCopyType(d,item,link)
    return d.item==item and A.itemSuffix(d.link)==A.itemSuffix(link)
end
local function overlap(d)
    local found=false
    for other,p in pairs(watching) do
        if A.db.held[other.id]==other and sameCopyType(other,d.item,d.link) then
            p.ambiguous=true
            found=true
        end
    end
    return found
end
function A.beginReceipt(p)
    p.ambiguous=overlap(p.d)
    for _,roll in pairs(A.rolls) do
        if sameCopyType(roll,p.d.item,p.d.link) then p.ambiguous,roll.ambiguous=true,true end
    end
    for _,roll in pairs(A.db.rolled or {}) do
        if roll.item==p.d.item and roll.expires>GetServerTime() then p.ambiguous=true end
    end
end
function A.watchReceipt(p)
    local d=p.d
    d.direct,d.receipt=true,p.receipt
    watching[d]=p
    C_Timer.After(5,function()
        watching[d]=nil
        if A.db.held[d.id]==d and not d.receipt then A.invalidate() end
    end)
end
function A.waitingReceipt(d) return watching[d] and not d.receipt end
local function observe(p,owner)
    if not p.ambiguous and p.award and owner==p.award.player and A.recipientChanged(p.award) then
        p.award.changedIdentity=true
    end
    -- A later match must never overwrite a conflicting recipient.
    if not p.ambiguous and (not p.receipt or p.receipt==p.award.player) then p.receipt=owner end
end
function G.started(d)
    if overlap(d) then d.ambiguous=true end
    if A.pending and sameCopyType(A.pending.d,d.item,d.link) then
        A.pending.ambiguous,d.ambiguous=true,true
    end
    if A.db.rolled then
        -- Submitting our personal roll removes it from the UI, not from
        -- the game's unresolved rolls. Its chat receipt may still arrive.
        local now=GetServerTime()
        for id,roll in pairs(A.db.rolled) do
            if id==d.roll or roll.expires<=now then A.db.rolled[id]=nil
            elseif roll.item==d.item then d.ambiguous=true end
        end
    end
    local current=active()
    for _,other in pairs(A.rolls) do
        if other.item==d.item and other.roll~=d.roll then other.ambiguous,d.ambiguous=true,true end
    end
    if current and (current.roll==d.roll or current.item==d.item) then
        d.ambiguous=true
        stop(current,L["Two rolls for the same item. Roll in the game window and check who wins."])
    end
end
function G.submitted(d)
    if A.demo then return end
    local now=GetServerTime()
    local sent=A.db.rolled or {}
    for k,v in pairs(sent) do if v.expires<now then sent[k]=nil end end
    sent[d.roll]={item=d.item,expires=now+math.ceil(math.max(0,d.deadline-GetTime()))}
    A.db.rolled=sent
end
function G.restore(reload)
    if not reload then A.db.rolled=nil return end
    if not GetActiveLootRollIDs or not GetLootRollTimeLeft or A.demo then return end
    for _,id in ipairs(GetActiveLootRollIDs() or {}) do
        local n=tonumber(id)
        if n and not A.rolls[n] then
            local left=GetLootRollTimeLeft(n)
            if left and left>0 then
                local previous=A.db.rolled and A.db.rolled[n]
                local item=tonumber((GetLootRollItemLink(n) or ""):match("item:(%d+)"))
                if not previous or previous.item~=item or math.abs(previous.expires-GetServerTime()-left/1000)>5 then
                    A.rollStart(n,left)
                end
            end
        end
    end
end
function G.cancel(id)
    if A.db.rolled then A.db.rolled[id]=nil end
    if A.waitingRolls then A.waitingRolls[id]=nil end
    local d=active()
    if d and d.roll==id and not A.active.call then stop(d,L["Group roll ended."]) end
end
local function stopPickup(d,round)
    if active()~=d or A.active.id~=round then return end
    if d.receipt and A.deferPickup(d,d) then
        stop(d,L["No unique bag match. Choose Review pickup in Loot."])
    else
        stop(d,L["No loot message for this item. Check in game who got it."])
    end
end
function G.finish(d)
    if active()~=d then return end
    local round=A.active.id
    -- A roll can finish just before its chat and bag events. Keep a short grace.
    C_Timer.After(4,function() stopPickup(d,round) end)
end
function G.call(r,name,collect,reason,reserveCopy)
    local d=active()
    if A.active~=r or not d or not G.canOpen(d) or r.call or not name or A.unavailable(name) then
        return false,L["This roll or player is no longer available."]
    end
    local award,why
    if collect then
        local why=A.directOnly(d)
        if why then return false,why end
        award={player=name}
    else
        award,why=A.awardInfo(name,reason,reserveCopy)
        if not award then return false,why end
    end
    if collect or name==A.me then
        if name~=A.me or not C_Container or not C_Item or not C_Item.GetItemGUID or not ItemLocation then
            return false,L["Bag tracking unavailable."]
        end
        local before,incomplete=A.bagGUIDs(d.item)
        if incomplete then return false,L["Wait for existing copies in your bags to load."] end
        d.before=before
    else
        d.before=nil
    end
    -- Closing and reopening a live roll creates a new council decision.
    -- A receipt belongs to the call for this round only.
    d.observed,d.ambiguousBag=nil,d.before and A.overlapPickup(d)
    d.expectedRound=r.id
    d.expected,d.expectedGUID=award,UnitGUID(A.units[name])
    r.call,r.collect=name,collect or nil
    A.publish()
    return true,L["Call sent. Everyone still chooses their own roll."]
end

-- Read only localized single-item loot receipts, never a roll announcement.
local patterns={}
local function parse(format,message)
    if not format or format=="" then return end
    format,message=A.safe.grammar(format),A.safe.grammar(message)
    local p=patterns[format]
    if not p then
        local order,parts,i={},{"^"},1
        while i<=#format do
            local field=format:sub(i):match("^%%([12]?)%$?s")
            if field then
                order[#order+1]=tonumber(field) or #order+1
                parts[#parts+1]="(.-)"
                i=i+(field=="" and 2 or 4)
            else
                parts[#parts+1]=format:sub(i,i):gsub("(%W)","%%%1")
                i=i+1
            end
        end
        p={pattern=table.concat(parts).."$",order=order}
        patterns[format]=p
    end
    local values={}
    for i,v in ipairs({message:match(p.pattern)}) do values[p.order[i]]=v end
    return values[1],values[2]
end
function G.bagChanged(saving)
    local d=active()
    if not d or not d.before or d.expectedRound~=A.active.id or not A.active.call then return end
    if not d.receipt then
        if not saving then A.newBagCopy(d,d) end
        return
    end
    local match=A.newBagCopy(d,d)
    if not match then
        if saving then return A.deferPickup(d,d) end
        return
    end
    local collect=A.active.collect
    A.rolls[d.roll]=nil
    d.guid,d.source,d.roll=match,collect and "Bag" or "Verify",nil
    if not collect then d.award=d.expected end
    d.before,d.expected,d.expectedGUID,d.receipt,d.observed=nil,nil,nil,nil,nil
    A.db.held[d.id]=d
    if saving then return end
    if collect then A.watchTrades() end
    A.close()
    A.notice(collect and L["Item collected. Check its trade timer before awarding it."]
        or L["Item received. Choose Check it in Loot."])
end
function A.reportReceipt(d)
    if A.recipientChanged(d.award) then
        A.refreshPriorities(d.item)
        A.notice(L["Player changed. Check who gets it in Loot."])
    elseif not d.receipt then
        A.notice(L["Item looted. Choose Check it in Loot once the player has it."])
    elseif d.receipt==d.award.player then
        A.notice(L("Loot chat confirmed {1}. Choose Check it to save the award.",d.receipt))
    else
        A.refreshPriorities(d.item)
        A.notice(L("Loot went to {1}. Check the queue.",d.receipt))
    end
end
function A.lootReceipt(message)
    local d=active()
    local p=A.pending
    if A.demo or (not d and not p and not next(watching)) or type(message)~="string" or #message>2048 then return end
    local link=parse(LOOT_ITEM_SELF,message)
    local owner=A.me
    if not link then
        local raw
        raw,link=parse(LOOT_ITEM,message)
        if not link or #raw>250 then return end
        local name=raw:match("|Hplayer:([^:|]+)") or raw:match("%[([^%]]+)%]") or raw
        owner=A.safe.named(name)
    end
    local item=tonumber(link:match("|Hitem:(%d+)"))
    if not owner or not item then return end
    if p and sameCopyType(p.d,item,link) then
        if not p.before and not p.later then observe(p,owner) end
        return
    end
    for held,request in pairs(watching) do
        if sameCopyType(held,item,link) and A.db.held[held.id]==held then
            observe(request,owner)
            if held.receipt~=request.receipt then
                held.receipt=request.receipt
                A.reportReceipt(held)
                A.refresh()
            end
            return
        end
    end
    if not d or not d.expected or d.expectedRound~=A.active.id or A.active.call~=d.expected.player
        or d.receipt or not sameCopyType(d,item,link) then return end
    A.rolls[d.roll]=nil
    if owner==d.expected.player and (not A.liveMember(owner) or UnitGUID(A.units[owner])~=d.expectedGUID) then
        stop(d,L["Player changed. Check in game who got the item."])
        return
    end
    if owner~=d.expected.player then
        stop(d,L("Loot went to {1} instead of {2}. No award recorded.",owner,d.expected.player))
        return
    end
    d.receipt=owner
    if d.before then
        G.bagChanged()
        if active()==d then
            local round=A.active.id
            C_Timer.After(5,function() stopPickup(d,round) end)
        end
        return
    end
    d.source,d.roll,d.award="Verify",nil,d.expected
    d.expected,d.expectedGUID=nil,nil
    A.db.held[d.id]=d
    A.close()
    A.notice(L("Group loot received by {1}. Choose Check it in Loot.",owner))
end
