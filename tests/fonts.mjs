import {readFileSync,readdirSync} from 'node:fs'
import {join} from 'node:path'
import assert from 'node:assert/strict'
const dir=process.argv[2]||'OXMRaid/Fonts'
for(const file of readdirSync(dir).filter(f=>f.endsWith('.ttf'))){
  const b=readFileSync(join(dir,file))
  const u=i=>b.readUInt16BE(i)
  assert.equal(b.readUInt32BE(0),65536)
  const tables={}
  for(let i=12;i<12+16*u(4);i+=16)tables[b.toString('ascii',i,i+4)]=b.readUInt32BE(i+8)
  const start=tables.name
  const names={}
  for(let i=start+6;i<start+6+12*u(start+2);i+=12){
    if(u(i)!==3||u(i+4)!==1033)continue
    const a=start+u(start+4)+u(i+10)
    names[u(i+6)]=Buffer.from(b.subarray(a,a+u(i+8))).swap16().toString('utf16le')
  }
  assert(tables.cmap && tables.glyf && tables.head)
  console.log(file,names[4],names[0]?.slice(0,120),names[13]?.slice(0,75))
}
