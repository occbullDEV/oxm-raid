// Read the subset emitted by the WoW table writer. Never load player Lua.
// Refuse an incomplete file as a whole, including a partial final table.
export const cap=16*1024*1024
function scopeOf(entry){
  if(!Object.hasOwn(entry,'splitScope')) return undefined
  const tag=entry.splitScope
  return typeof tag==='string' && /^[a-f0-9]{64}$/.test(tag) ? tag : false
}
const decoder=new TextDecoder('utf-8',{fatal:true})
export function requireData(ok){ if(!ok) throw new Error('Unsupported or incomplete OXMRaid save') }
export function history(bytes){
  return readSave(bytes).rows
}
export function readSave(bytes){
  requireData(bytes.length<=cap)
  const src=decoder.decode(bytes)
  let pos=0, remaining=500000
  function match(re){
    re.lastIndex=pos
    const m=re.exec(src)
    if(m) pos=re.lastIndex
    return m?.[0]
  }
  function skip(){
    match(/(?:\s|--[^\r\n]*)*/uy)
  }
  function take(s){
    skip()
    requireData(src.startsWith(s,pos))
    pos+=s.length
  }
  function value(depth=0){
    requireData(depth<=48 && --remaining>=0)
    skip()
    if(src[pos]==='{'){
      const obj=Object.create(null)
      pos++
      skip()
      let index=1
      while(src[pos]!=='}'){
        let key
        if(src[pos]==='['){
          pos++
          key=value(depth+1)
          requireData(typeof key==='string'||Number.isSafeInteger(key))
          take(']')
          take('=')
        }else{
          key=match(/[a-zA-Z_]\w*(?=\s*=)/y)
          if(key) take('=')
          else key=index++
        }
        requireData(!Object.hasOwn(obj,key))
        obj[key]=value(depth+1)
        skip()
        if(src[pos]===','||src[pos]===';'){ pos++;skip() }
        else requireData(src[pos]==='}')
      }
      pos++
      return obj
    }
    if(src[pos]==='"'){
      const str=match(/"(?:[^"\\\n\r]|\\(?:["\\nrt]|[0-9]{1,3}|\r?\n))*"/y)
      requireData(str && str.length<=1050002)
      const unescaped=str.slice(1,-1).replace(/\\([0-9]{1,3}|["\\nrt]|\r?\n)/g,(_,v)=>{
        if(/^\d/.test(v)){
          requireData(+v<=127)
          return String.fromCharCode(+v)
        }
        return ({n:'\n',r:'\r',t:'\t'})[v]??v
      })
      return unescaped
    }
    const token=match(/true|false|nil|-?\d+(?:\.\d*)?(?:[eE][+-]?\d+)?/y)
    requireData(token)
    if(token==='true'||token==='false'||token==='nil') return token==='nil'?null:token==='true'
    requireData(Number.isFinite(+token))
    return +token
  }
  take('OXMRaidDB')
  take('=')
  const db=value()
  skip()
  requireData(pos===src.length && db?.history && typeof db.history==='object')
  const rows=Object.values(db.history)
  requireData(rows.length<=50000 && rows.every((_,i)=>Object.hasOwn(db.history,i+1)))
  if(!Object.hasOwn(db,'watchSource')) return {rows}
  const {host,instance,at}=db.watchSource||{}
  const valid=typeof host==='string' && /^[A-Za-z0-9-]{1,100}$/.test(host)
    && typeof instance==='string' && instance.length>0 && instance.length<=120
    && instance===instance.trim() && !/[\x00-\x1f\x7f\u2028\u2029]/.test(instance)
    && Number.isSafeInteger(at) && at>0
  const splitScope=valid && scopeOf(db.watchSource)
  return {rows,watchSource:valid && splitScope!==false?{host,instance,at,...(splitScope?{splitScope}:{})}:false}
}

// A per-character save contains multiple raids. Require an explicit time
// window and review of the proposed split. No inferred destination.
export function inspectAwards(rows,{from,until}){
  requireData(Number.isSafeInteger(from)&&Number.isSafeInteger(until)&&from>0&&until>from&&until-from<=86400)
  const seen=new Set(), entries=[], skipped={outside:0,uploaded:0,guild:0}
  for(const row of rows){
    requireData(Number.isSafeInteger(row?.at))
    if(row.at<from || row.at>=until){ skipped.outside++; continue }
    if(row.uploaded){ skipped.uploaded++; continue }
    const {id,player,item,at,response}=row
    if(response==='Bank'||response==='DE'){ skipped.guild++; continue }
    requireData(typeof id==='string' && /^oxr-[A-Za-z0-9-]{1,100}-\d{10}-\d{1,12}$/.test(id) && !seen.has(id))
    requireData(typeof player==='string' && /^[\p{L}][\p{L}\p{M}' -]{0,79}$/u.test(player))
    requireData(Number.isSafeInteger(item)&&item>0&&item<=99999999&&['MS','OS','BIS'].includes(response))
    seen.add(id)
    const splitScope=scopeOf(row)
    const award={id,player,itemID:item,time:at,response,offspec:response==='OS'?1:0,
      ...(splitScope!==undefined?{splitScope}:{})}
    const matched=row.receipt===player || row.partner===player
    const conflict=(row.receipt && row.receipt!==player)||(row.partner && row.partner!==player)
    const reason=conflict?'Recipient mismatch':row.manual?'Manual delivery':!matched?'No receipt':
      row.reply!==response?'Reply differs':''
    const label=v=>typeof v==='string'?v.slice(0,120):''
    const hex=v=>typeof v==='string' && /^[a-f0-9]{6}$/i.test(v)?v:''
    entries.push({...award,quality:Number.isInteger(row.quality)?row.quality:null,playerClass:label(row.class),
      classColor:hex(row.classColor),itemColor:hex(row.itemColor),reason,title:label(row.title),boss:label(row.boss),instance:label(row.instance),
      evidence:matched&&!conflict?(row.receipt===player?'Receipt':'Trade'):''})
  }
  return {entries,skipped}
}

export function preview(bytes,window){
  const {entries}=inspectAwards(history(bytes),window)
  const ready=[], review=[]
  for(const {reason,title,boss,instance,evidence,quality,playerClass,classColor,itemColor,...award} of entries) (reason?review:ready).push(award)
  return {ready,review}
}

const two=n=>String(n).padStart(2,'0')
export function localDay(date){
  return [date.getFullYear(),two(date.getMonth()+1),two(date.getDate())].join('-')
}

// Match the addon's Gargul export, including the OXM epoch extension.
// Selection includes the reviewed fields so a changed copy loses approval.
export function signature(row){ return JSON.stringify(row) }
export function awardScope(row){ return scopeOf(row)??'legacy' }
export function lootCSV(entries,selection){
  const lines=['dateTime,character,itemID,offspec,id,oxmEpoch']
  let destination
  for(const row of entries){
    if(!selection.has(signature(row))) continue
    requireData(!row.reason && row.evidence)
    // CSV carries no split field. Enforce the boundary before dropping it.
    const key=awardScope(row)
    requireData(key && (!destination || destination===key))
    destination=key
    lines.push([localDay(new Date(row.time*1000)),row.player,row.itemID,row.offspec,row.id,row.time].join(','))
  }
  requireData(lines.length>1 && lines.length===selection.size+1)
  return lines.join('\n')
}
