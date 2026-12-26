// Reserve codes from oxm.gg: ranks, equal picks, locked copies, and refusal of damaged ones.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {Lua} from 'wasmoon-lua5.1'

const read=f=>readFileSync(f,'utf8')
for(const version of [16001,20506]){
  const forever=version===16001,name=forever?'Mira Stone':'Mira'
  const vm=await Lua.create()
  try{
    await vm.doString('A={} who=1 version='+version+'\n'+read('tests/wow.lua'))
    for(const f of read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))){
      vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
      await vm.doString('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
    }
    await vm.doString('fire("PLAYER_LOGIN") advance(1)')
    for(const equal of [false,true]){
      const data={type:'reserves',version:1,forever,equalWeight:equal,locks:[{id:2835,quantity:2}],
        picks:[1,2].map(tier=>({id:18832,name,note:'Píck '+tier,tier:equal?1:tier}))}
      const code='OXM:'+Buffer.from(JSON.stringify(data)).toString('base64')
      vm.ctx.code=code
      vm.ctx.equal=equal
      vm.ctx.changed=JSON.stringify({...data,locks:[{id:2835,quantity:1}]})
      await vm.doString([
        'local lc=[[{"groups":{"1":"raid"},"wishlists":{"18832":["Mira Stone|1|1|1"]}}]]',
        'for _,s in ipairs({code,lc.."\\n"..code,code.."\\n"..lc}) do',
        '  assert(A.import(s,s~=code))',
        '  local entries=A.claims(18832) local last=entries[#entries]',
        '  assert(A.same(last.name,A.forever and "Mira Stone" or "Mira"))',
        '  assert(last.tier==(equal and 1 or 2) and last.origin==(equal and "SR" or "Rank"))',
        '  assert(entries[#entries-1].note~=last.note and last.note:find("Píck"))',
        '  assert(A.hardLabel(2835,"HR")=="HR x2" and A.db.loot.hard["2835"])',
        '  local p=assert(A.previewImport(changed,false)) assert(p.reviewLocks and p.rows[2].adjusted==1 and p.rows[2].removed==0)',
        '  local x=p.rows[2].changes[1] assert(x.id==2835 and x.before==2 and x.after==1)',
        'end',
        'local wish=[[{"wishlists":{"18832":["Mira Stone|1|1|0"]}}]]',
        'assert(A.import(code.."\\n"..wish,true)==equal)',
      ].join('\n'))
      for(const doc of [{forever:!data.forever},{locks:[...data.locks,...data.locks]},{locks:[{id:2835,quantity:0}]},{locks:[{id:1,quantity:2.5}]},{picks:[{...data.picks[0],tier:-1}]},{version:2},{wishlists:{}},{locks:undefined}]){
        vm.ctx.bad=JSON.stringify({...data,...doc})
        await vm.doString('local prev=A.db.loot assert(not A.import(bad)) assert(A.db.loot==prev)')
      }
    }
  }finally{vm.global.close()}
}
console.log('PASS reserve code: UTF-8 notes, rank isolation, quantity changes and atomic rejection on both editions')
