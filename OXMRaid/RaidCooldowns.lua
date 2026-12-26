local _,A=...
local N=A.N
-- Big help with a long cooldown, by id and never by name.
-- Read from the client tables of each game at wago.tools on 22 December 2026
-- (SpellName, SpellCooldowns, SkillLineAbility, SpellLevels, SpellMisc, Talent,
-- TraitDefinition, ItemEffect):
--   TBC Anniversary 2.5.6.71321, cooldowns compared with 2.5.5.68575: the same
--   Forever 1.60.1.71542, hotfixes included
-- key     the name in saves. wire: its letter in the answer to "Ask the raid"
-- ids     every rank a player can learn, lowest first
-- cd      seconds without talents and set items, which only make it shorter
-- level   when a player learns the first rank
-- talent  not every player of the class has it. Listed only once it is known
-- items   Soulstones: the cooldown is on the stone (ItemEffect), casts are the
--         spells of the stones, and learned are the spells that make one
-- ends    ready again when a boss dies, not sure after a wipe. Only Bloodlust and Heroism carry
--         that flag (SpellMisc, Attributes_10, 0x2000). Six combat logs of TBC
--         2.5.5 agree: used again too early 40 times, each time after an
--         ENCOUNTER_END. Of the rest only Misdirection was, after Readiness
-- again   a spell that finishes this cooldown (Readiness)
-- find    English words for the job in a plan, next to the name in the game
-- Not in the Forever list: Pain Suppression (402004) and Rallying Cry (426490).
-- The tables have them, but no trainer and no talent teaches them.
-- To add a spell: a new line in tbc and/or forever with a wire letter nobody used before. Never
-- reuse an old letter, older versions still send it. For the studio, add its name and icon to
-- `local spells` in lab/bridge.lua.
local stones={level=18,cd=1800,learned="693 20752 20755 20756 20757"}
A.cooldownGroups={N"Back to life",N"Mana",N"Attack",N"Protection and healing"}
A.raidCooldowns={tbc={
    {key="rebirth",wire="a",group=1,class="DRUID",ids="20484 20739 20742 20747 20748 26994",cd=1200,level=20,find="rebirth"},
    {key="soulstone",wire="b",group=1,class="WARLOCK",ids="20707 20762 20763 20764 20765 27239",cd=stones.cd,level=stones.level,
        learned=stones.learned.." 27238",items="5232 16892 16893 16895 16896 22116",find="soulstone"},
    {key="innervate",wire="c",group=2,class="DRUID",ids="29166",cd=360,level=40,find="innervate"},
    {key="manatide",wire="d",group=2,class="SHAMAN",ids="16190",cd=300,talent=true,find="mana tide"},
    {key="lust",wire="e",group=3,class="SHAMAN",ids="2825",alliance="32182",cd=600,level=70,ends=true,find="bloodlust",also="heroism"},
    {key="infusion",wire="f",group=3,class="PRIEST",ids="10060",cd=180,talent=true,find="power infusion"},
    {key="misdirection",wire="g",group=3,class="HUNTER",ids="34477",cd=120,level=70,again=23989,find="misdirection"},
    {key="suppression",wire="h",group=4,class="PRIEST",ids="33206",cd=120,talent=true,find="pain suppression"},
    {key="protection",wire="i",group=4,class="PALADIN",ids="1022 5599 10278",cd=300,level=10,find="blessing of protection"},
    {key="hands",wire="j",group=4,class="PALADIN",ids="633 2800 10310 27154",cd=3600,level=10,find="lay on hands"},
    {key="intervention",wire="k",group=4,class="PALADIN",ids="19752",cd=3600,level=30,find="divine intervention"},
    {key="fearward",wire="l",group=4,class="PRIEST",ids="6346",cd=180,level=20,find="fear ward"},
    {key="tranquility",wire="m",group=4,class="DRUID",ids="740 8918 9862 9863 26983",cd=600,level=30,find="tranquility"},
},forever={
    {key="rebirth",wire="a",group=1,class="DRUID",ids="20484 20739 20742 20747 20748",cd=1800,level=20,find="rebirth"},
    {key="soulstone",wire="b",group=1,class="WARLOCK",ids="20707 20762 20763 20764 20765",cd=stones.cd,level=stones.level,
        learned=stones.learned,items="5232 16892 16893 16895 16896",find="soulstone"},
    {key="innervate",wire="c",group=2,class="DRUID",ids="29166",cd=360,level=40,find="innervate"},
    {key="manatide",wire="d",group=2,class="SHAMAN",ids="16190 17354 17359 1325256",cd=300,talent=true,find="mana tide"},
    {key="infusion",wire="f",group=3,class="PRIEST",ids="10060",cd=180,talent=true,find="power infusion"},
    {key="protection",wire="i",group=4,class="PALADIN",ids="1022 5599 10278",cd=300,level=10,find="blessing of protection"},
    {key="hands",wire="j",group=4,class="PALADIN",ids="633 2800 10310",cd=1200,level=10,find="lay on hands"},
    {key="intervention",wire="k",group=4,class="PALADIN",ids="19752",cd=3600,level=30,find="divine intervention"},
    {key="fearward",wire="l",group=4,class="PRIEST",ids="6346",cd=180,level=20,find="fear ward"},
    {key="tranquility",wire="m",group=4,class="DRUID",ids="740 8918 9862 9863",cd=300,level=30,find="tranquility"},
}}
