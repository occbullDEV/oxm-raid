// A small read-only picture of one client, drawn from the same snapshot as the
// real window. No focus, clicks or edit state, so it can be painted many times.
const miniArt=new Map()
function miniUrl(source){
  if(!source)return ''
  let url=miniArt.get(source)
  if(!url){
    // One shared blob per texture keeps a page of pictures light.
    const comma=source.indexOf(',')
    const bytes=Uint8Array.from(atob(source.slice(comma+1)),c=>c.charCodeAt(0))
    url='url("'+URL.createObjectURL(new Blob([bytes],{type:source.slice(5,source.indexOf(';'))}))+'")'
    miniArt.set(source,url)
  }
  return url
}
function miniStyle(o){
  const px=n=>n+'px'
  const style={left:px(o.x),top:px(o.y),width:px(o.w),height:px(o.h),background:o.bg||'',
    font:(o.size||13)+'px '+(o.face||'Body'),opacity:o.alpha??'',zoom:o.scale||'',
    zIndex:o.layer!=null?o.layer+2:'',textAlign:(o.align||'left').toLowerCase()}
  if(o.k==='font'&&!o.wrap)style.lineHeight=px(o.h)
  if(o.clip||o.rail)style.overflow='hidden'
  if(o.outline)Object.assign(style,{webkitTextStroke:'3px rgba(0,0,0,.8)',paintOrder:'stroke fill',overflow:'visible'})
  if(o.sprite&&!o.mask&&config.icons[o.sprite]){
    style.background=miniUrl(config.icons[o.sprite])+' center/contain no-repeat'
    if(o.round)style.borderRadius='50%'
  }
  if(o.room||o.mask){
    const [l,r,t,b]=o.uv||[0,1,0,1]
    const place=' '+px(-o.w*l/(r-l))+' '+px(-o.h*t/(b-t))+' / '+100/(r-l)+'% '+100/(b-t)+'% no-repeat'
    if(config.rooms[o.room])style.background=miniUrl(config.rooms[o.room])+place
    if(config.icons[o.mask])style.mask=miniUrl(config.icons[o.mask])+place
  }
  if(o.rotation)style.transform='rotate('+o.rotation+'rad)'
  if(o.angle!=null)Object.assign(style,{marginTop:px(-o.h/2),transformOrigin:'0 50%',transform:'rotate('+o.angle+'rad)'})
  if(config.equipment[o.art]){
    style.background=miniUrl(config.equipment[o.art])+' center/119% no-repeat'
    if(o.round)style.borderRadius='50%'
  }
  if(o.skin&&config.icons[o.skin]){
    const art=miniUrl(config.icons[o.skin])
    if(o.slice)style.webkitMaskBoxImage=art+' '+o.slice+' fill / '+o.slice+'px stretch'
    else style.mask=art+' 0 0 / 100% 100% no-repeat'
  }
  return style
}
function createMini(){
  const holder=document.createElement('div'),picture=document.createElement('div')
  holder.className='mini'
  holder.setAttribute('aria-hidden','true')
  holder.inert=true
  picture.className='miniPicture'
  holder.append(picture)
  new ResizeObserver(([entry])=>{
    if(entry.contentRect.width)picture.style.zoom=String(entry.contentRect.width/1234)
  }).observe(holder)
  let order='',last='',parts=new Map()
  function paint(raw){
    if(raw===last)return
    last=raw
    const items=JSON.parse(raw),ids=items.map(o=>o.i).join()
    if(ids!==order){
      order=ids
      parts=new Map()
      picture.replaceChildren()
    }
    for(const o of items){
      const key=JSON.stringify(o)
      let part=parts.get(o.i)
      if(part?.key===key)continue
      if(!part){
        part={el:document.createElement('div')}
        parts.set(o.i,part)
        ;(parts.get(o.p)?.el||picture).append(part.el)
      }
      const {el}=part
      if(part.key)el.removeAttribute('style')
      el.className=o.wrap||o.k==='EditBox'?'wrap':''
      Object.assign(el.style,miniStyle(o))
      if(o.text!==part.text){
        el.replaceChildren()
        if(o.text)colour(el,o.text)
      }
      part.key=key
      part.text=o.text
    }
  }
  return {holder,paint}
}
