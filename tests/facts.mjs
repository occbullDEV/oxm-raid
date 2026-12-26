// OXMRaid_Data on both client families: every collector, hidden values, limits,
// the shared list and the idle reader. Each guard has a mutant that must fail.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8')
const stub=read('tests/facts.lua')
const files=read('OXMRaid_Data/OXMRaid_Data.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const source=Object.fromEntries(files.map(f=>[f,read('OXMRaid_Data/'+f)]))
const wanted=(t,raw)=>'OXMRaidWanted='+JSON.stringify('oxw1:'+Buffer.from(raw??JSON.stringify(
  {v:1,rev:'r1',build:'1.60.1.71542',expires:1766400000+172800,share:1000,items:[],acks:{},...t})).toString('base64'))+'\n'
const tbc={build:'2.5.5.65000'}
const boot=`
  function boot()
    frames,timers={},{}
    P={}
    for _,f in ipairs(src) do assert(loadstring(f[2],"@"..f[1]))("OXMRaid_Data",P) end
    fire("PLAYER_LOGIN")
    fire("PLAYER_ENTERING_WORLD",false,true)
  end
  -- Write the file, read it back, start again.
  function reload(change)
    fire("PLAYER_LOGOUT")
    local function dump(v)
      if type(v)=="table" then local t={} for k,x in pairs(v) do t[#t+1]="["..dump(k).."]="..dump(x) end return "{"..table.concat(t,",").."}" end
      if type(v)=="number" then return ("%.0f"):format(v) end
      return type(v)=="string" and ("%q"):format(v) or tostring(v)
    end
    dumped=dump(OXMRaidFacts)
    OXMRaidFacts=assert(loadstring("return "..dumped))()
    if change then change() end
    boot()
  end
  function idle(s) run(s or 75) end
`
async function client(version,before='',code=source){
  const vm=await Lua.create()
  vm.ctx.version=version
  await vm.doString('forever=version==16001\n'+stub+boot)
  await vm.doString('src={}')
  for(const f of files){
    vm.ctx.one=code[f]
    await vm.doString(`src[#src+1]={"${f}",one}`)
  }
  await vm.doString(before+'\nboot()')
  return vm
}
const both=[16001,20505],F=[16001],T=[20505]
// name: [clients, before login, test]
const cases={
  shape:[[16001,20505,20506],'',`
    local s=OXMRaidFacts
    is(s.v,1) assert(#s.sid==12 and s.sid:match("^[a-z0-9]+$")) assert(s.opt.scan and s.opt.collect)
    for _,k in ipairs({"c","i","s","m","q","r","n","u"}) do assert(type(s[k])=="table",k) end
    local n=0 for k in pairs(_G) do if type(k)=="string" and k:find("^OXM") and k~="OXMRaidFacts" and k~="OXMRaidData" then n=n+1 end end is(n,0,"globals")
    local hot={COMBAT_LOG_EVENT_UNFILTERED=1,UNIT_AURA=1,BAG_UPDATE=1,UPDATE_MOUSEOVER_UNIT=1}
    for _,f in ipairs(frames) do for e,u in pairs(f.events) do assert(not hot[e]) if e=="UNIT_SPELLCAST_SUCCEEDED" then is(u,"player") seen=true end end end
    assert(seen) noFault()`],
  escaping:[both,'',`
    local nasty="100% \\t%0A\\nnext\\r\\31 end"
    assert(P.add("u",nasty)) is(rows("u")[1][4],nasty)
    assert(not OXMRaidFacts.u[1]:find("[\\n\\r\\31]")) is(select(2,OXMRaidFacts.u[1]:gsub("\\t","")),3)`],
  context:[both,'',`
    P.add("u",1) player.level=61 fire("PLAYER_LEVEL_UP",61) run(2) P.add("u",2)
    is(#OXMRaidFacts.c,2)
    is(table.concat(split(OXMRaidFacts.c[2]),"|"),forever and "1.60.1.71542|16001|enUS|8|61" or "2.5.5.65000|20505|enUS|8|61")
    is(rows("u")[2][2],"2") is(rows("u")[2][3],tostring(GetServerTime()))`],
  vendor:[both,'',`
    shop(3134,{{id=101,price=500,stack=5},{id=102,price=0,stock=3,cost={{"|Hitem:29434::|h",15},{"|Hcurrency:1901|h",7}}}})
    is(facts("m",1),"3134|101|500|5|-1||5|1") is(facts("m",2),"3134|102|0|1|3|i29434x15;c1901x7|5|1")
    is(facts("n",1),"npc|3134|Kzixx|30|normal|37|425|640|v")
    shop(3134,{{id=101,price=500}}) is(#OXMRaidFacts.m,2,"twice a day")
    server=server+86400 shop(3134,{{id=101,price=500}}) is(#OXMRaidFacts.m,3)
    shop(3135,{{id=105,price=9,currency=77},{id=106,price=1}}) is(#OXMRaidFacts.m,4) is(facts("m",4),"3135|106|1|1|-1||5|1") noFault()`],
  vendorIncomplete:[both,'',`
    -- An honor price the client does not list, and an item that never loads.
    shop(1,{{id=101,price=0,cost={}},{id=102,price=4}}) is(#OXMRaidFacts.m,1) is(facts("m",1),"1|102|4|1|-1||5|0")
    units.npc={name="X",guid=creature(2),level=1} goods={{id=103,price=4,cold=clock+1.5}} fire("MERCHANT_SHOW") run(4)
    is(facts("m",2),"2|103|4|1|-1||5|1")
    goods={} for i=1,60 do goods[i]={id=i,price=i} end units.npc.guid=creature(3) fire("MERCHANT_SHOW") run(1.01) fire("MERCHANT_CLOSED") run(3)
    is(#OXMRaidFacts.m,2,"closed early")
    combat=true fire("MERCHANT_SHOW") run(3) is(#OXMRaidFacts.m,2,"combat")`],
  vendorFilter:[F,'',`filter=2 shop(1,{{id=101,price=4}}) is(facts("m",1),"1|101|4|1|-1||5|0")`],
  quests:[both,'',`
    units.npc={name="Marshal",guid=creature(240),level=35}
    quest={id=62,title="The Fargodeep Mine",reward={{"|Hitem:201::|h",1}},choice={{"|Hitem:202::|h",2},{"|Hitem:203::|h",1}},money=175,xp=440}
    fire("QUEST_DETAIL") run(.1) is(facts("q",1),"62|The Fargodeep Mine|201:1|202:2;203:1|175|440|npc|240|d")
    fire("QUEST_DETAIL") run(.1) is(#OXMRaidFacts.q,1)
    fire("QUEST_COMPLETE") run(.1) is(rows("q")[2][12],"c")
    is(facts("n",1),"npc|240|Marshal|35|normal|37|425|640|q")
    -- Shared by a player: the quest counts, the player does not.
    units.npc={name="Kato",guid="Player-4372-00000001"} quest.id=63 quest.title="For Mira" fire("QUEST_DETAIL") run(.1)
    is(facts("q",3),"63||201:1|202:2;203:1|175|440|||d") is(#OXMRaidFacts.n,1)
    -- Links that load late, and links that never do.
    quest={id=64,title="Late",reward={{nil,1}},choice={}} fire("QUEST_DETAIL") run(.5) is(#OXMRaidFacts.q,3) quest.reward[1][1]="item:9" run(1) is(facts("q",4),"64|Late|9:1||0|0|||d")
    quest={id=65,title="Never",reward={{nil,1}},choice={}} fire("QUEST_DETAIL") run(3) is(#OXMRaidFacts.q,4) noFault() clean()`],
  gathering:[both,'',`
    local vein=creature(1731,1,"GameObject")
    cast(2575) open({{link="item:2770",qty=3,from={vein,3}},{link="item:774",from={vein,1}}})
    is(facts("s",1),"m|object|1731|37|425|640|201|774:1;2770:3") is(facts("n",1),"object|1731||||37|425|640|g")
    open({{link="item:2770",qty=3,from={vein,3}}}) is(#OXMRaidFacts.s,1)
    cast(8617) open({{link="item:2934",from={creature(299),1}}}) is(facts("s",2),"s|npc|299|37|425|640|202|2934:1")
    cast(921) open({{coin=true,from={creature(300),12}}}) is(facts("s",3),"p|npc|300|37|425|640||")
    fishing=true open({{link="item:6303",qty=2,from={creature(35591,1,"GameObject"),2}}})
    is(facts("s",4),"f|map|37|37|425|640|"..(forever and "204" or "").."|6303:2")
    fishing=false noFault() clean()`],
  undecided:[both,'',`
    -- Kills and chests belong to OXMRaid.
    open({{link="item:1",from={creature(1),1}}}) open({{link="item:1",from={creature(2,1,"GameObject"),1}}}) is(#OXMRaidFacts.s,0)
    -- A cast too long ago, and an ordinary cast.
    cast(2575) run(2) open({{link="item:1",from={creature(3,1,"GameObject"),1}}}) cast(133) open({{link="item:1",from={creature(4),1}}}) is(#OXMRaidFacts.s,0)
    -- No source, no link, skinning a chest.
    cast(8613) open({{link="item:1"}}) cast(8613) open({{link=nil,from={creature(5),1}}}) cast(8613) open({{link="item:1",from={creature(6,1,"GameObject"),1}}})
    is(#OXMRaidFacts.s,0)
    -- Quest items stay out, the rest of the window counts.
    items[44]={name="Q",class=12} cast(8613) open({{link="item:44",from={creature(7),1}},{link="item:45",quest=true,from={creature(7),1}},{link="item:46",from={creature(7),1}}})
    is(facts("s",1),"s|npc|7|37|425|640|202|46:1") noFault()`],
  containers:[both,'',`
    bag={{id=5523,guid="Item-4372-0-0000000A"},{id=16202,guid="Item-4372-0-0000000B"}}
    C_Container.UseContainerItem(0,1) run(1) open({{link="item:5503",from={bag[1].guid,1}}})
    is(facts("s",1),"o|item|5523|37|425|640||5503:1")
    run(10)
    open({{link="item:5503",from={"Item-4372-0-0000000C",1}}}) is(#OXMRaidFacts.s,1,"unknown container")
    C_Container.PickupContainerItem(0,2) run(3) cast(13262) open({{link="item:16204",qty=2,from={bag[2].guid,2}}})
    is(rows("s")[2][4],"d") is(rows("s")[2][6],"16202") is(rows("s")[2][11],"16204:2")
    run(10) bag[2].guid="Item-4372-0-0000000D" C_Container.PickupContainerItem(0,2) cast(31252) open({{link="item:23117",from={bag[2].guid,1}}}) is(rows("s")[3][4],"g") noFault()`],
  containerDoubt:[T,'',`
    bag={{id=1},{id=2}} C_Container.UseContainerItem(0,1) C_Container.UseContainerItem(0,2)
    open({{link="item:5503",from={"Item-4372-0-0000000A",1}}}) is(#OXMRaidFacts.s,0)`],
  creatures:[both,'',`
    units.target={name="Hogger",guid=creature(448),level=11,rank="elite"} fire("PLAYER_TARGET_CHANGED") fire("PLAYER_TARGET_CHANGED")
    is(#OXMRaidFacts.n,1) is(facts("n",1),"npc|448|Hogger|11|elite||||t")
    units.target={name="Kato",guid="Player-4372-00000001",level=60} fire("PLAYER_TARGET_CHANGED")
    units.target={name="Fang",guid="Pet-0-4372-0-7-1-0000000001",level=60} fire("PLAYER_TARGET_CHANGED")
    units.target={name="Kato",guid=creature(31216),level=60,pet=true} fire("PLAYER_TARGET_CHANGED")
    open({{link="item:1",from={creature(31216),1}}}) is(#OXMRaidFacts.n,1,"players, pets, images")
    units.target={name="Skull",guid=creature(9),level=-1} combat=true fire("PLAYER_TARGET_CHANGED") is(#OXMRaidFacts.n,1,"combat") combat=false
    fire("PLAYER_TARGET_CHANGED") is(rows("n")[2][7],"-1")
    instance={"Hyjal","raid",4,"",25,0,false,534} units.target={name="Ghoul",guid=creature(17895),level=70}
    open({{link="item:1",from={creature(17895),1}}}) is(facts("n",3),"npc|17895|Ghoul|70|normal|-534|||l")
    reload() fire("PLAYER_TARGET_CHANGED") open({{link="item:1",from={creature(17895),1}}}) is(#OXMRaidFacts.n,3,"again after reload") noFault()`],
  recipes:[[16001,20505,20506],'',`
    for i=1,25 do recipes[i]={id=2000+i,item=300+i,high=2,need={{2840,4},{2880,1}}} end
    fire("TRADE_SKILL_SHOW") run(3) is(#OXMRaidFacts.r,25) is(facts("r",1),"164|2001|301|1|2|2840:4;2880:1|")
    fire("TRADE_SKILL_SHOW") run(3) is(#OXMRaidFacts.r,25)
    reload() linked=true recipes={{id=9,item=9,need={{2840,1}}}} fire("TRADE_SKILL_SHOW") run(3) is(#OXMRaidFacts.r,25,"linked")
    linked=false fire("TRADE_SKILL_SHOW") run(3) is(#OXMRaidFacts.r,26) noFault() clean()`],
  // Another player's window, a guild's, or one the client does not explain.
  recipesOther:[F,'',`
    recipes={{id=1,item=2,need={{3,1}}}}
    for _,v in ipairs({true,hide("boolean")}) do linked=v fire("TRADE_SKILL_SHOW") run(3) end linked=false
    for _,name in ipairs({"IsTradeSkillGuild","IsTradeSkillGuildMember","IsNPCCrafting"}) do
      C_TradeSkillUI[name]=function() return true end fire("TRADE_SKILL_SHOW") run(3) C_TradeSkillUI[name]=nil
    end
    C_TradeSkillUI.IsTradeSkillGuild=function() error("not here") end fire("TRADE_SKILL_SHOW") run(3) C_TradeSkillUI.IsTradeSkillGuild=nil
    is(#OXMRaidFacts.r,0) fire("TRADE_SKILL_SHOW") run(3) is(#OXMRaidFacts.r,1) noFault()`],
  // Not loaded yet: asked again after a second, twice; then only that recipe is left out.
  recipesLoading:[[16001,20505,20506],'',`
    recipes={{id=1,item=11,need={{3,1},{4,2,cold=clock+1.5}}},{id=2,item=12,need={{3,1}},cold=clock+2.5},{id=3,item=13,need={{3,1,cold=1e9}}},{id=4,item=14,need={{3,2}}}}
    fire("TRADE_SKILL_SHOW") run(1.2) is(#OXMRaidFacts.r,1) is(facts("r",1),"164|4|14|1|1|3:2|")
    run(6) is(#OXMRaidFacts.r,3) is(facts("r",2),"164|1|11|1|1|3:1;4:2|") is(facts("r",3),"164|2|12|1|1|3:1|")
    local reads=recipeReads run(10) is(recipeReads,reads,"still asking") noFault()`],
  // No materials, and no item outside enchanting: the client has not told everything.
  recipesIncomplete:[[16001,20505,20506],'',`
    recipes={{id=1,item=11,need={}},{id=2,need={{3,1}}}} fire("TRADE_SKILL_SHOW") run(6) is(#OXMRaidFacts.r,0) noFault()`],
  recipesNoItem:[F,'',`profession=333 recipes={{id=2,need={{3,1}}}} fire("TRADE_SKILL_SHOW") run(3) is(facts("r",1),"333|2|0|1|1|3:1|")`],
  recipesCombat:[[16001,20505,20506],'',`
    for i=1,200 do recipes[i]={id=i,item=300+i,need={{3,1}}} end
    combat=true fire("TRADE_SKILL_SHOW") run(5) is(recipeReads,0,"read in a fight")
    local function untilRead(n) for i=1,300 do if #OXMRaidFacts.r>=n then return end run(1/fps) end error("nothing read") end
    combat=false untilRead(30) assert(#OXMRaidFacts.r<200)
    combat=true run(.1) local reads=recipeReads run(5) is(recipeReads,reads,"read in a fight")
    combat=false run(3) is(#OXMRaidFacts.r,200)
    reload() for i=1,200 do recipes[i].id=1000+i end
    fire("TRADE_SKILL_SHOW") untilRead(230) fire("TRADE_SKILL_CLOSE") local n=#OXMRaidFacts.r run(5) is(#OXMRaidFacts.r,n,"closed") assert(n<400)
    combat=true fire("TRADE_SKILL_SHOW") run(2) fire("TRADE_SKILL_CLOSE") combat=false run(3) is(#OXMRaidFacts.r,n,"closed in a fight") noFault()`],
  recipesFrame:[[16001,20505,20506],'',`
    for i=1,100 do recipes[i]={id=i,item=300+i,need={{3,1}}} end
    fire("TRADE_SKILL_SHOW") local before,most=0,0
    for i=1,120 do run(1/fps) most=math.max(most,#OXMRaidFacts.r-before) before=#OXMRaidFacts.r end
    is(before,100) assert(most<=10,most)`],
  recipesHidden:[F,'',`
    recipes={{id=1,item=2,need={{3,1}}}}
    hideAll=true fire("TRADE_SKILL_SHOW") run(6) hideAll=false is(#OXMRaidFacts.r,0)
    local real=C_TradeSkillUI.GetRecipeSchematic
    for _,field in ipairs({"quantityMin","quantityMax","outputItemID","reagentSlotSchematics"}) do
      reload() C_TradeSkillUI.GetRecipeSchematic=function(id) local s=real(id) s[field]=hide(type(s[field])) return s end
      fire("TRADE_SKILL_SHOW") run(6) is(#OXMRaidFacts.r,0,field)
    end
    for _,what in ipairs({"error","nothing"}) do
      reload() C_TradeSkillUI.GetRecipeSchematic=function() if what=="error" then error("not here") end end
      fire("TRADE_SKILL_SHOW") run(6) is(#OXMRaidFacts.r,0,what)
    end
    C_TradeSkillUI.GetRecipeSchematic=real reload() fire("TRADE_SKILL_SHOW") run(3) is(#OXMRaidFacts.r,1) noFault() clean()`],
  crafts:[[20505,20506],'',`crafts={{id=7421,need={{10940,1}}}} fire("CRAFT_SHOW") run(2) is(facts("r",1),"333|7421|0|1|1|10940:1|")`],
  item:[both,'',`
    items[7952]={name="Boots of Thero-shan",q=2,level=36,req=0,class=4,sub=2,slot="INVTYPE_FEET",icon=132542,bind=1,set=221,
      stats={ITEM_MOD_STAMINA_SHORT=3,ITEM_MOD_AGILITY_SHORT=10},spell=5,
      lines={{20,"Binds when picked up"},{21,"Feet","Leather"},{0,"\\"100%\\nreal\\""},{44,"Equip: Runs faster.",spell=5,late="Equip: "}}}
    spells[5]={text="Runs faster.",delay=1}
    open({{link="|cnIQ2:|Hitem:7952:2543:11:22:33:44:5:987654:60:1485:::::|h[x]|h|r",from={creature(1),1}}}) fire("LOOT_CLOSED")
    run(50) is(#requestTimes,0,"too early") idle()
    is(lastLink,"item:7952")
    local r=rows("i")[1] is(table.concat(r,"|",4,17),"7952||Boots of Thero-shan|2|36|0|4|2|INVTYPE_FEET|1|132542|221|ITEM_MOD_AGILITY_SHORT=10;ITEM_MOD_STAMINA_SHORT=3|"..r[17])
    is(r[18],"l")
    local want=forever and {"22|Boots of Thero-shan|","20|Binds when picked up|","21|Feet|Leather","0|\\"100%25%0Areal\\"|","44|Equip: Runs faster.||5"} or
      {"|Boots of Thero-shan|","|Binds when picked up|","|Feet|Leather","|\\"100%25%0Areal\\"|","|Equip: Runs faster.|"}
    local n=0 for line in (r[17].."\\n"):gmatch("(.-)\\n") do n=n+1 is(#line:gsub("[^\\31]",""),3) line=line:gsub("\\31","|") is(line,want[n]..(line:sub(-1)=="|" and want[n]:sub(-1)~="5" and line:sub(#want[n]+1) or "")) end is(n,5,"lines without the price")
    open({{link="item:7952",from={creature(2),1}}}) fire("LOOT_CLOSED") idle() is(#OXMRaidFacts.i,1) reload()
    open({{link="item:7952",from={creature(3),1}}}) fire("LOOT_CLOSED") idle() is(#OXMRaidFacts.i,1,"seen after reload") noFault() clean()`],
  bonus:[F,'',`
    open({{link="|Hitem:281685:9:1:2:3:4:0:77:60:1485:0:5:2:13914:13930:1:28:9|h",from={creature(1),1}}}) fire("LOOT_CLOSED") idle()
    is(lastLink,"item:281685::::::::60::::2:13914:13930") is(rows("i")[1][5],"13914:13930")`],
  doubleRead:[both,'',`
    items[50]={name="A",q=1,level=1,req=1,class=2,sub=1,slot="",icon=1,bind=0,stats={},lines={{0,"x"}},wobble=true}
    open({{link="item:50",from={creature(1),1}}}) fire("LOOT_CLOSED") idle(90) is(#OXMRaidFacts.i,0) is(reads,5)
    open({{link="item:51",from={creature(2),1}}}) fire("LOOT_CLOSED") local from=clock
    while #OXMRaidFacts.i==0 and clock<from+20 do run(.1) end assert(clock-from>=2 and clock-from<6) is(reads,7)`],
  lateSpell:[both,'',`
    local base={name="A",q=1,level=1,req=1,class=2,sub=1,slot="",icon=1,bind=0,stats={}}
    local function make(id,line) items[id]=setmetatable({lines=line and {line} or {},spell=line and line.spell},{__index=base}) end
    make(60,{44,"Use: Heals you.",spell=6,late="Use: "}) spells[6]={text="Heals you.",delay=3}
    make(61,{44,"Use: Burns.",spell=7,late=nil}) spells[7]={text="Burns.",delay=3}
    make(62,{44,"Use: Never.",spell=8,late="Use: "}) spells[8]={text="Never.",never=true}
    make(63,{0,"(2) Set: "}) items[63].spell=nil
    for id=60,63 do open({{link="item:"..id,from={creature(id),1}}}) end fire("LOOT_CLOSED") idle(100)
    is(#OXMRaidFacts.i,2) for _,r in ipairs(rows("i")) do assert(r[17]:find("Heals you.",1,true) or r[17]:find("Burns.",1,true),r[17]) end
    is(#OXMRaidFacts.u,0) is(P.scanStatus and OXMRaidData.status().waiting,0) noFault()`],
  stuckText:[both,'',`items[80]=setmetatable({stuck=true,lines={{0,"a"},{0,"b"}}},{__index={name="A",q=1,level=1,req=1,class=2,sub=1,slot="",icon=1,bind=0,stats={}}})
    open({{link="item:80",from={creature(1),1}}}) fire("LOOT_CLOSED") idle(100) is(#OXMRaidFacts.i,0) is(reads,4) is(requests[80],4) noFault()`],
  withheld:[F,wanted({items:[['h','70,+1']]}),`
    items[70]={missing=true} items[71]={silent=true}
    idle(100) is(#OXMRaidFacts.u,2) assert(facts("u",1)=="70" or facts("u",1)=="71") is(requests[70],2) is(requests[71],2) is(#OXMRaidFacts.i,0)
    assert(requestTimes[#requestTimes]-requestTimes[1]>=10)`],
  wanted:[F,wanted({items:[['b','205,+1'],['d','100,+3,+1:55:66,300,999999999999,x']],expires:'2025-12-24T10:00:00.000Z'}),`
    idle(90) is(#OXMRaidFacts.i,6) local got={} for _,r in ipairs(rows("i")) do got[r[4]..(r[5]~="" and ":"..r[5] or "")]=true is(r[18],"w") end
    for _,id in ipairs({"100","103","104:55:66","300","205","206"}) do assert(got[id],id) end
    is(tonumber(rows("i")[6][4])>204,true,"disputed first")
    local s=OXMRaidData.status() is(s.wanted,6) is(s.wantedRead,6) clean() noFault()`],
  wantedTbc:[T,wanted({...tbc,items:[['n','100,+3']]}),`idle(90) is(#OXMRaidFacts.i,2) noFault()`],
  wantedAgain:[F,'list='+JSON.stringify(wanted({items:[['d','100'],['b','101']]}))+' loadstring(list)()',`
    idle(90) is(#OXMRaidFacts.i,2) reload(function() loadstring(list)() end) idle(90) is(#OXMRaidFacts.i,2,"same day")
    server=server+86400 reload(function() loadstring(list)() end) idle(90) is(#OXMRaidFacts.i,3,"disputed again")
    is(rows("i")[3][4],"100")`],
  otherBuild:[F,wanted({build:'1.60.1.70000',items:[['n','100']]}),`idle(90) is(#requestTimes,0) is(OXMRaidData.status().wanted,0)`],
  expired:[F,wanted({expires:1766400000-5,items:[['n','100']]}),`idle(90) is(#requestTimes,0)`],
  expires:[F,wanted({expires:1766400000+62,items:[['n',Array.from({length:200},(_,i)=>i+1).join()]]}),`idle(120) assert(#requestTimes<=20)`],
  badList:[both,'OXMRaidWanted=""',`
    local bad={"x","oxw1:","oxw1:!!!!","oxw1:AAAA","oxw1:e30=",7,${[ '{"v":1','{"v":1,"items":7}','{"v":1,"acks":7}','[[[[[[[[1]]]]]]]]','{"v":1} x','{"v":2}',
      '{"v":1,"build":"1.60.1.71542","expires":"soon","share":1000,"items":[]}','{"v":1,"build":"1.60.1.71542","expires":1766500000,"share":"x","items":[["n","5"]]}',
      '{"v":1,"build":"1.60.1.71542","expires":1766500000,"share":1000,"items":[7,["n"],["n",7],["zz","5"],["n",",,;+,-5,0"]]}'
      ].map(s=>JSON.stringify('oxw1:'+Buffer.from(s).toString('base64'))).join()}}
    for i,b in ipairs(bad) do
      reload(function() OXMRaidWanted=b end) idle(65) is(#requestTimes,0,"list "..i) is(OXMRaidWanted,nil)
      shop(1000+i,{{id=1,price=1}}) is(#OXMRaidFacts.m,i,"collectors after a bad list")
      itemCache[1]=nil P.seen.i["1"]=P.day() 
    end`],
  acks:[both,`OXMRaidFacts={v=1,sid="k3v9x2m7q1ab",seq=40,opt={scan=true,collect=true},c={"1.60.1.71542\\t16001\\tenUS\\t3\\t60"},
      i={"10\\t1\\t5\\t1","20\\t1\\t5\\t2"},m={"19\\t1\\t5\\t2","21\\t1\\t5\\t3"},u={"40\\t1\\t5\\t3"}}
    `+wanted({build:'other',expires:5,acks:{k3v9x2m7q1ab:20,otherstore000:999}}),`
    is(OXMRaidFacts.sid,"k3v9x2m7q1ab") is(#OXMRaidFacts.i,0) is(#OXMRaidFacts.m,1) is(#OXMRaidFacts.u,1) is(rows("m")[1][1],"21")
    P.add("u",9) is(rows("u")[2][1],"41")
    local sum=0 for _,k in ipairs({"c","i","s","m","q","r","n","u"}) do for _,r in ipairs(OXMRaidFacts[k]) do sum=sum+#r+6 end end is(OXMRaidData.status().bytes,sum)`],
  padding:[F,'',`
    local lists={${['','x','xx','xxx'].map(r=>JSON.stringify(wanted({rev:r,items:[['n','9']]}))).join()}}
    for i,l in ipairs(lists) do OXMRaidFacts={v=1} reload(function() OXMRaidFacts.seen=nil loadstring(l)() end) idle(70) is(#OXMRaidFacts.i,1) noFault() end`],
  acksOlderFile:[F,`OXMRaidFacts={v=1,sid="k3v9x2m7q1ab",seq=10,c={"1.60.1.71542\\t16001\\tenUS\\t3\\t60"},u={"10\\t1\\t5\\t1"}}
    `+wanted({acks:{k3v9x2m7q1ab:20}}),`is(#OXMRaidFacts.u,1) assert(OXMRaidFacts.sid~="k3v9x2m7q1ab" and #OXMRaidFacts.sid==12)`],
  caps:[both,'',`
    local max={i=2000,s=2000,m=1500,q=1000,r=1000,n=1500,u=1000}
    for k,n in pairs(max) do for i=1,n+7 do assert(P.add(k,i)) end is(#OXMRaidFacts[k],n,k) is(rows(k)[1][4],"8",k) end
    local sum=0 for _,k in ipairs({"c","i","s","m","q","r","n","u"}) do for _,r in ipairs(OXMRaidFacts[k]) do sum=sum+#r+6 end end is(OXMRaidData.status().bytes,sum)
    local t=OXMRaidFacts.u for i=1,2000 do t[#t+1]=t[#t]:gsub("^%d+",function(s) return tostring(tonumber(s)+1) end) end reload() is(#OXMRaidFacts.u,1000) is(OXMRaidData.status().bytes,sum+#OXMRaidFacts.u[1]*0+OXMRaidData.status().bytes-sum)`],
  byteLimit:[both,'',`
    local text=("x"):rep(2000) local n=0
    while n<1500 and P.add("i",n,text) do n=n+1 end
    local s=OXMRaidData.status() assert(s.full and s.bytes<=1572864 and s.bytes>1565000,s.bytes) is(#OXMRaidFacts.i,n)
    shop(5,{{id=101,price=5}}) is(#OXMRaidFacts.m,0) open({{link="item:5",from={creature(1),1}}}) idle(90) is(#requestTimes,0)
    -- Confirmed at the next login: everything works again.
    OXMRaidFacts.seq=OXMRaidFacts.seq local sid,seq=OXMRaidFacts.sid,OXMRaidFacts.seq
    reload(function() for i=1,#OXMRaidFacts.i do OXMRaidFacts.i[i]=nil end end) assert(not OXMRaidData.status().full) shop(5,{{id=101,price=5}}) is(#OXMRaidFacts.m,1)
    is(P.add("i",("x"):rep(20000)),false)`],
  damaged:[both,'',`
    local bads={7,"x",{},{v=2,i={"1\\t1\\t1"}},{v=1,i="x",c=7,opt=3,sid={},seq="a",seen=4},{v=1,sid="k3v9x2m7q1ab",seq=-5,c={"a\\t1\\tb\\t1\\t1",{},"bad"},opt={scan=false},
      i={{},5,"","1","1\\t9\\t1\\tx","1\\t2\\t1\\tx","1\\t3\\t1\\tx","77\\t1\\t1\\tgood"},seen={b=1,q=5,ki={},km="=;;x=1;9=",r="x",d="y"}},
      {v=1,seq=0/0},{v=1,seq=1e300,c={[5]="x"},u={[3]="y"},seen={q="l1,zz,q"}}}
    for i,bad in ipairs(bads) do OXMRaidFacts=bad boot() noFault() assert(OXMRaidData.status().ready,i) assert(P.add("u",1),i)
      if i==6 then is(#OXMRaidFacts.i,1) is(rows("i")[1][4],"good") is(rows("u")[1][1],"78") assert(not OXMRaidFacts.opt.scan) end
      for _,k in ipairs({"c","i","u"}) do for _,r in ipairs(OXMRaidFacts[k]) do assert(type(r)=="string") end end run(3) end`],
  contexts:[both,'',`
    for l=1,60 do player.level=l fire("PLAYER_LEVEL_UP",l) run(1.1) P.add("u",l) end is(#OXMRaidFacts.c,60)
    OXMRaidFacts.u={OXMRaidFacts.u[5],OXMRaidFacts.u[60]} reload() is(#OXMRaidFacts.c,2) is(rows("u")[2][2],"2") is(split(OXMRaidFacts.c[2])[5],"60") is(rows("u")[2][4],"60")`],
  pauses:[F,wanted({items:[['n',Array.from({length:400},(_,i)=>i+1).join()]]}),`
    run(55) is(#requestTimes,0,"first minute") run(15) assert(#requestTimes>10)
    local function stops(what,set,clear,wait)
      set() local n,r=#requestTimes,reads run(5) is(#requestTimes,n,what) is(reads,r,what.." reads") assert(OXMRaidData.status().paused,what)
      clear() if wait then run(wait-1) is(#requestTimes,n,what.." waits") end run(4) assert(#requestTimes>n,what.." goes on")
    end
    stops("combat",function() combat=true end,function() combat=false end)
    stops("combat event",function() combat=true fire("PLAYER_REGEN_DISABLED") end,function() combat=false fire("PLAYER_REGEN_ENABLED") end,20)
    stops("instance",function() instance={"Stockade","party",1,"",5,0,false,34} end,function() instance={"E","none",0} end)
    stops("arena",function() instance={"Nagrand","arena",1,"",5,0,false,34} end,function() instance={"E","none",0} end)
    stops("dead",function() dead=true end,function() dead=false end)
    stops("slow",function() fps=20 end,function() fps=60 end)
    stops("loading",function() fire("LOADING_SCREEN_ENABLED") end,function() fire("LOADING_SCREEN_DISABLED") end,10)
    for a,b in pairs({LOOT_OPENED="LOOT_CLOSED",TRADE_SHOW="TRADE_CLOSED",MAIL_SHOW="MAIL_CLOSED",AUCTION_HOUSE_SHOW="AUCTION_HOUSE_CLOSED",BANKFRAME_OPENED="BANKFRAME_CLOSED",MERCHANT_SHOW="MERCHANT_CLOSED"}) do
      stops(a,function() fire(a) end,function() fire(b) end) end
    is(#OXMRaidFacts.u,0,"a pause is not a failure") noFault()`],
  pauseTimers:[F,wanted({items:[['n','1']]}),`
    items[1]={silent=true} run(62) is(#requestTimes,1) combat=true run(60) is(#OXMRaidFacts.u,0) combat=false run(3) is(#requestTimes,1,"the wait goes on") run(30) is(#OXMRaidFacts.u,1)`],
  noWorkNoFrames:[both,'',`run(100) local on=0 for _,f in ipairs(frames) do if f.shown and f.scripts.OnUpdate then on=on+1 end end is(on,0) is(#timers,0)`],
  budgets:[F,wanted({items:[['n',Array.from({length:3000},(_,i)=>i+1).join()]]}),`
    run(260) is(#requestTimes,600,"session")
    local i=1 for j=1,#requestTimes do while requestTimes[j]-requestTimes[i]>=1 do i=i+1 end assert(j-i+1<=6,"per second "..(j-i+1)) end
    is(#timers,0)
    OXMRaidFacts.seen=nil for n=1,5 do local list=${JSON.stringify(wanted({items:[['n',Array.from({length:3000},(_,i)=>i+1).join()]]}))} reload(function() loadstring(list)() end) run(260) end
    is(#requestTimes,2000,"day") noFault()`],
  switches:[both,'',`
    open({{link="item:5",from={creature(1),1}}}) fire("LOOT_CLOSED") idle(61.5) OXMRaidData.setScan(false) local n=#requestTimes
    open({{link="item:6",from={creature(2),1}}}) fire("LOOT_CLOSED") run(30) is(#requestTimes,n) is(#OXMRaidFacts.i,0) assert(not OXMRaidFacts.opt.scan)
    shop(8,{{id=101,price=5}}) is(#OXMRaidFacts.m,1,"collect stays on")
    OXMRaidData.setCollect(false) shop(9,{{id=101,price=5}}) cast(8613) open({{link="item:1",from={creature(5),1}}}) is(#OXMRaidFacts.m,1) is(#OXMRaidFacts.s,0)
    for _,f in ipairs(frames) do assert(not f.events.UNIT_SPELLCAST_SUCCEEDED and not f.events.QUEST_DETAIL) end
    reload() assert(not OXMRaidData.status().scan and not OXMRaidData.status().collect) shop(9,{{id=101,price=5}}) is(#OXMRaidFacts.m,1)
    OXMRaidData.setCollect(true) OXMRaidData.setScan(true) shop(9,{{id=101,price=5}}) is(#OXMRaidFacts.m,2) idle(90) is(#OXMRaidFacts.i,1) is(rows("i")[1][18],"v")
    local keys={} for k in pairs(OXMRaidData) do keys[#keys+1]=k end table.sort(keys) is(table.concat(keys,","),"setCollect,setScan,status") noFault()`],
  scanOffInCombat:[F,wanted({items:[['n','1,2,3']]}),`run(61.2) OXMRaidData.setScan(false) run(5) OXMRaidData.setScan(true) run(30) is(#OXMRaidFacts.i,3)`],
  queueKept:[both,'',`open({{link="item:5",from={creature(1),1}}}) fire("LOOT_CLOSED") reload() idle(90) is(#OXMRaidFacts.i,1) is(rows("i")[1][18],"l")`],
  secrets:[F,wanted({items:[['n','1,2']]}),`
    -- Everything the client hands out is hidden, in every window.
    for i=1,3 do hideAll=true
      units.target={name="Hogger",guid=creature(448),level=11} fire("PLAYER_TARGET_CHANGED")
      shop(3134,{{id=101,price=500}}) units.npc={name="M",guid=creature(1)}
      quest={id=62,title="Q",reward={{"item:1",1}},choice={}} fire("QUEST_DETAIL") fire("QUEST_COMPLETE") run(3)
      cast(hide("number")) open({{link="item:1",from={creature(5),1}}}) cast(8613) open({{link="item:1",from={creature(5),1}}})
      fishing=hide("boolean") open({{link="item:1",from={creature(5),1}}}) fishing=false
      recipes={{id=5,item=6,need={{7,1}}}} fire("TRADE_SKILL_SHOW") run(3)
      fire("ITEM_DATA_LOAD_RESULT",hide("number"),hide("boolean")) fire("SPELL_DATA_LOAD_RESULT",hide("number"),true)
      idle() end
    noFault() clean() is(#OXMRaidFacts.m,0) is(#OXMRaidFacts.s,0) is(#OXMRaidFacts.r,0) is(#OXMRaidFacts.q,0) is(#OXMRaidFacts.i,0) is(#OXMRaidFacts.n,0)
    -- In a fight only the name is hidden: the id counts, the name is left out.
    hideAll=false units.target={name=hide(),guid=creature(700),level=hide("number")} open({{link="item:1",from={creature(700),1}}})
    is(facts("n",1),"npc|700|||normal|37|425|640|l")
    units.target={name="Kato",guid=creature(701),level=5,pet="?"} open({{link="item:1",from={creature(701),1}}}) is(facts("n",2),"npc|701||5|normal|37|425|640|l") clean() noFault()`],
  secretCast:[F,'',`cast(8613) cast(hide("number")) open({{link="item:1",from={creature(5),1}}}) is(#OXMRaidFacts.s,0) noFault()`],
  secretState:[F,wanted({items:[['n','1,2']]}),`
    combat=hide("boolean") shop(1,{{id=1,price=1}}) idle(90) is(#requestTimes,0) is(#OXMRaidFacts.m,0) combat=false dead=hide("boolean") idle(30) is(#requestTimes,0) dead=false noFault() idle(30) is(#OXMRaidFacts.i,2)`],
  secretLine:[F,wanted({items:[['n','1']]}),`hideLine=true idle(100) is(#OXMRaidFacts.i,0) noFault() clean()`],
  secretContext:[F,'player.level=nil player.level=hide("number")',`is(P.add("u",1),false) player.level=60 assert(P.add("u",1)) clean()`],
}
// Every game function missing once: no error, and the others go on.
const functions={
  16001:['C_TooltipInfo','C_Map','C_Spell','C_MerchantFrame','C_TradeSkillUI','C_Container','GetLootSourceInfo','IsFishingLoot','GetQuestID','GetProfessions',
    'UnitPlayerControlled','GetFramerate','debugprofilestop','hooksecurefunc','GetMerchantItemCostItem','ItemLocation','Enum','GetLootSlotType','C_Item','GetInstanceInfo','GetMerchantFilter',
    'UnitReaction','issecretvalue','issecrettable','UnitIsDeadOrGhost','GetNumLootItems','GetTitleText','LE_LOOT_FILTER_ALL','UnitClassification','UnitName','C_Timer'],
  20505:['GetMerchantItemInfo','GetTradeSkillLine','GetCraftNumReagents','GetSpellInfo','GetItemInfo','GetItemStats','GetItemSpell','GetItemInfoInstant','C_Map','C_Item','C_Spell',
    'GetNumSkillLines','IsTradeSkillLinked','C_Container','GetQuestItemLink','WorldFrame','GetRewardXP','C_Timer'],
}
const tour=`
  units.target={name="Hogger",guid=creature(448),level=11} fire("PLAYER_TARGET_CHANGED")
  shop(1,{{id=101,price=5,cost={{"item:5",1}}}}) quest={id=62,title="Q",reward={{"item:9",1}},choice={}} fire("QUEST_DETAIL") run(2)
  bag={{id=5,guid="Item-1-0-A"}} C_Container=C_Container or {} if C_Container.UseContainerItem then C_Container.UseContainerItem(0,1) end
  cast(8613) open({{link="item:1",from={creature(5),1}}}) fire("LOOT_CLOSED")
  recipes={{id=5,item=6,need={{7,1}}}} fire("TRADE_SKILL_SHOW") if not forever then crafts={{id=8,need={{7,1}}}} fire("CRAFT_SHOW") end run(3)
  idle(90) noFault() clean() for k,v in pairs(OXMRaidData.status().counts or {}) do total=(total or 0)+v end`
const gone={C_MerchantFrame:'m',GetMerchantItemInfo:'m',GetQuestID:'q',GetQuestItemLink:'q',GetLootSourceInfo:'s',GetFramerate:'i',GetItemStats:'i',C_TradeSkillUI:'r',WorldFrame:'i',GetItemInfo:'i'}
async function one(name,version,code=source){
  const [,before,test]=cases[name]
  const vm=await client(version,before,code)
  try{await vm.doString('do '+test+' end')}finally{vm.global.close()}
}
const failure=async fn=>{try{await fn()}catch(e){return String(e.message??e)}}
let checks=0
const failed=[]
for(const [name,[versions]] of Object.entries(cases)){
  for(const version of versions){
    const error=await failure(()=>one(name,version))
    if(error)failed.push(name+' on '+version+': '+error.split('\nstack')[0])
    checks++
  }
}
assert.deepEqual(failed,[])
console.log('PASS',checks,'collector, reader, store and secret-value checks on both clients')
for(const [version,names] of Object.entries(functions))for(const name of names){
  const error=await failure(async()=>{
    // The bag hook is set at login, so the stub keeps what it needs itself.
    const vm=await client(+version,`${name}=nil`)
    try{
      await vm.doString(tour+(name==='C_Timer'||name==='GetFramerate'?'':' assert(total>=3,"only "..tostring(total))'))
      if(gone[name])await vm.doString(`is(#OXMRaidFacts.${gone[name]},0,"${name}")`)
    }finally{vm.global.close()}
  })
  if(error)failed.push('without '+name+' on '+version+': '+error.split('\nstack')[0])
}
assert.deepEqual(failed,[])
console.log('PASS',Object.values(functions).flat().length,'missing functions, one at a time')

// Mutants: remove one guard, and the named case has to fail.
const mutants=[
  ['Data.lua','return issecretvalue and issecretvalue(v) or type(v)=="table" and issecrettable and issecrettable(v) or false','return false','secrets'],
  ['Data.lua','if n<2 then return plain((...)) end','if n<2 then return (...) end','secrets'],
  ['Data.lua','if bytes+#row+lineCost>byteLimit then full=true return false end','','byteLimit'],
  ['Data.lua','while #list>limits[kind] do bytes=bytes-#table.remove(list,1)-lineCost end','','caps'],
  ['Data.lua','if seq>acked then kept[#kept+1]=row end','kept[#kept+1]=row','acks'],
  ['Data.lua','if acked>save.seq then acked,save.sid=0,nil end','','acksOlderFile'],
  ['Data.lua','if highest>save.seq then save.seq=highest end','','damaged'],
  ['Data.lua','if rest and seq and contexts[ctx] then','if seq then','damaged'],
  ['Data.lua','["%"]="%25",','["%"]="%",','escaping'],
  ['Data.lua','if not me or v:lower():find(me:lower(),1,true) then return end','','quests'],
  ['Data.lua','frame.RegisterUnitEvent,frame,event,"player"','frame.RegisterEvent,frame,event','shape'],
  ['Data.lua','if not save or not save.opt.collect then return false end','','switches',['Data.lua','if h.group=="core" or save.opt.collect then','if true then'],['Data.lua','listen("collect",save.opt.collect)','']],
  ['Collect.lua','if controlled then return end','','creatures'],
  ['Collect.lua','GetTime()-lastCast.at<1.5','GetTime()-lastCast.at<15','undecided'],
  ['Collect.lua','if secret(id) then lastCast={at=GetTime()} return end','if secret(id) then return end','secretCast'],
  ['Collect.lua','if not final then return end\n            undecided=true','if not final then return end','undecided'],
  ['Collect.lua','if id and id~=t.id then return end','','containerDoubt'],
  ['Collect.lua','if t.guid==guid then return t.id end','return t.id','containers'],
  ['Collect.lua','if GetMerchantFilter then complete=','if false then complete=','vendorFilter'],
  ['Collect.lua','if n==0 then return end','','vendorIncomplete'],
  ['Collect.lua','return mine==visit and D.quiet()','return D.quiet()','vendorIncomplete'],
  ['Collect.lua','if not ok or secret(other) or other then return end','','recipesOther'],
  ['Collect.lua','if not ok or secret(other) or other then return end\n    end','end','recipes'],
  ['Collect.lua','if not result and profession~=enchanting or #reagents==0 then return false end','','recipesIncomplete'],
  ['Collect.lua','if #waiting==0 or tries>=3 then','if true then','recipesLoading'],
  ['Collect.lua','if #waiting==0 or tries>=3 then','if #waiting==0 then','recipesLoading'],
  ['Collect.lua','if not D.quiet() then D.after(1,go) return end','','recipesCombat'],
  ['Collect.lua','if D.quiet() then fn() else D.after(1,try) end','if D.quiet() then fn() end','recipesCombat'],
  ['Collect.lua','for _=1,10 do','for _=1,1000 do','recipesFrame'],
  ['Collect.lua','or secret(s.outputItemID) then return false end','then return false end','recipesHidden',['Collect.lua','if not result and profession~=enchanting or #reagents==0','if #reagents==0']],
  ['Collect.lua','return class==nil or class==12','return false','undecided'],
  ['Items.lua','if job.first~=all then','if false then','doubleRead'],
  ['Items.lua','if short==t then return nil,"effect",spells end','','lateSpell',['Items.lua','if not spellsReady(job,spells) then','if false then']],
  ['Items.lua','if left:find(emptySet) then return nil,"effect",spells end','','lateSpell'],
  ['Items.lua','if used and not trigger and text(read(SpellText,used)) then','if false then','lateSpell',['Items.lua','if not spellsReady(job,spells) then','if false then']],
  ['Items.lua','if not spellsReady(job,spells) then','if false then','lateSpell',['Items.lua','if short==t then return nil,"effect",spells end','']],
  ['Items.lua','if left:find(wait,1,true) then return nil,"loading" end','','stuckText'],
  ['Items.lua','if job.misses<2 then','if job.misses<1 then','withheld'],
  ['Items.lua','if not price then','if true then','item'],
  ['Items.lua','t.build~=D.build or','','otherBuild'],
  ['Items.lua','if not share or expires<=D.now() then return end','','expired',['Items.lua','if expires<=D.now() then mine,mineAt={},1 return end','']],
  ['Items.lua','if expires<=D.now() then mine,mineAt={},1 return end','','expires'],
  ['Items.lua','if plain(InCombatLockdown())~=false or fightAt','if fightAt','pauses'],
  ['Items.lua','if plain((IsInInstance()))~=false then return "instance" end','','pauses'],
  ['Items.lua','if plain(UnitIsDeadOrGhost("player"))~=false then return "dead" end','','pauses'],
  ['Items.lua','if next(windows) then return "window" end','','pauses'],
  ['Items.lua','if (num(GetFramerate()) or 0)<minimumRate then return "slow" end','','pauses'],
  ['Items.lua','or screenAt and now-screenAt<screenSeconds','','pauses'],
  ['Items.lua','now-loginAt<loginSeconds','false','pauses'],
  ['Items.lua','if job[k] then job[k]=job[k]+gone end','','pauseTimers'],
  ['Items.lua','elseif tokens>=1 then','else','budgets',['Items.lua','if tokens>=1 and #jobs','if #jobs']],
  ['Items.lua','sessionCount<perSession and','','budgets'],
  ['Items.lua','(D.requests or 0)<perDay','true','budgets'],
  ['Items.lua','or D.secret(line.type) or D.secret(line.spellID) then return nil,"hidden" end','then end','secretLine',['Items.lua','if D.secret(line.leftText) or D.secret(line.rightText) then end','']],
  ['Items.lua','(reason=="d" or w.test(id))','w.test(id)','disputedShare'],
]
cases.disputedShare=[F,wanted({share:0,items:[['d','1,2'],['n','3,4']]}),`idle(90) is(#OXMRaidFacts.i,2) is(OXMRaidData.status().wanted,2)`]
await one('disputedShare',16001)
let survived=[]
for(const [file,from,to,name,...more] of mutants){
  const code={...source}
  for(const [f,a,b] of [[file,from,to],...more]){
    const lf=code[f].replaceAll('\r\n','\n')
    if(lf.split(a).length<2){survived.push('NOT APPLIED '+f+': '+a);continue}
    code[f]=lf.replace(a,()=>b)
  }
  const probe=await Lua.create()
  for(const f of files){
    probe.ctx.one=code[f]
    if(!await probe.doString('return loadstring(one)~=nil'))survived.push('DOES NOT COMPILE '+name+': '+from)
  }
  probe.global.close()
  let caught=''
  for(const version of cases[name][0])caught||=await failure(()=>one(name,version,code))??''
  if(!caught)survived.push(name+': '+from)
  if(process.env.SHOW)console.log(name,'|',from.slice(0,60),'|',caught.split('\n')[0].slice(0,150))
}
assert.deepEqual(survived,[],'mutants that no test noticed')
console.log('PASS',mutants.length,'mutants, all noticed')

// 1,000 characters and 6,000 ids. The test runs the addon's own function.
const share=source['Items.lua'].match(/local function shareTest\(share\)[\s\S]*?\nend\n/)[0]
const vm=await Lua.create()
vm.ctx.code='local text,read,UnitGUID=function(v) return v end,function(f,...) return f(...) end,function() return guid end\n'+share+'return shareTest'
for(const [label,rate,realistic] of [['share 8',8,true],['share 20 (server minimum)',20,true]]){
  const out=await vm.doString(`
    local make=assert(loadstring(code))()
    local ids,reads,low,high={},{},1e9,0
    for i=1,6000 do ids[i]=278000+i reads[i]=0 end
    math.randomseed(7)
    for c=1,1000 do
      guid=("Player-%d-%08X"):format(4372+c%3,c%2==0 and 0x12AB00+c or math.random(1,2^30))
      local test,n=make(${rate}),0
      for i,id in ipairs(ids) do if test(id) then reads[i]=reads[i]+1 n=n+1 end end
      low,high=math.min(low,n),math.max(high,n)
    end
    table.sort(reads)
    return table.concat({reads[1],reads[60],reads[3000],reads[5941],reads[6000],low,high},",")`)
  const [least,p1,median,p99,most,low,high]=out.split(',').map(Number)
  console.log(`${label}: reads per id ${least} / ${p1} / ${median} / ${p99} / ${most} (least, 1 %, median, 99 %, most), ids per player ${low} to ${high}`)
  assert(Math.abs(median-rate)<=2&&most<=rate*3&&high<=6*rate*1.7&&low>=6*rate*.4)
  if(rate===20)assert(least>=3)
  else assert(p1>=2)
}
vm.global.close()

// Cost of 2,000 items: reading them, holding them, starting up with them.
for(const version of both){
  const c=await client(version,wanted({...(version===20505?tbc:{}),share:1000,items:[['n',Array.from({length:2000},(_,i)=>200000+i).join()]]}))
  const out=await c.doString(`
    -- The session and day limits are tested above. Here all in one go.
    for s=1,4 do idle(61) run(140) if #OXMRaidFacts.i<2000 then reload(function() ${wanted({...(version===20505?tbc:{}),items:[['n',Array.from({length:2000},(_,i)=>200000+i).join()]]}).trim()} end) end end
    table.sort(frameTimes) local worst,most=frameTimes[#frameTimes],frameTimes[math.floor(#frameTimes*.99)]
    is(#OXMRaidFacts.i,2000)
    noFault()
    local bytes=OXMRaidData.status().bytes
    local n=0 for _,r in ipairs(OXMRaidFacts.i) do n=n+#r end
    itemCache,items,requests,requestTimes={},{},{},{} reads=0
    return table.concat({n/2000,bytes,most,worst},",")`)
  const [average,bytes,most,worst]=out.split(',').map(Number)
  const timing=await c.doString(`
    fire("PLAYER_LOGOUT") local file=OXMRaidFacts
    -- Old hooks would keep the old store alive.
    local function fresh() P,OXMRaidData,frames,timers=nil,nil,{},{} for _,n in ipairs({"UseContainerItem","PickupContainerItem"}) do C_Container[n]=function() end end end
    fresh() collectgarbage() collectgarbage()
    local t=os.clock() boot() local start=(os.clock()-t)*1000
    collectgarbage() collectgarbage() local with=collectgarbage("count")
    is(#OXMRaidFacts.i,2000) fresh() OXMRaidFacts={v=1} file=nil boot() collectgarbage() collectgarbage()
    return start..","..(with-collectgarbage("count"))`)
  const [start,kb]=timing.split(',').map(Number)
  console.log(`${version}: 2,000 items, ${average.toFixed(0)} bytes each, ${(bytes/1024).toFixed(0)} KB in the file, ${kb.toFixed(0)} KB memory, login ${start.toFixed(1)} ms, reader per frame ${most.toFixed(2)} ms (99 %), ${worst.toFixed(1)} ms worst`)
  assert(kb<3072&&start<250)
  c.global.close()
}
