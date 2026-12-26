// Load each client independently. Inspect attempted sends, including rejected
// whispers, before routing anything. Decode the group stream outside of Lua.
import {Lua} from 'wasmoon-lua5.1'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {inflateSync} from 'node:zlib'
const read=path=>readFileSync(path,'utf8')
const files=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const quote=JSON.stringify
const states=[]
async function client(seat,version,count=4,masterPending=false) {
  const vm=await Lua.create()
  states.push(vm)
  const run=s=>vm.doString(s)
  await run('A={} who='+seat+' version='+version+'\n'+read('tests/wow.lua'))
  for(const name of files){
    vm.ctx.src=read('OXMRaid/'+name.replaceAll('\\','/'))
    await run('assert(loadstring(src,"@'+name.replaceAll('\\','/')+'"))("OXMRaid",A)')
  }
  await run(`
    print=function() end
    if version==16001 then
      names[4]={"Fourth","Watcher"}
      for i=5,${count} do names[i]={"Raider","Surname"..i} end
    else
      -- The third player sees both the host and the vote target cross-realm.
      names[4]={"Fourth",""}
      if who==3 then
        GetNormalizedRealmName=function() return "West" end
        names={{"Mira","Home"},{"Kato","Home"},{"Moon",""},{"Fourth","Home"}}
      end
    end
    function member(i) return A.unitName("raid"..i) end
    master=${masterPending?'nil':'1'}
    C_PartyInfo.GetLootMethod=function() return 2,nil,master end
    if GetLootMethod then GetLootMethod=function() return "master",nil,master end end
    C_ChatInfo.InChatMessagingLockdown=function() return locked end
    C_ChatInfo.SendAddonMessage=function(prefix,msg,ch,target)
      local rejected=reject and ch=="WHISPER" or false
      out[#out+1]={prefix=prefix,msg=msg,ch=ch,target=target,rejected=rejected}
      return rejected and 8 or 0
    end
    function drain()
      advance(.1)
      if #out==0 then return "" end
      local data=A.json.encode(out)
      out={}
      return data
    end
    fire("PLAYER_LOGIN")
    advance(2)
    out={}
  `)
  const names=JSON.parse(await run('local n={} for i=1,'+count+' do n[i]=member(i) end return A.json.encode(n)'))
  return {run,names}
}

async function network(version,count=4) {
  const peers=await Promise.all(Array.from({length:count},(_,i)=>client(i+1,version,count)))
  const log=[]
  async function relay(to,from,msg,ch,prefix='OXMRaid4'){
    const {run,names}=peers[to]
    await run('fire("CHAT_MSG_ADDON",'+[prefix,msg,ch,names[from]].map(quote).join(',')+')')
  }
  async function step(seconds,drop=()=>false){
    for(let i=0;i<Math.round(seconds*10);i++){
      const rows=await Promise.all(peers.map(({run})=>run('return drain()')))
      for(const [from,row] of rows.entries())for(const p of JSON.parse(row||'[]')){
        assert.equal(p.prefix,'OXMRaid4')
        assert(Buffer.byteLength(p.msg)+Buffer.byteLength(p.prefix)+1<=255)
        assert(['RAID','WHISPER'].includes(p.ch))
        const recipient=peers[from].names.indexOf(p.target)
        if(p.ch==='WHISPER') {
          assert(recipient>=0 && recipient!==from)
          if(/^(rcpt|own):/.test(p.msg)) assert.equal(from,0)
          else assert.equal(recipient,0)
        } else assert.equal(p.target,undefined)
        const frame={...p,from,recipient}
        log.push(frame)
        if(p.rejected)continue
        for(let to=0;to<peers.length;to++){
          if(to===from || (p.ch==='WHISPER' && to!==recipient) || drop(frame,to))continue
          await relay(to,from,p.msg,p.ch,p.prefix)
        }
      }
    }
  }
  return {peers,log,step,relay}
}

// LibDeflate's printable encoding uses low bits first and a custom alphabet.
function decode(s) {
  const data=[]
  let bits=0,buf=0
  for(const c of s){
    const value='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789()'.indexOf(c)
    assert(value>=0)
    buf|=value<<bits
    bits+=6
    if(bits>=8){data.push(buf&255);buf>>>=8;bits-=8}
  }
  return JSON.parse(inflateSync(Buffer.from(data)).toString())
}
function snapshots(log,privateMode){
  const frames=new Map()
  for(const p of log) {
    if(p.ch==='WHISPER'){
      assert(privateMode && /^(reply|note|vote|rcpt|ownask|own):/.test(p.msg))
      continue
    }
    if(privateMode)assert.match(p.msg,/^(round:|hello$|need:round:|seen:round:)/)
    const m=/^round:(\d+):(\d+):(\d+):(.+)$/.exec(p.msg)
    if(!m)continue
    assert.equal(p.from,0)
    const [,rev,index,total,chunk]=m
    if(!frames.has(rev))frames.set(rev,Array(Number(total)).fill(null))
    const parts=frames.get(rev)
    assert.equal(parts.length,Number(total))
    if(parts[index-1]!==null)assert.equal(parts[index-1],chunk,'repair differs from original')
    parts[index-1]=chunk
  }
  const rounds=Array.from(frames.values(),parts=>{
    assert(!parts.includes(null),'partial snapshot on the wire')
    const r=decode(parts.join(''))
    if(!r.closed){
      assert.equal(Boolean(r.private),privateMode)
      assert(!r.copies && !r.preassigned && !r.missing && !r.conflict)
      assert.equal(Object.keys(r.tiers).length,0)
      if(privateMode){
        for(const key of ['votes','gear','notes'])assert.equal(Object.keys(r[key]).length,0,key)
        assert.equal(Object.keys(r.abstained??{}).length,0,'private abstentions leaked to the group')
        for(const receipt of Object.values(r.receipts??{}))assert.deepEqual(Object.keys(receipt),['reply'])
        assert.doesNotMatch(quote(r),/17075|17103|confidential|undeliverable|pending host|priority sentinel/)
      }
    }
    return r
  })
  assert(rounds.length)
  return rounds
}

const open='fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))'
async function exercise(version) {
  const {peers,log,step,relay}=await network(version)
  const [host,user,officer,watcher]=peers.map(p=>p.run)
  await host('A.db.private=true '+open+' A.active.tiers[member(2)]={tier=17,saved=7} A.active.copies[member(2)]=3 A.active.extra="priority sentinel"')
  await step(3)
  await watcher('assert(A.active.private)')
  await user('assert(A.respond("note","confidential note"))')
  await step(.3,p=>p.msg.startsWith('note:'))
  const note=log.find(p=>p.msg.startsWith('note:'))
  assert.equal(note.ch,'WHISPER')
  for(const ch of ['RAID','PARTY','INSTANCE_CHAT'])await relay(0,1,note.msg,ch)
  await relay(0,1,note.msg,'WHISPER','OXMRaid3')
  await host('assert(not next(A.active.notes))')
  await relay(0,1,note.msg,'WHISPER')
  await step(.6,p=>p.msg.startsWith('rcpt:'))
  const receipt=log.find(p=>p.msg.startsWith('rcpt:'))
  assert.equal(receipt.recipient,1)
  await relay(1,0,receipt.msg,'RAID')
  await relay(1,2,receipt.msg,'WHISPER')
  await user('assert(not next(A.active.notes))')
  await step(3)
  assert.equal(log.filter(p=>p.msg===note.msg).length,2)
  await user('assert(A.active.notes[A.me]=="confidential note")')
  await host('assert(A.active.notes[member(2)]=="confidential note")')

  await user('assert(A.respond("reply","MS"))')
  await officer('assert(A.respond("vote",member(2)))')
  await step(4)
  const vote=log.find(p=>p.msg.startsWith('vote:'))
  assert.equal(vote.ch,'WHISPER')
  assert.equal(log.find(p=>p.msg.startsWith('reply:')).ch,'WHISPER')
  await host('assert(A.count(A.active,member(2))==1 and A.active.gear[member(2)]=="17075,17103")')
  await user('assert(A.active.gear[A.me]=="17075,17103" and A.active.notes[A.me]=="confidential note" and not next(A.active.votes))')
  await officer('assert(A.active.votes[A.me]==member(2) and not next(A.active.notes) and not next(A.active.gear))')
  const redacted='local r=A.active assert(r.private and r.replies[member(2)]=="MS" and not next(r.gear) and not next(r.notes) and not next(r.votes))'
  await watcher(redacted)

  // Withdrawing uses the same sequence stream, even if a cast never reached
  // the host. A delayed cast, receipt or undo must not change a newer ballot.
  const mark=log.length
  await user('assert(not A.respond("vote","~"))')
  await officer('A.active.canUndo=nil assert(not A.respond("vote","~")) A.active.canUndo=true assert(A.respond("vote","~"))')
  await step(.6,p=>p.msg.startsWith('rcpt:'))
  const undo=log.slice(mark).find(p=>p.msg.startsWith('vote:')&&p.msg.endsWith(':~'))
  assert.equal(undo.ch,'WHISPER')
  await host('assert(not next(A.active.votes))')
  await officer('assert(A.pendingVote()=="~" and A.active.votes[A.me]==member(2))')
  await relay(0,2,vote.msg,'WHISPER')
  await step(4)
  await officer('assert(not A.pendingVote() and not next(A.active.votes))')
  assert.equal(log.filter(p=>p.msg===undo.msg).length,2)
  await host('assert(not next(A.active.votes))')
  await officer('assert(A.respond("vote",member(1)))')
  const drop=log.length
  await step(.5,p=>p.msg.startsWith('vote:'))
  const delayed=log.slice(drop).find(p=>p.msg.startsWith('vote:'))
  await officer('assert(A.respond("vote","~"))')
  await step(3)
  await relay(0,2,delayed.msg,'WHISPER')
  await host('assert(not next(A.active.votes))')
  await officer('assert(A.respond("vote",member(2)))')
  await step(4)
  await relay(0,2,undo.msg,'WHISPER')
  await host('assert(A.active.votes[member(3)]==member(2))')
  await officer('assert(not A.pendingVote() and A.active.votes[A.me]==member(2))')
  assert(!log.slice(mark).some(p=>p.ch!=='WHISPER'&&/^(round|vote|rcpt):/.test(p.msg)))
  await watcher(redacted)

  // An abstention replaces the current vote. Only the host and the voter
  // learn it, including on a later refresh and a private ballot check.
  await user('assert(not A.respond("vote","!"))')
  await officer('assert(A.active.canAbstain) A.active.canAbstain=nil assert(not A.respond("vote","!")) A.active.canAbstain=true')
  const abstainAt=log.length
  await officer('assert(A.respond("vote","!") and A.pendingVote()=="!")')
  await step(4)
  const abstain=log.slice(abstainAt).find(p=>p.msg.startsWith('vote:')&&p.msg.endsWith(':!'))
  assert(abstain && abstain.ch==='WHISPER' && abstain.recipient===0)
  await host('assert(A.active.votes[member(3)]=="!" and A.count(A.active,member(2))==0) assert(A.setCouncilTimer(A.active,90))')
  await step(4)
  await watcher(redacted)
  const timed=snapshots(log,true).at(-1)
  assert.equal(timed.councilSeconds,90)
  assert.equal(timed.councilEnd,await host('return GetServerTime()+90'))
  await watcher('assert(A.active.councilEnd==GetServerTime()+90 and not A.setCouncilTimer(A.active,nil))')
  await officer('assert(A.active.votes[A.me]=="!" and not A.pendingVote()) A.active.votes[A.me]=nil assert(A.checkOwn(true))')
  await step(5)
  await officer('assert(A.active.votes[A.me]=="!" and not A.checkingOwn())')
  assert(log.slice(abstainAt).some(p=>p.msg.startsWith('own:')&&p.ch==='WHISPER'&&p.recipient===2))
  await officer('assert(A.respond("vote",member(2)))')
  await step(4)
  await relay(0,2,abstain.msg,'WHISPER')
  await host('assert(A.active.votes[member(3)]==member(2),"late abstention replaced a newer vote")')
  await host('assert(A.setCouncilTimer(A.active,nil))')
  await step(4)
  await watcher(redacted+' assert(not r.councilEnd and not r.councilSeconds)')
  await officer('assert(A.active.votes[A.me]==member(2) and not A.councilTime(A.active))')

  // A fresh observer missed every prior transmission. Drop the second
  // packet on their join and verify the repair was the same redacted data.
  peers[3]=await client(4,version)
  // Neither a private copy of a group snapshot nor an unauthorized
  // broadcast may bootstrap a loot decision.
  for(const p of log.filter(p=>p.msg.startsWith('round:'))){
    await relay(3,0,p.msg,'WHISPER')
    await relay(3,2,p.msg,'RAID')
  }
  await peers[3].run('assert(not A.active)')
  // Future defaults changing mid-round must never disclose prior decisions.
  await host('A.db.private=nil')
  const before=log.length
  await peers[3].run('A.request()')
  let gap
  await step(8,(p,to)=>{
    if(!gap && to===3 && /^round:\d+:2:/.test(p.msg)){gap=p.msg;return true}
    return false
  })
  assert(gap && log.slice(before).some(p=>p.msg.startsWith('need:round:')))
  assert.equal(log.filter(p=>p.msg===gap).length,2)
  await peers[3].run(redacted)
  await host('assert(A.count(A.active,member(2))==1)')
  for(const {run} of peers)await run('UnitIsGroupAssistant=function() return false end fire("GROUP_ROSTER_UPDATE")')
  await step(3)
  await host('assert(not next(A.active.votes) and not A.active.receipts[member(3)].vote)')
  await officer('assert(not next(A.active.votes) and not A.respond("vote",member(2)))')
  await host('UnitIsGroupAssistant=function(u) return index(u)==3 end fire("GROUP_ROSTER_UPDATE")')
  await relay(0,2,vote.msg,'WHISPER')
  await host('assert(not next(A.active.votes))')

  const failures=log.length
  await user('reject=true assert(A.respond("note","undeliverable"))')
  await step(40)
  const attempts=log.slice(failures).filter(p=>p.msg.startsWith('note:'))
  assert(attempts.length>1 && attempts.length<=20)
  assert(attempts.every(p=>p.ch==='WHISPER' && p.rejected && p.recipient===0))
  await host('assert(A.active.notes[member(2)]=="confidential note")')
  await user('assert(A.active.notes[A.me]=="confidential note") reject=false locked=true assert(A.respond("note","pending host"))')
  const pending=log.length
  await step(.3)
  await user('master=3 locked=false')
  await step(6)
  assert(!log.slice(pending).some(p=>p.from===1 && p.msg.startsWith('note:')))
  // The target name is unchanged, but now resolves to a different GUID.
  await user('master=1 locked=true assert(A.respond("note","pending host"))')
  await step(.2)
  await user('oldGuid=UnitGUID UnitGUID=function(u) return index(u)==1 and "Player-1-999" or oldGuid(u) end locked=false')
  await step(6)
  assert(!log.slice(pending).some(p=>p.from===1 && p.msg.startsWith('note:')))
  await user('UnitGUID=oldGuid')
  const privateRounds=snapshots(log,true)
  assert(privateRounds.some(r=>r.receipts?.[peers[0].names[1]]?.reply))

  // Start a new public round. A whisper cannot bypass the public channel.
  log.length=0
  await officer('UnitIsGroupAssistant=function(u) return index(u)==3 end fire("GROUP_ROSTER_UPDATE")')
  await host('A.close() A.db.private=nil '+open)
  await step(4)
  await user('assert(not A.active.private and A.respond("note","public note"))')
  await step(.4,p=>p.msg.startsWith('note:'))
  const publicNote=log.find(p=>p.msg.startsWith('note:'))
  await relay(0,1,publicNote.msg,'WHISPER')
  await host('assert(not next(A.active.notes))')
  await relay(0,1,publicNote.msg,'RAID')
  await user('assert(A.respond("reply","OS"))')
  await officer('assert(A.respond("vote",member(2)))')
  await step(6)
  const publicRounds=snapshots(log,false)
  const last=publicRounds.at(-1),[,u,o]=peers[0].names
  assert.equal(last.notes[u],'public note')
  assert.equal(last.gear[u],'17075,17103')
  assert.equal(last.votes[o],u)
  assert(last.receipts[u].note && last.receipts[u].reply && last.receipts[o].vote)
  await peers[3].run('assert(A.active.notes[member(2)]=="public note" and A.active.votes[member(3)]==member(2))')
  const cast=log.filter(p=>p.from===2 && p.msg.startsWith('vote:')).at(-1)
  await officer('assert(A.respond("vote","~"))')
  await step(6)
  const clear=snapshots(log,false).at(-1)
  assert(clear.receipts[o].vote>last.receipts[o].vote && !clear.votes[o])
  await relay(0,2,cast.msg,cast.ch)
  for(const p of peers)await p.run('assert(not A.pendingVote() and not A.active.votes[member(3)] and A.active.replies[member(2)]=="OS")')
  await officer('assert(A.respond("vote","!"))')
  await step(5)
  const abstained=snapshots(log,false).at(-1)
  assert(abstained.canAbstain && abstained.abstained[o]===true && !abstained.votes[o])
  assert(abstained.receipts[o].vote>clear.receipts[o].vote)
  for(const p of peers)await p.run('assert(not A.pendingVote() and A.active.votes[member(3)]=="!")')
  for(const p of peers)await p.run('UnitIsGroupAssistant=function() return false end fire("GROUP_ROSTER_UPDATE")')
  await step(4)
  for(const p of peers)await p.run('assert(not A.active.votes[member(3)],"demoted officer kept abstention")')
  await officer('assert(not A.respond("vote","!"))')
  console.log('PASS',version,privateRounds.length,'private snapshots, repair/rejoin, spoof rejection, lost receipt, demotion,',attempts.length,'rejected whispers, host change and public round')
}
async function restartVote(version,privateMode){
  const {peers,log,step,relay}=await network(version)
  const [host,,officer,watcher]=peers.map(p=>p.run)
  await host('A.db.private='+privateMode+' '+open+' assert(A.respond("vote","!"))')
  await step(4)
  await officer('assert(A.respond("note","confidential note")) assert(A.respond("reply","MS")) assert(A.respond("vote",member(2)))')
  await step(8)
  const kept='local r=A.active local n=member(3) assert(r.replies[n]=="MS" and r.gear[n]=="17075,17103" and r.notes[n]=="confidential note")'
  await officer(kept+' assert(r.votes[n]==member(2) and not A.pendingVote() and not A.restartVoteReview(r))')
  await host(kept+' assert(r.votes[n]==member(2) and r.receipts[n].vote)')
  if(privateMode){
    await officer('assert(A.checkOwn(true))')
    await step(1,p=>p.msg.startsWith('own:'))
    await officer('assert(A.checkingOwn())')
  }else await watcher(kept+' assert(r.votes[member(1)]=="!")')
  // Hold a newer, unseen vote. Replaying only an already acknowledged vote
  // could pass on sequence checks alone even if the old ID were still valid.
  const mark=log.length
  await officer('assert(A.respond("vote","!"))')
  await step(.5,p=>p.from===2 && p.msg.startsWith('vote:'))
  const delayed=log.slice(mark).find(p=>p.from===2 && p.msg.startsWith('vote:'))
  assert(delayed && delayed.msg.endsWith(':!'))
  const old=log.filter(p=>p.from===0 && (p.msg.startsWith('round:') ||
    p.recipient===2 && /^(rcpt|own):/.test(p.msg)))
  assert(old.some(p=>p.msg.startsWith('round:')))
  if(privateMode)for(const kind of ['rcpt:','own:'])assert(old.some(p=>p.msg.startsWith(kind)))
  const prior=await host('return A.active.id')
  await host('local view=assert(A.restartVoteReview(A.active)) assert(view.count==1 and view.abstained==1) assert(A.restartVote(view))')
  const id=await host('return A.active.id')
  assert.notEqual(id,prior)
  await step(6)
  const cleared='local r=A.active assert(r.id=='+quote(id)+' and not next(r.votes) and not A.pendingVote() and not A.checkingOwn() and not A.resendOffer())'
  for(const p of peers)await p.run(cleared)
  await relay(0,2,delayed.msg,delayed.ch)
  for(const p of old)await relay(2,0,p.msg,p.ch)
  await step(4)
  await host(cleared+' assert(not (r.receipts[member(3)] or {}).vote)')
  await host(kept)
  await officer(cleared)
  await officer(kept)
  if(privateMode)await watcher('assert(not next(A.active.notes) and not next(A.active.gear))')
  const wire=snapshots(log,privateMode).at(-1)
  assert.equal(wire.id,id)
  for(const field of ['votes','abstained'])assert.equal(Object.keys(wire[field]??{}).length,0)
  assert(!wire.receipts?.[peers[0].names[2]]?.vote)

  // A fresh client needs the host's current answer, including private gear
  // and notes, with no pre-restart ballot or automatic resend.
  peers[2]=await client(3,version)
  const back=peers[2].run
  await back('fire("PLAYER_ENTERING_WORLD",false,true)')
  await step(12)
  await back(cleared)
  await back(kept)
  await back('assert(A.respond("vote",member(1)))')
  await step(5)
  await relay(0,2,delayed.msg,delayed.ch)
  await host('assert(A.active.votes[member(3)]==member(1))')
  await back('assert(not A.pendingVote() and A.active.votes[A.me]==member(1))')
  console.log('PASS',version,privateMode?'private':'public','vote restart, delayed actions and snapshots, rejoin and fresh ballot')
}
async function delayedActions(version,privateMode){
  const {peers,log,step}=await network(version)
  const [host,user,officer]=peers.map(p=>p.run)
  // No peer hello should be needed to advertise local voter restrictions.
  await host('A.db.leadersOnly=' + privateMode + ' A.db.noSelf=' + !privateMode + ' A.request()')
  await step(3,p=>p.msg.startsWith('hello'))
  await user('assert(A.hostRules and A.hostRules.leadersOnly==' + privateMode + ' and A.hostRules.noSelf==' + !privateMode + ')')
  await host('A.db.leadersOnly=nil A.db.noSelf=nil')
  await host('A.db.private='+privateMode+' '+open)
  await step(3)
  const vote='assert(A.respond("vote",member(2)))'
  const sent=()=>log.filter(p=>p.from===2 && p.msg.startsWith('vote:')).length
  await officer('locked=true '+vote)
  await step(.3)
  for(const {run} of peers)await run(`
    local old=UnitIsGroupAssistant
    UnitIsGroupAssistant=function() return false end
    fire("GROUP_ROSTER_UPDATE")
    UnitIsGroupAssistant=old
    fire("GROUP_ROSTER_UPDATE")
  `)
  await officer('locked=false')
  await step(4)
  assert.equal(sent(),0,'queued vote survived loss of permission')
  await officer('locked=true '+vote)
  await step(.3)
  await officer('original=UnitGUID UnitGUID=function(u) return index(u)==2 and "replacement" or original(u) end locked=false')
  await step(1.5)
  await officer('UnitGUID=original')
  await step(4)
  assert.equal(sent(),0,'changed candidate identity did not cancel retries')
  await host('assert(not next(A.active.votes))')
  await officer(vote)
  await step(4)
  await host('assert(A.active.votes[member(3)]==member(2))')
  assert.equal(sent(),1)
  // A withdrawal which never leaves this client cannot clear a confirmed vote.
  await officer('locked=true assert(A.respond("vote","~"))')
  await step(30)
  await officer('assert(not A.pendingVote() and A.active.votes[A.me]==member(2)) locked=false')
  await step(3)
  assert.equal(sent(),1)
  await officer('assert(A.respond("vote","~"))')
  await step(5)
  await host('assert(not next(A.active.votes))')
  await officer('assert(not A.pendingVote() and not next(A.active.votes))')
  await user('locked=true assert(A.respond("note","expired action"))')
  await step(30)
  await user('locked=false')
  await step(3)
  assert(!log.some(p=>p.from===1 && p.msg.startsWith('note:')),'timed-out action released when chat resumed')
  await user('locked=true assert(A.respond("reply","MS"))')
  await step(.3)
  await user('master=3 locked=false')
  await step(4)
  assert(!log.some(p=>p.from===1 && p.msg.startsWith('reply:')),'queued reply left after authority changed')
  console.log('PASS',version,privateMode?'private':'public','delayed actions, revoked vote, replaced candidate, timeout and authority change')
}
async function burst(){
  const {peers,log,step,relay}=await network(16001,40)
  const host=peers[0].run
  await host('A.db.private=true '+open)
  await step(3)
  await Promise.all(peers.map(({run})=>run('assert(A.respond("note","confidential "..A.me)) assert(A.respond("reply","MS"))')))
  await peers[2].run('assert(A.respond("vote",member(2)))')
  let lost=false,elapsed=0
  for(;elapsed<30;){
    await step(.5,p=>{
      if(!lost && p.msg.startsWith('rcpt:') && !p.msg.endsWith(':0') && p.recipient===2){lost=true;return true}
      return false
    })
    elapsed+=.5
    const confirmed=await Promise.all(peers.map(({run})=>run('return A.active.notes[A.me]~=nil and A.active.replies[A.me]=="MS" and (who~=3 or A.active.votes[A.me]==member(2))')))
    if(confirmed.every(Boolean))break
  }
  assert(lost && elapsed<30)
  await host('for i=1,40 do local n=member(i) assert(A.active.notes[n]=="confidential "..n and A.active.replies[n]=="MS") end assert(A.active.votes[member(3)]==member(2))')
  const actions=()=>log.filter(p=>p.from!==0 && p.ch==='WHISPER').length
  const count=actions()
  await step(12)
  assert.equal(actions(),count)
  assert.equal(count,80,'79 original whispers plus the one lost vote receipt retry')
  assert.equal(log.filter(p=>p.msg.startsWith('vote:')).length,2)
  assert(elapsed<=9)
  snapshots(log,true)
  console.log('PASS 40 private clients, lost vote receipt,',count,'actions including retries,',elapsed,'simulated seconds')
  const last=peers.at(-1).run
  await last('assert(A.respond("note","confidential follow-up"))')
  let dropped=false
  await step(3,p=>{
    if(!dropped && p.from===39 && p.msg.startsWith('note:')){dropped=true;return true}
    return false
  })
  assert(dropped)
  await last('assert(A.active.notes[A.me]=="confidential follow-up")')
  assert.equal(actions(),count+2,'an isolated lost note from seat 40 should retry promptly')

  // Replay an already confirmed note to generate one receipt without a client retry timer.
  await Promise.all(peers.map(({run})=>run('UnitIsGroupAssistant=function(u) return index(u)==3 or index(u)==40 end fire("GROUP_ROSTER_UPDATE")')))
  await step(3)
  const note=log.find(p=>p.from===1 && p.msg.startsWith('note:')).msg
  await host(`
    Enum=Enum or {}
    Enum.SendAddonMessageResult={Success=0,TargetOffline=12,AddonMessageThrottle=3,ChannelThrottle=8,GeneralError=9,AddOnMessageLockdown=11}
    local send=C_ChatInfo.SendAddonMessage
    C_ChatInfo.SendAddonMessage=function(prefix,msg,ch,target)
      local result=send(prefix,msg,ch,target)
      local p=out[#out]
      p.at=GetTime()
      if ch=="WHISPER" and target==member(2) then
        p.rejected=true
        return Enum.SendAddonMessageResult.TargetOffline
      end
      return result
    end
  `)
  const start=log.length
  const failures=()=>log.slice(start).filter(p=>p.from===0 && p.recipient===1 && p.rejected)
  async function vote(target){
    const before=log.length,clicked=await host('return GetTime()')
    await last(`assert(A.respond("vote",member(${target}))) assert(A.pendingVote()==member(${target}))`)
    await step(.6)
    const sent=log.slice(before)
    const receipt=sent.find(p=>p.from===0 && p.recipient===39 && p.msg.startsWith('rcpt:') && !p.rejected)
    assert(receipt && receipt.at-clicked<=.60001,'seat 40 receipt stalled behind offline seat 2')
    assert.equal(sent.filter(p=>p.from===39 && p.msg.startsWith('vote:')).length,1)
    await host(`assert(A.active.votes[member(40)]==member(${target}))`)
    await last(`assert(not A.pendingVote() and A.active.votes[A.me]==member(${target}))`)
    return receipt.at-clicked
  }
  await relay(0,1,note,'WHISPER')
  await step(.2)
  assert.equal(failures().length,1)
  const first=await vote(1)
  await host('assert(A.respond("reply","OS"))')
  await step(3)
  await last('assert(A.active.replies[member(1)]=="OS","round update delayed by offline whisper")')
  assert(failures().length<5,'round update must arrive before seat 2 exhausts its retries')
  await step(6)
  const attempts=failures()
  assert.equal(attempts.length,5,'one failed receipt must stop after five sends')
  assert(attempts.every(p=>p.msg===attempts[0].msg && p.msg.startsWith('rcpt:')))
  for(let i=1;i<attempts.length;i++)assert(attempts[i].at-attempts[i-1].at>=.45*i-.00001,'offline retries too close together')

  // Only delayed work remains. A new vote must wake the sender during the longest backoff.
  await relay(0,1,note,'WHISPER')
  for(let i=0;i<45 && failures().length<9;i++)await step(.1)
  assert.equal(failures().length,9)
  const late=await vote(4)
  await host('local guid=UnitGUID UnitGUID=function(u) return index(u)==2 and "Player-1-888" or guid(u) end')
  await step(3)
  assert.equal(failures().length,9,'stale receipt retried to a replacement character')
  snapshots(log,true)
  console.log('PASS offline seat 2 isolated, seat 40 receipt latency',first.toFixed(2),late.toFixed(2),'simulated seconds')
}
async function restoreOwn(version){
  const {peers,log,step,relay}=await network(version)
  const [host,user,officer,watcher]=peers.map(p=>p.run)
  await host('A.db.private=true '+open)
  await step(4)
  await officer('assert(A.respond("vote",member(2))) assert(A.respond("note",string.rep("ä",48))) assert(A.respond("reply","MS"))')
  await user('assert(A.respond("note","other player"))')
  await step(15)
  await host('assert(A.active.votes[member(3)]==member(2) and A.active.notes[member(3)]==string.rep("ä",48))')
  assert(!log.some(p=>/^own/.test(p.msg)),'ordinary rounds should not poll')
  // The leader is known at login, but WoW has not resolved the master seat yet.
  peers[2]=await client(3,version,4,true)
  const delayed=peers[2].run
  await delayed('fire("PLAYER_ENTERING_WORLD",false,true) assert(A.master and not A.controller and A.leader==member(1))')
  await step(1)
  await delayed('master=1 fire("GROUP_ROSTER_UPDATE") assert(A.controller==member(1))')
  // The host may have answered while the seat was unresolved. Wait for
  // automatic recovery after the hello cooldown without a manual publish.
  await step(10)
  assert.equal(log.filter(p=>p.from===2 && p.msg.startsWith('ownask:')).length,1,'missing private recovery after late master resolution')
  await delayed('assert(A.active.votes[A.me]==member(2) and A.active.notes[A.me]==string.rep("ä",48) and A.active.gear[A.me]=="17075,17103")')
  const reloadStart=log.length
  peers[2]=await client(3,version)
  const resumed=peers[2].run
  await resumed('fire("PLAYER_ENTERING_WORLD",false,true)')
  let lost
  await step(12,p=>{
    if(!lost && p.msg.startsWith('own:')){lost=p;return true}
    return false
  })
  await resumed('assert(A.active and A.active.votes[A.me]==member(2),"missing own ballot after reload")')
  await resumed('assert(A.active.notes[A.me]==string.rep("ä",48) and A.active.gear[A.me]=="17075,17103" and not A.active.notes[member(2)])')
  assert(lost && lost.recipient===2)
  assert.equal(log.slice(reloadStart).filter(p=>p.msg.startsWith('ownask:')).length,2)
  await watcher('assert(not next(A.active.votes) and not next(A.active.notes) and not next(A.active.gear))')
  // The host may publish the round before the login event.
  peers[1]=await client(2,version)
  await host('A.publish(true)')
  await step(5)
  await peers[1].run('assert(A.active and not A.active.notes[A.me]) fire("PLAYER_ENTERING_WORLD",true,false)')
  await step(6)
  await peers[1].run('assert(A.active.notes[A.me]=="other player" and not next(A.active.votes),"round before login")')
  const zone=log.length
  await resumed('fire("PLAYER_ENTERING_WORLD",false,false)')
  await step(4)
  assert(!log.slice(zone).some(p=>p.msg.startsWith('ownask:')),'zoning should not poll for private ballots')
  await resumed('A.active.ownCheck=nil assert(not A.checkOwn(true)) A.active.ownCheck=true')
  const start=log.length
  await resumed('assert(A.checkOwn(true))')
  await step(.7,p=>p.msg.startsWith('own:'))
  const old=log.slice(start).find(p=>p.msg.startsWith('own:'))
  assert(old)
  await relay(2,0,old.msg,'RAID')
  await relay(2,1,old.msg,'WHISPER')
  await relay(2,0,lost.msg,'WHISPER')
  await resumed('assert(A.checkingOwn())')
  await relay(0,3,log.slice(start).find(p=>p.msg.startsWith('ownask:')).msg,'WHISPER')
  await resumed('assert(A.respond("vote","~")) assert(A.respond("note","changed"))')
  await step(1.5)
  for(const p of log.slice(start).filter(p=>p.msg.startsWith('own:') && p.recipient===3))assert(p.msg.endsWith(':::'))
  await relay(2,0,old.msg,'WHISPER')
  await step(3)
  await resumed('assert(not A.checkingOwn() and not A.active.votes[A.me] and A.active.notes[A.me]=="changed")')
  await step(2)
  await resumed('assert(A.respond("vote",member(1))) assert(A.respond("note","late"))')
  await step(36,p=>p.msg.startsWith('rcpt:'))
  await host('assert(A.active.votes[member(3)]==member(1) and A.active.notes[member(3)]=="late")')
  await resumed('assert(not A.pendingVote() and not A.checkingOwn() and A.active.votes[A.me]==member(1) and A.active.notes[A.me]=="late")')
  await host('locked=true')
  await resumed('assert(A.checkOwn(true))')
  await step(.4)
  const swapped=log.length
  await host('oldGuid=UnitGUID UnitGUID=function(u) return index(u)==3 and "Player-1-999" or oldGuid(u) end locked=false')
  await step(2)
  assert(!log.slice(swapped).some(p=>p.msg.startsWith('own:')))
  await host('UnitGUID=oldGuid')
  for(const {run} of peers)await run('UnitIsGroupAssistant=function() return false end fire("GROUP_ROSTER_UPDATE")')
  await step(6)
  await resumed('assert(not A.checkingOwn() and not A.active.votes[A.me])')
  console.log('PASS',version,'private rejoin, lost receipts, late edits, replay, seat replacement and demotion')
}
try {await burst()} finally {for(const vm of states.splice(0))vm.global.close()}
for(const version of [16001,20505,20506]){
  try {
    await restoreOwn(version)
    await exercise(version)
    for(const mode of [false,true]){
      await delayedActions(version,mode)
      await restartVote(version,mode)
    }
  }
  finally {for(const vm of states.splice(0))vm.global.close()}
}
