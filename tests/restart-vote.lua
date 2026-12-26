local target,officer=A.unitName("raid2"),A.unitName("raid3")
local function blocked(label)
    local view,why=A.restartVoteReview(A.active)
    assert(not view and type(why)=="string" and #why>0,label)
end
local function rejected(view,label)
    local r,d=A.active,A.drop
    local before=A.json.encode(r)
    assert(A.restartVoteChange(view),label)
    local ok,why=A.restartVote(view)
    assert(not ok and type(why)=="string" and #why>0,label)
    assert(A.active==r and A.drop==d and A.json.encode(r)==before,label)
end
local function cast(voter,pick)
    assert(A.action(voter,A.active.id,"vote",pick))
end

assert(A.import('{"groups":{"1":"raid"},"wishlists":{"18832":["'..target..'|1|1|1"]}}'))
local policy=A.councilPolicy({type="council",version=1,forever=A.forever,noSelf=true,voters={A.me,officer}})
assert(A.setCouncil(policy))
A.db.private,A.db.councilVoteFirst,A.db.councilSeconds=true,true,30
candidate=target
fire("LOOT_OPENED",false)
local first,second=A.drops[1],A.drops[2]
assert(A.open(first) and A.queueNext(second,A.active))
local r=A.active
assert(A.action(target,r.id,"reply","BIS","17075,17103"))
assert(A.action(target,r.id,"note","Set bonus"))
blocked("no ballots")
cast(A.me,"!")
cast(officer,target)
local old=assert(A.restartVoteReview(r))
assert(old.id==r.id and old.count==1 and old.abstained==1 and old.seconds==30)
cast(officer,A.me)
rejected(old,"same number of votes, different target")
local view=assert(A.restartVoteReview(r))
local assistant=UnitIsGroupAssistant
UnitIsGroupAssistant=function() return false end
rejected(view,"demotion before the roster event")
UnitIsGroupAssistant=assistant
local method=GetLootMethod
GetLootMethod=function() return "master",nil,2 end
rejected(view,"new host before the roster event")
GetLootMethod=method
loot[1]="item:123"
rejected(view,"slot replaced")
loot[1]=link
A.pending={}
rejected(view,"pending handoff")
A.pending=nil
local confirm=A.confirmOpen
A.confirmOpen=function() return true,true end
rejected(view,"award review")
A.confirmOpen=confirm
assert(A.setCouncilTimer(r,90))
rejected(view,"timer changed")

-- Expiry is advisory. Restart the active timer even if defaults changed.
local now=GetServerTime
GetServerTime=function() return now()+100 end
A.db.private,A.db.councilVoteFirst,A.db.councilSeconds=nil,nil,120
assert(A.councilTime(r)==0)
local id,tiers,copy=r.id,r.tiers,first.id
local award=A.reviewDecision(r,target)
view=assert(A.restartVoteReview(r))
assert(not A.restartVoteChange(view) and A.restartVote(view))
assert(A.active==r and A.drop==first and first.id==copy and r.id~=id and A.nextVote()==second)
assert(A.councilTime(r)==90 and not next(r.votes) and A.councilStats(r).waiting==2)
assert(r.private and r.policy==policy and r.noSelf and r.councilVoteFirst and A.waitForMyVote(r))
assert(r.preassigned and r.tiers==tiers and tiers[target].saved==1)
assert(r.replies[target]=="BIS" and r.gear[target]=="17075,17103" and r.notes[target]=="Set bonus")
assert(not A.action(officer,id,"vote",target) and not A.action(target,id,"reply","Pass"))
assert(not A.action(officer,r.id,"vote",officer))
cast(A.me,"!")
cast(officer,A.me)
assert(A.reviewChange(award),"old award confirmation survived identical replacement ballots")
rejected(view,"same ballots in a later vote")
view=assert(A.restartVoteReview(r))
A.close()
assert(A.open(second))
cast(A.me,"!")
cast(officer,A.me)
rejected(view,"same link in another slot")
view=assert(A.restartVoteReview(A.active))
assert(A.startRolls())
rejected(view,"council roll started during review")
blocked("council roll")
A.close()
fire("LOOT_CLOSED")
GetServerTime=now

-- Two indistinguishable links. Only the original bag GUID may be restarted.
bag[1],bag[2]="original","other"
assert(A.fromBag(0,1))
local _,held=next(A.db.held)
assert(A.fromBag(0,2) and A.open(held))
r=A.active
local token=assert(A.bagVotePlan(r))
local other=A.bagVoteRows(token,r)[1].drop
assert(A.changeBagVotes(token,r,"add",other))
assert(A.setCouncilTimer(r,nil))
cast(officer,"!")
view=assert(A.restartVoteReview(r))
assert(view.count==0 and view.abstained==1)
bag[1]="replacement"
rejected(view,"missing bag GUID")
bag[1]="original"
assert(A.restartVote(assert(A.restartVoteReview(r))))
assert(A.active==r and r.id~=view.id and A.drop==held and held.guid=="original" and A.db.held[held.id]==held)
assert(not next(r.votes) and not A.councilTime(r) and A.bagVotes(A.bagVotePlan(r),r)[1]==other)
A.close()

mode=3
GetLootMethod=function() return "group" end
fire("PARTY_LOOT_METHOD_CHANGED")
fire("START_LOOT_ROLL",17,60000)
assert(A.open(A.rolls[17]))
cast(A.me,target)
blocked("group loot")
assert(A.group.call(A.active,target,false,"MS"))
blocked("winner called")
assert(#given==0 and #rolled==0 and #A.db.history==0 and not held.award and not other.award)
