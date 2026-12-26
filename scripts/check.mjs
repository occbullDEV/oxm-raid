// Runs the checks side by side.
//   node scripts/check.mjs                  everything that needs no browser
//   node scripts/check.mjs --quick          without the long ones, for the inner loop
//   node scripts/check.mjs --long           only the long ones
//   node scripts/check.mjs --browser        the studio in a headless Chrome, Chromium or Edge
//   node scripts/check.mjs --browser PATH   the same with this browser
//   node scripts/check.mjs sync locale      only these files from tests/
//   node scripts/check.mjs --list           the names, nothing runs
//   --part 1/2                              the first of two halves, to share the work
//   --jobs N                                how many at once
import {spawn} from 'node:child_process'
import {existsSync,readdirSync} from 'node:fs'
import * as os from 'node:os'
import {fileURLToPath} from 'node:url'
import {parseArgs} from 'node:util'
import {browser,ready,stop} from './setup.mjs'

const root=fileURLToPath(new URL('../',import.meta.url))
const minutes=10
// raid-matrix starts interaction.mjs once per game version. locale starts locale-raid.mjs.
const helpers=['interaction','lua']
const long=['raid-matrix','locale','sync','delivery']
const isBrowser=name=>name.endsWith('-browser')
const all=readdirSync(root+'tests').filter(f=>f.endsWith('.mjs')).map(f=>f.slice(0,-4)).filter(name=>!helpers.includes(name)).sort()

// The path after --browser is optional, which parseArgs does not know.
const argv=process.argv.slice(2),at=argv.indexOf('--browser'),next=argv[at+1]
if(at>=0&&(!next||next.startsWith('--')||all.includes(next)))argv[at]='--browser='
let options
try{options=parseArgs({args:argv,allowPositionals:true,options:{quick:{type:'boolean'},long:{type:'boolean'},list:{type:'boolean'},browser:{type:'string'},jobs:{type:'string'},part:{type:'string'}}})}
catch(error){stop(error.message,'Options: --quick, --long, --browser [path], --list, --part 1/2, --jobs N, or names from tests/')}
const {values}=options
const positionals=options.positionals.map(name=>name.replace(/^(\.\/)?tests[\\/]/,'').replace(/\.mjs$/,''))

if(values.list){
  const plain=all.filter(name=>!isBrowser(name))
  console.log('Quick (pnpm test:quick):\n  '+plain.filter(name=>!long.includes(name)).join('\n  '))
  console.log('\nLong (also in pnpm test):\n  '+long.join('\n  '))
  console.log('\nIn a browser (pnpm test:browser):\n  '+all.filter(isBrowser).join('\n  '))
  process.exit(0)
}
const unknown=positionals.filter(name=>!all.includes(name))
if(unknown.length)stop('No such check: '+unknown.join(', '),
  ...unknown.map(name=>[name,all.filter(n=>n.includes(name)||name.includes(n))]).filter(([,like])=>like.length).map(([name,like])=>'Like '+name+': '+like.join(', ')),
  'All names: node scripts/check.mjs --list')
if(values.jobs!==undefined&&!/^[1-9]\d*$/.test(values.jobs))stop('--jobs needs a number, for example --jobs 4')
const part=/^([1-9]\d*)\/([1-9]\d*)$/.exec(values.part??'1/1')
if(!part||+part[1]>+part[2])stop('--part needs a share, for example --part 1/2')
if(values.quick&&values.long)stop('--quick and --long exclude each other. Without both, everything runs.')

let names=positionals.length?positionals:all.filter(name=>isBrowser(name)===(values.browser!==undefined))
if(values.quick)names=names.filter(name=>!long.includes(name))
if(values.long)names=names.filter(name=>long.includes(name))
// Long ones first, so they don't run alone at the end.
const order=name=>(long.indexOf(name)+long.length+1)%(long.length+1)
names.sort((a,b)=>order(a)-order(b))
names=names.filter((_,i)=>i%part[2]===part[1]-1)
// The texts alone take a second, so they belong to the quick run too.
const texts=values.quick&&!positionals.length&&+part[1]===1
if(!names.length)stop('Nothing to run with these options. All names: node scripts/check.mjs --list')
await ready()
const chrome=names.some(isBrowser)?await browser(values.browser):''

function run(file,...args){
  return new Promise(resolve=>{
    const started=Date.now()
    let output=''
    const child=spawn(process.execPath,[file,...args],{cwd:root,windowsHide:true})
    const timer=setTimeout(()=>{output+='\nError: stopped after '+minutes+' minutes';child.kill()},minutes*60000)
    child.stdout.setEncoding('utf8').on('data',d=>output+=d)
    child.stderr.setEncoding('utf8').on('data',d=>output+=d)
    child.on('error',e=>output+=e)
    child.on('close',code=>{
      clearTimeout(timer)
      resolve({name:file,ok:code===0,seconds:((Date.now()-started)/1000).toFixed(1),output})
    })
  })
}

// Lua names the file as it stands in the .toc ("UI.lua:12:"). Find it in the repository.
function place(file){
  return ['','OXMRaid/','OXMRaid_Site/','OXMRaid_Data/','tests/'].map(at=>at+file).find(f=>existsSync(root+f))||file
}
// The one line that says what went wrong, with file and line where there is one.
function headline(output){
  const lines=output.split(/\r?\n/).filter(l=>!l.startsWith('PASS'))
  const line=lines.find(l=>/^\s*(Uncaught )?\w*Error( \[\w+\])?: |^(locator|page|browserType|browser)\.\w+: /.test(l))||lines.find(l=>/\.lua:\d+: /.test(l))
  if(!line)return {text:lines.filter(l=>l.trim()).at(-1)?.slice(0,300)||'It stopped without a message'}
  const lua=[...line.matchAll(/([\w./\\-]+\.lua):(\d+): /g)].at(-1)
  if(lua){
    const file=place(lua[1].replaceAll('\\','/')),message=line.slice(lua.index+lua[0].length)
    return {file,line:lua[2],text:file+':'+lua[2]+': '+message.slice(0,300)}
  }
  const frames=[...output.matchAll(/^\s+at (?:async )?(?:(\S+) \()?.*?(tests|lab|companion)\/([\w.-]+):(\d+):\d+\)?(?: \{)?$/gm)]
  const frame=frames.find(f=>f[1]!=='run')||frames[0]
  const text=line.trim().replace(/^Error: /,'').slice(0,300)
  return frame?{file:frame[2]+'/'+frame[3],line:frame[4],text:frame[2]+'/'+frame[3]+':'+frame[4]+': '+text}:{text}
}
// Without the inside of Node and of the Lua machine, which hides the lines that matter.
function details(output){
  const kept=output.split(/\r?\n/)
    .filter(l=>!/node_modules|node:internal|^node:|^Node\.js v|^\s*\^+\s*$|let error = |triggerUncaughtException|^\s+\.\.\. \d+ lines matching/.test(l))
    .map(l=>l.length>400?l.slice(0,400)+' ...':l).join('\n').trim()
  return kept.length>4000?'...\n'+kept.slice(-4000):kept
}
function annotate({file,line,text}){
  // Shown at the line in the pull request.
  if(process.env.GITHUB_ACTIONS&&file)console.log('::error file='+file+',line='+line+'::'+text.replaceAll('%','%25'))
}

const begun=Date.now()
// First: does the addon load at all? Otherwise every other check fails with the same message.
const load=await run('tests/load.mjs')
if(!load.ok){
  console.error('FAILED load: the addon would not load in the game. Nothing else ran.\n\n'+details(load.output))
  for(const l of load.output.split('\n')){const m=/^([\w./-]+):(\d+): /.exec(l);if(m)annotate({file:m[1],line:m[2],text:l})}
  process.exit(1)
}
console.log('ok     load ('+load.seconds+' s)')
names=names.filter(name=>name!=='load')
// Several checks read the finished studio page.
if(names.length)for(const file of ['companion/build.mjs','lab/build.mjs']){
  const built=await run(file)
  if(!built.ok){
    const head=headline(built.output)
    console.error('FAILED to build the studio with '+file+'\n  '+head.text+'\n\n'+details(built.output))
    annotate(head)
    process.exit(1)
  }
}
const queue=[...names,...(texts?['locale quick']:[])],failed=[]
const cores=os.availableParallelism()
// A browser keeps two cores busy by itself, and slow clicks run into the time limits.
const jobs=Number(values.jobs)||(chrome?Math.min(6,Math.ceil(cores/2)):Math.min(8,Math.max(Math.min(cores,3),Math.ceil(cores/2))))
await Promise.all(Array.from({length:jobs},async()=>{
  while(queue.length){
    const name=queue.shift()
    const [file,...only]=name.split(' ')
    const result=await run('tests/'+file+'.mjs',...only,...(isBrowser(name)?[chrome]:[]))
    console.log((result.ok?'ok    ':'FAILED')+' '+name+' ('+result.seconds+' s)')
    if(result.ok)continue
    result.name=name
    result.head=headline(result.output)
    console.log('       '+result.head.text)
    annotate(result.head)
    failed.push(result)
  }
}))
for(const f of failed)console.error('\n===== '+f.name+' =====\n'+f.head.text+'\n\n'+details(f.output))
const total=names.length+1+(texts?1:0),took=Math.round((Date.now()-begun)/1000)
console.log('\n'+(total-failed.length)+' of '+total+' checks passed in '+took+' s')
if(failed.length){
  console.log('Again, only the failed: node scripts/check.mjs '+(failed.some(f=>isBrowser(f.name))&&values.browser?'--browser "'+values.browser+'" ':'')+failed.map(f=>f.name.split(' ')[0]).join(' '))
  process.exitCode=1
}
