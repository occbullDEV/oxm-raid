local _,A=...
local N=A.N
local L=A.L

-- Local inspection of the full import. Keep these rows separate from the
-- personal claim index below, which only includes resolved characters.
local reviewCache
local function buildReview(loot,status)
    local view={all={},hard={},sr={},picks=0}
    local ids,names={},{}
    for id in pairs(loot and loot.items or {}) do ids[#ids+1]=id end
    table.sort(ids,function(a,b) return tonumber(a)<tonumber(b) end)
    for _,id in ipairs(ids) do
        local grouped,total,first={},0,#view.sr+1
        local hard=loot.hard[id]==true
        for _,claim in ipairs(loot.items[id]) do
            local key=A.key(claim.name)
            local match=names[key]
            if not match then
                match={player=A.resolve(claim.name)}
                names[key]=match
                if match.player then
                    status[match.player]=false
                    match.alias=key~=A.key(match.player)
                else match.issue=not A.forever and A.short[key]==false and N"Ambiguous" or N"No raid match" end
            end
            -- A realm-qualified name can resolve to the very same text as
            -- an ambiguous short name. Group unresolved names separately.
            local identity=match.player or match
            local sr=claim.origin=="SR"
            if sr then total=total+1 end
            local row=sr and grouped[identity]
            if row then
                row.count=row.count+1
            else
                row={id=tonumber(id),name=claim.name,player=match.player,issue=match.issue,hard=hard,
                    origin=claim.origin or "Rank",tier=claim.tier,os=claim.os,count=1,total=0,note=claim.note or ""}
                view.all[#view.all+1]=row
                if hard then view.hard[#view.hard+1]=row end
                if sr then
                    grouped[identity]=row
                    view.sr[#view.sr+1]=row
                end
            end
            -- A local realm suffix disappears on resolution. Preserve each
            -- imported alias even when several SR picks share one row.
            if match.alias then
                row.reviewAliases=row.reviewAliases or {}
                row.reviewAliases[key]=true
            end
        end
        for i=first,#view.sr do view.sr[i].total=total end
        view.picks=view.picks+total
    end
    return view
end
function A.claimReview(loot)
    if not reviewCache or reviewCache.loot~=loot or reviewCache.units~=A.units or reviewCache.forever~=A.forever then
        local status={}
        reviewCache={loot=loot,units=A.units,forever=A.forever,status=status,view=buildReview(loot,status)}
    end
    -- The game can lose or restore a GUID or connection between roster
    -- events. Recheck just the matched players, once each, without a slot.
    local view,status=reviewCache.view,reviewCache.status
    local dirty=not view.issues
    for player,previous in pairs(status) do
        local issue=A.unavailable(player) or false
        if issue~=previous then dirty=true status[player]=issue end
    end
    if dirty then
        view.issues,view.missing,view.offline={},{},{}
        for _,row in ipairs(view.all) do
            if row.player then row.issue=status[row.player] or nil end
            if row.issue=="Offline" then view.offline[#view.offline+1]=row
            elseif row.issue then view.missing[#view.missing+1]=row end
            if row.issue or row.hard then view.issues[#view.issues+1]=row end
        end
    end
    return view
end

-- One page fits one addon whisper, including worst-case decimal fields.
-- Only the sender's resolved character may be looked up. No player names,
-- notes, other players' ranks or standalone hard reserves go on the wire.
local M={size=6}
A.personal=M
local share,localIndex,pending
local function changed()
    if A.rail and A.rail.tab=="Mine" then A.invalidate() end
end
local function index(loot,only)
    local result={}
    for id,claims in pairs(loot.items) do
        local groups,total={},0
        for _,claim in ipairs(claims) do
            local lane=claim.origin=="SR" and "S" or claim.origin=="LC" and "L" or claim.os and "O" or "M"
            if lane=="S" then total=total+1 end
            local name=A.resolve(claim.name)
            if name and (not only or name==only) then
                local key=lane..claim.tier
                groups[name]=groups[name] or {}
                local row=groups[name][key]
                if not row then
                    row={id=tonumber(id),lane=lane,tier=claim.tier,count=0,hard=loot.hard[id]}
                    groups[name][key]=row
                end
                row.count=row.count+1
            end
        end
        for name,rows in pairs(groups) do
            local list=result[name] or {}
            for _,r in pairs(rows) do
                r.total=r.lane=="S" and total or 0
                list[#list+1]=r
            end
            result[name]=list
        end
    end
    for _,rows in pairs(result) do
        table.sort(rows,function(x,y)
            if x.id~=y.id then return x.id<y.id end
            if x.lane~=y.lane then return x.lane<y.lane end
            return x.tier<y.tier
        end)
    end
    return result
end
function M.stop()
    share=nil
end
function M.reset()
    reviewCache=nil
    share,localIndex,pending,M.view,M.error,M.page,M.localOnly=nil,nil,nil,nil,nil,1,nil
end
function M.sharing()
    if share and (share.loot~=A.db.loot or not A.freshPriorities() or share.roster~=A.councilRoster()) then M.stop() end
    return share~=nil
end
function M.allow(loot,roster)
    if not roster or roster~=A.councilRoster() or loot~=A.db.loot or not A.freshPriorities() then
        return false,L["Group or priorities changed. Check the current import."]
    end
    share={loot=loot,roster=roster,rev=M.revision(),rows=index(loot)}
    return true,L["Everyone can now ask for their own wishes."]
end
function M.localRows()
    if not A.db.loot then return {} end
    if M.sharing() then return share.rows[A.me] or {} end
    if not localIndex or localIndex.loot~=A.db.loot then
        localIndex={loot=A.db.loot,rows=index(A.db.loot,A.me)[A.me] or {}}
    end
    return localIndex.rows
end
-- Whisper answers (Whispers.lua). One player's own reserves and wishes as plain
-- item ids. Council picks, ranks, totals and other players stay out of it.
function M.ownRows(name)
    local loot=A.db.loot
    if not loot or loot.splitChanged or loot.planScope~=A.splitScope() then return end
    local reserves,wishes={},{}
    for _,r in ipairs(index(loot,name)[name] or {}) do
        local list=r.lane=="S" and reserves or r.lane~="L" and wishes
        if list then
            local last=list[#list]
            if last and last.id==r.id then last.count=math.max(last.count,r.count) else list[#list+1]={id=r.id,count=r.count} end
        end
    end
    return reserves,wishes
end
function M.roster()
    localIndex=nil
    if not (pending or M.view or share) then return end
    local scope=share or pending or M.view
    if scope.roster~=M.membership() or not A.liveController(A.controller) then M.reset() end
end
function M.valid(job)
    local p=job.personal
    if GetTime()>=p.expires or not A.units[job.target] then return false end
    if p.host then
        return p==pending and job.target==p.host and A.liveController(p.host) and p.roster==M.membership()
    end
    return p.roster==A.councilRoster() and (not p.share or (p.share==share and M.sharing()))
end
function M.waiting() return pending~=nil end
function M.cancel()
    pending=nil
    changed()
end
function M.request(page,rev)
    local host,roster=A.controller,M.membership()
    if pending or A.host() or not roster or not A.liveController(host) then return end
    local p={host=host,roster=roster,nonce=M.revision(),expires=GetTime()+24,page=page,rev=rev}
    pending,M.error,M.localOnly=p,nil,nil
    local tag=A.splitScope()
    M.send("askmine",{personal=p,target=host,msg="askmine:"..p.nonce..":"..page..":"..rev..(tag and ":"..tag or "")})
    C_Timer.After(24,function()
        if pending==p then
            pending,M.error=nil,L["No reply. Check the master looter's addon version and try again."]
            changed()
        end
    end)
    changed()
end
function M.reply(msg,sender)
    local nonce,page,rev,tag=msg:match("^askmine:(%d+):(%d+):(%d+):([a-f0-9]+)$")
    if not tag then nonce,page,rev=msg:match("^askmine:(%d+):(%d+):(%d+)$")
    elseif not A.validSplitScope(tag) then return end
    if not nonce or #nonce>15 or #page>4 or #rev>15 then return end
    page,rev=tonumber(page),tonumber(rev)
    if page<1 or page>2000 or (rev==0 and page~=1) then return end
    local seat=(A.units[sender] or ""):match("(%d+)$")
    local roster=A.councilRoster()
    if not seat or not roster then return end
    local ticket={roster=roster,expires=GetTime()+20}
    local data="off"
    if tag~=A.splitScope() then data="split"
    elseif M.sharing() then
        local rows=share.rows[sender] or {}
        local first=(page-1)*M.size+1
        if rev~=0 and rev~=share.rev then data="changed"
        elseif page==1 or first<=#rows then
            ticket.share=share
            data=share.rev..":"..page..":"..#rows..":"
            for i=first,math.min(first+M.size-1,#rows) do
                local r=rows[i]
                data=data..r.id..r.lane..r.tier..","..r.count..","..r.total..","..(r.hard and 1 or 0)..";"
            end
        else return end
    end
    M.send("mine"..seat,{personal=ticket,target=sender,msg="mine:"..nonce..":"..data})
end
function M.receive(msg,sender)
    local p=pending
    if not p or sender~=p.host or not M.valid({personal=p,target=sender}) then return end
    local nonce,data=msg:match("^mine:(%d+):(.*)$")
    if nonce~=tostring(p.nonce) then return end
    if data=="off" or data=="changed" or data=="split" then
        pending,M.view=nil,nil
        M.error=data=="split" and L["You are in a different raid group. Sync the raid plan and try again."]
            or data=="off" and L["Ask the master looter to allow requests in My wishes."] or L["The master looter changed the list. Ask for a fresh copy."]
        changed()
        return
    end
    local rev,page,total,raw=data:match("^(%d+):(%d+):(%d+):(.*)$")
    if not rev or #rev>15 or #page>4 or #total>5 then return end
    rev,page,total=tonumber(rev),tonumber(page),tonumber(total)
    if rev<1 or (p.rev~=0 and p.rev~=rev) or p.page~=page or total>12000 then return end
    local rows={}
    local n=math.min(M.size,total-(page-1)*M.size)
    if n<1 and (page~=1 or total~=0) then return end
    for i=1,n do
        local id,lane,tier,count,sr,hard,pos=raw:match("^(%d+)([LMOS])(%d+),(%d+),(%d+),([01]);()")
        if not id then return end
        id,tier,count,sr=tonumber(id),tonumber(tier),tonumber(count),tonumber(sr)
        if id<1 or id>99999999 or tier>9999 or count<1 or count>12000 or sr>12000
            or (lane=="S" and sr<count) or (lane~="S" and sr~=0) then return end
        rows[i]={id=id,lane=lane,tier=tier,count=count,total=sr,hard=hard=="1"}
        raw=raw:sub(pos)
    end
    if raw~="" then return end
    local view={roster=p.roster,host=sender,rev=rev,page=page,total=total,rows=rows}
    pending,M.view,M.error=nil,view,nil
    C_Timer.After(60,function()
        if M.view==view then
            M.view=nil
            if not pending then M.error=L["This copy is too old. Ask for a fresh one."] end
            changed()
        end
    end)
    changed()
end
