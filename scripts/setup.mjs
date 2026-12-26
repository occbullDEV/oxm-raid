// The mistakes a new checkout makes, said in words before anything else runs.
// Only plain imports here: this file has to load on an old Node too.
import * as fs from 'node:fs'
import * as os from 'node:os'
import {fileURLToPath,pathToFileURL} from 'node:url'
import {createRequire} from 'node:module'

const root=fileURLToPath(new URL('../',import.meta.url))
const about=JSON.parse(fs.readFileSync(root+'package.json','utf8'))

export function stop(...lines){
  console.error('\n'+lines.join('\n')+'\n')
  process.exit(1)
}

export async function ready(){
  const wanted=parseInt(about.engines.node.replace(/\D*/,''),10)
  if(parseInt(process.versions.node,10)<wanted)
    stop('This is Node '+process.versions.node+', the project needs Node '+wanted+' or newer.','Get it from https://nodejs.org, then run "pnpm install" again.')
  const names=Object.keys(about.devDependencies)
  const missing=names.filter(name=>!fs.existsSync(root+'node_modules/'+name+'/package.json'))
  if(missing.length)
    stop(missing.length===names.length?'The dependencies are not installed.':'Not installed: '+missing.join(', ')+'.','Run this first, in '+root,'','  pnpm install')
  // There but unusable: node_modules copied from another folder or another system.
  for(const name of ['wasmoon-lua5.1','sharp']){
    try{await import(name)}
    catch(error){
      stop('"'+name+'" is installed but does not start: '+String(error.message).trim().split('\n')[0],
        'This happens when node_modules was copied from another folder or another system (Windows and WSL cannot share it).',
        'Delete the node_modules folder, then run "pnpm install".')
    }
  }
}

function browsers(){
  const env=process.env
  if(process.platform==='win32')return [env.PROGRAMFILES,env['PROGRAMFILES(X86)'],env.LOCALAPPDATA].filter(Boolean)
    .flatMap(at=>[at+'\\Google\\Chrome\\Application\\chrome.exe',at+'\\Chromium\\Application\\chrome.exe'])
    .concat([env['PROGRAMFILES(X86)'],env.PROGRAMFILES].filter(Boolean).map(at=>at+'\\Microsoft\\Edge\\Application\\msedge.exe'))
  if(process.platform==='darwin')return ['Google Chrome','Chromium','Microsoft Edge']
    .flatMap(name=>['/Applications/',os.homedir()+'/Applications/'].map(at=>at+name+'.app/Contents/MacOS/'+name))
  return ['google-chrome','google-chrome-stable','chromium','chromium-browser','microsoft-edge']
    .flatMap(name=>(env.PATH||'').split(':').filter(Boolean).map(at=>at+'/'+name))
}

// The path of a Chrome that starts. Without a path it looks in the usual places.
export async function browser(path){
  const example={win32:'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',darwin:'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'}[process.platform]||'/usr/bin/google-chrome'
  const how=['Give the path of Chrome, Chromium or Edge, for example:','','  node scripts/check.mjs --browser "'+example+'"']
  const found=path||[process.env.CHROME_PATH,...browsers()].find(p=>p&&fs.existsSync(p))
  if(!found)stop('No Chrome, Chromium or Edge in the usual places.',...how)
  if(!fs.existsSync(found))stop('There is no browser at '+found,...how)
  if(!fs.statSync(found).isFile())stop(found+' is a folder, not the program itself.',...how)
  const require=createRequire(import.meta.url)
  const {chromium}=(await import(pathToFileURL(require.resolve('playwright-core')).href)).default
  try{await (await chromium.launch({executablePath:found,headless:true,timeout:60000})).close()}
  catch(error){stop('This does not start as a headless browser: '+found,String(error.message).split('\n')[0].slice(0,300),'',...how)}
  return found
}
