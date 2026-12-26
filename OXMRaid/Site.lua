-- Website data the OXM Sync app put next to the addon. The game loads it
-- as one base64 string, so text from the site can never run as code. Still
-- treat every field as untrusted, and import through the same checks as a
-- paste. Nothing loads without a click unless the player turned that on.
local _,A=...
local L=A.L
local N=A.N
local S={}
A.site=S
local codeLimit,raidLimit=3000000,100
local state,raids,byId={state="none"},{},{}
local waiting
local parts={"plan","roster","loot"}

-- Seconds since 1970 from a number or an ISO date. Lua's own time() would
-- read the parts in the timezone of this computer.
local function epoch(v)
    if type(v)=="number" then
        assert(v>0 and v<1e13 and v==v,"Invalid date")
        return math.floor(v>1e11 and v/1000 or v)
    end
    assert(type(v)=="string" and #v<=40,"Invalid date")
    local y,m,d,h,n,s,rest=v:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)%.?%d*(.*)$")
    y,m,d,h,n,s=tonumber(y),tonumber(m),tonumber(d),tonumber(h),tonumber(n),tonumber(s)
    assert(y and y>=1970 and m>=1 and m<=12 and d>=1 and d<=31 and h<=23 and n<=59 and s<=60,"Invalid date")
    local offset=0
    if rest~="Z" then
        local sign,oh,om=rest:match("^([+%-])(%d%d):?(%d%d)$")
        assert(sign,"Invalid date")
        offset=(tonumber(oh)*3600+tonumber(om)*60)*(sign=="+" and 1 or -1)
    end
    -- Days since 1970 in the Gregorian calendar, with years from March.
    if m<=2 then y,m=y-1,m+12 end
    local days=365*y+math.floor(y/4)-math.floor(y/100)+math.floor(y/400)+math.floor((153*(m-3)+2)/5)+d-1-719468
    return days*86400+h*3600+n*60+s-offset
end
local function label(v,limit)
    v=A.clean(v,limit)
    assert(v~="","Missing text")
    return v
end
local function array(t,limit)
    assert(type(t)=="table" and #t<=limit,"Invalid list")
    for k in pairs(t) do assert(type(k)=="number" and k>=1 and k<=#t and k%1==0,"Invalid list") end
    return ipairs(t)
end
-- One code per line in the batch. A line break inside would split it.
local function code(v,limit)
    if v==nil then return end
    assert(type(v)=="string" and #v<=limit,"Invalid code")
    v=v:gsub("%c+"," ")
    return v:find("%S") and v or nil
end
local function mark(...)
    local list={}
    for i=1,select("#",...) do
        local v=select(i,...)
        if v then list[#list+1]=#v..":"..A.zip:Adler32(v) end
    end
    return #list>0 and table.concat(list,"/") or nil
end
local function readRaid(r)
    assert(type(r)=="table" and type(r.splitId)=="string" and #r.splitId<=64 and r.splitId:match("^[%w_%-]+$"),"Invalid raid")
    assert(not byId[r.splitId],"Repeated raid")
    assert(r.splitScope==nil or A.validSplitScope(r.splitScope),"Invalid raid tag")
    assert(r.raidInstance==nil or type(r.raidInstance)=="string" and #r.raidInstance<=100,"Invalid instance")
    assert(r.revision==nil or type(r.revision)=="string" and #r.revision<=200 or type(r.revision)=="number","Invalid revision")
    local raid={splitId=r.splitId,name=label(r.name,500),raidInstance=r.raidInstance,splitScope=r.splitScope,
        startsAt=r.startsAt~=nil and epoch(r.startsAt) or nil,revision=r.revision~=nil and tostring(r.revision) or nil,
        plan=code(r.plan,1050000),roster=code(r.roster,1050000),keys={}}
    local loot={}
    for _,line in array(r.loot or {},10) do loot[#loot+1]=code(line,1050000) end
    if #loot>0 then raid.loot=loot end
    raid.keys.plan,raid.keys.roster,raid.keys.loot=mark(raid.plan),mark(raid.roster),mark(unpack(loot))
    return raid
end
local function readAll(source)
    assert(type(source)=="string" and #source<=codeLimit,"Too much data")
    local body=source:match("^oxs2:(.+)$")
    assert(body,"Unknown format")
    local d=A.json.decode(A.base64(body),{})
    assert(type(d)=="table" and d.v==2,"Unknown version")
    local info={state="ok",at=epoch(d.at),expires=epoch(d.expires)}
    if type(d.app)=="string" and #d.app<=40 then info.app=A.clean(d.app) end
    assert(type(d.account)=="table","Missing account")
    info.account=label(d.account.name,200)
    local confirmed={}
    if d.uploads~=nil then
        assert(type(d.uploads)=="table","Invalid uploads")
        local awards=d.uploads.awards
        assert(awards==nil or type(awards)=="table","Invalid uploads")
        for _,id in array(awards and awards.ids or {},2000) do
            assert(type(id)=="string" and #id>0 and #id<=200,"Invalid award ID")
            confirmed[id]=true
        end
        -- What became of corrections made in the game after the upload.
        local fate=awards or {}
        for _,v in array(fate.fixed or {},500) do
            assert(type(v)=="table" and type(v.id)=="string" and type(v.player)=="string" and type(v.response)=="string","Invalid award")
            info.fixed=info.fixed or {}
            info.fixed[v.id]={player=v.player,response=v.response}
        end
        for _,key in ipairs({"deleted","kept"}) do
            for _,id in array(fate[key] or {},500) do
                assert(type(id)=="string","Invalid award ID")
                info[key]=info[key] or {}
                info[key][id]=true
            end
        end
        info.uploadedAt=d.uploads.at~=nil and epoch(d.uploads.at) or nil
    end
    local list={}
    for _,r in array(d.raids,raidLimit) do
        local raid=readRaid(r)
        list[#list+1],byId[raid.splitId]=raid,raid
    end
    table.sort(list,function(a,b)
        if a.startsAt~=b.startsAt then return (a.startsAt or math.huge)<(b.startsAt or math.huge) end
        return a.splitId<b.splitId
    end)
    return info,list,confirmed
end

-- Awards the site has confirmed leave Unsubmitted on their own.
local function settle(info)
    local db=OXMRaidDB
    if type(db)~="table" then return end
    local fixed,deleted,kept=info.fixed or {},info.deleted or {},info.kept or {}
    for _,row in pairs(type(db.history)=="table" and db.history or {}) do
        if type(row)=="table" and type(row.id)=="string" then
            if fixed[row.id] then row.site,row.siteKept=fixed[row.id],nil
            elseif kept[row.id] then row.siteKept={player=row.player,response=row.response} end
        end
    end
    for _,row in pairs(type(db.deletedAwards)=="table" and db.deletedAwards or {}) do
        if type(row)=="table" and type(row.id)=="string" then
            row.siteGone=deleted[row.id] or nil
            row.siteKept=kept[row.id] and {} or nil
        end
    end
end
local function confirm(ids)
    local db,count,open=OXMRaidDB,0,false
    if type(db)~="table" or type(db.history)~="table" then return 0 end
    for _,row in pairs(db.history) do
        if type(row)=="table" then
            if row.uploaded~=true and type(row.id)=="string" and ids[row.id] then
                row.uploaded=true
                count=count+1
            elseif db.lastUpload and row.uploaded==db.lastUpload then open=true end
        end
    end
    -- Nothing is left for Undo mark to return.
    if count>0 and not open then db.lastUpload=nil end
    return count
end
local keepAwards,detailSeconds=2000,90*86400
-- Only submitted awards beyond the newest 2,000 go. The order never changes.
function A.pruneHistory(db)
    local rows=type(db)=="table" and db.history
    if type(rows)~="table" then return 0 end
    local now,extra=time(),#rows-keepAwards
    local kept,removed={},0
    for i,row in ipairs(rows) do
        if i<=extra and type(row)=="table" and row.uploaded then removed=removed+1
        else
            kept[#kept+1]=row
            if type(row)=="table" and type(row.at)=="number" and row.at<now-detailSeconds then
                row.gear,row.decision,row.rollTrail=nil,nil,nil
            end
        end
    end
    -- A damaged list with gaps is left as it is.
    if removed>0 and #kept+removed==#rows then db.history=kept return removed end
    return 0
end

function S.init()
    state,raids,byId,waiting={state="none"},{},{},nil
    local source=OXMRaidSite
    OXMRaidSite=nil
    if source~=nil and source~="" then
        local ok,info,list,confirmed=pcall(readAll,source)
        if ok then
            state,raids=info,list
            state.confirmed=confirm(confirmed)
            settle(info)
        else
            byId={}
            state={state="invalid",reason=tostring(info):gsub("^.-:%d+: ",""):sub(1,120)}
        end
    end
    A.pruneHistory(OXMRaidDB)
end
local function fresh()
    return state.state=="ok" and state.expires>GetServerTime()
end
local function raid(id)
    return fresh() and byId[id] or nil
end

-- What this character last took from the site. A paste or an inbox plan
-- clears its part in Import.lua, so the site's version counts as new again.
local function loaded()
    return type(A.db.siteLoaded)=="table" and A.db.siteLoaded or {}
end
local function isLoaded(r,part)
    local seen=loaded()[part]
    if type(seen)~="table" or seen.split~=r.splitId or seen.key~=r.keys[part] then return false end
    if part=="loot" then return A.db.loot~=nil and not A.db.loot.splitChanged end
    return A.db.plan~=nil
end
local function pending(r)
    local result={count=0,plan=false,roster=false,loot=false}
    if not r then return result end
    result.splitId=r.splitId
    for _,part in ipairs(parts) do
        if r[part] and not isLoaded(r,part) then
            result[part]=true
            result.count=result.count+1
        end
    end
    return result
end

-- true: this raid's instance. false: another one. nil: cannot tell, as the
-- map is not verified or the client uses another language.
local function here(r)
    local name,kind,_,_,_,_,_,id=GetInstanceInfo()
    if kind==nil or kind=="none" then return end
    if kind~="raid" then return false end
    local info=r.raidInstance and A.raidList[r.raidInstance]
    if info and info.map then return info.map==id end
    for _,other in pairs(A.raidList) do if other.map and other.map==id then return false end end
    if info and info.name==name then return true end
end
local function inRoster(r)
    if r.member~=nil and r.memberOf==A.me then return r.member end
    r.memberOf,r.member=A.me,false
    local text=r.roster or r.plan
    local ok,kind,data=pcall(A.decode,text,false)
    if ok and kind=="plan" then
        for _,p in ipairs(data.pages) do
            for _,row in ipairs(p.rows) do
                if row.name~="" and A.same(row.name,A.me) then r.member=true return true end
            end
        end
    end
    return false
end
-- The raid that fits now: from an hour before to eight hours after the
-- start, with this character in it. Unsure or ambiguous means none.
local function match()
    if not fresh() or A.demo or not A.me then return end
    local now,inside,maybe,extra=GetServerTime(),nil,nil,false
    for _,r in ipairs(raids) do
        if r.startsAt and now>=r.startsAt-3600 and now<=r.startsAt+28800 and (r.roster or r.plan) then
            local place=here(r)
            if place~=false and inRoster(r) then
                if place then
                    if not inside or math.abs(now-r.startsAt)<math.abs(now-inside.startsAt) then inside=r end
                elseif maybe then extra=true
                else maybe=r end
            end
        end
    end
    return inside or not extra and maybe or nil
end
local function summary(r)
    if not r then return end
    local info=r.raidInstance and A.raidList[r.raidInstance]
    return {splitId=r.splitId,name=r.name,raidInstance=r.raidInstance,instanceName=info and info.name,startsAt=r.startsAt,
        splitScope=r.splitScope,revision=r.revision,plan=r.plan~=nil,roster=r.roster~=nil,loot=r.loot~=nil,
        pending=pending(r)}
end
function S.match() return summary(match()) end
-- The raid the badge speaks about: the one that fits now, else the one
-- this character loaded from.
local function relevant()
    local r=match()
    if r then return r end
    local seen=loaded()
    for _,part in ipairs(parts) do
        if type(seen[part])=="table" and raid(seen[part].split) then return raid(seen[part].split) end
    end
end
function S.pending(splitId)
    if splitId then return pending(raid(splitId)) end
    return pending(relevant())
end
function S.raids()
    local list={}
    for _,r in ipairs(fresh() and raids or {}) do list[#list+1]=summary(r) end
    return list
end
function S.auto() return A.db.siteAuto==true end
function S.setAuto(on)
    A.db.siteAuto=on==true or nil
    if on then S.autoLoad() end
end
function S.status()
    local s={state=state.state,account=state.account,app=state.app,at=state.at,expires=state.expires,
        uploadedAt=state.uploadedAt,confirmed=state.confirmed or 0,reason=state.reason,raids=0,auto=S.auto()}
    if state.at then s.age=math.max(0,GetServerTime()-state.at) end
    if state.state=="ok" then
        if fresh() then s.raids=#raids else s.state="expired" end
    end
    return s
end

local function blocked()
    if A.demo then return L["End practice before loading website data."] end
    if A.active or A.pending or A.checkingVote or A.recovery then return L["Finish the open vote first. Nothing was changed."] end
    if A.councilWaiting or A.loadingCouncil or A.checkingRules() then return L["Wait for the group to load."] end
end
local function choose(r,wanted)
    local want={}
    if type(wanted)=="string" then want[wanted]=true
    elseif type(wanted)=="table" then
        for k,v in pairs(wanted) do
            if type(k)=="number" then want[v]=true elseif v then want[k]=true end
        end
    else want.plan,want.roster,want.loot=true,true,true end
    for _,part in ipairs(parts) do if not r[part] then want[part]=nil end end
    -- Roster and assignments share one plan on this character. Keep the
    -- other half when it already came from this raid.
    if want.plan and r.roster and isLoaded(r,"roster") then want.roster=true end
    if want.roster and r.plan and isLoaded(r,"plan") then want.plan=true end
    -- New assignments pause loot from another raid. This raid's own loot was
    -- loaded before its plan was known, so bring it along.
    if (want.plan or want.roster) and r.loot and isLoaded(r,"loot") and A.splitScope()~=r.splitScope then want.loot=true end
    return want
end
-- true,message: loaded. false,message: nothing changed. nil,message,preview:
-- show the usual review. preview.valid() and preview.apply() need no text.
function S.load(splitId,wanted,automatic)
    local reason=blocked()
    if reason then return false,reason end
    local r=raid(splitId)
    if not r then
        return false,state.state=="ok" and L["This raid is no longer in the website data."] or L["No website data. Start OXM Sync, then type /reload."]
    end
    local want=choose(r,wanted)
    local lines={}
    if want.plan then lines[1]=r.plan end
    if want.roster then lines[#lines+1]=r.roster end
    if want.loot then for _,line in ipairs(r.loot) do lines[#lines+1]=line end end
    if #lines==0 then return false,L["The website has nothing to load for this raid yet."] end
    local text=table.concat(lines,"\n")
    local preview,msg=A.previewImport(text,true,true)
    if not preview then return false,msg end
    local plan=preview.plan
    if preview.council or preview.rows and not want.loot or plan and not (want.plan or want.roster)
        or want.loot and not preview.rows or not plan and (want.plan or want.roster) then
        return false,L["Website data does not fit this raid. Nothing was changed."]
    end
    if plan and plan.splitScope and r.splitScope and plan.splitScope~=r.splitScope then
        return false,L["These assignments belong to a different raid. Nothing was changed."]
    end
    if not plan and r.splitScope and A.splitScope() and A.splitScope()~=r.splitScope then
        return false,L["Load the assignments of this raid first. The loot belongs to them."]
    end
    local db,valid,apply=A.db,preview.valid,preview.apply
    preview.site,preview.raid=true,summary(r)
    -- A template or roster without a tag still belongs to this raid. Loot
    -- and later awards then carry the right one.
    if plan and not plan.splitScope then plan.splitScope=r.splitScope end
    if preview.scope then preview.wrongSplit=plan.splitScope and plan.splitScope~=A.splitScope() end
    function preview.valid()
        return not blocked() and db==A.db and raid(splitId)==r and valid(text)
    end
    function preview.apply()
        local why=blocked()
        if why then return false,why end
        if not preview.valid() then return false,L["Something changed since the review. Load it again."] end
        local scope=preview.scope
        local ok,message=apply(text)
        if ok then
            local seen=loaded()
            db.siteLoaded=seen
            for _,part in ipairs(parts) do
                if want[part] and (not scope or scope=="both" or (scope=="loot")==(part=="loot")) then
                    seen[part]={split=splitId,key=r.keys[part],at=GetServerTime()}
                end
            end
        end
        return ok,message
    end
    if preview.reviewPicks or preview.reviewLocks then
        return nil,preview.reviewPicks and L["Check the changed council picks before loading."] or L["Check the changed hard reserves before loading."],preview
    end
    -- Never take over a plan the raid leader shares, or stop sharing one.
    if automatic and plan and (A.received or A.shared) then
        if not preview.scope then return false,L["Your raid shares its own assignments."] end
        preview.scope="loot"
    end
    local ok,message=preview.apply()
    return ok==true,message
end

-- Each version of the data is tried once. A paste made afterwards stays.
function S.autoLoad()
    waiting=nil
    if not S.auto() or A.demo then return end
    local r=match()
    if not r then return end
    if blocked() or InCombatLockdown and InCombatLockdown() then waiting=true return end
    local tried=A.db.siteTried
    if type(tried)~="table" or tried.split~=r.splitId then tried={split=r.splitId} end
    local open,wanted=pending(r),{}
    for _,part in ipairs(parts) do
        if open[part] and tried[part]~=r.keys[part] and not (part~="loot" and (A.received or A.shared)) then
            wanted[part]=true
            tried[part]=r.keys[part]
        end
    end
    A.db.siteTried=tried
    if not next(wanted) then return end
    local ok,message,preview=S.load(r.splitId,wanted,true)
    if preview then A.notice(L("New loot picks for {1} need your review. Open Import.",r.name))
    elseif ok then A.notice(L("Loaded {1} from oxm.gg.",r.name).."   "..(message or ""))
    else A.notice(message) end
    return ok
end
function S.event(event)
    if event=="PLAYER_ENTERING_WORLD" then
        -- Give the roster and a saved vote time to come back.
        if #raids>0 and S.auto() then C_Timer.After(3,S.autoLoad) end
    elseif waiting and (event=="PLAYER_REGEN_ENABLED" or event=="GROUP_ROSTER_UPDATE" or event=="LOOT_CLOSED") then
        S.autoLoad()
    end
end
