local client=A.forever and "Mira Stone" or "Kato"
local other=A.forever and "Kato Dawn" or "Moon-West"
do
    local db,assistant,connected=A.db,UnitIsGroupAssistant,UnitIsConnected
    for i,first in ipairs({"Jun","Sol","Nim"}) do names[i+3]={first,A.forever and "Leaf" or ""} end
    UnitIsGroupAssistant=function(unit) return index(unit)>=3 end
    UnitIsConnected=function(unit) return index(unit)<5 end
    A.roster()
    local officers={}
    for name in pairs(A.officers) do officers[index(A.units[name])]=name end
    local a,b,c=assert(officers[4]),assert(officers[5]),assert(officers[6])
    assert(A.unavailable(b)=="Offline" and A.unavailable(c)=="Offline")
    local r={host=A.me,replies={},votes={[A.me]=client,[other]=client}}
    db.quorum,db.requireLead,db.voteFirst=true,true,true
    local s=A.councilStats({host=A.me})
    assert(s.eligible==5 and s.needed==3 and s.online==3 and s.offline==2 and s.waiting==3)
    assert(s.cast==0 and s.abstained==0 and not next(s.totals))
    assert(A.awardBlock(r,client):find("Need 3 of 5"))
    r.votes[a]="!"
    s=A.councilStats(r)
    assert(s.cast==2 and s.abstained==1 and s.waiting==0 and s.totals[client]==2 and not s.totals["!"])
    assert(not A.awaitingVote(r,a) and not A.canVote(r,a,"!"))
    assert(A.awardBlock(r,client):find("Need 3 of 5"),"abstention must not satisfy quorum or lower its denominator")
    r.votes[a]=other
    assert(not A.awardBlock(r,client) and A.awardBlock(r,other):find("sole lead"))
    db.winnerMajority=true
    r.votes[b],r.votes[c]="!","!"
    assert(A.awardBlock(r,client):find("Winner needs 3 of 5"),"a 2-1 lead meets quorum but does not win a majority")
    r.votes[b]=client
    assert(not A.awardBlock(r,client),"an offline officer's valid vote can complete a majority")
    db.winnerMajority=nil
    r.votes[b]=other
    r.votes[c]="!"
    s=A.councilStats(r)
    assert(s.online==3 and s.offline==2 and s.cast==4 and s.abstained==1 and s.waiting==0)
    assert(s.totals[client]==2 and s.totals[other]==2,"offline ballots stay effective")
    assert(A.awardBlock(r,client):find("sole lead"),"offline officer keeps a valid vote")
    r.votes[b],r.votes[a],r.votes[c]=nil,nil,nil
    UnitIsGroupAssistant=function(unit) return index(unit)>=3 and index(unit)<6 end
    s=A.councilStats(r)
    assert(s.eligible==4 and s.needed==3 and s.waiting==1 and s.offline==1)
    assert(A.awardBlock(r,client):find("Need 3 of 4"),"recheck roles before roster event")
    r.votes[A.me]=nil
    assert(A.waitForMyVote(r))
    r.votes[A.me]="!"
    assert(A.waitForMyVote(r) and not A.awaitingVote(r,A.me),"abstention stops reminders without revealing ballots")
    r.private,r.host=true,other
    assert(not A.waitForMyVote(r),"private non-hosts must use the private view")
    db.quorum,db.requireLead,db.voteFirst=nil,nil,nil
    UnitIsGroupAssistant,UnitIsConnected=assistant,connected
    names[4],names[5],names[6]=nil,nil,nil
    A.roster()
end
do
    local original,clockFn=A.db.history,time
    local now=time()
    local week=7*86400
    time=function() return now end
    local rows={
        {at=now-week,player=client,item=18832,response="MS"},
        {at=now-week+1,player=client,item=18832,response="BIS",uploaded=2},
        {at=now-20,player=A.forever and "Mira Vale" or "Kato-West",item=18832,response="MS"},
        {at=now-19,player=client,item=18832,response="Bank"},
        {at=now-18,player=client,item=18832,response="DE"},
        {at=now-17,player=client,item=18821,response="OS",manual=true}
    }
    A.db.history=rows
    local total,same,stats=A.recentAwards(client,18832)
    assert(total==2 and same==1 and stats.BIS==1 and stats.OS==1 and stats.MS==0)
    assert(#stats.latest==2 and stats.latest[1]==rows[6] and stats.latest[2]==rows[2])
    assert(select(3,A.recentAwards(client,18821))==stats)
    now=now+1
    total,same=A.recentAwards(client,18832)
    assert(total==1 and same==0)
    rows[#rows+1]={at=now,player=client,item=18832,response="MS"}
    total,same=A.recentAwards(client,18832)
    assert(total==2 and same==1)
    A.db.history=original
    time=clockFn
    assert(A.recentAwards(client,18832)==0)
end
do
    local db=A.db
    local history,last=db.history,db.lastUpload
    local now,day=time(),86400
    local cutoff=now-90*day
    local rows={
        {at=cutoff-1,response="MS"},
        {at=cutoff,response="OS",uploaded=3},
        {at=now-200*day,response="BIS",uploaded=4},
        {at=cutoff-1,response="MS",uploaded=3,splitScope=string.rep("a",64)},
        {at=now,response="Bank"},
        {at=cutoff-1,response="DE"},
        {at=cutoff-1,response="OS",manual=true},
        {at=cutoff-1,response="MS",uploaded=true},
        {at=now+1,response="MS",uploaded=3},
        false,
        {at=cutoff-1,response="MS",uploaded=4,splitScope=false},
        {at=now,response="Bank",splitScope=string.rep("A",64)},
        {at=now,response="MS",uploaded="4"},
        {at=0,response="MS"},
        {at=now-.5,response="MS"},
        {at=now,response="Unknown"},
        {at="yesterday",response="MS"},
        {at=now,response="MS",uploaded=4},
        {at=now,response="MS",item=-1}
    }
    for i,e in ipairs(rows) do
        if type(e)=="table" then e.item,e.id,e.player,e.title=e.item or 18832,"id-"..i,client,"Brutality Blade" end
    end
    db.history,db.lastUpload=rows,4
    local before=A.json.encode(rows)
    local p=A.historyPreview(90,now)
    assert(p.days==90 and p.cutoff==cutoff and p.oldest==rows[3].at and p.total==#rows and p.older==7)
    local expected={unsent={1,7},undo={3,18},marked={4,8},recent={2},localOnly={5,6},check={9,10,11,12,13,14,15,16,17,19}}
    for _,i in ipairs(expected.check) do
        if A.exportable(rows[i]) then assert(not A.export("RC",i,i,rows)) end
    end
    for key,indexes in pairs(expected) do
        assert(#p.groups[key]==#indexes,key)
        for i,n in ipairs(indexes) do assert(p.groups[key][i]==rows[n],key) end
    end
    local shorter=A.historyPreview(30,now)
    assert(shorter.older==8 and #shorter.groups.marked==3 and #p.groups.marked==2)
    assert(db.history==rows and db.lastUpload==4 and A.json.encode(rows)==before)
    db.history={}
    local empty=A.historyPreview()
    assert(empty.days==90 and empty.total==0 and not empty.oldest and empty.older==0)
    db.history,db.lastUpload=history,last
end
assert(A.equipped(18832)=="17075,17103" and A.equipped(18821)=="18821,19138")
if A.forever then
    assert(A.resolve("Mira Stone-")==client and A.resolve("Mira-Stone-HOME")==client)
    assert(not A.resolve("Mira"))
else
    names[4]={"Mira","East"}
    fire("GROUP_ROSTER_UPDATE")
    assert(not A.same("Mira","Mira") and not A.resolve("Mira"))
    assert(A.resolve("Mira-Home")=="Mira" and A.resolve("Mira-East")=="Mira-East")
    names[4]=nil
    fire("GROUP_ROSTER_UPDATE")
end
local timer=GetLootRollTimeLeft
GetLootRollTimeLeft=nil
fire("START_LOOT_ROLL",100)
assert(not A.rolls[100])
fire("START_LOOT_ROLL",100,900)
local old=A.rolls[100]
advance(1)
assert(not A.roll(old,0))
fire("START_LOOT_ROLL",100,5000)
advance(1)
assert(not A.roll(old,0) and A.roll(A.rolls[100],2))
GetLootRollTimeLeft=timer
local get=GetLootRollItemInfo
GetLootRollItemInfo=function() return nil,nil,nil,nil,nil,false,false end
fire("START_LOOT_ROLL",101,10000)
assert(not A.roll(A.rolls[101],1) and not A.roll(A.rolls[101],2))
assert(A.roll(A.rolls[101],0))
fire("CANCEL_LOOT_ROLL",100)
fire("CANCEL_LOOT_ROLL",101)
GetLootRollItemInfo=get
assert(not next(A.db.rollHistory or {}),"native group loot is not a council roll")
local function start()
    fire("LOOT_OPENED",false)
    candidate=client
    assert(A.open(A.drops[1]))
end
do
    for _,seconds in ipairs({30,60,90,120}) do assert(A.validCouncilSeconds(seconds)) end
    for _,seconds in ipairs({0,-1,29,30.5,31,121,"30",true}) do assert(not A.validCouncilSeconds(seconds)) end
    assert(not A.validCouncilSeconds(nil))
    local old,now=GetServerTime,GetServerTime()
    GetServerTime=function() return now end
    A.db.councilSeconds=31
    start()
    local r=A.active
    assert(not A.councilTime(r) and not r.councilEnd and not r.councilSeconds)
    A.db.councilSeconds=nil
    assert(A.setCouncilTimer(r,90) and A.councilTime(r)==90)
    local deadline=r.councilEnd
    assert(deadline==now+90 and not A.setCouncilTimer(r,31))
    assert(not A.setCouncilTimer({},30) and not A.setCouncilTimer(nil,30))
    A.pending={}
    assert(not A.setCouncilTimer(r,nil) and not A.setCouncilTimer(r,30))
    A.pending=nil
    assert(r.councilEnd==deadline and r.councilSeconds==90)
    now=deadline-100
    assert(A.councilTime(r)==90,"clock skew extended the displayed timer")
    now=deadline-1
    assert(A.councilTime(r)==1)
    now=deadline
    assert(A.councilTime(r)==0)
    now=deadline+1
    assert(A.councilTime(r)==0 and A.active==r and not A.pending)
    assert(A.setCouncilTimer(r,120) and A.councilTime(r)==120)
    assert(A.setCouncilTimer(r,nil) and not r.councilEnd and not r.councilSeconds and not A.councilTime(r))
    A.close()
    GetServerTime=old
    start()
    assert(not A.setCouncilTimer(r,60) and not A.councilTime(A.active),"old timer control changed the next copy")
    A.close()
end
do
    start()
    local r=A.active
    local db,previous,stale,sweep=A.db,A.db.loot,A.db.stale,A.sweepImport
    local rows={{name=A.me,origin="Rank",tier=1},{name=client,origin="SR",tier=1},{name=client,origin="SR",tier=1}}
    local list={items={["18832"]=rows},hard={},count=3,kind="Combined priorities"}
    db.loot,db.stale=list,nil
    local function blocked()
        local seats,_,why=A.rollPreview(r,"reserve")
        assert(not next(seats) and why and not A.startRolls(r,"reserve") and not r.rollNo)
    end
    blocked() -- Saved list, not imported by the current host
    A.sweepImport=list
    db.stale=true blocked() db.stale=nil
    list.splitChanged=true blocked() list.splitChanged=nil
    list.planScope=string.rep("a",64) blocked()
    A.drop.splitScope=list.planScope blocked() -- Import and drop agree, current plan does not
    A.drop.splitScope,list.planScope=nil,nil
    list.hard["18832"]=true blocked() list.hard["18832"]=nil
    rows[4]={name=A.me,origin="LC"} blocked()
    rows[4]={name="Outside",origin="SR"} blocked()
    rows[4]=nil
    rows[2].origin,rows[3].origin="Rank","Rank" blocked()
    rows[2].origin,rows[3].origin="SR","SR"
    local seats,issues=A.rollPreview(r,"reserve")
    assert(seats[client] and not seats[A.me] and issues[A.me]=="No reserve" and issues[other])
    r.replies[client]="Pass"
    assert(not A.startRolls(r,"reserve",seats) and not r.rollNo)
    blocked()
    r.replies[client]="OS"
    local replacement={items=list.items,hard=list.hard}
    db.loot,A.sweepImport=replacement,replacement
    assert(not A.startRolls(r,"reserve",seats))
    local current=A.rollPreview(r,"reserve")
    assert(A.startRolls(r,"reserve",current,10))
    assert(r.rollSeconds==10 and r.rollEnd==GetServerTime()+10 and r.rollClock.deadline==GetTime()+10)
    advance(9.9)
    assert(r.rolling)
    advance(.2)
    assert(not r.rolling and not A.startRolls(r,nil,nil,20) and A.startRolls(r))
    assert(r.rollScope=="reserve" and r.rollSeconds==10 and r.rollClock.deadline==GetTime()+10)
    fire("CHAT_MSG_SYSTEM",A.me.." rolls 199 (101-200)")
    fire("CHAT_MSG_SYSTEM",client.." rolls 151 (101-200)")
    assert(not r.scores[A.me] and r.scores[client]==51)
    A.close()
    db.loot,db.stale,A.sweepImport=previous,stale,sweep
    fire("LOOT_CLOSED")
end
do
    start()
    local r=A.active
    local picks={[client]="Player-1-999",[other]=UnitGUID(A.units[other])}
    local seats,issues,why=A.rollPreview(r,"picked",picks)
    assert(why and not next(seats) and issues[client]=="Player changed" and issues[other]=="Not eligible")
    assert(not A.startRolls(r,"picked") and not A.startRolls(r,"picked",{[client]=true}))
    picks[client]=UnitGUID(A.units[client])
    local alone,excluded=A.rollPreview(r,"picked",picks)
    assert(alone[client] and excluded[A.me]=="Not selected")
    candidate=other
    assert(not A.startRolls(r,"picked",alone))
    candidate=client
    picks[A.me]=UnitGUID(A.units[A.me])
    local pair=A.rollPreview(r,"picked",picks)
    picks[A.me],picks[client]=nil,nil
    for _,bad in ipairs({0,5,11,45,"10",false}) do assert(not A.startRolls(r,"picked",pair,bad)) end
    assert(A.startRolls(r,"picked",pair,20) and r.rollSeats[client] and r.rollSeats[A.me] and not r.rollSeats[other])
    fire("CHAT_MSG_SYSTEM",A.me.." rolls 99 (1-100)")
    fire("CHAT_MSG_SYSTEM",client.." rolls 99 (1-100)")
    advance(20.1)
    assert(A.startRolls(r) and r.finalists[A.me] and r.finalists[client] and r.rollClock.deadline==GetTime()+20)
    A.close()
    fire("LOOT_CLOSED")
end
do
    start()
    local r=A.active
    local scan=GetMasterLootCandidate
    GetMasterLootCandidate=nil
    assert(select(3,A.rollPreview(r,"slot")) and not A.startRolls(r,"slot"))
    GetMasterLootCandidate=scan
    local seats,issues=A.rollPreview(r,"slot")
    assert(seats[A.me] and seats[client] and not seats[other] and issues[other])
    candidate=other
    assert(not A.startRolls(r,"slot",seats) and not r.rollNo)
    candidate=client
    assert(not A.startRolls(r,"main") and not r.rollNo)
    r.replies[A.me],r.replies[client],r.replies[other]="OS","BIS","MS"
    local main,excluded=A.rollPreview(r,"main")
    assert(main[client] and excluded[A.me]=="OS" and excluded[other])
    r.replies[A.me]="MS"
    assert(not A.startRolls(r,"main",main))
    local fresh=A.rollPreview(r,"main")
    assert(A.startRolls(r,"main",fresh) and r.rollSeats~=fresh and r.rollGuids[client])
    r.replies[A.me],r.replies[client]="Pass","OS"
    advance(31)
    assert(not A.startRolls(r,"slot") and A.startRolls(r) and r.rollScope=="main")
    local function score(n) fire("CHAT_MSG_SYSTEM",n.." rolls 192 (101-200)") end
    local guid=UnitGUID
    UnitGUID=function(u) return u==A.units[client] and "Player-1-999" or guid(u) end
    score(client)
    UnitGUID=guid
    candidate=other
    score(other)
    score(client)
    candidate=client
    local drop=A.drop
    A.drop=A.drops[2]
    score(client)
    A.drop=drop
    loot[1]="item:123"
    score(client)
    loot[1]=link
    assert(not next(r.scores))
    score(client)
    score(A.me)
    advance(31)
    assert(A.startRolls(r) and r.rollScope=="main" and r.finalists[client] and r.finalists[A.me])
    assert(not A.rollAllowed(r,other))
    UnitGUID=function(u) return u==A.units[client] and "Player-1-999" or guid(u) end
    A.syncRoster()
    UnitGUID=guid
    -- Restore the peer identity cache too. A later swap of the other peer
    -- must not look like the entire group was replaced between updates.
    A.syncRoster()
    assert(not r.rollGuids[client] and not r.rollSeats[client] and not r.finalists[client] and not r.rollPast[client])
    A.close()
    fire("LOOT_CLOSED")
end
start()
A.startRolls()
fire("CHAT_MSG_SYSTEM",client.." rolls 101 (1-100)")
fire("CHAT_MSG_SYSTEM",client.." rolls 80 (0-100)")
fire("CHAT_MSG_SYSTEM","Outside rolls 100 (1-100)")
assert(not next(A.active.scores))
fire("CHAT_MSG_SYSTEM",client.." rolls 11 (1-100)")
fire("CHAT_MSG_SYSTEM",client.." rolls 95 (1-100)")
assert(A.active.scores[client]==11)
RANDOM_ROLL_RESULT="%2$d für %1$s (%3$d-%4$d)."
fire("CHAT_MSG_SYSTEM","79 für "..other.." (1-100).")
assert(A.active.scores[other]==79)
advance(31)
fire("CHAT_MSG_SYSTEM","80 für "..A.me.." (1-100).")
assert(not A.active.scores[A.me])
A.startRolls()
assert(not A.active.rolling and A.active.rollNo==1,"unique high roll blocks a restart")
assert(not A.action(client,A.active.id,"reply","MS","-1,2"))
assert(not A.action(client,A.active.id,"note",string.rep("x",97)))
assert(A.action(client,A.active.id,"note","=bad"))
assert(A.give(client,false,"MS"))
local d=A.drop
fire("LOOT_CLOSED")
advance(.3)
fire("LOOT_SLOT_CLEARED",1)
fire("CHAT_MSG_LOOT",LOOT_ITEM:format(client,link))
assert(A.db.held[d.id] and d.award.roll==11)
assert(A.verify(d) and #A.db.history==1)
assert(A.export("RC"):find("'=bad",1,true))
do
    -- The selected recipient need not be the highest roller. Keep both
    -- results locally, but preserve the winner-only export.
    local entry=assert(A.rollDelivery(A.db.history[1]))
    local round=entry.rounds[1]
    assert(entry.outcome=="Delivered" and entry.player==client and #entry.rounds==1)
    assert(round.scores[client]==11 and round.scores[other]==79 and not round.scores[A.me])
    assert(round.rejected.Duplicate==1)
    assert(not A.json.encode(entry):find("=bad",1,true))
    for _,format in ipairs({"RC","Nota","OXM"}) do
        local csv=A.export(format)
        assert(select(2,csv:gsub("\n",""))==1 and not csv:find(other,1,true))
        if format=="RC" then assert(csv:find(",11,",1,true)) end
    end
end
advance(1)
start()
assert(A.give(client,false,"MS"))
fire("LOOT_CLOSED")
fire("LOOT_OPENED",false)
fire("LOOT_SLOT_CLEARED",1)
assert(not A.pending and not next(A.db.held))
fire("LOOT_CLOSED")
start()
assert(A.give(nil,true))
bag[1]="own"
fire("BAG_UPDATE_DELAYED")
assert(A.pending)
fire("LOOT_SLOT_CLEARED",1)
local _,held=next(A.db.held)
assert(held and held.guid=="own")
fire("LOOT_CLOSED")
assert(A.open(held) and A.give(client,false,"MS"))
tradeIndex=3
tradeLink=link
fire("TRADE_SHOW")
fire("TRADE_ACCEPT_UPDATE",1,0)
fire("TRADE_CLOSED")
advance(2.1)
fire("UI_INFO_MESSAGE",LE_GAME_ERR_TRADE_COMPLETE)
assert(held.partner==nil and not A.verify(held))
fire("TRADE_SHOW")
fire("TRADE_ACCEPT_UPDATE",1,1)
fire("TRADE_CLOSED")
fire("UI_INFO_MESSAGE",LE_GAME_ERR_TRADE_COMPLETE)
bag[1]=nil
advance(.7)
assert(held.partner==other and not A.verify(held) and #A.db.history==1)
assert(not A.verify(held,true) and #A.db.history==1)
A.db.held[held.id]=nil
bag[2]="next"
assert(A.fromBag(0,2))
local _,good=next(A.db.held)
assert(A.open(good) and not A.startRolls(A.active,"slot"))
A.active.replies[other]="MS"
local preview=A.rollPreview(A.active,"main")
bag[2]="different"
assert(not A.startRolls(A.active,"main",preview))
bag[2]="next"
assert(A.startRolls(A.active,"main") and A.rollAllowed(A.active,other) and not A.rollAllowed(A.active,A.me))
bag[2]=nil
fire("CHAT_MSG_SYSTEM","80 für "..other.." (1-100).")
assert(not A.active.scores[other])
bag[2]="next"
A.close()
local previousRoll=A.db.rollHistory[#A.db.rollHistory]
assert(previousRoll.source=="Bag" and previousRoll.outcome=="Closed")
assert(A.open(good) and A.give(client,false,"MS"))
tradeIndex=2
fire("TRADE_SHOW")
fire("TRADE_ACCEPT_UPDATE",1,1)
bag[2]=nil
fire("UI_INFO_MESSAGE",LE_GAME_ERR_TRADE_COMPLETE)
fire("TRADE_CLOSED")
assert(good.partner==client and A.verify(good))
assert(#A.db.history==2)
assert(previousRoll.outcome=="Closed" and not A.rollDelivery(A.db.history[2]),"a new decision on the same bag copy must not inherit a closed roll")
-- Reordered localized fields, late results, ties in consecutive windows,
-- a silent runoff and a GUID replacement between roster notifications.
start()
local r=A.active
local function result(n,raw,base)
    fire("CHAT_MSG_SYSTEM",raw.." für "..n.." ("..(base+1).."-"..(base+100)..").")
end
A.startRolls()
local initial=r.rollClock
local getTime=GetTime
GetTime=function() return initial.deadline end
result(client,100,0)
GetTime=getTime
assert(not next(r.scores))
result(client,76,0)
result(other,76,0)
result(A.me,74,0)
advance(31)
A.startRolls()
assert(r.rollNo==2 and not r.finalists[A.me])
A.tieRoll()
assert(not simulatedRoll)
result(client,94,0)
result(client,201,100)
result(other,100,100)
result(A.me,199,100)
assert(not next(r.scores))
result(client,198,100)
result(client,200,100)
result(other,198,100)
advance(31)
A.startRolls()
assert(r.rollNo==3 and A.rollTrail(r,client)=="76 → 98")
advance(31)
A.startRolls()
assert(r.rollNo==4 and not r.finalists[A.me] and r.finalists[client])
local guid=UnitGUID
UnitGUID=function(u) return u==A.units[other] and "Player-1-999" or guid(u) end
result(other,399,300)
assert(not r.scores[other])
A.syncRoster()
UnitGUID=guid
assert(not r.finalists[other] and not r.rollPast[other])
result(other,398,300)
result(client,301,300)
assert(not r.scores[other] and A.rollTrail(r,client)=="76 → 98 → 1")
assert(A.rollTrail(r,A.me)=="74")
do
    local rounds=A.db.rollHistory[#A.db.rollHistory].rounds
    assert(#rounds==4 and rounds[1].rejected.Late==1)
    assert(rounds[1].scores[A.me]==74 and rounds[1].scores[other]==76)
    assert(rounds[2].scores[other]==98 and rounds[2].rejected.Duplicate==1)
    assert(not next(rounds[3].scores) and rounds[3].seats[client] and not rounds[3].seats[A.me])
    assert(rounds[4].seats[other] and rounds[4].removed[other] and not rounds[4].scores[other])
    assert(rounds[4].scores[client]==1)
end
A.close()
fire("LOOT_CLOSED")
start()
for i=1,A.rollLimit do
    A.startRolls()
    assert(A.active.rolling and A.active.rollNo==i)
    advance(31)
end
A.startRolls()
assert(not A.active.rolling)
assert(#A.db.rollHistory[#A.db.rollHistory].rounds==A.rollLimit)
A.close()
do
    -- Keep reopening one copy within the same second. The time, slot and
    -- item are identical, so only the decision ID distinguishes the calls.
    local csv=A.export("RC")
    local ids,seen={},{}
    for i=1,41 do
        assert(A.open(A.drops[1]) and A.startRolls())
        local row=A.db.rollHistory[#A.db.rollHistory]
        assert(row.outcome=="Open" and not seen[row.id])
        ids[i],seen[row.id]=row.id,true
        A.close()
    end
    assert(#A.db.rollHistory==40)
    for i,row in ipairs(A.db.rollHistory) do
        assert(row.id==ids[i+1] and row.outcome=="Closed" and #row.rounds==1)
    end
    assert(not A.rollDelivery(A.db.history[1]) and A.export("RC")==csv)
end
fire("LOOT_CLOSED")
A.show("Plan")
assert(A.import(showcaseCode))
A.show("Plan")
local page=A.db.plan.pages[1]
assert(page.maps[1].room and #page.maps[2].points==13)
click("Groups")
assert(A.teams.cards[A.forever and 8 or 5]:IsShown())
click("Assignments")
click("Expand map")
click("Map 1/2")
assert(A.wide and A.step==2)
local n=#frames
for i=1,20 do A.refresh() end
assert(#frames==n)
local ok=pcall(A.map.validatePoint,{facing="not a number"})
assert(not ok)
assert(not A.map.room("..\\test"))
local g={points={},paths={}}
local function coord(v,max) return v/max end
local points={}
for i=1,301 do points[i]={x=i,y=50} end
A.map.geometry(g,{type="freeform",points=points},301,100,coord)
assert(#g.paths==64 and g.paths[64].tx==1)
A.map.geometry(g,{type="area",shape="triangle",rotation=90,x=0,y=0,width=100,height=100},100,100,coord)
assert(#g.paths==67 and math.abs(g.paths[65].tx-1)<.00001)
local scene={room=page.maps[1].room,title="Crop",points={{x=.1,y=.1},{x=.5,y=.5,name="",label="Here",marker=""}},
    paths={{x=.1,y=.5,tx=.9,ty=.5,head=true},{x=.1,y=.1,tx=.2,ty=.2,head=true}}}
A.map.geometry(scene,{type="area",shape="circle",x=5,y=30,width=40,height=20},100,100,coord)
A.map.geometry(scene,{type="area",shape="rect",x=30,y=30,width=20,height=20},100,100,coord)
A.map.crop(scene,{x=25,y=25,width=50,height=50},100,100)
A.map.validateGroups({maps={scene},rows={}})
assert(#scene.points==1 and scene.points[1].x==.5)
assert(scene.paths[1].x==0 and scene.paths[1].tx==1 and not scene.paths[1].head)
assert(#scene.zones==2 and scene.zones[1].uv[1]==.5 and scene.zones[2].w==.4)
A.map.draw(scene,true)
assert(A.map.fills[2]:IsShown())
bag[3]="unstable"
A.show("Bags")
assert(A.bagChoices()[1].guid=="unstable")
click("Blade, of Fire")
bag[3]="replaced"
click("Confirm")
assert(not next(A.db.held))
click("Blade, of Fire")
click("Confirm")
local _,bagged=next(A.db.held)
assert(bagged.guid=="replaced")
assert(A.export("RC",2,2):find(A.db.history[2].id,1,true))
assert(not A.export("RC",2,2):find(A.db.history[1].id,1,true))
