local _, A = ...
local L=A.L
local N=A.N
local UnitGUID,UnitIsGroupLeader,UnitIsGroupAssistant=A.safe.UnitGUID,A.safe.UnitIsGroupLeader,A.safe.UnitIsGroupAssistant
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local codes = {}
for i=1,64 do codes[alphabet:byte(i)] = i-1 end
local function base64(s)
    assert(#s%4==0 and s:match("^[%w+/]*=?=?$"), N"Invalid base64")
    local out = {}
    for i=1,#s,4 do
        local a,b,c,d = s:byte(i,i+3)
        local n = codes[a]*262144 + codes[b]*4096 + (codes[c] or 0)*64 + (codes[d] or 0)
        out[#out+1] = string.char(math.floor(n/65536), math.floor(n/256)%256, n%256)
    end
    return table.concat(out):sub(1, #s/4*3-#s:match("=*$"))
end
A.base64=base64

function A.clean(s,limit)
    if s==nil then return "" end
    assert(type(s)=="string" and #s <= (limit or 2048), N"Invalid text or field too long")
    return (s:gsub("[%c|]", " "):gsub("%s+"," "):match("^%s*(.-)%s*$"))
end

-- Never drop a Forever surname. UnitName and chat use different separators.
function A.name(s)
    local n = A.clean(s,100)
    if A.forever then
        n=n:gsub("%-$","")
        local realm=(GetRealmName and GetRealmName() or GetNormalizedRealmName and GetNormalizedRealmName() or ""):lower():gsub("[%s%-]","")
        local base,suffix=n:match("^(.*)%-(.+)$")
        if suffix and realm~="" and suffix:lower():gsub("[%s%-]","")==realm then n=base end
        if not n:find(" ",1,true) then n=n:gsub("-"," ",1) end
    end
    return n
end
-- For the eye only: the game shows players of your own realm without it.
function A.shown(name)
    if A.forever or type(name)~="string" then return name end
    local base,suffix=name:match("^([^%-]+)%-(.+)$")
    local realm=base and GetNormalizedRealmName and GetNormalizedRealmName()
    if realm and realm~="" and A.key(suffix):gsub("%s","")==A.key(realm):gsub("%s","") then return base end
    return name
end
-- Reuse the same display, wire and realm-qualified names during a raid.
-- Only canonical text is cached. Membership and authority still come from
-- the latest roster. Bound memory even under a stream of unrelated names.
local keys,used,forever={},0,nil
function A.key(s)
    if s==nil then return "" end
    if forever~=A.forever then keys,used,forever={},0,A.forever end
    local key=keys[s]
    if key then return key end
    key=(strlower or string.lower)(A.name(s))
    if used>=512 then keys,used={},0 end
    keys[s]=key
    used=used+1
    return key
end
function A.same(a,b)
    if not a or not b or a=="" or b=="" then return false end
    local key=A.key(a)
    if key==A.key(b) then return A.forever or not A.short or A.short[key]~=false end
    if A.forever or not A.resolve then return false end
    local x,y=A.resolve(a),A.resolve(b)
    return x and y and x==y or false
end

local function number(n,lo,hi)
    n=tonumber(n)
    assert(n and n>=lo and n<=hi and n==math.floor(n), N"Invalid item, position or priority")
    return n
end
local function list(t,limit)
    assert(type(t)=="table" and #t<=limit, N"Unexpected list or too many rows")
    for k in pairs(t) do assert(type(k)=="number" and k>0 and k<=#t,N"Invalid list") end
    return ipairs(t)
end

local function priorities(d)
    local p={items={}, hard={}, count=0, kind=d.groups and N"Council picks" or N"Priorities"}
    local origin=d.groups and "LC" or d.wishlists and N"Rank" or "SR"
    local function add(id,name,tier,os,note)
        id=tostring(number(id,1,99999999))
        name=A.name(name)
        assert(name~="" and #name<=80 and not name:find("[,;]"),N"Invalid character")
        local rows=p.items[id] or {}
        p.items[id]=rows
        rows[#rows+1]={name=name,tier=number(tier,0,9999),os=os,origin=origin,note=A.clean(note)}
        p.count=p.count+1
        assert(p.count<=12000,N"Too many wishes")
    end
    if d.type=="reserves" then
        assert(d.version==1 and type(d.forever)=="boolean" and d.forever==A.forever and type(d.equalWeight)=="boolean",
            N"Check the OXM Raid reserve version and game edition.")
        p.kind,p.quantities=N"Reserves",{}
        p.ranked=not d.equalWeight
        origin=p.ranked and N"Rank" or "SR"
        for _,r in list(d.picks,12000) do
            assert(type(r.id)=="number" and type(r.tier)=="number" and (p.ranked or r.tier==1),N"Invalid reserve priority")
            add(r.id,r.name,number(r.tier,1,9999),false,r.note)
        end
        for _,r in list(d.locks,1000) do
            assert(type(r.id)=="number" and type(r.quantity)=="number",N"Missing hard reserve quantity")
            local id=tostring(number(r.id,1,99999999))
            assert(not p.hard[id],N"Duplicate hard reserve")
            p.hard[id],p.quantities[id]=true,number(r.quantity,1,10)
        end
    elseif d.wishlists then
        if d.groups~=nil then
            assert(type(d.groups)=="table" and next(d.groups),N"Missing council group. Copy the full Loot Council export.")
            for id,label in pairs(d.groups) do
                assert(type(id)=="string" and id:match("^[1-9]%d*$") and type(label)=="string",
                    N"Invalid council group. Copy the full Loot Council export.")
            end
        end
        for id,lines in pairs(d.wishlists) do
            assert(type(id)=="string" and id:match("^[1-9]%d*$"),N"Expected a numeric item ID.")
            assert(type(lines)=="table" and #lines>0,N"Missing priorities for an item. Copy the full export again.")
            for _,line in list(lines,500) do
                assert(type(line)=="string",N"Expected an OXM priority row.")
                local name,tier,group=line:match("^([^|]+)|(%d+)|1|(%d+)$")
                assert(name,N"Expected an OXM priority export")
                -- OXM ranks use group 0. A council winner must reference a
                -- group in this export. Never promote a rank on metadata alone.
                assert(d.groups and d.groups[group] or not d.groups and group=="0",
                    N"Council group mismatch. Paste wishlist and Loot Council exports on separate lines.")
                local n,os=name:gsub("%([Oo][Ss]%)$","")
                add(id,n,tier,os>0)
            end
        end
    else
        p.kind="Reserves"
        local soft=d.softreserves
        if soft==nil then soft={} end
        for _,r in list(soft,200) do
            assert(type(r.items)=="table" and #r.items>0,N"Missing reserved items. Copy the full export again.")
            for _,item in list(r.items,500) do add(item.id,r.name,1,false,r.note) end
        end
        for _,r in list(d.hardreserves or {},1000) do p.hard[tostring(number(r.id,1,99999999))]=true end
        assert(d.softreserves~=nil or next(p.hard),N"No hard reserves found")
    end
    for _,rows in pairs(p.items) do
        table.sort(rows,function(x,y) if x.tier==y.tier then return x.name<y.name end return x.tier<y.tier end)
    end
    return p
end

local function coord(v,max)
    assert(type(v)=="number" and v==v and max>0 and max<100000,N"Invalid map")
    return math.max(0,math.min(1,v/max))
end
-- The Wild King export stores four separate sections called Map / 1.
-- Use the authored heading only for generic labels in a literal title panel.
local function panelHeading(elements)
    local panel
    for _,e in list(elements,500) do
        if e.type=="area" and e.shape=="rect" and e.name=="Title panel" then panel=e break end
    end
    if not panel or not (panel.x and panel.y and panel.width and panel.height) then return end
    local heading
    for _,e in ipairs(elements) do
        if e.type=="text" and e.text and e.text~="" and #e.text<=100 and e.x and e.y
            and e.x>=panel.x and e.x<=panel.x+panel.width and e.y>=panel.y and e.y<=panel.y+panel.height
            and (not heading or e.y<heading.y) then heading=e end
    end
    local name=heading and A.clean(heading.text,100)
    if name and name~="" then return name end
end
function A.validSplitScope(tag)
    return type(tag)=="string" and #tag==64 and tag:match("^[0-9a-f]+$")~=nil
end
function A.splitScope()
    local data=A.received or A.db.plan
    return data and data.splitScope
end
-- Loot exports are untagged. Bind them to the plan in effect at import.
-- Returning to a previous split never silently restores consent or picks.
function A.checkLootScope(before,reset)
    local tag,loot=A.splitScope(),A.db.loot
    local mismatch=loot and not loot.splitChanged and loot.planScope~=tag
    if not reset and (mismatch or (before and before.splitScope)~=tag) then
        if A.sheets and A.host() then A.sheets.cancel() end
        A.personal.reset()
        if A.lootScopeChanged then A.lootScopeChanged() end
    end
    if not mismatch then return end
    A.db.stale,loot.splitChanged,A.sweepImport=true,true,nil
    if not reset then A.refreshPriorities() end
    return true
end
-- Who sits out, comes in or changes spec for one boss, and its whole lineup.
-- The same check for a pasted code and for a plan from the raid leader.
function A.readChanges(c)
    local broken=N"The player changes of a boss are incomplete. Copy the full export again."
    assert(type(c)=="table" and type(c.seats)=="table",broken)
    local out={out={},join={},spec={},seats={}}
    local function once(seen,name)
        -- Without a surname two Forever players can look the same.
        if A.forever and not name:find(" ",1,true) then return end
        local key=A.key(name)
        assert(not seen[key],N"Duplicate roster character.")
        seen[key]=true
    end
    local function person(name)
        assert(type(name)=="string",broken)
        name=A.name(name)
        assert(name~="" and #name<=80 and not name:find("[,;]"),N"Invalid character")
        return name
    end
    for _,kind in ipairs({"out","join","spec"}) do
        assert(type(c[kind])=="table",broken)
        local seen={}
        for i,e in list(c[kind],40) do
            assert(type(e)=="table",broken)
            local r={name=person(e.name),class=e.class}
            once(seen,r.name)
            assert(r.class==nil or type(r.class)=="string" and A.W.classColors[r.class],N"Unsupported roster class")
            if kind=="join" and e["for"]~=nil then r["for"]=person(e["for"]) end
            if kind=="spec" then
                r.from,r.to=A.clean(e.from,60),A.clean(e.to,60)
                assert(r.to~="",broken)
            end
            out[kind][i]=r
        end
        assert(#out[kind]==#c[kind],broken)
    end
    local seen={}
    for i,name in list(c.seats,40) do
        assert(type(name)=="string",broken)
        if name~="" then name=person(name) once(seen,name) end
        out.seats[i]=name
    end
    assert(#out.seats==#c.seats,broken)
    return out
end
local function plan(d,pairedBosses)
    number(d.version,1,3)
    local out={pages={},seats=0,incomplete=number(d.incomplete or 0,0,100000)}
    if d.splitScope~=nil then
        assert(d.version==3 and d.addon==1 and d.scope=="raid" and A.validSplitScope(d.splitScope),N"Invalid raid group.")
        out.splitScope=d.splitScope
    end
    local function page(title)
        local p={title=A.clean(title,256), rows={}, maps={}}
        out.pages[#out.pages+1]=p
        return p
    end
    local function row(p,label,name,note,group,class,slot)
        name=A.name(name)
        p.rows[#p.rows+1]={label=A.clean(label,256),name=name,note=A.clean(note),group=group,class=class,slot=slot}
        if name~="" then out.seats=out.seats+1 end
    end
    for _,b in list(d.assignments,120) do
        local p=page(b.customTitle or b.bossName or "Raid")
        local encounter=b.encounterId
        if type(encounter)=="number" and encounter>0 and encounter<=99999999 and encounter%1==0 then p.encounter=encounter end
        if b.customTitle and b.bossName then
            local boss=A.clean(b.bossName,256)
            if boss~="" and boss~=p.title then p.boss=boss end
        end
        local paired=pairedBosses and pairedBosses[b]
        p.paired=paired
        if b.changes~=nil then
            assert(d.version==3 and d.addon==1,N"The player changes of a boss are incomplete. Copy the full export again.")
            p.changes=A.readChanges(b.changes)
            -- Also plain rows, so every page, search and older version shows them.
            local function change(label,e,note)
                row(p,label,e.name,note,nil,e.class)
                p.rows[#p.rows].change=true
            end
            for _,e in ipairs(p.changes.out) do change("Sits out",e) end
            for _,e in ipairs(p.changes.join) do change(e["for"] and "Comes in for" or "Comes in",e,A.shown(e["for"])) end
            for _,e in ipairs(p.changes.spec) do change("Changes spec",e,(e.from~="" and e.from.." → " or "")..e.to) end
        end
        if b.notes then row(p,"Briefing",nil,b.notes) end
        local sections={}
        for _,s in list(b.sections,250) do
            if s.localId then sections[s.localId]=s.content or {} end
        end
        for _,s in list(b.sections,250) do
            local title=A.clean(s.title,200)
            local c=s.content or {}
            local slots=s.slots or {}
            if s.sectionType=="map" then
                local steps=c.steps and #c.steps>0 and c.steps or {c}
                for index,step in list(steps,50) do
                    local label=A.clean(step.label or tostring(index),100)
                    if title=="Map" and label=="1" and #steps==1 then label=panelHeading(step.elements or {}) or label end
                    local map={title=title.." / "..label,points={},paths={}}
                    map.room=A.map.room(step.room or step.backgroundImage) or A.map.room(c.room or c.backgroundImage)
                        or A.map.room(c.artworkFile or (c.artwork and c.artwork.file))
                    local width,height=c.width or 1000,c.height or 1000
                    assert(width>0 and height>0,N"Invalid map size")
                    map.ratio=math.min(5,math.max(.2,width/height))
                    local units=c.viewport and c.viewport.width or width
                    if c.artwork or c.artworkFile then map.units=units end
                    for _,e in list(step.elements or {},500) do
                        if e.fontSize or e.icon or e.bossPortrait then map.units=units end
                    end
                    if map.units and type(c.backgroundColor)=="string" then map.background=c.backgroundColor:match("^#(%x%x%x%x%x%x)$") end
                    for _,e in list(step.elements or {},500) do
                        if e.type=="area" or e.type=="freeform" then
                            A.map.geometry(map,e,width,height,coord)
                        elseif e.type=="arrow" and (e.x1 or e.x) and (e.y1 or e.y) and e.x2 and e.y2 then
                            assert(#map.paths<320,N"Too many map paths")
                            local path={x=coord(e.x1 or e.x,c.width or 1000),y=coord(e.y1 or e.y,c.height or 1000),
                                tx=coord(e.x2,c.width or 1000),ty=coord(e.y2,c.height or 1000),headSize=e.headSize,head=e.showArrowhead~=false,stroke=e.strokeWidth and math.min(10,math.max(1,e.strokeWidth)) or nil,
                                color=type(e.color)=="string" and e.color:match("^#(%x%x%x%x%x%x)$") or nil}
                            map.paths[#map.paths+1]=path
                            if e.label and e.label~="" then
                                map.points[#map.points+1]={x=(path.x+path.tx)/2,y=(path.y+path.ty)/2,
                                    name="",marker="",label=A.clean(e.label,256)}
                            end
                        elseif e.x and e.y and e.type=="roster_group" and map.units and e.slotPositions then
                            -- The portable template carries positions but no roster. Keep the places unclaimed.
                            for _,pos in list(e.slotPositions,120) do
                                map.points[#map.points+1]={x=coord(e.x+pos.dx,width),y=coord(e.y+pos.dy,height),
                                    kind="empty",size=e.size,name="",marker="",label=""}
                            end
                        elseif e.x and e.y then
                            local section=sections[e.sectionId] or {}
                            local linked=e.type=="linked_group"
                            local icon=e.icon or {}
                            local spell=e.spell or (icon.kind=="spell" and icon.ref or nil) or (linked and section.customIcon or nil)
                            local art=e.art or (icon.kind=="art" and icon.ref or nil)
                            if e.type=="boss" and e.bossPortrait and e.displayMode~="dot" then
                                art=e.bossPortrait:match("/boss%-portrait/([%w_'%-]+)%.webp")
                            end
                            local role=e.role or (linked and section.ability and section.ability:lower() or nil)
                            local point={x=coord(e.x,c.width or 1000),y=coord(e.y,c.height or 1000),
                                label=A.map.label(e.text or e.label or e.marker or (map.units and "" or e.role or e.type),e.type),
                                marker=A.clean(e.marker,16),name=A.name(e.player),kind=linked and "group" or e.type,group=e.group,
                                class=e.class or e.wowClass,slot=e.slot,side=e.side or e.labelPosition,style=e.style or e.displayStyle,
                                color=type(e.color)=="string" and e.color:match("^#(%x%x%x%x%x%x)$") or nil,
                                art=art,spec=e.spec,role=role,spell=spell and spell:lower(),iconStyle=e.iconStyle,
                                badgeRole=e.badgeRole,align=e.align,fontSize=e.fontSize,labelSize=e.labelSize,size=e.size,
                                maxLabelChars=e.maxLabelChars,titleColor=e.titleColor and e.titleColor:match("^#(%x%x%x%x%x%x)$"),
                                facing=not e.hideFacing and (e.facing or e.facingAngle) or nil}
                            if not (linked and e.hideTitle) then map.points[#map.points+1]=point end
                            -- In a paired template every named pin already has a seat.
                            -- Keep extra rows only for distinct steps or explicit callouts.
                            if point.name~="" and (not paired or #steps>1 or (point.label~="" and point.label~="player")) then
                                row(p,point.group or map.title,point.name,point.label~="player" and point.label or "",nil,point.class)
                            end
                        end
                    end
                    for _,point in ipairs(map.points) do A.map.validatePoint(point) end
                    A.map.crop(map,c.viewport,width,height)
                    assert(#map.points<=120,N"Too many map labels. Use two steps on oxm.gg.")
                    p.maps[#p.maps+1]=map
                end
            elseif #slots==0 then
                row(p,title,nil,s.text or (type(c.text)=="string" and c.text or ""))
            end
            local groups,index={},0
            for _,g in list(s.groups or c.groups or {},100) do
                local group=A.clean(g.title or title,160)
                if paired and group=="Group 1" and #(s.groups or c.groups)==1 and title~="" then group=title end
                for n=1,number(g.size,1,100) do
                    groups[index]={name=group,slot=n,single=g.size==1}
                    index=index+1
                end
            end
            for i,slot in list(slots,500) do
                local label=slot.label or tostring(i)
                local g=groups[slot.position or i-1]
                local job=g and g.name or title
                if paired and g then
                    if job~=title and title~="" then job=title.." / "..job end
                    if not slot.label then
                        label=(g.single or c.showSlotNumbers==false) and "" or tostring(g.slot)
                    end
                end
                row(p,job.."  "..label,slot.player, (slot.marker and slot.marker.."  " or "")..(slot.notes or ""),
                    g and g.name or title,slot.class,g and g.slot or i)
            end
        end
        A.map.validateGroups(p)
    end
    if d.utilityGroups and #d.utilityGroups>0 then
        local p=page("Utilities")
        for _,g in list(d.utilityGroups,200) do
            local title=A.clean(g.name,160)
            if not g.slots or #g.slots==0 then row(p,title,nil,g.type) end
            for i,slot in list(g.slots or {},100) do
                local target=A.name(slot.target)
                row(p,title,slot.player,(slot.markers or "").." "..(target~="" and ("Target "..target) or ""),title,nil,i)
                if target~="" then row(p,title,target,"From "..A.name(slot.player)) end
            end
        end
    end
    assert(#out.pages>0,N"No assignments found")
    return out
end
A.plan=plan

function A.payload(s)
    assert(type(s)=="string" and #s<=1050000,N"Paste up to 1 MB")
    -- Avoid retrying a trailing whitespace match at every byte of a long
    -- run of spaces in a malformed or formatted export.
    local first=s:find("%S")
    assert(first,N"Paste an OXM export.")
    local last=#s
    while last>first and s:byte(last)<=32 and s:sub(last,last):match("%s") do last=last-1 end
    s=s:sub(first,last)
    assert(s:sub(1,5)~="OXME:",N"Encrypted code. Use an authorized raid export on oxm.gg.")
    local raw=s
    if s:sub(1,1)~="{" then
        s=s:gsub("%s","")
        if s:sub(1,4)=="OXM:" then raw=base64(s:sub(5))
        else
            local decoded,extra=A.zip:DecompressZlib(base64(s))
            raw=assert(decoded,N"Invalid compressed OXM export")
            assert(not extra or extra==0,N"Something follows the code. Put each code on its own line.")
        end
    end
    assert(#raw<=790000,N"Export too large")
    local audit={}
    local d=A.json.decode(raw,audit)
    assert(type(d)=="table",N"Expected an OXM export.")
    local nulls=audit[d]
    if nulls then
        assert(not nulls.splitScope,N"Invalid raid group.")
        assert(not (nulls.wishlists or nulls.groups or nulls.hardreserves or nulls.softreserves or nulls.locks or nulls.picks),
            N"Missing loot data. Copy the full export again.")
    end
    local legacy=d.wishlists~=nil or d.hardreserves~=nil or d.softreserves~=nil
    if legacy or d.type=="reserves" or d.type=="council" then
        assert(not audit.nullRow,N"Missing row. Copy the full export again.")
        -- Empty arrays and objects normally both decode to {}. A malformed
        -- container must not silently clear the current priorities.
        local arrays=audit.arrays
        assert(not arrays.wishlists and not audit[d.wishlists] and not audit[d.groups]
            and (d.hardreserves==nil or arrays.hardreserves)
            and (d.softreserves==nil or arrays.softreserves)
            and (d.type~="reserves" or arrays.picks and arrays.locks)
            and (d.type~="council" or arrays.voters),
            N"Invalid loot data. Copy the full export again.")
    end
    if legacy then
        assert(not (d.type or d.assignments or d.utilityGroups or d.utilities or d.picks or d.locks)
            and (d.groups==nil or d.wishlists) and (d.wishlists==nil or type(d.wishlists)=="table")
            and (d.hardreserves==nil or type(d.hardreserves)=="table")
            and (d.softreserves==nil or type(d.softreserves)=="table"),
            N"Use separate lines for different imports.")
    end
    return d
end
-- The host selects a subset of live officers. Never use the short-name
-- fallback for permissions, even if only one remote namesake is present.
function A.councilPolicy(d,wire)
    assert(d.type=="council" and d.version==1 and d.forever==A.forever and type(d.noSelf)=="boolean",
        N"Check council version, game and self-vote rule.")
    for k in pairs(d) do
        assert(k=="type" or k=="version" or k=="forever" or k=="noSelf" or k=="voters",N"Unexpected council field.")
    end
    local names,members={},{}
    for i,name in list(d.voters,40) do
        assert(name==A.clean(name,100) and name~="", N"Invalid voter name.")
        if A.forever then
            assert(not name:find("[%d%p]"),N"Invalid Forever name.")
            assert(name:match("^[^ %-]+$") or name:match("^[^ %-]+ [^ %-]+$"),N"Use a Forever character name.")
        else
            local realm=GetNormalizedRealmName()
            local base,suffix=name:match("^([^ %-]+)%-([^ ]+)$")
            if not base then
                assert(not wire and not name:find("[ %-]") and realm and realm~="",N"Check voter realm.")
                base,suffix=name,realm
            end
            assert(not base:find("[%d%p]") and not suffix:gsub("[%-]",""):find("%p") and suffix:match("^[^%-]"),N"Invalid voter realm.")
            name=base.."-"..suffix
            assert(#name<=100,N"Voter name too long.")
            if A.key(suffix)==A.key(realm) then name=base end
        end
        local key=A.key(name)
        assert(not members[key],N"Duplicate council voter.")
        names[i],members[key]=name,true
    end
    assert(#names>0 and #names==#d.voters,N"Choose 1 to 40 council voters.")
    return {voters=names,members=members,noSelf=d.noSelf}
end
function A.councilWire(p)
    if not p then return end
    local names={}
    for i,n in ipairs(p.voters) do
        names[i]=(A.forever or n:find("-",1,true)) and n or n.."-"..GetNormalizedRealmName()
    end
    return {type="council",version=1,forever=A.forever,voters=names,noSelf=p.noSelf}
end
-- A promotion in the same raid retires the ballot. Keep its privacy.
-- Keep only restrictions absent from this character's preferences.
function A.carryCouncil(sameRaid)
    if not sameRaid or A.demo then A.raidLimits=nil return end
    local source=A.active or A.hostRules
    if not source then return end -- transient gap while the master resolves
    local limits={}
    if source.private and not A.db.private then limits.private=true end
    if not A.policy and not source.policy and not source.review then
        if source.leadersOnly and not A.db.leadersOnly then limits.leadersOnly=true end
        if source.noSelf and not A.db.noSelf then limits.noSelf=true end
    end
    A.raidLimits=next(limits) and limits or nil
end
function A.councilDefaults()
    local l=A.raidLimits
    if not l or not A.host() or A.demo then return A.db end
    return {private=l.private or A.db.private,leadersOnly=l.leadersOnly or A.db.leadersOnly,
        noSelf=l.noSelf or A.db.noSelf,councilVoteFirst=A.db.councilVoteFirst}
end
function A.checkingRules()
    return type(A.councilReview)=="table" and A.councilReview.checking
end
local function councilBlock()
    if A.checkingRules() then return L["Checking the previous master looter's voting rules."] end
    if A.loadingCouncil then return L["Wait for the group to load."] end
    if A.demo then return L["End practice before setting council voters."] end
    if not IsInGroup() or not A.liveHost() then return L["Only the current group master looter can set voters."] end
    if A.active or A.pending then return L["Finish this loot decision before changing voters."] end
end
function A.setCouncil(p)
    local reason=councilBlock()
    if reason then return false,reason end
    A.policy,A.lastKind,A.recovery,A.checkingVote=p,"council",nil,nil
    A.councilReview=nil
    A.publish()
    return true,p and L["Named council loaded. Only listed live officers can vote."] or L["Local voting rules restored."]
end
function A.decode(s,grouped)
    local d=A.payload(s)
    if d.type=="reserves" then
        assert(not (d.assignments or d.wishlists or d.hardreserves or d.softreserves or d.utilities or d.groups),
            N"Use separate lines for different imports.")
        return "loot",priorities(d)
    end
    assert(not (d.wishlists and (d.softreserves or d.hardreserves)) and not d.locks,
        N"Use separate lines for different imports.")
    if d.type=="council" then
        assert(not grouped,N"Load council settings separately.")
        return "council",A.councilPolicy(d)
    end
    if d.type=="roster" then return grouped and "roster" or "plan",A.fromRoster(d) end
    if d.wishlists or d.softreserves or d.hardreserves then return "loot", priorities(d) end
    if d.v==1 and d.utilities then d={version=1,assignments={},utilityGroups=d.utilities} end
    if d.assignments then return "plan",plan(d) end
    error(N"Use an OXM roster, raid, council, wishlist or reserve export.")
end

local function importError(reason)
    local msg=tostring(reason):gsub("^.-:%d+: ",""):gsub("|","")
    -- The JSON parser may include an entire invalid token in its message.
    local line,col=msg:match(" at line (%d+) col (%d+)$")
    if line then
        if msg:find("^duplicate key ") then return L["Duplicate JSON key. Keep each item's players together in one list."] end
        return L(line=="1" and "Invalid JSON at column {2}. Copy the full export again." or "Invalid JSON at line {1}, column {2}. Copy the full export again.",line,col)
    end
    if msg=="Invalid base64" or msg=="Invalid compressed OXM export" then
        return L("{1}. Copy the complete code without extra text.",L[msg])
    end
    return L[msg]
end

-- A batch is explicit, never union a previous raid's saved snapshots.
-- Failure anywhere leaves both the previous plan and loot table unchanged.
local function batch(s)
    assert(#s<=1050000,N"Batch too large")
    local planData,roster,loot,count=nil,nil,nil,0
    local sources={}
    local function addLine(part)
        local kind,data=A.decode(part,true)
        if kind=="roster" then
            assert(not roster,N"Paste one roster per batch")
            roster=data
        elseif kind=="plan" then
            assert(not planData,N"Paste one assignment export per batch")
            planData=data
        else
            assert(not sources[data.kind],N"Only one export per format. Ranked reserves and wishlist share a format.")
            if data.ranked or data.kind=="Priorities" then
                assert(not sources.ranked,N"Choose ranked reserves or wishlist priorities for this raid.")
                sources.ranked=true
            end
            sources[data.kind]=true
            count=count+1
            if not loot then loot=data
            else
                loot.count=loot.count+data.count
                assert(loot.count<=12000,N"Too many wishes")
                for id in pairs(data.hard) do loot.hard[id]=true end
                if data.quantities then loot.quantities=data.quantities end
                for id,claims in pairs(data.items) do
                    local list=loot.items[id] or {}
                    for _,claim in ipairs(claims) do list[#list+1]=claim end
                    loot.items[id]=list
                end
            end
        end
    end
    -- Preserve exact byte offsets in the original edit box, including CRLF
    -- and empty lines. Don't retain a second copy of the paste for repair.
    local index,first=0,1
    while first<=#s do
        local stop=s:find("[\r\n]",first) or #s+1
        local part=s:sub(first,stop-1)
        index=index+1
        if part:find("%S") then
            local ok,msg=pcall(addLine,part)
            if not ok then
                return nil,L("Line {1}",index).."    "..importError(msg),{line=index,start=first-1,stop=stop-1,prior=not not (planData or roster or loot)}
            end
        end
        first=stop+((s:byte(stop)==13 and s:byte(stop+1)==10) and 2 or 1)
    end
    if count>1 then
        local order={LC=1,Rank=2,SR=3}
        loot.kind=N"Combined priorities"
        for _,list in pairs(loot.items) do
            table.sort(list,function(a,b)
                if a.origin~=b.origin then return order[a.origin]<order[b.origin] end
                if a.tier~=b.tier then return a.tier<b.tier end
                return a.name<b.name
            end)
        end
    end
    if roster then
        if planData then
            table.insert(planData.pages,1,roster.pages[1])
            planData.seats=planData.seats+roster.seats
            planData.incomplete=planData.incomplete+roster.incomplete
        else planData=roster end
    end
    assert(planData or loot,N"Paste an OXM export.")
    if planData then return "plan",planData,loot end
    return "loot",loot
end
function A.priorityCounts(loot,compact)
    if not loot.hardCount then
        local n=0
        for _ in pairs(loot.hard) do n=n+1 end
        loot.hardCount=n
    end
    local claims=L("{1} {1|wish|wishes}",loot.count)
    if loot.hardCount==0 then return claims end
    if compact and loot.count>0 then return L("{1} · {2} HR",claims,loot.hardCount) end
    local hard=L("{1} {1|hard reserve|hard reserves}",loot.hardCount)
    return loot.count==0 and hard or claims.." + "..hard
end
local function prepare(s,multiple,size)
    local function read()
        if multiple=="Season" then return "season",A.seasonCsv(s) end
        if type(multiple)=="string" then return A.readRosterText(s,multiple,size) end
        if multiple then return batch(s) end
        return A.decode(s)
    end
    local ok,kind,data,combined,warning=pcall(read)
    if not ok then return nil,importError(kind) end
    if not kind then return nil,data,combined end
    return {kind=kind,data=data,combined=combined,warning=warning}
end
local function apply(stage)
    local kind,data,combined,warning=stage.kind,stage.data,stage.combined,stage.warning
    if kind=="council" then return A.setCouncil(data) end
    if kind=="season" then
        A.report,A.reportVisible,A.lastKind=data,true,kind
        return true,L("{1} wishes loaded. Only you see them. Your priorities stay as they are.",#data)
    end
    local queued=0
    if combined then A.db.loot=combined end
    if kind=="loot" then A.db.loot=data end
    -- Saved priorities remain useful for display. Only a new host import
    -- enables unattended group looting for this session and leadership.
    if kind=="loot" or combined then
        if A.db.siteLoaded then A.db.siteLoaded.loot=nil end
        if A.sheets and A.host() then A.sheets.cancel() end
        if combined then A.db.loot.planScope=data.splitScope
        else A.db.loot.planScope=A.splitScope() end
        if A.pickHandover then
            for _,claims in pairs(A.db.loot.items) do
                if claims[1] and claims[1].origin=="LC" then A.pickHandover=nil break end
            end
        end
        A.personal.reset()
        if A.invalidateItems then A.invalidateItems() end
        A.db.stale=nil
        A.sweepImport=IsInGroup() and A.host() and A.db.loot or nil
        if A.active then A.refreshPriorities() end
        if A.restoreClaimed then queued=A.restoreClaimed() end
    end
    A.lastKind=kind
    local ok,message
    if kind=="loot" then
        A.reportVisible=nil
        ok,message=true,L[data.kind].."  /  "..L("{1}. Refresh after awards.",A.priorityCounts(data))
    else
        ok,message=A.adoptPlan(data,combined,warning,stage.review)
    end
    if queued>0 then
        message=L(A.sweep and A.sweep.mode=="ask" and "{1} skipped {1|slot|slots} waiting in Loot check." or "{1} skipped {1|slot|slots} back in the queue.",queued).." "..message
    end
    return ok,message
end
-- Match each copy once. Rank, spec and notes can change even if the
-- player and item counts are identical. Never resolve names from the raid.
local function differences(old,new,recheck)
    local rows,byKind={},{}
    local function category(kind,label)
        local row={label=label,before=0,after=0,removed=0}
        rows[#rows+1],byKind[kind]=row,row
    end
    category("LC",N"Council picks")
    category("HR",N"Hard reserves")
    category("Rank",N"Ranked wishes")
    category("SR",N"Soft reserves")
    local picks={}
    byKind.LC.picks=picks
    local function pick(id,claim,removed,unchanged)
        -- Each unmatched copy has its own row. Never pair two different
        -- recipients just because their positions in the export coincide.
        picks[#picks+1]={id=tonumber(id),claim=claim,removed=removed,unchanged=unchanged,order=#picks+1}
    end
    local function remove(row,id,claim)
        if claim.origin=="LC" then pick(id,claim,true) end
        local name=claim.name
        row.removed=row.removed+1
        if not row.example or tonumber(id)<row.item then
            row.item=tonumber(id)
            row.example="#"..id..(name and "    "..name or "")
        end
    end
    local function key(v)
        return (v.origin or "Rank")..":"..tostring(v.tier)..(v.os and "O" or "M")..A.key(v.name).."\0"..(v.note or "")
    end
    local hard=byKind.HR
    hard.changes,hard.adjusted={},0
    local function record(id,before,after,action)
        hard.changes[#hard.changes+1]={id=tonumber(id),before=before,after=after,action=action}
    end
    for id in pairs(new.hard) do
        hard.after=hard.after+1
        if not (old and old.hard[id]) then
            record(id,N"None",new.quantities and new.quantities[id] or N"No count",N"Added")
        end
    end
    for id in pairs(old and old.hard or {}) do
        hard.before=hard.before+1
        local before,after=old.quantities and old.quantities[id],new.quantities and new.quantities[id]
        if not new.hard[id] then
            hard.removed=hard.removed+1
            record(id,before or N"No count",N"None",N"Removed")
        elseif before~=after then
            hard.adjusted=hard.adjusted+1
            record(id,before or N"No count",after or N"No count",N"Count changed")
        end
    end
    table.sort(hard.changes,function(a,b) return a.id<b.id end)
    local previous=old and old.items or {}
    for id,list in pairs(new.items) do
        local counts={}
        local before=previous[id]
        for _,v in ipairs(before or {}) do
            local row=byKind[v.origin] or byKind.Rank
            row.before=row.before+1
            local k=key(v)
            counts[k]=(counts[k] or 0)+1
        end
        for _,v in ipairs(list) do
            local row=byKind[v.origin] or byKind.Rank
            row.after=row.after+1
            local k=before and key(v)
            if k and (counts[k] or 0)>0 then
                counts[k]=counts[k]-1
                if recheck and v.origin=="LC" then pick(id,v,false,true) end
            elseif v.origin=="LC" then
                pick(id,v,false)
                if not row.pickId or tonumber(id)<row.pickId then
                    row.pickId=tonumber(id)
                    row.pick="#"..id.."    "..v.name
                end
            end
        end
        for _,v in ipairs(before or {}) do
            local k=key(v)
            if counts[k]>0 then
                remove(byKind[v.origin] or byKind.Rank,id,v)
                counts[k]=counts[k]-1
            end
        end
    end
    for id,list in pairs(previous) do
        if not new.items[id] then
            for _,v in ipairs(list) do
                local row=byKind[v.origin] or byKind.Rank
                row.before=row.before+1
                remove(row,id,v)
            end
        end
    end
    table.sort(picks,function(a,b)
        if a.id~=b.id then return a.id<b.id end
        if a.removed~=b.removed then return a.removed end
        return a.order<b.order
    end)
    return rows
end

-- Compare the inputs to voting rights by value. Roster events rebuild
-- tables and can shuffle unit tokens even when the same people retain
-- their roles. Read live roles and identities again at the actual click.
local function councilInputs(incoming)
    local defaults=A.councilDefaults()
    local rules=A.active or (A.host() and defaults or A.hostRules)
    local policy=A.active and A.active.policy or A.policy
    local state={
        me=A.me,guid=A.guid,player=UnitGUID("player"),leader=A.leader,controller=A.controller,master=A.master,
        demo=A.demo,group=IsInGroup(),raid=IsInRaid(),size=GetNumGroupMembers(),live=A.liveController(A.controller),
        active=A.active and A.active.id,pending=A.pending,review=A.councilReview,loading=A.loadingCouncil,
        recovery=A.recovery,checkingVote=A.checkingVote,
        paused=not not (A.councilReview or A.loadingCouncil or rules and rules.review),reason=councilBlock(),
        known=rules~=nil,policy=policy,leadersOnly=rules and rules.leadersOnly,private=rules and rules.private,
        noSelf=not not (policy or rules or {}).noSelf,quorum=A.db.quorum,
        defaultLeaders=defaults.leadersOnly,defaultSelf=defaults.noSelf,defaultPrivate=defaults.private,
        incomingSelf=incoming.noSelf,
    }
    local function remember(prefix,p)
        if not p then return end
        state[prefix]=table.concat(p.voters,"\0")
        for key,value in pairs(p.members) do state[prefix..key]=value end
    end
    remember("old:",policy)
    remember("new:",incoming)
    for name,u in pairs(A.units) do
        state["id:"..name]=not A.demo and UnitGUID(u) or false
        state["status:"..name]=A.unavailable(name)
        state["role:"..name]=A.liveOfficer(name) and N"Officer" or N"Member"
        if not A.demo then
            state["leader:"..name]=UnitIsGroupLeader(u)
            state["assist:"..name]=UnitIsGroupAssistant(u)
        end
    end
    return state
end
local function unchangedCouncil(previous,incoming)
    local current=councilInputs(incoming)
    for k,v in pairs(previous) do if current[k]~=v then return false end end
    for k,v in pairs(current) do if previous[k]~=v then return false end end
    return true
end

local function councilAccess(state,incoming)
    local before={host=state.controller,policy=state.policy,leadersOnly=state.leadersOnly}
    local after={host=state.controller,policy=incoming}
    local current=state.known and state.live and not state.paused
    local access={rows={},gained=0,lost=0,blocked=0,paused=state.paused,noSelf=state.noSelf,
        reason=state.reason,unknown=not current and not state.paused}
    -- Only exact identities can grant permission. A unique remote namesake
    -- must never stand in for an absent local voter with the same short name.
    local names={}
    local function include(name)
        local key=A.key(name)
        names[key]=A.byName[key] or name
    end
    if state.policy then for _,n in ipairs(state.policy.voters) do include(n) end end
    for _,n in ipairs(incoming.voters) do include(n) end
    if current then
        for n in pairs(A.officers) do if A.canVote(before,n) then include(n) end end
    end
    for key,name in pairs(names) do
        local here=A.units[name]
        local listed=incoming.members[key]==true
        local wasListed=state.policy and state.policy.members[key]==true or false
        local had=current and A.canVote(before,name) or false
        local has=A.canVote(after,name) or false
        local role=not here and N"Not in group" or name==state.controller and L["Master looter"]
            or name==state.leader and L["Raid leader"] or state["assist:"..name] and L["Assistant"]
            or A.demo and A.officers[name] and L["Assistant"] or L["Raider"]
        local issue=not here and N"Not in group" or state["status:"..name]
        if listed and not has then
            access.blocked=access.blocked+1
            if here and issue~="Check name" then issue=N"Needs officer role" end
        end
        if has and not had then access.gained=access.gained+1 end
        if had and not has then access.lost=access.lost+1 end
        access.rows[#access.rows+1]={name=name,role=role,before=had,after=has,listed=listed,wasListed=wasListed,issue=issue}
    end
    local function rank(r)
        if r.listed and not r.after then return 1 end
        if r.issue then return 2 end
        if r.before~=r.after then return 3 end
        if r.listed~=r.wasListed then return 4 end
        return 5
    end
    table.sort(access.rows,function(a,b)
        if rank(a)~=rank(b) then return rank(a)<rank(b) end
        return a.name<b.name
    end)
    -- No targets, ballots or notes belong in the staged comparison.
    local function totals(round)
        if not round then return {eligible=0,online=0,needed=1} end
        local s=A.councilStats(round)
        return {eligible=s.eligible,online=s.online,needed=s.needed}
    end
    access.before,access.after=totals(current and before),totals(after)
    return access
end

-- A swap edits a settled, named council only. Unlike an import it cannot
-- resolve a paused handover or discard a recoverable vote.
local function swapBlock()
    local reason=councilBlock()
    if reason then return reason end
    if A.recovery or A.checkingVote then return L["Finish the saved vote first."] end
    if A.councilWaiting or not A.guid or UnitGUID("player")~=A.guid then return L["Wait for the group to load."] end
    if A.councilReview or (A.hostRules and A.hostRules.review) then return L["Council rules need review first."] end
    if not A.policy then return L["Load a named council first."] end
end
function A.canSwapVoter()
    return not swapBlock()
end
local function replacement(policy,name)
    local key=A.key(name)
    return A.byName[key]==name and not policy.members[key] and A.liveOfficer(name) and not A.unavailable(name)
end
local swapChanged=N"Council or group changed. Choose voters again."

local function previewStage(text,stage,strict)
    local db,loot,plan,received,shared,policy,stale=A.db,A.db.loot,A.db.plan,A.received,A.shared,A.policy,A.db.stale
    local incoming=stage.combined or (stage.kind=="loot" and stage.data)
    local takeover=A.pickHandover
    local recheck=takeover or (loot and loot.hostChanged)
    local rows=incoming and differences(loot,incoming,recheck)
    local reviewDeliveries=rows and recheck and rows[1].after>0
    local preview={rows=rows,reviewLocks=rows and (rows[2].removed>0 or rows[2].adjusted>0),current=received or plan,
        reviewPicks=reviewDeliveries or rows and rows[1].removed>0,picks=rows and rows[1].picks,
        reviewDeliveries=reviewDeliveries,loot=incoming,season=stage.kind=="season" and stage.data,warning=stage.warning,
        plan=stage.kind=="plan" and stage.data,council=stage.kind=="council" and stage.data,policy=policy,
        sharing=shared or received}
    local council
    if preview.council then
        council=councilInputs(stage.data)
        preview.access=councilAccess(council,stage.data)
    end
    -- Stage the whole batch once. Selection never reparses the paste, changes
    -- the website's priorities or sends those private records to the group.
    local leader,controller,master=A.leader,A.controller,A.master
    if stage.combined then
        preview.wrongSplit=stage.data.splitScope and stage.data.splitScope~=A.splitScope()
        local split=leader and controller and leader~=controller
        preview.scope=split and leader==A.me and "plan"
            or (received or split and controller==A.me) and "loot" or "both"
    end
    if preview.plan and A.planIndex and (not strict or preview.scope or preview.reviewPicks or preview.reviewLocks) then
        preview.changes=A.planIndex.compare(preview.current,preview.plan)
        stage.review=preview.changes
    end
    function preview.valid(draft)
        if stage.swap and (swapBlock() or not replacement(policy,stage.swap)) then return false end
        if council and not unchangedCouncil(council,stage.data) then return false end
        if incoming and (A.pickHandover~=takeover or A.controller~=controller) then return false end
        if stage.combined then
            if A.leader~=leader or A.controller~=controller or A.master~=master then return false end
            if controller and IsInGroup() and not A.liveController(controller) then return false end
        end
        return draft==text and A.db==db and db.loot==loot and db.plan==plan and A.received==received
            and A.shared==shared and A.policy==policy and db.stale==stale
    end
    function preview.apply(draft)
        if not preview.valid(draft) then return false,stage.swap and swapChanged or L["Import changed. Preview the paste again."] end
        if stage.combined then
            if preview.scope=="loot" then
                if preview.wrongSplit then return false,L["This is for a different raid group. Sync the matching raid plan first."] end
                return apply({kind="loot",data=stage.combined})
            elseif preview.scope=="plan" then
                return apply({kind="plan",data=stage.data,review=stage.review})
            elseif preview.scope~="both" then
                return false,L["Choose what to import."]
            end
        end
        return apply(stage)
    end
    return preview
end
function A.voterSwap()
    local reason=swapBlock()
    if reason then return nil,reason end
    local policy,db=A.policy,A.db
    local state=councilInputs(policy)
    local model={outgoing={},incoming={}}
    local seats,choices={},{}
    for i,listed in ipairs(policy.voters) do
        local name=A.byName[A.key(listed)] or listed
        model.outgoing[i],seats[name]=name,i
    end
    for name in pairs(A.officers) do
        if replacement(policy,name) then
            model.incoming[#model.incoming+1]=name
            choices[name]=true
        end
    end
    table.sort(model.incoming)
    function model.valid()
        return A.db==db and A.policy==policy and not swapBlock() and unchangedCouncil(state,policy)
    end
    function model.preview(oldName,newName)
        if not model.valid() then return nil,swapChanged end
        local seat=seats[oldName]
        if not seat or not choices[newName] or not replacement(policy,newName) then
            return nil,L["Choose a listed voter and an online officer outside the council."]
        end
        -- Only replace the selected seat. Keep every other name as imported,
        -- including absent players and exact realm or Forever identities.
        local voters={}
        for i,name in ipairs(policy.voters) do voters[i]=i==seat and newName or name end
        local ok,p=pcall(A.councilPolicy,{type="council",version=1,forever=A.forever,noSelf=policy.noSelf,voters=voters})
        if not ok or not A.canVote({policy=p},newName) then return nil,L["Check the replacement officer's name."] end
        return previewStage(nil,{kind="council",data=p,swap=newName},true)
    end
    return model
end
function A.previewImport(text,several,strict)
    local stage,msg,issue=prepare(text,several)
    if not stage and not strict and not several and text:find("[\r\n]") then
        local batchStage,reason,failed=prepare(text,true)
        if batchStage or failed and failed.prior or text:find("%S[ \t]*[\r\n]%s*e[AJNF]") then
            stage,msg,issue=batchStage,reason,failed
        end
    end
    if not stage then return nil,msg,issue end
    return previewStage(text,stage,strict)
end
-- One way in for every kind of paste. Two kinds of text leave something open:
-- a roster table names no raid size, and bare names can be a roster or a list.
-- Those come back with choices. Everything else is recognised from the text.
local function nameLine(line)
    return #line<=210 and line:find("^[%a\128-\255][%a\128-\255' %->]*$")~=nil and not line:find("%S"..("%S"):rep(40))
end
local function onlyNames(text)
    local codes,names=0,0
    for line in (text:gsub("\r\n?","\n").."\n"):gmatch("([^\n]*)\n") do
        line=line:match("^%s*(.-)%s*$")
        if line:find("^OXM:") and names==0 then codes=codes+1
        elseif line:find("^%[.+%]$") and codes>0 then names=names+1
        elseif line~="" then
            if not nameLine(line) then return false end
            names=names+1
        end
    end
    return names>0,codes
end
function A.readPaste(text,as)
    local plain=text:gsub("^\239\187\191","")
    if #text>1050000 then return nil,L["This is too much text. Paste up to 1 MB."] end
    local function view(mode,size,choices)
        local stage,msg,issue=prepare(text,mode,size)
        if not stage then return nil,msg,issue end
        local preview=previewStage(text,stage)
        preview.mode,preview.choices,preview.picked=mode,choices,size or mode
        return preview
    end
    -- oxm.gg puts quotes around every heading.
    local heading=(plain:match("^%s*([^\r\n]*)") or ""):gsub('"',"")
    if heading:find("^Group,Slot,Name,") then
        local sizes={}
        for _,n in ipairs(A.forever and {10,20,40} or {10,25}) do sizes[#sizes+1]={n,L("{1} players",n)} end
        if type(as)~="number" then return {ask=L["How big is the raid? The table does not say who is on the bench."],mode="CSV",choices=sizes} end
        return view("CSV",as,sizes)
    elseif heading:find("^Character,Class,Group,Admission,") then return view("Season") end
    local names,codes=onlyNames(plain)
    if names then
        local list,msg,issue=view("Names")
        if codes>0 then
            if list then return list end
            -- A wrapped code can end in a short line that looks like a name.
            local single=A.previewImport(text)
            if single then return single end
            return nil,msg,issue
        end
        local roster=not plain:find(">",1,true) and view("MRT")
        if roster and list then
            local choices={{"MRT",N"Raid roster"},{"Names",N"List of names"}}
            local chosen=as=="Names" and list or roster
            chosen.choices=choices
            return chosen
        end
        if roster or list then return roster or list end
        return nil,msg,issue
    end
    local several=text:find("[}%w+/=][ \t]*[\r\n]%s*{") or text:find("%S[ \t]*[\r\n]%s*OXM:")
    return A.previewImport(text,several and true or nil)
end
function A.import(s,multiple,size,reviewCouncil)
    local stage,msg=prepare(s,multiple,size)
    if not stage then return false,msg end
    if reviewCouncil and stage.kind=="council" then return nil,nil,nil,previewStage(s,stage,true) end
    return apply(stage)
end
function A.pairCounts(data)
    local filled,total=0,0
    for _,p in ipairs(data.pages) do
        if not p.roster then total=total+1 end
        if p.paired then filled=filled+1 end
    end
    return filled,total
end
function A.planCounts(data)
    local pages=L("{1} {1|page|pages}",#data.pages)
    local seats=data.seats==0 and L["Template only. No player names."] or L("{1} {1|named position|named positions}",data.seats)
    local filled,total=A.pairCounts(data)
    if filled>0 and total>1 then seats=L("{1} / {2} bosses paired. Check names against OXM.",filled,total) end
    return pages.."  /  "..seats
end
function A.adoptPlan(data,combined,warning,review)
    local before=A.received or A.db.plan
    A.db.plan,A.lastKind=data,"plan"
    if A.db.siteLoaded then A.db.siteLoaded.plan,A.db.siteLoaded.roster=nil,nil end
    if A.stopSharing then A.stopSharing(true) end
    A.received,A.shared,A.acks,A.receivedPin=nil,nil,nil,nil
    local changed=A.checkLootScope(before)
    if A.planIndex and A.planPosition then
        A.planIndex.revision(before,data,review)
    else
        A.page,A.step,A.offset=1,1,0
        A.rosterView,A.wide,A.board,A.mine=nil,A.map.expanded(data),false,false
        if A.teams then A.teams.page=1 end
    end
    if changed then return true,L["Raid group changed. Import the loot priorities for this raid."] end
    if warning and warning~="" then return true,warning end
    return true,(combined and L("{1} wishes",combined.count).."   /   " or "")..A.planCounts(data)
end
