local _,A=...
local L=A.L
local N=A.N
local build=select(4,GetBuildInfo())
local lifetime=90
local retries={.5,1.5,3,5}
local function retryWhile(current,run,i)
    if not retries[i] then return end
    C_Timer.After(retries[i],function()
        if not current() then return end
        run(i==#retries)
        if current() then retryWhile(current,run,i+1) end
    end)
end

-- A UI reload must not silently expand the host's named council to all
-- officers. Keep this independent of the optional per-copy bag vote.
function A.saveCouncil()
    A.db.savedCouncil=nil
    if A.demo then return end
    if A.loadingCouncil then A.db.savedCouncil=A.loadingCouncil return end
    if not A.host() or not (A.policy or A.raidLimits or A.councilReview) then return end
    A.db.savedCouncil={version=1,build=build,at=GetServerTime(),host=A.guid,
        limits=A.raidLimits,review=A.councilReview and true or nil,
        roster=A.councilRoster(),policy=A.councilWire(A.policy),private=A.db.private or false}
end
local function restoreRules(t)
    assert(type(t)=="table" and t.version==1 and t.build==build and t.host==A.guid)
    assert(type(t.at)=="number" and t.private==(A.db.private or false))
    local age=GetServerTime()-t.at
    assert(age>=0 and age<lifetime and type(t.roster)=="string" and t.roster==A.councilRoster())
    assert(not t.review and (t.policy or t.limits))
    local limits
    if t.limits then
        assert(type(t.limits)=="table" and next(t.limits))
        limits={}
        for k,v in pairs(t.limits) do
            assert((k=="private" or k=="noSelf" or k=="leadersOnly") and v==true)
            if not A.db[k] then limits[k]=true end
        end
        if not next(limits) then limits=nil end
    end
    return t.policy and A.councilPolicy(t.policy,true),limits
end
function A.restoreCouncil(reload)
    local ticket=A.loadingCouncil
    -- World entry can precede the game reporting the master or leader.
    -- Keep both publishing and opening blocked until the roster resolves.
    reload=reload or A.councilWaiting~=nil
    if ticket and reload==true and not A.demo and (not IsInGroup() or not A.controller or not A.leader
        or not A.me or (A.host() and not A.councilRoster())) then
        if not A.councilWaiting then
            local waiting={}
            A.councilWaiting=waiting
            retryWhile(function() return A.councilWaiting==waiting end,function(last)
                waiting.done=last
                A.roster(true)
            end,1)
        end
        -- After polling stops, a missing controller still needs a roster
        -- event. Dropping the ticket now could silently widen voting rights.
        if not A.councilWaiting.done or (IsInGroup() and (not A.controller or not A.me or not A.leader)) then return end
    end
    A.loadingCouncil,A.councilWaiting=nil,nil
    if not ticket or reload~=true or A.demo or not A.host() or A.active or A.policy then return end
    local ok,policy,limits=pcall(restoreRules,ticket)
    if ok then
        A.policy,A.raidLimits=policy,limits
        A.notice(limits and L["Raid rules restored. Check Settings."] or L["Named council restored. Check voters in Settings."])
    else
        A.councilReview={}
        -- A reload can interrupt the previous host's privacy check. Even
        -- after reimporting voters, keep private until explicitly released.
        if type(ticket)=="table" and (ticket.review or type(ticket.limits)=="table" and ticket.limits.private)
            and not A.db.private then A.raidLimits={private=true} end
        A.notice(L["Voting waits. Check who votes in Settings."])
    end
    A.invalidate()
end

-- Save only accepted, publicly shared inputs. A private ballot, whisper,
-- pending action, selected recipient or roll must never become saved state.
local validate
function A.saveVote()
    A.db.savedVote=nil
    -- A second reload before Confirm may carry the same validated offer.
    -- Keep its original deadline, even when the council was saved again.
    local t=A.recovery
    if t and not A.demo and not A.confirmOpen() and pcall(validate,t) then
        A.db.savedVote=t
        return
    end
    local r,d=A.active,A.drop
    if not r or r.source~="Bag" or not r.bagRoster or not d or not d.guid or A.db.held[d.id]~=d
        or A.pending or d.award or r.call or r.rollNo or r.rolling or r.gameRoll or A.tradeOpen()
        or A.confirmOpen() or r.host~=A.me or r.bagRoster~=A.councilRoster() then return end
    -- Private votes can precede the first response. Offer the same empty
    -- round even if nobody voted, so the ticket cannot reveal participation.
    if not r.private and not next(r.replies) and not next(r.votes) then return end
    A.db.savedVote={version=1,build=build,at=GetServerTime(),roster=r.bagRoster,host=A.guid,
        old=r.id,id=d.id,guid=d.guid,item=d.item,link=d.link,private=r.private or false,
        named=r.policy~=nil,policy=A.councilWire(r.policy),leadersOnly=r.leadersOnly or false,noSelf=r.noSelf or false,
        councilVoteFirst=r.councilVoteFirst,
        replies=r.replies,votes=r.private and {} or r.votes,gear=r.private and {} or r.gear,notes=r.private and {} or r.notes}
end

-- Validate at world entry and again on Confirm. Never resolve a different
-- copy by item ID, name or bag slot. A missing tooltip fails closed.
validate=function(t,check)
    assert(t.version==1 and t.build==build and t.host==A.guid and type(t.old)=="string")
    assert(#t.old<100 and t.old:match("^[%w%-]+$"))
    local age=GetServerTime()-t.at
    assert(age>=0 and age<lifetime and not A.active and not A.pending and not A.councilReview and not A.tradeOpen())
    assert(type(t.roster)=="string" and not A.demo)
    local defaults=A.councilDefaults()
    assert(t.private==(defaults.private or false) and t.named==(t.policy~=nil))
    assert((t.councilVoteFirst or false)==(defaults.councilVoteFirst==true))
    local roster=A.councilRoster()
    if check and not check.matched and not roster and
        (A.loadingCouncil or (IsInGroup() and (not A.controller or A.host()))) then return end
    assert(roster==t.roster and not A.loadingCouncil and t.named==(A.policy~=nil))
    if check then check.matched=true end
    local rules={host=A.me,leadersOnly=defaults.leadersOnly,noSelf=defaults.noSelf}
    if t.named then
        rules.policy=A.councilPolicy(t.policy,true)
        rules.leadersOnly,rules.noSelf=nil,rules.policy.noSelf
    end
    if A.policy then
        assert(rules.policy and A.policy.noSelf==rules.policy.noSelf and #A.policy.voters==#rules.policy.voters)
        for key in pairs(A.policy.members) do assert(rules.policy.members[key]) end
    end
    assert(t.leadersOnly==(rules.leadersOnly or false) and t.noSelf==(rules.noSelf or false))
    local d=A.db.held[t.id]
    assert(d and d.id==t.id and d.source=="Bag" and not d.slot and not d.roll and not d.award and not d.partner and not d.receipt)
    assert(type(t.guid)=="string" and t.guid~="" and t.guid==d.guid and t.item==d.item and t.link==d.link)
    for id,other in pairs(A.db.held) do assert(id==d.id or other.guid~=d.guid) end
    for _,row in ipairs(A.db.history) do assert(row.id~=d.id and row.guid~=d.guid) end
    local inputs={replies={},votes={},gear={},notes={},policy=rules.policy,old=t.old,drop=d,roster=t.roster}
    for _,field in ipairs({"replies","votes","gear","notes"}) do
        for n,value in pairs(t[field]) do
            assert(A.units[n] and type(value)=="string" and (field=="replies" or not t.private))
            if field=="replies" then assert(A.answers[value])
            elseif field=="votes" then
                if value=="!" then assert(A.canVote(rules,n))
                else assert(A.units[value] and A.canVote(rules,n,value)) end
            elseif field=="gear" then assert(A.parseGear(value))
            else assert(#value<=96 and A.clean(value,96)==value) end
            inputs[field][n]=value
        end
    end
    assert(t.private==true or next(inputs.replies) or next(inputs.votes))
    local ok,_,slot=A.checkHeld(d)
    if not ok or not slot or not A.tradeTimer(slot) then
        if check then return end
        error(N"Original copy or trade timer unavailable.")
    end
    assert(A.bagGUID(slot.bag,slot.slot)==d.guid)
    return inputs
end

local function checkVote(check,last)
    local t=check.ticket
    local ok,inputs=pcall(validate,t,check)
    if ok and not inputs and not last then return end
    A.checkingVote=nil
    if not ok or not inputs then
        A.notice(L["Vote closed. Check the original copy in Loot and review voting rules."])
        A.invalidate()
        return
    end
    A.recovery=t
    C_Timer.After(math.max(0,lifetime-(GetServerTime()-t.at)),function()
        if A.recovery==t then
            A.recovery=nil
            A.notice(L["Saved vote expired. The item stays in Loot."])
            A.invalidate()
        end
    end)
    A.notice(L["Saved bag vote available. /oxr loot"])
    A.invalidate()
end
function A.offerVote(reload)
    local t=A.db.savedVote
    A.db.savedVote=nil
    if type(t)~="table" or reload~=true or A.demo then return end
    local check={ticket=t}
    A.checkingVote=check
    checkVote(check)
    if A.checkingVote~=check then return end
    A.notice(L["Waiting for the group and the original bag copy."])
    A.invalidate()
    retryWhile(function() return A.checkingVote==check end,function(last)
        if not check.matched and not A.loadingCouncil then A.roster(true) end
        if A.checkingVote==check then checkVote(check,last) end
    end,1)
end
function A.takeVote(t)
    if not t or t~=A.recovery then return end
    A.recovery=nil
    local ok,inputs=pcall(validate,t)
    if ok then return inputs end
end
