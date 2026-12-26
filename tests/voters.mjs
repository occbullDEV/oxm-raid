// A pasted voter list with realms: two namesakes, one vote.
import {readFileSync} from 'node:fs'
import {Lua} from 'wasmoon-lua5.1'
const output=JSON.stringify({type:'council',version:1,forever:false,voters:['Moon-Spineshatter'],noSelf:true})
// Both namesakes are live assistants, so their realm is the only difference in voting access.
const read=path=>readFileSync(path,'utf8')
const scripts=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
for(const version of [20505,20506]){
  const vm=await Lua.create()
  try{
    vm.ctx.version=version
    await vm.doString('A={} who=1\n'+read('tests/wow.lua'))
    for(const script of scripts){
      const file=script.replaceAll('\\','/')
      vm.ctx.src=read('OXMRaid/'+file)
      await vm.doString('assert(loadstring(src,"@'+file+'"))("OXMRaid",A)')
    }
    vm.ctx.clipboard=output
    await vm.doString(`
      names={{"Mira",""},{"Moon",""},{"Moon","Spineshatter"}}
      function GetNormalizedRealmName() return "Dreamscythe" end
      function UnitIsGroupAssistant(u) return index(u)==2 or index(u)==3 end
      fire("PLAYER_LOGIN")
      assert(A.import(clipboard))
      fire("LOOT_OPENED",false)
      assert(A.open(A.drops[1]))
      local r,home,selected=A.active,A.unitName("raid2"),A.unitName("raid3")
      assert(home=="Moon" and selected=="Moon-Spineshatter")
      assert(A.liveOfficer(home) and A.liveOfficer(selected))
      assert(not A.canVote(r,home) and not A.action(home,r.id,"vote",A.me))
      assert(A.canVote(r,selected) and not A.action(selected,r.id,"vote",selected))
      assert(A.action(selected,r.id,"vote",A.me) and A.count(r,A.me)==1)
      assert(r.votes[selected]==A.me and not r.votes[home])
      local wire=A.councilWire(r.policy)
      assert(#wire.voters==1 and wire.voters[1]==selected)
    `)
    console.log('PASS',version,'council code grants a vote only to the selected realm')
  }finally{vm.global.close()}
}
