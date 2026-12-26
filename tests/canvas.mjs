// A named plan and a template from one client to the other, with one lost message.
// Optional argument: a file with your own plan code of 16 maps.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8').trim()
const toc=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const vms=[]
async function open(who){
  const vm=await Lua.create()
  vms.push(vm)
  await vm.doString('who='+who+' version=16001 A={}\n'+read('tests/wow.lua')+'\n'+read('lab/bridge.lua'))
  for(const path of toc){
    vm.ctx.src=read('OXMRaid/'+path.replaceAll('\\','/'))
    await vm.doString('assert(loadstring(src,"@'+path.replaceAll('\\','/')+'"))("OXMRaid",A)')
  }
  await vm.doString('print=function() end boot() advance(2) out={}')
  return vm.ctx
}
try {
  const host=await open(1),peer=await open(2)
  const shots=()=>JSON.parse(peer.snapshot())
  const texts=items=>items.map(o=>o.text?.replace(/\|c[0-9a-f]{8}|\|r/ig,'')).filter(Boolean)
  const inspect=async(named,expected)=>{
    await vms[1].doString('A.show("Plan")')
    const page=shots()
    const labels=texts(page)
    assert(page.some(o=>o.clip&&o.w===1180&&o.h===668))
    assert(!labels.some(l=>l.includes("labels hidden")))
    assert.equal(labels.includes('Bram'),named)
    assert.equal(labels.includes('Briar'),named)
    assert.equal(labels.filter(x=>x==="Heaven's Wrath").length,4)
    for(const element of JSON.parse(read('tests/bandalar-input.json')).steps[0].elements){
      if(element.type==='text')assert(labels.includes(element.text))
    }
    const rings=page.filter(o=>o.sprite==='zone-ring')
    assert.equal(rings.length,3)
    const boss=page.find(o=>o.room?.startsWith('boss-fv_hyjal_summit_bandalar')||o.sprite?.startsWith('boss-fv_hyjal_summit_bandalar'))
    assert(boss)
    assert(Math.abs(boss.x+boss.w/2-(962-250)*1180/1130)<.1)
    assert.equal(page.filter(o=>o.art===252174).length,4)
    assert.equal(page.filter(o=>o.sprite==='map-facing').length,1)
    assert(page.some(o=>o.room?.includes('floorplan')))
    const maps=await vms[1].doString('local count=0 for i,p in ipairs(A.received.pages) do for j,m in ipairs(p.maps) do assert(m.room and m.units and A.map.room(m.room)) A.page=i A.step=j A.wide=true A.refresh() assert(A.map.last==m and #snapshot()>0) count=count+1 end end return count')
    assert.equal(maps,expected)
    if(named){
      const name=(items,str)=>items.find(o=>o.text?.includes(str))
      const original=name(page,'Silverfern')
      await vms[1].doString('function measureCaption(face,size,str) return str=="Silverfern" and 70 or 30 end A.map.last=nil A.refresh()')
      const fitted=shots()
      const long=name(fitted,'Silverfern')
      assert.equal(long.x,original.x)
      assert.equal(long.y,original.y)
      assert(long.size<original.size && long.size>=original.size*.8)
      assert.equal(name(fitted,'Ash').size,name(page,'Ash').size)
      assert(long.x+long.w<name(fitted,'Ash').x-16)
      await vms[1].doString('realName=A.me A.me="Bram" A.map.last=nil A.refresh()')
      assert(texts(shots()).includes('YOU'))
      await vms[1].doString('A.me=realName A.map.last=nil A.refresh()')
    }
    await vms[1].doString('local m=A.received.pages[1].maps[1] local z=m.zones[1] z.ring=true assert(not pcall(A.map.validateGroups,A.received.pages[1])) z.ring=nil')
  }
  for(const [path,named,maps] of [['tests/bandalar-template.txt',false,1],['tests/bandalar.txt',true,1],...(process.argv[2]?[[process.argv[2],false,16]]:[])]){
    const code=read(path)
    assert(code.startsWith('OXM:'))
    host.showcase(code)
    const n=await vms[0].doString('assert(A.push()) return A.shared.n')
    let dropped=false,ack=false
    for(let i=0;i<960&&!ack;i++){
      for(const [a,b,from] of [[host,peer,'Mira Vale'],[peer,host,'Mira Stone']]){
        for(const msg of a.pulse().split('\n').filter(Boolean)){
          assert(Buffer.byteLength(msg)<=246)
          if(a===host&&!dropped&&msg.startsWith('plan:')){dropped=true;continue}
          b.eventsIn(from,msg)
        }
      }
      ack=await vms[0].doString('return A.acks["Mira Stone"]==true')
    }
    assert(ack,'No acknowledgement for '+n+' packets')
    assert(dropped,'Failure injection missed')
    await inspect(named,maps)
    console.log('PASS',named?'named':'template',maps,'rendered maps,',n,'plan chunks, one loss repaired, acknowledged')
  }
} finally {for(const vm of vms)vm.global.close()}
