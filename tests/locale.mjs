// The languages of the addon.
//   node tests/locale.mjs                   everything
//   node tests/locale.mjs quick             only the texts, a few seconds
//   node tests/locale.mjs screens <build> <language|marked|same|english>  one of the slow parts
import {spawn} from 'node:child_process'
import {readFileSync,readdirSync} from 'node:fs'
import {availableParallelism} from 'node:os'
import assert from 'node:assert/strict'
import {parse,walk,marked,literal,callee,kids} from './lua.mjs'
import {tour,client} from './tour.mjs'
import {measure,missing,facePath} from './glyphs.mjs'
const read=f=>readFileSync(f,'utf8')
const builds=[16001,20505,20506]
const forms={deDE:2,frFR:2,esES:2,esMX:2,ptBR:2,itIT:2,ruRU:3,koKR:0,zhCN:0,zhTW:0}
const languages=Object.keys(forms)
const sources=readdirSync('OXMRaid').filter(f=>f.endsWith('.lua')).map(f=>({file:f.slice(0,-4),src:read('OXMRaid/'+f)}))
for(const s of sources)s.tree=parse(s.src)

// Every text in L[...], L(...), L.chat(...), L.plan words and N"...".
const keys=new Map()
for(const {file,tree} of sources)walk(tree,n=>{for(const s of marked(n)){const k=literal(s.v);if(k&&!keys.has(k))keys.set(k,file+'.lua:'+s.line)}})
// Codes that stay the same everywhere and are looked up only to be sure.
const codes=/^[^A-Za-z]*$|^(?:[^A-Za-z]|\b(?:MS|OS|BIS|SR|HR)\b)*$/
const words=[...keys.keys()].filter(k=>!codes.test(k.replace(/\{\d\}/g,'')))
const packs={}
// A new file the list above does not know would never be looked at.
for(const f of readdirSync('OXMRaid/Locales').filter(f=>f.endsWith('.lua')))
  assert(forms[f.slice(0,-4)]!==undefined,'OXMRaid/Locales/'+f+' is not checked. Add '+f.slice(0,-4)+' with its number of plural forms to `forms` in tests/locale.mjs')
{
  const vm=await client(16001,{before:'packed={}'})
  for(const l of languages){
    vm.ctx.src=read('OXMRaid/Locales/'+l+'.lua')
    packs[l]=JSON.parse(await vm.doString('local got local A={locale={add=function(name,build,parent) got={name=name,parent=parent or "",texts=build()} end},json=A.json} assert(loadstring(src))("OXMRaid",A) if not next(got.texts) then got.texts=nil end return A.json.encode(got)'))
    assert.equal(packs[l].name,l)
    packs[l].texts??={}
  }
  vm.global.close()
}
const table=l=>({...(packs[l].parent?packs[packs[l].parent].texts:{}),...packs[l].texts})
const strip=s=>s.replace(/\|c\w{8}|\|r|\|T[^|]*\|t|\|H[^|]*\|h|\|h/g,'\u0001')

function texts(){
  // All languages at once, so nobody finds the gaps one run at a time.
  const gaps=new Map()
  for(const l of languages){const t=table(l);for(const k of words)if(!t[k])gaps.set(k,[...gaps.get(k)||[],l])}
  assert.equal(gaps.size,0,gaps.size+' texts are missing in the language files. Translate what you speak and use the English sentence for the rest:\n'+[...gaps].slice(0,20).map(([k,ls])=>keys.get(k)+' '+JSON.stringify(k)+' in '+ls.join(', ')).join('\n'))
  for(const l of languages){
    const t=table(l),wrong=[]
    const old=Object.keys(packs[l].texts).filter(k=>!keys.has(k))
    assert.equal(old.length,0,l+' translates texts the addon does not have any more:\n'+old.slice(0,20).join('\n'))
    for(const [k,v] of Object.entries(packs[l].texts)){
      const say=why=>wrong.push(why+'\n   '+JSON.stringify(k)+'\n   '+JSON.stringify(v))
      const plain=s=>(s.match(/\{\d\}/g)||[]).sort().join(),choices=s=>s.match(/\{\d\|[^}]*\}/g)||[]
      if(plain(k)!==plain(v))say('other placeholders')
      for(const c of choices(v)){
        if(c.split('|').length-1!==forms[l])say(forms[l]+' forms of '+c)
        if(!k.includes('{'+c[1]))say('no number for '+c)
      }
      if(/[{}]/.test(v.replace(/\{\d(\|[^{}]*)?\}/g,'')))say('broken placeholder')
      const flat=k.replace(/\{\d\|[^}]*\}/g,'')
      for(const part of flat.match(/\/(?:oxr|roll|reload)(?: [a-z]+)?(?=[ .,:)]|$)|%[sd]|\|c\w{8}|\|r|oxm\.gg|OXM(?: Sync)?/g)||[]){
        const cut=/^\/oxr (?!bag|item|loot|plan|skip|sync|tonight|trades)/.test(part)?'/oxr':part.replace(/^(\/(?:roll|reload)) .*/,'$1')
        if(!v.includes(cut))say('lost '+cut)
      }
      if((k.match(/\n/g)||[]).length!==(v.match(/\n/g)||[]).length)say('other line breaks')
      if(/^\s|\s$|[\u202f\u200b\ufffd]/.test(v)&&!/^\s|\s$/.test(k))say('odd space')
      // L on a text that is already translated must not change it again.
      if(v!==k&&t[v]!==undefined&&t[v]!==v&&keys.has(v))say('is itself an English text with another translation: '+t[v])
    }
    assert.equal(wrong.length,0,l+': '+wrong.length+' faulty texts\n'+wrong.slice(0,20).join('\n'))
    if(forms[l])for(const face of ['Body','Display','Fallback','FallbackTitle']){
      // Cyrillic is drawn with the two fallback faces.
      const all=Object.values(t).filter(v=>/[Ѐ-ӿ]/.test(v)===face.startsWith('Fallback')).join('').replace(/\s/g,'')
      assert.deepEqual(missing(facePath(face),all),[],l+' uses characters '+face+' does not have')
    }
  }
  console.log('PASS',words.length,'texts in',languages.length+1,'languages, placeholders, plural forms and glyphs')
}

// New text on screen has to go through L or N. A sentence is found anywhere,
// a single word where it is handed to something that draws.
const allowed=[
  ['Encounters','*','boss and raid names, the English half of the game data'],
  ['Site','*','why a file from OXM Sync was refused, for a bug report'],
  ['Practice','*','spells of the practice raid'],
  ['SpellArt','*','file names'],
  ['RaidCooldowns',/^[a-z ]+$/,'spell names to find in a plan written in English'],
  ['Main',/^(Mira|Kato|Brutality)/,'the practice raid of /oxr demo'],
  ['Import',/^\^duplicate key | at line |^Title panel$/,'errors of the JSON reader and a field of the export'],
  ['RosterText',/^Character,Class/,'the heading of a CSV file'],
  ['*',/^[\s/]*\/(oxr|roll) /,'commands'],
  ['*',/^OXM  $|^RESUME$|^History\/|^(Compare|All) players$/,'our name, and names of buttons and dialogs in the code'],
  ['*',/^(OXM|OXM Raid|oxm\.gg|MRT|Gargul|Nota|RCLootCouncil|BoE|CSV|MS|OS|BIS|SR|HR|LC|DE|LEFT|RIGHT|CENTER)$/,'names, codes and the side a text starts on'],
]
const draws=/^(?:W\.)?(?:text|label|button|ink|wrap|title)$|^(?:ui\.)?(?:header|action|line|columns|blank|note)$|^(?:A\.)?(?:notice|toast|ask|tradeAlert)$|^(?:print|say)$|^:(?:SetText|AddLine|SetTitle)$|^GameTooltip:/
function hardcoded(){
  const found=[]
  for(const {file,src,tree} of sources){
    const fine=new Set(),shown=new Set()
    walk(tree,n=>{
      for(const s of marked(n))fine.add(s.a)
      if(n.k==='Bin'&&(n.op==='=='||n.op==='~='))for(const s of n.c)fine.add(s.a)
      if(n.k==='Index')fine.add(n.x.a)
      if(n.k==='Table')for(const it of n.items)if(it.key)fine.add(it.key.a)
      if(n.k==='Call'){
        const name=callee(n,src)
        // The parts of a joined or chosen text count as well, those of a nested call do not.
        if(draws.test(name))for(const a of n.args){const go=e=>{if(!e)return;if(e.k==='Str')shown.add(e.a);else if(e.k==='Bin'&&['..','and','or'].includes(e.op)||e.k==='Paren')kids(e).forEach(go)};go(a)}
      }
    })
    walk(tree,n=>{
      if(n.k!=='Str'||fine.has(n.a))return
      const v=literal(n.v).replace(/\|c\w{8}OXM\|r/g,'')
      if(!(/[a-z][,.:!?]? [A-Za-z]/.test(v)&&!/[_=]|^%|\(\.|%[a-z]/.test(v)&&!keys.has(v)||shown.has(n.a)&&/[A-Za-z]{3}/.test(v)&&/^[A-Z]|\s/.test(v)))return
      if(allowed.some(([f,what])=>(f==='*'||f===file)&&(what==='*'||what.test(v))))return
      found.push(file+'.lua:'+n.line+' '+JSON.stringify(v))
    })
  }
  assert.equal(found.length,0,'Text on screen that is not in L[...] or N"...":\n'+found.join('\n'))
  console.log('PASS no text on screen outside the translations')
}

const pseudo=k=>/^%/.test(k)?k:k.replace(/\{(\d)\|([^{}]*)\}|\{\d\}|\|c\w{8}|\|r|[^{|]+|./g,(m,n,w)=>n?'{'+n+'|'+wide(w)+'}':/^[{|]/.test(m)?m:wide(m))
const wide=s=>s.replace(/[A-Za-z]/g,ch=>String.fromCharCode(ch.charCodeAt(0)+0xFEE0))
const marks=()=>Object.fromEntries([...keys.keys()].map(k=>[k,pseudo(k)]))

// Each text is replaced by one in marked letters. An English text that is still
// on a screen was never looked up.
async function untranslated(build){
  const norm=s=>s.replace(/\s+/g,' ').trim(),parts=new Set(),left=new Map(),seen=new Set()
  for(const k of keys.keys())for(const p of k.split(/\{\d(?:\|[^}]*)?\}|\n/)){const t=norm(p).replace(/^[,.:;()%#+/ -]+|[,.:;()%#+/ -]+$/g,'');if(/[A-Za-z]{3}/.test(t))parts.add(t)}
  // Names, a plan title written by the raid leader, notes of the studio and what a player typed.
  const own=new Set(['Raid','OXM Raid','OXM','oxm.gg','OXM Sync','MRT','Group 1','Map','Team','English','Studio','Roots','Off-tank stacks them under the boss','Magic dispel at once','Practice','BIS'])
  let screens=0
  await tour(build,{locale:'deDE',pack:marks()},(name,frames)=>{
    screens++
    assert(!name.includes('ERROR'),name)
    for(const o of frames)for(const t of [o.k==='EditBox'?'':o.text,o.tip]){
      if(typeof t!=='string'||seen.has(t))continue
      seen.add(t)
      for(const s of strip(t).split(/[\u0001\n]|\s{2,}|\s[/·•-]\s|[:,.!?()] ?/).map(norm))if(/[A-Za-z]{2}/.test(s)&&parts.has(s)&&!own.has(s))left.set(s,name)
    }
  })
  assert.equal(left.size,0,'English on screen in another language:\n'+[...left].map(([a,b])=>JSON.stringify(a)+' @ '+b).join('\n'))
  console.log('PASS '+build+' nothing stays English on '+screens+' screens')
}

const dump=`function dumpAll(v,at)
  if type(v)~="table" then return at.."="..tostring(v).."\\n" end
  local ks={} for k in pairs(v) do if k~="language" then ks[#ks+1]=k end end
  table.sort(ks,function(a,b) return type(a)..tostring(a)<type(b)..tostring(b) end)
  local t={} for i,k in ipairs(ks) do t[i]=dumpAll(v[k],at.."/"..tostring(k)) end
  return table.concat(t) end
  HOURS_ABBR,MINUTES_ABBR,SECONDS_ABBR="%d hr","%d min","%d sec"`
// The same clicks in English and in marked letters. Whatever is saved, sent or
// remembered as the current page has to be the same after each of them.
async function same(build){
  const state=async options=>{const out=[];await tour(build,{...options,before:dump},async(name,_,vm)=>{
    out.push([name,await vm.doString('return dumpAll(OXMRaidDB,"saved")..dumpAll(OXMRaidSync or {},"account")..dumpAll(out or {},"sent").."page="..tostring(A.rail.tab)')])});return out}
  const [a,b]=await Promise.all([state({locale:'enUS'}),state({locale:'deDE',pack:marks()})])
  assert.equal(a.length,b.length)
  for(let i=0;i<a.length;i++)if(a[i][1]!==b[i][1]){
    const x=a[i][1].split('\n'),y=b[i][1].split('\n'),j=x.findIndex((l,n)=>l!==y[n])
    assert.fail(a[i][0]+' leaves other data in another language:\n  '+x[j]+'\n  '+y[j])
  }
  console.log('PASS '+build+' '+a.length+' clicks save and send the same in every language')
}

// Labels wider or taller than their box, after the font was made smaller.
async function scan(build,locale,press){
  const long=new Map(),seen=new Set()
  let screens=0
  await tour(build,{locale},(name,frames)=>{
    screens++
    assert(!name.includes('ERROR'),locale+' '+name)
    for(const o of frames){
      if(o.k!=='font'||!o.text||!o.face||!o.w)continue
      const id=[o.text,o.w,o.h,o.size].join('|')
      if(seen.has(id))continue
      seen.add(id)
      let extra=0
      const t=o.text.replace(/\|T[^|:]*:(\d+)[^|]*\|t/g,(_,n)=>{extra+=Number(n);return''}).replace(/\|c\w{8}|\|r/g,'')
      const by=o.wrap?measure.lines(o.face,o.size,o.w,t)*o.size*1.2/(o.h+2):(measure.line(o.face,o.size,t)+extra)/o.w
      if(by>1)long.set(o.text,'  '+Math.round(by*100)+'% of '+o.w+' px '+JSON.stringify(t)+' @ '+name)
    }
  },{press})
  return {long,screens}
}
async function screens(build,locale){
  // Every button in the three longest languages, every screen in the others.
  // Korean and Chinese are drawn with the font of the game, so only errors count.
  const press=['deDE','frFR','ruRU'].includes(locale),tight=forms[locale]>0
  const mine=await scan(build,locale,press)
  if(tight){
    // Names and notes that do not fit in English either are cut the same way.
    const english=await scan(build,'enUS',press)
    const long=[...mine.long].filter(([t])=>!english.long.has(t)).map(([,v])=>v)
    assert.equal(long.length,0,locale+' '+build+': '+long.length+' texts do not fit\n'+long.join('\n'))
  }
  console.log('PASS '+build+' '+locale+' '+mine.screens+' screens'+(tight?', every text fits':''))
}

const [,,what,build,kind]=process.argv
if(what==='screens'){
  if(kind==='marked')await untranslated(Number(build))
  else if(kind==='same')await same(Number(build))
  else await screens(Number(build),kind)
}else if(what==='quick'){
  hardcoded()
  texts()
}else{
  hardcoded()
  texts()
  const jobs=builds.flatMap(b=>['marked','same',...languages].map(k=>['tests/locale.mjs','screens',b,k]))
  jobs.push(['tests/locale-raid.mjs'])
  const failed=[]
  await Promise.all(Array.from({length:Math.min(6,Math.max(2,availableParallelism()-1))},async()=>{
    for(let job;job=jobs.shift();)await new Promise(done=>{
      const child=spawn(process.execPath,job.map(String),{stdio:'inherit',windowsHide:true})
      child.on('close',code=>{if(code)failed.push(job.join(' '));done()})
    })
  }))
  assert.equal(failed.length,0,'Failed:\n'+failed.join('\n'))
}
