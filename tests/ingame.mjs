// What a real login can break and the other suites take for granted: old and
// damaged saves, the message limit, texture formats and files the .toc names.
import {Lua} from 'wasmoon-lua5.1'
import {existsSync,readFileSync,readdirSync} from 'node:fs'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8')
const list=f=>read(f).split(/\r?\n/).filter(l=>l&&!l.startsWith('#'))
const scripts=list('OXMRaid/OXMRaid.toc').filter(f=>f.endsWith('.lua'))
const versions=[16001,20505,20506]
async function client(version,saved,body){
  const vm=await Lua.create()
  try{
    await vm.doString('A={} who=1 version='+version+'\n'+read('tests/wow.lua'))
    for(const f of scripts){
      vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
      await vm.doString('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
    }
    await vm.doString('OXMRaidDB='+saved+'\nfire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD",true,false)\n'+body)
  }catch(e){throw new Error(version+' '+saved.slice(0,60)+': '+e.message)}
  finally{vm.global.close()}
}
const pages=`for _,p in ipairs({"Tonight","Loot","Plan","Priorities","History","Settings","Trades","Import","Setup"}) do A.show(p) A.refresh() end`
// The shape 0.6.134 writes on a character that never ran a raid, and after one.
const quiet='{rollHistory={},held={},watchSource=false,history={}}'
const used=`{rollHistory={},itemRoutes={},watchSource=false,
  held={["oxr-old-1"]={id="oxr-old-1",item=18832,quality=4,title="Brutality Blade",link="item:18832",source="Bag",guid="old-copy"}},
  history={{id="oxr-old-2",item=18832,title="Brutality Blade",quality=4,player="Kato",response="MS",reason="MS",votes=2,at=1700000000,guid="g"}}}`
for(const version of versions){
  await client(version,'nil','assert(A.db.tradeAlerts==true,"trade reminder off for a new player") '+pages)
  await client(version,quiet,'assert(A.db.tradeAlerts==true) '+pages)
  await client(version,used,'assert(A.db.tradeAlerts==true and #A.db.history==1 and A.db.held["oxr-old-1"]) '+pages)
  await client(version,'{history={},held={},tradeAlerts=false}','assert(A.db.tradeAlerts==false,"the choice was lost") fire("PLAYER_LOGOUT") assert(OXMRaidDB.tradeAlerts==false)')
  // Half a save must not cost anybody the window or /oxr.
  for(const broken of ['5','{}','{history="x",held=1}','{plan={},loot={}}','{plan=5,loot="x"}','{plan={pages={}},loot={items={}}}'])
    await client(version,broken,'assert(SlashCmdList.OXMRAID and type(A.db.history)=="table" and type(A.db.held)=="table") SlashCmdList.OXMRAID("loot") '+pages)
  // About ten messages at once, then one a second. Waiting is not a failure.
  await client(version,'nil',`
    Enum=Enum or {}
    Enum.SendAddonMessageResult={Success=0,AddonMessageThrottle=3,ChannelThrottle=8}
    local blocked,delivered,notices=true,0,0
    C_ChatInfo.SendAddonMessage=function() if blocked then return 3 end delivered=delivered+1 return 0 end
    local notice=A.notice A.notice=function(s,...) if s:find("Addon messages",1,true) then notices=notices+1 end return notice(s,...) end
    A.request()
    advance(20)
    assert(delivered==0 and notices==0,"gave up on a throttled message")
    blocked=false
    advance(3)
    assert(delivered>0,"the message was dropped")`)
  // A switch inside a button keeps its label clear, also after the row moves.
  await client(version,'nil',`
    A.show("Loot") A.refresh()
    local found
    for _,b in ipairs(frames) do
      if b.shown and b.oxAction=="options/junk" then
        found=true
        assert(b.track.px>=b.txt.px+b.txt.pw and b.track.px+b.track.pw<=b.pw,"label under the switch")
      end
    end
    assert(found)`)
}
// Every settings page fits above the footer.
for(const version of versions)await client(version,'nil',`
  for _,section in ipairs({"council","awards","junk","chat","display","site"}) do
    A.show("Settings",section) A.refresh()
    local page
    for _,f in ipairs(frames) do if f.flow and f.groups and f.nav then page=f end end
    assert(page and page.section==section and page.flow>0,"no settings page "..section)
    assert(page.flow<=486,"Settings, "..section.." is "..(page.flow-486).." px too tall")
  end`)
// Every file a .toc names exists and every script is named.
for(const addon of ['OXMRaid','OXMRaid_Data','OXMRaid_Site']){
  const files=list(addon+'/'+addon+'.toc').map(f=>f.replaceAll('\\','/'))
  for(const f of files)assert(existsSync(addon+'/'+f),addon+' names a missing file '+f)
  for(const f of readdirSync(addon).filter(f=>f.endsWith('.lua')))assert(files.includes(f),addon+' never loads '+f)
  assert.match(read(addon+'/'+addon+'.toc'),/^## Interface: 16001, 20505, 20506\r?$/m)
}
// The client draws a green square for any other format and says nothing.
for(const f of readdirSync('OXMRaid/Media').filter(f=>f.endsWith('.tga'))){
  const b=readFileSync('OXMRaid/Media/'+f),w=b.readUInt16LE(12),h=b.readUInt16LE(14)
  assert(b[2]===2&&b[16]===32&&b.length>=18+b[0]+w*h*4,f+' is not an uncompressed 32 bit TGA')
  assert([w,h].every(n=>n>=1&&n<=1024&&(n&n-1)===0),f+' is '+w+'x'+h)
}
for(const f of readdirSync('OXMRaid/Arenas')){
  const b=readFileSync('OXMRaid/Arenas/'+f)
  assert(b.toString('latin1',0,4)==='BLP2'&&[12,16].every(o=>{const n=b.readUInt32LE(o);return n>0&&n<=2048&&(n&n-1)===0}),f)
}
// Each key binding calls the one global function the addon defines.
const bindings=[...read('OXMRaid/Bindings.xml').matchAll(/<Binding name="(\w+)"[^>]*>\s*(\w+)\(/g)]
assert(bindings.length===3&&bindings.every(b=>b[2]==='OXMRaid_Binding'))
const code=scripts.map(f=>read('OXMRaid/'+f.replaceAll('\\','/'))).join('\n')
assert(code.includes('function OXMRaid_Binding(')&&bindings.every(b=>code.includes('BINDING_NAME_'+b[1])))
console.log('PASS old and damaged saves, message limit, switch labels, files, textures and key bindings')
