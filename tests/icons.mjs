// The client draws a green square for an icon it does not have and says nothing.
// client-icons.txt lists what each game version really has, so every icon the
// addon can ask for by itself has to be in there.
import {readFileSync,readdirSync,existsSync} from 'node:fs'
import assert from 'node:assert/strict'
import {client} from './tour.mjs'

const rows=readFileSync('tests/client-icons.txt','utf8').split(/\r?\n/).filter(l=>l&&l[0]!=='#').map(l=>{
  const [,id,games,name]=/^(\d+) (both|forever) (.+)$/.exec(l)
  return {id:Number(id),games,name}
})
const byId=new Map(rows.map(r=>[r.id,r])),byName=new Map(rows.map(r=>[r.name,r.id]))
assert(byId.size===rows.length&&byName.size===rows.length,'an icon is listed twice')

// The studio has a picture of each one. None of them is in the addon.
assert.deepEqual(readdirSync('lab/icons').filter(f=>f!=='README.md').sort(),rows.map(r=>r.id+'.webp').sort())
for(const folder of ['OXMRaid','OXMRaid_Data','OXMRaid_Site'])for(const f of readdirSync(folder,{recursive:true}))
  assert(!/\.(webp|png|jpe?g)$|(^|[\\/])(spell-|(DRUID|HUNTER|MAGE|PALADIN|PRIEST|ROGUE|SHAMAN|WARLOCK|WARRIOR)[-.])/.test(f),folder+' has a game icon: '+f)

const names=new Map()
for(const version of [16001,20505,20506]){
  const has=id=>byId.get(id)?.games==='both'||version===16001&&byId.has(id)
  const vm=await client(version)
  try{
    const tables=JSON.parse(await vm.doString('return A.json.encode({spells=A.spellArt,specs=A.specs,classes=A.classArt})'))
    assert.deepEqual([174,28,9],['spells','specs','classes'].map(k=>Object.keys(tables[k]).length))
    for(const [kind,table] of Object.entries(tables))for(const [name,id] of Object.entries(table)){
      assert(has(id),version+' does not have the icon of '+name+': '+id)
      // A name the client has must show its own icon, never a stand-in.
      const own=kind==='spells'?byName.get(name):kind==='classes'?byName.get('classicon_'+name.toLowerCase()):null
      if(own===undefined)assert.fail(name+' is not in client-icons.txt')
      if(own&&has(own))assert.equal(id,own,version+' '+name)
    }
    names.set(version,Object.keys(tables.spells).sort())
    for(const f of readdirSync('OXMRaid').filter(f=>f.endsWith('.lua')))
      for(const [,name] of readFileSync('OXMRaid/'+f,'utf8').matchAll(/\bspell="([^"]+)"/g))assert(tables.spells[name],f+' uses '+name)

    // Draw all of them, and a spell and a class nobody knows.
    const drawn=JSON.parse(await vm.doString(`
      local proto=getmetatable(CreateFrame("Frame")).__index
      local set,asked,cropped=proto.SetTexture,{},{}
      function proto:SetTexture(file,...) asked[#asked+1]=file return set(self,file,...) end
      local f=CreateFrame("Frame") f.pw=1180
      local function draw(point)
        point.x,point.y,point.name,point.label=.5,.5,"",""
        A.canvas.clear()
        local n=#asked
        A.canvas.draw(f,{units=1000,points={point},paths={}},0,0,1180,668,function() end)
        local ids=0
        for i=n+1,#asked do if type(asked[i])=="number" then ids=ids+1 end end
        for _,t in ipairs(frames) do
          if t.parent==f and t.shown and t.artFile then
            assert(t.uv[1]==.08 and t.uv[2]==.92 and t.uv[3]==.08 and t.uv[4]==.92,"border not cropped")
          end
        end
        return ids
      end
      for name in pairs(A.spellArt) do
        for _,style in ipairs({"disc","bare"}) do assert(draw({kind="add",spell=name,iconStyle=style})==1,name) end
        assert(draw({kind="group",style="bar",spell=name})==1,name)
      end
      for class in pairs(A.classArt) do
        for _,spec in ipairs({"","Balance","Feral (Bear)","Feral","Guardian","Holy","Nonsense"}) do assert(draw({kind="player",class=class,spec=spec})==1,class) end
        assert(A.W.person("Mira",false,class):find("|T"..A.classArt[class]..":18:18:0:0:64:64:5:59:5:59|t",1,true))
      end
      for id in pairs(A.specs) do local class,spec=id:match("(.+)-(.+)") assert(draw({kind="player",class=class,spec=spec})==1,id) end
      assert(draw({kind="add",spell="not_a_spell"})==0)
      assert(draw({kind="player",class="DEATHKNIGHT"})==0)
      assert(draw({kind="boss",facing=90})==0)
      proto.SetTexture=set
      return A.json.encode(asked)`))
    for(const file of new Set(drawn)){
      if(typeof file==='number')assert(has(file),version+' draws '+file)
      else assert(existsSync(file.replace(/^Interface\\AddOns\\/,'').replaceAll('\\','/')),version+' draws a missing file '+file)
    }
  }finally{vm.global.close()}
}
// A plan has the same symbols on both.
assert.deepEqual(names.get(20506),names.get(16001))
console.log('PASS '+rows.length+' game icons, every spell, class and spec drawn from what WoW Forever and TBC Anniversary have')
