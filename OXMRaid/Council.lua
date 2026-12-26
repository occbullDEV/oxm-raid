local _, A = ...
local L=A.L
local N=A.N
local UnitGUID,UnitClass,UnitIsGroupLeader=A.safe.UnitGUID,A.safe.UnitClass,A.safe.UnitIsGroupLeader
A.answers={MS=true,OS=true,BIS=true,Pass=true}
local playerReasons={MS=true,OS=true,BIS=true}
function A.exportable(e)
    return type(e)=="table" and playerReasons[e.response]==true
end

-- Per-character history is append-only. A redraw or candidate switch must
-- not scan the log again. Keep this index outside saved and shared state.
local recent
local function recentIndex()
    local rows,now=A.db.history,time()
    if not recent or rows~=recent.rows or #rows~=recent.length or now<recent.built or now>=recent.expires then
        local week=7*86400
        recent={rows=rows,length=#rows,built=now,expires=math.huge,players={},reserved={},items={}}
        for i=#rows,1,-1 do
            local e=rows[i]
            if e.at<=now-week then break end
            if e.at<=now and e.reserveCopy=="HR" then
                recent.reserved[e.item]=(recent.reserved[e.item] or 0)+1
                recent.expires=math.min(recent.expires,e.at+week)
            end
            if e.at>now then recent.expires=math.min(recent.expires,e.at)
            elseif A.exportable(e) then
                local list=recent.items[e.item] or {}
                recent.items[e.item]=list
                list[#list+1]=e
                -- Match the recorded raid name including realm or surname.
                -- Current roster aliases can resolve to a different person.
                local key=A.key(e.player)
                local stats=recent.players[key] or {total=0,MS=0,OS=0,BIS=0,items={},latest={}}
                recent.players[key]=stats
                if #stats.latest<3 then table.insert(stats.latest,e) end
                stats.total=stats.total+1
                stats[e.response]=stats[e.response]+1
                stats.items[e.item]=(stats.items[e.item] or 0)+1
                recent.expires=math.min(recent.expires,e.at+week)
            end
        end
    end
    return recent
end
-- Local evidence across raids, never a decrement to an imported lock.
function A.reserveCounts(item)
    local pending=0
    for _,d in pairs(A.db.held or {}) do
        if d.item==item and d.award and d.award.reserveCopy=="HR" then pending=pending+1 end
    end
    local p=A.db.loot
    return recentIndex().reserved[item] or 0,pending,p and p.quantities and p.quantities[tostring(item)]
end
-- Newest first. This shares the exact cutoff and reasons used for repeat checks.
function A.itemAwards(item)
    return recentIndex().items[item]
end
function A.recentAwards(name,item)
    local stats=recentIndex().players[A.key(name)]
    if not stats then return 0,0 end
    return stats.total,stats.items[item] or 0,stats
end

-- A reimport can bring the same council pick back. Prior awards may
-- belong to another raid, so require review without consuming the pick.
function A.sameAward(name,item)
    if not name or not A.host() then return false end
    local _,copies=A.recentAwards(name,item)
    return copies>0
end
function A.repeatPick(r,name)
    local t=r.tiers[name]
    return r.host==A.me and t and t.saved and A.sameAward(name,r.item)
end

function A.id()
    A.db.serial=(A.db.serial or 0)+1
    return ("oxr-%s-%d-%d"):format(A.guid,time(),A.db.serial)
end
function A.claims(id)
    local p=A.db.loot
    local k=tostring(id)
    return p and p.items[k] or {}, p and p.hard[k]
end
function A.dropClaims(d)
    local loot=A.db.loot
    if loot and loot.splitChanged then return {},nil,N"Refresh loot" end
    if loot and loot.planScope~=d.splitScope then return {},nil,N"Other raid group" end
    return A.claims(d.item)
end
-- Authored quantity only. Delivery is not evidence that a reserve expired.
function A.hardLabel(id,label)
    local p=A.db.loot
    local n=p and p.quantities and p.quantities[tostring(id)]
    return label..(n and " x"..n or "")
end

-- GUIDs stay on local pending deliveries. Older saves have names only.
function A.recipientChanged(award,observed)
    if not award or A.demo then return false end
    if award.changedIdentity then return true end
    if not award.recipientGUID then return false end
    local unit=A.units[award.player]
    local current=observed or (unit and A.unitName(unit)==award.player and UnitGUID(unit))
    return current and current~=award.recipientGUID or false
end

-- Leave website claims intact. Pending deliveries only affect the current
-- recommendation. Use the exact raid identity saved at award time.
-- One pass per redraw even when ten different items are visible.
-- A single-item lookup also serves the active council without scanning GUIDs for unrelated drops.
function A.deliveryIndex(item)
    local index={}
    for _,held in pairs(A.db.held or {}) do
        if held.award and (not item or held.item==item) then
            local entry=index[held.item] or {copies={}}
            index[held.item]=entry
            local name=held.award.player
            if A.exportable(held.award) then
                entry.copies[name]=(entry.copies[name] or 0)+1
                entry.total=(entry.total or 0)+1
            end
            if held.returnedFrom or held.tradeConflict or A.recipientChanged(held.award) or (held.receipt and held.receipt~=name) or (held.partner and held.partner~=name) then entry.conflict=true end
        end
    end
    return index
end
function A.pendingCopies(item,index)
    local entry=(index or A.deliveryIndex(item))[item]
    return entry and entry.copies or {},entry and entry.conflict
end

-- Each physical slot can serve one distinct saved winner. Reassign an
-- earlier match when a later slot has fewer options. Only expose counts,
-- never a tie-break or a proposed recipient.
local function maximum(slots,skipSlot,skipName)
    local owner={}
    local function place(slot,seen)
        for name in pairs(slots[slot]) do
            if name~=skipName and not seen[name] then
                seen[name]=true
                if not owner[name] or place(owner[name],seen) then
                    owner[name]=slot
                    return true
                end
            end
        end
    end
    local total=0
    for slot in pairs(slots) do
        if slot~=skipSlot and place(slot,{}) then total=total+1 end
    end
    return total,owner
end
function A.copyFit(pool,slot,name)
    if not pool or not name then return end
    if pool.unknown then return N"Check slots" end
    if not (pool.slots[slot] and pool.slots[slot][name]) then return end
    if not pool.best then pool.best,pool.owner=maximum(pool.slots) end
    local best,other=pool.best,pool.owner[name]
    -- If the winner is unmatched, swapping them into this slot preserves
    -- the maximum. A limiting choice always has a proven alternative.
    local kept=best
    if other and other~=slot then kept=1+maximum(pool.slots,slot,name) end
    return L(kept<best and "Limits to {1} of {2}" or "Keeps {1} of {2}",kept,best),kept,best,kept<best and other or nil
end
-- Local, short-lived, and requested only by the slot comparison or an
-- award click. Never reuse these candidates for the actual game handoff.
function A.copyPool(item)
    if not A.window or not A.master or not A.liveHost() or A.db.stale then return end
    if A.db.loot and A.db.loot.planScope~=(A.sweep and A.sweep.splitScope) then return end
    local claims,hard=A.claims(item)
    if hard or not claims[1] or claims[1].origin~="LC" then return end
    local drops={}
    for _,d in pairs(A.drops) do
        if d.source=="Master" and d.item==item then drops[#drops+1]=d end
    end
    if #drops<2 then return end
    local pending,conflict=A.pendingCopies(item)
    if conflict then return end
    local names={}
    for _,claim in ipairs(claims) do
        if claim.origin~="LC" then break end
        local n=A.resolve(claim.name)
        if n and names[n]==nil then
            names[n]=not pending[n] and not A.unavailable(n) and not A.sameAward(n,item)
        end
    end
    local pool={slots={},checks={}}
    for _,d in ipairs(drops) do
        if A.masterCopy(d) then
            local check={item=item,host=A.me,replies={}}
            A.scanCandidates(check,d)
            if A.demo then check.eligible=A.units end
            pool.checks[d]=check
            if check.eligible then
                local edges={}
                pool.slots[d.slot]=edges
                for n in pairs(check.eligible) do if names[n] then edges[n]=true end end
            else pool.unknown=true end
        else pool.unknown=true end
    end
    return pool
end

local function reviewFit(r,d,name,alternative)
    if r.source=="Master" and r.preassigned and r.tiers[name] and r.tiers[name].saved then
        local pool=A.copyPool(d.item)
        if alternative then
            local _,kept,best=A.copyFit(pool,alternative,name)
            if not kept or kept~=best then return N"Alternative changed" end
        end
        return A.copyFit(pool,d.slot,name)
    end
end
local function loadPriorities(r,drop)
    local claims,hard,issue=A.dropClaims(drop)
    r.splitIssue=issue
    r.tiers,r.preassigned,r.missing={},nil,0
    r.hard,r.stale=hard or false,issue and true or A.db.stale or nil
    r.copies,r.conflict=A.pendingCopies(r.item)
    local absent={}
    for _,c in ipairs(claims) do
        local n=A.resolve(c.name)
        if c.origin=="LC" then
            r.preassigned=true
            if not n then
                local key=A.key(c.name)
                if not absent[key] then absent[key],r.missing=true,r.missing+1 end
            end
        end
        if n then
            local t=r.tiers[n] or {tier=c.tier,os=c.os}
            if c.origin=="LC" then t.saved=(t.saved or 0)+1
            elseif c.origin=="SR" then t.reserves=(t.reserves or 0)+1
            elseif not t.ranked then t.tier,t.os,t.ranked=c.tier,c.os,true end
            r.tiers[n]=t
        end
    end
end
function A.refreshPriorities(item)
    local r=A.active
    if not r or r.host~=A.me or not A.host() or r.call or (item and item~=r.item) then return end
    loadPriorities(r,A.drop)
    A.scanCandidates(r,A.drop)
    A.publish()
    return true
end

-- Advisory only. Each client reads the same server deadline, including
-- after a refresh. Expiry never publishes, closes voting or picks a winner.
function A.validCouncilSeconds(seconds)
    return seconds==30 or seconds==60 or seconds==90 or seconds==120
end
local function timedCouncil(r)
    return r and (r.source=="Master" or r.source=="Bag") and not r.call
        and not r.gameRoll and not r.rollNo and not r.rolling
end
function A.councilTime(r)
    if not timedCouncil(r) or not A.validCouncilSeconds(r.councilSeconds) or type(r.councilEnd)~="number" then return end
    return math.max(0,math.min(r.councilSeconds,r.councilEnd-math.floor(GetServerTime())))
end
local function setDeadline(r,seconds)
    r.councilSeconds=seconds
    r.councilEnd=seconds and math.floor(GetServerTime())+seconds or nil
end
function A.setCouncilTimer(r,seconds)
    if r~=A.active or not timedCouncil(r) or r.host~=A.me or not A.liveHost() or A.pending then
        return false,L["Check the current council and master looter."]
    end
    if seconds~=nil and not A.validCouncilSeconds(seconds) then
        return false,L["Choose 30, 60, 90 or 120 seconds."]
    end
    if seconds==nil and not r.councilEnd then return true end
    setDeadline(r,seconds)
    A.publish()
    return true
end

-- One active decision per raid. Each copy, including identical links, gets an independent ID.
-- Bind the host's round to its physical copy without publishing the copy ID.
local councilCopy=setmetatable({},{__mode="k"})
local function open(drop,saved)
    if not A.liveHost() or A.active or A.pending then return false,L["Only the master looter can open one item at a time."] end
    if A.checkingRules() then return false,L["Checking the voting rules with the previous master looter."] end
    if A.councilReview or A.loadingCouncil then return false,L["Voting waits. Check who votes in Settings."] end
    if drop.source=="Master" and not A.demo and not A.masterCopy(drop) then
        return false,L["Loot changed. Select a current copy."]
    end
    local heldSlot
    if drop.source=="Bag" and not A.demo and not saved then
        local ok,msg,slot=A.checkHeld(drop)
        if not ok then return false,msg end
        heldSlot=slot
    end
    -- Reopening the same physical copy must invalidate old replies.
    local rules=A.councilDefaults()
    local r={id=A.id(),item=drop.item,quality=drop.quality,title=drop.title,source=drop.source,host=A.me,
        replies={},votes={},gear={},notes={},scores={},boss=drop.boss or "",canAbstain=true,
        councilVoteFirst=rules.councilVoteFirst==true or nil,
        leadersOnly=rules.leadersOnly or nil,noSelf=rules.noSelf or nil,private=rules.private or nil}
    -- Display only. The physical handoff still checks the local live drop.
    if drop.source=="Master" then r.lootSlot=drop.slot end
    if drop.source=="Bag" then r.bagRoster=A.councilRoster() end
    if saved then
        if r.id==saved.old or r.bagRoster~=saved.roster then return false,L["Check the group before opening this item."] end
        r.replies,r.votes,r.gear,r.notes=saved.replies,saved.votes,saved.gear,saved.notes
        r.resumedVote=true
        if r.private then r.resumedFrom=saved.old end
    end
    local policy=A.policy or (saved and saved.policy)
    if policy then
        r.policy,r.leadersOnly,r.noSelf=policy,nil,policy.noSelf or nil
    end
    loadPriorities(r,drop)
    if drop.roll then
        if not A.group.canOpen(drop) then return false,L["This group roll is unavailable."] end
        r.source,r.gameRoll,r.ends="Group",drop.roll,GetServerTime()+math.ceil(drop.deadline-GetTime())
    end
    A.scanCandidates(r,drop)
    -- A resumed bag vote starts a fresh decision with the host's current default.
    if timedCouncil(r) and A.validCouncilSeconds(A.db.councilSeconds) then setDeadline(r,A.db.councilSeconds) end
    A.policy,A.recovery,A.checkingVote=policy,nil,nil
    if not saved then A.sheets.retire(drop,r,heldSlot) end
    A.dequeueVote(drop)
    councilCopy[r]=drop.id
    A.active,A.drop=r,drop
    A.choice=nil
    A.publish()
    return true
end
function A.open(drop) return open(drop) end
function A.resumeVote(ticket)
    local saved=A.takeVote(ticket)
    if not saved then return false,L["Saved vote unavailable. Check the group and bag copy."] end
    return open(saved.drop,saved)
end
-- The host can narrow the live game's voting rights, never grant new ones.
-- Freeze the procedure for this decision, but recheck identities on every use.
local function validTarget(r,voter,target)
    return target~="!" and not (r.noSelf and voter==target) and A.liveMember(target)
end
local function permitted(r,voter)
    if r.policy then return r.policy.members[A.key(voter)]==true end
    if not r.leadersOnly then return true end
    return voter==r.host or (voter==A.leader and (A.demo or UnitIsGroupLeader(A.units[voter])))
end
function A.canVote(r,voter,target)
    if not A.liveOfficer(voter) or (target and not validTarget(r,voter,target)) then return false end
    return permitted(r,voter)
end
-- An existing ballot can survive a temporary GUID lookup failure. New votes,
-- tallies and awards still require verified identities via canVote.
function A.keepBallot(r,voter,target)
    if not A.officers[voter] or not permitted(r,voter) then return false end
    if not A.liveOfficer(voter) and not A.resolvingMember(voter) then return false end
    if target=="!" then return r.canAbstain==true end
    return not (r.noSelf and voter==target) and (A.liveMember(target) or A.resolvingMember(target))
end
function A.count(r,name)
    local total=0
    for voter,target in pairs(r.votes) do
        if target==name and A.canVote(r,voter,target) then total=total+1 end
    end
    return total
end
function A.action(sender,id,verb,arg,gear,chatGuid)
    local r=A.active
    if not r or r.host~=A.me or r.id~=id or A.pending or r.call or not A.units[sender] or not A.liveHost() then return false end
    if not A.liveMember(sender) then return false end
    if verb=="reply" and A.answers[arg] then
        if gear and not A.parseGear(gear) then return false end
        if r.replies[sender]==arg and r.gear[sender]==gear and
            (r.fromChat and r.fromChat[sender] or nil)==chatGuid then return true end
        if chatGuid then r.fromChat=r.fromChat or {} end
        if r.fromChat then r.fromChat[sender]=chatGuid end
        r.replies[sender],r.gear[sender]=arg,gear
    elseif verb=="note" and type(arg)=="string" and #arg<=96 then
        r.notes[sender]=A.clean(arg,96)
    elseif verb=="vote" and (arg=="~" or arg=="!" and r.canAbstain) and A.canVote(r,sender) then
        -- Both actions replace a prior ballot. Even a no-op withdrawal
        -- needs a receipt to supersede a delayed cast or abstention.
        r.votes[sender]=arg=="!" and "!" or nil
    elseif verb=="vote" and A.canVote(r,sender,arg) and A.units[arg] and (A.demo or A.unitName(A.units[arg])==arg) then
        r.votes[sender]=arg
    else return false end
    -- Private votes and notes have direct receipts. No raid update is needed.
    if r.private and verb~="reply" then A.syncChanged("round",true) else A.publish() end
    return true
end
function A.close(reason)
    if A.pending then return end
    A.finishRoll(reason=="Interrupted" and reason or "Closed")
    A.active,A.drop,A.choice=nil,nil,nil
    A.publish()
end
-- Validate the officer once, even when rechecking every ballot on refresh.
-- An existing vote still counts if the officer disconnects but keeps the role.
local function ballot(r,voter)
    if not A.canVote(r,voter) then return false end
    local target=r.votes and r.votes[voter]
    -- Abstaining ends reminders. It gives no candidate or quorum credit
    -- and does not unlock Vote first. The officer stays eligible.
    if target=="!" then return true,nil,false,true end
    if target and validTarget(r,voter,target) then return true,target end
    return true,nil,A.unavailable(voter)=="Offline"
end
function A.awaitingVote(r,voter)
    local eligible,target,offline,abstained=ballot(r,voter)
    return eligible and not target and not offline and not abstained
end
-- Either the host's round setting or my own preference can hide results.
-- This only changes display. Private routing takes precedence and
-- never reveals another officer's ballot to a non-host, even after voting.
function A.waitForMyVote(r)
    if not (A.db.voteFirst or r.councilVoteFirst==true) or (r.private and r.host~=A.me) then return false end
    local eligible,target=ballot(r,A.me)
    return eligible and not target
end

-- Availability and participation overlap. Disconnecting after a valid
-- vote or abstention leaves the ballot intact while the role still holds.
function A.councilStats(r)
    local s={eligible=0,online=0,offline=0,cast=0,waiting=0,abstained=0,totals={}}
    for who in pairs(A.officers) do
        local allowed,target,offline,abstained=ballot(r,who)
        if allowed then
            s.eligible=s.eligible+1
            -- ballot only checks connectivity for unanswered seats.
            if target or abstained then offline=A.unavailable(who)=="Offline" end
            if offline then s.offline=s.offline+1 end
            if target then
                s.cast=s.cast+1
                s.totals[target]=(s.totals[target] or 0)+1
            elseif abstained then s.abstained=s.abstained+1
            elseif not offline then s.waiting=s.waiting+1 end
        end
    end
    s.online=s.eligible-s.offline
    s.needed=math.floor(s.eligible/2)+1
    return s
end

-- Keep the review local to the confirmation dialog, especially in Private
-- council. Pin each seat and target, since a switch can leave totals intact.
local function restartReview(r,previous)
    local d=A.drop
    if not timedCouncil(r) or r~=A.active or not d or r.host~=A.me or not A.liveHost()
        or A.councilReview or A.loadingCouncil or A.checkingRules() then
        return nil,L["Check the current council and master looter."]
    end
    if A.pending or d.award or select(2,A.confirmOpen()) then return nil,L["Finish the award review first."] end
    if d.source~=r.source or d.item~=r.item or d.roll or d.slot~=r.lootSlot then return nil,N"Item changed." end
    local s={r=r,id=r.id,drop=d,copy=d.id,item=d.item,link=d.link,source=d.source,slot=d.slot,guid=d.guid,
        seconds=r.councilSeconds,deadline=r.councilEnd,policy=r.policy,private=r.private,noSelf=r.noSelf,
        leadersOnly=r.leadersOnly,councilVoteFirst=r.councilVoteFirst,voters={},eligible=0,count=0,abstained=0}
    if previous then
        for _,field in ipairs({"r","id","drop","copy","item","link","source","slot","guid","seconds","deadline",
            "policy","private","noSelf","leadersOnly","councilVoteFirst"}) do
            if previous[field]~=s[field] then return nil,N"Round changed. Review the current vote." end
        end
    end
    if d.source=="Master" then
        if not A.masterCopy(d) then return nil,N"Loot slot or threshold changed." end
    elseif not A.demo then
        if not d.guid or A.db.held[d.id]~=d or d.partner or d.receipt or A.tradeOpen() then
            return nil,N"Check the original bag copy."
        end
        if previous then
            s.bag,s.bagSlot=previous.bag,previous.bagSlot
        else
            local ok,msg,held=A.checkHeld(d)
            if not ok then return nil,msg end
            s.bag,s.bagSlot=held.bag,held.slot
        end
        if A.bagGUID(s.bag,s.bagSlot)~=d.guid then return nil,N"Bag copy moved." end
    end
    for who in pairs(A.officers) do
        local allowed,target,_,abstained=ballot(r,who)
        if allowed then
            s.eligible=s.eligible+1
            s.voters[who]=target or (abstained and "!") or false
            if target then s.count=s.count+1 elseif abstained then s.abstained=s.abstained+1 end
            if previous and previous.voters[who]~=s.voters[who] then return nil,N"Votes changed." end
        end
    end
    if previous and previous.eligible~=s.eligible then return nil,N"Council changed." end
    -- A temporary GUID gap can leave an accepted ballot out of the tally.
    -- Do not silently erase that ballot under a smaller reviewed count.
    for who,target in pairs(r.votes) do
        if s.voters[who]~=target then return nil,L["Check the current voters and players."] end
    end
    if s.count+s.abstained==0 then return nil,L["Nobody has voted yet."] end
    return s
end
function A.restartVoteReview(r) return restartReview(r) end
function A.restartVoteChange(view)
    if type(view)~="table" or type(view.voters)~="table" then return L["Review the current vote first."] end
    local _,issue=restartReview(view.r,view)
    return issue
end
function A.restartVote(view)
    local issue=A.restartVoteChange(view)
    if issue then return false,issue end
    local r=view.r
    if r.source=="Bag" and not A.demo then
        local ok,msg=A.checkHeld(view.drop)
        if not ok then return false,msg end
    end
    A.rotateRound(r)
    r.voteRound,r.votes,r.voteKeys,r.reminded=r.id,{},nil,nil
    r.resumedFrom,r.resumedVote=nil,nil
    for who,receipts in pairs(r.receipts or {}) do
        receipts.vote=nil
        if not next(receipts) then r.receipts[who]=nil end
    end
    setDeadline(r,r.councilSeconds)
    A.publish()
    return true,L["Vote restarted. Raider responses kept."]
end

local function handoffKind(kind) return kind=="Bank" or kind=="DE" end
local function needsVotes(db) return db.quorum or db.requireLead or db.winnerMajority end
-- Host-local brakes on final decisions, including preassigned items. A
-- late role change, withdrawal or Pass must also count at the delivery gate.
function A.awardBlock(r,name,stats,reason)
    local db=A.db
    local reply=r.replies and r.replies[name]
    if db.blockPass and reply=="Pass" then
        return L["Player passed. Choose someone else or wait for a new reply."]
    end
    -- Guild handling needs no personal claim. For player awards, check
    -- the candidate's actual reply even when the host changes the reason.
    if not handoffKind(reason) then
        if db.requireReply and not A.answers[reply] then
            return L["Wait for a loot reply from this player."]
        end
        if db.requireMSNote and reply=="MS" then
            local note=r.notes and r.notes[name]
            if type(note)~="string" or note=="" or #note>96 or A.clean(note,96)~=note then
                return L["Wait for a note from this MS player."]
            end
        end
    end
    if not needsVotes(db) then return end
    local s=stats or A.councilStats(r)
    if s.eligible==0 then return L["Nobody can vote. Check the council voters before awarding."] end
    if db.quorum and s.cast<s.needed then
        return L("Need {1} of {2} voters. Votes so far",s.needed,s.eligible).."    "..s.cast
    end
    local votes=s.totals[name] or 0
    if db.winnerMajority and votes<s.needed then
        return L("Winner needs {1} of {2} votes. Votes so far",s.needed,s.eligible).."    "..votes
    end
    if db.requireLead then
        local best=0
        for target,count in pairs(s.totals) do
            if target~=name then best=math.max(best,count) end
        end
        if votes<=best then return L["This player needs a sole lead in council votes."] end
    end
end

-- Ordered Bank and disenchant preferences are local to this character.
-- Never resolve a saved name to a different character or sync these rows.
local function handoffKey(name,guid)
    if type(name)=="string" and #name>0 and #name<=100 and A.name(name)==name
        and type(guid)=="string" and #guid>0 and #guid<=128 and A.clean(guid,128)==guid then
        return A.key(name)
    end
end
function A.handoffList(kind)
    local lists=A.db.handoffs
    local saved=handoffKind(kind) and type(lists)=="table" and lists[kind]
    local rows,names,guids={},{},{}
    if type(saved)~="table" then return rows end
    for _,row in ipairs(saved) do
        local key=type(row)=="table" and handoffKey(row.name,row.guid)
        if key and not names[key] and not guids[row.guid] then
            names[key],guids[row.guid]=true,true
            rows[#rows+1]={name=row.name,guid=row.guid}
            if #rows==5 then break end
        end
    end
    return rows
end
function A.handoffGUID(name)
    if not A.units[name] or A.resolve(name)~=name or not A.liveMember(name) then return end
    return A.demo and "demo:"..name or UnitGUID(A.units[name])
end
-- Version each list independently, including edits made with rotation off.
-- Restoring an old order or cycling the toggle must invalidate an old review.
local function handoffSettings(kind)
    local lists=A.db.handoffs
    local modes=type(lists)=="table" and lists.rotation
    local mode=handoffKind(kind) and type(modes)=="table" and modes[kind]
    if type(mode)=="table" and type(mode.revision)=="number" and mode.revision>0 and mode.revision%1==0 then
        return mode
    end
end
function A.handoffRevision(kind)
    local mode=handoffSettings(kind)
    return mode and mode.revision or 0
end
function A.handoffRotates(kind)
    local mode=handoffSettings(kind)
    return mode and mode.enabled==true or false
end
local function saveHandoff(kind,rows,enabled)
    if type(A.db.handoffs)~="table" then A.db.handoffs={} end
    local lists=A.db.handoffs
    if type(lists.rotation)~="table" then lists.rotation={} end
    lists.rotation[kind]={enabled=enabled,revision=A.handoffRevision(kind)+1}
    if rows then lists[kind]=rows end
end
function A.setHandoffRotation(kind,enabled)
    if (A.demo or IsInGroup()) and not A.liveHost() then return false,L["Only the master looter can change this list."] end
    if not handoffKind(kind) or type(enabled)~="boolean" then return false,L["Check the rotation setting."] end
    if A.handoffRotates(kind)~=enabled then saveHandoff(kind,nil,enabled) end
    kind=L[kind=="Bank" and "Guild bank" or "Disenchant"]
    return true,L(enabled and "{1} rotation on." or "{1} rotation off.",kind)
end
function A.editHandoff(kind,op,name,guid)
    if (A.demo or IsInGroup()) and not A.liveHost() then return false,L["Only the master looter can change this list."] end
    local key=handoffKey(name,guid)
    if not handoffKind(kind) or not key then return false,L["Check the player."] end
    local rows,index=A.handoffList(kind)
    for i,row in ipairs(rows) do
        if op=="add" and (A.key(row.name)==key or row.guid==guid) then
            return false,L["Already listed. Remove the saved entry before replacing it."]
        end
        if row.name==name and row.guid==guid then index=i end
    end
    if op=="add" then
        if A.handoffGUID(name)~=guid then return false,L["Check the current group identity."] end
        if #rows>=5 then return false,L["Choose up to five players."] end
        rows[#rows+1]={name=name,guid=guid}
    elseif index and (op=="remove" or op=="first") then
        local row=table.remove(rows,index)
        if op=="first" then table.insert(rows,1,row) end
    else return false,L["Check the saved player."] end
    saveHandoff(kind,rows,A.handoffRotates(kind))
    return true,L["List updated."]
end

-- The held copy is the only pending state. Discarding it releases the
-- shortcut, and reloading preserves it without reconstructing a cursor.
function A.handoffPending(kind)
    if not A.handoffRotates(kind) then return nil end
    local revision=A.handoffRevision(kind)
    for _,d in pairs(A.db.held or {}) do
        local ticket=d.award and d.award.handoff
        if type(ticket)=="table" and ticket.kind==kind and ticket.revision==revision then return d end
    end
    return nil
end
local function advanceHandoff(d,award)
    local ticket=award.handoff
    if type(ticket)~="table" or d.award~=award or A.db.held[d.id]~=d then return end
    local kind=award.response
    if not A.handoffRotates(kind) or ticket.kind~=kind or ticket.revision~=A.handoffRevision(kind)
        or ticket.name~=award.player or ticket.guid~=(A.demo and A.handoffGUID(award.player) or award.recipientGUID) then return end
    -- Move only the verified recipient. A skipped player keeps priority
    -- even if they came back online while the delivery was pending.
    local rows=A.handoffList(kind)
    for i,row in ipairs(rows) do
        if row.name==ticket.name and row.guid==ticket.guid then
            table.remove(rows,i)
            rows[#rows+1]=row
            saveHandoff(kind,rows,true)
            return
        end
    end
end

local function handoffCopy(r,d)
    if not r or not d or r~=A.active or d~=A.drop or r.call or A.pending or d.award
        or r.source~=d.source or r.item~=d.item or d.roll or r.gameRoll then return N"Check round" end
    if r.host~=A.me or not A.liveHost() then return N"Master looter changed" end
    if d.source=="Bag" then
        if not d.guid or A.db.held[d.id]~=d then return N"Check bag" end
    elseif d.source=="Master" then
        if d.slot~=r.lootSlot or not A.masterCopy(d) then return N"Check slot" end
        -- One fresh scan per view. Never cache an index or change the shared round.
        local scan={host=A.me}
        A.scanCandidates(scan,d)
        if not A.demo and not scan.eligible then return N"Check slot" end
        return nil,scan.eligible
    else return N"Check round" end
end
function A.handoffChoices(kind,r,d,view)
    local rows=A.handoffList(kind)
    if #rows==0 then return rows end
    -- Both lists can share this snapshot for a single render only. A review
    -- or confirmation always starts with a brand new eligibility check.
    view=view or {}
    if (r or d) and not view.held then
        view.issue,view.eligible=handoffCopy(r,d)
        if not view.issue and needsVotes(A.db) then view.stats=A.councilStats(r) end
        view.held={}
    end
    local issue,eligible,held,first=view.issue,view.eligible,view.held
    if r and not issue and A.handoffPending(kind) then issue=N"Last one not handed over yet" end
    for _,row in ipairs(rows) do
        local name=row.name
        local why=issue
        if not why then
            if not A.units[name] then why=N"Not in group"
            elseif A.handoffGUID(name)~=row.guid then why=N"Identity changed"
            else why=A.unavailable(name) end
        end
        if r and not why then
            local blocked=A.awardBlock(r,name,view.stats,kind)
            if eligible and not eligible[name] then why=N"Not eligible"
            elseif r.replies[name]=="Pass" then why=N"Passed"
            elseif blocked then why,row.detail=N"Award blocked",blocked
            elseif d.source=="Master" and name==A.me and not A.demo then
                -- A self-award must be trackable as a new physical copy.
                if not C_Item or not C_Item.GetItemGUID or not ItemLocation
                    or select(2,A.bagGUIDs(d.item)) then why=N"Check bag" end
            elseif d.source=="Bag" and not A.demo then
                -- checkHeld distinguishes keeping a copy from trading it.
                local keep=name==A.me
                if held[keep]==nil then held[keep]=A.checkHeld(d,name) end
                if not held[keep] then why=keep and N"Check bag" or N"Check trade" end
            end
        end
        row.issue=why
        if not why and not first then first=row end
    end
    return rows,first
end
function A.checkHandoff(kind,r,d,name,guid,requireFirst)
    if not r or not d then return false,L["Check the current round."] end
    local rows,first=A.handoffChoices(kind,r,d)
    if requireFirst and first and (first.name~=name or first.guid~=guid) then return false,L["The order changed."] end
    for _,row in ipairs(rows) do
        if row.name==name and row.guid==guid then return not row.issue,row.issue end
    end
    return false,L["The saved player changed."]
end

-- Local to the host's dialog. Never put this snapshot (including private
-- votes) on the shared round or in SavedVariables.
function A.reviewDecision(r,name,held)
    local d=A.drop
    local s={round=r,voteRound=r.voteRound,drop=d,id=d.id,slot=d.slot,roll=d.roll,guid=d.guid,item=d.item,
        bag=held and held.bag,bagSlot=held and held.slot,name=name,tiers=r.tiers,
        reply=r.replies[name],note=r.notes[name],gear=r.gear[name],rolling=r.rolling,rollNo=r.rollNo,
        votes={},voters={},eligible=0,offline=0,abstained=0,total=0,count=0,bestOther=0,scores={},rolled=0}
    if r.hard then s.reserved,s.awaiting,s.quantity=A.reserveCounts(d.item) end
    s.fit,s.kept,s.best,s.alternative=reviewFit(r,d,name)
    if not A.demo then s.player=UnitGUID(A.units[name]) end
    local totals={}
    for voter in pairs(A.officers) do
        local allowed,target,offline,abstained=ballot(r,voter)
        if allowed then
            s.voters[voter]=true
            s.eligible=s.eligible+1
            if abstained then
                s.votes[voter]="!"
                s.abstained=s.abstained+1
            elseif target then
                s.votes[voter]=target
                s.total=s.total+1
                totals[target]=(totals[target] or 0)+1
                if target==name then s.count=totals[target]
                else s.bestOther=math.max(s.bestOther,totals[target]) end
            elseif offline then
                s.offline=s.offline+1
            end
        end
    end
    for n,value in pairs(r.scores) do s.scores[n]=value s.rolled=s.rolled+1 end
    return s
end
function A.reviewChange(s,accepting)
    local r,d,n=A.active,A.drop,s.name
    if r~=s.round or d~=s.drop or r.voteRound~=s.voteRound or r.call or A.pending then return N"Round changed." end
    if not A.liveHost() then return N"Master looter changed." end
    if d.source=="Master" and not A.masterCopy(d) then return N"Loot slot or threshold changed." end
    if d.id~=s.id or d.slot~=s.slot or d.roll~=s.roll or d.guid~=s.guid or d.item~=s.item then return N"Item changed." end
    if s.bag and A.bagGUID(s.bag,s.bagSlot)~=s.guid then return N"Bag copy moved." end
    local issue=A.unavailable(n)
    if issue=="Offline" then return N"Player went offline." end
    if r.tiers~=s.tiers then return N"Priorities or roster changed." end
    if s.reserved then
        local done,pending,quantity=A.reserveCounts(d.item)
        if done~=s.reserved or pending~=s.awaiting or quantity~=s.quantity then return N"Reserve count changed." end
    end
    if issue or (not A.demo and (not s.player or UnitGUID(A.units[n])~=s.player)) then return N"Player changed." end
    if r.replies[n]~=s.reply then return N"Response changed." end
    if r.gear[n]~=s.gear then return N"Gear changed." end
    if r.notes[n]~=s.note then return N"Note changed." end
    -- Check membership as well as votes, including a change of officer
    -- before the roster event. A matching headcount alone is insufficient.
    local eligible,offline,total=0,0,0
    for voter in pairs(A.officers) do
        local allowed,target,away,abstained=ballot(r,voter)
        if allowed then
            if not s.voters[voter] then return N"Council changed." end
            eligible=eligible+1
            if s.votes[voter]~=(abstained and "!" or target) then return N"Votes changed." end
            if target then total=total+1 end
            if away then offline=offline+1 end
        end
    end
    if total~=s.total then return N"Votes changed." end
    if eligible~=s.eligible or offline~=s.offline then return N"Council changed." end
    if r.rolling~=s.rolling or r.rollNo~=s.rollNo then return N"Roll changed." end
    local rolled=0
    for name,value in pairs(r.scores) do
        if s.scores[name]~=value then return N"Roll changed." end
        rolled=rolled+1
    end
    if rolled~=s.rolled then return N"Roll changed." end
    if accepting and reviewFit(r,d,n,s.alternative)~=s.fit then return N"Copy options changed." end
end
-- The original answer stays on the audit row. A wishlist rank is never
-- evidence of why the host chose to deliver this particular copy.
function A.defaultReason(r,n)
    local reply=r.replies[n]
    if not playerReasons[reply] or r.hard or r.stale or r.conflict or r.copies[n] then return end
    if r.preassigned and (not (r.tiers[n] and r.tiers[n].saved) or A.repeatPick(r,n)) then return end
    return reply
end

-- Only aggregate the final host tally. The pending copy may be verified
-- after a reload, a roster change or an entirely different council.
local function decisionStats(r,d)
    if not d or not d.id or councilCopy[r]~=d.id or d.award or A.pending or r.call
        or r.item~=d.item or r.host~=A.me or not A.liveHost() then return end
    if r.source=="Group" then
        if d.source~="Roll" or not d.roll or d.roll~=r.gameRoll or A.rolls[d.roll]~=d then return end
    elseif r.source~=d.source or r.gameRoll or d.roll then return
    elseif d.source=="Master" then
        if d.slot~=r.lootSlot or A.drops[d.slot]~=d then return end
    elseif d.source~="Bag" or A.db.held[d.id]~=d then return end
    return A.councilStats(r)
end
local function snapshot(r,s,name)
    if (r.gameRoll or r.rollNo or r.rolling) and s.cast+s.abstained==0 then return end
    local other,targets=0,0
    for target,count in pairs(s.totals) do
        targets=targets+1
        if target~=name then other=math.max(other,count) end
    end
    return {eligible=s.eligible,online=s.online,cast=s.cast,abstained=s.abstained,waiting=s.waiting,
        votes=s.totals[name] or 0,other=other,targets=targets,private=not not r.private,
        quorum=not not A.db.quorum,requireLead=not not A.db.requireLead,winnerMajority=not not A.db.winnerMajority,
        blockPass=not not A.db.blockPass,requireReply=not not A.db.requireReply,requireMSNote=not not A.db.requireMSNote}
end

-- Rebuild both the history entry and its view from scalar fields only.
-- Never trust saved labels, candidate lists or the current voting rules.
local counts={"eligible","online","cast","abstained","waiting","votes","other","targets"}
local flags={"private","quorum","requireLead","winnerMajority","blockPass","requireReply","requireMSNote"}
local function savedDecision(row)
    if type(row)~="table" or row.manual or type(row.decision)~="table" then return end
    local s={}
    for _,key in ipairs(counts) do
        local n=row.decision[key]
        if type(n)~="number" or n<0 or n>40 or n%1~=0 then return end
        s[key]=n
    end
    for _,key in ipairs(flags) do
        local value=row.decision[key]
        if type(value)~="boolean" then return end
        s[key]=value
    end
    -- Offline officers can retain a vote or abstention. Waiting seats
    -- are online, and every other online seat has answered.
    local answered=s.cast+s.abstained
    if s.votes~=row.votes or s.waiting>s.online or s.online>answered+s.waiting
        or answered+s.waiting>s.eligible then return end
    local others=s.targets-(s.votes>0 and 1 or 0)
    local remaining=s.cast-s.votes
    if others==0 then
        if remaining~=0 or s.other~=0 then return end
    elseif others<0 or s.other==0 or remaining<s.other+others-1 or remaining>s.other*others then return end
    local needed=math.floor(s.eligible/2)+1
    if s.quorum and s.cast<needed or s.requireLead and s.votes<=s.other
        or s.winnerMajority and s.votes<needed then return end
    return s
end
function A.decisionSummary(row)
    local s=savedDecision(row)
    if not s then return end
    s.result=s.cast==0 and N"No votes" or s.votes>s.other and N"Sole lead"
        or s.votes==s.other and N"Tied lead" or N"Behind"
    return s
end
function A.awardInfo(n,reason,reserveCopy)
    local r,d=A.active,A.drop
    local stats=decisionStats(r,d)
    local blocked=A.awardBlock(r,n,stats,reason)
    if blocked then return nil,blocked end
    if reason==nil then reason=A.defaultReason(r,n) end
    if not playerReasons[reason] and not handoffKind(reason) then
        return nil,L["Choose an award reason before confirming."]
    end
    if r.hard and reserveCopy~="HR" and reserveCopy~="Other" then return nil,L["Choose reserved or other copy."] end
    local decision=stats and snapshot(r,stats,n)
    return A.trackDecision({player=n,response=reason,reply=r.replies[n] or N"Waiting",
        votes=stats and (stats.totals[n] or 0) or A.count(r,n),roll=r.scores[n],
        decision=decision,decisionCopy=decision and A.rollKey(d.id),decisionItem=decision and d.item,
        reserveCopy=r.hard and reserveCopy or nil,
        recipientGUID=not A.demo and A.units[n] and UnitGUID(A.units[n]) or nil,
        rollTrail=r.rollPast and A.rollTrail(r,n),note=r.notes[n],gear=r.gear[n]})
end

function A.record(d,award)
    if not d or not award then return false end
    for _,row in ipairs(A.db.history) do if row.id==d.id then return false end end
    local user=A.units[award.player]
    local _,class
    if user and not A.demo then _,class=UnitClass(user) end
    local decision
    if d.award==award and A.db.held[d.id]==d and award.decisionCopy
        and award.decisionCopy==A.rollKey(d.id) and award.decisionItem==d.item then
        decision=savedDecision(award)
    end
    table.insert(A.db.history,{id=d.id,item=d.item,quality=d.quality,title=d.title,player=award.player,reply=award.reply,
        reserveCopy=award.reserveCopy,splitScope=d.splitScope,decision=decision,
        classColor=class and A.W and A.W.classColors and A.W.classColors[class],
        itemColor=d.quality and A.W and A.W.itemColor and A.W.itemColor(d.item,d.quality),
        at=time(),response=award.response,votes=award.votes,roll=award.roll,rollTrail=award.rollTrail,note=award.note,gear=award.gear,class=class or "",guid=d.guid,
        boss=d.boss or "",instance=d.instance or "",manual=award.manual,partner=d.partner,receipt=d.receipt})
    advanceHandoff(d,award)
    A.db.held[d.id]=nil
    A.owed.changed()
    A.deliverRoll(d,award)
    A.shareDelivery(award,d.item)
    if A.db.loot then A.db.stale=true A.personal.stop() end
    A.refreshPriorities()
    if A.rail and (A.rail.tab=="Totals" or A.rail.tab=="SharedTotals") and A.invalidate then A.invalidate() end
    A.notice(L("{1} awarded to {2}",d.title,award.player))
    return true
end

local function positiveInteger(value)
    return type(value)=="number" and value>0 and value%1==0
end

-- Local deliveries only. Export marks, split tags and the shared raid
-- ledger have no bearing on how many copies a character received.
local totalsCache
local function winnerKey(row)
    if not positiveInteger(row.item) or row.item>99999999 then return end
    local name=row.player
    if type(name)~="string" or #name>100 or name:find("[%c|,;]") then return end
    local key=A.key(name)
    if key~="" then return key end
end
local function newTotals(shared)
    local byKey={}
    local result={players={},members={},empty={},byKey=byKey,total=0,memberAwards=0,excluded=0}
    local function add(key,name,member)
        local p={name=name,member=member,total=0,MS=0,OS=0,BIS=0,entries={}}
        if shared then p.items,p.latest={},p.entries end
        byKey[key]=p
        result.players[#result.players+1]=p
        return p
    end
    for name in pairs(A.units) do
        local key=A.key(name)
        if not byKey[key] then
            local p=add(key,name,true)
            if not shared then p.class=A.W.class(name) end
        end
    end
    return result,add
end
local function finishTotals(result,expires)
    table.sort(result.players,function(a,b)
        if a.total~=b.total then return a.total>b.total end
        return A.key(a.name)<A.key(b.name)
    end)
    for _,p in ipairs(result.players) do
        if p.member then
            result.members[#result.members+1]=p
            result.memberAwards=result.memberAwards+p.total
            if p.total==0 then result.empty[#result.empty+1]=p end
        end
    end
    result.matched=#result.members
    result.expires=expires
    return result
end

-- Only the current feed contributes. Both a rolling append at capacity
-- and a replacement snapshot can change the data without changing #rows.
local sharedCache=setmetatable({},{__mode="k"})
function A.sharedTotals()
    local feed=A.raidAwards
    if not feed or A.demo then return end
    local rows,cache=feed.rows,sharedCache[feed]
    if cache and cache.units==A.units and cache.rows==rows and cache.length==#rows
        and cache.last==rows[#rows] then return cache.result end
    local result=newTotals(true)
    for i=#rows,1,-1 do
        local e=rows[i]
        local p=result.byKey[A.key(e.player)]
        if p then
            p.items[e.item]=(p.items[e.item] or 0)+1
            p.entries[#p.entries+1]=e
            p[e.reason]=p[e.reason]+1
            p.total=p.total+1
            result.total=result.total+1
        end
    end
    sharedCache[feed]={units=A.units,rows=rows,length=#rows,last=rows[#rows],result=result}
    return finishTotals(result,math.huge)
end

function A.raidTotals(seconds)
    local rows,now=A.db.history,time()
    local length=type(rows)=="table" and #rows or 0
    -- History is append-only. A.roster replaces A.units on membership,
    -- identity or class changes, including when a unit token is reused.
    local cache=totalsCache
    if cache and cache.db==A.db and cache.rows==rows and cache.length==length
        and cache.units==A.units and cache.forever==A.forever and cache.demo==A.demo
        and cache.classes==A.demoClasses and cache.seconds==seconds
        and now>=cache.built and now<cache.result.expires then return cache.result end

    local result,add=newTotals(false)
    local byKey=result.byKey

    local cutoff=seconds and now-seconds or 0
    local expires=math.huge
    -- A damaged save can have gaps or out-of-order timestamps. Keep the
    -- original indices to break ties without reordering saved history.
    local indices,unordered={}
    local function earlier(i,j)
        if rows[i].at==rows[j].at then return i<j end
        return rows[i].at<rows[j].at
    end
    for i,e in pairs(type(rows)=="table" and rows or {}) do
        if positiveInteger(i) and A.exportable(e) then
            if not positiveInteger(e.at) then
                result.excluded=result.excluded+1
            elseif e.at>now then
                result.excluded=result.excluded+1
                expires=math.min(expires,e.at)
            elseif e.at>cutoff then
                if seconds then expires=math.min(expires,e.at+seconds) end
                if #indices>0 and earlier(i,indices[#indices]) then unordered=true end
                indices[#indices+1]=i
            end
        end
    end
    if unordered then table.sort(indices,earlier) end
    for i=#indices,1,-1 do
        local e=rows[indices[i]]
        local key=winnerKey(e)
        if key then
            local p=byKey[key] or add(key,e.player,false)
            if not p.member and not p.class and A.W.classColors[e.class] then p.class=e.class end
            p.entries[#p.entries+1]=e
            p[e.response]=p[e.response]+1
            p.total=p.total+1
            result.total=result.total+1
        else
            result.excluded=result.excluded+1
        end
    end
    finishTotals(result,expires)
    totalsCache={db=A.db,rows=rows,length=length,units=A.units,forever=A.forever,demo=A.demo,
        classes=A.demoClasses,seconds=seconds,built=now,result=result}
    return result
end

-- Local marks describe the user's submission history, not server receipts.
-- Classify the complete log without sorting it or altering any award.
function A.historyIssue(row,now)
    if type(row)~="table" or not positiveInteger(row.at) or row.at>now then return N"Check date" end
    if row.splitScope~=nil and not A.validSplitScope(row.splitScope) then return N"Check raid group" end
    if not positiveInteger(row.item) or type(row.id)~="string" or row.id=="" or type(row.title)~="string"
        or type(row.player)~="string" or row.player=="" then return N"Incomplete award" end
    if row.response=="Bank" or row.response=="DE" then return end
    if not A.exportable(row) then return N"Check decision" end
    if row.uploaded and row.uploaded~=true and not positiveInteger(row.uploaded) then return N"Check mark" end
end
local function historyBucket(groups,row,older,now)
    if A.historyIssue(row,now) then return groups.check end
    if row.response=="Bank" or row.response=="DE" then return groups.localOnly end
    local mark=row.uploaded
    if not mark then return groups.unsent end
    if mark==A.db.lastUpload then return groups.undo end
    return older and groups.marked or groups.recent
end
function A.historyPreview(days,now)
    days=positiveInteger(days) and days or 90
    now=positiveInteger(now) and now or time()
    local rows=A.db.history or {}
    local groups={unsent={},undo={},marked={},recent={},localOnly={},check={}}
    local result={days=days,total=#rows,cutoff=now-days*86400,older=0,groups=groups,now=now}
    for _,row in ipairs(rows) do
        local at=type(row)=="table" and row.at
        local bucket=groups.check
        if positiveInteger(at) and at<=now then
            local older=at<result.cutoff
            if older then result.older=result.older+1 end
            if not result.oldest or at<result.oldest then result.oldest=at end
            bucket=historyBucket(groups,row,older,now)
        end
        bucket[#bucket+1]=row
    end
    return result
end

-- Newest split first in the picker, oldest award first in each CSV.
-- Bank and DE are guild handling, so they never enter a player batch.
function A.exportGroups(entries,first,last)
    entries=entries or A.db.history
    local groups,byKey,blocked={},{},0
    local now=time()
    for i=last or #entries,first or 1,-1 do
        local e=entries[i]
        if A.exportable(e) then
            local key=e.splitScope
            if A.historyIssue(e,now) then
                blocked=blocked+1
            else
                key=key or "legacy"
                local source=byKey[key]
                if not source then
                    source={}
                    byKey[key]=source
                    groups[#groups+1]={key=key,source=source}
                end
                source[#source+1]=e
            end
        end
    end
    for _,group in ipairs(groups) do
        local source=group.source
        for i=1,math.floor(#source/2) do
            local j=#source+1-i
            source[i],source[j]=source[j],source[i]
        end
    end
    return groups,blocked
end

local function csv(value)
    local v=tostring(value or ""):gsub("[\r\n]"," ")
    if v:find("^%s*[=+@%-]") then v="'"..v end
    if v:find('[,"]') then return '"'..v:gsub('"','""')..'"' end
    return v
end
function A.export(format,first,last,entries)
    local groups,blocked=A.exportGroups(entries,first,last)
    if blocked>0 then return nil,L["Check the awards under History → Saved awards."] end
    if #groups>1 then return nil,L["Export one raid group at a time. Keep awards without a group separate."] end
    local out={format=="RC" and "player,date,time,id,itemID,itemName,itemString,response,votes,class,instance,boss,oxmOffspec,note,roll,gear1,gear2,oxmEpoch"
        or format=="Nota" and "date;itemID;itemName;player;note" or "dateTime,character,itemID,offspec,id,oxmEpoch"}
    for _,e in ipairs(groups[1] and groups[1].source or {}) do
        if format=="RC" then
            local first,second=A.parseGear(e.gear)
            out[#out+1]=table.concat({csv(e.player),date("%Y/%m/%d",e.at),date("%H:%M:%S",e.at),e.id,
                e.item,csv(e.title),"item:"..e.item,e.response,e.votes or 0,e.class or "",csv(e.instance),csv(e.boss),
                e.response=="OS" and 1 or 0,csv(e.note),e.roll or "",first or "",second or "",e.at},",")
        elseif format=="Nota" then
            out[#out+1]=table.concat({date("%d-%m-%Y",e.at),e.item,e.title:gsub(";"," "),e.player,e.response},";")
        else
            out[#out+1]=table.concat({date("%Y-%m-%d",e.at),e.player,e.item,e.response=="OS" and 1 or 0,e.id,e.at},",")
        end
    end
    return table.concat(out,"\n")
end

-- Corrections change the saved award itself, so totals, exports and the upload
-- all see the same thing. What it said before stays on the row with time and name.
-- A new history table makes every cached view read it again.
local winnerFields={"reply","votes","roll","rollTrail","note","gear","decision","class","classColor","manual"}
local function historyIndex(row)
    for i,e in ipairs(A.db.history) do if e==row then return i end end
end
local function replaceHistory(rows)
    A.db.history=rows
    recent,totalsCache=nil,nil
    if A.invalidate then A.invalidate() end
end
local function copyRows(rows)
    local out={}
    for i,e in ipairs(rows) do out[i]=e end
    return out
end
function A.fixAward(row,field,value)
    if not historyIndex(row) then return false,L["This award changed. Open it again."] end
    if field=="response" then
        if not playerReasons[value] and not handoffKind(value) then return false,L["Choose a reason."] end
    elseif field=="player" then
        if type(value)~="string" or not winnerKey({item=row.item,player=value}) then return false,L["Choose a player."] end
    else return false,L["Choose what to change."] end
    if row[field]==value then return false,L["Nothing changed."] end
    local fix={at=time(),by=A.me,field=field,was=row[field],now=value,sent=row.uploaded}
    if field=="player" then
        -- Answers, votes and gear belong to the player they came from.
        local kept,back={},nil
        for _,old in ipairs(row.fixes or {}) do
            if old.kept and old.was==value then back=old.kept end
        end
        for _,key in ipairs(winnerFields) do
            kept[key]=row[key]
            row[key]=back and back[key] or nil
        end
        fix.kept=kept
        if not back then
            local user=A.units[value]
            local _,class
            if user and not A.demo then _,class=UnitClass(user) end
            row.class,row.manual=class or "",true
            row.classColor=class and A.W and A.W.classColors and A.W.classColors[class] or nil
        end
    end
    row[field]=value
    row.fixes=row.fixes or {}
    row.fixes[#row.fixes+1]=fix
    replaceHistory(copyRows(A.db.history))
    return true,L["Award changed."]
end
function A.deleteAward(row)
    local at=historyIndex(row)
    if not at then return false,L["This award changed. Open it again."] end
    local rows=copyRows(A.db.history)
    table.remove(rows,at)
    row.deleted={at=time(),by=A.me,sent=row.uploaded}
    A.db.deletedAwards=A.db.deletedAwards or {}
    table.insert(A.db.deletedAwards,row)
    replaceHistory(rows)
    return true,L["Award deleted. You find it under Saved awards."]
end
function A.restoreAward(row)
    local bin=A.db.deletedAwards or {}
    local at
    for i,e in ipairs(bin) do if e==row then at=i end end
    if not at then return false,L["This award changed. Open it again."] end
    for _,e in ipairs(A.db.history) do if e.id==row.id then return false,L["This award is already in the history."] end end
    local rows,place=copyRows(A.db.history),1
    for i,e in ipairs(rows) do if type(e)=="table" and type(e.at)=="number" and e.at<=row.at then place=i+1 end end
    table.insert(rows,place,row)
    table.remove(bin,at)
    row.fixes=row.fixes or {}
    row.fixes[#row.fixes+1]={at=time(),by=A.me,field="deleted",sent=row.deleted and row.deleted.sent,deletedAt=row.deleted and row.deleted.at}
    row.deleted=nil
    replaceHistory(rows)
    return true,L["Award restored."]
end
