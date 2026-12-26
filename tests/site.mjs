import {Lua} from 'wasmoon-lua5.1'
import {readFileSync} from 'node:fs'
import {deflateSync} from 'node:zlib'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8')
const files=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const facade=read('tests/wow.lua')+'\n'+read('tests/world.lua')
const now=1800000001
const iso=s=>new Date(s*1000).toISOString()
const scopeA='a'.repeat(64),scopeB='b'.repeat(64)
const oxm=d=>'OXM:'+Buffer.from(JSON.stringify(d)).toString('base64')
const zip=d=>deflateSync(Buffer.from(JSON.stringify(d))).toString('base64')
const wrap=d=>'oxs2:'+Buffer.from(typeof d==='string'?d:JSON.stringify(d)).toString('base64')

function data(version){
  const me=version===16001?{name:'Mira Vale'}:{name:'Mira'}
  const other=version===16001?'Mira Stone':'Kato'
  const plan=(scope,title='Archimonde')=>oxm({version:3,scope:'raid',addon:1,splitScope:scope,
    assignments:[{bossName:title,sections:[{title:'Tank',slots:[{player:me.name}]}]}]})
  const roster=(...names)=>oxm({version:1,type:'roster',expansion:version===16001?'CLASSIC_PLUS':'TBC',raidSize:version===16001?20:25,
    entries:names.map((name,position)=>({position,name,class:'MAGE'}))})
  const council=(...rows)=>zip({groups:{1:'raid'},wishlists:Object.fromEntries(rows.map(([id,name])=>[id,[name+'|1|1|1']]))})
  const raid=(id,scope,more={})=>({splitId:id,name:'Raid '+id,raidInstance:'hyjal_summit',startsAt:iso(now-600),splitScope:scope,revision:'r1',
    plan:plan(scope),loot:[council(['18832',other])],roster:roster(me.name,other),...more})
  const site=(raids,more={})=>({v:2,at:now-60,expires:now+86400,app:'1.0.0',account:{name:'Mira'},
    uploads:{awards:{ids:[]},at:now-60},raids,...more})
  return {me,other,plan,roster,council,raid,site}
}
async function client(version,source,body,before=''){
  const vm=await Lua.create()
  try{
    vm.ctx.source=source
    await vm.doString('A={} who=1 version='+version+'\n'+facade+'\nraidWorld() place[1]="Hyjalgipfel" print=function() end')
    // Data.lua runs first, as an optional dependency.
    if(source!==null)await vm.doString('OXMRaidSite=source')
    for(const f of files){
      vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
      await vm.doString('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
    }
    await vm.doString(before+'\nfire("PLAYER_LOGIN") advance(1)\n'+(before?'':'notices={} local n=A.notice A.notice=function(m,...) notices[#notices+1]=m return n(m,...) end'))
    await vm.doString('other='+JSON.stringify(version===16001?'Mira Stone':'Kato')+'\n'+body)
  }catch(e){throw new Error(version+': '+e.message+'\n'+body.slice(0,300))}
  finally{vm.global.close()}
}
for(const version of [16001,20505,20506]){
  const k=data(version)
  const one=wrap(k.site([k.raid('one',scopeA)]))

  // The shipped file and a missing folder are both simply empty.
  for(const none of [null,''])
    await client(version,none,`assert(A.site.status().state=="none" and #A.site.raids()==0 and not A.site.match())
      assert(A.site.pending().count==0 and not A.site.load("one") and not OXMRaidSite)
      fire("PLAYER_ENTERING_WORLD",true,false) advance(5)`)

  // Load, counters, manual paste afterwards.
  await client(version,one,`
    local s=A.site.status()
    assert(s.state=="ok" and s.account=="Mira" and s.raids==1 and s.age>=60 and s.age<65 and not s.auto and not OXMRaidSite)
    local r=A.site.raids()[1]
    assert(r.name=="Raid one" and r.instanceName=="Hyjal Summit" and r.plan and r.roster and r.loot and r.startsAt==${now-600})
    local p=A.site.pending("one")
    assert(p.count==3 and p.plan and p.roster and p.loot and A.site.match().splitId=="one")
    assert(not A.db.plan and not A.db.loot)
    assert(A.site.load("one",{"loot"}))
    assert(A.db.loot.items["18832"][1].name==other and not A.db.plan and A.site.pending("one").count==2)
    assert(A.site.load("one",{plan=true}))
    assert(A.site.pending().count==1 and A.site.pending().roster)
    assert(A.db.plan.splitScope=="${scopeA}" and #A.db.plan.pages==1)
    -- Loot came before the plan it belongs to and must not end up paused.
    assert(not A.db.loot.splitChanged and not A.db.stale and A.db.loot.planScope=="${scopeA}")
    A.site.load("one")
    assert(A.site.pending("one").count==0 and #A.db.plan.pages==2 and not A.db.loot.splitChanged and not A.db.stale)
    assert(A.site.load("one",{"roster"}) and #A.db.plan.pages==2 and A.site.pending().count==0)
    assert(A.import(${JSON.stringify(k.plan(scopeA,'Mine'))}))
    assert(A.site.pending().count==2 and not A.site.pending().loot)
    assert(not A.site.load("two") and not A.site.load("one",{}))`)

  // Removed council picks need the usual review.
  const less=wrap(k.site([k.raid('one',scopeA,{loot:[k.council(['999',k.other])]})]))
  await client(version,less,`
    assert(A.import(${JSON.stringify(k.plan(scopeA))}) and A.import(${JSON.stringify(k.council(['18832',k.other]))}))
    local old=A.db.loot
    local ok,msg,preview=A.site.load("one",{"loot"})
    assert(ok==nil and msg and preview.site and preview.reviewPicks and A.db.loot==old)
    assert(A.site.pending("one").loot)
    assert(preview.valid("anything") and preview.apply(""))
    assert(A.db.loot.items["999"] and not A.db.loot.items["18832"] and not A.site.pending("one").loot)
    assert(not preview.apply())`)

  // Never during a vote, in practice, or for another raid's plan.
  await client(version,one,`
    fire("LOOT_OPENED",false)
    assert(A.open(A.drops[1]) and A.active)
    local ok,msg=A.site.load("one")
    assert(ok==false and msg:find("vote") and not A.db.plan and not A.db.loot)
    A.site.setAuto(true)
    assert(not A.db.plan)
    A.close()
    fire("LOOT_CLOSED")
    assert(A.db.plan and A.db.loot)`)
  await client(version,one,`A.toggleDemo() assert(A.demo and A.site.load("one")==false and not A.site.match())`)
  await client(version,one,`
    assert(A.import(${JSON.stringify(k.plan(scopeB))}))
    local ok,msg=A.site.load("one",{"loot"})
    assert(ok==false and msg:find("assignments") and not A.db.loot)`)
  await client(version,wrap(k.site([k.raid('one',scopeB,{plan:k.plan(scopeA)})])),`
    assert(A.site.load("one")==false and not A.db.plan)`)
  // Codes in the wrong field are refused as a whole.
  for(const wrong of [{plan:k.council(['1',k.other])},{loot:[k.plan(scopeA)]},{plan:'OXM:%%%'},{plan:oxm({type:'council',version:1,forever:version===16001,voters:['Mira'],noSelf:false})}])
    await client(version,wrap(k.site([k.raid('one',scopeA,wrong)])),`
      local policy=A.policy
      for _,part in ipairs({"plan","loot"}) do A.site.load("one",{part}) end
      assert(A.policy==policy and not (A.db.plan and A.db.loot))`)

  // Load my raid automatically.
  await client(version,one,`fire("PLAYER_ENTERING_WORLD",true,false) advance(5) assert(not A.db.plan and not A.db.loot)`)
  await client(version,one,`
    A.db.siteAuto=true
    InCombatLockdown=function() return true end
    fire("PLAYER_ENTERING_WORLD",true,false) advance(5)
    assert(not A.db.plan)
    InCombatLockdown=function() return false end
    fire("PLAYER_REGEN_ENABLED")
    assert(A.db.plan and A.db.loot and A.site.pending().count==0)
    local said=#notices
    assert(A.import(${JSON.stringify(k.plan(scopeA,'Mine'))}))
    fire("PLAYER_ENTERING_WORLD",false,false) advance(5)
    assert(A.db.plan.pages[1].title=="Mine" and #notices==said)`)
  await client(version,less,`
    A.db.siteAuto=true
    assert(A.import(${JSON.stringify(k.plan(scopeA))}) and A.import(${JSON.stringify(k.council(['18832',k.other]))}))
    fire("PLAYER_ENTERING_WORLD",true,false) advance(5)
    assert(A.db.loot.items["18832"] and notices[#notices]:find("review"))`)
  await client(version,one,`
    A.db.siteAuto=true
    A.received=A.plan({version=3,scope="raid",addon=1,splitScope="${scopeA}",assignments={{bossName="Leader",sections={{title="Tank",slots={{player=A.me}}}}}}})
    local shared=A.received
    fire("PLAYER_ENTERING_WORLD",false,false) advance(5)
    assert(A.received==shared and not A.db.plan and A.db.loot)`)

  // Which raid fits now.
  const far=k.raid('later',scopeB,{startsAt:iso(now+86400)})
  const match=async(raids,expected,before='')=>client(version,wrap(k.site(raids)),before+`
    local m=A.site.match() assert((m and m.splitId)==${expected?JSON.stringify(expected):'nil'},m and m.splitId)`)
  await match([far,k.raid('one',scopeA)],'one')
  await match([far],null)
  await match([k.raid('one',scopeA,{roster:k.roster(k.other)})],null)
  await match([k.raid('one',scopeA,{roster:null})],'one')
  await match([k.raid('one',scopeA,{roster:null,plan:null})],null)
  await match([k.raid('one',scopeA,{raidInstance:'black_temple'})],null)
  await match([k.raid('one',scopeA,{startsAt:iso(now-9*3600)})],null)
  await match([k.raid('one',scopeA,{startsAt:null})],null)
  await match([k.raid('one',scopeA)],'one','place={"Shattrath","none",0,"",0,0,false,530}')
  await match([k.raid('one',scopeA),k.raid('two',scopeB)],null,'place={"Shattrath","none",0,"",0,0,false,530}')
  await match([k.raid('one',scopeA),k.raid('two',scopeB,{raidInstance:'black_temple'})],'two','place[8]=564')
  await match([k.raid('one',scopeA)],null,'place[2]="party"')
  await match([k.raid('one',scopeA,{raidInstance:'fv_barrow_deeps'})],'one','place={"Die Tiefen","raid",3,"",10,0,false,9999}')
  for(const start of ['2027-01-15T10:00:01+02:00','2027-01-15T08:00:01.000Z',now])
    await client(version,wrap(k.site([k.raid('one',scopeA,{startsAt:start})])),`assert(A.site.raids()[1].startsAt==${now},A.site.raids()[1].startsAt)`)

  // Expired data shows its age but offers nothing.
  await client(version,wrap(k.site([k.raid('one',scopeA)],{expires:now-5})),`
    assert(A.site.status().state=="expired" and A.site.status().account=="Mira" and #A.site.raids()==0)
    assert(not A.site.match() and A.site.load("one")==false and A.site.pending("one").count==0)`)

  // Garbage. Nothing may fail, and nothing may reach the imports.
  const good=k.site([k.raid('one',scopeA)])
  const evil='"]] os.exit() --|cffff0000|Hx|h\n'
  const bad=[one.slice(0,-3),one.slice(0,5+Math.floor(one.length/8)*4),one.slice(5),'oxs3:'+one.slice(5),'oxs2:','oxs2:====','x',
    'oxs2:'+'A'.repeat(5_000_000),wrap('['.repeat(200000)),wrap('null'),wrap('7'),wrap('{"v":2'),
    wrap({...good,v:3}),wrap({...good,raids:{a:1}}),wrap({...good,raids:'x'}),wrap({...good,at:'soon'}),wrap({...good,expires:null}),
    wrap({...good,account:'x'}),wrap({...good,account:{name:7}}),wrap({...good,uploads:7}),wrap({...good,uploads:{awards:{ids:[7]}}}),
    wrap(k.site([k.raid('one',scopeA),k.raid('one',scopeA)])),wrap(k.site(Array.from({length:101},(_,i)=>k.raid('r'+i,scopeA)))),
    ...[{splitId:7},{splitId:evil},{name:{}},{plan:7},{loot:'x'},{loot:[{}]},{roster:[]},{splitScope:'x'},{startsAt:'2026-99-99T00:00:00Z'},{raidInstance:{}},{revision:{}}]
      .map(x=>wrap(k.site([k.raid('one',scopeA,x)])))]
  for(const [i,text] of bad.entries())
    await client(version,text,`assert(A.site.status().state=="invalid" and #A.site.raids()==0,"garbage ${i}: "..A.site.status().state)
      assert(A.site.load("one")==false and not A.site.match() and not A.db.plan)`)
  for(const value of ['7','{}','true'])
    await client(version,null,'assert(A.site.status().state=="invalid")','OXMRaidSite='+value)
  await client(version,wrap(k.site([k.raid('one',scopeA,{name:evil})])),`
    assert(A.site.status().state=="ok" and not A.site.raids()[1].name:find("[|%c]"))`)

  // Confirmed uploads and a smaller history.
  const ids=wrap(k.site([],{uploads:{awards:{ids:['a1','a3','gone']},at:now}}))
  const saved=`OXMRaidDB={held={},batchNumber=4,lastUpload=4,history={
      {id="a1",item=1,title="x",player="Mira",response="MS",at=1799999000},
      {id="a2",item=1,title="x",player="Mira",response="MS",at=1799999000},
      {id="a3",item=1,title="x",player="Mira",response="OS",at=1799999000,uploaded=4}}}`
  await client(version,ids,`
    local h=A.db.history
    assert(h[1].uploaded==true and h[2].uploaded==nil and h[3].uploaded==true and not A.db.lastUpload)
    assert(A.site.status().confirmed==2)
    assert(#A.historyPreview().groups.unsent==1)`,saved)
  // Corrections the site took over, kept or deleted.
  const fate=wrap(k.site([],{uploads:{awards:{ids:[],fixed:[{id:'b1',player:'Kato',response:'MS'},{id:'b2',player:'Kato',response:'OS'}],kept:['b3'],deleted:['b4']},at:now}}))
  const fix='uploaded=true,at=1799999000,item=1,title="x",fixes={{at=1799999001,by="Mira",field="player",was="Mira",now="Kato",sent=true}}'
  await client(version,fate,`
    local h=A.db.history
    local function says(row) return (A.awardState(row):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
    assert(says(h[1])=="On oxm.gg",says(h[1]))
    assert(says(h[2])=="Changed here","a newer change still waits")
    assert(says(h[3])=="Changed here" and select(2,A.awardState(h[3])):find("stayed as it is there"))
    assert(select(2,A.awardState(A.db.deletedAwards[1])):find("Gone from oxm.gg too"))`,
    `OXMRaidDB={held={},history={{id="b1",player="Kato",response="MS",${fix}},{id="b2",player="Kato",response="MS",${fix}},{id="b3",player="Kato",response="MS",${fix}}},
      deletedAwards={{id="b4",player="Mira",response="MS",uploaded=true,at=1799999000,item=1,title="x",deleted={at=1799999001,by="Mira",sent=true}}}}`)
  await client(version,null,`
    local h=A.db.history
    assert(#h==2005,#h)
    assert(h[1].id=="n3" and h[6].id=="n11" and h[#h].id=="n2010")
    assert(not h[1].gear and not h[1].decision and h[1].votes==3 and h[#h].gear and h[#h].decision)
    assert(A.pruneHistory(A.db)==0)`,`OXMRaidDB={held={},history={}}
    for i=1,2010 do OXMRaidDB.history[i]={id="n"..i,item=1,title="x",player="Mira",response="MS",votes=3,gear="g",decision={},
      at=i<1000 and 1700000000 or 1799999000,uploaded=not (i==3 or i==5 or i==6 or i==8 or i==10) or nil} end`)
  // The older single-plan inbox still works beside it.
  await client(version,one,`
    OXMRaidInbox={guild="g",split="s",character=A.guid,build=${version},revision=1,expires=GetServerTime()+600,code=${JSON.stringify(k.plan(scopeA,'Inbox'))}}
    assert(A.site.load("one") and A.hasInbox())
    local _,apply=A.reviewPlan()
    assert(apply() and A.db.plan.pages[1].title=="Inbox" and A.site.pending("one").plan)`)
  // A full file has to be read during the loading screen.
  const big=k.raid('one',scopeA)
  big.loot=[]
  big.plan='OXM:'+'A'.repeat(1_000_000)
  const start=performance.now()
  await client(version,wrap(k.site([big,{...big,splitId:'two'}])),'assert(A.site.status().raids==2)')
  console.log('PASS',version,'site data,',bad.length,'damaged files, 2.7 MB read in',Math.round(performance.now()-start),'ms')
}
for(const [file,name] of [['Data','OXMRaidSite'],['Wanted','OXMRaidWanted']])
  assert.equal(read('OXMRaid_Site/'+file+'.lua').trim(),name+'=""')
const interfaces=f=>read(f).match(/^## Interface.*$/gm).join('\n')
for(const f of ['OXMRaid_Site/OXMRaid_Site.toc','OXMRaid_Data/OXMRaid_Data.toc']){
  assert.equal(interfaces(f),interfaces('OXMRaid/OXMRaid.toc'))
  assert(!read(f).includes('LoadOnDemand'))
}
