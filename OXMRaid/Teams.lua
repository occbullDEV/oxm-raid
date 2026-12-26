local _,A=...
local N=A.N
local L=A.L
local W=A.W
local c=W.c
local teams={cards={}}
A.teams=teams
-- Only create frames for the eight visible cards. Repeat visits only rebind.
local function build(parent,i)
    local f=CreateFrame("Frame",nil,parent)
    f.title=W.label(f,0,0,201,23,13,"CENTER","title")
    f.total=W.label(f,0,0,32,23,11,"RIGHT","data")
    f.rows={}
    for j=1,5 do
        -- A single texture behind the inset fill supplies all four hairlines.
        local border=W.rect(f,0,0,201,28,c.alt)
        local b=W.button(f,0,0,201,28,"",nil,"LEFT",13)
        b.open=function() A.readNote(b.tip) end
        b.border=border
        b.order=W.label(b,3,0,22,28,11,"CENTER","data")
        b.art=W.glyph(b,7,5,18)
        b.edge=W.rect(b,0,0,1,28,c.you)
        b.badge=W.rect(b,0,0,34,18,c.plate)
        b.you=W.label(b,0,0,34,18,11,"CENTER","title")
        W.text(b.you,W.ink(c.you,L["YOU"]))
        f.rows[j]=b
    end
    teams.cards[i]=f
    return f
end
function teams.hide()
    for _,card in ipairs(teams.cards) do card:Hide() end
end
-- Preserve the tail of a long surname or realm. Glyph boundaries matter for
-- UTF-8 player names. Hover and click always expose the original spelling.
local function fit(text,budget)
    local w=0
    local widths,parts={},{}
    for glyph in text:gmatch("[^\128-\191][\128-\191]*") do
        local size=#glyph>=3 and 13 or #glyph==2 and 10 or glyph:match("[MWwm@]") and 12 or
            glyph:match("[ijltI .]") and 4 or glyph:match("[A-Z]") and 10 or 8
        parts[#parts+1],widths[#parts+1]=glyph,size
        w=w+size
    end
    if w<=budget then return text end
    local first,last,remaining=0,#parts+1,budget-13
    while first+1<last do
        local front=first<=#parts-last+1
        local nextWidth=widths[front and first+1 or last-1]
        if nextWidth>remaining then break end
        remaining=remaining-nextWidth
        if front then first=first+1 else last=last-1 end
    end
    return table.concat(parts,"",1,first).."…"..table.concat(parts,"",last)
end

-- Imported and synchronized pages are replaced atomically. Retain one index
-- per current view, never per boss or per raid, and filter without rebuilding.
local function index(page)
    if teams.source==page and teams.player==A.me and teams.units==A.units then return end
    teams.units=A.units
    local list,groups={},{}
    for _,r in ipairs(page.rows) do
        if r.group and r.group~="" then
            local g=groups[r.group]
            if not g or #g.rows==5 or (r.slot==1 and #g.rows>0) then
                g={title=r.group,rows={}}
                groups[r.group]=g
                list[#list+1]=g
            end
            g.rows[#g.rows+1]=r
            if A.duties.mine(r.name) then g.mine=true end
        end
    end
    local selected={}
    for _,g in ipairs(list) do
        g.short=fit(L.upper(L.plan(g.title)),151)
        if g.mine then selected[#selected+1]=g end
    end
    teams.source,teams.player,teams.all,teams.personal=page,A.me,list,selected
end
local function place(f,x,y,width,tall,assignment)
    local height=tall and 365 or 178
    local resized=f.pw~=width or f.ph~=height
    W.position(f,x,y,width,height)
    if not resized and f.assignment==assignment then return end
    f.assignment=assignment
    local top,step,h=tall and 28 or 25,tall and 68 or 31,tall and 64 or 28
    local inset=assignment and 24 or 39
    W.position(f.title,inset,0,width-2*inset,top-2)
    W.position(f.total,width-inset,0,inset-7,top-2)
    for i,b in ipairs(f.rows) do
        local y0=top+(i-1)*step
        W.position(b.border,0,y0,width,h)
        W.position(b,0,y0,width,h)
        W.position(b.bg,1,1,width-2,h-2)
        W.position(b.edge,0,0,1,h)
        W.position(b.badge,width-40,(h-18)/2,34,18)
        W.position(b.you,width-40,(h-18)/2,34,18)
        b.order:SetShown(assignment or false)
    end
end

local function heading(f,g,total)
    W.text(f.title,W.ink(g.mine and c.you or f.assignment and c.pearl or c.quiet,g.short or L.plan(g.title)))
    W.text(f.total,W.ink(g.mine and c.amber or c.dim,total))
end

local function hideRow(b)
    b.border:Hide()
    b:Hide()
end

-- Read-only split seats are a separate display model. Positions remain stable
-- across gaps and late bench entries, even if a transport reorders the rows.
local function roster(page)
    if type(page.roster)~="number" or page.roster<1 or page.roster>40 or page.roster%1~=0 or #page.rows>55 then return end
    local count=math.ceil(page.roster/5)
    local last=count
    local groups={}
    for _,r in ipairs(page.rows) do
        if type(r.seat)~="number" or r.seat%1~=0 or r.seat<0 or r.seat>=math.max(40,page.roster+15) then return end
        local bench=r.seat>=page.roster
        local pos=bench and r.seat-page.roster or r.seat
        local group=(bench and count or 0)+1+math.floor(pos/5)
        local g=groups[group]
        if not g then
            g={title=group<=count and L("Group {1}",group) or L("Bench {1}",(group-count)),rows={},occupied=0,bench=group>count}
            groups[group]=g
        end
        if g.rows[1+pos%5] then return end
        g.rows[1+pos%5]=r
        if r.name~="" or (r.note and r.note~="") then last=math.max(last,group) end
        if r.name~="" then
            g.occupied=g.occupied+1
            if A.duties.mine(r.name) then g.mine=true end
        end
    end
    local mine={}
    for i=1,last do
        if not groups[i] then
            groups[i]={title=i<=count and L("Group {1}",i) or L("Bench {1}",(i-count)),rows={},occupied=0,bench=i>count}
        end
        groups[i].capacity=i<=count and math.min(5,page.roster-5*(i-1)) or 5
        if groups[i].mine then mine[#mine+1]=groups[i] end
    end
    return {groups=groups,mine=mine,active=count,bench=last-count}
end
-- One binding path keeps the personal badge and the icon/number columns
-- independent of text width, including after switching between board types.
local function seat(b,r,slot,tall,assignment)
    local width,h=b.pw,b.ph
    local mine=r and r.name~="" and A.duties.mine(r.name) or false
    b.border:Show()
    b.edge:SetShown(mine)
    b.badge:SetShown(mine)
    b.you:SetShown(mine)
    if b.detail then b.detail:Hide() end
    if assignment then
        W.text(b.order,W.ink(c.dim,string.format("%02d",r.slot or slot)))
    elseif not r or r.name=="" then
        b.art:Hide()
        b.txt:SetJustifyH("CENTER")
        W.position(b.txt,6,0,width-12,h)
        local warning=r and r.note~="" and r.note
        local status=L[warning and "Check name" or "Open seat"]
        W.bind(b,W.ink(warning and c.amber or c.dim,string.format("%02d    %s",slot,status)),nil,c.raised,warning)
        return
    end

    local class=W.classColors[r.class] and r.class or W.class(r.name)
    local spec=not assignment and type(r.spec)=="string" and #r.spec<=120 and A.clean(r.spec,120) or ""
    local art=r.name~="" and A.classArt[class] or nil
    if art and spec~="" then
        local id=class.."-"..spec:lower():gsub("[^a-z]","")
        art=A.specs[id] or art
    end
    local extra=not assignment and not tall and width>230 and spec~="" and math.min(125,math.floor(width*.35)) or 0
    local left=assignment and 28 or 7
    local start=left+(art and 24 or 0)
    local right=mine and width-46 or width-7
    local budget=right-start-extra
    if b.source~=r or b.owner~=mine or b.nameBudget~=budget or b.icon~=art or b.tall~=tall then
        local name=r.name~="" and W.ink(W.classColors[class] or c.pearl,fit(r.name,budget)) or W.ink(c.dim,L["Unfilled"])
        local note=r.note~=spec and r.note or ""
        b.tooltip=W.person(r.name,mine,class).."\n"..L.plan(r.label or "")..(spec~="" and "    "..spec or "").."\n"..note
        b.secondary=(tall or extra>0) and fit(spec~="" and spec or note,tall and right-start or extra-7) or ""
        b.source,b.owner,b.nameBudget,b.icon,b.tall,b.caption=r,mine,budget,art,tall,name
    end

    local stacked=tall and b.secondary~=""
    local y,textHeight=stacked and 10 or 0,stacked and 23 or h
    b.txt:SetJustifyH("LEFT")
    W.position(b.txt,start,y,budget,textHeight)
    if art then
        W.position(b.art,left,y+(textHeight-18)/2,18,18)
        W.setGlyph(b.art,art)
    else b.art:Hide() end
    if b.secondary~="" then
        if not b.detail then b.detail=W.label(b,0,0,1,1,12) end
        if stacked then
            W.position(b.detail,start,33,right-start,18)
            b.detail:SetJustifyH("LEFT")
        else
            W.position(b.detail,right-extra+7,0,extra-7,h)
            b.detail:SetJustifyH("RIGHT")
        end
        W.text(b.detail,W.ink(c.quiet,b.secondary))
        b.detail:Show()
    end
    W.bind(b,b.caption,b.open,mine and c.alt or c.charcoal,b.tooltip)
end
local function rosterBoard(parent,page)
    if teams.rosterSource~=page or teams.viewer~=A.me or teams.rosterUnits~=A.units then
        local changed=teams.rosterSource~=page or teams.viewer~=A.me
        teams.rosterUnits=A.units
        teams.rosterSource,teams.viewer=page,A.me
        teams.layout=roster(page)
        if changed then teams.page=1 end
    end
    local layout=teams.layout
    if not layout then teams.page,teams.pages,teams.benchPage=1,1,nil return 0 end
    local active,bench=layout.active,layout.bench
    local groups=layout.groups
    if A.mine then
        groups=layout.mine
        active,bench=#groups,0
    end
    local split=bench>0 and (active>5 or bench>5 or active+bench>8)
    teams.pages=split and 2 or 1
    teams.page=math.min(teams.page or 1,teams.pages)
    teams.benchPage=teams.page==2
    local rows,first={},1
    -- Same desktop columns as the oxm.gg website. Up to five groups
    -- share a row. Larger sets split into two balanced rows.
    local function arrange(n)
        if n>5 then rows[1],rows[2]=math.ceil(n/2),math.floor(n/2)
        elseif n>0 then rows[1]=n end
    end
    if teams.benchPage then first=active+1 arrange(bench)
    else
        arrange(active)
        if bench>0 and not split then rows[2]=bench end
    end
    local shown=0
    for row,columns in ipairs(rows) do
        local tall=#rows==1
        for col=1,columns do
            local x=math.floor((col-1)*836/columns)
            local w=math.floor(col*836/columns)-x-8
            local g=groups[first+shown]
            shown=shown+1
            local f=teams.cards[shown] or build(parent,shown)
            place(f,22+x,136+(row-1)*187,w,tall)
            heading(f,g,g.occupied.."/"..g.capacity)
            for j,b in ipairs(f.rows) do
                if j<=g.capacity then seat(b,g.rows[j],j,tall)
                else hideRow(b) end
            end
            f:Show()
        end
    end
    return active+bench
end

function teams.draw(parent,page)
    if page.roster then return rosterBoard(parent,page) end
    teams.benchPage=nil
    index(page)
    local list=A.mine and teams.personal or teams.all
    teams.pages=math.max(1,math.ceil(#list/8))
    teams.page=math.min(teams.page or 1,teams.pages)
    for i=1,8 do
        local g=list[(teams.page-1)*8+i]
        if not g then break end
        local f=teams.cards[i] or build(parent,i)
        place(f,22+(i-1)%4*209,136+math.floor((i-1)/4)*187,201,false,true)
        heading(f,g,#g.rows)
        for j,b in ipairs(f.rows) do
            if g.rows[j] then seat(b,g.rows[j],j,false,true)
            else hideRow(b) end
        end
        f:Show()
    end
    return #list
end
