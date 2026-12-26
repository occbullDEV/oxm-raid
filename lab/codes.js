function initCodes(samples,lab){
  const el=id=>document.getElementById('cb'+id)
  const client=el('client'), test=el('test'), field=el('text'), status=el('result')
  const rows=()=>samples[client.value]
  const current=()=>rows()[Number(test.value)]
  const steps=row=>lab?.action?.(row)||row.action
  function display(){
    const row=current()
    field.value=row.code
    field.scrollTop=0
    status.textContent=''
    const importer=lab?.target?.(row)||(client.value==='bandalar'?'Bram':client.value==='16001'?'Mira Vale':'Mira')
    el('directions').textContent='As '+importer+(lab?', select Fill import, then ':', open Import, paste the entire sample and choose ')+steps(row)+'.'
    el('expect').textContent=row.expect
  }
  function change(){
    test.replaceChildren(...rows().map((row,i)=>new Option(row.title,i)))
    test.value='0'
    display()
  }
  client.onchange=change
  test.onchange=display
  el('copy').onclick=async()=>{
    const row=current()
    try{
      await navigator.clipboard.writeText(row.code)
      if(current()===row)status.textContent='Copied. Choose '+steps(row)+'.'
    }catch{
      if(current()!==row)return
      field.focus()
      field.select()
      status.textContent='Selected. Press Ctrl+C to copy.'
    }
  }
  if(lab){
    client.disabled=true
    el('close').onclick=()=>lab.dialog.close()
    el('fill').onclick=()=>{
      const msg=lab.fill(current())
      if(msg)status.textContent=msg
      else lab.dialog.close()
    }
    lab.open.onclick=()=>{
      const profile=lab.build.value==='raid40'?'16001':lab.build.value
      if(client.value!==profile){client.value=profile;change()}
      else display()
      lab.dialog.showModal()
    }
  }else{
    el('close').remove()
    el('fill').remove()
  }
  change()
}
