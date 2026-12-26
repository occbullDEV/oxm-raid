// Which characters a TrueType font has, and how wide they are. Shared by the font and locale tests.
import {readFileSync} from 'node:fs'
const cache={}
export function font(path){
  if(cache[path])return cache[path]
  const b=readFileSync(path),u=i=>b.readUInt16BE(i),l=i=>b.readUInt32BE(i),at={}
  for(let i=12;i<12+16*u(4);i+=16)at[b.toString('ascii',i,i+4)]=l(i+8)
  const map=new Map()
  for(let i=0;i<u(at.cmap+2);i++){
    const t=at.cmap+l(at.cmap+4+i*8+4)
    if(u(t)===12)for(let g=0;g<l(t+12);g++){
      const s=t+16+g*12
      for(let c=l(s);c<=l(s+4);c++)map.set(c,l(s+8)+c-l(s))
    }else if(u(t)===4){
      const n=u(t+6)/2
      for(let s=0;s<n;s++){
        const end=u(t+14+s*2),start=u(t+16+n*2+s*2),delta=u(t+16+n*4+s*2),where=t+16+n*6+s*2,range=u(where)
        for(let c=start;c<=end&&c<65535;c++){
          let g=range?u(where+range+(c-start)*2):c
          if(g)g=(g+delta)&65535
          if(g)map.set(c,g)
        }
      }
    }
  }
  const units=u(at.head+18),count=u(at.hhea+34)
  const width=c=>{const g=map.get(c);return g===undefined?undefined:u(at.hmtx+Math.min(g,count-1)*4)/units}
  return cache[path]={has:c=>map.has(c),width}
}
export function missing(path,text){return [...new Set(text)].filter(ch=>!font(path).has(ch.codePointAt(0)))}
const faces={MapNote:'LiberationSans-Bold',Display:'Manrope-SemiBold',Body:'Manrope-Medium',FallbackTitle:'Inter_600SemiBold',Fallback:'Inter_400Regular',Data:'JetBrainsMonoNL-Regular'}
export const facePath=name=>'OXMRaid/Fonts/'+faces[name]+'.ttf'
// Advance widths before kerning. A character the face does not have counts as a
// full square, which is what the Korean and Chinese fonts of the game draw.
export const measure={
  line(face,size,text){
    const f=font(facePath(face))
    let w=0
    for(const ch of text)w+=(f.width(ch.codePointAt(0))??1)*size
    return w
  },
  lines(face,size,width,text){
    let n=0
    for(const part of text.split('\n')){
      let used=0
      n++
      for(const word of part.match(/[⺀-鿿가-힯]|[^ ⺀-鿿가-힯]+ *| +/g)||[]){
        const w=measure.line(face,size,word.trimEnd())
        if(used&&used+w>width){n++;used=0}
        used+=measure.line(face,size,word)
      }
    }
    return n
  },
  wrapped:(face,size,width,text)=>measure.lines(face,size,width,text)*size*1.4
}
