// Real TOC and isolated Lua states. Wall-clock time never drives the network.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync as file} from 'node:fs'
import assert from 'node:assert/strict'
const read=f=>file(f,'utf8')
const scripts=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const opened=[]
const quote=JSON.stringify
async function client(who,version,size=3){
  const vm=await Lua.create()
  opened.push(vm)
  const run=s=>vm.doString(s)
  await run('A={} who='+who+' version='+version+'\n'+read('tests/wow.lua'))
  for(const f of scripts){
    vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
    await run('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
  }
  await run(`
    if version~=16001 then names[3]={"Moon",""} end
    for i=4,${size} do names[i]={"Raider","Surname"..i} end
    master=1
    function rotate(n)
      master=n
      fire("PARTY_LOOT_METHOD_CHANGED")
    end
    C_PartyInfo.GetLootMethod=function() return 2,nil,master end
    if GetLootMethod then GetLootMethod=function() return "master",nil,master end end
    log={}
    local send=C_ChatInfo.SendAddonMessage
    C_ChatInfo.SendAddonMessage=function(prefix,msg,ch,target)
      log[#log+1]={at=GetTime(),size=#prefix+#msg+40}
      return send(prefix,msg,ch,target)
    end
    `+
    'print=function() end\n'+
    'function drain(t) advance(t) local data=table.concat(out,"\\n") out={} return data end\n'+
    'function relay(from,msg,ch) fire("CHAT_MSG_ADDON",A.prefix,msg,ch or "RAID",from) end\n'+
    'fire("PLAYER_LOGIN") drain(2)')
  return run
}
function plan(title,count=230) {
  const slots=Array.from({length:count},(_,i)=>({player:"Mira Stone",label:'Seat '+i,notes:'Path '+i**5}))
  const data={version:3,assignments:[{bossName:title,sections:[{title:'Interrupt',slots}]}]}
  return 'assert(A.import('+quote(quote(data))+')) assert(A.push())'
}
async function tick(c,t=.1){
  const events=await c('return drain('+t+')')
  return events?events.split('\n'):[]
}
async function net(peers){
  const names=await Promise.all(peers.map(async c=>c('return A.me')))
  const history=[]
  async function step(seconds,drop=()=>false){
    for(let i=0;i<Math.round(seconds*10);i++){
      const messages=await Promise.all(peers.map(c=>tick(c)))
      for(const [sender,frames] of messages.entries())for(const msg of frames){
        const [target,payload]=msg.includes('\t')?msg.split('\t'):['',msg]
        assert(Buffer.byteLength(payload)+9<=255,msg)
        history.push({sender,msg})
        for(const [to,peer] of peers.entries()){
          if(target && names[to]!==target)continue
          if(to===sender||drop(sender,to,msg))continue
          await peer('relay('+quote(names[sender])+','+quote(payload)+','+quote(target?'WHISPER':'RAID')+')')
        }
      }
    }
  }
  return {history,step}
}

async function stress(version) {
  const peers=await Promise.all([1,2,3].map(i=>client(i,version)))
  const [h,u,o]=peers
  const {step,history}=await net(peers)
  const all=lua=>Promise.all(peers.map(c=>c(lua)))
  const count=()=>history.filter(e=>e.msg.startsWith('plan:')).length
  await h(plan('Ongoing'))
  const n=await h('return A.shared.n')
  assert(n>=16)
  let loss=0
  await step(3,(from,to,msg)=>{
    if(!from && to===1 && /^plan:\d+:2:/.test(msg)){loss++;return true}
    return false
  })
  assert.equal(loss,1)
  await all('rotate(3)')
  await step(.5)
  await all('rotate(1)')
  await step(n*.45+16)
  for(const c of [u,o])await c('assert(A.received and A.received.pages[1].title=="Ongoing")')
  const complete='local k=0 for _ in pairs(A.acks) do k=k+1 end assert(k==3)'
  await h(complete)
  await h(String.raw`
    local D=A.planDelta
    local function roundtrip(before,after)
      local msg=assert(D.message({raw=before,rev=1},{raw=after,rev=2,proof="123456789012"}))
      local sum,edits=msg:match(":(%d+):([^:]+)$")
      assert(D.apply(before,edits,tonumber(sum))==after)
    end
    local middle=string.rep("repeated block ",100)
    roundtrip(middle,"left"..middle)
    roundtrip(middle.."end",middle)
    roundtrip("x"..middle.."first","y"..middle.."second")
    roundtrip("a",":,\n→")
    assert(not D.message({raw=middle,rev=1},{raw=middle,rev=2}))
    assert(not D.message({raw=middle,rev=1},{raw=string.rep("X",#middle),rev=2}))
    for _,bad in ipairs({"0,0,1:A","1,4,0:","2,0,9:x","3,1,0:1,1,0:","1,0,0:",string.rep("1,0,1:a",17)}) do
      assert(not D.apply("abc",A.zip:EncodeForPrint(bad),A.zip:Adler32("abc")))
    end
  `)
  const parts=count()
  const repaired=history.filter(f=>f.msg.startsWith("need:plan:")).length
  history.length=0
  await all('fire("PLAYER_ENTERING_WORLD",false,false)')
  await step(n*.45+12)
  const zone=count()
  history.length=0
  await all('log={} for i=1,36 do rotate(i%2==1 and 3 or 1) advance(.02) end')
  await step(n*.45+12)
  await h(complete)
  const burst=count()
  let pacingErrors=0
  for(const c of peers) {
    const log=JSON.parse(await c('return A.json.encode(log)'))
    for(let i=1;i<log.length;i++){
      const gap=log[i].at-log[i-1].at
      if(gap+1e-6<Math.max(.16,log[i-1].size/800))pacingErrors++
    }
  }

  // One peer misses the edit entirely. Forged, whispered, reordered and
  // damaged frames must not replace its plan or interfere with recovery.
  history.length=0
  const changed=plan('Ongoing').replace('Path 0','Left – first').replace('Path 32','Right – second')
  // Matching checksum and valid JSON still require a valid plan schema.
  const invalid=await h('local q=A.shared local raw,changed=q.raw:gsub("seats","other",1) assert(changed==1) return A.planDelta.message({raw=q.raw,rev=1},{raw=raw,rev=2,proof=q.proof})')
  await h(changed)
  await step(2.5,(_,to,msg)=>to===1 && msg.startsWith('delta:'))
  const frame=history.find(e=>e.msg.startsWith('delta:'))?.msg
  assert(frame,'expected a single small change frame')
  const updatedParts=await h('return A.shared.n')
  assert.equal(count(),0)
  const leader=await h('return A.me')
  const updated='local raw=A.json.encode(A.received) assert(raw:find("Left – first",1,true) and raw:find("Right – second",1,true))'
  await o(updated)
  await u('prior=A.received')
  const badPlan=frame.split(':').slice(0,4).concat(invalid.split(':').slice(4)).join(':')
  await u('relay('+quote(leader)+','+quote(badPlan)+') assert(prior==A.received)')
  for(const [sender,msg,ch] of [[await o('return A.me'),frame,'RAID'],[leader,frame,'WHISPER'],
    [leader,frame.replace(/^delta:(\d+):\d+:/,'delta:$1:1:'),'RAID'],
    [leader,frame.replace(/:\d+:([^:]+)$/,':0:$1'),'RAID'],[leader,frame.slice(0,-6),'RAID']]){
    await u('relay('+quote(sender)+','+quote(msg)+','+quote(ch)+') assert(prior==A.received)')
  }
  await step(n*.45+18)
  assert.equal(count(),updatedParts)
  await h(complete)
  await u(updated)
  await u('local current=A.received relay('+quote(leader)+','+quote(frame)+') assert(current==A.received)')
  console.log('PASS '+version+' dropped delta, sender and base checks, full recovery, replay rejection')
  let k=0
  const many=changed.replace(/Path \d+/g,old=>++k<=14?'Move '+k+' to group '+(k%5+1)+' at '+(7*k)+' seconds':old)
  history.length=0
  await u('prior=A.received')
  await h(many)
  await step(1.2,(_,to,msg)=>to===1 && msg.startsWith('edits:'))
  const pieces=history.filter(f=>f.msg.startsWith('edits:')).map(f=>f.msg)
  assert(pieces.length>=2 && pieces.length<=4)
  assert.equal(pieces.length,Number(pieces[0].split(':')[6]))
  const inject=async (msg,from=leader,channel='RAID',check='assert(prior==A.received)')=>
    u('relay('+quote(from)+','+quote(msg)+','+quote(channel)+') '+check)
  const first=pieces[0]
  const replace=(msg,idx,value)=>msg.split(':').with(idx,value).join(':')
  for(const malformed of [replace(first,5,0),replace(first,6,5),replace(first,2,1),first.slice(0,-1),first+'X'])
    await inject(malformed)
  for(const msg of pieces)await inject(msg,await o('return A.me'))
  for(const msg of pieces)await inject(msg,leader,'WHISPER')
  for(const msg of pieces)await inject(replace(msg,4,0))
  for(const msg of pieces)await inject(msg===first?replace(first,7,'X'.repeat(180)):msg)
  for(const msg of pieces.slice(1).reverse()){
    await inject(msg)
    await inject(msg)
  }
  await inject(replace(first,3,'000000000000'))
  await inject(first,leader,'RAID','assert(prior~=A.received and A.json.encode(A.received):find("Move 14 to group",1,true)) prior=A.received')
  for(const msg of pieces)await inject(msg)
  await step(4)
  await h(complete)
  assert.equal(count(),0)
  console.log('PASS '+version+' multipart changes, reversed delivery, duplicates, corruption, stale base and unauthorized senders')
  history.length=0
  await u('savedDelta=A.planDelta A.planDelta=nil')
  await h(changed)
  await step(n*.45+18)
  assert(history.some(f=>f.msg.startsWith('edits:')))
  assert.equal(count(),await h('return A.shared.n'))
  await h(complete)
  await u(updated)
  await u('assert(not A.json.encode(A.received):find("Move 14 to group",1,true)) A.planDelta=savedDelta')
  console.log('PASS '+version+' multipart fallback via beacon to a full-only peer')
  // Disable patch support on a peer and hand off loot authority after
  // dispatch. Both the beacon and the cached full snapshot must survive.
  await u('A.planDelta=nil')
  history.length=0
  await h(changed.replace('Seat 223','Backup 223'))
  await step(.5)
  assert.equal(history.filter(e=>e.msg.startsWith('delta:')).length,1)
  await all('rotate(3)')
  const latestParts=await h('return A.shared.n')
  await step(latestParts*.45+18)
  assert.equal(count(),latestParts)
  await h(complete)
  for(const c of [u,o])await c('assert(A.json.encode(A.received):find("Backup 223",1,true))')
  await all('rotate(1)')
  await step(5)
  console.log('PASS '+version+' full-only client and master loot handoff during delta')
  // Verify leadership-independent late-join recovery after all probes ended.
  const officer=await o('return A.me')
  const raider=await u('return A.me')
  const config={type:"council",version:1,forever:version===16001,voters:[officer,raider],noSelf:true}
  const code=(extra={})=>quote(quote({...config,...extra}))
  await u('assert(not A.import('+code()+'))')
  await h('assert(A.import('+code()+')) assert(not A.db.council)')
  for(const extra of [{forever:!config.forever},{voters:[]},{voters:[officer,officer.toLowerCase()]},{voters:["A|B"]},{voters:Array(41).fill("Mira")},{noSelf:1},{award:true}]){
    await h('local old=A.policy assert(not A.import('+code(extra)+')) assert(old==A.policy)')
  }
  await h('assert(not A.import('+code()+',true))')
  await step(5)
  await all('assert(A.policy and A.policy.noSelf and #A.policy.voters==2)')
  await all('rotate(3)')
  await step(4)
  await all('assert(A.policy and #A.policy.voters==2) rotate(1)')
  await step(6)
  const fresh=await client(2,version)
  const joined=await net([h,fresh,o])
  await fresh('fire("PLAYER_ENTERING_WORLD",false,true)')
  await joined.step(n*.45+15)
  await fresh('assert(A.received and A.received.pages[1].title=="Ongoing")')
  await fresh(updated)
  await fresh('assert(not A.active and A.policy and A.policy.noSelf)')
  await h(complete)
  const late=joined.history.filter(e=>e.msg.startsWith('plan:')).length

  // The receiving client can learn the new master before the old host.
  // Reject the in-flight call even while cached controller is still old.
  await fresh('master=3')
  await h('fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await joined.step(3)
  await o('assert(A.active)')
  await fresh('assert(not A.active,"accepted a stale master before roster notification") master=1')
  await h('A.close() fire("LOOT_CLOSED")')
  await joined.step(3)

  // Officer state has changed in the game but the GROUP_ROSTER_UPDATE event
  // is late. Neither a stale vote nor an old host packet should be accepted.
  await h('fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await joined.step(3)
  await h('assert(not A.respond("vote",'+quote(raider)+')) assert(not A.import('+code()+')) assert(not A.setCouncil(nil))')
  await o('assert(A.active.policy and not A.respond("vote",A.me))')
  await fresh('assert(A.active.policy and not A.respond("vote",'+quote(officer)+'))')
  const candidate=await fresh('return A.me')
  await o('assert(A.respond("vote",'+quote(candidate)+'))')
  await joined.step(2)
  await h('assert(A.count(A.active,'+quote(candidate)+')==1) UnitIsGroupAssistant=function() return false end assert(A.count(A.active,'+quote(candidate)+')==0)')
  await h('fire("GROUP_ROSTER_UPDATE") assert(next(A.active.votes)==nil)')
  await o('assert(A.respond("vote",'+quote(candidate)+'))')
  await joined.step(1)
  const staleVote=await h('return next(A.active.votes)~=nil')
  await h('fire("GROUP_ROSTER_UPDATE")')
  await joined.step(2)
  joined.history.length=0
  await h('assert(A.respond("note","queued")) master=3')
  await joined.step(3)
  const staleRound=joined.history.filter(e=>!e.sender && e.msg.startsWith('round:')).length
  await h('UnitIsGroupLeader=function() return false end assert(not A.push(),"demoted leader reported a new push")')
  const stats={version,n,parts,repaired,zone,burst,pacingErrors,late,staleVote,staleRound}
  console.log(stats)
  assert.deepEqual(stats,{version,n,parts:n+1,repaired:1,zone:0,burst:0,pacingErrors:0,late:latestParts,staleVote:false,staleRound:0})
  if(version!==16001){
    await o('names[3]={"Moon","West"} fire("GROUP_ROSTER_UPDATE") assert(not A.canVote(A.active,A.me))')
  }
  await o('A.resetSync(false) assert(not A.policy)')
  console.log('PASS Host permissions, officer intersection, frozen rules, late join, master handoff and group reset')
}
async function handoff(version){
  const peers=await Promise.all([1,2,3].map(i=>client(i,version)))
  const [h,u,o]=peers
  const {step}=await net(peers)
  const all=lua=>Promise.all(peers.map(c=>c(lua)))
  const strict='assert(A.hostRules and A.hostRules.private and A.hostRules.noSelf and A.hostRules.leadersOnly,"missing remote restrictions")'
  const personal='assert(A.liveHost() and not A.db.private and not A.db.leadersOnly and not A.db.noSelf,"personal defaults overwritten")'
  const open='fire("LOOT_OPENED",false) assert(A.open(A.drops[1])) assert(A.active.private and A.active.leadersOnly and A.active.noSelf,"handoff widened council rules")'
  await h('A.db.private=true A.db.leadersOnly=true A.db.noSelf=true A.publish()')
  await step(4)
  await o(strict)
  await all('rotate(3)')
  await step(4)
  await o(personal+' '+open)
  await step(4)
  await u('assert(A.active and A.active.private and A.active.leadersOnly and A.active.noSelf)')
  await o('A.close() fire("LOOT_CLOSED") fire("PLAYER_LOGOUT") fire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD",false,true)')
  await step(4)
  await u(strict)
  await o(personal+' '+open)
  await step(4)
  await u('assert(A.active and not A.hostRules)')
  await all('rotate(2)')
  await step(4)
  await u(personal+' assert(not A.active) '+open+' assert(not next(A.active.votes) and not next(A.active.notes))')
  await step(4)
  await h('assert(A.active and A.active.private)')
  console.log(version,'council restrictions survived host changes and reload')
}
async function missedCouncil(version){
  const peers=await Promise.all([1,2,3].map(i=>client(i,version)))
  const [h,u,o]=peers
  const {step,history}=await net(peers)
  const all=lua=>Promise.all(peers.map(c=>c(lua)))
  await h('A.publish()')
  await step(3)
  await o('assert(A.hostRules and not A.hostRules.private)')
  await h('A.db.private=true A.db.leadersOnly=true A.db.noSelf=true A.publish()')
  await step(4,(from,to)=>from===0&&to===2)
  await u('assert(A.hostRules.private and A.hostRules.leadersOnly)')
  await o('assert(not A.hostRules.private)')
  await all('rotate(3)')
  await o('fire("LOOT_OPENED",false) assert(not A.open(A.drops[1]),"new host opened a public council after missing private settings")')
  const host=await h('return A.me'),other=await u('return A.me')
  await step(.8,(from,to,msg)=>from===0&&to===2&&msg.startsWith('rulesok:'))
  const reply=history.find(f=>f.sender===0&&f.msg.startsWith('rulesok:')).msg
  assert.match(reply,/^rulesok:\d+:111$/)
  await o('relay('+quote(other)+','+quote(reply)+') relay('+quote(host)+','+quote(reply)+',"WHISPER") relay('+quote(host)+',"rulesok:10:000") assert(A.councilReview.checking and not A.setCouncil(nil) and not A.open(A.drops[1]))')
  await step(5)
  assert.equal(history.filter(f=>f.msg.startsWith('rulesask:')).length,2)
  await o('assert(A.open(A.drops[1])) assert(A.active.private and A.active.leadersOnly and A.active.noSelf and not A.db.private)')
  await step(3)
  await u('assert(A.active.private and A.active.leadersOnly and A.active.noSelf)')
  console.log(version,'repaired missed privacy and voting restrictions before opening loot')
}
async function staleCouncil(version){
  const peers=await Promise.all([1,2,3].map(i=>client(i,version)))
  const [h,u,o]=peers
  const {step,history}=await net(peers)
  const set=name=>h('assert(A.import('+quote(quote({type:'council',version:1,forever:version===16001,voters:[name],noSelf:true}))+'))')
  const first=await u('return A.me'),next=await o('return A.me'),host=await h('return A.me')
  await set(first)
  await step(3)
  await o('assert(A.policy and A.policy.voters[1]==' +quote(first)+')')
  await set(next)
  await step(3,(from,to)=>from===0&&to===2)
  await Promise.all(peers.map(c=>c('rotate(3)')))
  await step(1)
  const request=history.find(f=>f.msg.startsWith('rulesask:')).msg.split(':')
  assert.notEqual(request[2],'0')
  await o('assert(A.councilReview.checking) A.saveCouncil() saved=A.db.savedCouncil assert(saved.review)')
  await step(6)
  assert.equal(history.filter(f=>f.msg.startsWith('rulesask:')).length,3)
  assert(!history.some(f=>f.msg.startsWith('rulesok:')))
  const late='relay('+quote(host)+',"rulesok:'+request[1]+':000")'
  await o(late+' fire("LOOT_OPENED",false) assert(A.councilReview and not A.councilReview.checking and not A.open(A.drops[1])) assert(A.raidLimits.private and not A.db.private)')
  await o('assert(A.setCouncil(nil)) '+late+' assert(A.open(A.drops[1]) and A.active.private and not A.policy)')
  await o('A.close() A.raidLimits=nil A.loadingCouncil=saved A.restoreCouncil(true) assert(A.councilReview and not A.councilReview.checking and A.councilDefaults().private and not A.open(A.drops[1]))')
  console.log(version,'stale named list paused, late approval ignored and interrupted reload stayed private')
}
async function sheetBurst(peers,step,history,all){
  const [host]=peers
  history.length=0
  await host(`
    origLoot,origInfo,origCandidate=loot,GetLootSlotInfo,GetMasterLootCandidate
    loot={}
    for i=1,40 do loot[i]=link end
    function GetLootSlotInfo() return 1,"",1,nil,4,false end
    function GetMasterLootCandidate(slot,i)
      if slot~=i then return A.unitName("raid"..i) end
    end
    fire("LOOT_OPENED",false)
    assert(A.queueRemaining(nil,A.sweep))
    assert(#A.queuedVotes()==40)
    assert(A.sheets.request(A.queuedVotes(),nil,A.sweep))
  `)
  let missing=false
  await step(11,(from,to,msg)=>{
    if(!missing&&!from&&to===8&&/^sheet:\d+:\d+:2:/.test(msg)){missing=true;return true}
  })
  assert(missing)
  assert.equal(history.filter(e=>e.msg.includes('\tsheetneed:')).length,1)
  await all(`
    local s=assert(A.sheets.current())
    assert(#s.rows==40 and s.rows[who].blocked)
    for i=1,40 do
      if i~=who then assert(A.sheets.choose(s,i,i%2==0 and "OS" or "Pass")) end
    end
    assert(A.sheets.submit(s))
  `)
  let lost=false,elapsed=0
  for(;elapsed<23;){
    await step(1,(from,to,msg)=>{
      if(!lost && !from && to===1 && msg.includes('\tsheetok:')){lost=true;return true}
    })
    elapsed++
    if((await all('return A.sheets.current().state=="Sent"')).every(Boolean))break
  }
  assert(lost)
  assert(elapsed<23,'sheet receipt deadline exceeded')
  const replies=history.filter(e=>e.msg.includes('sheetreply:'))
  const receipts=history.filter(e=>e.msg.includes('sheetok:'))
  const name=await host('return A.me')
  assert(replies.every(e=>e.msg.startsWith(name+'\tsheetreply:')))
  assert(receipts.every(e=>!e.sender&&e.msg.includes('\tsheetok:')))
  assert.equal(replies.length,40,'39 remote submissions plus one lost receipt retry')
  assert.equal(receipts.length,40,'one receipt per submission')
  await host(`
    local s=A.sheets.current()
    local rows=A.sheets.review(s,1)
    assert(#rows==40 and rows[1].Pass==39 and rows[2].OS==39 and rows[1].players and not rows[2].players)
    assert(rows[1].waiting==0 and rows[1].eligible==39 and A.sheets.reminderBlock(s))
    assert(not A.sheets.accept(s.names[1],s.rev,9999999999998,string.rep("1",40)))
    assert(not A.sheets.accept("Outsider",s.rev,9999999999998,string.rep("4",40)))
  `)
  // Two fresh VMs reload mid-request. Neither has SavedVariables. Lose one
  // restore and delay the other past a local edit. Never broadcast answers.
  const reconnect=[host,await client(2,16001,40),await client(3,16001,40)]
  const session=await net(reconnect)
  let delayed,missed=false
  for(const guest of reconnect.slice(1))await guest('out={"hello:0"}')
  await session.step(10,(from,to,msg)=>{
    if(from||!msg.includes('\tsheetown:'))return false
    if(to===1&&!missed){missed=true;return true}
    if(to===2){delayed=msg.split('\t')[1];return true}
  })
  assert(missed&&delayed,'missing targeted recovery')
  for(const {sender,msg} of session.history.filter(e=>e.msg.includes('sheetown:'))){
    assert.equal(sender,0)
    const [target,data]=msg.split('\t')
    assert(target&&data,'private answers went to the group')
    assert(data.includes(':'+await host('return UnitGUID(A.units['+quote(target)+'])')+':'))
  }
  await reconnect[1](`
    local s=assert(A.sheets.current())
    assert(s.state=="Sent" and s.rows[1].choice=="Pass" and s.rows[2].blocked and s.rows[4].choice=="OS")
    assert(not A.sheets.own(A.me) and not A.sheets.review(s) and not A.sheets.remind(s))
  `)
  await reconnect[2](`
    local s=assert(A.sheets.current())
    assert(s.state=="Draft" and not s.rows[1].choice)
    assert(A.sheets.choose(s,4,"BIS"))
    local msg=${quote(delayed)}
    relay(A.unitName("raid2"),msg,"WHISPER")
    relay(A.controller,msg,"RAID")
    relay(A.controller,msg:gsub(A.guid:gsub("%-","%%-"),"Player-1-2"),"WHISPER")
    assert(not s.rows[1].choice and not s.submitted)
    local before=A.db.revision
    relay(A.controller,msg,"WHISPER")
    assert(s.state=="Draft" and s.rows[4].choice=="BIS" and s.rows[1].choice=="Pass" and s.rows[2].choice=="OS")
    assert(A.db.revision==before and not s.rows[3].choice)
    assert(A.sheets.submit(s))
    relay(A.controller,msg,"WHISPER")
    assert(s.state=="Sending" and s.rows[4].choice=="BIS")
  `)
  await session.step(3)
  await reconnect[2]('assert(A.sheets.current().state=="Sent")')
  await host('local rows=A.sheets.review(A.sheets.current()) assert(rows[4].BIS==1 and rows[4].OS==38)')
  console.log('PASS Private reply recovery after two simultaneous reloads, loss, reordered edits and wrong recipient')
  await host(`
    assert(not A.active and A.sheets.current().count==40)
    assert(A.open(A.nextVote()))
    local n=0
    for _,v in pairs(A.active.replies) do assert(v=="Pass") n=n+1 end
    assert(n==39 and not A.active.replies[A.me] and not next(given))
    A.close()
    fire("LOOT_CLOSED")
    loot,GetLootSlotInfo,GetMasterLootCandidate=origLoot,origInfo,origCandidate
  `)
  await step(5)
  await all('assert(not A.sheets.current() and not A.active)')
  console.log('PASS 40 seats and copies, one lost frame and receipt,',replies.length,'submissions,',receipts.length,'receipts in',elapsed,'simulated seconds')
}

// Reuse the bare digit case's 40 clients so switching formats cannot
// inherit a prior receipt. Every player replies to all 40 copies.
async function sheetNotes(peers,step,history,all){
  const [host,first,other]=peers
  await host(`
    loot={} for i=1,40 do loot[i]=link end
    function GetLootSlotInfo() return 1,"",1,nil,4,false end
    function GetMasterLootCandidate(_,i) return A.unitName("raid"..i) end
    fire("LOOT_OPENED",false)
    assert(A.queueRemaining(nil,A.sweep))
    assert(A.sheets.request(A.queuedVotes(),nil,A.sweep))
  `)
  await step(9)
  await all(String.raw`
    function reason(player,i)
      return string.format("%02d~%02d:",player,i)..string.rep("é",45)
    end
    local s=assert(A.sheets.current())
    assert(#s.rows==40)
    for i=1,40 do
      assert(A.sheets.choose(s,i,"MS"))
      assert(A.sheets.setNote(s,i,reason(who,i),"MS",""))
    end
    local old=s.rows[1].note
    for _,bad in ipairs({"|cff00ff00",string.rep("é",49),"a\nb","x\000y","\192\128","\237\160\128","\244\144\128\128"}) do
      assert(not A.sheets.setNote(s,1,bad,"MS",old))
      assert(s.rows[1].note==old)
    end
  `)
  await host(String.raw`
    local s=A.sheets.current()
    local choices=string.rep("1",40)
    local function reject(v)
      assert(not A.sheets.accept(s.names[2],s.rev,10,v) and s.count==0 and not s.answers[2])
    end
    for _,bad in ipairs({"","0100","0102x","0101x0101y","0201x0101y","0001x","4101x","0101|","0101\n","0101\255","0197"..string.rep("a",97)}) do
      reject(choices.."~"..bad)
    end
    reject(string.rep("4",40).."~0101x")
    reject(string.rep("0",40).."~0101x")
  `)
  history.length=0
  await all('assert(A.sheets.submit(A.sheets.current()))')
  let lost=false,elapsed=0
  await step(2,(from,to,msg)=>{
    if(!lost && from===1 && to===0 && msg.includes('\tsheetnotes:')){lost=true;return true}
  })
  assert(lost)
  assert(await host('local s=A.sheets.current() return s.count==1 and not s.answers[s.seats[A.unitName("raid2")]]'),'partial note set applied')
  for(elapsed=2;elapsed<65;elapsed++){
    await step(1)
    if((await all('return A.sheets.current().state=="Sent"')).every(Boolean))break
  }
  assert(elapsed<65,'multipart replies were never acknowledged')
  const fragments=history.filter(e=>e.msg.includes('sheetnotes:'))
  const hostName=await host('return A.me')
  assert(fragments.length>39 && fragments.length<=37*39*3)
  assert(fragments.every(e=>e.sender && e.msg.startsWith(hostName+'\tsheetnotes:')))
  assert(!history.some(e=>e.msg.includes('sheetreply:')),'answers were also sent without their notes')
  await host(`
    local s=A.sheets.current()
    assert(s.count==40)
    for i=1,40 do
      local row=A.sheets.review(s,i)[i]
      for j=1,40 do
        local player=row.players[s.seats[A.unitName("raid"..j)]]
        assert(player.note==reason(j,i) and player.choice=="MS")
      end
    end
    local seq,data=A.sheets.own(A.me)
    assert(#data==4041 and A.sheets.accept(A.me,s.rev,seq,data))
    assert(not A.sheets.accept(A.me,s.rev,seq,string.rep("1",40)))
  `)
  const fresh=await client(2,16001,40)
  const session=await net([host,fresh])
  await fresh('out={"hello:0"}')
  let missed=false
  await session.step(36,(from,to,msg)=>{
    if(!missed&&!from&&to===1&&msg.includes('\tsheetrestore:')){missed=true;return true}
  })
  const restores=session.history.filter(e=>e.msg.includes('sheetrestore:'))
  const target=await first('return A.me'),guid=await first('return A.guid')
  assert(missed&&restores.length>37)
  assert(restores.every(e=>!e.sender&&e.msg.startsWith(target+'\tsheetrestore:')&&e.msg.includes(':'+guid+':')))
  await fresh('local s=A.sheets.current() assert(s.state=="Sent" and s.rows[40].note==' +quote('02~40:'+'é'.repeat(45))+')')
  for(const entry of restores)await other('relay(A.controller,'+quote(entry.msg.split('\t')[1])+',"WHISPER")')
  await other('assert(A.sheets.current().rows[40].note==reason(3,40))')
  await host('assert(A.open(A.nextVote()))')
  await step(14)
  await all('local r=assert(A.active) assert(not r.private and r.notes[A.unitName("raid40")]==reason(40,1) and r.notes[A.me]==reason(who,1))')
  await host('A.close() A.db.private=true A.db.requireMSNote=true assert(A.open(A.nextVote()))')
  history.length=0
  let lostOwn=false
  await step(23,(from,to,msg)=>{
    if(!lostOwn&&!from&&to===1&&msg.includes('\town:')){lostOwn=true;return true}
  })
  assert(lostOwn)
  assert(!history.some(e=>e.msg.includes('\tsheetrestore:')),'a public sheet refresh replayed private notes')
  await all(`
    local r=assert(A.active)
    assert(r.private and r.notes[A.me]==reason(who,2),"missing own private sheet note for "..who)
    for name in pairs(r.notes) do assert(who==1 or name==A.me,"saw another player's note") end
  `)
  const privateReplies=history.filter(e=>e.msg.includes('\town:'))
  assert(privateReplies.length>=39&&privateReplies.length<=78,'unexpected private reply volume '+privateReplies.length)
  await host('A.close() A.db.private=false A.db.requireMSNote=false fire("LOOT_CLOSED") loot,GetLootSlotInfo,GetMasterLootCandidate=origLoot,origInfo,origCandidate')
  await step(5)
  await all('assert(not A.sheets.current() and not A.active)')
  console.log('PASS 1,600 full UTF-8 notes, lost submission + recovery fragments, private restore and public vote,',fragments.length,'whispers in',elapsed+1,'simulated seconds')
  console.log('PASS private ballot note recovery for all 39 authors in',privateReplies.length,'targeted replies')
}

async function changeLeader(version){
  const size=version===16001?40:3
  const peers=[]
  for(let n=1;n<=size;n++)peers.push(await client(n,version,size))
  const [h,u,o]=peers
  const {step,history}=await net(peers)
  const greetings=()=>history.filter(e=>e.msg.startsWith('hello')).map(e=>e.sender)
  const all=lua=>Promise.all(peers.map(c=>c(lua)))
  const officer=await o('return A.me')
  if(size===40 && !process.argv.includes('--lead-only')){
    await sheetBurst(peers,step,history,all)
    await sheetNotes(peers,step,history,all)
    if(process.argv.includes('--sheet-only'))return
  }
  const policy={type:'council',version:1,forever:version===16001,voters:[officer],noSelf:true}
  await h(plan('Original',2))
  await h('A.db.private=true assert(A.import('+quote(quote(policy))+')) fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await step(4)
  await o('assert(A.received and A.active.policy and A.respond("vote",A.unitName("raid2")))')
  await step(3)
  await h('assert(next(A.active.votes))')
  history.length=0
  await all('function promote(n) UnitIsGroupLeader=function(u) return index(u)==n end fire("GROUP_ROSTER_UPDATE") end promote(3)')
  await all('assert(not A.active and not A.received and not A.shared and not A.choice)')
  await h('assert(A.policy and A.policy.noSelf,"same master lost named voters when plan leader changed")')
  await step(7)
  assert.deepEqual(greetings(),[2],'only the new leader should request a refresh')
  await all('assert(A.liveHost() or A.hostRules and A.hostRules.private and A.policy and A.policy.noSelf)')
  await u('assert(A.hostRules and A.hostRules.private and A.policy and A.policy.noSelf,"new leader lost idle policy sync")')
  await h('assert(A.recheckLoot(A.sweep.recheck)) assert(A.open(A.drops[1])) assert(not next(A.active.votes) and not A.canVote(A.active,A.me))')
  await step(4)
  await o('assert(A.active.private and not A.respond("vote",A.me) and A.respond("vote",A.unitName("raid2")))')
  await step(3)
  await h('assert(next(A.active.votes))')
  // Both roles change in one event. Receiving the plan role must not grant a vote.
  history.length=0
  await all('master=3 promote(2)')
  await o('assert(A.checkingRules(),"combined transfer bypassed host verification")')
  let replies=0
  await step(7,(from,to,msg)=>from===0&&to===2&&msg.startsWith('rulesok:')&&++replies<=2)
  assert.equal(replies,3)
  assert.deepEqual(greetings(),[1])
  await all('assert(A.liveHost() or A.hostRules and A.hostRules.private and A.policy and A.policy.noSelf)')
  await o('assert(not A.councilReview and A.policy and A.raidLimits.private and not A.db.private) fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await step(4)
  await u('assert(A.active.private and A.active.policy and not A.canVote(A.active,A.me),"unlisted leader can vote")')
  // When the new leader also hosts loot, everyone can wait. Only the
  // client missing both the update and the probes should need to ask.
  history.length=0
  await all('promote(3)')
  await step(4,(from,to)=>from===2&&to===0)
  await h('assert(not A.hostRules)')
  assert.deepEqual(greetings(),[])
  await step(4,(from,to,msg)=>from===2&&to===0&&msg.startsWith('seen:'))
  assert.deepEqual(greetings(),[0])
  await h('assert(A.hostRules and A.hostRules.private and A.policy and A.policy.noSelf)')
  await all('promote(0) promote(1)')
  await step(4)
  await o('assert(A.policy and A.councilDefaults().private and not A.db.private,"lost rules through missing leader")')
  await o('local prev=UnitGUID UnitGUID=function(u) if index(u)==who then return prev(u) end return "Player-2-"..index(u) end promote(2) assert(not A.policy and not A.raidLimits and not A.active,"rules leaked across full peer turnover")')
  console.log('PASS',version,size,'clients, one leader refresh, lost confirmations, missed rules, fresh ballot, roster boundary')
}
async function replaceLeader(version){
  // The host and an officer stay in the raid. Only the plan leader's
  // character changes, without a change of name, seat or loot method.
  const peers=await Promise.all([1,3].map(i=>client(i,version)))
  const [host,officer]=peers
  const {step}=await net(peers)
  const all=lua=>Promise.all(peers.map(c=>c(lua)))
  await all('UnitIsGroupLeader=function(u) return index(u)==2 end fire("GROUP_ROSTER_UPDATE")')
  const policy={type:'council',version:1,forever:version===16001,voters:[await officer('return A.me')],noSelf:true}
  await host('assert(not A.db.private and A.import('+quote(quote(policy))+')) fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await step(4)
  await all(`
    assert(A.active and A.active.policy and A.active.noSelf)
    local old=UnitGUID
    UnitGUID=function(u) if index(u)==2 then return "Player-2-2" end return old(u) end
    fire("GROUP_ROSTER_UPDATE")
    assert(not A.active and not A.policy,"leader replacement retained the previous ballot or named voters")
  `)
  await host(`
    assert(A.liveHost() and A.councilReview and not A.checkingRules(),"leader replacement bypassed review")
    assert(A.councilDefaults().private and not A.db.private,"review needs raid-only privacy")
    assert(A.recheckLoot(A.sweep.recheck) and A.drops[1])
    assert(not A.open(A.drops[1]),"opened loot before reviewing the new raid")
  `)
  await step(4)
  await officer('assert(A.hostRules and A.hostRules.review and A.hostRules.private and not A.policy and not A.active)')
  await host('assert(A.setCouncil(nil)) assert(A.open(A.drops[1]) and A.active.private and not A.active.policy and not A.db.private)')
  console.log('PASS',version,'leader GUID replacement with surviving peers pauses voting and keeps review private')
}
async function groupLeader(version){
  const peers=await Promise.all([1,2,3].map(i=>client(i,version)))
  const [h,u,o]=peers
  const {step}=await net(peers)
  const all=lua=>Promise.all(peers.map(c=>c(lua)))
  await all('C_PartyInfo.GetLootMethod=function() return 1 end if GetLootMethod then GetLootMethod=function() return "group" end end fire("PARTY_LOOT_METHOD_CHANGED")')
  await h('A.db.private=true A.db.leadersOnly=true A.db.noSelf=true A.publish()')
  await step(4,(from,to)=>from===0&&to===1)
  await u('assert(not A.master and not (A.hostRules and A.hostRules.private))')
  // The game can briefly report no leader. Preserve the old controller
  // through that gap, even if the successor missed all previous settings.
  await all('UnitIsGroupLeader=function() return false end fire("GROUP_ROSTER_UPDATE") assert(not A.controller)')
  await all('UnitIsGroupLeader=function(u) return index(u)==2 end fire("GROUP_ROSTER_UPDATE")')
  await u('assert(A.checkingRules() and A.liveHost())')
  await step(4)
  await u('local r=A.councilDefaults() assert(not A.councilReview and r.private and r.leadersOnly and r.noSelf and not A.db.private)')
  await o('assert(A.hostRules and A.hostRules.private and A.hostRules.leadersOnly and A.hostRules.noSelf)')
  // A departed host cannot confirm. The new leader must review access.
  await all('local old=UnitName UnitName=function(unit) if index(unit)~=2 then return old(unit) end end UnitIsGroupLeader=function(unit) return index(unit)==3 end fire("GROUP_ROSTER_UPDATE")')
  await o('assert(A.liveHost() and A.councilReview and not A.checkingRules() and A.councilDefaults().private,"departed group host reopened public voting")')
  console.log('PASS',version,'group loot leadership gap, lost rules, former host departure')
}
const failures=[]
for(const version of [16001,20505,20506]){
  try{
    await changeLeader(version)
    if(process.argv.includes('--sheet-only'))break
    await replaceLeader(version)
    await groupLeader(version)
    if(!process.argv.includes('--lead-only')){
      await missedCouncil(version);await staleCouncil(version);await handoff(version);await stress(version)
    }
  }
  catch(e){failures.push(e.message)}
  finally{for(const vm of opened.splice(0))vm.global.close()}
}
assert.deepEqual(failures,[])
if(!process.argv.includes('--lead-only')&&!process.argv.includes('--sheet-only'))console.log('PASS Same-leader master churn, one targeted repair, zoning, budget, late join and authority before roster notification')
