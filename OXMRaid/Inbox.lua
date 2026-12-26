-- Optional local companion snapshot. Never read remote Lua or execute a plan.
-- The desktop side verifies signatures. Treat all local data as untrusted.
local _,A=...
local L=A.L
local UnitGUID=A.safe.UnitGUID
local _,_,_,build=GetBuildInfo()
local function label(s)
    return type(s)=="string" and #s<=90 and s:match("^[a-zA-Z0-9_%-]+$")
end
local function integer(x)
    return type(x)=="number" and x>0 and x<=9007199254740991 and x%1==0
end
local function available()
    local t=OXMRaidInbox
    if A.demo or type(t)~="table" or t.build~=build or not label(t.character)
        or UnitGUID("player")~=t.character or not label(t.guild) or not label(t.split)
        or not integer(t.revision) or not integer(t.expires) or t.expires<=GetServerTime()
        or type(t.code)~="string" or #t.code>1050000 then return end
    local scope=t.guild.."/"..t.split.."/"..build.."/"..t.character
    local seen=A.db.planRevisions
    if seen and (type(seen)~="table" or (seen[scope]~=nil and
        (not integer(seen[scope]) or seen[scope]>=t.revision))) then return end
    return scope,t
end
function A.hasInbox() return available()~=nil end
-- The simulator calls this same gate when checking a user-selected file.
function A.inboxPlan(code)
    assert(type(code)=="string" and #code<=1050000 and code:match("^OXM:[A-Za-z0-9+/]+=?=?$"))
    local d=A.payload(code)
    assert(d.version==3 and type(d.assignments)=="table" and #d.assignments>0
        and d.type~="roster" and d.type~="council" and d.wishlists==nil
        and d.type~="reserves" and d.picks==nil and d.locks==nil
        and d.hardreserves==nil and d.softreserves==nil and d.utilities==nil)
    return A.plan(d)
end
function A.reviewPlan()
    local scope,t=available()
    if not scope then return nil,L["No current update for this character."] end
    local code,revision,expires=t.code,t.revision,t.expires
    local ok,data=pcall(A.inboxPlan,code)
    if not ok then return nil,L["Invalid assignment update. Current plan unchanged."] end
    local function short(s)
        if #s<=30 then return s end
        local n=28
        while n>0 and s:byte(n+1)>=128 and s:byte(n+1)<192 do n=n-1 end
        return s:sub(1,n).."..."
    end
    local db,old,received,shared=A.db,A.db.plan,A.received,A.shared
    local diff=A.planIndex and A.planIndex.compare(received or old,data)
    local summary=diff and (L("{1} changes, {2} for you",diff.count,diff.personal)) or short(data.pages[1].title)
    local prompt=L["Replace local plan?"].."  "..short(t.guild).." / "..short(t.split).."\n"..L("Revision {1}",revision).."   •   "..A.planCounts(data).."\n"..summary.."   •   "..L["Choose Send to raid afterwards."]
    local function valid()
        local key,current=available()
        return key==scope and current.code==code and current.revision==revision and current.expires==expires
            and db==A.db and old==db.plan and received==A.received and shared==A.shared
    end
    local function accept()
        if not valid() then
            return false,L["Plan or destination changed. Review the current update."]
        end
        local success,message=A.adoptPlan(data,nil,nil,diff)
        if success then
            db.planRevisions=db.planRevisions or {}
            db.planRevisions[scope]=revision
            OXMRaidInbox=nil
        end
        return success,message
    end
    return prompt,accept,{inbox=true,plan=data,current=received or old,changes=diff,sharing=shared or received,
        guild=t.guild,split=t.split,revision=revision,valid=valid,apply=accept}
end
