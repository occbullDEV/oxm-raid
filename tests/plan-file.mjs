import assert from 'node:assert/strict'
import {planSource,planText} from '../lab/plan-file.mjs'
import {readFileSync} from 'node:fs'

const text=value=>new File([value],'export.txt',{lastModified:1})
const plan=(note,fileScope)=>'OXM:'+Buffer.from(JSON.stringify({
  version:3,scope:'raid',addon:1,incomplete:0,assignments:[{note}],fileScope
})).toString('base64')
const a=plan('A'),b=plan('B')
assert.equal(await planText(text('\ufeff'+a+'\r\n')),a)
for(const value of ['OXM:!','OXME:secret','OXM:e30',a+'\n'+b,'A'.repeat(1050001),new Uint8Array([0xff])]){
  await assert.rejects(planText(text(value)))
}
await assert.rejects(planText(new File([a],'export.lua')))
let state,retired=0,calls=0,readCount=0,next=a,between=()=>{}
const handle={getFile:async()=>{readCount++;if(!next)throw new Error('Removed');return text(next)}}
const watcher=planSource({
  check(code){calls++;return code===a?'A':code===b?'B':''},
  update(s){state=s},
  retire(){retired++},
  wait:()=>between()
})
await watcher.open(null,handle)
assert.equal(state.message,'A')
assert.equal(readCount,2)
assert.equal(await watcher.current(),a)
await watcher.poll()
assert.equal(readCount,3)
await watcher.toggle(true)
await watcher.poll()
assert.equal(calls,1)
const old=retired
next=b
await watcher.poll()
assert.equal(state.message,'B')
assert.equal(retired,old+1)
assert.equal(await watcher.current(),b)
next=a
assert.equal(await watcher.current(),undefined)
assert.equal(state.message,'A')
next=b
between=()=>{next=a}
await watcher.poll()
assert.equal(state.state,'error')
assert.equal(await watcher.current(),undefined)
between=()=>{}
await watcher.poll()
assert.equal(state.message,'A')
next='OXM:e30='
await watcher.poll()
assert.equal(state.ready,false)
next=null
await watcher.poll()
assert.equal(state.state,'error')
let resume
next=b
between=()=>new Promise(resolve=>{resume=resolve})
const pending=watcher.poll()
await new Promise(setImmediate)
assert.equal(state.state,'reading')
watcher.toggle(false)
resume()
await pending
assert.equal(state.watch,false)
assert.equal(state.message,'B')
next=a
const replaced=watcher.toggle(true)
await new Promise(setImmediate)
assert.equal(state.state,'reading')
await watcher.open(text(a))
resume()
await replaced
assert.equal(state.canWatch,false)
assert.equal(await watcher.current(),a)
watcher.reset()
assert.equal(await watcher.current(),undefined)
const first=plan('É','a'.repeat(64)),second=plan('B','a'.repeat(64))
const other=plan('A','a'.repeat(63)+'b')
const linked=planSource({
  check:()=>'Garr', update:s=>{state=s}, retire:()=>{retired++}, wait:async()=>{}
})
next=first
await linked.open(null,handle)
await linked.toggle(true)
assert.equal(await linked.current(),first)
next=other
assert.equal(await linked.current(),undefined)
assert.equal(state.ready,false)
assert.match(state.message,/raid or split/i)
for(next of [a,plan('A',null),plan('A','bad'),other]){
  await linked.poll()
  assert.equal(state.ready,false)
  assert.equal(state.state,'error')
}
next=second
await linked.poll()
assert.equal(await linked.current(),second)
await linked.open(text(other))
assert.equal(await linked.current(),other)
next=a
await linked.open(null,handle)
next=first
await linked.toggle(true)
assert.equal(state.ready,false)
console.log('PASS Studio pins linked file through invalid saves, rechecks Stage and allows a deliberate switch')
const raid=(raidInstance,note,instance=raidInstance)=>'OXM:'+Buffer.from(JSON.stringify({
  version:3,scope:'raid',raidInstance,assignments:[{raidInstance:instance,note}]
})).toString('base64')
next=raid('fv_hyjal_summit','A')
await linked.open(null,handle)
await linked.toggle(true)
for(next of [raid('molten_core','A'),raid('fv_hyjal_summit','A','other'),a]){
  await linked.poll()
  assert.equal(state.ready,false)
}
next=raid('fv_hyjal_summit','B')
await linked.poll()
assert.equal(await linked.current(),next)
const lab=readFileSync('OXM-Raid-Lab.html','utf8')
for(const key of ['companion/plan-scope.mjs','lab/plan-file.mjs','lab/plan-ui.js']){
  const code=readFileSync(key,'utf8').replace(/^import .*\n/,'').replace(/^export /gm,'')
  assert(lab.includes(code),'Rebuild lab for '+key)
}
console.log('PASS local plan file, same size/time rewrite, interrupted save, stale review, revocation and reset')
