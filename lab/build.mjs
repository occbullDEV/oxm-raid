import samples from './samples.mjs'
import sharp from "sharp"
import dxt from "dxt-js"
import {readdirSync} from "node:fs"
import {embed} from './media.mjs'
import {existsSync, readFileSync as read, writeFileSync} from 'node:fs'
const file=f=>read(f,'utf8')
const lib='node_modules/wasmoon-lua5.1/'
const vm=file(lib+'dist/index.mjs').replace('import lodash from "lodash";',
  'const lodash={isArray:Array.isArray,isPlainObject:x=>x && Object.getPrototypeOf(x)===Object.prototype};')
const wasm='data:application/wasm;base64,'+read(lib+'dist/liblua5.1.wasm').toString('base64')
const scripts=file('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua')).map(p=>p.replaceAll('\\','/'))
const missing=scripts.filter(p=>!existsSync('OXMRaid/'+p))
if(missing.length){console.error('OXMRaid.toc lists '+missing.join(', ')+', but there is no such file.');process.exit(1)}
const names=scripts.map(p=>'@'+p)
const sources=scripts.map(p=>file('OXMRaid/'+p))
const fonts={MapNote:"LiberationSans-Bold",Display:'Manrope-SemiBold',Body:'Manrope-Medium',FallbackTitle:'Inter_600SemiBold',Fallback:'Inter_400Regular',Data:'JetBrainsMonoNL-Regular'}
const css=Object.entries(fonts).map(([name,face])=>'@font-face{font-family:'+name+';src:url(data:font/ttf;base64,'+read('OXMRaid/Fonts/'+face+'.ttf').toString('base64')+') format("truetype")}').join('\n')
const licenses=['Manrope','Inter','JetBrainsMono','Liberation'].map(n=>file('OXMRaid/Fonts/'+n+'-OFL.txt')).join('\n')
const rooms={}
for(const filename of readdirSync('OXMRaid/Arenas').filter(n=>n.endsWith('.blp'))){
  const b=read('OXMRaid/Arenas/'+filename)
  const w=b.readUInt32LE(12),h=b.readUInt32LE(16)
  const start=b.readUInt32LE(20)
  const raw=Buffer.from(dxt.decompress(b.subarray(start,start+b.readUInt32LE(84)),w,h,dxt.flags.DXT1))
  const webp=await sharp(raw,{raw:{width:w,height:h,channels:4}}).webp({quality:w>512?95:82}).toBuffer()
  rooms[filename.slice(0,-4)]='data:image/webp;base64,'+webp.toString('base64')
}
const equipment=Object.fromEntries(readdirSync('lab/icons').filter(f=>f.endsWith('.webp')).map(f=>[f.slice(0,-5),'data:image/webp;base64,'+read('lab/icons/'+f).toString('base64')]))
const config=JSON.stringify({scripts:sources,names,samples,companion:file('OXM-Loot-Companion.html'),rooms,equipment,bandalar:file("tests/bandalar.txt").trim(),rosters:['CLASSIC_PLUS','TBC'].map(e=>file('tests/roster-'+e+'.txt').trim()),examples:[file("tests/CLASSIC_PLUS.txt").trim(),file("tests/TBC.txt").trim()],wasm,icons:embed(),facade:file('tests/wow.lua'),bridge:file('lab/bridge.lua'),license:file(lib+'LICENSE')+'\n'+file('lab/LUA-LICENSE.txt')+'\n'+file('lab/EMSCRIPTEN-LICENSE.txt')+'\n'+licenses+'\n'+file('OXMRaid/Media/Lucide-LICENSE.txt')+'\n'+file('THIRD-PARTY.md')+'\n'+file('LICENSE')}).replaceAll('<','\\u003c')
const book=file('lab/codes.html'),style=file('lab/codes.css'),script=file('lab/codes.js')
writeFileSync('OXM-Import-Codes.html','<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>OXM Raid • Practice imports</title><style>body{background:#0b0a09;color-scheme:dark;margin:5vh auto}'+style+'</style><div id="codes">'+book+'</div><script>'+script+'\ninitCodes('+JSON.stringify(samples).replaceAll('<','\\u003c')+')</script></html>')
const html=file('lab/index.html').replace('/*PLANFILE*/',()=>file('companion/plan-scope.mjs').replace(/^export /gm,'')+'\n'+file('lab/plan-file.mjs').replace(/^import .*\n/,'').replace(/^export /gm,'')+'\n'+file('lab/plan-ui.js')).replace('/*BOOK*/',()=>book).replace('/*STYLE*/',()=>style).replace('/*CODES*/',()=>script).replace('/*STUDIO*/',()=>file('lab/mini.js')+'\n'+file('lab/studio.js')).replace('</style>',()=>file('lab/theme.css')+'</style>').replace('VAULT_IMAGE','data:image/webp;base64,'+read('lab/vault.webp').toString('base64')).replace('/*FONTS*/',()=>css).replace('FAVICON',embed().Ox).replace('/*RUNTIME*/',()=>vm.replace(/<\/script/gi,'<\\/script')).replace('/*CONFIG*/',()=>config)
writeFileSync('OXM-Raid-Lab.html',html)
console.log('Offline lab built with '+scripts.length+' Lua files')
