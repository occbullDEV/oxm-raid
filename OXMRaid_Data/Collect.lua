-- Facts from windows the player opens: gathering and container loot, vendors,
-- quest rewards, recipes, creatures. When in doubt nothing is stored.
-- Creature kills and chests are recorded by OXMRaid itself, not here.
local _,D=...
local read,text,num,whole,plain,secret=D.read,D.text,D.num,D.whole,D.plain,D.secret
local function pick(space,name) return type(space)=="table" and space[name] or _G[name] end

local GetTime=GetTime
local UnitGUID,UnitName,UnitLevel,UnitClassification=UnitGUID,UnitName,UnitLevel,UnitClassification
local UnitPlayerControlled,UnitReaction=UnitPlayerControlled,UnitReaction
local GetInstanceInfo=GetInstanceInfo
local BestMap=C_Map and C_Map.GetBestMapForUnit
local MapPosition=C_Map and C_Map.GetPlayerMapPosition
local GetNumLootItems,GetLootSlotInfo,GetLootSlotLink=GetNumLootItems,GetLootSlotInfo,GetLootSlotLink
local GetLootSlotType,GetLootSourceInfo,IsFishingLoot=GetLootSlotType,GetLootSourceInfo,IsFishingLoot
local SpellName=C_Spell and C_Spell.GetSpellName or GetSpellInfo
local ItemInstant=pick(C_Item,"GetItemInfoInstant")
local ItemGUID=C_Item and C_Item.GetItemGUID
local ContainerItemID=pick(C_Container,"GetContainerItemID")

-- Where the player stands. Inside an instance there are no coordinates.
local function place()
    local _,kind,_,_,_,_,_,instance=read(GetInstanceInfo)
    if not text(kind) then return end
    if kind~="none" then
        instance=whole(instance)
        return instance and -instance or nil
    end
    local map=whole(read(BestMap,"player"))
    if not map then return end
    local pos=read(MapPosition,map,"player")
    local x,y
    if type(pos)=="table" then
        x,y=num(pos.x),num(pos.y)
        if not x and pos.GetXY then x,y=read(pos.GetXY,pos) end
    end
    if not num(x) or not num(y) or x<0 or x>1 or y<0 or y>1 or x==0 and y==0 then return map end
    -- Steps of 5 in 1,000: an area, not a spot.
    return map,math.floor(x*200+.5)*5,math.floor(y*200+.5)*5
end

-- Creatures and objects, once a day. Never a player, a pet or anything a
-- player controls: a mirror image carries its owner's name.
local function sight(guid,how,unit)
    local kind,id=D.source(guid)
    if kind~="npc" and kind~="object" then return end
    if unit and text(read(UnitGUID,unit))~=guid then unit=nil end
    local name,level,class
    if unit and kind=="npc" then
        local controlled=read(UnitPlayerControlled,unit)
        if controlled then return end
        -- Not known during some fights. Then the id is kept without a name.
        if controlled==false then name=D.impersonal((read(UnitName,unit))) end
        level=num(read(UnitLevel,unit))
        class=text(read(UnitClassification,unit))
    elseif unit then name=D.impersonal((read(UnitName,unit))) end
    local map,x,y
    if how~="t" then map,x,y=place() elseif not name then return end
    local seen,day=D.seen.n,D.day()
    local known=kind.."."..id
    local key=known.."."..(map or "")..(name and "" or "?")
    if seen[key]==day or how=="t" and seen[known.."!"]==day then return end
    if not name and seen[known.."."..(map or "")]==day then return end
    if D.add("n",kind,id,name,level,class,map,x,y,how) then
        seen[key]=day
        if name then seen[known.."!"]=day end
    end
end

-- Own spells that open a loot window: action, the skill's id and its spell.
local spells={
    [2575]={"m",186,2575},[2366]={"h",182,2366},[8613]={"s",393,8613},[921]={"p"},
    [13262]={"d",333,7411},[31252]={"g",755,25229},
}
local fishing={"f",356,7620}
local byName,byId,lastCast,window
local opened={}
local openedCount=0
local function castDone(_,_,id)
    if secret(id) then lastCast={at=GetTime()} return end
    id=whole(id)
    if not id then return end
    if not byName then
        byName,byId={},{}
        for spell,action in pairs(spells) do
            byId[spell]=action
            local name=text((read(SpellName,spell)))
            if name then byName[name]=action end
        end
    end
    -- Other ranks share the name, in every language.
    if byId[id]==nil then byId[id]=byName[text((read(SpellName,id))) or ""] or false end
    if byId[id] then lastCast,window={at=GetTime(),spell=byId[id]},nil end
end
local function skillLevel(spell)
    if not spell or not spell[2] then return end
    if GetProfessions and GetProfessionInfo then
        local list={pcall(GetProfessions)}
        for i=2,6 do
            local index=plain(list[i])
            if index then
                local _,_,rank,_,_,_,line=read(GetProfessionInfo,index)
                if line==spell[2] then return whole(rank,1000) end
            end
        end
    elseif GetNumSkillLines and GetSkillLineInfo then
        local name=text((read(SpellName,spell[3])))
        for i=1,name and whole(read(GetNumSkillLines),200) or 0 do
            local label,header,_,rank=read(GetSkillLineInfo,i)
            if label==name and not header then return whole(rank,1000) end
        end
    end
end

-- The item behind an opened container or a disenchant: remembered when the
-- player clicked it in the bag.
local touched={}
local function touch(bag,slot)
    if not D.options().collect or not D.quiet() then return end
    local id=whole(read(ContainerItemID,bag,slot))
    if not id then return end
    local guid
    if ItemGUID and ItemLocation then
        guid=text(read(function() return ItemGUID(ItemLocation:CreateFromBagAndSlot(bag,slot)) end))
    end
    table.insert(touched,1,{id=id,guid=guid,at=GetTime()})
    touched[9]=nil
end
local function touchedItem(guid)
    if ItemGUID and ItemLocation then
        for _,t in ipairs(touched) do if t.guid==guid then return t.id end end
        return
    end
    -- Without item ids from the client only one candidate is certain.
    local id
    for _,t in ipairs(touched) do
        if GetTime()-t.at<=5 then
            if id and id~=t.id then return end
            id=t.id
        end
    end
    return id
end

-- true: a thing, false: coins or currency, nil: the client hides it.
local function slotKind(slot)
    local list={pcall(GetLootSlotInfo,slot)}
    if not list[1] then return end
    for i=4,11 do if i~=6 and i~=7 and secret(list[i]) then return end end
    local kind=GetLootSlotType and whole(read(GetLootSlotType,slot))
    if GetLootSlotType and not kind then return end
    if kind and kind~=1 or list[11] or (num(list[5]) or 0)~=0 then return false end
    return true,list[8]==true or (num(list[9]) or 0)~=0
end
local function questItem(id)
    if not ItemInstant then return true end
    local _,_,_,_,_,class=read(ItemInstant,id)
    return class==nil or class==12
end
local function joined(items)
    local ids={}
    for id in pairs(items) do ids[#ids+1]=id end
    table.sort(ids)
    for i,id in ipairs(ids) do ids[i]=id..":"..items[id] end
    return table.concat(ids,";")
end
local function looted(final)
    -- One decision per window. The game reports each window twice.
    if not window then
        local cast=lastCast and GetTime()-lastCast.at<1.5 and lastCast or nil
        window={cast=cast,spell=cast and cast.spell}
        lastCast=nil
    end
    if window.done then return end
    local ok,fish=pcall(IsFishingLoot)
    local undecided=not ok or secret(fish) or window.cast and not window.spell
    fish=not undecided and fish
    local count=whole(read(GetNumLootItems),500) or 0
    if count==0 then return end
    local found,links,bobber={},{},nil
    for slot=1,count do
        local thing,quest=slotKind(slot)
        local link=text(read(GetLootSlotLink,slot))
        local item=thing and D.item(link)
        if thing==nil or thing and not item then
            if not final then return end
            undecided=true
        end
        if item then links[#links+1]=link end
        local list={read(GetLootSourceInfo,slot)}
        if not text(list[1]) and not fish then undecided=true end
        for i=1,#list,2 do
            local guid,quantity=text(list[i]),whole(list[i+1],1000000)
            if not guid or not quantity then undecided=true else
                bobber=bobber or guid
                local items=found[guid] or {}
                found[guid]=items
                if item and not quest and not questItem(item) then items[item]=(items[item] or 0)+math.max(1,quantity) end
            end
        end
        if fish then
            found.fish=found.fish or {}
            local _,_,quantity=read(GetLootSlotInfo,slot)
            if item and not quest and not questItem(item) then
                found.fish[item]=(found.fish[item] or 0)+math.max(1,whole(quantity,1000000) or 1)
            end
        end
    end
    window.done=true
    for _,link in ipairs(links) do D.see(link,"l") end
    local map,x,y=place()
    local function store(guid,action,kind,id,items,spell)
        local key=guid and guid.."/"..action
        if not id or key and opened[key] then return end
        if D.add("s",action,kind,id,map,x,y,skillLevel(spell),joined(items)) and key then
            if openedCount>=5000 then opened,openedCount={},0 end
            opened[key],openedCount=true,openedCount+1
        end
    end
    if fish then
        store(bobber,"f","map",map and map>0 and map or nil,found.fish,fishing)
        return
    end
    for guid,items in pairs(found) do
        local kind,id=D.source(guid)
        local spell=window.spell
        local action=spell and spell[1]
        if kind and not undecided then
            if kind=="item" then
                if not action then action="o" elseif action~="d" and action~="g" then action=nil end
                id=action and touchedItem(guid)
            elseif action=="d" or action=="g" or kind=="object" and (action=="s" or action=="p") then action=nil end
            if action then store(guid,action,kind,id,items,spell) end
        end
        sight(guid,kind=="object" and spell and "g" or "l","target")
    end
end

-- Vendors: once per creature, build and day.
local MerchantInfo=C_MerchantFrame and C_MerchantFrame.GetItemInfo
local OldMerchantInfo=GetMerchantItemInfo
local GetMerchantNumItems,GetMerchantItemLink=GetMerchantNumItems,GetMerchantItemLink
local CostCount,CostItem=GetMerchantItemCostInfo,GetMerchantItemCostItem
local GetMerchantFilter,filterAll=GetMerchantFilter,LE_LOOT_FILTER_ALL
local visit=0
local function offer(i)
    local price,stack,stock,extended,currency
    if MerchantInfo then
        local info=read(MerchantInfo,i)
        if type(info)~="table" then return end
        price,stack,stock,extended,currency=info.price,info.stackCount,info.numAvailable,info.hasExtendedCost,info.currencyID
    else
        local _
        _,_,price,stack,stock,_,_,extended,currency=read(OldMerchantInfo,i)
    end
    if secret(extended) then return end
    price,stack,stock=whole(price,1e12),whole(stack,100000),num(stock)
    if not price or not stack or not stock then return end
    if (num(currency) or 0)~=0 then return "currency" end
    local cost={}
    if extended then
        local n=whole(read(CostCount,i),10) or 0
        -- Honor and similar prices the client does not list are not guessed.
        if n==0 then return end
        for j=1,n do
            local _,value,link=read(CostItem,i,j)
            value,link=whole(value),text(link)
            local kind,id=nil,D.item(link)
            if id then kind="i" else kind,id="c",link and tonumber(link:match("currency:(%d+)")) end
            if not value or not id then return end
            cost[j]=kind..id.."x"..value
        end
    end
    return price,stack,stock,table.concat(cost,";")
end
local function vendor()
    visit=visit+1
    local mine=visit
    local guid=text(read(UnitGUID,"npc"))
    local kind,id=D.source(guid)
    if kind~="npc" or not D.quiet() then return end
    sight(guid,"v","npc")
    if D.seen.m[tostring(id)]==D.day() then return end
    local reaction=whole(read(UnitReaction,"npc","player"),8)
    local function here() return mine==visit and D.quiet() and text(read(UnitGUID,"npc"))==guid end
    local rows,tries={},0
    local function start()
        if not here() then return end
        local count=whole(read(GetMerchantNumItems),1000) or 0
        local complete,waiting=true,false
        if GetMerchantFilter then complete=filterAll~=nil and read(GetMerchantFilter)==filterAll end
        rows={}
        D.steps(count,20,function(i)
            if not here() then return false end
            local link=text(read(GetMerchantItemLink,i))
            local item=D.item(link)
            local price,stack,stock,cost=offer(i)
            if price=="currency" then return end
            if not item or not price then
                complete=false
                waiting=waiting or not item
                return
            end
            rows[#rows+1]={item,price,stack,stock,cost}
            D.see(link,"v")
        end,function()
            -- Items the client has not loaded yet: ask again, at most twice.
            tries=tries+1
            if waiting and tries<3 then D.after(1,start) return end
            if #rows==0 then return end
            for _,r in ipairs(rows) do
                if not D.add("m",id,r[1],r[2],r[3],r[4],r[5],reaction,complete and 1 or 0) then return end
            end
            D.seen.m[tostring(id)]=D.day()
        end)
    end
    D.after(1,start)
end

-- Quest rewards. The quest text is never read.
local GetQuestID,GetTitleText,QuestItemLink,QuestItemInfo=GetQuestID,GetTitleText,GetQuestItemLink,GetQuestItemInfo
local NumRewards,NumChoices,LootType=GetNumQuestRewards,GetNumQuestChoices,GetQuestItemInfoLootType
local RewardMoney,RewardXP=GetRewardMoney,GetRewardXP
local function rewards(kind,count)
    count=whole(read(count),50)
    if not count then return end
    local list,links={},{}
    for i=1,count do
        if (LootType and read(LootType,kind,i) or 0)==0 then
            local link=text(read(QuestItemLink,kind,i))
            local id=D.item(link)
            local _,_,quantity=read(QuestItemInfo,kind,i)
            quantity=whole(quantity,1000000)
            if not id or not quantity then return end
            list[#list+1]=id..":"..math.max(1,quantity)
            links[#links+1]=link
        end
    end
    return table.concat(list,";"),links
end
local function quest(step)
    local function attempt(id,again)
        if not D.quiet() then return end
        local now=whole(read(GetQuestID))
        if not now or now<1 or id and id~=now then return end
        id=now
        local key=id..step
        if D.seen.q[key] then return end
        local given,links=rewards("reward",NumRewards)
        local choice,more=rewards("choice",NumChoices)
        if not given or not choice then
            if not again then D.after(1,function() attempt(id,true) end) end
            return
        end
        local guid=text(read(UnitGUID,"questnpc")) or text(read(UnitGUID,"npc"))
        local kind,giver=D.source(guid)
        if not giver then kind=nil end
        if D.add("q",id,D.impersonal(read(GetTitleText)),given,choice,whole(read(RewardMoney)),whole(read(RewardXP)),kind,giver,step) then
            D.seen.q[key]=D.day()
        end
        for _,list in ipairs({links,more}) do for _,link in ipairs(list) do D.see(link,"q") end end
        if kind then sight(guid,"q",text(read(UnitGUID,"questnpc"))==guid and "questnpc" or "npc") end
    end
    D.after(0,function() attempt() end)
end

-- Recipes: what a recipe makes and needs. Never which ones someone knows.
local recipeRun=0
local enchanting=333
-- False: something is missing or hidden. Only an enchantment makes no item.
local function recipe(profession,id,result,low,high,reagents)
    if not result and profession~=enchanting or #reagents==0 then return false end
    if D.add("r",profession,id,result or 0,low,high,table.concat(reagents,";"),nil) then D.seen.r[tostring(id)]=D.day() end
end
-- A second after the window opened, or after the fight if it is still open then.
local function whenOpen(fn)
    recipeRun=recipeRun+1
    local mine=recipeRun
    local function try()
        if mine~=recipeRun or D.full() then return end
        if D.quiet() then fn() else D.after(1,try) end
    end
    D.after(1,try)
end
-- Ten a frame. A fight pauses it, closing the window ends it. Recipes the
-- client has not loaded yet are asked for again, at most twice.
local function readRecipes(count,open,one,done)
    recipeRun=recipeRun+1
    local mine,tries,at=recipeRun,1,0
    local list,waiting={},{}
    for i=1,count do list[i]=i end
    local function go()
        if mine~=recipeRun or D.full() then return end
        if not D.quiet() then D.after(1,go) return end
        if not open() then return end
        for _=1,10 do
            at=at+1
            local i=list[at]
            if not i then
                if #waiting==0 or tries>=3 then done() return end
                list,waiting,at,tries=waiting,{},0,tries+1
                D.after(1,go)
                return
            end
            if one(i)==false then waiting[#waiting+1]=i end
        end
        D.after(0,go)
    end
    go()
end
local T=C_TradeSkillUI
local modern=T and T.GetAllRecipeIDs and T.GetRecipeSchematic and T.IsTradeSkillLinked and (T.GetBaseProfessionInfo or T.GetTradeSkillLine)
local doneModern={}
local function modernRecipes()
    for _,name in ipairs({"IsTradeSkillLinked","IsTradeSkillGuild","IsTradeSkillGuildMember","IsNPCCrafting"}) do
        if T[name] then
            local ok,other=pcall(T[name])
            if not ok or secret(other) or other then return end
        end
    end
    local profession
    if T.GetBaseProfessionInfo then
        local info=read(T.GetBaseProfessionInfo)
        profession=type(info)=="table" and whole(info.professionID)
    else profession=whole((read(T.GetTradeSkillLine))) end
    local ids=read(T.GetAllRecipeIDs)
    if not profession or profession<1 or doneModern[profession] or type(ids)~="table" or #ids==0 then return end
    readRecipes(math.min(#ids,5000),function() return true end,function(i)
        local id=whole(ids[i])
        if not id or D.seen.r[tostring(id)] then return end
        local s=read(T.GetRecipeSchematic,id,false)
        if type(s)~="table" then return false end
        local low,high=whole(s.quantityMin,100000),whole(s.quantityMax,100000)
        local slots=plain(s.reagentSlotSchematics)
        if not low or not high or type(slots)~="table" or secret(s.outputItemID) then return false end
        local result=whole(s.outputItemID)
        if result==0 then result=nil end
        local list={}
        for _,slot in ipairs(slots) do
            slot=plain(slot)
            if type(slot)~="table" then return false end
            local kind,need=whole(slot.reagentType),whole(slot.quantityRequired,100000)
            if not kind or not need then return false end
            if kind==1 then
                local options=plain(slot.reagents)
                local first=type(options)=="table" and plain(options[1])
                local item=type(first)=="table" and whole(first.itemID)
                if not item then return false end
                list[#list+1]=item..":"..need
            end
        end
        return recipe(profession,id,result,low,high,list)
    end,function() doneModern[profession]=true end)
end
-- The older windows only name the profession, in the client's language.
local professions={[2259]=171,[2018]=164,[7411]=enchanting,[4036]=202,[2108]=165,[3908]=197,[25229]=755,[2550]=185,[3273]=129,[2656]=186,[2575]=186}
local function professionId(name)
    name=text(name)
    if not name then return end
    for spell,id in pairs(professions) do if text((read(SpellName,spell)))==name then return id end end
end
local function classicRecipes(api)
    -- A client without this function has no windows of other players.
    if api.linked then
        local ok,other=pcall(api.linked)
        if not ok or secret(other) or other then return end
    end
    local profession=professionId((read(api.line)))
    if not profession then return end
    readRecipes(whole(read(api.count),2000) or 0,function() return professionId((read(api.line)))==profession end,function(i)
        local link=text(read(api.recipe,i))
        local id=link and whole(tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)")))
        if not id or D.seen.r[tostring(id)] then return end
        local made=text(read(api.item,i))
        local low,high=1,1
        if api.made then low,high=read(api.made,i) end
        low,high=whole(low,100000),whole(high,100000)
        local n=whole(read(api.reagents,i),20)
        if not made or not low or not high or not n then return false end
        local list={}
        for j=1,n do
            local item=D.item(read(api.reagentLink,i,j))
            local _,_,need=read(api.reagent,i,j)
            need=whole(need,100000)
            if not item or not need then return false end
            list[j]=item..":"..need
        end
        return recipe(profession,id,D.item(made),low,high,list)
    end,function() end)
end
local function complete(api,optional)
    for name in pairs(api.need) do if not api[name] and not (optional and optional[name]) then return end end
    return api
end
local need={line=1,count=1,recipe=1,item=1,reagents=1,reagentLink=1,reagent=1}
local trade=complete({need=need,line=GetTradeSkillLine,count=GetNumTradeSkills,recipe=GetTradeSkillRecipeLink,
    item=GetTradeSkillItemLink,made=GetTradeSkillNumMade,reagents=GetTradeSkillNumReagents,
    reagentLink=GetTradeSkillReagentItemLink,reagent=GetTradeSkillReagentInfo,linked=IsTradeSkillLinked})
local craft=complete({need=need,line=GetCraftDisplaySkillLine,count=GetNumCrafts,recipe=GetCraftRecipeLink or GetCraftItemLink,
    item=GetCraftItemLink,reagents=GetCraftNumReagents,reagentLink=GetCraftReagentItemLink,reagent=GetCraftReagentInfo})

function D.reset()
    window,lastCast,touched=nil,nil,{}
    visit,recipeRun=visit+1,recipeRun+1
end
function D.collect()
    local on=function(event,fn) D.on("collect",event,fn) end
    local canPlace=GetInstanceInfo and BestMap and MapPosition
    if canPlace and GetNumLootItems and GetLootSlotInfo and GetLootSlotLink and GetLootSourceInfo and IsFishingLoot then
        on("LOOT_READY",function() looted(false) end)
        on("LOOT_OPENED",function() looted(true) end)
        on("LOOT_CLOSED",function() window=nil end)
        if SpellName then on("UNIT_SPELLCAST_SUCCEEDED",castDone) end
        if hooksecurefunc and ContainerItemID then
            for _,name in ipairs({"UseContainerItem","PickupContainerItem"}) do
                local function hook(bag,slot) D.guard("bag",touch,bag,slot) end
                if C_Container and C_Container[name] then hooksecurefunc(C_Container,name,hook)
                elseif _G[name] then hooksecurefunc(name,hook) end
            end
        end
    end
    if GetMerchantNumItems and GetMerchantItemLink and (MerchantInfo or OldMerchantInfo) and CostCount and CostItem then
        on("MERCHANT_SHOW",vendor)
        on("MERCHANT_CLOSED",function() visit=visit+1 end)
    end
    if GetQuestID and QuestItemLink and QuestItemInfo and NumRewards and NumChoices then
        on("QUEST_DETAIL",function() quest("d") end)
        on("QUEST_COMPLETE",function() quest("c") end)
    end
    if modern then on("TRADE_SKILL_SHOW",function() whenOpen(modernRecipes) end)
    elseif trade then on("TRADE_SKILL_SHOW",function() whenOpen(function() classicRecipes(trade) end) end) end
    if craft then on("CRAFT_SHOW",function() whenOpen(function() classicRecipes(craft) end) end) end
    if modern or trade or craft then
        local function stop() recipeRun=recipeRun+1 end
        on("TRADE_SKILL_CLOSE",stop)
        on("CRAFT_CLOSE",stop)
    end
    if UnitPlayerControlled and canPlace then
        on("PLAYER_TARGET_CHANGED",function()
            if D.quiet() then sight(text(read(UnitGUID,"target")),"t","target") end
        end)
    end
end
