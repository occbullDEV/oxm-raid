import assert from 'node:assert/strict'
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync as file} from 'node:fs'
import {performance} from 'node:perf_hooks'
const read=f=>file(f,'utf8')
const vm=await Lua.create()
const run=s=>vm.doString(s)
try {
  await run('A={} who=1 version=16001\n'+read('tests/wow.lua'))
  for (const f of read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))) {
    vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
    await run('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
  }
  await run(`
    for i=4,40 do names[i]={"Raider","Surname"..i} end
    fire("PLAYER_LOGIN") advance(1) out={}
    fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))
    local first=A.refresh
    paints=0
    A.refresh=function() paints=paints+1 return first() end
    function burst(count)
      for it=1,count do
        for n in pairs(A.units) do
          assert(A.action(n,A.active.id,"reply",(it%2==0 and "MS" or "OS")))
        end
        advance(3)
      end
    end
    burst(4)
    paints=0 out={}
  `)
  const ms=[]
  for(let i=0;i<9;i++){
    const start=performance.now()
    await run('burst(10)')
    ms.push((performance.now()-start)/10)
  }
  const metrics=JSON.parse(await run('local bytes=0 for _,s in ipairs(out) do bytes=bytes+#s end return A.json.encode({paints=paints/90, packets=#out/90, bytes=bytes/90})'))
  console.log('Per synchronized burst of 40 changed responses, 90 bursts, Lua 5.1 WASM')
  console.log({...metrics,medianMs:+ms.sort((a,b)=>a-b)[4].toFixed(3)})
  assert.equal(metrics.paints,1)
  const base=JSON.parse(Buffer.from(read('tests/CLASSIC_PLUS.txt').trim().slice(4),'base64'))
  const raid={...base,assignments:Array.from({length:13},(_,i)=>({...base.assignments[0],bossName:"Raid boss "+i}))}
  vm.ctx.exported='OXM:'+Buffer.from(JSON.stringify(raid)).toString('base64')
  await run('A.close() advance(10) out={} A.show("Plan")')
  const start=performance.now()
  await run('assert(A.import(exported)) A.show("Plan")')
  const loaded=performance.now()
  await run('assert(A.push())')
  const pushed=performance.now()
  const data=await run('return A.json.encode({packets=A.shared.n,bytes=#A.shared.data,positions=A.db.plan.seats})')
  const plans=JSON.parse(data)
  const profiles=JSON.parse(await run(`
    local raw=A.json.encode(A.db.plan)
    local results={}
    for _,level in ipairs({1,3,5,7,9}) do
      local size=#A.zip:EncodeForPrint(A.zip:CompressZlib(raw,{level=level}))
      results[#results+1]={level=level,bytes=size,packets=math.ceil(size/195)}
    end
    return A.json.encode(results)
  `))
  console.log('Same map snapshot, encoded traffic by deflate level',profiles)
  assert(plans.positions>=520&&plans.packets<500)
  assert(plans.packets<profiles[0].packets/2)
  await run('local q=A.shared assert(A.push() and A.shared==q) advance(120)')
  const again=performance.now()
  await run('local q=A.shared assert(A.push() and A.shared.rev>q.rev and A.shared.data==q.data)')
  console.log('Cached explicit re-push, ms',+(performance.now()-again).toFixed(3))
  console.log('13 repeated v3 scenes, gameplay clock excluded',plans,{importMs:Math.round(loaded-start),pushMs:Math.round(pushed-loaded)})
  const large={wishlists:Object.fromEntries(Array.from({length:300},(_,i)=>[String(i+1),Array.from({length:40},(_,j)=>'Raider Surname'+j+'|'+(j+1)+'|1|0')]))}
  vm.ctx.bulk=JSON.stringify(large)
  await run('assert(A.import(bulk)) called=0 C_Item.GetItemNameByID=function(id) called=called+1 return "Cached" end A.show("Priorities") assert(called==10)')
  const pre=performance.now()
  await run('local count=#frames for i=1,100 do A.offset=i*10 A.refresh() end assert(called==1010 and count==#frames)')
  console.log('12,000 claims, 10 name resolutions per page, 100 scrolls took',Math.round(performance.now()-pre),'ms with no new frames')
} finally {vm.global.close()}
