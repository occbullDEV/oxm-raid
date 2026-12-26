// Loot card, messages, minimap button and item tooltips outside the main window.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync} from 'node:fs'
import {deflateSync} from 'node:zlib'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8')
const files=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const opened=[]
const q=JSON.stringify
// What the plain facade leaves out: a screen, a minimap, tooltips and combat.
const screen=`
local proto=getmetatable(CreateFrame("probe")).__index
local create=CreateFrame
function CreateFrame(kind,name,parent)
    local f=create(kind,name)
    f.kind,f.parent,f.name=kind,parent,name
    return f
end
function proto:CreateTexture() return CreateFrame("texture",nil,self) end
function proto:CreateFontString() return CreateFrame("font",nil,self) end
function proto:SetPoint(...) self.point={...} end
function proto:SetSize(w,h) self.w,self.h=w,h end
function proto:SetFocus() focused=self end
function proto:ClearFocus() if focused==self then focused=nil end end
function proto:GetLeft() return self.left end
function proto:GetTop() return self.top end
function proto:GetWidth() return self.w end
function proto:RegisterForClicks() end
function proto:IsOwned() return true end
printed={}
print=function(s) printed[#printed+1]=s end
UIParent={shown=true,GetWidth=function() return 1366 end,GetHeight=function() return 768 end,GetTop=function() return 768 end}
Minimap=create("Frame") Minimap.w=140
frames={}
function Minimap:GetCenter() return 1000,600 end
function Minimap:GetEffectiveScale() return 1 end
combat=false
function InCombatLockdown() return combat end
local mark={}
function hide(v) return setmetatable({v=v},mark) end
function issecretvalue(v) return type(v)=="table" and getmetatable(v)==mark end
local function tip()
    local t={hooks={},left={}}
    function t:HasScript() return true end
    function t:HookScript(k,fn) self.hooks[k]=fn end
    function t:GetItem() return "Item",self.link end
    function t:AddLine(s) self.left[#self.left+1]=s end
    function t:AddDoubleLine(a,b) self.left[#self.left+1]=a.." = "..b end
    function t:SetOwner() self.left={} end
    function t:Show() end function t:Hide() end function t:IsOwned() return true end
    return t
end
GameTooltip,ItemRefTooltip=tip(),tip()
if version==16001 then
    Enum={TooltipDataType={Item=0}}
    TooltipDataProcessor={AddTooltipPostCall=function(_,fn) tipCall=fn end}
end
function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t","")) end
function itemTip(id)
    GameTooltip.left,GameTooltip.link={},"|cffa335ee|Hitem:"..tostring(id).."|h[x]|h|r"
    if tipCall then tipCall(GameTooltip,{id=id})
    else GameTooltip.hooks.OnTooltipSetItem(GameTooltip) GameTooltip.hooks.OnTooltipCleared(GameTooltip) end
    return plain(table.concat(GameTooltip.left,"\\n"))
end
local function seen(f)
    while f and f~=UIParent do if not f.shown then return false end f=f.parent end
    return true
end
function card() return OXMRaidLootCard~=nil and OXMRaidLootCard.shown end
local function inside(f) while f do if f==OXMRaidLootCard then return true end f=f.parent end end
-- Every text on the card, in creation order.
function cardText()
    local list={}
    for _,f in ipairs(frames) do if f.text and f.text~="" and f.kind=="font" and inside(f) and seen(f) then list[#list+1]=plain(f.text) end end
    return table.concat(list,"|")
end
-- The n-th button on the card with this label.
function press(text,n)
    n=n or 1
    for _,f in ipairs(frames) do
        if f.oxCard and seen(f) and f.txt and plain(f.txt.text)==text then
            n=n-1
            if n==0 then
                assert(f.scripts.OnClick,"Dead button "..text)
                f.scripts.OnClick(f)
                return
            end
        end
    end
    error("No card button "..text.." in "..cardText())
end
function field() for _,f in ipairs(frames) do if f.kind=="EditBox" and inside(f) and seen(f) then return f end end end
function toasts() local n=0 for i=1,9 do local t=_G["OXMRaidToast"..i] if t and t.shown then n=n+1 end end return n end
`
async function client(who,version){
  const vm=await Lua.create()
  opened.push(vm)
  const run=s=>vm.doString(s)
  await run('A={} who='+who+' version='+version+'\n'+read('tests/wow.lua')+screen)
  for(const f of files){
    vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
    await run('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
  }
  await run('fire("PLAYER_LOGIN") advance(1) out={} printed={} A.clearToasts()')
  run.me=await run('return A.me')
  return run
}
const loot=d=>'assert(A.import("'+deflateSync(Buffer.from(JSON.stringify(d))).toString('base64')+'",true))'
// Exchange every waiting packet until nobody has something to say.
async function talk(all,seconds=6){
  for(let i=0;i<seconds*4;i++)for(const from of all){
    const batch=await from('advance(.25) local s=table.concat(out,"\\n") out={} return s')
    if(!batch)continue
    if(from.log)from.log.push(...batch.split('\n'))
    for(const line of batch.split('\n')){
      const [target,msg]=line.includes('\t')?line.split('\t'):['',line]
      for(const to of all)if(to!==from&&(!target||target===to.me))
        await to('fire("CHAT_MSG_ADDON","OXMRaid4",'+q(msg)+','+q(target?'WHISPER':'RAID')+','+q(from.me)+')')
    }
  }
}
async function raid(version){
  const host=await client(1,version),raider=await client(2,version)
  await talk([host,raider],8)
  return [host,raider]
}
const text=c=>c('return cardText()')
try{
  for(const version of [16001,20505,20506]){
    // A vote, the answer, a change, a cancelled vote.
    {
      const [host,raider]=await raid(version),all=[host,raider]
      await host('fire("LOOT_OPENED") assert(A.open(A.drops[1]))')
      await talk(all)
      assert(await raider('return card() and (not OXMRaidWindow or not OXMRaidWindow.shown)'),version+' the card opens instead of the window')
      assert.match(await text(raider),/Do you want this item\?/)
      assert.match(await text(raider),/Blade, of Fire/)
      assert.match(await text(raider),/You wear\|.*Item 17075\|Item 17103/)
      assert(!(await text(raider)).includes('Your wish'),'an unknown wish stays hidden')
      assert(await raider('return focused==nil'),'the card never takes the keyboard')
      raider.log=[]
      await raider('press("Main spec")')
      await talk(all,3)
      const fromCard=raider.log.filter(m=>/reply/.test(m))
      assert(fromCard.length,'an answer goes out')
      assert.equal(await host('return A.active.replies[('+q(raider.me)+')]'),'MS')
      assert.match(await text(raider),/Answered\. The council decides\./)
      assert.match(await text(raider),/Main spec\|Change/)
      // The same answer from the main window has the same shape on the wire.
      await raider('press("Change") advance(1) press("Off spec")')
      await talk(all,3)
      assert.equal(await host('return A.active.replies[('+q(raider.me)+')]'),'OS')
      raider.log=[]
      await raider('assert(A.respond("reply","MS"))')
      await talk(all,3)
      const shape=m=>m.replace(/\d+/g,'0')
      assert.equal(shape(fromCard[0]),shape(raider.log.find(m=>/reply/.test(m))),'card and page send the same message')
      // A note, saved with Enter.
      await raider('press("Change") advance(1) press("Note")')
      assert(await raider('return focused==field()'),'only the Note button gives the keyboard')
      await raider('local b=field() b:SetText("Big upgrade") b.scripts.OnTextChanged(b) b.scripts.OnEnterPressed(b)')
      await talk(all,3)
      assert.equal(await host('return A.active.notes[('+q(raider.me)+')]'),'Big upgrade')
      await host('A.close()')
      await talk(all,2)
      assert.match(await text(raider),/Loot is done/)
      assert.match(await text(raider),/Closed/)
      await raider('advance(8)')
      assert(!await raider('return card()'),'the card closes by itself')
      console.log('PASS',version,'vote on the card, same message as the page, change, note and cancelled vote')
    }
    // Combat, the setting, the close button and the main window.
    {
      const [host,raider]=await raid(version),all=[host,raider]
      await raider('combat=true')
      await host('fire("LOOT_OPENED") assert(A.open(A.drops[1]))')
      await talk(all)
      assert(!await raider('return card()'),'never opens in combat')
      assert.equal(await raider('local n=0 for _,s in ipairs(printed) do if s:find("after this fight",1,true) then n=n+1 end end return n'),1)
      await raider('combat=false fire("PLAYER_REGEN_ENABLED")')
      assert(await raider('return card()'),'opens after the fight')
      await raider('A.lootCard.dismiss() advance(2) A.syncChanged("round")')
      assert(!await raider('return card()'),'a closed card stays closed')
      assert(await raider('return A.lootCard.open() and card()'),'the key binding brings it back')
      await raider('A.show("Loot")')
      assert(!await raider('return card()'),'not on top of the main window')
      await raider('OXMRaidWindow:Hide() A.lootCard.update()')
      assert(await raider('return card()'),'back when the window closes')
      await raider('A.lootCard.setEnabled(false)')
      assert(!await raider('return card() or A.lootCard.enabled()'))
      await raider('A.offerLoot()')
      assert(await raider('return OXMRaidWindow.shown'),'off keeps the old window')
      await raider('OXMRaidWindow:Hide() A.lootCard.setEnabled(true) assert(card())')
      await raider('local f=OXMRaidLootCard f.scripts.OnDragStart(f) f.left,f.top=300.4,500 f.scripts.OnDragStop(f)')
      assert.equal(await raider('return A.db.lootCardAt.x.."/"..A.db.lootCardAt.y'),'300/268')
      console.log('PASS',version,'combat delay, setting, close button, main window and saved place')
    }
    // Two copies: one vote and one on the reply sheet.
    {
      const [host,raider]=await raid(version),all=[host,raider]
      await raider(loot({wishlists:{18832:[raider.me+'|2|1|0']}}))
      await host('fire("LOOT_OPENED") assert(A.open(A.drops[1])) assert(A.queueNext(A.drops[2],A.active,A.sweep)) candidate='+q(raider.me)+' assert(A.sheets.request(A.queuedVotes(),A.active,A.sweep))')
      await talk(all)
      assert.match(await text(raider),/Do you want these 2 items\?/)
      assert.match(await text(raider),/Your wish\|#2 main spec/)
      assert.match(await text(raider),/Up next, slot 2/)
      await raider('advance(1) press("Off spec",1)')
      await raider('press("Pass",1)')
      await talk(all,4)
      assert.match(await text(raider),/Do you want this item\?/,'a double click does not answer the next item')
      await raider('press("Best in slot",1)')
      await talk(all,4)
      assert.match(await text(raider),/Answered\./)
      const got=await host('local s=A.sheets.current() local a=s.answers[s.seats['+q(raider.me)+']] return tostring(A.active.replies['+q(raider.me)+']).."/"..A.json.encode(a.choices)')
      assert(/^OS\/.*(BIS|3)/.test(got),got)
      console.log('PASS',version,'two items on one card, wish line and double click guard')
    }
    // Group rolls with the flags the game reports.
    {
      const c=await client(2,version)
      await c('mode=3 GetLootMethod=function() return "group" end function GetLootRollItemInfo() return nil,nil,nil,4,nil,false,true,true end fire("START_LOOT_ROLL",7,60000)')
      assert(await c('return card()'),'a group roll opens the card')
      assert.match(await text(c),/Need\|Greed/)
      await c('pcall(press,"Need")')
      assert.equal(await c('return #rolled'),0,'a roll the game refuses is never sent')
      assert((await text(c)).includes('Disenchant'),'the game allows it, so the card offers it')
      assert.equal(await c('local d for _,v in pairs(A.rolls) do d=v end local flags=GetLootRollItemInfo function GetLootRollItemInfo() return nil,nil,nil,4,nil,true,true,false end local ok=A.roll(d,3) GetLootRollItemInfo=flags return tostring(ok)..#rolled'),'false0','no disenchant roll the game refuses')
      await c('press("Greed")')
      assert.equal(await c('return rolled[1][1].."/"..rolled[1][2]'),'7/2')
      assert.match(await text(c),/You rolled\./)
      await c('local own=A.me fire("CHAT_MSG_LOOT",LOOT_ITEM:format(own,link))')
      assert.match(await text(c),/Goes to you/)
      await c('advance(8)')
      assert(!await c('return card()'))
      await c('for i=11,16 do fire("START_LOOT_ROLL",i,60000) end')
      assert.match(await text(c),/\+\d more/)
      await c('fire("CANCEL_LOOT_ROLL",11) press("+"..(cardText():match("%+(%d) more")).." more")')
      assert(await c('return OXMRaidWindow.shown'),'more opens the window')
      console.log('PASS',version,'group roll flags, result line and more items than fit')
    }
    // Hidden values must not raise an error anywhere.
    {
      const c=await client(2,version)
      await c('function GetLootRollItemInfo() return nil,nil,nil,4,nil,hide(true),hide(true),hide(false) end function GetInventoryItemID() return hide(17075) end mode=3 GetLootMethod=function() return "group" end fire("START_LOOT_ROLL",7,60000)')
      assert(await c('return card()'))
      assert(!(await text(c)).includes('You wear'),'unknown gear is hidden')
      await c('A.lootCard.receipt(hide("x")) assert(not A.toast(hide("x")))')
      if(version===16001)assert.equal(await c('GameTooltip.left={} tipCall(GameTooltip,{id=hide(1)}) return #GameTooltip.left'),0)
      await c('GameTooltip.link=hide("x") if tipCall then tipCall(GameTooltip,{}) else GameTooltip.hooks.OnTooltipSetItem(GameTooltip) end')
      console.log('PASS',version,'hidden game values')
    }
    // Messages, minimap, addon menu, bindings and tooltips.
    {
      const c=await client(1,version)
      await c('for i=1,5 do A.toast("Message "..i) end')
      assert.equal(await c('return toasts()'),3)
      await c('A.toast("Message 5")')
      assert.equal(await c('return toasts()'),3,'the same text does not stack')
      await c('local t for i=1,3 do if _G["OXMRaidToast"..i].message=="Message 5" then t=_G["OXMRaidToast"..i] end end advance(2) t.scripts.OnEnter(t) advance(20) held=t')
      assert(await c('return held.shown and toasts()==1'),'reading keeps it open')
      await c('held.scripts.OnLeave(held) advance(6)')
      assert.equal(await c('return toasts()'),0)
      await c('printed={} A.notice("Hello raid")')
      assert(await c('return toasts()==1 and #printed==0'))
      await c('A.clearToasts() combat=true A.notice("Hello raid")')
      assert(await c('return toasts()==0 and #printed==1'),'chat in combat')
      await c('combat=false')

      const place=()=>c('local p=OXMRaidMinimapButton.point return math.floor(p[4]+.5).."/"..math.floor(p[5]+.5)')
      await c('A.minimap.place(0)')
      assert.equal(await place(),'75/0')
      await c('GetCursorPosition=function() return 1000,700 end local b=OXMRaidMinimapButton b.scripts.OnDragStart(b) b.scripts.OnUpdate(b) b.scripts.OnDragStop(b)')
      assert.equal(await place(),'0/75')
      assert.equal(await c('return math.floor(A.db.minimap.angle+.5)'),90)
      await c('GetMinimapShape=function() return "SQUARE" end A.minimap.place(45)')
      assert.equal(await place(),'75/75')
      await c('A.minimap.setHidden(true)')
      assert(await c('return not OXMRaidMinimapButton.shown and A.db.minimap.hide'))
      await c('A.minimap.setHidden(false) local b=OXMRaidMinimapButton b.scripts.OnClick(b,"LeftButton")')
      assert(await c('return OXMRaidWindow.shown'))
      await c('OXMRaidMinimapButton.scripts.OnClick(nil,"LeftButton")')
      assert(await c('return not OXMRaidWindow.shown'))
      await c('OXMRaid_OnMenuClick("OXMRaid","RightButton")')
      assert.equal(await c('return A.rail.tab'),'Settings')
      await c('OXMRaid_Binding("plan")')
      assert.equal(await c('return A.rail.tab'),'Plan')
      await c('OXMRaidWindow:Hide() OXMRaidMinimapButton.scripts.OnEnter(OXMRaidMinimapButton)')
      assert.match(await c('return table.concat(GameTooltip.left,"|")'),/OXM Raid.*Nothing is waiting/)
      const bindings=read('OXMRaid/Bindings.xml')
      for(const [,name] of bindings.matchAll(/name="(\w+)"/g))assert(await c('return BINDING_NAME_'+name),name)

      assert.equal(await c('return itemTip(18832)'),'','no lines without priorities')
      const names=await c('local t={} for i=1,3 do local a,b=unpack(names[i]) t[i]=a..(b~="" and (version==16001 and " " or "-")..b or "") end return table.concat(t,",")')
      const [one,two,three]=names.split(',')
      await c(loot({wishlists:{18832:[two+'|1|1|0',one+'|2|1|0',three+'(OS)|2|1|0','Stranger|1|1|0']}}))
      const lines=(await c('return itemTip(18832)')).split('\n')
      assert.equal(lines[0],'OXM')
      assert.equal(lines[1],'Your wish = #2 main spec')
      assert(lines[2].startsWith(two)&&lines[2].endsWith('#1 main spec'),lines.join())
      assert(lines[3].includes('YOU')&&lines[4].endsWith('#2 off spec'),lines.join())
      assert.equal(lines.length,5,'only players who are here')
      assert(await c('return A.itemTooltip.lines(18832)==A.itemTooltip.lines(18832)'),'cached')
      await c('IsInGroup=function() return false end A.db.stale=true')
      assert.match(await c('return itemTip(18832)'),/Older priorities[^]*Stranger/)
      await c('A.itemTooltip.setEnabled(false)')
      assert.equal(await c('return itemTip(18832)'),'')
      // Practice swaps A.db for a throw-away table. The button on the minimap is real.
      const p=await client(1,version)
      await p('A.minimap.setHidden(true) A.toggleDemo() assert(A.demo) A.lootCard.update()')
      assert(await p('return A.minimap.hidden() and not OXMRaidMinimapButton.shown'),'practice brings back a hidden minimap button')
      await p('A.toggleDemo() assert(not A.demo)')
      assert(await p('return A.minimap.hidden() and not OXMRaidMinimapButton.shown'),'still hidden after practice')
      console.log('PASS',version,'messages, minimap, bindings and item tooltips')
    }
  }
}finally{for(const vm of opened)vm.global.close()}
