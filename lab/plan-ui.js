const planModal=$('planFile')
let planLabel='',planBusy=false
function planBlock(){
  if(busy||clients.length!==3)return 'Wait for the raid to start.'
  if(clients[0].ctx.labLeader()!==1)return 'Restore the original leader before staging a plan file.'
  if(active!==0)return 'Switch to the leader seat first.'
  if($('screen').querySelector('textarea[aria-label="Response note"]'))return 'Finish the response note first.'
  return clients[0].ctx.fileBlocked()
}
function planHint(){
  $('planHelp').textContent=planBlock()||'Open it from Import. Applying changes this player only. Send it to the raid afterwards.'
}
const planFiles=planSource({
  check:code=>clients[0]?.ctx.checkPlanFile(code),
  retire:()=>clients[0]?.ctx.revokeFile(),
  wait:()=>new Promise(resolve=>setTimeout(resolve,450)),
  update({state,message,watch,canWatch,ready}){
    const empty=state==='empty'
    $('planName').textContent=empty?'No file selected':planLabel
    $('planOpen').dataset.state=state
    $('planOpen').textContent=state==='new'?'Plan ready':state==='error'?'Check file':'Plan file'
    $('planInfo').textContent=message
    $('planStage').disabled=!ready
    $('planWatch').checked=watch
    $('planToggle').hidden=!canWatch
    $('planClear').disabled=empty
    $('planFallback').hidden=empty||canWatch||state==='error'
    planHint()
  }
})
$('planOpen').onclick=()=>{planHint();planModal.showModal()}
$('planClose').onclick=()=>planModal.close()
$('planClear').onclick=planFiles.reset
$('planWatch').onchange=()=>{
  const enabled=$('planWatch').checked
  planFiles.toggle(enabled)
  if($('planOpen').dataset.state==='staged')$('planOpen').textContent=enabled?'Watching':'Plan file'
}
function pollPlan(){
  if(!document.hidden&&!busy&&!planBusy)planFiles.poll()
}
setInterval(pollPlan,5000)
document.addEventListener('visibilitychange',pollPlan)
$('planInput').onchange=()=>{
  const file=$('planInput').files[0]
  if(file){
    planLabel=file.name
    planFiles.open(file)
    $('planInput').value=''
  }
}
$('planPick').onclick=async()=>{
  if(window.showOpenFilePicker){
    try{
      const [handle]=await window.showOpenFilePicker({types:[{description:'OXM assignment',accept:{'text/plain':['.txt']}}]})
      planLabel=handle.name
      return planFiles.open(null,handle)
    }catch(error){if(error.name==='AbortError')return}
  }
  $('planInput').click()
}
for(const phase of ['Before','After'])$('plan'+phase).onclick=()=>{
  const key=$('build').value
  const samples=config.samples[key]||config.samples['16001']
  const example=samples.find(row=>row.title==='Assignment swap · '+phase)
  planLabel=example.title
  planFiles.open(new File([example.code],'practice.txt'))
}
$('planStage').onclick=async()=>{
  if(planBusy)return
  const reason=planBlock()
  if(reason){$('planHelp').textContent=reason;return}
  planBusy=true
  try{
    const code=await planFiles.current()
    if(!planModal.open)return
    if(!code){$('planHelp').textContent='The file changed or is still being checked. Review the latest status before staging.';return}
    const stop=planBlock()
    if(stop){$('planHelp').textContent=stop;return}
    clients[0].ctx.stagePlan(code,true)
    $('planOpen').dataset.state='staged'
    $('planOpen').textContent=$('planWatch').checked?'Watching':'Plan file'
    planModal.close()
    feedback=''
    draw()
    ;[...frame.querySelectorAll('.click')].find(el=>actionLabel(el)==='Open update')?.focus({preventScroll:true})
  }finally{planBusy=false}
}
