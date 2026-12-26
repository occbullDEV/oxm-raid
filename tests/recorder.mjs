import {Lua} from 'wasmoon-lua5.1'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8')
const files=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const facade=read('tests/wow.lua')+'\n'+read('tests/world.lua')+'\n'+(process.env.OXM_PATCH||'')
const cases={
  kill:`
    units.boss1={name="Rage",guid=guid(17767),hp=10,max=100}
    offline={[3]=true}
    pull(618,"Rage",true)
    local p=OXMRaidSync.pulls[1]
    assert(#OXMRaidSync.pulls==1 and p.e==618 and p.n=="Rage" and p.d==4 and p.s==25 and p.i==534)
    assert(p.k==true and p.h==nil and p.b-p.a==5 and p.x==nil)
    assert(#p.p==2 and p.p[1]==A.me)
    assert(A.recorder.tonight()[1].kills==1 and A.recorder.pulls(1)[1].duration==5)`,
  splitTag:`
    A.db.plan={pages={},splitScope=string.rep("a",64)}
    pull(618,"Rage",false)
    assert(OXMRaidSync.pulls[1].x==A.db.plan.splitScope)`,
  wipe:`
    units.boss1={name="Rage",guid=guid(17767),hp=100,max=100}
    fire("ENCOUNTER_START",618,"Rage",4,25)
    units.boss1.hp=41.26 advance(2)
    units.boss1.hp=80 advance(2)
    units.boss1.hp=secret advance(1)
    units.boss1.hp=0 advance(1)
    fire("ENCOUNTER_END",618,"Rage",4,25,0)
    local p=OXMRaidSync.pulls[1]
    assert(p.k==false and p.h==41.3)
    pull(618,"Rage",false)
    local row=A.recorder.tonight()[1]
    assert(row.pulls==2 and row.kills==0 and row.best==41.3)
    assert(#timers<3)`,
  addsDoNotHideBoss:`
    units.boss1={name="Rage",guid=guid(17767),hp=70,max=100}
    units.boss2={name="Add",guid=guid(1),hp=2,max=100}
    pull(618,"Rage",false)
    assert(OXMRaidSync.pulls[1].h==70)`,
  noBossFrames:`
    units.raid2target={name="Rage",guid=guid(17767),hp=30,max=100}
    pull(618,"Rage",false)
    assert(OXMRaidSync.pulls[1].h==30)
    units={}
    pull(618,"Rage",false)
    assert(OXMRaidSync.pulls[2].h==nil)`,
  secrets:`
    units.boss1={name=secret,guid=secret,hp=secret,max=secret}
    target=secret
    pull(618,"Rage",false)
    assert(OXMRaidSync.pulls[1].h==nil)
    pull(secret,secret,true)
    assert(#OXMRaidSync.pulls==1)
    pull(619,secret,true)
    assert(OXMRaidSync.pulls[2].n=="Anetheron")
    open({secret},{link})
    fire("UNIT_SPELLCAST_SUCCEEDED","player",nil,secret)
    open({guid(3)},{link})
    assert(#OXMRaidSync.drops==0)`,
  outside:`
    place={"Hyjal","none",0,"",0,0,false,1}
    pull(618,"Rage",true)
    assert(#OXMRaidSync.pulls==0)
    open({guid(5)},{link})
    open({guid(6,2,"GameObject")},{link})
    assert(#OXMRaidSync.drops==1 and find(guid(5)).i==1)`,
  midPull:`
    fire("ENCOUNTER_START",618,"Rage",4,25)
    fire("PLAYER_ENTERING_WORLD",false,false)
    fire("ENCOUNTER_END",618,"Rage",4,25,1)
    assert(#OXMRaidSync.pulls==0)
    fire("ENCOUNTER_START",618,"Rage",4,25)
    A.recorder.init()
    fire("ENCOUNTER_END",618,"Rage",4,25,1)
    fire("ENCOUNTER_START",618,"Rage",4,25)
    fire("ENCOUNTER_END",619,"Other",4,25,1)
    assert(#OXMRaidSync.pulls==0)`,
  trashAfterBoss:`
    units.boss1={name="Rage",guid=guid(17767),hp=10,max=100}
    pull(618,"Rage",true)
    units={}
    open({guid(99)},{link})
    assert(A.drops[1].boss==nil and find(guid(99)).e==nil)
    open({guid(17767)},{link})
    assert(A.drops[1].boss=="Rage" and find(guid(17767)).e==618)
    open({guid(99,2)},{link})
    assert(A.drops[1].boss==nil)
    -- The same item from trash and boss: a bag copy has no certain origin.
    assert(A.recorder.itemBoss(18832)==nil)`,
  wipeIsNoKill:`
    units.boss1={name="Rage",guid=guid(17767),hp=10,max=100}
    pull(618,"Rage",false)
    open({guid(9,1,"GameObject")},{link})
    assert(A.drops[1].boss==nil and not find(guid(9,1,"GameObject"),"c").e)`,
  bagCopy:`
    units.boss1={name="Rage",guid=guid(17767),hp=10,max=100}
    pull(618,"Rage",true)
    open({guid(17767)},{link})
    fire("LOOT_CLOSED")
    pull(619,"Next",true)
    bag[1]="copy"
    assert(A.fromBag(0,1))
    assert(select(2,next(A.db.held)).boss=="Rage")`,
  reloadBeforeLoot:`
    units.boss1={name="Rage",guid=guid(17767),hp=10,max=100}
    pull(618,"Rage",true)
    units={}
    A.recorder.init()
    open({guid(17767)},{link})
    assert(A.drops[1].boss=="Rage")`,
  chest:`
    GetLootMethod=function() return "group" end
    C_PartyInfo.GetLootMethod=function() return 3 end
    fire("PARTY_LOOT_METHOD_CHANGED")
    pull(621,"Chest Boss",true)
    -- Nobody can say where this roll came from.
    fire("START_LOOT_ROLL",4,60000)
    assert(A.rolls[4].boss==nil)
    A.rolls={}
    fire("START_LOOT_ROLL",5,60000)
    open({guid(185119,1,"GameObject")},{link})
    fire("START_LOOT_ROLL",6,60000)
    assert(A.rolls[5].boss=="Chest Boss" and A.rolls[6].boss=="Chest Boss")
    local d=find(guid(185119,1,"GameObject"),"c")
    assert(d.e==621 and d.l=="18832:1" and d.n==3)
    advance(301)
    open({guid(185120,2,"GameObject")},{link})
    assert(not find(guid(185120,2,"GameObject"),"c").e)`,
  chestElsewhere:`
    pull(621,"Chest Boss",true)
    place={"Other","raid",4,"",25,0,false,999}
    open({guid(185119,1,"GameObject")},{link})
    assert(not find(guid(185119,1,"GameObject"),"c").e)`,
  areaLoot:`
    local a,b=guid(1,1),guid(1,2)
    open({{a,2,b,3},{b,1},{a,1}},{"item:111","item:222","item:222"})
    assert(#OXMRaidSync.drops==2)
    assert(find(a).l=="111:2;222:1" and find(b).l=="111:3;222:1")`,
  reopen:`
    local g=guid(1)
    open({{g,1},{g,1},{g,2}},{link,link,"item:5"})
    assert(find(g).l=="5:2;18832:2")
    local at=find(g).t
    advance(20)
    open({{g,1}},{link})
    open({{g,1}},{"item:7"})
    assert(#OXMRaidSync.drops==1 and find(g).l=="5:2;7:1;18832:2" and find(g).t==at)`,
  skipped:`
    local g=guid(1)
    local info=GetLootSlotInfo
    GetLootSlotInfo=function(i)
        if i==1 then return 1,"",1,nil,1,false,true,77 end
        if i==2 then return 1,"",1,1901,1,false end
        if i==3 then return 1,"12 Copper",0,nil,0,false,false,nil,false,true end
        return info(i)
    end
    local class=C_Item.GetItemInfoInstant
    C_Item.GetItemInfoInstant=function(id) if id==44 then return id,nil,nil,"",1,12 end return class(id) end
    open({{g,1},{g,1},{g,1234},{g,1},{g,1}},{"item:1","item:2","item:3","item:44","item:55"})
    assert(find(g).l=="55:1" and find(g).w==1)
    GetLootSlotInfo=function() return 1,"12 Copper",0,nil,0,false,false,nil,false,true end
    open({{guid(2),12}},{nil,"x"})
    target=guid(3)
    open({},{})
    assert(find(guid(3)).l=="" and not find(guid(3)).w)
    -- A link still loading is not an empty corpse.
    GetLootSlotInfo=info
    local n=#OXMRaidSync.drops
    GetNumLootItems=function() return 1 end
    open({{guid(4),1}},{})
    assert(#OXMRaidSync.drops==n)
    IsFishingLoot=function() return true end
    open({{guid(5),1}},{link})
    open({{"Item-4372-0-00AB",1}},{link})
    assert(#OXMRaidSync.drops==n)`,
  coinsOnly:`
    GetLootSlotInfo=function() return 1,"12 Copper",0,nil,0,false,false,nil,false,true end
    GetNumLootItems=function() return 1 end
    open({{guid(2),12}},{})
    assert(find(guid(2)).l=="" and find(guid(2)).w==1 and find(guid(2)).n==3)`,
  actions:`
    local g=guid(1)
    target=g
    open({g},{link})
    -- Another rank with the same localized name.
    fire("UNIT_SPELLCAST_SUCCEEDED","player",nil,8617)
    fire("LOOT_CLOSED")
    corpse,loot={g},{"item:2934"}
    fire("LOOT_READY") advance(3) fire("LOOT_OPENED",false)
    assert(find(g).l=="18832:1" and find(g,"s").l=="2934:1" and #OXMRaidSync.drops==2)
    advance(2)
    open({guid(2)},{link})
    assert(find(guid(2)))
    target,targetAlive=guid(3),true
    open({target},{link})
    assert(#OXMRaidSync.drops==3)
    fire("UNIT_SPELLCAST_SUCCEEDED","player",nil,921)
    open({target},{link})
    assert(find(target,"p") and #OXMRaidSync.drops==4)
    fire("UNIT_SPELLCAST_SUCCEEDED","player",nil,2575)
    open({guid(8,1,"GameObject")},{link})
    assert(#OXMRaidSync.drops==4)
    -- Ordinary casts change nothing.
    targetAlive=false
    fire("UNIT_SPELLCAST_SUCCEEDED","player",nil,133)
    open({guid(9)},{link})
    assert(find(guid(9)))`,
  session:`
    open({guid(1)},{link})
    fire("LOOT_CLOSED")
    A.recorder.init()
    fire("PLAYER_ENTERING_WORLD",false,true)
    open({guid(1)},{"item:5"})
    assert(#OXMRaidSync.drops==1)
    fire("PLAYER_ENTERING_WORLD",true,false)
    open({guid(1)},{"item:6"})
    assert(#OXMRaidSync.drops==(A.forever and 2 or 1))`,
  caps:`
    A.recorder.set("pulls",true)
    for i=1,320 do pull(618,"Rage",false,1) end
    assert(#OXMRaidSync.pulls==300)
    place[2]="party"
    for i=1,5000 do
        fire("LOOT_CLOSED") corpse,loot={guid(1,i)},{"item:"..i} fire("LOOT_READY")
    end
    assert(#OXMRaidSync.drops==3000 and not find(guid(1,2000)) and find(guid(1,2001)) and find(guid(1,5000)))
    local count=0
    A.recorder.init()
    assert(#OXMRaidSync.drops==3000 and #OXMRaidSync.pulls==300)`,
  damagedSave:`
    for _,bad in ipairs({7,"x",{v=2},{v=1,pulls="x",drops={1,{},{g=1}}},{v=1,pulls={{e="a"}}}}) do
        OXMRaidSync=bad
        A.recorder.init()
        assert(OXMRaidSync.v==1 and #OXMRaidSync.pulls==0 and #OXMRaidSync.drops==0)
    end
    OXMRaidDB.lastKill={at="x"}
    A.recorder.init()
    assert(OXMRaidSync.build and OXMRaidSync.realm=="Home")`,
  switches:`
    A.recorder.set("pulls",false) A.recorder.set("drops",false)
    units.boss1={name="Rage",guid=guid(17767),hp=10,max=100}
    pull(618,"Rage",true)
    open({guid(17767)},{link})
    assert(#OXMRaidSync.pulls==0 and #OXMRaidSync.drops==0 and A.drops[1].boss=="Rage")
    assert(not A.recorder.set("other",true) and not A.recorder.status().recordPulls)`,
  practice:`
    fire("LOOT_CLOSED")
    A.toggleDemo()
    assert(A.demo)
    pull(618,"Rage",true)
    assert(#OXMRaidSync.pulls==1 and not OXMRaidSync.pulls[1].x)`,
  logging:`
    local state,calls,busy=false,0,false
    function LoggingCombat(...)
        calls=calls+1
        if busy then return nil end
        if select("#",...)>0 then state=(...) and true or false end
        return state
    end
    local asked=0
    A.recorder.onAskLogging=function(answer) asked=asked+1 answer(true) end
    fire("PLAYER_ENTERING_WORLD",false,false)
    fire("PLAYER_ENTERING_WORLD",false,false)
    assert(asked==1 and state and A.recorder.logging().ours)
    local before=calls
    for i=1,50 do A.recorder.logging() A.recorder.status() end
    assert(calls==before)
    A.recorder.init()
    place={"City","none",0,"",0,0,false,1}
    UnitIsDeadOrGhost=function() return true end
    fire("PLAYER_ENTERING_WORLD",false,false)
    assert(state)
    UnitIsDeadOrGhost=function() return false end
    busy=true
    fire("PLAYER_ENTERING_WORLD",false,false)
    assert(state and A.recorder.logging().ours)
    busy=false advance(12)
    assert(not state and not A.recorder.logging().ours)
    -- The player's own log is never stopped.
    state=true
    place[2]="raid" fire("PLAYER_ENTERING_WORLD",false,false)
    place[2]="none" fire("PLAYER_ENTERING_WORLD",false,false)
    assert(state)`,
  loggingOff:`
    function LoggingCombat() error("not asked for") end
    fire("PLAYER_ENTERING_WORLD",false,false)
    A.recorder.set("log",false)
    assert(not A.recorder.logging().enabled)`,
  follow:`
    local function plan(title,extra)
        extra=extra or {}
        extra.bossName,extra.sections=title,{{title="Tank",slots={{player=A.me}}}}
        return extra
    end
    A.db.plan=A.plan({version=3,assignments={plan("Trash"),plan("Archimonde"),plan("Hyjal",{customTitle="Pull 3",encounterId=50620}),plan("Azgalor",{customTitle="Gate"})}})
    A.page=1
    fire("ENCOUNTER_START",622,"Erzmond",4,25)
    assert(A.page==2)
    fire("ENCOUNTER_START",620,"Kaz'rogal",4,25)
    assert(A.page==3)
    fire("ENCOUNTER_START",621,"Azgalor der Große",4,25)
    assert(A.page==4)
    fire("ENCOUNTER_START",50622,"?",4,25)
    assert(A.page==2)
    fire("ENCOUNTER_START",9999,"Trash",4,25)
    assert(A.page==1)
    fire("ENCOUNTER_START",9999,"Unknown",4,25)
    fire("ENCOUNTER_START",secret,secret,4,25)
    assert(A.page==1)
    assert(A.encounters[1084]=="Onyxia" and A.encounters[251084]=="Onyxia" and A.encounters[50649]==A.encounters[649])`,
}
const only=process.argv[2]
for(const version of [16001,20505,20506]){
  for(const [name,body] of Object.entries(cases)){
    if(only&&only!==name)continue
    const vm=await Lua.create()
    try{
      await vm.doString('A={} who=1 version='+version+'\n'+facade+'\nraidWorld()')
      for(const f of files){
        vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
        await vm.doString('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
      }
      await vm.doString('print=function() end fire("PLAYER_LOGIN") advance(1)')
      await vm.doString(body+'\nassert(not A.recorder.fault,A.recorder.fault)')
    }catch(e){throw new Error(version+' '+name+': '+e.message)}
    finally{vm.global.close()}
  }
  console.log('PASS',version,only||Object.keys(cases).length+' recorder cases')
}
if(!only){
  assert.match(read('OXMRaid/OXMRaid.toc'),/^## SavedVariables: OXMRaidSync$/m)
}
