-- A raid instance on top of wow.lua: bosses, corpses, spells, secret values.
-- Call raidWorld() to switch it on.
units={}
corpse={}
secret={}
function guid(id,spawn,kind) return (kind or "Creature").."-0-4372-534-7-"..id.."-"..("%010X"):format(spawn or 1) end
place={"Molten Core","raid",4,"25 Player",25,0,false,534}
function raidWorld()
    time=function() return 1800000000+math.floor(clock) end
    GetServerTime=time
    issecretvalue=function(v) return v==secret end
    function GetInstanceInfo() return unpack(place) end
    local name,id=UnitName,UnitGUID
    function UnitName(u)
        if units[u] then return units[u].name end
        if u=="target" or u:find("target$") or u:find("^boss") then return end
        return name(u)
    end
    function UnitGUID(u)
        if u=="target" then return target end
        if units[u] then return units[u].guid end
        if u:find("target$") or u:find("^boss") then return end
        return id(u)
    end
    function UnitExists(u) return units[u]~=nil end
    function UnitHealth(u) return units[u] and units[u].hp or 0 end
    function UnitHealthMax(u) return units[u] and units[u].max or 0 end
    function UnitIsDead(u) if u=="target" then return target~=nil and not targetAlive end return false end
    function UnitIsConnected(u) return not (offline and offline[index(u)]) end
    -- corpse: one entry for every slot, or a list of guid, quantity pairs per slot.
    function GetLootSourceInfo(slot)
        local v=corpse[slot]
        if type(v)=="table" then return unpack(v) end
        return v or corpse[1],1
    end
    spellNames={[8613]="Kürschnern",[8617]="Kürschnern",[921]="Taschendiebstahl",[2575]="Bergbau"}
    function GetSpellInfo(id) return spellNames[id] or "Spell "..id end
end
function pull(id,name,kill,seconds)
    fire("ENCOUNTER_START",id,name,4,25)
    advance(seconds or 5)
    fire("ENCOUNTER_END",id,name,4,25,kill and 1 or 0)
end
function open(from,items)
    fire("LOOT_CLOSED")
    corpse,loot=from,items or loot
    fire("LOOT_READY",false)
    fire("LOOT_OPENED",false)
end
function find(g,a) for _,d in ipairs(OXMRaidSync.drops) do if d.g==g and d.a==(a or "k") then return d end end end
