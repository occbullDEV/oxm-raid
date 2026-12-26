local _,A=...
local N=A.N
local L=A.L
-- Raid check: who is not ready for the pull. It reads the buffs of the raid a
-- few players per frame, never in a fight and only while the page is open.
-- What the game hides is Unknown, never missing.
local W=A.W
local c,ink=W.c,W.ink
local Safe=A.safe
local C={}
A.raidCheck=C
local perFrame,auraLimit,again=4,60,5
local gearSlots={1,3,5,6,7,8,9,10,16,17,18}
local lowGear=30
-- spell: name and icon come from the game. mana: only classes that use it.
local groups={
    {key="fort",class="PRIEST",spell=1243},
    {key="mark",class="DRUID",spell=1126},
    {key="int",class="MAGE",spell=1459,mana=true},
    {key="bless",class="PALADIN",spell=20217,title=N"Paladin blessing"},
}
local noMana={WARRIOR=true,ROGUE=true}
local fight,visiting,scan,pending=nil,false,nil,nil
-- result: the last finished look. order: the rows as first shown, so a player
-- who just ate keeps the row and nobody else moves.
local result,order
local clock

-- The lock comes a moment after the event that starts a fight.
local function fighting()
    if InCombatLockdown and InCombatLockdown() then return true end
    return fight and GetTime()-fight<1 or false
end
local function repaint() if visiting then A.invalidate() end end
-- The leader and assistants see everyone, all others only themselves.
function C.leads()
    if A.demo or not IsInGroup() then return false end
    return (Safe.UnitIsGroupLeader("player") or IsInRaid() and Safe.UnitIsGroupAssistant("player")) and true or false
end

-- Reading ----------------------------------------------------------------------
local kinds
local function kindOf(id)
    if not kinds then
        kinds={}
        for kind,list in pairs(A.raidBuffs[A.forever and "forever" or "tbc"]) do
            for spell in list:gmatch("%d+") do kinds[tonumber(spell)]=kind end
        end
    end
    return kinds[id]
end
-- What a player has on, and whether the game kept something back. Nil when the
-- buffs cannot be read at all.
local function buffsOf(unit)
    local modern=C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    local classic=not modern and (UnitBuff or UnitAura)
    if not modern and not classic then return end
    local has,hidden={},false
    for i=1,auraLimit do
        local ok,first,id
        if modern then
            ok,first=pcall(modern,unit,i,"HELPFUL")
            if not ok then return end
            if Safe.secret(first) then hidden=true
            elseif first==nil then break
            else id=first.spellId end
        else
            local r={pcall(classic,unit,i,"HELPFUL")}
            if not r[1] then return end
            if not Safe.secret(r[2]) and r[2]==nil then break end
            id=r[11]
        end
        if Safe.secret(id) then hidden=true
        elseif id~=nil then
            local kind=kindOf(id)
            if kind then has[kind]=true end
        end
    end
    return has,hidden
end
local function ask(fn,unit)
    if not fn then return end
    local ok,value=pcall(fn,unit)
    if ok then return Safe.plain(value) end
end
-- True, false or nil for unknown.
local function known(has,hidden,kind)
    if not has then return end
    if has[kind] then return true end
    if hidden then return end
    return false
end
local function read(name,unit)
    local _,class=Safe.UnitClass(unit)
    local p={name=name,class=class,state="here",buffs={}}
    local own=name==A.me
    if not own and _G.UnitIsConnected and Safe.UnitIsConnected(unit)==false then p.state="offline" return p end
    if ask(UnitIsDeadOrGhost,unit) then p.state="dead" return p end
    -- The game only knows the buffs of players it draws.
    local has,hidden
    if not own and ask(UnitIsVisible,unit)==false then p.state="far"
    else has,hidden=buffsOf(unit) end
    p.food=known(has,hidden,"food")
    p.flask=known(has,hidden,"flask")
    if p.flask~=true then
        if A.forever then
            if has and has.elixir then p.flask=true end
        else
            local battle,guardian=known(has,hidden,"battle"),known(has,hidden,"guardian")
            if battle and guardian then p.flask=true
            elseif p.flask==false and battle then p.flask="guardian"
            elseif p.flask==false and guardian then p.flask="battle" end
        end
    end
    for _,g in ipairs(groups) do
        if not g.mana or not noMana[class] then
            local on=known(has,hidden,g.key)
            if on==nil then p.buffs[g.key]="unknown" else p.buffs[g.key]=on end
        end
    end
    return p
end
-- What counts: "missing", "unknown" or nil when the player is ready.
local function trouble(p)
    if p.state~="here" or p.food==false or p.flask==false or type(p.flask)=="string" then return "missing" end
    if p.food==nil or p.flask==nil then return "unknown" end
end
local function weight(p)
    if p.state=="offline" then return 5 elseif p.state=="far" then return 4 elseif p.state=="dead" then return 3 end
    if trouble(p)=="unknown" then return 6 end
    return p.food==false and p.flask==false and 1 or 2
end
local function finish(job)
    local r={all=job.all,list=job.list,by={},ready=0,unknown=0,total=#job.list,at=GetTime(),groups={}}
    local classes={}
    for _,p in ipairs(r.list) do
        r.by[p.name]=p
        local what=trouble(p)
        if not what then r.ready=r.ready+1 elseif what=="unknown" then r.unknown=r.unknown+1 end
        if p.class and p.state~="offline" then classes[p.class]=true end
    end
    -- A raider has to know which buffs to ask for, so look at the whole group.
    if not r.all then
        for name,unit in pairs(A.units) do
            local _,class=Safe.UnitClass(unit)
            if class and (name==A.me or Safe.UnitIsConnected(unit)~=false) then classes[class]=true end
        end
    end
    for _,g in ipairs(groups) do
        if classes[g.class] then
            local row={group=g,missing={},unknown=0,on=0}
            for _,p in ipairs(r.list) do
                local on=p.buffs[g.key]
                if on==false then row.missing[#row.missing+1]=p
                elseif on=="unknown" then row.unknown=row.unknown+1
                elseif on then row.on=row.on+1 end
            end
            if #row.missing+row.unknown+row.on>0 then r.groups[#r.groups+1]=row end
        end
    end
    result=r
    if job.fresh or not order then order={} end
    local seen={}
    for i=#order,1,-1 do if not r.by[order[i]] then table.remove(order,i) else seen[order[i]]=true end end
    local new={}
    for _,p in ipairs(r.list) do if not seen[p.name] and (not r.all or trouble(p)) then new[#new+1]=p end end
    table.sort(new,function(a,b)
        local x,y=weight(a),weight(b)
        if x~=y then return x<y end
        return a.name<b.name
    end)
    for _,p in ipairs(new) do order[#order+1]=p.name end
end
local function step(job)
    if scan~=job then return end
    if fighting() then scan=nil repaint() return end
    for _=1,perFrame do
        local next=job.queue[job.at]
        if not next then break end
        job.at=job.at+1
        -- Somebody can leave between two frames.
        if A.units[next[1]]==next[2] then job.list[#job.list+1]=read(next[1],next[2]) end
    end
    if job.queue[job.at] then C_Timer.After(0,function() step(job) end) return end
    scan=nil
    finish(job)
    repaint()
end
-- fresh: sort the rows again, after a click or a ready check.
local function look(fresh)
    if A.demo or not A.me or fighting() then scan=nil return end
    if scan then fresh=fresh or scan.fresh end
    local job={queue={},at=1,list={},all=C.leads(),fresh=fresh}
    if job.all then
        for name,unit in pairs(A.units) do job.queue[#job.queue+1]={name,unit} end
        table.sort(job.queue,function(a,b) return a[1]<b[1] end)
    else job.queue[1]={A.me,A.units[A.me] or "player"} end
    scan=job
    C_Timer.After(0,function() step(job) end)
end
-- Every few seconds while the page is open. A fight ends it, C.combat goes on.
local function tick(mine)
    C_Timer.After(again,function()
        if clock~=mine or not visiting or fighting() then return end
        if not scan then look() end
        tick(mine)
    end)
end
local function start(fresh)
    look(fresh)
    clock={}
    tick(clock)
end
function C.leave() visiting,scan,clock=false,nil,nil end
function C.combat(started)
    fight=started and GetTime() or nil
    if not visiting then return end
    if started then scan,clock=nil,nil else start() end
    repaint()
end
function C.ready() if visiting and not fighting() then look(true) end end
function C.roster()
    if not visiting or pending or fighting() then return end
    pending=true
    C_Timer.After(.5,function() pending=nil if visiting then look() end end)
end
function C.state() return result,order,scan~=nil end

-- Own gear: the worst item in percent, nil while the game does not say.
function C.gear()
    local get=GetInventoryItemDurability
    if not get then return end
    local worst
    for _,slot in ipairs(gearSlots) do
        local ok,now,full=pcall(get,slot)
        if not ok or Safe.any(now,full) then return end
        if type(now)=="number" and type(full)=="number" and full>0 then worst=math.min(worst or 100,math.floor(now/full*100)) end
    end
    return worst
end
-- What the last "Check addons" of this group brought. Nothing is sent here.
local function number(v)
    local a,b,d=v:match("^(%d+)%.(%d+)%.(%d+)")
    return a and a*1000000+b*1000+d or 0
end
function C.versions()
    local t=A.canAudit() and A.auditState() and A.audit
    if not t or t.changed then return end
    local newest,old,silent=number(A.version),{},{}
    for name in pairs(A.units) do if t.reports[name] then newest=math.max(newest,number(t.reports[name].version)) end end
    for name in pairs(A.units) do
        local r=t.reports[name]
        if not r then silent[#silent+1]=name
        elseif number(r.version)<newest then old[#old+1]=name end
    end
    table.sort(old)
    table.sort(silent)
    return {old=old,silent=silent,waiting=#silent>0 and GetTime()<t.expires}
end

-- Chat -------------------------------------------------------------------------
-- The first name is enough while nobody else in the group has it.
local function short(name)
    local first=name:match("^[^%s%-]+") or name
    local same=0
    for n in pairs(A.units) do if n:match("^[^%s%-]+")==first then same=same+1 end end
    return same<2 and first or name
end
local function chatNames(list,most)
    local names={}
    for i=1,math.min(most,#list) do names[i]=short(list[i].name) end
    local text=table.concat(names,", ")
    return #list>most and L.chat("{1} and {2} more",text,#list-most) or text
end
local function spellName(g)
    if g.title then return end
    local get=C_Spell and C_Spell.GetSpellName or GetSpellInfo
    local ok,name=pcall(get or error,g.spell)
    name=ok and Safe.plain(name)
    return type(name)=="string" and name~="" and name or nil
end
-- One line of chat with everything a raider can still fix, or nil.
function C.line()
    local r=result
    if not r or not r.all then return end
    local food,flask,far={},{},{}
    for _,p in ipairs(r.list) do
        if p.food==false then food[#food+1]=p end
        if p.flask==false or type(p.flask)=="string" then flask[#flask+1]=p end
        if p.state=="far" then far[#far+1]=p end
    end
    local function build(most)
        local parts={}
        if #food>0 then parts[#parts+1]=L.chat("No food: {1}.",chatNames(food,most)) end
        if #flask>0 then
            parts[#parts+1]=A.forever and L.chat("No flask or elixir: {1}.",chatNames(flask,most)) or L.chat("No flask or both elixirs: {1}.",chatNames(flask,most))
        end
        if #far>0 then parts[#parts+1]=L.chat("Too far away: {1}.",chatNames(far,most)) end
        for _,row in ipairs(r.groups) do
            if #row.missing>0 then
                parts[#parts+1]=L.chat("{1} without {2}.",chatNames(row.missing,most),spellName(row.group) or L.chat("paladin blessing"))
            end
        end
        return parts
    end
    -- The game takes 255 bytes. First fewer names, then without the class buffs
    -- at the end. What is left out is still on the page.
    for _,most in ipairs({8,5,3,1}) do
        local parts=build(most)
        if #parts==0 then return end
        while most<=3 and #parts>1 and #table.concat(parts," ")>245 do table.remove(parts) end
        local text="OXM: "..table.concat(parts," ")
        if #text<=250 then return text end
    end
end
-- A reason the player can read, or nil when the click may go ahead.
function C.blocked()
    if A.demo then return L["Not available in practice."] end
    if not C.leads() then return IsInRaid() and L["Only the raid leader and assistants can do this."] or L["Only the group leader can do this."] end
    if fighting() then return L["You are in a fight. Try again when it is over."] end
    if not result or not result.all then return L["The check is not done yet."] end
    if not C.line() then return L["Nobody needs a reminder."] end
    return A.groupChatBlocked()
end
function C.tell()
    local why=C.blocked()
    if why then return false,why end
    local ok,reason=A.sayToGroup(C.line())
    return ok,ok and L["The raid was told."] or reason
end

-- Page -------------------------------------------------------------------------
local page
local listWidth,sideX,sideWidth=508,546,304
local function icon(id)
    local get=C_Spell and C_Spell.GetSpellTexture or GetSpellTexture
    local ok,file=pcall(get or error,id)
    file=ok and Safe.plain(file)
    return type(file)=="number" and file or nil
end
local function build(f)
    page=CreateFrame("Frame",nil,f)
    W.position(page,sideX,135,sideWidth,420)
    page.title=W.label(page,12,0,sideWidth-24,24,12,"LEFT","title")
    page.rows={}
    for i=1,#groups do
        local b=W.button(page,0,26+(i-1)*50,sideWidth,48,"",nil,"LEFT",14)
        W.position(b.bg,0,0,sideWidth,48)
        W.position(b.txt,48,5,sideWidth-60,20)
        b.edge=W.rect(b,12,10,28,28,c.line,nil,1)
        b.art=b:CreateTexture(nil,"ARTWORK",nil,1)
        W.position(b.art,13,11,26,26)
        b.who=W.label(b,48,24,sideWidth-60,18,13)
        page.rows[i]=b
    end
    page.none=W.label(page,12,28,sideWidth-24,40,13)
    page.none:SetWordWrap(true)
    page.line=W.rect(page,0,0,sideWidth,1,c.line)
    page.gear=W.label(page,12,0,140,26,14)
    page.worst=W.label(page,152,0,sideWidth-164,26,14,"RIGHT")
    page.addon=W.label(page,12,0,150,26,14)
    page.versions=W.button(page,0,0,sideWidth,24,"",nil,"LEFT",13)
    W.position(page.versions.txt,12,0,sideWidth-24,24)
    page.ask=W.button(page,sideWidth-120,0,120,26,"",nil,nil,13)
    page.fine=CreateFrame("Frame",nil,page)
    W.position(page.fine,22-sideX,26,listWidth,340)
    page.fine.fill=W.rect(page.fine,0,0,listWidth,340,c.panel)
    page.fine.icon=W.glyph(page.fine,listWidth/2-20,98,40)
    page.fine.title=W.label(page.fine,12,150,listWidth-24,30,19,"CENTER")
    page.fine.note=W.label(page.fine,12,183,listWidth-24,26,13,"CENTER")
end
function C.hide(tab)
    if page then page:Hide() end
    if tab~="RaidCheck" and visiting then C.leave() end
end
local function person(p) return ink(W.classColors[p.class] or c.pearl,p.name) end
local function names(list,most)
    local t={}
    for i=1,math.min(#list,most) do t[i]=type(list[i])=="table" and person(list[i]) or W.person(list[i]) end
    return table.concat(t,", ")
end
local function lacking(list)
    if #list==1 then return L("Missing on {1}",person(list[1])) end
    local both=#list==2 and #list[1].name+#list[2].name<=24
    return L("Missing on {1}",both and names(list,2) or L("{1} and {2} more",person(list[1]),#list-1))
end
local function everyone(list)
    local t={}
    for i,p in ipairs(list) do t[i]=type(p)=="table" and p.name or p end
    return table.concat(t,", ")
end
local hiddenTip=N"The game does not show this right now."
local function paintSide(r)
    W.text(page.title,ink(c.dim,r and not r.all and L["Class buffs on you"] or L["Class buffs"]))
    local n=0
    for _,row in ipairs(r and r.groups or {}) do
        n=n+1
        local b,g=page.rows[n],row.group
        local title=g.title and L[g.title] or spellName(g) or "#"..g.spell
        local file=icon(g.spell)
        b.edge:SetShown(file~=nil)
        b.art:SetShown(file~=nil)
        if file then W.setArt(b.art,file) end
        local text,tip
        if #row.missing>0 then
            text=ink(c.amber,L["Missing"])
            if r.all then text=W.wrap(c.amber,lacking(row.missing)) tip=title.."\n"..L("Missing on {1}",everyone(row.missing)) end
        elseif row.unknown>0 then
            text=ink(c.quiet,r.all and L("Unknown for {1} {1|player|players}",row.unknown) or L["Unknown"])
            tip=title.."\n"..L[hiddenTip]
        else text=ink(c.quiet,r.all and L["On everyone"] or L["Yes"]) end
        W.bind(b,title,nil,n%2==1 and c.panel or c.alt,tip)
        W.text(b.who,text)
    end
    for i=n+1,#page.rows do page.rows[i]:Hide() end
    page.none:SetShown(r~=nil and n==0)
    W.text(page.none,ink(c.quiet,L["No priest, druid, mage or paladin is here."]))
    -- Before the first look only the own gear is known.
    page.title:SetShown(r~=nil)
    page.line:SetShown(r~=nil)
    local y=r and 26+math.max(1,n)*50+10 or 18
    W.position(page.line,0,y,sideWidth,1)
    y=y+8
    W.position(page.gear,12,y,140,26)
    W.position(page.worst,152,y,sideWidth-164,26)
    W.text(page.gear,L["Your gear"])
    local worst=C.gear()
    W.text(page.worst,not worst and ink(c.quiet,L["Unknown"]) or worst==0 and ink(c.red,L["Something is broken"])
        or worst<100 and ink(worst<=lowGear and c.amber or c.quiet,L("Worst item {1}%",worst)) or ink(c.quiet,L["Repaired"]))
    local all=r and r.all
    page.addon:SetShown(all or false)
    page.versions:SetShown(all or false)
    page.ask:SetShown(all or false)
    if not all then return end
    y=y+36
    W.position(page.addon,12,y,sideWidth-140,26)
    W.position(page.ask,sideWidth-120,y,120,26)
    W.position(page.versions,0,y+28,sideWidth,24)
    W.text(page.addon,L["OXM Raid version"])
    local v=C.versions()
    local key,wait=A.auditState()
    local can=key and wait==0
    page.ask.oxAction="RaidCheck/addons"
    W.bind(page.ask,L["Ask the raid"],can and not (v and v.waiting) and not fighting() and function()
        A.startAudit()
        A.refresh()
        for _,delay in ipairs({1,2,4,8.5}) do C_Timer.After(delay,repaint) end
    end or nil,c.raised,L["Asks every OXM Raid in the group for its version."])
    local text,tip
    if not v then text=ink(c.quiet,L["Not asked yet"])
    elseif v.waiting then text=ink(c.quiet,L["Waiting for answers"])
    elseif #v.old+#v.silent==0 then text=ink(c.quiet,L["Everyone has the same version"])
    else
        local parts={}
        if #v.old>0 then parts[1]=ink(c.amber,L("{1} older",#v.old)) end
        if #v.silent>0 then parts[#parts+1]=ink(c.quiet,L("{1} without an answer",#v.silent)) end
        text=table.concat(parts,ink(c.dim,", "))
        tip=(#v.old>0 and L("Older version: {1}",everyone(v.old)) or "")..(#v.old>0 and #v.silent>0 and "\n" or "")
            ..(#v.silent>0 and L("No answer: {1}",everyone(v.silent)) or "")
    end
    W.bind(page.versions,text,nil,c.base,tip)
end
local states={offline={N"Offline","red"},dead={N"Dead","red"},far={N"Far away","amber"}}
local function cell(value)
    if value==true then return ink(c.dim,L["Yes"]) end
    if value==nil then return ink(c.quiet,L["Unknown"]) end
    return ink(c.amber,value=="battle" and L["No battle elixir"] or value=="guardian" and L["No guardian elixir"] or L["Missing"])
end
local function paintList(r,ui)
    ui.columns(L["Player"],L["Food"],L["Flask or elixir"],L["Status"],listWidth,{12,178,274,416})
    for _,name in ipairs(order) do
        local p=r.by[name]
        local gone=p.state=="offline" or p.state=="dead"
        local what=trouble(p)
        local state=states[p.state]
        local lacks={}
        for _,row in ipairs(r.groups) do
            if p.buffs[row.group.key]==false then lacks[#lacks+1]=row.group.title and L[row.group.title] or spellName(row.group) end
        end
        local tip=p.state=="far" and L["Too far away to see the buffs."] or what=="unknown" and L[hiddenTip]
            or #lacks>0 and L("Also missing: {1}",table.concat(lacks,", ")) or nil
        ui.line(W.person(p.name,p.name==A.me,p.class),gone and "" or cell(p.food),gone and "" or cell(p.flask),
            state and ink(c[state[2]],L[state[1]]) or not what and ink(c.mint,L["Ready"]) or "",nil,tip,nil,nil,"player/"..p.name)
    end
end
local function fine(glyph,title,note)
    page.fine:Show()
    W.setGlyph(page.fine.icon,glyph)
    W.text(page.fine.title,title)
    W.text(page.fine.note,ink(c.quiet,note))
end
function C.draw(f,ui)
    if not page then build(f) end
    page.fine:Hide()
    ui.action(1,L["Back"],function() A.show("Tonight") end,"chevron-left")
    if A.demo then
        ui.header(L["Raid check"],"")
        ui.blank("shield",L["Not available in practice."],L["End practice to check your raid."])
        return
    end
    if not visiting then
        visiting=true
        -- Coming back at once shows the last look until the next one is done.
        if result and GetTime()-result.at>60 then result,order=nil,nil end
        start(true)
    end
    page:Show()
    local all=C.leads()
    -- The rights changed while the page was open.
    if result and result.all~=all then
        result,order=nil,nil
        if not scan or scan.all~=all then look(true) end
    end
    local r=result
    local now=fighting()
    local sub
    if now then sub=ink(c.amber,L["You are in a fight. The check goes on when it is over."])
    elseif not r then sub=L["Looking at the raid..."]
    elseif not all then sub=L["This is only you. The raid leader and assistants see everyone."]
    else
        sub=L("{1} of {2} ready",r.ready,r.total)
        if r.unknown>0 then sub=sub.."  ·  "..L("{1} unknown",r.unknown) end
    end
    ui.header(L["Raid check"],sub)
    paintSide(r)
    if r and (not all or r.ready<r.total) then paintList(r,ui)
    elseif r then
        local buffs,unsure=0,0
        for _,row in ipairs(r.groups) do
            if #row.missing>0 then buffs=buffs+1 end
            unsure=unsure+row.unknown
        end
        if buffs>0 then fine("shield",L["Food and flasks are fine"],L("{1} {1|class buff is|class buffs are} still missing, see the right side.",buffs))
        elseif unsure>0 then fine("shield",L["Food and flasks are fine"],L["The game does not show every class buff right now."])
        else fine("badge-check",L["Everyone is ready"],L["Food, flasks and class buffs are there."]) end
    elseif now then fine("swords",L["You are in a fight"],L["The check starts when it is over."])
    else fine("shield",L["Looking at the raid..."],"") end
    ui.action(2,L["Look again"],not now and function() look(true) A.refresh() end or nil,"refresh-cw",nil,now and L["You are in a fight. Try again when it is over."] or nil)
    ui.action(3,L["Cooldowns"],function() A.show("Cooldowns") end,nil,nil,L["Who has a big help ready."])
    if all then
        local why=C.blocked()
        ui.action(5,L["Tell the raid"],not why and function() ui.run(C.tell) end or nil,"send",why and c.raised or c.primary,why or L["Writes one line in raid chat: who needs food, a flask or a class buff."])
    end
end
