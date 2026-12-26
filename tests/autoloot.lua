-- All low-quality slots. Simulated events and LootSlot calls are independent.
A.db.junk=true
local file='{"softreserves":[],"hardreserves":[{"id":123}]}'
local function window(game)
    fire("LOOT_CLOSED")
    auto={}
    fire("LOOT_OPENED",game or false)
    local scan=A.sweep
    if A.window then fire("LOOT_OPENED",false) end
    assert(scan==A.sweep and scan.requests==#auto)
    return scan
end
local function info(i) return 1,"",1,nil,1,false end
GetLootSlotInfo=info
loot={"item:987","item:123"}
if who==2 then
    assert(window()[1].reason=="Master looter only" and #auto==0)
    assert(A.import(file))
    assert(window()[1].reason=="Master looter only" and #auto==0)
    return
end
assert(window()[1].reason=="Import raid priorities" and #auto==0)
assert(A.import(file))
assert(window(true)[1].reason=="Game auto-loot" and #auto==0)
A.db.junk=false
assert(window()[1].reason=="Junk loot is off" and #auto==0)
A.db.junk=true
A.db.stale=true
assert(window()[1].reason=="Refresh raid priorities" and #auto==0)
assert(A.import(file))
local scan=window()
assert(#auto==1 and auto[1]==1 and scan[2].reason=="Hard reserve")
fire("LOOT_SLOT_CLEARED",1)
fire("LOOT_SLOT_CLEARED",1)
assert(scan.cleared==1 and scan[1].state=="Cleared")
scan=window()
fire("LOOT_CLOSED")
fire("LOOT_SLOT_CLEARED",1)
assert(scan.cleared==0 and scan[1].state=="Unconfirmed")
local function host(i)
    if version==16001 then C_PartyInfo.GetLootMethod=function() return 2,nil,i end
    else GetLootMethod=function() return "master",nil,i end end
end
host(2)
assert(window()[1].reason=="Master looter only" and #auto==0)
fire("PARTY_LOOT_METHOD_CHANGED")
host(1)
fire("PARTY_LOOT_METHOD_CHANGED")
assert(window()[1].reason=="Refresh raid priorities" and #auto==0)
assert(A.import(file))
local grouped=IsInGroup
IsInGroup=function() return false end
A.db.loot=nil
assert(window().requests==2)
IsInGroup=grouped
assert(A.import(file))
local normalThreshold=GetLootThreshold
GetLootThreshold=function() return nil end
assert(window()[1].reason=="Unknown threshold" and #auto==0)
GetLootThreshold=function() return 1 end
assert(window()[1].state=="Master" and #auto==0)
GetLootThreshold=normalThreshold
loot={"item:1","item:2","item:3","item:4","item:5","item:6","item:7","bad","item:9","item:10","item:11"}
function GetLootSlotInfo(i)
    if i==1 then return nil end
    return 1,"",1,i==2 and 42 or 0,i==3 and -1 or 1,i==4,i==5,i==6 and 7 or 0,i==7,i==9
end
assert(A.import('{"wishlists":{"10":["Kato|1|1|0"]}}'))
scan=window()
assert(#auto==1 and auto[1]==11 and scan[10].reason=="On a player's list")
GetLootSlotInfo=info
local request=LootSlot
local function interrupt(fn)
    loot={"item:71","item:72"}
    assert(A.import(file))
    LootSlot=function(i) request(i) fn(i) end
    local s=window()
    assert(#auto==1 and auto[1]==2 and s[1].state=="Skipped")
    LootSlot=request
end
interrupt(function() loot[1]="item:75" end)
interrupt(function() GetLootThreshold=function() return 1 end end)
GetLootThreshold=normalThreshold
interrupt(function() host(2) end)
host(1)
interrupt(function() assert(A.import(file)) end)
interrupt(function() fire("LOOT_SLOT_CLEARED",1) end)
interrupt(function() fire("LOOT_CLOSED") end)
interrupt(function() GetLootSlotInfo=function(i) return 1,"",1,nil,1,true end end)
GetLootSlotInfo=info
LootSlot=function(i)
    request(i)
    if i==2 then error("simulated failure") end
    fire("LOOT_SLOT_CLEARED",i)
end
scan=window()
assert(scan.requests==2 and scan.cleared==1 and scan[2].state=="Failed")
local serial=A.db.serial
for i=1,40 do loot[i]="item:"..(200+i) end
LootSlot=function(i) request(i) fire("LOOT_SLOT_CLEARED",i) end
scan=window()
assert(scan.requests==40 and scan.cleared==40 and auto[1]==40 and auto[40]==1)
assert(A.db.serial==serial and #A.db.history==0 and not next(A.db.held))
assert(not A.db.sweep and not scan.priorities)
