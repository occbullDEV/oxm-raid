import {Lua} from 'wasmoon-lua5.1'
import {readFileSync,writeFileSync} from 'node:fs'
import {deflateSync} from 'node:zlib'
import assert from 'node:assert/strict'
// The exports contain local times. One zone, so that exports.json is the same for everybody.
process.env.TZ='Europe/Berlin'
const read=f=>readFileSync(f,'utf8')
const opened=[]
const files=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
async function client(who=1,version=16001){
  const vm=await Lua.create()
  opened.push(vm)
  const run=s=>vm.doString(s)
  await run('A={} who='+who+' version='+version+'\n'+read('tests/wow.lua'))
  for(const f of files){
    vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
    await run('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
  }
  await run('fire("PLAYER_LOGIN") advance(1) out={}')
  return run
}
const code=(d,plan=false)=> {
  const b=Buffer.from(JSON.stringify(d))
  return plan?'OXM:'+b.toString('base64'):deflateSync(b).toString('base64')
}
const put=(d,plan=false)=>'assert(A.import("'+code(d,plan)+'"))'
async function packets(c){
  const data=await c('advance(130) local v=table.concat(out,"\\n") out={} return v')
  return data?data.split('\n'):[]
}
async function deliver(c,from,msgs){
  for(const s of msgs)await c('fire("CHAT_MSG_ADDON","OXMRaid4",'+JSON.stringify(s)+',"RAID","'+from+'") advance(.25)')
}
async function imports(){
  const c=await client()
  await c(put({wishlists:{18832:["Mira Vale|1|1|0","Mira Stone(OS)|1|1|0"]}}))
  await c('assert(A.db.loot.items["18832"][2].os or A.db.loot.items["18832"][1].os)')
  await c(put({wishlists:{18832:["Mira Vale|1|1|1","Mira Vale|1|1|1"]},groups:{1:"raid"}}))
  const {pair,lc}=JSON.parse(read('lab/sample-loot.json'))['16001']
  assert(!pair.includes('='))
  await c('local before=A.db.loot assert(not A.import("'+pair+'\\n'+lc+'") and before==A.db.loot,"Load code silently imported only the first line")')
  await c('assert(A.import("'+pair.slice(0,24)+'\\n'+pair.slice(24)+'"))')
  for(const bad of ["OXME:locked:xyz","OXM:bad","!",code({version:4,assignments:[]},true),
    code({wishlists:{x:["invalid"]}}),code({wishlists:{1:["S|2|1|0"]},x:"a".repeat(850000)})]){
    await c('assert(not A.import("'+bad+'") and A.db.loot.count==2)')
  }
  await c(put({hardreserves:[{id:18832}]}))
  const invalid=[
    '{"wishlists":[]}',
    '{"wishlists":{"18832":[]}}',
    '{"wishlists":{"18832":null,"2835":["Mira Vale|1|1|0"]}}',
    '{"softreserves":{}}',
    '{"hardreserves":{},"softreserves":[]}',
    '{"softreserves":[{"name":"Kato Dawn","items":[]}]}',
    '{"groups":{"1":"raid"},"wishlists":{"18832":["Mira Vale|1|1|0"]}}',
    '{"groups":true,"wishlists":{"18832":["Mira Vale|1|1|1"]}}',
    '{"groups":{"1":"raid"},"wishlists":{"18832":["Mira Vale|1|1|2"]}}',
    '{"wishlists":{"18832":["Mira Vale|1|1|1"]}}',
    '{"groups":{"1":"raid"},"softreserves":[{"name":"Kato Dawn","items":[{"id":18832}]}]}',
    '{"wishlists":{"18832":["Mira Vale|1|1|0"],"18832":["Kato Dawn|1|1|0"]}}',
    '{"wishlists":{"18832":null,"1883\\u0032":["Kato Dawn|1|1|0"]}}',
    '{"wishlists":{"18832":["Mira Vale|1|1|0",null,"Kato Dawn|1|1|0"]}}',
    '{"wishlists":{"18832":["Mira Vale|1|1|0",null]}}',
    '{"hardreserves":[{"id":18832},null]}',
    '{"hardreserves":null,"softreserves":[]}',
    '{"softreserves":[{"name":"Kato Dawn","items":[null]}]}',
    '{"wishlists":{"18832":["Mira Vale|1|1|0"]},"assignments":[],"version":3}',
    '{"wishlists":{"1.8832e4":["Mira Vale|1|1|0"]}}',
    '{"wishlists":{"18832":["Mira Vale|1|1|0"],}}'
  ]
  const plan=code({version:3,scope:"boss",assignments:[{bossName:"Test",sections:[{title:"Tank",slots:[{label:null}]}]}]},true)
  for(const version of [16001,20505,20506]){
    const c=await client(1,version)
    await c(put({hardreserves:[{id:18832}]}))
    await c('assert(A.previewImport("'+plan+'",true))')
    for(const [index,doc] of invalid.entries()){
      for(const text of [doc,deflateSync(doc).toString('base64'),'OXM:'+Buffer.from(doc).toString('base64')]){
        await c(String.raw`local prev,shared,active,plan=A.db.loot,A.shared,A.sweepImport,A.db.plan
          local bad=${JSON.stringify(text)}
          local batch="${plan}\r\n"..bad
          local p,msg,issue=A.previewImport(batch,true)
          assert(not p and issue and issue.line==2,"ambiguous batch ${index} accepted")
          assert(not A.import(bad) and not A.import(batch,true))
          assert(prev==A.db.loot and prev.hard["18832"] and shared==A.shared and active==A.sweepImport and A.db.plan==plan)`)
      }
    }
  }
  console.log('PASS',invalid.length,'malformed loot variants in raw, compressed and OXM single and batch imports per profile')
  await c(`local before=A.db.loot
    assert(before.hard["18832"] and A.priorityCounts(before)=="1 hard reserve")
    assert(not A.import('{"hardreserves":[]}') and A.db.loot==before)
    assert(not A.import('{"hardreserves":[{"id":-1}]}') and A.db.loot==before)
    assert(not A.import('{"hardreserves":[{"id":2}]}\\n{"softreserves":[]}',true) and A.db.loot==before)
  `)
  await c(put({softreserves:[{name:"Mira Vale",items:[{id:18832}]}],hardreserves:[{id:123}]}))
  await c('assert(A.claims(18832)[1].name=="Mira Vale" and A.db.loot.hard["123"])')
  await c(put({version:3,scope:"boss",assignments:[{bossName:"Fíre",sections:[{title:"Tank",slots:[{label:"Main"}]}]}]},true))
  await c('assert(A.db.plan.seats==0)')
  await c(put({v:1,utilities:[{name:"Blessing",type:"paladin"}]},true))
  const named=read('tests/named.txt').trim()
  await c('assert(A.import("'+named+'")) assert(A.db.plan.seats==3 and A.db.plan.incomplete==1) A.show("Plan")')
  console.log("PASS Import, ties, copies, reserves, templates, malformed and oversized codes")
}
async function sync(){
  const h=await client(),u=await client(2),o=await client(3)
  const sections=Array.from({length:60},(_,i)=>({title:String(i),slots:[{player:"Mira Stone",notes:String(i**4)}]}))
  sections.push({title:"Map",sectionType:"map",content:{width:300,height:200,elements:[{x:150,y:50,player:"Mira-Stone",marker:"skull"}]}})
  const d={version:3,assignments:[{bossName:"Boss",sections}]}
  await h(put(d,true)+' assert(A.push())')
  const first=await packets(h)
  assert(first.length>1)
  await deliver(u,"Kato-Dawn",first)
  await u("assert(not A.received)")
  await deliver(u,"Mira-Vale",first.slice(1))
  await u("assert(not A.received)")
  await deliver(u,"Mira-Vale",first.toReversed())
  await u('assert(A.received.pages[1].maps[1].points[1].x==.5) A.show("Plan") assert(A.same(A.me,"Mira-Stone") and not A.same(A.me,"Mira Vale"))')
  await deliver(h,"Mira-Stone",await packets(u))
  await h('assert(A.acks["Mira Stone"])')
  d.assignments[0].bossName="Updated"
  await h(put(d,true)+' assert(A.push())')
  await deliver(u,"Mira-Vale",[...await packets(h),...first])
  await u('assert(A.received.pages[1].title=="Updated")')
  await o('A.request()')
  await deliver(h,"Kato-Dawn",await packets(o))
  await deliver(o,"Mira-Vale",await packets(h))
  await o('assert(A.received.pages[1].title=="Updated")')
  await h('fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))')
  const batch=await packets(h)
  for(const c of [u,o]) await deliver(c,"Mira-Vale",batch)
  await u('assert(A.active.item==18832) A.respond("reply","OS")')
  await deliver(h,"Mira-Stone",await packets(u))
  await u('A.respond("vote","Mira Stone")')
  await deliver(h,"Mira-Stone",await packets(u))
  await h('assert(A.count(A.active,"Mira Stone")==0)')
  await o('A.respond("vote","Mira Stone")')
  await deliver(h,"Kato-Dawn",await packets(o))
  await h('assert(A.count(A.active,"Mira Stone")==1 and A.active.replies["Mira Stone"]=="OS") stale=A.active.id A.close() assert(A.open(A.drops[2])) assert(not A.action("Kato Dawn",stale,"vote","Mira Stone"))')
  await deliver(u,"Mira-Vale",await packets(h))
  await u('assert(A.active.id~="'+await h("return stale")+'")')
  console.log('PASS Three clients, authorization, reordering, loss, rejoin, map, YOU, votes and stale sessions')
}
async function loadRaid(){
  const c=await client()
  await c(`
    for i=4,40 do names[i]={"Raider","Surname"..i} end
    fire("GROUP_ROSTER_UPDATE")
    fire("LOOT_OPENED",false)
    assert(A.open(A.drops[1]))
    local framesBefore=#frames
    for n in pairs(A.units) do
      assert(A.action(n,A.active.id,"reply","BIS"))
      if A.officers[n] then assert(A.action(n,A.active.id,"vote","Mira Stone")) end
    end
    assert(A.count(A.active,"Mira Stone")==2)
    for i=1,100 do A.refresh() end
    assert(#frames==framesBefore)
    local n=0
    for _ in pairs(A.active.replies) do n=n+1 end
    assert(n==40)
  `)
  const batch=await packets(c)
  assert(batch.length<10)
  console.log('PASS 40 responses, 100 redraws with zero new frames, '+batch.length+' packets')
  await c(`
    A.close()
    fire("LOOT_CLOSED")
    fire("LOOT_OPENED",true)
    assert(A.open(A.drops[1]))
    assert(A.give(nil,true))
    fire("LOOT_SLOT_CLEARED",1)
    fire("LOOT_CLOSED")
    advance(7)
    assert(not A.pending and not A.active and not next(A.db.held))
    mode=3
    fire("PARTY_LOOT_METHOD_CHANGED")
    assert(not A.master)
    fire("LOOT_OPENED",true)
    assert(not next(A.drops) and #auto==0)
    fire("LOOT_CLOSED")
    fire("START_LOOT_ROLL",4)
    advance(62)
    assert(not A.rolls[4] and #rolled==0)
  `)
  console.log('PASS Missing bag evidence, group method, no master controls, roll expiry')
}
async function loot(version){
  const c=await client(1,version)
  await c('winner=version==16001 and "Mira Stone" or "Kato"\n'+read("tests/loot.lua"))
  const result={}
  for(const k of ["Gargul","RC","Nota"]) result[k]=await c('return A.export("'+k+'")')
  assert.equal(result.Gargul.split('\n')[1].split(',')[3],'1')
  if(version===16001){
    if(process.argv.includes('--write'))writeFileSync("tests/exports.json",JSON.stringify(result,null,2)+'\n')
    assert.deepEqual(result,JSON.parse(read("tests/exports.json")),'The exports changed. If that is on purpose: node tests/run.mjs --write')
  }
  else await c('assert(A.same("Mira-Home","Mira") and not A.same("Moon-West","Moon-East"))')
  console.log("PASS",version,"loot, timeout, invalid candidate, changed link, auto, assign later, GUID, roll, drill and history")
}
try{
  await imports()
  // Brute force every distinct allocation, including leaving a slot empty.
  // Compare both the unconstrained maximum and every forced slot/winner.
  const fitClient=await client()
  await fitClient(`
    for mask=0,511 do
      local pool={slots={}}
      local best,forced=0,{}
      for i=1,3 do
        pool.slots[i]={}
        forced[i]={}
        for n=1,3 do
          if math.floor(mask/2^((i-1)*3+n-1))%2==1 then pool.slots[i][n]=true end
        end
      end
      for a=0,3 do for b=0,3 do for c=0,3 do
        local picks={a,b,c}
        local used,count,ok={},0,true
        for i,n in ipairs(picks) do
          if n>0 then
            if used[n] or not pool.slots[i][n] then ok=false break end
            used[n],count=true,count+1
          end
        end
        if ok then
          best=math.max(best,count)
          for i,n in ipairs(picks) do forced[i][n]=math.max(forced[i][n] or 0,count) end
        end
      end end end
      for i=1,3 do for n=1,3 do
        local label,kept,possible,other=A.copyFit(pool,i,n)
        assert(kept==forced[i][n] and (not label or possible==best),mask)
        if kept and kept<best then assert(other~=i and forced[other][n]==best,mask)
        else assert(not other,mask) end
      end end
    end
  `)
  console.log('PASS 512 slot eligibility patterns against exhaustive allocations')
  await sync()
  await loadRaid()
  for(const build of [16001,20505,20506]){
    const filter=await client(1,build)
    await filter(`
      C_AddOns={IsAddOnLoaded=function(name) return name=="Gargul" or name=="RCLootCouncil_Classic" end}
      SlashCmdList.OXMRAID("config")
      local function visible(text)
        for _,f in ipairs(frames) do
          if f.shown and f:GetText():find(text,1,true) then return true end
        end
      end
      assert(visible("Gargul + RCLC") and visible("Uncommon"))
      C_AddOns=nil
      IsAddOnLoaded=function(name) return name=="Gargul" end
      GetLootThreshold=function() return nil end
      SlashCmdList.OXMRAID("config")
      assert(visible("Gargul") and visible("Unknown"))
      GetLootThreshold=function() return 2 end
      SlashCmdList.OXMRAID("skip "..link)
      click("Confirm")
      assert(A.db.skipItems[18832])
      fire("LOOT_OPENED",false)
      assert(not next(A.drops) and #given==0 and A.sweep[1].reason=="Skipped by item ID" and A.sweep[2].reason=="Skipped by item ID")
      fire("LOOT_CLOSED")
      local info=GetLootSlotInfo
      GetLootSlotInfo=function() return 1,"",1,nil,5,false end
      fire("LOOT_OPENED",false)
      assert(A.drops[1] and A.drops[2])
      fire("LOOT_CLOSED")
      GetLootSlotInfo=info
      assert(A.import('{"hardreserves":[{"id":18832}],"softreserves":[]}'))
      fire("LOOT_OPENED",false)
      assert(A.drops[1] and A.drops[2])
    `)
    console.log("PASS",build,"skip by link, duplicate drops, legendary and hard reserve exceptions")
    const routes=await client(1,build)
    await routes(read('tests/item-routes.lua'))
    console.log("PASS",build,"local Bank and DE rules, priority and live-copy checks, manual award override")
    const restart=await client(1,build)
    await restart(read('tests/restart-vote.lua'))
    console.log("PASS",build,"restart on the same master or bag copy, frozen rules, queue, timer and stale confirmations")
    for (const player of [1,2]) {
      const auto=await client(player,build)
      await auto(read('tests/autoloot.lua'))
    }
    console.log("PASS",build,"group and solo auto-loot, reserves, reentrancy, slot changes, 40 requests with zero award IDs")
    const group=await client(1,build)
    await group(read('tests/group.lua'))
    console.log("PASS",build,"group calls, localized actual winner, wrong recipient, duplicate rolls, bag ambiguity, expiry and 252-row export cursor")
    const c=await client(1,build)
    await c("showcaseCode="+JSON.stringify(read(build===16001?"tests/CLASSIC_PLUS.txt":"tests/TBC.txt").trim())+"\n"+read("tests/edges.lua"))
    await c(read("tests/duties.lua"))
    console.log("PASS",build,"personal assignment rows, markers and roster entries")
    console.log("PASS",build,"late slot clear, reused roll, disconnected timer, localized ties, canceled and wrong partner, map caps and paired slots")
  }
  await loot(16001)
  await loot(20505)
  await loot(20506)
}finally{
  for(const vm of opened)vm.global.close()
}
