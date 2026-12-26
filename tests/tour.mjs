// Opens the screens of the studio one after another in one Lua client and
// presses the buttons on them. Shared by the language checks.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import samples from '../lab/samples.mjs'
import {measure} from './glyphs.mjs'
const read=f=>readFileSync(f,'utf8')
const files=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua')).map(f=>f.replaceAll('\\','/'))
const sources=files.map(f=>['@'+f,read('OXMRaid/'+f)])
const facade=read('tests/wow.lua'),bridge=read('lab/bridge.lua')
const studio=/const studioLua=`([^`]*)`/.exec(read('lab/studio.js'))[1]
const groups=/const screenGroups=(\[[\s\S]*?\n\])\n/.exec(read('lab/studio.js'))[1]
export const cards=Function('return '+groups)().flatMap(([title,rows])=>rows.map(row=>({...row,name:title+' / '+row.name})))
const bandalar=read('tests/bandalar.txt').trim()
const examples=[read('tests/CLASSIC_PLUS.txt').trim(),read('tests/TBC.txt').trim()]

// The language is only known after the login, so no text may be looked up while
// the files load.
const watchEarly=`early={} do local m=getmetatable(A.L) local index,call=m.__index,m.__call
  local function note() early[#early+1]=debug.traceback("",3):match("([%w]+%.lua:%d+)") or "?" end
  m.__index=function(t,k) if type(k)=="string" then note() end return index(t,k) end
  m.__call=function(t,...) note() return call(t,...) end
  function unwatch() m.__index,m.__call=index,call end end`

export async function client(version,{locale='enUS',who=1,before='',pack,fullRaid=false}={}){
  const vm=await Lua.create()
  Object.assign(vm.ctx,{version,who,clientLocale:locale,fullRaid,measureWrapped:measure.wrapped,measureCaption:measure.line})
  await vm.doString('A={}\nfunction GetLocale() return clientLocale end\n'+facade+'\n'+bridge)
  for(const [name,src] of sources){
    vm.ctx.src=src;vm.ctx.srcName=name;await vm.doString('assert(loadstring(src,srcName))("OXMRaid",A)')
    if(name==='@Locale.lua')await vm.doString(watchEarly)
  }
  await vm.doString('assert(#early==0,"text read before the language is known: "..table.concat(early," ")) unwatch()')
  await vm.doString(studio)
  if(pack){vm.ctx.pack=JSON.stringify(pack);await vm.doString('A.locale.add(clientLocale,function() return A.json.decode(pack) end)')}
  if(before)await vm.doString(before)
  await vm.doString('boot()')
  return vm
}
// What a raider sees whose main window is closed: the small loot card, its
// changes, the tooltip lines and a game roll.
async function seats(version,options,seen){
  const code=samples[version===16001?'16001':'20506'].find(row=>row.drill==='lootCard'||row.drill==='council').code
  const all=[]
  try{
    for(const who of [1,2])all.push(await client(version,{...options,who}))
    const [host,raider]=all,names=[]
    for(const vm of all)names.push(await vm.doString('return A.me'))
    const talk=async seconds=>{for(let i=0;i<seconds*4;i++)for(const [n,from] of all.entries()){
      const batch=await from.doString('advance(.25) local s=table.concat(out,"\\n") out={} return s')
      for(const line of batch?batch.split('\n'):[]){
        const [target,msg]=line.includes('\t')?line.split('\t'):['',line]
        for(const [k,to] of all.entries())if(k!==n&&(!target||target===names[k])){
          Object.assign(to.ctx,{gotFrom:names[n],gotText:msg,gotIn:target?'WHISPER':'RAID'})
          await to.doString('fire("CHAT_MSG_ADDON",A.prefix,gotText,gotIn,gotFrom)')
        }
      }
    }}
    const look=async name=>seen('raider / '+name,JSON.parse(raider.ctx.snapshot()),raider)
    const press=action=>raider.doString(`for _,f in ipairs(frames) do if f.oxAction and f.oxAction:match("^card/.*/${action}$") and f.scripts.OnClick then
      local g=f while g and g.shown do g=g.parent end if not g then f.scripts.OnClick(f) return true end end end error("no card button ${action}")`)
    await talk(8)
    for(const vm of all)vm.ctx.practiceLootCard(code)
    await talk(3)
    assert.ok(await raider.doString('return OXMRaidLootCard~=nil and OXMRaidLootCard:IsShown()'),version+' the raider sees the loot card')
    await look('card')
    await press('note');await look('note')
    await press('MS');await talk(2);await look('answered')
    await raider.doString('advance(2)');await press('change');await look('change')
    await press('Pass');await talk(2);await look('passed')
    raider.ctx.tipLines=await raider.doString('local t={} for _,id in ipairs({18832,17103}) do for _,l in ipairs(A.itemTooltip.lines(id)) do t[#t+1]=l[1].."\\n"..l[2] end end return table.concat(t,"\\n")')
    await seen('raider / tooltip',[{k:'tip',tip:raider.ctx.tipLines}],raider)
    await host.doString('A.close()');await talk(2);await look('closed')
  }finally{for(const vm of all)vm.global.close()}
}
// Every scenario in its own client. seen(name, frames, vm) gets what is on screen.
export async function tour(version,options,seen,{press=true}={}){
  const tbc=version!==16001,rows=samples[version===16001?'16001':'20506']
  await seats(version,options,seen)
  for(const run of ['bare',undefined,'tonight','council','loot','queueVotes','roll','inbox','raidSetup','sortGroups','raidSwaps','raidCheck','cooldowns','card','more']){
    const vm=await client(version,options),c=vm.ctx
    const look=async name=>seen(name,JSON.parse(c.snapshot()),vm)
    const lua=code=>vm.doString(code)
    try{
      if(!['bare','raidSetup','sortGroups','raidSwaps','raidCheck','cooldowns'].includes(run)){c.example();c.showcase(tbc?examples[1]:bandalar,true)}
      if(run==='tonight')c.practiceTonight()
      else if(run==='loot')c.openDrops()
      else if(run==='raidSetup'||run==='sortGroups')c.practiceSetup(run==='sortGroups')
      else if(run==='raidSwaps'){c.practiceSwaps();await look('raidSwaps')}
      else if(run==='raidCheck')c.practiceRaidCheck()
      else if(run==='cooldowns')c.practiceCooldowns()
      else if(run==='roll')c.beginRoll()
      else if(run==='inbox')c.stagePlan(examples[tbc?1:0])
      else if(run==='card')c.practiceLootCard(rows.find(row=>row.drill==='lootCard')?.code||rows.find(row=>row.drill==='council').code)
      else if(run==='council'||run==='queueVotes')c.practiceCouncil(run==='council'?rows.find(row=>row.drill==='council').code:'',run)
      else if(run!=='bare')c.historySample(false,true)
      const list=run==='card'||run==='more'?[]:cards.filter(card=>(card.bare?'bare':card.run)===run)
      if(run==='more')list.push(...['NextVote','Handoffs','RollSetup','Voters','Recovery','Hold','ReplySheet','ReplyReview','Records','Totals'].map(page=>({page,name:'more / '+page})))
      if(run==='card'){await look('card');await lua('advance(5) A.lootCard.update()');await look('card later')}
      for(const card of list){
        const open=async()=>{
          c.studioShow('Loot')
          c.studioShow(card.page,card.sub)
          for(const text of card.press||[])for(const name of text.split(' or '))if(await lua('return studioPress(A.L['+JSON.stringify(name)+'])'))break
        }
        await open()
        await look(card.name)
        if(!press)continue
        const count=await lua(`tourButtons={} for _,f in ipairs(frames) do if f.scripts.OnClick and f.interactive~=false and f.kind=="Button" then
          local g=f while g and g.shown do g=g.parent end if not g then tourButtons[#tourButtons+1]=f end end end return #tourButtons`)
        for(let i=1;i<=count;i++){
          c.tourIndex=i
          const what=await lua(`local b=tourButtons[tourIndex] local g=b while g and g.shown do g=g.parent end if g then return "" end
            local name=b.oxAction or b.txt and b.txt:GetText() or "?" local ok,e=pcall(b.scripts.OnClick,b,"LeftButton") return (ok and "" or "ERROR "..tostring(e).." ")..name`)
          if(!what)continue
          await look(card.name+' > '+what)
          await lua('if A.confirmOpen and A.confirmOpen() then for _,f in ipairs(frames) do if f.oxDialog=="cancel" and f.callback then pcall(f.callback) end end end')
          try{await open()}catch(e){await look(card.name+' > '+what+' > ERROR '+e.message)}
        }
      }
    }catch(e){throw new Error(version+' '+(options.locale||'')+' '+run+': '+e.message)}
    finally{vm.global.close()}
  }
}
