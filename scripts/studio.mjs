// Builds the studio: OXM-Raid-Lab.html, with the pages it contains.
//   pnpm studio
import {spawnSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'
import {ready} from './setup.mjs'

await ready()
const root=fileURLToPath(new URL('../',import.meta.url))
for(const file of ['companion/build.mjs','lab/build.mjs']){
  const {status}=spawnSync(process.execPath,[file],{cwd:root,stdio:'inherit',windowsHide:true})
  if(status!==0)process.exit(status||1)
}
console.log('Open this file in a browser: '+root+'OXM-Raid-Lab.html')
