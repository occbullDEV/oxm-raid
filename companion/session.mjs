import {cap,history,inspectAwards,signature,lootCSV,awardScope} from './awards.mjs'

export async function snapshot(file){
  if(file.name!=='OXMRaid.lua'||file.size>cap) throw Error('Choose a character’s OXMRaid.lua up to 16 MB.')
  const bytes=new Uint8Array(await file.arrayBuffer())
  if(bytes.length!==file.size) throw Error('Save changed during read')
  return bytes
}

// A rewrite can preserve file size and modification time. Check contents
// before exposing a changed save, then again before exporting a watched file.
export function sameBytes(a,b){
  if(!a||!b||a.length!==b.length) return false
  for(let i=0;i<a.length;i++) if(a[i]!==b[i]) return false
  return true
}
export async function stableRead(handle,current,wait){
  const first=await snapshot(await handle.getFile())
  if(sameBytes(first,current)) return current
  await wait()
  const second=await snapshot(await handle.getFile())
  if(!sameBytes(first,second)) throw Error('Save still changing')
  return second
}

export function session(sent=new Map()){
  let rows=[], entries=[], selected=new Set()
  let newKeys=[]
  let groups=new Map(), summary, preferred=null, explicit=false, needsChoice=false
  function showScope(scope){
    entries=groups.get(scope)??[]
    selected=new Set(entries.filter(r=>!r.reason && selected.has(signature(r))).map(signature))
    newKeys=entries.filter(r=>!r.reason&&!sent.has(r.id)).map(signature)
    return {...summary,entries,scope,hidden:summary.valid-entries.length}
  }
  function clearWindow(){
    groups.clear()
    entries=[]
    newKeys=[]
    summary=null
  }
  function filter(window){
    clearWindow()
    let inspected
    try { inspected=inspectAwards(rows,window) }
    catch(error){ selected.clear(); throw error }
    const {entries:all,skipped}=inspected
    const scopes=[]
    let blocked=0
    for(const row of all){
      const key=awardScope(row)
      if(!key){ blocked++; continue }
      if(!groups.has(key))groups.set(key,[])
      groups.get(key).push(row)
    }
    for(const [key,list] of groups){
      let first=list[0].time,last=first
      for(const row of list){
        first=Math.min(first,row.time)
        last=Math.max(last,row.time)
      }
      scopes.push({key,count:list.length,first,last})
    }
    summary={scopes,skipped,blocked,valid:all.length-blocked}
    // A watch refresh may add another split or replace the old one.
    // Retain a deliberate choice, never silently switch the destination.
    if((groups.size>1&&!explicit)||(groups.size&&preferred&&!groups.has(preferred)))needsChoice=true
    if(!needsChoice&&!preferred&&groups.size===1)preferred=scopes[0].key
    return showScope(!needsChoice&&groups.has(preferred)?preferred:null)
  }
  return {
    load(bytes,window){
      rows=[]
      clearWindow()
      try { rows=history(bytes) }
      catch(error){ selected.clear(); throw error }
      return filter(window)
    },
    filter,
    chooseScope(key){
      if(!groups.has(key))throw Error('Choose an available raid split')
      preferred=key
      explicit=true
      needsChoice=false
      return showScope(key)
    },
    marked:r=>selected.has(signature(r)),
    previous:r=>sent.has(r.id),
    changed:r=>sent.has(r.id)&&sent.get(r.id)!==signature(r),
    bulk(){
      const count=newKeys.reduce((n,key)=>n+Number(selected.has(key)),0)
      return {total:newKeys.length,count,retries:selected.size-count}
    },
    selectNew(on){
      for(const key of newKeys)if(on)selected.add(key);else selected.delete(key)
    },
    mark(r,on){
      if(!entries.includes(r)||r.reason) throw Error('Award unavailable')
      if(on) selected.add(signature(r))
      else selected.delete(signature(r))
    },
    size:()=>selected.size,
    csv:()=>lootCSV(entries,selected),
    prepare(){
      const csv=lootCSV(entries,selected)
      const batch=entries.filter(r=>selected.has(signature(r))).map(r=>[r.id,signature(r)])
      return {csv,finish(){
        // A file refresh or checkbox click can race an async clipboard write.
        // Only the copies in the completed write count as exported.
        for(const [id,key] of batch){
          sent.set(id,key)
          selected.delete(key)
        }
        newKeys=entries.filter(r=>!r.reason&&!sent.has(r.id)).map(signature)
      }}
    }
  }
}

// Audit the loaded snapshot independently of the CSV window and selection.
// Never copy a save row wholesale. Even the award ID contains a player GUID.
export function historyArchive(bytes){
  const rows=history(bytes),awards=[]
  const counts={total:rows.length,marked:0,unsubmitted:0,localOnly:0,skipped:0}
  for(const row of rows){
    const {at,item,player,response,uploaded}=row??{}
    if(!Number.isSafeInteger(at)||at<1||at>253402300799||
      !Number.isSafeInteger(item)||item<1||item>99999999||
      typeof player!=='string'||!/^[\p{L}][\p{L}\p{M}' -]{0,79}$/u.test(player)||
      !['MS','OS','BIS','Bank','DE'].includes(response)||
      (uploaded!=null&&typeof uploaded!=='boolean'&&!(Number.isSafeInteger(uploaded)&&uploaded>0))){
      counts.skipped++
      continue
    }
    const marked=!!uploaded
    counts[response==='Bank'||response==='DE'?'localOnly':marked?'marked':'unsubmitted']++
    awards.push({at,item,player,response,marked})
  }
  return {format:'OXMRaid-history',version:1,counts,awards}
}

export function demoBytes(now,revision,mixed=false){
  const rows=[
    ['Mira Stone','OS',18832,'Brutality Blade','receipt="Mira Stone"'],
    ['Mira Vale','MS',18832,'Brutality Blade','partner="Mira Vale"'],
    ['Kato Dawn','BIS',18842,'Staff of Dominance','receipt="Kato Dawn"'],
    ['Kato Dawn','MS',19140,'Cauterizing Band','manual=true'],
    ['Mira Stone','OS',18829,'Deep Earth Spaulders','partner="Mira Vale"'],
    ['Mira Vale','DE',18832,'Brutality Blade',''],
    ['Mira Vale','Bank',17204,'Eye of Sulfuras',''],
    ['Mira Vale','MS',18832,'Brutality Blade','uploaded=true'],
    ['Mira Vale','MS',18832,'Brutality Blade','receipt="Mira Vale"',-96000]
  ]
  if(revision) rows.push(['Mira Stone','MS',18814,'Choker of the Fire Lord','receipt="Mira Stone"'])
  return new TextEncoder().encode('OXMRaidDB = {history={'+rows.map(([player,response,item,title,evidence,offset],i)=>{
    const at=now+(offset??(-3500+367*i))
    if(mixed)evidence=(evidence?evidence+',':'')+'splitScope="'+([2,4].includes(i)?'b4f067':'3ace9b').padEnd(64,'0')+'"'
    return '{id="oxr-Demo-'+at+'-'+(i+1)+'",at='+at+',player="'+player+'",response="'+response+'",reply="'+response+
      '",quality=4,class="'+({'Mira Stone':'MAGE','Mira Vale':'WARRIOR','Kato Dawn':'HUNTER'})[player]+'",item='+item+',title="'+title+'",instance="Molten Core",'+evidence+'},'
  }).join('')+'}}')
}
