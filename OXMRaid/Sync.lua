local _, A = ...
local L=A.L
local N=A.N
local UnitGUID,UnitIsGroupLeader,UnitIsGroupAssistant=A.safe.UnitGUID,A.safe.UnitIsGroupLeader,A.safe.UnitIsGroupAssistant
-- Older peers would broadcast their submissions even in a restricted round.
A.prefix="OXMRaid4"
local submitted={}
local own,returningUntil
local resend
local queues,incoming,last,cooldown,pending={},{},{},{},{}
local sending,scheduled,session,round=false,false,0,nil
local previousUnits,wanted,challenge,witness,rosterKey,push
local previousPlan,receivedRaw,editBuffer
local group
-- Keep retired reply sequence numbers only for the lifetime of their round.
-- Dropping visible votes and notes on departure must not admit stale retries.
local departed=setmetatable({},{__mode="k"})
local retired={plan={},round={},ledger={},sheet={}}
local ledger,scope,expires
local shareable=setmetatable({},{__mode="k"})
local chunk,maxParts=195,500
local minInterval,retryInterval=.16,2.5
local order={"reply","vote","note","ack","check","ready","handover","hello","needround","round","fixround","seenround","remind"}
-- At most one coalesced receipt per seat, behind live snapshots.
for i=1,40 do order[#order+1]="confirm"..i end
for _,k in ipairs({"sheetreply","sheet","sheetseen","sheetneed","sheetrecover","sheetremind"}) do order[#order+1]=k end
for i=1,40 do order[#order+1]="sheetok"..i end
order[#order+1]="ownask"
for i=1,40 do order[#order+1]="own"..i end
for i=1,40 do order[#order+1]="sheetown"..i end
order[#order+1]="askmine"
for i=1,40 do order[#order+1]="mine"..i end
order[#order+1]="owedok"
for i=1,40 do order[#order+1]="owed"..i end
order[#order+1]="review"
for i=1,40 do order[#order+1]="reviewed"..i end
for _,k in ipairs({"audit","leaderReport","hostReport","rulesReport","needplan","fixplan","plan","seenplan","pin","needledger","fixledger","ledger","seenledger"}) do order[#order+1]=k end
local function channel()
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
end
local function after(delay,fn)
    local epoch=session
    C_Timer.After(delay,function() if epoch==session then fn() end end)
end
local function allowed(key,delay)
    local now=GetTime()
    if now<(cooldown[key] or 0) then return false end
    cooldown[key]=now+delay
    return true
end
local function revision()
    A.db.revision=math.max((A.db.revision or 0)+1,GetServerTime()*1000)
    return A.db.revision
end
local function current(kind)
    if kind=="plan" then
        if A.me==A.leader then return A.shared end
    elseif kind=="ledger" then
        if A.host() then return ledger end
    elseif A.host() then return round end
end
-- Exact membership for outgoing consent, including changes before roster
-- events. The compact wire fingerprint only detects stale group snapshots.
-- Live loot authority is always checked separately.
local function membership(includeRoles,ordered)
    local ch=channel()
    if not ch or A.demo or not A.units[A.controller] or not A.units[A.leader] then return end
    local ids,seen={},{}
    for name,u in pairs(A.units) do
        local id=UnitGUID(u)
        if not id or seen[id] or A.unitName(u)~=name or (not not UnitIsGroupLeader(u))~=(name==A.leader) then return end
        seen[id]=true
        if ordered then ordered[id]=name end
        if includeRoles then
            ids[#ids+1]=id..":"..name..(UnitIsGroupAssistant(u) and ":A" or ":M")
        else ids[#ids+1]=id end
    end
    if #ids<2 or #ids~=GetNumGroupMembers() or not seen[A.guid] then return end
    table.sort(ids)
    if ordered then
        for i,id in ipairs(ids) do ordered[i]=ordered[id] end
    end
    return table.concat({ch,UnitGUID(A.units[A.leader]),UnitGUID(A.units[A.controller]),A.master and "M" or "G",table.concat(ids,"|")},"|")
end
function A.councilRoster()
    if A.liveHost() and not A.demo then return membership(true) end
end
local function fingerprint(key)
    local v=1
    for i=1,#key do v=(v*131+key:byte(i))%2147483647 end
    return v
end
local function clearLedger()
    local q=incoming.ledger
    local source=last.ledgerSender or (q and q.sender)
    if source then
        retired.ledger[source]=math.max(retired.ledger[source] or 0,last.ledger or 0,q and q.rev or 0)
    end
    ledger,scope,A.raidAwards,expires=nil,nil,nil,nil
    last.ledger,last.ledgerSender,incoming.ledger=nil,nil,nil
    queues.ledger,queues.needledger,queues.fixledger,queues.seenledger=nil,nil,nil,nil
end
local signal,monitor,send,prepareLedger
-- The game charges sends to the client, not to the current loot controller.
-- Resetting a session cancels its timer but must not restore its budget.
local nextSend=0
local function probe(kind,q,retry)
    if current(kind)~=q or not q.n then return end
    if kind=="ledger" and retry then return signal("seenledger",retry,q) end
    local roster=""
    if kind=="plan" then
        local missing={}
        for n,unit in pairs(A.units) do
            if not A.acks[n] then missing[#missing+1]=unit:match("^raid(%d+)$") or "all" end
        end
        if #missing==0 then return end
        if queues.seenplan and queues.seenplan.frames then return end
        if type(retry)=="table" then
            if not queues.plan and not queues.fixplan then
                return send("seenplan",{snapshot=q,i=1,frames=retry})
            end
            return
        end
        if retry then return signal("seenplan",retry,q) end
        if IsInRaid() then roster=":"..table.concat(missing,",") end
    end
    -- A tiny independent revision beacon detects even total loss of a short
    -- update. Repair traffic requests only missing indexes of this snapshot.
    return signal("seen"..kind,"seen:"..kind..":"..q.rev..":"..q.n..roster,q)
end

local function peerIds()
    local members={}
    for name,unit in pairs(A.units) do
        if name~=A.me then members[name]=UnitGUID(unit) end
    end
    return members
end
local function overlaps(q)
    if not q or q.channel~=channel() then return false end
    for name,id in pairs(q.members) do
        local unit=A.units[name]
        if unit and UnitGUID(unit)==id then return true end
    end
    return false
end
local function detach()
    -- Same officer can lead two different groups. Never carry a queue or
    -- an open decision over the boundary. Local delivery evidence remains
    -- owned by Game.lua, including a handoff awaiting LOOT_SLOT_CLEARED.
    A.resetSync(false)
    A.sweepImport=nil
    if A.sweep then
        A.sweep.invalid=true
        if A.sweep.recheck then A.sweep.recheck={} end
    end
    A.finishRoll("Interrupted")
    A.active,A.drop,A.choice=nil,nil,nil
    group=nil
    A.invalidate()
end

-- Keep all OXM sends in a single paced lane. Large maps yield to user inputs,
-- relays and council state. Do not advance on throttle, API rejection or error.
local function planLeader(sender)
    local unit=A.units[sender]
    return sender==A.leader and unit and UnitIsGroupLeader(unit) and A.liveMember(sender)
end
local function auditor(sender)
    return planLeader(sender) or A.liveController(sender)
end
local function validAudit(job)
    return GetTime()<job.expires and auditor(job.target or A.me)
        and (not job.rulesRev or (job.rulesRev==last.round and not A.active and A.liveController(job.target)))
        and A.liveController(A.controller) and job.roster==membership(true)
end
local function validTarget(job)
    local r=A.active
    local u=A.units[job.target]
    return r and r.private and u and job.guid and UnitGUID(u)==job.guid
        and A.unitName(u)==job.target and A.liveController(r.host)
        and (job.confirm and r.host==A.me or not job.confirm and job.target==r.host)
end
-- A paused send may outlive its retry timer or a temporary demotion.
-- Retire the submission too, so no timer can recreate the stale job.
local function cancelAction(verb)
    submitted[verb],pending[verb],queues[verb]=nil,nil,nil
end
-- Sequence floors only cover actions the host received. A demotion
-- invalidates even unseen ballots without cancelling replies or notes.
local function voteId(r,name)
    local key=r.voteKeys and r.voteKeys[name]
    return key and (r.id.."-v"..key) or r.id
end
-- An abstention uses the same seat, sequence and receipt as a candidate
-- vote but has no target to resolve or bind to a character GUID.
local function validBallot(r,voter,value)
    if value=="!" then return r.canAbstain==true and A.canVote(r,voter) end
    return A.canVote(r,voter,value)
end
local function validAction(verb)
    local data,r=submitted[verb],A.active
    if not data or not r or r.id~=data.id or r.call or not A.liveController(r.host)
        or not data.hostGuid or UnitGUID(A.units[r.host])~=data.hostGuid then return false end
    if verb~="vote" then return true end
    if data.voteId~=voteId(r,A.me) then return false end
    if data.value=="~" then return r.canUndo==true and A.canVote(r,A.me) end
    if data.value=="!" then return validBallot(r,A.me,data.value) end
    local u=A.units[data.value]
    return u and data.candidateGuid and UnitGUID(u)==data.candidateGuid
        and A.unitName(u)==data.value and A.canVote(r,A.me,data.value)
end
function A.pendingVote()
    if pending.vote and validAction("vote") then return submitted.vote.value end
end
-- No names or turnout on the wire, even for public voting. Only the host
-- can check the whole council. Each recipient checks just their own seat.
local function reminderIssue(r)
    if not r or A.active~=r or r.host~=A.me or not A.liveHost() or r.call or A.pending
        or (r.gameRoll and not A.group.match(r)) then return L["Check the master looter and the item."] end
    if A.waitForMyVote(r) then return L["Vote to reveal waiting voters."] end
    for who in pairs(A.officers) do
        if who~=A.me and A.awaitingVote(r,who) then return end
    end
    return L["No other online voters are waiting."]
end
local reminderDelay=15
function A.reminderBlock(r)
    local issue=reminderIssue(r)
    if issue then return issue end
    if r.reminded then return L["Already requested votes this round."] end
    local wait=(cooldown.remind or 0)-GetTime()
    if wait>0 then return L("Wait {1}s before another reminder.",math.ceil(wait)) end
end
function A.remindVoters(r)
    local issue=A.reminderBlock(r)
    if issue then return false,issue end
    if A.demo then
        r.reminded=true
        return true,L["Practice only. No reminder sent."]
    end
    if not group or not overlaps(group) then return false,L["Check the group before requesting votes."] end
    r.reminded=true
    cooldown.remind=GetTime()+reminderDelay
    send("remind",{msg="remind:"..r.id,id=r.id,reminder=r,expires=GetTime()+8})
    return true,L["Vote reminder queued for waiting OXM voters."]
end
-- An offline whisper target can delay several kinds of private replies.
-- Keep the deadline per recipient so replacing a queued job cannot bypass it.
local offlineUntil,wake={},nil
local function pace(msg)
    local delay=math.max(minInterval,(#msg+#A.prefix+40)/800)
    nextSend=GetTime()+delay
    return delay
end
local function pump()
    sending,wake=false,nil
    local ch=channel()
    if group and not overlaps(group) then detach() return end
    if A.demo or not ch then queues={} return end
    local now,earliest=GetTime()
    local wait=nextSend-now
    if wait>0 then sending=true after(wait,pump) return end
    for name,deadline in pairs(offlineUntil) do
        if deadline<=now then offlineUntil[name]=nil end
    end
    for _,key in ipairs(order) do
        local job=queues[key]
        local retry=job and job.target and offlineUntil[job.target]
        if retry then
            if not earliest or retry<earliest then earliest=retry end
        elseif job then
            local q=job.snapshot
            if q and q.kind=="ledger" and (not A.liveHost() or not scope or scope~=membership()) then
                clearLedger()
                A.syncChanged("ledger",true)
            elseif job.personal and not A.personal.valid(job) then
                queues[key]=nil
            elseif job.audit and not validAudit(job) then
                queues[key]=nil
            elseif job.reminder and (GetTime()>=job.expires or A.active~=job.reminder or A.active.id~=job.id or reminderIssue(job.reminder)) then
                queues[key]=nil
            elseif job.reminder and (not round or round.id~=job.id) then
                -- A.publish wakes the lane with the opening snapshot. Don't
                -- let an immediate click overtake it on a quiet channel.
                if not scheduled then queues[key]=nil end
            elseif job.action and not validAction(key) then
                cancelAction(key)
            elseif q and q.kind=="plan" and (not overlaps(q) or not UnitIsGroupLeader("player")
                or (q.resumed and q.resumed~=rosterKey())) then A.stopSharing()
            elseif (q and (current(q.kind)~=q or (q.kind=="round" and not A.liveHost())))
                or (job.id and (not A.active or A.active.id~=job.id))
                or (job.review and not job.review())
                or (job.sheet and not job.sheet())
                or (job.valid and not job.valid())
                or (job.target and not job.valid and not job.audit and not job.personal and not job.review and not job.sheet and not validTarget(job))
                or (job.own and not job.own(job)) then
                queues[key]=nil
            else
                sending=true
                if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
                    after(1,pump)
                    return
                end
                if key=="ledger" and not q.n then
                    prepareLedger(q)
                    job.msg=q.append
                end
                local i=job.fix and job.fix[job.i] or job.i
                local msg=job.msg or (job.frames and job.frames[i])
                if not msg then
                    msg=q.kind..":"..q.rev..":"..i..":"..q.n..":"..q.data:sub((i-1)*chunk+1,i*chunk)
                    if q.kind=="plan" and i==1 then msg=msg..":"..q.proof end
                end
                local ok,result=pcall(C_ChatInfo.SendAddonMessage,A.prefix,msg,job.target and "WHISPER" or ch,job.target)
                local codes=Enum and Enum.SendAddonMessageResult
                if not ok or not (result==nil or result==true or result==(codes and codes.Success or 0)) then
                    -- Only TargetOffline identifies a specific unreachable
                    -- recipient. Legacy false, exceptions, throttle and
                    -- lockdown still back off the entire sender.
                    local offline=ok and job.target and codes and codes.TargetOffline and result==codes.TargetOffline
                    -- The game lets one addon send about ten messages at once and
                    -- then one a second. That is waiting, not a failure: a vote
                    -- behind a long plan must never be given up for it.
                    if ok and codes and result~=nil and result~=false and (result==codes.AddonMessageThrottle or result==codes.ChannelThrottle) then
                        after(1.05,pump)
                        return
                    end
                    job.failed=(job.failed or 0)+1
                    if job.failed>=5 then
                        queues[key]=nil
                        if not (offline and job.quiet) then A.notice(offline and L["Player offline. Addon whisper not sent."]
                            or L["Addon messages unavailable. Use /oxr sync when chat resumes."]) end
                    end
                    local delay=math.min(3,.45*job.failed)
                    if offline then
                        offlineUntil[job.target]=GetTime()+delay
                        after(pace(msg),pump)
                    else
                        after(delay,pump)
                    end
                    return
                end
                job.failed=nil
                if job.msg or job.i>=(job.frames and #job.frames or job.fix and #job.fix or q.n) then
                    queues[key]=nil
                    if job.done then job.done()
                    elseif key=="ledger" and job.msg then
                        after(1,function() probe(key,q,q.append) end)
                        after(4,function() probe(key,q) end)
                        after(11,function() probe(key,q) end)
                    elseif (job.quick or (not job.msg and not job.frames)) and not job.fix then
                        q.resumed=nil
                        if job.quick then
                            -- One lost edit should not cost another entire map.
                            local retry=job.msg or job.frames
                            after(1,function() probe(key,q,retry) end)
                            after(job.frames and 3 or 2,function() probe(key,q) end)
                        end
                        after(4,function() probe(key,q) end)
                        after(11,function() probe(key,q) end)
                    end
                else job.i=job.i+1 end
                after(pace(msg),pump)
                return
            end
        end
    end
    if earliest then
        -- No ready jobs. A fresh send may interrupt this wait. Its pump
        -- invalidates the old callback so it cannot start a second sender.
        local timer={at=earliest}
        wake=timer
        after(earliest-now,function() if wake==timer then pump() end end)
    end
end
send=function(k,job)
    if A.demo or not channel() then return false end
    queues[k]=job
    if not sending then
        local retry=job.target and offlineUntil[job.target]
        if not wake or not retry or retry<wake.at then pump() end
    end
    return true
end
A.personal.revision,A.personal.send=revision,send
A.personal.membership=function() return membership(true) end
A.wire={revision=revision,send=send,hash=fingerprint}
signal=function(k,msg,q,id)
    if #msg+#A.prefix+1>255 then return false end
    return send(k,{msg=msg,snapshot=q,id=id})
end

-- Group traffic describes the sheet or prompts a local check, never answers.
-- Replies use a stable ID. Each published view gets a new revision.
-- The GUID-only order is identical across realms and party slot layouts.
local readSheet,resetSheet,sheetBeacon
do
    local wire={revision=revision,roster=function(names) return membership(false,names) end}
    A.sheetWire=wire
    local published,submission,early
    local limit=1800
    local partial,sweeping={},false
    local noteLimit,noteChunk=4100,150
    local encodedLimit=math.ceil(noteLimit*4/3)
    local function stamp(n)
        return type(n)=="number" and n>=1 and n<=9999999999999 and n%1==0
    end
    local function choices(s)
        return type(s)=="string" and #s<=40 and s:match("^[0-4]+$")
    end
    local function packed(s)
        if type(s)~="string" or #s>noteLimit then return false end
        local start=s:match("^[0-4]+~()")
        return start and start<=42 and start<=#s
    end
    -- Keep digit-only answers compatible. Encode once, without compression:
    -- the receive bound applies before decoding and there is no inflate step.
    local function answerFrames(rev,seq,values,guid)
        local key=rev..":"..(guid and guid..":" or "")..seq..":"
        local frames={}
        if choices(values) then
            frames[1]=(guid and "sheetown:" or "sheetreply:")..key..values
        elseif packed(values) then
            local encoded=A.zip:EncodeForPrint(values)
            local n,hash=math.ceil(#encoded/noteChunk),A.zip:Adler32(values)
            local head=(guid and "sheetrestore:" or "sheetnotes:")..key
            for i=1,n do
                frames[i]=head..i..":"..n..":"..hash..":"..encoded:sub((i-1)*noteChunk+1,i*noteChunk)
            end
        else return end
        for _,frame in ipairs(frames) do
            if #frame+#A.prefix+1>255 then return end
        end
        return frames
    end
    local function live(q)
        return A.liveController(q.host) and q.roster==membership() and (not q.valid or q.valid())
    end
    resetSheet=function()
        published,submission,early=nil,nil,nil
        partial,sweeping={},false
        if A.sheets then A.sheets.reset() end
    end
    -- Only a restore needs explicit repair. A submitting member already
    -- retries the whole answer until acknowledged. A single timer covers
    -- all incomplete transfers, including a flood of superseded sequences.
    local function sweep()
        local now=GetTime()
        if early and now>=early.expires then early=nil end
        for sender,p in pairs(partial) do
            if now>=p.expires then partial[sender]=nil
            elseif p.recover and now>=p.recover and p.retries<2 and A.sheets.live(p.rev) then
                p.retries,p.recover=p.retries+1,now+16
                send("sheetrecover",{target=sender,msg="sheetrecover:"..p.rev..":"..p.seq..":"..p.hash,sheet=function()
                    return partial[sender]==p and GetTime()<p.expires and A.liveController(sender)
                        and UnitGUID(A.units[sender])==p.guid and membership()==p.roster and A.sheets.live(p.rev)
                end})
            end
        end
        if early or next(partial) then after(3,sweep) else sweeping=false end
    end
    local function expireLater()
        if not sweeping then sweeping=true after(3,sweep) end
    end
    -- One bounded assembly per verified member. Never mix revisions,
    -- speakers, rosters, sequences or conflicting copies of a transfer.
    local function assemble(sender,rev,seq,data,roster,restore)
        local i,n,hash,piece=data:match("^(%d+):(%d+):(%d+):([%w%(%)]+)$")
        i,n,hash=tonumber(i),tonumber(n),tonumber(hash)
        if not i or i<1 or i>n or n>math.ceil(encodedLimit/noteChunk) or hash>4294967295
            or #piece>noteChunk or (i<n and #piece~=noteChunk)
            or (i-1)*noteChunk+#piece>encodedLimit then return end
        local now,guid=GetTime(),UnitGUID(A.units[sender])
        local p=partial[sender]
        if not p or now>=p.expires or p.roster~=roster or p.guid~=guid or rev>p.rev
            or rev==p.rev and seq>p.seq then
            p={rev=rev,seq=seq,n=n,hash=hash,guid=guid,roster=roster,parts={},got=0,retries=0,expires=now+75}
            partial[sender]=p
            expireLater()
        end
        if p.rev~=rev or p.seq~=seq or p.hash~=hash or p.n~=n or not p.parts or p.parts[i] then return end
        p.parts[i],p.got=piece,p.got+1
        if restore then p.recover=now+3 end
        if p.got<n then return end
        local encoded=table.concat(p.parts)
        local values=A.zip:DecodeForPrint(encoded)
        if packed(values) and A.zip:Adler32(values)==hash and A.zip:EncodeForPrint(values)==encoded then
            -- A full resend can fill the last gap with its first frame.
            -- Ignore the remaining restore frames or we'd request it again.
            -- Submissions, in contrast, must be able to earn a lost receipt.
            if restore then p.parts,p.recover,p.expires=nil,nil,now+75 else partial[sender]=nil end
            return values
        end
        partial[sender]=nil
    end
    -- Broadcast repairs can cover many seats, but only the actual requester
    -- may receive their answers. A row can close while the job is queued, so
    -- check the stable ID and answer again, independent of the public view.
    local function returnSheet(q,sender,repair)
        if q.cancel then return end
        local seq,values,rev=A.sheets.own(sender)
        if not stamp(rev) or not stamp(seq) then return end
        local unit=A.units[sender]
        local seat=unit:match("(%d+)$")
        local guid=UnitGUID(unit)
        -- A repair is a second chance if the hello response was lost.
        local key=repair and "sheetRepair:" or "sheetHello:"
        if not seat or not guid or not allowed(key..sender,repair and 2 or 5) then return end
        local queued=queues["sheetown"..seat]
        if queued and queued.target==sender and queued.sheet() then return end
        local frames=answerFrames(rev,seq,values,guid)
        if not frames then return end
        send("sheetown"..seat,{target=sender,frames=frames,i=1,sheet=function()
            if not A.liveHost() or not A.liveMember(sender) or UnitGUID(A.units[sender])~=guid
                or q.roster~=membership() then return false end
            local currentSeq,currentValues=A.sheets.own(sender,rev)
            return currentSeq==seq and currentValues==values
        end})
    end
    sheetBeacon=function(sender)
        local q=published
        if not q or not q.current() then return end
        if sender then returnSheet(q,sender,false) end
        if queues.sheet or queues.sheetseen then return end
        local wait=(q.nextBeacon or 0)-GetTime()
        if wait<=0 then
            q.nextBeacon=GetTime()+3
            send("sheetseen",{msg="sheetseen:"..q.key,sheet=q.current})
        elseif sender and not q.trailing then
            -- A second seat can reconnect just after the previous hint.
            q.trailing=true
            after(wait,function()
                q.trailing=nil
                if published==q then sheetBeacon() end
            end)
        end
    end
    local function pushSheet(q)
        return send("sheet",{frames=q.frames,i=1,sheet=q.current,done=function()
            -- Start the trailing hint after the last actual send, even
            -- when lockdown or a busy round held up the original frames.
            after(1.5,function() if published==q then sheetBeacon() end end)
            -- A late repair may need the cancellation, but future login
            -- greetings shouldn't perpetually announce an empty sheet.
            if q.cancel and not q.expires then
                q.expires=GetTime()+30
                after(30,function() if published==q then published=nil end end)
            end
        end})
    end
    function wire.broadcast(rev,raw,valid)
        local roster=membership()
        if not roster or not A.liveHost() or not stamp(rev) or (published and rev<=published.rev)
            or type(raw)~="string" or #raw<1 or #raw>limit or raw:find("[^ -~]") or not valid() then return false end
        local q={host=A.me,roster=roster,rev=rev,key=rev..":"..fingerprint(roster),frames={},valid=valid,cancel=raw=="X"}
        q.current=function() return published==q and (not q.expires or GetTime()<q.expires) and live(q) end
        local n=math.ceil(#raw/chunk)
        for i=1,n do
            q.frames[i]="sheet:"..q.key..":"..i..":"..n..":"..raw:sub((i-1)*chunk+1,i*chunk)
        end
        published=q
        return pushSheet(q)
    end
    function wire.remind(rev)
        if not stamp(rev) or not published or published.cancel then return false end
        local roster,expires=published.roster,GetTime()+8
        local function valid()
            return GetTime()<expires and A.liveHost() and roster==membership() and A.sheets.live(rev)
        end
        if not valid() then return false end
        return send("sheetremind",{msg="sheetremind:"..rev,sheet=valid})
    end
    function wire.submit(rev,seq,values,valid)
        local roster=membership()
        if not roster or A.host() or not A.liveController(A.controller) or not valid()
            or not stamp(rev) or not stamp(seq) then return false end
        local frames=answerFrames(rev,seq,values)
        if not frames then return false end
        local q={host=A.controller,roster=roster,rev=rev,seq=seq,valid=valid,guid=UnitGUID(A.units[A.controller])}
        submission=q
        local function currentReply()
            return submission==q and live(q) and UnitGUID(A.units[q.host])==q.guid
        end
        -- Allow a full raid's private receipts to clear the host's send queue.
        local firstRetry=math.max(3,GetNumGroupMembers()*.2+.5)
        local transfer=(#frames-1)*.38 -- upper bound per paced frame, plus the receipt window
        local function attempt(i)
            if submission~=q then return end
            if i>3 then
                submission,queues.sheetreply=nil,nil
                if A.sheets.timeout then A.sheets.timeout(rev,seq) end
                return
            end
            -- Never send through a missing GUID. A transient lookup gap
            -- must not strand the UI by cancelling the timeout as well.
            if currentReply() and not queues.sheetreply then
                send("sheetreply",{target=q.host,frames=frames,i=1,sheet=currentReply})
            end
            after(transfer+({firstRetry,6,10})[i],function() attempt(i+1) end)
        end
        queues.sheetreply=nil
        attempt(1)
        return true
    end
    local function private(sender,verb,rev,data)
        if verb=="own" or verb=="restore" then
            local guid,seq,values=data:match("^([%w%-]+):(%d+):(.+)$")
            seq=tonumber(seq)
            if not stamp(seq) or guid~=A.guid or not A.liveController(sender) then return end
            local current=A.sheets.live(rev)
            if not current and (rev<=(last.sheet or 0) or rev<=(retired.sheet[sender] or 0)) then return end
            local roster=membership()
            if not roster then return end
            if verb=="restore" then
                values=assemble(sender,rev,seq,values,roster,true)
                if not values then return end
            elseif not choices(values) then return end
            if current then
                A.sheets.restore(rev,seq,values)
            elseif not early or rev>early.rev or rev==early.rev and seq>early.seq then
                -- A hello can be answered before the missing group frames.
                -- Hold only one response and never create a sheet from it.
                early={host=sender,roster=roster,rev=rev,seq=seq,values=values,expires=GetTime()+75}
                expireLater()
            end
            return
        end
        if verb=="ok" then
            local q=submission
            if q and sender==q.host and q.rev==rev and data==tostring(q.seq) and live(q)
                and UnitGUID(A.units[sender])==q.guid then
                submission,queues.sheetreply=nil,nil
                A.sheets.receipt(rev,q.seq)
            end
            return
        end
        local q=published
        if not q then return end
        if verb=="need" or verb=="refresh" then
            -- One full resend covers simultaneous requests from many seats.
            if q.key~=rev..":"..data or not q.current() then return end
            if not queues.sheet and allowed("fixsheet",2) then pushSheet(q) end
            if verb=="need" then returnSheet(q,sender,true) end
        elseif verb=="recover" then
            local seq,hash=data:match("^(%d+):(%d+)$")
            if not seq or not q.current() or not allowed("sheetrecover:"..sender,2) then return end
            local stored,values=A.sheets.own(sender,rev)
            if stored==tonumber(seq) and packed(values) and A.zip:Adler32(values)==tonumber(hash) then
                returnSheet(q,sender,true)
            end
        elseif verb=="reply" or verb=="notes" then
            local seq,values=data:match("^(%d+):(.+)$")
            seq=tonumber(seq)
            if not stamp(seq) or not q.current() then return end
            if verb=="notes" then
                if not A.sheets.live(rev) then return end
                values=assemble(sender,rev,seq,values,q.roster,false)
                if not values then return end
            elseif not choices(values) then return end
            if not allowed("sheetreply:"..sender,.12) or not A.sheets.accept(sender,rev,seq,values) then return end
            local unit=A.units[sender]
            local seat,guid=unit:match("(%d+)$"),UnitGUID(unit)
            if seat and guid then
                send("sheetok"..seat,{target=sender,msg="sheetok:"..rev..":"..seq,sheet=function()
                    return A.liveHost() and A.liveMember(sender) and UnitGUID(A.units[sender])==guid
                        and q.roster==membership() and A.sheets.live(rev)
                end})
            end
        end
    end
    local function monitorSheet(q)
        if incoming.sheet~=q then return end
        local wait=q.untilCheck-GetTime()
        if wait>.01 then after(wait,function() monitorSheet(q) end) return end
        if not live(q) or q.retries>=3 then incoming.sheet=nil return end
        q.retries=q.retries+1
        -- A live round can interrupt a public row update. Peers that have
        -- already exchanged notes know the host supports public-only repair.
        local s=A.sheets.current()
        local verb=s and s.noteCapable and s.host==q.host and "sheetrefresh:" or "sheetneed:"
        send("sheetneed",{target=q.host,msg=verb..q.key,sheet=function()
            return incoming.sheet==q and live(q)
        end})
        after(4*q.retries,function() monitorSheet(q) end)
    end
    readSheet=function(sender,msg,whisper)
        if #msg+#A.prefix+1>255 then return end
        if not whisper then
            local id=tonumber(msg:match("^sheetremind:(%d+)$") or "")
            if id then
                if stamp(id) and A.liveController(sender) and A.sheets.live(id) then A.sheets.prompt(id) end
                return
            end
        end
        local verb,rev,data=msg:match("^sheet(%a*):(%d+):(.+)$")
        rev=tonumber(rev)
        if not stamp(rev) then return end
        if whisper then return private(sender,verb,rev,data) end
        if (verb~="" and verb~="seen") or not A.liveController(sender)
            or rev<=(last.sheet or 0) or rev<=(retired.sheet[sender] or 0) then return end
        local q=incoming.sheet
        if q and q.rev>rev then return end
        local hash,i,n,piece=data
        if verb=="" then
            hash,i,n,piece=data:match("^(%d+):(%d+):(%d+):([ -~]+)$")
            i,n=tonumber(i),tonumber(n)
            if not i or i<1 or i>n or n>math.ceil(limit/chunk) or #piece>chunk
                or (i<n and #piece~=chunk) or (i-1)*chunk+#piece>limit then return end
        end
        local roster=membership()
        if not roster or hash~=tostring(fingerprint(roster)) then return end
        if not q or rev>q.rev then
            local jitter=(tonumber(A.units[A.me]:match("%d+$")) or 0)*.03
            q={sender=sender,host=sender,roster=roster,rev=rev,key=rev..":"..hash,parts={},got=0,retries=0,
                untilCheck=GetTime()+1+jitter,jitter=jitter}
            incoming.sheet=q
            after(1+jitter,function() monitorSheet(q) end)
        end
        if not i or q.host~=sender or q.roster~=roster or (q.n and q.n~=n) or q.parts[i] then return end
        q.n,q.parts[i],q.got=n,piece,q.got+1
        q.untilCheck=GetTime()+1+q.jitter
        if q.got<n then return end
        incoming.sheet=nil
        if A.sheets.receive(rev,table.concat(q.parts))~=false then
            last.sheet,last.sheetSender=rev,sender
            if early and early.rev<=rev then
                local reply=early
                early=nil
                if GetTime()<reply.expires and reply.host==sender and reply.roster==roster and A.sheets.live(reply.rev) then
                    A.sheets.restore(reply.rev,reply.seq,reply.values)
                end
            end
        end
    end
end

local function packet(kind,data,rev)
    local raw=A.json.encode(data)
    if #raw>780000 then return end
    -- Large plans repeat keys, slots and shapes. Spend more CPU once on
    -- import-sized snapshots and keep interactive council traffic fast.
    local level=kind=="plan" and #raw>=10000 and 5 or 1
    local s=A.zip:EncodeForPrint(A.zip:CompressZlib(raw,{level=level}))
    if #s>chunk*maxParts then return end
    local n=math.ceil(#s/chunk)
    local cache=kind=="plan" and A.planDelta and n>=A.planDelta.minParts
    return {kind=kind,n=n,data=s,rev=rev or revision(),raw=cache and raw or nil}
end

-- A UI reload must never turn a local import into an automatic broadcast.
-- Save only a one-use continuity ticket for a previously shared plan. The
-- peer side is memory-only and is invalidated on group or leader loss.
rosterKey=function()
    local ch=channel()
    if not ch or not UnitIsGroupLeader("player") or not A.guid or A.me~=A.leader then return end
    local ids,seen={},{}
    for _,unit in pairs(A.units) do
        local id=UnitGUID(unit)
        if not id or seen[id] then return end
        seen[id]=true
        ids[#ids+1]=id
    end
    if not seen[A.guid] or #ids<2 or #ids~=GetNumGroupMembers() then return end
    table.sort(ids)
    return ch.."|"..A.guid.."|"..table.concat(ids,"|")
end
-- A suffix on the normal revision beacon gives current peers one new row.
-- Older peers ignore the suffix and request the same replacement as before.
-- Encode only once this job reaches the front of the paced queue. A burst
-- of deliveries can supersede many revisions while the host is busy.
local reasons={"MS","OS","BIS"}
prepareLedger=function(q)
    local feed=A.raidAwards
    local groupId=fingerprint(scope)
    local full=packet("ledger",{group=groupId,start=feed and feed.start or 0,rows=feed and feed.rows or {}},q.rev)
    q.n,q.data=full.n,full.data
    if not q.base or q.n<2 or not feed or (feed.fullUntil or 0)>GetTime() then return end
    local row=feed.rows[#feed.rows]
    local names={}
    if membership(false,names)~=scope then return end
    local index,reason
    for i,name in ipairs(names) do if name==row.player then index=i break end end
    for i,r in ipairs(reasons) do if r==row.reason then reason=i break end end
    if not index or not reason then return end
    local data=table.concat({q.base,feed.start,groupId,row.seq,row.item,row.at,reason,index},",")
    local msg="seen:ledger:"..q.rev..":"..q.n..":"..data
    if #msg+#A.prefix+1<=255 then q.append=msg end
end
local function publishLedger()
    -- If the previous snapshot was still being sent or repaired, send the
    -- entire new window. Never build a chain from an unsent revision.
    local base=ledger and ledger.n and not queues.ledger and not queues.fixledger and ledger.rev
    ledger={kind="ledger",rev=revision(),base=base}
    queues.fixledger,queues.seenledger=nil,nil
    send("ledger",{snapshot=ledger,i=1})
end
function A.awardAudience()
    if A.liveHost() then return membership() end
end
-- Peer views expire after a host reload or an entirely missed stop.
-- Keep a single timer per receiver and advertise only the revision at idle.
local function heartbeat(feed)
    if A.raidAwards~=feed then return end
    if scope~=A.awardAudience() then clearLedger() A.syncChanged("ledger",true) return end
    if not queues.ledger then probe("ledger",ledger) end
    after(60,function() heartbeat(feed) end)
end
local function expireView(timer)
    if expires~=timer then return end
    local wait=timer.at-GetTime()
    if wait>.01 then after(wait,function() expireView(timer) end) return end
    -- Permit a fresh probe of this exact revision to repair a blackout.
    -- Keep the high-water mark for all earlier revisions.
    local rev=last.ledger
    A.raidAwards,expires=nil,nil
    if rev then last.ledger=rev-1 end
    A.syncChanged("ledger",true)
end
local function renewView()
    if not expires then
        local timer={}
        expires=timer
        after(150,function() expireView(timer) end)
    end
    expires.at=GetTime()+150
end
function A.shareAwards(key,enable)
    if not key or key~=A.awardAudience() then return false,L["Group changed. Check the roster."] end
    clearLedger()
    scope=key
    if enable then
        local feed={start=revision(),rows={},count=0}
        A.raidAwards=feed
        after(60,function() heartbeat(feed) end)
    end
    publishLedger()
    return true
end

-- Public chat is separate from the addon feed. An audience key belongs
-- to one continuous roster, even if a departed player rejoins immediately.
local announcements
local chatDecisions=setmetatable({},{__mode="k"})
local chatAttempts={}
local function chatSender()
    local fn=C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    if type(fn)=="function" then return fn end
end
function A.announcementAudience()
    local members=A.awardAudience()
    if announcements and announcements.members~=members then announcements=nil end
    if not members then return nil end
    if not announcements then announcements={members=members,key={},channel=channel()} end
    return announcements.key,announcements.channel
end
function A.announcementState()
    local key,ch=A.announcementAudience()
    if not key then return false,nil end
    local status=announcements.status
    if not chatSender() then
        status=L["Chat is unavailable on this client."]
        if not announcements.consent then return false,ch,status end
    end
    return announcements.consent~=nil,ch,status,key
end
-- Paint the queue without re-reading all unit GUIDs on every refresh.
-- Roster changes and actual delivery revalidate the full audience.
function A.announcementIndicator()
    if not announcements or not announcements.consent then return L["Winners in chat: off"] end
    if announcements.status or not chatSender() then return L["Check chat message"],true end
    return L["Winners in chat: on"]
end
function A.setAnnouncements(key,enable)
    if not key or key~=A.announcementAudience() or type(enable)~="boolean" then
        return false,L["Group changed. Check the current master looter and roster."]
    end
    if enable and not chatSender() then return false,L["Chat is unavailable on this client."] end
    if enable~=(announcements.consent~=nil) then
        announcements.consent=enable and {} or nil
        announcements.status=nil
    end
    return true,enable and L["Award announcements on for this group."] or L["Award announcements off."]
end
local function currentConsent()
    if announcements and announcements.consent and A.announcementAudience() then
        return announcements.consent
    end
end
local function liveRecipient(award)
    local name,guid=award.player,award.recipientGUID
    return type(name)=="string" and #name<=100 and name:match("^[%a\128-\255][%w\128-\255' %-]*$")
        and type(guid)=="string" and guid~="" and not award.changedIdentity and A.liveMember(name)
        and UnitGUID(A.units[name])==guid
end
local function announceDelivery(ticket,award,item)
    if ticket.consent~=currentConsent() then return end
    -- A.record just appended this exact copy. Require affirmative game
    -- evidence as well as the live recipient, never a manual confirmation.
    local row=A.db.history[#A.db.history]
    local name=ticket.player
    if not row or row.id~=ticket.id or row.item~=item or ticket.item~=item
        or type(item)~="number" or item<1 or item>99999999 or item%1~=0
        or row.player~=name or award.player~=name or award.recipientGUID~=ticket.guid
        or row.response~=ticket.response or award.response~=ticket.response
        or row.manual or award.manual or award.nameOnly or award.partnerChanged or not liveRecipient(award)
        or (row.receipt~=name and row.partner~=name) or (row.receipt and row.receipt~=name)
        or (row.partner and row.partner~=name) then return end
    local sendChat=chatSender()
    if not sendChat or (C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()) then
        return L["Announcement skipped. Chat unavailable."]
    end
    -- No queue or replay. Toggling consent cannot reset the burst limit.
    local now=GetTime()
    while chatAttempts[1] and now-chatAttempts[1]>=6 do table.remove(chatAttempts,1) end
    if #chatAttempts>=3 then return L["Announcement skipped. Chat rate limit reached."] end
    chatAttempts[#chatAttempts+1]=now
    local result=sendChat(L.chat("OXM Raid - {1} received item #{2}.",name,item),announcements.channel)
    if result~=nil and result~=true and result~=0 then return L["Announcement failed. Check chat."] end
    return true
end
-- One line to the group after a click, never by itself. A click cannot repeat it at once.
local saidAt
function A.groupChatBlocked()
    if not chatSender() or not channel() then return L["Chat is unavailable on this client."] end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return L["The game does not allow addon chat here right now."]
    end
    if saidAt and GetTime()-saidAt<10 then return L["You just told the raid."] end
end
function A.sayToGroup(text)
    local why=A.groupChatBlocked()
    if why then return false,why end
    saidAt=GetTime()
    local ok,result=pcall(chatSender(),text,channel())
    if not ok or (result~=nil and result~=true and result~=0) then return false,L["The game did not send the message."] end
    return true
end
function A.trackDecision(award)
    local consent=currentConsent()
    local d=A.drop
    if consent and d and d.id and A.exportable(award) and liveRecipient(award) then
        chatDecisions[award]={consent=consent,id=d.id,item=d.item,player=award.player,
            guid=award.recipientGUID,response=award.response}
    end
    if A.raidAwards and A.host() and A.exportable(award) and scope==A.awardAudience() then
        shareable[award]=A.raidAwards
    end
    return award
end
function A.shareDelivery(award,item)
    local ticket=chatDecisions[award]
    if ticket then
        chatDecisions[award]=nil
        local ok,status=pcall(announceDelivery,ticket,award,item)
        if announcements and announcements.consent==ticket.consent then
            if not ok then announcements.status=L["Announcement failed. Check chat."]
            elseif status==true then announcements.status=nil
            elseif status then announcements.status=status end
        end
    end
    local feed=A.raidAwards
    if not feed or shareable[award]~=feed then return end
    shareable[award]=nil
    if not A.units[award.player] or not scope or scope~=A.awardAudience() then clearLedger() return end
    feed.count=feed.count+1
    if #feed.rows>=40 then table.remove(feed.rows,1) end
    table.insert(feed.rows,{seq=feed.count,item=item,player=award.player,reason=award.response,at=GetServerTime()})
    publishLedger()
end
local function tag()
    return tostring(math.random(100000,999999))..tostring(math.random(100000,999999))
end

-- A receipt says the plan arrived. Only a separate, deliberate whisper
-- can mark it reviewed. Both ends recheck identity after queue delays.
local planReview
local function reviewChanged()
    if A.invalidatePlanReview then A.invalidatePlanReview() end
end
local function setReview(sender,rev)
    if not sender and not planReview then return end
    queues.review=nil
    planReview=sender and {leader=sender,guid=UnitGUID(A.units[sender]),channel=channel(),
        plan=A.received,rev=rev,state="ready"} or nil
    reviewChanged()
end
function A.planReviewState()
    local t=planReview
    if not t or A.demo or A.me==A.leader or not A.received or t.plan~=A.received
        or incoming.plan or editBuffer or wanted or t.rev~=last.plan or t.leader~=last.planSender
        or t.channel~=channel() or not planLeader(t.leader) or UnitGUID(A.units[t.leader])~=t.guid
        or not A.liveMember(A.me) or UnitGUID(A.units[A.me])~=A.guid then return nil end
    return t.state,t.rev,t.timedOut
end
local function finishReview(state,timedOut)
    planReview.timedOut=timedOut
    planReview.state,planReview.nonce,queues.review=state,nil,nil
    reviewChanged()
end
function A.confirmPlanReview(expectedRev)
    local state,rev=A.planReviewState()
    if state~="ready" or expectedRev~=rev or not allowed("manualReview",1) then
        return false,L["Check the current leader and plan before marking it reviewed."]
    end
    local t,nonce=planReview,tag()
    t.state,t.nonce,t.expires,t.timedOut="sending",nonce,GetTime()+13,nil
    reviewChanged()
    local function valid()
        return planReview==t and t.nonce==nonce and GetTime()<t.expires and A.planReviewState()=="sending"
    end
    local function attempt(i)
        if planReview~=t or t.nonce~=nonce then return end
        if i>3 or not valid() then
            finishReview("ready",i>3 or GetTime()>=t.expires)
            return
        end
        send("review",{target=t.leader,msg="review:"..rev..":"..nonce..":"..A.guid,review=valid})
        after(({3,4,6})[i],function() attempt(i+1) end)
    end
    attempt(1)
    return true
end
local function readReview(sender,msg)
    local rev,nonce,guid=msg:match("^review:(%d+):(%d+):([%w%-]+)$")
    local q=A.shared
    if not q or rev~=tostring(q.rev) or #nonce~=12 then return end
    local untilTime=GetTime()+13
    local function valid()
        return A.shared==q and q.channel==channel() and GetTime()<untilTime
            and planLeader(A.me) and UnitIsGroupLeader("player") and sender~=A.me
            and A.acks[sender]==true and q.members[sender]==guid and A.liveMember(sender)
            and UnitGUID(A.units[sender])==guid and (not q.resumed or q.resumed==rosterKey())
    end
    if not valid() or not allowed("review:"..sender,1) then return end
    if not q.reviewed[sender] then
        q.reviewed[sender]=true
        A.invalidatePlanStatus()
    end
    -- Repeat the receipt if the first one was lost, without counting twice.
    local seat=A.units[sender]:match("(%d+)$")
    if seat then
        send("reviewed"..seat,{target=sender,msg="reviewed:"..rev..":"..nonce,
            review=function() return valid() and q.reviewed[sender] end})
    end
end
local function readReviewReceipt(sender,msg)
    local t=planReview
    if t and sender==t.leader and A.planReviewState()=="sending" and GetTime()<t.expires
        and msg=="reviewed:"..t.rev..":"..t.nonce then finishReview("reviewed") end
end

function A.saveSync()
    A.db.resume=nil
    if A.demo or not A.shared or not A.db.plan then return end
    local key=rosterKey()
    if not key or not overlaps(A.shared) or (A.shared.resumed and key~=A.shared.resumed) then return end
    A.db.resume={key=key,rev=A.shared.rev,proof=A.shared.proof,at=GetServerTime()}
end
local function greet()
    -- Let the existing missing-chunk repair finish any plan already in flight.
    local known=incoming.plan and incoming.plan.rev or (A.received and last.plan)
    signal("hello",known and ("hello:"..known) or "hello")
end
local function retryGreeting()
    -- Reconnecting to an occupied seat changes no roster entry. Once the previous
    -- probes are over, a lost hello has no other automatic recovery path.
    -- One retry after the responders' cooldown is enough for a missed hello.
    if not A.host() or A.me~=A.leader then
        -- A warm reconnect can still have the round that closed while offline.
        -- Even an unchanged snapshot gets a fresh revision from the host.
        local before=last.round
        after(4,function()
            local silentHost=not A.host() and last.round==before and not incoming.round
            if queues.hello then return end
            if silentHost then
                greet()
            elseif A.me~=A.leader and not last.plan and not incoming.plan then
                -- A stray round beacon can repair loot even when the leader
                -- never heard us. Zero cannot be a real plan revision. Older
                -- peers handle this as a normal greeting with an unknown plan.
                signal("hello","hello:0")
            end
        end)
    end
end
function A.resumeSync(reload,login)
    local ticket=A.db.resume
    A.db.resume=nil
    if (reload~=true and login~=true) or A.demo or not channel() then return end
    if not A.host() then
        if not last.round then returningUntil=GetTime()+30 else A.checkOwn() end
    end
    retryGreeting()
    -- Only a UI reload can resume a publication or retire an old round.
    if reload~=true then return end
    -- A master looter cannot reconstruct a pending delivery from stale slot
    -- indexes. Publish a newer closure so old replicas retire their controls.
    if A.host() and not A.active then A.publish() end
    if type(ticket)~="table" or not A.db.plan or A.shared or type(ticket.key)~="string"
        or ticket.key~=rosterKey() or type(ticket.at)~="number" or type(ticket.rev)~="number"
        or type(ticket.proof)~="string" or #ticket.proof~=12 then return end
    local age=GetServerTime()-ticket.at
    if age<0 or age>90 then return end
    A.db.revision=math.max(A.db.revision or 0,ticket.rev)
    ticket.nonce=tostring(revision())..tag()
    ticket.plan=A.db.plan
    challenge=ticket
    local function ask(attempt)
        if challenge~=ticket then return end
        if ticket.key~=rosterKey() or attempt>3 then
            challenge,queues.check=nil,nil
            A.notice(L["Could not check the previous group. Check the roster before you send the plan again."])
            return
        end
        signal("check","check:"..ticket.nonce..":"..ticket.rev)
        after(3,function() ask(attempt+1) end)
    end
    ask(1)
end
local function continuity(sender,msg)
    local nonce,rev=msg:match("^check:(%d+):(%d+)$")
    if nonce and #nonce<=28 and sender==A.leader and witness and witness.rev==tonumber(rev)
        and witness.channel==channel() and allowed("check",1) then
        local proof=witness.proof
        -- Stagger witnesses, cancel further replies after hearing a match.
        witness.nonce=nonce
        local i=tonumber((A.units[A.me] or ""):match("%d+$")) or 1
        after(.04*i,function()
            if witness and witness.nonce==nonce and witness.proof==proof and sender==A.leader then
                signal("ready","ready:"..nonce..":"..proof)
            end
        end)
        return
    end
    local reply,proof=msg:match("^ready:(%d+):(%d+)$")
    if not reply then return end
    if witness and witness.nonce==reply and witness.proof==proof then
        witness.nonce,queues.ready=nil,nil
    end
    local ticket=challenge
    if not ticket or ticket.nonce~=reply or ticket.proof~=proof then return end
    challenge,queues.check=nil,nil
    if ticket.key~=rosterKey() or A.db.plan~=ticket.plan or A.shared then return end
    local ok,message=push(ticket.key)
    if ok then
        A.notice(L["Same raid confirmed. Restoring the shared plan."])
    else A.notice(message) end
end

local function acknowledgedBase()
    if not A.shared or not A.shared.raw or not A.acks then return end
    local key=rosterKey()
    if not key then return end
    for name in pairs(A.units) do if not A.acks[name] then return end end
    return {key=key,raw=A.shared.raw,rev=A.shared.rev}
end
function A.stopSharing(replacing)
    setReview()
    previousPlan=replacing and acknowledgedBase() or nil
    receivedRaw,editBuffer=nil,nil
    challenge,queues.check=nil,nil
    if A.db then A.db.resume=nil end
    queues.plan,queues.fixplan,queues.seenplan,queues.pin=nil,nil,nil,nil
    A.shared,A.acks=nil,nil
end
push=function(restored)
    if A.demo or not channel() or not A.leader or A.me~=A.leader or not A.db.plan or not UnitIsGroupLeader("player") then
        return false,L["Requires group leader and a loaded plan."]
    end
    if A.shared and queues.plan then return true,A.shared.notice end
    local members=peerIds()
    if not next(members) then return false,L["Waiting for a complete group roster."] end
    -- The imported plan is immutable. Import clears A.shared. An explicit
    -- re-push still gets a fresh revision, including after a send failure.
    local q
    if A.shared then
        q={kind="plan",n=A.shared.n,data=A.shared.data,rev=revision(),raw=A.shared.raw}
    else q=packet("plan",A.db.plan) end
    if not q then return false,L["Plan too large. Export fewer bosses."] end
    q.proof,q.channel,q.members,q.resumed=tag(),channel(),members,restored
    local delta
    if previousPlan and q.raw and not restored and previousPlan.key==rosterKey() then
        delta=A.planDelta.message(previousPlan,q)
    end
    A.stopSharing()
    q.reviewed={}
    A.shared,A.acks=q,{[A.me]=true}
    q.quick=delta~=nil
    local frames=type(delta)=="table" and delta or nil
    send("plan",{snapshot=q,i=1,msg=type(delta)=="string" and delta or nil,frames=frames,quick=q.quick})
    A.invalidate()
    q.notice=q.quick and L("Sharing changes in {1} {1|packet|packets}. Full plan available for recovery.",frames and #frames or 1)
        or L("Sharing {1} packets. Only OXM Raid users can receive them.",q.n)
    return true,q.notice
end
function A.push() return push() end
-- A manual receipt check uses exactly the same beacon as automatic repair.
-- Never mint a revision or enqueue another copy of a running transfer.
function A.planCheckState(q)
    if not q or current("plan")~=q or A.demo or not UnitIsGroupLeader("player") or not overlaps(q) then return end
    local job=queues.plan or queues.fixplan
    if job then
        if job.quick then return N"Sending changes…",false end
        return L(job.fix and "Repairing   {1} / {2} packets" or "Sending   {1} / {2} packets",job.i-1,job.fix and #job.fix or q.n),false
    end
    for n in pairs(A.units) do
        if not A.acks[n] then
            if queues.seenplan or (cooldown.planCheck or 0)>GetTime() then return L["Checking for replies…"],false end
            return N"Check missing",true
        end
    end
    return N"All synced",false
end
function A.checkPlan(q)
    local _,ready=A.planCheckState(q)
    if not ready or not allowed("planCheck",5) then return false end
    return probe("plan",q)
end
-- A raid role does not grant website export access. Only live session data
-- goes on the group channel. Keep new snapshot fields private by default.
-- Award checks follow the current host's live preferences. Keep them
-- separate from the voter policy and the rules passed to a new host.
function A.awardCheckMask(checks)
    return (checks.quorum and 1 or 0)+(checks.requireLead and 2 or 0)+(checks.blockPass and 4 or 0)
end
-- Older readers reject awardChecks above 7. Advertise the extra checks separately.
function A.decisionCheckMask(checks)
    return (checks.winnerMajority and 1 or 0)+(checks.requireReply and 2 or 0)+(checks.requireMSNote and 4 or 0)
end
local function sharedRound(r)
    local checks=not A.councilReview and A.awardCheckMask(A.db) or nil
    local decisions=not A.councilReview and A.decisionCheckMask(A.db) or nil
    if not r then
        local rules=A.councilDefaults()
        if A.councilReview then return {closed=true,review=true,private=rules.private or nil} end
        local state={closed=true,private=rules.private or nil,councilVoteFirst=rules.councilVoteFirst==true or nil,
            awardChecks=checks,decisionChecks=decisions}
        if A.policy then state.policy=A.councilWire(A.policy)
        else state.defaults={leadersOnly=rules.leadersOnly or false,noSelf=rules.noSelf or false} end
        return state
    end
    local receipts,votes,abstained=r.receipts,{},nil
    if r.private then
        receipts={}
        for n,v in pairs(r.receipts or {}) do
            if v.reply then receipts[n]={reply=v.reply} end
        end
    else
        -- Older readers treat every vote target as a player name. Keep
        -- their public candidate map intact and omit abstentions from it.
        for n,target in pairs(r.votes) do
            if target=="!" then
                abstained=abstained or {}
                abstained[n]=true
            else votes[n]=target end
        end
    end
    -- 0.6.99 understands seat lists with slot/main only. Both new modes
    -- use the same public label so a reserve and a manual pick look alike.
    local selected=r.rollScope=="picked" or r.rollScope=="reserve"
    local wireScope=selected and (r.source=="Master" and "slot" or "main") or r.rollScope
    return {id=r.id,viewId=r.viewId,voteRound=r.voteRound,item=r.item,quality=r.quality,title=r.title,source=r.source,host=r.host,boss=r.boss,
        replies=r.replies,votes=votes,abstained=abstained,canAbstain=true,gear=r.private and {} or r.gear,
        notes=r.private and {} or r.notes,scores=r.scores,private=r.private,ownCheck=r.private or nil,
        councilSeconds=r.councilSeconds,councilEnd=r.councilEnd,awardChecks=checks,decisionChecks=decisions,
        -- Legacy clients see a closed window for every restricted roll.
        -- Share just the admission list, never host GUIDs or exclusion details.
        rolling=not r.rollScope and r.rollNo==1 and r.rolling or nil,
        runoff=not r.rollScope and r.rollNo~=1 and r.rolling or nil,
        rollScope=wireScope,rollSeats=r.rollSeats,scopedEnd=r.rollScope and r.rollEnd or nil,
        rollSelected=selected or nil,rollSeconds=r.rollSeconds,
        rollEnd=not r.rollScope and r.rollEnd or nil,rollNo=r.rollNo,rollPast=r.rollPast,finalists=r.finalists,
        receipts=receipts,gameRoll=r.gameRoll,lootSlot=r.lootSlot,ends=r.ends,voteKeys=r.voteKeys,
        call=r.call,collect=r.collect,hard=r.hard,tiers={},hostPriorities=true,canUndo=true,resumedVote=r.resumedVote,
        resumedFrom=r.private and r.resumedFrom or nil,councilVoteFirst=r.councilVoteFirst,
        leadersOnly=r.leadersOnly,noSelf=r.noSelf,policy=A.councilWire(r.policy)}
end
local policyFirst,policyLast
function A.publish(networkOnly)
    if not networkOnly then A.syncChanged("round",A.active and not A.demo) end
    if A.checkingRules() then return end
    if A.demo or not A.host() or A.loadingCouncil then return end
    -- Cancel an obsolete round immediately. Finish snapshots of the same
    -- decision before building the next one so an active raid cannot starve.
    local id=A.active and A.active.id
    if round and round.id~=id then round,queues.round,queues.fixround,queues.seenround=nil,nil,nil,nil end
    if scheduled then return end
    scheduled=true
    after(.35,function()
        scheduled=false
        if not A.liveHost() or A.demo then return end
        if queues.round then A.publish(true) return end
        local data=sharedRound(A.active)
        local check=A.audit
        if check and check.verify then
            if data.closed and not data.review and not A.loadingCouncil and not A.pending and validAudit(check) then
                data.verify=check.verify
            end
            check.verify=nil
        end
        local q=packet("round",data)
        if not q then A.notice(L["Round too large to share."]) return end
        if data.verify then check.nonce=tostring(q.rev) end
        q.id=A.active and A.active.id
        if data.policy then
            if not policyLast or policyLast.policy~=A.policy then policyFirst=q.rev end
            policyLast={policy=A.policy,rev=q.rev}
        else policyFirst,policyLast=nil,nil end
        round=q
        send("round",{snapshot=q,i=1})
    end)
end
-- Nothing private is persisted on the voter or included in a group snapshot.
-- A rejoining member can ask the current host for just their own three fields.
local function currentCheck(q)
    local r=A.active
    return q and q==own and r and r.private and r.ownCheck and not r.call and r.host==q.host
        and r.hostGuid==q.guid and voteId(r,A.me)==q.key and A.liveController(r.host)
        and A.liveMember(A.me) and UnitGUID(A.units[r.host])==q.guid
end
function A.checkingOwn()
    return currentCheck(own)
end
function A.checkOwn(manual,expired)
    local r=A.active
    if A.demo or not r or not r.private or not r.ownCheck or r.call or A.host() then return end
    if currentCheck(own) and not (expired and own[expired]) then
        if manual then own.manual=true end
        return true
    end
    local q={host=r.host,guid=r.hostGuid,key=voteId(r,A.me),nonce=revision().."-"..tag(),manual=manual,
        vote=pending.vote,note=pending.note,reply=pending.reply}
    own=q
    local function ask(attempt)
        if own~=q then return end
        if not currentCheck(q) or attempt>3 then
            own,queues.ownask=nil,nil
            A.syncChanged("round",true)
            if attempt>3 then A.notice(L["Could not check your private response. Try Check mine in Loot."]) end
            return
        end
        send("ownask",{msg="ownask:"..q.key..":"..q.nonce,id=r.id,target=q.host,guid=q.guid,
            own=function() return currentCheck(q) end})
        -- A full raid may request author-only notes simultaneously. Leave
        -- enough time for the host to whisper the last seat before retrying.
        after(math.max(attempt*3,GetNumGroupMembers()*.36+1),function() ask(attempt+1) end)
    end
    ask(1)
    if own==q then A.syncChanged("round",true) return true end
end
function A.request(promotion)
    if A.demo then return end
    if promotion==true then
        -- A promotion retires the old plan and ballot on every client.
        -- One host broadcast replaces the raid-wide burst of hellos.
        -- The new leader also wakes an older or late master looter.
        if A.host() then A.publish() return end
        if A.me==A.leader then greet() end
        -- A missing broadcast and revision probe must still self-heal.
        -- Spread fallback requests by seat. The session guard cancels
        -- these timers if leadership changes again.
        local slot=tonumber((A.units[A.me] or ""):match("(%d+)$")) or 0
        after(4+slot*.07,function()
            if not last.round and not incoming.round then greet() end
        end)
        return
    end
    if A.me==A.leader and A.shared and not queues.plan then
        -- World entry and a change of master looter both request a refresh.
        -- Broadcast the revision only. A missing client can request repairs.
        probe("plan",A.shared)
    end
    -- Idle default hosts answer hello. Avoid an unsolicited revision at login.
    if A.host() and (A.active or round or A.policy or A.councilReview or A.raidLimits or A.db.private
        or A.db.leadersOnly or A.db.noSelf or A.db.councilVoteFirst
        or A.awardCheckMask(A.db)>0 or A.decisionCheckMask(A.db)>0) then A.publish() end
    wanted=not A.received and last.plan or nil
    greet()
end
function A.respond(verb,arg)
    local r=A.active
    if not r or r.call or not A.liveController(r.host) then return end
    local gear=verb=="reply" and A.equipped(r.item) or nil
    if A.host() then return A.action(A.me,r.id,verb,arg,gear) end
    local value=arg
    if verb=="note" then
        if #arg>96 then return false end
        value=A.clean(arg,96)
        arg=A.zip:EncodeForPrint(value)
    elseif verb=="vote" then
        if arg=="~" then
            if not r.canUndo or not A.canVote(r,A.me) then return false end
        elseif not validBallot(r,A.me,arg) or (arg~="!" and not A.units[arg]) then return false end
    elseif verb~="reply" or not A.answers[arg] then return false end
    local seq=revision()
    local key=verb=="vote" and voteId(r,A.me) or r.id
    local msg=verb..":"..key..":"..seq..":"..arg..(gear and ":"..gear or "")
    if #msg+#A.prefix+1>255 then A.notice(L["Message too long. Shorten it and retry."]) return false end
    local function submit(attempt,deferred)
        if pending[verb]~=seq then return end
        if not validAction(verb) then cancelAction(verb) return false end
        -- During a response burst the host sends the snapshot first, then
        -- paced private receipts in seat order. Only defer a note's first
        -- retry when other replies actually arrived while we were waiting.
        if attempt==2 and not deferred and r.private and verb=="note" and A.active~=r then
            local replies=0
            for name in pairs(A.active.replies) do
                if not r.replies[name] then replies=replies+1 end
            end
            local seat=tonumber((A.units[A.me] or ""):match("(%d+)$")) or 1
            -- Budget two paced sends for the revision probe and a lost
            -- vote receipt ahead of late seats during a large reply burst.
            local snapshotAllowance=1.8+(replies>=20 and 2*minInterval or 0)
            local extra=snapshotAllowance+minInterval*math.min(seat-1,replies)-retryInterval
            if extra>0 then
                after(extra,function() submit(2,0) end)
                return
            end
        end
        -- A large council snapshot may take several seconds to arrive.
        -- Wait for that receipt before duplicating a burst from every member.
        local updating=incoming.round
        if attempt>1 and updating and updating.got>0 and (deferred or 0)<12 then
            after(1,function() submit(attempt,(deferred or 0)+1) end)
            return
        end
        if attempt>4 then
            cancelAction(verb)
            if verb=="vote" then A.syncChanged("round",true) end
            if r.private and A.active and A.active.id==r.id and A.checkOwn(true,verb) then
                A.notice(L["No confirmation yet. Checking your answer with the master looter."])
            else
                A.notice(L[verb=="vote" and arg=="~" and "No confirmation for undoing your vote. Check Sync before trying again."
                    or verb=="vote" and "No confirmation for your vote. Check Sync before trying again."
                    or verb=="note" and "No confirmation for your note. Check Sync before trying again."
                    or "No confirmation for your answer. Check Sync before trying again."])
            end
            return
        end
        local job={msg=msg,id=r.id,action=true}
        if r.private then
            job.target,job.guid=r.host,r.hostGuid
            if not validTarget(job) then
                cancelAction(verb)
                A.notice(L["Cannot check who the master looter is. Choose Sync."])
                return false
            end
        end
        if not send(verb,job) then cancelAction(verb) return false end
        after(retryInterval*attempt,function() submit(attempt+1) end)
        return true
    end
    pending[verb]=seq
    if own then own[verb]=true end
    if resend and resend.to==r.id then resend[verb]=nil end
    submitted[verb]={value=value,gear=gear,id=r.id,hostGuid=r.hostGuid,voteId=key,
        candidateGuid=verb=="vote" and value~="~" and value~="!" and UnitGUID(A.units[value]) or nil}
    local sent=submit(1)
    if sent and verb=="vote" then A.syncChanged("round",true) end
    return sent
end
-- The new host may have missed the final rules packet, even when the
-- previous round appears complete. The old host may confirm a previously
-- received list or tighten restrictions, never supply new names or votes.
local handover,gap
local function outgoingRules()
    if A.councilReview or A.loadingCouncil then return end
    local r=A.active or A.db
    local l=not A.active and A.raidLimits or {}
    local p=A.policy
    if p and (not policyLast or policyLast.policy~=p) then return end
    return {first=p and policyFirst,last=p and policyLast.rev,
        bits=((r.private or l.private) and "1" or "0")..
            ((not p and (r.leadersOnly or l.leadersOnly)) and "1" or "0")..
            ((not p and (r.noSelf or l.noSelf)) and "1" or "0")}
end
local function restrict(field)
    if A.db[field] then return end
    A.raidLimits=A.raidLimits or {}
    A.raidLimits[field]=true
end
local function pauseHandover()
    -- Keep private even if the user reimports just the voter list.
    restrict("private")
    A.councilReview={}
    A.notice(L["The voting rules need a check. Open Who votes in Settings."])
    A.publish()
end
local function receiveHandover(sender,msg)
    local t=handover
    if not t or GetTime()>t.untilTime or sender~=t.peer or not A.liveController(A.controller)
        or UnitGUID(A.units[sender])~=t.guid then return end
    if t.outgoing then
        local nonce,rev=msg:match("^rulesask:(%d+):(%d+)$")
        if not nonce or #nonce>28 or #rev>14 or sender~=A.controller or not allowed("handover",.5) then return end
        local rules=t.outgoing
        rev=tonumber(rev)
        if rules.first and (rev<rules.first or rev>rules.last) or not rules.first and rev~=0 then return end
        signal("handover","rulesok:"..nonce..":"..rules.bits)
    elseif A.liveHost() and A.councilReview==t and not A.active and A.policy==t.policy then
        local nonce,privacy,leaders,self=msg:match("^rulesok:(%d+):([01])([01])([01])$")
        if nonce~=t.nonce then return end
        if privacy=="1" then restrict("private") end
        if leaders=="1" then restrict("leadersOnly") end
        if self=="1" then restrict("noSelf") end
        handover,A.councilReview,queues.handover=nil,nil,nil
        A.publish()
    end
end
local function beginHandover(prior)
    if not prior or prior.name==A.controller then return end
    if prior.name==A.me and prior.guid==A.guid and prior.outgoing and A.liveController(A.controller) then
        handover={peer=A.controller,guid=UnitGUID(A.units[A.controller]),outgoing=prior.outgoing,untilTime=GetTime()+10}
    elseif A.host() then
        -- The prior host's private delivery history doesn't follow the loot role.
        -- Also cover the first import on a host with no local picks. Give each
        -- takeover a distinct identity so an open preview cannot span two.
        A.pickHandover={}
        local loot=A.db.loot
        if loot then
            for _,claims in pairs(loot.items or {}) do
                if claims[1] and claims[1].origin=="LC" then
                    A.db.stale,loot.hostChanged=true,true
                    break
                end
            end
        end
        if not A.liveMember(prior.name) or UnitGUID(A.units[prior.name])~=prior.guid or A.councilReview
            or A.policy and not prior.rev then pauseHandover() return end
        local t={peer=prior.name,guid=prior.guid,nonce=tostring(revision())..tag(),policy=A.policy,
            checking=true,untilTime=GetTime()+6}
        handover,A.councilReview=t,t
        local function ask(i)
            if A.councilReview~=t or handover~=t then return end
            if i>3 or GetTime()>=t.untilTime then
                handover,queues.handover=nil,nil
                pauseHandover()
                return
            end
            if A.liveHost() then signal("handover","rulesask:"..t.nonce..":"..(t.policy and prior.rev or 0)) end
            after(i,function() ask(i+1) end)
        end
        after(0,function() ask(1) end)
    end
end
function A.resetSync(keepPlan,previous,priorId,leaderChanged,turnover)
    offlineUntil,wake={},nil
    announcements=nil
    resend=nil
    -- Plan authority ends immediately on promotion. The same raid still
    -- needs the host's council, even if both roles changed in one event.
    -- Require a known peer GUID on the original channel before carrying it.
    local keepCouncil=keepPlan or (leaderChanged and overlaps(group))
    -- A familiar authority name with a different GUID cannot vouch for
    -- the old voter list. If other peers still match, a clean reset could
    -- silently reopen restricted ballots to the whole group.
    local rules=A.active or A.hostRules or (previous==A.me and A.db)
    local review=turnover and overlaps(group) and (A.policy or A.raidLimits or A.councilReview
        or rules and (rules.review or rules.private or rules.leadersOnly or rules.noSelf))
    if not keepCouncil or not A.host() then A.pickHandover=nil end
    local prior
    if keepCouncil and not A.demo then
        prior=gap
        if previous then
            prior={name=previous,guid=priorId,rev=last.roundSender==previous and last.round or nil,
                outgoing=previous==A.me and outgoingRules() or nil}
        end
    end
    gap=not A.controller and prior or nil
    handover,policyFirst,policyLast=nil,nil,nil
    A.carryCouncil(keepCouncil and not review)
    A.personal.reset()
    resetSheet()
    A.audit=nil
    A.recovery=nil
    clearLedger()
    local planRev=last.plan
    local partial,priorQueues=incoming.plan,queues
    challenge=nil
    A.councilReview=keepCouncil and (A.councilReview or (A.hostRules and A.hostRules.review and {})) or nil
    if A.checkingRules() then
        A.councilReview={}
        if A.host() then restrict("private") end
    end
    A.hostRules=nil
    if not keepCouncil or review then A.policy=nil end
    if review and (A.host() or not A.controller) then
        -- Game.roster retires the old decision, then requests a fresh
        -- closed snapshot. Keep the pause through a temporary host gap.
        A.councilReview={}
        restrict("private")
    end
    if not keepPlan then witness,previousPlan,receivedRaw=nil,nil,nil end
    for _,kind in ipairs({"plan","round","sheet"}) do
        if not (keepPlan and kind=="plan") then
            local q=incoming[kind]
            local old=last[kind.."Sender"] or (q and q.sender)
            if old then
                retired[kind][old]=math.max(retired[kind][old] or 0,last[kind] or 0,q and q.rev or 0,
                    kind=="plan" and editBuffer and editBuffer.rev or 0)
            end
        end
    end
    session=session+1
    own=nil
    queues,incoming,last,cooldown,pending={},{},{},{},{}
    -- Login can precede the master index. Carry only the unexpired
    -- request to check our own fields under the same leader. Bound
    -- requests, pending edits and timers always die with the old session.
    if returningUntil and GetTime()<=returningUntil and keepPlan and not prior and not turnover
        and A.master and A.controller and not A.host() then
        retryGreeting()
    else
        returningUntil=nil
    end
    submitted={}
    sending,round=false,nil
    scheduled,previousUnits=false,nil
    if keepCouncil and A.controller then beginHandover(prior) end
    if keepPlan then
        -- Loot authority changed under the same plan leader. Keep only the
        -- leader's stream, including its cursor and any holes in our copy.
        -- Game.roster requests a fresh round and restarts the sender.
        last.plan,last.planSender=planRev,A.leader
        queues.plan,queues.fixplan,queues.ack,queues.pin=priorQueues.plan,priorQueues.fixplan,priorQueues.ack,priorQueues.pin
        incoming.plan=partial
        if planReview and planReview.state=="sending" then finishReview("ready") end
        if partial then after(2,function() monitor("plan",partial) end) end
        if A.shared and A.shared.quick and not queues.plan then
            local q=A.shared
            after(1,function() probe("plan",q) end)
            after(5,function() probe("plan",q) end)
        end
    else
        group,wanted,editBuffer=nil,nil,nil
        if partial and A.paintPlanProgress then A.paintPlanProgress() end
        if A.planIndex then A.planIndex.last=nil end
        A.shared,A.acks,A.received,A.receivedPin=nil,nil,nil,nil
        setReview()
        A.checkLootScope(nil,true)
    end
    return leaderChanged and keepCouncil and A.controller~=nil and A.leader~=nil
end

-- Keep the host's last advertised list separate from the peer's live view.
-- A temporary local roster gap must not invalidate the next host snapshot.
local function prunePeerRoll(r,swapped)
    if not r.rollPool then return end
    for n in pairs(r.rollSeats) do
        local u=A.units[n]
        local guid=r.rollPool[n]
        if not u or swapped and swapped[n] or guid~=true and UnitGUID(u)~=guid then
            r.rollSeats[n],r.scores[n]=nil,nil
            if r.finalists then r.finalists[n],r.rollPast[n]=nil,nil end
        end
    end
end
-- Keep the physical copy and reading position stable, but retire even
-- submissions the host hasn't seen yet, including old whisper codes.
function A.rotateRound(r)
    r.viewId=r.viewId or r.id
    r.id,r.invite,departed[r]=A.id(),nil,nil
end
function A.syncRoster(swapped,oldOfficers)
    if announcements then A.announcementAudience() end
    if resend and resend.roster~=membership(true) then resend=nil end
    A.personal.roster()
    if group and not overlaps(group) then detach() end
    local check=A.checkingVote
    if A.recovery or check or (A.active and A.active.bagRoster) then
        local key=A.councilRoster()
        if check and ((key and key~=check.ticket.roster) or (not key and check.matched)
            or (A.controller and A.me and not A.host())) then
            A.checkingVote=nil
            A.invalidate()
        end
        if A.recovery and key~=A.recovery.roster then A.recovery=nil end
        if A.active and key~=A.active.bagRoster then A.active.bagRoster=nil end
    end
    if scope and scope~=membership() then clearLedger() end
    local members=peerIds()
    if next(members) and channel() then group={channel=channel(),members=members} end
    if A.sheets then A.sheets.roster() end
    if challenge and challenge.key~=rosterKey() then challenge,queues.check=nil,nil end
    if previousPlan and previousPlan.key~=rosterKey() then previousPlan=nil end
    local replaced=false
    if A.shared then
        if not overlaps(A.shared) or (A.shared.resumed and A.shared.resumed~=rosterKey()) then
            A.stopSharing()
        else
            local changed
            for n in pairs(A.shared.reviewed or {}) do
                if not members[n] or members[n]~=A.shared.members[n] then
                    A.shared.reviewed[n]=nil
                    changed=true
                end
            end
            for n in pairs(A.units) do
                if n~=A.me and members[n]~=A.shared.members[n] then
                    A.acks[n]=nil
                    replaced=true
                end
            end
            A.shared.members=members
            if changed then A.invalidatePlanStatus() end
        end
    end
    if witness then
        if not overlaps(witness) then witness,queues.ready=nil,nil
        else witness.members=peerIds() end
    end
    local before=previousUnits
    previousUnits=A.units
    if before and (A.shared or round) then
        for n in pairs(A.units) do
            if replaced or not before[n] then
                -- A joining player's initial hello may have been lost. Let
                -- their client detect missing state without another full push.
                after(2,function()
                    if A.shared and not queues.plan then probe("plan",A.shared) end
                    if round and not queues.round then probe("round",round) end
                end)
                break
            end
        end
    end
    if A.acks then
        for n in pairs(A.acks) do if not A.units[n] then A.acks[n]=nil end end
    end
    local r=A.active
    if not r then return end
    local function gone(name)
        return not A.units[name] or (swapped and swapped[name])
    end
    if A.choice and gone(A.choice) then A.choice=nil end
    for verb in pairs(submitted) do
        if not validAction(verb) then cancelAction(verb) end
    end
    if swapped and r.call and swapped[r.call] then
        if A.host() then A.close() else A.active,A.choice=nil,nil end
        A.notice(L["The player for this item changed. Check in game who won."])
        return
    end
    if not A.host() then prunePeerRoll(r,swapped) end
    if not A.host() and not swapped then
        for n,target in pairs(r.votes) do
            if not A.keepBallot(r,n,target) then r.votes[n]=nil end
        end
        return
    end
    local changed=false
    local overflow=false
    if A.host() and oldOfficers and not r.call and not r.leadersOnly then
        for n in pairs(oldOfficers) do
            if not A.officers[n] and (not r.policy or r.policy.members[A.key(n)]) then
                -- Apply even if they never voted. Private rounds must not
                -- reveal participation through the presence of a key.
                r.voteKeys=r.voteKeys or {}
                r.voteKeys[n]=(r.voteKeys[n] or 0)+1
                changed=true
            end
        end
        if changed then
            local count=0
            for _ in pairs(r.voteKeys) do count=count+1 end
            overflow=count>40
        end
    end
    for n,guid in pairs(r.fromChat or {}) do
        if not A.units[n] or UnitGUID(A.units[n])~=guid then
            r.replies[n],r.fromChat[n]=nil,nil
            changed=true
        end
    end
    for _,field in ipairs({"replies","gear","scores","notes","votes","receipts","finalists","rollPast","rollSeats","rollGuids"}) do
        local entries=r[field]
        if entries then
            for n,value in pairs(entries) do
                local guid=r.rollGuids and r.rollGuids[n]
                local changedRoll=guid and (field=="scores" or field=="finalists" or field=="rollPast" or field=="rollSeats" or field=="rollGuids")
                    and A.units[n] and UnitGUID(A.units[n])~=guid
                if gone(n) or changedRoll or (field=="votes" and
                    (value~="!" and gone(value) or not A.keepBallot(r,n,value))) then
                    if field=="receipts" then
                        departed[r]=departed[r] or {}
                        local prior=departed[r][n] or {}
                        for verb,seq in pairs(value) do prior[verb]=seq end
                        departed[r][n]=prior
                    end
                    if field=="votes" and r.receipts and r.receipts[n] then
                        departed[r]=departed[r] or {}
                        local prior=departed[r][n] or {}
                        prior.vote=r.receipts[n].vote or prior.vote
                        departed[r][n],r.receipts[n].vote=prior,nil
                    end
                    if (field=="scores" or field=="finalists" or field=="rollSeats") and r.host==A.me then A.removeRollScore(r,n) end
                    entries[n]=nil
                    changed=true
                end
            end
        end
    end
    if not A.host() then return end
    if overflow or (swapped and not r.call and not A.pending) then
        -- Reject even delayed, previously unseen clicks for the old seat.
        -- Keep the physical drop, other voters and running roll deadline.
        local sent=A.rollSent(r)
        if overflow then r.voteKeys=nil end
        A.rotateRound(r)
        if sent then A.sentRoll=r.id..":"..(r.rollNo or 1) end
        A.refreshPriorities()
        return
    end
    if before and not r.call then
        for n in pairs(before) do if not A.units[n] then A.refreshPriorities() return end end
        for n in pairs(A.units) do if not before[n] then A.refreshPriorities() return end end
    end
    if changed then A.publish() end
end

local function array(t,limit)
    assert(type(t)=="table" and #t<=limit)
    for k in pairs(t) do assert(type(k)=="number" and k>0 and k<=#t) end
    return ipairs(t)
end
local function integer(v,max,min)
    return type(v)=="number" and v>=(min or 0) and v<=max and v%1==0
end
-- A pin is a hint scoped to one immutable plan. Keep the sequence even
-- after clearing it so a late retry cannot resurrect the old destination.
local function validPin(data,i,j)
    if i==0 then return j==0 end
    return data and integer(i,#data.pages,1) and integer(j,math.max(1,#data.pages[i].maps),1)
end
local function announce(q,p)
    if current("plan")==q and q.pin==p then
        return signal("pin",table.concat({"pin",q.rev,p.seq,p.page,p.step},":"),q)
    end
end
local function repairPin(q)
    if not q.pin or queues.pin or cooldown.pinRepair then return end
    cooldown.pinRepair=true
    local p=q.pin
    after(1,function()
        cooldown.pinRepair=nil
        if not queues.pin then announce(q,p) end
    end)
end
function A.pinPlan(q,i,j)
    if not A.planCheckState(q) or not validPin(A.db.plan,i,j) then return false end
    local p={seq=(q.pin and q.pin.seq or 0)+1,page=i,step=j}
    q.pin=p
    announce(q,p)
    after(3,function() if not queues.pin then announce(q,p) end end)
    return true
end
local function readPin(sender,msg)
    local rev,seq,i,j=msg:match("^pin:(%d+):(%d+):(%d+):(%d+)$")
    if not rev or not A.received or tonumber(rev)~=last.plan or not planLeader(sender) then return end
    seq,i,j=tonumber(seq),tonumber(i),tonumber(j)
    if not integer(seq,1000000000,1) or (A.receivedPin and seq<=A.receivedPin.seq) or not validPin(A.received,i,j) then return end
    A.receivedPin={rev=tonumber(rev),seq=seq,page=i,step=j}
    A.planIndex.pinChanged()
end
local function checkPlan(p)
    assert(type(p.pages)=="table" and #p.pages>0 and integer(p.seats,100000))
    assert(p.incomplete==nil or integer(p.incomplete,100000))
    assert(p.splitScope==nil or A.validSplitScope(p.splitScope))
    for _,page in array(p.pages,122) do
        page.title=A.clean(page.title,256)
        if page.roster~=nil then A.validateRoster(page) end
        assert(page.partial==nil or page.partial=="MRT" or page.partial=="CSV")
        assert(page.compact==nil or page.compact==true)
        assert(page.paired==nil or page.paired==true)
        if page.changes~=nil then
            assert(not page.roster)
            page.changes=A.readChanges(page.changes)
        end
        A.map.validateGroups(page)
        for _,r in array(page.rows,20000) do
            r.label,r.name,r.note=A.clean(r.label,256),A.name(r.name),A.clean(r.note)
            assert(r.change==nil or r.change==true and page.changes)
        end
        for _,m in array(page.maps,12500) do
            m.title=A.clean(m.title,320)
            assert(m.ratio==nil or (m.ratio>=.2 and m.ratio<=5))
            for _,e in array(m.paths or {},320) do
                assert(not e.color or (type(e.color)=="string" and e.color:match("^%x%x%x%x%x%x$")))
                assert(e.x>=0 and e.x<=1 and e.y>=0 and e.y<=1 and e.tx>=0 and e.tx<=1 and e.ty>=0 and e.ty<=1)
                assert(e.head==nil or type(e.head)=="boolean")
            end
            for _,e in array(m.points,120) do
                e.label,e.name,e.marker=A.map.label(e.label,e.kind),A.name(e.name),A.clean(e.marker,16)
                assert(e.x>=0 and e.x<=1 and e.y>=0 and e.y<=1)
                A.map.validatePoint(e)
            end
        end
    end
    return p
end
-- Names used by a remote TBC client are short on THEIR realm.
-- Preserve the realm on all others and never split a Forever surname.
local function localName(n,sender)
    assert(type(n)=="string" and n~="" and n==A.clean(n,100))
    if A.forever then return A.name(n) end
    local suffix=sender:match("(%-.+)$")
    if suffix and not n:find("-",1,true) then n=n..suffix end
    return n:match("^([^%-]+)%-(.+)$") and (A.resolve(n) or n) or n
end
local verbs={note=true,reply=true,vote=true}
local function checkRound(r,sender)
    local policy
    assert(r.private==nil or r.private==true)
    assert(r.councilVoteFirst==nil or type(r.councilVoteFirst)=="boolean")
    r.councilVoteFirst=r.councilVoteFirst or nil
    -- Legacy hosts omit both fields. Accept expired deadlines and allow
    -- the same five seconds of clock skew as the roll timer.
    if r.councilSeconds~=nil or r.councilEnd~=nil then
        assert(not r.closed and (r.source=="Master" or r.source=="Bag") and not r.call
            and not r.gameRoll and not r.rollNo and not r.rolling and not r.runoff)
        assert(A.validCouncilSeconds(r.councilSeconds) and integer(r.councilEnd,GetServerTime()+r.councilSeconds+5,1))
    end
    if r.review~=nil then
        assert(r.review==true and r.closed==true and r.policy==nil and r.defaults==nil
            and r.awardChecks==nil and r.decisionChecks==nil)
        return nil,nil,{private=r.private,review=true}
    end
    -- Older hosts may omit the extension or both masks. Leave unknown checks nil.
    local flags,checks=r.awardChecks
    if flags~=nil then
        assert(integer(flags,7))
        checks={quorum=flags%2==1,requireLead=flags%4>=2,blockPass=flags>=4}
        r.awardChecks=checks
    end
    local decisions=r.decisionChecks
    if decisions~=nil then
        assert(checks and integer(decisions,7))
        checks.winnerMajority=decisions%2==1
        checks.requireReply=decisions%4>=2
        checks.requireMSNote=decisions>=4
        r.decisionChecks=nil
    end
    if r.policy~=nil then policy=A.councilPolicy(r.policy,true) end
    if r.closed==true then
        local rules={private=r.private,councilVoteFirst=r.councilVoteFirst,awardChecks=checks}
        if r.defaults~=nil then
            assert(not policy and type(r.defaults)=="table")
            assert(type(r.defaults.leadersOnly)=="boolean" and type(r.defaults.noSelf)=="boolean")
            rules.leadersOnly,rules.noSelf=r.defaults.leadersOnly,r.defaults.noSelf
        end
        return nil,policy,rules
    end
    assert(r.defaults==nil)
    if policy then
        assert(r.leadersOnly==nil and (r.noSelf or false)==policy.noSelf)
        r.policy=policy
    end
    assert(r.canUndo==nil or r.canUndo==true)
    assert(r.canAbstain==nil or r.canAbstain==true and r.canUndo)
    assert(r.abstained==nil or r.canAbstain and not r.private and type(r.abstained)=="table")
    assert(r.ownCheck==nil or (r.private and r.ownCheck==true))
    assert(type(r.id)=="string" and #r.id<100 and r.id:match("^[%w%-]+$") and localName(r.host,sender)==sender)
    if r.viewId then assert(type(r.viewId)=="string" and #r.viewId<100 and r.viewId:match("^[%w%-]+$")) end
    if r.voteRound~=nil then
        assert(r.viewId and r.voteRound~=r.viewId and type(r.voteRound)=="string"
            and #r.voteRound<100 and r.voteRound:match("^[%w%-]+$"))
    end
    assert(integer(r.item,99999999,1))
    if not integer(r.quality,8,0) then r.quality=nil end
    r.host=sender
    r.hostGuid=UnitGUID(A.units[sender])
    if r.private then
        assert(r.hostGuid and not next(r.gear) and not next(r.notes) and not next(r.votes))
        for _,entry in pairs(r.receipts or {}) do assert(not entry.note and not entry.vote) end
    end
    if A.active and r.id==A.active.id then
        assert(r.private==A.active.private and r.hostGuid==A.active.hostGuid)
        assert(r.voteRound==A.active.voteRound)
        assert(r.councilVoteFirst==A.active.councilVoteFirst)
    end
    r.title,r.boss,r.source=A.clean(r.title,256),A.clean(r.boss),A.clean(r.source,32)
    assert(r.source=="Master" or r.source=="Bag" or r.source=="Group")
    -- Older hosts omit the slot. Neither a refresh nor a roster change may
    -- relabel the copy behind an existing response, vote or note draft.
    assert(r.lootSlot==nil or r.source=="Master" and integer(r.lootSlot,999,1))
    local old=A.active
    local same=old and (r.id==old.id or (r.viewId or r.id)==(old.viewId or old.id))
    if same then
        assert(r.source==old.source and r.item==old.item and r.lootSlot==old.lootSlot and r.gameRoll==old.gameRoll)
    end
    assert(r.resumedVote==nil or (r.source=="Bag" and r.resumedVote==true))
    if r.resumedFrom~=nil then
        assert(r.resumedVote and r.private and r.resumedFrom~=r.id and type(r.resumedFrom)=="string"
            and #r.resumedFrom<100 and r.resumedFrom:match("^[%w%-]+$"))
    end
    r.bagRoster=nil
    if r.source=="Group" then A.group.validate(r,sender,localName) end
    assert(r.rolling==nil or r.rolling==true)
    r.rollClock,r.rollGuids,r.rollDrop,r.rollPool=nil,nil,nil,nil
    r.rollBagGuid=nil
    assert(r.runoff==nil or r.runoff==true)
    if r.rollSelected~=nil then
        assert(r.rollSelected==true and r.rollScope==(r.source=="Master" and "slot" or "main"))
    end
    if r.rollScope~=nil then
        assert(r.rollScope=="main" or r.rollScope=="slot" and r.source=="Master")
        assert(r.source~="Master" or r.lootSlot)
        assert(r.rollNo and type(r.rollSeats)=="table" and not r.rolling and not r.runoff and r.rollEnd==nil)
        if r.rollSelected then r.rollScope="picked" end
        if r.scopedEnd~=nil then r.rolling,r.rollEnd=true,r.scopedEnd end
        r.scopedEnd=nil
    else
        assert(r.rollSeats==nil and r.scopedEnd==nil)
    end
    if r.rollNo~=nil then
        assert(r.source~="Group" and integer(r.rollNo,A.rollLimit,1))
        if r.rollSeconds==nil then r.rollSeconds=30 end
        assert(A.validRollSeconds(r.rollSeconds))
        assert(not r.rolling or r.rollScope or r.rollNo==1)
        assert(not r.runoff or r.rollNo>1)
        r.rolling=r.rolling or r.runoff
        if r.rolling then assert(integer(r.rollEnd,GetServerTime()+r.rollSeconds+5,1))
        else assert(r.rollEnd==nil) end
    else
        assert(not r.runoff and r.rollEnd==nil and r.rollSeconds==nil and (not r.rolling or r.source~="Group"))
    end
    if same and old.rollNo then
        assert(r.rollScope==old.rollScope and r.rollNo and r.rollNo>=old.rollNo and r.rollSeconds==old.rollSeconds)
    end
    if r.finalists~=nil or r.rollPast~=nil then
        assert(r.rollNo and r.rollNo>1 and type(r.finalists)=="table" and type(r.rollPast)=="table")
    end
    assert(r.hostPriorities==nil or r.hostPriorities==true)
    assert(r.leadersOnly==nil or r.leadersOnly==true)
    assert(r.noSelf==nil or r.noSelf==true)
    assert(r.hard==nil or type(r.hard)=="boolean")
    assert(r.stale==nil or r.stale==true)
    assert(r.preassigned==nil or r.preassigned==true)
    assert(r.conflict==nil or r.conflict==true)
    if r.copies==nil then r.copies={} end
    assert(type(r.copies)=="table")
    r.receipts=r.receipts or {}
    local fields={"replies","gear","scores","notes","tiers","votes","receipts","copies"}
    if r.finalists then fields[9],fields[10]="rollPast","finalists" end
    if r.rollSeats then fields[#fields+1]="rollSeats" end
    if r.voteKeys~=nil then fields[#fields+1]="voteKeys" end
    for _,field in ipairs(fields) do
        local result,n={},0
        for key,v in pairs(r[field]) do
            local name=localName(key,sender)
            n=n+1
            assert(n<=80 and not result[name])
            if field=="gear" then assert(A.parseGear(v))
            elseif field=="voteKeys" then assert(n<=40 and integer(v,99999999,1))
            elseif field=="notes" then v=A.clean(v,96)
            elseif field=="scores" then assert(integer(v,100,1))
            elseif field=="rollPast" then
                for _,score in array(v,r.rollNo-1) do assert(integer(score,100,1)) end
                assert(#v>0)
            elseif field=="finalists" then assert(v==true and r.rollPast[name])
            elseif field=="rollSeats" then
                assert(n<=40 and v==true)
                if same and old.rollPool then assert(old.rollPool[name]) end
            elseif field=="copies" then assert(integer(v,99999,1))
            elseif field=="replies" then assert(A.answers[v])
            elseif field=="votes" then
                assert(v~="!")
                v=localName(v,sender)
            elseif field=="tiers" then
                assert(integer(v.tier,9999) and (v.os==nil or type(v.os)=="boolean"))
                assert(v.saved==nil or integer(v.saved,12000,1))
                if v.saved then r.preassigned=true end
                assert(v.reserves==nil or integer(v.reserves,12000,1))
                assert(v.ranked==nil or type(v.ranked)=="boolean")
            elseif field=="receipts" then
                for verb,seq in pairs(v) do assert(verbs[verb] and integer(seq,9999999999999,1)) end
            end
            result[name]=v
        end
        r[field]=result
    end
    if r.abstained then
        local count=0
        for key,value in pairs(r.abstained) do
            local voter=localName(key,sender)
            count=count+1
            assert(count<=40 and value==true and not r.votes[voter])
            r.votes[voter]="!"
        end
        r.abstained=nil
    end
    for n in pairs(r.scores) do assert(A.rollAllowed(r,n)) end
    if r.rollSeats then
        for n in pairs(r.rollPast or {}) do assert(r.rollSeats[n]) end
        r.rollPool={}
        for n in pairs(r.rollSeats) do
            local prior=same and old.rollPool and old.rollPool[n]
            r.rollPool[n]=prior and prior~=true and prior or A.units[n] and UnitGUID(A.units[n]) or true
        end
        prunePeerRoll(r)
    end
    return r,policy
end
-- Build at send time. Lockdown, a roster swap or a demotion may have
-- invalidated the seat or its ballot since the request arrived.
local function ownReply(sender,key,nonce)
    local r=A.active
    local seat=A.units[sender] and A.units[sender]:match("(%d+)$")
    if not seat or not r or not r.private or r.call or not A.liveHost()
        or key~=voteId(r,sender) or not allowed("own:"..sender,1) then return end
    local expires=GetTime()+math.max(10,GetNumGroupMembers()*.36+1)
    local function prepare(job)
        if GetTime()>=expires or r~=A.active or r.call or voteId(r,sender)~=key or not A.liveMember(sender) then return end
        local target=r.votes[sender]
        local guid=""
        if target=="!" and validBallot(r,sender,target) then guid="!"
        elseif target and A.canVote(r,sender,target) then guid=UnitGUID(A.units[target])
        elseif target and A.keepBallot(r,sender,target) then
            -- Let the request retry instead of reporting a withdrawn vote.
            return
        end
        local note=r.notes[sender] or ""
        job.msg="own:"..nonce..":"..guid..":"..(r.gear[sender] or "")..":"..(note~="" and A.zip:EncodeForPrint(note) or "")
        return #job.msg+#A.prefix+1<=255
    end
    send("own"..seat,{id=r.id,target=sender,guid=UnitGUID(A.units[sender]),confirm=true,own=prepare})
end
local function readOwn(sender,msg)
    local q,r=own,A.active
    if not currentCheck(q) or q.host~=sender then return end
    local nonce,guid,gear,encoded=msg:match("^own:([%d%-]+):([!%w%-]*):([%d,]*):([%w%(%)]*)$")
    if nonce~=q.nonce or (gear~="" and not A.parseGear(gear)) then return end
    if guid:find("!",1,true) and (guid~="!" or not r.canAbstain) then return end
    local note=encoded=="" and "" or A.zip:DecodeForPrint(encoded)
    if not note or #note>96 or note~=A.clean(note,96) then return end
    local target
    if guid~="" and not q.vote and A.canVote(r,A.me) then
        if guid=="!" then target="!"
        else
            for name,u in pairs(A.units) do
                if UnitGUID(u)==guid and A.liveMember(name) and A.canVote(r,A.me,name) then target=name break end
            end
        end
        if not target then return end
    end
    -- Never undo an edit made while this check was in flight, even when
    -- its receipt has already cleared pending[verb].
    if not q.vote then r.votes[A.me]=target end
    if not q.reply then r.gear[A.me]=gear~="" and gear or nil end
    if not q.note then r.notes[A.me]=note~="" and note or nil end
    own,queues.ownask=nil,nil
    A.syncChanged("round",true)
    if q.manual then
        local status=L["Checked your private response."]
        if q.vote or q.note or q.reply then status=L["Kept newer edits. Check again once the master looter confirms."]
        elseif target=="!" then status=L["The master looter knows you do not vote."]
        elseif A.canVote(r,A.me) then status=target and L("The master looter has your vote for {1}.",target) or L["The master looter has no vote from you."] end
        A.notice(status)
    end
end
local function confirmation(r,name,v)
    local unit=A.units[name]
    local seat=unit and unit:match("(%d+)$")
    if not seat or not allowed("confirm:"..name,.12) then return end
    local msg="rcpt:"..r.id..":"..(v.note or 0)..":"..(v.vote or 0)
    send("confirm"..seat,{msg=msg,id=r.id,target=name,guid=UnitGUID(unit),confirm=true})
end
-- Acknowledge only the exact submission. Never infer success from a timer.
local function accepted(r,verb,seq)
    if not seq or pending[verb]~=seq then return end
    local data=submitted[verb]
    if data and r.private and validAction(verb) then
        if verb=="reply" then r.gear[A.me]=data.gear
        elseif verb=="note" then r.notes[A.me]=data.value
        elseif data.value=="~" then r.votes[A.me]=nil
        else r.votes[A.me]=data.value end
    end
    cancelAction(verb)
end
local function receiveAction(sender,verb,id,seq,arg,whisper)
    local r=A.active
    if not r or (verb=="vote" and voteId(r,sender) or r.id)~=id
        or not integer(seq,9999999999999,1) or not A.liveHost() then return end
    id=r.id
    if (r.private or false)~=whisper then return end
    local direct=r.private and verb~="reply"
    if verb=="vote" then
        local unit=A.units[sender]
        if not unit or not (UnitIsGroupLeader(unit) or UnitIsGroupAssistant(unit)) then return end
    end
    r.receipts=r.receipts or {}
    local receipts=r.receipts[sender] or {}
    local floor=departed[r] and departed[r][sender]
    if floor and seq<=(floor[verb] or 0) then return end
    if seq==(receipts[verb] or 0) then
        if direct then confirmation(r,sender,receipts) return end
        -- The host applied this action but its confirmation may have been
        -- lost. Re-advertise the snapshot without executing the action twice.
        if round and round.id==id and not scheduled and not queues.round and allowed("receiptProbe",1) then
            probe("round",round)
        end
        return
    end
    if seq<(receipts[verb] or 0) or not allowed(verb..":"..sender,.1) then return end
    local gear
    if verb=="reply" and arg:find(":") then arg,gear=arg:match("^(%a+):(%d+,%d+)$")
    elseif verb=="note" and arg~="" then
        arg=A.zip:DecodeForPrint(arg)
        if not arg then return end
    elseif verb=="vote" and arg~="~" and arg~="!" then arg=localName(arg,sender) end
    if A.action(sender,id,verb,arg,gear) then
        r.receipts[sender]=receipts
        receipts[verb]=seq
        -- A.action already scheduled the UI update. An identical reply
        -- may still need a newer sequence acknowledged on the wire.
        if direct then confirmation(r,sender,receipts) else A.publish(true) end
    end
end

function A.planProgress()
    local q=incoming.plan
    if q then return math.min(99,math.floor(q.got*100/q.n)),q.retries>0 end
end
local function progress(kind)
    if kind=="plan" and A.paintPlanProgress then A.paintPlanProgress() end
end

-- One timer per partial snapshot, rearmed on inactivity. Never request data
-- before validating the authority. Limit each request to a short index list.
monitor=function(kind,q)
    if incoming[kind]~=q then return end
    local wait=q.untilCheck-GetTime()
    if wait>.01 then after(wait,function() monitor(kind,q) end) return end
    if q.retries>=4 then
        incoming[kind]=nil
        progress(kind)
        A.notice(L("Incomplete {1} update. Use /oxr sync to retry.",kind))
        return
    end
    local need={}
    for i=1,q.n do
        if not q.parts[i] then need[#need+1]=i end
        if #need>=32 then break end
    end
    q.retries=q.retries+1
    progress(kind)
    signal("need"..kind,"need:"..kind..":"..q.rev..":"..table.concat(need,","))
    q.untilCheck=GetTime()+2*q.retries+1
    after(2*q.retries+1,function() monitor(kind,q) end)
end
local function repair(kind,rev,list)
    if kind~="plan" and kind~="round" and kind~="ledger" then return end
    local q=current(kind)
    if q and not q.n then return end
    if not q or q.rev~=rev then
        -- A peer has already requested some of our missing data. Let the
        -- broadcast repair arrive first. Never defer twice without progress.
        local partial=incoming[kind]
        if partial and partial.rev==rev and partial.deferred~=partial.got then
            for value in list:gmatch("%d+") do
                local index=tonumber(value)
                if integer(index,partial.n,1) and not partial.parts[index] then
                    partial.untilCheck=GetTime()+2+partial.jitter
                    partial.deferred=partial.got
                    break
                end
            end
        end
        return
    end
    local job=queues[kind]
    local key="fix"..kind
    local fix=queues[key]
    if not fix then
        if not allowed(key,.45) then return end
        fix={snapshot=q,i=1,fix={},seen={}}
    end
    for value in list:gmatch("%d+") do
        local i=tonumber(value)
        if integer(i,q.n,1) and not fix.seen[i] and (not job or i<job.i) then
            fix.seen[i]=true
            fix.fix[#fix.fix+1]=i
            if #fix.fix>=maxParts then break end
        end
    end
    if #fix.fix>0 then
        if kind=="ledger" and q.append and A.raidAwards then
            -- A peer needed a full window (e.g. an old build). Avoid
            -- making them ask again on every drop in the same burst.
            A.raidAwards.fullUntil=GetTime()+120
        end
        send(key,fix)
    end
end
local function ack(rev)
    if cooldown.ackRev~=rev or GetTime()>=(cooldown.ackTime or 0) then
        signal("ack","ack:"..rev)
        cooldown.ackRev,cooldown.ackTime=rev,GetTime()+2
    end
end
local function readLedger(value,sender,rev)
    local key=assert(membership())
    assert(value.group==fingerprint(key) and integer(value.start,rev))
    local rows={}
    for i,e in array(value.rows,40) do
        local name=localName(e.player,sender)
        assert(value.start>0 and A.units[name] and integer(e.item,2147483647,1))
        assert(e.reason=="MS" or e.reason=="OS" or e.reason=="BIS")
        assert(integer(e.at,4294967295,1) and integer(e.seq,2147483647,1))
        assert(i==1 or e.seq==rows[i-1].seq+1)
        rows[i]={player=name,item=e.item,at=e.at,seq=e.seq,reason=e.reason}
    end
    scope=key
    A.raidAwards=value.start>0 and {start=value.start,rows=rows} or nil
    if A.raidAwards then renewView() else expires=nil end
end
-- The index refers to sorted GUIDs, never a raid slot. Reconstruct the
-- recipient locally after checking the exact audience of the previous view.
local function appendLedger(sender,rev,data)
    local feed=A.raidAwards
    if not feed or not scope or last.ledgerSender~=sender then return false end
    local base,start,id,seq,item,at,reason,index=data:match("^(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+)$")
    if not base or tonumber(base)~=last.ledger or tonumber(start)~=feed.start or tonumber(id)~=fingerprint(scope) then return false end
    local rows=feed.rows
    local prev=rows[#rows]
    seq,item,at,reason,index=tonumber(seq),tonumber(item),tonumber(at),reasons[tonumber(reason)],tonumber(index)
    if not reason or not integer(seq,2147483647,1) or seq~=(prev and prev.seq or 0)+1
        or not integer(item,2147483647,1) or not integer(at,4294967295,1) or not integer(index,40,1) then return false end
    local names={}
    if membership(false,names)~=scope or not names[index] then return false end
    if #rows==40 then table.remove(rows,1) end
    rows[#rows+1]={seq=seq,item=item,player=names[index],reason=reason,at=at}
    last.ledger,incoming.ledger,queues.needledger=rev,nil,nil
    renewView()
    A.syncChanged("ledger")
    return true
end
local function installPlan(value,raw,rev)
    local before=A.received or A.db.plan
    A.received,A.receivedPin=checkPlan(value),nil
    A.checkLootScope(before)
    receivedRaw,wanted,queues.needplan,editBuffer=raw,nil,nil,nil
    A.planIndex.revision(before,A.received)
    ack(rev)
end
local function readDelta(sender,msg)
    if not A.planDelta or not receivedRaw or not A.received or not planLeader(sender)
        or last.planSender~=sender or #msg+#A.prefix+1>255 then return end
    local multi=msg:sub(1,6)=="edits:"
    local rev,base,proof,sum,encoded,i,n
    if multi then
        rev,base,proof,sum,i,n,encoded=msg:match("^edits:(%d+):(%d+):(%d+):(%d+):(%d):(%d):([%w%(%)]+)$")
    else
        rev,base,proof,sum,encoded=msg:match("^delta:(%d+):(%d+):(%d+):(%d+):([%w%(%)]+)$")
    end
    rev,base=tonumber(rev),tonumber(base)
    if not integer(rev,9999999999999,1) or base~=last.plan or rev<=base or #proof~=12
        or rev<=(retired.plan[sender] or 0) or (incoming.plan and incoming.plan.rev>rev) then return end
    if editBuffer and editBuffer.rev>rev then return end
    if multi then
        local D=A.planDelta
        i,n=tonumber(i),tonumber(n)
        if not integer(n,D.maxParts,1) or not integer(i,n,1) or #encoded>D.chunk
            or (i<n and #encoded~=D.chunk) or not integer(tonumber(sum),4294967295) then return end
        -- Only one incomplete edit set per leader. A full snapshot can
        -- still repair this revision if a fragment is missing or damaged.
        if not editBuffer or rev>editBuffer.rev then
            editBuffer={rev=rev,proof=proof,sum=sum,n=n,got=0,parts={}}
            setReview()
        end
        local e=editBuffer
        if e.proof~=proof or e.sum~=sum or e.n~=n or e.parts[i] then return end
        e.parts[i],e.got=encoded,e.got+1
        if e.got<n then return end
        editBuffer=nil
        encoded=table.concat(e.parts)
    end
    local raw=A.planDelta.apply(receivedRaw,encoded,tonumber(sum),multi)
    if not raw then return end
    -- Validate exactly as for full snapshots before retiring any repair.
    installPlan(A.json.decode(raw),raw,rev)
    incoming.plan,last.plan=nil,rev
    setReview(sender,rev)
    witness={proof=proof,rev=rev,channel=channel(),members=peerIds()}
    A.syncChanged("plan")
end
local confirmRules
-- The host may publish a closure while rechecking the copy. Hold only this
-- client's confirmed fields through that gap, never a request or a packet.
local function rememberResponse(previous,r)
    if previous then
        resend=nil
        if not previous.private or previous.source~="Bag" or previous.host==A.me or previous.rollNo then return end
        local me=A.me
        local vote=not pending.vote and previous.votes[me] or nil
        local note=not pending.note and previous.notes[me] or nil
        local reply=not pending.reply and previous.gear[me] and previous.replies[me] or nil
        if not (vote or note or reply) then return end
        local roster=membership(true)
        if not roster then return end
        local t={from=previous.id,host=previous.host,guid=previous.hostGuid,item=previous.item,
            roster=roster,author=A.guid,vote=vote,note=note,reply=reply,expires=GetTime()+90}
        resend=t
        after(90,function()
            if resend==t then resend=nil if t.to then A.syncChanged("round",true) end end
        end)
    end
    if not r or not resend then return end
    if r.resumedFrom~=resend.from or r.hostGuid~=resend.guid or r.host~=resend.host or r.item~=resend.item
        or resend.roster~=membership(true) then resend=nil return end
    resend.to=r.id
    resend.key=voteId(r,A.me)
end
function A.resendOffer()
    local t,r=resend,A.active
    if not t or not r or r.id~=t.to or r.resumedFrom~=t.from or not r.private or r.source~="Bag"
        or r.hostGuid~=t.guid or r.host~=t.host or r.item~=t.item or A.guid~=t.author or A.demo
        or GetTime()>=t.expires or r.rollNo or not A.liveController(t.host) or not A.liveMember(A.me) then return end
    local me=A.me
    local vote=t.vote and not r.votes[me] and voteId(r,me)==t.key and validBallot(r,me,t.vote) and t.vote or nil
    local note=not r.notes[me] and t.note or nil
    local reply=t.reply and r.replies[me]==t.reply and not r.gear[me] and t.reply or nil
    if not (vote or note or reply) then return end
    return {ticket=t,vote=vote,note=note,reply=reply}
end
function A.confirmResend(offer)
    local now=A.resendOffer()
    if not now or now.ticket~=offer.ticket or now.ticket.roster~=membership(true)
        or now.vote~=offer.vote or now.note~=offer.note or now.reply~=offer.reply then
        return false,L["Response or group changed. Review the current round."]
    end
    for _,verb in ipairs({"vote","note","reply"}) do
        if now[verb] and not A.respond(verb,now[verb]) then
            return false,L["Could not send everything. Check your answer with the master looter."]
        end
    end
    return true,L["Sent to the master looter. Choose Check mine to see if it arrived."]
end

local function transfer(sender,kind,rev,n,i,piece,roster,proof)
    if kind=="plan" then
        if not planLeader(sender) then return end
    elseif kind=="ledger" then
        if not A.liveController(sender) or n>48 then return end
    elseif kind~="round" or not A.liveController(sender) then return end
    if not integer(rev,9999999999999,1) or not integer(n,maxParts,1) then return end
    -- A snapshot can repair a partial edit set, but cannot supersede a newer one.
    if kind=="plan" and editBuffer and rev<editBuffer.rev then return end
    if rev<=(retired[kind][sender] or 0) then return end
    if i and (not integer(i,n,1) or #piece>chunk or (i<n and #piece~=chunk)) then return end
    if rev<=(last[kind] or 0) and not (kind=="plan" and rev==wanted) then
        if kind=="ledger" and rev==last.ledger and not i and A.raidAwards then renewView() end
        if kind=="plan" and A.received and rev==last[kind] and not i then
            local index=(A.units[A.me] or ""):match("^raid(%d+)$")
            if not index or roster=="" or (","..roster..","):find(","..index..",",1,true) then ack(rev) end
        end
        return
    end
    local q=incoming[kind]
    if kind=="ledger" and not i and roster and roster~="" and (not q or q.rev<=rev)
        and appendLedger(sender,rev,roster) then return end
    if not q or rev>q.rev then
        local jitter=(tonumber((A.units[A.me] or ""):match("%d+$")) or 0)%10*.08
        q={sender=sender,rev=rev,n=n,parts={},got=0,retries=0,untilCheck=GetTime()+2+jitter,jitter=jitter}
        incoming[kind]=q
        if kind=="plan" then setReview() end
        if not i then progress(kind) end
        after(2+jitter,function() monitor(kind,q) end)
    end
    if not i or q.rev~=rev or q.n~=n or q.parts[i] then return end
    if kind=="plan" and i==1 and proof and #proof==12 then
        witness={proof=proof,rev=rev,channel=channel(),members=peerIds()}
    end
    q.parts[i]=piece
    q.got=q.got+1
    q.untilCheck,q.retries=GetTime()+2+q.jitter,0
    if q.got~=n then progress(kind) return end
    incoming[kind]=nil
    progress(kind)
    local bytes=assert(A.zip:DecodeForPrint(table.concat(q.parts)))
    local raw,extra=A.zip:DecompressZlib(bytes)
    assert(raw and #raw<=780000 and (not extra or extra==0))
    local audit=kind=="round" and {} or nil
    local value=A.json.decode(raw,audit)
    local nulls=audit and audit[value]
    if nulls then assert(not nulls.awardChecks and not nulls.decisionChecks and not nulls.councilVoteFirst) end
    local painted,recheckBallot,restarted
    if kind=="plan" then
        installPlan(value,A.planDelta and n>=A.planDelta.minParts and raw or nil,rev)
    elseif kind=="ledger" then
        readLedger(value,sender,rev)
    else
        local previous=A.active
        A.active,A.policy,A.hostRules=checkRound(value,sender)
        if A.active then A.owed.ran(sender,A.active.item) end
        A.raidLimits=nil
        A.councilReview=nil
        A.armRoll(A.active,previous)
        local r=A.active
        local sameId=r and previous and previous.id==r.id
        local sameView=sameId or r and previous and r.viewId and r.viewId==(previous.viewId or previous.id)
            and previous.hostGuid==r.hostGuid and previous.item==r.item and previous.source==r.source
        if not sameId then
            restarted=sameView and r.voteRound and previous.voteRound~=r.voteRound
            -- The host can replace a same-named seat before we see the
            -- roster event. A matching view preserves focus, not a ballot.
            -- Ask privately whether the host kept it, even if a previous
            -- check or the receipt for our last vote was still in flight.
            -- A restart explicitly retires the vote. Check only outstanding
            -- edits to the private fields that the host carried forward.
            recheckBallot=sameView and r.private and previous.private
                and (own or pending.note or pending.reply or not restarted and (previous.votes[A.me] or pending.vote))
            -- A private snapshot omits even the author's note. Ask the host
            -- for this exact round instead of guessing between duplicate drops.
            if not sameView and r and r.private and r.replies[A.me] and r.replies[A.me]~="Pass"
                and A.sheets and A.sheets.mayHaveNote(r.item) then recheckBallot=true end
            rememberResponse(previous,r)
            submitted={}
            pending,queues.vote,queues.reply,queues.note={},nil,nil,nil
            -- A new wire ID invalidates all pending clicks. When this is
            -- still the same open item, leave the user's reading position alone.
            if sameView then
                if A.choice and not A.liveMember(A.choice) then A.choice=nil end
                if previous.rollNo==r.rollNo and A.rollSent(previous) then A.sentRoll=r.id..":"..(r.rollNo or 1) end
            else
                A.choice=nil
                if r then painted=A.offerLoot() end
            end
        end
        if sameView and r.private and previous.private and A.liveMember(A.me) then
            local vote=previous.votes[A.me]
            if sameId and vote and (previous.voteKeys and previous.voteKeys[A.me] or 0)==(r.voteKeys and r.voteKeys[A.me] or 0)
                and A.keepBallot(r,A.me,vote) then r.votes[A.me]=vote end
            r.notes[A.me],r.gear[A.me]=previous.notes[A.me],previous.gear[A.me]
        end
        if sameId then
            if pending.vote and not validAction("vote") then cancelAction("vote") end
            for verb,seq in pairs(r.receipts[A.me] or {}) do accepted(r,verb,seq) end
        end
    end
    last[kind],last[kind.."Sender"]=rev,sender
    if kind=="plan" then setReview(sender,rev) end
    if kind=="round" then
        if not currentCheck(own) then own,queues.ownask=nil,nil end
        if recheckBallot or returningUntil and GetTime()<=returningUntil then A.checkOwn() end
        returningUntil=nil
    end
    if kind=="round" and value.closed==true and not value.review and value.verify then
        confirmRules(sender,rev,value.verify)
    end
    if not painted then A.syncChanged(kind) end
    if restarted and A.awaitingVote(A.active,A.me) then
        A.notice(L["Vote restarted. Vote again in /oxr loot."])
    end
end

-- A manual diagnostic only. Never use a peer's self-report for authorization,
-- receipts, repair or policy changes. Compare the host's effective voters by
-- GUID so localized realm suffixes and roster order do not affect the result.
local function auditReport()
    local q=incoming.plan
    local rev=A.shared and A.shared.rev or A.received and last.plan
    local report={version=A.version,rev=q and q.rev or rev or 0,
        pct=A.planProgress() or rev and 100 or 0,rules=0}
    local host=A.liveHost()
    local r=A.active or (host and A.councilDefaults() or A.hostRules)
    if A.councilReview or (A.hostRules and A.hostRules.review) then return report end
    if r then
        local p=A.active and r.policy or A.policy
        local vote={host=A.controller,policy=p,leadersOnly=not p and r.leadersOnly}
        local voters={}
        for n,u in pairs(A.units) do
            if A.canVote(vote,n) then voters[#voters+1]=UnitGUID(u) end
        end
        table.sort(voters)
        local rules={r.private and "private" or "open",(p and p.noSelf or not p and r.noSelf) and "other" or "self",
            p and "named" or vote.leadersOnly and "leaders" or "officers",table.concat(voters,",")}
        if p then
            local names=A.councilWire(p).voters
            for i,n in ipairs(names) do names[i]=A.key(n) end
            table.sort(names)
            rules[5]=table.concat(names,",")
        end
        -- With an older host, keep its original fingerprint. Updated peers
        -- compare the advertised settings, never their own local toggles.
        local checks=host and A.db or r.awardChecks
        if checks then
            rules[#rules+1]="checks"..A.awardCheckMask(checks)
            if host or checks.winnerMajority~=nil then
                rules[#rules+1]="decisions"..A.decisionCheckMask(checks)
            end
        end
        if r.councilVoteFirst==true then rules[#rules+1]="councilVoteFirst" end
        report.rules=1+fingerprint(table.concat(rules,"|"))
    end
    return report
end
function A.canAudit()
    return group and not A.demo and group.channel==channel() and auditor(A.me) and A.liveController(A.controller)
end
function A.auditState()
    if not A.canAudit() then A.audit=nil return end
    local key=membership(true)
    if not key then A.audit=nil return end
    local t=A.audit
    if t and t.roster~=key then A.audit=nil end
    return key,math.max(0,math.ceil((cooldown.audit or 0)-GetTime()))
end
function A.startAudit()
    local key=A.auditState()
    if not key then return end
    if not allowed("audit",8) then
        -- Reopening during cooldown must compare against the current local state.
        local t=A.audit
        if t then
            local now=auditReport()
            local old=t.reports[A.me]
            if old.rules~=now.rules or old.rev~=now.rev or old.pct~=now.pct then
                queues.audit=nil
                A.audit={audit=true,roster=key,expires=0,reports={[A.me]=now},changed=true}
            end
        end
        return
    end
    -- The leading 9 says that this version also reads cooldowns in the answer.
    -- Older versions send their clock, which starts with 1, and give the number
    -- back as it is.
    local nonce="9"..tostring(revision()):sub(-12)
    local t={audit=true,roster=key,nonce=nonce,expires=GetTime()+8,reports={[A.me]=auditReport()},msg="audit:"..nonce}
    A.audit=t
    send("audit",t)
end
-- A small mask in GUID order works for parties too, where "party1" can
-- refer to different people. This selects replies only, never voters.
local function auditOrder()
    local ids={}
    for _,u in pairs(A.units) do ids[#ids+1]=UnitGUID(u) end
    table.sort(ids)
    return ids
end
function A.shareAuditRules()
    local key=A.auditState()
    local t=A.audit
    if not key or not t or t.sent or A.active or A.pending or A.councilReview or A.loadingCouncil or not A.liveHost() then return end
    local host=auditReport()
    if host.rules==0 then return end
    local mask,missing={},{}
    t.pending={}
    t.reports[A.me]=host
    for name,u in pairs(A.units) do
        local r=t.reports[name]
        if not r or r.rules~=host.rules then
            missing[UnitGUID(u)]=true
            t.pending[name]=true
        end
    end
    for i,id in ipairs(auditOrder()) do mask[i]=missing[id] and "1" or "0" end
    queues.audit=nil
    t.sent,t.nonce,t.changed,t.expires=true,nil,nil,GetTime()+12
    if next(missing) then t.verify=table.concat(mask) end
    A.publish(true)
end
local function queueReport(sender,nonce,slot,rev)
    if not allowed(slot,6) then return end
    local key=membership(true)
    if not key then return end
    local job={audit=true,target=sender,expires=GetTime()+6,roster=key,rulesRev=rev}
    local seat=tonumber((A.units[A.me] or ""):match("%d+$")) or 1
    after(seat*.05,function()
        if not validAudit(job) then return end
        local r=auditReport()
        job.msg=table.concat({"report",nonce,r.version,r.rev,r.pct,r.rules},":")
        local more=not rev and #nonce==13 and nonce:sub(1,1)=="9" and A.cooldowns.answer() or ""
        if more~="" and #job.msg+#more+#A.prefix<240 then job.msg=job.msg..":"..more end
        send(slot,job)
    end)
end
local function replyAudit(sender,msg)
    local nonce=msg:match("^audit:([1-9]%d*)$")
    if not nonce or #nonce>13 or not auditor(sender) then return end
    queueReport(sender,nonce,sender==A.leader and "leaderReport" or "hostReport")
end
confirmRules=function(sender,rev,mask)
    if type(mask)~="string" or #mask>40 or #mask~=GetNumGroupMembers() or mask:find("[^01]") then return end
    for i,id in ipairs(auditOrder()) do
        if id==A.guid and mask:sub(i,i)=="1" then queueReport(sender,tostring(rev),"rulesReport",rev) return end
    end
end
local function readReport(sender,msg)
    local t=A.audit
    if not t or not t.nonce or GetTime()>=t.expires then return end
    -- Optional, behind everything older versions read.
    local plain,more=msg:match("^(report:%d+:%d+%.%d+%.%d+:%d+:%d+:%d+):(%l[%l%d,]*)$")
    msg=plain or msg
    if t.sent then
        if not t.pending[sender] then return end
    elseif t.reports[sender] then return end
    local nonce,version,rev,pct,rules=msg:match("^report:(%d+):(%d+%.%d+%.%d+):(%d+):(%d+):(%d+)$")
    if nonce~=t.nonce or #version>9 or #rev>13 or #pct>3 or #rules>10 then return end
    rev,pct,rules=tonumber(rev),tonumber(pct),tonumber(rules)
    if pct>100 or (rev==0 and pct~=0) or rules>2147483647 then return end
    if A.units[sender] and validAudit(t) then
        t.reports[sender]={version=version,rev=rev,pct=pct,rules=rules}
        if more then A.cooldowns.said(sender,more) end
        if t.sent then t.pending[sender]=nil end
    end
end
local function receive(msg,sender,whisper)
    if A.sheets and msg:sub(1,5)=="sheet" then readSheet(sender,msg,whisper) return end
    if whisper and msg:sub(1,7)=="review:" then readReview(sender,msg) return end
    if whisper and msg:sub(1,9)=="reviewed:" then readReviewReceipt(sender,msg) return end
    if not whisper and msg:sub(1,7)=="remind:" then
        local r=A.active
        if not r or sender~=r.host or msg~="remind:"..r.id or not A.liveController(sender)
            or r.hostGuid~=UnitGUID(A.units[sender]) or r.call or (r.gameRoll and not A.group.match(r)) then return end
        -- Consume even suppressed prompts. Replaying a packet after Undo
        -- or a refresh of the same copy must not resurrect the reminder.
        local view=r.voteRound or r.viewId or r.id
        if last.reminded==view then return end
        last.reminded=view
        if allowed("remind",reminderDelay) and A.awaitingVote(r,A.me) and not A.pendingVote() and not A.checkingOwn() then
            A.notice(L["Council reminder"].."    "..L("Vote in /oxr loot for {1}",r.title),nil,nil,r.id)
        end
        return
    end
    if whisper and msg:sub(1,7)=="ownask:" then
        local key,nonce=msg:match("^ownask:([%w%-]+):(%d+%-%d+)$")
        if nonce and #nonce<=26 then ownReply(sender,key,nonce) end
        return
    end
    if whisper and msg:sub(1,4)=="own:" then readOwn(sender,msg) return end
    if not whisper and (msg:sub(1,9)=="rulesask:" or msg:sub(1,8)=="rulesok:") then
        receiveHandover(sender,msg)
        return
    end
    if whisper and msg:sub(1,8)=="askmine:" then
        if A.host() and allowed("mine:"..sender,.3) then A.personal.reply(msg,sender) end
        return
    end
    if whisper and msg:sub(1,5)=="mine:" then A.personal.receive(msg,sender) return end
    if whisper and msg:sub(1,5)=="owed:" then
        if allowed("owed:"..sender,.3) then A.owed.receive(sender,msg) end
        return
    end
    if whisper and msg:sub(1,7)=="owedok:" then A.owed.receipt(sender,msg) return end
    if whisper and msg:sub(1,7)=="report:" then readReport(sender,msg) return end
    if not whisper and msg:sub(1,6)=="audit:" then replyAudit(sender,msg) return end
    if whisper then
        local id,n,v=msg:match("^rcpt:([%w%-]+):(%d+):(%d+)$")
        local r=A.active
        if id and r and r.private and r.id==id and sender==r.host and A.liveController(sender) then
            accepted(r,"note",tonumber(n))
            accepted(r,"vote",tonumber(v))
            A.syncChanged("round",true)
        else
            local verb,key,seq,arg=msg:match("^(%a+):([%w%-]+):(%d+):(.*)$")
            if verbs[verb] then receiveAction(sender,verb,key,tonumber(seq),arg,true) end
        end
        return
    end
    if msg:match("^check:") or msg:match("^ready:") then continuity(sender,msg) return end
    if msg:sub(1,4)=="pin:" then readPin(sender,msg) return end
    if msg:sub(1,6)=="delta:" or msg:sub(1,6)=="edits:" then readDelta(sender,msg) return end
    local known=msg:match("^hello:(%d+)$")
    if msg=="hello" or known then
        sheetBeacon(sender)
        A.owed.hello(sender)
        if ledger and not queues.ledger and allowed("helloLedger",3) then
            -- One trailing revision hint covers the whole cooldown, even if
            -- a second returning seat missed the first hint. Never replay a
            -- superseded feed or broadcast award rows without a repair request.
            local advertised=ledger
            probe("ledger",advertised)
            after(3,function()
                if ledger==advertised and not queues.ledger then probe("ledger",advertised) end
            end)
        end
        if known~="0" and A.host() and allowed("helloRound",3) then A.publish(true) end
        if A.me==A.leader and A.shared and tonumber(known)~=A.shared.rev then
            if A.acks[sender] then
                A.acks[sender]=nil
                if A.shared.reviewed then A.shared.reviewed[sender]=nil end
                A.invalidatePlanStatus()
            end
            if not queues.plan and allowed("helloPlan",3) then send("plan",{snapshot=A.shared,i=1}) end
        elseif A.me==A.leader and A.shared then
            repairPin(A.shared)
        end
        return
    end
    local receipt=msg:match("^ack:(%d+)$")
    if receipt and A.shared and tonumber(receipt)==A.shared.rev then
        local unit=A.units[sender]
        local id=A.shared.members[sender]
        if not unit or not id or UnitGUID(unit)~=id or A.unitName(unit)~=sender or not UnitIsGroupLeader("player") then return end
        if not A.acks[sender] then A.acks[sender]=true A.invalidatePlanStatus() repairPin(A.shared) end
        return
    end
    local kind,rev,n,roster=msg:match("^seen:(%a+):(%d+):(%d+):?([%d,]*)$")
    if kind then transfer(sender,kind,tonumber(rev),tonumber(n),nil,nil,roster) return end
    local k,r,list=msg:match("^need:(%a+):(%d+):([%d,]+)$")
    if k then repair(k,tonumber(r),list) return end
    local verb,id,seq,arg=msg:match("^(%a+):([%w%-]+):(%d+):(.*)$")
    if verbs[verb] then receiveAction(sender,verb,id,tonumber(seq),arg,false) return end
    local proof=msg:match("^plan:%d+:1:%d+:[%w%(%)]+:(%d+)$")
    if proof then msg=msg:sub(1,-#proof-2) end
    local typ,v,i,total,piece=msg:match("^(%a+):(%d+):(%d+):(%d+):([%w%(%)]+)$")
    if typ then transfer(sender,typ,tonumber(v),tonumber(total),tonumber(i),piece,nil,proof) end
end
function A.receive(prefix,msg,ch,from)
    if prefix~=A.prefix or A.demo or not ch or type(msg)~="string" or #msg>255 then return end
    if not group or group.channel~=channel() or (ch~="WHISPER" and group.channel~=ch) then return end
    if type(from)~="string" then return end
    local sender=A.resolve((from:gsub("%-$","")))
    if not sender or sender==A.me or not A.liveMember(sender) then return end
    local ok=pcall(receive,msg,sender,ch=="WHISPER")
    if not ok and allowed("notice",5) then A.notice(L["Skipped a broken update. Use /oxr sync to try again."]) end
end
