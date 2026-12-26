local _,A=...
local N=A.N
local L=A.L
local UnitIsConnected=A.safe.UnitIsConnected
local W=A.W
local c=W.c
local Index={}
A.planIndex=Index

-- Compare the normalized addon views, never the original OXM payload.
-- Match a repeated title or slot by occurrence, independently of other titles.
local function pageKey(p)
    return (p.roster and "roster" or p.compact and "names" or "page").."\0"..p.title
end
local function title(m) return m.title end
local function label(r) return r.label end
local function align(old,new,key,visit)
    local buckets,used={},{}
    for i,item in ipairs(old) do
        local k=key(item)
        local bucket=buckets[k]
        if not bucket then bucket={at=1} buckets[k]=bucket end
        bucket[#bucket+1]=i
    end
    for i,item in ipairs(new) do
        local bucket=buckets[key(item)]
        local j=bucket and bucket[bucket.at]
        if j then used[j]=true bucket.at=bucket.at+1 end
        visit(j and old[j],item,j,i)
    end
    for j,item in ipairs(old) do if not used[j] then visit(item,nil,j) end end
end
local function equal(a,b)
    if a==b then return true end
    if type(a)~="table" or type(b)~="table" then return false end
    for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
local function changedMarker(a,b)
    local function markers(map)
        local out={}
        if map then
            for _,e in ipairs(map.points) do
                if A.duties.mine(e.name) then out[#out+1]=e end
            end
        end
        return out
    end
    return not equal(markers(a),markers(b))
end
-- Keep the review local and bounded. Large replacements retain personal
-- changes first. Never retain entire old scenes or attach this to a plan.
function Index.compare(before,data)
    if not before or not before.pages then return end
    local result={items={},mine={},count=0,pages={},location={},phases={},notesOnly=true}
    local function add(i,page,phase,what,was,now,who,oldNote,newNote,noteChange)
        if not noteChange then result.notesOnly=false end
        result.count=result.count+1
        if who then result.personal=(result.personal or 0)+1 end
        if i then result.pages[i]=true end
        local rows=who and result.mine or result.items
        if #rows<512 then
            rows[#rows+1]={i=i,page=page,phase=phase,what=what,was=was,now=now,oldNote=oldNote,newNote=newNote,noteChange=noteChange}
        end
    end
    align(before.pages,data.pages,pageKey,function(a,b,j,i)
        local page=(b or a).title
        if i and j then result.location[j]=i result.phases[j]={} end
        if not a or not b then
            add(i,page,nil,L["Page"],a and L["Removed"] or "",b and L["Added"] or "")
        end
        align(a and a.rows or {},b and b.rows or {},label,function(r,s)
            if r and s and r.name==s.name and r.note==s.note and r.class==s.class and r.spec==s.spec
                and r.group==s.group and r.slot==s.slot then return end
            if (not a or not b) and (s or r).name=="" then return end
            local function value(v)
                return not v and "—" or v.name~="" and v.name or L["Empty"]
            end
            local old,new=value(r),value(s)
            local personal=(r and A.duties.mine(r.name)) or (s and A.duties.mine(s.name))
            local noteChange=r and s and r.name==s.name and r.note~=s.note and r.class==s.class
                and r.spec==s.spec and r.group==s.group and r.slot==s.slot
            if r and s and r.name==s.name then
                new=noteChange and L["Note changed"] or L["Slot updated"]
            end
            add(i,page,nil,(s or r).label,old,new,personal,r and r.note,s and s.note,noteChange)
        end)
        if a and b and not equal(a.changes and a.changes.seats,b.changes and b.changes.seats) then
            add(i,page,nil,L["Groups"],"—",L["Slot updated"])
        end
        align(a and a.maps or {},b and b.maps or {},title,function(r,s,k,l)
            if k and l then result.phases[j][k]=l end
            if equal(r,s) then return end
            local mine=changedMarker(r,s)
            add(i,page,l,(s or r).title,r and L["Map"] or "—",not s and L["Removed"] or not r and L["Map added"] or
                mine and L["Marker changed"] or L["Map updated"],mine)
        end)
    end)
    local first=result.mine
    result.personal=result.personal or 0
    for i=1,math.min(512-#first,#result.items) do first[#first+1]=result.items[i] end
    result.items,result.mine=first,nil
    return result
end
function Index.revision(before,data,review)
    local i=A.page or 1
    local changes=review or Index.compare(before,data)
    local page=changes and changes.location[i]
    Index.last=changes and changes.count>0 and changes or nil
    if page then
        local phase=changes.phases[i][A.step or 1]
        A.planPosition(page,phase or 1,true)
        return
    end
    A.planPosition(1,1)
    A.rosterView,A.wide,A.board,A.mine=nil,A.map.expanded(data),false,false
end

local box,source,first,total
local full,home,onlyMine,matches,personal,fields
local duties,staleDuty,raid,staleRaid
local showPerson,filter
local lower=strlower or string.lower
local capacity,dutyCapacity=16,8
local function current() return A.received or A.db.plan end
local function detach()
    source,matches,personal,fields=nil,nil,nil,nil
    duties,raid=nil,nil
    if box then
        if box.cover then
            box.cover:Hide()
            for _,b in ipairs(box.cover.people) do b.person=nil end
        end
        box.edit:ClearFocus()
        box.filters:Hide()
        box.none:Hide()
        for _,b in ipairs(box.dutyRows) do b.duty=nil b:Hide() end
    end
end
local function close()
    detach()
    onlyMine,staleDuty,staleRaid=false,nil,nil
    if box then
        if box.edit:GetText()~="" then box.edit:SetText("") end
        box:Hide()
    end
end
Index.close=close
function Index.visible() return box and box:IsShown() end
-- Cache written duties and phase markers separately by their source lists.
-- Reuse lookups for visible phases and the personal filter.
local function projections(page)
    if not page or #page.maps==0 then return end
    if not personal[page] then personal[page]=A.duties.projections(page) end
    return personal[page]
end
local function assigned(rows,page)
    if not rows then return false end
    if personal[rows]==nil then
        personal[rows]=false
        local skip=projections(page)
        for _,r in ipairs(rows) do
            if not (skip and skip[r]) and A.duties.mine(r.name) then personal[rows]=true break end
        end
    end
    return personal[rows]
end
-- A boss or written assignee spans every phase. Marker-only names belong
-- to the phase where the player actually appears.
local function searchFields(page)
    if not fields[page] then
        local names={page.title}
        local skip=projections(page)
        for _,r in ipairs(page.rows) do
            if not (skip and skip[r]) and r.name and r.name~="" then names[#names+1]=r.name end
        end
        local parts={all=lower(table.concat(names,"\n"))}
        for j,m in ipairs(page.maps) do
            local phase={m.title}
            for _,e in ipairs(m.points or {}) do
                if e.name and e.name~="" then phase[#phase+1]=e.name end
            end
            parts[j]=lower(table.concat(phase,"\n"))
        end
        fields[page]=parts
    end
    return fields[page]
end
local function jump(data,i,j)
    if not data or data~=current() then return end
    local p=data.pages[i]
    close()
    if i~=A.page then
        A.planPosition(i,j)
        A.rosterView=nil
    else A.step=j end
    if #p.maps>0 then A.board=false end
    A.refresh()
end
local function makeRow(parent)
    local b=W.button(parent,0,0,372,45,"",nil,"LEFT",15)
    W.position(b.txt,58,1,250,24)
    b.order=W.label(b,7,0,44,45,13,"CENTER","data")
    b.info=W.label(b,58,22,295,20,12)
    b.mine=W.label(b,311,1,46,24,12,"RIGHT","title")
    b.marker=W.label(b,280,22,77,20,12,"RIGHT","title")
    W.text(b.marker,W.ink(c.mint,L["My marker"]))
    b.stripe=W.rect(b,0,0,3,45,c.accent)
    b.pick=function() jump(source,b.page,b.step) end
    return b
end
local function at(pin,i,j)
    return pin and pin.page==i and pin.step==j
end
local function location(data,i,j)
    local page=data.pages[i]
    return L.plan(page.title)..(page.maps[j] and "\n"..L.plan(page.maps[j].title) or "")
end
local function paintInfo(b,pin)
    W.text(b.info,(at(pin,b.page,b.step) and W.ink(c.amber,L["Pinned"].."   ") or "")..W.ink(c.quiet,b.detail))
end
local function refreshPin()
    if not source or source~=current() then return end
    if duties then box.pin:Hide() return end
    local q=A.shared
    local pin=q and q.pin or A.receivedPin
    for _,b in ipairs(box.entries) do
        if b:IsShown() then paintInfo(b,pin) end
    end
    if not q or not A.planCheckState(q) then box.pin:Hide() return end
    local i,j=A.page or 1,A.step or 1
    local same=at(pin,i,j)
    local label=same and L["Unpin"] or pin and pin.page>0 and L["Move pin here"] or L["Pin for raid"]
    local tip=location(source,i,j).."\n"..(same and L["Clear the raid pin."] or L["Let raiders jump here when ready."])
    if not same and pin and pin.page>0 then tip=tip.."\n"..L["Currently pinned"].."\n"..location(source,pin.page,pin.step) end
    box.pin.oxAction=table.concat({"pin",q.rev,pin and pin.seq or 0,i,j},"/")
    W.bind(box.pin,label,function()
        if current()~=source or q.pin~=pin or q~=A.shared then return end
        if A.pinPlan(q,same and 0 or i,same and 0 or j) then refreshPin() end
    end,same and c.selected or c.active,tip)
end
local function fill(b,p,i,j,mine)
    local scene=p.maps[j]
    local marker=scene and assigned(scene.points)
    local selected=i==(A.page or 1) and j==(A.step or 1)
    local order=#p.maps>1 and i.."."..j or string.format("%02d",i)
    local title=p.title~="" and L.plan(p.title) or L("Page {1}",i)
    local info=scene and L.plan(scene.title) or (p.roster and L["Roster"] or L["Assignments"])
    b.page,b.step=i,j
    b.oxAction="plan/"..order.."/"..title.."/"..info
    local updated=Index.last and Index.last.pages[i]
    W.bind(b,W.ink(selected and c.amber or c.pearl,title),b.pick,selected and c.selected or c.panel,
        title.."\n"..info..(marker and "\n"..L["Your marker appears in this phase."] or "")..(updated and "\n"..L["Page updated. See Plan changes."] or ""))
    W.text(b.order,W.ink(updated and c.mint or selected and c.amber or c.dim,order))
    b.detail=info
    W.text(b.mine,(mine or marker) and W.ink(c.you,L["YOU"]) or "")
    W.position(b.info,58,22,b.pw-(marker and 156 or 77),20)
    b.marker:SetShown(not not marker)
    b.stripe:SetShown(selected)
end
local function chooseDuty(item)
    if not duties or not item or source~=current() then return end
    local page=source.pages[item.page]
    local inspecting=raid~=nil
    close()
    A.planPosition(item.page,item.step)
    A.board,A.rosterView=false,nil
    if inspecting then
        -- Open the original plan at their row. Never impersonate the raider
        -- or inherit a personal filter that would hide the selected duty.
        A.mine=false
        if item.kind~="map" then A.wide,A.offset=false,item.row-1 end
    elseif item.kind~="map" then
        A.wide,A.mine=false,true
        if page.roster then A.rosterView="list" end
        -- Plan offsets count visible rows, not their original source indices.
        local skip=0
        for i=1,item.row-1 do
            if A.duties.mine(page.rows[i].name) then skip=skip+1 end
        end
        A.offset=skip
    end
    A.refresh()
end
local function makeDutyRow()
    local b=W.button(box,0,0,752,45,"",nil,"LEFT",15)
    W.position(b.txt,59,1,218,43)
    b.order=W.label(b,7,0,46,45,13,"CENTER","data")
    b.label=W.label(b,288,1,370,24,15,"LEFT","title")
    b.note=W.label(b,288,22,448,21,13)
    b.category=W.label(b,665,1,71,24,13,"RIGHT","title")
    b.pick=function() chooseDuty(b.duty) end
    return b
end
local function drawDuties(x,y,count)
    for _,b in ipairs(box.entries) do b:Hide() end
    for i=1,count do
        local item=(matches or duties.all)[first+i-1]
        local b=box.dutyRows[i]
        if not b then b=makeDutyRow() box.dutyRows[i]=b end
        local isMap=item.kind=="map"
        local kind=isMap and L["Map"] or item.kind=="roster" and L["Roster"] or L["Duty"]
        local order=isMap and item.page.."."..item.step or string.format("%02d",item.page)
        local note=item.note or ""
        b.duty=item
        b.oxAction=table.concat({"duty",raid and raid.person.key or "",item.kind,item.page,item.step,item.row or 0},"/")
        W.position(b,x+20,y+90+(i-1)*49,752,45)
        W.bind(b,L.plan(item.title),b.pick,c.panel,L.plan(item.title).."\n"..kind.."   ·   "..L.plan(item.label)..(note~="" and "\n"..note or ""))
        W.text(b.order,W.ink(c.dim,order))
        W.text(b.category,W.ink(isMap and c.mint or c.quiet,kind))
        W.position(b.label,288,note=="" and 10 or 1,370,24)
        W.text(b.label,W.ink(c.amber,L.plan(item.label)))
        W.text(b.note,W.ink(c.quiet,note))
    end
    for i=count+1,#box.dutyRows do box.dutyRows[i]:Hide() end
end
local tabs={N"All",N"Assigned",N"No duties",N"Check"}
local tips={
    N"Everyone in the group and any other names on the plan.",
    N"Group members with a written duty or named map marker.",
    N"Group members with no duties. Roster seats alone do not count.",
    N"Assigned players who are offline or outside the group, and names that need a realm."
}
local function include(person,index)
    if index==1 then return true end
    if index==2 then return person.inGroup and person.pages>0 end
    if index==3 then return person.inGroup and person.pages==0 end
    return not person.inGroup or person.offline and person.pages>0
end
local function makeCover()
    local f=CreateFrame("Frame",nil,box)
    box.cover=f
    f.tabs,f.people={},{}
    f.summary=W.label(f,276,-72,496,34,13,"RIGHT")
    for i,title in ipairs(tabs) do
        local b=W.button(f,318+(i-1)*114,-32,112,29,L[title],function()
            if not raid or raid.person or source~=current() or raid.index==i then return end
            raid.index,first,home=i,1,1
            filter()
        end,"LEFT",13)
        W.position(b.txt,8,0,76,29)
        b.count=W.label(b,81,0,25,29,12,"RIGHT","data")
        W.tooltip(b,L[tips[i]])
        f.tabs[i]=b
    end
    local function column(x,w,title,align)
        W.text(W.label(f,x,5,w,23,12,align or "CENTER","title"),W.ink(c.amber,title))
    end
    column(32,252,L.upper(L["Raider"]),"LEFT")
    column(290,85,L.upper(L["Pages"]))
    column(385,85,L.upper(L["Duties"]))
    column(480,85,L.upper(L["Markers"]))
    column(586,160,L.upper(L["Status"]),"LEFT")
    for i=1,dutyCapacity do
        local b=W.button(f,20,30+(i-1)*47,752,43,"",nil,"LEFT",15)
        W.position(b.txt,12,0,252,43)
        b.pages=W.label(b,270,0,85,43,14,"CENTER","data")
        b.rows=W.label(b,365,0,85,43,14,"CENTER","data")
        b.markers=W.label(b,460,0,85,43,14,"CENTER","data")
        b.state=W.label(b,566,0,160,43,13,"LEFT","title")
        b.arrow=W.label(b,724,0,22,43,14,"CENTER")
        W.text(b.arrow,W.icon("chevron-right",14))
        b.pick=function() if b.person then showPerson(b.person) end end
        f.people[i]=b
    end
    return f
end
local function drawCover(x,y,w,h,count)
    local f=box.cover or makeCover()
    -- Keep the table's hit area clear of the shared search and pager.
    W.position(f,x,y+80,w,h-136)
    local s=raid.stats
    local summary=L("{1} / {2} assigned",s.assigned,s.group)
    if s.unnamed>0 then summary=summary.."     "..L("{1} unfilled",s.unnamed) end
    if s.missing>0 then summary=summary.."     "..L("{1} unmatched",s.missing) end
    if s.offline>0 then summary=summary.."     "..L("{1} offline",s.offline) end
    W.text(f.summary,W.ink(c.quiet,summary))
    local counts={#s.players,s.assigned,s.group-s.assigned,s.missing+s.offline}
    for i,b in ipairs(f.tabs) do
        W.tint(b,raid.index==i and c.selected or c.raised)
        W.text(b.count,W.ink(i==4 and counts[i]>0 and c.red or c.quiet,counts[i]))
    end
    for i,b in ipairs(f.people) do
        local p=i<=count and (matches or s.players)[first+i-1]
        b.person=p
        if p then
            local check=include(p,4)
            local status=p.ambiguous and L["Needs realm"] or not p.inGroup and L["Outside group"]
                or p.offline and L["Offline"] or p.pages==0 and L["No duties"] or L["In group"]
            local tip=p.ambiguous and L["Several characters share this name. Include the realm on oxm.gg."]
                or p.pages==0 and L["No named duties. A roster seat alone does not count."]
                or L["View written duties and map markers."]
            b.oxAction="raider/"..p.key
            W.bind(b,W.person(p.name,p.inGroup and p.name==A.me),b.pick,c.panel,p.name.."\n"..status.."\n"..tip)
            W.text(b.pages,W.ink(c.quiet,p.pages))
            W.text(b.rows,W.ink(p.rows>0 and c.pearl or c.dim,p.rows))
            W.text(b.markers,W.ink(p.markers>0 and c.mint or c.dim,p.markers))
            W.text(b.state,W.ink(check and c.red or p.pages==0 and c.amber or c.quiet,status))
        else b:Hide() end
    end
    f:Show()
end
local function draw()
    if not source or source~=current() then return end
    local limit=duties and dutyCapacity or capacity
    local count=math.min(total-first+1,limit)
    -- Size from the unfiltered list so paging and typing never move controls.
    local cols=full>8 and 2 or 1
    local rows=duties and math.max(1,math.min(full,limit)) or math.ceil(math.min(full,limit)/cols)
    local listing=raid and not raid.person
    local w,h=(duties or cols==2) and 792 or 532,raid and 542 or rows*49+150
    local x,y=(1032-w)/2,(612-h)/2
    box.oxDialog=listing and L["Raid duties"] or raid and L("Duties for {1}",raid.person.name) or duties and L["My duties"] or L["Jump to assignment"]
    W.text(box.heading,box.oxDialog)
    W.position(box.panel,x,y,w,h)
    W.position(box.rule,x,y,w,2)
    W.position(box.heading,x+20,y+10,w-184,34)
    W.resize(box.pin,x+w-156,y+11,136,30)
    W.position(box.filters,x+20,y+48,w-40,29)
    local width=listing and 289 or w-(duties and 40 or 194)
    W.position(box.border,0,0,width,29)
    W.position(box.field,1,1,width-2,27)
    W.position(box.hint,45,0,width-76,29)
    W.position(box.edit,45,2,width-76,25)
    W.position(box.clear,width-30,2,28,25)
    W.position(box.mine,width+9,0,145,28)
    box.mine:SetShown(not duties)
    W.text(box.hint,W.ink(c.quiet,listing and L["Raider name"] or duties and L["Boss, duty, phase or note"] or L["Boss, phase or raider"]))
    box.filters:Show()
    local empty=L["No matches. Clear Find or switch off Only mine."]
    if listing then
        empty=box.edit:GetText()~="" and L["No matching raiders in this filter."]
            or raid.index==4 and L["No assigned players are missing, ambiguous or offline."]
            or raid.index==2 and L["No named duties in this group. Import a filled plan from oxm.gg."]
            or raid.index==3 and L["Everyone in the group has a duty."] or L["No group members or named duties."]
    elseif raid then
        empty=full==0 and L["No named duties or markers. Roster seats alone do not count."] or L["No matches. Clear Find to see all duties."]
    elseif duties then
        empty=full==0 and L["No assignments or map markers for you in this plan."] or L["No matches. Clear Find to see all your duties."]
    end
    W.text(box.none,W.ink(c.quiet,empty))
    W.position(box.none,x+20,y+(raid and 228 or 90),w-40,45)
    box.none:SetShown(total==0)
    local backWidth=duties and 152 or 77
    W.resize(box.back,x+w-backWidth-20,y+h-45,backWidth,28)
    W.text(box.back.txt,raid and raid.person and L["Back to raid"] or duties and L["Back to Jump to"] or L["Back"])
    W.position(box.duties,x+w-205,y+h-45,104,28)
    W.position(box.raid,x+w-321,y+h-45,112,28)
    box.raid:SetShown(not duties)
    box.duties:SetShown(not duties)
    W.position(box.changes,x+20,y+h-45,125,28)
    local changes=not duties and Index.last~=nil
    box.changes:SetShown(changes)
    W.position(box.range,x+(changes and 150 or 20),y+h-45,changes and (cols==1 and 60 or 128) or 146,28)
    W.text(box.range,W.ink(c.quiet,total==0 and "0 / "..full or first.."–"..(first+count-1).." / "..total))
    W.position(box.prev,x+293,y+h-45,84,28)
    W.position(box.more,x+381,y+h-45,84,28)
    box.prev:SetShown(first>1)
    box.more:SetShown(first+count<=total)
    box.reload:Hide()
    if box.cover and not listing then box.cover:Hide() end
    if duties then
        box.pin:Hide()
        if listing then
            for _,b in ipairs(box.entries) do b:Hide() end
            for _,b in ipairs(box.dutyRows) do b.duty=nil b:Hide() end
            drawCover(x,y,w,h,count)
        else drawDuties(x,y,count) end
        box:Show()
        return
    end
    for _,b in ipairs(box.dutyRows) do b.duty=nil b:Hide() end
    local n,k=0,0
    for i,p in ipairs(source.pages) do
        local picks=matches and matches[i]
        local size=math.max(1,#p.maps)
        if matches and picks~=true then size=picks and #picks or 0 end
        if size>0 and n+size>=first then
            local mine=assigned(p.rows,p)
            for j=math.max(1,first-n),math.min(size,first+count-1-n) do
                local b=box.entries[k+1]
                if not b then b=makeRow(box) box.entries[k+1]=b end
                local width=cols==2 and 372 or w-40
                W.position(b,x+20+math.floor(k/rows)*380,y+90+k%rows*49,width,45)
                W.position(b.bg,0,0,width,45)
                W.position(b.txt,58,1,width-122,24)
                W.position(b.mine,width-61,1,46,24)
                W.position(b.marker,width-92,22,77,20)
                fill(b,p,i,type(picks)=="table" and picks[j] or j,mine)
                k=k+1
            end
        end
        n=n+size
        if k==count then break end
    end
    for i=k+1,#box.entries do box.entries[i]:Hide() end
    refreshPin()
    box:Show()
end
function Index.scroll(delta)
    if not source or source~=current() then return end
    local nextPage=first+delta*(duties and dutyCapacity or capacity)
    if nextPage>=1 and nextPage<=total then first=nextPage draw() return true end
end
local function searchHint(s)
    box.clear:SetShown(s~="")
    box.hint:SetShown(s=="")
end
filter=function(restore)
    if not source or source~=current() then return end
    local s=box.edit:GetText()
    local needle=lower(s:match("^%s*(.-)%s*$"))
    searchHint(s)
    if raid and not raid.person then
        local anchor=restore==true and first or 1
        matches={}
        for _,p in ipairs(raid.stats.players) do
            if include(p,raid.index) and (needle=="" or lower(p.name):find(needle,1,true)) then
                matches[#matches+1]=p
            end
        end
        total=#matches
        first=math.min(anchor,1+math.floor(math.max(0,total-1)/dutyCapacity)*dutyCapacity)
    elseif needle=="" and (duties or not onlyMine) then
        matches,first,total=nil,home,full
    else
        if not matches then home=first end
        matches,first,total={},1,0
        if duties then
            for _,item in ipairs(duties.all) do
                if item.search:find(needle,1,true) then matches[#matches+1]=item end
            end
            total=#matches
        else
            for i,p in ipairs(source.pages) do
                local parts=needle~="" and searchFields(p)
                local all=not parts or parts.all:find(needle,1,true)
                local named=not onlyMine or assigned(p.rows,p)
                if named and all then
                    matches[i]=true
                    total=total+math.max(1,#p.maps)
                else
                    for j,m in ipairs(p.maps) do
                        if (all or parts[j]:find(needle,1,true)) and (named or assigned(m.points)) then
                            local picks=matches[i] or {}
                            matches[i]=picks
                            picks[#picks+1]=j
                            total=total+1
                        end
                    end
                end
            end
        end
    end
    draw()
end
local function updateMine(toggle)
    if duties or not source or source~=current() then return end
    if toggle then onlyMine=not onlyMine end
    A.settings.shortcut(box.mine,"myPlan",L["Only mine"],onlyMine,box.toggle,L["Show bosses with your written assignments and phases with your map markers."])
    filter()
end
-- Reuse the editor without treating restoration as a new search keystroke.
local function restoreQuery(s)
    local edit=box.edit
    edit:ClearFocus()
    edit:SetScript("OnTextChanged",nil)
    edit:SetText(s)
    edit:SetScript("OnTextChanged",filter)
    searchHint(s)
end
local function showDuties(query,review)
    if duties or not source or source~=current() then return end
    if review then
        raid={stats=A.duties.coverage(source),index=review.index or 1,units=A.units}
    end
    duties={all=raid and raid.stats.players or A.duties.build(source),query=box.edit:GetText(),matches=matches,first=first,home=home,total=total,full=full}
    home,first,full,matches=1,1,#duties.all,nil
    restoreQuery(query or "")
    filter()
end
showPerson=function(person)
    if not raid or raid.person or source~=current() or raid.units~=A.units then return end
    raid.person,raid.query,raid.first=person,box.edit:GetText(),first
    duties.all=A.duties.build(source,person)
    home,first,full,matches=1,1,#duties.all,nil
    restoreQuery("")
    filter()
end
local function toRaid()
    duties.all=raid.stats.players
    raid.person=nil
    home,first,full,matches=1,raid.first or 1,#duties.all,nil
    restoreQuery(raid.query or "")
    filter(true)
end
local function back()
    if not duties or source~=current() then close() return end
    if raid and raid.person then toRaid() return end
    restoreQuery(duties.query)
    matches,first,home,total,full=duties.matches,duties.first,duties.home,duties.total,duties.full
    if raid then
        for _,b in ipairs(box.cover.people) do b.person=nil end
    end
    duties,raid=nil,nil
    draw()
end
local function createFilters()
    local f=CreateFrame("Frame",nil,box)
    box.filters=f
    box.border=W.rect(f,0,0,1,1,c.line)
    box.field=W.rect(f,1,1,1,1,c.charcoal)
    W.text(W.label(f,8,0,37,29,12,"LEFT","title"),W.ink(c.amber,L["Find"]))
    box.hint=W.label(f,0,0,1,1,13)
    local e=CreateFrame("EditBox",nil,f)
    box.edit=e
    e.oxSearch="plan"
    e:SetAutoFocus(false)
    e:SetMaxLetters(80)
    e:SetFontObject(ChatFontNormal)
    W.typeface(e,13)
    local function clear() e:SetText("") e:ClearFocus() end
    e:SetScript("OnTextChanged",filter)
    e:SetScript("OnEscapePressed",clear)
    e:SetScript("OnEnterPressed",function()
        e:ClearFocus()
        if matches and total==1 then
            if raid and not raid.person then box.cover.people[1].pick()
            elseif duties then box.dutyRows[1].pick() else box.entries[1].pick() end
        end
    end)
    box.clear=W.iconButton(f,0,0,28,25,"x",12,clear)
    W.tooltip(box.clear,L["Clear search"])
    box.mine=W.button(f,0,0,145,28,"",nil,nil,14)
    box.toggle=function() updateMine(true) end
    box.none=W.label(box,0,0,1,1,13,"CENTER")
end
local function open(keep)
    if keep~=true then close() end
    source=current()
    if not source then close() return end
    first,total=1,0
    for i,p in ipairs(source.pages) do
        local size=math.max(1,#p.maps)
        if i==(A.page or 1) then
            first=1+math.floor((total+math.min(A.step or 1,size)-1)/capacity)*capacity
        end
        total=total+size
    end
    personal,fields,home,full={},{},first,total
    box.range:Show()
    updateMine(false)
    if staleDuty then
        showDuties(staleDuty,staleRaid)
        staleDuty,staleRaid=nil,nil
    end
end
function Index.openDuties()
    if not box or not current() then return end
    if not Index.visible() then open() end
    showDuties()
end
local frame
function Index.create(shell,scale,f)
    frame=f
    f.raidPin=W.button(f,0,0,198,26,"",nil,nil,13)
    f.raidPin:Hide()
    box=CreateFrame("Frame",nil,shell)
    box:SetFrameLevel(shell:GetFrameLevel()+22)
    box.oxLayer,box.oxDialog=30,"Jump to assignment"
    if box.SetScale then box:SetScale(scale) end
    W.position(box,0,0,1032,612)
    box:EnableMouse(true)
    W.rect(box,0,0,1032,612,"05070a",.78)
    box.panel=W.rect(box,0,0,1,1,c.base)
    box.rule=W.rect(box,0,0,1,1,c.amber)
    box.heading=W.label(box,0,0,1,1,19)
    box.pin=W.button(box,0,0,136,30,"",nil,nil,14)
    box.range=W.label(box,0,0,1,1,12,"LEFT","data")
    box.entries,box.dutyRows={},{}
    box.prev=W.button(box,0,0,84,28,L["Earlier"],function() Index.scroll(-1) end)
    box.more=W.button(box,0,0,84,28,L["More"],function() Index.scroll(1) end)
    box.back=W.button(box,0,0,95,28,L["Back"],back)
    box.raid=W.button(box,0,0,112,28,L["Raid duties"],function() showDuties("",{}) end,nil,14)
    W.tooltip(box.raid,L["Check player duties, unassigned group members and names outside the group."])
    box.duties=W.button(box,0,0,104,28,L["My duties"],Index.openDuties,nil,14)
    W.tooltip(box.duties,L["See your assignments and map markers across this raid."])
    box.changes=W.button(box,0,0,125,28,L["Plan changes"],function()
        if source and source==current() and Index.last then A.showChanges() end
    end)
    createFilters()
    box.reload=W.button(box,410,290,212,34,L["Refresh list"],function() open(true) end)
    box:Hide()
end
-- The cue occupies the existing page counter. A pin update never calls
-- A.refresh(), changes the selection or recreates the map under the mouse.
local function cue(f)
    local data,pin=A.received,A.receivedPin
    local b,d=f.raidPin,f.badge
    if not data or not pin or pin.page==0 then
        b:Hide()
        if f.reviewWidth then f.syncCount:Show() end
        if not f.syncDetails.bound then d:Show() end
        return
    end
    local i,j=pin.page,pin.step
    local here=at(pin,A.page or 1,A.step or 1)
    local page=data.pages[i]
    local order=#page.maps>1 and i.."."..j or tostring(i)
    local name=page.title
    if #data.pages==1 and page.maps[j] then
        local title=page.maps[j].title
        name=title:match(" / ([^/]+)$") or title
    end
    name=L.plan(name)
    local label=name~="" and #name<=11 and name or order
    d:Hide()
    if f.reviewWidth then f.syncCount:Hide() end
    W.resize(b,d.px,d.py,f.reviewWidth and f.syncCount.pw or d.pw,d.ph)
    b.oxAction=table.concat({"go",pin.rev,pin.seq,i,j},"/")
    W.bind(b,(here and L["Pinned"] or L["Go to pin"])..(f.reviewWidth and "" or "   ·   "..label),function()
        if pin==A.receivedPin then jump(data,i,j) end
    end,here and c.forest or c.active,L["Raid pin"].."   ·   "..order.."\n"..location(data,i,j))
end
function Index.pinChanged()
    if frame and frame.jump.bound then cue(frame) end
    if Index.visible() then refreshPin() end
end
function Index.connectionChanged()
    if raid then raid.checkOnline=true end
end
local function updateRaid()
    if raid.units~=A.units then
        personal={}
        raid.stats,raid.units=A.duties.coverage(source),A.units
        if raid.person then
            -- Stay on a detail page only when the identity still exists.
            -- An unresolved short name must never silently become a member.
            for _,p in ipairs(raid.stats.players) do
                if p.key==raid.person.key then
                    raid.person=p
                    duties.all=A.duties.build(source,p)
                    full=#duties.all
                    first=math.min(first,1+math.floor(math.max(0,full-1)/dutyCapacity)*dutyCapacity)
                    home=first
                    if matches then matches=nil end
                    filter()
                    return
                end
            end
            toRaid()
            return
        end
        duties.all=raid.stats.players
        full=#duties.all
        filter(true)
    elseif raid.checkOnline and not A.demo and _G.UnitIsConnected then
        -- Connection events do not need to reindex the imported plan.
        local count=0
        for _,p in ipairs(raid.stats.players) do
            if p.inGroup then
                p.offline=not UnitIsConnected(A.units[p.name])
                if p.offline and p.pages>0 then count=count+1 end
            end
        end
        raid.stats.offline=count
        if not raid.person then filter(true) end
    end
    raid.checkOnline=nil
end
function Index.refresh(onPlan)
    if onPlan and frame.jump.bound then cue(frame) else frame.raidPin:Hide() end
    if not Index.visible() then return end
    if not onPlan or not current() then close() return end
    if source and source~=current() then
        -- Never swap a different boss underneath the user's pointer.
        local jumpQuery=duties and duties.query
        staleDuty=raid and raid.person and raid.query or duties and box.edit:GetText()
        staleRaid=raid and {index=raid.index}
        detach()
        if jumpQuery then
            restoreQuery(jumpQuery)
            W.text(box.back.txt,L["Back"])
        end
        for _,b in ipairs(box.entries) do b:Hide() end
        box.prev:Hide()
        box.more:Hide()
        box.range:Hide()
        box.changes:Hide()
        box.duties:Hide()
        box.raid:Hide()
        box.pin:Hide()
        -- Keep the dialog and Back where they were until the reader opts in.
        W.position(box.heading,box.panel.px+20,box.panel.py+10,box.panel.pw-40,34)
        W.text(box.heading,L["Plan changed. Refresh the list."])
        W.position(box.reload,410,box.panel.py+52,212,34)
        box.reload:Show()
    elseif raid then
        updateRaid()
    else
        refreshPin()
    end
end
function Index.bind(f,data,toolbar)
    if toolbar and not f.focusMode then
        local page=data.pages[math.min(A.page or 1,#data.pages)]
        local phase=page.maps[math.min(A.step or 1,#page.maps)]
        W.text(f.phase,W.ink(c.quiet,phase and phase.units and L.plan(phase.title) or L["Raid plan"]))
        f.phase:Show()
    else f.phase:Hide() end
    local b=f.jump
    if f.focusMode then
        W.position(f.title,12,1,335,34)
    elseif not toolbar then
        W.position(f.title,22,47,438,34)
        W.resize(b,470,49,94,28)
    end
    W.bind(b,L["Jump to"],open,Index.last and c.active or c.raised,Index.last and L["Choose a boss, see your duties or review plan changes."] or
        A.shared and L["Choose a boss, see your duties or pin your current view for the raid."] or L["Choose a boss or phase, or see your duties."])
end
