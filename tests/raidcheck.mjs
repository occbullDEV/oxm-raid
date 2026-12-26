// The raid check before a pull: every status, hidden values, missing game
// functions, a fight while the page is open, work per frame, rights and chat.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8')
const files=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const facade=read('tests/wow.lua')+'\n'+read('tests/world.lua')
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
print=function() end
local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t",""):gsub("^%s+",""):gsub("%s+$","")) end
local function open(x) while x do if x.shown==false then return false end x=x.parent end return true end
function sees(want)
    for _,x in ipairs(frames) do if type(x.text)=="string" and open(x) and plain(x.text):find(want,1,true) then return x end end
end
function page()
    local t={} for _,x in ipairs(frames) do if type(x.text)=="string" and x.text~="" and open(x) then t[#t+1]=plain(x.text) end end
    return table.concat(t," | ")
end
function must(want) return sees(want) or error("missing: "..want.."\\n"..page(),2) end
function mustNot(want) if sees(want) then error("unexpected: "..want.."\\n"..page(),2) end end
local function find(action)
    for _,x in ipairs(frames) do if type(x.oxAction)=="string" and x.oxAction:find(action,1,true)==1 and open(x) then return x end end
    error("no button "..action.."\\n"..page(),3)
end
function can(action) return find(action).interactive end
function press(action) local x=find(action) assert(x.interactive,action.." is off") x.scripts.OnClick(x,"LeftButton") end
-- The raid. aura[i] is what player i has on, a list of ids or "secret".
FOOD,FLASK=19705,17626
combat,lead,assist,offline,dead,far,aura,said,hiddenSpell=false,true,false,{},{},{},{},{},{}
reads,frameReads,most=0,0,0
frameAt=nil
InCombatLockdown=function() return combat end
IsInGroup=function(kind) return kind==nil and #names>1 end
IsInRaid=function() return #names>1 end
UnitIsGroupLeader=function(u) return index(u)==1 and lead or index(u)==2 and not lead end
UnitIsGroupAssistant=function(u) return index(u)==1 and assist end
UnitIsDeadOrGhost=function(u) return dead[index(u)]==true end
UnitIsVisible=function(u) return not far[index(u)] end
C_UnitAuras={GetAuraDataByIndex=function(u,i,filter)
    assert(filter=="HELPFUL") assert(not combat,"read in a fight")
    local n=index(u)
    assert(not offline[n] and not far[n],"read a player the game does not draw")
    if frameAt~=frame then frameAt,frameReads=frame,0 end
    if i==1 then reads=reads+1 frameReads=frameReads+1 most=math.max(most,frameReads) end
    local a=aura[n] or {}
    if a=="secret" then if i<=3 then return secret end return end
    local id=a[i]
    if not id then return end
    return {spellId=id=="hidden" and secret or id,name=secret}
end}
C_Spell={GetSpellName=function(id) return ({[1243]="Fort",[1126]="Mark",[1459]="Intellect",[20217]="Kings"})[id] end,GetSpellTexture=function() return 135987 end}
durability={}
GetInventoryItemDurability=function(slot) if durability[slot] then return durability[slot],100 end end
C_ChatInfo.SendChatMessage=function(text,channel) assert(not combat and #text<=255) said[#said+1]={text=text,channel=channel} end
C_ChatInfo.InChatMessagingLockdown=function() return locked end
-- A frame is one turn of the timers due now.
frame=0
local after=C_Timer.After
C_Timer.After=function(t,fn) return after(math.max(t,.01),function() frame=frame+1 fn() end) end
ALL={FOOD,FLASK,1243,1126,1459,20217}
function raid(n) names={} for i=1,n do names[i]=version==16001 and {"P"..string.char(64+math.ceil(i/26))..string.char(97+(i-1)%26),"Vale"} or {"P"..string.char(64+math.ceil(i/26))..string.char(97+(i-1)%26),""} aura[i]=ALL end end
function nameOf(i) return version==16001 and names[i][1].." Vale" or names[i][1] end
function state(i) local r=A.raidCheck.state() return r and r.by[nameOf(i)] end
function first(i) return names[i][1] end
function alone() local r,order=A.raidCheck.state() assert(r.total==1 and #order==1 and order[1]==A.me) end
function openPage() A.show("Tonight") press("Tonight/check") advance(1) end
`
let ran=0
async function client(version,body,before=''){
  const vm=await Lua.create()
  try{
    await vm.doString('A={} who=1 version='+version+'\n'+facade+'\n'+helpers+'\nraidWorld()\nraid(10)\n'+before)
    for(const f of files){
      vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
      await vm.doString('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
    }
    await vm.doString('fire("PLAYER_LOGIN") advance(1)')
    await vm.doString(body)
    ran++
  }catch(e){throw new Error(version+': '+e.message+'\n'+body.slice(0,300))}
  finally{vm.global.close()}
}
for(const version of [16001,20505,20506]){
  const forever=version===16001
  const run=(body,before)=>client(version,body,before)
  // Nothing wrong: one quiet sentence, nothing to tell.
  await run(`openPage() must("Everyone is ready") must("10 of 10 ready") mustNot("Missing")
    assert(not can("RaidCheck/Tell the raid")) assert(#said==0) assert(A.raidCheck.line()==nil)
    press("RaidCheck/Back") must("Loot tonight") advance(20) local n=reads advance(60) assert(reads==n,"works while closed")`)
  // Every status.
  await run(`aura[2]={FLASK,1243,1126,1459,20217} aura[3]={FOOD,1243,1126,1459,20217} offline[4]=true dead[5]=true far[6]=true
    aura[7]="secret" aura[8]={FOOD,FLASK,"hidden"} aura[9]={FOOD,FLASK,1126,1459,20217} aura[10]={"hidden",FOOD}
    openPage()
    assert(state(2).food==false and state(2).flask==true) assert(state(3).food==true and state(3).flask==false)
    assert(state(4).state=="offline" and state(4).food==nil) assert(state(5).state=="dead")
    assert(state(6).state=="far" and state(6).food==nil) assert(state(7).food==nil and state(7).flask==nil)
    assert(state(8).food==true and state(8).buffs.fort=="unknown") assert(state(9).buffs.fort==false)
    assert(state(10).food==true and state(10).flask==nil)
    must("Offline") must("Dead") must("Far away") must("Unknown") must("Missing") must("3 of 10 ready") must("2 unknown")
    mustNot("Everyone is ready") must("Missing on "..nameOf(9))
    -- Unknown is never told to the raid as missing.
    local line=A.raidCheck.line()
    assert(line:find("No food: "..first(2),1,true),line) assert(line:find("Too far away: "..first(6),1,true),line)
    assert(not line:find(first(7),1,true) and not line:find(first(8),1,true) and not line:find(first(4),1,true) and line:find(first(9).." without Fort.",1,true),line)
    -- A player who eats keeps the row and turns ready.
    local _,order=A.raidCheck.state() local first=order[1]
    aura[2]=ALL advance(6) _,order=A.raidCheck.state() assert(order[1]==first) must("Ready")
    press("RaidCheck/Look again") advance(1) _,order=A.raidCheck.state()
    for _,n in ipairs(order) do assert(n~=nameOf(2)) end`)
  // Flask rules of the two games.
  await run(forever?`aura[2]={FOOD,17538,1243,1126,1459,20217} aura[3]={FOOD,1293740,1243,1126,1459,20217} aura[4]={1225778,1328032,450086,1310503,364161,20217}
      openPage() must("Everyone is ready") aura[4]={33254,28520} press("RaidCheck/Look again") advance(1) assert(state(4).food==false and state(4).flask==false)`
    :`aura[2]={33254,33720} aura[3]={33254,39627} aura[4]={33254,33720,39627} aura[5]={33254,28520,25389,26990,27126,27141} aura[6]={FOOD,33720,"hidden"}
      openPage() must("No guardian elixir") must("No battle elixir")
      assert(state(2).flask=="guardian" and state(3).flask=="battle" and state(4).flask==true and state(5).flask==true and state(6).flask==nil)
      assert(state(5).food==true and state(5).buffs.fort and state(5).buffs.mark and state(5).buffs.bless)
      assert(A.raidCheck.line():find("No flask or both elixirs: "..first(2)..", "..first(3)..".",1,true),A.raidCheck.line())`)
  // Class buffs only for classes in the raid. Warriors and rogues need no Intellect.
  await run(`raid(2) aura[1],aura[2]={FOOD,FLASK},{FOOD,FLASK} fire("GROUP_ROSTER_UPDATE") openPage()
    must("Intellect") mustNot("Fort") mustNot("Mark") mustNot("Paladin blessing") assert(state(1).buffs.int==nil and state(2).buffs.int==false)
    must("Food and flasks are fine") must("Missing on "..nameOf(2))
    offline[2]=true fire("UNIT_CONNECTION","raid2") advance(1) mustNot("Intellect") must("No priest, druid, mage or paladin is here.") must("Offline")`)
  // A game without these functions: unknown, no error, nobody is missing anything.
  await run(`openPage() must("Unknown") mustNot("Missing") mustNot("Everyone is ready") must("0 of 10 ready") must("10 unknown") assert(not can("RaidCheck/Tell the raid"))`,
    'C_UnitAuras,UnitIsDeadOrGhost,UnitIsVisible,C_Spell,GetInventoryItemDurability,GetSpellTexture=nil GetSpellInfo=nil')
  await run(`openPage() mustNot("Missing") must("10 unknown")`,'C_UnitAuras.GetAuraDataByIndex=function() error("no access") end')
  await run(`openPage() mustNot("Missing") must("10 unknown") local _=1`,
    'local all=function() return secret end UnitIsDeadOrGhost,UnitIsVisible,C_UnitAuras.GetAuraDataByIndex,GetInventoryItemDurability,C_Spell.GetSpellName,C_Spell.GetSpellTexture=all,all,function(_,i) if i<4 then return secret end end,all,all,all')
  // The older function of TBC clients.
  await run(`openPage() must("Everyone is ready")`,'C_UnitAuras=nil UnitBuff=function(u,i) if ALL[i] then return "x",1,1,"",1,1,"player",false,false,ALL[i] end end')
  // 40 players: a few per frame, a bounded number of looks, no two at once.
  await run(`raid(40) aura[5]={FLASK} fire("GROUP_ROSTER_UPDATE") A.show("RaidCheck") advance(2)
    local r=A.raidCheck.state() assert(r.total==40 and r.ready==39) assert(most<=4,"too much in one frame: "..most)
    local n=reads advance(20) assert(reads-n<=40*5,"looks too often")
    for i=1,30 do fire("GROUP_ROSTER_UPDATE") end n=reads advance(1) assert(reads-n<=80,"every event starts a look")
    A.show("Tonight") advance(1) n=reads advance(30) assert(reads==n)`)
  // A fight stops it at once, the result stays. It goes on afterwards.
  await run(`aura[2]={FLASK} openPage() must("9 of 10 ready") press("RaidCheck/Look again")
    fire("PLAYER_REGEN_DISABLED") combat=true local n=reads advance(30) assert(reads==n)
    must("You are in a fight. The check goes on when it is over.") must(nameOf(2)) assert(not can("RaidCheck/Tell the raid") and not can("RaidCheck/Look again"))
    fire("READY_CHECK","x",30) advance(2) assert(reads==n)
    combat=false aura[2]=ALL fire("PLAYER_REGEN_ENABLED") advance(1) must("10 of 10 ready")
    -- Opened in a fight: no read, no error.
    A.show("Tonight") advance(1) combat=true n=reads A.show("RaidCheck") advance(10) assert(reads==n) must("You are in a fight")
    combat=false fire("PLAYER_REGEN_ENABLED") advance(1) must("Everyone is ready")`)
  // Combat from the lock alone, in the middle of a look.
  await run(`A.show("RaidCheck") combat=true advance(10) assert(reads<=4) combat=false fire("PLAYER_REGEN_ENABLED") advance(1) must("Everyone is ready")`)
  // Ready check: only while the page is open, also when the game hides who asked.
  await run(`fire("READY_CHECK","x",30) advance(2) assert(reads==0) openPage() local n=reads fire("READY_CHECK",secret,secret) advance(.5) assert(reads==n+10,reads-n)`)
  // Chat: one line after a click, never otherwise.
  await run(`for i=1,10 do aura[i]={} end openPage() advance(30) fire("READY_CHECK","x",30) advance(2) assert(#said==0,"spoke by itself")
    press("RaidCheck/Tell the raid") assert(#said==1 and said[1].channel=="RAID" and #said[1].text<=255 and not said[1].text:find("\\n"),said[1].text)
    assert(not can("RaidCheck/Tell the raid")) assert(not A.raidCheck.tell()) assert(#said==1) advance(16) assert(can("RaidCheck/Tell the raid")) assert(#said==1)
    locked=true assert(not A.raidCheck.tell()) A.refresh() assert(not can("RaidCheck/Tell the raid")) locked=false
    combat=true assert(not A.raidCheck.tell()) combat=false C_ChatInfo.SendChatMessage=function() error("blocked") end local ok,why=A.raidCheck.tell() assert(not ok and why) assert(#said==1)`)
  await run(`raid(40) for i=1,40 do aura[i]={} names[i][1]="Longname"..string.char(64+math.ceil(i/20),65+i%20) end 
    fire("GROUP_ROSTER_UPDATE") A.show("RaidCheck") advance(2) press("RaidCheck/Tell the raid") assert(#said==1 and #said[1].text<=255 and said[1].text:find("and 3%d more"),said[1].text)`)
  if(forever)await run(`raid(3) names={{"Mira","Vale"},{"Mira","Stone"},{"Kato","Dawn"}} aura[2],aura[3]={},{} fire("GROUP_ROSTER_UPDATE") A.show("RaidCheck") advance(2)
    assert(A.raidCheck.line():find("No food: Kato, Mira Stone.",1,true),A.raidCheck.line())`)
  // Rights: a raider sees only the own state and has no button to the raid.
  await run(`lead=false aura[2]={} aura[1]={FLASK,1126} openPage() must("YOU") alone() mustNot("Tell the raid") mustNot("Ask the raid")
    must("This is only you.") must("Class buffs on you") must("Fort") assert(reads<=2) assert(not A.raidCheck.tell()) assert(#said==0)
    assist=true fire("GROUP_ROSTER_UPDATE") advance(2) assert(state(2).food==false and #select(2,A.raidCheck.state())==2) must("Tell the raid")
    assist=false fire("GROUP_ROSTER_UPDATE") advance(2) alone() mustNot("Tell the raid") assert(not A.raidCheck.tell())`)
  // Alone, and own gear.
  await run(`raid(1) fire("GROUP_ROSTER_UPDATE") openPage() must("Ready") must("Repaired") durability[5]=22 durability[1]=80 advance(6) must("Worst item 22%")
    durability[5]=0 advance(6) must("Something is broken")`,'durability={[1]=100}')
  // Versions: from the check the addon already has, one message after a click.
  await run(`openPage() must("Not asked yet") local n=#out advance(30) assert(#out==n,"asked by itself")
    press("RaidCheck/addons") must("Waiting for answers") local t=A.audit assert(t)
    t.reports[nameOf(2)]={version="0.0.1"} for i=3,9 do t.reports[nameOf(i)]={version=A.version} end advance(9)
    must("1 older") must("1 without an answer")`)
  // Practice has no raid to check.
  await run(`A.toggleDemo() A.show("Tonight") assert(not can("Tonight/check")) A.show("RaidCheck") must("Not available in practice.") advance(10) assert(reads==0)`)
  // The slash command.
  await run(`SlashCmdList.OXMRAID("check") advance(1) must("Everyone is ready")`)
}
console.log('PASS raid check: '+ran+' cases on Forever and TBC')
