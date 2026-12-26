// Puts the addon from this checkout into the game, for development.
//   pnpm link-addon "<path to Interface/AddOns>"
//   pnpm link-addon --remove "<path to Interface/AddOns>"
// OXMRaid and OXMRaid_Data become links: after a change, /reload is enough.
// OXMRaid_Site is copied, because the app OXM Sync writes your raids into it
// and they must not end up in a commit. Nothing that exists is overwritten.
import {cpSync,lstatSync,readlinkSync,realpathSync,statSync,symlinkSync,unlinkSync} from 'node:fs'
import {basename,dirname,join,resolve} from 'node:path'
import {parseArgs} from 'node:util'
import {root} from './addons.mjs'
import {stop} from './setup.mjs'

const linked=['OXMRaid','OXMRaid_Data'],copied='OXMRaid_Site'
let options
try{options=parseArgs({allowPositionals:true,options:{remove:{type:'boolean'}}})}
catch(error){stop(error.message)}
const {values:{remove},positionals}=options
const usage='  pnpm link-addon "C:\\Program Files (x86)\\World of Warcraft\\<game version>\\Interface\\AddOns"'
if(positionals.length!==1)stop('Give the AddOns folder of the game, in quotes:','',usage)
// "...\AddOns\" arrives with a quote at the end on Windows.
const addons=resolve(positionals[0].replace(/["\\/]+$/,''))
if(!statSync(addons,{throwIfNoEntry:false})?.isDirectory())stop('There is no folder '+addons,'',usage)
if(!/^addons$/i.test(basename(addons))||!/^interface$/i.test(basename(dirname(addons))))stop('This is not an Interface/AddOns folder: '+addons,'',usage)

const at=name=>join(addons,name)
// nothing, ours (a link to this checkout), link (to somewhere else) or real
function state(name){
  const info=lstatSync(at(name),{throwIfNoEntry:false})
  if(!info)return 'nothing'
  if(!info.isSymbolicLink())return 'real'
  try{return realpathSync(at(name))===realpathSync(join(root,name))?'ours':'link'}catch{return 'link'}
}
if(remove){
  for(const name of linked){
    if(state(name)==='ours'){unlinkSync(at(name));console.log('Removed the link '+at(name))}
    else if(state(name)!=='nothing')console.log('Left alone, not a link to this checkout: '+at(name))
  }
  if(state(copied)!=='nothing')console.log('Left alone, it can hold your raids: '+at(copied))
}else{
  const taken=linked.filter(name=>['real','link'].includes(state(name)))
  if(taken.length)stop('Already there, nothing was changed:',
    ...taken.map(name=>'  '+at(name)+(state(name)==='link'?' (a link to '+readlinkSync(at(name))+')':'')),
    'Close the game, move this away yourself, then try again.')
  for(const name of linked){
    if(state(name)==='ours'){console.log('Already linked: '+at(name));continue}
    // A junction needs no administrator on Windows. Other systems ignore the type.
    symlinkSync(join(root,name),at(name),'junction')
    console.log('Linked '+at(name)+' to '+join(root,name))
  }
  if(state(copied)==='nothing'){
    cpSync(join(root,copied),at(copied),{recursive:true,errorOnExist:true,force:false})
    console.log('Copied '+at(copied))
  }else console.log('Kept as it is: '+at(copied))
  console.log('Restart the game once, later /reload is enough. To undo: pnpm link-addon --remove "<the same folder>"')
}
