// The Tonight page, the combat log question, the login message, states in
// History and the item data switch.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8')
const files=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const facade=read('tests/wow.lua')+'\n'+read('tests/world.lua')
const start=1800000000
const site=(extra={},raids=[])=>'oxs2:'+Buffer.from(JSON.stringify({v:2,at:start-600,expires:start+80000,app:'1',account:{name:'Studio'},
  uploads:{at:start-7200},raids,...extra})).toString('base64')
const helpers=`
local create=CreateFrame
local proto=getmetatable(create("probe")).__index
frames={}
function CreateFrame(kind,name,parent)
    local x=create(kind,name)
    x.kind,x.parent,x.name=kind,parent,name
    return x
end
function proto:CreateFontString() return CreateFrame("font",nil,self) end
function proto:CreateTexture() return CreateFrame("texture",nil,self) end
function proto:GetWidth() return self.w end
UIParent={shown=true,GetWidth=function() return 1366 end,GetHeight=function() return 768 end}
printed={} print=function(s) printed[#printed+1]=s end
combat=false function InCombatLockdown() return combat end
LOOT_ITEM_SELF="You receive loot: %s."
local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t",""):gsub("^%s+",""):gsub("%s+$","")) end
local function open(x) while x do if x.shown==false then return false end x=x.parent end return true end
function sees(want)
    for _,x in ipairs(frames) do if type(x.text)=="string" and open(x) and plain(x.text):find(want,1,true) then return x end end
end
function must(want) return sees(want) or error("missing: "..want.."\\n"..page(),2) end
function mustNot(want) assert(not sees(want),"unexpected: "..want) end
function page()
    local t={} for _,x in ipairs(frames) do if type(x.text)=="string" and x.text~="" and open(x) then t[#t+1]=plain(x.text) end end
    return table.concat(t," | ")
end
function press(action)
    for _,x in ipairs(frames) do if x.oxAction==action and open(x) then
        assert(x.scripts.OnClick,action) x.scripts.OnClick(x,"LeftButton") return end end
    error("no button "..action,2)
end
function row(name)
    for _,x in ipairs(frames) do if x.oxAction=="Tonight/boss/"..name and open(x) then return x end end
    error("no boss "..name.."\\n"..page(),2)
end
function said(x) return plain(x.result.text or "").."/"..plain(x.tries.text or "").."/"..plain(x.last.text or "") end`
let ran=0
async function client(version,body,{before='',source=null,login=''}={}){
  const vm=await Lua.create()
  try{
    vm.ctx.source=source
    await vm.doString('A={} who=1 version='+version+'\n'+facade+'\n'+helpers+'\nraidWorld()\n'+before)
    if(source!==null)await vm.doString('OXMRaidSite=source')
    for(const f of files){
      vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
      await vm.doString('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
    }
    await vm.doString('fire("PLAYER_LOGIN")\n'+login+'\nadvance(1)')
    await vm.doString(body)
    ran++
  }catch(e){throw new Error(version+': '+e.message+'\n'+body.slice(0,300))}
  finally{vm.global.close()}
}
const hyjal={
  16001:{place:'place={"Hyjal Summit","raid",4,"",25,0,false,99999}',a:'Bandalar',b:'Ancient of Decay',c:'Time-Lost Battalion',raid:'fv_hyjal_summit',count:13},
  20506:{place:'place={"Hyjal","raid",4,"",25,0,false,534}',a:'Rage Winterchill',b:'Anetheron',c:"Kaz'rogal",raid:'hyjal_summit',count:5}
}
hyjal[20505]=hyjal[20506]
const q=JSON.stringify
for(const version of [16001,20505,20506]){
  const h=hyjal[version]
  const ids=`local id={} for k,n in pairs(A.encounters) do if not id[n] or k<id[n] then id[n]=k end end
    local a,b,c=${q(h.a)},${q(h.b)},${q(h.c)}`
  // Between two pulls: a kill, tries on the next, and where the list goes on.
  await client(version,`${ids}
    if version==16001 then id[a],id[b]=nil,nil end
    pull(id[a] or 900001,a,true,254)
    units.boss1={name=b,guid=guid(17767),hp=43.6,max=100}
    pull(id[b] or 900002,b,false,121)
    units.boss1.hp=22.7 pull(id[b] or 900002,b,false,65)
    A.show("Tonight")
    assert(said(row(a))=="Killed/1/4:14",said(row(a))) assert(said(row(b))=="Best 23%/2/1:05",said(row(b)))
    assert(said(row(c))=="//") must("1 of ${h.count} down") must("2 tries, best 23%, last pull 1:05")
    must("Not connected to oxm.gg")
    local r=A.tonight.raid() assert(r.next.title==b)
    -- A fight that is running is the next boss.
    fire("ENCOUNTER_START",id[c] or 900003,c,4,25) A.refresh()
    assert(A.tonight.raid().next.title==c) must("Fighting now") assert(said(row(c)):find("^In fight"))
    fire("ENCOUNTER_END",id[c] or 900003,c,4,25,1)
    assert(A.tonight.raid().next.title==b or A.tonight.raid().next.title~=c)`,{before:h.place})
  // Hidden game values never reach the page.
  await client(version,`pull(secret,secret,true) A.show("Tonight") A.tonight.receipt(secret)
    fire("CHAT_MSG_LOOT",secret) must("Nothing here yet") mustNot("table:")`,{before:h.place+' place[1]=secret place[8]=secret'})
  // Nothing known at all, alone in the world.
  await client(version,`function IsInGroup() return false end function IsInRaid() return false end
    A.show("Tonight") must("No raid right now") must("You are not in a raid.") mustNot("Loot tonight") mustNot("Next boss")`,
    {before:'place={"Hyjal","none",0,"",0,0,false,1}'})
  // The website's raid, also the one of tomorrow, and unsent awards and pulls.
  const raid={splitId:'one',name:'Thursday core',raidInstance:h.raid,startsAt:start-3600,loot:[]}
  await client(version,`A.show("Tonight") must("Thursday core") must("Started ") must("Everything is on oxm.gg.") must("Last upload 2 hours ago")
    pull(900001,${q(h.a)},true,60) A.refresh() must("1 pull not sent yet. Type /reload to send.")
    A.db.history[1]={id="x1",at=GetServerTime(),item=18832,quality=4,title="Brutality Blade",player=A.me,response="MS",boss="Boss"} A.refresh()
    must("1 award and 1 pull not sent yet") must("Brutality Blade") must("YOU")
    press("Tonight/loot/x1") must("Waiting for upload")
    A.show("History") must("Waiting for upload") A.db.history[1].uploaded=true A.show("History")
    A.show("Tonight") must("1 pull not sent yet")`,{before:h.place,source:site({},[raid])})
  await client(version,`A.show("Tonight") must("Next raid: Thursday core") must("Starts ")`,
    {before:'place={"Hyjal","none",0,"",0,0,false,1}',source:site({},[{...raid,startsAt:start+90000}])})
  await client(version,`A.show("Tonight") must("too old")`,{source:site({at:start-9000,expires:start-60})})
  await client(version,`A.show("Tonight") must("cannot be read")`,{source:'rubbish'})
  // Own loot from chat counts once, also when the award list has it too.
  await client(version,`local blue="|cff0070dd|Hitem:77:|h[Blue Ring]|h|r"
    fire("CHAT_MSG_LOOT","You receive loot: "..blue..".") fire("CHAT_MSG_LOOT","You receive loot: |cff1eff00|Hitem:78:|h[Green]|h|r.")
    assert(#A.db.pickedUp==1 and A.db.pickedUp[1].title=="Blue Ring" and A.db.pickedUp[1].quality==3)
    assert(#A.tonight.loot()==1)
    A.raidAwards={start=1,rows={{seq=1,item=77,player=A.me,reason="MS",at=GetServerTime()},{seq=2,item=5,player="Other",reason="MS",at=GetServerTime()}}}
    local rows=A.tonight.loot() assert(#rows==2 and rows[1].mine and rows[1].item==77 and rows[1].reason=="MS")
    place={"City","none",0,"",0,0,false,1} fire("CHAT_MSG_LOOT","You receive loot: "..blue..".") assert(#A.db.pickedUp==1)`,{before:h.place})
  // Items to hand over, with many of them, stay inside the page.
  await client(version,`for i=1,9 do A.db.held["h"..i]={id="h"..i,item=18832,quality=4,title="A Very Long Item Name of the Whole Raid "..i,award={player="Averyveryverylongname Surname",response="MS",at=1}} end
    A.db.held.mine={id="mine",item=1,title="My own",award={player=A.me}}
    A.show("Tonight") must("Still to hand over") must("9 items") must("Nothing yet.") mustNot("My own")
    for _,x in ipairs(frames) do if x.oxAction and x.oxAction:find("^Tonight/owed") and x.shown then assert(x.py+x.ph<=430) end end
    press("Tonight/trades") assert(A.rail.tab=="Trades")`,{before:h.place})
  // The question: once, not in a fight, not over the loot card or the window.
  await client(version,`
    LoggingCombat=function(on) if on~=nil then logging=on end return logging end
    fire("PLAYER_ENTERING_WORLD",true,false) combat=true advance(5)
    assert(not OXMRaidLogCard or not OXMRaidLogCard:IsShown(),"asked in a fight")
    combat=false fire("PLAYER_REGEN_ENABLED") assert(OXMRaidLogCard:IsShown(),"not asked after the fight")
    must("Turn on the combat log in raids?") must("Your boss kills then show up on oxm.gg by themselves.")
    combat=true fire("PLAYER_REGEN_DISABLED") assert(not OXMRaidLogCard:IsShown(),"stays in a fight") combat=false
    OXMRaidLootCard=OXMRaidLootCard or CreateFrame("Frame") OXMRaidLootCard:Show() A.logCard.update() assert(not OXMRaidLogCard:IsShown(),"over the loot card")
    OXMRaidLootCard:Hide() A.show("Loot") A.logCard.update() assert(not OXMRaidLogCard:IsShown(),"over the window")
    OXMRaidWindow:Hide() A.logCard.update() assert(OXMRaidLogCard:IsShown())
    press("card/log/${version===16001?'yes':'no'}") assert(not OXMRaidLogCard:IsShown())
    assert(A.recorder.enabled("log")==${version===16001})
    fire("PLAYER_ENTERING_WORLD",false,false) advance(6) assert(not OXMRaidLogCard:IsShown(),"asked twice")`,
    {before:h.place+' function LoggingCombat() return false end'})
  // After a login with awards the app never took. Not after /reload, and once.
  const saved=`OXMRaidDB={held={},history={{id="old",at=${start}-90000,item=18832,quality=4,title="Blade",player="Mira",response="MS"}}}`
  const watch='told={} local t=A.toast A.toast=function(s,o) told[#told+1]=s return true end\n'
  await client(version,`advance(10) assert(#told==1 and told[1]:find("1 award from your last raid is not on oxm.gg yet",1,true),told[1])
    fire("PLAYER_ENTERING_WORLD",true,false) advance(10) assert(#told==1)`,{before:saved,source:site(),login:watch+'fire("PLAYER_ENTERING_WORLD",true,false)'})
  await client(version,`advance(10) assert(#told==0)`,{before:saved,source:site(),login:watch+'fire("PLAYER_ENTERING_WORLD",false,true)'})
  await client(version,`advance(10) assert(#told==0)`,{before:saved,login:watch+'fire("PLAYER_ENTERING_WORLD",true,false)'})
  await client(version,`advance(10) assert(#told==0 and A.db.history[1].uploaded==true)`,{before:saved,source:site({uploads:{at:start-60,awards:{ids:['old']}}}),login:watch+'fire("PLAYER_ENTERING_WORLD",true,false)'})
  // The item data part: running, switched off, missing.
  await client(version,`local o={scan=true,collect=true}
    OXMRaidData={status=function() return {ready=true,scan=o.scan,collect=o.collect} end,setScan=function(v) o.scan=v end,setCollect=function(v) o.collect=v end}
    A.show("Settings","site") must("Help keep item data up to date") must("Never names or chat")
    press("options/itemData") assert(o.scan==false and o.collect==false) press("options/itemData") assert(o.scan and o.collect)
    OXMRaidData=nil function GetAddOnInfo() return "OXMRaid_Data","","",false,"DISABLED" end A.refresh() must("in the AddOns list, then /reload")
    function GetAddOnInfo() return "OXMRaid_Data",nil,nil,false,"MISSING" end A.refresh() must("Install OXM Raid again")`)
  // Opening the window: a drop that needs you comes first, else the last page.
  await client(version,`A.show("Tonight") OXMRaidWindow:Hide() A.show() assert(A.rail.tab=="Tonight")
    A.show("History") OXMRaidWindow:Hide() A.show() assert(A.rail.tab=="History") OXMRaidWindow:Hide()
    A.lootCard.waiting=function() return 1 end A.show() assert(A.rail.tab=="Loot")`)
  // The bottom row starts at the left edge without gaps.
  await client(version,`local found=0
    for _,name in ipairs({"Import","Settings","History","Trades","Priorities","Bags"}) do
      A.show(name)
      local xs={}
      for _,x in ipairs(frames) do if x.kind=="Button" and x.py==568 and x.pw and x.shown and x.px<600 then xs[#xs+1]=x end end
      table.sort(xs,function(a,b) return a.px<b.px end)
      found=found+#xs
      if xs[1] then assert(xs[1].px==22,name.." starts at "..xs[1].px) end
      for i=2,#xs do assert(xs[i].px-xs[i-1].px-xs[i-1].pw==4,name.." has an uneven gap") end
    end
    assert(found>5,found)`)
}
assert(ran>0)
console.log('tonight: '+ran+' cases on 16001, 20505 and 20506')
