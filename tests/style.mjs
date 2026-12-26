import {Lua} from 'wasmoon-lua5.1'
import {readFileSync as file,readdirSync as ls,existsSync} from 'node:fs'
import {strict as assert} from 'node:assert'
import {symbols} from '../lab/symbols.mjs'
import {decodeTga} from '../lab/media.mjs'

const read=f=>file(f,'utf8')
const vm=await Lua.create()
const run=s=>vm.doString(s)
const toc=read('OXMRaid/OXMRaid.toc').split(/\r?\n/)
assert(toc.includes('Theme.lua') && toc.indexOf('Theme.lua') < toc.indexOf('Widgets.lua'))
const css=read('lab/theme.css')
assert(!css.includes('url('))
const sharedTokens=Object.fromEntries(Array.from(css.matchAll(/--(\w+):\s*#([a-f0-9]{6})/gi),m=>[m[1],m[2]]))
function linear(c) {
  const x=parseInt(c,16)/255
  return x<=.04045?x/12.92:((x+.055)/1.055)**2.4
}
function luma(c) {
  const [r,g,b]=c.match(/../g).map(linear)
  return .2126*r+.7152*g+.0722*b
}
function contrast(a,b) { return (luma(a)+.05)/(luma(b)+.05) }
try {
  await run('A={shown=function(name) return name end} version=16001 who=1\n'+read('tests/wow.lua'))
  for (const f of ['Libs/json.lua','Safe.lua','Locale.lua','Specs.lua','Theme.lua','Widgets.lua']) {
    vm.ctx.src=read('OXMRaid/'+f)
    await run('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
  }
  const {colors,classes,states,faces}=JSON.parse(await run('return A.json.encode(A.theme)'))
  assert(Object.keys(sharedTokens).length>=12)
  for(const [name,value] of Object.entries(sharedTokens))assert.equal(value,colors[name],name+' out of sync')
  assert.deepEqual(classes,{DRUID:'ff7c0a',HUNTER:'aad372',MAGE:'3fc7eb',PALADIN:'f48cba',PRIEST:'ffffff',ROGUE:'fff468',SHAMAN:'0070dd',WARLOCK:'8788ee',WARRIOR:'c69b6d'})
  for(const [q,code] of ['9d9d9d','ffffff','1eff00','0070dd','a335ee','ff8000','e6cc80','00ccff','00ccff'].entries())
    assert.equal(await run('return A.W.itemColor(nil,'+q+')'),code)
  vm.ctx.palette=read('OXMRaid/Widgets.lua')
  await run(`
    local original=A.W
    RAID_CLASS_COLORS={MAGE={colorStr="ff69ccf0"},WARLOCK={r=.5,g=1,b=0}}
    C_ClassColor={GetClassColor=function(k) if k=="SHAMAN" then return {GenerateHexColor=function() return "ff0011AA" end} end end}
    ITEM_QUALITY_COLORS={[4]={hex="|cffa335ee"}}
    C_Item.GetItemQualityColor=function(q) if q==3 then return 0,.44,.87,"ff0070DD" end end
    assert(loadstring(palette))("OXMRaid",A)
    assert(A.W.classColors.MAGE=="69ccf0" and A.W.classColors.WARLOCK=="80ff00" and A.W.classColors.SHAMAN=="0011aa")
    assert(A.W.itemColor(nil,3)=="0070dd" and A.W.itemColor(nil,4)=="a335ee")
    assert(A.W.itemColor(nil,55)==A.W.c.pearl)
    A.W=original
  `)
  const rows=[colors.panel,colors.alt,colors.selected,colors.forest,colors.hover,states[colors.selected].hover,states[colors.forest].hover]
  const ratios=[]
  for(const base of rows)for(const text of [colors.quiet,colors.mint,colors.you,colors.red,colors.dim,colors.amber]) {
    const ratio=contrast(text,base)
    assert(ratio>=4.5,text+' on '+base+' measures '+ratio.toFixed(2))
    ratios.push(ratio)
  }
  for(const base of [colors.active,colors.raised,...Object.entries(states).filter(([k])=>k!==colors.primary).flatMap(([,s])=>[s.hover,s.pressed])]) assert(contrast(colors.pearl,base)>=4.5)
  // The one filled button carries dark text.
  for(const base of [colors.primary,states[colors.primary].hover,states[colors.primary].pressed]) assert(contrast(base,colors.ink)>=4.5)
  console.log('PASS '+Object.keys(sharedTokens).length+' shared tokens, '+ratios.length+' row color pairs, minimum '+Math.min(...ratios).toFixed(2)+':1')
  const fonts=ls('OXMRaid/Fonts').filter(f=>f.endsWith('.ttf')).sort()
  assert.deepEqual(fonts,Object.values(faces).sort())
  for(const f of fonts)assert(read('lab/build.mjs').includes(f.replace('.ttf','')))
  for(const license of ['Manrope','Inter','JetBrainsMono','Liberation'])assert(read('OXMRaid/Fonts/'+license+'-OFL.txt').includes('SIL OPEN FONT LICENSE'))
  const assets=ls('OXMRaid/Media').filter(s=>s.endsWith('.tga'))
  const markers='circle cross diamond moon skull square star triangle'.split(' ').map(m=>'mark-'+m)
  const expected=['Ox',...Object.keys(symbols),...markers]
  for(const key of expected) assert(assets.includes(key+'.tga'),key+' missing')
  for(const f of assets) {
    const {width,height,data}=decodeTga(file('OXMRaid/Media/'+f))
    for(const n of [width,height])assert(n && !(n&(n-1)),f+' dimension is not a power of two')
    assert(data.some((alpha,i)=>i%4===3 && alpha>=128))
  }
  console.log('PASS '+fonts.length+' bundled and embedded faces, OFL notices and '+assets.length+' visible textures')
  if(existsSync('OXMRaid/Arenas')) {
    const arenas=ls('OXMRaid/Arenas').filter(f=>/\.blp$/i.test(f))
    for(const f of arenas) {
      const b=file('OXMRaid/Arenas/'+f)
      const u=i=>b.readUInt32LE(i)
      assert.equal(b.toString('ascii',0,4),'BLP2',f)
      assert(u(12)>0 && u(16)>0 && u(20)>=148 && u(84)>0,f)
      let end=148
      for(let i=0;i<16;i++) {
        const pos=u(20+4*i),size=u(84+4*i)
        if(!size && !pos) continue
        assert(pos>=end && size>0 && pos+size<=b.length,f+' invalid mip '+i)
        end=pos+size
      }
    }
    console.log('PASS '+arenas.length+' BLP2 arena headers and mip ranges')
  }
  vm.ctx.localeSource=read('OXMRaid/Locale.lua')
  await run(`
    local W,T,c=A.W,A.theme,A.W.c
    A.units={}
    local proto=getmetatable(CreateFrame("Frame")).__index
    local paints=0
    function proto:SetColorTexture(r,g,b,a)
        assert(a>=0 and a<=1 and r>=0 and g>=0 and b>=0)
        paints=paints+1
    end
    STANDARD_TEXT_FONT="client"
    function proto:SetFont(path,size)
        self.file,self.fontSize=path,size
        return not self.fail
    end
    local holder=CreateFrame("Frame")
    for role,face in pairs(T.roles) do
        local text=W.label(holder,0,0,100,30,role)
        assert(text.file==T.fonts..T.faces[face] and text.fontSize==T.size[role])
        text.fail=true
        W.typeface(text,role)
        assert(text.file==STANDARD_TEXT_FONT)
    end
    local clicks=0
    local b=W.button(holder,0,0,155,32,"Vote",function() clicks=clicks+1 end)
    local f=b.scripts
    for _,fill in ipairs({c.raised,c.active,c.forest,c.selected}) do
        local palette=T.states[fill] or c
        W.tint(b,fill)
        assert(b.bg.lastColor==fill)
        f.OnEnter(b)
        assert(b.bg.lastColor==palette.hover)
        f.OnMouseDown(b,"LeftButton")
        assert(b.bg.lastColor==palette.pressed)
        f.OnMouseUp(b)
        assert(b.bg.lastColor==palette.hover)
        f.OnClick(b)
        f.OnLeave(b)
        assert(b.bg.lastColor==fill)
        f.OnEnter(b)
        f.OnMouseDown(b,"LeftButton")
        f.OnHide(b)
        assert(b.bg.lastColor==fill and not b.pressed and not b.over)
    end
    W.bind(b,"Unavailable",nil,c.panel)
    f.OnEnter(b)
    f.OnMouseDown(b,"LeftButton")
    f.OnClick(b)
    assert(clicks==4 and b.bg.lastColor==c.panel)
    GameTooltip={
        SetOwner=function(self,owner) self.owner=owner end,
        SetHyperlink=function(self,link) self.link=link end,
        AddLine=function(self,text) self.line=text end,
        IsOwned=function(self,owner) return self.owner==owner end,
        Show=function(self) self.visible=true end,
        Hide=function(self) self.visible=false self.owner=nil end,
    }
    W.tooltip(b,"First",101)
    assert(GameTooltip.visible and GameTooltip.link=="item:101")
    W.tooltip(b,"Second",102)
    assert(GameTooltip.link=="item:102" and GameTooltip.line=="Second")
    W.tooltip(b,nil)
    assert(not GameTooltip.visible)
    GameTooltip=nil
    W.resize(b,0,0,170,32)
    assert(b.rim.pw==162 and b.outline.pw==170 and b.txt.pw==170-2*T.inset)
    local before,n=paints,#frames
    for i=1,4000 do W.tint(b,c.panel) end
    assert(#frames==n and paints==before)
    assert(W.person("Ana",true,"MAGE"):find("YOU"))
    assert(W.marker("../bad")=="")
    local special=W.label(holder,0,0,150,30,"body")
    W.text(special,"Шаман")
    assert(special.file==T.fonts..T.faces.fallback)
    W.text(special,"Mira Vale")
    assert(special.file==T.fonts..T.faces.body)
    for _,locale in ipairs({"zhCN","zhTW","koKR"}) do
        GetLocale=function() return locale end
        assert(loadstring(localeSource))("OXMRaid",A)
        assert(loadstring(src))("OXMRaid",A)
        local text=A.W.label(holder,0,0,100,30,"body")
        assert(text.file==STANDARD_TEXT_FONT)
    end
  `)
  console.log('PASS Lua roles, fallback, hover/press/release/hide, inert action, 4,000 unchanged state applications with no paints or frames')
} finally { vm.global.close() }
// Measure against TTF advance widths before kerning. This catches clipped
// controls in the simulation without relying on the OS font library.
function metrics(ttf) {
  const b=file('OXMRaid/Fonts/'+ttf)
  const u16=i=>b.readUInt16BE(i),u32=i=>b.readUInt32BE(i)
  const tables={}
  for(let i=12;i<12+u16(4)*16;i+=16)tables[b.toString('ascii',i,i+4)]=u32(i+8)
  const units=u16(tables.head+18),last=u16(tables.hhea+34)-1
  const cm=tables.cmap
  let base
  for(let i=cm+4;i<cm+4+u16(cm+2)*8;i+=8) {
    const loc=cm+u32(i+4)
    if(u16(i)===3 && u16(loc)===4)base=loc
  }
  assert(base,'Missing Unicode BMP mapping in '+ttf)
  const segs=u16(base+6)/2,end=base+14,start=end+2*segs+2,delta=start+2*segs,range=delta+2*segs
  const cached=new Map()
  function advance(ch) {
    if(cached.has(ch))return cached.get(ch)
    const code=ch.codePointAt(0)
    for(let d=0;d<2*segs;d+=2) {
      if(code>u16(end+d))continue
      if(code<u16(start+d))break
      const r=u16(range+d)
      const g=r?u16(range+d+r+2*(code-u16(start+d))):code
      const index=(g+u16(delta+d))&0xffff
      assert(g && index,'Missing glyph in '+ttf+' '+ch)
      const width=u16(tables.hmtx+4*Math.min(index,last))/units
      cached.set(ch,width)
      return width
    }
    throw Error('Unsupported glyph '+ch+' in '+ttf)
  }
  return (s,size)=>[...s].reduce((w,ch)=>w+advance(ch)*size,0)
}
const widths={Body:metrics('Manrope-Medium.ttf'),Display:metrics('Manrope-SemiBold.ttf'),Fallback:metrics('Inter_400Regular.ttf'),FallbackTitle:metrics('Inter_600SemiBold.ttf'),Data:metrics('JetBrainsMonoNL-Regular.ttf')}
for(const [role,calc] of Object.entries(widths))assert(calc(['Body','Display'].includes(role)?'Fíre Àëü':'Fíre Шаман Àëü',14)>0,role)
const demo=await Lua.create()
try {
  await demo.doString('A={} version=16001 who=1\n'+read('tests/wow.lua')+'\n'+read('lab/bridge.lua'))
  for(const f of toc.filter(f=>f.endsWith('.lua'))) {
    demo.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
    await demo.doString('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
  }
  const fails=new Set()
  const qualities=new Set()
  let cells=0, epic=false, brand=false, warrior=false
  for(const scene of ['boot()','example()','A.show("Settings")','A.show("Settings") for _,b in ipairs(frames) do if b.oxAction=="options/section/junk" then b.callback() break end end','A.show("Settings") for _,b in ipairs(frames) do if b.oxAction=="options/section/queue" then b.callback() break end end','A.show("Voters")','A.db.junk=true mixedDrops(false)','A.show("Priorities")','A.db.loot.quantities={["2835"]=10} A.refresh()','A.show("History")','A.show("Import")','A.show("Loot") fire("LOOT_OPENED",false)','A.show("Copies")','A.show("NextVote")','A.show("Handoffs")','A.show("Trades")','A.show("Bags")','A.show("AutoLoot")','A.show("Mine")','A.show("SkipList")','A.show("Readiness")','A.show("Totals")','A.show("RollLog")','A.show("Priorities") for _,b in ipairs(frames) do if b.oxAction and b.oxAction:find("^Priorities/Check names/") then b.callback() break end end','A.show("Loot")','assert(A.open(A.drops[1])) A.refresh()','A.show("RollSetup")','A.show("Voters")','A.show("Handoffs")','A.show("Loot") A.startRolls() A.refresh()']) {
    await demo.doString(scene)
    for(const o of JSON.parse(demo.ctx.snapshot())) {
      if(!o.text || o.wrap || o.k!=='font')continue
      if(scene.startsWith('A.show("Settings")')) {
        for(const m of o.text.matchAll(/\|cff([\da-f]{6}(?:Poor|Common|Uncommon|Legendary))\|r/g))qualities.add(m[1])
      }
      epic ||= o.text.includes('|cffa335eeBrutality Blade|r')
      warrior ||= o.text.includes('|cffc69b6dMira Vale|r')
      brand ||= o.text==='|cff'+sharedTokens.pearl+'OXM|r|cff'+sharedTokens.amber+'.GG|r'
      let pixels=0
      const label=o.text.replace(/\|cff[\da-f]{6}|\|r/ig,'').replace(/\|T[^|:]+:(\d+)[^|]*\|t/g,(_,size)=>{pixels+=Number(size);return ''})
      pixels+=widths[o.face](label,o.size)
      if(pixels>o.w+.5)fails.add(JSON.stringify([label,Math.ceil(pixels),o.w]))
      cells++
    }
  }
  assert.deepEqual([...fails],[])
  assert.deepEqual(qualities,new Set(['9d9d9dPoor','ffffffCommon','1eff00Uncommon','ff8000Legendary']))
  assert.deepEqual({epic,brand,warrior},{epic:true,brand:true,warrior:true})
  console.log('PASS '+cells+' sample cells measured across 28 Lua screens using bundled font metrics')
} finally { demo.global.close() }
