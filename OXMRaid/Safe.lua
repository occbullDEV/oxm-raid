local _,A=...
-- WoW Forever can hide unit names, GUIDs, chat text and loot links from addons
-- during a fight. A hidden ("secret") value raises an error as soon as it is
-- compared, joined or used as a key. Every module reads the game through here.
-- A hidden read returns the last clear answer for that unit, never a guess.
local Safe={}
A.safe=Safe
-- Marks a text for the translators and hands it back unchanged, see Locale.lua.
function A.N(text) return text end
local function secret(v)
    return v~=nil and issecretvalue~=nil and issecretvalue(v) or false
end
Safe.secret=secret
local function plain(v)
    if secret(v) then return nil end
    return v
end
Safe.plain=plain
function Safe.any(...)
    if not issecretvalue then return false end
    for i=1,select("#",...) do
        if secret((select(i,...))) then return true end
    end
    return false
end
local seen={name={},realm={},guid={},class={},token={},online={},lead={},assist={}}
local function remember(kind,unit,v)
    if not unit then return plain(v) end
    if secret(v) then return seen[kind][unit] end
    seen[kind][unit]=v
    return v
end
function Safe.UnitName(unit)
    if not unit then return end
    local n,r=UnitName(unit)
    -- Take both halves from the same moment.
    if Safe.any(n,r) then return seen.name[unit],seen.realm[unit] end
    seen.name[unit],seen.realm[unit]=n,r
    return n,r
end
function Safe.UnitGUID(unit)
    if not unit then return end
    return remember("guid",unit,(UnitGUID(unit)))
end
function Safe.UnitClass(unit)
    local label,token=UnitClass(unit)
    return remember("class",unit,label),remember("token",unit,token)
end
function Safe.UnitIsConnected(unit) return remember("online",unit,(UnitIsConnected(unit))) end
function Safe.UnitIsGroupLeader(unit) return remember("lead",unit,(UnitIsGroupLeader(unit))) end
function Safe.UnitIsGroupAssistant(unit) return remember("assist",unit,(UnitIsGroupAssistant(unit))) end
function Safe.GetLootSlotLink(slot) return plain((GetLootSlotLink(slot))) end
function Safe.GetMasterLootCandidate(slot,i) return plain((GetMasterLootCandidate(slot,i))) end
-- A group change cannot be followed while names are hidden. Keep the known
-- group and read it again as soon as the fight ends.
function Safe.hidden()
    if not issecretvalue then return false end
    if Safe.any(UnitName("player")) or secret(UnitGUID("player")) then return true end
    local kind=IsInRaid() and "raid" or "party"
    for i=1,GetNumGroupMembers() do
        local unit=kind..i
        if Safe.any(UnitName(unit)) or secret(UnitGUID(unit)) then return true end
    end
    return false
end
-- Korean puts a particle such as |1\236\157\180;\234\176\128; behind a name. Chat shows one of the two, so
-- a pattern leaves it out and a name may still end in it.
function Safe.grammar(text) return (text:gsub("|1[^;|]*;[^;|]*;","")) end
function Safe.named(name)
    if not name then return end
    return A.resolve(name) or name:find("[\234-\237][\128-\191][\128-\191]$") and A.resolve(name:sub(1,-4)) or nil
end
