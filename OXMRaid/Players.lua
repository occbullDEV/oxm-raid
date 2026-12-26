local _,A=...
local N=A.N
local L=A.L
local UnitGUID=A.safe.UnitGUID
local W=A.W
local c=W.c
local Grid={}
A.players=Grid
local box,round,pick,filter,anchor,second,paint,current
local groups={N"All","MS","BIS","OS",N"Pass",N"Waiting"}
local status
local statuses={N"Any status",N"On the list",N"Council picks",N"To hand over",N"Same ID",N"Check",N"No wins",N"Won loot"}
local hints={
    N"Show everyone with the selected response.",
    N"Wishlist, soft reserve or council pick for this item. Each player counts once.",
    N"Picked by your loot council on OXM. Check each copy before awarding.",
    N"This player was awarded another copy that is not handed over yet.",
    N"This character received the same item ID in the master looter's last seven days of history.",
    N"Offline, not eligible for this copy, or waiting for the game to confirm the slot or character.",
    N"No confirmed MS, OS or BIS awards in the master looter's history of the last seven days.",
    N"At least one confirmed MS, OS or BIS award in the master looter's history of the last seven days."
}

function Grid.visible() return round~=nil end

-- Only narrow the rows. The inspector, reply progress, roll results and LC
-- checks continue to use the whole decision. Keep the host's claims local.
local rowTips={
    All=N"Show the full group in priority order.",
    Wants=N"Players who replied MS, BIS or OS. Check who can get it before awarding.",
    ["On the list"]=N"Players with a wish, a reserve or a council pick for this item.",
    Passed=N"Players who replied Pass.",
    Votes=N"Players with at least one valid vote. This counts players, not votes.",
    ["My vote"]=N"Only the player you voted for. Other votes are private.",
    ["MS + BIS"]=N"Players who replied MS or BIS.",
    Waiting=N"Group members without a response, including offline players."
}
local function makeBar(f)
    local bar=CreateFrame("Frame",nil,f)
    bar.rows,bar.scratch={},{}
    W.position(bar,22,130,548,27)
    for i=1,5 do
        local b=W.button(bar,(i-1)*110,0,108,27,"",nil,nil,13)
        b.pick=function()
            if bar.index==i then return end
            bar.index,bar.changed=i,true
            A.refresh()
        end
        bar[i]=b
    end
    bar.empty=W.label(bar,0,133,548,32,14,"CENTER")
    f.candidateBar=bar
    return bar
end
function Grid.narrow(f,r,names,totals,newRound,jump)
    local bar=f.candidateBar
    if newRound then bar.index,bar.changed=1,nil end
    local host=r.host==A.me
    local private=r.private and not host or A.waitForMyVote(r)
    local fourth=private and (A.canVote(r,A.me) and N"My vote" or N"MS + BIS") or N"Votes"
    local labels={N"All",N"Wants",host and N"On the list" or N"Passed",fourth,N"Waiting"}
    local counts={#names,0,0,0,0}
    if bar.key and bar.key~=labels[bar.index] and not bar.changed then
        bar.index,bar.changed=1,true
    end
    local index=bar.index
    -- Preserve the previous order for scroll anchoring. Reuse both arrays
    -- across reply bursts and only swap them when the visible order changes.
    local rows,scratch=bar.rows,bar.scratch
    local matches=0
    local found,dirty
    for _,entry in ipairs(names) do
        local n=entry.name
        local reply=r.replies[n]
        local main=reply=="MS" or reply=="BIS"
        local wants=main or reply=="OS"
        local third=host and r.tiers[n] or not host and reply=="Pass"
        local fourthMatch
        if fourth=="Votes" then fourthMatch=(totals[n] or 0)>0
        elseif fourth=="My vote" then fourthMatch=r.votes[A.me]==n
        else fourthMatch=main end
        if wants then counts[2]=counts[2]+1 end
        if third then counts[3]=counts[3]+1 end
        if fourthMatch then counts[4]=counts[4]+1 end
        if not reply then counts[5]=counts[5]+1 end
        if index==2 and wants or index==3 and third or index==4 and fourthMatch or index==5 and not reply then
            matches=matches+1
            scratch[matches]=entry
            if rows[matches]~=entry then dirty=true end
            if n==A.choice then found=true end
        end
    end
    for j=#scratch,matches+1,-1 do scratch[j]=nil end
    if dirty or #rows~=matches then
        bar.rows,bar.scratch=scratch,rows
        rows=scratch
    end
    -- A live reply can remove the player being compared from Waiting.
    -- Follow them to All, but never override a deliberate filter change.
    if anchor and index~=1 and not found and not bar.changed and not newRound
        and r==A.active and current() and A.liveMember(anchor) and (not second or A.liveMember(second)) then
        jump=true
    end
    if index==1 or jump and not found then
        index,rows=1,names
    elseif A.choice and not found then
        A.choice=nil
    end
    local changed=bar.changed or jump
    bar.index,bar.key,bar.changed=index,labels[index],nil
    for i,label in ipairs(labels) do
        local b=bar[i]
        b.oxAction="candidates/"..r.id.."/"..label
        W.bind(b,L[label].."   "..counts[i],b.pick,i==index and c.active or c.panel,L[rowTips[label]])
    end
    bar.empty:SetShown(#rows==0)
    if #rows==0 then W.text(bar.empty,W.ink(c.quiet,L["No matches. Choose All to see everyone."])) end
    bar:Show()
    f.councilList=true
    return rows,changed
end

function Grid.close()
    if not round then return end
    round,pick,anchor,second=nil,nil,nil,nil
    for _,b in ipairs(box.rows) do
        b.tier,b.Claims,b.response=nil,nil,nil
    end
    box:Hide()
end

-- Keep alphabetical slots fixed, including during a reply burst. A filter
-- highlights matches in place so a new reply cannot move a click target.
current=function()
    if not round or not A.active or round~=A.active.id then return false end
    if box.item~=A.active.item or box.host~=A.active.host or box.hostGuid~=A.active.hostGuid then return false end
    if anchor and (A.choice~=anchor or A.active.call) then return false end
    local count=0
    for _ in pairs(A.units) do count=count+1 end
    if count~=#box.names then return false end
    for _,n in ipairs(box.names) do
        if not A.units[n] or not A.demo and (box.guid[n]~=UnitGUID(A.units[n]) or A.unitName(A.units[n])~=n) then return false end
    end
    return true
end
-- Comparison only navigates. Vote, award and trade still require the normal
-- council actions, including a fresh slot check on the selected character.
local function review(name)
    if not name or not current() then Grid.close() return end
    local select=pick
    Grid.close()
    select(name)
end
local function choose(b)
    if not anchor then review(b.name)
    elseif anchor~=b.name then second=b.name paint() end
end
local function comparison()
    local p=CreateFrame("Frame",nil,box)
    box.pair=p
    W.position(p,88,44,856,524)
    W.rect(p,0,0,856,524,c.base)
    W.rect(p,0,0,856,2,c.amber)
    p.title=W.label(p,20,13,545,36,19,nil,"title")
    p.context=W.label(p,20,52,816,22,13)
    W.button(p,590,18,145,30,L["Change player"],function() second=nil paint() end)
    W.button(p,743,18,93,30,L["Close"],Grid.close)
    for i=1,2 do
        local card=CreateFrame("Frame",nil,p)
        p[i]=card
        W.position(card,20+(i-1)*414,88,402,416)
        W.rect(card,0,0,402,416,c.panel)
        local function label(y,h,size,face)
            return W.label(card,16,y,370,h,size,nil,face)
        end
        card.name=label(9,31,18,"title")
        card.state=label(40,23,15)
        card.claim=label(64,22,14)
        card.history=label(87,22,14)
        card.breakdown=label(110,22,14)
        W.rect(card,16,140,370,1,c.line)
        W.text(label(148,19,12,"title"),W.ink(c.amber,L["Equipped"]))
        card.gear={label(171,32,14),label(206,32,14)}
        W.rect(card,16,245,370,1,c.line)
        W.text(label(257,20,12,"title"),W.ink(c.amber,L["Raider note"]))
        card.note=label(281,76,14)
        card.note:SetWordWrap(true)
        card.button=W.button(card,16,369,370,32,"")
        card.pick=function() review(card.player) end
    end
    return p
end
local function awards(card,name,r)
    local host=r.host==A.me
    local lookup=host and A.recentAwards or A.sharedAwards
    local wins,copies,stats=lookup(name,r.item)
    local source=host and L["Last 7 days"] or L["Last 40 awards"]
    W.text(card.history,wins and W.ink(c.quiet,source).."    "..L("{1} {1|award|awards}",wins)
        ..W.ink(copies>0 and c.amber or c.dim,"    "..L("{1} same ID",copies)) or W.ink(c.dim,L["Raid award sharing is off"]))
    W.text(card.breakdown,wins and A.awardCounts(stats) or "")
end
function Grid.refreshAwards()
    if not second then return end
    if not current() then Grid.close() return end
    awards(box.pair[1],anchor,A.active)
    awards(box.pair[2],second,A.active)
end
local function renderCard(card,name,r)
    local host=r.host==A.me
    local restricted=r.private and not host
    local hidden=restricted and name~=A.me
    local response=r.replies[name] or N"Waiting"
    local status=W.ink(response=="Waiting" and c.amber or response=="Pass" and c.quiet or c.mint,L[response])
    if not restricted and not A.waitForMyVote(r) then
        local count=0
        for voter,target in pairs(r.votes) do
            if target==name and A.canVote(r,voter,name) then count=count+1 end
        end
        status=status.."    "..L("{1} {1|vote|votes}",count)
    end
    if r.votes[A.me]==name then status=status..W.ink(c.mint,"    "..L["Your vote"]) end
    if r.scores[name] then status=status.."    "..L("Roll {1}",r.scores[name]) end
    W.text(card.name,W.person(name,name==A.me))
    W.text(card.state,status)
    local issue=host and A.unavailable(name,r)
    local claim=host and (r.stale and W.ink(c.amber,L["Refresh priorities"]) or r.hard and W.ink(c.amber,L["Hard reserve"])
        or r.tiers[name] and Grid.priority(r.tiers[name]) or W.ink(c.quiet,L["Not on the list"])) or W.ink(c.quiet,L["Master looter checks"])
    if r.copies[name] then claim=claim..W.ink(c.amber,"    "..L("{1} not handed over",r.copies[name])) end
    if issue then claim=claim..W.ink(c.amber,"    "..L[issue]) end
    W.text(card.claim,claim)
    awards(card,name,r)
    local a,b
    if not hidden then a,b=A.parseGear(r.gear[name]) end
    local function gear(id)
        return W.item(id,24).."    "..W.ink(W.itemColor(id),A.itemName(id))..W.ink(c.dim,"    #"..id)
    end
    W.text(card.gear[1],hidden and W.ink(c.dim,L["Only the master looter sees it"]) or not a and W.ink(c.dim,L["No equipment reported"])
        or a+b==0 and W.ink(c.dim,L["Empty slots"]) or gear(a>0 and a or b))
    W.text(card.gear[2],a and a>0 and b>0 and gear(b) or "")
    local note=not hidden and r.notes[name]
    W.text(card.note,hidden and W.ink(c.dim,L["Only the master looter sees it"]) or note and note~="" and note or W.ink(c.dim,L["No note"]))
    card.player=name
    card.button.oxAction="review/"..round.."/"..name.."/"..(box.guid[name] or "")
    W.bind(card.button,L("Review {1}",name),card.pick,c.raised,L["Select this player. This does not vote or award."])
end
-- A character may be in several groups. Count each person once per filter,
-- using only this drop's host data. Never consult a peer's imported lists.
local function statusLine(b,n,r)
    local t,pending,issue=r.tiers[n],r.copies[n],A.unavailable(n,r)
    local wins,copies=A.recentAwards(n,r.item)
    b["No wins"],b["Won loot"]=wins==0,wins>0
    b["On the list"],b["Council picks"],b["To hand over"],b["Same ID"],b.Check=not not t,not not (t and t.saved),not not pending,copies>0,not not issue
    if b.tier==t and b.issue==issue and b.pending==pending and b.copies==copies then return end
    b.tier,b.issue,b.pending,b.copies=t,issue,pending,copies
    local parts={}
    if issue then parts[#parts+1]=W.ink(c.amber,L[issue]) end
    if pending then parts[#parts+1]=W.ink(c.amber,L("{1} to hand over",pending)) end
    if copies>0 then parts[#parts+1]=W.ink(c.quiet,L("{1} same ID",copies)) end
    if t then parts[#parts+1]=Grid.priority(t) end
    b.info=table.concat(parts,"   ")
end
local function showPlayer(b,n,r,response,match,filtered,i)
    local selected=n==A.choice
    local rowColor=i%2==1 and c.alt or c.panel
    local background=selected and c.selected or match and rowColor or c.charcoal
    local info=r.host==A.me and b.info or ""
    local hasInfo=info~=""
    if b.hasInfo~=hasInfo then
        b.hasInfo=hasInfo
        W.position(b.txt,9,0,151,hasInfo and 21 or 38)
        W.position(b.state,161,0,57,hasInfo and 21 or 38)
    end
    if b.response~=response or b.detail~=info then
        b.response,b.detail=response,info
        b.hint=n.."   /   "..L[response]..(hasInfo and "\n"..info or "")
    end
    local bright=match or selected
    local color=response=="Waiting" and c.amber or response=="Pass" and c.quiet or c.mint
    W.bind(b,bright and b.person or b.dim,n~=anchor and b.pick or nil,background,b.hint)
    W.text(b.state,W.ink(bright and color or c.dim,L[response]))
    W.text(b.extra,bright and info or "")
    b.mark:SetShown(selected or (filtered and match))
    W.paint(b.mark,selected and c.amber or c.mint,1)
end
paint=function()
    if not current() then Grid.close() return end
    -- A grid opened after the game reassigned a unit may already have the
    -- replacement's GUID. Check both players against the roster on file.
    if (anchor and not A.liveMember(anchor)) or (second and not A.liveMember(second)) then
        Grid.close()
        A.notice(L["Roster changed. Check the players and compare again."])
        return
    end
    local r=A.active
    box.grid:SetShown(not second)
    if box.pair then box.pair:SetShown(second~=nil) end
    if second then
        local p=box.pair or comparison()
        W.text(p.title,W.item(r.item,28).."    "..W.ink(W.itemColor(r.item,r.quality),r.title or A.itemName(r.item))..W.ink(c.dim,"    #"..r.item))
        W.text(p.context,W.ink(c.quiet,r.private and L["Private votes"].."    /    "..L["Votes, notes and gear go to the master looter."] or L["Review only selects a player. It does not vote or award."]))
        renderCard(p[1],anchor,r)
        renderCard(p[2],second,r)
        return
    end
    local host=r.host==A.me
    local counts={All=0}
    local filtered=filter~="All" or status~=statuses[1]
    local matched=0
    for i,n in ipairs(box.names) do
        local b=box.rows[i]
        local response=r.replies[n] or N"Waiting"
        local match=n~=anchor and (filter=="All" or filter==response)
        if n~=anchor then
            counts.All=counts.All+1
            counts[response]=(counts[response] or 0)+1
        end
        if host then
            statusLine(b,n,r)
            if match then
                for j,label in ipairs(statuses) do
                    if j==1 or b[label] then counts[label]=(counts[label] or 0)+1 end
                end
                match=status==statuses[1] or b[status]
            end
        end
        if match then matched=matched+1 end
        showPlayer(b,n,r,response,match,filtered,i)
    end
    for i,label in ipairs(groups) do
        local b=box.filters[i]
        W.bind(b,L[label].."   "..(counts[label] or 0),b.pick,label==filter and c.active or c.panel)
    end
    if host then
        for i,label in ipairs(statuses) do
            local b=box.statuses[i]
            W.bind(b,L[label].."   "..(counts[label] or 0),b.pick,label==status and c.active or c.panel,L[hints[i]])
        end
    end
    local summary=filtered and W.ink(matched==0 and c.amber or c.mint,L("{1} of {2} match",matched,counts.All)).."    " or ""
    if status=="No wins" or status=="Won loot" then summary=summary..W.ink(c.quiet,L["Last 7 days"]).."    " end
    local hint=anchor and L["Choose a second player to compare."] or L["Choose any player to review. This won’t cast a vote."]
    if matched==0 then hint=L["Clear a filter to see more players. You can still select any available name."] end
    if host and r.stale then hint=L["Priorities may be out of date. Refresh before awarding."]
    elseif host and r.hard then hint=L["Hard reserve. Check the item before awarding."]
    elseif host and r.conflict then hint=L["An earlier copy is not handed over yet. Check it before awarding."] end
    W.text(box.hint,summary..hint)
end
local function create(shell,scale)
    box=CreateFrame("Frame",nil,shell)
    box:SetFrameLevel(shell:GetFrameLevel()+22)
    box.oxLayer,box.oxDialog=30,"All players"
    if box.SetScale then box:SetScale(scale) end
    W.position(box,0,0,1032,612)
    box:EnableMouse(true)
    W.rect(box,0,0,1032,612,"05070a",.78)
    box.grid=CreateFrame("Frame",nil,box)
    W.position(box.grid,0,0,1032,612)
    box.panel=W.rect(box.grid,34,26,964,560,c.base)
    box.rule=W.rect(box.grid,34,26,964,2,c.amber)
    box.heading=W.label(box.grid,54,38,235,32,20)
    W.text(box.heading,L["All players"])
    box.hint=W.label(box.grid,54,543,910,33,14)
    box.rows,box.filters,box.statuses={},{},{}
    for i,label in ipairs(groups) do
        local b=W.button(box.grid,54+(i-1)*155,82,149,32,"")
        b.oxAction="filter/"..label
        b.pick=function() filter=label paint() end
        box.filters[i]=b
    end
    for i,label in ipairs(statuses) do
        local b=W.button(box.grid,54+(i-1)*116,93,112,32,"",nil,nil,13)
        b.oxAction="status/"..label
        b.pick=function() status=status==label and statuses[1] or label paint() end
        box.statuses[i]=b
    end
    box.back=W.button(box.grid,887,40,91,30,L["Back"],Grid.close)
end
local function open(shell,scale,select,first)
    if not A.active then return end
    if not box then create(shell,scale) end
    round,pick,filter,status=A.active.id,select,N"All",statuses[1]
    anchor,second=first,nil
    box.item,box.host,box.hostGuid=A.active.item,A.active.host,A.active.hostGuid
    box.oxDialog=anchor and "Compare players" or "All players"
    W.text(box.heading,anchor and L["Compare with"].."    "..W.person(anchor,anchor==A.me) or L["All players"])
    box.names,box.guid={},{}
    for n,u in pairs(A.units) do
        box.names[#box.names+1]=n
        box.guid[n]=not A.demo and UnitGUID(u)
    end
    table.sort(box.names)
    local host=box.host==A.me
    local height=math.max(1,math.ceil(#box.names/4))
    local left=54+math.floor((4-math.ceil(#box.names/height))*233/2)
    local inset=math.floor((10-height)*41/2)
    local top=(host and 6 or 26)+inset
    W.position(box.panel,34,top,964,612-2*top)
    W.position(box.rule,34,top,964,2)
    W.position(box.heading,54,top+8,810,32)
    W.position(box.back,887,top+10,91,30)
    W.position(box.hint,54,(host and 555 or 543)-inset,910,33)
    for i,b in ipairs(box.filters) do W.position(b,54+(i-1)*155,(host and 55 or 82)+inset,149,32) end
    for _,b in ipairs(box.statuses) do
        if host then W.position(b,b.px,93+inset,b.pw,b.ph) else b:Hide() end
    end
    for i,n in ipairs(box.names) do
        local b=box.rows[i]
        if not b then
            b=W.button(box.grid,0,0,226,38,"",nil,"LEFT",14)
            W.position(b.txt,9,0,151,38)
            b.state=W.label(b,161,0,57,38,12,"RIGHT","title")
            b.extra=W.label(b,9,20,209,17,12)
            b.mark=W.rect(b,0,0,3,38,c.amber)
            b.pick=function() choose(b) end
            box.rows[i]=b
        end
        W.position(b,left+math.floor((i-1)/height)*233,(host and 135 or 128)+inset+(i-1)%height*41,226,38)
        b.name,b.person=n,W.person(n,n==A.me)
        b.dim=b.person:gsub("|cff%x%x%x%x%x%x","|cff"..c.dim)
        b.oxAction="player/"..round.."/"..n.."/"..(box.guid[n] or "")
    end
    for i=#box.names+1,#box.rows do box.rows[i]:Hide() end
    box:Show()
    paint()
end
function Grid.create(f,shell,scale,select)
    makeBar(f):Hide()
    f.players=W.button(f,689,49,122,30,"")
    f.replyCount=W.label(f,575,49,104,30,13,"RIGHT","title")
    f.players.pick=function() open(shell,scale,select) end
    f.comparePick=function() open(shell,scale,select,A.choice) end
end
function Grid.bind(f,replies,total,p)
    local n,r=A.choice,A.active
    if total>=2 and total<=40 and n and A.units[n] and not r.call then
        f.canCompare=true
        p.compare.oxAction="Loot/compare/"..r.id.."/"..n.."/"..(not A.demo and UnitGUID(A.units[n]) or "")
        W.bind(p.compare,L["Compare"],f.comparePick,c.raised,L("Compare {1} with another player.",n))
    end
    if total<=10 or total>40 then return end
    f.badge:Hide()
    W.text(f.replyCount,W.ink(c.amber,L("{1} / {2} replied",replies,total)))
    f.replyCount:Show()
    W.bind(f.players,W.icon("users",16).."   "..L["All players"],f.players.pick,c.panel,
        L["Jump to a player or highlight responses"])
end
function Grid.refresh(f)
    if not f.players.bound then f.players:Hide() f.replyCount:Hide() end
    if not round then return end
    if anchor and f.canCompare or not anchor and f.players.bound then paint() else Grid.close() end
end
