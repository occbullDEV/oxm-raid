// Players who change between two bosses: import, sharing, the lineup in Raid
// setup, inviting and sorting for a boss, the message after a kill, and nothing
// at all when no boss has changes.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8')
const files=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua')).map(f=>f.replaceAll('\\','/'))
const facade=read('tests/wow.lua')+'\n'+read('tests/world.lua')
const q=JSON.stringify
const oxm=d=>'OXM:'+Buffer.from(q(d)).toString('base64')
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
function page()
    local t={} for _,x in ipairs(frames) do if type(x.text)=="string" and x.text~="" and open(x) then t[#t+1]=plain(x.text) end end
    return table.concat(t," | ")
end
function sees(want) return page():find(want,1,true) end
function must(want) if not sees(want) then error("missing: "..want.."\\n"..page(),2) end end
function mustNot(want) if sees(want) then error("unexpected: "..want.."\\n"..page(),2) end end
function find(action) for _,x in ipairs(frames) do if x.oxAction==action and open(x) then return x end end end
function press(action) local x=find(action) assert(x and x.interactive,"no button "..action) x.scripts.OnClick(x,"LeftButton") end
combat,lead,assist,log,sub,invited=false,true,false,{},{},{}
InCombatLockdown=function() return combat end
IsInRaid=function() return #names>1 end
IsInGroup=function(kind) return kind==nil and #names>1 end
UnitIsGroupLeader=function(u) return index(u)==1 and lead or index(u)==2 and not lead end
UnitIsGroupAssistant=function(u) return index(u)==1 and assist end
GetRaidRosterInfo=function(i) if names[i] then return names[i][1],0,sub[i] or 1,70,"","","",true end end
function room(g) local n=0 for i in ipairs(names) do if (sub[i] or 1)==g then n=n+1 end end return n end
local function later(fn) C_Timer.After(.1,function() fn() fire("GROUP_ROSTER_UPDATE") end) end
SetRaidSubgroup=function(i,g) assert(not combat and room(g)<5) log[#log+1]="move" later(function() sub[i]=g end) end
SwapRaidSubgroup=function(i,j) assert(not combat and i~=j) log[#log+1]="swap" later(function() sub[i],sub[j]=sub[j],sub[i] end) end
C_PartyInfo.InviteUnit=function(n) assert(not combat) invited[#invited+1]=n end
C_PartyInfo.UninviteUnit=function() error("removed somebody") end
UninviteUnit=C_PartyInfo.UninviteUnit
C_ChatInfo.SendChatMessage=function() error("wrote to chat") end
SendChatMessage=C_ChatInfo.SendChatMessage
`
const after=`
toasts={} A.toast=function(text,o) if combat then return false end toasts[#toasts+1]={text=text,o=o or {}} return true end
function told() local t={} for i,x in ipairs(toasts) do t[i]=x.text end return table.concat(t," / ") end
function state(n) for _,p in ipairs((A.invites.people(A.invites.page()))) do if p.name==n then return p.state,p end end end
function count() local _,n=A.invites.people(A.invites.page()) return n end
function fight(on) combat=on fire(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED") end
function pageOf(title) for i,p in ipairs((A.received or A.db.plan).pages) do if p.title==title then return i,p end end end
function boss(name,kill) toasts={} local id for i,n in pairs(A.encounters) do if n==name and (not id or i<id) then id=i end end fight(true) pull(id,name,kill,60) fight(false) advance(4) end
`
let ran=0
async function boot(version,before='',who=1){
  const vm=await Lua.create()
  await vm.doString('A={} who='+who+' version='+version+'\n'+facade+'\n'+helpers+'\nraidWorld()\n'+before)
  for(const f of files){vm.ctx.src=read('OXMRaid/'+f);await vm.doString('assert(loadstring(src,"@'+f+'"))("OXMRaid",A)')}
  await vm.doString('fire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD",true,false) advance(1)\n'+after)
  return vm
}
async function client(version,body,{code,before}={}){
  const vm=await boot(version,before)
  try{
    if(code)await vm.doString('assert(A.import('+q(code)+',true))')
    ran++
    return await vm.doString(body)
  }catch(e){throw new Error(version+': '+e.message+'\n'+body.slice(0,500))}
  finally{vm.global.close()}
}

for(const version of [16001,20505,20506]){
  const forever=version===16001,run=(body,o)=>client(version,body,o)
  const n=i=>'P'+'abcdefghijklmnop'[i]+(forever?' Vale':'')
  const pair=i=>`{"${'P'+'abcdefghijklmnop'[i]}","${forever?'Vale':''}"}`
  const raid=list=>'names={'+list.map(pair).join(',')+'} for i=1,#names do sub[i]=math.floor((i-1)/5)+1 end '
  const place=forever?`place={"Hyjal Summit","raid",4,"",25,0,false,0}`:`place={"Black Temple","raid",4,"",25,0,false,564}`
  const key=forever?'fv_hyjal_summit':'black_temple'
  const [one,two,three]=JSON.parse(await run('local t={} for i=1,3 do t[i]=A.raidBosses["'+key+'"][i][1] end return A.json.encode(t)'))
  // Ten seats, two on the bench. Boss two: Pc sits out for Pk, Pb plays Holy.
  const main=[0,1,2,3,4,5,6,7,8,9]
  const roster=oxm({version:1,type:'roster',expansion:forever?'CLASSIC_PLUS':'TBC',raidSize:10,sourceName:'Tuesday',entries:[...main,10,11].map((i,at)=>({position:at,name:n(i),class:'MAGE'}))})
  const seats=[0,1,10,3,4,5,6,7,9,8].map(n)
  const changes={out:[{name:n(2),class:'MAGE'}],join:[{name:n(10),class:'ROGUE',for:n(2)}],spec:[{name:n(1),class:'PRIEST',from:'Shadow',to:'Holy'}],seats}
  const job={title:'Tanks',sectionType:'logic_group',groups:[{title:'Tank',size:1}],slots:[{position:0,player:n(1),class:'PRIEST'}]}
  const plan=(c=changes,extra={})=>({version:3,addon:1,scope:'raid',assignments:[{bossName:one,sections:[job]},{bossName:two,sections:[],changes:c},{bossName:three,sections:[job]}],...extra})
  const code=roster+'\n'+oxm(plan()),alone=oxm(plan())
  const world=raid(main)+place

  // Import: the page, the rows for everybody and the counts.
  await run(`local i,p=pageOf(${q(two)}) assert(p.changes.out[1].name==${q(n(2))} and p.changes.join[1]["for"]==${q(n(2))} and p.changes.spec[1].to=="Holy" and #p.changes.seats==10)
    assert(#p.rows==3 and p.rows[1].label=="Sits out" and p.rows[2].label=="Comes in for" and p.rows[3].note=="Shadow → Holy")
    A.planPosition(i,1) A.show("Plan") must("Sits out") must("Comes in for") must("Shadow → Holy") must(${q(n(10))})`,{code,before:world})
  // Only changes, no job anywhere, no roster.
  await run(`assert(#A.db.plan.pages==1 and A.db.plan.seats==3) A.show("Plan") must("Changes spec") A.show("Setup") must(${q(two)}) must("10 here") must("Sits out") mustNot("No roster loaded")
    press("Setup/bosses") mustNot("Raid roster") A.show("Import") A.show("Tonight")
    assert(A.previewImport(${q(alone)}))`,{code:oxm({version:3,addon:1,assignments:[{bossName:two,sections:[],changes}]}),before:world})
  const bad=[c=>{delete c.seats},c=>{delete c.out},c=>{c.spec[0].to=''},c=>{delete c.spec[0].to},c=>{c.out[0].class='BARD'},c=>{c.out[0].class=5},c=>{c.out[0].name=''},c=>{c.out[0].name=7},
    c=>{c.join[0].for=''},c=>{c.seats=Array(41).fill('')},c=>{c.out=Array.from({length:41},(_,i)=>({name:'X'+'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRS'[i]+(forever?' Vale':'')}))},c=>{c.seats[3]=c.seats[4]},
    c=>{c.seats[3]=null},c=>{c.seats={a:'b'}},c=>{c.out.push(c.out[0])},c=>{c.out=['x']},c=>{c.join='x'},c=>{c.seats[0]='a'.repeat(101)},c=>{c.seats[0]='a,b'}]
  for(const [i,change] of bad.entries()){
    const c=structuredClone(changes);change(c)
    await run(`local before=A.db.plan local ok,why=A.import(${q(oxm(plan(c)))},true) assert(not ok and type(why)=="string" and #why>10 and not why:find(".lua"),"case ${i} "..tostring(why)) assert(A.db.plan==before)`,{code:roster,before:world})
  }
  await run(`assert(not A.import(${q(oxm(plan('x')))})) assert(not A.import(${q(oxm(plan(changes,{addon:undefined})))}))`)
  // Unknown extra fields do not travel, empty lists and empty seats are fine.
  await run(`local _,p=pageOf(${q(two)}) assert(p.changes.more==nil and p.changes.out[1].more==nil and p.changes.seats[2]=="" and #p.rows==1)`,
    {code:oxm(plan({out:[{name:n(2),more:1}],join:[],spec:[],seats:[n(0),'',n(1)],more:{}}))})

  // The raid roster first, then the boss of your choice.
  await run(`A.show("Setup") must("10 of 10 here") must("2 on the bench") mustNot("Sits out") assert(state(${q(n(10))})=="Bench")
    press("Setup/bosses") must("Raid roster") must(${q(two)}) mustNot(${q(one)}) mustNot(${q(three)})
    press("Setup/boss/"..pageOf(${q(two)})) must("9 of 10 here") must("Comes in for ${n(2)}") must("Plays Holy") must("Sits out")
    local list=A.invites.people(A.invites.page()) assert(list[1].name==${q(n(2))} and list[1].out and list[2].name==${q(n(10))} and list[3].name==${q(n(1))})
    assert(state(${q(n(10))})=="Missing" and state(${q(n(2))})=="Sits out" and state(${q(n(11))})=="Bench" and count().bench==1 and count().extra==0)
    local names=A.invites.missing(A.invites.page()) assert(#names==1 and names[1]==${q(n(10))})
    assert(A.invites.invite(names)) advance(5) assert(#invited==1 and invited[1]==${q(n(10))} and state(${q(n(10))})=="Invited")
    names[11]=nil
    press("Setup/bosses") press("Setup/boss/0") must("10 of 10 here") mustNot("Sits out")`,{code,before:world})
  // Sorting for the boss: the new one takes the free place, two change places.
  await run(`A.show("Setup") A.invites.choose((pageOf(${q(two)}))) assert(count().here==10 and count().wrong>0,count().wrong)
    local view=assert(A.invites.preview()) assert(A.invites.sort(view)) advance(30)
    assert(not A.invites.running() and count().wrong==0 and #names==11 and #log==#view.steps and #log>0)
    local at={} for i=1,#names do at[A.unitName("raid"..i)]=sub[i] end
    assert(at[${q(n(10))}]==1 and at[${q(n(2))}]~=1)
    A.invites.choose() assert(count().wrong>0)`,{code,before:raid([...main,10])+place})
  // A fight: nothing moves, nothing is asked, the page still opens.
  await run(`fight(true) A.show("Setup") A.invites.choose((pageOf(${q(two)}))) must("Sits out")
    assert(not A.invites.preview() and not A.invites.invite({${q(n(10))}}) and #invited==0 and #log==0)
    local plainName=UnitName UnitName=function() return secret end A.refresh() must("Sits out") UnitName=plainName`,{code,before:world})
  // Coming in without a seat: needed, invited, but in no group.
  await run(`A.show("Setup") A.invites.choose((pageOf(${q(two)}))) local s,p=state(${q(n(10))}) assert(s=="In the raid" and p.main and not p.wrong and not p.planned) assert(A.invites.preview())`,
    {code:roster+'\n'+oxm(plan({...changes,seats:seats.map(s=>s===n(10)?'':s)})),before:raid([...main,10])+place})
  // A new plan keeps the choice if the boss still has one.
  await run(`A.show("Setup") A.invites.choose((pageOf(${q(two)})))
    assert(A.import(${q(roster+'\n'+oxm({...plan(),assignments:plan().assignments.slice(1)}))},true)) assert(A.invites.page().title==${q(two)})
    assert(A.import(${q(roster)},true)) assert(A.invites.page().title=="Tuesday") A.refresh() assert(not find("Setup/bosses"))`,{code,before:world})

  // Whisper word: a seat at the chosen boss counts, otherwise the leader is asked.
  const chat=s=>forever?s.replace(' ','-'):s
  await run(`A.db.inviteWord="inv" fire("CHAT_MSG_WHISPER","inv",${q(chat(n(10)))},"","","","",0,0,"",0,1,"x") assert(#invited==0 and told():find("asks for an invite"))
    advance(11) A.show("Setup") A.invites.choose((pageOf(${q(two)}))) fire("CHAT_MSG_WHISPER","inv",${q(chat(n(10)))},"","","","",0,0,"",0,1,"x") advance(1) assert(#invited==1)
    fire("CHAT_MSG_WHISPER","inv","Stranger-Danger","","","","",0,0,"",0,1,"y") assert(#invited==1 and #toasts==1)`,{code,before:world})

  // After a kill: the leader, then the way back to the raid roster.
  await run(`boss(${q(one)},false) assert(#toasts==0) boss(${q(one)},true)
    assert(told()=="Next: ${two.replaceAll("'","\\'")}. 3 players change.",told())
    toasts[1].o.onClick() must("Comes in for") must("9 of 10 here") assert(A.invites.page().title==${q(two)} and #invited==0 and #log==0)
    boss(${q(two)},false) assert(#toasts==0) boss(${q(two)},true)
    assert(told()=="Next: ${three.replaceAll("'","\\'")}. 3 players change.",told())
    toasts[1].o.onClick() mustNot("Comes in for") must("10 of 10 here") assert(A.invites.page().title=="Tuesday")
    boss(${q(three)},true) assert(#toasts==0,told())`.replaceAll("\\'","'"),{code,before:world})
  // The message waits for the end of the fight, also with pulls not saved.
  await run(`A.recorder.set("pulls",false) toasts={} fight(true) local id for i,x in pairs(A.encounters) do if x==${q(one)} and (not id or i<id) then id=i end end pull(id,${q(one)},true,60) advance(20) assert(#toasts==0)
    fight(false) advance(2) assert(#toasts==1,told()) advance(60) assert(#toasts==1)
    A.toggleDemo() toasts={} fire("ENCOUNTER_END",id,${q(one)},4,25,1) advance(5) assert(#toasts==0)`,{code,before:world})
  // Only the groups differ.
  await run(`boss(${q(one)},true) assert(told()==${q('Next: '+two+'. The groups change.')},told())`,{code:roster+'\n'+oxm(plan({out:[],join:[],spec:[],seats:[0,1,2,3,5,4,6,7,8,9].map(n)})),before:world})
  // Raiders: one message about themselves, none for everybody else.
  const as=i=>raid([i,...main.filter(x=>x!==i)])+place+' lead=false'
  for(const [i,first,then] of [[2,'You sit out.','You come in.'],[10,'You come in for '+n(2)+'.','You sit out.'],[1,'You play Holy.','You play Shadow.'],[5,'','']])
    for(const c of [code,oxm(plan())])
      await run(`boss(${q(one)},true) assert(told()==${q(first&&'Next: '+two+'. '+first)},told())
        if toasts[1] then toasts[1].o.onClick() must("Next boss") must(${q({2:'Sits out',10:'Comes in for',1:'Changes spec'}[i]||'')}) end
        boss(${q(two)},true) assert(told()==${q(then&&'Next: '+three+'. '+then)},told())`,{code:c,before:as(i)})
  await run(`boss(${q(one)},true) assert(told()==${q('Next: '+two+'. You come in and play Combat.')},told())`,
    {code:roster+'\n'+oxm(plan({...changes,spec:[{name:n(10),class:'ROGUE',from:'',to:'Combat'}]})),before:as(10)})
  // An assistant gets both, his own part last.
  await run(`assist=true boss(${q(one)},true) assert(#toasts==2 and toasts[1].text:find("3 players change") and toasts[2].text:find("You sit out"))`,{code,before:as(2)})
  // Your own duties list the change, the coverage of the raid does not.
  await run(`local found for _,e in ipairs(A.duties.build(A.db.plan)) do if e.label=="Sits out" then found=true end end assert(found)
    for _,p in ipairs(A.duties.coverage(A.db.plan).players) do assert(p.name~=${q(n(10))} and (p.name~=A.me or p.pages==0)) end`,{code,before:as(2)})

  // No changes: the page is the one of before, and a kill says nothing.
  const quiet=roster+'\n'+oxm({...plan(),assignments:plan().assignments.map(({changes:_,...b})=>b)})
  await run(`A.show("Setup") assert(not find("Setup/bosses") and A.invites.page()==A.db.plan.pages[1]) must("10 of 10 here") for _,w in ipairs({"Bosses","Sits out","Comes in"}) do mustNot(w) end
    boss(${q(one)},true) boss(${q(two)},true) assert(#toasts==0)
    for _,p in ipairs(A.db.plan.pages) do assert(p.changes==nil) end`,{code:quiet,before:world})

  // Sent to the raid: the other client gets the same changes and its own part.
  {
    const setup=raid([0,1,2])+place
    const host=await boot(version,setup),guest=await boot(version,setup+' UnitIsGroupLeader=function(u) return index(u)==1 end',2)
    try{
      const peers=[host,guest],who=[n(0),n(1)]
      const step=async seconds=>{
        for(let t=0;t<seconds*4;t++)for(const [i,p] of peers.entries()){
          const lines=await p.doString('advance(.25) local s=table.concat(out,"\\n") out={} return s')
          for(const line of lines?lines.split('\n'):[]){
            const [target,msg]=line.includes('\t')?line.split('\t'):['',line]
            if(target&&target!==who[1-i])continue
            await peers[1-i].doString('fire("CHAT_MSG_ADDON",A.prefix,'+q(msg)+','+q(target?'WHISPER':'RAID')+','+q(who[i])+')')
          }
        }
      }
      await step(4)
      await host.doString('assert(A.import('+q(code)+',true)) assert(A.push())')
      await step(25)
      const seen=vm=>vm.doString('local _,p=pageOf('+q(two)+') return A.json.encode({p.changes.out[1].name,p.changes.join[1]["for"],p.changes.spec[1].to,table.concat(p.changes.seats,",")})')
      assert.equal(await seen(guest),await seen(host))
      await guest.doString(`assert(A.received) boss(${q(one)},true) assert(told()==${q('Next: '+two+'. You play Holy.')},told()) A.show("Setup") A.invites.choose((pageOf(${q(two)}))) must("Plays Holy")`)
      // A broken one from the leader is refused, the plan stays.
      await host.doString('A.db.plan.pages[3].changes.seats[1]=5 assert(A.push())')
      const before=await guest.doString('return A.json.encode(A.received)')
      await step(25)
      assert.equal(await guest.doString('return A.json.encode(A.received)'),before)
      ran++
    }finally{for(const p of [host,guest])p.global.close()}
  }
  // A code as oxm.gg writes it, with invented players.
  const copied=read('tests/changes-'+(forever?'CLASSIC_PLUS':'TBC')+'.txt').trim()
  // Outside Forever every name carries its realm, as in the roster code.
  const [mira,kato,rune]=forever?['Mira Stone','Kato Dawn','Rune Ash']:['Mira-Copytest','Kato-Copytest','Rune-Copytest']
  await run(`local p=A.db.plan.pages[2] assert(#A.db.plan.pages==2 and not A.db.plan.pages[1].changes and #p.maps==0)
    assert(p.changes.out[1].name==${q(kato)} and p.changes.join[1].name==${q(rune)} and p.changes.join[1]["for"]==${q(kato)} and p.changes.spec[1].to=="Fury" and #p.changes.seats==6)
    A.planPosition(2,1) A.show("Plan") must("Comes in for") must("Protection → Fury")
    A.show("Setup") must("Comes in for ${kato}") must("Plays Fury") must("0 of 2 here")
    local by={} for _,x in ipairs((A.invites.people(A.invites.page()))) do by[x.name]=x.planned or "none" end
    assert(by[${q(mira)}]=="Group 1" and by[${q(rune)}]=="Group 2" and by[${q(kato)}]=="none")`,{code:copied,before:raid([5,6])})
  // Players of the own realm are shown without it, those of others keep it.
  if(!forever)await run(`assert(A.shown("Kato-Home")=="Kato" and A.shown("Kato-West")=="Kato-West" and A.shown("Kato")=="Kato")
    A.show("Setup") must("Comes in for Kato") mustNot("Kato-Home")`,{code:oxm({version:3,scope:'raid',addon:1,assignments:[{bossName:two,sections:[],changes:{out:[{name:'Kato-Home',class:'MAGE'}],join:[{name:'Rune-West',class:'MAGE',for:'Kato-Home'}],spec:[],seats:['Rune-West']}}]}),before:world})
  // The page order of the code does not matter, the raid decides what is next.
  const order=plan();order.assignments=[order.assignments[0],order.assignments[2],order.assignments[1]]
  await run(`boss(${q(one)},true) assert(told()==${q('Next: '+two+'. 3 players change.')},told())`,{code:roster+'\n'+oxm(order),before:world})
  console.log('PASS',version,'changes between bosses')
}
console.log('PASS swaps: '+ran+' cases on Forever and TBC')
