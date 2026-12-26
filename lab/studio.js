// The studio around the addon: scenario list, player bar, views, sizes,
// tooltips and shortcuts. The addon window itself is drawn by draw().
const shell=document.querySelector('main')
const phrase=(tag,text,name)=>Object.assign(document.createElement(tag),{textContent:text||'',className:name||''})
const saved=(()=>{try{return JSON.parse(localStorage.getItem('oxm-studio'))||{}}catch{return {}}})()
function remember(change){
  Object.assign(saved,change)
  try{localStorage.setItem('oxm-studio',JSON.stringify(saved))}catch{}
}
$('ox').src=config.icons.Ox

// Read-only questions for each client, plus the jump used by Screens.
const studioLua=`
function studioWaits()
  local ok,what=pcall(function()
    if groupScore()==-1 then return "Choose need, greed or pass" end
    local r=A.active
    if not r or A.demo then return end
    if r.rolling and not r.call then
      if A.rollAllowed(r,A.me) and not r.scores[A.me] and not A.rollSent(r) then return "Can roll" end
      return
    end
    if r.call then return end
    if not r.replies[A.me] then return "Has to answer" end
    if A.awaitingVote(r,A.me) then return "Can vote" end
  end)
  return ok and what or ""
end
function studioOwes() return next(A.db.held)~=nil and A.rail.tab=="Trades" end
function studioRound() return A.active~=nil end
function studioShow(page,sub)
  if page=="Plan" and A.db.plan then A.board,A.mine,A.wide=false,false,true end
  local ok=pcall(A.show,page,sub)
  if not ok then A.show("Loot") end
  return ok
end
function studioPress(text)
  text=A.L[text]
  local function shown(f) return not f or f.shown and shown(f.parent) end
  for _,label in ipairs(frames) do
    local b=label.kind=="font" and label.parent
    if b and b.scripts.OnClick and b.interactive~=false and type(label.text)=="string"
      and label.text:find(text,1,true) and shown(b) then
      b.scripts.OnClick(b)
      return true
    end
  end
  return false
end`

/* Players */
function dressSeat(button,i){
  button.append(phrase('i','','wait'))
  const key=phrase('kbd',String(i+1))
  key.setAttribute('aria-hidden','true')
  button.append(key)
  button.setAttribute('aria-keyshortcuts',String(i+1))
}
const seatButtons=()=>[...$('seats').querySelectorAll('button')]
function paintWaiting(){
  seatButtons().forEach((button,i)=>{
    const text=online(i)?clients[i].ctx.studioWaits():''
    if(button.dataset.waiting===text)return
    button.dataset.waiting=text
    if(text)button.setAttribute('aria-description',text)
    else button.removeAttribute('aria-description')
  })
}

/* Scenarios */
const scenes=[...document.querySelectorAll('#panel .scene')]
// Everything else in the list starts a scenario. These act on the current one.
const steps=new Set(['advance','open','close','tie','resolve','voters','emptyTrade','preview','hideID','changeID','trade','returnTrade','soon',
  'expire','cancel','reviewSave','lead','masterSwap','assistant','connection','whisper','reloadVote','expiredRules'])
const refusal=/^(Existing work|Finish |Choose a three|Choose Return|Switch to|Restore the|Reconnect the|Close the loot|Use master|Wait for|Use a fresh|Clear )/
let currentRun='',refused='',pendingScreen=null
function markRun(run){
  currentRun=run
  for(const button of document.querySelectorAll('#panel [data-run]')){
    if(button.dataset.run===run)button.setAttribute('aria-current','true')
    else button.removeAttribute('aria-current')
  }
}
function offerRetry(run){
  refused=run?feedback:''
  $('retry').hidden=!run
  $('retry').dataset.again=run||''
}
function studioReset(){
  markRun('')
  offerRetry('')
}
$('panel').addEventListener('click',e=>{
  const run=e.target.closest('[data-run]')?.dataset.run
  if(!run||busy)return
  const no=refusal.test(feedback)
  if(!steps.has(run)){
    if(!no)markRun(run)
    offerRetry(no?run:'')
  }
  if(!no&&shell.dataset.view==='screens'&&!pendingScreen)setView('window')
  studioTick()
})
$('retry').onclick=async()=>{
  const run=$('retry').dataset.again,then=pendingScreen
  await start()
  document.querySelector('[data-run="'+run+'"]').click()
  if(then&&currentRun===run)jumpTo(then)
  pendingScreen=null
}
function filterScenes(){
  const words=$('find').value.toLowerCase().split(/\s+/).filter(Boolean)
  let list=0,menu=0
  for(const scene of scenes){
    const text=(scene.textContent+' '+scene.closest('.group').querySelector('h3').textContent).toLowerCase()
    const hit=words.every(word=>text.includes(word))
    scene.classList.toggle('out',!hit)
    if(hit&&!scene.querySelector('button[hidden]'))scene.closest('#conditions')?menu++:list++
  }
  for(const group of document.querySelectorAll('#panel .group'))group.classList.toggle('out',!group.querySelector('.scene:not(.out)'))
  const menuOnly=words.length>0&&!list&&menu>0
  $('nothing').hidden=!words.length||list>0
  $('nothing').textContent=menuOnly?'Found in Game conditions below.':'Nothing found. Try a shorter word.'
  $('conditions').open=menuOnly
}
$('find').oninput=filterScenes
$('find').onkeydown=e=>{
  const first=()=>scenes.find(scene=>!scene.classList.contains('out')&&scene.offsetParent)?.querySelector('button,input')
  if(e.key==='Escape'){
    if($('find').value){$('find').value='';filterScenes()}
    else $('find').blur()
  }else if(e.key==='ArrowDown'){first()?.focus()}
  else if(e.key==='Enter'&&$('find').value)first()?.click()
  else return
  e.preventDefault()
}
$('jump').onclick=e=>{
  const group=$(e.target.dataset.group)
  if(!group)return
  if($('find').value){$('find').value='';filterScenes()}
  $('scenes').scrollTo({top:group.offsetTop,behavior:matchMedia('(prefers-reduced-motion:reduce)').matches?'auto':'smooth'})
}
function markGroup(){
  const list=$('scenes'),groups=[...list.querySelectorAll('.group')]
  const end=list.scrollTop+list.clientHeight>=list.scrollHeight-2
  const here=end&&list.scrollTop?groups.at(-1):groups.findLast(g=>g.offsetTop<=list.scrollTop+40)||groups[0]
  for(const button of $('jump').children)button.setAttribute('aria-pressed',String(button.dataset.group===here.id))
}
$('scenes').addEventListener('scroll',markGroup,{passive:true})
markGroup()

/* Window size and backdrop */
function fitScale(){
  const room=$('stage')
  return Math.min((room.clientWidth-24)/1234,(room.clientHeight-12)/732)
}
function layoutWindow(){
  // The stacked page on a narrow window has no height to fit into.
  const fit=desktop.matches?fitScale():(shell.clientWidth-16)/1234
  if(!(fit>0))return
  const choice=desktop.matches?saved.size||(fit<1?'fit':'100'):'fit'
  const scale=choice==='fit'?fit:Number(choice)/100
  frame.style.zoom=String(scale)
  for(const button of $('sizes').children)button.setAttribute('aria-pressed',String(button.dataset.size===choice))
  $('sizes').firstElementChild.textContent='Fit '+Math.round(fit*100)+'%'
}
new ResizeObserver(layoutWindow).observe($('stage'))
$('sizes').onclick=e=>{
  if(!e.target.dataset.size)return
  remember({size:e.target.dataset.size})
  setView('window')
}
function setBackdrop(on){
  $('backdrop').checked=on
  shell.dataset.backdrop=on?'on':'off'
}
$('backdrop').onchange=()=>{setBackdrop($('backdrop').checked);remember({backdrop:$('backdrop').checked})}
setBackdrop(saved.backdrop!==false)
function setPanel(on){
  shell.dataset.panel=on?'on':'off'
  $('listToggle').checked=on
}
$('listToggle').onchange=()=>{
  setPanel($('listToggle').checked)
  remember({panel:$('listToggle').checked})
}
setPanel(saved.panel!==false)

/* Views */
function setView(view){
  hideTip()
  shell.dataset.view=view
  $('window').hidden=view!=='window'
  $('all').hidden=view!=='all'
  $('screens').hidden=view!=='screens'
  for(const button of $('views').children)button.setAttribute('aria-pressed',String(button.dataset.view===view))
  if(view==='window')layoutWindow()
  if(view==='all')paintAll()
  if(view==='screens')buildScreens()
}
$('views').onclick=e=>{if(e.target.dataset.view)setView(e.target.dataset.view)}

// Side by side
const tiles=[0,1,2].map(i=>{
  const tile=phrase('button','','tile'),head=phrase('div','','tileHead')
  const parts={tile,face:document.createElement('img'),name:phrase('strong'),role:phrase('em'),wait:phrase('b'),mini:createMini()}
  parts.face.alt=''
  head.append(parts.face,parts.name,parts.role,parts.wait)
  tile.append(head,parts.mini.holder)
  tile.onclick=()=>{
    if(busy||!online(i))return
    safe(()=>seat(i))
    setView('window')
  }
  $('all').append(tile)
  return parts
})
const chatter=phrase('div','','tile chatter')
const chatterLines=phrase('div','','lines')
chatter.append(phrase('h2','What the players send each other'),chatterLines)
$('all').append(chatter)
function paintAll(){
  if(busy||clients.length!==3)return
  seatButtons().forEach((button,i)=>{
    const part=tiles[i],name=button.querySelector('strong')
    part.face.src=button.querySelector('img').src
    part.name.textContent=name.textContent
    part.name.style.color=name.style.color
    part.role.textContent=button.querySelector('span').textContent
    part.wait.textContent=button.dataset.waiting||''
    part.tile.setAttribute('aria-label','Open '+name.textContent)
    part.tile.setAttribute('aria-pressed',String(i===active))
    part.tile.disabled=!online(i)
    part.mini.paint(clients[i].ctx.snapshot())
  })
  if(chatterLines.textContent!==$('log').textContent)chatterLines.textContent=$('log').textContent
}

// Screens. The pictures come from spare clients, so opening this view never
// touches the raid you are playing.
// A card opens a page, then presses buttons on it by name. Cards with a run
// need that scenario first.
const screenGroups=[
  ['Tonight',[{name:'Between two pulls',page:'Tonight',run:'tonight'},{name:'No raid yet',page:'Tonight',bare:true}]],
  ['Loot',[{name:'Loot queue',page:'Loot'},{name:'Two drops',page:'Loot',run:'loot'},{name:'Loot council',page:'Loot',run:'council'},
    {name:'Player details',page:'Loot',run:'council',press:['Mira']},{name:'Roll setup',page:'Loot',run:'council',press:['Roll setup']},
    {name:'My note',page:'Loot',run:'council',press:['My note']},{name:'Vote order',page:'Loot',run:'queueVotes',press:['Queue next']},
    {name:'Group roll',page:'Loot',run:'roll'},{name:'Loot check',page:'AutoLoot'},{name:'Trades',page:'Trades'},{name:'Bag items',page:'Bags'}]],
  ['Plan',[{name:'Map',page:'Plan'},{name:'Groups',page:'Plan',press:['Groups']},{name:'Map and list',page:'Plan',press:['Split view']},
    {name:'Find a boss',page:'Plan',press:['Jump to']},{name:'Raid setup',page:'Setup',run:'raidSetup'},{name:'Sort groups',page:'Setup',run:'sortGroups'},{name:'Lineup of a boss',page:'Setup',run:'raidSwaps'},{name:'Bosses with changes',page:'Setup',run:'raidSwaps',press:['Bosses']},{name:'Raid check',page:'RaidCheck',run:'raidCheck'},{name:'Cooldowns',page:'Cooldowns',run:'cooldowns'},{name:'Plan changes',page:'Import',run:'inbox',press:['Open update','What changed']}]],
  ['Priorities',[{name:'Priorities',page:'Priorities'},{name:'My wishes',page:'Mine'},{name:'Council picks',page:'Copies'}]],
  ['History',[{name:'Award history',page:'History'},{name:'Saved awards',page:'History',press:['Saved awards']},{name:'Totals',page:'Totals'},
    {name:'Rolls',page:'RollLog'},{name:'Shared totals',page:'SharedTotals'}]],
  ['Import',[{name:'Import',page:'Import'},{name:'New plan waiting',page:'Import',run:'inbox'}]],
  ['Settings',[{name:'Loot council',page:'Settings',sub:'council'},{name:'Awards',page:'Settings',sub:'awards'},{name:'Loot queue',page:'Filters'},
    {name:'Junk loot',page:'Settings',sub:'junk'},{name:'Chat',page:'Settings',sub:'chat'},{name:'Notices and display',page:'Settings',sub:'display'},
    {name:'oxm.gg',page:'Settings',sub:'site'},{name:'Council profiles',page:'Profiles'},{name:'Addon check',page:'Readiness'},
    {name:'Who can vote',page:'Voters'},{name:'Skipped items',page:'SkipList'},{name:'Bank and disenchant',page:'Settings',sub:'awards',press:['Guild bank and disenchant']}]]
]
const cards=screenGroups.flatMap(([title,rows])=>{
  const group=phrase('section'),grid=phrase('div','','cards')
  group.append(phrase('h2',title),grid)
  $('screens').append(group)
  return rows.map(row=>{
    const card={...row,mini:createMini(),button:phrase('button','','card')}
    card.button.append(card.mini.holder,phrase('strong',card.name))
    if(card.run)card.button.append(phrase('em','Starts a scenario'))
    card.button.onclick=()=>openScreen(card)
    grid.append(card.button)
    return card
  })
})
function showCard(ctx,card){
  ctx.studioShow(card.page,card.sub)
  // False when a button on the way has a new name.
  return (card.press||[]).every(text=>text.split(' or ').some(name=>ctx.studioPress(name)))
}
function jumpTo(card){
  feedback=''
  showCard(clients[active].ctx,card)
  draw()
  setView('window')
}
function openScreen(card){
  if(busy||clients.length!==3)return
  pendingScreen=null
  const ready=!card.run||currentRun===card.run||card.run==='council'&&clients[active].ctx.studioRound()
  if(!ready){
    pendingScreen=card
    document.querySelector('[data-run="'+card.run+'"]').click()
    if(currentRun!==card.run)return
    pendingScreen=null
  }
  jumpTo(card)
}
let screensFor='',screensBusy=false
async function buildScreens(){
  const profile=$('build').value
  if(screensBusy||busy||screensFor===profile)return
  screensBusy=true
  $('screens').setAttribute('aria-busy','true')
  try{
    const samples=config.samples[profile==='raid40'?'16001':profile]
    for(const run of ['bare',undefined,'tonight','council','loot','queueVotes','roll','inbox','raidSetup','sortGroups','raidSwaps','raidCheck','cooldowns']){
      const spare=await createSeat(0)
      try{
        const c=spare.ctx
        if(!['bare','raidSetup','sortGroups','raidSwaps','raidCheck','cooldowns'].includes(run)){
          c.control('sample')
          c.showcase(profile==='20506'?config.examples[1]:config.bandalar,true)
        }
        if(run==='bare');
        else if(run==='tonight')c.practiceTonight()
        else if(run==='loot')c.openDrops()
        else if(run==='raidSetup'||run==='sortGroups')c.practiceSetup(run==='sortGroups')
        else if(run==='raidSwaps')c.practiceSwaps()
        else if(run==='raidCheck')c.practiceRaidCheck()
        else if(run==='cooldowns')c.practiceCooldowns()
        else if(run==='roll')c.beginRoll()
        else if(run==='inbox')c.stagePlan(config.examples[profile==='20506'?1:0])
        else if(run)c.practiceCouncil(run==='council'?samples.find(row=>row.drill==='council').code:'',run)
        else c.historySample(false,true)
        for(const card of cards.filter(card=>(card.bare?'bare':card.run)===run)){
          c.studioShow('Loot')
          card.button.dataset.found=String(showCard(c,card))
          card.mini.paint(c.snapshot())
        }
      }finally{spare.global.close()}
      await new Promise(resolve=>setTimeout(resolve))
    }
    screensFor=profile
  }catch(error){console.error(error)}
  finally{screensBusy=false;$('screens').removeAttribute('aria-busy')}
}

/* Tooltips like the game's. The title attribute stays for names and tests;
   an empty title on the hovered spot keeps the browser from showing its own. */
const tip=$('tip'),hush=phrase('div','','hush')
hush.title=''
const qualities=new Set(['#9d9d9d','#1eff00','#0070dd','#a335ee','#ff8000'])
const hex=color=>'#'+(color.match(/\d+/g)||[]).slice(0,3).map(n=>Number(n).toString(16).padStart(2,'0')).join('')
let tipOwner=null,tipText=''
const tipFor=node=>{
  for(let el=node;el&&el!==frame;el=el.parentElement)if(el.oxState?.tip)return el
  return null
}
function hideTip(){
  tipOwner=null
  tipText=''
  tip.hidden=true
}
function itemColours(){
  const found=new Map()
  for(const span of frame.querySelectorAll('.font span')){
    const color=span.style.color&&hex(span.style.color),name=span.textContent.trim()
    if(qualities.has(color)&&name.length>3)found.set(name,color)
  }
  return found
}
function fillTip(text){
  tip.replaceChildren()
  const names=itemColours()
  for(const line of text.trim().split('\n')){
    const row=phrase('div')
    let words=line.replace(/ {2,}/g,'  ')
    if(!words.includes('|c'))for(const [name,color] of names)if(words.includes(name)){
      words=words.replace(name,'|cff'+color.slice(1)+name+'|r')
      break
    }
    colour(row,words)
    tip.append(row)
  }
}
function placeTip(){
  const box=tipOwner.getBoundingClientRect(),w=tip.offsetWidth,h=tip.offsetHeight
  let x=box.right+6,y=box.top-h-6
  if(x+w>innerWidth-8)x=Math.max(8,Math.min(box.right,innerWidth-8)-w)
  if(y<8)y=box.bottom+6
  if(y+h>innerHeight-8)y=Math.max(8,innerHeight-8-h)
  tip.style.left=Math.round(x)+'px'
  tip.style.top=Math.round(y)+'px'
}
function showTip(el){
  if(!el)return hideTip()
  if(el!==tipOwner||el.oxState.tip!==tipText){
    tipOwner=el
    tipText=el.oxState.tip
    fillTip(tipText)
    tip.hidden=false
  }
  placeTip()
}
function refreshTip(){
  if(!tipOwner)return
  if(!tipOwner.isConnected||!tipOwner.oxState?.tip||!tipOwner.checkVisibility())hideTip()
  else if(tipOwner.oxState.tip!==tipText)showTip(tipOwner)
}
frame.addEventListener('pointerover',e=>{
  const el=tipFor(e.target)
  if(el&&!el.matches('input,textarea')&&el.firstChild!==hush)el.prepend(hush)
  if(!el)hush.remove()
  showTip(el)
})
frame.addEventListener('pointerleave',()=>{hush.remove();hideTip()})
frame.addEventListener('focusin',e=>{if(e.target.matches(':focus-visible'))showTip(tipFor(e.target))})
frame.addEventListener('focusout',hideTip)
addEventListener('scroll',hideTip,true)

/* Keys */
document.addEventListener('keydown',e=>{
  if(e.defaultPrevented||e.ctrlKey||e.altKey||e.metaKey||e.repeat||document.querySelector('dialog[open]'))return
  if(e.target.closest?.('input:not([type=checkbox]),textarea,select'))return
  if(e.key==='/'){
    if(shell.dataset.panel==='off')setPanel(true)
    $('find').focus()
    $('find').select()
  }else if(/^[1-3]$/.test(e.key)&&clients.length===3&&!busy)safe(()=>seat(Number(e.key)-1))
  else if(e.key.toLowerCase()==='r'&&!e.shiftKey)start()
  else return
  e.preventDefault()
})
document.addEventListener('pointerdown',e=>{
  if(!$('messages').contains(e.target))$('messages').open=false
})
$('messages').onkeydown=e=>{
  if(e.key!=='Escape')return
  $('messages').open=false
  $('messages').querySelector('summary').focus()
}

function studioTick(){
  if(busy||clients.length!==3)return
  paintWaiting()
  $('window').dataset.open=String([...widgets.values()].some(el=>el.oxState.window))
  if(refused&&feedback!==refused)offerRetry('')
  if(shell.dataset.view==='all')paintAll()
  if(shell.dataset.view==='screens')buildScreens()
  refreshTip()
}
