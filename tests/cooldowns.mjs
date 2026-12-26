// Who has a big help ready: ranks, clocks, resets, death, reload, leaving, hidden
// values, missing functions, the plan, answers of other versions, the small list.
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
function proto:RegisterEvent(e) self.events=self.events or {} self.events[e]=true end
function emit(event,...) for _,x in ipairs(frames) do if x.events and x.events[event] and x.scripts.OnEvent then x.scripts.OnEvent(x,event,...) end end end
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
-- The raid. class[i] and level[i] of player i.
combat,lead,offline,dead,far,class,level,knows,cools=false,true,{},{},{},{},{},{},{}
InCombatLockdown=function() return combat end
IsInGroup=function(kind) return kind==nil and #names>1 end
IsInRaid=function() return #names>1 and not party end
UnitIsGroupLeader=function(u) return index(u)==1 and lead or index(u)==2 and not lead end
UnitIsGroupAssistant=function() return false end
UnitIsDeadOrGhost=function(u) return dead[index(u)]==true end
UnitIsVisible=function(u) return not far[index(u)] end
UnitIsConnected=function(u) return not offline[index(u)] end
UnitLevel=function(u) return level[index(u)] or 70 end
UnitClass=function(u) local c=class[index(u)] or "WARRIOR" return c,c end
UnitFactionGroup=function() return "Horde" end
IsPlayerSpell=function(id) assert(version~=16001 or not combat,"read in a fight") return knows[id]==true end
local function cool(id) assert(version~=16001 or not combat,"read in a fight") local x=cools[id] if x then return x[1],x[2],1 end return 0,0,1 end
C_Container=C_Container or {}
C_Container.GetItemCooldown=cool
if version==16001 then GetSpellCooldown=nil else GetSpellCooldown=cool end
NAMES={[20484]="Rebirth",[29166]="Innervate",[10060]="Power Infusion",[2825]="Bloodlust",[32182]="Heroism",[740]="Tranquility",[20707]="Soulstone Resurrection",[34477]="Misdirection",[1022]="Blessing of Protection",[633]="Lay on Hands"}
C_Spell={GetSpellName=function(id) return NAMES[id] or "Spell "..id end,GetSpellTexture=function() return 136080 end,
    GetSpellCooldown=function(id) local a,b=cool(id) return {startTime=a,duration=b,isEnabled=true} end}
C_ChatInfo.InChatMessagingLockdown=function() return locked end
function raid(n) names={} for i=1,n do names[i]=version==16001 and {"P"..string.char(64+math.ceil(i/26))..string.char(97+(i-1)%26),"Vale"} or {"P"..string.char(64+math.ceil(i/26))..string.char(97+(i-1)%26),""} end end
function nameOf(i) return version==16001 and names[i][1].." Vale" or names[i][1] end
function kind(key) for _,k in ipairs(A.cooldowns.kinds()) do if k.key==key then return k end end end
function is(i,key,want,left)
    local state,time=A.cooldowns.status(nameOf(i),kind(key))
    assert(state==want,key.." of "..i.." is "..state..", not "..want)
    if left then assert(math.abs(time-left)<=1,key.." has "..time..", not "..left) end
end
function listed(i,key) for _,n in ipairs(A.cooldowns.who(kind(key))) do if n==nameOf(i) then return true end end return false end
function cast(i,id) emit("UNIT_SPELLCAST_SUCCEEDED",i==1 and "player" or "raid"..i,"guid",id) end
function fight(on) combat=on fire(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED") end
function openPage() A.show("Tonight") press("Tonight/cooldowns") advance(1) end
function smallList() for _,x in ipairs(frames) do if x.name=="OXMRaidCooldowns" then return x end end end
`
let ran=0
async function client(version,body,before='',reload){
  let db
  for(const code of reload?[body,reload]:[body]){
    const vm=await Lua.create()
    try{
      await vm.doString('A={} who=1 version='+version+'\n'+facade+'\n'+helpers+'\nraidWorld()\nraid(10)\n'+before)
      if(db)await vm.doString(db)
      for(const f of files){
        vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
        await vm.doString('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
      }
      await vm.doString('fire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD",'+(db?'false,true':'true,false')+') advance(1)')
      await vm.doString(code)
      // What the game writes to disk and reads again.
      if(reload&&!db)db=await vm.doString(`fire("PLAYER_LOGOUT") local function dump(v)
        if type(v)=="table" then local t={} for k,x in pairs(v) do t[#t+1]="["..dump(k).."]="..dump(x) end return "{"..table.concat(t,",").."}" end
        return type(v)=="string" and string.format("%q",v) or tostring(v) end return "OXMRaidDB="..dump(OXMRaidDB).." do local clock,left=GetServerTime,"..GetServerTime().."-GetServerTime()+8 GetServerTime=function() return clock()+left end end"`)
      ran++
    }catch(e){throw new Error(version+': '+e.message+'\n'+code.slice(0,400))}
    finally{vm.global.close()}
  }
}
for(const version of [16001,20505,20506]){
  const forever=version===16001
  const run=(body,before,reload)=>client(version,body,before,reload)
  const rebirth=forever?1800:1200
  // Nothing seen: unknown, never ready. Talents are not listed at all.
  await run(`openPage() must("Rebirth") must("Unknown") mustNot(" ready") mustNot("Power Infusion") mustNot("Mana Tide") is(2,"rebirth","unknown")
    assert(listed(2,"rebirth") and listed(3,"tranquility") and not listed(4,"infusion") and not listed(5,"rebirth"))
    press("Cooldowns/Back") must("Loot tonight")`,'class[2],class[3],class[4]="DRUID","DRUID","PRIEST"')
  // Every rank of every spell starts the same clock, once per cast.
  await run(`for _,k in ipairs(A.cooldowns.kinds()) do for _,id in ipairs(k.ranks) do
      class[2]=k.class fire("GROUP_ROSTER_UPDATE") cast(2,id) is(2,k.key,"wait",k.cd) assert(listed(2,k.key))
      advance(5) emit("UNIT_SPELLCAST_SUCCEEDED","raid2","guid",id) emit("UNIT_SPELLCAST_SUCCEEDED","raid2","guid",id) is(2,k.key,"wait",k.cd)
      raid(1) fire("GROUP_ROSTER_UPDATE") raid(10) fire("GROUP_ROSTER_UPDATE") is(2,k.key,"unknown") end end`)
  // A wrong class, a pet, an enemy and other spells mean nothing.
  await run(`cast(2,20484) assert(not listed(2,"rebirth")) emit("UNIT_SPELLCAST_SUCCEEDED","target","g",20484) emit("UNIT_SPELLCAST_SUCCEEDED","raidpet3","g",20484)
    emit("UNIT_SPELLCAST_SUCCEEDED","nameplate3","g",20484) cast(3,1) is(3,"rebirth","unknown")`,'class[3]="DRUID"')
  // Ready after the full time in sight. Out of sight in between: unknown.
  await run(`cast(2,20484) cast(3,20484) advance(${rebirth}-20) is(2,"rebirth","wait",20) far[3]=true advance(30)
    is(2,"rebirth","ready") is(3,"rebirth","unknown") far[3]=nil advance(${rebirth}-30) is(3,"rebirth","unknown") advance(60) is(3,"rebirth","ready")
    offline[2]=true advance(6) is(2,"rebirth","unknown")`,'class[2],class[3]="DRUID","DRUID"')
  // Seen for longer than the whole cooldown without a cast.
  await run(`openPage() is(2,"innervate","unknown") advance(350) is(2,"innervate","unknown") advance(20) is(2,"innervate","ready") must("1 ready") is(2,"rebirth","unknown")`,'class[2]="DRUID"')
  // Death and release change who counts, not the clock.
  await run(`openPage() cast(2,29166) dead[2]=true advance(100) must("Dead") is(2,"innervate","wait",260) dead[2]=nil advance(270) is(2,"innervate","ready") must("1 ready")
    dead[2]=true advance(2) mustNot("1 ready") must("Dead") offline[2]=true advance(2) must("Offline")`,'class[2]="DRUID"')
  // Too low for the spell.
  await run(`assert(not listed(2,"innervate") and listed(2,"rebirth")) assert(not listed(3,"rebirth"))`,'class[2],class[3]="DRUID","DRUID" level[2],level[3]=30,10')
  // Your own: read from the game, with the pause after other spells left out.
  await run(`openPage() assert(listed(1,"innervate") and not listed(1,"rebirth")) is(1,"innervate","ready") must("Innervate")
    cools[29166]={GetTime(),1.5} advance(2) is(1,"innervate","ready") cools[29166]={GetTime()-60,300} advance(2) is(1,"innervate","wait",238)
    cools[29166]=nil advance(2) is(1,"innervate","ready")`,'class[1]="DRUID" knows[29166]=true')
  await run(`openPage() is(1,"soulstone","ready") cools[16892]={GetTime()-100,1800} advance(2) is(1,"soulstone","wait",1698)`,'class[1]="WARLOCK" knows[20752]=true')
  await run(`openPage() is(1,"infusion","ready") assert(listed(1,"infusion") and not listed(2,"infusion"))`,'class[1],class[2]="PRIEST","PRIEST" knows[10060]=true')
  // Leaving the raid forgets it, also one player who leaves and comes back.
  await run(`cast(2,29166) is(2,"innervate","wait") raid(1) fire("GROUP_ROSTER_UPDATE") openPage() must("You are not in a raid.") advance(30)
    raid(10) fire("GROUP_ROSTER_UPDATE") is(2,"innervate","unknown")`,'class[2]="DRUID"')
  // Hidden values and missing functions: unknown, no error.
  await run(`openPage() emit("UNIT_SPELLCAST_SUCCEEDED",secret,secret,secret) emit("UNIT_SPELLCAST_SUCCEEDED","raid2",secret,secret) advance(3)
    mustNot(" ready") is(2,"rebirth","unknown") emit("UNIT_SPELLCAST_SUCCEEDED",nil,nil,nil) emit("ENCOUNTER_END",secret,secret,secret,secret,secret)`,'class[2]="DRUID"')
  await run(`cast(2,29166) advance(300) emit("UNIT_SPELLCAST_SUCCEEDED","raid2",secret,secret) advance(100) is(2,"innervate","unknown")`,'class[2]="DRUID"')
  await run(`openPage() advance(2000) mustNot(" ready") A.show("Tonight") advance(5)`,
    'class[1],class[2]="DRUID","DRUID" knows[29166]=true local all=function() return secret end UnitIsDeadOrGhost,UnitIsVisible,UnitLevel,IsPlayerSpell,GetSpellCooldown,C_Spell.GetSpellCooldown,C_Spell.GetSpellName,C_Spell.GetSpellTexture,C_Container.GetItemCooldown=all,all,all,all,all,all,all,all,all')
  await run(`openPage() advance(2000) mustNot(" ready") cast(2,29166) is(2,"innervate","wait",360)`,
    'class[1],class[2]="DRUID","DRUID" UnitIsDeadOrGhost,UnitIsVisible,UnitLevel,IsPlayerSpell,IsSpellKnown,GetSpellCooldown,C_Spell,C_SpellBook,C_Container,GetItemCooldown,GetSpellTexture,GetSpellInfo,UnitFactionGroup=nil')
  await run(`openPage() must("No class with such a spell is in your group.") class[2]="DRUID" fire("GROUP_ROSTER_UPDATE") advance(2) must("Rebirth") mustNot("No class with")`,'for i=1,40 do class[i]="ROGUE" end')
  // The list itself. A letter used twice would read one spell as another.
  await run(`local classes={DRUID=1,HUNTER=1,MAGE=1,PALADIN=1,PRIEST=1,ROGUE=1,SHAMAN=1,WARLOCK=1,WARRIOR=1}
    local letters={}
    for game,list in pairs(A.raidCooldowns) do
      local keys,wires={},{}
      for _,s in ipairs(list) do
        local at=game.." "..tostring(s.key)..": "
        assert(type(s.key)=="string" and not keys[s.key],at.."key missing or used twice")
        assert(type(s.wire)=="string" and #s.wire==1 and not wires[s.wire],at.."wire letter missing or used twice")
        assert((letters[s.key] or s.wire)==s.wire,at.."another wire letter than in the other game")
        assert(classes[s.class],at.."no class "..tostring(s.class))
        assert(A.cooldownGroups[s.group],at.."no group "..tostring(s.group))
        assert(type(s.ids)=="string" and s.ids:match("^%d[%d ]*$"),at.."ids are numbers with spaces between")
        assert(type(s.cd)=="number" and s.cd>0,at.."cd in seconds is missing")
        assert(s.level or s.talent,at.."level or talent is missing")
        keys[s.key],wires[s.wire],letters[s.key]=true,true,s.wire
      end
    end`)
  // The plan: named players first. "From" stands next to the one who is helped.
  await run(`A.adoptPlan({v=1,title="x",pages={{title="Utilities",rows={{label="Innervate",name=nameOf(4),note="Target "..nameOf(2)},{label="Innervate",name=nameOf(3),note="From "..nameOf(4)}},maps={}}}})
    local who=A.cooldowns.who(kind("innervate")) assert(#who==3 and who[1]==nameOf(4) and who[2]==nameOf(2)) assert(A.cooldowns.assigned(kind("innervate"),nameOf(4)) and not A.cooldowns.assigned(kind("innervate"),nameOf(3)))
    A.show("Cooldowns") advance(1) must("Plan  "..names[4][1])`,'class[2],class[3],class[4]="DRUID","DRUID","DRUID"')
  // Ask the raid: the answer carries the own cooldowns only for a version that can read it.
  await run(`local function asked(nonce) out={} advance(10) out={} fire("CHAT_MSG_ADDON",A.prefix,"audit:"..nonce,"RAID",nameOf(2)) advance(4)
      for _,line in ipairs(out) do local m=line:match("report:.*") if m then return m end end end
    local old=asked("1812345678901") assert(old and old:find("^report:1812345678901:%d+%.%d+%.%d+:%d+:%d+:%d+$"),tostring(old))
    local new=asked("9812345678901") assert(new and new:find("^report:9812345678901:%d+%.%d+%.%d+:%d+:%d+:%d+:c0,m2%d%d$"),tostring(new))
    ${forever?'combat=true fire("PLAYER_REGEN_DISABLED") new=asked("9812345678902") assert(not new or not new:find(",m",1,true),new) combat=false':''}`,
    'lead=false class[1]="DRUID" knows[29166],knows[740]=true,true cools[740]={GetTime()-50,300+0}')
  await run(`out={} openPage() advance(30) assert(#out==0 or not table.concat(out):find("audit"),"asked by itself") press("Cooldowns/Ask the raid") advance(1)
    local nonce=table.concat(out,"\\n"):match("audit:(%d+)") assert(nonce and #nonce==13 and nonce:sub(1,1)=="9",tostring(nonce))
    local function says(i,tail) fire("CHAT_MSG_ADDON",A.prefix,"report:"..nonce..":0.7.0:0:0:0"..tail,"WHISPER",nameOf(i)) end
    -- An older version without the field, a priest with a talent, a wrong class and nonsense.
    says(2,"") says(3,":f12,l0") says(4,":a0,c30") says(5,":a99999,zz,,") advance(1)
    assert(A.audit.reports[nameOf(2)] and A.audit.reports[nameOf(3)] and A.audit.reports[nameOf(4)]) is(2,"rebirth","unknown")
    is(3,"infusion","wait",11) is(3,"fearward","ready") is(4,"rebirth","unknown") assert(not listed(4,"rebirth")) is(5,"rebirth","unknown") must("Power Infusion")
    assert(not can("Cooldowns/Ask the raid"))`,'class[2],class[3],class[5]="DRUID","PRIEST","DRUID"')
  // Only the leader or loot master may ask, and the reason is on the button.
  await run(`openPage() assert(not can("Cooldowns/Ask the raid"))`,'lead=false C_PartyInfo.GetLootMethod=function() return "master",nil,2 end GetLootMethod=GetLootMethod and C_PartyInfo.GetLootMethod')
  // Practice, slash command and the way from the raid check.
  await run(`A.toggleDemo() A.show("Tonight") assert(not can("Tonight/cooldowns")) A.show("Cooldowns") must("Not available in practice.") cast(2,20484) advance(5)`,'class[2]="DRUID"')
  await run(`SlashCmdList.OXMRAID("cooldowns") advance(1) must("Rebirth") press("Cooldowns/Raid check") advance(1) must("Raid check") press("RaidCheck/Cooldowns") must("Rebirth")`,'class[2]="DRUID"')
  // A reload in the middle of a fight keeps the clocks that run, and the switches.
  await run(`cast(2,20484) cast(3,29166) advance(100) A.db.cooldownList,A.db.cooldownLock,A.db.cooldownListAt=true,true,{x=300,y=90} combat=true`,
    'class[2],class[3]="DRUID","DRUID"',
    `is(2,"rebirth","wait",${rebirth-109}) is(3,"innervate","wait",251) is(2,"innervate","unknown") assert(A.db.cooldownList and A.db.cooldownLock and A.db.cooldownListAt.x==300) assert(A.db.cooldowns==nil)
     ${forever?'assert(not smallList())':'assert(smallList() and smallList().shown~=false)'}`)
  if(forever){
    // A fight ends what is known about ready, running clocks go on.
    await run(`advance(400) is(2,"innervate","ready") cast(3,29166) is(1,"innervate","ready") openPage() fight(true) advance(4) is(2,"innervate","unknown") is(1,"innervate","unknown") is(3,"innervate","wait")
      mustNot(" ready") advance(400) is(3,"innervate","unknown") fight(false) advance(5) is(1,"innervate","ready") is(2,"innervate","unknown") must("In a fight the game hides what others use.")`,
      'class[1],class[2],class[3]="DRUID","DRUID","DRUID" knows[29166]=true')
    // The small list is not offered and says why.
    await run(`openPage() assert(not can("options/cooldowns/list") and not can("options/cooldowns/lock")) must("Not on WoW Forever: the game hides cooldowns in a fight.") A.cooldowns.setList(true) advance(5) assert(not smallList())`,'class[2]="DRUID"')
    await run(`openPage() for _,n in ipairs({"Bloodlust","Heroism","Misdirection"}) do mustNot(n) end`,'class[2],class[3]="SHAMAN","HUNTER"')
  }else{
    // A kill gives Bloodlust back and nothing else. After a wipe nobody claims to know.
    await run(`fight(true) cast(2,2825) cast(3,2825) cast(4,20484) advance(30) far[3]=true advance(10) is(2,"lust","wait",560) emit("ENCOUNTER_END",1,"Boss",4,25,0)
      is(2,"lust","unknown") is(3,"lust","unknown") is(4,"rebirth","wait",1160)
      cast(2,2825) is(2,"lust","wait",600) emit("ENCOUNTER_END",1,"Boss",4,25,1)
      is(2,"lust","ready") is(3,"lust","unknown") is(4,"rebirth","wait",1160)`,'class[2],class[3],class[4]="SHAMAN","SHAMAN","DRUID"')
    // Readiness finishes Misdirection of that hunter alone.
    await run(`cast(2,34477) cast(3,34477) advance(10) cast(2,23989) is(2,"misdirection","ready") is(3,"misdirection","wait",110) cast(2,34477) is(2,"misdirection","wait",120)`,'class[2],class[3]="HUNTER","HUNTER"')
    await run(`openPage() must("Heroism")`,'class[2]="SHAMAN" UnitFactionGroup=function() return "Alliance" end')
    // The small list: off by default, only in a raid, moved, locked, closed.
    await run(`cast(2,20484) advance(5) assert(not smallList()) openPage() press("options/cooldowns/list") local f=smallList() assert(f and f.shown~=false) assert(f.kind=="Frame" and f.parent==UIParent)
      A.show("Tonight") OXMRaidWindow:Hide() advance(1) assert(f.shown~=false)
      f.GetLeft=function() return 412 end f.GetTop=function() return 600 end UIParent.GetTop=function() return 768 end
      f.scripts.OnDragStart(f) f.scripts.OnDragStop(f) assert(A.db.cooldownListAt.x==412 and A.db.cooldownListAt.y==168)
      A.cooldowns.setLock(true) f.scripts.OnDragStart(f) assert(not f.moving) A.cooldowns.setLock(false)
      party=true fire("GROUP_ROSTER_UPDATE") advance(1) assert(f.shown==false,"shown outside a raid") party=false fire("GROUP_ROSTER_UPDATE") advance(1) assert(f.shown~=false)
      raid(1) fire("GROUP_ROSTER_UPDATE") advance(1) assert(f.shown==false) raid(10) fire("GROUP_ROSTER_UPDATE") advance(1) assert(f.shown~=false) press("cooldowns/close") assert(f.shown==false) assert(not A.db.cooldownList)`,'class[2]="DRUID"')
    // 40 players in a fight: at most two looks a second and next to no garbage.
    await run(`raid(40) fire("GROUP_ROSTER_UPDATE") A.cooldowns.setList(true) for i=2,40 do cast(i,({DRUID=20484,PRIEST=6346,PALADIN=1022,SHAMAN=2825,HUNTER=34477,WARLOCK=20707})[class[i]]) end fight(true) advance(700)
      local n,paint=0,A.cooldowns.refresh A.cooldowns.refresh=function() n=n+1 return paint() end advance(10) assert(n>=18 and n<=21,"painted "..n.." times in ten seconds") A.cooldowns.refresh=paint
      for i=1,10 do A.cooldowns.paintList() end collectgarbage() collectgarbage("stop") local before=collectgarbage("count")
      for i=1,200 do A.cooldowns.paintList() end local grown=collectgarbage("count")-before collectgarbage("restart") assert(grown<200,"200 looks made "..grown.." KB")
      before=os.clock() for i=1,20000 do emit("UNIT_SPELLCAST_SUCCEEDED","raid7","g",i) end assert(os.clock()-before<3)`,
      'local all={"DRUID","PRIEST","PALADIN","SHAMAN","HUNTER","WARLOCK"} for i=2,40 do class[i]=all[i%6+1] end')
  }
}
console.log('PASS cooldowns: '+ran+' cases on Forever and TBC')
