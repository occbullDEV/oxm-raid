local target=version==16001 and "Mira Stone" or "Kato"
local other=version==16001 and "Kato Dawn" or "Moon-West"
mode=3
GetLootMethod=function() return "group" end
fire("PARTY_LOOT_METHOD_CHANGED")
LOOT_ITEM,LOOT_ITEM_SELF="%2$s geht an %1$s.","Ihr erhaltet Beute: %s."
local function award(id,collect)
    fire("START_LOOT_ROLL",id,60000)
    local d=A.rolls[id]
    assert(A.open(d) and A.active.source=="Group")
    assert(not A.give(target,false,"MS") and #given==0)
    assert(not A.group.call(A.active,other,true))
    if id==2 then
        A.active.hard=true
        assert(not A.group.call(A.active,target,false,"MS") and not A.active.call)
        assert(A.group.call(A.active,target,false,"MS","HR"))
    else
        assert(A.group.call(A.active,collect and A.me or target,collect,"MS"))
    end
    assert(not A.group.call(A.active,target))
    assert(not A.action(target,A.active.id,"reply","BIS"))
    assert(not A.group.match({source="Group",gameRoll=id,item=123,ends=GetServerTime()+60}))
    assert(not A.group.match({source="Group",gameRoll=id,item=d.item,ends=GetServerTime()+160}))
    assert(A.group.match(A.active)==d)
    return d
end
local function receipt(n)
    fire("CHAT_MSG_LOOT",link.." geht an |Hplayer:"..n..":123|h["..n.."]|h.")
end
local d=award(1)
fire("CHAT_MSG_LOOT","|Hitem:111|h[Other]|h geht an "..target..".")
assert(A.active and not next(A.db.held))
receipt(other)
assert(not A.active and not next(A.db.held))
d=award(2)
local oldRoll=RollOnLoot
RollOnLoot=function() error("unavailable") end
assert(not A.roll(d,0) and A.rolls[2]==d)
RollOnLoot=oldRoll
assert(A.roll(d,0))
fire("CANCEL_LOOT_ROLL",2)
receipt(target)
receipt(target)
assert(not A.active and not next(A.rolls))
local done,pending=A.reserveCounts(d.item)
assert(done==0 and pending==1)
assert(d.receipt==target and A.verify(d) and not A.verify(d))
done,pending=A.reserveCounts(d.item)
assert(done==1 and pending==0 and A.db.history[1].reserveCopy=="HR")
assert(#A.db.history==1)
d=award(3,true)
fire("CHAT_MSG_LOOT",LOOT_ITEM_SELF:format(link))
assert(not next(A.db.held))
bag[1]="first"
bag[2]="second"
fire("BAG_UPDATE_DELAYED")
assert(not next(A.db.held))
advance(6)
assert(not A.active and not next(A.db.held))
-- Both copies arrived before the next request. Resolve the old ambiguity
-- explicitly before checking the ordinary single-copy path.
local review=assert(A.pickupReview())
assert(#A.bagChoices(review)==2)
A.dismissPickup(review)
assert(not A.pickupReview())
d=award(4,true)
bag[3]="third"
fire("BAG_UPDATE_DELAYED")
assert(not next(A.db.held))
fire("CHAT_MSG_LOOT",LOOT_ITEM_SELF:format(link))
assert(A.db.held[d.id]==d and d.guid=="third" and d.source=="Bag")
d=award(5)
fire("START_LOOT_ROLL",6,60000)
assert(not A.active and not A.open(A.rolls[6]))
receipt(target)
assert(#A.db.history==1)
fire("CANCEL_LOOT_ROLL",5)
fire("CANCEL_LOOT_ROLL",6)
d=award(7)
advance(66)
assert(not A.active and not next(A.rolls))
receipt(target)
assert(#A.db.history==1)
GetLootRollTimeLeft=nil
fire("START_LOOT_ROLL",8,60)
assert(A.rolls[8].deadline==GetTime()+60)
assert(A.open(A.rolls[8]))
fire("CANCEL_LOOT_ROLL",8)
assert(not A.active)
local function row(i)
    A.db.history[i]={item=18832,at=time(),player=target,title="Blade",response="MS",id="oxr-copy-"..i,votes=0,class="MAGE",instance="",boss=""}
end
for i=2,251 do row(i) end
A.show("History")
click("Copy for oxm.gg")
local edit
for _,f in ipairs(frames) do
    if type(f.text)=="string" and f.text:match("^player,date") then edit=f end
end
assert(edit and edit:GetText():find("oxr-copy-250",1,true) and not edit:GetText():find("oxr-copy-251",1,true))
local csv=edit:GetText()
row(252)
A.refresh()
assert(edit:GetText()==csv)
edit:SetText(csv.."!")
click("Mark as sent")
click("Confirm")
assert(not A.db.lastUpload)
edit:SetText(csv)
click("Mark as sent")
click("Confirm")
assert(A.db.lastUpload and A.db.history[250].uploaded and not A.db.history[251].uploaded and not A.db.history[252].uploaded)
click("Copy for oxm.gg")
click("Gargul")
assert(not edit:GetText():find("oxr-copy-250",1,true) and edit:GetText():find("oxr-copy-252",1,true))
click("Back to list")
click("Undo mark")
click("Confirm")
assert(not A.db.lastUpload and not A.db.history[250].uploaded)
local itemLink=GetLootRollItemLink
GetLootRollItemLink=function() return nil end
GetLootRollTimeLeft=function() return 40000 end
fire("START_LOOT_ROLL",41,40000,false)
fire("START_LOOT_ROLL",42,40000,true)
fire("CANCEL_LOOT_ROLL",42)
advance(.11)
GetLootRollItemLink=itemLink
advance(.25)
assert(A.rolls[41] and not A.rolls[42])
assert(A.roll(A.rolls[41],1))
GetActiveLootRollIDs=function() return {41,43} end
fire("PLAYER_ENTERING_WORLD",false,true)
assert(not A.rolls[41] and A.rolls[43])
fire("CANCEL_LOOT_ROLL",41)
assert(not A.db.rolled[41])
