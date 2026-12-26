local _,A=...
local N=A.N
local L=A.L
local UnitGUID=A.safe.UnitGUID
local W=A.W
local c,ink=W.c,W.ink
local S={}
A.settings=S

-- The first nine bits are frozen for v1. Only emit v2 for vote-first hosts.
-- Never serialize the database, a host snapshot or a named council.
local P={}
S.profiles=P
local fields={"leadersOnly","noSelf","private","quorum","requireLead","winnerMajority",
    "requireReply","requireMSNote","blockPass","councilVoteFirst"}
local function encode(rules)
    local bits={}
    local version=rules.councilVoteFirst and 2 or 1
    for i=1,version==2 and 10 or 9 do bits[i]=rules[fields[i]] and "1" or "0" end
    local seconds=rules.councilSeconds
    return "OXR-RULES:"..version..":"..table.concat(bits)..":"..(A.validCouncilSeconds(seconds) and seconds or 0)
end
function P.code() return encode(A.db) end
function P.parse(code)
    if type(code)~="string" or #code>128 then return nil end
    local version,bits,timer=code:match("^%s*OXR%-RULES:([12]):([01]+):([0-9]+)%s*$")
    if not bits or #bits~=(version=="1" and 9 or 10) then return nil end
    local seconds=tonumber(timer)
    if tostring(seconds)~=timer or (seconds~=0 and not A.validCouncilSeconds(seconds)) then return nil end
    local rules={councilSeconds=seconds}
    for i,key in ipairs(fields) do rules[key]=bits:sub(i,i)=="1" end
    return rules
end
local function validSlot(slot) return slot==1 or slot==2 or slot==3 end
function P.get(slot)
    local slots=A.db.councilProfiles
    if not validSlot(slot) or type(slots)~="table" then return nil end
    local code=slots[slot]
    local rules=P.parse(code)
    if rules and code==encode(rules) then return code end
    return nil
end
local function characterReady()
    if A.demo then return A.db~=OXMRaidDB end
    return A.db==OXMRaidDB and A.guid and A.guid==UnitGUID("player") and A.me and A.me==A.unitName("player")
end
local stale=N"Settings changed. Review the profile again."
function P.save(slot,old,current)
    if not characterReady() or not validSlot(slot) or P.get(slot)~=old or P.code()~=current then
        return false,stale
    end
    if type(A.db.councilProfiles)~="table" then A.db.councilProfiles={} end
    A.db.councilProfiles[slot]=current
    return true,L("Profile {1} saved.",slot)
end
function P.clear(slot,old)
    if not characterReady() or not old or P.get(slot)~=old then return false,stale end
    A.db.councilProfiles[slot]=nil
    return true,L("Profile {1} cleared.",slot)
end

local function profileBlock(grouped,roster)
    if A.active or A.pending then return L["Finish the running vote or handover first."] end
    if A.checkingVote or A.recovery then return L["Finish the saved vote first."] end
    if A.loadingCouncil or A.councilWaiting or A.checkingRules() then return L["The voting rules are still loading."] end
    if A.councilReview or (A.hostRules and A.hostRules.review) then return L["Check who votes in Loot council first."] end
    if A.raidLimits then return L["Check the rules from the previous master looter in Loot council first."] end
    if A.policy then return L["A named council is in effect."] end
    if not characterReady() or grouped and (not roster or not A.liveController(A.controller)) then
        return L["The group or the master looter changed. Look again."]
    end
end
-- Retain a separate snapshot so a changed or copied preview cannot authorize
-- different rules. Membership reads live roles and GUIDs even before an event.
local snapshots=setmetatable({},{__mode="k"})
local function context()
    local grouped=not A.demo and IsInGroup()
    local roster=grouped and A.personal.membership()
    return {db=A.db,me=A.me,guid=A.guid,demo=A.demo,units=A.units,controller=A.controller,
        leader=A.leader,master=A.master,roster=roster,blocked=profileBlock(grouped,roster),
        host=not not (grouped and A.liveHost()),guest=not not (grouped and not A.host())}
end
function P.preview(code,slot)
    local rules=P.parse(code)
    if not rules then return nil,L["This is not a complete rules code. It starts with OXR-RULES."] end
    code=encode(rules)
    if slot~=nil and P.get(slot)~=code then return nil,stale end
    local before=P.code()
    local old=P.parse(before)
    local changed=old.councilSeconds~=rules.councilSeconds and 1 or 0
    local relaxed,warning
    for _,key in ipairs(fields) do
        if old[key]~=rules[key] then
            changed=changed+1
            if old[key] and key~="private" and key~="councilVoteFirst" then relaxed=true end
        end
    end
    if old.private and not rules.private then
        warning=L["The whole raid will see votes, notes and gear."]..(relaxed and " "..L["Other rules get less strict too."] or "")
    elseif relaxed then warning=L["Some rules will be less strict."]
    elseif old.councilVoteFirst and not rules.councilVoteFirst then warning=L["Vote before seeing results will turn off."]
    elseif rules.councilVoteFirst and not old.councilVoteFirst then warning=L["Players with an older addon may still see the results. Use Private votes to keep them secret."] end
    local state=context()
    local view={before=before,code=code,slot=slot,changed=changed,warning=warning,
        host=state.host,guest=state.guest,blocked=state.blocked}
    snapshots[view]={state=state,before=before,code=code,slot=slot,changed=changed,warning=warning}
    return view
end
function P.stale(view)
    local s=snapshots[view]
    if not s or view.before~=s.before or view.code~=s.code or view.slot~=s.slot
        or view.changed~=s.changed or view.warning~=s.warning or view.blocked~=s.state.blocked
        or view.host~=s.state.host or view.guest~=s.state.guest or P.code()~=s.before
        or s.slot and P.get(s.slot)~=s.code then return true end
    local live=context()
    for k,v in pairs(s.state) do if live[k]~=v then return true end end
    for k,v in pairs(live) do if s.state[k]~=v then return true end end
    return false
end
function P.apply(view)
    if P.stale(view) then return false,stale end
    local s=snapshots[view]
    if s.state.blocked then return false,s.state.blocked end
    if s.changed==0 then return false,L["These are already your rules."] end
    snapshots[view]=nil
    local rules=P.parse(s.code)
    for _,key in ipairs(fields) do A.db[key]=rules[key] or nil end
    A.db.councilSeconds=rules.councilSeconds>0 and rules.councilSeconds or nil
    if s.state.host then A.publish(true) end
    return true,s.state.host and L["The raid has the new rules."] or L["Your rules are changed."]
end

S.qualityNames={[0]=N"Poor",N"Common",N"Uncommon",N"Rare",N"Epic",N"Legendary",N"Artifact",N"Heirloom",N"Token"}
local function count(t)
    local n=0
    for _,v in pairs(t or {}) do if v then n=n+1 end end
    return n
end
-- Read the current game roles and shared rules. Never substitute this
-- character's defaults for a missing host snapshot or inspect any ballots.
-- Second result indicates a current voting snapshot even on legacy hosts.
function S.hostChecks()
    local host,r=A.controller,A.active
    if not A.liveController(host) or A.loadingCouncil or A.councilReview
        or (r and r.host~=host) or (A.hostRules and A.hostRules.review) then return end
    if host==A.me then return A.db,true end
    -- An older round without checks must not inherit a previous announcement.
    local source=r or A.hostRules
    if not source or source.review or A.unavailable(host)
        or (source.host and source.host~=host)
        or (source.hostGuid and source.hostGuid~=UnitGUID(A.units[host])) then return end
    local checks=source.awardChecks
    if type(checks)=="table" and type(checks.quorum)=="boolean"
        and type(checks.requireLead)=="boolean" and type(checks.blockPass)=="boolean" then
        return checks,true
    end
    return nil,true
end
local function councilReadiness(add,live,host)
    local checks,current=S.hostChecks()
    local r=A.active
    local remote=not host and A.hostRules
    local status,detail
    if not live or r and r.host~=A.controller then
        status,detail=N"Unknown",L["Check who is the master looter in the game."]
    elseif A.checkingRules() or A.loadingCouncil then
        status,detail=L["Loading"],L["The voting rules are on their way."]
    elseif A.councilReview or remote and remote.review then
        status,detail=L["Needs a check"],L["The master looter must check who may vote."]
    elseif not host and not current then
        status,detail=N"Waiting",L["The master looter has not shared the voting rules."]
    end
    if status then
        add(N"Who votes",status,detail,"Voters",true)
        add(N"Voters online",L["Unknown"],L["Look at Who votes first."],"Voters",true)
        return
    end
    local rules=r or remote or A.councilDefaults()
    local policy=r and r.policy or A.policy
    local stats=A.councilStats({host=A.controller,policy=policy,leadersOnly=rules.leadersOnly})
    local access=policy and L["Named council"] or rules.leadersOnly and L["Master looter and leader"] or L["Leader and assistants"]
    local voting=L(rules.private and "{1} can vote, private votes" or "{1} can vote, public votes",stats.eligible)
    add(N"Who votes",access,voting,"Voters",stats.eligible==0)
    -- This is capacity only. An offline officer's prior vote can still count.
    local requirement=not checks and L["rule unknown"] or checks.quorum and L["needed for an award"] or L["not required"]
    local majority=L("{1} are more than half, {2}",stats.needed,requirement)
    if checks and checks.winnerMajority then majority=L("The winner needs {1} of {2} votes",stats.needed,stats.eligible) end
    add(N"Voters online",L("{1} of {2} online",stats.online,stats.eligible),majority,"Voters",stats.online<stats.needed)
end
function S.readiness(others)
    local rows,db={},A.db
    local function add(label,value,detail,route,warn)
        rows[#rows+1]={label=label,value=value,detail=detail,route=route,warn=warn and true or nil}
    end
    local live=A.liveController(A.controller)
    local host=live and A.controller==A.me
    local threshold=A.lootThreshold()
    local mode=not live and N"Unknown" or A.master and L["Master loot"] or L["Group loot"]
    local offline=live and A.unavailable(A.controller)=="Offline"
    local name=not live and L["Check the loot rules in the game"] or offline and L["The master looter is offline"] or host and L["You are the master looter"] or A.controller
    local quality=S.qualityNames[threshold]
    local thresholdText=quality and W.wrap(c.quiet,L("{1} and better",ink(W.itemColor(nil,threshold),L[quality]))) or L["quality unknown"]
    add(N"Master looter",mode,name..", "..thresholdText,"Loot",not live or not threshold or offline)
    councilReadiness(add,live,host)

    local fresh=A.freshPriorities()
    add(N"Loot list",fresh and L["Up to date"] or db.loot and L["Import again"] or L["Missing"],
        fresh and L["Who wants what, council picks and reserves."] or L["Import the list for this raid."],
        fresh and "Priorities" or "Import",host and not fresh)
    local queue=A.queueMode()
    local filters,ids=count(db.filters),count(db.skipItems)
    local paused=filters>0 and not fresh
    local info=L("{1} {1|kind|kinds} and {2} {2|item|items} skipped",filters,ids)
    if paused then info=L("{1} {1|kind|kinds} and {2} {2|item|items} skipped, kinds only with a current loot list",filters,ids) end
    add(N"Loot queue",queue=="auto" and L["Automatic"] or queue=="ask" and L["Ask"] or L["Off"],
        info,"Filters",host and A.master and (paused or queue=="off"))
    local pickup,why,blocked=L["Off"],L["Grey and white loot stays on the corpse."]
    if A.pausePickup then
        pickup,why=L["Paused"],L["The next corpse is left alone."]
    elseif db.junk then
        if IsInGroup() and not host then pickup,why=N"Master looter only",L["Only the master looter picks up in a raid."]
        elseif IsInGroup() and not fresh then pickup,why,blocked=N"Waiting",L["Import the loot list for this raid first."],true
        elseif not threshold or threshold==0 then pickup,why,blocked=N"Waiting",L["Check the loot quality in the game."],true
        else pickup,why=N"Ready",L["Grey and white loot nobody wants."] end
    end
    add(N"Junk loot",pickup,why,"Personal",blocked)
    add(N"Other loot addons",not others and L["None"] or others=="Unknown" and L["Unknown"] or others,
        others and others~="Unknown" and L["Only one addon should hand out loot."] or not others and L["No other addon hands out loot."] or L["Check your other loot addons in the game."],
        nil,others)
    -- Trades lists bag GUIDs only. Loot also includes direct awards awaiting verification.
    local held,verify=0,0
    for _,d in pairs(db.held or {}) do
        held=held+1
        if d.source~="Bag" or not d.guid then verify=verify+1 end
    end
    add(N"Items to hand over",L("{1} waiting",held),verify>0 and L["Some are not confirmed yet. Open Loot."]
        or held>0 and L["Trade them to the winners."] or L["Nothing is waiting."],
        verify>0 and "Loot" or "Trades",held>0)

    if not A.demo and A.planProgress() then
        add(N"Assignments",L["Loading"],L["They are on their way from the raid leader."],"Plan",true)
    elseif A.shared and not A.demo then
        local synced,total=0,0
        for n in pairs(A.units) do
            total=total+1
            if A.acks and A.acks[n] then synced=synced+1 end
        end
        local reviewed,eligible=A.planReviewCounts()
        add(N"Assignments",L("{1} of {2} have them",synced,total),
            L("{1} of {2} players looked at them.",reviewed,eligible),"Plan",synced<total)
    elseif A.received and not A.demo then
        local state=A.planReviewState()
        add(N"Assignments",state=="reviewed" and L["Read"] or state=="sending" and L["Sending..."] or L["Received"],
            state=="reviewed" and L["The raid leader knows you have read them."]
            or state=="sending" and L["Telling the raid leader."] or L["Look at your assignments."],"Plan")
    elseif db.plan then
        add(N"Assignments",L["Only you"],L["Not shared with the raid yet."],"Plan")
    else
        add(N"Assignments",L["Missing"],L["Import them or ask the raid leader."],"Plan",true)
    end
    return rows
end

-- A remote snapshot can replace the whole round on every ballot.
-- Keep only the inputs to the locked controls, never the ballot data.
local function lockedRound()
    if A.pending or A.councilReview or A.loadingCouncil or A.raidLimits or A.demo
        or (A.hostRules and A.hostRules.review) then return end
    return A.active
end
local function checkKey()
    local checks,current=S.hostChecks()
    if not current then return -1 end
    if not checks then return nil end
    -- Distinguish an older host from one explicitly advertising all checks off.
    local extended=checks==A.db or checks.winnerMajority~=nil
    return A.awardCheckMask(checks)+(extended and 8*(1+A.decisionCheckMask(checks)) or 0)
end
function S.rememberRound(f,host)
    local r=lockedRound()
    f.lockedRules=r and {id=r.id,hostGuid=r.hostGuid,host=host,controller=A.controller,
        leader=A.leader,master=A.master,private=r.private,noSelf=r.noSelf,leadersOnly=r.leadersOnly,
        councilVoteFirst=r.councilVoteFirst,voteFirst=A.db.voteFirst,
        checks=checkKey(),policy=A.policy,paused=A.pausePickup,stale=A.db.stale,junk=A.db.junk,
        ready=A.sweepImport==A.db.loot,threshold=A.lootThreshold(),alerts=A.db.tradeAlerts}
end
function S.unchangedRound(f)
    local r,s=lockedRound(),f.lockedRules
    if not (r and s and s.id==r.id and s.hostGuid==r.hostGuid and s.controller==A.controller
        and s.leader==A.leader and s.master==A.master and s.private==r.private and s.noSelf==r.noSelf
        and s.councilVoteFirst==r.councilVoteFirst and s.voteFirst==A.db.voteFirst
        and s.leadersOnly==r.leadersOnly and s.paused==A.pausePickup and s.stale==A.db.stale
        and s.junk==A.db.junk and s.alerts==A.db.tradeAlerts and s.ready==(A.sweepImport==A.db.loot)
        and s.threshold==A.lootThreshold() and s.host==A.liveHost() and s.checks==checkKey()) then return false end
    if s.policy==A.policy then return true end
    if not (s.policy and A.policy and #s.policy.voters==#A.policy.voters) then return false end
    for i,name in ipairs(A.policy.voters) do
        if s.policy.voters[i]~=name then return false end
    end
    return true
end

-- The two end caps and thumb use the same alpha mask as the map.
-- Texture positions are local to the row, so no UI scale math is needed.
local function disc(b,x,y,size,layer)
    local t=b:CreateTexture(nil,layer)
    t:SetTexture(W.prefix.."zone-circle.tga")
    W.position(t,x,y,size,size)
    return t
end
local function makeTrack(b,x,y,w,h)
    b.track=CreateFrame("Frame",nil,b)
    W.position(b.track,x,y,w,h)
    b.stem=W.rect(b.track,h/2,0,w-h,h,c.line)
    b.left=disc(b.track,0,0,h,"ARTWORK")
    b.right=disc(b.track,w-h,0,h,"ARTWORK")
    b.thumb=disc(b.track,2,2,h-4,"OVERLAY")
    b.thumb.oxThumb=true
end
local function tint(t,color)
    if t.swatch==color then return end
    t.swatch=color
    t:SetVertexColor(tonumber(color:sub(1,2),16)/255,tonumber(color:sub(3,4),16)/255,tonumber(color:sub(5),16)/255,1)
end
-- Require one whole item. Never take the first ID out of a list or chat log.
function A.itemInput(value)
    if not value or #value>512 or value:find("[\r\n]") then return end
    local s=value:match("^%s*(.-)%s*$")
    local id=s:match("^#?(%d+)$")
    if not id then
        s=s:match("^|c%x%x%x%x%x%x%x%x(|H.+|h)|r$") or s
        local payload=s:match("^|H(item:[^|]+)|h%[[^|]+%]|h$") or s
        id=payload:match("^item:(%d+)$") or payload:match("^item:(%d+):[%d:%-]*$")
    end
    local n=tonumber(id)
    if n and n>0 and n<=99999999 then return n end
end
-- Lower rows on the page with the most settings, so it stays above the footer.
local low=42
-- One settings page. The section list stays on the left, every setting of the
-- open section is visible on the right. Rows are kept per setting, so a changed
-- value never moves or rebuilds anything.
local paneX,paneW=230,598
local sections={
    {"council",N"Loot council"},{"awards",N"Awards"},{"queue",N"Loot queue",N"Filters"},{"junk",N"Junk loot"},
    {"chat",N"Chat"},{"display",N"Notices & display"},{"site",N"oxm.gg"},
    {"profiles",N"Council profiles",N"Profiles"},{"raid",N"Addon check",N"Readiness"},
}
-- Numbers are the pages of older versions. Other screens and macros still use them.
local pages={"council","junk","council","chat","awards"}
local tabSection={}
for _,s in ipairs(sections) do
    pages[s[1]]=s[1]
    if s[3] then tabSection[s[3]]=s[1] end
end
local function create(f)
    local p=CreateFrame("Frame",nil,f)
    f.options=p
    W.position(p,22,128,828,486)
    p.rows,p.groups,p.nav={},{},{}
    W.rect(p,paneX-16,0,1,480,c.line)
    for i,s in ipairs(sections) do
        local b=W.button(p,0,(i-1)*36,202,34,"",nil,"LEFT",15)
        W.position(b.txt,12,0,130,34)
        b.note=W.label(b,142,0,50,34,12,"RIGHT","title")
        b.oxAction="options/section/"..s[1]
        W.bind(b,L[s[2]],function()
            if s[3] then A.show(s[3]) else A.show("Settings",s[1]) end
        end,c.base)
        p.nav[i]=b
    end
    return p
end
function S.openPage(f,page)
    local p=f.options or create(f)
    p.section=pages[page] or "council"
    p.myChecks=nil
end
function S.begin(f,tab)
    local p=f.options or create(f)
    f.navBound=true
    p.open=tabSection[tab] or p.section or "council"
    p.flow=0
    for _,g in pairs(p.groups) do g.bound=nil end
    for _,b in pairs(p.rows) do b.used=nil end
    for i,s in ipairs(sections) do
        local b,on=p.nav[i],s[1]==p.open
        W.tint(b,on and c.raised or c.base)
        W.text(b.txt,ink(on and c.pearl or c.quiet,L[s[2]]))
        W.text(b.note,s[1]=="council" and A.rail.reviewPending() and ink(c.amber,L["Check"]) or "")
    end
    if p.skipField then p.skipField.bound=nil end
    p:Show()
    return p
end
function S.finish(p)
    for _,g in pairs(p.groups) do g:SetShown(g.bound or false) end
    for _,b in pairs(p.rows) do if not b.used then b:Hide() end end
    if p.skipField then p.skipField:SetShown(p.skipField.bound or false) end
end
-- A quiet heading. The right side says in plain words who the settings are for.
function S.group(p,key,title,scope,button)
    local g=p.groups[key]
    if not g then
        g=CreateFrame("Frame",nil,p)
        p.groups[key]=g
        g.title=W.label(g,12,0,300,26,13,"LEFT","title")
        g.scope=W.label(g,300,0,paneW-300,26,13,"RIGHT")
        W.rect(g,0,27,paneW,1,c.line)
    end
    g.bound=true
    if p.flow>0 then p.flow=p.flow+8 end
    W.position(g,paneX,p.flow,paneW,28)
    W.text(g.title,ink(c.dim,L[title]))
    W.text(g.scope,ink(c.quiet,L[scope or ""]))
    if button then
        if not g.button then g.button=W.button(g,paneW-132,0,132,24,"",nil,nil,13) end
        g.button.oxAction=button.key
        W.bind(g.button,button.label,button.fn,c.raised,button.tip)
    elseif g.button then g.button:Hide() end
    W.position(g.scope,200,0,paneW-212-(button and 132 or 0),26)
    p.flow=p.flow+30
end
local function paintSwitch(b,on,fn)
    b.oxSwitch=on and "on" or "off"
    local color=on and (fn and c.accent or "92683e") or (fn and "5c544c" or c.line)
    W.paint(b.stem,color)
    tint(b.left,color)
    tint(b.right,color)
    tint(b.thumb,fn and "ffffff" or "a3a9b2")
    local size=b.track.ph-4
    W.position(b.thumb,on and b.track.pw-size-2 or 2,2,size,size)
end
-- o.on: switch. o.choices: buttons beside each other. Otherwise a value, and a
-- chevron when the row leads somewhere. A row that cannot be used says why.
function S.row(p,o)
    local b=p.rows[o.id or o.key]
    local h=o.h or 46
    if not b then
        b=W.button(p,paneX,p.flow,paneW,h,"",nil,"LEFT",15)
        p.rows[o.id or o.key]=b
        W.typeface(b.txt,15,"title")
        b.value=W.label(b,0,0,10,h,14,"RIGHT")
        b.help=W.label(b,12,0,10,20,13)
        b.line=W.rect(b,0,h-1,paneW,1,c.line,.6)
    end
    b.used=true
    W.position(b,paneX,p.flow,paneW,h)
    W.position(b.bg,0,0,paneW,h-1)
    W.position(b.line,0,h-1,paneW,1)
    p.flow=p.flow+h
    b.oxAction="options/"..o.key
    W.bind(b,L[o.title],o.fn or nil,c.base,o.tip and L[o.tip])
    local right=16
    if o.on~=nil then
        if not b.track then makeTrack(b,paneW-56,(h-24)/2,44,24) end
        W.position(b.track,paneW-56,math.floor((h-24)/2),44,24)
        b.track:Show()
        paintSwitch(b,o.on,o.fn)
        right=72
    else
        b.oxSwitch=nil
        if b.track then b.track:Hide() end
    end
    if o.choices then
        b.choice=b.choice or {}
        local w=o.choiceWidth or 58
        right=#o.choices*(w+4)+16
        for i,opt in ipairs(o.choices) do
            local button=b.choice[i]
            if not button then
                button=W.button(b,0,0,w,30,"",nil,nil,13)
                b.choice[i]=button
            end
            W.position(button,paneW-12-(#o.choices-i+1)*(w+4)+4,8,w,30)
            local picked=opt[1]==o.pick
            button.oxAction=o.choiceKey..opt[1]
            W.bind(button,picked and ink(c.amber,L[opt[2]]) or L[opt[2]],o.choose and function() if not picked then o.choose(opt[1]) end end or nil,
                picked and c.active or c.raised,opt[3] and L[opt[3]])
        end
    end
    local link=o.fn and o.on==nil
    if link and not b.arrow then b.arrow=W.glyph(b,paneW-28,0,16,"chevron-right") end
    if b.arrow then
        b.arrow:SetShown(link or false)
        W.position(b.arrow,paneW-28,math.floor((h-16)/2),16,16)
    end
    if link then right=36 end
    local w=o.value and (o.valueWidth or 180) or 0
    b.value:SetShown(o.value~=nil)
    if o.value then
        W.position(b.value,paneW-right-w,0,w,h-1)
        W.text(b.value,o.value)
        right=right+w+8
    end
    W.position(b.txt,12,math.floor((h-40)/2),paneW-12-right,21)
    W.position(b.help,12,math.floor((h-40)/2)+20,paneW-12-right,19)
    W.text(b.help,ink(c.quiet,L[o.help or ""]))
    return b
end
function S.shortcut(b,key,label,on,fn,tip)
    b.oxAction="options/"..key
    W.bind(b,label,fn,c.raised,tip)
    local x=math.max(102,b.pw-42)
    if not b.track then makeTrack(b,x,5,34,18) end
    b.track:Show()
    W.position(b.txt,3,0,x-6,28)
    paintSwitch(b,on,fn)
end
-- The window never grows past the screen, whatever is chosen here.
function S.applyScale()
    local shell=OXMRaidWindow
    if not shell or not shell.SetScale or not UIParent or not UIParent.GetWidth then return end
    local fit=math.min((UIParent:GetWidth()-12)/W.width,(UIParent:GetHeight()-12)/W.height)
    if fit>0 then shell:SetScale(math.min(fit,(A.db and A.db.windowScale or 100)/100)) end
end

local raidScope,ownScope=N"Applies to the whole raid",N"Only you"
local show={}
-- ui carries the window's own helpers: header, ask, run, action, person, quality, addons.
local function state(f,ui)
    local db,r=A.db,A.active
    local host=A.liveHost()
    local remote=not host and A.hostRules
    local v={f=f,ui=ui,db=db,r=r,host=host,remote=remote,p=(host or remote or r) and A.policy,
        review=A.councilReview or (remote and remote.review),checking=A.checkingRules(),
        limits=host and A.raidLimits,effective=A.councilDefaults(),locked=r or A.pending,
        guest=not host and not A.demo and IsInGroup()}
    v.rules=r or v.p or remote or v.effective
    v.shared=r or remote or v.effective
    v.checks,v.current=S.hostChecks()
    v.waiting=v.guest and not v.current
    v.councilVoteFirst=not v.waiting and v.shared.councilVoteFirst==true
    v.master=A.controller and ui.person(A.controller) or L["the master looter"]
    return v
end
local function subtitle(v,section)
    local review=v.checking and L["Checking with the previous master looter who may vote."]
        or v.review and (v.host and L["The voting rules need a look. Open Who votes below, or import the council again."] or L["Waiting for the master looter to check the voting rules."])
    local own=section=="junk" or section=="display" or section=="site"
    if A.demo then
        return v.locked and not own and L["A practice vote is running. Finish it to change the voting rules."] or L["Practice. Your changes are dropped when you leave it."]
    elseif own or section=="chat" then return L["Changes are saved right away."]
    elseif review then return review
    elseif v.locked then return L["A vote or handover is running. The raid's rules can be changed when it is done."]
    elseif v.limits then return L["Some stricter rules came from the previous master looter. Your own settings are unchanged."]
    elseif v.waiting then return L["Waiting for the master looter's rules."]
    elseif v.guest then return L["The master looter sets the raid's rules. Yours count when you hand out the loot."]
    elseif v.host then return L["The raid sees these rules. Only you can change them."] end
    return L["These rules count when you hand out the loot."]
end
-- The raid's rules can only be changed by the master looter, between two votes.
local function ruleToggle(v,p,field)
    local db,host,limits,policy=v.db,v.host,v.limits,v.p
    local display=field=="councilVoteFirst"
    local function displayBlocked()
        return A.checkingVote or A.recovery or (A.hostRules and A.hostRules.review)
    end
    if v.review or v.locked or A.loadingCouncil or (policy and field~="private" and not display)
        or not host or (display and displayBlocked()) then return end
    local before=db[field]
    return function()
        local function current()
            return not (A.loadingCouncil or A.councilReview or A.active or A.pending)
                and A.policy==policy and A.db==db and A.liveHost() and A.raidLimits==limits
                and A.rail.tab=="Settings" and p.open=="council" and db[field]==before
                and not (display and displayBlocked())
        end
        if not current() then A.notice(L["The master looter or the vote changed. Look again."]) return end
        if limits and limits[field] then
            local message=field=="private" and L["Show votes, notes and gear to the whole raid?"]
                or field=="leadersOnly" and L["Let assistants vote?"] or L["Let council members vote for themselves?"]
            v.ui.ask(message.."\n"..L["This lifts the previous master looter's stricter rule for the next votes."],function()
                if not current() or not limits[field] then A.notice(L["The master looter or the vote changed. Look again."]) return end
                limits[field]=nil
                if not next(limits) then A.raidLimits=nil end
                A.recovery,A.checkingVote=nil,nil
                A.publish()
            end)
            return
        end
        if display then
            db[field]=not before or nil
        else
            A.recovery,A.checkingVote=nil,nil
            db[field]=not before
        end
        A.publish()
    end
end
local function locked(v,own)
    if v.review then return L["The voting rules need a check first."] end
    if v.guest then return L["Only the master looter can change this."] end
    if v.locked then return L["Finish the running vote or handover first."] end
    if v.p and own then return L["Your named council on oxm.gg sets this."] end
end
local durations={{0,N"Off"},{30,N"30 sec"},{60,N"60 sec"},{90,N"90 sec"},{120,N"2 min"}}
local function timerRow(p,v)
    local seconds=A.validCouncilSeconds(A.db.councilSeconds) and A.db.councilSeconds or 0
    S.row(p,{key="councilTimer",title=L["Vote timer"],help=v.guest and L["For votes you start"] or L["Only a clock, nobody is skipped"],
        tip=L["Starts with each new vote. At zero, answers and voting stay open and nothing is awarded."],
        choices=durations,choiceKey="options/councilTimer/",pick=seconds,choiceWidth=60,choose=function(n)
            local value=n>0 and n or nil
            if A.db.councilSeconds==value then return end
            A.db.councilSeconds=value
            A.refresh()
        end})
end
function show.council(p,v)
    local db,ui,r=v.db,v.ui,v.r
    local host,remote,policy,review,limits,rules=v.host,v.remote,v.p,v.review,v.limits,v.rules
    if v.guest and not v.checks and not review then
        S.group(p,"vote",L["Voting"],raidScope,{key="options/requestRules",label=L["Ask again"],fn=A.request,tip=L["Ask the master looter for the current rules."]})
    else S.group(p,"vote",L["Voting"],raidScope) end
    S.row(p,{key="lootMaster",title=L["Master looter"],help=(A.master and L["Master loot"] or L["Group loot"])..", "..W.wrap(c.quiet,L("{1} and better",ui.quality(A.lootThreshold()))),
        value=A.controller and ui.person(A.controller) or ink(c.dim,L["Nobody yet"]),valueWidth=230})
    if v.waiting and not review then
        for _,row in ipairs({{"assistants",L["Assistants can vote"]},{"self",L["Voting for yourself"]},{"private",L["Private votes"]},{"councilVoteFirst",L["Vote before seeing results"]}}) do
            S.row(p,{key=row[1],title=row[2],help=L["Waiting for the master looter"],value=ink(c.dim,L["Unknown"]),tip=L["The master looter may be offline or use an older addon."]})
        end
    else
        if review then
            local reset=host and not v.checking and function()
                local e=v.effective
                ui.ask(L["Go back to your own voting rules, without the named council?"].."\n"..(e.leadersOnly and L["Master looter and raid leader vote."] or L["Assistants can vote."]).."    "..(e.noSelf and L["Nobody votes for themselves."] or L["Voting for yourself is allowed."]).."\n"..(e.private and L["Only the master looter sees votes, notes and gear."] or L["The raid sees votes, notes and gear."]),function()
                    if A.councilReview~=review or A.db~=db then A.notice(L["Check the voting rules again."]) return end
                    local _,msg=A.setCouncil(nil)
                    A.notice(msg)
                end)
            end
            S.row(p,{key="review",title=L["Who votes"],help=v.checking and L["Checking with the previous master looter"] or reset and L["Click to use your own rules again"] or L["Waiting for the master looter"],
                value=ink(c.amber,v.checking and L["Checking"] or L["Needs a check"]),fn=reset or nil})
        elseif policy then
            local reset=host and not r and not A.pending and function()
                ui.ask(L["Remove the named council and use your own voting rules from the next vote?"],function()
                    if A.policy~=policy then A.notice(L["The council changed. Look again."]) return end
                    local _,msg=A.setCouncil(nil)
                    A.notice(msg)
                end)
            end
            S.row(p,{key="restore",title=L["Who votes"],help=reset and L["Click to remove the list and use your own rules"] or L["The master looter uses a list from oxm.gg"],
                value=L("Named council, {1} {1|player|players}",#policy.voters),valueWidth=230,fn=reset or nil,tip=not reset and locked(v) or nil})
        else
            S.row(p,{key="assistants",title=L["Assistants can vote"],help=limits and limits.leadersOnly and L["Off since the previous master looter"]
                or rules.leadersOnly and L["Only the master looter and raid leader vote"] or L["Raid leader, master looter and assistants vote"],
                on=not rules.leadersOnly,fn=ruleToggle(v,p,"leadersOnly"),tip=locked(v)})
        end
        S.row(p,{key="self",title=L["Voting for yourself"],help=not policy and limits and limits.noSelf and L["Off since the previous master looter"]
            or rules.noSelf and L["Council members must pick someone else"] or L["Council members can pick themselves"],
            on=not rules.noSelf,fn=ruleToggle(v,p,"noSelf"),tip=locked(v,true)})
        local restricted=v.shared.private
        S.row(p,{key="private",title=L["Private votes"],help=limits and limits.private and L["On since the previous master looter"]
            or restricted and L["Only the master looter sees votes, notes and gear"] or L["The whole raid sees votes, notes and gear"],
            on=not not restricted,fn=ruleToggle(v,p,"private"),tip=locked(v) or L["Answers and rolls stay visible to everyone."]})
        S.row(p,{key="councilVoteFirst",title=L["Vote before seeing results"],help=L["Totals stay hidden until a council member has voted"],
            on=v.councilVoteFirst,fn=ruleToggle(v,p,"councilVoteFirst"),
            tip=locked(v) or L["Passing on the vote keeps the totals hidden. Players with an older addon may still see them. Use Private votes to keep them secret."]})
    end
    if not v.guest then timerRow(p,v) end
    local stats=v.current and A.councilStats({host=A.controller,policy=(r or {policy=A.policy}).policy,leadersOnly=(r or remote or v.effective).leadersOnly})
    S.row(p,{key="voters",title=L["Who can vote now"],help=L["Raid roles, who is online, start or stop the timer"],
        value=stats and (L("{1} of {2} online",stats.online,stats.eligible)) or ink(c.dim,L["Unknown"]),fn=S.openVoters})
    S.group(p,"voteOwn",L["Your view"],ownScope,db.plusOne and not A.demo and {key="options/plusReset",label=L["Reset +1"],tip=L["Start the count of main spec items again."],fn=function()
        ui.ask(L["Start the count of main spec items at zero? The history stays as it is."],function() A.plus.reset() return true,L["The count starts at zero."] end)
    end} or nil)
    S.row(p,{key="voteFirst",title=L["Hide results until I voted"],help=v.councilVoteFirst and L["The raid already does this for everyone"] or L["Also when the raid shows them right away"],
        on=not not db.voteFirst,fn=function()
            db.voteFirst=not db.voteFirst or nil
            A.refresh()
        end,tip=L["Passing on the vote keeps the totals hidden. The master looter can still check them before an award."]})
    S.row(p,{key="plusOne",title=L["Count main spec wins (+1)"],help=L["For you as master looter, per raid"],
        tip=L["Shows +1, +2 next to a player for main spec and best in slot items won in this raid. Break ties puts the player with fewer wins first when a roll is tied."],
        choices={{"off",L["Off"]},{"show",L["Show"]},{"ties",L["Break ties"]}},choiceKey="options/plusOne/",choiceWidth=84,pick=db.plusOne or "off",choose=function(mode)
            A.plus.set(mode)
            A.refresh()
        end})
    if v.guest then timerRow(p,v) end
end
local checks={
    {"quorum",N"Enough votes",N"More than half of the council has voted for someone",
        N"With four council members, three must vote for a player. Passing and being offline do not count as votes."},
    {"requireLead",N"A clear winner",N"Only the player with the most votes can get the item",
        N"No votes, a tie or a player behind the leader cannot get the item. A roll alone does not break a tie."},
    {"winnerMajority",N"More than half for the winner",N"Over half of the council voted for this player",
        N"With four council members, three must pick the same player. Offline members still count."},
    {"requireReply",N"The player has answered",N"Main spec, off spec, best in slot or pass",
        N"Also for council picks from oxm.gg."},
    {"requireMSNote",N"A note for main spec",N"Main spec answers need a short note",
        N"Choosing another award reason does not skip this."},
    {"blockPass",N"Nothing after a pass",N"Players who passed cannot get the item",
        N"Also for guild bank and disenchant. The player can answer again."},
}
function show.awards(p,v)
    local db,host=v.db,v.host
    local mine=v.guest and p.myChecks
    local watching=v.guest and not mine
    S.group(p,"checks",L["An item can only be awarded with"],watching and raidScope or v.guest and L["Only you, for your own raids"] or raidScope,v.guest and {
        key=mine and "options/hostChecks" or "options/myChecks",label=mine and L["The raid's rules"] or L["My own rules"],
        tip=mine and L["See what the master looter of this raid asks for."] or L["See and change what you ask for when you hand out the loot."],
        fn=function() p.myChecks=not mine A.refresh() end})
    for _,check in ipairs(checks) do
        local key=check[1]
        if watching then
            local on=v.checks and v.checks[key]
            local known=v.checks and on~=nil
            local shown
            if known then shown=on==true end
            S.row(p,{key=key,title=check[2],help=check[3],
                on=shown,value=not known and ink(c.dim,L["Unknown"]) or nil,
                tip=known and L["Only the master looter can change this."] or L["The master looter may be offline or use an older addon."]})
        else
            S.row(p,{key=host and key or "local/"..key,id=key,title=check[2],help=check[3],on=not not db[key],fn=not v.locked and function()
                if A.db~=db or A.active or A.pending then A.notice(L["Finish the running vote first."]) return end
                if host~=A.liveHost() or p.open~="awards" or (v.guest and not p.myChecks) then A.refresh() return end
                db[key]=not db[key] or nil
                if host and not A.demo then A.publish(true) end
                A.refresh()
            end or nil,tip=v.locked and L["Finish the running vote or handover first."] or check[4]})
        end
    end
    S.group(p,"awardsOwn",L["Your lists"],ownScope)
    v.ui.picks(p,db)
    local bank,de=#A.handoffChoices("Bank"),#A.handoffChoices("DE")
    local blocked=v.guest and L["Only the master looter uses these lists."]
    S.row(p,{key="handoffs",title=L["Guild bank and disenchant"],help=L["Who gets items nobody needs"],value=ink(c.quiet,L("{1} bank, {2} disenchant",bank,de)),
        fn=not blocked and function() S.openHandoffs() end or nil,tip=blocked})
    S.row(p,{key="routes",title=L["Item routes"],help=L["Where an item goes when nobody wants it"],value=ink(c.quiet,L("{1} items",#A.routeRows())),
        fn=not blocked and function() S.openHandoffs(nil,nil,nil,"Routes") end or nil,tip=blocked})
end
function show.junk(p,v)
    local db,ui=v.db,v.ui
    local pickup=not db.junk and "" or A.pausePickup and L["Paused"] or not IsInGroup() and N"Ready"
        or not v.host and N"Master looter only" or (not db.loot or db.stale or A.sweepImport~=db.loot) and L["Import the loot list first"] or N"Ready"
    S.group(p,"junk",L["Grey and white loot"],ownScope)
    S.row(p,{key="junk",title=L["Pick up junk loot"],help=W.wrap(c.quiet,L("{1} and {2}, when nobody wants it",ui.quality(0),ui.quality(1))),
        value=pickup~="" and ink(pickup=="Ready" and c.mint or c.amber,L[pickup]) or nil,on=not not db.junk,fn=S.toggleJunk,
        tip=L["Starts with the next corpse. In a raid only the master looter picks up, and only with a current loot list."]})
    S.row(p,{key="pause",title=L["Skip the next corpse"],help=L["Nothing is picked up from it, then it goes on as before"],on=not not A.pausePickup,fn=function()
        A.pausePickup=not A.pausePickup
        A.notice(A.pausePickup and L["The next corpse is left alone. The game's own auto loot still works."] or L["Pick up goes on."])
        A.refresh()
    end})
    S.row(p,{key="pickupLog",title=L["Loot check"],help=L["What was picked up or skipped, and why"],fn=function() A.show("AutoLoot") end})
end
function show.chat(p,v)
    local ui,db=v.ui,v.db
    local on,ch,status,key=A.announcementState()
    local target=({RAID={L["Every confirmed winner goes to raid chat"],L["Post confirmed winners in raid chat?"]},
        PARTY={L["Every confirmed winner goes to party chat"],L["Post confirmed winners in party chat?"]},
        INSTANCE_CHAT={L["Every confirmed winner goes to instance chat"],L["Post confirmed winners in instance chat?"]}})[ch]
    local hint=A.demo and L["Not available in practice."] or not IsInGroup() and L["Join a raid or party first."]
        or not A.liveHost() and L["Only the master looter can post winners."] or not target and L["Wait for the raid to load."]
        or not key and status
    S.group(p,"chat",L["Group chat"],raidScope)
    S.row(p,{key=on and "stopPosting" or "startPosting",id="posting",title=L["Post winners in chat"],
        help=hint or status and ink(c.amber,status) or L[target[1]],on=on and true or false,tip=hint or L["The raid reads: OXM Raid - Mira Stone received item #18832."].."\n"..L["No votes, notes or reasons, and nothing about guild bank or disenchant. Turns itself off when the raid, the master looter or your interface changes."],
        fn=not hint and key and function()
            if on then ui.run(function() return A.setAnnouncements(key,false) end) return end
            ui.ask(L[target[2]].."\n"..L["Everyone in the group sees the player and the item, also without OXM. It stops when the master looter or the raid changes."],
                function() return A.setAnnouncements(key,true) end)
        end or nil})
    S.row(p,{key="sharedAwards",title=L["Award list for the raid"],help=L["Players with OXM see the last 40 winners"],
        value=ink(A.raidAwards and c.mint or c.quiet,A.raidAwards and L["Shared"] or L["Not shared"]),fn=function() A.show("History","raidAwards") end})
    S.row(p,{key="chatLanguage",title=L["Chat in your language"],help=L["Whispers and group messages from OXM. English when off"],on=not not db.chatLocal,fn=function()
        db.chatLocal=not db.chatLocal or nil
        A.refresh()
    end,tip=L["Off is best for a raid with several languages."]})
    S.group(p,"whisper",L["Whispers"],raidScope)
    S.row(p,{key="whispers",title=L["Answers by whisper"],help=L["For players without OXM. Turn it on for each item in Loot"],value=ink(c.quiet,A.active and A.active.invite and L["On for this item"] or L["Off"]),
        fn=function() A.show("Loot") end,tip=L["Open an item in Loot and choose Whisper replies."]})
    S.row(p,{key="whisperAnswers",title=L["Answer !sr and !help"],help=L["Players see their own reserves and wishes, nothing else"],on=not not db.whisperAnswers,fn=function()
        db.whisperAnswers=not db.whisperAnswers or nil
        A.refresh()
    end,tip=L["For players without OXM. Works while you are the master looter. Council picks are never told. Nobody gets an answer more than once in 20 seconds."]})
    S.row(p,{key="inviteWord",title=L["Invite by whisper"],help=L["Only players with a seat on the roster"],
        tip=L["Whoever whispers you this word is invited while you may invite players."],
        choices=A.invites.words,choiceKey="options/inviteWord/",choiceWidth=60,pick=db.inviteWord or "off",choose=function(word)
            db.inviteWord=word~="off" and word or nil
            A.refresh()
        end})
end
local sizes={{80,"80%"},{90,"90%"},{100,"100%"},{110,"110%"},{120,"120%"}}
function show.display(p,v)
    local db=v.db
    S.group(p,"display",L["On your screen"],ownScope)
    if A.lootCard then
        local on=A.lootCard.enabled and A.lootCard.enabled()
        if on==nil then on=db.lootCard~=false end
        S.row(p,{h=low,key="lootCard",title=L["Loot card"],help=L["A small card to answer when an item drops"],on=not not on,fn=function()
            if A.lootCard.setEnabled then A.lootCard.setEnabled(not on) else db.lootCard=not on end
            A.refresh()
        end})
    end
    S.row(p,{h=low,key="tooltip",title=L["Loot list in item tooltips"],help=L["Who wants the item, below its normal tooltip"],on=db.tooltip~=false,fn=function()
        if db.tooltip==false then db.tooltip=nil else db.tooltip=false end
        A.refresh()
    end})
    if A.minimap and A.minimap.setHidden then
        local hidden=A.minimap.hidden()
        S.row(p,{h=low,key="minimap",title=L["Minimap button"],help=L["Opens this window"],on=not hidden,fn=function()
            A.minimap.setHidden(not hidden)
            A.refresh()
        end})
    end
    S.row(p,{h=low,key="windowScale",title=L["Window size"],help=L["Never larger than your screen"],choices=sizes,choiceKey="options/windowScale/",choiceWidth=52,
        pick=db.windowScale or 100,choose=function(n)
            db.windowScale=n~=100 and n or nil
            S.applyScale()
            A.refresh()
        end})
    local G=A.locale
    local reload=G.waiting() and (C_UI and C_UI.Reload or ReloadUI)
    S.group(p,"language",L["Language"],ownScope,reload and {key="options/reload",label=L["Reload now"],fn=function() reload() end,tip=L["Same as /reload."]} or nil)
    local lines={{{"game",L["Game"],L["The language of your game."]}},{},{}}
    for i,row in ipairs(G.list) do table.insert(lines[math.floor(i/4)+1],{row[1],row[2]}) end
    for i,choices in ipairs(lines) do
        S.row(p,{h=low,key="language"..i,title=i==1 and L["Language"] or "",help=i==1 and (G.waiting() and ink(c.amber,L["Type /reload to use it"]) or L["Only the texts of OXM Raid"]) or "",
            choices=choices,choiceKey="options/language/",choiceWidth=104,pick=G.choice() or "game",choose=function(name)
                G.choose(name~="game" and name or nil)
                A.refresh()
            end})
    end
    S.group(p,"reminders",L["Reminders"],ownScope)
    S.row(p,{h=low,key="trade",title=L["Trade time is running out"],help=A.demo and L["Not available in practice"] or L["A message 30, 10 and 1 minute before the end"],
        on=not not db.tradeAlerts,fn=not A.demo and S.toggleAlerts or nil})
    S.row(p,{h=low,key="deliveries",title=L["Items to trade"],help=L["Everything still in your bags for someone else"],fn=function() A.show("Trades") end})
end
local function ago(seconds)
    return A.tonight.ago(seconds)
end
-- The item data part is an addon of its own. It may be missing or switched off.
local function itemData(p)
    local api=type(OXMRaidData)=="table" and OXMRaidData
    local s=api and api.status and api.status()
    local ready=s and s.ready and api.setScan and api.setCollect
    local on=ready and s.scan and s.collect and true or false
    local info=C_AddOns and C_AddOns.GetAddOnInfo or GetAddOnInfo
    local name,_,_,_,reason
    if info then name,_,_,_,reason=info("OXMRaid_Data") end
    local installed=name~=nil and reason~="MISSING"
    S.row(p,{key="itemData",title=L["Help keep item data up to date"],on=on,
        help=ready and (s.full and ink(c.amber,L["Full. Open the OXM Sync app, then type /reload"]) or L["Reads items, vendors, quests and loot sources. Never names or chat"])
            or ink(c.amber,installed and L["Turn on “OXM Raid: item data” in the AddOns list, then /reload"] or L["Install OXM Raid again to get the item data part"]),
        fn=ready and function()
            api.setCollect(not on)
            api.setScan(not on)
            A.refresh()
        end or nil,tip=ready and L["What the game shows you about items goes to oxm.gg with your next upload. Item tooltips are read while you stand around outside, never in raids or fights."]
            or L["This is a separate part of OXM Raid and it is not running."]})
end
function show.site(p,v)
    local site,recorder=A.site,A.recorder
    local s=site and site.status and site.status() or {state="none",raids=0}
    local good=s.state=="ok"
    S.group(p,"site",L["Connection"],ownScope)
    S.row(p,{key="siteState",title=good and (s.account and s.account~="" and L("Connected as {1}",s.account) or L["Connected"]) or s.state=="expired" and L["The data is too old"]
        or s.state=="invalid" and L["The data cannot be read"] or L["Not connected"],
        help=good and L["Your raids come from the OXM Sync app"] or s.state=="none" and L["The OXM Sync app is coming Soon™"] or L["Start the OXM Sync app on this computer, then type /reload"],
        value=good and ink(c.mint,L("{1} {1|raid|raids}",s.raids)) or ink(c.amber,L["No raids"]),valueWidth=110,
        tip=L["OXM Sync is coming Soon™. It will bring raids into the game and take loot back. Until then, use Import and History."]})
    S.row(p,{key="siteRead",title=L["Last data from oxm.gg"],help=L["Read when you log in or type /reload"],value=s.age and ago(s.age) or ink(c.dim,L["Never"])})
    S.row(p,{key="siteSaved",title=L["Last upload to oxm.gg"],help=L["The game saves when you log out or type /reload"],
        value=s.uploadedAt and s.uploadedAt>0 and ago(math.max(0,GetServerTime()-s.uploadedAt)) or ink(c.dim,L["Never"])})
    if site and site.setAuto then
        S.row(p,{key="siteAuto",title=L["Use new raid data by itself"],help=L["Loads assignments and loot for today's raid"],on=not not s.auto,fn=function()
            site.setAuto(not s.auto)
            A.refresh()
        end,tip=L["Changed council picks and reserves still ask you first."]})
    end
    S.row(p,{key="siteImport",title=L["Raids from oxm.gg"],help=L["Choose a raid or paste a code"],fn=function() A.show("Import") end})
    if recorder and recorder.set and recorder.enabled then
        local r=recorder.status and recorder.status() or {}
        S.group(p,"record",L["Collect while you play"],ownScope)
        for _,row in ipairs({
            {"pulls",L["Boss pulls"],L("{1} pulls saved. Time, result and who was there",(r.pulls or 0))},
            {"drops",L["What monsters drop"],L("{1} corpses saved. Item, count and place",(r.drops or 0))},
            {"log",L["Combat log in raids"],L["Turns the game's combat log on and off for you"]}}) do
            local kind=row[1]
            local on=recorder.enabled(kind) and true or false
            S.row(p,{key="record/"..kind,title=row[2],help=row[3],on=on,fn=function()
                recorder.set(kind,not on)
                A.refresh()
            end})
        end
    end
    itemData(p)
end
function S.draw(f,ui)
    local p=S.begin(f,"Settings")
    local v=state(f,ui)
    S.rememberRound(f,v.host)
    local others=ui.addons()
    ui.header(L["Settings"],others and ink(c.amber,others=="Unknown" and L["Other loot addons: Unknown. Only one addon should hand out loot."]
        or L("Also running: {1}. Only one addon should hand out loot.",others)) or subtitle(v,p.open))
    show[p.open](p,v)
    S.finish(p)
end

local modes={
    {"off",N"Off",N"Loot stays in the game's loot window."},
    {"ask",N"Ask me",N"You choose in Loot check which drops the council sees."},
    {"auto",N"Automatic",N"Drops go to the council by themselves."}
}
local function skipField(p)
    if p.skipField then return p.skipField end
    local field=CreateFrame("Frame",nil,p)
    p.skipField=field
    W.rect(field,0,3,232,34,c.line)
    W.rect(field,1,4,230,32,c.charcoal)
    local edit=CreateFrame("EditBox",nil,field)
    W.position(edit,10,4,214,32)
    edit.oxSearch="skip"
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(512)
    edit:SetFontObject(ChatFontNormal)
    W.typeface(edit,15)
    local status=W.label(field,348,0,250,40,13)
    local hint=W.label(field,12,3,214,34,14)
    W.text(hint,ink(c.dim,L["Item number or link"]))
    local function id()
        return A.itemInput(edit:GetText())
    end
    local function submit()
        local item=id()
        if not item then return end
        edit:ClearFocus()
        A.skipPrompt(item,function() edit:SetText("") end)
    end
    local button=W.button(field,240,3,100,34,L["Skip item"])
    local check=W.button(field,508,3,90,34,L["Look up"])
    local function update()
        local item=id()
        local skipped=item and A.db.skipItems and A.db.skipItems[item]
        local reason,inspect
        if item then reason,inspect=A.skipProtection(item) end
        local empty=edit:GetText()==""
        hint:SetShown(empty)
        local msg=reason and L("{1}. Never skipped.",reason)
            or skipped and L["Already skipped."]
            or item and L["Skipped from the next corpse on."]
            or not empty and L["One item number or one item link."]
            or ""
        W.position(status,348,0,inspect and 152 or 250,40)
        if inspect then
            check.oxAction="Filters/check/"..item
            W.bind(check,L["Look up"],function() A.lookupItem(item,true) end,c.raised,L("See who wants item #{1}.",item))
        else check:Hide() end
        W.text(status,ink(not item and not empty and c.amber or c.quiet,msg))
        button.oxAction=item and ("Filters/"..(skipped and "restore/" or "skip/")..item)
        W.bind(button,skipped and L["Queue again"] or L["Skip item"],item and submit,item and c.active or c.raised,not item and L["Enter an item number or link first."] or nil)
    end
    field.update=update
    edit:SetScript("OnTextChanged",update)
    edit:SetScript("OnEscapePressed",function() edit:SetText("") edit:ClearFocus() end)
    edit:SetScript("OnEnterPressed",submit)
    edit:SetScript("OnHide",function() edit:ClearFocus() end)
    return field
end
-- Draws the queue settings and returns the top of the skip list below them.
function S.filters(f,ui)
    local db=A.db
    local p=S.begin(f,"Filters")
    local mode=A.queueMode()
    local enabled,ids=count(db.filters),count(db.skipItems)
    local ready=A.freshPriorities() and A.liveHost()
    ui.header(L["Settings"],mode=="off" and L["The queue is off. Your choices below are kept."]
        or enabled>0 and not ready and ink(c.amber,L["The kinds below are only skipped when you hand out the loot with a current loot list."])
        or L["For loot you hand out. Items someone wants or reserved are never skipped."])
    S.group(p,"queue",L["When you are the master looter"],ownScope,{key="Filters/reset",label=L["Queue all kinds"],tip=enabled==0 and L["Nothing is skipped."] or L["Turn the four switches below off."],
        fn=enabled>0 and function()
            ui.ask(L["Send all four kinds to the council again, from the next corpse on? The item list below stays."],function()
                if A.db~=db then return false,L["Character changed."] end
                db.filters=nil
                return true,L["All kinds go to the council again."]
            end)
        end or nil})
    local help
    for _,m in ipairs(modes) do if m[1]==mode then help=m[3] end end
    S.row(p,{key="intake",title=L["Send drops to the council"],help=help,choices=modes,choiceKey="options/intake/",choiceWidth=84,pick=mode,choose=function(key)
        if A.queueMode()==key then return end
        A.db.queueMode=key
        A.refresh()
    end})
    for _,filter in ipairs(A.lootFilters) do
        local key=filter.key
        local skip=db.filters and db.filters[key]
        S.row(p,{key="skip/"..key,title=L[filter.skip],help=filter.detail,on=not not skip,fn=function()
            db.filters=db.filters or {}
            db.filters[key]=not db.filters[key] or nil
            A.refresh()
        end,tip=L("On leaves these items in the loot window. {1} and better are always sent to the council.",L[S.qualityNames[5]])})
    end
    S.group(p,"skips",L["Items to always skip"].."    "..L("{1} of 200",ids),W.wrap(c.quiet,L("{1} and better are never skipped",ui.quality(5))),{key="Filters/manage",label=L["Edit as list"],
        tip=L["Paste many item numbers at once, or copy your list."],fn=function() A.show("SkipList") end})
    local field=skipField(p)
    field.bound=true
    W.position(field,paneX,p.flow,paneW,40)
    field.update()
    S.finish(p)
    return 22+paneX,128+p.flow+44,paneW
end
function S.raidCheck(f,ui)
    local p=S.begin(f,"Readiness")
    local rows,warnings=S.readiness(ui.addons()),0
    for _,check in ipairs(rows) do if check.warn then warnings=warnings+1 end end
    ui.header(L["Settings"],warnings>0 and ink(c.amber,L("{1} {1|thing|things} to look at before the pull.",warnings)) or L["Everything looks ready."])
    S.group(p,"raid",L["Before the pull"],nil,{key="Readiness/refresh",label=L["Look again"],fn=function() A.refresh() end,tip=L["Checks your own data again. Nothing is sent."]})
    for _,check in ipairs(rows) do
        S.row(p,{key="check/"..check.label,h=42,title=check.label,help=check.detail,value=ink(check.warn and c.amber or c.pearl,L[check.value]),
            fn=ui.route(check.route),tip=check.tip})
    end
    local can=A.canAudit()
    f.checkAddons.bound=can and true or false
    S.row(p,{key="check/addons",h=42,title=L["Who has the addon"],help=L["Version, assignments and voting rules of every player"],value=ink(c.quiet,L("You: {1}",A.version)),
        fn=can and f.checkAddons.pick or nil,tip=can and L["Ask the raid. Older versions may not answer."] or L["Join a raid or party first."]})
    S.finish(p)
    f.checkAddons:Hide()
    f.syncCount:Hide()
end
