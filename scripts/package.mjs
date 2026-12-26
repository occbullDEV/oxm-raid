// Build the addon zip players install: three folders, one version (from the main toc).
//   pnpm package
// Needs only Node. The same files give the same contents in the same order on every system.
import {mkdirSync,readFileSync,writeFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {crc32,deflateRawSync,inflateRawSync} from 'node:zlib'
import {filesOf,folders,problems,root,version} from './addons.mjs'

const wrong=problems()
if(wrong.length){console.error('No zip built:\n'+wrong.join('\n'));process.exit(1)}

// One fixed date (1 January 2026), so that building twice gives the same zip.
const time=0,date=(2026-1980)<<9|1<<5|1
const local=[],central=[]
let offset=0
// The GPL asks for its text and the other notices with every copy.
const contents=folders.flatMap(filesOf).map(name=>[name,name]).concat([['OXMRaid/LICENSE.txt','LICENSE'],['OXMRaid/THIRD-PARTY.md','THIRD-PARTY.md']])
for(const [name,source] of contents){
  const data=readFileSync(root+source),packed=deflateRawSync(data,{level:9}),path=Buffer.from(name)
  if(!inflateRawSync(packed).equals(data))throw Error('Compression changed '+name)
  // The fields the local and the central header share: version 2.0, UTF-8 names, deflate.
  const shared=Buffer.alloc(26)
  shared.writeUInt16LE(20,0)
  shared.writeUInt16LE(0x800,2)
  shared.writeUInt16LE(8,4)
  shared.writeUInt16LE(time,6)
  shared.writeUInt16LE(date,8)
  shared.writeUInt32LE(crc32(data),10)
  shared.writeUInt32LE(packed.length,14)
  shared.writeUInt32LE(data.length,18)
  shared.writeUInt16LE(path.length,22)
  local.push(Buffer.from('PK\x03\x04'),shared,path,packed)
  const rest=Buffer.alloc(14)
  rest.writeUInt32LE(offset,10)
  central.push(Buffer.from('PK\x01\x02\x14\x00'),shared,rest,path)
  offset+=30+path.length+packed.length
}
const directory=Buffer.concat(central),count=central.length/4,end=Buffer.alloc(18)
if(count>65535||offset>0xffffffff)throw Error('Too big for a plain zip')
end.writeUInt16LE(count,4)
end.writeUInt16LE(count,6)
end.writeUInt32LE(directory.length,8)
end.writeUInt32LE(offset,12)
const zip=Buffer.concat([...local,directory,Buffer.from('PK\x05\x06'),end])

mkdirSync(root+'dist',{recursive:true})
const target='dist/OXMRaid-'+version()+'.zip'
writeFileSync(root+target,zip)
console.log(target,count,'files,',zip.length,'bytes, SHA256',createHash('sha256').update(zip).digest('hex'))
