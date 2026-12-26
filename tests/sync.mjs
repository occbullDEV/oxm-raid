// Real TOC and isolated Lua states. Wall-clock time never drives the network.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync as file} from 'node:fs'
import assert from 'node:assert/strict'
import {createHash} from 'node:crypto'
const read=f=>file(f,'utf8')
const scripts=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const opened=[]
const quote=JSON.stringify
async function client(who,version=16001,setup=''){
  const vm=await Lua.create()
  opened.push(vm)
  const run=s=>vm.doString(s)
  await run('A={} who='+who+' version='+version+'\n'+read('tests/wow.lua'))
  for(const f of scripts){
    vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
    await run('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
  }
  await run(setup+'\n'+
    'print=function() end\n'+
    'function drain(t) advance(t) local data=table.concat(out,"\\n") out={} return data end\n'+
    'function relay(from,msg,ch) fire("CHAT_MSG_ADDON",A.prefix,msg,ch or "RAID",from) end\n'+
    'fire("PLAYER_LOGIN") drain(2)')
  return run
}
function plan(title,count=65,extra={}) {
  const slots=Array.from({length:count},(_,i)=>({player:"Mira Stone",label:'Seat '+i,notes:'Path '+i**5}))
  const data={version:3,...extra,assignments:[{bossName:title,sections:[{title:'Interrupt',slots}]}]}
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
        assert(Buffer.byteLength(msg)+9<=255,msg)
        history.push({sender,msg})
        const [target,payload]=msg.includes('\t')?msg.split('\t'):['',msg]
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
// An accepted action cannot be resurrected by an old packet after the
// sender leaves and rejoins. A genuinely newer click must still work.
async function replayAfterRejoin(){
  const h=await client(1),u=await client(2)
  const {step,history}=await net([h,u])
  await h('fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await step(3)
  await u('assert(A.respond("note","Private previous note"))')
  await step(3)
  const note=history.find(f=>f.sender===1&&f.msg.startsWith('note:')).msg
  await h('assert(A.active.notes["Mira Stone"]) names[2]={"Another","Player"} fire("GROUP_ROSTER_UPDATE") assert(not A.active.notes["Mira Stone"])')
  await h('names[2]={"Mira","Stone"} fire("GROUP_ROSTER_UPDATE") relay("Mira Stone",'+quote(note)+')')
  assert.equal(await h('return A.active.notes["Mira Stone"] or ""'),'','departed sender replayed')
  await step(2)
  await u('assert(A.respond("note","Fresh"))')
  await step(4)
  await h('assert(A.active.notes["Mira Stone"]=="Fresh")')
  await h('local id=A.active.id local old=UnitGUID names[2]=nil fire("GROUP_ROSTER_UPDATE") names[2]={"Mira","Stone"} UnitGUID=function(u) if index(u)==2 then return "Player-1-888" end return old(u) end fire("GROUP_ROSTER_UPDATE") assert(A.active.id~=id and not A.active.notes["Mira Stone"],"replacement after departure reused the previous wire ID")')
  console.log('PASS Rejoin rejects old receipt sequence, accepts fresh clicks and isolates a different returning character')
}
async function receiptBlackout(){
  const h=await client(1),u=await client(2)
  const {step,history}=await net([h,u])
  await h('fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await step(13)
  await u('assert(A.respond("reply","OS"))')
  history.length=0
  await step(13,(sender,to)=>sender===0 && to===1)
  await h('assert(A.active.replies["Mira Stone"]=="OS")')
  const delivered=await h('return A.active.receipts["Mira Stone"].reply')
  await step(12)
  assert.equal(await u('return A.active.replies["Mira Stone"] or ""'),'OS','no recovery after loss of both probes')
  assert.equal(await u('return A.active.receipts["Mira Stone"].reply'),delivered)
  assert.equal(history.filter(f=>f.msg.startsWith('reply:')).length,4)
  console.log('PASS Fourth action retry restores missing snapshot after 13-second one-way blackout')
}
async function routeIsolation(){
  const h=await client(1),u=await client(2)
  const {step}=await net([h,u])
  await h('fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await step(3)
  await u('C_ChatInfo.InChatMessagingLockdown=function() return true end assert(A.respond("note","Old group only"))')
  await h('assert(A.action(A.me,A.active.id,"note","Old group only"))')
  for(const c of [u,h]){
    await c('C_ChatInfo.InChatMessagingLockdown=nil IsInGroup=function() return true end C_ChatInfo.SendAddonMessage=function(_,msg,ch) assert(ch=="INSTANCE_CHAT") out[#out+1]=msg end')
    const crossed=await tick(c,2)
    assert(!crossed.some(msg=>/^(round|note|reply|vote|plan):/.test(msg)),'sensitive queue crossed group channels')
    await c('fire("GROUP_ROSTER_UPDATE") assert(not A.active)')
  }
  console.log('PASS Delayed raider notes and host rounds stay off a newly selected instance channel')
}
// Only the host sees the demotion. Hold an unacknowledged vote until
// after promotion, then allow retries and fresh user actions through.
async function restoredOfficer(version,privateVote){
  const realm=version===16001?'':'names[3][2]="" '
  const h=await client(1,version,realm),o=await client(3,version,realm)
  const {step,history}=await net([h,o])
  await h('A.db.private='+privateVote+' fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await step(3)
  for(const c of [h,o]) await c('candidate=A.unitName("raid2") officer=A.unitName("raid3") old=A.active.id assistant=UnitIsGroupAssistant')
  await o('assert(A.respond("vote",candidate)) assert(A.respond("note","Keep")) assert(A.respond("reply","OS"))')
  await h('assert(A.respond("vote",candidate)) A.choice=officer')
  await step(4)
  await o('assert(not A.pendingVote() and A.active.votes[A.me]==candidate)')
  await h(`
    local r,guid=A.active,UnitGUID
    assert(A.count(r,candidate)==2)
    -- Both votes depend on the target. Only one depends on the assistant.
    -- Restore each GUID without sending another ballot.
    for seat,expected in pairs({[2]=0,[3]=1}) do
      UnitGUID=function(u) if index(u)~=seat then return guid(u) end end
      fire("GROUP_ROSTER_UPDATE")
      assert(A.active==r and r.votes[A.me]==candidate and r.votes[officer]==candidate,
        "temporary missing GUID erased a confirmed vote at seat "..seat)
      assert(A.count(r,candidate)==expected,"counted an unverifiable ballot at seat "..seat)
      UnitGUID=guid
      fire("GROUP_ROSTER_UPDATE")
      assert(A.active==r and A.count(r,candidate)==2,"confirmed vote did not recover at seat "..seat)
    end
  `)
  history.length=0
  await o('assert(A.respond("vote",A.leader))')
  await step(.5,(sender,to,msg)=>sender===1 && msg.split('\t').pop().startsWith('vote:'))
  const delayed=history.find(f=>f.sender===1 && f.msg.split('\t').pop().startsWith('vote:')).msg.split('\t').pop()
  await h('UnitIsGroupAssistant=function() return false end fire("GROUP_ROSTER_UPDATE") UnitIsGroupAssistant=assistant fire("GROUP_ROSTER_UPDATE")')
  await h('relay(officer,'+quote(delayed)+','+quote(privateVote?'WHISPER':'RAID')+') assert(not A.active.votes[officer],"unseen vote came back after repromotion")')
  await step(6)
  await h('local r=A.active assert(not r.votes[officer] and r.id==old and A.choice==officer and r.notes[officer]=="Keep" and r.replies[officer]=="OS" and r.votes[A.me]==candidate)')
  await o('assert(not A.active.votes[A.me] and A.respond("vote",candidate))')
  await step(4)
  await h('assert(A.count(A.active,candidate)==2)')
  console.log('PASS',version,privateVote?'private':'public','missing voter and candidate GUIDs suspend counting, demotion clears the ballot and rejects delayed votes')
}
// The game may recycle a display name between roster notifications. Simulate
// the same seat and roles with a different GUID, including a delayed packet.
async function recycledSeat(version,privateVote){
  const realm=version===16001?'':'names[3][2]="" '
  const h=await client(1,version,realm), o=await client(3,version,realm)
  const {step,history}=await net([h,o])
  await h('A.db.private='+privateVote+' fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await step(3)
  const setup='candidate=A.unitName("raid2") officer=A.unitName("raid3") old=A.active.id orig=UnitGUID function replace(i) UnitGUID=function(u) return index(u)==i and "Player-1-777" or orig(u) end end'
  for(const c of [h,o]) await c(setup)
  await o('assert(A.respond("vote",candidate)) assert(A.respond("note","Before turnover")) assert(A.respond("reply","OS"))')
  await h('assert(A.respond("vote",candidate)) A.choice=officer')
  await step(4)
  await h('assert(A.active.notes[officer] and A.count(A.active,candidate)==2) snapshot=A.reviewDecision(A.active,candidate) replace(3)')
  const delayed=history.filter(f=>f.sender===1 && /^(note|reply|vote):/.test(f.msg.split('\t').pop()))
  assert(delayed.length>=3)
  await h('fire("GROUP_ROSTER_UPDATE") local r=assert(A.active) assert(not r.notes[officer] and not r.gear[officer] and not r.replies[officer] and not r.votes[officer],"replacement inherited council data") assert(not A.choice and not r.receipts[officer] and r.votes[A.me]==candidate and A.reviewChange(snapshot))')
  for(const f of delayed) await h('relay(officer,'+quote(f.msg.split('\t').pop())+','+quote(privateVote?'WHISPER':'RAID')+')')
  await h('local r=A.active assert(not r.replies[officer] and not r.notes[officer] and not r.votes[officer] and r.id~=old)')
  const fresh=await client(3,version,realm+setup.replace('old=A.active.id','')+' replace(3)')
  const after=await net([h,fresh])
  await fresh('A.request()')
  await after.step(5)
  await fresh('assert(A.active and not A.active.notes[A.me] and A.respond("vote",A.unitName("raid2")))')
  await after.step(3)
  await h('assert(A.count(A.active,candidate)==2) local g=UnitGUID UnitGUID=function(u) if index(u)==2 then return "Player-1-888" end return g(u) end fire("GROUP_ROSTER_UPDATE") assert(not next(A.active.votes),"votes followed a new candidate")')
  await h('assert(A.respond("vote",candidate)) local g=UnitGUID UnitGUID=function(u) if index(u)~=3 then return g(u) end end fire("GROUP_ROSTER_UPDATE") UnitGUID=g fire("GROUP_ROSTER_UPDATE") assert(A.active.votes[A.me]==candidate)')
  console.log('PASS',version,privateVote?'private':'public','replacement voter and candidate, delayed actions, fresh vote, transient unknown GUID')
}
async function switchSplit(){
  const h=await client(1),u=await client(2),o=await client(3)
  const {step}=await net([h,u,o])
  const send=async (tag,count)=>{
    await h(plan("Keeper "+count,count,{addon:1,scope:'raid',splitScope:tag.repeat(64)}))
    await step(4)
  }
  await send('4',3)
  for(const c of [h,u,o])await c('C_PartyInfo.GetLootMethod=function() return 2,nil,3 end fire("PARTY_LOOT_METHOD_CHANGED")')
  await step(2)
  const loot=quote('{"groups":{"1":"Practice"},"wishlists":{"18832":["Mira Stone|1|1|1"]}}')
  await o('candidate="Mira Stone" assert(A.import('+loot+')) assert(A.freshPriorities() and A.personal.allow(A.db.loot,A.councilRoster()))')
  await o('fire("LOOT_OPENED",false) assert(A.open(A.drops[1])) assert(A.active.tiers[candidate].saved) assert(A.action(candidate,A.active.id,"reply","MS")) before=A.active.tiers')
  await send('4',4)
  await u('A.personal.request(1,0)')
  await step(2)
  await u('assert(A.personal.view and A.personal.view.total==1)')
  await o('assert(A.received.pages[1].title=="Keeper 4" and A.freshPriorities() and A.active.tiers==before)')
  await o('review=A.reviewDecision(A.active,candidate)')
  await send('5',5)
  await u('assert(not A.personal.view)')
  await o('assert(A.reviewChange(review)=="Priorities or roster changed.")')
  await o('assert(A.received.splitScope==string.rep("5",64)) assert(not A.freshPriorities(),"previous split still eligible")')
  await o('assert(A.db.stale and A.db.loot.splitChanged and not A.personal.sharing()) assert(A.active.stale and A.active.tiers~=before and not A.active.preassigned and not next(A.active.tiers))')
  await o('assert(A.import('+loot+')) assert(A.freshPriorities() and A.active.splitIssue and not next(A.active.tiers))')
  await o('assert(A.personal.allow(A.db.loot,A.councilRoster()))')
  await u('A.received=nil A.personal.request(1,0)')
  await step(2)
  await u('assert(not A.personal.view and A.personal.error:find("different raid group"))')
  await o('A.close() fire("LOOT_CLOSED") fire("LOOT_OPENED",false) assert(A.open(A.drops[1])) assert(A.active.tiers[candidate].saved and not A.active.splitIssue)')
  console.log('PASS Leader split change revokes claims on delegated host, same-split revisions keep live picks')
}
async function recycledAuthority(){
  const h=await client(1),u=await client(2),o=await client(3)
  const {step}=await net([h,u,o])
  const splitScope='4'.repeat(64)
  await h(plan("Keeper",3,{addon:1,scope:'raid',splitScope}))
  await step(4)
  for(const c of [h,u,o])await c('C_PartyInfo.GetLootMethod=function() return 2,nil,3 end fire("PARTY_LOOT_METHOD_CHANGED")')
  await o('assert(A.councilReview and A.councilReview.checking)')
  await step(2)
  await o('assert(not A.councilReview)')
  await o('assert(A.received and A.received.splitScope==string.rep("4",64))')
  await o('fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await o('assert(A.drop.splitScope==A.received.splitScope)')
  await step(4)
  await u('assert(A.active and A.received) old=UnitGUID function swap(i) UnitGUID=function(u) if index(u)==i then return "Player-1-888" end return old(u) end end swap(3) assert(not A.liveController(A.controller) and not A.respond("note","stale")) fire("GROUP_ROSTER_UPDATE") assert(not A.active and A.received.pages[1].title=="Keeper")')
  await o('A.close() assert(A.open(A.drops[2]))')
  await step(4)
  await u('assert(A.active) local master=UnitGUID UnitGUID=function(u) if index(u)==1 then return "Player-1-999" end return master(u) end assert(not A.liveController(A.controller) and not A.liveOfficer(A.leader)) fire("GROUP_ROSTER_UPDATE") assert(not A.active and not A.received and not A.receivedPin)')
  console.log('PASS Leader replacement drops received plan, master looter replacement keeps the same leader plan')
}
async function replaceGroup(){
  const h=await client(1)
  await h('fire("LOOT_OPENED",false) assert(A.open(A.drops[1])) drain(4) names[2]={"New","Bard"} names[3]={"New","Mage"} fire("GROUP_ROSTER_UPDATE") relay("New Bard","hello")')
  const peer=await client(2,16001,'names[2]={"New","Bard"} names[3]={"New","Mage"}')
  for(const msg of await tick(h,4))await peer('relay("Mira Vale",'+quote(msg)+')')
  assert.equal(await peer('return A.active~=nil'),false,'new members received previous raid decision')
  await h('assert(not A.active and A.open(A.drops[2]))')
  assert((await tick(h,3)).some(msg=>msg.startsWith('round:')))
  await h('candidate="New Bard" local d=A.drop assert(A.give(candidate,false,"MS")) names[2]={"Next","Two"} names[3]={"Next","Three"} fire("GROUP_ROSTER_UPDATE") assert(not A.active and A.pending and A.pending.d==d) fire("LOOT_SLOT_CLEARED",2) assert(not A.pending and A.db.held[d.id].award.player=="New Bard" and #A.db.history==0)')
  console.log('PASS Entire roster turnover with unchanged leader clears stale rounds and allows fresh loot')
}
async function missedReload(){
  const h=await client(1),u=await client(2),o=await client(3)
  await h(plan("Live",3))
  const first=await net([h,u,o])
  await first.step(14)
  await h('assert(A.acks["Mira Stone"]) fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await first.step(14)
  const fresh=await client(2)
  await fresh('fire("PLAYER_ENTERING_WORLD",false,true)')
  const joined=await net([h,fresh,o])
  await joined.step(1,sender=>sender===1)
  await joined.step(11)
  await fresh('assert(A.active and A.received and A.received.pages[1].title=="Live","lost hello after UI reload left a seated member unsynchronized")')
  await h('assert(A.acks["Mira Stone"])')
  console.log('PASS Existing seat recovers plan and round when reload hello is lost after all probes')
}
async function missedLogin(version,split,staggered=false){
  const setup=(version===16001?'':'names[3][2]="" ')+(split?'function GetLootMethod() return "master",nil,3 end C_PartyInfo.GetLootMethod=function() return 2,nil,3 end':'')
  const h=await client(1,version,setup),u=await client(2,version,setup),o=await client(3,version,setup)
  const host=split?o:h
  await h(plan("Live",3))
  const first=await net([h,u,o])
  await first.step(14)
  await h('assert(A.acks[A.unitName("raid2")])')
  await host(`
    assert(A.host())
    A.db.private=true A.db.noSelf=true
    assert(A.shareAwards(A.awardAudience(),true))
    A.shareDelivery(A.trackDecision({player=A.unitName("raid2"),response="MS",note="hidden"}),18832)
    fire("LOOT_OPENED",false) assert(A.open(A.drops[1])) old=A.active
  `)
  await first.step(14)
  await u('assert(A.respond("reply","MS"))')
  await first.step(4)
  await host('assert(A.respond("vote",A.unitName("raid2")))')
  await first.step(14)
  // Split leadership also exercises a second player returning while the
  // award feed is throttled. The new client misses the first marker.
  if(staggered){
    await u('A.request()')
    await first.step(1)
  }
  // Neither authority sees a roster event. The LOGIN greeting went nowhere
  // in client(), and outside the staggered case world entry also drops.
  const fresh=await client(2,version,setup)
  await fresh('fire("PLAYER_ENTERING_WORLD",true,false)')
  const joined=await net([h,fresh,o])
  await joined.step(1,sender=>!staggered && sender===1)
  await joined.step(15)
  await fresh(`
    assert(A.received and A.received.pages[1].title=="Live","lost plan on login")
    assert(A.active and A.active.noSelf and A.active.private and A.active.replies[A.me]=="MS","lost round on login")
    assert(not next(A.active.votes) and #A.db.history==0,"private vote or local history leaked")
    assert(A.raidAwards and #A.raidAwards.rows==1 and not A.raidAwards.rows[1].note,"lost or unredacted award on login")
  `)
  await host('assert(A.active==old and old.votes[A.me]==A.unitName("raid2") and not A.pending)')
  await h('assert(A.acks[A.unitName("raid2")])')
  assert.equal(joined.history.filter(f=>f.sender===1 && f.msg.startsWith('hello')).length,staggered?1:2)
  assert.equal(joined.history.filter(f=>f.msg.startsWith('ledger:')).length,1)
  console.log('PASS '+version+' '+(staggered?'staggered logins':'lost login greeting')+', '+(split?'split':'single')+' authority, private vote and shared award')
}
async function strayRound(){
  const h=await client(1),u=await client(2),o=await client(3)
  await h(plan("Live",3))
  const wire=await net([h,u,o])
  await wire.step(15)
  await h('assert(A.acks[A.unitName("raid2")]) A.publish()')
  await wire.step(2)
  const fresh=await client(2)
  await fresh('fire("PLAYER_ENTERING_WORLD",true,false)')
  const joined=await net([h,fresh,o])
  await joined.step(1,sender=>sender===1)
  await joined.step(13)
  await fresh('assert(A.received and A.received.pages[1].title=="Live")')
  assert(joined.history.some(f=>f.sender===1 && f.msg==='hello:0'))
  assert.equal(new Set(joined.history.filter(f=>f.msg.startsWith('round:')).map(f=>f.msg.split(':')[1])).size,1)
  console.log('PASS Unrelated loot beacon cannot suppress plan recovery or trigger a new round revision')
}
async function partialLogin(){
  const setup='C_PartyInfo.GetLootMethod=function() return 2,nil,3 end'
  const lead=await client(1,16001,setup),member=await client(2,16001,setup),host=await client(3,16001,setup)
  await lead(plan("Partial"))
  await member('fire("PLAYER_ENTERING_WORLD",true,false)')
  const wire=await net([lead,member,host])
  // Host misses world entry. Leave a gap in the plan long enough for the
  // login retry to overlap repairs, but never drop the first chunk.
  await wire.step(4,(from,to,msg)=>to===2&&from===1 || to===1&&/^plan:\d+:2:/.test(msg))
  await wire.step(15)
  await member('assert(A.received and A.received.pages[1].title=="Partial")')
  const requests=wire.history.filter(f=>f.sender===1 && f.msg.startsWith('hello'))
  assert.equal(requests.length,2)
  assert.equal(requests[1].msg,'hello:'+await lead('return tostring(A.shared.rev)'))
  assert.equal(wire.history.filter(f=>/^plan:\d+:1:/.test(f.msg)).length,1)
  console.log('PASS Host retry preserves the partial plan and avoids a second full transfer')
}
async function edgeCases(){
  const failures=[]
  for(const test of [replayAfterRejoin,receiptBlackout,routeIsolation,replaceGroup,missedReload]){
    try{ await test() }catch(error){ failures.push(test.name+' '+error.message) }
  }
  assert.deepEqual(failures,[])
}
async function manualPlanReview(){
  const h=await client(1),u=await client(2),o=await client(3)
  const {step,history}=await net([h,u,o])
  const requests=()=>history.filter(f=>f.sender===1&&f.msg.startsWith('Mira Vale\treview:'))
  const inject=(peer,sender,msg,ch='WHISPER')=>peer('relay('+[sender,msg,ch].map(quote).join(',')+')')
  const empty='assert(not next(A.shared.reviewed or {}))'
  await u('assert(not A.planReviewState() and not A.confirmPlanReview(1))')
  await h(plan('Review',12))
  const rev=await h('assert(not A.planReviewState() and not A.confirmPlanReview(A.shared.rev)) return A.shared.rev')
  const missAck=(from,to,msg)=>from===1&&to===0&&msg.startsWith('ack:')
  await step(8,missAck)
  assert.equal(requests().length,0)
  await h(empty+' assert(not A.acks["Mira Stone"] and A.acks["Kato Dawn"])')
  await u(`
    local state,rev=A.planReviewState()
    assert(state=="ready" and rev==${rev} and not A.confirmPlanReview(rev-1))
    assert(A.confirmPlanReview(rev) and A.planReviewState()=="sending")
    assert(not A.confirmPlanReview(rev))
  `)
  await step(1,missAck)
  assert.equal(requests().length,1)
  const request=requests()[0].msg.split('\t')[1]
  assert.match(request,/^review:\d+:\d{12}:Player-1-2$/)
  await h(empty+' assert(not A.acks["Mira Stone"],"review substituted for delivery")')
  await inject(h,'Mira Stone','ack:'+rev,'RAID')
  await inject(h,'Mira Stone',request,'RAID')
  await inject(h,'Kato Dawn',request)
  await inject(h,'Mira Stone',request.replace('Player-1-2','Player-1-999'))
  await h(empty+' assert(A.acks["Mira Stone"])')

  // The host got the retry. Only the matching private receipt may finish
  // this attempt on the sender, even if a different officer knows the plan.
  await step(4,(_,__,msg)=>msg.includes('\treviewed:'))
  await h('assert(A.shared.reviewed["Mira Stone"] and not A.shared.reviewed["Kato Dawn"])')
  const receipt=history.find(f=>f.sender===0&&f.msg.startsWith('Mira Stone\treviewed:')).msg.split('\t')[1]
  assert.equal(receipt,'reviewed:'+rev+':'+request.split(':')[2])
  await inject(u,'Kato Dawn',receipt)
  await inject(u,'Mira Vale',receipt,'RAID')
  await inject(u,'Mira Vale',receipt.replace(/\d$/,d=>d==='0'?'1':'0'))
  await u('assert(A.planReviewState()=="sending")')
  await step(5)
  assert.equal(requests().length,3)
  await u('assert(A.planReviewState()=="reviewed" and not A.confirmPlanReview('+rev+'))')
  await o('assert(A.planReviewState()=="ready")')

  // Even identical content needs a fresh review after an explicit push.
  await h('assert(A.push()) '+empty)
  const next=await h('return A.shared.rev')
  assert.notEqual(next,rev)
  await step(1,(from,to,msg)=>from===0&&to===1&&/^plan:\d+:2:/.test(msg))
  await u('assert(A.received and not A.planReviewState() and not A.confirmPlanReview('+rev+'),"partial update left previous review enabled")')
  await step(8)
  await inject(h,'Mira Stone',request)
  await h(empty+' assert(A.acks["Mira Stone"])')
  history.length=0
  await u('assert(A.planReviewState()=="ready" and not A.confirmPlanReview('+rev+') and A.confirmPlanReview('+next+'))')
  await inject(u,'Mira Vale',receipt)
  await u('assert(A.planReviewState()=="sending")')
  await step(15,(_,__,msg)=>msg.includes('\treview:'))
  assert.equal(requests().length,3,'review retry budget')
  await h(empty)
  await u('assert(A.planReviewState()=="ready" and A.confirmPlanReview('+next+'))')
  await step(4)
  await u('assert(A.planReviewState()=="reviewed")')
  await h('assert(A.shared.reviewed["Mira Stone"]) relay("Mira Stone","hello") '+empty+' assert(not A.acks["Mira Stone"])')
  await h('assert(A.acks["Kato Dawn"])')
  // A queued click cannot transfer to a new publisher after promotion.
  history.length=0
  await o('C_ChatInfo.InChatMessagingLockdown=function() return true end assert(A.confirmPlanReview('+next+'))')
  await step(.5)
  for(const c of [h,u,o])await c('UnitIsGroupLeader=function(unit) return index(unit)==3 end fire("GROUP_ROSTER_UPDATE") C_ChatInfo.InChatMessagingLockdown=nil assert(not A.planReviewState())')
  await step(15)
  assert(!history.some(f=>f.msg.includes('\treview:')),'queued review crossed leadership change')
  console.log('PASS Manual plan review needs delivery, live identity and matching private receipt, retries expire and revisions reset')
}
async function loss(){
  const h=await client(1),u=await client(2),o=await client(3)
  const {step,history}=await net([h,u,o])
  await h(plan("Garr"))
  const rev=await h('return A.shared.rev')
  const n=await h('return A.shared.n')
  assert(n>2)
  let missing=true,ack=true
  await step(18,(sender,to,msg)=>{
    if(to===1 && missing && msg.startsWith('plan:'+rev+':2:')){missing=false;return true}
    if(sender===1 && to===0 && ack && msg.startsWith("ack:")){ack=false;return true}
    return false
  })
  for(const c of [u,o])await c('assert(A.received.pages[1].title=="Garr" and A.received.seats==65)')
  await h('assert(A.acks["Mira Stone"] and A.acks["Kato Dawn"])')
  const plans=history.filter(f=>f.msg.startsWith('plan:'))
  assert.equal(plans.length,n+1)
  assert(history.some(f=>f.msg==='need:plan:'+rev+':2'))
  await h(plan("Updated",1))
  await step(2,()=>true)
  await u('assert(A.received.pages[1].title=="Garr")')
  await step(12)
  await u('assert(A.received.pages[1].title=="Updated")')
  for(const {msg} of plans.toReversed())await u('relay("Mira Vale",'+quote(msg)+')')
  await u('assert(A.received.pages[1].title=="Updated")')
  console.log('PASS Lost middle packet recovered with one of '+n+' chunks, lost acknowledgement, wholly lost snapshot, stale replay')
  await h('fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await step(2)
  await u('assert(A.respond("reply","OS"))')
  const old=(await tick(u))[0]
  await u('assert(A.respond("reply","BIS")) assert(A.respond("note","My upgrade: |t Éclair"))')
  await o('assert(A.respond("vote","Mira Stone"))')
  const lost=new Set(["reply","note","vote"])
  await step(6,(sender,to,msg)=>to===0 && lost.delete(msg.split(':')[0]))
  assert.equal(lost.size,0)
  await h('relay("Mira Stone",'+quote(old)+')')
  await step(4)
  for(const c of [h,u,o]) await c('local r=A.active assert(r.replies["Mira Stone"]=="BIS" and r.notes["Mira Stone"]=="My upgrade: t Éclair" and r.gear["Mira Stone"]=="17075,17103" and A.count(r,"Mira Stone")==1)')
  const replies=history.filter(f=>f.msg.startsWith("reply:")).length
  await step(15)
  assert.equal(history.filter(f=>f.msg.startsWith("reply:")).length,replies)
  await h('UnitIsGroupAssistant=function() return false end fire("GROUP_ROSTER_UPDATE") assert(not next(A.active.votes))')
  await h('names[2]={"Another","Player"} fire("GROUP_ROSTER_UPDATE") assert(not A.acks["Mira Stone"] and not A.active.notes["Mira Stone"])')
  await h('A.close()')
  await step(3,()=>true)
  await step(9)
  await u('assert(not A.active)')
  console.log('PASS Lost note, reply and vote, out-of-order action, receipt retry cancellation, demotion, departure, dropped close')
}
async function authority(){
  const h=await client(1),u=await client(2)
  await h(plan("Leader"))
  const messages=await tick(h,18)
  for(const msg of messages) {
    await u('relay("Unknown",'+quote(msg)+') relay("Kato Dawn",'+quote(msg)+') relay("Mira Vale",'+quote(msg)+',"PARTY")')
  }
  await u('assert(not A.received)')
  await u('relay("Mira Vale",'+quote(messages[0])+') UnitIsGroupLeader=function(u) return index(u)==3 end fire("GROUP_ROSTER_UPDATE")')
  for(const msg of messages)await u('relay("Mira Vale",'+quote(msg)+')')
  await u('assert(not A.received)')
  await h('assert(A.push()) drain(.01) UnitIsGroupLeader=function(u) return index(u)==3 end fire("GROUP_ROSTER_UPDATE")')
  assert(!(await tick(h,15)).some(s=>s.startsWith('plan:') || s.startsWith('seen:plan:')))
  await u('UnitIsGroupLeader=function(u) return index(u)==1 end fire("GROUP_ROSTER_UPDATE")')
  for(const msg of messages)await u('relay("Mira Vale",'+quote(msg)+')')
  await u('assert(not A.received)')
  await h('UnitIsGroupLeader=function(u) return index(u)==1 end fire("GROUP_ROSTER_UPDATE") assert(A.push())')
  for(const msg of await tick(h,18))await u('relay("Mira Vale",'+quote(msg)+')')
  await u('assert(A.received.pages[1].title=="Leader")')
  await u('function forged(k,v,n) local s=A.zip:EncodeForPrint(A.zip:CompressZlib(A.json.encode(v))) assert(#s<=195) relay("Mira Vale",k..":"..n..":1:1:"..s) end')
  await u('forged("plan",{pages={{rows={},maps={{points={{x=-2,y=1}}}}}},seats=1},1800000005000) forged("round",{host="Mira Vale",item=2,id="bad",gear={},replies={},votes={},tiers={},notes={},scores={A=201},source="Master"},1800000005001) assert(not A.active and A.received.pages[1].title=="Leader")')
  await u('relay("Mira Vale","plan:1800000005001:0:1:aaa") relay("Mira Vale","plan:1800000005001:1:501:aaa") relay("Mira Vale","plan:1800000005001:1:1:abc") assert(A.received.pages[1].title=="Leader")')
  await u(`local v={host="Mira Vale",item=2,id="a",gear={},replies={},votes={},tiers={},notes={},scores={},source="Master"}
    for i,bad in ipairs({0,-1,1.5,1000,"2"}) do
      v.lootSlot=bad forged("round",v,1800000005010+i) assert(not A.active)
    end
    v.source="Bag" v.lootSlot=1 forged("round",v,1800000005016) assert(not A.active)
    v.source="Master" v.lootSlot=nil forged("round",v,1800000005017) assert(A.active and not A.active.lootSlot)
    v.id="b" v.lootSlot=1 forged("round",v,1800000005018) assert(A.active.lootSlot==1)
    v.lootSlot=2 forged("round",v,1800000005019) assert(A.active.lootSlot==1)
    v.lootSlot=1 v.item=3 forged("round",v,1800000005020) assert(A.active.item==2)
    v.item=2 v.id="c" v.viewId="b" v.lootSlot=2 forged("round",v,1800000005021) assert(A.active.lootSlot==1)
    v.viewId=nil v.id="d" forged("round",v,1800000005022) assert(A.active.lootSlot==2)`)
  console.log('PASS Legacy hosts, invalid loot slots, copy identity on updates and distinct duplicate drops')
  console.log('PASS Wrong channel, nonleader, authority loss mid-stream, malformed geometry, invalid round, corrupt zlib and bad chunk bounds')
}
async function restrictedRoll(version){
  const h=await client(1,version),p=await client(2,version),out=await client(3,version)
  const peers=[h,p,out],{step}=await net(peers)
  await h(`local encode=A.json.encode
    A.json.encode=function(v)
      if type(v)=="table" and v.rollScope then
        assert(not v.rollGuids and not v.rollDrop and not next(v.tiers) and not v.eligible)
        assert(not v.rolling and not v.runoff and not v.rollEnd)
        wire=encode(v)
        return wire
      end
      return encode(v)
    end
    candidate=A.unitName("raid2")
    fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))
    A.active.tiers[candidate]={tier=1}
    assert(A.startRolls(A.active,"slot"))`)
  await step(4)
  await p('assert(A.active.rolling and A.rollAllowed(A.active,A.me)) A.tieRoll() assert(simulatedRoll)')
  await out('assert(A.active.rolling and not A.rollAllowed(A.active,A.me)) A.tieRoll() assert(not simulatedRoll)')
  await h('for n in pairs(A.units) do fire("CHAT_MSG_SYSTEM",n.." rolls 92 (1-100)") end')
  await step(30)
  for(const c of peers)await c('local high,n=A.rollTop(A.active) assert(not A.active.rolling and high==92 and n==2)')
  await h('assert(A.startRolls())')
  await step(4)
  for(const c of peers)await c('local r=A.active assert(r.rolling and r.rollScope=="slot" and r.rollNo==2 and r.finalists[r.host] and not r.finalists[A.unitName("raid3")])')
  const snapshot=await h('return wire')
  await out(`local old=A.active
    local function invalid(change)
      local r=A.json.decode(${quote(snapshot)})
      change(r)
      local s=A.zip:EncodeForPrint(A.zip:CompressZlib(A.json.encode(r)))
      local total=math.ceil(#s/195)
      for i=1,total do
        relay(old.host,"round:9999999999998:"..i..":"..total..":"..s:sub((i-1)*195+1,i*195))
      end
      assert(A.active==old)
    end
    invalid(function(r) r.rollScope="main" end)
    invalid(function(r) r.rollScope="reserve" end)
    invalid(function(r) r.rollSelected=true end)
    invalid(function(r) r.rollSelected="picked" end)
    invalid(function(r) r.rollSeconds=35 end)
    invalid(function(r) r.rollSeconds=20 r.scopedEnd=GetServerTime()+20 end)
    invalid(function(r) r.rollSeats=nil end)
    invalid(function(r) r.rollSeats[r.host]=1 end)
    invalid(function(r) r.rollSeats[A.me]=true end)
    invalid(function(r) r.rollSeats[r.host]=nil end)
    invalid(function(r) r.runoff=true end)
    invalid(function(r) r.rollScope,r.rollSeats,r.scopedEnd=nil,nil,nil end)`)
  await h('names[2]={"Jun",""} fire("GROUP_ROSTER_UPDATE")')
  await step(4)
  for(const c of [p,out])await c('local r=A.active local n=A.unitName("raid2") assert(r.rolling and not r.rollSeats[n] and not r.finalists[n] and not r.rollPast[n])')
  console.log('PASS '+version+' scoped roll, legacy flags, local admission, runoff, malformed updates and departure')
  for(const c of peers)await c('GetServerTime=function() return time()+math.floor(GetTime()) end')
  await h(`A.close()
    local rows={{name=A.me,origin="SR",tier=1,note="private note"}}
    A.db.loot={items={["18832"]=rows},hard={},count=1,kind="Reserves"}
    A.sweepImport=A.db.loot
    assert(A.open(A.drops[1]))
    assert(A.startRolls(A.active,"reserve",nil,20))`)
  await step(6,(from,to)=>from===0 && to===2)
  await h(`local v=A.json.decode(wire)
    assert(v.rollScope=="slot" and v.rollSelected and v.rollSeconds==20 and v.rollSeats[A.me])
    assert(not wire:find("reserve") and not wire:find("private note") and v.rollSeats[A.me]==true)
    A.publish(true)`)
  await step(4)
  for(const c of [p,out])await c(`local r=A.active
    assert(r.rolling and r.rollScope=="picked" and r.rollSeconds==20 and r.rollSeats[r.host])
    assert(math.abs(r.rollClock.deadline-GetTime()-10)<1.1)`)
  await h(`A.close() fire("LOOT_CLOSED")
    bag[1]="private-copy" assert(A.fromBag(0,1))
    local _,d=next(A.db.held)
    assert(A.open(d))
    local seats=A.rollPreview(A.active,"picked",{[A.me]=A.guid})
    assert(A.startRolls(A.active,"picked",seats,10))`)
  await step(4)
  await h(`local v=A.json.decode(wire)
    assert(v.rollScope=="main" and v.rollSelected and v.rollSeconds==10 and v.rollSeats[A.me])
    assert(not wire:find("private%-copy") and not v.rollBagGuid and v.rollSeats[A.me]==true)`)
  for(const c of [p,out])await c('local r=A.active assert(r.rolling and r.source=="Bag" and r.rollScope=="picked" and r.rollSeconds==10)')
  console.log('PASS '+version+' selected roll wire compatibility, private claim details, bag GUID isolation and late countdown')
}
async function sendFailures(){
  const h=await client(1)
  await h('local send=C_ChatInfo.SendAddonMessage Enum={SendAddonMessageResult={Success=0}} attempts=0 locked=true C_ChatInfo.InChatMessagingLockdown=function() return locked end C_ChatInfo.SendAddonMessage=function(...) attempts=attempts+1 if attempts==1 then error("simulated throttle") elseif attempts==2 then return 8 elseif attempts==3 then return false end send(...) return 0 end')
  await h(plan("Retry"))
  assert.equal((await tick(h,3)).length,0)
  await h('assert(attempts==0) locked=false')
  const n=await h('return A.shared.n')
  const frames=(await tick(h,30)).filter(s=>s.startsWith("plan:"))
  assert.equal(frames.length,n)
  assert.deepEqual(frames.map(s=>Number(s.split(":")[2])),Array.from({length:n},(_,i)=>i+1))
  await h('attempts=0 C_ChatInfo.SendAddonMessage=function() attempts=attempts+1 return 8 end assert(A.push()) advance(20) assert(attempts==5)')
  console.log('PASS Lockdown pause, API exception, explicit failure, numeric throttle, bounded retry without skipped chunks')
}
async function tbc(){
  const h=await client(1,20506)
  const o=await client(3,20506,'names={{"Mira","Home"},{"Kato","Home"},{"Moon",""}} GetNormalizedRealmName=function() return "West" end')
  await h('fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  for(const msg of await tick(h,3))await o('relay("Mira-Home",'+quote(msg)+')')
  await o('assert(A.active.host=="Mira-Home") assert(A.respond("vote","Moon")) assert(A.respond("reply","MS"))')
  for(const msg of await tick(o,1))await h('relay("Moon-West",'+quote(msg)+')')
  await h('assert(A.active.votes["Moon-West"]=="Moon-West" and A.active.replies["Moon-West"]=="MS")')
  for(const msg of await tick(h,3))await o('relay("Mira-Home",'+quote(msg)+')')
  await o('assert(A.active.votes.Moon=="Moon" and A.active.replies.Moon=="MS")')
  console.log('PASS Cross-realm TBC voter, self-target and response receipt')
}
async function transferAuthority(){
  const peers=await Promise.all([1,2,3].map(i=>client(i)))
  const [h,u,o]=peers
  const {step}=await net(peers)
  await h(plan("Steady"))
  await step(3)
  await h('fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  const stale=await tick(h,2)
  for(const c of peers)await c('C_PartyInfo.GetLootMethod=function() return 2,nil,3 end fire("PARTY_LOOT_METHOD_CHANGED") assert(A.controller=="Kato Dawn" and A.leader=="Mira Vale" and not A.active)')
  for(const msg of stale)await u('relay("Mira Vale",'+quote(msg)+')')
  await u('assert(not A.active and A.received.pages[1].title=="Steady")')
  await h('assert(A.shared and A.acks["Mira Stone"])')
  await o('assert(A.councilReview and A.councilReview.checking)')
  await step(2)
  await o('assert(not A.councilReview)')
  await o('fire("LOOT_OPENED",false) assert(A.open(A.drops[1])) assert(not A.push())')
  await step(4)
  for(const c of peers)await c('assert(A.active.host=="Kato Dawn")')
  await h('A.startAudit() assert(A.audit)')
  await o('A.startAudit() assert(A.audit) A.shareAuditRules() assert(not A.audit.sent)')
  await u('A.startAudit() assert(not A.audit)')
  await step(3)
  for(const c of [h,o])await c('for n in pairs(A.units) do local r=A.audit.reports[n] assert(r and r.rules>0 and r.rules==A.audit.reports[A.me].rules and r.pct==100) end')
  await u('assert(A.respond("reply","BIS"))')
  await step(4)
  await o('assert(A.active.replies["Mira Stone"]=="BIS")')
  console.log('PASS Master looter change preserves plan, rejects old authority and rebinds replies')
}
async function rejoin(){
  const h=await client(1),u=await client(2)
  const {step,history}=await net([h,u])
  await h('names[3]=nil fire("GROUP_ROSTER_UPDATE")')
  await h(plan("Current"))
  await step(8)
  await u('A.request()')
  history.length=0
  await step(5)
  assert(!history.some(event=>event.msg.startsWith('plan:')))
  const local=plan("Local",2).replace(" assert(A.push())","")
  await u(local+' assert(not A.received) A.request()')
  await step(7)
  await u('assert(A.received.pages[1].title=="Current" and A.db.plan.pages[1].title=="Local")')
  await h('names[3]={"Kato","Dawn"} fire("GROUP_ROSTER_UPDATE")')
  const o=await client(3)
  const joined=await net([h,u,o])
  await joined.step(12)
  await o('assert(A.received.pages[1].title=="Current")')
  await h('assert(A.acks["Kato Dawn"])')
  console.log('PASS No repeat of known plan, explicit reload after local import, silent join after missed hello')
}
async function routing(){
  for(const ch of ['PARTY','INSTANCE_CHAT']){
    const setup=[
      'function IsInRaid() return false end',
      'function IsInGroup(kind) return kind==nil or '+(ch==='PARTY'?'false':'true')+' end',
      'function index(unit) if unit=="player" then return who end local i=tonumber(unit:match("%d+")) if i>=who then return i+1 end return i end',
      'C_PartyInfo.GetLootMethod=function() return 3 end',
      'C_ChatInfo.SendAddonMessage=function(_,msg,ch) assert(ch=="'+ch+'") out[#out+1]=msg end'
    ].join('\n')
    const h=await client(1,16001,setup),u=await client(2,16001,setup)
    await h(plan(ch))
    const traffic=await tick(h,4)
    assert(traffic.length>1)
    for(const msg of traffic){
      await u('relay("Mira-Vale-",'+quote(msg)+',"RAID") assert(not A.received)')
    }
    for(const msg of traffic.toReversed()){
      await u('relay("Mira-Vale-",'+quote(msg)+',"'+ch+'")')
    }
    await u('assert(A.received.pages[1].title=="'+ch+'")')
  }
  console.log('PASS Party and instance routes, wrong-channel rejection, trailing hyphen and reverse delivery')
}
async function reload(){
  const h=await client(1),u=await client(2),o=await client(3)
  const {step,history}=await net([h,u,o])
  await h(plan("Shared"))
  await step(5)
  await h('fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await step(3)
  const old=history.filter(f=>!f.sender).map(f=>f.msg)
  await u('assert(A.active and A.received.pages[1].title=="Shared")')
  // Only SaveVariables travel across this boundary. There is no surviving
  // Lua table, pending timer, authority state or global on the leader.
  const save=()=>h('fire("PLAYER_LOGOUT") assert(A.db.resume) return A.json.encode(A.db)')
  const revive=async (saved,setup='',reload=true)=>{
    const c=await client(1,16001,'OXMRaidDB=A.json.decode('+quote(saved)+')\n'+setup)
    await c('fire("PLAYER_ENTERING_WORLD",'+!reload+','+reload+') assert(not A.db.resume)')
    return c
  }
  const first=await save()
  const back=await revive(first)
  const resumed=await net([back,u,o])
  let dropped=false
  await resumed.step(12,(from,to,msg)=>{
    if(!from&&msg.startsWith('check:')&&!dropped){dropped=true;return true}
    return false
  })
  assert(dropped)
  await back('assert(A.shared and A.acks["Mira Stone"] and A.acks["Kato Dawn"] and not A.active)')
  for(const c of [u,o]){
    for(const msg of old)await c('relay("Mira Vale",'+quote(msg)+')')
    await c('assert(not A.active and A.received.pages[1].title=="Shared")')
  }
  assert(await back('return A.shared.rev')>JSON.parse(first).resume.rev)
  // Restart mid-transfer. The first chunk has the memory-only witness,
  // and a higher revision displaces both the incomplete and last full copy.
  await back(plan("Interrupted",100))
  await resumed.step(.8)
  const inFlight=await tick(back,10)
  const second=await back('fire("PLAYER_LOGOUT") return A.json.encode(A.db)')
  const restarted=await revive(second)
  const resumedAgain=await net([restarted,u,o])
  await resumedAgain.step(12)
  await restarted('assert(A.shared and A.acks["Mira Stone"] and A.acks["Kato Dawn"])')
  for(const msg of inFlight)await u('relay("Mira Vale",'+quote(msg)+')')
  await u('assert(A.received.pages[1].title=="Interrupted" and A.received.seats==100)')
  console.log('PASS Fresh VM leader reload, active master closure, mid-plan reload, new revision, retired old traffic')

  // These attempts must not emit a single plan chunk, even when a new
  // member asks for one or stale proof is replayed.
  const stale=resumed.history.find(f=>f.msg.startsWith('ready:')).msg
  const mustStayPrivate=async (leader,sendStale=true)=>{
    const network=await net([leader,await client(2),await client(3)])
    if(sendStale)await leader('relay("Mira Stone",'+quote(stale)+')')
    await leader('relay("Kato Dawn","hello")')
    await network.step(13)
    await leader('assert(not A.shared and A.db.plan)')
    assert(!network.history.some(f=>f.msg.startsWith('plan:') || f.msg.startsWith('seen:plan:')))
    return network.history
  }
  const trigger=await mustStayPrivate(await revive(second))
  assert(trigger.some(f=>f.msg.startsWith('check:')))
  const cases=[
    ['names[3]=nil'],
    ['IsInGroup=function() return true end'],
    ['UnitGUID=function() return nil end'],
    ['local g=UnitGUID UnitGUID=function(u) return index(u)==2 and "Unknown-guid" or g(u) end'],
    ['UnitIsGroupLeader=function(u) return index(u)==3 end'],
    ['GetServerTime=function() return time()+91 end'],
    ['',false]
  ]
  for(const [setup,reload] of cases){
    const traffic=await mustStayPrivate(await revive(second,setup,reload))
    assert(!traffic.some(f=>f.msg.startsWith('check:')))
  }
  const switched=await revive(second)
  await switched('names[2]=nil names[3]=nil fire("GROUP_ROSTER_UPDATE")')
  await mustStayPrivate(switched)
  // Replace peers after accepting proof but before the full snapshot
  // has left the paced queue. Later hello and need messages must fail shut.
  const interrupted=await revive(await restarted('fire("PLAYER_LOGOUT") return A.json.encode(A.db)'))
  const pending=await net([interrupted,u,o])
  await pending.step(.8)
  await interrupted('assert(A.shared and A.shared.resumed) names[3]={"New","Member"} local guid=UnitGUID UnitGUID=function(u) return index(u)==3 and "Different-guid" or guid(u) end fire("GROUP_ROSTER_UPDATE") assert(not A.shared)')
  await mustStayPrivate(interrupted)
  await restarted('names[2]={"Other","Two"} names[3]={"Other","Three"} fire("GROUP_ROSTER_UPDATE") assert(not A.shared)')
  await mustStayPrivate(restarted)
  console.log('PASS Group replacement and member change during automatic retransmission stop further sharing')
  console.log('PASS No automatic sharing on ordinary login, same-roster fresh group, expired ticket, lost leadership, GUID change or missing member')
}
async function councilReload(version){
  const host=await client(1,version),peer=await client(3,version)
  const saved=await host(`
    A.db.private=true
    assert(A.setCouncil(A.councilPolicy({type="council",version=1,forever=A.forever,noSelf=true,voters={A.unitName("raid3")}})))
    fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))
    fire("PLAYER_LOGOUT")
    return A.json.encode(A.db)
  `)
  async function restore(patch='',reload=true,data=saved){
    const c=await client(1,version,'OXMRaidDB=A.json.decode('+quote(data)+')\n'+patch)
    await c('fire("PLAYER_ENTERING_WORLD",'+!reload+','+reload+') assert(not A.active and not A.db.savedCouncil)')
    return c
  }
  const back=await restore()
  await back(`
    fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))
    assert(not A.canVote(A.active,A.me,A.unitName("raid2")),"reload granted an unlisted host a ballot")
    assert(A.active.private and A.active.noSelf and A.active.policy)
  `)
  const {step}=await net([back,peer])
  await step(5)
  await peer('assert(A.active.private and A.active.policy and not A.canVote(A.active,A.me,A.me) and A.canVote(A.active,A.me,A.unitName("raid2")))')
  for (const patch of [
    'UnitIsGroupAssistant=function() return false end',
    'local guid=UnitGUID UnitGUID=function(u) if u=="raid2" then return "Player-2-2" end return guid(u) end',
    'OXMRaidDB.savedCouncil.at=time()-90',
    'OXMRaidDB.savedCouncil.at=time()+10',
    'OXMRaidDB.private=false',
    'OXMRaidDB.savedCouncil.policy.voters={}',
    'local v=OXMRaidDB.savedCouncil.policy.voters v[2]=v[1]'
  ]){
    const paused=await restore(patch)
    const retry=await paused(`
      assert(A.councilReview and not A.policy,${quote(patch)})
      A.toggleDemo() assert(not A.demo and A.councilReview)
      fire("LOOT_OPENED",false) assert(not A.open(A.drops[1]))
      fire("LOOT_CLOSED") fire("PLAYER_LOGOUT")
      return A.json.encode(A.db)
    `)
    await paused('assert(A.setCouncil(A.councilPolicy(A.json.decode('+quote(saved)+').savedCouncil.policy,true))) assert(A.policy and not A.councilReview)')
    opened.pop().global.close()
    if(patch.includes('-90')){
      const again=await restore('',true,retry)
      await again('assert(A.councilReview and not A.policy) assert(A.setCouncil(nil)) assert(not A.councilReview and not A.policy and A.db.private)')
      opened.pop().global.close()
    }
  }
  const normal=await restore('',false)
  await normal('assert(not A.policy and not A.councilReview)')
  const delayed=await restore('GetLootMethod=function() return "master" end')
  await delayed(`
    assert(A.councilWaiting and A.loadingCouncil and not A.setCouncil(nil))
    advance(12) assert(A.councilWaiting and A.loadingCouncil and not A.setCouncil(nil))
    GetLootMethod=function() return "master",nil,1 end
    fire("PARTY_LOOT_METHOD_CHANGED")
    assert(A.policy and A.policy.noSelf and not A.councilWaiting and not A.loadingCouncil)
  `)
  const former=await restore('GetLootMethod=function() return "master",nil,2 end C_PartyInfo.GetLootMethod=function() return 2,nil,2 end')
  await former('assert(not A.host() and not A.policy and not A.councilReview)')
  console.log('PASS',version,'named voter rules survive host reload and pause on stale rules')
}
async function deferredTradeReload(version) {
  const h=await client(1,version)
  const saved=await h(`
    fire("LOOT_OPENED",false)
    for i=1,2 do
      local d=A.drops[i]
      assert(A.open(d) and A.give(nil,true))
      bag[i]="copy-"..i
      fire("LOOT_SLOT_CLEARED",i)
      assert(d.guid==bag[i] and d.originSlot==i and not d.slot)
    end
    fire("LOOT_CLOSED")
    for _,d in pairs(A.db.held) do
      local recipient=d.originSlot==1 and (A.forever and "Mira Stone" or "Kato") or (A.forever and "Kato Dawn" or "Moon-West")
      assert(A.open(d) and A.give(recipient,false,"MS"))
    end
    tradeIndex,tradeLink=2,link
    fire("TRADE_SHOW")
    fire("TRADE_ACCEPT_UPDATE",1,1)
    fire("TRADE_CLOSED")
    fire("UI_INFO_MESSAGE",LE_GAME_ERR_TRADE_COMPLETE)
    assert(A.tradeOpen() and #given==2 and #A.db.history==0)
    fire("PLAYER_LOGOUT")
    return A.json.encode(OXMRaidDB)
  `)
  const next=await client(1,version,'OXMRaidDB=A.json.decode('+quote(saved)+') bag[4]="copy-1"')
  await next(`
    fire("PLAYER_ENTERING_WORLD",false,true)
    local rows=A.tradeRows()
    assert(#rows==2 and not A.tradeOpen() and not A.active and not A.pending)
    for _,row in ipairs(rows) do
      local d=row.drop
      assert(row.state=="Check who got it" and d.tradeConflict==(A.forever and "Mira Stone" or "Kato"))
      assert(d.guid=="copy-"..d.originSlot and not d.partner and not A.verify(d,true))
      if d.originSlot==1 then assert(row.location.slot==4) else assert(not row.location) end
    end
    assert(#given==0 and #A.db.history==0)
  `)
  console.log('PASS',version,'two deferred drops, different winners, reload before trade evidence and moved bag copy')
}
async function partnerReload(version) {
  const h=await client(1,version)
  const saved=await h(`
    local name=A.forever and "Mira Stone" or "Kato"
    local old=UnitGUID
    for i=1,2 do
      bag[i]="partner-guid-"..i
      assert(A.fromBag(0,i))
      local d
      for _,drop in pairs(A.db.held) do if drop.guid==bag[i] then d=drop end end
      assert(A.open(d) and A.give(name,false,"MS"))
      tradeIndex,tradeLink=2,link
      fire("TRADE_SHOW")
      UnitGUID=function(u) if u=="NPC" then if i==1 then return "Player-1-777" end return nil end return old(u) end
      fire("TRADE_ACCEPT_UPDATE",1,1)
      UnitGUID=old
      bag[i]=nil
      fire("TRADE_CLOSED")
      fire("UI_INFO_MESSAGE",LE_GAME_ERR_TRADE_COMPLETE)
    end
    fire("PLAYER_LOGOUT")
    return A.json.encode(OXMRaidDB)
  `)
  const loaded=await client(1,version,'OXMRaidDB=A.json.decode('+quote(saved)+')')
  await loaded(`
    local rows=A.tradeRows()
    assert(#rows==2 and rows[1].state=="Partner changed" and rows[2].state=="Confirm in game")
    assert(not A.verify(rows[1].drop,true) and not A.verify(rows[2].drop) and #A.db.history==0)
    assert(A.verify(rows[2].drop,true) and #A.db.history==1 and A.db.history[1].manual)
    assert(not A.verify(rows[1].drop,true) and #A.db.history==1)
  `)
  console.log('PASS',version,'changed partner and name-only copy remain independent after reload')
}
async function returnedTradeReload(version) {
  const h=await client(1,version)
  const saved=await h(`
    local name=A.forever and "Mira Stone" or "Kato"
    bag[1]="returned-guid"
    assert(A.fromBag(0,1))
    local _,d=next(A.db.held)
    assert(A.open(d) and A.give(name,false,"MS"))
    tradeIndex,tradeLink=2,link
    fire("TRADE_SHOW")
    fire("TRADE_ACCEPT_UPDATE",1,1)
    bag[1]=nil
    fire("TRADE_CLOSED")
    fire("UI_INFO_MESSAGE",LE_GAME_ERR_TRADE_COMPLETE)
    assert(d.partner==name and not d.returnedFrom)
    fire("PLAYER_LOGOUT")
    return A.json.encode(OXMRaidDB)
  `)
  const reloaded=await client(1,version,'OXMRaidDB=A.json.decode('+quote(saved)+') bag[4]="returned-guid"')
  const flagged=await reloaded(`
    fire("PLAYER_ENTERING_WORLD",false,true)
    local _,d=next(A.db.held)
    assert(not d.partner and d.returnedFrom==d.award.player)
    bag[4]=nil
    fire("PLAYER_LOGOUT")
    return A.json.encode(OXMRaidDB)
  `)
  const next=await client(1,version,'OXMRaidDB=A.json.decode('+quote(flagged)+')')
  await next(`
    local row=A.tradeRows()[1]
    assert(not row.location and row.state=="Check return" and not A.verify(row.drop,true))
    assert(#given==0 and #A.db.history==0 and select(2,A.pendingCopies(18832)))
  `)
  console.log('PASS',version,'returned GUID rediscovered at login and held for review across another reload')
}
async function heldReload(){
  const setup=`
    bag={"copy-1","copy-2"}
    BIND_TRADE_TIME_REMAINING="Remaining %s."
    C_TooltipInfo={GetBagItem=function() return {lines={{leftText="Remaining 11 minutes."}}} end}
  `
  const h=await client(1,16001,setup),u=await client(2),o=await client(3)
  const first=await net([h,u,o])
  await h(`
    fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))
    fire("PLAYER_LOGOUT") assert(not A.db.savedVote)
    A.close() fire("LOOT_CLOSED")
    assert(A.fromBag(0,1)) assert(A.fromBag(0,2))
    for _,d in pairs(A.db.held) do if d.guid=="copy-1" then original=d end end
    assert(A.setCouncil(A.councilPolicy({type="council",version=1,forever=true,noSelf=true,voters={"Kato Dawn"}})))
    assert(A.open(original))
  `)
  await first.step(3)
  await u('assert(A.respond("reply","MS")) assert(A.respond("note","First copy"))')
  await o('assert(A.respond("vote","Mira Stone"))')
  await first.step(5)
  const saved=await h(`
    assert(A.count(A.active,"Mira Stone")==1)
    A.choice="Mira Stone"
    fire("PLAYER_LOGOUT") assert(A.db.savedVote)
    return A.json.encode(A.db)
  `)
  const old=JSON.parse(saved).savedVote.old
  const revive=async (patch='',reload=true,db=saved)=>{
    const c=await client(1,16001,setup+'OXMRaidDB=A.json.decode('+quote(db)+')\n'+patch)
    await c('fire("PLAYER_ENTERING_WORLD",'+!reload+','+reload+') assert(not A.db.savedVote and not A.active and not A.choice and not A.pending and #given==0)')
    return c
  }
  const cold='local info=C_TooltipInfo.GetBagItem reads=0 C_TooltipInfo.GetBagItem=function(...) reads=reads+1 if warm then return info(...) end end'
  const late=await revive(cold)
  const second=await late('assert(not A.recovery) warm=true advance(2) local t=assert(A.recovery) assert(not A.active and not A.choice and #given==0) GetServerTime=function() return time()+60 end fire("PLAYER_LOGOUT") assert(A.db.savedVote.at==time()) return A.json.encode(A.db)')
  await (await revive('GetServerTime=function() return time()+80 end',true,second))('assert(A.recovery) advance(10.1) assert(not A.recovery and not A.active and #given==0)')
  const waiting=await revive('C_PartyInfo.GetLootMethod=function() return 2 end')
  await waiting('assert(A.councilWaiting and not A.recovery) C_PartyInfo.GetLootMethod=function() return 2,nil,1 end fire("PARTY_LOOT_METHOD_CHANGED") advance(1) assert(A.recovery and A.policy and not A.active and not A.pending)')
  const missing=await revive('realGUID=UnitGUID UnitGUID=function(u) if index(u)~=2 then return realGUID(u) end end')
  await missing('assert(A.councilWaiting and not A.recovery) UnitGUID=realGUID advance(2) assert(A.policy and A.recovery and not A.councilReview and not A.active)')
  const slowBag=await revive('bag[1]=nil')
  await slowBag('assert(not A.recovery) bag[1]="copy-1" advance(1) assert(A.recovery and A.resumeVote(A.recovery) and A.drop.guid=="copy-1" and not A.choice and #given==0)')
  await (await revive(cold+' OXMRaidDB.tradeAlerts=false'))('advance(12) assert(reads>1 and reads<=6) local n=reads warm=true advance(40) assert(not A.recovery and reads==n)')
  for(const abort of [
    'assert(A.setCouncil(nil))',
    'assert(A.open(A.db.held[next(A.db.held)])) A.close()',
    'UnitIsGroupAssistant=function() return false end fire("GROUP_ROSTER_UPDATE") UnitIsGroupAssistant=function(u) return index(u)==3 end fire("GROUP_ROSTER_UPDATE")',
    'fire("TRADE_SHOW") fire("TRADE_CLOSED")',
    'GetServerTime=function() return time()+90 end'
  ])await (await revive(cold))('assert(not A.recovery) '+abort+' warm=true advance(12) assert(not A.recovery and not A.active and #given==0)')
  console.log('PASS Cold bag, delayed council, repeated reload without extending consent, bounded retry and cancellation')
  const back=await revive('bag={"copy-2","copy-1"}')
  const resumed=await net([back,u,o])
  await resumed.step(3)
  for(const p of [u,o])await p('assert(not A.active)')
  await back(`
    local rows,scans=A.tradeRows,0
    A.tradeRows=function() scans=scans+1 return rows() end
    A.show("Loot")
    for i=1,10 do A.refresh() end
    assert(scans==1,"one location scan for both held copies")
    fire("BAG_UPDATE_DELAYED") advance(.1)
    A.refresh()
    assert(scans==2,"refresh locations once per bag change")
    A.tradeRows=rows
  `)
  await back(`
    local t=assert(A.recovery)
    assert(A.resumeVote(t) and not A.resumeVote(t))
    assert(A.active.id~="${old}" and not A.choice and not A.pending and #given==0 and #A.db.history==0)
    assert(A.drop.guid=="copy-1" and A.active.resumedVote and not A.drop.award and not A.active.receipts)
    assert(A.policy and A.active.noSelf and not A.canVote(A.active,A.me,"Mira Stone"))
    assert(A.active.votes["Kato Dawn"]=="Mira Stone" and A.active.notes["Mira Stone"]=="First copy")
    assert(not A.action("Mira Stone","${old}","reply","Pass"))
  `)
  let lost=false
  await resumed.step(10,(from,to,msg)=>{
    if(!from&&to===1&&!lost&&msg.startsWith('round:')){lost=true;return true}
    return false
  })
  assert(lost)
  for(const p of [u,o])await p('assert(A.active.resumedVote and A.active.replies["Mira Stone"]=="MS" and A.count(A.active,"Mira Stone")==1)')
  await u('assert(A.respond("reply","OS"))')
  await resumed.step(4)
  await back('assert(A.active.replies["Mira Stone"]=="OS") assert(A.give("Mira Stone",false,"OS")) fire("PLAYER_LOGOUT") assert(not A.db.savedVote and #given==0)')
  await h('A.startRolls() fire("PLAYER_LOGOUT") assert(A.active.rollNo and not A.db.savedVote)')
  await (await revive('',false))('assert(not A.recovery)')
  for(const change of [
    'bag[1]=nil','bag[1]="copy-2"','C_TooltipInfo=nil','OXMRaidDB.savedVote.at=time()-90',
    'OXMRaidDB.savedVote.at=time()+1','OXMRaidDB.savedVote.build=20506','OXMRaidDB.savedVote.policy=nil',
    'OXMRaidDB.savedVote.votes["Mira Vale"]="Mira Stone"','OXMRaidDB.savedVote.gear["Mira Stone"]="invalid"',
    'OXMRaidDB.private=true','OXMRaidDB.held[OXMRaidDB.savedVote.id].award={player="Mira Stone"}',
    'OXMRaidDB.history={{guid="copy-1"}}','UnitIsGroupAssistant=function() return false end',
    'UnitGUID=function(u) return "Player-1-"..(index(u)==2 and 99 or index(u)) end',
    'C_PartyInfo.GetLootMethod=function() return 2,nil,2 end'
  ])await (await revive(change))('assert(not A.recovery)')
  for(const change of [
    'bag[1]=nil','UnitIsGroupAssistant=function() return false end','advance(91)',
    'C_PartyInfo.GetLootMethod=function() return 2,nil,2 end','assert(A.setCouncil(nil))',
    'A.db.held[t.id].award={player="Mira Stone"}','C_TooltipInfo=nil'
  ])await (await revive())('local t=assert(A.recovery) local before=A.policy '+change+' assert(not A.resumeVote(t) and not A.active and (not A.policy or A.policy==before) and not A.recovery and #given==0)')
  console.log('PASS Held vote across fresh VM, two identical copies, named policy, stale reply, lost packet and rejected stale restores')
}
async function raid(){
  const peers=[]
  for(let i=1;i<=40;i++)peers.push(await client(i,16001,'for i=4,40 do names[i]={"Raider","Surname"..i} end'))
  const {step,history}=await net(peers)
  const h=peers[0]
  await h(plan("Shared gap"))
  const rev=await h('return A.shared.rev')
  const n=await h('return A.shared.n')
  let dropped=0
  await step(12,(from,to,msg)=>{
    if(!from && msg.startsWith('plan:'+rev+':2:') && dropped<39){ dropped++;return true }
    return false
  })
  assert.equal(dropped,39)
  for(const c of peers.slice(1)) await c('assert(A.received.pages[1].title=="Shared gap")')
  await h('local n=0 for _ in pairs(A.acks) do n=n+1 end assert(n==40)')
  assert.equal(history.filter(f=>f.msg.startsWith('plan:')).length,n+1)
  const requests=history.filter(f=>f.msg.startsWith('need:')).length
  assert(requests<10)
  console.log('PASS Shared packet loss across 39 receivers, '+requests+' repair requests, one retransmission, 40 acknowledgements')
  // One receiver misses every packet and both probes. A different receiver
  // has the plan, but no acknowledgement has reached the leader.
  await h(plan("Missed plan"))
  await step(18,(from,to,msg)=> (from===0&&to===39&&/^(seen:)?plan:/.test(msg))||
    (from===38&&to===0&&msg.startsWith('ack:')))
  await peers[39]('assert(A.received.pages[1].title=="Shared gap")')
  await peers[38]('assert(A.received.pages[1].title=="Missed plan")')
  history.length=0
  await h('local n=0 for _ in pairs(A.acks) do n=n+1 end assert(n==38) assert(A.checkPlan(A.shared)) assert(not A.checkPlan(A.shared))')
  await step(15)
  await h('local n=0 for _ in pairs(A.acks) do n=n+1 end assert(n==40 and not A.checkPlan(A.shared))')
  await peers[39]('assert(A.received.pages[1].title=="Missed plan")')
  assert.deepEqual(history.filter(f=>f.msg.startsWith('ack:')).map(f=>f.sender).sort(),[38,39])
  assert.equal(history.filter(f=>f.msg.startsWith('seen:plan:')).length,1)
  assert.equal(history.filter(f=>f.msg.startsWith('plan:')).length,await h('return A.shared.n'))
  console.log('PASS 40 clients, missing plan and missing receipt recovered with one manual check and only two replies')
  history.length=0
  await h('A.startAudit() A.startAudit()')
  await step(3)
  await h('for n in pairs(A.units) do local r=A.audit.reports[n] assert(r and r.rev==A.shared.rev and r.pct==100 and r.version==A.version) end')
  assert.equal(history.filter(f=>f.msg.startsWith('audit:')).length,1)
  const reports=history.filter(f=>f.msg.includes('report:'))
  assert.equal(reports.length,39)
  for(const f of reports)assert(f.msg.startsWith('Mira Vale\treport:'))
  console.log('PASS 40-client addon check, one request and 39 targeted whispers within 3 simulated seconds')
  await h('A.publish(true)')
  await step(7)
  await peers[39]('A.hostRules.noSelf=not A.hostRules.noSelf')
  await h('A.startAudit()')
  await step(3)
  history.length=0
  await h('A.shareAuditRules() A.shareAuditRules()')
  let droppedRules=false
  await step(11,(from,to,msg)=>{
    if(!from && to===39 && !droppedRules && msg.startsWith('round:')){droppedRules=true;return true}
    return false
  })
  assert(droppedRules)
  assert(history.some(f=>f.sender===39 && f.msg.includes('need:round')))
  await h('assert(A.audit.sent and not next(A.audit.pending)) for n in pairs(A.units) do assert(A.audit.reports[n].rules==A.audit.reports[A.me].rules) end')
  assert.deepEqual(history.filter(f=>f.msg.includes('report:')).map(f=>f.sender),[39])
  assert(!history.some(f=>f.msg.startsWith('audit:')))
  console.log('PASS 40 clients, one outdated voter configuration, lost rules repaired and one confirmation without another group audit')
  await h('fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  await step(2)
  history.length=0
  for(const [i,c] of peers.entries()){
    const note=createHash('sha512').update('player-'+i).digest('hex').slice(0,96)
    await c('assert(A.respond("note","'+note+'")) assert(A.respond("reply","MS"))')
  }
  let elapsed=0
  for(;elapsed<30;){
    await step(.5)
    elapsed+=.5
    const ready=await Promise.all(peers.map(async c=>c('local total=0 for n,v in pairs(A.active.notes) do if #v==96 and A.active.replies[n]=="MS" then total=total+1 end end return total')))
    if(ready.every(v=>v===40))break
  }
  assert(elapsed<30)
  const count=history.length
  const responses=history.filter(f=>f.sender!==0).length
  await step(12)
  assert.equal(history.filter(f=>f.sender!==0).length,responses)
  const bytes=history.slice(0,count).reduce((sum,f)=>sum+Buffer.byteLength(f.msg),0)
  console.log('PASS 40 isolated clients, simultaneous 96-byte notes plus equipment replies in '+elapsed+' simulated seconds, '+count+' sends ('+responses+' from raiders), '+bytes+' payload bytes, no further retries')
  // Supersede an incomplete 13-boss push during a council round. The new
  // plan has distinct per-seat notes and geometry. Lose a different chunk
  // on each receiving client, plus overlapping gaps across members.
  const scene=JSON.parse(Buffer.from(read('tests/CLASSIC_PLUS.txt').trim().slice(4),'base64'))
  const bosses=Array.from({length:13},(_,i)=>{
    const b=structuredClone(scene.assignments[0])
    b.bossName='Encounter '+(i+1)
    for(const s of b.sections){
      for(const [j,slot] of (s.slots??[]).entries()){
        slot.notes='Interrupt '+i+' '+j+' '+createHash('sha256').update(i+'/'+s.title+'/'+j).digest('hex').slice(0,20)
      }
      for(const step of s.content?.steps??[])for(const e of step.elements)if(e.type==='player')e.x+=i
    }
    return b
  })
  const payload='OXM:'+Buffer.from(JSON.stringify({...scene,assignments:bosses})).toString('base64')
  const send='assert(A.import("'+payload+'")) assert(A.push())'
  history.length=0
  await h(send)
  await step(2)
  await h(send)
  const parts=await h('return A.shared.n')
  assert(parts>10)
  await peers[1]('assert(A.respond("reply","OS"))')
  const gaps=new Set()
  await step(14,(from,to,msg)=>{
    if(!from && msg.startsWith('plan:') && !gaps.has(to) && Number(msg.split(':')[2])===1+to%5){gaps.add(to);return true}
    return false
  })
  assert.equal(gaps.size,39)
  for(const c of peers.slice(1))await c('assert(A.received.pages[1].title=="Missed plan")')
  await step(parts*.45+22)
  for(const c of peers.slice(1))await c('assert(#A.received.pages==13 and A.received.pages[13].title=="Encounter 13" and A.received.pages[13].maps[1].room and A.active.replies["Mira Stone"]=="OS")')
  await h('local n=0 for _ in pairs(A.acks) do n=n+1 end assert(n==40)')
  console.log('PASS 40 clients, superseded 13-boss plan, '+parts+' chunks with 39 staggered losses, concurrent round and 40 acknowledgements')
  bosses[12].sections.find(s=>s.slots?.length).slots[0].notes='Swap left → right'
  history.length=0
  await h(send.replace(payload,'OXM:'+Buffer.from(JSON.stringify({...scene,assignments:bosses})).toString('base64')))
  await step(1.5)
  const edits=history.filter(f=>!f.sender && /^(delta|plan|seen:plan):/.test(f.msg))
  assert.equal(edits.length,1)
  assert(edits[0].msg.startsWith('delta:'))
  await h('local n=0 for _ in pairs(A.acks) do n=n+1 end assert(n==40)')
  for(const c of peers.slice(1))await c('assert(A.received.pages[13].maps[1].room and A.json.encode(A.received.pages[13]):find("Swap left → right",1,true) and A.active.replies["Mira Stone"]=="OS")')
  console.log('PASS 40 clients, 13-boss note change in one '+edits[0].msg.length+'-byte delta instead of '+(await h('return A.shared.n'))+' full packets, 40 receipts within 1.5 simulated seconds')
  bosses[12].sections.find(s=>s.slots?.length).slots[0].notes='Swap back'
  history.length=0
  await h(send.replace(payload,'OXM:'+Buffer.from(JSON.stringify({...scene,assignments:bosses})).toString('base64')))
  let lostEdit=false
  await step(5,(from,to,msg)=>{
    if(!from && to===39 && !lostEdit && msg.startsWith('delta:'))return lostEdit=true
    return false
  })
  assert(lostEdit)
  const retries=history.filter(f=>!f.sender && /^(delta|plan|seen:plan):/.test(f.msg))
  assert.equal(retries.length,2)
  assert.equal(retries[0].msg,retries[1].msg)
  assert.equal(history.filter(f=>f.msg.startsWith('ack:')).length,39)
  await peers[39]('assert(A.json.encode(A.received.pages[13]):find("Swap back",1,true))')
  await h('local n=0 for _ in pairs(A.acks) do n=n+1 end assert(n==40)')
  console.log('PASS 40 clients, dropped second edit repaired in one retry without resending the full plan')
  const batch=async tag=>{
    for(const [i,boss] of bosses.entries())
      boss.sections.find(s=>s.slots?.length).slots[0].notes=tag+' '+i+' '+createHash('sha256').update(tag+'/'+i).digest('hex').slice(0,24)
    history.length=0
    await h(send.replace(payload,'OXM:'+Buffer.from(JSON.stringify({...scene,assignments:bosses})).toString('base64')))
    return await h('return A.shared.n')
  }
  const transfers=()=>history.filter(f=>!f.sender && /^(delta|edits|plan|seen:plan):/.test(f.msg))
  const fullCount=await batch('Swap')
  await step(4)
  const frames=transfers()
  assert(frames.length>=2 && frames.length<=4 && frames.every(f=>f.msg.startsWith('edits:')),
    'Expected compact edits, got '+frames.length+' '+frames[0]?.msg.split(':')[0]+' messages so far, full plan '+fullCount)
  await h('local n=0 for _ in pairs(A.acks) do n=n+1 end assert(n==40)')
  for(const c of peers.slice(1))await c('assert(A.received.pages[13].maps[1].room and A.json.encode(A.received.pages[13]):find("Swap 12 ",1,true) and A.active.replies["Mira Stone"]=="OS")')
  await h('A.db.revision=A.shared.rev+5')
  await batch('Kick')
  const droppedParts=new Set()
  await step(1.6,(from,to,msg)=>{
    if(!from && msg.startsWith('edits:') && !droppedParts.has(to) && Number(msg.split(':')[5])===1+to%Number(msg.split(':')[6])){
      droppedParts.add(to)
      return true
    }
    return false
  })
  assert.equal(droppedParts.size,39)
  // An older full plan arriving mid-edit must not replace the base or start a download.
  const [,editRev,baseRev]=transfers()[0].msg.split(':').map(Number)
  assert(editRev>baseRev+1)
  await peers[1]('relay('+quote(await h('return A.me'))+',"seen:plan:'+(editRev-1)+':2") assert(not A.planProgress())')
  for(const c of peers.slice(1))await c('assert(A.json.encode(A.received.pages[1]):find("Swap 0 ",1,true))')
  await step(5)
  await h('local n=0 for _ in pairs(A.acks) do n=n+1 end assert(n==40)')
  for(const c of peers.slice(1))await c('assert(A.received.pages[13].maps[1].room and A.json.encode(A.received.pages[13]):find("Kick 12 ",1,true) and A.active.replies["Mira Stone"]=="OS")')
  assert(transfers().length<=8 && transfers().every(f=>f.msg.startsWith('edits:')))
  console.log('PASS 40 clients, 13 simultaneous changes in '+frames.length+' packets vs '+fullCount+' full, next batch recovered 39 losses in '+transfers().length+' packets')
  // Keep the full set of notes and responses. A window is timed from the
  // host's call, even if a client needs to repair a missing chunk.
  for(const c of peers)await c('GetServerTime=function() return time()+math.floor(GetTime()) end')
  history.length=0
  await h('A.startRolls() for n in pairs(A.units) do fire("CHAT_MSG_SYSTEM",n.." rolls 96 (1-100)") end')
  await step(42)
  for(const c of peers)await c('local high,count=A.rollTop(A.active) assert(high==96 and count==40 and not A.active.rolling)')
  await h('A.startRolls()')
  let lost=0
  await step(18,(from,to,msg)=>{
    if(!from && to===39 && !lost && /^round:\d+:2:/.test(msg)){lost++;return true}
    return false
  })
  assert.equal(lost,1)
  for(const c of peers)await c('local r=A.active assert(r.rolling and r.rollNo==2 and r.finalists[A.me] and r.rollPast[A.me][1]==96) assert(math.abs(r.rollClock.deadline-GetTime()-12)<1.1)')
  await h('for n in pairs(A.units) do fire("CHAT_MSG_SYSTEM",n.." rolls "..(n==A.me and 200 or 150).." (101-200)") end')
  await step(24)
  for(const c of peers)await c('local r=A.active local high,count=A.rollTop(r) assert(not r.rolling and high==100 and count==1 and A.rollTrail(r,r.host)=="96 → 100" and #A.db.history==0)')
  console.log('PASS 40-client runoff, repaired late entrant, common deadline, '+history.length+' packets and no auto-award')
  // Fill the feed during a chat pause. Even a rolling 40-entry window
  // needs just one compression once the whole burst is ready to send.
  await h(String.raw`
    assert(A.shareAwards(A.awardAudience(),true))
    function award(i)
      local player=A.unitName("raid"..((i-1)%40+1))
      local reason=({"OS","MS","BIS"})[(i-1)%3+1]
      A.shareDelivery(A.trackDecision({player=player,response=reason}),18832)
    end
  `)
  await step(5)
  history.length=0
  await h(String.raw`
    savedZip=A.zip.CompressZlib
    packs=0
    A.zip.CompressZlib=function(...) packs=packs+1 return savedZip(...) end
    C_ChatInfo.InChatMessagingLockdown=function() return true end
    for i=1,40 do award(i) end
    assert(packs==0)
    C_ChatInfo.InChatMessagingLockdown=nil
  `)
  await step(8)
  await h('assert(packs==1) A.zip.CompressZlib=savedZip')
  const baseline=history.filter(f=>f.msg.startsWith('ledger:'))
  assert(baseline.length>=3)
  for(const c of [h,...peers])await c(`
    assert(#A.raidAwards.rows==40 and A.raidAwards.rows[40].seq==40)
    local totals=A.sharedTotals()
    assert(totals==A.sharedTotals() and totals.total==40 and #totals.empty==0 and totals.matched==40)
    for i,e in ipairs(A.raidAwards.rows) do
      local p=totals.byKey[A.key(e.player)]
      assert(p.total==1 and p[e.reason]==1 and p.latest[1]==e and p.items[18832]==1)
    end
    assert(totals.byKey[A.key(A.unitName("raid1"))].OS==1)
  `)
  history.length=0
  await h('award(41)')
  await step(.8)
  const append=/^seen:ledger:\d+:\d+:[\d,]+$/
  const changes=history.filter(f=>append.test(f.msg))
  assert.equal(changes.length,1)
  assert(!history.some(f=>f.msg.startsWith('ledger:')))
  const check=async last=>{
    for(const c of peers)await c('assert(#A.raidAwards.rows==40 and #A.db.history==0) for i,e in ipairs(A.raidAwards.rows) do local n=i+'+(last-40)+' assert(e.seq==n and e.item==18832 and e.player==A.unitName("raid"..((n-1)%40+1)) and e.reason==({"OS","MS","BIS"})[(n-1)%3+1]) end')
  }
  await check(41)
  for(const c of [h,...peers])await c(`
    local totals=A.sharedTotals()
    local p=totals.byKey[A.key(A.unitName("raid1"))]
    assert(p.MS==1 and p.OS==0 and p.BIS==0 and p.items[18832]==1 and p.latest[1].seq==41)
    assert(totals.total==40 and totals.memberAwards==40 and #totals.empty==0)
  `)
  const [, , ,awardParts]=changes[0].msg.split(':')
  await step(12)
  history.length=0
  await h('award(42)')
  let misses=0
  await step(8,(sender,to,msg)=>!sender && append.test(msg) && ++misses<=39)
  assert.equal(misses,78)
  await check(42)
  assert(!history.some(f=>/^(need:)?ledger:/.test(f.msg)))
  console.log('PASS 40 clients, one '+changes[0].msg.length+'-byte award update vs '+awardParts+' full packets, 39 losses recovered in one repeat, one compression for 40 queued awards')
  // Silence through the second transmission, followed by another award.
  // Never apply #44 to the view ending at #42. Only the missing reader
  // should ask for repair. Other readers must ignore the replacement.
  history.length=0
  await h('award(43)')
  await step(2,(_,to,msg)=>to===39 && append.test(msg))
  const delayed=history.find(f=>append.test(f.msg)).msg
  await h('award(44)')
  await step(1)
  await peers[39]('assert(A.raidAwards.rows[40].seq==42)')
  await peers[38]('assert(A.raidAwards.rows[40].seq==44)')
  await step(10)
  const repairers=history.filter(f=>f.msg.startsWith('need:ledger:')).map(f=>f.sender)
  assert.deepEqual(repairers,[39])
  await peers[39]('relay("Mira Vale",'+quote(delayed)+')')
  await check(44)
  console.log('PASS 40 clients, one skipped award repaired from the latest window, delayed copy ignored')
}
async function sharedDeliveries(version){
  const h=await client(1,version),p=await client(2,version)
  const {step,history}=await net([h,p])
  const host=await h('return A.me')
  const other=await h('return A.unitName("raid3")')
  await h('before=A.trackDecision({player=A.me,response="BIS"}) assert(not A.raidAwards)')
  await p('assert(not A.shareAwards("bad",true))')
  await h('assert(A.shareAwards(A.awardAudience(),true)) A.shareDelivery(before,18832)')
  await step(3)
  await p('assert(A.raidAwards and #A.raidAwards.rows==0)')
  history.length=0
  await h('for _,reason in ipairs({"Bank","DE"}) do A.shareDelivery(A.trackDecision({player=A.me,response=reason}),18832) end assert(#A.raidAwards.rows==0)')
  await h('for i=1,42 do local a=A.trackDecision({player=A.unitName("raid2"),response="MS",note="hidden",gear="private",votes=3}) A.shareDelivery(a,i<41 and 17321*i or 18832) A.shareDelivery(a,666) end')
  let lost=0
  await step(16,(from,to,msg)=>{
    if(!from && !lost && /^ledger:\d+:2:/.test(msg)){lost++;return true}
    return false
  })
  assert.equal(lost,1)
  const frames=history.filter(f=>!f.sender && f.msg.startsWith('ledger:')).map(f=>f.msg)
  const rev=Math.max(...frames.map(msg=>Number(msg.split(':')[1])))
  const chunks=[]
  for(const msg of frames){
    const [,id,index,,raw]=msg.split(':')
    if(+id===rev)chunks[+index-1]=raw
  }
  const decoded=JSON.parse(await p('return (A.zip:DecompressZlib(A.zip:DecodeForPrint('+quote(chunks.join(''))+')))'))
  assert.deepEqual(Object.keys(decoded).sort(),['group','rows','start'])
  for(const e of decoded.rows)assert.deepEqual(Object.keys(e).sort(),['at','item','player','reason','seq'])
  assert(!JSON.stringify(decoded).includes('Player-'))
  await p('local l=A.raidAwards.rows assert(#l==40 and l[1].seq==3 and l[40].seq==42 and l[40].item==18832 and l[39].item==18832 and l[40].player==A.me and #A.db.history==0)')
  history.length=0
  const next='A.shareDelivery(A.trackDecision({player=A.unitName("raid3"),response="BIS",note="hidden",gear="private"}),18832)'
  await h(next)
  await step(.6,()=>true)
  const update=history.find(f=>/^seen:ledger:\d+:\d+:[\d,]+$/.test(f.msg)).msg
  const [prefix,kind,revision,parts,data]=update.split(':')
  assert.equal(data.split(',').length,8)
  const inject=(from,msg)=>p('relay('+quote(from)+','+quote(msg)+')')
  await inject(other,update)
  for(const [index,value] of [[0,0],[1,0],[2,0],[3,45],[4,0],[5,0],[6,4],[7,4]]){
    const changed=data.split(',')
    changed[index]=value
    await inject(host,[prefix,kind,revision,parts,changed.join(',')].join(':'))
  }
  await p('assert(A.raidAwards.rows[40].seq==42)')
  await inject(host,update)
  await inject(host,update)
  await step(5)
  await p('local l=A.raidAwards.rows assert(#l==40 and l[1].seq==4 and l[40].seq==43 and l[40].player==A.unitName("raid3") and l[40].reason=="BIS")')
  assert(!history.some(f=>f.msg.startsWith('need:ledger:')))
  // A full-only client sees just the legacy revision beacon. Repair it
  // from that exact snapshot, then send the next delivery in full.
  history.length=0
  await h(next)
  await step(1.6,(from,to,msg)=>!from && msg.startsWith('seen:ledger:'))
  const beacon=history.find(f=>f.msg.startsWith('seen:ledger:')).msg.split(':').slice(0,4).join(':')
  await inject(host,beacon)
  await step(10)
  assert(history.some(f=>f.msg.startsWith('need:ledger:')))
  await p('assert(A.raidAwards.rows[40].seq==44)')
  history.length=0
  await h(next)
  await step(6)
  assert(history.some(f=>f.msg.startsWith('ledger:')))
  assert(!history.some(f=>f.msg.startsWith('need:ledger:')))
  await p('assert(A.raidAwards.rows[40].seq==45)')
  console.log('PASS '+version+' incremental raid awards, sender, base, sequence, bounds, replay, full-only repair and fallback')
  await h('assert(A.shareAwards(A.awardAudience(),false))')
  await step(13)
  await inject(host,update)
  await p('assert(not A.raidAwards)')
  for(const m of frames.reverse()) {
    await p('relay('+quote(host)+','+quote(m)+') relay('+quote(other)+','+quote(m.replace(':'+rev+':',':'+(rev+9)+':'))+')')
  }
  await p('assert(not A.raidAwards and not A.sharedTotals() and #A.db.history==0)')
  await h('assert(A.shareAwards(A.awardAudience(),true))')
  await step(4)
  await p('assert(A.raidAwards)')
  await step(165)
  await p('assert(A.raidAwards)')
  await p('advance(155) assert(not A.raidAwards and not A.sharedTotals()) A.request()')
  await step(9)
  await p('assert(A.raidAwards)')
  history.length=0
  await h('C_ChatInfo.InChatMessagingLockdown=function() return true end A.shareDelivery(A.trackDecision({player=A.me,response="MS"}),18832)')
  for(const c of [h,p])await c('local saved=UnitGUID UnitGUID=function(u) if index(u)==3 then return "Player-1-777" end return saved(u) end')
  await h('C_ChatInfo.InChatMessagingLockdown=nil')
  await step(4)
  assert(!history.some(f=>/^(seen:)?ledger:/.test(f.msg)))
  for(const c of [h,p])await c('fire("GROUP_ROSTER_UPDATE") assert(not A.raidAwards)')
  console.log('PASS '+version+' 40 shared deliveries, loss repair, identical copies, private fields, opt-out, replay and roster revocation')
}
try {
  await manualPlanReview()
  for(const version of [16001,20505,20506])await restrictedRoll(version)
  await strayRound()
  await partialLogin()
  for(const version of [16001,20505,20506])for(const split of [false,true])await missedLogin(version,split)
  for(const version of [16001,20505,20506])await missedLogin(version,true,true)
  for(const version of [16001,20505,20506])await councilReload(version)
  for(const version of [16001,20505,20506])await sharedDeliveries(version)
  for(const version of [16001,20505,20506])for(const privacy of [false,true]){
    await restoredOfficer(version,privacy)
    await recycledSeat(version,privacy)
  }
  await switchSplit()
  await recycledAuthority()
  await edgeCases()
  await loss()
  await authority()
  await sendFailures()
  await tbc()
  await routing()
  await rejoin()
  await transferAuthority()
  await reload()
  await heldReload()
  for(const version of [16001,20505,20506])await deferredTradeReload(version)
  for(const version of [16001,20505,20506])await partnerReload(version)
  for(const version of [16001,20505,20506])await returnedTradeReload(version)
  await raid()
} finally {
  for(const vm of opened)vm.global.close()
}
