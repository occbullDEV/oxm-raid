local _,A=...
-- Every text a player sees. The English sentence is the key, so a missing
-- translation simply stays English.
--   L["Open the plan"]                          one text
--   L("{1} has {2}.",name,item)                 placeholders, in any order
--   L("{1} {1|item|items}",n)                   the form that fits the number {1}
--   L.chat("{1} wins",name)                     text for other players, see below
--   L.plan(page.title)                         a title from a plan
--   L.date("%d %b",at)                          a date the way this language writes it
--   N"Waiting"  (A.N, in Safe.lua)              a value the code compares, stores or
--                                               sends. It stays English and only gets
--                                               translated where it is shown: L[state]
-- Never call L while the files load: the choice in Settings is not known yet.
local Locale={}
A.locale=Locale
local packs,parents={},{}
local text,forms,active={},nil,"enUS"
local client=GetLocale and GetLocale() or "enUS"
if client=="enGB" then client="enUS" elseif client=="ptPT" then client="ptBR" end
Locale.client=client
-- In their own language, so everybody finds theirs.
Locale.list={{"enUS","English"},{"deDE","Deutsch"},{"frFR","Français"},{"esES","Español (EU)"},{"esMX","Español (AL)"},{"ptBR","Português"},
    {"itIT","Italiano"},{"ruRU","Русский"},{"koKR","한국어"},{"zhCN","简体中文"},{"zhTW","繁體中文"}}

local function two(n) return n==1 and 1 or 2 end
local function low(n) return n<2 and 1 or 2 end
local function one() return 1 end
local plurals={frFR=low,ptBR=low,koKR=one,zhCN=one,zhTW=one,ruRU=function(n)
    local a,b=n%10,n%100
    if a==1 and b~=11 then return 1 end
    return a>=2 and a<=4 and (b<12 or b>14) and 2 or 3
end}
local function amount(v)
    if type(v)=="string" then v=v:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","") end
    return math.abs(tonumber(v) or 0)
end
local function fill(sentence,rule,...)
    local args={...}
    return (sentence:gsub("{(%d)|?([^{}]*)}",function(i,words)
        local v=args[tonumber(i)]
        if words=="" then return tostring(v) end
        local want,at,last=rule(amount(v)),0,nil
        for word in (words.."|"):gmatch("([^|]*)|") do
            at,last=at+1,word
            if at==want then break end
        end
        return last
    end))
end
local L=setmetatable({},{
    __index=function(_,key) return text[key] or key end,
    __call=function(_,key,...) return fill(text[key] or key,forms or two,...) end,
})
A.L=L

-- Whispers, raid warnings and group chat. A raid is often mixed, so these stay
-- English unless the player chose otherwise.
function L.chat(key,...)
    if A.db and A.db.chatLocal then return L(key,...) end
    return fill(key,two,...)
end

-- Titles in a plan come from oxm.gg and are saved and shared as they are. The
-- few the addon makes up itself are shown in the player's language.
local planWords={}
for _,word in ipairs(A.N{"Raid","Utilities","Briefing","Map","Assignment","Raid roster","Copied names","OXM roster CSV","OXM roster CSV (partial)","MRT (active names only)",
    "Sits out","Comes in","Comes in for","Changes spec"}) do
    planWords[word]=true
end
function L.plan(title)
    if active=="enUS" or type(title)~="string" then return title end
    if planWords[title] then return L[title] end
    for _,word in ipairs({"Group","Bench"}) do
        local n,rest=title:match("^"..word.." (%d+)(.*)$")
        if n then return L(word.." {1}",n)..rest end
    end
    local word,rest=title:match("^(%a+)( [/#] ?%d+)$")
    return planWords[word] and L[word]..rest or title
end
-- string.upper leaves accented and Russian letters alone.
function L.upper(s)
    s=s:upper():gsub("\195([\160-\182\184-\190])",function(b) return "\195"..string.char(b:byte()-32) end)
    s=s:gsub("\208([\176-\191])",function(b) return "\208"..string.char(b:byte()-32) end)
    return (s:gsub("\209([\128-\143])",function(b) return "\208"..string.char(b:byte()+32) end))
end
local N=A.N
local months=N{"Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"}
local days=N{"Sun","Mon","Tue","Wed","Thu","Fri","Sat"}
local fullMonths=N{"January","February","March","April","May","June","July","August","September","October","November","December"}
local fullDays=N{"Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"}
local dates=N{"%A %d %B %Y","%A %d %B","%a %d %b","%d %b %Y","%d %b"}
function L.date(form,at)
    if active~="enUS" then
        for _,part in ipairs(dates) do
            local a,b=form:find(part,1,true)
            if a then form=form:sub(1,a-1)..L[part]..form:sub(b+1) break end
        end
        local month,day=tonumber(date("%m",at)),tonumber(date("%w",at))+1
        local names={b=L[months[month]],a=L[days[day]],B=L[fullMonths[month]],A=L[fullDays[day]]}
        -- One field at a time: the clock of the game only gets plain letters.
        return (form:gsub("%%(%a)",function(field) return names[field] or date("%"..field,at) end))
    end
    return date(form,at)
end

-- Words the game already has in this language. Used while OXM speaks the
-- language of the game, the translations are for the choice in Settings.
local own={Need="NEED",Greed="GREED",Pass="PASS",Disenchant="ROLL_DISENCHANT",
    Poor="ITEM_QUALITY0_DESC",Common="ITEM_QUALITY1_DESC",Uncommon="ITEM_QUALITY2_DESC",Rare="ITEM_QUALITY3_DESC",
    Epic="ITEM_QUALITY4_DESC",Legendary="ITEM_QUALITY5_DESC",Artifact="ITEM_QUALITY6_DESC",Heirloom="ITEM_QUALITY7_DESC"}

-- Each language file hands over a function. Only the chosen one ever runs, and
-- the others are gone after the login.
function Locale.add(name,build,parent)
    if packs then packs[name],parents[name]=build,parent end
end
function Locale.choice()
    local v=type(OXMRaidSync)=="table" and OXMRaidSync.language
    for _,row in ipairs(Locale.list) do if row[1]==v then return v end end
end
-- For all characters of this account. Counts from the next /reload.
function Locale.choose(name)
    if type(OXMRaidSync)=="table" then OXMRaidSync.language=name end
end
function Locale.waiting() return (Locale.choice() or client)~=active end
-- Runs once, before anything is drawn.
function Locale.init()
    if not packs then return end
    active=Locale.choice() or client
    if not packs[active] then active="enUS" end
    text={}
    local function load(name)
        if not packs[name] then return end
        load(parents[name])
        for key,value in pairs(packs[name]()) do text[key]=value end
    end
    load(active)
    if active==client and active~="enUS" then
        for key,global in pairs(own) do if type(_G[global])=="string" and _G[global]~="" then text[key]=_G[global] end end
    end
    forms=plurals[active]
    packs,parents=nil,nil
    Locale.active=active
end

-- Our fonts have no Korean or Chinese. The game brings those in every language.
local files={koKR="Fonts\\2002.TTF",zhCN="Fonts\\ARKai_T.TTF",zhTW="Fonts\\blei00d.TTF"}
function Locale.font()
    if files[client] and (active==client or not files[active]) then return STANDARD_TEXT_FONT end
    return files[active] or files.zhCN
end
-- True while the whole window needs the font of the game.
function Locale.wide() return files[active]~=nil or files[client]~=nil end
