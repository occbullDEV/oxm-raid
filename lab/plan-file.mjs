import {planScope} from '../companion/plan-scope.mjs'
// Read exactly the text file the user chooses. No directories, network or writes.
export async function planText(file){
  if(file.size>1050000 || !/\.txt$/i.test(file.name))throw Error('Choose a .txt export up to 1 MB.')
  const raw=await file.arrayBuffer()
  if(raw.byteLength!==file.size)throw Error('File changed during read.')
  const code=new TextDecoder('utf-8',{fatal:true}).decode(raw).trim()
  if(/^OXME:/.test(code))throw Error('Encrypted export. Choose a plain assignment export.')
  if(!/^OXM:[A-Za-z0-9+/]+={0,2}$/.test(code) || code.length%4)throw Error('Expected one complete OXM: code on a single line.')
  return code
}

// A changed file immediately retires the previous simulated inbox, even if
// the second read fails. Never apply or navigate in response to a watcher.
export function planSource({check,retire,update,wait}){
  let handle,scope,code='',generation=0,reading=false,watch=false
  const clear=()=>{code='';retire()}
  const report=(state,message)=>update({state,message,watch,canWatch:!!handle,ready:!!code})
  function reset(){
    generation++
    reading=watch=false
    handle=null
    scope=undefined
    clear()
    report('empty','Select a text file containing one OXM: assignment code.')
  }
  async function read(file){
    const token=generation
    if(reading||(!file&&!handle))return
    reading=true
    const readOne=async()=>planText(file||await handle.getFile())
    try{
      const first=await readOne()
      if(token!==generation)return
      if(first===code)return code
      clear()
      if(handle){
        report('reading','Checking for a complete save…')
        await wait()
        if(token!==generation)return
        const second=await readOne()
        if(token!==generation)return
        if(first!==second)throw Error('The export is still changing.')
      }
      let payload
      try {
        const base64=first.slice(4)
        const bytes=Uint8Array.fromBase64?Uint8Array.fromBase64(base64):Uint8Array.from(atob(base64),c=>c.charCodeAt(0))
        payload=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes))
      } catch {throw Error('Cannot read the assignment export.')}
      const incoming=planScope(payload)
      if(scope!==undefined && scope!==incoming)
        throw Error('The raid or split changed. Restore the original export or choose the file again to switch.')
      const message=check(first)
      if(!message)throw Error('Use an OXM v3 assignment export. Loot, council and roster codes go in Import.')
      scope=incoming
      code=first
      report('new',message)
    }catch(error){
      if(token!==generation)return
      clear()
      report('error',error.constructor===Error?error.message:'Cannot read this file. Select it again.')
    }finally{
      if(token===generation)reading=false
    }
  }
  return {
    reset,
    async open(file,source){
      reset()
      handle=source
      report('reading','Checking assignment…')
      await read(file)
    },
    toggle(on){
      watch=!!handle&&on
      // Stop future polls, but let a read already in progress finish. Aborting
      // mid-save would strand the picker on "Checking" with no usable export.
      if(watch)return read()
    },
    poll(){if(watch&&!reading)return read()},
    async current(){
      if(!code||reading)return
      const token=generation,previous=code
      if(handle)await read()
      if(token===generation&&code===previous)return code
    }
  }
}
