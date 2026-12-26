local addon,A=...
local L=A.L
local UnitGUID=A.safe.UnitGUID
local _,_,_,version=GetBuildInfo()
A.forever=(WOW_PROJECT_CAMELOT and WOW_PROJECT_ID==WOW_PROJECT_CAMELOT) or (version>=16000 and version<17000)
local function reset()
    A.checkingVote=nil
    A.report,A.reportVisible=nil,nil
    if A.search then A.search.reset() end
    A.resetSync()
    A.clearTrade()
    A.window,A.active,A.drop,A.choice,A.pending,A.selectedRoll=nil,nil,nil,nil,nil,nil
    A.drops,A.rolls={},{}
    A.sweep,A.sweepImport,A.pausePickup=nil,nil,nil
    A.waitingRolls=nil
    A.page,A.step=1,1
end
local livePause
function A.toggleDemo()
    if not A.demo and (A.councilReview or A.loadingCouncil or ((A.policy or A.raidLimits) and A.host())) then
        A.notice(L["Finish the council vote before you practice."])
        return
    end
    if not A.demo and (A.active or A.window or A.pending or A.tradeOpen() or next(A.rolls)) then
        A.notice(L["Close the loot window before you practice."])
        return
    end
    if not A.demo and (A.recovery or A.checkingVote or A.shared or A.received or A.confirmOpen() or A.councilWaiting or next(A.waitingRolls or {})) then
        A.notice(L["Finish the current loot before you practice."])
        return
    end
    A.swapPracticeView(not A.demo)
    if not A.demo then livePause=A.pausePickup end
    reset()
    if A.demo then
        A.demo,A.demoClasses,A.pausePickup,livePause=false,nil,livePause,nil
        A.db=OXMRaidDB
        A.roster()
        A.watchTrades(true)
        A.owed.changed()
        A.cooldowns.updateList()
        A.show("Loot")
        A.notice(L["Practice ended. You are back in the real raid."])
        return
    end
    A.demo=true
    A.watchTrades(true)
    A.db={held={},history={}}
    local lead=A.forever and "Mira Vale" or "Mira"
    local raider=A.forever and "Mira Stone" or "Kato"
    local officer=A.forever and "Kato Dawn" or "Moon"
    A.me,A.guid,A.master,A.window=lead,"demo",true,true
    A.controller,A.leader=lead,lead
    A.units={[lead]="player",[raider]="raid2",[officer]="raid3"}
    A.demoClasses={[lead]="WARRIOR",[raider]="MAGE",[officer]="PRIEST"}
    A.officers={[lead]=true,[officer]=true}
    A.byName,A.short={},{}
    for n in pairs(A.units) do A.byName[A.key(n)]=n A.short[A.key(n)]=n end
    A.import(table.concat({
        '{"wishlists":{"18832":["'..lead..'|1|1|0","'..officer..'(OS)|2|1|0"]}}',
        '{"groups":{"1":"Practice"},"wishlists":{"18832":["'..raider..'|1|1|1"]}}',
        '{"hardreserves":[{"id":2835}],"softreserves":[{"name":"'..raider..'","items":[{"id":2836}]}]}'
    },"\n"),true)
    A.db.plan=A.practicePlan(lead,raider,officer)
    for i=1,2 do
        A.drops[i]={id=A.id(),item=18832,quality=4,slot=i,title="Brutality Blade",source="Master"}
    end
    A.rolls[7]={id=A.id(),item=18832,quality=4,title="Brutality Blade",source="Roll",roll=7}
    A.show("Loot")
    A.notice(L["Practice only. Try a roll, vote, award, Assign later or open Plan."])
end

local function slash(input)
    local cmd=(input or ""):lower():match("^%s*(%S*)")
    if cmd=="demo" then A.toggleDemo()
    elseif cmd=="duties" then
        if A.confirmOpen() then return end
        A.show("Plan")
        if A.received or A.db.plan then A.planIndex.openDuties() end
    elseif cmd=="sync" then A.request() A.checkOwn(true) A.notice(L["Requested a refresh."])
    elseif cmd=="item" then
        A.lookupItem(A.itemInput(input:match("^%s*%S+%s+(.+)$")))
    elseif cmd=="skip" then
        local id=A.itemInput(input:match("^%s*%S+%s+(.+)$"))
        A.show("Settings")
        A.skipPrompt(id)
    elseif cmd=="bag" then
        local b,s=input:match("(%d+)%s+(%d+)$")
        local _,msg=A.fromBag(tonumber(b),tonumber(s))
        A.show("Loot")
        A.notice(msg)
    else
        local pages={tonight="Tonight",check="RaidCheck",cooldowns="Cooldowns",plan="Plan",import="Import",history="History",loot="Loot",trades="Trades",setup="Setup",priorities="Priorities",config="Settings"}
        A.show(pages[cmd])
    end
end

local frame=CreateFrame("Frame")
local events={}
function events.PLAYER_LOGIN()
    -- First, so /oxr still opens the window if a damaged save stops the rest.
    SLASH_OXMRAID1="/oxr"
    SlashCmdList.OXMRAID=slash
    A.locale.init()
    if type(OXMRaidDB)~="table" then OXMRaidDB={} end
    for _,key in ipairs({"history","held"}) do
        if type(OXMRaidDB[key])~="table" then OXMRaidDB[key]={} end
    end
    A.db=OXMRaidDB
    -- Anything but a complete plan or list would raise an error on every page.
    local plan,loot=A.db.plan,A.db.loot
    if type(plan)~="table" or type(plan.pages)~="table" or #plan.pages==0 then A.db.plan=nil end
    if type(loot)~="table" or type(loot.items)~="table" or type(loot.hard)~="table" then A.db.loot=nil end
    -- An item whose trade time runs out is lost for good. Only this player sees the reminder.
    if A.db.tradeAlerts==nil then A.db.tradeAlerts=true end
    A.recorder.init()
    A.site.init()
    A.tonight.init()
    A.owed.init()
    A.recorder.onAskLogging=A.logCard.ask
    A.initItemRoutes()
    A.initRollHistory()
    reset()
    A.loadingCouncil,A.db.savedCouncil,A.councilWaiting=A.db.savedCouncil,nil,nil
    C_ChatInfo.RegisterAddonMessagePrefix(A.prefix)
    A.itemTooltip.install()
    A.minimap.bindings()
    A.minimap.create()
    A.roster()
    A.watchTrades(true)
end
events.ITEM_DATA_LOAD_RESULT=A.loaded
function events.GROUP_ROSTER_UPDATE()
    A.roster(true)
    A.invites.roster()
    A.owed.changed()
    A.raidCheck.roster()
    A.cooldowns.roster()
    A.cooldowns.updateList()
end
events.READY_CHECK=function() A.raidCheck.ready() end
events.PARTY_LOOT_METHOD_CHANGED=A.roster
events.CHAT_MSG_ADDON=A.receive
events.CHAT_MSG_WHISPER=A.whispers.receive
function events.CHAT_MSG_SYSTEM(text)
    A.captureRoll(text)
    A.invites.system(text)
end
function events.CHAT_MSG_LOOT(...) A.lootReceipt(...) A.lootCard.receipt(...) A.tonight.receipt(...) end
function events.PLAYER_LOGOUT()
    A.settleTrade()
    A.checkReturns()
    -- Overwrite any previous raid context even on a non-host or practice save.
    if OXMRaidDB then
        OXMRaidDB.watchSource=false
        if not A.demo and A.db==OXMRaidDB and IsInRaid() and A.host() and A.liveHost()
            and A.guid and UnitGUID("player")==A.guid then
            local instance,kind=GetInstanceInfo()
            if kind=="raid" and type(instance)=="string" and instance~="" then
                OXMRaidDB.watchSource={host=A.guid,instance=instance,at=time(),splitScope=A.splitScope()}
            end
        end
    end
    A.saveSync()
    A.saveCouncil()
    A.saveVote()
    -- BAG_UPDATE_DELAYED may still be queued. Only finalize a pickup
    -- already acknowledged by a slot clear or personal roll receipt.
    A.checkBags(true)
    A.group.bagChanged(true)
    A.savePickups()
    A.cooldowns.save()
end
events.TRADE_SHOW=A.tradeShow
events.TRADE_PLAYER_ITEM_CHANGED=A.tradeChanged
events.TRADE_ACCEPT_UPDATE=A.tradeUpdate
events.TRADE_CLOSED=A.tradeClosed
events.UI_INFO_MESSAGE=A.tradeMessage
events.LOOT_OPENED=A.lootOpened
events.LOOT_CLOSED=A.lootClosed
events.LOOT_SLOT_CLEARED=A.cleared
events.LOOT_SLOT_CHANGED=A.recheckCandidates
function events.UNIT_CONNECTION(unit)
    if not A.units[A.unitName(unit)] then return end
    A.planIndex.connectionChanged()
    A.raidCheck.roster()
    if A.active then A.recheckCandidates() end
    A.owed.changed()
    A.invalidate()
end
function events.BAG_UPDATE_DELAYED()
    A.checkBags()
    A.group.bagChanged()
    A.checkReturns()
    A.bagsChanged()
end
function events.PLAYER_REGEN_DISABLED()
    if next(A.db.held) then A.bagsChanged() end
    A.invites.combat(true)
    A.raidCheck.combat(true)
    A.cooldowns.combat(true)
    A.logCard.update()
end
function events.PLAYER_REGEN_ENABLED()
    if A.rosterLater then A.roster() end
    if next(A.db.held) then A.bagsChanged() end
    A.lootCard.update()
    A.owed.changed()
    A.invites.combat(false)
    A.raidCheck.combat(false)
    A.cooldowns.combat(false)
    A.swaps.combat()
end
function events.START_LOOT_ROLL(id,duration) A.rollStart(id,duration) end
function events.CANCEL_LOOT_ROLL(id) A.group.cancel(id) A.rolls[id]=nil A.syncChanged("round") end
function events.ENCOUNTER_START(id,name)
    local _,page=A.encounterPage(id,name)
    if page then A.followEncounter(page.title) end
end
function events.ENCOUNTER_END(id,name,_,_,success) A.swaps.ended(id,name,success) end
function events.PLAYER_ENTERING_WORLD(isInitialLogin,isReloadingUi)
    A.roster()
    A.checkReturns()
    A.restoreCouncil(isReloadingUi)
    if IsInGroup() then A.request() end
    A.resumeSync(isReloadingUi,isInitialLogin)
    A.tonight.entered(isInitialLogin)
    A.cooldowns.roster()
    A.cooldowns.restore(isReloadingUi)
    A.cooldowns.updateList()
    if isInitialLogin or isReloadingUi then
        A.group.restore(isReloadingUi)
        A.offerVote(isReloadingUi)
        local pickup,more=A.db.reviewPickup,A.db.morePickups
        A.db.reviewPickup,A.db.morePickups=nil,nil
        local t=A.restorePickup(isReloadingUi and pickup,isReloadingUi and more)
        if t then
            local n=#A.pickupReviews()
            A.notice(n>1 and (L("{1} pickups need review. Open /oxr loot and choose Review pickups.",n))
                or (L("Pickup #{1} needs review. Open /oxr loot and choose Review pickup.",t.item)))
        elseif isReloadingUi and type(pickup)=="table" and not pickup.host and type(pickup.item)=="number"
            and type(pickup.at)=="number" and math.abs(GetServerTime()-pickup.at)<90 then
            A.notice(L("Pickup #{1} needs review. Open /oxr loot and choose Browse bags.",pickup.item))
        end
    end
end
-- The recorder also needs events the loot code has no use for.
for _,event in ipairs(A.recorder.events) do events[event]=events[event] or function() end end
for event in pairs(events) do
    if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid(event) then frame:RegisterEvent(event) end
end
-- Only this player's casts. Those of the raid go to the cooldowns below.
if frame.RegisterUnitEvent then frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED","player") end
frame:SetScript("OnEvent",function(_,event,...)
    -- First, as opening a window can loot junk at once. Practice does not
    -- stop a real pull from being recorded.
    if A.db then A.recorder.event(event,...) end
    if event=="UNIT_SPELLCAST_SUCCEEDED" then return end
    -- Who asked can be hidden. That somebody asked is enough.
    if event=="READY_CHECK" then if A.db and not A.demo then A.raidCheck.ready() end return end
    -- Nothing below can act on a value the game hides, and touching it errors.
    if A.safe.any(...) then return end
    if event=="PLAYER_LOGIN" or (A.db and not A.demo) then
        events[event](...)
        A.site.event(event)
    end
end)

-- The casts of the raid for the cooldown list. One look into a table each,
-- without the combat log and its many lines. A hidden cast is told apart there.
local casts=CreateFrame("Frame")
casts:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
casts:RegisterEvent("ENCOUNTER_END")
casts:SetScript("OnEvent",function(_,event,unit,_,spell,_,success)
    if not A.db or A.demo then return end
    if event=="ENCOUNTER_END" then A.cooldowns.bossOver(A.safe.plain(success)==1) else A.cooldowns.cast(unit,spell) end
end)
