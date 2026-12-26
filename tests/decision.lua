-- Runs inside delivery.mjs with a fresh host on each supported client.
local function vote(voter,pick)
    assert(A.action(voter,A.active.id,"vote",pick))
end
local function exact(actual,expected)
    for k,v in pairs(expected) do assert(actual[k]==v,"wrong "..k) end
    for k in pairs(actual) do assert(expected[k]~=nil,"unexpected "..tostring(k)) end
end
local rules={"quorum","requireLead","winnerMajority","blockPass","requireReply","requireMSNote"}
local db=A.db
local assistant=UnitIsGroupAssistant
for i,name in ipairs({"Jun","Sol","Nim","Tess","Kip","Pax"}) do
    names[i+3]={name,A.forever and "Leaf" or ""}
end
UnitIsGroupAssistant=function(u) return index(u)>=3 end
A.roster()
db.private=true
local d=start()
local round=A.active
assert(A.action(target,round.id,"reply","MS","17075,17103"))
assert(A.action(target,round.id,"note","Set bonus"))
vote(A.me,target)
vote(other,target)
for i,pick in ipairs({target,target,other,A.me,"!",other}) do vote(A.unitName("raid"..(i+3)),pick) end
-- One assistant disconnects after voting, another loses the role before
-- the roster event. Only the latter ballot must disappear from the totals.
UnitIsConnected=function(u) return index(u)~=7 end
UnitIsGroupAssistant=function(u) return index(u)>=3 and index(u)<9 end
db.private=nil
for _,k in ipairs(rules) do db[k]=true end
assert(A.shareAwards(A.awardAudience(),true))
assert(A.give(target,false,"MS") and #db.history==0)
local expected={eligible=7,online=6,cast=6,abstained=1,waiting=0,votes=4,other=1,targets=3,private=true}
for _,k in ipairs(rules) do expected[k],db[k]=true,nil end
round.votes[A.me]=other
fire("LOOT_SLOT_CLEARED",1)
assert(#db.history==0 and not A.verify(d))
fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
assert(A.verify(d) and not A.verify(d) and #db.history==1)
local row=db.history[1]
assert(row.votes==4)
exact(row.decision,expected)
expected.result="Sole lead"
exact(A.decisionSummary(row),expected)
exact(A.raidAwards.rows[1],{seq=1,item=d.item,player=target,reason="MS",at=GetServerTime()})
fire("LOOT_CLOSED")

-- A legacy row and the same award with a private decision must export identically.
local snapshot=row.decision
for _,format in ipairs({"RC","Gargul","Nota"}) do
    local csv=assert(A.export(format))
    row.decision=nil
    assert(not A.decisionSummary(row) and A.export(format)==csv and csv:find(target,1,true))
    row.decision=snapshot
end
for _,bad in ipairs({false,"broken",{},42}) do
    row.decision=bad
    assert(not A.decisionSummary(row) and not A.historyIssue(row,time()))
end
row.decision=snapshot
snapshot.result,snapshot.ballots="Forged label",{[other]=A.me}
exact(A.decisionSummary(row),expected)
snapshot.result,snapshot.ballots=nil,nil
for key,bad in pairs({eligible=-1,online=8,cast=5.5,abstained=2,waiting=1,votes=7,targets=7,private="yes"}) do
    snapshot[key]=bad
    assert(not A.decisionSummary(row),"accepted malformed "..key)
    snapshot[key]=expected[key]
end

UnitIsGroupAssistant,UnitIsConnected=assistant,nil
for i=9,4,-1 do names[i]=nil end
A.roster()
-- A Bag award can outlive the session and a change to the host's rules.
local held=hold(1)
assert(A.open(held))
vote(A.me,other)
vote(other,target)
assert(A.give(target,false,"MS") and not A.verify(held) and #db.history==1)
fire("PLAYER_LOGOUT")
db.held=A.json.decode(A.json.encode(db.held))
db.private,db.requireLead=true,true
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD",false,true)
held=assert(db.held[held.id])
beginTrade()
bag[1]=nil
finishTrade()
advance(1)
assert(held.partner==target and #db.history==1 and A.verify(held))
local tied=assert(A.decisionSummary(db.history[2]))
assert(tied.result=="Tied lead" and tied.votes==1 and tied.other==1 and tied.targets==2)
assert(tied.private==false and tied.requireLead==false)
db.private,db.requireLead=nil,nil

local function keep(i,pick,roll)
    local copy=hold(i)
    assert(A.open(copy))
    if pick then vote(other,pick) end
    if roll then
        assert(A.startRolls())
        fire("CHAT_MSG_SYSTEM",A.me.." rolls 82 (1-100)")
        advance(31)
    end
    assert(A.give(A.me,false,"MS") and A.verify(copy))
    return db.history[#db.history]
end
local behind=assert(A.decisionSummary(keep(2,target)))
assert(behind.result=="Behind" and behind.votes==0 and behind.other==1 and behind.waiting==1)
local empty=assert(A.decisionSummary(keep(3,"!")))
assert(empty.result=="No votes" and empty.cast==0 and empty.abstained==1 and empty.targets==0)
local rolled=keep(4,nil,true)
assert(rolled.roll==82 and not rolled.decision)
exact(A.decisionSummary(row),expected)

-- A stale host, a different copy of the same item and an unrelated
-- history write must never inherit the council decision.
local first=start()
vote(A.me,target)
local award=assert(A.awardInfo(target,"MS"))
assert(award.decision)
A.active.host=other
local guest=A.awardInfo(target,"MS")
assert(not guest or not guest.decision)
A.active.host=A.me
local second=A.drops[2]
A.drop,A.active.lootSlot=second,second.slot
local stale=A.awardInfo(target,"MS")
assert(not stale or not stale.decision)
A.close()
second.award,db.held[second.id]=award,second
assert(first.id~=second.id and A.record(second,award))
assert(not db.history[#db.history].decision)
