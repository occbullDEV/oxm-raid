local _,A=...
local N=A.N
local L=A.L
-- The page Cooldowns and the small list for fights. Both only show what
-- Cooldowns.lua knows.
local W=A.W
local c,ink=W.c,W.ink
local C=A.cooldowns
local lineRoom=44

-- Texts ------------------------------------------------------------------------
-- One text per second, kept, so a running clock makes no new ones.
local clocks={}
local function clock(left)
    local s=math.max(1,math.ceil(left))
    local text=clocks[s]
    if not text then
        text=("%d:%02d"):format(math.floor(s/60),s%60)
        clocks[s]=text
    end
    return text
end
local function length(s) return select(2,s:gsub("[^\128-\191]","")) end
-- The first name is enough while nobody else in the group has it.
local function short(name)
    local first=name:match("^[^%s%-]+") or name
    for n in pairs(A.units) do if n~=name and n:match("^[^%s%-]+")==first then return name end end
    return first
end
local function coloured(name) return ink(W.classColors[C.class(name)] or c.pearl,short(name)) end
local gone={dead=N"Dead",offline=N"Offline"}
-- 1 ready, 2 running, 3 unknown, 4 dead or offline. Players from the plan come
-- before all others, whatever their state, so the leader sees when to swap.
local function split(k)
    local rows,ready,unknown,soonest={},0,0,nil
    for i,name in ipairs(C.who(k)) do
        local state,left=C.status(name,k)
        local row={name=name,at=i,state=state,left=left,gone=C.state(name),plan=C.assigned(k,name),rank=state=="ready" and 1 or state=="wait" and 2 or 3}
        if row.gone then row.rank=4
        elseif state=="ready" then ready=ready+1
        elseif state=="wait" then soonest=math.min(soonest or left,left)
        else unknown=unknown+1 end
        rows[i]=row
    end
    table.sort(rows,function(a,b)
        if a.plan~=b.plan then return a.plan end
        if a.rank~=b.rank then return a.rank<b.rank end
        if a.rank==2 and a.left~=b.left then return a.left<b.left end
        return a.at<b.at
    end)
    return rows,ready,unknown,soonest
end
-- One line of names, as many as fit, and everybody in the tooltip.
local function people(k,rows,unknown)
    local parts,used,rest={},0,0
    for _,row in ipairs(rows) do if row.plan and row.rank==3 then unknown=unknown-1 end end
    if unknown>0 then used=length(L("{1} unknown",unknown))+2 end
    if rows[1] and rows[1].plan then used=used+length(L["Plan"])+2 end
    for _,row in ipairs(rows) do
        if row.rank~=3 or row.plan then
            local extra=row.gone and L[gone[row.gone]] or row.state=="wait" and clock(row.left) or row.rank==3 and L["unknown"] or nil
            local size=length(short(row.name))+(extra and length(extra)+1 or 0)+2
            if rest>0 or used+size>lineRoom then rest=rest+1
            else
                used=used+size
                parts[#parts+1]=(row.gone and ink(c.dim,short(row.name)) or coloured(row.name))..(extra and " "..ink(c.quiet,extra) or "")
            end
        end
    end
    if rest>0 then parts[#parts+1]=ink(c.quiet,"+"..rest) end
    if unknown>0 then parts[#parts+1]=ink(c.dim,L("{1} unknown",unknown)) end
    return (rows[1] and rows[1].plan and ink(c.amber,L["Plan"]).."  " or "")..table.concat(parts,ink(c.dim,", "))
end
local function tip(k,title,rows)
    local t={title}
    for _,row in ipairs(rows) do
        local state=row.state=="wait" and L("ready in {1}",clock(row.left)) or row.state=="ready" and L["ready"] or L["unknown"]
        if row.gone then state=L[gone[row.gone]]..", "..state end
        t[#t+1]=row.name..": "..state..(C.assigned(k,row.name) and "  "..ink(c.amber,L["In the plan"]) or "")
    end
    t[#t+1]=ink(c.quiet,L["Talents and set items can make it shorter."])
    return table.concat(t,"\n")
end

-- The small list ---------------------------------------------------------------
local list,ticking
local width,head,rowHeight,limit=216,24,22,13
local function settings() return A.db.cooldownList==true end
function C.listOffered() return not A.forever end
local function wanted() return A.db~=nil and not A.demo and C.listOffered() and settings() and IsInRaid() and true or false end
local function place()
    local at=type(A.db.cooldownListAt)=="table" and A.db.cooldownListAt or {}
    local tall=UIParent.GetHeight and UIParent:GetHeight() or W.height
    local x=type(at.x)=="number" and at.x or 24
    local y=type(at.y)=="number" and at.y or 200
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT",UIParent,"TOPLEFT",x,-math.max(0,math.min(y,tall-60)))
end
local function drop()
    if not list.moving then return end
    list.moving=nil
    list:StopMovingOrSizing()
    if not list.GetLeft or not list:GetLeft() then return end
    A.db.cooldownListAt={x=math.floor(list:GetLeft()+.5),y=math.floor((UIParent:GetTop() or 0)-list:GetTop()+.5)}
    place()
end
local function buildList()
    -- An ordinary frame on its own: nothing the game protects is touched, so
    -- it may show, hide and grow in a fight.
    list=CreateFrame("Frame","OXMRaidCooldowns",UIParent)
    list.oxFloat=true
    list:SetSize(width,60)
    list:SetFrameStrata("MEDIUM")
    list:SetMovable(true)
    list:SetClampedToScreen(true)
    list:RegisterForDrag("LeftButton")
    list:SetScript("OnDragStart",function()
        if A.db.cooldownLock then return end
        list.moving=true
        list:StartMoving()
    end)
    list:SetScript("OnDragStop",drop)
    if list.SetUserPlaced then list:SetUserPlaced(false) end
    list.card=W.card(list,0,0,width,60,c.panel)
    list.title=W.label(list,10,2,width-44,20,12,"LEFT","title")
    list.close=W.iconButton(list,width-24,3,20,20,"x",10,function() C.setList(false) end)
    list.close.oxAction="cooldowns/close"
    list.none=W.label(list,10,0,width-20,rowHeight,12)
    -- order: the spells as they became known, so no row ever moves.
    list.rows,list.order={},{}
    for i=1,limit do
        local row=CreateFrame("Frame",nil,list)
        row.edge=W.rect(row,0,1,18,18,c.line,nil,-2)
        row.art=row:CreateTexture(nil,"ARTWORK")
        W.position(row.art,1,2,16,16)
        row.who=W.label(row,26,0,width-86,20,13)
        row.time=W.label(row,width-62,0,42,20,12,"RIGHT","data")
        row:Hide()
        list.rows[i]=row
    end
    list:Hide()
end
local quietClock={}
local function clockText(left)
    local text=clock(left)
    if not quietClock[text] then quietClock[text]=ink(c.quiet,text) end
    return quietClock[text]
end
-- Names only change when somebody uses, gets back or loses a spell. sign is a
-- number made of all that, so the usual look makes no new text at all.
local function paintRow(row,k)
    local who=C.who(k)
    local ready,soonest,first,sign,known=0,nil,nil,0,0
    for i=1,#who do
        local state,left=C.status(who[i],k)
        local away=C.state(who[i])
        if state~="unknown" then known=known+1 end
        if not away then
            if state=="ready" then ready,sign=ready+1,(sign*41+i)%1000003
            elseif state=="wait" and (not soonest or left<soonest) then soonest,first=left,i end
        end
    end
    if ready==0 then sign=-(first or 0) end
    if row.k~=k or row.rev~=C.rev or row.sign~=sign or row.list~=who then
        if row.k~=k then
            local _,file=C.name(k)
            W.setArt(row.art,file)
        end
        row.k,row.rev,row.sign,row.list=k,C.rev,sign,who
        local text
        if ready>0 then
            local parts,used,rest={},0,0
            for i=1,#who do
                if not C.state(who[i]) and C.status(who[i],k)=="ready" then
                    local size=length(short(who[i]))+2
                    if rest>0 or used+size>19 and used>0 then rest=rest+1
                    else used=used+size parts[#parts+1]=coloured(who[i]) end
                end
            end
            text=table.concat(parts,ink(c.dim,", "))..(rest>0 and ink(c.quiet,"  +"..rest) or "")
        elseif first then text=ink(c.dim,short(who[first]))
        else text=ink(c.dim,known>0 and L["Nobody"] or L["Unknown"]) end
        W.text(row.who,text)
    end
    W.text(row.time,ready==0 and soonest and clockText(soonest) or "")
end
local function known(k)
    local who=C.who(k)
    for i=1,#who do if C.status(who[i],k)~="unknown" then return true end end
    return false
end
local function has(k) for i=1,#list.order do if list.order[i]==k then return true end end return false end
function C.paintList()
    if not wanted() then
        if list then
            drop()
            list:Hide()
            if not IsInRaid() then for i=#list.order,1,-1 do list.order[i]=nil end end
        end
        return false
    end
    if not list then buildList() end
    C.refresh()
    local kinds=C.kinds()
    for i=1,#kinds do if not has(kinds[i]) and known(kinds[i]) then list.order[#list.order+1]=kinds[i] end end
    local lock=A.db.cooldownLock==true
    local count,top=#list.order,lock and 6 or head
    if list.count~=count or list.lock~=lock then
        list.count,list.lock=count,lock
        if lock then drop() end
        list:EnableMouse(not lock)
        list.title:SetShown(not lock)
        list.close:SetShown(not lock)
        list.none:SetShown(count==0)
        W.position(list.none,10,top-1,width-20,rowHeight)
        for i,row in ipairs(list.rows) do
            row:SetShown(i<=count)
            W.position(row,10,top+(i-1)*rowHeight,width-20,rowHeight)
        end
        local tall=top+math.max(1,count)*rowHeight+5
        list:SetSize(width,tall)
        W.moveCard(list.card,0,0,width,tall)
    end
    W.text(list.title,list.heading or ink(c.dim,L["Cooldowns"]))
    list.heading=list.title.current
    if count==0 then W.text(list.none,ink(c.quiet,L["Nothing seen yet"])) end
    for i=1,count do paintRow(list.rows[i],list.order[i]) end
    if not list:IsShown() then place() list:Show() end
    return true
end
local function tick()
    ticking=C.paintList()
    if ticking then C_Timer.After(.5,tick) end
end
-- Safe to call at any time.
function C.updateList()
    if not ticking and wanted() then tick()
    elseif list and list:IsShown() and not wanted() then C.paintList() end
end
function C.setList(on)
    A.db.cooldownList=on and true or nil
    C.updateList()
    if A.invalidate then A.invalidate() end
end
function C.setLock(on)
    A.db.cooldownLock=on and true or nil
    if list and list:IsShown() then C.paintList() end
    if A.invalidate then A.invalidate() end
end

-- The page ---------------------------------------------------------------------------
local page,visiting,painting
local column,right,rowTall=404,424,46
local function build(f)
    page=CreateFrame("Frame",nil,f)
    W.position(page,22,135,828,424)
    page.titles,page.rows={},{}
    for i=1,#A.cooldownGroups do page.titles[i]=W.label(page,12,0,column-24,24,12,"LEFT","title") end
    for i=1,#C.kinds() do
        local b=W.button(page,0,0,column,rowTall-2,"",nil,"LEFT",14)
        W.position(b.bg,0,0,column,rowTall-2)
        W.position(b.txt,48,3,column-170,20)
        b.edge=W.rect(b,12,8,28,28,c.line,nil,1)
        b.art=b:CreateTexture(nil,"ARTWORK",nil,1)
        W.position(b.art,13,9,26,26)
        b.count=W.label(b,column-122,3,110,20,13,"RIGHT")
        b.who=W.label(b,48,22,column-60,18,13)
        page.rows[i]=b
    end
    page.line=W.rect(page,right,0,column,1,c.line)
    page.list=W.button(page,right,0,column,30,"",nil,"LEFT",14)
    page.lock=W.button(page,right,0,column,30,"",nil,"LEFT",14)
    page.why=W.label(page,right+12,0,column-24,36,13)
    page.why:SetWordWrap(true)
    page.nobody=W.label(page,12,4,column-24,36,14)
    page.nobody:SetWordWrap(true)
end
local function paintRows()
    C.refresh()
    local y,n={0,0},0
    for g,title in ipairs(A.cooldownGroups) do
        local side=g==4 and 2 or 1
        local x,shown=side==2 and right or 0,0
        for _,k in ipairs(C.kinds()) do
            if k.group==g then
                local rows,ready,unknown,soonest=split(k)
                if #rows>0 then
                    if shown==0 then
                        if y[side]>0 then y[side]=y[side]+4 end
                        W.position(page.titles[g],x+12,y[side],column-24,24)
                        y[side]=y[side]+26
                    end
                    n,shown=n+1,shown+1
                    local b=page.rows[n]
                    W.position(b,x,y[side],column,rowTall-2)
                    y[side]=y[side]+rowTall
                    local name,file=C.name(k)
                    b.edge:SetShown(file~=nil)
                    b.art:SetShown(file~=nil)
                    if file then W.setArt(b.art,file) end
                    W.bind(b,name,nil,shown%2==1 and c.panel or c.alt,tip(k,name,rows))
                    W.text(b.count,ready>0 and ink(c.mint,L("{1} ready",ready)) or soonest and clock(soonest)
                        or unknown>0 and ink(c.quiet,L["Unknown"]) or ink(c.quiet,L["Nobody"]))
                    W.text(b.who,people(k,rows,unknown))
                end
            end
        end
        page.titles[g]:SetShown(shown>0)
        W.text(page.titles[g],ink(c.dim,L[title]))
    end
    for i=n+1,#page.rows do page.rows[i]:Hide() end
    page.nobody:SetShown(n==0)
    if n==0 then W.text(page.nobody,ink(c.quiet,L["No class with such a spell is in your group."])) end
    return n,y[2]
end
-- Only the clocks and names, never the whole window.
local function run(mine)
    C_Timer.After(1,function()
        if painting~=mine or not visiting then return end
        if not OXMRaidWindow or OXMRaidWindow:IsShown() then
            local n,tall=paintRows()
            if n~=page.count or tall~=page.tall then A.invalidate() end
        end
        run(mine)
    end)
end
function C.hide(tab)
    if page then page:Hide() end
    if tab~="Cooldowns" then visiting,painting=false,nil end
end
local function switch(b,key,label,on,fn,why,y)
    W.position(b,right,y,column,30)
    A.settings.shortcut(b,"cooldowns/"..key,label,on,fn,why)
    W.tint(b,c.base)
    W.position(b.txt,12,0,column-72,30)
end
-- A reason the player can read, or nil when the click may go ahead.
function C.askBlocked()
    if not A.canAudit() then return L["Only the raid leader and the master looter can ask."] end
    if C.fighting() then return L["You are in a fight. Try again when it is over."] end
    local key,wait=A.auditState()
    if not key then return L["Wait for the group to settle, then check again."] end
    if wait>0 then return L["You just asked. Wait a moment."] end
end
function C.draw(f,ui)
    if not page then build(f) end
    ui.action(1,L["Back"],function() A.show("Tonight") end,"chevron-left")
    if A.demo or not IsInGroup() then
        ui.header(L["Cooldowns"],"")
        ui.blank("shield",A.demo and L["Not available in practice."] or L["You are not in a raid."],
            A.demo and L["End practice to see the cooldowns of your raid."] or L["In a raid you see who has a big help ready."])
        return
    end
    page:Show()
    if not visiting then
        visiting,painting=true,{}
        run(painting)
    end
    ui.header(L["Cooldowns"],A.forever and L["In a fight the game hides what others use. Ask the raid between two pulls."]
        or L["Unknown until somebody uses it near you or answers when you ask."])
    local n,y=paintRows()
    page.count,page.tall=n,y
    y=y+(y>0 and 8 or 0)
    page.line:SetShown(y>0)
    W.position(page.line,right,y,column,1)
    local offered=C.listOffered()
    local why=not offered and L["Not on WoW Forever: the game hides cooldowns in a fight."] or nil
    switch(page.list,"list",L["Small list for fights"],offered and settings(),offered and function() C.setList(not settings()) end or nil,
        why or L["Shows who is ready in a raid, also with this window closed. Drag it where you like."],y+6)
    local lock=A.db.cooldownLock==true
    switch(page.lock,"lock",L["Lock the small list"],offered and lock,offered and settings() and function() C.setLock(not lock) end or nil,
        why or not settings() and L["Turn on the small list first."] or L["It stays in its place and clicks go through it."],y+38)
    page.why:SetShown(not offered)
    if not offered then
        W.position(page.why,right+12,y+72,column-24,36)
        W.text(page.why,ink(c.quiet,why))
    end
    ui.action(2,L["Raid check"],function() A.show("RaidCheck") end,nil,nil,L["Food, flasks and class buffs before a pull."])
    local blocked=C.askBlocked()
    ui.action(5,L["Ask the raid"],not blocked and function()
        A.startAudit()
        A.refresh()
        for _,delay in ipairs({1,2,4,8.5}) do C_Timer.After(delay,function() if visiting then A.invalidate() end end) end
    end or nil,"send",blocked and c.raised or c.primary,blocked or L["Every OXM Raid in the group answers with its own cooldowns."])
end
