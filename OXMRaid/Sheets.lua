local _,A=...
local N=A.N
local L=A.L
-- A request covers a fixed set of physical copies. Only this compact public
-- description leaves the host. Never serialize the queue, claims or bag GUIDs.
local S,wire={},A.sheetWire
A.sheets=S
local active,lastRev=nil,0
-- Closing the final row can reach a guest before the round. Keep only an
-- item hint for requesting the host's authoritative private round details.
local hinted={}
function S.mayHaveNote(item)
    return hinted[item]==true
end
local function remember(s,notes)
    hinted={}
    if notes then
        for i in pairs(notes) do hinted[s.rows[i].item]=true end
    end
end
local values={"MS","OS","BIS","Pass"}
local codes={MS=1,OS=2,BIS=3,Pass=4}
local stale=N"Check the current reply sheet."
local function changed(incoming)
    if A.sheetChanged then A.sheetChanged(incoming) end
end
local function roster(s)
    return A.liveController(s.host) and s.key==wire.roster()
end
function S.reset()
    local hadSheet=active
    active,lastRev,hinted=nil,0,{}
    if hadSheet then changed() end
end
function S.current()
    return active
end
function S.live(rev)
    local s=active
    return s and s.rev==rev and roster(s) and (s.host~=A.me or
        s.scope==A.splitScope() and s.loot==A.db.loot and (s.bags or A.sweep==s.sweep and A.window and not s.sweep.invalid))
end
function S.roster()
    if active and not roster(active) then active,hinted=nil,{} changed() end
end
function S.cancel()
    local s=active
    if not s then return end
    active,hinted=nil,{}
    if s.host==A.me and roster(s) then
        wire.broadcast(wire.revision(),"X",function() return not active end)
    end
    changed()
end
local function publish(s)
    local parts={tostring(s.rev),s.bags and "B" or "M"}
    local open=false
    for _,row in ipairs(s.rows) do
        if not row.closed then open=true end
        parts[#parts+1]=table.concat({row.item,row.slot,row.quality,row.closed and "x" or row.mask},",")
    end
    if not open then S.cancel() return end
    local rev=wire.revision()
    s.update=rev
    return wire.broadcast(rev,table.concat(parts,"|"),function()
        return s.update==rev and S.live(s.rev)
    end)
end
-- Stable seat numbers come from sorted GUIDs, independent of raid order.
-- Forty eligibility bits fit exactly in a Lua number, including on 5.1.
local function eligible(row,index)
    return not row.closed and math.floor(row.mask/2^(index-1))%2==1
end
local function newSheet(host,rev)
    local names={}
    local key=wire.roster(names)
    if not key or #names<2 or #names>40 then return end
    local seats={}
    for i,name in ipairs(names) do seats[name]=i end
    if not seats[A.me] then return end
    return {host=host,rev=rev,key=key,rows={},names=names,seats=seats,state=N"Draft"}
end
function S.matches(queued)
    local s=active
    if not s or s.host~=A.me or not S.live(s.rev) then return false end
    local count=0
    for _,row in ipairs(s.rows) do if not row.closed then count=count+1 end end
    if #queued~=count then return false end
    for _,d in ipairs(queued) do
        if not s.copies[d] or s.copies[d].closed then return false end
    end
    return true
end
local function int(n,max,min)
    return type(n)=="number" and n>=(min or 1) and n<=max and n==math.floor(n)
end
function S.request(queued,r,sweep,bags)
    if A.demo or not A.liveHost() or A.active~=r or A.pending or A.recovery or A.checkingVote
        or A.checkingRules() or A.councilReview or A.loadingCouncil then return false,stale end
    if #queued==0 or #queued>40 then return false,L["Select 1 to 40 copies to request replies."] end
    local list
    if bags then list=A.bagVotes(bags,r)
    elseif sweep and sweep==A.sweep and (not r and A.canPlanVotes(sweep) or r and r.source=="Master"
        and r.host==A.me and A.drop and A.masterCopy(A.drop)) then list=A.queuedVotes() end
    if not list or #list~=#queued then return false,stale end
    for i,d in ipairs(list) do if d~=queued[i] then return false,stale end end
    if S.matches(queued) then return false,L["Replies already requested."] end
    local s=newSheet(A.me,wire.revision())
    if not s then return false,L["Wait for the group roster."] end
    s.bags,s.sweep,s.scope,s.loot=not not bags,sweep,A.splitScope(),A.db.loot
    s.copies,s.answers,s.count={},{},0
    if bags then table.sort(list,function(a,b) return a.id<b.id end)
    else table.sort(list,function(a,b) return a.slot<b.slot end) end
    for i,d in ipairs(list) do
        local slot=bags and i or d.slot
        if not int(slot,999) or not int(d.item,2147483647) or not int(d.quality,4,0)
            or s.copies[d] or d.award or d==A.drop or d.splitScope~=s.scope then
            return false,L["Check the selected copies and raid group."]
        end
        local check={host=A.me}
        if not bags then
            A.scanCandidates(check,d)
            if not check.eligible then return false,L("Check who can get the item in slot {1}.",slot) end
        end
        local mask=0
        for j,name in ipairs(s.names) do
            if bags or check.eligible[name] then mask=mask+2^(j-1) end
        end
        local row={drop=d,id=d.id,item=d.item,quality=d.quality,slot=slot,link=d.link,guid=d.guid,mask=mask,index=i}
        row.blocked=not eligible(row,s.seats[A.me])
        s.rows[i],s.copies[d]=row,row
    end
    active=s
    if not publish(s) then S.cancel() return false,L["Check the group before requesting replies."] end
    changed()
    return true,L("Replies requested for {1} {1|copy.|copies.}",#list)
end
-- Later snapshots only retire rows. Keep unsent changes and in-flight
-- receipts for other copies even if a vote opens during submission.
function S.receive(rev,raw)
    if rev<=lastRev then return true end
    if A.host() or not A.liveController(A.controller) then return false end
    if raw=="X" then
        lastRev,active=rev,nil
        changed()
        return true
    end
    local id,kind,data=raw:match("^(%d+)|([BM])|(.+)$")
    id=tonumber(id)
    if not int(id,rev) then return false end
    local s=newSheet(A.controller,id)
    if not s then return false end
    s.bags=kind=="B"
    local old=active and active.rev==id and active
    if old and (old.key~=s.key or old.bags~=s.bags) then return false end
    local prior=0
    for part in (data.."|"):gmatch("([^|]*)|") do
        local item,slot,quality,mask=part:match("^(%d+),(%d+),(%d),([0-9x]+)$")
        item,slot,quality=tonumber(item),tonumber(slot),tonumber(quality)
        local closed=mask=="x"
        mask=tonumber(mask)
        local i=#s.rows+1
        if i>40 or not int(item,2147483647) or not int(slot,999,prior+1) or not int(quality,4,0)
            or (not closed and not int(mask,2^#s.names-1)) or (s.bags and slot~=i) then return false end
        prior=slot
        local row={item=item,slot=slot,quality=quality,mask=mask,closed=closed,index=i}
        row.blocked=not eligible(row,s.seats[A.me])
        if old then
            local prev=old.rows[i]
            if not prev or prev.slot~=slot or prev.item~=item or prev.quality~=quality
                or not closed and (prev.closed or prev.mask~=mask) then return false end
        end
        s.rows[i]=row
    end
    if #s.rows==0 or old and #s.rows~=#old.rows then return false end
    if old then
        for i,row in ipairs(s.rows) do
            if row.closed then old.rows[i].blocked,old.rows[i].closed=true,true end
        end
    else active,hinted=s,{} end
    lastRev=rev
    changed(not old)
    return true
end
function S.choose(s,index,value)
    if not s or s~=active or not S.live(s.rev) then return false,stale end
    local row=s.rows[index]
    if not row or row.blocked or not codes[value] then return false,stale end
    if row.choice==value then row.choice=nil else row.choice=value end
    row.note,row.edited=nil,true
    s.state=N"Draft"
    changed()
    return true
end
-- Lua 5.1 has no utf8 library. Reject incomplete sequences, overlong forms,
-- surrogates, out-of-range code points and control characters before A.clean.
local function cleanNote(note)
    if type(note)~="string" or #note>96 or note:find("[%c|]") then return end
    local i=1
    while i<=#note do
        local a,b,c=note:byte(i,i+2)
        if a<128 then i=i+1
        else
            if a<194 or a>244 or not b or (a==194 and b<160)
                or (a==224 and b<160) or (a==237 and b>=160)
                or (a==240 and b<144) or (a==244 and b>=144)
                or (a==226 and b==128 and (c==168 or c==169)) then return end
            local last=i+(a<224 and 1 or a<240 and 2 or 3)
            for j=i+1,last do
                local byte=note:byte(j)
                if not byte or byte<128 or byte>191 then return end
            end
            i=last+1
        end
    end
    return A.clean(note,96)
end
function S.setNote(s,index,note,expectedChoice,expectedNote)
    if not s or s~=active or not S.live(s.rev) then return false,stale end
    local row=s.rows[index]
    if not row or row.blocked or not codes[row.choice] or row.choice=="Pass"
        or row.choice~=expectedChoice or (row.note or "")~=expectedNote then return false,stale end
    note=cleanNote(note)
    if not note then return false,L["Use one line of up to 96 bytes without pipes or control characters."] end
    if note==(row.note or "") then return true end
    row.note,row.edited=note~="" and note or nil,true
    s.state=N"Draft"
    changed()
    return true,note=="" and L["Note cleared."] or L["Note added to your draft."]
end
function S.passRemaining(s)
    if not s or s~=active or not S.live(s.rev) or s.state=="Sending" then return false,stale end
    local n=0
    for _,row in ipairs(s.rows) do
        if not row.blocked and not row.choice then
            row.choice,row.note,row.edited="Pass",nil,true
            n=n+1
        end
    end
    if n==0 then return false,L["No open blanks."] end
    s.state=N"Draft"
    changed()
    return true,L("Pass added to {1}. Review and send your replies.",n)
end
local function hasAnswer(s,choices)
    for i,row in ipairs(s.rows) do
        if not row.closed and choices:byte(i)~=48 then return true end
    end
    return false
end
-- The original choice digits stand alone unless at least one note follows.
-- Each suffix entry has a two-digit row and two-digit byte length, so text
-- may itself contain digits, colons or '~'. Validate the whole reply first.
local function decode(s,seat,payload)
    if type(payload)~="string" or #payload<#s.rows or #payload>4100 then return end
    local choices=payload:sub(1,#s.rows)
    if choices:find("[^0-4]") then return end
    for i,row in ipairs(s.rows) do
        if not row.closed and not eligible(row,seat) and choices:byte(i)~=48 then return end
    end
    if #payload==#choices then return choices end
    local pos=#choices+2
    if payload:sub(pos-1,pos-1)~="~" or pos>#payload then return end
    local notes,prior={},0
    while pos<=#payload do
        local index,len=payload:sub(pos,pos+3):match("^(%d%d)(%d%d)$")
        index,len=tonumber(index),tonumber(len)
        if not index or index<=prior or index>#choices or len<1 or len>96
            or not choices:sub(index,index):match("[1-3]") then return end
        pos=pos+4
        local note=payload:sub(pos,pos+len-1)
        if #note~=len or cleanNote(note)~=note then return end
        notes[index],prior,pos=note,index,pos+len
    end
    return choices,notes
end
function S.accept(sender,rev,seq,payload)
    if not S.live(rev) or not A.liveHost() or not A.liveMember(sender)
        or not int(seq,9999999999999) then return false end
    local s=active
    local seat=s.seats[sender]
    if not seat then return false end
    local prev=s.answers[seat]
    if prev and seq<=prev.seq then return prev.seq==seq and prev.payload==payload end
    local choices,notes=decode(s,seat,payload)
    if not choices then return false end
    local answered=hasAnswer(s,choices)
    if answered and not (prev and prev.answered) then s.count=s.count+1 end
    if not answered and prev and prev.answered then s.count=s.count-1 end
    s.answers[seat]={choices=choices,notes=notes,payload=payload,seq=seq,answered=answered}
    if sender~=A.me then changed() end
    return true
end
-- Recovery is private to the verified sender. Never return another player's
-- entry from the client-side view or materialize an entire response table.
function S.own(sender,rev)
    local s=active
    if not s or not s.answers or not S.live(rev or s.rev) or not A.liveHost() or not A.liveMember(sender) then return end
    local response=s.answers[s.seats[sender]]
    if response then return response.seq,response.payload,s.rev end
end
function S.restore(rev,seq,payload)
    local s=active
    if not s or s.host==A.me or not S.live(rev) or not int(seq,9999999999999)
        or (s.restored and s.restored>=seq) then return end
    local choices,notes=decode(s,s.seats[A.me],payload)
    if not choices then return end
    -- A reconnect can start with an older SavedVariables revision. A late
    -- snapshot cannot replace an explicit local submit or a locally edited row.
    -- Keep this floor scoped to this request. A peer can never move the
    -- persistent revision counter used by assignments or future raids.
    s.floor=math.max(s.floor or 0,seq)
    if s.seq then return end
    remember(s,notes)
    local draft=false
    for i,row in ipairs(s.rows) do
        if not row.blocked then
            if row.edited then draft=true
            else row.choice,row.note=values[choices:byte(i)-48],notes and notes[i] end
        end
    end
    s.restored,s.confirmed,s.submitted=seq,choices,true
    if notes then s.noteCapable=true end
    s.state=draft and N"Draft" or N"Sent"
    changed()
    return true
end
-- Count only replies on still-open, eligible copies. Build the player list
-- on demand for the selected item, avoiding 1,600 player tables per refresh.
function S.review(s,index)
    if not s or s~=active or not s.answers or not A.liveHost() or not S.live(s.rev) then return end
    local result={}
    for i,row in ipairs(s.rows) do
        if not row.closed then
            local counts={index=i,slot=row.slot,item=row.item,quality=row.quality,MS=0,OS=0,BIS=0,Pass=0,
                waiting=0,eligible=0,players=index==i and {} or nil}
            for seat,name in ipairs(s.names) do
                local ok=eligible(row,seat)
                local choice,note
                if ok then
                    local answer=s.answers[seat]
                    choice=answer and values[answer.choices:byte(i)-48]
                    note=answer and answer.notes and answer.notes[i]
                    local field=choice or "waiting"
                    counts.eligible=counts.eligible+1
                    counts[field]=counts[field]+1
                end
                if counts.players then
                    counts.players[seat]={name=name,blocked=not ok,choice=choice,note=note,online=not A.unavailable(name)}
                end
            end
            result[#result+1]=counts
        end
    end
    return result
end
local function missing(s,seat,choices)
    for i,row in ipairs(s.rows) do
        if eligible(row,seat) and (not choices or choices:byte(i)==48) then return true end
    end
end
local nextReminder=0
function S.reminderBlock(s)
    if not s or s~=active or not s.answers or not A.liveHost() or not S.live(s.rev) then return stale end
    if s.reminded then return L["Already reminded this group for this request."] end
    if GetTime()<nextReminder then return L["Wait before sending another reminder."],nextReminder-GetTime() end
    for seat,name in ipairs(s.names) do
        local answer=s.answers[seat]
        if name~=A.me and missing(s,seat,answer and answer.choices) and not A.unavailable(name) then return end
    end
    return L["No other online players have missing replies."]
end
function S.remind(s)
    local block=S.reminderBlock(s)
    if block then return false,block end
    if not wire.remind(s.rev) then return false,stale end
    s.reminded=true
    nextReminder=GetTime()+15
    return true,L["Reply reminder queued for players with unanswered items."]
end
function S.prompt(rev)
    local s=active
    if not s or s.host==A.me or s.reminded or not S.live(rev) then return end
    s.reminded=true
    if GetTime()<nextReminder or s.state=="Sending" or not missing(s,s.seats[A.me],s.confirmed) then return end
    nextReminder=GetTime()+15
    A.notice(L["Reply reminder"].."    "..L["Open /oxr loot to finish your replies."],nil,nil,nil,s)
end
local function waiting(s,seq)
    return s==active and s.seq==seq and s.state=="Sending" and S.live(s.rev)
end
function S.submit(s)
    if not s or s~=active or not S.live(s.rev) or s.state=="Sending" then return false,stale end
    local entries,notes,suffix={},{},{}
    for i,row in ipairs(s.rows) do
        local code=not row.blocked and codes[row.choice] or 0
        entries[i]=code
        if code>=1 and code<=3 and row.note then
            if row.note=="" or cleanNote(row.note)~=row.note then return false,L("Check your note for copy {1}.",i) end
            notes[i]=row.note
            suffix[#suffix+1]=string.format("%02d%02d",i,#row.note)..row.note
        end
    end
    local choices=table.concat(entries)
    if not s.submitted and not choices:find("[1-4]") then return false,L["Select a reply first."] end
    local payload=#suffix>0 and choices.."~"..table.concat(suffix) or choices
    local seq=math.max(wire.revision(),(s.floor or 0)+1,(s.seq or 0)+1)
    s.state,s.seq,s.submitted=N"Sending",seq,true
    s.submission,s.submittedNotes=choices,#suffix>0
    if s.host==A.me then
        if not S.accept(A.me,s.rev,seq,payload) then s.state=N"Retry" return false,stale end
        s.state,s.confirmed=N"Sent",choices
    else
        if not wire.submit(s.rev,seq,payload,function() return waiting(s,seq) end) then
            s.state=N"Retry"
            return false,stale
        end
        remember(s,notes)
    end
    changed()
    return true
end
function S.receipt(rev,seq)
    if active and active.rev==rev and active.seq==seq and active.state~="Draft" and S.live(rev) then
        active.state,active.confirmed=N"Sent",active.submission
        if active.submittedNotes then active.noteCapable=true end
        changed()
    end
end
function S.timeout(rev,seq)
    if active and active.rev==rev and active.seq==seq and active.state=="Sending" then
        active.state=N"Retry"
        changed()
    end
end
-- Opening consumes a row once. A later reply (or a second ballot for
-- the same drop) can never change this decision through the sheet.
function S.retire(d,r,heldSlot)
    local s=active
    local row=s and s.copies and s.copies[d]
    if not row or row.closed then return end
    if not S.live(s.rev) then S.cancel() return end
    -- Manual opening can still allow keeping a bound copy. Do not carry
    -- anyone's answers into a vote if the copy can no longer be shared.
    if r and s.bags and (not heldSlot or InCombatLockdown() or select(2,A.tradeWindow(heldSlot))
        or A.bagGUID(heldSlot.bag,heldSlot.slot)~=row.guid) then r=nil end
    if r and d.id==row.id and d.item==row.item and d.link==row.link and d.quality==row.quality
        and d.guid==row.guid and d.splitScope==s.scope and (s.bags and d.source=="Bag"
            or not s.bags and d.source=="Master" and row.slot==d.slot) then
        for seat,response in pairs(s.answers) do
            local name=s.names[seat]
            local choice=values[response.choices:byte(row.index)-48]
            if choice and eligible(row,seat) and A.liveMember(name) and (s.bags or r.eligible and r.eligible[name]) then
                r.replies[name]=choice
                if response.notes then r.notes[name]=response.notes[row.index] end
            end
        end
    end
    row.closed,row.blocked=true,true
    for _,response in pairs(s.answers) do
        if response.answered and not hasAnswer(s,response.choices) then
            response.answered=false
            s.count=s.count-1
        end
    end
    publish(s)
    if active then changed() end
end
function S.clear(bags)
    if active and active.copies and active.bags==bags then S.cancel() end
end
