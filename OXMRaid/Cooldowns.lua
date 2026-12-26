local _,A=...
-- Who has a big help ready. It counts the casts it can see, reads your own
-- cooldowns and takes what other OXM Raids answer after "Ask the raid".
-- What nobody saw is Unknown, never ready. On WoW Forever the game hides the
-- casts of others in a fight, so a fight there ends all knowledge of who is ready.
local Safe=A.safe
local lower=strlower or string.lower
local C={}
A.cooldowns=C
local every,resend=5,3
local kinds,spells,letters
-- people[name]={class,level,since,state,uses={[key]={at,ends,...}}}
-- since: when it started to see this player without a gap. nil: not in sight.
-- uses: at is when this was learned, ends when the spell is ready again.
local people={}
local lists,jobs,jobsPlan={},nil,nil
local fight,ownAt,watching,hiddenAt
-- Goes up whenever the players or what they can do changes.
C.rev=0

local function each(list,fn) for id in (list or ""):gmatch("%d+") do fn(tonumber(id)) end end
function C.kinds()
    if kinds then return kinds end
    kinds,spells,letters=A.raidCooldowns[A.forever and "forever" or "tbc"],{},{}
    for _,k in ipairs(kinds) do
        k.ranks={}
        each(k.ids,function(id) k.ranks[#k.ranks+1]=id end)
        each(k.alliance,function(id) k.ranks[#k.ranks+1]=id end)
        for _,id in ipairs(k.ranks) do spells[id]=k end
        if k.again then spells[k.again]=k end
        letters[k.wire]=k
    end
    return kinds
end
local function changed() C.rev=C.rev+1 end
local function ask(fn,...)
    if not fn then return end
    local ok,value=pcall(fn,...)
    if ok then return Safe.plain(value) end
end
-- The lock comes a moment after the event that starts a fight.
local function fighting()
    if InCombatLockdown and InCombatLockdown() then return true end
    return fight and GetTime()-fight<1 or false
end
C.fighting=fighting
-- Somebody else can still be in the fight while you are dead or out of it.
local function blind()
    if hiddenAt and GetTime()-hiddenAt<every+1 then return true end
    if not A.forever then return false end
    if fighting() or ask(IsEncounterInProgress)==true then return true end
    local active=C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive
    return ask(active,0)==true or ask(active,1)==true
end
local function grouped() return not A.demo and A.me~=nil and IsInGroup() end

-- Your own cooldowns ------------------------------------------------------------
local function learned(id)
    local book=C_SpellBook
    if book and book.IsSpellKnown then return ask(book.IsSpellKnown,id)==true end
    return ask(IsPlayerSpell,id)==true or ask(IsSpellKnown,id)==true
end
-- The game counts from its own start. After weeks without a restart of the
-- computer a start can lie in the future by one turn of its clock.
local function ending(start,length,now)
    if start>now+1 then start=start-4294967.296 end
    return start+length
end
-- When the spell is ready again. nil: the game does not say.
local function cooldown(kind,now)
    local ok,start,length,on
    if kind.items then
        local get=C_Container and C_Container.GetItemCooldown or C_Item and C_Item.GetItemCooldown or GetItemCooldown
        if not get then return end
        local latest=0
        for id in kind.items:gmatch("%d+") do
            ok,start,length,on=pcall(get,tonumber(id))
            if not ok or Safe.any(start,length,on) or type(start)~="number" or type(length)~="number" then return end
            if length>2 then latest=math.max(latest,ending(start,length,now)) end
        end
        return latest
    end
    if GetSpellCooldown then ok,start,length,on=pcall(GetSpellCooldown,kind.own)
    elseif C_Spell and C_Spell.GetSpellCooldown then
        local info
        ok,info=pcall(C_Spell.GetSpellCooldown,kind.own)
        if not ok or Safe.secret(info) or type(info)~="table" then return end
        start,length,on=info.startTime,info.duration,info.isEnabled
    end
    if not ok or Safe.any(start,length,on) or type(start)~="number" or type(length)~="number" then return end
    -- The game has the spell in use and has not started to count.
    if on==0 or on==false then return end
    -- Two seconds and less is the pause after any other spell.
    return length>2 and ending(start,length,now) or 0
end
local function person(name)
    local p=people[name]
    if not p then p={uses={}} people[name]=p end
    return p
end
local function readOwn()
    local now=GetTime()
    if ownAt and now-ownAt<1 or not A.me or A.forever and fighting() then return end
    ownAt=now
    local p=person(A.me)
    for _,k in ipairs(C.kinds()) do
        if k.class==p.class then
            local had=k.own
            k.own=nil
            if k.learned then each(k.learned,function(id) if learned(id) then k.own=id end end)
            else for _,id in ipairs(k.ranks) do if learned(id) then k.own=id end end end
            local ends
            if k.own then ends=cooldown(k,now) end
            local e=p.uses[k.key]
            -- Just cast, and the game has not started its clock yet.
            if ends==0 and e and e.cast and now-e.cast<1 then ends=nil end
            if ends then
                if not e then e={} p.uses[k.key]=e end
                e.at,e.ends,e.own,e.unsure=now,ends>now and ends or now,true,nil
            end
            if had~=k.own then changed() end
        end
    end
end

-- Who is in sight -----------------------------------------------------------------
local function look()
    if not grouped() then return end
    local now,hidden=GetTime(),blind()
    for name,unit in pairs(A.units) do
        local p=person(name)
        local _,class=Safe.UnitClass(unit)
        local level=ask(UnitLevel,unit)
        if type(level)~="number" or level<1 then level=nil end
        if class~=p.class or level~=p.level then p.class,p.level=class,level changed() end
        local own=name==A.me
        local gone=not own and _G.UnitIsConnected and Safe.UnitIsConnected(unit)==false
        if hidden or gone or not own and ask(UnitIsVisible,unit)~=true then p.since=nil
        elseif not p.since then p.since=now end
    end
end
-- Dead and offline players have nothing ready, whatever the clock says.
local function states()
    for name,p in pairs(people) do
        local unit=A.units[name]
        local state
        if unit then
            if name~=A.me and _G.UnitIsConnected and Safe.UnitIsConnected(unit)==false then state="offline"
            elseif ask(UnitIsDeadOrGhost,unit) then state="dead" end
        end
        if p.state~=state then p.state=state changed() end
    end
end
local function watch()
    if not grouped() then watching=false return end
    look()
    C_Timer.After(every,watch)
end
function C.roster()
    if A.demo then return end
    if not grouped() then
        if next(people) then people,lists,ownAt={},{},nil changed() end
        return
    end
    for name in pairs(people) do if not A.units[name] then people[name]=nil end end
    changed()
    look()
    if not watching then watching=true C_Timer.After(every,watch) end
end
function C.combat(started)
    fight=started and GetTime() or nil
    if A.forever then look() end
end
-- Call it before a look at the states below.
function C.refresh()
    if not grouped() then return end
    if not watching then C.roster() end
    states()
    readOwn()
end

-- What happened -----------------------------------------------------------------------
local function mate(unit)
    return type(unit)=="string" and (unit=="player" or unit:find("^raid%d")~=nil or unit:find("^party%d")~=nil)
end
function C.cast(unit,spell)
    if A.demo or not A.me then return end
    if Safe.any(unit,spell) then
        -- A hidden cast in the group could have been any of these.
        if not Safe.secret(unit) and not mate(unit) or hiddenAt and GetTime()-hiddenAt<1 then return end
        hiddenAt=GetTime()
        for _,p in pairs(people) do p.since=nil end
        return
    end
    C.kinds()
    -- The same cast comes once for every way the game names the player.
    local k=spells[spell]
    if not k or not mate(unit) then return end
    local name=A.unitName(unit)
    if not name or not A.units[name] then return end
    local p=person(name)
    if not p.class then look() end
    if p.class~=k.class then return end
    local now,e=GetTime(),p.uses[k.key]
    if spell==k.again then
        if not p.level or p.level>=k.level then p.uses[k.key]={at=now,ends=now} end
    else
        if e and e.cast and now-e.cast<1 then return end
        p.uses[k.key]={at=now,ends=now+k.cd,cast=now}
        if name==A.me then ownAt=nil end
    end
    if not e then changed() end
end
-- Only spells the game itself marks. For a player out of sight nobody knows.
-- Our logs prove it for kills only: after a wipe a clock that ran is unsure,
-- so Unknown until it would have ended, a new cast or an answer.
function C.bossOver(won)
    if A.demo then return end
    local now=GetTime()
    for _,k in ipairs(C.kinds()) do
        if k.ends then
            for _,name in ipairs(C.who(k)) do
                local p=people[name]
                local e=p.uses[k.key]
                if won then p.uses[k.key]=p.since and {at=now,ends=now} or nil
                elseif e and now<e.ends then e.unsure=true end
            end
        end
    end
    ownAt=nil
end
-- Answers to "Ask the raid": one letter and the seconds left for each spell.
function C.answer()
    if A.demo or blind() or not A.me then return "" end
    ownAt=nil
    look()
    readOwn()
    local p,now,t=people[A.me],GetTime(),{}
    if not p then return "" end
    for _,k in ipairs(C.kinds()) do
        local e=p.uses[k.key]
        if k.own and e and e.own and e.at==now then t[#t+1]=k.wire..math.min(9999,math.ceil(e.ends-now)) end
    end
    return table.concat(t,",")
end
function C.said(name,text)
    if A.demo or not A.units[name] or name==A.me then return end
    C.kinds()
    local p,now=person(name),GetTime()
    if not p.class then look() end
    for letter,left in text:gmatch("(%l)(%d+)") do
        local k=letters[letter]
        left=tonumber(left)
        if k and k.class==p.class and left<=k.cd then
            local e=p.uses[k.key]
            -- The answer can be older than a cast seen just now.
            if not (e and e.cast and now-e.cast<resend) then p.uses[k.key]={at=now,ends=now+left} end
        end
    end
    changed()
end

-- What is known --------------------------------------------------------------------------
-- "wait" and the seconds left, "ready" or "unknown".
function C.status(name,k)
    local p=people[name]
    if not p then return "unknown" end
    local e,now=p.uses[k.key],GetTime()
    if e and now<e.ends then
        if e.unsure then return "unknown" end
        return "wait",e.ends-now
    end
    if e and e.own then
        -- Read from the game a moment ago, or hidden since then.
        return now-e.at<3 and "ready" or "unknown"
    end
    if not p.since then return "unknown" end
    -- In sight since it was ready again, or longer than the whole cooldown.
    -- With talents a spell can be back sooner and be used again out of sight. The
    -- most any talent or set in the tables takes is 65 percent (1213159).
    if e and p.since<=(k.again and e.at or e.cast and e.ends-k.cd*.65 or e.ends) then return "ready" end
    -- Without a cast it must also be certain that the player has the spell.
    if (e or p.level and p.level>=(k.level or 1)) and now-p.since>=k.cd then return "ready" end
    return "unknown"
end
function C.state(name) return people[name] and people[name].state end
function C.class(name) return people[name] and people[name].class end
function C.name(k)
    local id=k.ranks[1]
    if k.alliance and ask(UnitFactionGroup,"player")=="Alliance" then id=k.ranks[#k.ranks] end
    local name=C_Spell and C_Spell.GetSpellName and ask(C_Spell.GetSpellName,id) or not (C_Spell and C_Spell.GetSpellName) and ask(GetSpellInfo,id)
    local file=ask(C_Spell and C_Spell.GetSpellTexture or GetSpellTexture,id)
    return type(name)=="string" and name~="" and name or "#"..id,type(file)=="number" and file or nil
end
-- Players the plan names for a spell: a row whose job or note has its name.
local function planned()
    local plan=A.received or A.db and A.db.plan
    if jobs and jobsPlan==plan then return jobs end
    jobs,jobsPlan={},plan
    local words={}
    for i,k in ipairs(C.kinds()) do
        local name=C.name(k)
        words[i]={k.key,k.find,k.also or k.find,name:sub(1,1)~="#" and lower(name) or k.find}
    end
    for _,page in ipairs(plan and plan.pages or {}) do
        for _,row in ipairs(page.rows or {}) do
            local note=row.note or ""
            -- "From Kato" stands next to the player who gets the help.
            if row.name and row.name~="" and not note:find("^From ") then
                local text=lower((row.label or "").."\n"..(row.group or "").."\n"..note)
                for _,w in ipairs(words) do
                    if text:find(w[2],1,true) or text:find(w[3],1,true) or text:find(w[4],1,true) then
                        jobs[w[1]]=jobs[w[1]] or {}
                        jobs[w[1]][A.resolve(row.name) or row.name]=true
                    end
                end
            end
        end
    end
    return jobs
end
function C.assigned(k,name)
    local who=planned()[k.key]
    return who and who[name] or false
end
-- Everybody who has the spell, the players from the plan first. The list
-- stays the same table until something changes.
function C.who(k)
    local plan=A.received or A.db and A.db.plan
    local list=lists[k.key]
    if list and list.rev==C.rev and list.plan==plan then return list end
    list={rev=C.rev,plan=plan}
    lists[k.key]=list
    for name,p in pairs(people) do
        local has
        if p.class==k.class then
            if name==A.me and (IsPlayerSpell or IsSpellKnown or C_SpellBook) then has=k.own~=nil
            elseif p.uses[k.key] then has=true
            else has=not k.talent and (not p.level or p.level>=k.level) end
        end
        if has then list[#list+1]=name end
    end
    table.sort(list,function(a,b)
        local x,y=C.assigned(k,a),C.assigned(k,b)
        if x~=y then return x end
        return a<b
    end)
    return list
end

-- A reload in the middle of a fight -----------------------------------------------------------
function C.save()
    if A.demo or not A.db then return end
    A.db.cooldowns=nil
    if not grouped() then return end
    local now,rows=GetTime(),{}
    for name,p in pairs(people) do
        for key,e in pairs(p.uses) do
            if name~=A.me and not e.unsure and #rows<400 then rows[#rows+1]={name,key,math.max(0,math.ceil(e.ends-now))} end
        end
    end
    if #rows>0 then A.db.cooldowns={at=GetServerTime(),rows=rows} end
end
function C.restore(reloading)
    local saved=A.db and A.db.cooldowns
    if not A.db or A.demo then return end
    A.db.cooldowns=nil
    if not reloading or type(saved)~="table" or type(saved.at)~="number" or type(saved.rows)~="table" or not grouped() then return end
    local gone=GetServerTime()-saved.at
    if gone<0 or gone>600 then return end
    local byKey={}
    for _,k in ipairs(C.kinds()) do byKey[k.key]=k end
    look()
    local now=GetTime()
    for _,row in ipairs(saved.rows) do
        if type(row)=="table" then
            local name,k,left=row[1],byKey[row[2] or ""],row[3]
            local p=type(name)=="string" and A.units[name] and person(name)
            if p and k and p.class==k.class and type(left)=="number" and left>=0 and left<=k.cd then
                -- Nobody watched while the screen was loading: only a clock that
                -- still runs may turn to ready by itself.
                p.uses[k.key]={at=now-1,ends=left>gone and now+left-gone or now-1,cast=now+left-gone-k.cd}
            end
        end
    end
    changed()
end
