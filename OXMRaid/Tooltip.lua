local _,A=...
local N=A.N
local L=A.L
-- Who in the raid wants this item, on the game's own item tooltips.
-- Reads only what this client already has: its own import, its own copy of
-- the master looter's list and its own award history. It never asks the host.
local W=A.W
local c,ink=W.c,W.ink
local T={}
A.itemTooltip=T
local shownPlayers=5
local cache={}
local secret=A.safe.secret
function T.enabled() return A.db~=nil and A.db.tooltip~=false end
function T.setEnabled(on) A.db.tooltip=on and true or false end

local function daysAgo(at)
    local days=math.floor((time()-at)/86400)
    return days<=0 and "today" or days==1 and "yesterday" or L("{1} days ago",days)
end
-- One entry per player: council picks first, then the order, then reserves.
local function wanted(id)
    local claims,hard=A.claims(id)
    local grouped=IsInGroup and IsInGroup()
    local list,byName={},{}
    for _,claim in ipairs(claims) do
        local player=A.resolve(claim.name)
        -- In a group, only people who are here matter.
        if player or not grouped then
            local name=player or claim.name
            local row=byName[name]
            if not row then
                row={name=name,mine=A.same(name,A.me),rank=100000,reserves=0}
                byName[name]=row
                list[#list+1]=row
            end
            if claim.origin=="LC" then row.pick,row.rank=true,0
            elseif claim.origin=="SR" then row.reserves=row.reserves+1
            elseif not row.tier or claim.tier<row.tier then
                row.tier,row.os=claim.tier,claim.os
                if not row.pick then row.rank=claim.tier*2+(claim.os and 1 or 0) end
            end
        end
    end
    table.sort(list,function(a,b)
        if a.rank~=b.rank then return a.rank<b.rank end
        if a.reserves~=b.reserves then return a.reserves>b.reserves end
        return a.name<b.name
    end)
    return list,hard
end
local function reason(row)
    local parts={}
    if row.pick then parts[1]=L["Council pick"] end
    if row.tier then parts[#parts+1]=L(row.os and "#{1} off spec" or "#{1} main spec",row.tier) end
    if row.reserves>0 then parts[#parts+1]=L(row.reserves>1 and "Reserved x{1}" or "Reserved",row.reserves) end
    return table.concat(parts,", ")
end
-- Left and right text of every line. An empty list means: add nothing.
function T.lines(id)
    id=tonumber(id)
    if not id or not A.db or A.demo then return {} end
    local loot=A.db.loot
    if loot and loot.splitChanged then loot=nil end
    local history=A.db.history or {}
    if cache.loot~=loot or cache.units~=A.units or cache.view~=A.personal.view or cache.awards~=#history or cache.stale~=A.db.stale
        or cache.day~=math.floor(time()/86400) then
        cache={loot=loot,units=A.units,view=A.personal.view,awards=#history,stale=A.db.stale,day=math.floor(time()/86400),items={}}
    end
    local lines=cache.items[id]
    if lines then return lines end
    lines={}
    local list,hard={},nil
    if loot then list,hard=wanted(id) end
    if hard then lines[#lines+1]={ink(c.red,A.hardLabel(id,L["Hard reserve"])),""} end
    local own=A.lootCard.wish(id)
    if own then lines[#lines+1]={ink(c.pearl,L["Your wish"]),ink(c.pearl,own)} end
    for i=1,math.min(shownPlayers,#list) do
        local row=list[i]
        lines[#lines+1]={ink(W.classColors[W.class(row.name)] or c.pearl,row.name)..(row.mine and ink(c.you,"  "..L["YOU"]) or ""),ink(c.quiet,reason(row))}
    end
    if #list>shownPlayers then lines[#lines+1]={ink(c.dim,L("+{1} more",(#list-shownPlayers))),""} end
    local last=(A.itemAwards(id) or {})[1]
    if last then
        lines[#lines+1]={W.wrap(c.quiet,L("Last went to {1}",ink(W.classColors[last.class] or W.classColors[W.class(last.player)] or c.pearl,last.player))),
            ink(c.dim,daysAgo(last.at))}
    end
    if #lines>0 then
        table.insert(lines,1,{ink(c.amber,"OXM"),A.db.stale and #list>0 and ink(c.dim,L["Older priorities"]) or ""})
    end
    cache.items[id]=lines
    return lines
end
local function add(tip,id)
    if secret(id) or not T.enabled() then return end
    id=tonumber(id)
    if not id then return end
    for _,line in ipairs(T.lines(id)) do
        if line[2]~="" then tip:AddDoubleLine(line[1],line[2]) else tip:AddLine(line[1]) end
    end
end
local function fromLink(tip)
    if not tip.GetItem then return end
    local ok,_,link=pcall(tip.GetItem,tip)
    if not ok or secret(link) or type(link)~="string" then return end
    return link:match("item:(%d+)")
end
function T.install()
    if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item,function(tip,data)
            if tip~=GameTooltip and tip~=ItemRefTooltip then return end
            local id=type(data)=="table" and data.id
            if secret(id) then return end
            add(tip,id or fromLink(tip))
        end)
        return
    end
    for _,tip in pairs({GameTooltip,ItemRefTooltip}) do
        if tip.HasScript and tip:HasScript("OnTooltipSetItem") then
            -- Recipes report twice, once for the item they make.
            tip:HookScript("OnTooltipSetItem",function(self)
                if self.oxmDone then return end
                self.oxmDone=true
                add(self,fromLink(self))
            end)
            tip:HookScript("OnTooltipCleared",function(self) self.oxmDone=nil end)
        end
    end
end
