assert(A.import('{"softreserves":[],"hardreserves":[{"id":123}]}'))
A.db.junk=true
fire("LOOT_OPENED",false)
assert(#auto==1 and auto[1]==4)
assert(A.open(A.drops[1]))
local previous=A.active.id
A.close()
assert(A.open(A.drops[1]) and not A.action(winner,previous,"reply","BIS"))
if version==16001 then
    mode=3
    assert(not A.give(winner,false,"MS") and #given==0)
    mode=2
end
assert(not A.give(winner,false,"MS") and #given==0)
candidate=winner
loot[1]="item:111"
assert(not A.give(winner,false,"MS") and #given==0)
loot[1]=link
A.action(winner,A.active.id,"reply","OS")
assert(A.give(winner,false) and given[1][2]==4)
assert(not A.give(winner,false))
advance(7)
assert(not A.pending and #A.db.history==0)
assert(A.give(winner,false))
local d=A.drop
fire("LOOT_SLOT_CLEARED",1)
fire("CHAT_MSG_LOOT",LOOT_ITEM:format(winner,link))
fire("LOOT_SLOT_CLEARED",1)
assert(#A.db.history==0 and A.verify(d) and not A.verify(d))
assert(#A.db.history==1)
assert(A.open(A.drops[2]))
local held=A.drop
bag[1]="old"
assert(A.give(nil,true))
fire("LOOT_SLOT_CLEARED",2)
fire("LOOT_CLOSED")
assert(A.pending)
bag[2]="new"
fire("BAG_UPDATE_DELAYED")
assert(held.guid=="new" and not A.pending)
assert(A.open(held) and A.give(winner,false,"MS"))
assert(not A.verify(held))
bag[2]=nil
local ok,_,reason=A.verify(held)
assert(not ok and reason=="unobserved" and #A.db.history==1)
A.show("Loot")
click("Trade it")
click("Confirm")
assert(#A.db.history==1)
click("Confirm")
assert(#A.db.history==2 and A.db.history[2].manual)
assert(A.db.history[1].id~=A.db.history[2].id)
assert(A.fromBag(0,1) and not A.fromBag(0,1))
fire("START_LOOT_ROLL",17)
local roll=A.rolls[17]
assert(A.roll(roll,1) and not A.roll(roll,1))
assert(#rolled==1 and #A.db.history==2)
fire("START_LOOT_ROLL",18)
fire("CANCEL_LOOT_ROLL",18)
assert(not A.rolls[18])
for _,k in ipairs({"Plan","Priorities","History","Import","Loot"}) do A.show(k) end
local calls=#given
A.toggleDemo()
assert(A.demo and A.db.plan.pages[1].title=="Bandalar")
click("Roll now")
click("Greed")
click("Start vote")
click(winner)
click("Vote")
assert(A.active.votes[A.me]==winner)
click("Award")
click("Main spec")
click("Confirm")
click("Check it")
click("Confirm")
assert(#A.db.history==1 and #given==calls and #rolled==1 and #OXMRaidDB.history==2)
A.show("Plan")
A.toggleDemo()
assert(A.db==OXMRaidDB)
