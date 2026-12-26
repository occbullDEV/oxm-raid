// The first check, done in a second: every Lua file is in its .toc, every entry
// of a .toc exists with exactly that spelling, every file compiles as Lua 5.1
// and the version numbers agree. Reports everything it finds, with file and line.
import {readFileSync} from 'node:fs'
import {Lua} from 'wasmoon-lua5.1'
import {filesOf,folders,problems,root} from '../scripts/addons.mjs'

const found=problems(),scripts=folders.flatMap(filesOf).filter(f=>/\.lua$/i.test(f))
const vm=await Lua.create()
try{
  // A newer Lua would accept what the game refuses.
  for(const newer of ['goto done ::done::','local x=7//2','local x=1|2']){
    vm.ctx.src=newer
    if(await vm.doString('return loadstring(src)~=nil'))throw Error('This Lua is not 5.1: it accepts '+newer)
  }
  for(const file of scripts){
    const text=readFileSync(root+file,'utf8')
    // The client skips a byte order mark, the checks here would stumble over it.
    if(text.startsWith('\uFEFF')){found.push(file+':1: starts with a byte order mark, save it as UTF-8 without BOM');continue}
    vm.ctx.src=text
    vm.ctx.name='@'+file
    const error=await vm.doString('local f,e=loadstring(src,name) return e')
    if(error)found.push(error)
  }
}finally{vm.global.close()}
if(found.length){
  for(const problem of found)console.error(problem)
  process.exitCode=1
}else console.log('PASS',scripts.length,'Lua files in',folders.length,'addons compile as Lua 5.1, are in their .toc and have one version')
