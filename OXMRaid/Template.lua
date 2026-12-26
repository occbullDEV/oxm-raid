local _,A=...
local L=A.L
local N=A.N
-- Copy names omits empty seats. Only project a complete set of explicit lists.
-- Measure UTF-8 by code point so accented names keep their column alignment.
local function chars(s)
    local _,n=s:gsub("[^\128-\191]","")
    return n
end
local function project(link,groups,output)
    local team=assert(groups[link.groupIndex],N"Unknown linked group")
    local style=link.displayStyle or "circles"
    local bar=style=="bar"
    assert(bar or style=="cluster" or style=="circles",N"Use a named OXM export for this display style.")
    assert(not link.restFill and not link.sourceMode and not link.maxSlots,N"Use a named OXM export for dynamic groups.")
    local size=link.size or 14
    local spacing=link.spacing or math.floor(size*2.8+.5)
    local radius=math.max(size*3,2*size+2*spacing)
    local vertical=link.orientation=="vertical"
    local title=team.linked and team.title or (link.label~="" and link.label) or team.title or "Group"
    local ts=link.labelSize or 10
    local fs=math.max(7,ts*.9)
    local r=math.max(4,fs*.55)
    local num=link.showSlotNumbers and (#tostring(#team.slots)+1)*fs*.56+3 or 0
    local right=link.nameIconPosition=="right"
    local cell,x0,offset=spacing,link.x,0
    if bar then
        for _,slot in ipairs(team.slots) do
            local length=chars(slot.player)
            if link.maxLabelChars and link.maxLabelChars>0 then length=math.min(length,link.maxLabelChars) end
            cell=math.max(cell,num+2*r+8+length*fs*.56)
        end
        local tw=chars(title)*ts*.55+((team.spell or team.role) and ts+4 or 0)
        local width=math.max(vertical and cell or cell*#team.slots,link.hideTitle and 0 or tw)
        if right then x0=x0-width-10 end
        if link.titleAlign~="left" then offset=(width-tw)*(link.titleAlign=="right" and 1 or .5) end
    end
    if not link.hideTitle then
        output[#output+1]={type="group",label=title,style=style,x=x0+offset,labelSize=ts,
            role=team.role,spell=team.spell,y=link.y-((bar or style=="cluster") and 0 or size+ts)}
    end
    for i,slot in ipairs(team.slots) do
        local col=link.reverseOrder and #team.slots-i or i-1
        local x,y=link.x,link.y
        if style=="cluster" then
            local angle=(i-1)*math.pi*2/#team.slots
            local nudge=link.nudges and link.nudges[i]
            x=x+math.sin(angle)*radius+(nudge and nudge.dx or 0)
            y=y-math.cos(angle)*radius+(nudge and nudge.dy or 0)
        elseif bar then
            x=x0+5+(vertical and 0 or col*cell)+(right and cell-r or num+r)
            y=y+(link.hideTitle and 0 or ts+2)+7+r+(vertical and col*(2*r+4) or 0)
        elseif vertical then y=y+spacing*col else x=x+spacing*col end
        output[#output+1]={type="player",player=slot.player,group=title,x=x,y=y,style=style,
            side=bar and (right and "left" or "right") or (link.slotLabelPositions and link.slotLabelPositions[i]) or link.slotLabelPosition,
            size=bar and r or size,labelSize=fs,slot=link.showSlotNumbers and i or nil}
    end
end

-- An optional split roster supplies class art and a membership cross-check.
-- Do not infer seats, specs, swaps or jobs from the roster.
local function attachRoster(result,roster)
    local exact,short={},{}
    local page=roster.pages[1]
    for _,r in ipairs(page.rows) do
        if r.name~="" then
            local key=A.key(r.name)
            exact[key]=r
            if not A.forever then
                local base=key:match("^[^%-]+")
                if short[base]==nil then short[base]=r else short[base]=false end
            end
        end
    end
    local function fill(row)
        if row.name=="" then return end
        local key=A.key(row.name)
        local entry
        if A.forever or key:find("-",1,true) then entry=exact[key] else entry=short[key] end
        assert(entry,N"Name absent or ambiguous in supplied roster. Check both exports.")
        row.name,row.class=entry.name,entry.class
    end
    for _,paired in ipairs(result.pages) do
        if paired.paired then
            for _,r in ipairs(paired.rows) do fill(r) end
            for _,m in ipairs(paired.maps) do
                for _,point in ipairs(m.points) do fill(point) end
            end
        end
    end
    result.pages[#result.pages+1]=page
    result.seats=result.seats+roster.seats
    result.incomplete=result.incomplete+roster.incomplete
end
local function bindBoss(boss,blocks,sections,byId)
    local teams,used={},{}
    local shape=L["Copy names skips empty seats. Fill every seat on OXM and keep blank lines between groups."]
    local total=0
    for _,s in ipairs(boss.sections) do
        if s.sectionType=="group" or s.sectionType=="logic_group" then
            byId[s.localId]=s
            local key=A.clean(s.title,200)
            if sections then
                assert(not used[key],N"Duplicate section titles. Copy one section at a time.")
                blocks=assert(sections[key],L("Missing [{1}]. Paste Copy names below that heading.",key))
                used[key]=true
            else
                assert(total==0,N"Put [Section title] before each Copy names list.")
            end
            local groups,slots=s.content.groups,{}
            assert(#groups==#blocks and #s.slots>0,shape)
            for _,v in ipairs(s.slots) do
                local n=v.position
                assert(n>=0 and n%1==0 and n<#s.slots and not slots[n+1] and not v.player,shape)
                slots[n+1]=v
            end
            local offset=0
            local sectionTeams={}
            teams[s.localId]=sectionTeams
            for i,g in ipairs(groups) do
                local block=blocks[i]
                assert(#block==g.size and offset+#block<=#slots,shape)
                for j,entry in ipairs(block) do
                    assert(not entry.target,N"Use Copy names from a group, not a utility.")
                    slots[offset+j].player=entry.player
                end
                offset=offset+#block
                local role=s.content.ability
                sectionTeams[i-1]={slots=block,spell=s.content.customIcon,
                    role=(role=="Tank" or role=="Healer") and role:lower() or nil}
            end
            assert(offset==#slots,shape)
            total=total+offset
            s.slots=slots
        else
            assert((s.sectionType=="text" or s.sectionType=="map") and #(s.slots or {})==0,
                N"This section needs the named export.")
        end
    end
    for key in pairs(sections or {}) do assert(used[key],L("Unknown section heading [{1}].",key)) end
    assert(total>0,N"No groups to pair on this boss.")
    return total,teams
end

-- Only follow references after all named bosses are bound. An omitted
-- boss can still be viewed, but cannot supply names to another page.
local function resolveBoss(boss,teams,byId)
    local function find(ref)
        assert(ref and (not ref.kind or ref.kind=="section") and byId[ref.sectionId],
            N"Missing linked section. Include the source boss or use a named export.")
        return assert(byId[ref.sectionId].slots[ref.position+1],N"Map or text points to an unknown seat.")
    end
    local function resolve(str)
        if not str then return end
        local result=str:gsub("{slot:([^:}]+):(%d+)}",function(id,n)
            return find({sectionId=id,position=tonumber(n)}).player
        end)
        assert(not result:find("{slot:",1,true),N"This plan points to a missing section.")
        return result
    end
    boss.notes=resolve(boss.notes)
    for id,sectionTeams in pairs(teams) do
        local s=byId[id]
        for _,v in ipairs(s.slots) do
            local source,depth=v,0
            while source.linkedFrom do
                depth=depth+1
                assert(depth<=8,N"Circular or overly long seat link. Check OXM.")
                source=find(source.linkedFrom)
                assert(A.key(source.player)==A.key(v.player),N"Linked seat names disagree. Check OXM.")
            end
            v.notes=resolve(v.notes)
        end
        for i,g in ipairs(s.content.groups) do
            local ref=g.slotLink or g.slotRef
            if ref then g.title=find(ref).player end
            sectionTeams[i-1].title=g.title or s.title
            sectionTeams[i-1].linked=ref
        end
    end
    for _,s in ipairs(boss.sections) do
        local c=s.content
        if s.sectionType=="text" then
            s.text=resolve(type(c)=="string" and c or c and c.text)
        elseif s.sectionType=="map" then
            for _,step in ipairs(c.steps and #c.steps>0 and c.steps or {c}) do
                local output={}
                for _,e in ipairs(step.elements or {}) do
                    assert(not e.player and e.type~="roster_group",N"Dynamic roster or named pin. Use the named export.")
                    if e.type=="linked_group" then
                        project(e,assert(teams[e.sectionId],N"Unknown linked section."),output)
                    else
                        if e.type=="player" and e.slotRef then
                            e.player=find(e.slotRef).player
                            e.class,e.wowClass,e.spec=nil,nil,nil
                        elseif e.type=="player" then
                            assert(e.role and not e.characterId,N"This plan has a pin without a player. Export it with names.")
                        elseif e.type=="boss" and e.bossPortrait and e.displayMode~="dot" then
                            e.art=e.bossPortrait:match("/boss%-portrait/([%w_'%-]+)%.webp")
                        elseif e.type=="add" and e.icon and e.icon.kind=="art" then e.art=e.icon.ref end
                        if e.hideFacing then e.facingAngle=nil end
                        output[#output+1]=e
                    end
                    assert(#output<=500,N"Too many elements in this step.")
                end
                step.elements=output
            end
        end
    end
end

function A.pairTemplate(d,blocks,count,roster,sections,bosses)
    assert(d.version==3 and (d.scope=="section" or d.scope=="boss" or d.scope=="raid")
        and #d.assignments>0 and #d.assignments<=120 and not (d.utilityGroups and #d.utilityGroups>0),
        N"Use an OXM v3 raid, boss or group template.")
    if d.expansion then
        assert(d.expansion==(A.forever and "CLASSIC_PLUS" or "TBC"),N"Use the matching client.")
    end
    local paired,total,byId,teams,ids={},0,{},{},{}
    for _,boss in ipairs(d.assignments) do
        assert(#boss.sections<=250,N"Too many sections.")
        for _,s in ipairs(boss.sections) do
            assert(type(s.localId)=="string" and #s.localId>0 and not ids[s.localId],N"Missing or repeated section ID.")
            ids[s.localId]=true
        end
    end
    local function bind(boss,lists)
        local n,groups=bindBoss(boss,blocks,lists,byId)
        paired[boss],teams[boss],total=true,groups,total+n
    end
    if bosses then
        local matched={}
        for _,boss in ipairs(d.assignments) do
            local title=A.clean(boss.customTitle or boss.bossName,256)
            if bosses[title] then
                assert(not matched[title],N"Duplicate boss title. Export that boss separately.")
                matched[title]=true
                bind(boss,bosses[title])
            end
        end
        for key in pairs(bosses) do assert(matched[key],L("Unknown boss [[{1}]]. Use the exact plan title.",key)) end
    else
        assert(#d.assignments==1,N"Multiple bosses. Put [[Boss name]] before each boss's section lists.")
        bind(d.assignments[1],sections)
    end
    assert(total==count,N"Some names could not be matched to seats.")
    for _,boss in ipairs(d.assignments) do
        if paired[boss] then resolveBoss(boss,teams[boss],byId) end
    end
    local result=A.plan(d,paired)
    -- Mixed named exports must never masquerade as an unfilled page.
    for _,page in ipairs(result.pages) do
        if not page.paired then
            for _,r in ipairs(page.rows) do
                assert(r.name=="" or r.change,N"Use a template without existing player names.")
            end
        end
    end
    if roster then attachRoster(result,roster) end
    return result
end
