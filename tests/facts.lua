-- A small game client for OXMRaid_Data. forever=true: modern engine with
-- secret values. forever=false: TBC with the older global functions.
-- Unknown events, unknown methods and touching a hidden value raise an error.
local kind=type
local boom=function() error("touched a secret value",2) end
local hiddenMeta={__concat=boom,__eq=boom,__lt=boom,__le=boom,__index=boom,__newindex=boom,__add=boom,__sub=boom,
    __mul=boom,__div=boom,__mod=boom,__unm=boom,__call=boom,__tostring=boom}
hiddenAs=setmetatable({},{__mode="k"})
local function isHidden(v) return kind(v)=="table" and getmetatable(v)==hiddenMeta end
function hide(as) local v=setmetatable({},hiddenMeta) hiddenAs[v]=as or "string" return v end
-- The client still calls a hidden name a string.
function type(v) if isHidden(v) then return hiddenAs[v] end return kind(v) end
if forever then
    issecretvalue=function(v) return isHidden(v) and hiddenAs[v]~="table" end
    issecrettable=function(v) return isHidden(v) and hiddenAs[v]=="table" end
end
-- hideAll: every string, number and table the client hands out is hidden.
local function out(...)
    if not hideAll then return ... end
    local t,n={...},select("#",...)
    for i=1,n do if t[i]~=nil then t[i]=hide(kind(t[i])) end end
    return unpack(t,1,n)
end

clock,server,fps,latency=1000,1766400000,60,.2
function GetTime() return clock end
function GetServerTime() return server+math.floor(clock-1000) end
local real=os.clock
function debugprofilestop() return real()*1000 end
function GetFramerate() return fps end
timers={}
C_Timer={After=function(t,fn) assert(kind(fn)=="function") timers[#timers+1]={at=clock+t,fn=fn} end}
known={}
for e in ([[PLAYER_LOGIN PLAYER_LOGOUT PLAYER_LEVEL_UP PLAYER_ENTERING_WORLD LOADING_SCREEN_ENABLED LOADING_SCREEN_DISABLED
PLAYER_REGEN_DISABLED PLAYER_REGEN_ENABLED PLAYER_TARGET_CHANGED LOOT_READY LOOT_OPENED LOOT_CLOSED MERCHANT_SHOW MERCHANT_CLOSED
TRADE_SHOW TRADE_CLOSED MAIL_SHOW MAIL_CLOSED AUCTION_HOUSE_SHOW AUCTION_HOUSE_CLOSED BANKFRAME_OPENED BANKFRAME_CLOSED
QUEST_DETAIL QUEST_COMPLETE UNIT_SPELLCAST_SUCCEEDED TRADE_SKILL_SHOW TRADE_SKILL_CLOSE ITEM_DATA_LOAD_RESULT SPELL_DATA_LOAD_RESULT]]):gmatch("%S+") do known[e]=true end
if not forever then known.CRAFT_SHOW,known.CRAFT_CLOSE,known.GUILDBANKFRAME_OPENED,known.GUILDBANKFRAME_CLOSED=true,true,true,true end
frames,fontCount={},0
local F={}
F.__index=F
function F:RegisterEvent(e)
    if not known[e] then error("Attempt to register unknown event "..e) end
    assert(e~="UNIT_SPELLCAST_SUCCEEDED","registered for every unit")
    self.events[e]=true
end
function F:RegisterUnitEvent(e,unit) assert(known[e] and unit=="player") self.events[e]=unit end
function F:UnregisterEvent(e) assert(known[e]) self.events[e]=nil end
function F:SetScript(k,fn) self.scripts[k]=fn end
function F:Show() self.shown=true end
function F:Hide() self.shown=false end
function F:IsShown() return self.shown end
function F:GetText() return self.text end
function F:ClearLines() self.lines={} self.shownMoneyFrames=nil end
function F:SetOwner(o,a) assert(o==WorldFrame and a=="ANCHOR_NONE") end
function F:NumLines() return #self.lines end
function F:SetHyperlink(link)
    assert(self.name and self~=GameTooltip)
    for i,l in ipairs(tooltip(link)) do
        self.lines[i]=l
        for side,v in pairs({Left=l.leftText,Right=l.rightText or false}) do
            local fs=setmetatable({text=v or nil,shown=v and true or false,events={},scripts={}},F)
            if l.price then fs.text=side=="Left" and " " or nil self.shownMoneyFrames=1 end
            if not v then fs.shown=false end
            _G[self.name.."Text"..side..i]=fs
        end
    end
end
WorldFrame={}
function CreateFrame(what,name,parent,template)
    local f=setmetatable({events={},scripts={},shown=true,name=name,lines={}},F)
    if name then _G[name]=f end
    frames[#frames+1]=f
    return f
end
function fire(event,...)
    assert(known[event],"unknown "..event)
    for _,f in ipairs(frames) do if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f,event,...) end end
end
frameTimes={}
function run(seconds)
    local goal=clock+seconds
    while clock<goal do
        clock=clock+1/fps
        for i=#timers,1,-1 do
            local t=timers[i]
            if t.at<=clock then table.remove(timers,i) t.fn() end
        end
        for _,f in ipairs(frames) do
            if f.shown and f.scripts.OnUpdate then
                local before=real()
                f.scripts.OnUpdate(f,1/fps)
                frameTimes[#frameTimes+1]=(real()-before)*1000
            end
        end
    end
end

-- The player
player={name="Mira",guid="Player-4372-0012AB34",class=8,level=60}
combat,dead,instance=false,false,{"Elwynn","none",0,"",0,0,false,0}
position={.4271,.6389}
units={}
function InCombatLockdown() return combat end
function UnitIsDeadOrGhost() return dead end
function IsInInstance() return instance[2]~="none",instance[2] end
function GetInstanceInfo() return unpack(instance) end
function GetBuildInfo() return forever and "1.60.1" or "2.5.5",forever and "71542" or "65000","Dec 1 2026",version end
locale="enUS"
function GetLocale() return locale end
function UnitClass() return "Mage","MAGE",player.class end
function UnitName(u) if u=="player" then return player.name end if units[u] then return out(units[u].name) end end
function UnitGUID(u) if u=="player" then return player.guid end if units[u] then return out(units[u].guid) end end
function UnitLevel(u) if u=="player" then return player.level end if units[u] then return out(units[u].level) end end
function UnitClassification(u) return out(units[u] and units[u].rank or "normal") end
function UnitPlayerControlled(u) if units[u] and units[u].pet=="?" then return hide("boolean") end return units[u]~=nil and units[u].pet==true end
function UnitReaction(a,b) assert(a=="npc" and b=="player") return units.npc and units.npc.reaction or 5 end
C_Map={GetBestMapForUnit=function() return out(37) end,
    GetPlayerMapPosition=function(map) if not position then return end return {x=out(position[1]),y=out(position[2])} end}
function creature(id,spawn,what) return (what or "Creature").."-0-4372-0-7-"..id.."-"..("%010X"):format(spawn or 1) end

-- Spells
spellNames={[2575]="Bergbau",[2366]="Kräutersuche",[8613]="Kürschnern",[8617]="Kürschnern",[921]="Taschendiebstahl",[13262]="Entzaubern",
    [31252]="Sondieren",[2018]="Schmiedekunst",[7411]="Verzauberkunst",[7620]="Angeln",[25229]="Juwelenschleifen",[133]="Feuerball"}
spells,spellAsked={},0
local spellCache={}
C_Spell={RequestLoadSpellData=function(id)
    spellAsked=spellAsked+1
    local s=spells[id]
    if s and s.never then return end
    C_Timer.After(s and s.delay or latency,function() spellCache[id]=true fire("SPELL_DATA_LOAD_RESULT",id,true) end)
end,IsSpellDataCached=function(id) return spellCache[id]==true or not spells[id] end,
GetSpellDescription=function(id) if spells[id] and not spellCache[id] then return "" end return spells[id] and spells[id].text or "" end}
if forever then C_Spell.GetSpellName=function(id) return spellNames[id] or "Spell "..id end
else GetSpellInfo=function(id) return spellNames[id] or "Spell "..id end end

-- Items. Texts and line types follow real 1.60.1 captures.
RETRIEVING_ITEM_INFO,RETRIEVING_DATA="Retrieving item information","Retrieving data"
ITEM_SPELL_TRIGGER_ONUSE,ITEM_SPELL_TRIGGER_ONEQUIP,ITEM_SPELL_TRIGGER_ONPROC="Use:","Equip:","Chance on hit:"
ITEM_SET_BONUS_GRAY,SELL_PRICE="(%d) Set: %s","Sell Price"
items,itemCache,requests,requestTimes,reads={},{},{},{},0
local function item(id)
    if not items[id] then
        items[id]={name="Ashen Blade "..id,q=4,level=70,req=60,class=2,sub=7,slot="INVTYPE_WEAPON",icon=135000+id%900,bind=1,
            stats={ITEM_MOD_STAMINA_SHORT=15,ITEM_MOD_CRIT_RATING_SHORT=14.5,ITEM_MOD_DAMAGE_PER_SECOND_SHORT=51.29999923706055},
            lines={{31,"Item Level 70"},{20,"Binds when picked up"},{21,"One-Hand","Sword"},{0,"74 - 139 Damage","Speed 2.60"},{0,"(41.0 damage per second)"},
                {0,"+"..(id%30).." Stamina"},{0,"+14 Agility"},{0,"Durability 105 / 105"},{43,"Requires Level 60"},
                {0,"Equip: Improves your chance to get a critical strike by 1%."},{0,"Equip: Increases damage done by up to "..id.."."}}}
    end
    return items[id]
end
function tooltip(link)
    reads=reads+1
    local id=tonumber(link:match("item:(%d+)"))
    lastLink=link
    if not itemCache[id] then return {{type=0,leftText=RETRIEVING_ITEM_INFO}} end
    local i=item(id)
    local list={{type=22,leftText=i.name}}
    for _,l in ipairs(i.lines) do
        local text=l[2]
        local s=l[3] and tonumber(l[3]) or l[4]
        if l.spell then
            s=l.spell
            if spells[s] and not spellCache[s] then text=l.late end
        end
        if text then list[#list+1]={type=l[1],leftText=text,rightText=not l.spell and l[3] or nil,spellID=l.spell} end
    end
    list[#list+1]={type=11,leftText=forever and "Sell Price: 1|A:coin-copper:14:14:2:0|a" or "",price=1}
    if i.stuck then list[3]={type=0,leftText=RETRIEVING_ITEM_INFO} end
    if i.wobble then list[2].leftText="Read "..reads end
    if hideLine then list[2].leftText=hide() end
    return list
end
local function info(link)
    local id=tonumber(link) or tonumber(tostring(link):match("item:(%d+)"))
    if not itemCache[id] then return end
    local i=item(id)
    return out(i.name,"|cnIQ4:|Hitem:"..id.."::::::::60:1485:::::::::|h["..i.name.."]|h|r",i.q,i.level,i.req,"Weapon","Sword",1,i.slot,i.icon,1,i.class,i.sub,i.bind,0,i.set)
end
local function stats(link)
    assert(link:find("item:"))
    local i=item(tonumber(link:match("item:(%d+)")))
    local t={}
    for k,v in pairs(i.stats) do t[k]=v end
    return t
end
local function spell(id) local i=item(id) if i.spell and itemCache[id] then return "Effect",i.spell end end
local function instant(link)
    local id=tonumber(link) or tonumber(link:match("item:(%d+)"))
    return id,"","","",1,items[id] and items[id].class or 2
end
C_Item={RequestLoadItemDataByID=function(id)
    requests[id]=(requests[id] or 0)+1
    requestTimes[#requestTimes+1]=clock
    local i=item(id)
    if i.silent then return end
    C_Timer.After(latency,function()
        if not i.missing then itemCache[id]=true end
        fire("ITEM_DATA_LOAD_RESULT",id,not i.missing)
    end)
end,IsItemDataCachedByID=function(id) return itemCache[id]==true end}
if forever then
    C_Item.GetItemInfo,C_Item.GetItemStats,C_Item.GetItemSpell,C_Item.GetItemInfoInstant=info,stats,spell,instant
    C_TooltipInfo={GetHyperlink=function(link) return {type=0,id=1,lines=tooltip(link)} end}
    Enum={TooltipDataLineType={SellPrice=11}}
else
    GetItemInfo,GetItemStats,GetItemSpell,GetItemInfoInstant=info,stats,spell,instant
end

-- Bags
bag={}
local function container(bagId,slot) return bag[slot] and bag[slot].id end
local function hookable() end
function hooksecurefunc(space,name,fn)
    if kind(space)=="string" then space,name,fn=_G,space,name end
    local old=assert(space[name])
    space[name]=function(...) old(...) fn(...) end
end
C_Container={GetContainerItemID=container,UseContainerItem=hookable,PickupContainerItem=hookable}
if forever then
    ItemLocation={CreateFromBagAndSlot=function(_,b,s) return {b,s} end}
    C_Item.GetItemGUID=function(l) return bag[l[2]].guid end
end

-- Loot: {link=, qty=, from={guid,n,...}, coin=, quest=, currency=}
loot={}
function GetNumLootItems() return #loot end
function GetLootSlotInfo(i) local l=loot[i] return 1,out(l.name or "x"),l.qty or 1,l.currency,4,false,l.quest or false,l.questId,true,l.coin or false end
function GetLootSlotType(i) return loot[i].coin and 2 or loot[i].currency and 3 or 1 end
function GetLootSlotLink(i) return out(loot[i].link) end
function GetLootSourceInfo(i) return out(unpack(loot[i].from or {})) end
fishing=false
function IsFishingLoot() return fishing end
function open(list)
    fire("LOOT_CLOSED")
    loot=list
    fire("LOOT_READY",false) fire("LOOT_OPENED",false)
end
function cast(id) fire("UNIT_SPELLCAST_SUCCEEDED","player","Cast-3",id) end
if forever then
    function GetProfessions() return 1,2,nil,4,5 end
    function GetProfessionInfo(i) local ids={186,393,0,356,185} return "x",1,200+i,300,1,1,ids[i] end
else
    function GetNumSkillLines() return 3 end
    function GetSkillLineInfo(i) return ({"Berufe","Bergbau","Kürschnern"})[i],i==1,1,i==1 and 0 or 199+i end
end

-- Vendors: {id=, price=, stack=, stock=, cost={{link,n}}, cold=, currency=}
goods={}
function GetMerchantNumItems() return #goods end
function GetMerchantItemLink(i) if goods[i].cold and clock<goods[i].cold then return end return out(goods[i].id and "|Hitem:"..goods[i].id.."::::|h[x]|h") end
if forever then
    C_MerchantFrame={GetItemInfo=function(i) local g=goods[i] return {price=out(g.price),stackCount=g.stack or 1,numAvailable=g.stock or -1,hasExtendedCost=g.cost~=nil,currencyID=g.currency} end}
    LE_LOOT_FILTER_ALL,filter=1,1
    function GetMerchantFilter() return filter end
else
    function GetMerchantItemInfo(i) local g=goods[i] return "x",1,g.price,g.stack or 1,g.stock or -1,true,true,g.cost~=nil,g.currency end
end
function GetMerchantItemCostInfo(i) return #(goods[i].cost or {}) end
function GetMerchantItemCostItem(i,j) local c=goods[i].cost[j] return 1,c[2],c[1],"x" end
function shop(id,list,extra)
    units.npc={name="Kzixx",guid=creature(id),level=30,reaction=5}
    for k,v in pairs(extra or {}) do units.npc[k]=v end
    goods=list
    fire("MERCHANT_SHOW") run(2) fire("MERCHANT_CLOSED") units.npc=nil
end

-- Quests: quest={id=, title=, reward={{link,n}}, choice={{link,n}}, money=, xp=}
quest={id=0,reward={},choice={}}
function GetQuestID() return quest.id end
function GetTitleText() return out(quest.title) end
function GetNumQuestRewards() return #quest.reward end
function GetNumQuestChoices() return #quest.choice end
function GetQuestItemLink(k,i) return out(quest[k][i][1]) end
function GetQuestItemInfo(k,i) return "x",1,quest[k][i][2],4,true end
function GetRewardMoney() return quest.money or 0 end
function GetRewardXP() return quest.xp or 0 end

-- Recipes: {id=, item=, low=, high=, need={{item,n,cold=}}, cold=}. cold: not loaded before that time.
recipes,linked,recipeReads,profession={},false,0,164
local function warm(t) return not t.cold or clock>=t.cold end
if forever then
    C_TradeSkillUI={GetAllRecipeIDs=function() local t={} for i,r in ipairs(recipes) do t[i]=r.id end return t end,
        GetBaseProfessionInfo=function() return {professionID=out(profession)} end,IsTradeSkillLinked=function() return linked end,
        GetRecipeSchematic=function(id)
            recipeReads=recipeReads+1
            for _,r in ipairs(recipes) do if r.id==id and warm(r) then
                local slots={{reagentType=0,quantityRequired=1,reagents={{itemID=99999}}}}
                for _,n in ipairs(r.need) do slots[#slots+1]={reagentType=1,quantityRequired=n[2],reagents={{itemID=warm(n) and out(n[1]) or nil}}} end
                return {recipeID=id,quantityMin=r.low or 1,quantityMax=r.high or 1,outputItemID=r.item and out(r.item),reagentSlotSchematics=slots}
            end end
        end}
else
    function IsTradeSkillLinked() return linked end
    function GetTradeSkillLine() return "Schmiedekunst",300,375 end
    function GetNumTradeSkills() return #recipes end
    function GetTradeSkillRecipeLink(i) recipeReads=recipeReads+1 return recipes[i].id and "|Henchant:"..recipes[i].id.."|h[x]|h" end
    function GetTradeSkillItemLink(i) return recipes[i].item and warm(recipes[i]) and out("|Hitem:"..recipes[i].item.."|h[x]|h") end
    function GetTradeSkillNumMade(i) return recipes[i].low or 1,recipes[i].high or 1 end
    function GetTradeSkillNumReagents(i) return #(recipes[i].need or {}) end
    function GetTradeSkillReagentInfo(i,j) return "x",1,recipes[i].need[j][2],0 end
    function GetTradeSkillReagentItemLink(i,j) return warm(recipes[i].need[j]) and out("|Hitem:"..recipes[i].need[j][1].."|h[x]|h") or nil end
    crafts={}
    function GetCraftDisplaySkillLine() return "Verzauberkunst",300,375 end
    function GetNumCrafts() return #crafts end
    function GetCraftItemLink(i) return out("|Henchant:"..crafts[i].id.."|h[x]|h") end
    function GetCraftNumReagents(i) return #crafts[i].need end
    function GetCraftReagentInfo(i,j) return "x",1,crafts[i].need[j][2],0 end
    function GetCraftReagentItemLink(i,j) return "|Hitem:"..crafts[i].need[j][1].."|h[x]|h" end
end
print=function() error("chat output") end
DEFAULT_CHAT_FRAME=setmetatable({},{__index=function() error("chat output") end})
SendChatMessage,ReloadUI=print,print

-- Helpers for the cases -------------------------------------------------------
function split(row)
    local t={}
    for f in (row.."\t"):gmatch("([^\t]*)\t") do t[#t+1]=(f:gsub("%%(%x%x)",function(h) return string.char(tonumber(h,16)) end)) end
    return t
end
function rows(k) local t={} for i,r in ipairs(OXMRaidFacts[k]) do t[i]=split(r) end return t end
function is(a,b,why) if a~=b then error((why or "").." expected "..tostring(b).." got "..tostring(a),2) end end
-- Fields after seq, context and time, joined with |.
function facts(k,i) local t=rows(k)[i] if t then return table.concat(t,"|",4) end end
function wanted(t) OXMRaidWanted=t end
function noFault() local f=OXMRaidData.status().fault if f then error("fault: "..f,2) end end
-- Everything saved is plain text, and holds nothing about the player.
function clean()
    local function walk(v,path)
        assert(not isHidden(v),"secret saved at "..path)
        if kind(v)=="string" then
            assert(not v:find(player.guid,1,true) and not v:find("0012AB34",1,true),"GUID saved at "..path)
            assert(not v:find("Mira",1,true),"name saved at "..path)
        elseif kind(v)=="table" then for k,x in pairs(v) do walk(k,path.." key") walk(x,path.."."..tostring(k)) end end
    end
    walk(OXMRaidFacts,"file") walk(OXMRaidData.status(),"status")
end
