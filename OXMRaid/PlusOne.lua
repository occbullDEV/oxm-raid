local _,A=...
-- "+1": how many main spec items a player already won in this raid. Only the
-- master looter sees it, and it is off until chosen in Settings. The count is
-- read from the award history each time, so a corrected, deleted or restored
-- award is right at once and nothing has to be kept in step.
local P={}
A.plus=P
local night=12*3600
local mainSpec={MS=true,BIS=true}
-- nil (off), "show" or "ties" (the lower count goes first when a roll is tied).
function P.mode() return A.db and A.db.plusOne or nil end
function P.on() return P.mode()~=nil and A.host() and not A.demo end
function P.set(mode)
    A.db.plusOne=(mode=="show" or mode=="ties") and mode or nil
end
function P.reset() A.db.plusSince=time() end

-- An item decided for later counts as soon as the winner is chosen.
function P.counts()
    local counts,known={},{}
    local start=math.max(time()-night,A.db.plusSince or 0)
    local scope=A.splitScope()
    local function add(id,player,response,at,split)
        if known[id] or not mainSpec[response] or type(player)~="string" or type(at)~="number" or at<=start then return end
        if scope and split and split~=scope then return end
        known[id]=true
        local key=A.key(player)
        counts[key]=(counts[key] or 0)+1
    end
    for i=#A.db.history,1,-1 do
        local e=A.db.history[i]
        if type(e)=="table" then add(e.id,e.player,e.response,e.at,e.splitScope) end
    end
    for id,d in pairs(A.db.held or {}) do
        local award=d.award
        -- The copy's own number holds the time it was found.
        if award then add(id,award.player,award.response,tonumber(tostring(id):match("%-(%d+)%-%d+$")),d.splitScope) end
    end
    return counts
end
function P.of(name,counts) return (counts or P.counts())[A.key(name)] or 0 end

-- Tied players with the fewest main spec items. Nil when the rule is not used.
function P.ahead(r)
    if P.mode()~="ties" or not P.on() or not r or r.rolling then return end
    local high,tied=A.rollTop(r)
    if tied<2 then return end
    local counts,low,list=P.counts(),nil,{}
    for n,score in pairs(r.scores) do
        if score==high then
            local v=P.of(n,counts)
            if not low or v<low then low,list=v,{} end
            if v==low then list[#list+1]=n end
        end
    end
    if #list==tied then return end
    table.sort(list)
    for _,n in ipairs(list) do list[n]=true end
    return list
end
