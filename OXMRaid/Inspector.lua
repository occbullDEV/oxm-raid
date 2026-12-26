local _,A=...
local N=A.N
local L=A.L
local UnitGUID=A.safe.UnitGUID
local W=A.W
local c=W.c
local pane
-- A revoked feed is different from a player with no shared awards.
-- Never fall back to this client's local history for another host's vote.
local function sharedAwards(name,item)
    local totals=A.sharedTotals()
    if not totals then return end
    local stats=totals.byKey[A.key(name)]
    if not stats then return 0,0 end
    return stats.total,stats.items[item] or 0,stats
end
A.sharedAwards=sharedAwards
function A.awardCounts(stats)
    if not stats then return L["0 MS    0 OS    0 BIS"] end
    return L("{1} MS",stats.MS).."    "..L("{1} OS",stats.OS).."    "..L("{1} BIS",stats.BIS)
end
local function label(x,y,w,h,size,align,face)
    return W.label(pane,x,y,w,h,size,align,face)
end
local function build(f)
    pane=CreateFrame("Frame",nil,f)
    local p=pane
    W.position(p,583,134,267,366)
    p.card=W.card(p,0,0,267,366)
    p.edge=W.rect(p,13,12,40,40,c.line)
    p.art=label(14,13,38,38,12)
    p.title=label(64,7,192,29,16,nil,"title")
    p.sub=label(64,31,188,21,13)
    p.summary=label(14,73,239,24,12,nil,"title")
    p.voters=W.button(pane,14,70,113,27,"",nil,nil,12)
    p.compare=W.button(pane,140,70,113,27,"",nil,nil,12)
    p.value=label(14,73,239,24,12,"RIGHT","title")
    p.progress={}
    for i=1,10 do p.progress[i]=W.rect(p,14+(i-1)*24,102,22,4,c.line) end
    p.name=label(14,110,239,27,16)
    p.info=label(14,135,239,21,14)
    p.recent=label(14,156,239,20,12)
    p.rule=W.rect(p,14,180,239,1,c.line)
    p.heading=label(14,183,239,24,12,nil,"title")
    p.toggle=W.button(p,140,183,113,24,"",nil,nil,12)
    p.breakdown=label(14,209,239,20,13,nil,"title")
    p.wins={}
    for i=1,3 do
        local row=CreateFrame("Frame",nil,p)
        W.position(row,14,230+(i-1)*44,239,40)
        row.icon=W.label(row,0,3,34,34,12)
        row.title=W.label(row,39,0,165,20,13)
        row.reason=W.label(row,204,0,35,20,12,"RIGHT","title")
        row.info=W.label(row,39,20,200,20,12)
        p.wins[i]=row
    end
    p.empty=label(14,230,239,104,14)
    p.empty:SetWordWrap(true)
    p.details,p.states={},{}
    for i=1,5 do
        p.details[i]=label(14,209+27*(i-1),239,27,14)
        p.states[i]=label(154,209+27*(i-1),99,27,12,"RIGHT","title")
    end
    p.note=label(14,288,238,65,13)
    p.note:SetWordWrap(true)
    p.notesTitle=label(14,267,235,20,12,nil,"title")
end
-- During a vote the player is the headline, so the lower half moves up.
local function place(p,up)
    if p.up==up then return end
    p.up=up
    W.position(p.recent,14,156-up,239,20)
    W.position(p.rule,14,180-up,239,1)
    W.resize(p.toggle,140,183-up,113,24)
    W.position(p.breakdown,14,209-up,239,20)
    for i,row in ipairs(p.wins) do W.position(row,14,230-up+(i-1)*44,239,40) end
    W.position(p.empty,14,230-up,239,104)
    for i,t in ipairs(p.states) do W.position(t,154,209-up+27*(i-1),99,27) end
    W.position(p.note,14,288-up,238,65+up)
    W.position(p.notesTitle,14,267-up,235,20)
end
local function clearRow(row)
    row:Hide()
    W.text(row.icon,"")
    W.text(row.title,"")
    W.text(row.reason,"")
    W.text(row.info,"")
end
local function clearAwards(p,keepSummary)
    if not keepSummary then
        p.recent:Hide()
        W.text(p.recent,"")
    end
    if not p.breakdown:IsShown() and not p.empty:IsShown() then return end
    p.breakdown:Hide()
    W.text(p.breakdown,"")
    p.empty:Hide()
    W.text(p.empty,"")
    for _,row in ipairs(p.wins) do clearRow(row) end
end
local function paintAwards(p,r,name)
    local host=r.host==A.me
    local lookup=host and A.recentAwards or sharedAwards
    local wins,copies,stats=lookup(name,r.item)
    local source=host and L["Last 7 days"] or L["Last 40 awards"]
    local suffix=copies and copies>0 and W.ink(c.amber,"   "..L("{1} same ID",copies)) or ""
    W.text(p.recent,wins and W.ink(c.quiet,source).."   "..L("{1} {1|award|awards}",wins)..suffix
        or W.ink(c.dim,L["Raid award sharing is off"]))
    p.recent:Show()
    if not p.showWins then return end
    W.text(p.breakdown,wins and A.awardCounts(stats) or "")
    p.breakdown:SetShown(wins~=nil)
    if not wins or wins==0 then
        W.text(p.empty,not wins and L["Sharing is off."].."\n\n"..L["The master looter can turn it on in"].."\n"..L["History → Raid awards."]
            or host and L["No awards for this player in the last seven days."]
            or L["No awards for this player in the last 40 shared drops."])
        p.empty:Show()
    else p.empty:Hide() end
    for i,row in ipairs(p.wins) do
        local e=stats and stats.latest[i]
        if e then
            W.text(row.icon,W.item(e.item,30))
            W.text(row.title,W.ink(W.itemColor(e.item,e.quality),e.title or A.itemName(e.item)))
            W.text(row.reason,W.ink(c.amber,L[e.response or e.reason]))
            W.text(row.info,W.ink(c.quiet,L.date("%d %b  %H:%M",e.at).."   #"..e.item)
                ..(e.item==r.item and W.ink(c.amber,"   "..L["Same ID"]) or ""))
            row:Show()
        else clearRow(row) end
    end
end
-- Feed updates must not rebind the voter list or move keyboard focus.
function A.refreshSharedAwards()
    A.players.refreshAwards()
    if not pane or not pane:IsShown() then return end
    if not A.active or not A.choice then clearAwards(pane)
    elseif A.active.host~=A.me then paintAwards(pane,A.active,A.choice) end
end
function A.hideInspector()
    if pane and pane:IsShown() then
        clearAwards(pane)
        pane:Hide()
    end
end
function A.inspect(f,d,view)
    local r,votes,n,total=view.round,view.votes,view.replies,view.total
    if not pane then
        build(f)
        -- Closing the whole window also pauses incoming UI refreshes.
        pane:SetScript("OnHide",function(p) clearAwards(p) end)
    end
    local p=pane
    local up=r and 42 or 0
    place(p,up)
    -- Hiding the parent resets hover and press state on all of its
    -- buttons. Keep the panel mounted across replies and votes.
    f.inspectorBound=true
    p:Show()
    p.summary:SetShown(not r)
    if not r then p.voters:Hide() end
    local color=W.itemColor(d.item,d.quality)
    W.paint(p.edge,color)
    W.text(p.art,W.item(d.item,38))
    W.text(p.title,W.ink(color,d.title))
    local origin=not r and d.originSlot
    if r and r.host==A.me and r.source=="Bag" and A.drop then origin=A.drop.originSlot end
    W.text(p.sub,W.ink(c.dim,(origin and L("From slot {1}",origin).."  ·  " or "")..L("Item {1}",d.item)))
    if r and (r.rollNo or r.rolling) then
        local high,count=A.rollTop(r)
        local status
        if r.rolling then
            status=(r.finalists and L["Roll again"] or r.rollScope=="slot" and L["Can loot it"] or
                r.rollScope=="main" and L["Main spec"] or r.rollScope and L["Selected roll"] or L["Open roll"]).."    "..A.rollCommand(r)
        elseif count>1 then
            status=L("{1} tied at {2}",count,high)..((r.rollNo or 0)>=A.rollLimit and "    /    "..L["Limit reached"] or "")
        elseif count==1 then status=L["Highest roll"].."    "..high
        else status=L["No rolls received"] end
        W.text(p.sub,W.ink(count==1 and not r.rolling and c.mint or c.amber,status))
    end
    local function detail(i,s,state)
        local t=p.details[i]
        t.used=true
        W.position(t,14,209-up+27*(i-1),state and 139 or 239,27)
        if state then
            W.text(p.states[i],state)
            p.states[i]:Show()
        else p.states[i]:Hide() end
        W.text(t,s)
        t:Show()
    end
    local name=r and A.choice
    local viewId=r and (r.viewId or r.id)
    if p.viewId~=viewId then p.viewId,p.showWins=viewId,false end
    W.position(p.heading,14,183-up,name and 122 or 239,24)
    if name then
        -- Both labels perform the same toggle. Keep keyboard focus here
        -- across a repaint, but reject clicks aimed at a previous player.
        local guid=not A.demo and A.units[name] and UnitGUID(A.units[name])
        p.toggle.oxAction="Loot/recent/"..r.id.."/"..name.."/"..(guid or "")
        W.bind(p.toggle,p.showWins and L["Back to details"] or L["Recent loot"],function()
            p.showWins=not p.showWins
            A.refresh()
        end,p.showWins and c.active or c.raised,p.showWins and L["Back to the player details"] or L["Show up to three recent awards"])
    elseif not r and (#view.claims>0 or view.hard) then
        W.position(p.heading,14,183,122,24)
        p.toggle.oxAction="Loot/claims/"..d.id
        W.bind(p.toggle,L["Everyone"],function() A.lookupItem(d.item) end,c.raised,L["See everyone who wants this item."])
    else p.toggle:Hide() end
    if not name or not p.showWins then clearAwards(p,name~=nil) end
    local showNote=false
    if not r then
        local claims,hard=view.claims,view.hard
        local seen={}
        n,total=0,0
        for _,claim in ipairs(claims) do
            local who=A.resolve(claim.name)
            local key=A.key(who or claim.name)
            if not seen[key] then
                seen[key]=true
                total=total+1
                if who then n=n+1 end
            end
        end
        W.text(p.summary,W.ink(c.dim,L["Wanted by, in group"]))
        W.text(p.value,n.." / "..total)
        local location=d.slot and L("Loot slot {1}",d.slot) or d.roll and L["Group roll"] or view.source
        W.text(p.name,d.award and W.person(d.award.player,A.same(d.award.player,A.me)) or W.ink(c.pearl,location))
        W.text(p.info,view.conflict and W.ink(c.red,L["Last one not handed over yet"])
            or d.award and W.ink(c.quiet,L["Handed over?"]) or hard and W.ink(c.red,A.hardLabel(d.item,N"Hard reserve"))
            or view.lc and view.lc.detail
            or view.lc and d.slot and A.master and A.window and A.host() and W.ink(c.quiet,L["See Council picks for each slot"])
            or W.ink(c.quiet,view.selected and L["Selected copy"] or L["Use View to compare copies"]))
        W.text(p.heading,W.ink(c.dim,view.splitIssue and L["Other raid group"] or A.db.stale and L["Update the list"] or L["Wanted by"]))
        if view.splitIssue then
            detail(1,W.ink(c.quiet,view.splitIssue=="Other raid group" and L["Check the original loot list."] or L["Import this raid's loot list."]))
        elseif #claims==0 then detail(1,W.ink(c.quiet,L["Nobody wishes for this item."])) end
        -- Put up to four distinct outstanding winners in the compact preview.
        -- All claims retains the original export order, including repeats.
        local preview=view.lc and view.lc.preview or claims
        if preview~=claims and #preview<4 then
            local shown={}
            for _,claim in ipairs(preview) do shown[claim]=true end
            for _,claim in ipairs(claims) do
                if not shown[claim] then preview[#preview+1]=claim end
                if #preview==4 then break end
            end
        end
        for i=1,(#claims>5 and 4 or #claims) do
            local claim=preview[i]
            local council=claim.origin=="LC"
            local source=council and L["Pick"] or claim.origin=="SR" and "SR" or "#"..claim.tier
            local state=council and A.claimState(claim.name,d.item,hard,view.copies,view.conflict,claim.origin)
                or W.ink(c.dim,claim.os and "OS" or "MS")
            detail(i,W.ink(c.amber,source).."   "..W.person(A.resolve(claim.name) or claim.name,false),state)
        end
        if #claims>5 then detail(5,W.ink(c.quiet,L("+ {1} more in Priorities",(#claims-4)))) end
    else
        W.bind(p.voters,L["View voters"],A.settings.openVoters,c.raised,L["Check council roles and votes for this round."])
        W.text(p.value,L("{1} / {2} replies",n,total))
        A.players.bind(f,n,total,p)
        W.text(p.name,"")
        local class=name and W.class(name)
        local ink=W.classColors[class] or c.pearl
        W.paint(p.edge,name and ink or c.line)
        W.text(p.art,W.icon(A.classArt[class] or name and "circle-user-round" or "users",name and 38 or 26))
        W.text(p.title,name and W.ink(ink,name)..(A.same(name,A.me) and W.ink(c.you,"   "..L["YOU"]) or "") or L["Pick a player"])
        local status=p.sub.current
        local restricted=r.private and r.host~=A.me
        local first=A.waitForMyVote(r)
        local count=first and "    "..L["Vote to reveal"] or restricted and "" or "     "..L("{1} {1|vote|votes}",votes[name] or 0)
        W.text(p.info,"")
        W.text(p.sub,(r.rollNo or r.rolling) and not name and status or W.ink(c.quiet,name and ((L[r.replies[name] or "Waiting"])..count..(r.votes[A.me]==name and "    "..L["Your vote"] or "")) or restricted and L["Replies and rolls are public."] or L["Compare gear and notes here."]))
        if name then paintAwards(p,r,name) end
        if name and p.showWins then
            W.text(p.heading,W.ink(c.dim,r.host==A.me and L["Last 7 days"] or L["Raid awards"]))
        elseif restricted and name~=A.me then
            W.text(p.heading,W.ink(c.dim,L["Master looter only"]))
            local first,second=L("Votes, notes and gear\ngo to {1}.",r.host):match("^([^\n]*)\n?(.*)$")
            detail(1,first)
            detail(2,second)
            if r.votes[A.me]=="!" then detail(4,W.ink(c.amber,L["You chose No vote"]))
            elseif r.votes[A.me] then detail(4,W.ink(c.mint,L["Your vote"].."    "..r.votes[A.me])) end
        elseif name then
            W.text(p.heading,W.ink(c.dim,L["Wearing"]))
            local a,b=A.parseGear(r.gear[name])
            if not a or a+b==0 then detail(1,W.ink(c.dim,a and L["Empty slots"] or L["No equipment reported"])) end
            local i=0
            for _,id in ipairs({a,b}) do
                if id>0 then
                    i=i+1
                    detail(i,W.item(id,22).."   "..W.ink(W.itemColor(id),A.itemName(id)))
                end
            end
            showNote=true
            W.text(p.notesTitle,W.ink(c.dim,L["Note"]))
            W.text(p.note,r.notes[name] and r.notes[name]~="" and r.notes[name] or W.ink(c.dim,L["No note"]))
        elseif first then
            W.text(p.heading,W.ink(c.dim,L["Vote first"]))
            detail(1,L["Vote to reveal the results."])
        else
            W.text(p.heading,W.ink(c.dim,L["Council votes"]))
            local council={}
            for who in pairs(A.officers) do if A.canVote(r,who) then council[#council+1]=who end end
            table.sort(council)
            for i=1,math.min(5,#council) do
                local officer=council[i]
                local vote=r.votes[officer]
                detail(i,W.person(officer,false).."    "..(vote=="!" and W.ink(c.quiet,L["No vote"])
                    or vote and W.ink(c.mint,L["Voted"]) or W.ink(c.dim,L["Waiting"])))
            end
        end
    end
    p.note:SetShown(showNote)
    p.notesTitle:SetShown(showNote)
    p.value:SetShown(not f.canCompare)
    if not f.canCompare then p.compare:Hide() end
    for i,t in ipairs(p.details) do
        if not t.used then t:Hide() p.states[i]:Hide() end
        t.used=nil
    end
    for i,t in ipairs(p.progress) do
        W.paint(t,total>0 and i<=math.floor(n*10/total+.5) and (n==total and c.mint or c.accent) or c.line)
    end
end
