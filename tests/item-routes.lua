local id=18832
local target=A.forever and "Mira Stone" or "Kato"
local clean='{"hardreserves":[{"id":123}]}'
local function blocked(label)
    local kind,why=A.roundRoute(A.active)
    assert(kind==nil and type(why)=="string" and #why>0,label)
end
local function untouched()
    assert(not A.pending and not A.drop.award and not next(A.active.votes) and not next(A.active.replies))
    assert(#given==0 and #rolled==0 and #auto==0 and #A.db.history==0 and not A.tradeOpen())
end

assert(A.routeId(" 18832 ")==id and A.routeId(link)==id)
for _,bad in ipairs({"","0","-1","1.5","1e4","100000000",target,"18832 123",link..link,"loot "..link}) do
    assert(not A.routeId(bad),bad)
end
for _,bad in ipairs({0,-1,1.5,100000000}) do assert(not A.setItemRoute(bad,"Bank")) end
assert(not A.setItemRoute(id,target) and not A.setItemRoute(id,"MS") and #A.routeRows()==0)
assert(A.setItemRoute(id,"Bank"))
assert(not A.setItemRoute(id,"DE") and not A.setItemRoute(id,nil,"DE"))
assert(A.setItemRoute(id,"DE","Bank") and not A.setItemRoute(id,"Bank","Bank"))
assert(A.setItemRoute(9,"Bank"))
local rows=A.routeRows()
assert(#rows==2 and rows[1].id==9 and rows[1].kind=="Bank" and rows[2].id==id and rows[2].kind=="DE")
assert(A.setItemRoute(9,nil,"Bank") and not A.itemRoute(9))
local saved=OXMRaidDB.itemRoutes
saved[0],saved[2.5],saved[3],saved[4],saved.bad="Bank","DE",target,{},"Bank"
fire("PLAYER_LOGIN")
assert(#A.routeRows()==1 and A.itemRoute(id)=="DE")
for key in pairs(A.db.itemRoutes) do assert(key==id,"bad saved route survived login") end
for i=1,199 do assert(A.setItemRoute(i,"DE")) end
assert(not A.setItemRoute(200,"Bank") and #A.routeRows()==200)
assert(A.setItemRoute(id,"Bank","DE") and A.setItemRoute(199,nil,"DE") and A.setItemRoute(200,"Bank"))
A.db.itemRoutes[199]="DE"
fire("PLAYER_LOGIN")
assert(#A.routeRows()==200 and not A.itemRoute(id) and A.itemRoute(200)=="Bank")
for _,row in ipairs(A.routeRows()) do assert(A.setItemRoute(row.id,nil,row.kind)) end

fire("LOOT_OPENED",false)
assert(A.open(A.drops[1]))
local kind,why=A.roundRoute(A.active)
assert(kind==nil and why==nil)
local sent,round=#out,A.json.encode(A.active)
assert(A.setItemRoute(id,"Bank"))
blocked("no import")
assert(#out==sent and A.json.encode(A.active)==round)
assert(A.import(clean) and A.roundRoute(A.active)=="Bank")
-- An absent claimant has no resolved tier. The imported item still takes precedence.
for _,data in ipairs({
    '{"wishlists":{"18832":["Absent|1|1|0"]}}',
    '{"groups":{"1":"raid"},"wishlists":{"18832":["Absent|1|1|1"]}}',
    '{"softreserves":[{"name":"Absent","items":[{"id":18832}]}]}',
    '{"hardreserves":[{"id":18832}]}'
}) do
    assert(A.import(data))
    blocked(data)
end
assert(A.import(clean) and A.roundRoute(A.active)=="Bank")
A.db.stale=true
blocked("stale")
A.db.stale,A.sweepImport=nil,nil
blocked("previous session")
assert(A.import(clean))
A.db.loot.splitChanged=true
blocked("changed split")
A.db.loot.splitChanged,A.db.loot.planScope=nil,string.rep("a",64)
blocked("different split")
assert(A.import(clean))
A.db.skipItems={[id]=true}
blocked("explicit skip during vote")
A.db.skipItems=nil
loot[1]="item:123"
blocked("replaced slot")
loot[1]=link
local method=GetLootMethod
GetLootMethod=function() return "master",nil,2 end
blocked("host changed before roster event")
GetLootMethod=method
local info=C_Item.GetItemInfo
C_Item.GetItemInfo=function() end
blocked("unknown binding")
C_Item.GetItemInfo=function() return "Quest",nil,4,nil,nil,nil,nil,nil,nil,nil,nil,12,0,4 end
blocked("quest item")
C_Item.GetItemInfo=info
assert(A.roundRoute(A.active)=="Bank")
untouched()
local previous=A.active
A.close()
assert(A.open(A.drops[2]) and not A.roundRoute(previous) and A.roundRoute(A.active)=="Bank")
assert(A.startRolls())
blocked("host roll")
A.close()
fire("LOOT_CLOSED")

A.db.skipItems={[id]=true}
fire("LOOT_OPENED",false)
assert(not next(A.drops) and A.sweep[1].reason=="Skipped by item ID" and A.itemRoute(id)=="Bank")
fire("LOOT_CLOSED")
A.db.skipItems=nil
local slotInfo=GetLootSlotInfo
GetLootSlotInfo=function() return 1,"",1,nil,5,false end
fire("LOOT_OPENED",false)
assert(A.open(A.drops[1]))
blocked("legendary")
A.close()
fire("LOOT_CLOSED")
GetLootSlotInfo=slotInfo

GetLootMethod=function() return "group" end
fire("PARTY_LOOT_METHOD_CHANGED")
assert(A.import(clean))
fire("START_LOOT_ROLL",17,60000)
assert(A.open(A.rolls[17]))
blocked("group roll")
untouched()
A.close()
fire("CANCEL_LOOT_ROLL",17)

-- A bag vote must keep checking the original copy, even with an identical link.
assert(A.setItemRoute(id,"DE","Bank"))
bag[1]="original"
local bagInfo=C_Container.GetContainerItemInfo
local quality,bound=nil,false
C_Container.GetContainerItemInfo=function(b,s)
    local item=bagInfo(b,s)
    if item then item.quality,item.isBound=quality,bound end
    return item
end
assert(A.fromBag(0,1))
local _,held=next(A.db.held)
assert(A.open(held))
blocked("unknown bag quality")
A.close()
bag[1]=nil
assert(A.removeMissing(held))
bag[1],quality="original",4
assert(A.fromBag(0,1))
_,held=next(A.db.held)
assert(A.open(held) and A.roundRoute(A.active)=="DE")
bag[1]="another"
blocked("different GUID")
bag[1],bound="original",true
blocked("bound without a timer")
bound,quality=false,5
blocked("quality changed")
quality=4
assert(A.roundRoute(A.active)=="DE")
untouched()
assert(A.action(A.me,A.active.id,"vote",target))
assert(A.give(target,false,"MS"))
assert(held.award.player==target and held.award.response=="MS" and held.award.votes==1)
assert(A.itemRoute(id)=="DE" and #A.db.history==0 and not A.tradeOpen() and #given==0)
