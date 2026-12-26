local _,A=...
local N=A.N
local L=A.L
-- Portable OXM roster positions are zero-based. Only filled rows travel in
-- the site export. Empty seats, including holes before a bench entry, matter.
local function index(n,limit)
    assert(type(n)=="number" and n>=0 and n%1==0 and n<limit,N"Invalid roster position")
    return n
end
local function capacity(size)
    assert(type(size)=="number" and size>=1 and size<=40 and size%1==0,N"Invalid raid size")
    return math.max(40,size+15)
end
local function seatLabel(position,size)
    local reserve=position>=size
    local offset=reserve and position-size or position
    return (reserve and "Bench " or "Group ")..(math.floor(offset/5)+1),offset%5+1
end
local function machineName(s)
    local raw=A.clean(s,100)
    assert(raw~="" and not raw:find("[,;>|%d%[%]:]"),N"Expected one character name per line")
    if A.forever then
        assert(raw:match("^%S+ %S+$") or raw:match("^%S+$"),N"Expected a Forever character name")
    else
        assert(not raw:find(" "),N"Use the matching client for this roster")
    end
    return A.name(raw)
end
function A.fromRoster(d)
    assert(d.version==1 and d.type=="roster",N"Use an OXM roster code")
    assert(d.expansion==(A.forever and "CLASSIC_PLUS" or "TBC"),N"Roster expansion does not match this client.")
    local size=d.raidSize
    local limit=capacity(size)
    local page={roster=size,title=A.clean(d.sourceName or "Raid roster",240),maps={},rows={}}
    local result={pages={page},seats=0,incomplete=0}
    local seats,seen,stop={}, {},size-1
    assert(type(d.entries)=="table" and #d.entries<=limit,N"Too many roster entries")
    for k,entry in pairs(d.entries) do
        assert(index(k,#d.entries+1)>0)
        local pos=index(entry.position,limit)
        assert(not seats[pos],N"Two players occupy the same seat.")
        local name=machineName(entry.name)
        if not A.forever and entry.realm and entry.realm~="" and not name:find("-",1,true) then
            local realm=A.clean(entry.realm,90):gsub("%s","")
            assert(realm~="" and not realm:find("[,;>|%[%]:]"),N"Invalid realm")
            name=A.name(name.."-"..realm)
        end
        local key=A.key(name)
        local class=entry.class and A.clean(entry.class,24):upper()
        if class then assert(A.W.classColors[class],N"Unsupported roster class") end
        local spec=entry.spec and A.clean(entry.spec,120)
        local note=spec or ""
        if A.forever and not name:find(" ",1,true) then
            result.incomplete=result.incomplete+1
            note=L["Missing surname on OXM"].."   /   "..name
            name=""
        else
            assert(not seen[key],N"Duplicate roster character.")
            seen[key]=true
            result.seats=result.seats+1
        end
        seats[pos]={name=name,class=class,spec=spec,note=note}
        stop=math.max(stop,pos)
    end
    assert(next(seats),N"The roster is empty.")
    for pos=0,stop do
        local r=seats[pos] or {name="",note=""}
        r.seat=pos
        r.group,r.slot=seatLabel(pos,size)
        r.label=r.group.."   /   "..r.slot
        page.rows[#page.rows+1]=r
    end
    return result
end
function A.validateRoster(page)
    local limit=capacity(page.roster)
    assert(#page.rows>=page.roster and #page.rows<=limit and #page.maps==0)
    for i,r in ipairs(page.rows) do
        local group,slot=seatLabel(i-1,page.roster)
        assert(r.seat==i-1 and r.group==group and r.slot==slot)
        if r.spec then r.spec=A.clean(r.spec,120) end
    end
end

-- "Copy names" omits empty seats AND empty groups. Never try to merge
-- that compact list by index into a partial OXM template.
local function copyNames(text)
    assert(#text<=1050000,N"Paste up to 1 MB")
    local code,body=text:match("^%s*(OXM:[^\r\n]+)[\r\n]+(.*)$")
    local roster
    if code then
        text=body
        local rosterCode,remaining=text:match("^%s*(OXM:[^\r\n]+)[\r\n]+(.*)$")
        if rosterCode then
            roster=A.fromRoster(A.payload(rosterCode))
            text=remaining
        end
    end
    assert(#text<=65536,N"Name lists exceed 64 KB.")
    local groups,blocks={},{}
    local function person(s)
        local name=machineName(s)
        assert(not A.forever or name:find(" ",1,true),N"Forever requires first name and surname.")
        return name
    end
    local current,count,sections,bosses=nil,0,nil,nil
    for line in (text:gsub("\r\n?","\n").."\n"):gmatch("([^\n]*)\n") do
        if code and line:find("^%s*%[%[") then
            local boss=A.clean(line:match("^%s*%[%[([^%[%]]+)%]%]%s*$"),256)
            assert(boss~="" and (bosses or (not sections and count==0)),N"Start with [[Boss name]] then [Section title].")
            bosses=bosses or {}
            assert(not bosses[boss],N"Repeated boss heading. Use each boss once.")
            sections,blocks,current={},{},nil
            bosses[boss]=sections
        elseif code and line:find("[%[%]]") then
            local title=A.clean(line:match("^%s*%[([^%[%]]+)%]%s*$"),200)
            assert(title~="" and (sections or #blocks==0),N"Put [Section title] before each list.")
            sections=sections or {}
            assert(not sections[title],N"Repeated section heading. Use each title once.")
            blocks,current={},nil
            sections[title]=blocks
        elseif not line:find("%S") then current=nil
        else
            assert(not bosses or next(sections),N"Put [Section title] after [[Boss name]].")
            if not current then
                current={}
                blocks[#blocks+1]=current
            end
            count=count+1
            assert(count<=500 and #blocks<=100 and #current<100,N"List too long")
            local source,target=line:match("^%s*([^>]+)%s+>%s+([^>]+)%s*$")
            current[#current+1]={player=person(source or line),target=target and person(target)}
        end
    end
    assert(count>0,N"Paste the output of Copy names.")
    if code then return A.pairTemplate(A.payload(code),blocks,count,roster,sections,bosses) end
    for i,block in ipairs(blocks) do groups[i]={name="List "..i,slots=block} end
    local result=A.plan({version=1,assignments={},utilityGroups=groups})
    local page=result.pages[1]
    page.title="Copied names"
    page.compact=true
    return result
end
function A.readRosterText(text,mode,size)
    if mode=="Names" then return "plan",copyNames(text) end
    local d,warning=A.rosterText(text,mode,size)
    assert(d,warning or N"Invalid roster")
    local result=A.fromRoster(d)
    result.pages[1].partial=mode
    return "plan",result,nil,warning
end

-- Read the live WoW subgroups only. Raid setup (Invites.lua) moves players,
-- and only after a click on its preview.
function A.checkRoster(page)
    local live,matched,issues={}, {},{}
    local ready,active,bench=0,0,0
    local raid=not A.demo and IsInRaid() and GetRaidRosterInfo
    if raid then
        for n,unit in pairs(A.units) do
            local i=tonumber(unit:match("^raid(%d+)$"))
            if i then
                local _,_,group,_,_,_,_,online=GetRaidRosterInfo(i)
                if group then live[n]={group=group,online=online} end
            end
        end
    end
    local function flag(name,expected,actual,reason,class)
        issues[#issues+1]={name=name,expected=expected,actual=actual,reason=reason,class=class}
    end
    for _,r in ipairs(page.rows) do
        if r.name~="" then
            local n=A.resolve(r.name)
            local now=n and live[n]
            if n then matched[n]=true end
            local main=r.seat<page.roster
            if main then active=active+1 else bench=bench+1 end
            if raid then
                if main and not now then flag(r.name,r.group,N"Outside raid",N"Missing",r.class)
                elseif now then
                    local actual="Group "..now.group
                    if not main then flag(r.name,r.group,actual,N"On bench",r.class)
                    elseif actual~=r.group then flag(r.name,r.group,actual,N"Wrong group",r.class)
                    elseif now.online==false then flag(r.name,r.group,actual,N"Offline",r.class)
                    else ready=ready+1 end
                end
            end
        elseif r.note~="" then flag(r.note,r.group,N"Unknown",N"Missing surname",r.class) end
    end
    for n,now in pairs(live) do
        if not matched[n] then flag(n,N"Not listed","Group "..now.group,N"Extra player") end
    end
    -- Keep actionable differences visible while the rest of the raid logs in.
    local order={["Wrong group"]=1,["On bench"]=2,["Extra player"]=3,Offline=4,["Missing surname"]=5,Missing=6}
    table.sort(issues,function(a,b)
        if a.reason==b.reason then return a.name<b.name end
        return order[a.reason]<order[b.reason]
    end)
    return {active=active,bench=bench,ready=ready,live=not not raid,issues=issues}
end
