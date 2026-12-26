local _,A=...
local L=A.L
-- Players who change between two bosses: who sits out, who comes in and who
-- plays another spec. oxm.gg plans it per boss (page.changes, checked in
-- Import.lua). Nothing here moves, invites or removes anybody, and nothing is
-- written to chat: a toast after a kill opens Raid setup on the next lineup.
local S={}
A.swaps=S
local perGroup,evening=5,36000
local killed
local down={}

local function plan() return A.received or A.db and A.db.plan end
local function id(name) return A.invites.identity(name) end
-- A boss with its own lineup. Without named seats the raid roster counts.
function S.has(page)
    for _,name in ipairs(page and page.changes and page.changes.seats or {}) do if name~="" then return true end end
    return false
end
function S.list()
    local list={}
    for i,p in ipairs(plan() and plan().pages or {}) do if S.has(p) then list[#list+1]={page=i,title=p.title,data=p} end end
    return list
end
function S.base()
    for _,p in ipairs(plan() and plan().pages or {}) do if p.roster then return p end end
end

-- The lineup of a boss in the form of a roster page, so Raid setup can invite
-- and sort for it. Changed players come first, then the seats, then the bench.
local built=setmetatable({},{__mode="k"})
function S.roster(page)
    local base=S.base()
    local old=built[page]
    if old and old.base==base then return old end
    local c=page.changes
    local size=math.max(1,math.ceil(#c.seats/perGroup))*perGroup
    local r={roster=size,title=page.title,rows={},maps={},base=base,boss=true}
    local class,seat,spec,seen,spare={},{},{},{},size
    for _,row in ipairs(base and base.rows or {}) do if row.name~="" then class[id(row.name)]=row.class end end
    for _,kind in ipairs({"out","join","spec"}) do
        for _,e in ipairs(c[kind]) do class[id(e.name)]=e.class or class[id(e.name)] end
    end
    for _,e in ipairs(c.spec) do spec[id(e.name)]=e end
    for i,name in ipairs(c.seats) do if name~="" then seat[id(name)]=i-1 end end
    local function add(name,extra)
        local key=id(name)
        if seen[key] then return end
        seen[key]=true
        local row={name=name,note="",class=class[key],seat=seat[key],change=extra}
        if row.seat then row.group="Group "..(math.floor(row.seat/perGroup)+1)
        else row.seat,spare=spare,spare+1 end
        if A.forever and not name:find(" ",1,true) then
            row.name,row.note="",L["Missing surname on OXM"].."   /   "..name
        end
        r.rows[#r.rows+1]=row
        return row
    end
    for _,e in ipairs(c.out) do
        local row=not seat[id(e.name)] and add(e.name)
        if row then row.out=true end
    end
    for _,e in ipairs(c.join) do
        local other=spec[id(e.name)]
        local text=e["for"] and L("Comes in for {1}",A.shown(e["for"])) or L["Comes in"]
        local row=add(e.name,other and text.."  ·  "..L("Plays {1}",other.to) or text)
        if row then row.join=true end
    end
    for _,e in ipairs(c.spec) do add(e.name,L("Plays {1}",e.to)) end
    for _,name in ipairs(c.seats) do if name~="" then add(name) end end
    for _,row in ipairs(base and base.rows or {}) do
        if row.name~="" then
            local extra=add(row.name)
            if extra and row.seat>=base.roster then extra.group=row.group end
        end
    end
    built[page]=r
    return r
end

-- What changes on the way from one boss to the next. Either page may have no
-- lineup of its own, then the raid roster plays there.
local function lineup(page)
    local set={}
    for i,name in ipairs(page.changes.seats) do
        if name~="" then set[id(name)]={name=name,group=math.floor((i-1)/perGroup)+1} end
    end
    for _,e in ipairs(page.changes.join) do set[id(e.name)]=set[id(e.name)] or {name=e.name} end
    return set
end
local function normal(page)
    local set,base={},S.base()
    if base then
        for _,row in ipairs(base.rows) do
            if row.name~="" and row.seat<base.roster then set[id(row.name)]={name=row.name,group=math.floor(row.seat/perGroup)+1} end
        end
        return set
    end
    -- No roster loaded: undo what this boss changes.
    for key,p in pairs(lineup(page)) do set[key]={name=p.name} end
    for _,e in ipairs(page.changes.join) do set[id(e.name)]=nil end
    for _,e in ipairs(page.changes.out) do set[id(e.name)]={name=e.name} end
    return set
end
local function specs(page)
    local set={}
    for _,e in ipairs(page and page.changes and page.changes.spec or {}) do set[id(e.name)]=e end
    return set
end
function S.compare(before,after)
    local list,moved={},false
    local first,second=S.has(before),S.has(after)
    if not first and not second then return list,moved end
    local a,b=first and lineup(before) or normal(after),second and lineup(after) or normal(before)
    local was,now=specs(first and before),specs(second and after)
    local role={}
    for _,e in ipairs(second and after.changes.join or {}) do role[id(e.name)]=e["for"] end
    for key,p in pairs(a) do if not b[key] then list[#list+1]={name=p.name,kind="out"} end end
    for key,p in pairs(b) do
        local x,y=was[key],now[key]
        local spec
        if (x and x.to)~=(y and y.to) then spec=y and y.to or x.from or "" end
        if not a[key] then list[#list+1]={name=p.name,kind="in",instead=role[key],spec=spec~="" and spec or nil}
        elseif spec then list[#list+1]={name=p.name,kind="spec",spec=spec}
        elseif a[key].group and p.group and a[key].group~=p.group then moved=true end
    end
    table.sort(list,function(x,y) return x.name<y.name end)
    return list,moved
end

local function own(title,e)
    if e.kind=="out" then return L("Next: {1}. You sit out.",title) end
    if e.kind=="in" then
        return e.spec and L("Next: {1}. You come in and play {2}.",title,e.spec)
            or e.instead and L("Next: {1}. You come in for {2}.",title,A.shown(e.instead)) or L("Next: {1}. You come in.",title)
    end
    return e.spec~="" and L("Next: {1}. You play {2}.",title,e.spec) or nil
end
local function leads()
    return IsInGroup() and (A.safe.UnitIsGroupLeader("player") or IsInRaid() and A.safe.UnitIsGroupAssistant("player")) and true or false
end
-- Toasts wait for the end of the fight, so this runs a second time then.
local function tell()
    if not killed or A.demo or InCombatLockdown and InCombatLockdown() then return end
    local boss=killed
    killed=nil
    if #S.list()==0 then return end
    local r,at=A.tonight.raid(),nil
    local function is(b,set) return b.id and set[b.id%50000] or set[b.title] or set[b.name] end
    for i,b in ipairs(r.bosses) do if is(b,boss) then at=i break end end
    local fallen={}
    for key,time in pairs(down) do if GetTime()-time<evening then fallen[key]=true end end
    local b=at and A.tonight.after(r.bosses,at,function(b) return b.kills>0 or is(b,fallen) end)
    if not b then return end
    local pages=r.plan.pages
    local before,after=pages[r.bosses[at].page],pages[b.page]
    local list,moved=S.compare(before,after)
    if leads() and (#list>0 or moved) then
        local text=#list>0 and L("Next: {1}. {2} {2|player changes|players change}.",b.title,#list) or L("Next: {1}. The groups change.",b.title)
        A.toast(text,{icon="users",seconds=12,onClick=function()
            local own=S.has(after)
            if not own and not S.base() then return A.show("Tonight") end
            A.show("Setup")
            A.invites.choose(own and b.page or nil)
        end})
    end
    for _,e in ipairs(list) do
        if A.duties.mine(e.name) then
            local text=own(b.title,e)
            if text then A.toast(text,{icon="users",seconds=12,onClick=function() A.show("Tonight") end}) end
            break
        end
    end
end
function S.ended(encounter,name,success)
    killed=nil
    if success~=1 then return end
    killed={[name or false]=true}
    if type(encounter)=="number" then killed[encounter%50000]=true end
    for key in pairs(killed) do down[key]=GetTime() end
    C_Timer.After(2,tell)
end
function S.combat() C_Timer.After(1,tell) end
