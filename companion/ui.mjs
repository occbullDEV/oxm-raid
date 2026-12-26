import {localDay,two} from './awards.mjs'
import {session,stableRead,snapshot,demoBytes,historyArchive} from './session.mjs'

const $=id=>document.getElementById(id)
const say=msg=>{$('message').textContent=msg}
const delay=()=>new Promise(resolve=>setTimeout(resolve,450))
const clock=date=>[two(date.getHours()),two(date.getMinutes()),two(date.getSeconds())].join(':')
const prepared=new Map()
let book=session(), bytes, handle, example, saved=false, watching=false, generation=0, polling=false, writing=false
let offset=0, mixed=false
let view='ready', summary, revision=0
function resetTime(now=Date.now()){
  const start=new Date(now-4*3600000)
  $('start').value=localDay(start)+'T'+clock(start).slice(0,5)
  $('duration').value='8'
}
resetTime()
function interval(){
  const from=Date.parse($('start').value)/1000
  return {from,until:from+Number($('duration').value)*3600}
}
function hideCopy(){
  $('manual').hidden=true
  $('manual').value=''
}
function buttons(){
  const n=book.size()
  const {count,total,retries}=book.bulk()
  $('count').textContent=n+' selected'+(retries?' · '+retries+' previously exported':'')
  $('count').classList.toggle('accent',retries>0)
  $('exportHint').textContent=retries?'Check OXM before sending the same award again.':
    'Paste into Loot Import for the correct split on OXM.GG.'
  $('download').disabled=$('copy').disabled=!summary?.scope||!n||writing||view!=='ready'
  $('archive').disabled=!bytes||writing
  $('all').checked=total>0&&count===total
  $('all').disabled=!summary?.scope||!total
  $('all').indeterminate=count>0&&count<total
  $('bulkLabel').hidden=view==='review'
  $('watch').setAttribute('aria-checked',String(watching))
}
function cell(tr,value,caption){
  const td=tr.insertCell()
  const main=document.createElement(caption?'b':'span')
  main.textContent=value
  td.append(main)
  if(caption){
    const small=document.createElement('small')
    small.textContent=caption
    td.append(small)
    td.title=value+' · '+caption
  }
  return td
}
function renderSplits(){
  const {scopes=[],scope,blocked,hidden}=summary??{}
  const select=$('split')
  const show=blocked||scopes.length>1||(scopes.length===1&&scope!=='legacy')
  $('splitPanel').hidden=!show
  $('tag').parentElement.hidden=!scope&&!blocked
  select.replaceChildren()
  $('tag').textContent=$('splitInfo').textContent=''
  if(!show)return
  if(!scope){
    const prompt=new Option(scopes.length?'Choose a split':'No valid splits','')
    prompt.disabled=true
    select.add(prompt)
  }
  const labels=new Map()
  const time=at=>clock(new Date(at*1000)).slice(0,5)
  for(const {key,count,first,last} of scopes){
    const short=key==='legacy'?'Untagged':key.slice(0,10)+'…'+key.slice(-4)
    const index=(labels.get(short)??0)+1
    labels.set(short,index)
    const label=short+(index>1?' #'+index:'')
    const start=time(first), end=time(last)
    const range=start+(start===end?'':'–'+end)
    const option=new Option(label+' · '+range+' · '+count+(count===1?' award':' awards'),key)
    option.title=key==='legacy'?'No split tag':key
    select.add(option)
  }
  select.value=scope??''
  select.disabled=!scopes.length
  $('tag').textContent=scope==='legacy'?'Untagged · check raid times':scope??''
  $('splitInfo').textContent=[
    scope&&hidden&&hidden+(hidden===1?' award':' awards')+' in other splits',
    blocked&&blocked+' invalid split '+(blocked===1?'tag':'tags')+' excluded'
  ].filter(Boolean).join(' · ')
}
$('split').onchange=()=>{
  summary=book.chooseScope($('split').value)
  offset=0
  view='ready'
  renderSplits()
  render()
  $('scroll').scrollTop=0
  say(example?'Demo awards only. Use a test split.':'Check the selected split and recipients before exporting.')
}
function render(){
  revision++
  hideCopy()
  const entries=summary?.entries??[], review=view==='review'
  const rows=entries.filter(r=>!!r.reason===review)
  for(const key of ['ready','review']){
    $(key).setAttribute('aria-pressed',String(view===key))
    $(key).textContent=(key==='ready'?'Ready':'Needs review')+' · '+entries.filter(r=>!!r.reason===(key==='review')).length
  }
  const s=summary?.skipped
  $('excluded').textContent=s?[s.guild&&s.guild+' bank / DE',s.uploaded&&s.uploaded+' uploaded',s.outside&&s.outside+' outside window'].filter(Boolean).join(' · '):''
  $('all').hidden=review
  $('empty').hidden=!!rows.length
  $('table').hidden=!rows.length
  $('sample').hidden=saved
  const choose=summary&&!summary.scope&&summary.scopes.length
  const invalid=summary&&!summary.scope&&summary.blocked
  $('heading').textContent=!saved?'Start with a saved raid':!summary?'No preview available':
    choose?'Choose a split':invalid?'No valid splits':review?'No exceptions':'No confirmed awards'
  $('help').textContent=!saved?'Choose the master looter’s OXMRaid.lua from the character’s SavedVariables folder after a reload or logout.':
    !summary?'Check the file and raid window, then try again.':
    choose?'Use the raid split menu above to preview one group at a time. Times are local and counts include awards that need review.':
    invalid?'All awards in this window have invalid split tags. Check the original save or change the raid window.':
    review?'All player awards in this window have matching delivery evidence.':
    'Check the start time, duration and Needs review tab.'
  const body=$('list')
  const restore=body.contains(document.activeElement)?document.activeElement.dataset.award:null
  body.replaceChildren()
  let focus
  offset=Math.min(offset,Math.max(0,Math.floor((rows.length-1)/50)*50))
  $('pages').hidden=rows.length<=50
  $('range').textContent=(offset+1)+'–'+Math.min(offset+50,rows.length)+' of '+rows.length+' · New covers every page'
  $('prev').disabled=!offset
  $('more').disabled=offset+50>=rows.length
  for(const r of rows.slice(offset,offset+50)){
    const tr=body.insertRow(), first=tr.insertCell()
    if(!review){
      const box=document.createElement('input')
      box.type='checkbox'
      box.checked=book.marked(r)
      box.dataset.award=r.id
      box.setAttribute('aria-label','Select '+r.player+' item '+r.itemID+' at '+clock(new Date(r.time*1000)))
      if(restore===r.id) focus=box
      tr.dataset.ready=''
      tr.classList.toggle('chosen',box.checked)
      first.append(box)
      box.onchange=()=>{
        revision++
        hideCopy()
        book.mark(r,box.checked)
        tr.classList.toggle('chosen',box.checked)
        buttons()
        say(example?'Demo awards only. Use a test split.':'Check the selected recipients before exporting.')
      }
      tr.onclick=e=>{if(e.target!==box)box.click()}
    }
    const date=new Date(r.time*1000)
    cell(tr,clock(date),localDay(date)).className='clock'
    const item=cell(tr,r.title||'Item '+r.itemID,['#'+r.itemID,r.boss||r.instance].filter(Boolean).join(' · '))
    const player=cell(tr,r.player)
    const color=r.itemColor||palette.quality[r.quality]
    const tint=r.classColor||(Object.hasOwn(palette.classes,r.playerClass)&&palette.classes[r.playerClass])
    if(color)item.firstChild.style.color='#'+color
    if(tint)player.firstChild.style.color='#'+tint
    cell(tr,r.response)
    const changed=book.changed(r)
    cell(tr,r.reason||r.evidence,changed?'Changed since export':book.previous(r)?'Exported here':'').className=review||changed?'accent':'ok'
  }
  buttons()
  if(focus)focus.focus({preventScroll:true})
}
for(const [id,by] of [['prev',-50],['more',50]])$(id).onclick=()=>{offset+=by;render();$('scroll').scrollTop=0}
function refresh(newBytes){
  try{
    summary=newBytes?book.load(newBytes,interval()):book.filter(interval())
    bytes=newBytes||bytes
    $('state').textContent=practice?'Snapshot · simulated game clock':example?'Sample raid · Molten Core':(watching?'Watching':'Snapshot')+' · '+clock(new Date())
    say(example?'Demo awards only. Use a test split.':summary.scope?'Select the awards for one raid and split.':'')
  }catch{
    summary=null
    if(newBytes)bytes=newBytes
    $('state').textContent='Export paused'
    say('Check the raid window or reopen a complete OXMRaid.lua save. Duplicate award IDs block export.')
  }
  renderSplits()
  render()
}
function reset(source){
  generation++
  watching=false
  handle=null
  bytes=summary=example=null
  mixed=false
  saved=true
  offset=0
  view='ready'
  book=source==='OXMRaid.lua'?session(prepared):session()
  $('watch').hidden=$('next').hidden=true
  $('name').textContent=source
  $('state').textContent='Reading…'
  say('')
  renderSplits()
  render()
}
function demo(useSplits){
  reset('Demo · Mira Vale')
  mixed=useSplits
  resetTime()
  example=Math.floor(Date.now()/1000)
  $('next').hidden=false
  refresh(demoBytes(example,false,mixed))
}
$('demo').onclick=$('sample').onclick=()=>demo(false)
$('mixed').onclick=()=>demo(true)
$('next').onclick=()=>{
  $('next').hidden=true
  refresh(demoBytes(example,true,mixed))
  if(summary)say(mixed?'Demo save updated. Check the award counts for each split.':'One new demo award. Check it before adding it to your selection.')
}
function fail(err){
  bytes=summary=null
  $('state').textContent='Export paused'
  say(err.message.startsWith('Choose a character')?err.message:'Could not read the save. Wait for WoW to finish writing or reopen the file.')
  renderSplits()
  render()
}
async function loadFile(file,source){
  reset('OXMRaid.lua')
  const ticket=generation
  handle=source
  $('watch').hidden=true
  try{
    const data=source?await stableRead(source,null,delay):await snapshot(file)
    if(ticket===generation){$('watch').hidden=!source;refresh(data)}
  }catch(err){ if(ticket===generation)fail(err) }
}
$('fallback').onclick=()=>{$('file').value='';$('file').click()}
$('file').onchange=()=>{if($('file').files[0])loadFile($('file').files[0])}
$('open').onclick=async()=>{
  if(!window.showOpenFilePicker)return $('fallback').click()
  try{
    const [source]=await window.showOpenFilePicker({types:[{description:'WoW character save',accept:{'text/plain':['.lua']}}]})
    await loadFile(null,source)
  }catch(err){ if(err.name!=='AbortError')$('fallback').click() }
}
async function poll(){
  if(!watching||document.hidden||polling||writing)return
  polling=true
  const ticket=generation
  try{
    const data=await stableRead(handle,bytes,delay)
    if(ticket===generation && data!==bytes){
      refresh(data)
      if(summary)say(summary.scope?'Save updated. Your unchanged selections are still checked.':'Save updated. Check the raid window and split.')
    }
  }catch(err){ if(ticket===generation)fail(err) }
  finally{ polling=false }
}
$('watch').onclick=()=>{
  generation++
  watching=!watching
  hideCopy()
  $('state').textContent=watching?'Watching · every 5 seconds':bytes?'Snapshot · watch off':'Reopen the save'
  buttons()
  poll()
}
setInterval(poll,5000)
document.addEventListener('visibilitychange',poll)
for(const key of ['start','duration'])$(key).oninput=()=>{offset=0;if(bytes)refresh()}
for(const key of ['ready','review'])$(key).onclick=()=>{
  offset=0
  view=key
  if(summary?.scope)say(key==='review'?'Check these deliveries in game. They are excluded from export.':example?'Demo awards only. Use a test split.':'Select the awards for one raid and split.')
  render()
}
$('all').onchange=()=>{
  book.selectNew($('all').checked)
  render()
  say(example?'Demo awards only. Use a test split.':'Check the selected recipients before exporting.')
}
function downloadFile(filename,type,data){
  const a=document.createElement('a')
  a.href=URL.createObjectURL(new Blob([data],{type:type+';charset=utf-8'}))
  a.download=(example?'DEMO-':'')+filename
  try{a.click()}finally{setTimeout(()=>URL.revokeObjectURL(a.href),30000)}
}
$('archive').onclick=()=>{
  if(!bytes||writing)return
  try{
    const archive=historyArchive(bytes)
    const {marked,unsubmitted,localOnly,skipped}=archive.counts
    downloadFile('OXM-history-'+localDay(new Date())+'.json','application/json',JSON.stringify(archive,null,2))
    say('History JSON prepared · '+marked+' marked · '+unsubmitted+' unsubmitted · '+localOnly+' bank / DE · '+skipped+' skipped')
  }catch{
    say('Could not prepare history JSON. Check the snapshot and download permissions.')
  }
}
async function transfer(copy){
  if(writing||!summary?.scope||!book.size()||view!=='ready')return
  const ticket=++generation, change=revision
  writing=true
  buttons()
  hideCopy()
  try{
    if(watching){
      const data=await stableRead(handle,bytes,delay)
      if(ticket!==generation||revision!==change)return
      if(data!==bytes){
        refresh(data)
        if(summary)say('The file changed. Review the refreshed list and export again.')
        return
      }
    }
    const {csv,finish}=book.prepare(),n=book.size()
    if(copy){
      if(practice){
        $('manual').value=csv
        $('manual').hidden=false
        $('manual').select()
        say('CSV selected. Press Ctrl+C or ⌘C, then paste into a test split only.')
        return
      }
      try{await navigator.clipboard.writeText(csv)}
      catch{
        if(ticket!==generation||revision!==change)return
        $('manual').value=csv
        $('manual').hidden=false
        $('manual').select()
        say('Clipboard unavailable. Copy the selected CSV text below.')
        return
      }
    }else{
      const suffix=summary.scope==='legacy'?'':'-'+summary.scope
      downloadFile('OXM-loot-'+$('start').value.slice(0,10)+suffix+'.csv','text/csv',csv)
    }
    finish()
    if(ticket!==generation||revision!==change){
      if(summary)refresh()
      return
    }
    render()
    say((copy?'Copied ':'Prepared CSV for ')+n+(example?' demo':'')+' award'+(n===1?'':'s')+'. Nothing was uploaded.')
  }catch(err){if(ticket===generation)fail(err)}
  finally{writing=false;buttons()}
}
$('copy').onclick=()=>transfer(true)
$('download').onclick=()=>transfer(false)
render()
const practice=document.querySelector('meta[name=practice-save]').content
if(practice){
  reset('Raid simulator · Loot host')
  $('copy').textContent='Select CSV'
  $('demo').hidden=$('mixed').hidden=$('open').hidden=$('fallback').hidden=true
  example=1800000000
  resetTime(example*1000)
  refresh(Uint8Array.from(atob(practice),c=>c.charCodeAt(0)))
  if(summary){
    $('state').textContent='Snapshot · simulated game clock'
    say(summary.scopes.length||summary.blocked?'Practice awards only. Use a test split.':'Back in the simulator, award a drop and finish VERIFY before opening this view again.')
  }
}
