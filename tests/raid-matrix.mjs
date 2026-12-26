// Isolate each client build in its own process. All workers read the same
// built Studio, including when invoked from an unpacked release directory.
import {spawn} from 'node:child_process'
import {fileURLToPath} from 'node:url'

const suite=fileURLToPath(new URL('./interaction.mjs',import.meta.url))
const results=await Promise.all([16001,20505,20506].map(build=>new Promise(resolve=>{
  const child=spawn(process.execPath,[suite,'--built','--client-build='+build],{stdio:'inherit',windowsHide:true})
  child.on('error',error=>console.error('Client',build,error))
  child.on('close',code=>resolve({build,code}))
})))
for(const {build,code} of results){
  if(code!==0){
    console.error('Interaction suite failed for client',build)
    process.exitCode=1
  }
}
