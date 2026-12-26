// What the checks, the zip and link-addon have to agree on: which folders are
// the addon, which files are in them, and whether the lists and versions fit.
import {readFileSync,readdirSync} from 'node:fs'
import {fileURLToPath} from 'node:url'

export const root=fileURLToPath(new URL('../',import.meta.url))
export const folders=['OXMRaid','OXMRaid_Site','OXMRaid_Data']
const read=file=>readFileSync(root+file,'utf8')
const lines=file=>read(file).split(/\r?\n/)

// Every file of a folder with / in its path, in one order on every system.
// Leftovers of Finder, Explorer and editors are not part of the addon.
export function filesOf(folder){
  return readdirSync(root+folder,{withFileTypes:true})
    .filter(e=>!e.name.startsWith('.')&&!/^(thumbs\.db|desktop\.ini)$|~$/i.test(e.name))
    .flatMap(e=>e.isDirectory()?filesOf(folder+'/'+e.name):[folder+'/'+e.name])
    .sort((a,b)=>a<b?-1:1)
}
function versionLine(file,pattern){
  const all=lines(file),i=all.findIndex(l=>pattern.test(l))
  return {at:file+':'+(i+1),version:i<0?undefined:pattern.exec(all[i])[1]}
}
export const version=()=>versionLine('OXMRaid/OXMRaid.toc',/^## Version: (\S+)$/).version

// Problems with the .toc files and the version numbers, each as "file:line: what is wrong".
export function problems(){
  const found=[]
  for(const folder of folders){
    const toc=folder+'/'+folder+'.toc',files=filesOf(folder),listed=new Map()
    for(const [i,line] of lines(toc).entries()){
      const name=line.trim(),at=toc+':'+(i+1)+': '
      if(!name||name.startsWith('#'))continue
      const file=folder+'/'+name.replaceAll('\\','/')
      if(listed.has(file))found.push(at+name+' is already in line '+listed.get(file))
      listed.set(file,i+1)
      if(files.includes(file))continue
      const other=files.find(f=>f.toLowerCase()===file.toLowerCase())
      if(other)listed.set(other,i+1)
      found.push(at+(other?name+' is spelled '+other.slice(folder.length+1)+' on disk':'there is no file '+file))
    }
    for(const file of files)if(/\.lua$/i.test(file)&&!listed.has(file))
      found.push(file+':1: not in '+toc+', so the game never loads it')
  }
  const main=versionLine('OXMRaid/OXMRaid.toc',/^## Version: (\S+)$/)
  if(!main.version)return [...found,'OXMRaid/OXMRaid.toc:1: has no "## Version:" line']
  const number=main.version.split('-')[0]
  for(const {at,version} of [
    versionLine('OXMRaid/UI.lua',/^A\.version="([^"]+)"/),
    ...folders.slice(1).map(f=>versionLine(f+'/'+f+'.toc',/^## Version: (\S+)$/)),
    versionLine('package.json',/^\s*"version": "([^"]+)"/)
  ])if(version?.split('-')[0]!==number)found.push(at+': version '+version+', but '+main.at+' says '+main.version)
  return found
}
