// Raid setup: states, paced invites, sorting groups, whisper words, +1 counts
// and trade reminders. The raid below is simulated: the game answers late and
// refuses everything it would refuse in a real raid.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const read=f=>readFileSync(f,'utf8')
const files=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
const oxm=d=>'OXM:'+Buffer.from(JSON.stringify(d)).toString('base64')
const facade=read('tests/wow.lua')+'\n'+read('tests/world.lua')
const world=`
raidWorld()
combat,grouped,inRaid,lead,assist,offline,log,sent,sub=false,true,true,true,false,{},{},{},{}
InCombatLockdown=function() return combat end
IsInRaid=function() return grouped and inRaid end
IsInGroup=function(kind) return kind==nil and grouped end
GetNumGroupMembers=function() return grouped and #names or 0 end
local base=index
function index(u) local n=u:match("^party(%d+)$") if n then return tonumber(n)+1 end return base(u) end
UnitIsGroupLeader=function(u) return index(u)==1 and lead or index(u)==2 and not lead end
UnitIsGroupAssistant=function(u) return index(u)==1 and assist end
GetRaidRosterInfo=function(i) if names[i] then return names[i][1],0,sub[i] or 1,70,"","","",not offline[i] end end
function room(g) local n=0 for i in ipairs(names) do if (sub[i] or 1)==g then n=n+1 end end return n end
lag=.1
local function later(fn) C_Timer.After(lag,function() if stuck then return end fn() fire("GROUP_ROSTER_UPDATE") end) end
SetRaidSubgroup=function(i,g)
    assert(not combat and (lead or assist),"moved without the right or in a fight")
    assert(names[i] and room(g)<5,"group is full")
    log[#log+1]="move" later(function() sub[i]=g end)
end
SwapRaidSubgroup=function(i,j)
    assert(not combat and (lead or assist),"moved without the right or in a fight")
    assert(names[i] and names[j] and i~=j)
    log[#log+1]="swap" later(function() sub[i],sub[j]=sub[j],sub[i] end)
end
invited={}
C_PartyInfo.InviteUnit=function(n)
    assert(not combat)
    assert(inRaid and grouped or (grouped and #names or 1)+open<5,"the party is full")
    invited[#invited+1]=n
    if not (inRaid and grouped) then open=open+1 C_Timer.After(60,function() open=math.max(0,open-1) end) end
end
open,converted=0,0
C_PartyInfo.ConvertToRaid=function() assert(not combat and grouped and lead) converted=converted+1 C_Timer.After(.2,function() inRaid=true fire("GROUP_ROSTER_UPDATE") end) end
function join(first,second,group)
    grouped=true open=math.max(0,open-1)
    names[#names+1]={first,second or ""} sub[#names]=group or 8 fire("GROUP_ROSTER_UPDATE")
end
C_ChatInfo.SendChatMessage=function(text,channel,_,to) assert(channel=="WHISPER" and #text<=255) sent[#sent+1]={text=text,to=to} end
ERR_INVITE_PLAYER_S="Ihr habt %s in Eure Gruppe eingeladen."
ERR_DECLINE_GROUP_S="%s lehnt Eure Einladung in die Gruppe ab."
ERR_ALREADY_IN_GROUP_S="%s ist bereits in einer Gruppe."
ERR_BAD_PLAYER_NAME_S="Spieler '%s' kann nicht gefunden werden."
`
const helpers=`
notices={} local notice=A.notice A.notice=function(m,...) notices[#notices+1]=m return notice(m,...) end
function last() return notices[#notices] or "" end
function state(n) for _,p in ipairs((A.invites.people(A.invites.page()))) do if p.name==n then return p.state,p end end end
function count() local _,n=A.invites.people(A.invites.page()) return n end
function whisper(text,from,id) fire("CHAT_MSG_WHISPER",text,from,"","","","",0,0,"",0,1,id or "Player-x") end
`
async function client(version,setup,code,body){
  const vm=await Lua.create()
  try{
    await vm.doString('A={} who=1 version='+version+'\n'+facade+'\nprint=function() end\n'+world+'\n'+setup)
    for(const f of files){
      vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
      await vm.doString('assert(loadstring(src,"@'+f+'"))("OXMRaid",A)')
    }
    await vm.doString('fire("PLAYER_LOGIN") advance(1)\n'+helpers+(code?'\nassert(A.import('+JSON.stringify(code)+'))':''))
    return await vm.doString(body)
  }catch(e){throw new Error(version+': '+e.message+'\n'+body.slice(0,400))}
  finally{vm.global.close()}
}
const forever=v=>v===16001
// Forever players have a first name and a surname, TBC players a realm.
const letters=i=>String.fromCharCode(65+i%26).toUpperCase()+'abcdefghij'[i/26|0]
const person=(v,i)=>forever(v)?[letters(i)+'ra','Vale']:[letters(i)+'ra','']
const full=p=>p[1]?p[0]+' '+p[1]:p[0]
const lua=list=>'{'+list.map(([a,b])=>`{"${a}","${b}"}`).join(',')+'}'
const roster=(v,size,entries)=>oxm({version:1,type:'roster',expansion:forever(v)?'CLASSIC_PLUS':'TBC',raidSize:size,sourceName:'Tuesday',
  entries:entries.map(([position,name,realm])=>({position,name,class:'MAGE',...(realm?{realm}:{})}))})
function shuffle(list,random){
  for(let i=list.length-1;i>0;i--){const j=random()*(i+1)|0;[list[i],list[j]]=[list[j],list[i]]}
  return list
}
function seeded(seed){return()=>{seed=(seed+0x6d2b79f5)|0;let t=Math.imul(seed^seed>>>15,1|seed);t=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296}}

// Fewest steps by trying everything. Only possible for a few players.
function shortest(list,groups){
  const start=list.map(p=>p.group),done=s=>s.every((g,i)=>!list[i].target||list[i].target===g)
  let edge=[start],seen=new Set([start.join('')])
  for(let steps=0;;steps++){
    if(edge.some(done))return steps
    const next=[]
    const add=s=>{const k=s.join('');if(!seen.has(k)){seen.add(k);next.push(s)}}
    for(const s of edge)for(let i=0;i<s.length;i++){
      for(let g=1;g<=groups;g++)if(g!==s[i]&&s.filter(x=>x===g).length<5){const t=[...s];t[i]=g;add(t)}
      for(let j=i+1;j<s.length;j++)if(s[i]!==s[j]){const t=[...s];[t[i],t[j]]=[t[j],t[i]];add(t)}
    }
    edge=next
  }
}
// Independent of the addon: take rings apart in random order, shortest first.
function rings(flow,random){
  const f=flow.map(r=>[...r]),groups=()=>shuffle([1,2,3,4,5,6,7,8],random)
  for(let found=0;;found++){
    let best
    for(const start of groups()){
      const from=[],queue=[start]
      for(let i=0;i<queue.length&&!from[start];i++)for(const to of groups())if(f[queue[i]][to]>0&&!from[to]){from[to]=queue[i];queue.push(to)}
      if(!from[start])continue
      const ring=[]
      let g=start
      do{ring.push([from[g],g]);g=from[g]}while(g!==start)
      if(!best||ring.length<best.length)best=ring
    }
    if(!best)return found
    for(const [a,b] of best)f[a][b]--
  }
}
function follow(list,steps){
  const at=Object.fromEntries(list.map(p=>[p.name,p.group]))
  for(const s of steps){
    assert.equal(at[s.name],s.from)
    if(s.with){assert.equal(at[s.with],s.to);at[s.with]=s.from}
    else assert(Object.values(at).filter(g=>g===s.to).length<5,'full group')
    at[s.name]=s.to
  }
  for(const p of list)if(p.target)assert.equal(at[p.name],p.target)
}
{
  const vm=await Lua.create()
  await vm.doString('A={} who=1 version=20506\n'+facade+'\nprint=function() end')
  for(const f of files){vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'));await vm.doString('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')}
  const plan=async list=>{
    const raw=await vm.doString('local out={} for _,s in ipairs(A.invites.steps({'+list.map(p=>`{name="${p.name}",group=${p.group}${p.target?',target='+p.target:''}}`).join(',')+'})) do out[#out+1]=s.name..","..(s.with or "")..","..s.from..","..s.to end return table.concat(out,";")')
    return raw?raw.split(';').map(s=>{const [name,w,from,to]=s.split(',');return{name,with:w||null,from:+from,to:+to}}):[]
  }
  const random=seeded(7)
  let exact=0,over=0
  for(let n=0;n<150;n++){
    // Three groups, up to nine players, some without a planned group.
    const players=3+(random()*7|0),slots=shuffle([1,2,3].flatMap(g=>[g,g,g,g,g]),random),wish=shuffle([1,2,3].flatMap(g=>[g,g,g,g,g]),random)
    const list=Array.from({length:players},(_,i)=>({name:'P'+i,group:slots[i],target:random()<.2?0:wish[i]}))
    const steps=await plan(list)
    follow(list,steps)
    const best=shortest(list,3)
    if(steps.length===best)exact++;else over=Math.max(over,steps.length-best)
  }
  assert.equal(exact,150,'small raids need the fewest steps, worst +'+over)
  let gap=0,sum=0,base=0
  for(let n=0;n<400;n++){
    const players=[10,20,25,40][n%4],slots=shuffle(Array.from({length:40},(_,i)=>(i/5|0)+1),random)
    const wish=shuffle(Array.from({length:players},(_,i)=>(i/5|0)+1),random)
    const list=Array.from({length:players},(_,i)=>({name:'P'+i,group:slots[i],target:random()<.1?0:wish[i]}))
    const steps=await plan(list)
    follow(list,steps)
    // Every ring of players saves one step. Search for more rings with chance.
    const wrong=list.filter(p=>p.target&&p.target!==p.group),flow=Array.from({length:9},()=>Array(9).fill(0))
    for(const p of wrong)flow[p.group][p.target]++
    let most=0
    for(let k=0;k<60;k++)most=Math.max(most,rings(flow,random))
    const least=wrong.length-most
    gap=Math.max(gap,steps.length-least);sum+=steps.length;base+=least
  }
  assert(gap<=1&&sum<=base*1.01,'steps '+sum+', best found '+base+', worst gap '+gap)
  console.log('PASS sort plan: 150 small raids optimal, 400 raids of 10 to 40 at '+(sum/base*100-100).toFixed(2)+'% above the best of 60 searches')
  vm.global.close()
}

for(const version of [16001,20505,20506]){
  const random=seeded(version)
  // 40 players, moved for real, one step at a time and never in a fight.
  for(let n=0;n<4;n++){
    const people=Array.from({length:40},(_,i)=>person(version,i))
    const seats=shuffle(people.map((_,i)=>i),random)
    const code=roster(version,40,people.map((p,i)=>[seats[i],full(p)]))
    await client(version,'names='+lua(people)+' for i=1,40 do sub[i]=math.floor((i-1)/5)+1 end',code,`
      local view=A.invites.preview()
      assert(#view.steps>10 and #log==0)
      assert(A.invites.sort(view))
      assert(A.invites.running()=="sort" and #log==1)
      advance(60)
      assert(not A.invites.running() and #log==#view.steps and last()=="The groups are sorted.")
      assert(count().wrong==0 and count().here==40 and #A.checkRoster(A.invites.page()).issues==0)
      assert(#A.invites.preview().steps==0)`)
  }
  const five=Array.from({length:12},(_,i)=>person(version,i))
  const seats=five.map((p,i)=>[[5,10,6,11,0,1,7,2,8,3,9,4][i],full(p)])
  const small=roster(version,25,seats)
  const setup='names='+lua(five)+' for i=1,12 do sub[i]=math.floor((i-1)/5)+1 end'
  const begin='local view=A.invites.preview() local all=#view.steps assert(all>3 and A.invites.sort(view)) advance(.6) assert(#log==2)'
  // A fight starts, the right is lost, the names are hidden.
  await client(version,setup,small,begin+`
    fire("PLAYER_REGEN_DISABLED") combat=true advance(30)
    assert(#log==2 and not A.invites.running() and last():find("fight started") and last():find("done"))
    combat=false fire("PLAYER_REGEN_ENABLED") advance(30)
    assert(#log==2)
    assert(A.invites.sort(A.invites.preview())) advance(30) assert(count().wrong==0)`)
  await client(version,setup,small,begin+`
    lead=false fire("GROUP_ROSTER_UPDATE") advance(30)
    assert(#log==2 and not A.invites.running() and last():find("raid leader and assistants"))
    assert(not A.invites.preview())
    assist=true fire("GROUP_ROSTER_UPDATE")
    assert(A.invites.sort(A.invites.preview())) advance(30) assert(count().wrong==0)`)
  await client(version,setup,small,begin+`
    local plain=UnitName UnitName=function() return secret end advance(30)
    assert(#log==2 and not A.invites.running() and last():find("hides player names"))
    A.show("Setup") A.refresh() UnitName=plain`)
  await client(version,setup,small,`
    local plain=GetRaidRosterInfo
    GetRaidRosterInfo=function(i) return secret,secret,secret,secret,secret,secret,secret,secret end
    local view,why=A.invites.preview()
    assert(not view and why:find("still loading") and count().here==12)
    A.show("Setup")`)
  // Somebody else moves, joins or leaves: stop, keep quiet and show the new state.
  await client(version,setup,small,begin+`
    sub[12]=7 fire("GROUP_ROSTER_UPDATE") advance(30)
    assert(#log==2 and last():find("Someone else") and A.invites.review and A.invites.review.before[A.unitName("raid12")]==7)`)
  await client(version,setup,small,begin+`
    join("Zed",version==16001 and "Late" or "",8) advance(30)
    assert(#log==2 and last():find("joined"))`)
  await client(version,setup,small,begin+`
    table.remove(names) fire("GROUP_ROSTER_UPDATE") advance(30)
    assert(#log==2 and last():find("left"))`)
  // The game ignores a move, or answers slowly. An old preview never runs.
  await client(version,setup,small,`
    stuck=true
    assert(A.invites.sort(A.invites.preview())) advance(60)
    assert(#log==1 and last():find("did not move"))
    stuck,lag=nil,2
    assert(A.invites.sort(A.invites.preview())) advance(120) assert(count().wrong==0)`)
  await client(version,setup,small,`
    local view=A.invites.preview()
    sub[1]=8 fire("GROUP_ROSTER_UPDATE")
    local ok,why=A.invites.sort(view)
    assert(not ok and why:find("changed") and #log==0)
    combat=true
    assert(not A.invites.sort(view) and not A.invites.preview() and #log==0)`)
  await client(version,setup+' SetRaidSubgroup=nil',small,`local v,why=A.invites.preview() assert(not v and why:find("game version"))`)

  // Invites: a party of five becomes a raid, nobody is asked twice.
  const me=person(version,0)
  const crowd=Array.from({length:25},(_,i)=>person(version,i))
  const big=roster(version,20,crowd.map((p,i)=>[i,full(p)]))
  const alone='names='+lua([me])+' grouped,inRaid=false,false'
  await client(version,alone,big,`
    assert(count().missing==19 and count().bench==5 and state(${JSON.stringify(full(crowd[22]))})=="Bench")
    local names=A.invites.missing(A.invites.page())
    assert(#names==19 and A.invites.invite(names))
    advance(5)
    assert(#invited==4 and count().invited==4 and A.invites.running()=="invite")
    fire("CHAT_MSG_SYSTEM",ERR_DECLINE_GROUP_S:format(names[1])) open=open-1
    fire("CHAT_MSG_SYSTEM",ERR_ALREADY_IN_GROUP_S:format("|Hplayer:x|h["..names[2].."]|h")) open=open-1
    assert(state(names[1])=="Declined" and state(names[2])=="In another group")
    advance(5)
    assert(#invited==6)
    fire("CHAT_MSG_SYSTEM",ERR_BAD_PLAYER_NAME_S:format(names[3]))
    assert(state(names[3])=="Not online")
    join(${JSON.stringify(crowd[4][0])},${JSON.stringify(crowd[4][1])})
    advance(30)
    assert(converted==1 and #invited==19 and not A.invites.running() and last()=="19 players invited.")
    local seen={} for _,n in ipairs(invited) do assert(not seen[n]) seen[n]=true end
    assert(state(${JSON.stringify(full(crowd[4]))})=="In the raid")
    -- Asked players and those who declined wait for a click of their own.
    local again=A.invites.missing(A.invites.page())
    for _,n in ipairs(again) do assert(n~=names[1]) end
    advance(70)
    assert(state(names[8])=="No answer")
    assert(A.invites.invite({names[1]}) and state(names[1])=="Invited")`)
  // Nobody joins, a fight, a lost right, a refusing game.
  await client(version,alone,big,`
    A.invites.invite(A.invites.missing(A.invites.page())) advance(50)
    assert(#invited==4 and A.invites.running()) advance(350)
    assert(#invited==19 and not A.invites.running() and converted==0)`)
  for(const [change,text] of [['fire("PLAYER_REGEN_DISABLED") combat=true','fight started'],['combat=true','in a fight'],['lead=false fire("GROUP_ROSTER_UPDATE")','raid leader and assistants'],
    ['C_PartyInfo.InviteUnit=function() error("no") end','did not accept']])
    await client(version,'names='+lua(crowd.slice(0,2)),big,`
      A.invites.invite(A.invites.missing(A.invites.page())) advance(1)
      local n=#invited assert(n>=2 and n<18)
      ${change} advance(30)
      assert(#invited==n and not A.invites.running() and last():find(${JSON.stringify(text)}),last())`)
  await client(version,'names='+lua(crowd.slice(0,2))+' lead=false',big,`
    local ok,why=A.invites.invite({"X"}) assert(not ok and why:find("raid leader"))
    inRaid=false ok,why=A.invites.invite({"X"}) assert(not ok and why:find("group leader"))
    A.show("Setup") A.toggleDemo() assert(A.demo and A.invites.blocked("invite")=="Not available in practice.") A.show("Setup")`)

  // Names: realms, the same short name twice, a stranger, an offline player.
  if(!forever(version))await client(version,'names={{"Mira",""},{"Kato",""},{"Kato","West"},{"Moon","East"},{"Rune",""}} offline={[5]=true}',
    roster(version,10,[[0,'Mira','Home'],[1,'Kato','West'],[2,'Kato','Home'],[5,'Moon','East'],[6,'Sol','East'],[7,'Rune']]),`
    assert(state("Kato-West")=="In the raid" and state("Kato-Home")=="In the raid" and state("Moon-East")=="In the raid" and state("Rune")=="Offline")
    assert(count().missing==1 and count().extra==0)
    A.invites.invite({"Sol-East"}) assert(invited[1]=="Sol-East")
    fire("CHAT_MSG_SYSTEM",ERR_DECLINE_GROUP_S:format("Sol-West")) assert(state("Sol-East")=="Invited")
    fire("CHAT_MSG_SYSTEM",ERR_DECLINE_GROUP_S:format("Sol-East")) assert(state("Sol-East")=="Declined")`)
  if(!forever(version))await client(version,'names={{"Mira",""},{"Kato","East"},{"Kato","West"}}',roster(version,10,[[0,'Mira'],[1,'Kato']]),`
    assert(state("Kato")=="Two players with this name" and #A.invites.missing(A.invites.page())==0)`)
  if(forever(version))await client(version,'names={{"Mira","Vale"},{"Kato","Dawn"}}',roster(version,10,[[0,'Mira Vale'],[1,'Mira Stone'],[2,'Solo']]),`
    assert(state("Mira Stone")=="Missing" and state("Kato Dawn")=="Not on the roster" and count().missing==1)
    local _,p=state("Kato Dawn") assert(p.extra)
    A.invites.invite({"Mira Stone"})
    fire("CHAT_MSG_SYSTEM",ERR_DECLINE_GROUP_S:format("Mira-Stone")) assert(state("Mira Stone")=="Declined")`)

  // A roster from the website: load it from the page, then replace it.
  await client(version,'names='+lua(crowd.slice(0,2)),null,`
    local pending,loads=true,0
    A.site.match=function() return {splitId="one",name="Tuesday raid"} end
    A.site.pending=function() return {roster=pending} end
    A.site.load=function(id,what) assert(id=="one" and #what==1 and what[1]=="roster") loads,pending=loads+1,false return A.import(${JSON.stringify(big)}) end
    A.show("Setup") click("Load roster") assert(loads==1 and A.invites.page())
    pending=true A.refresh() click("Update roster") assert(loads==2 and count().missing==18)`)

  // Whisper word: off by default, seats only, throttled, after the fight.
  const other=full(crowd[3]),bench=full(crowd[21]),chat=n=>forever(version)?n.replace(' ','-'):n
  await client(version,'names='+lua(crowd.slice(0,2)),big,`
    whisper("inv",${JSON.stringify(chat(other))}) assert(#invited==0)
    A.db.inviteWord="inv"
    whisper("hello inv please",${JSON.stringify(chat(other))}) whisper("inv","Stranger-Danger") whisper("inv",A.me) whisper("inv",${JSON.stringify(chat(bench))}) whisper("inv",secret)
    assert(#invited==0)
    whisper(" INV! ",${JSON.stringify(chat(other))}) whisper("inv",${JSON.stringify(chat(other))})
    assert(#invited==1 and invited[1]==${JSON.stringify(chat(other))} and state(${JSON.stringify(other)})=="Invited")
    advance(5)
    combat=true whisper("inv",${JSON.stringify(chat(full(crowd[5])))}) advance(5) assert(#invited==1)
    combat=false fire("PLAYER_REGEN_ENABLED") advance(1) assert(#invited==2)
    lead=false fire("GROUP_ROSTER_UPDATE") whisper("inv",${JSON.stringify(chat(full(crowd[6])))}) assert(#invited==2 and #sent==0)`)

  // !sr and !help: only the own list, only for identified group members.
  const [a,b,d]=forever(version)?['Mira Vale','Mira Stone','Kato Dawn']:['Mira','Kato','Moon-West']
  const loot=JSON.stringify({wishlists:{17103:[b+'|1|1|0',d+'|2|1|0']}})+'\n'+JSON.stringify({wishlists:{19138:[b+'|1|1|1']},groups:{1:'x'}})+'\n'+
    JSON.stringify({hardreserves:[{id:2835}],softreserves:[{name:b,items:[{id:18832},{id:18832}]},{name:d,items:[{id:17075}]}]})
  await client(version,'',null,`
    assert(A.import(${JSON.stringify(loot)},true))
    local from=${JSON.stringify(chat(b))} local id=UnitGUID("raid2")
    whisper("!sr",from,id) whisper("!help",from,id) assert(#sent==0)
    A.db.whisperAnswers=true
    whisper("!sr",from,"Player-1-9") whisper("!sr","Stranger-Danger","Player-1-8") whisper("!sr",A.me,UnitGUID("player")) assert(#sent==0)
    whisper("!SR",from,id)
    assert(#sent==2 and sent[1].to==from and sent[1].text:find("Item 18832 x2",1,true) and sent[2].text:find("Item 17103",1,true))
    for _,m in ipairs(sent) do assert(not m.text:find("17075") and not m.text:find("2835") and not m.text:find("19138") and not m.text:find(${JSON.stringify(d.split(/[- ]/)[0])},1,true),m.text) end
    whisper("!sr",from,id) whisper("!help",from,id) assert(#sent==2)
    advance(21) whisper("!help",from,id) assert(#sent==3 and sent[3].text:find("!sr",1,true))
    -- The game blocks chat, or somebody else hands out the loot.
    advance(21) C_ChatInfo.InChatMessagingLockdown=function() return true end whisper("!sr",from,id) assert(#sent==3)
    C_ChatInfo.InChatMessagingLockdown=nil
    A.db.loot.splitChanged=true whisper("!sr",from,id) assert(#sent==4 and sent[4].text:find("not ready")) A.db.loot.splitChanged=nil
    advance(21) lead=false fire("GROUP_ROSTER_UPDATE") C_PartyInfo.GetLootMethod=function() return mode,nil,2 end GetLootMethod=version~=16001 and function() return "master",nil,2 end or nil
    fire("PARTY_LOOT_METHOD_CHANGED") whisper("!sr",from,id) assert(#sent==4)`)
  await client(version,'names='+lua(crowd),null,`
    A.db.whisperAnswers=true
    for i=2,20 do whisper("!help",A.unitName("raid"..i),UnitGUID("raid"..i)) end
    assert(#sent==4)`)

  // +1: main spec and best in slot of this raid, corrected with the history.
  await client(version,'',null,`
    assert(not A.plus.on() and not A.db.plusOne)
    local function won(n,player,response,ago,split) table.insert(A.db.history,{id="x"..n,item=1,title="Item",player=player,response=response,at=time()-(ago or 60),splitScope=split}) end
    won(1,A.me,"MS",13*3600) won(2,A.me,"MS") won(3,A.me,"OS") won(4,${JSON.stringify(b)},"BIS") won(5,${JSON.stringify(b)},"MS") won(6,${JSON.stringify(b)},"DE")
    A.db.held["oxr-g-"..time().."-7"]={id="oxr-g-"..time().."-7",item=1,award={player=${JSON.stringify(d)},response="MS"}}
    A.db.held["oxr-g-"..(time()-90000).."-8"]={id="b",item=1,award={player=${JSON.stringify(d)},response="MS"}}
    A.plus.set("show") assert(A.plus.on())
    assert(A.plus.of(A.me)==1 and A.plus.of(${JSON.stringify(b)})==2 and A.plus.of(${JSON.stringify(d)})==1)
    local r={scores={[A.me]=90,[${JSON.stringify(b)}]=90,[${JSON.stringify(d)}]=12}}
    assert(not A.plus.ahead(r))
    A.plus.set("ties")
    local list=A.plus.ahead(r) assert(#list==1 and list[1]==A.me)
    r.scores[${JSON.stringify(d)}]=90 assert(#A.plus.ahead(r)==2)
    r.rolling=true assert(not A.plus.ahead(r)) r.rolling=nil
    r.scores[${JSON.stringify(b)}]=95 assert(not A.plus.ahead(r))
    assert(A.fixAward(A.db.history[2],"response","OS") and A.plus.of(A.me)==0)
    assert(A.deleteAward(A.db.history[4]) and A.plus.of(${JSON.stringify(b)})==1)
    A.plus.reset() assert(A.plus.of(${JSON.stringify(b)})==0)
    A.plus.set("off") assert(not A.plus.on())`)
  await client(version,'',null,`
    A.db.plusOne="ties"
    fire("LOOT_OPENED",false) assert(A.open(A.drops[1]))
    table.insert(A.db.history,{id="x",item=1,title="Item",player=A.me,response="MS",at=time()-60})
    assert(A.startRolls(A.active))
    fire("CHAT_MSG_SYSTEM",RANDOM_ROLL_RESULT:format(A.me,77,1,100)) fire("CHAT_MSG_SYSTEM",RANDOM_ROLL_RESULT:format(${JSON.stringify(b)},77,1,100))
    advance(31) A.show("Loot") A.refresh()
    local text="" for _,f in ipairs(frames) do if f.shown and f.GetText then text=text.."\\n"..f:GetText() end end
    assert(text:find("+1",1,true) and not text:find("Roll again",1,true) and not A.startRolls(A.active))
    click("Fewest +1") assert(A.choice==${JSON.stringify(b)} and #given==0)`)

  // Trade time: 30, 10 and 1 minute, once each, the shortest time first.
  await client(version,'',null,`
    BIND_TRADE_TIME_REMAINING="Trade for %s."
    MINUTES_ABBR="%d min"
    left={[1]=50,[2]=33,[3]=70}
    C_TooltipInfo={GetBagItem=function(_,s) assert(not combat) return {lines={{leftText=left[s] and left[s]>0 and "Trade for "..math.floor(left[s]).." min." or "x"}}} end}
    local alerts={} A.toast=function(text,o) assert(not combat) alerts[#alerts+1]=text assert(o.onClick) return true end
    for i=1,3 do bag[i]="copy"..i local id="oxr-g-"..time().."-"..i A.db.held[id]={id=id,item=18832,title="Blade "..i,link=link,guid="copy"..i,source="Bag",award={player=${JSON.stringify(b)},response="MS",recipientGUID=UnitGUID("raid2")}} end
    local rows=A.sortByTime(A.tradeRows())
    assert(rows[1].drop.title=="Blade 2" and rows[2].drop.title=="Blade 1" and rows[3].drop.title=="Blade 3")
    A.show("Trades")
    A.db.tradeAlerts=true A.watchTrades(true)
    local function pass(n) for i in pairs(left) do left[i]=left[i]-n end advance(n*60) end
    advance(30) assert(#alerts==0)
    pass(4) assert(#alerts==1 and alerts[1]:find("Blade 2") and alerts[1]:find("29 min") and alerts[1]:find(${JSON.stringify(b)},1,true),alerts[1])
    pass(10) assert(#alerts==1)
    combat=true pass(10) assert(#alerts==1)
    combat=false advance(30) assert(#alerts==2 and alerts[2]:find("Blade 2") and alerts[2]:find("+1 more",1,true),alerts[2])
    pass(8) assert(#alerts==3 and alerts[3]:find("\\n1 min"),alerts[3])
    pass(1) assert(#alerts==3 or alerts[4]:find("Blade"))`)
  console.log('PASS',version,'raid setup, invites, sorting, whispers, +1 and trade time')
}
