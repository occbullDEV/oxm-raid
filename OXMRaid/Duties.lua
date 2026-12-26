local _,A=...
local L=A.L
local UnitIsConnected=A.safe.UnitIsConnected
local Duties={}
A.duties=Duties
local lower=strlower or string.lower

local function rowLabel(r)
    local label,group=r.label or "",r.group or ""
    if label=="" or label==group then
        label=group~="" and group or "Assignment"
        if r.slot then label=label.." #"..r.slot end
    elseif group~="" and not label:find(group,1,true) then
        label=group.." / "..label
    end
    return label
end

-- Import also creates a text row for a named map pin. Recognize that
-- projection on older saved plans and synced copies without changing the wire.
-- Written seats have a slot or group and always retain their own entry.
local function key(name,label,note)
    return name.."\0"..label.."\0"..note
end
local function walkPage(page,onPin,onRow)
    local pins=#page.maps>0 and {}
    for j,m in ipairs(page.maps) do
        for n,pin in ipairs(m.points) do
            if pin.name and pin.name~="" then
                local k=key(pin.name,A.clean(pin.group or m.title,256),pin.label~="player" and A.clean(pin.label) or "")
                pins[k]=(pins[k] or 0)+1
                if onPin then onPin(pin.name,j,n) end
            end
        end
    end
    for n,r in ipairs(page.rows) do
        local projected=false
        if pins and not r.slot and not r.group and r.name and r.name~="" then
            local k=key(r.name,r.label or "",r.note or "")
            if pins[k] and pins[k]>0 then
                projected=true
                pins[k]=pins[k]-1
            end
        end
        onRow(r,n,projected)
    end
end
function Duties.projections(page)
    if #page.maps==0 then return end
    local rows={}
    walkPage(page,nil,function(r,_,projected)
        if projected then rows[r]=true end
    end)
    return rows
end

-- A.me is a known unit, even if its local short name is ambiguous. Only
-- accept an explicit realm match in that case, never the bare short name.
function Duties.mine(name)
    if A.same(name,A.me) then return true end
    return not A.forever and A.me~=nil and A.short~=nil and A.short[A.key(A.me)]==false
        and A.resolve~=nil and A.resolve(name)==A.me
end

-- Index locations in one pass. Each page keeps rows before phases in the
-- detail view even though projection matching has to visit the pins first.
local function location(person,i)
    local at=person.locations[person.pages]
    if not at or at.page~=i then
        at={page=i,rows={},maps={}}
        person.pages=person.pages+1
        person.locations[person.pages]=at
    end
    return at
end
local function indexPlan(data,owner,coverage)
    for i,p in ipairs(data and data.pages or {}) do
        if not coverage or not (p.roster or p.compact) then
            walkPage(p,function(name,j,n)
                local person=owner(name)
                if not person then return end
                local maps=location(person,i).maps
                local phase=maps[#maps]
                if not phase or phase.step~=j then
                    phase={step=j}
                    maps[#maps+1]=phase
                end
                phase[#phase+1]=n
                person.markers=person.markers+1
            end,function(r,n,projected)
                -- Who swaps in or out is no job yet. Your own change is still listed.
                if projected or coverage and r.change then return end
                if not r.name or r.name=="" then
                    -- Notes and briefing text have no assignment seat.
                    if coverage and (r.slot or r.group) then coverage.unnamed=coverage.unnamed+1 end
                    return
                end
                local person=owner(r.name)
                if not person then return end
                local rows=location(person,i).rows
                rows[#rows+1]=n
                person.rows=person.rows+1
            end)
        end
    end
end
function Duties.coverage(data)
    local result={players={},assigned=0,group=0,missing=0,offline=0,unnamed=0}
    local members,aliases={},{}
    local function add(name,unit)
        local id=A.key(name)
        -- The unresolved short spelling can be identical to a local member.
        local person={name=name,key=(unit and "member:" or "outside:")..id,inGroup=unit~=nil,
            offline=not A.demo and unit~=nil and _G.UnitIsConnected~=nil and not UnitIsConnected(unit),
            ambiguous=not unit and not A.forever and A.short[id]==false,
            rows=0,markers=0,pages=0,locations={},source=data}
        result.players[#result.players+1]=person
        return person
    end
    for name,unit in pairs(A.units) do
        members[name]=add(name,unit)
        result.group=result.group+1
    end
    indexPlan(data,function(name)
        local id=A.key(name)
        if not aliases[id] then
            aliases[id]=members[A.resolve(name)] or add(name)
        end
        return aliases[id]
    end,result)
    for _,person in ipairs(result.players) do
        if not person.inGroup then
            result.missing=result.missing+1
        elseif person.pages>0 then
            result.assigned=result.assigned+1
            if person.offline then result.offline=result.offline+1 end
        end
    end
    table.sort(result.players,function(a,b)
        local x,y=A.key(a.name),A.key(b.name)
        if x==y then return a.key<b.key end
        return x<y
    end)
    return result
end

function Duties.build(data,person)
    if not person then
        person={rows=0,markers=0,pages=0,locations={}}
        indexPlan(data,function(name) if Duties.mine(name) then return person end end)
    elseif person.source~=data then
        return {}
    end
    local entries={}
    for _,at in ipairs(person.locations) do
        local i=at.page
        local p=data.pages[i]
        local title=p.title~="" and p.title or L("Page {1}",i)
        local kind=(p.roster or p.compact) and "roster" or "row"
        for _,n in ipairs(at.rows) do
            local r=p.rows[n]
            local label,note=rowLabel(r),r.note or ""
            entries[#entries+1]={page=i,step=1,kind=kind,title=title,label=label,note=note,row=n,
                search=lower(table.concat({title,label,note},"\n"))}
        end
        for _,phase in ipairs(at.maps) do
            local j,count=phase.step,#phase
            local m=p.maps[j]
            local terms,detail={}
            for k,n in ipairs(phase) do
                local point=m.points[n]
                terms[k]=table.concat({point.group or "",point.label or "",point.marker or ""},"\n")
                detail=point.label~="player" and point.label or point.group
            end
            local label=m.title~="" and m.title or L("Phase {1}",j)
            local note=count==1 and L["1 map marker"] or L("{1} map markers",count)
            if count==1 and detail and detail~="" and detail~=label then note=note.."   /   "..detail end
            entries[#entries+1]={page=i,step=j,kind="map",title=title,label=label,note=note,markers=count,
                search=lower(table.concat({title,label,note,table.concat(terms,"\n")},"\n"))}
        end
    end
    return entries
end
