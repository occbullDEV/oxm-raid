local _,A=...
local N=A.N
local L=A.L
-- Raid setup: compare the roster from oxm.gg with the players who are here,
-- invite the others and put everyone into the planned groups. Every action
-- starts with a click (or a whisper word chosen in Settings), moves one step
-- at a time and reads the live raid again before the next step.
local W=A.W
local c=W.c
local ink=W.ink
local Safe=A.safe
local I={}
A.invites=I
local perGroup,groupLimit,raidLimit=5,8,40
local answerTime,forgetTime=60,600
local asked,later,lastAsk={},{},{}
local run
I.words={{"off",N"Off"},{"inv","inv"},{"invite","invite"},{"123","123"}}

local function fighting() return InCombatLockdown~=nil and InCombatLockdown() and true or false end
local function api(name) return C_PartyInfo and C_PartyInfo[name] or _G[name] end
local function present() return IsInGroup() and GetNumGroupMembers() or 1 end
local function repaint()
    if A.rail and A.rail.tab=="Setup" and A.invalidate then A.invalidate() end
end

-- A reason the player can read, or nil when the click may go ahead.
function I.blocked(kind)
    if A.demo then return L["Not available in practice."] end
    if fighting() then return L["You are in a fight. Try again when it is over."] end
    if Safe.hidden() then return L["The game hides player names right now. Try again after the fight."] end
    if kind=="sort" then
        if not IsInRaid() then return L["Groups can be sorted once you are in a raid."] end
        if not (SetRaidSubgroup and SwapRaidSubgroup and GetRaidRosterInfo) then return L["This game version does not let addons move players."] end
    elseif not api("InviteUnit") then return L["This game version does not let addons invite players."] end
    if IsInGroup() then
        local lead=Safe.UnitIsGroupLeader("player")
        if not lead and not (IsInRaid() and Safe.UnitIsGroupAssistant("player")) then
            return IsInRaid() and L["Only the raid leader and assistants can do this."] or L["Only the group leader can do this."]
        end
    end
end

-- The lineup on the page: the raid roster, or a boss with its own players.
local picked
local function lineup()
    local list=A.swaps.list()
    for _,b in ipairs(picked and list or {}) do if b.page==picked.page and b.title==picked.title then return b end end
    for _,b in ipairs(picked and list or {}) do if b.title==picked.title then return b end end
    return not A.swaps.base() and list[1] or nil
end
function I.page()
    local b=lineup()
    return b and A.swaps.roster(b.data) or A.swaps.base()
end
-- page: the boss page in the plan, nil for the raid roster.
function I.choose(page)
    if run and run.kind=="sort" then return end
    picked,I.review,I.picking,A.offset=nil,nil,nil,0
    for _,b in ipairs(A.swaps.list()) do if b.page==page then picked=b end end
    A.refresh()
end

-- The raid right now, straight from the game. Nil while anything is hidden.
function I.live()
    if A.demo or not IsInRaid() or not GetRaidRosterInfo then return end
    local list,by={},{}
    for i=1,GetNumGroupMembers() do
        local name=A.unitName("raid"..i)
        local _,_,group=GetRaidRosterInfo(i)
        group=Safe.plain(group)
        if not name or type(group)~="number" or by[name] then return end
        list[#list+1]={name=name,group=group,index=i}
        by[name]=list[#list]
    end
    return list,by
end

-- Names from chat and from the roster, with our own realm left out.
function I.identity(name)
    local key=A.key(name)
    if A.forever then return key end
    local realm=A.key(GetNormalizedRealmName and GetNormalizedRealmName() or "")
    local base,suffix=key:match("^([^%-]+)%-(.+)$")
    if base and suffix:gsub("%s","")==realm:gsub("%s","") then return base end
    return key
end
local identity=I.identity
local function record(name)
    local r=asked[identity(name)]
    if not r then return end
    local age=GetTime()-r.at
    if age>=forgetTime then asked[identity(name)]=nil return end
    if r.state=="Invited" and age>=answerTime then return N"No answer" end
    return r.state
end
local function remember(name,state) asked[identity(name)]={at=GetTime(),state=state} end

-- Everyone on the roster in seat order, then players the roster does not list.
-- The order never depends on the state, so rows stay put while people join.
function I.people(page)
    local list,seen={},{}
    local counts={here=0,seats=0,missing=0,invited=0,bench=0,wrong=0,extra=0}
    local _,by=I.live()
    for _,row in ipairs(page.rows) do
        -- Comes in without a seat yet: needed here, but in no group.
        local main=row.seat<page.roster or row.join
        if row.name=="" then
            if (row.note or "")~="" then
                list[#list+1]={name=row.note,class=row.class,planned=row.group,state=N"Full name missing",key="seat"..row.seat}
            end
        else
            local live=A.resolve(row.name)
            local p={name=row.name,class=row.class,planned=row.group,main=main,change=row.change,out=row.out,key=row.seat.."/"..row.name}
            if main then counts.seats=counts.seats+1 elseif not row.out then counts.bench=counts.bench+1 end
            if live and seen[live] then p.state=N"Listed twice"
            elseif live then
                seen[live],p.live=true,live
                asked[identity(row.name)]=nil
                local unit=A.units[live]
                local online=A.demo or not _G.UnitIsConnected or Safe.UnitIsConnected(unit)~=false
                p.group=by and by[live] and by[live].group
                if main then counts.here=counts.here+1 end
                if main and p.group and row.group and "Group "..p.group~=row.group then p.wrong=true counts.wrong=counts.wrong+1 end
                p.state=not online and N"Offline" or main and N"In the raid" or row.out and N"Sits out" or N"Bench, in the raid"
            elseif not A.forever and A.short[A.key(row.name)]==false then p.state=N"Two players with this name"
            else
                local answer=record(row.name)
                p.away=true
                p.state=answer or main and N"Missing" or row.out and N"Sits out" or N"Bench"
                if main then
                    counts.missing=counts.missing+1
                    if answer=="Invited" then counts.invited=counts.invited+1 end
                end
            end
            list[#list+1]=p
        end
    end
    local others={}
    for name in pairs(A.units) do if not seen[name] then others[#others+1]=name end end
    table.sort(others)
    for _,name in ipairs(others) do
        counts.extra=counts.extra+1
        list[#list+1]={name=name,live=name,extra=true,group=by and by[name] and by[name].group,state=N"Not on the roster",key="extra/"..name}
    end
    return list,counts
end
-- Bulk invites leave out players who were just asked or said no.
function I.missing(page)
    local names={}
    for _,p in ipairs(I.people(page)) do
        if p.main and p.away and p.state~="Invited" and p.state~="Declined" then names[#names+1]=p.name end
    end
    return names
end

function I.running() return run and run.kind,run end
local function finish(message)
    local quiet=run and run.quiet
    run=nil
    if message and not quiet then A.notice(message) end
    repaint()
end
function I.stop(message) if run then finish(message or L["Stopped."]) end end

-- Invitations ----------------------------------------------------------------
local inviteStep
local function wait(r,seconds)
    C_Timer.After(seconds,function() if run==r then inviteStep(r) end end)
end
local function open()
    local n=0
    for _,r in pairs(asked) do if r.state=="Invited" and GetTime()-r.at<answerTime then n=n+1 end end
    return n
end
inviteStep=function(r)
    local why=I.blocked("invite")
    if why then return finish(why) end
    while r.queue[1] and A.resolve(r.queue[1].name) do table.remove(r.queue,1) end
    local party,pending=not IsInRaid(),open()
    -- A party holds five. A larger roster needs a raid as soon as one has joined.
    if party and IsInGroup() and present()>=2 and (r.large or present()+pending+#r.queue>perGroup) then
        r.convert=(r.convert or 0)+1
        local convert=api("ConvertToRaid")
        if not convert or r.convert>5 then return finish(L["The group could not be changed to a raid. Do it in the game, then invite again."]) end
        if r.convert==1 then pcall(convert) end
        return wait(r,1)
    end
    local target=r.queue[1]
    if not target then
        return finish(r.sent==0 and L["Everyone is already here."] or L("{1} {1|player|players} invited.",r.sent))
    end
    if not party and present()>=raidLimit then return finish(L["The raid is full."]) end
    if party and present()+pending>=perGroup then
        -- The next one can be asked when somebody joins, says no or lets the
        -- minute pass.
        if not r.waiting then r.waiting=true repaint() end
        return wait(r,1)
    end
    r.waiting=nil
    table.remove(r.queue,1)
    r.name=target.name
    r.sent=r.sent+1
    remember(target.name,N"Invited")
    if not pcall(api("InviteUnit"),target.to or target.name) then
        asked[identity(target.name)]=nil
        r.sent=r.sent-1
        return finish(L("The game did not accept the invite for {1}.",target.name))
    end
    C_Timer.After(answerTime+1,repaint)
    repaint()
    wait(r,.4)
end
-- targets: names, or {name=,to=} when the game already gave us the exact spelling.
function I.invite(targets,quiet)
    local why=I.blocked("invite")
    if why then return false,why end
    if run and run.kind~="invite" then return false,L["Players are being moved. Wait a moment."] end
    local queue,known={},{}
    for _,t in ipairs(run and run.queue or {}) do known[identity(t.name)]=true end
    for _,t in ipairs(targets) do
        if type(t)=="string" then t={name=t} end
        local id=identity(t.name)
        if not known[id] and not A.resolve(t.name) and t.name~="" then
            known[id]=true
            queue[#queue+1]=t
        end
    end
    if #queue==0 then return false,L["Everyone is already here."] end
    local page=I.page()
    if run then
        for _,t in ipairs(queue) do run.queue[#run.queue+1]=t end
        run.total,run.quiet=run.total+#queue,run.quiet and quiet
        return true
    end
    run={kind="invite",queue=queue,total=#queue,sent=0,quiet=quiet,large=page and page.roster>perGroup}
    inviteStep(run)
    return true
end

-- The game answers an invite in the system chat, in the player's language.
local answers
local function pattern(text)
    text=text:gsub("([%^%$%(%)%.%[%]%*%+%-%?])","%%%1"):gsub("%%%d?%$?s","\1",1)
    if not text:find("\1",1,true) then return end
    return "^"..text:gsub("%%%d?%$?s",".-"):gsub("\1","(.+)").."$"
end
local function readAnswers()
    answers={}
    for _,row in ipairs({{"ERR_DECLINE_GROUP_S",N"Declined"},{"ERR_ALREADY_IN_GROUP_S",N"In another group"},
        {"ERR_BAD_PLAYER_NAME_S",N"Not online"},{"ERR_CHAT_PLAYER_NOT_FOUND_S",N"Not online"},{"ERR_INVITE_PLAYER_S",N"Invited"}}) do
        local text=_G[row[1]]
        local find=type(text)=="string" and pattern(text)
        if find then answers[#answers+1]={find,row[2]} end
    end
end
function I.system(text)
    if not next(asked) or Safe.secret(text) or type(text)~="string" or #text>300 then return end
    if not answers then readAnswers() end
    text=text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|H.-|h%[?(.-)%]?|h","%1")
    for _,row in ipairs(answers) do
        local name=text:match(row[1])
        local r=name and #name<=100 and asked[identity(name)]
        if r then
            if r.state~=row[2] then r.state=row[2] repaint() end
            return
        end
    end
end

-- A whisper with the chosen word. Only for players with a seat on the roster.
function I.whisper(text,author)
    local word=A.db.inviteWord
    if not word or text:lower():match("^%s*!?(%w+)%s*[%.!]*%s*$")~=word or A.resolve(author) then return false end
    -- A seat on the raid roster or on the boss chosen in Raid setup counts.
    -- Everyone else who plays at some boss is asked for, like the bench.
    local id,name,main=identity(author),nil,false
    local function look(page,seats)
        for _,row in ipairs(page and page.rows or {}) do
            if row.name~="" and identity(row.name)==id then
                name=row.name
                main=main or seats and (row.seat<page.roster or row.join==true)
            end
        end
    end
    look(A.swaps.base(),true)
    look(I.page(),true)
    if not main then for _,b in ipairs(A.swaps.list()) do look(A.swaps.roster(b.data)) end end
    if not name then return false end
    local now=GetTime()
    if lastAsk[id] and now-lastAsk[id]<10 then return true end
    lastAsk[id]=now
    if not main then
        if A.toast then A.toast(L("{1} is on the bench and asks for an invite.",A.shown(name)),{icon="users",onClick=function() A.show("Setup") end}) end
        return true
    end
    if fighting() or Safe.hidden() then later[#later+1]={name=name,to=author} return true end
    I.invite({{name=name,to=author}},true)
    return true
end

-- Groups ----------------------------------------------------------------------
-- list: {name=,group=,target=}, target is nil for players without a planned
-- group. Two players who want each other's place cost one swap, a ring of n
-- players n-1. Everyone else costs exactly one step, into an empty place first.
function I.steps(list)
    local at,want,members,names={},{},{},{}
    for g=1,groupLimit do members[g]=0 end
    for _,p in ipairs(list) do
        at[p.name],want[p.name]=p.group,p.target
        members[p.group]=members[p.group]+1
        names[#names+1]=p.name
    end
    table.sort(names)
    local steps={}
    local function misplaced(n) return want[n] and want[n]~=at[n] end
    local function swap(a,b)
        steps[#steps+1]={name=a,with=b,from=at[a],to=at[b]}
        at[a],at[b]=at[b],at[a]
    end
    -- Shortest ring of groups in which each player wants the next one's place.
    local function ring()
        local edge={}
        for g=1,groupLimit do edge[g]={} end
        for _,n in ipairs(names) do
            if misplaced(n) and not edge[at[n]][want[n]] then edge[at[n]][want[n]]=n end
        end
        local best
        for start=1,groupLimit do
            local from,queue,i={},{start},1
            while queue[i] and not from[start] do
                local g=queue[i]
                for to=1,groupLimit do
                    if edge[g][to] and not from[to] then from[to]=g queue[#queue+1]=to end
                end
                i=i+1
            end
            if from[start] then
                local path,g={},start
                repeat
                    local prior=from[g]
                    table.insert(path,1,edge[prior][g])
                    g=prior
                until g==start
                if not best or #path<#best then best=path end
            end
        end
        return best
    end
    local path=ring()
    while path do
        -- The first player lands, the one who made room takes over the free place.
        for i=1,#path-1 do swap(path[i],path[i+1]) end
        path=ring()
    end
    local moved=true
    while moved do
        moved=false
        for _,n in ipairs(names) do
            if misplaced(n) and members[want[n]]<perGroup then
                steps[#steps+1]={name=n,from=at[n],to=want[n]}
                members[at[n]],members[want[n]]=members[at[n]]-1,members[want[n]]+1
                at[n],moved=want[n],true
            end
        end
        if not moved then
            for _,n in ipairs(names) do
                if misplaced(n) then
                    for _,other in ipairs(names) do
                        if not want[other] and at[other]==want[n] then swap(n,other) moved=true break end
                    end
                end
                if moved then break end
            end
        end
    end
    return steps
end
local function groupsNow(list)
    local now={}
    for _,p in ipairs(list) do now[p.name]=p.group end
    return now
end
-- What a click on Sort groups would do. Nothing moves yet.
function I.preview()
    local why=I.blocked("sort")
    if why then return nil,why end
    local page=I.page()
    if not page then return nil,L["Load the roster from oxm.gg first."] end
    local list=I.live()
    if not list then return nil,L["The raid is still loading. Try again in a moment."] end
    local target={}
    for _,row in ipairs(page.rows) do
        local live=row.name~="" and row.seat<page.roster and A.resolve(row.name)
        if live and not target[live] then target[live]=math.floor(row.seat/perGroup)+1 end
    end
    for _,p in ipairs(list) do p.target=target[p.name] end
    return {steps=I.steps(list),before=groupsNow(list),page=page}
end
local function sameGroups(a,b)
    for n,g in pairs(a) do if b[n]~=g then return false end end
    for n in pairs(b) do if not a[n] then return false end end
    return true
end
local sortStep
local function check(r,seconds)
    C_Timer.After(seconds,function() if run==r then sortStep(r) end end)
end
sortStep=function(r)
    local function halt(why)
        I.review=I.preview()
        return finish(why)
    end
    local why=I.blocked("sort")
    if why then return halt(why.." "..L("{1} {1|step was|steps were} done.",r.done)) end
    local list,by=I.live()
    if not list then
        r.tries=r.tries+1
        if r.tries>10 then return halt(L["The raid cannot be read right now. Try again in a moment."]) end
        return check(r,.5)
    end
    local now,last=groupsNow(list),r.last
    local settled=true
    for n,g in pairs(r.now) do
        if now[n]~=g then
            settled=false
            if not now[n] then return halt(L["Someone left the raid. Look at the new list."]) end
            -- Only the players of the last step may still be on their way.
            if not last or (n~=last.name and n~=last.with) or now[n]~=r.before[n] then
                return halt(L["Someone else is moving players. Nothing more was moved."])
            end
        end
    end
    for n in pairs(now) do if not r.now[n] then return halt(L["Someone joined the raid. Look at the new list."]) end end
    if not settled then
        r.tries=r.tries+1
        if r.tries>10 then return halt(L("The game did not move {1}. Try again.",last.name)) end
        return check(r,.5)
    end
    if last and r.done<r.index then r.done=r.index repaint() end
    local step=r.steps[r.index+1]
    if not step then
        I.review=nil
        return finish(L["The groups are sorted."])
    end
    r.index,r.last,r.tries,r.before=r.index+1,step,0,now
    r.now={}
    for n,g in pairs(now) do r.now[n]=g end
    r.now[step.name]=step.to
    if step.with then r.now[step.with]=step.from end
    local ok
    if step.with then ok=pcall(SwapRaidSubgroup,by[step.name].index,by[step.with].index)
    else ok=pcall(SetRaidSubgroup,by[step.name].index,step.to) end
    if not ok then return halt(L("The game did not move {1}. Try again.",step.name)) end
    check(r,.5)
end
function I.sort(view)
    if run then return false,run.kind=="sort" and L["Players are being moved already."] or L["Wait until everyone is invited."] end
    local fresh,why=I.preview()
    if not fresh then return false,why end
    if not view or view.page~=fresh.page or not sameGroups(view.before,fresh.before) then
        I.review=fresh
        return false,L["The raid changed. Look at the new list."]
    end
    if #fresh.steps==0 then I.review=nil return true,L["Everyone is in the planned group."] end
    I.review=fresh
    run={kind="sort",steps=fresh.steps,index=0,done=0,tries=0,now=fresh.before,before=fresh.before}
    sortStep(run)
    return true
end

function I.combat(started)
    if started then
        if run then
            -- The game announces a fight a moment before it locks. Stop at
            -- once instead of asking whether it is locked yet.
            local why
            if run.kind=="sort" then
                why=L("A fight started. {1} of {2} {2|step was|steps were} done.",run.done,#run.steps)
                I.review=nil
            else why=L("A fight started. {1} {1|player was|players were} invited.",run.sent) end
            run.quiet=nil
            finish(why)
        end
        repaint()
        return
    end
    local list=later
    later={}
    if #list>0 then I.invite(list,true) end
    repaint()
end
function I.roster()
    -- A preview of groups that changed is worth nothing. Show the new one.
    if I.review and not run and A.rail and A.rail.tab=="Setup" then I.review=I.preview() end
    repaint()
end

-- Page ------------------------------------------------------------------------
local tone={["In the raid"]="mint",["Bench, in the raid"]="amber",Offline="red",Invited="amber",["No answer"]="amber",
    Declined="red",["Sits out"]="amber",["In another group"]="red",["Not online"]="red",Missing="pearl",Bench="dim",["Not on the roster"]="amber",
    ["Full name missing"]="amber",["Listed twice"]="amber",["Two players with this name"]="amber"}
local function drawSort(f,ui)
    local view,going=I.review,run and run.kind=="sort" and run
    local n=#view.steps
    ui.header(L["Sort groups"],going and ink(c.amber,L("Moving players, {1} of {2} done",going.done,n))
        or n==0 and "" or L("{1} {1|step|steps} to the groups from oxm.gg. Nobody else is moved.",n))
    ui.action(1,L["Back"],not going and function() I.review=nil A.offset=0 A.refresh() end or nil,"chevron-left",nil,going and L["Stop first."] or nil)
    if n==0 then
        ui.blank("badge-check",L["Everyone is in the planned group"],L["Players who are not here yet get their group when they join."])
        return
    end
    ui.columns(L["Player"],L["From"],L["To"],L["Trades places with"],828,{12,250,390,530})
    for i,s in ipairs(view.steps) do
        local done=going and i<=going.done
        ui.line(W.person(s.name,s.name==A.me),L("Group {1}",s.from),ink(done and c.mint or c.pearl,L("Group {1}",s.to)),
            s.with and W.person(s.with,s.with==A.me) or ink(c.dim,L["Free place"]),nil,
            s.with and L("{1} goes to group {2}, {3} to group {4}.",s.name,s.to,s.with,s.from) or L("{1} goes to group {2}.",s.name,s.to),
            nil,nil,"step/"..i)
    end
    if going then ui.action(5,L["Stop"],function() I.stop(L["Stopped. The rest of the players stay where they are."]) end,"x",c.raised)
    else
        local why=I.blocked("sort")
        ui.action(5,L["Move players"],not why and function() ui.run(function() return I.sort(view) end) end or nil,"check",
            why and c.raised or c.primary,why or L["One step after the other. It stops when a fight starts or someone else moves players."])
    end
end
-- The raid from the website, while it has a roster that is not in use yet.
local function siteRoster(ui)
    local site=A.site
    local raid=not A.demo and site and site.match and site.match()
    local waiting=raid and site.pending(raid.splitId)
    if waiting and waiting.roster then
        return function() ui.run(function() return site.load(raid.splitId,{"roster"}) end) end,raid.name
    end
end
-- The raid roster and every boss with its own players, one row each.
local function drawBosses(f,ui)
    local list,now=A.swaps.list(),lineup()
    ui.header(L["Raid setup"],L["Pick a boss to see and invite its players."])
    ui.columns(L["Bosses"],L["Comes in"],L["Sits out"],L["Changes spec"],828,{12,380,530,680})
    local function pick(page,title,data)
        local cells,tips={},{}
        for i,kind in ipairs({"join","out","spec"}) do
            local names={}
            for n,e in ipairs(data and data.changes[kind] or {}) do names[n]=A.shown(e.name) end
            cells[i]=#names>0 and ink(c.pearl,#names) or ink(c.dim,"—")
            if #names>0 then tips[#tips+1]=L[({N"Comes in",N"Sits out",N"Changes spec"})[i]]..": "..table.concat(names,", ") end
        end
        local on=(now and now.page)==page
        ui.line(ink(on and c.amber or c.pearl,title),cells[1],cells[2],cells[3],function() I.choose(page) end,
            title..(#tips>0 and "\n"..table.concat(tips,"\n") or ""),on and c.selected or nil,nil,"boss/"..(page or 0))
    end
    if A.swaps.base() then pick(nil,L["Raid roster"]) end
    for _,b in ipairs(list) do pick(b.page,L.plan(b.title),b.data) end
    ui.action(1,L["Back"],function() I.picking=nil A.offset=0 A.refresh() end,"chevron-left")
end
function I.draw(f,ui)
    local page=I.page()
    local bosses=#A.swaps.list()>0
    if not bosses then I.picking=nil end
    if I.review and (not page or I.review.page~=page) and not run then I.review=nil end
    if not page then
        ui.header(L["Raid setup"],"")
        local load,name=siteRoster(ui)
        ui.blank("users",L["No roster loaded"],load and L("{1} from oxm.gg has a roster.",name) or L["Load your raid from oxm.gg or paste its roster code."])
        ui.action(4,L["Open Import"],function() A.show("Import") end,"clipboard-paste",load and c.raised or c.primary)
        if load then ui.action(5,L["Load roster"],load,"check",c.primary) end
        return
    end
    if I.review then return drawSort(f,ui) end
    if I.picking then return drawBosses(f,ui) end
    local list,n=I.people(page)
    local going=run and run.kind=="invite" and run
    local parts={L("{1} of {2} here",n.here,n.seats)}
    if n.invited>0 then parts[#parts+1]=L("{1} invited",n.invited) end
    if n.wrong>0 then parts[#parts+1]=L("{1} in the wrong group",n.wrong) end
    if n.bench>0 then parts[#parts+1]=L("{1} on the bench",n.bench) end
    if n.extra>0 then parts[#parts+1]=L("{1} not on the roster",n.extra) end
    local status=going and (going.waiting and L("Waiting for the first player to join, {1} still to invite",#going.queue)
        or L("Inviting {1}",(going.name or "")).."  "..L("{1} of {2}",going.sent,going.total))
    ui.header(L["Raid setup"],status and ink(c.amber,status) or table.concat(parts,"  ·  "),ink(page.boss and c.amber or c.dim,L.plan(page.title)))
    local blocked,sortBlocked=I.blocked("invite"),I.blocked("sort")
    f.zoom.oxAction="Setup/away"
    W.bind(f.zoom,I.away and L["Show everyone"] or L["Not here yet"],function() I.away,A.offset=not I.away,0 A.refresh() end,
        I.away and c.active or c.raised,I.away and L["Show the whole roster."] or L["Show only players who still have to join."])
    if bosses then
        f.teamToggle.oxAction="Setup/bosses"
        W.bind(f.teamToggle,L["Bosses"],function() I.picking,A.offset=true,0 A.refresh() end,page.boss and c.active or c.raised,
            L["Pick a boss to see and invite its players."])
    end
    -- A boss needs room for who comes in for whom.
    ui.columns(L["Player"],L["Planned"],L["Now"],L["Status"],828,page.boss and {12,252,362,472} or {12,300,450,600})
    local shown=0
    for _,p in ipairs(list) do
        if not I.away or p.away and p.main then
            shown=shown+1
            local name=p.name
            local ask=p.away and p.state~="Invited" and not blocked and not going and function()
                ui.run(function() return I.invite({name}) end)
            end or nil
            local tip=p.away and (ask and L("Click to invite {1}.",A.shown(name)) or p.state=="Invited" and L("{1} was invited a moment ago.",A.shown(name)) or blocked)
                or p.wrong and L("{1} belongs in {2}.",A.shown(name),L.plan(p.planned)) or nil
            ui.line(W.person(name,name==A.me or p.live==A.me,p.class),p.planned and L.plan(p.planned) or ink(c.dim,"—"),
                p.group and ink(p.wrong and c.amber or c.pearl,L("Group {1}",p.group)) or ink(c.dim,p.live and not IsInRaid() and L["In your group"] or "—"),
                ink(c[tone[p.state] or "pearl"],L[p.state])..(p.change and ink(c.pearl,"  ·  "..p.change) or ""),ask,tip,nil,nil,p.key)
        end
    end
    if shown==0 then ui.blank("badge-check",L["Everyone is here"],L["No player from the roster is missing."]) end
    ui.action(1,L["Back to roster"],function() A.show("Plan") end,"chevron-left")
    local load=not going and siteRoster(ui)
    if load then ui.action(2,A.swaps.base() and L["Update roster"] or L["Load roster"],load,"refresh-cw",c.raised,
        A.swaps.base() and L["The roster changed on oxm.gg. Your groups here are not moved."] or nil) end
    local names=I.missing(page)
    local why=blocked or #names==0 and (n.missing>0 and L["Everyone who is missing was asked. Click a player to ask again."] or L["Nobody is missing."]) or nil
    if going then ui.action(5,L["Stop"],function() I.stop(L("Stopped. {1} {1|player was|players were} invited.",going.sent)) end,"x",c.raised)
    else
        ui.action(5,L["Invite missing"],not why and function()
            local shownNames={}
            for i=1,math.min(8,#names) do shownNames[i]=names[i] end
            ui.ask(L("Invite {1} {1|player|players}?",#names).."\n"..ink(c.quiet,#names>8 and L("{1} and {2} more",table.concat(shownNames,", "),#names-8) or table.concat(shownNames,", "))..(page.roster>perGroup and not IsInRaid() and "\n"..L["The group becomes a raid as soon as someone joins."] or ""),function()
                return I.invite(I.missing(page))
            end,nil,nil,nil,L["Invite"])
        end or nil,"users",why and c.raised or c.primary,why or L["Invite everyone with a seat who is not here yet."])
    end
    local sortWhy=sortBlocked or going and L["Wait until everyone is invited."] or n.wrong==0 and L["Everyone here is in the planned group."] or nil
    ui.action(4,L["Sort groups"],not sortWhy and function()
        local view,reason=I.preview()
        if not view then A.notice(reason) return end
        I.review,A.offset=view,0
        A.refresh()
    end or nil,"refresh-cw",sortWhy and c.raised or why and not going and c.primary or c.raised,sortWhy or L["Shows who would move first."])
end
