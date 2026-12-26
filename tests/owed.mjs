// Items won for later: the holder's client tells the winner, and nobody else.
// Every client is its own Lua state. Addon messages are carried by hand, so a
// test can lose, repeat, change and forge them.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8')
const files=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const code=files.map(f=>[f.replaceAll('\\','/'),read('OXMRaid/'+f.replaceAll('\\','/'))])
const facade=read('tests/wow.lua')+'\n'+read('tests/world.lua')
const q=JSON.stringify
async function client(seat,version,count,{saved='',at=1,before=''}={}){
  const vm=await Lua.create()
  const run=s=>vm.doString(s)
  await run('A={} who='+seat+' version='+version+'\n'+facade+`
    clock=${at}
    raidWorld()
    place={"Molten Core","raid",4,"",25,0,false,1}
    if version==16001 then names[4]={"Fourth","Watcher"} else names[4]={"Fourth",""} end
    for i=5,${count} do names[i]=version==16001 and {"Raider","Surname"..i} or {"Raider"..i,""} end
    for i=#names,${count}+1,-1 do names[i]=nil end
    master=1
    C_PartyInfo.GetLootMethod=function() return 2,nil,master end
    if GetLootMethod then GetLootMethod=function() return "master",nil,master end end
    offline={} combat=false told={} said={} locked=false
    function InCombatLockdown() return combat end
    C_ChatInfo.InChatMessagingLockdown=function() return locked end
    C_ChatInfo.SendAddonMessage=function(prefix,msg,ch,target)
      out[#out+1]={prefix=prefix,msg=msg,ch=ch,target=target}
      return 0
    end
    print=function(s) said[#said+1]=s end
    C_Container.GetContainerNumSlots=function(b) return b==0 and 60 or 0 end
    C_Container.GetContainerItemInfo=function(b,s) if bag[s] then return {itemID=18832,stackCount=1,hyperlink=link,isBound=ends[bag[s]]~=nil} end end
    C_Item.GetItemNameByID=function(id) return id==18832 and "Brutality Blade" or "Ring "..id end
    BIND_TRADE_TIME_REMAINING="Trade for %s."
    ends,reads={},0
    C_TooltipInfo={GetBagItem=function(b,s)
      assert(not combat,"tooltip read during a fight")
      reads=reads+1
      local left=ends[bag[s]] and ends[bag[s]]-GetServerTime() or 0
      if left<=0 then return {lines={}} end
      local h,m=math.floor(left/3600),math.floor(left/60)%60
      return {lines={{leftText="Trade for "..(h>0 and h.." hrs "..(m>0 and m.." min" or "") or math.max(1,m).." min").."."}}}
    end}
  `+'\n'+before)
  for(const [name,src] of code){
    vm.ctx.src=src
    await run('assert(loadstring(src,"@'+name+'"))("OXMRaid",A)')
  }
  vm.ctx.saved=saved
  await run(`
    A.toast=function(s) if combat then return false end told[#told+1]=s return true end
    if saved~="" then local s=A.json.decode(saved) OXMRaidDB,bag,ends=s.db,{},s.ends for k,v in pairs(s.bag) do bag[tonumber(k)]=v end end
    function save()
      fire("PLAYER_LOGOUT")
      local b={} for k,v in pairs(bag) do b[tostring(k)]=v end
      return A.json.encode({db=OXMRaidDB,bag=b,ends=ends})
    end
    function member(i) return A.unitName("raid"..i) end
    function award(seat,slot,minutes)
      bag[slot]="copy"..slot
      if minutes then ends[bag[slot]]=GetServerTime()+minutes*60 end
      assert(A.fromBag(0,slot))
      for _,d in pairs(A.db.held) do if d.guid==bag[slot] then assert(A.open(d)) assert(A.give(member(seat),false,"MS")) return d end end
      error("not held")
    end
    function trade(seat,slot)
      tradeIndex=seat fire("TRADE_SHOW") tradeLink=link fire("TRADE_PLAYER_ITEM_CHANGED",1) fire("TRADE_ACCEPT_UPDATE",1,1)
      bag[slot]=nil fire("TRADE_CLOSED") fire("UI_INFO_MESSAGE",LE_GAME_ERR_TRADE_COMPLETE) fire("BAG_UPDATE_DELAYED") tradeIndex,tradeLink=nil,nil
    end
    function cancelAward(d) d.award,d.partner=nil,nil A.owed.changed() end
    function list()
      local r={} for _,e in ipairs((A.owed.rows())) do r[#r+1]={item=e.item,from=e.from,left=e.left and math.floor(e.left/60),state=e.state,over=e.over,free=e.free} end
      return "["..table.concat((function() local t={} for i,e in ipairs(r) do t[i]=A.json.encode(e) end return t end)(),",").."]"
    end
    function tell(d) d=d or "" return A.json.encode({n=#told,last=told[#told] or "",said=#said}) end
    function drain() if #out==0 then return "" end local s=A.json.encode(out) out={} return s end
    fire("PLAYER_LOGIN")
  `)
  return {vm,run,seat}
}
async function raid(version,count=4,before=''){
  const peers=[],log=[]
  for(let i=1;i<=count;i++)peers.push(await client(i,version,count,{before}))
  const names=JSON.parse(await peers[0].run('local n={} for i=1,'+count+' do n[i]=member(i) end return A.json.encode(n)'))
  const r={peers,log,names,drop:()=>false,off:new Set()}
  r.send=(to,from,msg,ch='WHISPER')=>peers[to-1].run('fire("CHAT_MSG_ADDON",'+['OXMRaid4',msg,ch,names[from-1]].map(q).join(',')+')')
  r.step=async seconds=>{
    for(let t=0;t<Math.round(seconds*4);t++)for(const [i,p] of peers.entries()){
      const batch=await p.run('advance(.25) return drain()')
      if(!batch||r.off.has(i+1))continue
      for(const m of JSON.parse(batch)){
        const to=m.target?names.indexOf(m.target)+1:0
        const row={from:i+1,to,msg:m.msg,ch:m.ch}
        log.push(row)
        assert(Buffer.byteLength(m.prefix+m.msg)+1<=255,'too long')
        if(/^owed/.test(m.msg))assert(m.ch==='WHISPER'&&to>0,'an owed item went to the raid')
        if(r.drop(row))continue
        for(let j=1;j<=count;j++)if(j!==i+1&&(!to||to===j)&&!r.off.has(j))await r.send(j,i+1,m.msg,m.ch)
      }
    }
  }
  // Wait without looking at every quarter second.
  r.pass=async seconds=>{for(let t=0;t<seconds;t+=10){for(const p of peers)await p.run('advance(9)');await r.step(1)}}
  r.reload=async(seat,initial=false)=>{
    const p=peers[seat-1],saved=await p.run('return save()'),at=Number(await p.run('return clock'))
    const again=await client(seat,version,count,{saved,at,before})
    again.last=saved
    p.vm.global.close()
    peers[seat-1]=again
    await again.run(`fire("PLAYER_ENTERING_WORLD",${initial},${!initial})`)
  }
  r.list=async seat=>JSON.parse(await peers[seat-1].run('return list()'))
  r.told=async seat=>JSON.parse(await peers[seat-1].run('return tell()'))
  r.owed=()=>log.filter(m=>m.msg.startsWith('owed:'))
  r.close=()=>{for(const p of peers)p.vm.global.close()}
  await r.step(6)
  log.length=0
  return r
}
const host=r=>r.peers[0].run
for(const version of [16001,20505,20506]){
  const r=await raid(version)
  const mira=r.names[0]
  // Award, one message, one toast, and nothing for the others.
  await host(r)('d=award(2,1,101)')
  await r.step(4)
  let rows=await r.list(2)
  assert.equal(rows.length,1)
  assert.equal(rows[0].from,mira)
  assert.equal(rows[0].item,18832)
  assert(rows[0].left===100||rows[0].left===101||rows[0].left===99,String(rows[0].left))
  let told=await r.told(2)
  assert.equal(told.n,1)
  assert.match(told.last,new RegExp('^Brutality Blade is yours\\. '+mira+' has it, 1 h (39|40|41) min left to trade\\.$'))
  for(const seat of [1,3,4])assert.deepEqual(await r.list(seat),[])
  assert.equal(r.owed().length,1,'one message is enough')
  assert.equal(r.log.filter(m=>m.msg.startsWith('owedok:')).length,1)
  await r.pass(120)
  assert.equal(r.owed().length,1,'silence while nothing changes')
  // Winner and holder reload: the list stays, the toast does not come back.
  await r.reload(2)
  assert.equal((await r.list(2)).length,1,'kept in the save')
  await r.step(12)
  assert.equal((await r.list(2)).length,1)
  assert.equal((await r.told(2)).n,0,'told twice')
  await r.reload(1)
  await r.step(15)
  assert.equal((await r.list(2)).length,1)
  assert.equal((await r.told(2)).n,0)
  assert(await host(r)('return next(A.db.owedTo)~=nil'))
  // The winner lost the save. The holder answers the greeting.
  await r.peers[1].run('A.db.owed={} A.request()')
  await r.pass(30)
  assert.equal((await r.list(2)).length,1,'greeting not answered')
  // Correction: the item goes to somebody else.
  r.log.length=0
  await host(r)('for _,x in pairs(A.db.held) do d=x end cancelAward(d)')
  await r.step(4)
  assert.deepEqual(await r.list(2),[])
  await host(r)('assert(A.open(d)) assert(A.give(member(3),false,"OS"))')
  await r.step(4)
  assert.equal((await r.list(3)).length,1)
  assert.deepEqual(await r.list(2),[])
  // Cancelled right before a reload of the holder: the winner still hears it.
  await host(r)('cancelAward(d)')
  await r.reload(1)
  await r.step(15)
  assert.deepEqual(await r.list(3),[],'cancelled award stays')
  // Handover by trade.
  await host(r)('d=award(2,2,60)')
  await r.step(4)
  assert.equal((await r.list(2)).length,1)
  await host(r)('trade(2,2) assert(d.partner==member(2))')
  await r.step(5)
  assert.deepEqual(await r.list(2),[],'handed over')
  // Eight items for one player: six in the message, soonest first, and the count.
  await host(r)('eight={} for i=11,18 do eight[#eight+1]=award(2,i,60+i) end')
  await r.step(6)
  assert.equal(await r.peers[1].run('local rows,more=A.owed.rows() assert(#rows==6 and more==2 and rows[1].left<=71*60) return #told'),3)
  // The last two minutes in a fight: a timer that cannot be read is not an end.
  await host(r)('for i,d in ipairs(eight) do if i>1 then d.award=nil end end ends[eight[1].guid]=GetServerTime()+380 eight[1].tradeEnds=ends[eight[1].guid] combat=true A.owed.changed()')
  await r.pass(320)
  rows=await r.list(2)
  assert(rows.length===1&&!rows[0].over,'a fight ended the trade time')
  await host(r)('combat=false cancelAward(eight[1])')
  await r.step(5)
  // Bank and disenchant have no winner.
  r.log.length=0
  await host(r)('d=award(2,3,60) d.award.response="DE" A.owed.changed()')
  await r.step(5)
  assert.deepEqual(await r.list(2),[])
  assert.equal(r.owed().length,0)
  await host(r)('cancelAward(d)')
  r.close()

  // Lost messages are repeated, and only a few times.
  const lossy=await raid(version)
  let lose=1
  lossy.drop=m=>m.msg.startsWith('owed:')&&lose-->0
  await host(lossy)('award(2,1,90)')
  await lossy.step(12)
  assert.equal((await lossy.list(2)).length,1,'lost message not repeated')
  lossy.drop=m=>m.msg.startsWith('owedok:')
  lossy.log.length=0
  await host(lossy)('award(3,2,90)')
  await lossy.pass(200)
  assert.equal(lossy.owed().length,3,'a player without the addon gets three messages')
  assert.equal((await lossy.told(3)).n,1,'repeats are not news')
  lossy.close()

  // Reminders at 30 and 10 minutes, the switch, the end and the clean-up.
  const late=await raid(version)
  await host(late)('award(2,1,33) award(3,2,33) award(2,3)')
  await late.peers[2].run('A.db.tradeAlerts=false')
  await late.step(4)
  assert.equal((await late.told(2)).n,1,'two items, one toast')
  assert.match((await late.told(2)).last,/ and 1 more are yours\. /)
  assert.equal((await late.list(2)).at(-1).free,true)
  await late.pass(240)
  told=await late.told(2)
  assert.equal(told.n,2)
  assert.match(told.last,new RegExp('^(30|29|28) min left to get Brutality Blade from '+mira+'\\.$'))
  await late.reload(2)
  await late.pass(120)
  assert.equal((await late.told(2)).n,0,'reminder repeated after a reload')
  await late.peers[1].run('combat=true')
  await late.pass(1140)
  assert.equal((await late.told(2)).n,0,'a message during a fight')
  await late.peers[1].run('combat=false fire("PLAYER_REGEN_ENABLED")')
  await late.step(3)
  told=await late.told(2)
  assert.equal(told.n,1)
  assert.match(told.last,/^[4-9] min left to get/)
  assert.equal((await late.told(3)).n,1,'reminders are switched off')
  await late.pass(560)
  rows=await late.list(2)
  assert(rows.some(e=>e.over)&&rows.length===2,'the end is not shown')
  await late.pass(700)
  rows=await late.list(2)
  assert(rows.length===1&&rows[0].free,'an ended item stays')
  assert.deepEqual(await late.list(3),[])
  assert.equal((await late.told(2)).n,1)
  late.close()

  // Award during a fight: no tooltip is read, the time follows after it.
  const fight=await raid(version)
  await host(fight)('d=award(2,1,50) combat=true cancelAward(d) d.tradeEnds=nil d.award={player=member(2),response="MS",recipientGUID=UnitGUID("raid2")} A.owed.changed()')
  await fight.step(5)
  rows=await fight.list(2)
  assert(rows.length===1&&rows[0].left==null&&!rows[0].free,'unknown time')
  assert((await fight.told(2)).n<=1)
  await host(fight)('combat=false fire("PLAYER_REGEN_ENABLED")')
  await fight.step(22)
  assert((await fight.list(2))[0].left>40)
  // Chat lockdown: the message waits, it is not lost.
  await host(fight)('locked=true award(3,2,50)')
  await fight.step(8)
  assert.deepEqual(await fight.list(3),[])
  await host(fight)('locked=false')
  await fight.step(8)
  assert.equal((await fight.list(3)).length,1)
  // Hidden names and hidden messages change nothing and raise no error.
  await fight.peers[1].run(`
    local real=UnitName UnitName=function(u) if u~="player" then return secret,secret end return real(u) end
    local id=UnitGUID UnitGUID=function(u) if u~="player" then return secret end return id(u) end
    fire("CHAT_MSG_ADDON","OXMRaid4",secret,"WHISPER",secret) fire("GROUP_ROSTER_UPDATE") advance(25)
    A.show("Tonight") A.refresh()
    assert(#A.owed.rows()==1 and A.owed.rows()[1].state=="here")
    UnitName,UnitGUID=real,id fire("GROUP_ROSTER_UPDATE")`)
  await fight.step(2)
  // Holder offline, then gone. The page and a click say so.
  await fight.peers[1].run(`
    local text local notice=A.notice A.notice=function(s,...) text=s return notice(s,...) end
    local function click() text=nil A.owed.open(A.owed.rows()[1]) return text end
    local asked,wrote=0,nil
    offline[1]=true fire("UNIT_CONNECTION","raid1") A.refresh()
    assert(A.owed.rows()[1].state=="offline" and click():find("is offline right now",1,true))
    offline[1]=nil
    assert(click():find("Go to them and open a trade",1,true))
    ChatFrame_SendTell=function(n) wrote=n end
    assert(click():find("whisper",1,true) and wrote==member(1))
    CheckInteractDistance=function() return near end InitiateTrade=function(u) asked=asked+1 assert(u=="raid1") end
    near=false click() assert(asked==0) near=true wrote=nil assert(click():find("^Asked ") and asked==1 and not wrote)
    combat=true assert(click():find("during a fight",1,true) and asked==1) combat=false
    InitiateTrade=function() error("blocked") end assert(click():find("whisper",1,true))
    local all=names names={{"Else",""},all[2],all[3],all[4]} local id=UnitGUID UnitGUID=function(u) return u=="raid1" and "Player-9-9" or id(u) end
    fire("GROUP_ROSTER_UPDATE") A.refresh() assert(A.owed.rows()[1].state=="away",A.owed.rows()[1].state)
    assert(A.owed.tip(A.owed.rows()[1]):find("is not in your group",1,true))`)
  fight.close()

  // Forged, damaged, old and misdirected messages.
  const bad=await raid(version)
  let real
  bad.drop=m=>{if(m.msg.startsWith('owed:')&&m.to===2)real??=m.msg;return false}
  await host(bad)('d=award(2,1,80)')
  await bad.step(4)
  assert(real)
  const reset='A.db.owed={} told={}'
  const attack=async(label,to,from,msg,ch)=>{
    await bad.peers[to-1].run(reset+' advance(1)')
    await bad.send(to,from,msg,ch)
    await bad.peers[to-1].run('advance(1)')
    assert.deepEqual(await bad.list(to),[],label)
    assert.equal(await bad.peers[to-1].run('for _,m in ipairs(out) do if m.msg:find("^owedok") then return true end end return false'),false,label+' was confirmed')
  }
  await attack('from a raider',2,3,real)
  await attack('meant for somebody else',3,1,real)
  await attack('on the raid channel',2,1,real,'RAID')
  await attack('another item',2,1,real.replace(':18832.',':17103.'))
  await attack('cut short',2,1,real.slice(0,-5))
  await attack('more than announced',2,1,real+real.split(':').at(-1))
  await attack('empty',2,1,'owed:')
  // A correct checksum does not help against impossible values.
  const forge=(rev,total,body,seat=2)=>bad.peers[0].run(`local rev,total,body=${q(rev)},${total},${q(body)}
    return "owed:"..rev..":"..total..":"..A.wire.hash(UnitGUID("raid${seat}").."/"..rev.."/"..total.."/"..body)..":"..body`)
  const now=Number(await host(bad)('return GetServerTime()'))
  const rev=(now+1)*1000+''
  await attack('far future number',2,1,await forge('99999999999999',1,'18832.4.5.0;'))
  await attack('end next year',2,1,await forge(rev,1,'18832.4.5.'+(now+31536000)+';'))
  await attack('same key twice',2,1,await forge(rev,2,'18832.4.5.0;18832.4.5.0;'))
  await attack('seven items',2,1,await forge(rev,7,[1,2,3,4,5,6,7].map(i=>'18832.4.'+i+'.0;').join('')))
  await attack('item zero',2,1,await forge(rev,1,'0.4.5.0;'))
  await attack('a raider with a correct sum',2,3,await forge(rev,1,'18832.4.5.0;'))
  // Newest wins. An older or repeated list changes nothing.
  await bad.peers[1].run(reset+' advance(1)')
  await bad.send(2,1,await forge(rev,1,'17103.4.5.0;'))
  await bad.peers[1].run('advance(1)')
  await bad.send(2,1,await forge((now-5)*1000+'',1,'18832.4.6.0;'))
  assert.equal((await bad.list(2))[0].item,17103)
  // Six at once at most, and the page says how many there are.
  await bad.peers[1].run('advance(1)')
  await bad.send(2,1,await forge(+rev+1+'',9,[1,2,3,4,5,6].map(i=>'18832.4.'+i+'.0;').join('')))
  await bad.peers[1].run(`local rows,more=A.owed.rows() assert(#rows==6 and more==3)
    A.show("Tonight") A.refresh() local n=0
    for _,x in ipairs(frames) do if x.oxAction and x.oxAction:find("^Tonight/get/") and x.shown then n=n+1 assert(x.py+x.ph<=430) end end assert(n==4,n)
    fire("PLAYER_LOGOUT") A.owed.init() assert(#A.owed.rows()==6)
    A.db.owed={x=5,y={name="A",rev=1,at=GetServerTime(),items={{item="a"},5}},[3]={}} A.owed.init() assert(#A.owed.rows()==0)
    A.db.owed="x" A.db.owedTo=4 A.owed.init() assert(#A.owed.rows()==0)`)
  bad.close()

  // Master loot passes on. The former master looter still speaks for old
  // awards, but cannot hand out new ones.
  const swap=await raid(version)
  await host(swap)('d=award(2,1,80) e=award(2,2,70)')
  await swap.step(4)
  for(const p of swap.peers)await p.run('master=3 fire("PARTY_LOOT_METHOD_CHANGED")')
  await swap.step(8)
  assert.equal((await swap.list(2)).length,2,'lost with the master looter')
  await host(swap)('cancelAward(e)')
  await swap.step(5)
  assert.equal((await swap.list(2)).length,1,'correction by the former master looter')
  await host(swap)('for _,x in pairs(A.db.held) do x.item=77 end A.owed.changed()')
  await swap.step(5)
  assert(!(await swap.list(2)).some(e=>e.item===77),'new item from the former master looter')
  swap.close()

  // Winner offline at the award, back later. Another character with the same
  // name never gets the list.
  const away=await raid(version)
  await host(away)('d=award(2,1,80) offline[2]=true')
  away.off.add(2)
  await away.pass(60)
  assert.equal(away.owed().length,0,'whisper to an offline player')
  away.off.delete(2)
  await host(away)('offline[2]=nil fire("UNIT_CONNECTION","raid2")')
  await away.reload(2,true)
  await away.step(8)
  assert.equal((await away.list(2)).length,1)
  away.log.length=0
  await host(away)('local id=UnitGUID UnitGUID=function(u) return u=="raid2" and "Player-1-99" or id(u) end fire("GROUP_ROSTER_UPDATE")')
  await away.step(8)
  assert(!away.owed().some(m=>m.msg.includes('18832.')),'told a different character')
  away.close()
}
// 40 players, 39 items awarded in one go.
for(const version of [16001,20506]){
  const r=await raid(version,40)
  await host(r)('for i=2,40 do award(i,i,90) end')
  r.log.length=0
  await r.step(25)
  for(let seat=2;seat<=40;seat++)assert.equal((await r.list(seat)).length,1,'seat '+seat)
  const sent=r.owed(),bytes=sent.reduce((n,m)=>n+m.msg.length,0)
  assert.equal(sent.length,39)
  assert.equal(r.log.filter(m=>m.msg.startsWith('owedok:')).length,39)
  assert(bytes<39*90,'bytes '+bytes)
  // Everybody greets at once, for example after a change of the master looter.
  r.log.length=0
  for(const p of r.peers)await p.run('advance(30) A.request()')
  await r.step(30)
  assert(r.owed().length<=39,'greetings '+r.owed().length)
  console.log('PASS '+version+' 40 players, 39 awards, '+sent.length+' messages with '+bytes+' bytes and as many confirmations')
  r.close()
}
console.log('PASS items still to get on 16001, 20505 and 20506: delivery, reloads, correction, handover, end, forged messages, fights and hidden values')
