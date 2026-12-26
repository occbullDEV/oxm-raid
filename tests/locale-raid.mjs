// One raid with a German host, a player with the unchanged 0.7.0 addon, a
// Russian and a Chinese one. The same evening runs a second time with four
// English clients: every message, everything saved and every export has to be
// the same, so a displayed text can never have become data.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8')
const listed=toc=>toc.split(/\r?\n/).filter(f=>f.endsWith('.lua')).map(f=>f.replaceAll('\\','/'))
const code=listed(read('OXMRaid/OXMRaid.toc')).map(f=>[f,read('OXMRaid/'+f)])
const before='6ae9a57'
const git=f=>execFileSync('git',['show',before+':OXMRaid/'+f],{encoding:'utf8',maxBuffer:1<<26,stdio:['ignore','pipe','ignore'],windowsHide:true})
let old
try{old=listed(git('OXMRaid.toc')).map(f=>[f,git(f)])}
catch{old=code;console.log('The last version without languages is not in this checkout, so this run has only new clients.')}
const facade=read('tests/wow.lua')+'\n'+read('tests/world.lua')
const q=JSON.stringify
// Every value of a table in one fixed order.
const dump=`function dumpAll(v,at)
  if type(v)~="table" then return at.."="..tostring(v).."\\n" end
  local ks={} for k in pairs(v) do if k~="language" then ks[#ks+1]=k end end
  table.sort(ks,function(a,b) return type(a)..tostring(a)<type(b)..tostring(b) end)
  local t={} for i,k in ipairs(ks) do t[i]=dumpAll(v[k],at.."/"..tostring(k)) end
  return table.concat(t) end`
async function client(seat,version,locale,sources){
  const vm=await Lua.create(),run=s=>vm.doString(s)
  vm.ctx.clientLocale=locale
  await run('A={} who='+seat+' version='+version+'\nfunction GetLocale() return clientLocale end\n'+facade+'\n'+dump+`
    clock=1
    raidWorld()
    place={"Molten Core","raid",4,"",25,0,false,1}
    if version==16001 then names[4]={"Fourth","Watcher"} else names[4]={"Fourth",""} end
    for i=#names,5,-1 do names[i]=nil end
    master=1
    C_PartyInfo.GetLootMethod=function() return 2,nil,master end
    if GetLootMethod then GetLootMethod=function() return "master",nil,master end end
    offline={} told={} said={} chat={}
    C_ChatInfo.SendAddonMessage=function(prefix,msg,ch,target) out[#out+1]={prefix=prefix,msg=msg,ch=ch,target=target} return 0 end
    SendChatMessage=function(text,ch,_,target) chat[#chat+1]=ch.." "..tostring(target).." "..text end
    if C_ChatInfo.SendChatMessage then C_ChatInfo.SendChatMessage=SendChatMessage end
    print=function(s) said[#said+1]=s end
    C_Container.GetContainerNumSlots=function(b) return b==0 and 60 or 0 end
    C_Container.GetContainerItemInfo=function(b,s) if bag[s] then return {itemID=18832,stackCount=1,hyperlink=link,isBound=ends[bag[s]]~=nil} end end
    C_Item.GetItemNameByID=function(id) return id==18832 and "Brutality Blade" or "Ring "..id end
    BIND_TRADE_TIME_REMAINING="Trade for %s."
    HOURS_ABBR,MINUTES_ABBR="%d |4hr:hrs;","%d |4min:min;"
    ends={}
    C_TooltipInfo={GetBagItem=function(b,s)
      local left=ends[bag[s]] and ends[bag[s]]-GetServerTime() or 0
      if left<=0 then return {lines={}} end
      local h,m=math.floor(left/3600),math.floor(left/60)%60
      return {lines={{leftText="Trade for "..(h>0 and h.." hrs "..(m>0 and m.." min" or "") or math.max(1,m).." min").."."}}}
    end}`)
  for(const [name,src] of sources){vm.ctx.src=src;await run('assert(loadstring(src,"@'+name+'"))("OXMRaid",A)')}
  await run(`
    A.toast=function(s) told[#told+1]=s return true end
    function member(i) return A.unitName("raid"..i) end
    function put(slot,minutes) bag[slot]="copy"..slot if minutes then ends[bag[slot]]=GetServerTime()+minutes*60 end end
    function copy(slot) for _,d in pairs(A.db.held) do if d.guid==bag[slot] then return d end end error("not held "..slot) end
    function award(seat,slot,why,later)
      if not (A.active and A.drop and A.drop.guid==bag[slot]) then A.fromBag(0,slot) assert(A.open(copy(slot))) end
      local d=copy(slot) local ok,e=A.give(seat and member(seat),later,why) assert(ok,e) return d
    end
    function trade(seat,slot)
      tradeIndex=seat fire("TRADE_SHOW") tradeLink=link fire("TRADE_PLAYER_ITEM_CHANGED",1) fire("TRADE_ACCEPT_UPDATE",1,1)
      bag[slot]=nil fire("TRADE_CLOSED") fire("UI_INFO_MESSAGE",LE_GAME_ERR_TRADE_COMPLETE) fire("BAG_UPDATE_DELAYED") tradeIndex,tradeLink=nil,nil
    end
    function drain() if #out==0 then return "" end local s=A.json.encode(out) out={} return s end
    fire("PLAYER_LOGIN")`)
  return {vm,run}
}
async function evening(version,seats){
  const peers=[]
  for(const [i,[locale,sources]] of seats.entries())peers.push(await client(i+1,version,locale,sources))
  const names=JSON.parse(await peers[0].run('return A.json.encode({member(1),member(2),member(3),member(4)})'))
  const log=[],texts=[]
  const step=async seconds=>{
    for(let t=0;t<seconds*4;t++)for(const [i,p] of peers.entries()){
      const batch=await p.run('advance(.25) return drain()')
      if(!batch)continue
      for(const m of JSON.parse(batch)){
        log.push([i+1,m.ch,m.target||'',m.msg].join(' '))
        const to=m.target?names.indexOf(m.target)+1:0
        for(let j=1;j<=4;j++)if(j!==i+1&&(!to||to===j))await peers[j-1].run('fire("CHAT_MSG_ADDON",'+['OXMRaid4',m.msg,m.ch,names[i]].map(q).join(',')+')')
      }
    }
  }
  const at=(seat,lua)=>peers[seat-1].run(lua).catch(e=>{throw new Error('seat '+seat+': '+lua+'\n'+e.message)})
  const all=async lua=>{const r=[];for(let i=1;i<=4;i++)r.push(await at(i,lua));return r}
  // What each player reads, so the test can tell the languages were really on.
  const screens=async(...pages)=>{for(const page of pages)for(const [i,p] of peers.entries())await p.run('A.show("'+page+'") A.refresh()').catch(e=>{throw new Error('seat '+(i+1)+' page '+page+': '+e.message)})}
  await step(8)
  // A complete loot council.
  await at(1,'put(1,100) A.fromBag(0,1) assert(A.open(copy(1)))')
  await step(5)
  assert.deepEqual(await all('return A.active and A.active.item or 0'),[18832,18832,18832,18832])
  await at(2,'assert(A.respond("reply","MS")) assert(A.respond("note","Bedarf, Pass"))')
  await at(3,'assert(A.respond("reply","OS"))')
  await at(4,'assert(A.respond("reply","Pass"))')
  await at(1,'assert(A.respond("reply","BIS"))')
  await step(4)
  for(const seat of [1,2,3,4])await at(seat,'if A.canVote(A.active,A.me,member(2)) then assert(A.respond("vote",member(2))) end')
  await step(4)
  await screens('Loot','Plan','Tonight','Priorities','Settings','Setup')
  const seen=async()=>(await all('local r=A.active local t={} for i=1,4 do t[i]=tostring(r.replies[member(i)]).."/"..tostring(r.votes[member(i)]) end return table.concat(t," ").." "..A.count(r,member(2)).." "..tostring(r.notes[member(2)])'))
  const views=await seen()
  assert(views.every(v=>v===views[0]),'everybody has the same vote: '+views.join(' | '))
  assert.match(views[0],/^BIS\/.+ MS\/.+ OS\/.+ Pass\/.+ [1-4] Bedarf, Pass$/)
  // Rolls for the same item.
  await at(1,'assert(A.startRolls(A.active))')
  await step(4)
  for(let i=1;i<=4;i++)await at(1,'local r=A.active fire("CHAT_MSG_SYSTEM",RANDOM_ROLL_RESULT:format(member('+i+'),'+(i*20)+',1,100))')
  await step(35)
  assert.deepEqual(new Set(await all('local a,b=A.rollTop(A.active) return a.." "..b')).size,1)
  await at(1,'first=award(2,1,"MS")')
  await step(5)
  // Handed over later, to the bank, and one that stays open.
  await at(1,'put(2,60) second=award(3,2,"OS")')
  await at(1,'put(3,60) award(4,3,"BIS")')
  await at(1,'put(4,60) award(nil,4,"Bank")').catch(()=>at(1,'award(1,4,"Bank")'))
  await step(5)
  const owed=await all('local t={} for _,e in ipairs((A.owed.rows())) do t[#t+1]=e.item..e.from..tostring(e.state) end return table.concat(t," ")')
  assert(owed[0]===''&&owed.slice(1).every(Boolean),'everybody who is owed something sees it: '+owed.join(' | '))
  await screens('Trades','Tonight','Loot')
  await at(1,'trade(2,1)')
  await step(4)
  await at(1,'assert(A.verify(first)) trade(3,2)')
  await step(6)
  await at(1,'assert(A.verify(second))')
  await step(4)
  const left=await all('return #(A.owed.rows())')
  assert.deepEqual(left,[0,0,0,1],'only the last item is still to get')
  await at(1,'A.db.history[1].boss="Ragnaros" assert(A.fixAward(A.db.history[1],"response","OS"))')
  await screens('History','Totals','Trades','Settings')
  await step(12)
  // The three export formats, and everything that is written to disk.
  const exports=await at(1,'return tostring(A.export("Gargul")).."\\n--\\n"..tostring(A.export("RC")).."\\n--\\n"..tostring(A.export("Nota"))')
  const saved=await all('fire("PLAYER_LOGOUT") return dumpAll(OXMRaidDB,"db")..dumpAll(OXMRaidSync or {},"sync")')
  const spoken=await all('return table.concat(chat,"\\n")')
  const read=await all('return tostring(A.locale and A.locale.active).. " "..(A.L and A.L["Settings"] or "old")')
  for(const p of peers)p.vm.global.close()
  return {log,exports,saved,spoken,read}
}
const same=(a,b,what)=>{
  if(a===b)return
  const x=a.split('\n'),y=b.split('\n'),i=x.findIndex((l,n)=>l!==y[n])
  assert.fail(what+' differs:\n  '+x[i]+'\n  '+y[i])
}
for(const version of [16001,20505,20506]){
  const english=await evening(version,[['enUS',code],['enUS',old],['enUS',code],['enUS',code]])
  const mixed=await evening(version,[['deDE',code],['enUS',old],['ruRU',code],['zhCN',code]])
  same(english.log.join('\n'),mixed.log.join('\n'),'What the addons say to each other')
  same(english.exports,mixed.exports,'The export')
  assert(/Blade, of Fire/.test(english.exports)&&english.exports.split('\n').length>8,english.exports)
  for(let i=0;i<4;i++){
    same(english.saved[i],mixed.saved[i],'What seat '+(i+1)+' saves')
    same(english.spoken[i],mixed.spoken[i],'Chat of seat '+(i+1))
  }
  assert.deepEqual(mixed.read.map(s=>s.split(' ')[0]),['deDE',old===code?'enUS':'nil','ruRU','zhCN'])
  assert.equal(new Set(mixed.read.map(s=>s.slice(5))).size,4,'everybody reads their own language: '+mixed.read.join(', '))
  console.log('PASS '+version+' council, rolls, awards, trades, still to get and export: '+english.log.length+' messages, same in every language')
}
