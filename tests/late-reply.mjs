// A raider can change their response after the host opens the confirmation.
// Click the actual host widgets and deliver the late reply via CHAT_MSG_ADDON.
import {strict as assert} from 'node:assert'
import {readFileSync} from 'node:fs'
import {Lua} from 'wasmoon-lua5.1'

const read=file=>readFileSync(file,'utf8')
const files=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const clean=s=>(s||'').replace(/\|T[^|]+\|t|\|cff[\da-f]{6}|\|r/ig,'').trim()

async function check(version,group) {
  const vm=await Lua.create()
  try {
    const c=vm.ctx
    c.version=version
    c.who=1
    await vm.doString('A={}\n'+read('tests/wow.lua')+'\n'+read('lab/bridge.lua'))
    for (const file of files) {
      c.src=read('OXMRaid/'+file.replaceAll('\\','/'))
      await vm.doString('assert(loadstring(src,"@'+file.replaceAll('\\','/')+'"))("OXMRaid",A)')
    }
    c.boot()
    await vm.doString(`
      function GetLootSlotInfo() return 1,"",1,nil,5,false end
      function GetLootRollItemInfo() return nil,nil,nil,5,nil,true,true end
    `)
    const widgets=()=>JSON.parse(c.snapshot())
    const sees=text=>assert(widgets().some(o=>clean(o.text).includes(text)),text)
    const find=(all,label)=>all.find(b=>b.click && all.some(t=>t.p===b.i
      && (clean(t.text)===label || label==='Award' && clean(t.text).startsWith('Award to '))))
    function click(label) {
      const all=widgets()
      const button=find(all,label)
      assert(button,'Missing '+label)
      c.labClick(button.i)
    }
    if(group) {
      c.beginRoll()
      click('Roll now')
      click('Council')
    } else {
      c.openDrops()
      click('Start vote')
    }
    const name=c.unitNameForLab(2)
    const id=await vm.doString('return A.active.id')
    const action=group?'Call winner':'Award'
    function rejected(reason) {
      sees(reason)
      assert(!widgets().some(o=>clean(o.text)==='Confirm'),'stale confirmation remained enabled')
      click('Back')
    }
    function reply(seq,answer) {
      c.eventsIn(name,`reply:${id}:${seq}:${answer}`)
      c.pulse()
    }
    const second=c.unitNameForLab(3)
    c.pair=JSON.stringify({wishlists:{18832:[name+'|1|1|1',second+'|1|1|1','Absent|1|1|1','Absent|1|1|1']},groups:{1:'Lab'}})
    await vm.doString(`
      local candidate=GetMasterLootCandidate
      scans=0
      function GetMasterLootCandidate(slot,i)
        scans=scans+1
        if emptyList or (i==8 and excluded) then return end
        return candidate(slot,i)
      end
      function UnitIsConnected(u) return not (offline and u=="raid3") end
      assert(A.import(pair))
      advance(.5) A.refresh()
    `)
    sees('Council pick: 2 players')
    sees('1 to check')
    await vm.doString(`
      assert(A.action(unitNameForLab(2),A.active.id,"reply","Pass"))
      assert(A.action(unitNameForLab(3),A.active.id,"vote",unitNameForLab(2)))
      advance(.5)
      A.refresh()
    `)
    sees('Council pick: '+second)
    sees('2 to check')
    assert.equal(await vm.doString('return scans'),group?0:40)
    click(second)
    click(action)
    sees('Choose a reason')
    assert(!find(widgets(),'Confirm'))
    click('Main spec')
    await vm.doString('offline=true fire("UNIT_CONNECTION","raid3") advance(.1) A.refresh()')
    rejected('Player went offline')
    sees('Council pick cannot get it')
    sees('Offline')
    assert.equal(await vm.doString('return #given==0 and not A.active.call and not A.pending'),true)
    await vm.doString('offline=false fire("UNIT_CONNECTION","raid3") advance(.1) A.refresh()')
    sees('Council pick: '+second)
    if(!group){
      click(action)
      sees('Choose a reason')
      assert(!find(widgets(),'Confirm'))
      click('Main spec')
      await vm.doString('excluded=true')
      click('Confirm')
      sees('Not eligible')
      sees('Council pick cannot get it')
      assert.equal(await vm.doString('return #given'),0)
      await vm.doString('emptyList=true fire("LOOT_SLOT_CHANGED",1) advance(.1) A.refresh()')
      sees('Check slot')
      sees('Council pick cannot get it')
      await vm.doString('emptyList=false excluded=false fire("LOOT_SLOT_CHANGED",1) advance(.1) A.refresh()')
      sees('Council pick: '+second)
    }
    await vm.doString('SlashCmdList.OXMRAID("item "..link)')
    sees('#18832')
    sees('No raid match')
    sees('Passed')
    sees(group?'In group':'Eligible')
    await vm.doString('SlashCmdList.OXMRAID("item 111")')
    sees('No wishes imported')
    await vm.doString('SlashCmdList.OXMRAID("item 18832")')
    sees('4 entries')
    click('Back to loot')
    await vm.doString('A.active.replies[unitNameForLab(2)]=nil A.choice=nil A.refresh()')
    if(group)assert.equal(await vm.doString('return scans'),0)
    await vm.doString(`
      local r=A.active
      local voter,target=unitNameForLab(3),unitNameForLab(2)
      assert(A.action(voter,r.id,"vote",target))
      local assistant=UnitIsGroupAssistant
      UnitIsGroupAssistant=function() return false end
      assert(not A.action(voter,r.id,"vote",voter),"demoted voter accepted before roster update")
      assert(A.count(r,target)==0,"demoted vote still counted")
      fire("GROUP_ROSTER_UPDATE")
      UnitIsGroupAssistant=assistant
      fire("GROUP_ROSTER_UPDATE")
      assert(not next(r.votes))
      assert(A.action(voter,r.id,"vote",target))
      assert(not A.awardInfo(target) and A.awardInfo(target,"OS").reply=="Waiting")
      local function blocked(expected)
        local ok,why
        if A.drop.roll then ok,why=A.group.call(r,A.me,true)
        else ok,why=A.give(nil,true) end
        assert(not ok and why:find(expected,1,true) and not A.pending and not r.call and #given==0,why)
      end
      blocked("Legendary")
      A.drop.quality=nil
      blocked("Unknown quality")
      A.drop.quality=5
    `)
    click(group?'Collect later':'Assign later')
    sees("Legendary")
    sees("18832")
    click('Back')
    const replace=async winner=>{
      c.lc=JSON.stringify({wishlists:{18832:[winner+'|1|1|1']},groups:{1:'Lab'}})
      await vm.doString('assert(A.import(lc)) advance(.5) A.refresh()')
    }
    await replace(name)
    sees('Council pick: '+name)
    click(name)
    click(action)
    sees('Choose a reason')
    assert(!find(widgets(),'Confirm'))
    click('Main spec')
    await replace(second)
    rejected('Priorities or roster changed')
    assert.equal(await vm.doString('return #given==0 and not A.pending and A.active and not A.active.call'),true)
    sees('Council pick: '+second)
    click(second)
    click(action)
    sees('Choose a reason')
    assert(!find(widgets(),'Confirm'))
    click('Main spec')
    await vm.doString('saved=table.remove(names,3) fire("GROUP_ROSTER_UPDATE")')
    sees('Council pick cannot get it')
    await vm.doString('names[3]=saved fire("GROUP_ROSTER_UPDATE")')
    sees('Council pick: '+second)
    rejected('Priorities or roster changed')
    assert.equal(await vm.doString('return #given==0 and not A.pending and A.active and not A.active.call'),true)
    await replace(name)
    reply(1,'OS')
    click(name)
    click(action)
    reply(2,'Pass')
    assert.equal(await vm.doString('return A.active.replies[unitNameForLab(2)]'),'Pass')
    rejected('Response changed')
    assert.equal(await vm.doString('return #given==0 and not A.pending and A.active and not A.active.call and #A.db.history==0'),true,action+' accepted a stale reply')
    click(action)
    sees('Choose a reason')
    assert(!find(widgets(),'Confirm'))
    click('Main spec')
    sees('Player passed!')
    assert.equal(await vm.doString('return A.awardInfo(unitNameForLab(2),"Bank").reply'),'Pass')
    click('Back')
    reply(3,'MS')
    click(action)
    await vm.doString('assert(A.action(unitNameForLab(2),A.active.id,"reply","MS","18832,0")) A.refresh()')
    rejected('Gear changed')
    await vm.doString('assert(A.action(unitNameForLab(3),A.active.id,"vote",unitNameForLab(2))) A.refresh()')
    click(action)
    await vm.doString('assistant=UnitIsGroupAssistant UnitIsGroupAssistant=function() return false end')
    click('Confirm')
    rejected('Votes changed')
    await vm.doString('UnitIsGroupAssistant=assistant A.refresh()')
    assert(await vm.doString('return #given==0 and not A.pending and not A.active.call'))
    click(action)
    sees('Legendary')
    sees('18832')
    click('Confirm')
    assert.equal(await vm.doString(group?'return A.active.call':'return A.pending.award.player'),name)
  } finally { vm.global.close() }
}

for(const version of [16001,20505,20506]) {
  await check(version,false)
  await check(version,true)
  console.log('PASS',version,'master and group reject late Pass, show warning on retry and accept a fresh decision')
}
