// Boss and add portraits: every listed picture exists, and a plan from a newer website still finds one.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync,readdirSync} from 'node:fs'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8')
const listed=[...read('OXMRaid/Art.lua').split('A.portraits={')[1].split('\n}')[0].matchAll(/\["([^"]+)"\]/g)].map(m=>m[1])
const files=readdirSync('OXMRaid/Media').filter(f=>/^(boss|add)-/.test(f)).map(f=>f.slice(0,-4))
assert.deepEqual([...listed].sort(),files.sort(),'Art.lua and the files in Media differ')

const vm=await Lua.create()
try{
  await vm.doString('who=1 version=16001 A={}\n'+read('tests/wow.lua'))
  for(const f of read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))){
    vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
    await vm.doString('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
  }
  await vm.doString('print=function() end fire("PLAYER_LOGIN") advance(1)')
  const art=async portrait=>{
    const plan={version:3,assignments:[{bossName:'Test',sections:[{sectionType:'map',title:'Map',content:{width:100,height:100,
      elements:[{type:'boss',x:50,y:50,size:20,bossPortrait:'/boss-portrait/'+portrait+'.webp'}]}}]}]}
    return vm.doString('assert(A.import("OXM:'+Buffer.from(JSON.stringify(plan)).toString('base64')+'")) return A.db.plan.pages[1].maps[1].points[1].art')
  }
  const name='fv_hyjal_summit_elder_minderel'
  assert.equal(await art(name+'_v4'),name+'_v4')
  assert.equal(await art(name+'_v12'),name+'_v4','A newer version shows the newest picture the addon has')
  assert.equal(await art('illidan'),'illidan')
  assert.equal(await art('illidan_v2'),'illidan')
  assert.equal(await art('nobody_v2'),null)
}finally{vm.global.close()}
console.log('PASS',files.length,'portraits, newer versions fall back')
