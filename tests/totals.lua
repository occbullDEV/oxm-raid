-- Runs inside delivery.mjs on each client, with the live host and two raiders.
local db,week=A.db,7*86400
local function player(summary,name)
    for _,p in ipairs(summary.players) do if p.name==name then return p end end
    error("Missing player "..name)
end

-- An award and even a matching receipt are provisional until verification.
local d=start()
assert(A.give(target,false,"OS") and A.raidTotals().total==0)
fire("LOOT_SLOT_CLEARED",1)
fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
assert(A.raidTotals().total==0 and A.verify(d))
local live=A.raidTotals()
assert(live.total==1 and live.players[1].OS==1 and live.players[1].entries[1]==db.history[1])
fire("LOOT_CLOSED")
A.toggleDemo()
assert(A.demo and A.raidTotals().total==0)
A.db.history[1]={player=target,at=time(),item=18832,response="BIS"}
assert(A.raidTotals().players[1].BIS==1)
A.demoClasses={[target]="ROGUE"}
assert(player(A.raidTotals(),target).class=="ROGUE")
A.toggleDemo()
assert(A.db==db and A.raidTotals().players[1].OS==1)

-- On TBC "Moon" resolves to Moon-West today. This is not evidence that a
-- historical Moon was that player. Forever surnames must survive too.
local alias=A.forever and "Mira" or "Moon"
if not A.forever then assert(A.resolve(alias)==other) end
UnitIsConnected=function(unit) return index(unit)~=3 end
A.roster()
local now=time()
time=function() return now end
local rows={
    {player=target,item=18832,at=now-20,response="MS",uploaded=true},
    {player=target,item=18832,at=now,response="BIS",reply="Pass"},
    {player="Bryn",item=18832,at=now-week,response="MS"},
    {player=target:upper():gsub(" ","-"),item=18832,at=now-week+2,response="OS",manual=true},
    {player=alias,item=18832,at=now,response="MS"},
    {player="Asha",item=18832,at=now,response="OS",class="HUNTER"},
    {player=target,item=18832,at=now,response="MS"},
    {player=other,item=18832,at=now,response="Bank"},
    {player=other,item=18832,at=now,response="DE"},
    {player="Jun",item=18832,at=now+3,response="MS"},
}
db.history=rows
local before,sent=A.json.encode(rows),#out
local summary=A.raidTotals(week)
local list=summary.players
assert(summary.total==6 and summary.excluded==1 and summary.matched==3 and #list==5)
local winner=list[1]
assert(winner.name==target and winner.member and winner.class=="MAGE")
assert(winner.total==4 and winner.MS==2 and winner.OS==1 and winner.BIS==1)
assert(#winner.entries==4)
for i,n in ipairs({7,2,1,4}) do assert(winner.entries[i]==rows[n],"delivery order") end
assert(list[2].name=="Asha" and list[2].member==false and list[2].class=="HUNTER")
assert(list[3].name==alias and list[3].member==false and (list[3].class or "")=="")
local offline=player(summary,other)
assert(offline.member and offline.class=="PRIEST" and offline.total==0 and #offline.entries==0)
assert(offline.MS==0 and offline.OS==0 and offline.BIS==0 and player(summary,A.me).total==0)
assert(A.json.encode(rows)==before and #out==sent,"reading totals changed history or sent a message")

-- Redraws reuse the summary until a delivery ages out or becomes current.
now=now+1
assert(A.raidTotals(week)==summary)
now=now+1
assert(A.raidTotals(week).total==5)
now=now+1
local later=A.raidTotals(week)
assert(later.total==6 and later.excluded==0 and player(later,"Jun").MS==1)
now=now-3
assert(A.raidTotals(week).excluded==1)
assert(A.raidTotals().total==7 and player(A.raidTotals(),"Bryn").MS==1)

-- A historical winner joins and leaves without any history write.
names[4]={"Asha",""}
fire("GROUP_ROSTER_UPDATE")
local joined=A.raidTotals()
assert(joined.matched==4 and player(joined,"Asha").member and #joined.players==6)
names[4]=nil
fire("GROUP_ROSTER_UPDATE")
assert(A.raidTotals().matched==3 and player(A.raidTotals(),"Asha").member==false)

-- Only malformed player deliveries contribute to the warning count.
db.history={false,"broken",{}, {response="Pass"}, {response="Bank"}, {response="DE"}, rows[1]}
local bad=0
for field,values in pairs({
    item={false,"18832",0,-1,1.5,100000000},
    at={false,"yesterday",0,now-.5,now+1},
    player={false,{},42,"","   ","A|r","A\nB","A,B","A;B",string.rep("x",101)},
}) do
    for _,value in ipairs(values) do
        local row={response="MS",player=target,item=18832,at=now}
        row[field]=value
        table.insert(db.history,row)
        bad=bad+1
    end
end
local checked=A.raidTotals()
assert(checked.total==1 and checked.excluded==bad and #checked.players==3)
db.history={[1]=rows[1],[5]=rows[2],meta=rows[6]}
assert(A.raidTotals().total==2)
db.history={[1]=rows[1],[5]=rows[8]}
assert(A.raidTotals().total==1)
db.history="broken"
assert(A.raidTotals().total==0 and A.raidTotals().matched==3)
