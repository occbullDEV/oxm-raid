// Reads the addon's pictures for the studio. --surfaces draws the plain shapes of the window again.
import { readFileSync as read, writeFileSync as write, readdirSync } from 'node:fs'
import { PNG } from 'pngjs'
import { Resvg, initWasm } from '@resvg/resvg-wasm'
import assert from 'node:assert/strict'
const dir='OXMRaid/Media/'
export function decodeTga(b) {
  const width=b.readUInt16LE(12),height=b.readUInt16LE(14)
  assert.equal(b[2],2)
  assert.equal(b[16],32)
  assert.equal(b.length,18+width*height*4)
  const data=Buffer.alloc(width*height*4)
  for(let y=0;y<height;y++)for(let x=0;x<width;x++){
    const a=4*(y*width+x),k=18+4*((height-y-1)*width+x)
    data[a]=b[k+2]; data[a+1]=b[k+1]; data[a+2]=b[k]; data[a+3]=b[k+3]
  }
  return {width,height,data}
}
export function embed() {
  return Object.fromEntries(readdirSync(dir).filter(f=>f.endsWith('.tga')).map(f=>[
    f.slice(0,-4),'data:image/png;base64,'+PNG.sync.write(decodeTga(read(dir+f))).toString('base64')
  ]))
}
export function texture(name,png,n,ny=n){
  const {width:w,height:h,data}=PNG.sync.read(png)
  assert(Math.abs(w/h-n/ny)<.32,name+' aspect '+w+'x'+h)
  const b=Buffer.alloc(18+4*n*ny)
  b[2]=2;b[16]=32;b[17]=8;b.writeUInt16LE(n,12);b.writeUInt16LE(ny,14)
  // Area sample with alpha weighting for correct transparent edges.
  for(let y=0;y<ny;y++)for(let x=0;x<n;x++){
    let a=0,r=0,g=0,blue=0,num=0
    for(let i=Math.floor(y*h/ny);i<Math.floor((y+1)*h/ny);i++){
      for(let j=Math.floor(x*w/n);j<Math.floor((x+1)*w/n);j++){
        const s=(i*w+j)*4,f=data[s+3]
        a+=f;r+=data[s]*f;g+=data[s+1]*f;blue+=data[s+2]*f;num++
      }
    }
    const p=18+((ny-y-1)*n+x)*4
    if(a){b[p]=Math.round(blue/a);b[p+1]=Math.round(g/a);b[p+2]=Math.round(r/a);b[p+3]=Math.round(a/num)}
  }
  const image=decodeTga(b)
  assert(image.data.some((v,i)=>i%4===3 && v>150),name+' has no visible pixels')
  write(dir+name+'.tga',b)
}
// Neutral white shapes, tinted by the game. Sizes are 1:1 with the slice margins in Widgets.lua.
export async function surfaces(){
  await initWasm(read('node_modules/@resvg/resvg-wasm/index_bg.wasm')).catch(()=>{})
  const draw=(name,n,ny,body)=>{
    const svg=new Resvg('<svg xmlns="http://www.w3.org/2000/svg" width="'+n*8+'" height="'+ny*8+'" viewBox="0 0 '+n+' '+ny+'">'+body+'</svg>')
    const image=svg.render()
    texture(name,Buffer.from(image.asPng()),n,ny)
    image.free();svg.free()
  }
  draw('ui-fill',16,16,'<rect width="16" height="16" rx="4" fill="white"/>')
  draw('ui-card',32,32,'<rect width="32" height="32" rx="8" fill="white"/>')
  draw('ui-line',16,16,'<rect x=".5" y=".5" width="15" height="15" rx="3.5" fill="none" stroke="white"/>')
  draw('ui-cardline',32,32,'<rect x=".5" y=".5" width="31" height="31" rx="7.5" fill="none" stroke="white"/>')
  draw('ui-pill',32,32,'<circle cx="16" cy="16" r="16" fill="white"/>')
  // Black falloff around a window. The hollow middle never tints the panel.
  let rings=''
  for(let i=0;i<32;i++)rings+='<rect x="'+i+'" y="'+i+'" width="'+(128-2*i)+'" height="'+(128-2*i)+'" rx="'+(40-i)+'" fill="white" fill-opacity="'+(.0032*i).toFixed(4)+'"/>'
  draw('ui-shadow',128,128,rings)
  draw('ui-fade-down',8,64,'<defs><linearGradient id="g" x2="0" y2="1"><stop stop-color="white"/><stop offset="1" stop-color="white" stop-opacity="0"/></linearGradient></defs><rect width="8" height="64" fill="url(#g)"/>')
  draw('ui-fade-right',64,8,'<defs><linearGradient id="g"><stop stop-color="white"/><stop offset="1" stop-color="white" stop-opacity="0"/></linearGradient></defs><rect width="64" height="8" fill="url(#g)"/>')
}
if(process.argv.includes('--surfaces')){await surfaces();console.log('Surfaces written')}
