import { Lua } from 'wasmoon-lua5.1'
import { readFileSync } from 'node:fs'
import assert from 'node:assert/strict'

// Fresh addon state for every case. The facade emits clicks, server events and
// bag snapshots independently so that a command never implies its own success.
const read = f => readFileSync(f, 'utf8')
const files = read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f => f.endsWith('.lua'))
const setup = `
print=function() end
fire("PLAYER_LOGIN")
advance(1)
local target=A.forever and "Mira Stone" or "Kato"
local other=A.forever and "Kato Dawn" or "Moon-West"
local variant=link:gsub("18832:0:0","18832:0:0:0:0:0:-19")
candidate=target
LOOT_ITEM,LOOT_ITEM_SELF="%s receives loot: %s.","You receive loot: %s."
local function start()
    fire("LOOT_OPENED",false)
    assert(A.open(A.drops[1]))
    return A.drop
end
local function hold(i,recipient)
    bag[i]="copy"..i
    assert(A.fromBag(0,i))
    for _,d in pairs(A.db.held) do
        if d.guid==bag[i] then
            if recipient then assert(A.open(d) and A.give(recipient,false,"MS")) end
            return d
        end
    end
    error("Item missing")
end
local function beginTrade()
    tradeIndex,tradeLink=2,link
    fire("TRADE_SHOW")
    fire("TRADE_ACCEPT_UPDATE",1,1)
end
local function finishTrade()
    fire("TRADE_CLOSED")
    fire("UI_INFO_MESSAGE",LE_GAME_ERR_TRADE_COMPLETE)
end
local function metadata(class,sub,bind,quality)
    C_Item.GetItemInfo=function()
        return "Item",nil,quality or 4,nil,nil,nil,nil,1,nil,nil,nil,class,sub,bind
    end
end
local function group()
    GetLootMethod=function() return "group" end
    fire("PARTY_LOOT_METHOD_CHANGED")
    LOOT_ITEM,LOOT_ITEM_SELF="%s receives loot: %s.","You receive loot: %s."
    fire("START_LOOT_ROLL",21,60000)
    return A.rolls[21]
end
`
const openOffer = `
    local d=hold(1,target)
    tradeIndex=2
    local combat,shift,hidden,cursor,pickup,placed
    TradeFrame={IsShown=function() return not hidden end}
    InCombatLockdown=function() return combat end
    IsModifierKeyDown=function() return shift end
    local links={}
    GetTradePlayerItemLink=function(i) return links[i] end
    GetTradePlayerItemInfo=function(i) return links[i] end
    GetCursorInfo=function() if cursor then return "item",cursor end end
    ClearCursor=function() cursor=nil end
    C_Container.PickupContainerItem=function(b,s) assert(b==0) pickup=bag[s] cursor=d.item end
    ClickTradeButton=function(i) placed=i cursor=nil end
    fire("TRADE_SHOW")
    local key=assert(A.offerKey(d))
`
const cases = {
  councilDecision: read('tests/decision.lua'),
  raidTotals: read('tests/totals.lua'),
  stageMovedCopy: openOffer+`
    bag[1],bag[3]="second",bag[1]
    links[1]="item:2835"
    assert(A.stageTrade(d,key) and pickup=="copy1" and placed==2)
    assert(not A.offerKey(d) and not A.stageTrade(d,key))
    links[2]=link
    fire("TRADE_PLAYER_ITEM_CHANGED",2)
    advance(3)
    assert(not A.offerKey(d) and #A.db.history==0 and not d.partner)
    fire("TRADE_ACCEPT_UPDATE",1,1)
    bag[3]=nil
    finishTrade()
    advance(3)
    assert(d.partner==target and #A.db.history==0)
    assert(A.verify(d) and #A.db.history==1 and bag[1]=="second")
  `,
  preventUnsafeStage: openOffer+`
    combat=true assert(not A.stageTrade(d,key)) combat=false
    shift=true assert(not A.stageTrade(d,key)) shift=false
    hidden=true assert(not A.stageTrade(d,key)) hidden=false
    cursor=17 assert(not A.stageTrade(d,key) and cursor==17) cursor=nil
    tradeIndex=3 assert(not A.stageTrade(d,key)) tradeIndex=2
    assert(not A.offerKey(d) and A.tradeStatus()=="stop")
    fire("TRADE_CLOSED") fire("TRADE_SHOW") key=assert(A.offerKey(d))
    local old=UnitGUID
    UnitGUID=function(u) if u=="NPC" then return "Player-1-77" end return old(u) end
    assert(not A.stageTrade(d,key)) UnitGUID=old
    assert(not A.offerKey(d) and A.tradeStatus()=="stop")
    fire("TRADE_CLOSED") fire("TRADE_SHOW") key=assert(A.offerKey(d))
    d.award.recipientGUID=nil assert(not A.stageTrade(d,key)) d.award.recipientGUID=old("NPC")
    bag[1]="other" assert(not A.stageTrade(d,key)) bag[1]=d.guid
    local info=C_Container.GetContainerItemInfo
    local lock=true
    C_Container.GetContainerItemInfo=function(...)
        local r=info(...) if r then r.isLocked=lock r.isBound=true end return r
    end
    assert(not A.stageTrade(d,key)) lock=false assert(not A.stageTrade(d,key))
    C_Container.GetContainerItemInfo=info
    links[4]=link assert(not A.stageTrade(d,key))
    for i=1,6 do links[i]="item:2835" end
    assert(not A.stageTrade(d,key))
    links={}
    fire("TRADE_ACCEPT_UPDATE",0,1)
    assert(not A.offerKey(d) and not A.stageTrade(d,key))
    fire("TRADE_ACCEPT_UPDATE",0,0)
    assert(A.offerKey(d) and not A.stageTrade(d,key))
    key=A.offerKey(d)
    fire("TRADE_CLOSED") fire("TRADE_SHOW")
    assert(not A.stageTrade(d,key) and not pickup and not placed and #A.db.history==0)
  `,
  failedStage: openOffer+`
    ClickTradeButton=function() error("blocked") end
    assert(not A.stageTrade(d,key) and not cursor)
    ClickTradeButton=function() placed=true end
    C_Container.PickupContainerItem=function() cursor=2835 end
    assert(not A.stageTrade(d,key) and not placed and not cursor)
    C_Container.PickupContainerItem=function() cursor=d.item tradeIndex=3 end
    assert(not A.stageTrade(d,key) and not placed and not cursor)
    tradeIndex=2
    C_Container.PickupContainerItem=function() cursor=d.item links[1]="item:123" end
    assert(not A.stageTrade(d,key) and not placed and not cursor and #A.db.history==0)
  `,
  tradeClick: openOffer+`
    ClickTradeButton=function(i) placed=i links[i]=link cursor=nil fire("TRADE_PLAYER_ITEM_CHANGED",i) end
    A.show("Trades")
    click("Add to trade")
    assert(placed==1 and not cursor and A.tradeStatus()=="match" and not A.offerKey(d))
    fire("TRADE_CLOSED")
    advance(3)
    assert(bag[1]==d.guid and not d.partner and #A.db.history==0)
  `,
  liveRecipientChanged: `
    start()
    local old=UnitGUID
    UnitGUID=function(u) return index(u)==2 and "Player-1-777" or old(u) end
    assert(not A.action(target,A.active.id,"reply","BIS"))
    assert(not A.respond("vote",target) and not A.give(target,false,"MS") and #given==0)
    fire("GROUP_ROSTER_UPDATE")
    assert(A.give(target,false,"MS") and #given==1)
  `,
  calledReplacement: `
    local d=group()
    assert(A.open(d) and A.group.call(A.active,target,false,"MS"))
    local old=UnitGUID
    UnitGUID=function(u) return index(u)==2 and "Player-1-777" or old(u) end
    fire("GROUP_ROSTER_UPDATE")
    assert(not A.active)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    assert(not next(A.db.held) and #A.db.history==0 and #rolled==0)
  `,
  receiptBeforeEvent: `
    local d=group()
    assert(A.open(d) and A.group.call(A.active,target,false,"MS"))
    local old=UnitGUID
    UnitGUID=function(u) return index(u)==2 and "Player-1-777" or old(u) end
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    assert(not A.active and not next(A.db.held) and #A.db.history==0)
  `,
  directReplacement: `
    local d=start()
    assert(A.give(target,false,"MS"))
    fire("LOOT_SLOT_CLEARED",1)
    local old=UnitGUID
    UnitGUID=function(u) return index(u)==2 and "Player-1-777" or old(u) end
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    UnitGUID=old
    advance(6)
    assert(not A.verify(d,true) and #A.db.history==0)
  `,
  tradeReplacement: `
    local d=hold(1,target)
    local old=UnitGUID
    UnitGUID=function(u) return index(u)==2 and "Player-1-777" or old(u) end
    fire("GROUP_ROSTER_UPDATE")
    beginTrade()
    assert(A.tradeStatus()=="stop")
    bag[1]=nil
    finishTrade()
    UnitGUID=old
    assert(A.tradeRows()[1].state=="Player changed" and not A.verify(d,true) and #A.db.history==0)
  `,
  tradePartnerChangedGUID: `
    local d,e=hold(1,target),hold(2,other)
    tradeIndex,tradeLink=2,link
    local old=UnitGUID
    UnitGUID=function(u) if u=="NPC" then return "Player-1-777" end return old(u) end
    fire("TRADE_SHOW")
    assert(A.tradeStatus()=="stop")
    UnitGUID=old
    fire("TRADE_ACCEPT_UPDATE",1,1)
    assert(A.tradeStatus()=="stop","partner warning disappeared on accept")
    bag[1]=nil
    finishTrade()
    advance(4)
    assert(d.tradeConflict and not d.partner and not A.verify(d,true) and #A.db.history==0)
    assert(not e.tradeConflict and not e.partner and A.tradeRows()[2].state=="To trade")
  `,
  tradePartnerSwitchReceipt: `
    local d=hold(1,target)
    tradeIndex,tradeLink=3,link
    fire("TRADE_SHOW")
    tradeIndex=2
    fire("TRADE_PLAYER_ITEM_CHANGED",1)
    fire("TRADE_ACCEPT_UPDATE",1,1)
    bag[1]=nil
    finishTrade()
    assert(not A.verify(d,true) and #A.db.history==0,"credited a different partner")
    assert(A.tradeRows()[1].state=="Partner changed")
  `,
  stagePartnerSwitch: openOffer+`
    tradeIndex=3 fire("TRADE_ACCEPT_UPDATE",0,0)
    tradeIndex=2 fire("TRADE_ACCEPT_UPDATE",0,0)
    assert(not A.offerKey(d) and not A.stageTrade(d,key) and not pickup)
    fire("TRADE_CLOSED") fire("TRADE_SHOW")
    assert(A.offerKey(d) and not A.stageTrade(d,key))
    assert(A.stageTrade(d,A.offerKey(d)))
  `,
  tradeNameOnly: `
    local d=hold(1,target)
    tradeLink=link
    TradeFrameRecipientNameText={GetText=function() return target.." (*)" end}
    fire("TRADE_SHOW")
    fire("TRADE_ACCEPT_UPDATE",1,1)
    assert(A.tradeStatus()=="check","trade label is not a character ID")
    bag[1]=nil
    finishTrade()
    assert(A.tradeRows()[1].state=="Confirm in game")
    local ok,_,why=A.verify(d)
    assert(not ok and why=="unobserved" and #A.db.history==0)
    assert(A.verify(d,true) and A.db.history[1].manual)
  `,
  tradeLostGUID: `
    local d=hold(1,target)
    tradeIndex,tradeLink=2,link
    fire("TRADE_SHOW")
    assert(A.tradeStatus()=="match")
    local old=UnitGUID
    UnitGUID=function(u) if u=="NPC" then return "" end return old(u) end
    fire("TRADE_ACCEPT_UPDATE",1,1)
    bag[1]=nil
    finishTrade()
    assert(not A.verify(d) and A.verify(d,true) and A.db.history[1].manual)
  `,
  tradeWrongThenMissingID: `
    local d=hold(1,target)
    tradeIndex,tradeLink=2,link
    local old=UnitGUID
    local bad="Player-1-777"
    UnitGUID=function(u) if u=="NPC" then return bad end return old(u) end
    fire("TRADE_SHOW")
    assert(A.tradeStatus()=="stop")
    bad=nil
    fire("TRADE_ACCEPT_UPDATE",1,1)
    assert(A.tradeStatus()=="stop","missing ID hid an earlier recipient mismatch")
    bag[1]=nil
    finishTrade()
    assert(not A.verify(d,true) and #A.db.history==0)
  `,
  tradePartnerLateID: `
    local d=hold(1,target)
    TradeFrameRecipientNameText={GetText=function() return target end}
    tradeLink=link
    fire("TRADE_SHOW")
    tradeIndex=2
    fire("TRADE_ACCEPT_UPDATE",1,1)
    assert(A.tradeStatus()=="match")
    bag[1]=nil
    finishTrade()
    assert(A.verify(d) and not A.db.history[1].manual)
  `,
  tradePartnerOutsideRaid: `
    local d=hold(1,target)
    local old=UnitGUID
    UnitGUID=function(u) return u=="NPC" and "Player-1-777" or old(u) end
    beginTrade()
    assert(A.tradeStatus()=="stop")
    bag[1]=nil
    finishTrade()
    assert(not A.verify(d,true) and #A.db.history==0)
  `,
  collectPolicy: `
    local d=start()
    local function blocked(expected)
        local ok,why=A.give(nil,true)
        assert(not ok and why:find(expected,1,true) and not A.pending and #given==0,why)
    end
    C_Item.GetItemInfo=function() end
    blocked("Unknown binding")
    C_Item.GetItemInfo=function() error("unavailable") end
    blocked("Unknown binding")
    metadata(2,7,nil)
    blocked("Unknown binding")
    metadata(2,7,2,5)
    blocked("Legendary")
    for _,bind in ipairs({4,5,7,8,9,15}) do
        metadata(2,7,bind)
        blocked(bind<6 and "Quest" or "Restricted")
    end
    metadata(12,0,0)
    blocked("Quest")
    metadata(15,2,2)
    blocked("Companion")
    metadata(7,0,1)
    blocked("Binds on pickup")
    metadata(9,0,0)
    assert(not A.directOnly(d))
    metadata(9,0,1)
    blocked("Recipe")
    assert(A.give(target,false,"MS") and #given==1)
  `,
  pickupGear: `
    local d=start()
    metadata(4,1,1)
    local why,caution=A.directOnly(d)
    assert(not why and caution:find("pickup"))
    assert(A.give(nil,true) and #given==1)
  `,
  groupBinding: `
    local d=group()
    assert(A.open(d))
    metadata(9,0,0)
    assert(not A.group.call(A.active,A.me,true) and not d.before)
    metadata(4,1,1)
    assert(not A.directOnly(d))
    metadata(4,1,7)
    assert(not A.group.call(A.active,A.me,true) and not A.active.call)
    assert(A.group.call(A.active,target,false,"MS") and #rolled==0)
  `,
  bagBinding: `
    local d=hold(1)
    local get=C_Container.GetContainerItemInfo
    local state
    C_Container.GetContainerItemInfo=function(...)
        local item=get(...)
        if item then item.isBound=state end
        return item
    end
    assert(A.open(d))
    local function blocked(text)
        local ok,msg=A.give(target,false,"MS")
        assert(not ok and msg:find(text) and not d.award and #A.db.history==0,msg)
    end
    blocked("Binding unknown")
    C_Item.IsBound=function() error("unavailable") end
    blocked("Binding unknown")
    state=false
    C_Item.IsBound=function(loc) assert(loc==1) return true end
    blocked("Bound")
    state=true
    C_Item.IsBound=function() return false end
    blocked("Bound")
    BIND_TRADE_TIME_REMAINING="Remaining %s."
    C_TooltipInfo={GetBagItem=function() return {lines={{leftText="Remaining 0 min 0 sec."}}} end}
    blocked("Bound")
    C_TooltipInfo.GetBagItem=function() error("missing") end
    blocked("Bound")
    assert(A.give(A.me,false,"MS") and A.verify(d))
  `,
  reviewedBagCopy: `
    local first,second=hold(1),hold(2)
    assert(A.open(first))
    local ok,_,item=A.checkHeld(first,target)
    assert(ok and item.slot==1)
    local reviewed=A.reviewDecision(A.active,target,item)
    assert(not A.reviewChange(reviewed))
    bag[1],bag[2]=bag[2],bag[1]
    assert(A.reviewChange(reviewed)=="Bag copy moved.")
    assert(not first.award and not second.award and #A.db.history==0)
    local ready,_,moved=A.checkHeld(first,target)
    assert(ready and moved.slot==2)
    assert(not A.reviewChange(A.reviewDecision(A.active,target,moved)))
    assert(A.give(target,false,"MS") and first.award and not second.award)
  `,
  bagTimersByGUID: `
    local first,second=hold(1),hold(2)
    C_Item.IsBound=function() return true end
    BIND_TRADE_TIME_REMAINING="Noch %1$s."
    C_TooltipInfo={GetBagItem=function(b,s)
        if bag[s]==second.guid then return {lines={{leftText="Noch 20 Min."}}} end
    end}
    bag[1],bag[2]=bag[2],bag[1]
    assert(A.open(first) and not A.give(target,false,"MS") and not first.award)
    A.close()
    assert(A.open(second))
    InCombatLockdown=function() return true end
    assert(not A.give(target,false,"MS") and not second.award)
    InCombatLockdown=function() return false end
    assert(A.give(target,false,"MS") and second.award and #A.db.history==0)
  `,
  junkBinding: `
    A.db.junk=true
    assert(A.import('{"softreserves":[],"hardreserves":[{"id":123}]}'))
    local function scan(reason)
        fire("LOOT_OPENED",false)
        assert(#auto==0 and A.sweep[4].reason==reason,A.sweep[4].reason)
        fire("LOOT_CLOSED")
    end
    metadata(7,0,1,1)
    scan("Binds on pickup")
    metadata(7,0,nil,1)
    scan("Unknown binding")
    metadata(7,0,0,5)
    scan("Legendary or higher")
    local calls=0
    C_Item.GetItemInfo=function()
        calls=calls+1
        return "Test",nil,1,nil,nil,nil,nil,1,nil,nil,nil,7,0,calls==1 and 0 or 1
    end
    scan("Binds on pickup")
    assert(calls==2)
  `,
  reasonRequired: `
    assert(A.import('{"wishlists":{"18832":["'..target..'(OS)|1|1|0"]}}'))
    local d=start()
    local r=A.active
    assert(r.tiers[target].os)
    assert(not A.give(target,false) and not A.give(target,false,"Pass"))
    assert(A.action(target,r.id,"reply","Pass"))
    assert(not A.give(target,false) and not A.give(target,false,"Waiting"))
    assert(not A.pending and #given==0)
    assert(A.give(target,false,"Bank"))
    fire("LOOT_SLOT_CLEARED",1)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    assert(not A.pendingCopies(18832)[target])
    assert(A.verify(d) and #A.db.history==1)
    local row=A.db.history[1]
    assert(row.reply=="Pass" and row.response=="Bank" and row.receipt==target)
    for _,fmt in ipairs({"RC","Gargul","Nota"}) do
        assert(not A.export(fmt):find(target,1,true))
    end
  `,
  groupOverride: `
    local d=group()
    assert(A.open(d))
    local r=A.active
    assert(not A.group.call(r,target,false) and not r.call and not d.expected)
    assert(A.group.call(r,target,false,"OS") and #rolled==0)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    assert(A.verify(d))
    local row=A.db.history[1]
    assert(row.reply=="Waiting" and row.response=="OS")
    assert(A.export("RC"):find(",OS,",1,true) and A.export("Gargul"):find(",18832,1,",1,true))
  `,
  restrictedDefaults: `
    local d=start()
    local r=A.active
    assert(A.action(target,r.id,"reply","MS"))
    assert(A.defaultReason(r,target)=="MS")
    for _,key in ipairs({"hard","stale","conflict","preassigned"}) do
        r[key]=true
        assert(not A.give(target,false) and #given==0,key)
        r[key]=nil
    end
    r.copies[target]=1
    assert(not A.give(target,false) and #given==0)
    assert(A.give(target,false,"OS") and A.pending.award.reply=="MS" and A.pending.award.response=="OS")
  `,
  tradeDisenchant: `
    local d=hold(1)
    assert(A.open(d) and not A.give(target,false) and not d.award)
    assert(A.give(target,false,"DE") and not A.verify(d))
    beginTrade()
    bag[1]=nil
    finishTrade()
    advance(1)
    assert(A.verify(d) and A.db.history[1].response=="DE" and A.db.history[1].partner==target)
    assert(not A.export("Gargul"):find(target,1,true))
  `,
  splitLoot: `
    local first,second=string.rep("a",64),string.rep("b",64)
    local function plan(tag)
        local scope=tag and ',"splitScope":"'..tag..'"' or ""
        return '{"version":3,"scope":"raid","addon":1,"incomplete":0'..scope..',"assignments":[{"bossName":"Garr","sections":[{"sectionType":"slot","title":"Tank","slots":[{"player":"'..A.me..'"}]}]}]}'
    end
    local loot='{"wishlists":{"18832":["'..target..'|1|1|1"]},"groups":{"1":"Lab"}}'
    assert(A.import(loot) and A.import(plan()) and A.freshPriorities())
    assert(A.import(plan(first)) and A.db.stale and not A.freshPriorities())
    assert(A.import(loot) and A.db.loot.planScope==first)
    local d=start()
    assert(A.active.tiers[target].saved and A.action(target,A.active.id,"reply","MS"))
    local draft=plan(second).."\\n"..loot
    local preview=assert(A.previewImport(draft,true))
    preview.scope="loot"
    assert(not preview.apply(draft) and A.db.loot.planScope==first and A.freshPriorities())
    assert(A.import(plan(second).."\\n"..loot,true))
    assert(A.splitScope()==second and A.db.loot.planScope==second and A.freshPriorities())
    assert(A.active.replies[target] and A.active.splitIssue and A.active.stale and not next(A.active.tiers))
    assert(not A.copyPool(d.item))
    assert(not A.defaultReason(A.active,target))
    A.close()
    assert(A.import(plan()) and A.db.stale and A.db.loot.splitChanged)
    assert(A.import(plan(second)) and A.db.stale)
    assert(A.import(loot.."\\n"..plan(),true) and A.freshPriorities() and not A.db.loot.planScope)
    assert(select(3,A.dropClaims(d))=="Other raid group")
    local getLink=GetLootRollItemLink
    GetLootRollItemLink=function() end
    assert(not group())
    GetLootRollItemLink=getLink
    assert(A.import(plan(first)) and A.import(loot))
    advance(.2)
    assert(A.rolls[21] and not A.rolls[21].splitScope and select(3,A.dropClaims(A.rolls[21]))=="Other raid group")
    assert(A.import(plan()))
    A.received=A.plan({version=3,scope="raid",addon=1,incomplete=0,splitScope=first,assignments={{bossName="Garr",sections={{sectionType="slot",title="Tank",slots={{player=A.me}}}}}}})
    assert(A.import(loot) and A.freshPriorities())
    A.resetSync()
    assert(not A.received and A.db.loot.splitChanged and A.db.stale and not A.freshPriorities())
  `,
  watchSplit: `
    function GetInstanceInfo() return "Molten Core","raid" end
    local first,second=string.rep("a",64),string.rep("a",63).."b"
    local function plan(scope)
        return A.plan({version=3,scope="raid",addon=1,incomplete=0,splitScope=scope,
            assignments={{bossName="Garr",sections={{sectionType="slot",title="Tank",slots={{player=A.me}}}}}}})
    end
    assert(not pcall(plan,"bad"))
    A.db.plan=plan(first)
    assert(A.db.plan.splitScope==first)
    local d=start()
    assert(d.splitScope==first)
    assert(A.action(target,A.active.id,"reply","MS"))
    assert(A.give(target,false,"MS"))
    fire("LOOT_SLOT_CLEARED",1)
    A.received=plan(second)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    assert(A.verify(d) and A.db.history[1].splitScope==first)
    assert(hold(1).splitScope==second)
    fire("PLAYER_LOGOUT")
    assert(OXMRaidDB.watchSource.splitScope==second)
    for _,fmt in ipairs({"RC","Gargul","Nota"}) do
        assert(not A.export(fmt):find(first,1,true))
    end
  `,
  watchGroupSplit: `
    A.db.plan={splitScope=string.rep("b",64),pages={}}
    local d=group()
    assert(d and d.splitScope==A.db.plan.splitScope)
  `,
  watchSource: `
    function GetInstanceInfo() return "Molten Core","raid" end
    fire("PLAYER_LOGOUT")
    local marker=OXMRaidDB.watchSource
    assert(marker and marker.host==A.guid and marker.instance=="Molten Core" and marker.at==time())
    assert(#OXMRaidDB.history==0)
    function GetInstanceInfo() return "Dungeon","party" end
    fire("PLAYER_LOGOUT")
    assert(OXMRaidDB.watchSource==false)
    function GetInstanceInfo() return "Molten Core","raid" end
    fire("PLAYER_LOGOUT")
    assert(OXMRaidDB.watchSource)
    function C_PartyInfo.GetLootMethod() return "master",nil,2 end
    GetLootMethod=C_PartyInfo.GetLootMethod
    fire("PLAYER_LOGOUT")
    assert(OXMRaidDB.watchSource==false)
  `,
  pagedExport: `
    local function append(i)
        local reason=i==3 and "Bank" or i==253 and "DE" or "MS"
        A.db.history[i]={id="batch-"..i,item=i,title="Test "..i,at=time(),player=target,
            class="MAGE",response=reason,votes=0,uploaded=i==1 and 9 or nil}
    end
    for i=1,503 do append(i) end
    A.show("History")
    click('Show: not sent')
    click('Copy for oxm.gg')
    local edit
    for _,f in ipairs(frames) do
        if type(f.text)=="string" and f.text:match("^player,date") then edit=f end
    end
    assert(edit and edit:GetText()==A.export("RC",1,251))
    append(504)
    A.refresh()
    click('Next part')
    assert(edit:GetText()==A.export("RC",252,502))
    click("Gargul")
    assert(edit:GetText()==A.export("Gargul",252,502))
    click('Next part')
    assert(edit:GetText()==A.export("Gargul",503,503))
    click("Nota")
    assert(edit:GetText()==A.export("Nota",503,503))
    click("Previous")
    click('RCLootCouncil')
    assert(edit:GetText()==A.export("RC",252,502))
    click('Mark as sent')
    A.db.history[252].player="Changed"
    click("Confirm")
    assert(not A.db.lastUpload and not A.db.history[252].uploaded)
    A.db.history[252].player=target
    click('Mark as sent')
    click("Confirm")
    assert(A.db.lastUpload)
    for i,row in ipairs(A.db.history) do
        assert((row.uploaded~=nil)==(i==1 or i>=252 and i<=502 and i~=253))
    end
    click("Undo mark")
    click("Confirm")
    assert(A.db.history[1].uploaded==9 and not A.db.history[502].uploaded)
  `,
  correctAward: `
    local function row(i,sent)
        A.db.history[i]={id="fix-"..i,item=18832,title="Blade",at=time(),player=target,class="MAGE",
            response="MS",votes=1,uploaded=sent}
        return A.db.history[i]
    end
    local first,second=row(1),row(2,true)
    A.show("History")
    -- The list never changes an award by itself. The page asks first.
    for _,f in ipairs(frames) do
        if visible==nil and f.oxAction and tostring(f.oxAction):find("award/fix-1",1,true) then f.callback() break end
    end
    click("Reason")
    click("Off spec")
    assert(first.response=="MS","changed before the confirmation")
    click("Change it")
    assert(first.response=="OS" and first.player==target and A.export("RC"):find(",OS,",1,true))
    local fix=first.fixes[1]
    assert(#first.fixes==1 and fix.field=="response" and fix.was=="MS" and fix.now=="OS" and fix.by==A.me and fix.at and not fix.sent)
    click("Player")
    click(A.me)
    click("Change it")
    assert(first.player==A.me and #first.fixes==2 and first.fixes[2].was==target)
    click("Delete award")
    assert(#A.db.history==2)
    click("Delete it")
    assert(#A.db.history==1 and A.db.history[1]==second and A.db.deletedAwards[1]==first)
    assert(first.deleted.by==A.me and first.deleted.at and not A.export("RC"):find("fix-1",1,true))
    assert(A.restoreAward(first) and #A.db.history==2 and #A.db.deletedAwards==0 and not first.deleted)
    -- What the website already has is remembered on the correction.
    assert(A.fixAward(second,"response","BIS") and second.fixes[1].sent and second.uploaded==true)
    assert(not A.fixAward(second,"response","nonsense") and not A.fixAward(second,"item",5) and not A.fixAward({},"player",target))
  `,
  mixedExport: `
    for i=1,254 do
        local reason=i==1 and "Bank" or i==250 and "DE" or i==251 and "Bank" or "OS"
        local d={id="test-"..i,item=i,title="Test "..i}
        assert(A.record(d,{player=target,reply="Pass",response=reason,votes=0}))
    end
    for _,fmt in ipairs({"RC","Gargul","Nota"}) do
        local _,lines=A.export(fmt):gsub("\\n","")
        assert(lines==251)
    end
    A.show("History")
    click('Show: not sent')
    click('Copy for oxm.gg')
    local edit
    for _,f in ipairs(frames) do
        if type(f.text)=="string" and f.text:match("^player,date") then edit=f end
    end
    assert(edit and edit:GetText():find("test-253,",1,true) and not edit:GetText():find("test-254,",1,true))
    click('Mark as sent')
    click("Confirm")
    for i,row in ipairs(A.db.history) do
        assert((row.uploaded~=nil)==(i<=253 and row.response=="OS"))
    end
    click("Copy for oxm.gg")
    click("Gargul")
    assert(edit:GetText():find("test-254,",1,true) and not edit:GetText():find("test-253,",1,true))
  `,
  pendingCopies: `
    assert(A.import('{"wishlists":{"18832":["'..target..'|1|1|1"]},"groups":{"1":"Lab"}}'))
    local mine=hold(1,A.me)
    hold(2,target)
    hold(3)
    start()
    assert(A.active.copies[target]==1 and A.active.copies[A.me]==1)
    assert(A.verify(mine))
    assert(A.active.stale and not A.active.copies[A.me] and A.active.copies[target]==1)
  `,
  invalidGroupUnit: `
    local d=group()
    assert(A.open(d))
    names[2]={"Someone",""}
    assert(not A.group.call(A.active,target,false,"MS") and not A.active.call)
  `,
  conflictingCopy: `
    local d=start()
    assert(A.give(target,false,"MS"))
    fire("LOOT_SLOT_CLEARED",1)
    assert(A.open(A.drops[2]))
    assert(not A.active.conflict)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(other,link))
    assert(A.active.conflict and not A.verify(d))
  `,
  masterWrongAfterClear: `
    local d=start()
    assert(A.give(target,false,"MS"))
    fire("LOOT_SLOT_CLEARED",1)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(other,link))
    assert(not A.verify(d) and not A.verify(d,true) and #A.db.history==0)
    assert(d.receipt==other and d.award.player==target)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    advance(7)
    assert(d.receipt==other and not A.verify(d,true))
  `,
  masterWrongBeforeClear: `
    local d=start()
    assert(A.give(target,false,"MS"))
    fire("CHAT_MSG_LOOT",LOOT_ITEM_SELF:format(link))
    assert(not next(A.db.held))
    fire("LOOT_CLOSED")
    fire("LOOT_SLOT_CLEARED",1)
    assert(d.receipt==A.me and not A.verify(d,true))
  `,
  masterLocalized: `
    local d=start()
    LOOT_ITEM="%2$s geht an %1$s."
    assert(A.give(target,false,"MS"))
    fire("CHAT_MSG_LOOT",variant.." geht an "..other..".")
    fire("CHAT_MSG_LOOT",link.." geht an |Hplayer:"..target..":1|h["..target.."]|h.")
    fire("LOOT_SLOT_CLEARED",1)
    assert(d.receipt==target and #A.db.history==0)
    assert(A.verify(d) and not A.db.history[1].manual and A.db.history[1].receipt==target)
  `,
  masterMissing: `
    local d=start()
    assert(A.action(A.me,A.active.id,"vote",target))
    assert(A.give(target,false,"MS"))
    fire("LOOT_SLOT_CLEARED",1)
    fire("CHAT_MSG_LOOT","winner: "..target.." "..link)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(other,variant))
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format("Unknown",link))
    assert(not A.verify(d,true))
    advance(6)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(other,link))
    local ok,_,reason=A.verify(d)
    assert(not d.receipt and not ok and reason=="missingReceipt")
    assert(A.verify(d,true) and A.db.history[1].manual)
    assert(not A.db.history[1].decision)
  `,
  masterSequentialCopies: `
    local d=start()
    assert(A.give(target,false,"MS"))
    fire("LOOT_SLOT_CLEARED",1)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    assert(A.verify(d))
    local e=A.drops[2]
    candidate=other
    assert(A.open(e) and A.give(other,false,"MS"))
    fire("LOOT_SLOT_CLEARED",2)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    assert(e.receipt==target and not A.verify(e,true) and #A.db.history==1)
  `,
  masterOverlap: `
    local d=start()
    assert(A.give(target,false,"MS"))
    fire("LOOT_SLOT_CLEARED",1)
    local e=A.drops[2]
    candidate=other
    assert(A.open(e) and A.give(other,false,"MS"))
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(other,link))
    fire("LOOT_SLOT_CLEARED",2)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    advance(6)
    assert(not d.receipt and not e.receipt and not A.verify(d) and not A.verify(e))
    assert(A.verify(d,true) and A.verify(e,true))
  `,
  masterExpiredAttempt: `
    local d=start()
    assert(A.give(target,false,"MS"))
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(other,link))
    advance(7)
    assert(not d.receipt and not next(A.db.held))
    assert(A.give(target,false,"MS"))
    fire("LOOT_SLOT_CLEARED",1)
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    assert(d.receipt==target and A.verify(d))
  `,
  masterOverlapGroup: `
    local d=start()
    assert(A.give(target,false,"MS"))
    fire("LOOT_SLOT_CLEARED",1)
    local e=group()
    assert(not A.open(e))
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(other,link))
    assert(not d.receipt and not A.verify(d) and #A.db.history==0)
  `,
  refusal: `
    start()
    GiveMasterLoot=function() return false end
    assert(not A.give(target,false,"MS") and not A.pending)
    fire("LOOT_SLOT_CLEARED",1)
    assert(not next(A.db.held))
  `,
  masterThresholdDrift: `
    local d=start()
    GetLootThreshold=function() return 5 end
    assert(not A.give(target,false,"MS") and not A.give(nil,true))
    assert(not A.pending and #given==0)
    A.close()
    assert(not A.open(d))
    GetLootThreshold=function() return 2 end
    loot[1]="item:18832:7"
    assert(not A.open(d))
    loot[1]=d.link
    assert(A.open(d))
  `,
  masterTransition: `
    start()
    assert(A.give(target,false,"MS"))
    GetLootMethod=function() return "master",nil,2 end
    fire("PARTY_LOOT_METHOD_CHANGED")
    fire("LOOT_SLOT_CLEARED",1)
    advance(7)
    assert(not A.host() and not A.active and not A.pending and not next(A.db.held))
  `,
  clearedBeforeTransition: `
    local d=start()
    assert(A.give(nil,true))
    fire("LOOT_SLOT_CLEARED",1)
    GetLootMethod=function() return "master",nil,2 end
    fire("PARTY_LOOT_METHOD_CHANGED")
    bag[1]="delayed"
    fire("BAG_UPDATE_DELAYED")
    assert(not A.host() and not A.active and A.db.held[d.id]==d and d.guid=="delayed" and not d.award)
  `,
  staleBagHost: `
    local d=hold(1)
    assert(A.open(d))
    GetLootMethod=function() return "master",nil,2 end
    assert(not A.give(target,false,"MS") and not d.award)
  `,
  staleGroupHost: `
    local d=group()
    assert(A.open(d))
    GetLootMethod=function() return "master",nil,2 end
    assert(not A.group.call(A.active,target,false,"MS") and not A.active.call)
  `,
  bagRace: `
    local d=start()
    assert(A.give(nil,true))
    bag[1]="new"
    assert(not A.fromBag(0,1))
    fire("LOOT_SLOT_CLEARED",1)
    assert(A.db.held[d.id]==d and d.guid=="new")
  `,
  logoutMaster: `
    bag[1]="old"
    local d=start()
    assert(A.give(nil,true))
    fire("LOOT_SLOT_CLEARED",1)
    bag[2]="fresh"
    fire("PLAYER_LOGOUT")
    assert(A.db.held[d.id]==d and d.guid=="fresh" and d.source=="Bag" and not d.award)
    assert(not A.db.reviewPickup and #given==1 and #A.db.history==0)
  `,
  logoutGroup: `
    local d=group()
    assert(A.open(d) and A.group.call(A.active,A.me,true))
    fire("CHAT_MSG_LOOT",LOOT_ITEM_SELF:format(link))
    bag[1]="fresh"
    fire("PLAYER_LOGOUT")
    assert(A.db.held[d.id]==d and d.guid=="fresh" and not d.award and #rolled==0 and #A.db.history==0)
  `,
  logoutUncleared: `
    start()
    assert(A.give(nil,true))
    bag[1]="different"
    fire("PLAYER_LOGOUT")
    assert(not next(A.db.held) and not A.db.reviewPickup and #given==1)
  `,
  logoutAmbiguous: `
    start()
    assert(A.give(nil,true))
    fire("LOOT_SLOT_CLEARED",1)
    bag[1],bag[2]="one","two"
    fire("PLAYER_LOGOUT")
    assert(not next(A.db.held) and A.db.reviewPickup.item==18832 and #given==1)
    bag[1]=nil
    fire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD",false,true)
    advance(12)
    assert(not next(A.db.held) and not A.db.reviewPickup and #given==1 and #A.db.history==0)
  `,
  unknownOriginal: `
    bag[1]="old"
    C_Item.GetItemGUID=function() return nil end
    start()
    assert(not A.give(nil,true) and not A.pending and #given==0)
    A.close() fire("LOOT_CLOSED")
    local d=group()
    assert(A.open(d) and not A.group.call(A.active,A.me,true) and not A.active.call)
  `,
  unknownNew: `
    start()
    assert(A.give(nil,true))
    bag[1],bag[2]="one","two"
    C_Item.GetItemGUID=function(s) if s==1 then return bag[1] end end
    fire("LOOT_SLOT_CLEARED",1)
    assert(A.pending and not next(A.db.held))
    bag[2]=nil
    fire("BAG_UPDATE_DELAYED")
    assert(A.pending and not next(A.db.held))
    fire("PLAYER_LOGOUT")
    assert(not next(A.db.held) and A.db.reviewPickup.item==18832 and #given==1)
  `,
  masterCopiesBeforeClear: `
    local d=start()
    assert(A.give(nil,true))
    bag[1],bag[2]="one","two"
    fire("BAG_UPDATE_DELAYED")
    bag[1]=nil
    fire("LOOT_SLOT_CLEARED",1)
    assert(not d.guid and not next(A.db.held),"attached the surviving copy")
    advance(7)
    assert(A.pickupReview() and not A.pending and #given==1)
  `,
  groupCopiesBeforeReceipt: `
    local d=group()
    assert(A.open(d) and A.group.call(A.active,A.me,true))
    bag[1]="one"
    fire("BAG_UPDATE_DELAYED")
    bag[1]="two"
    fire("CHAT_MSG_LOOT",LOOT_ITEM_SELF:format(link))
    assert(not d.guid and not next(A.db.held),"attached a different GUID")
    advance(6)
    assert(A.pickupReview() and not A.active and #rolled==0)
  `,
  consecutivePickupWindows: `
    bag[1]="alreadyOwned"
    start()
    assert(A.give(nil,true))
    fire("LOOT_CLOSED")
    bag[2]="first"
    fire("BAG_UPDATE_DELAYED")
    advance(1)
    local first=assert(A.pickupReview())
    start()
    assert(A.give(nil,true))
    fire("LOOT_CLOSED")
    bag[3]="second"
    fire("BAG_UPDATE_DELAYED")
    advance(1)
    assert(#A.bagChoices(first)>0,"lost earlier pickup")
    local list=A.pickupReviews()
    assert(#list==2 and first==list[1] and list[2].before.first)
    local get,n=C_Container.GetContainerItemInfo,0
    C_Container.GetContainerItemInfo=function(...) n=n+1 return get(...) end
    local items=A.bagChoices(list)
    assert(n==4 and #items==2 and items[1].review==first and items[2].review==list[2])
    assert(not A.fromBag(0,2,"first",list[2]))
    assert(A.fromBag(0,3,"second",list[2]))
    assert(not A.fromBag(0,3,"second",first))
    assert(A.pickupReview()==first and #A.bagChoices(first)==1)
    assert(A.fromBag(0,2,"first",first))
    assert(not A.pickupReview() and #given==2 and #A.db.history==0)
  `,
  delayedFirstMasterPickup: `
    start()
    assert(A.give(nil,true))
    fire("LOOT_CLOSED")
    advance(1)
    local first=assert(A.pickupReview())
    start()
    assert(A.give(A.me,false,"MS"))
    bag[1]="delayed"
    fire("LOOT_SLOT_CLEARED",1)
    assert(not next(A.db.held),"attached the late first drop to the second award")
    advance(7)
    local list=A.pickupReviews()
    assert(#list==2 and #A.bagChoices(list)==1 and list[2].ambiguous)
    fire("PLAYER_LOGOUT")
    fire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD",false,true)
    local restored=A.pickupReviews()
    assert(#restored==2 and restored[1].at==first.at and restored[1]~=first)
    assert(not A.fromBag(0,1,"delayed",first))
    assert(not restored[2].award and not restored[2].player and not restored[2].expected)
    bag[2]="later"
    assert(#A.bagChoices(restored)==2 and not next(A.db.held))
    assert(#given==2 and #A.db.history==0)
  `,
  delayedFirstGroupPickup: `
    start()
    assert(A.give(nil,true))
    fire("LOOT_CLOSED")
    advance(1)
    local first=assert(A.pickupReview())
    local d=group()
    assert(A.open(d) and A.group.call(A.active,A.me,true))
    A.dismissPickup(first)
    bag[1]="late"
    fire("CHAT_MSG_LOOT",LOOT_ITEM_SELF:format(link))
    advance(6)
    assert(not next(A.db.held) and A.pickupReview() and A.pickupReview()~=first and #rolled==0)
  `,
  independentPickupExpiry: `
    bag[1]="old"
    local now=GetServerTime()
    GetServerTime=function() return now end
    start()
    assert(A.give(nil,true))
    fire("LOOT_CLOSED")
    advance(1)
    local at=assert(A.pickupReview()).at
    now=at+30
    start()
    assert(A.give(nil,true))
    fire("LOOT_CLOSED")
    advance(1)
    bag[2]="new"
    fire("PLAYER_LOGOUT")
    local first,second=A.db.reviewPickup,A.db.morePickups[1]
    assert(first.at==at and second.at==at+30)
    A.db.morePickups[2]={at=now,host="someoneElse",item=second.item,link=link,before={}}
    A.db.morePickups[3]={at=now,host=A.guid,item=second.item,link=link,before={old=false}}
    now=at+90
    fire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD",false,true)
    local restored=A.pickupReviews()
    assert(#restored==1 and restored[1].at==at+30 and #A.bagChoices(restored)==1)
    assert(not A.fromBag(0,2,"new",second))
    now=at+120
    assert(#A.bagChoices(restored)==0 and not A.fromBag(0,2,"new",restored[1]))
    fire("PLAYER_LOGOUT")
    assert(not A.db.reviewPickup and not A.db.morePickups)
  `,
  reviewClosedPickup: `
    bag[1]="original"
    start()
    assert(A.give(nil,true))
    fire("LOOT_CLOSED")
    advance(1)
    local t=assert(A.pickupReview())
    assert(not A.pending and not A.active and #A.bagChoices(t)==0 and #given==1)
    bag[2]="new"
    fire("BAG_UPDATE_DELAYED")
    fire("LOOT_SLOT_CLEARED",1)
    local items=A.bagChoices(t)
    assert(#items==1 and items[1].guid=="new" and not next(A.db.held))
    assert(not A.fromBag(0,1,"original",t))
    bag[2],bag[1]=bag[1],bag[2]
    assert(not A.fromBag(0,2,"new",t) and not A.fromBag(0,2,"original",t))
    assert(A.fromBag(0,1,"new",t) and not A.pickupReview())
    local _,held=next(A.db.held)
    assert(held.guid=="new" and not held.award and #A.db.history==0 and #given==1)
  `,
  reviewAfterReload: `
    bag[1]="old"
    start()
    assert(A.give(A.me,false,"MS"))
    fire("LOOT_SLOT_CLEARED",1)
    fire("PLAYER_LOGOUT")
    local at=A.db.reviewPickup.at
    bag[2]="new"
    fire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD",false,true)
    local t=assert(A.pickupReview())
    assert(#A.bagChoices(t)==1 and not next(A.db.held) and not t.award and not t.player)
    GetServerTime=function() return at+70 end
    fire("PLAYER_LOGOUT")
    assert(A.db.reviewPickup.at==at)
    fire("PLAYER_LOGIN") fire("PLAYER_ENTERING_WORLD",false,true)
    local t2=assert(A.pickupReview())
    GetServerTime=function() return at+90 end
    assert(not A.pickupReview() and #A.bagChoices(t2)==0 and not A.fromBag(0,2,"new",t2))
    assert(not next(A.db.held) and #given==1 and #A.db.history==0)
  `,
  reviewDelayedVariant: `
    start()
    assert(A.give(nil,true))
    fire("LOOT_SLOT_CLEARED",1)
    advance(7)
    local t=assert(A.pickupReview())
    bag[1]="new"
    assert(#A.bagChoices(t)==1)
    local get=C_Container.GetContainerItemInfo
    C_Container.GetContainerItemInfo=function(...)
      local r=get(...)
      if r then r.hyperlink=variant end
      return r
    end
    assert(#A.bagChoices(t)==0 and not A.fromBag(0,1,"new",t))
    assert(#A.bagChoices()==1 and not next(A.db.held))
  `,
  ambiguousMaster: `
    start()
    assert(A.give(nil,true))
    bag[1],bag[2]="new","other"
    fire("LOOT_SLOT_CLEARED",1)
    bag[1]=nil
    fire("BAG_UPDATE_DELAYED")
    advance(7)
    assert(not A.pending and not next(A.db.held))
  `,
  ambiguousGroup: `
    local d=group()
    assert(A.open(d) and A.group.call(A.active,A.me,true))
    bag[1],bag[2]="new","other"
    fire("CHAT_MSG_LOOT",LOOT_ITEM_SELF:format(link))
    bag[1]=nil
    fire("BAG_UPDATE_DELAYED")
    advance(7)
    assert(not A.active and not next(A.db.held))
  `,
  personalMaster: `
    local d=start()
    assert(A.give(A.me,false,"MS"))
    fire("LOOT_SLOT_CLEARED",1)
    bag[1]="self"
    fire("BAG_UPDATE_DELAYED")
    assert(A.verify(d) and not A.fromBag(0,1) and A.db.history[1].guid=="self")
  `,
  personalGroup: `
    local d=group()
    assert(A.open(d) and A.group.call(A.active,A.me,false,"MS"))
    bag[1]="self"
    fire("CHAT_MSG_LOOT",LOOT_ITEM_SELF:format(link))
    assert(A.verify(d) and not A.fromBag(0,1) and A.db.history[1].guid=="self")
  `,
  submittedOverlap: `
    local d=group()
    assert(A.roll(d,0))
    fire("START_LOOT_ROLL",22,60000)
    assert(not A.open(A.rolls[22]) and A.roll(A.rolls[22],0))
  `,
  duplicateLive: `
    local d=group()
    assert(A.open(d))
    fire("START_LOOT_ROLL",21,60000)
    assert(A.rolls[21]==d and A.active and A.group.call(A.active,target,false,"MS"))
  `,
  duplicateSubmitted: `
    local d=group()
    assert(A.roll(d,1))
    fire("START_LOOT_ROLL",21,60000)
    assert(not A.rolls[21] and #rolled==1)
    fire("CANCEL_LOOT_ROLL",21)
    fire("START_LOOT_ROLL",21,60000)
    assert(A.rolls[21])
  `,
  differentVariant: `
    local d=group()
    assert(A.open(d) and A.action(A.me,A.active.id,"vote",target))
    assert(A.group.call(A.active,target,false,"MS"))
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,variant))
    assert(A.active and not next(A.db.held))
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    assert(A.verify(d))
    local summary=assert(A.decisionSummary(A.db.history[1]))
    assert(summary.result=="Sole lead" and summary.votes==1 and summary.waiting==1)
  `,
  tradeVariant: `
    local d=hold(1,target)
    tradeIndex,tradeLink=2,variant
    fire("TRADE_SHOW")
    fire("TRADE_ACCEPT_UPDATE",1,1)
    bag[1]=nil
    finishTrade()
    advance(1)
    assert(not d.partner and not A.verify(d))
  `,
  canceledCall: `
    local d=group()
    assert(A.open(d) and A.group.call(A.active,target,false,"MS"))
    A.close()
    assert(A.open(d))
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    assert(not next(A.db.held))
  `,
  changedCall: `
    local d=group()
    assert(A.open(d) and A.group.call(A.active,A.me,true))
    A.close()
    assert(A.open(d) and A.group.call(A.active,target,false,"MS"))
    fire("CHAT_MSG_LOOT",LOOT_ITEM:format(target,link))
    assert(A.verify(d) and A.db.history[1].player==target)
    assert(not A.db.history[1].decision)
  `,
  tradeTwo: `
    local d,e=hold(1,target),hold(2,target)
    GetTradePlayerItemLink=function(i) if i<=2 then return link end end
    beginTrade()
    bag[1],bag[2]=nil,nil
    finishTrade()
    assert(A.verify(d) and A.verify(e) and #A.db.history==2)
  `,
  tradeUnqueued: `
    local d=hold(1,target)
    bag[2]="untracked"
    beginTrade()
    bag[1],bag[2]=nil,nil
    finishTrade()
    advance(1)
    assert(not d.partner and not A.verify(d))
  `,
  tradeDuringReconcile: `
    local d=hold(1,target)
    beginTrade()
    finishTrade()
    bag[1]=nil
    assert(not A.verify(d,true))
    advance(.7)
    assert(d.partner==target and A.verify(d))
  `,
  tradeOneOfTwo: `
    local d,e=hold(1,target),hold(2,other)
    beginTrade()
    bag[1]=nil
    finishTrade()
    advance(1)
    assert(d.partner==target and not e.partner and A.verify(d) and not A.verify(e,true))
  `,
  tradeCount: `
    local d,e=hold(1,target),hold(2,other)
    beginTrade()
    bag[1],bag[2]=nil,nil
    finishTrade()
    advance(1)
    assert(not d.partner and not e.partner and not A.verify(d) and not A.verify(e))
  `,
  tradeLate: `
    local d=hold(1,target)
    tradeIndex,tradeLink=3,link
    fire("TRADE_SHOW")
    fire("TRADE_ACCEPT_UPDATE",1,1)
    finishTrade()
    beginTrade()
    bag[1]=nil
    advance(.6)
    assert(not d.partner)
    finishTrade()
    -- Both windows offered this link. A late bag update proves neither recipient.
    assert(not d.partner and d.tradeConflict==other and not A.verify(d,true))
    assert(A.tradeRows()[1].state=="Check who got it" and #A.db.history==0)
  `,
  tradeSettledBeforeNext: `
    local d,e=hold(1,target),hold(2,other)
    tradeIndex,tradeLink=3,link
    fire("TRADE_SHOW")
    fire("TRADE_ACCEPT_UPDATE",1,1)
    finishTrade()
    bag[2]=nil
    beginTrade()
    assert(e.partner==other and not d.partner)
    bag[1]=nil
    finishTrade()
    advance(4)
    assert(d.partner==target and A.verify(d) and A.verify(e))
  `,
  tradeSlowBags: `
    local d,e=hold(1,target),hold(2,other)
    beginTrade()
    finishTrade()
    advance(1.7)
    bag[1]=nil
    assert(not A.verify(d,true))
    advance(1.6)
    assert(d.partner==target and A.verify(d) and not e.partner and not e.tradeConflict)
  `,
  tradeTimeout: `
    local d=hold(1,target)
    beginTrade()
    finishTrade()
    advance(3.2)
    assert(not A.tradeOpen() and d.tradeConflict==target)
    bag[1]=nil
    assert(not A.verify(d,true) and #A.db.history==0)
  `,
  tradeDuplicate: `
    local d=hold(1,target)
    beginTrade()
    bag[1]=nil
    finishTrade()
    finishTrade()
    advance(1)
    assert(A.verify(d) and not A.verify(d,true) and #A.db.history==1)
  `,
  tradeEarlyWarning: `
    local d=hold(1,target)
    local warnings={}
    UIErrorsFrame={AddMessage=function(_,s) warnings[#warnings+1]=s end}
    tradeIndex=3
    fire("TRADE_SHOW")
    assert(not A.tradeStatus())
    tradeLink=link
    fire("TRADE_PLAYER_ITEM_CHANGED",1)
    local level,message,who=A.tradeStatus()
    assert(level=="stop" and who==other and message:find(target,1,true))
    assert(#warnings==1 and not d.partner and not A.verify(d,true))
    fire("TRADE_ACCEPT_UPDATE",1,0)
    assert(#warnings==1)
    tradeLink=nil
    fire("TRADE_PLAYER_ITEM_CHANGED",1)
    assert(not A.tradeStatus())
    bag[1]=nil
    finishTrade()
    assert(not d.partner and #A.db.history==0)
  `,
  tradeAllReasons: `
    local d,e=hold(1,target),hold(2,target)
    e.award.response="Bank"
    beginTrade()
    assert(A.tradeStatus()=="check")
    GetTradePlayerItemLink=function(i) if i<=2 then return link end end
    fire("TRADE_PLAYER_ITEM_CHANGED",2)
    assert(A.tradeStatus()=="match")
  `,
  tradeMixedReasons: `
    local d,e=hold(1,target),hold(2,target)
    d.award.reserveCopy="HR" e.award.reserveCopy="Other"
    beginTrade()
    local level,message=A.tradeStatus()
    assert(level=="check" and message:find("different awards",1,true))
    bag[1]=nil
    finishTrade()
    assert(d.partner==target and not e.partner and A.verify(d))
    assert(A.db.history[1].reserveCopy=="HR" and #A.db.history==1)
  `,
  tradeAmbiguous: `
    local d,e=hold(1,target),hold(2,other)
    beginTrade()
    assert(A.tradeStatus()=="check")
    GetTradePlayerItemLink=function(i) if i<=2 then return link end end
    fire("TRADE_PLAYER_ITEM_CHANGED",2)
    assert(A.tradeStatus()=="stop")
    fire("TRADE_ACCEPT_UPDATE",true,true)
    bag[1],bag[2]=nil,nil
    finishTrade()
    local rows=A.tradeRows()
    assert(rows[1].drop==e and rows[1].state=="Wrong partner")
    assert(rows[2].drop==d and rows[2].state=="Handed over?")
    assert(A.verify(d) and not A.verify(e,true))
  `,
  tradeReturnAfterHostChange: `
    local d,e=hold(1,target),hold(2,other)
    beginTrade()
    bag[1]=nil
    finishTrade()
    assert(d.partner==target and not e.partner)
    C_PartyInfo.GetLootMethod=function() return mode,nil,3 end
    if GetLootMethod then GetLootMethod=function() return "master",nil,3 end end
    fire("GROUP_ROSTER_UPDATE")
    assert(not A.host())
    bag[3]=d.guid
    tradeIndex,tradeLink=3,link
    fire("TRADE_SHOW")
    fire("TRADE_ACCEPT_UPDATE",1,1)
    bag[3]=nil
    finishTrade()
    assert(not A.verify(d,true) and #A.db.history==0,"old receipt survived a second trade")
    assert(d.returnedFrom==target and d.partner==other and not e.partner and not e.returnedFrom)
    assert(A.tradeRows()[1].state=="Check return" and A.tradeRows()[2].state=="To trade")
    fire("TRADE_SHOW")
    fire("TRADE_ACCEPT_UPDATE",1,1)
    bag[2]=nil
    finishTrade()
    assert(A.verify(e) and #A.db.history==1 and A.db.history[1].guid==e.guid)
  `,
  tradeReturnInventory: `
    local d=hold(1,target)
    beginTrade()
    bag[1]=nil
    finishTrade()
    assert(d.partner==target)
    bag[3]=d.guid
    fire("BAG_UPDATE_DELAYED")
    bag[3]=nil
    fire("BAG_UPDATE_DELAYED")
    assert(not A.verify(d,true) and d.returnedFrom==target and #A.db.history==0)
    assert(A.tradeRows()[1].state=="Check return")
  `,
  tradeReturnScan: `
    local d,e=hold(1,target),hold(2,target)
    local reads,ids,guids=0,0,0
    local info,get=C_Container.GetContainerItemInfo,C_Item.GetItemGUID
    C_Container.GetContainerItemInfo=function(b,s) reads=reads+1 return info(b,s) end
    C_Container.GetContainerItemID=function(b,s) ids=ids+1 if bag[s] then return s==3 and 17075 or 18832 end end
    C_Item.GetItemGUID=function(s) guids=guids+1 return get(s) end
    fire("BAG_UPDATE_DELAYED")
    assert(reads+ids+guids==0)
    GetTradePlayerItemLink=function(i) if i<=2 then return link end end
    beginTrade()
    bag[1],bag[2]=nil,nil
    finishTrade()
    assert(d.partner==target and e.partner==target)
    bag[3],bag[4]="unrelated",e.guid
    reads,ids,guids=0,0,0
    fire("BAG_UPDATE_DELAYED")
    assert(reads==0 and ids==4 and guids==1,"only the matching item needs a GUID lookup")
    assert(e.returnedFrom==target and not e.partner and d.partner==target)
    assert(A.verify(d) and not A.verify(e,true))
    reads,ids,guids=0,0,0
    fire("BAG_UPDATE_DELAYED")
    assert(reads+ids+guids==0)
  `,
  tradeReturnLogout: `
    local d=hold(1,target)
    beginTrade()
    bag[1]=nil
    finishTrade()
    bag[2]=d.guid
    fire("PLAYER_LOGOUT")
    assert(d.returnedFrom==target and not d.partner)
  `,
  tradeReturnStatus: `
    local d=hold(1,target)
    beginTrade()
    bag[1]=nil
    finishTrade()
    bag[2]=d.guid
    beginTrade()
    assert(A.tradeStatus()=="stop","marked already traded copy as matching")
    bag[2]=nil
    finishTrade()
    assert(d.partner==target and d.returnedFrom==target and not A.verify(d,true))
  `,
  tradeConflictStatus: `
    local d=hold(1,target)
    beginTrade()
    finishTrade()
    advance(3.2)
    assert(d.tradeConflict==target)
    beginTrade()
    assert(A.tradeStatus()=="stop","unresolved copy cannot show a green match")
  `,
  tradeUnknown: `
    local d=hold(1,target)
    tradeLink=link
    fire("TRADE_SHOW")
    assert(A.tradeStatus()=="stop")
    fire("TRADE_ACCEPT_UPDATE",1,1)
    bag[1]=nil
    finishTrade()
    assert(not d.partner and not A.verify(d))
  `,
  tradeLateGUID: `
    local d=hold(1,target)
    beginTrade()
    local get=C_Item.GetItemGUID
    C_Item.GetItemGUID=function() return nil end
    finishTrade()
    assert(not d.partner and not A.verify(d,true))
    C_Item.GetItemGUID=get
    advance(1)
    assert(not d.partner and not A.verify(d,true))
  `,
  tradeReorder: `
    local d=hold(1,target)
    local e=hold(2)
    bag[4],bag[1]=bag[1],nil
    local rows=A.tradeRows()
    assert(rows[1].drop==d and rows[1].location.slot==4)
    assert(rows[2].drop==e and rows[2].state=="Open council")
    assert(A.open(e))
    local info=C_Container.GetContainerItemInfo
    C_Container.GetContainerItemInfo=function(...)
      local r=info(...)
      if r then r.isLocked=true end
      return r
    end
    assert(not A.give(target,false,"MS") and not e.award)
    C_Container.GetContainerItemInfo=info
    assert(A.give(A.me,false,"MS") and A.verify(e))
  `,
  missingBagCopy: `
    local d=hold(1)
    bag[1]=nil
    assert(not A.open(d) and not A.active)
    assert(A.tradeRows()[1].state=="Remove missing")
    bag[2]=d.guid
    assert(not A.removeMissing(d))
    local get=C_Item.GetItemGUID
    C_Item.GetItemGUID=function() return nil end
    assert(not A.removeMissing(d) and not A.open(d))
    C_Item.GetItemGUID=get
    assert(A.open(d))
    bag[2]=nil
    assert(not A.removeMissing(d))
    A.close()
    assert(A.removeMissing(d) and not A.removeMissing(d))
    assert(not next(A.db.held) and #A.db.history==0)
  `,
  tradeCountSettles: `
    local d,e=hold(1,target),hold(2,other)
    beginTrade()
    bag[1],bag[2]=nil,nil
    finishTrade()
    assert(A.tradeRows()[1].state=="Checking bags" and not A.verify(d,true))
    bag[4]=e.guid
    advance(.6)
    assert(d.partner==target and not e.partner and A.verify(d) and not A.tradeOpen())
  `,
  tradeCountConflict: `
    local d,e=hold(1,target),hold(2,other)
    beginTrade()
    bag[1],bag[2]=nil,nil
    finishTrade()
    advance(3.2)
    assert(not A.tradeOpen() and d.tradeConflict==target and e.tradeConflict==target)
    assert(not A.verify(d,true) and not A.verify(e,true) and #A.db.history==0)
  `,
  tradeColdStart: `
    local d,e=hold(1,target),hold(2,other)
    local info=C_Container.GetContainerItemInfo
    C_Container.GetContainerItemID=function(b,s) if bag[s] then return 18832 end end
    C_Container.GetContainerItemInfo=function(b,s) if s~=1 then return info(b,s) end end
    tradeIndex=2
    fire("TRADE_SHOW")
    C_Container.GetContainerItemInfo=info
    assert(not A.offerKey(d))
    tradeLink=link
    fire("TRADE_ACCEPT_UPDATE",1,1)
    bag[1]=nil
    finishTrade()
    advance(3.2)
    assert(d.tradeConflict==target and e.tradeConflict==target and not A.verify(d,true))
    assert(not d.partner and not e.partner and #A.db.history==0)
  `,
  heldWithoutIDAPI: `
    local d=hold(1)
    C_Container.GetContainerItemID=nil
    C_Container.GetContainerItemInfo=function() end
    local _,incomplete=A.bagGUIDs(d.item)
    assert(incomplete and not A.removeMissing(d))
    bag[1]=nil
    assert(A.removeMissing(d))
  `,
  tradeColdDetails: `
    local d,e=hold(1,target),hold(2,other)
    beginTrade()
    local info=C_Container.GetContainerItemInfo
    C_Container.GetContainerItemID=function(b,s) if bag[s] then return 18832 end end
    C_Container.GetContainerItemInfo=function(b,s) if s~=1 then return info(b,s) end end
    finishTrade()
    assert(not d.partner and not e.partner and A.tradeOpen(), "mistook unloaded copy for a delivery")
    assert(not A.verify(d,true) and #A.db.history==0)
    C_Container.GetContainerItemInfo=info
    bag[2]=nil
    advance(.6)
    assert(not d.partner and e.partner==target and not A.verify(e,true))
    assert(A.tradeRows()[1].state=="Wrong partner")
  `,
  heldColdDetails: `
    local d=hold(1)
    C_Container.GetContainerItemID=function(b,s) if bag[s] then return 18832 end end
    C_Container.GetContainerItemInfo=function() end
    assert(not A.removeMissing(d) and A.tradeRows()[1].state=="Check bags")
    bag[1]=nil
    assert(A.removeMissing(d))
  `,
  tradeEmptyGUID: `
    local d=hold(1,target)
    beginTrade()
    local get=C_Item.GetItemGUID
    C_Item.GetItemGUID=function() return "" end
    finishTrade()
    assert(not d.partner and not A.verify(d,true) and A.tradeOpen())
    C_Item.GetItemGUID=get
    bag[1]=nil
    advance(.6)
    assert(d.partner==target and A.verify(d))
  `,
  tradeLogoutUnsettled: `
    local d,e=hold(1,target),hold(2,other)
    beginTrade()
    finishTrade()
    fire("PLAYER_LOGOUT")
    assert(not A.tradeOpen() and d.tradeConflict==target and e.tradeConflict==target)
    bag[2]=nil
    advance(4)
    assert(not e.partner and not A.verify(e,true) and #A.db.history==0)
  `,
  tradeLogoutSettled: `
    local d,e=hold(1,target),hold(2,other)
    beginTrade()
    finishTrade()
    bag[1]=nil
    fire("PLAYER_LOGOUT")
    assert(not A.tradeOpen() and d.partner==target and not e.partner and not e.tradeConflict)
    assert(#A.db.history==0 and A.verify(d))
  `,
  tradeLogoutCancelled: `
    local d=hold(1,target)
    beginTrade()
    fire("TRADE_CLOSED")
    fire("PLAYER_LOGOUT")
    assert(not d.partner and not d.tradeConflict and #A.db.history==0)
  `,
  incompleteTradeBag: `
    local d=hold(1,other)
    bag[2]="untracked"
    local get=C_Item.GetItemGUID
    C_Item.GetItemGUID=function(s) if s==1 then return get(s) end end
    beginTrade()
    assert(A.tradeStatus()=="check")
    A.toggleDemo()
    assert(not A.demo and A.tradeOpen())
    C_Item.GetItemGUID=get
    bag[1]=nil
    finishTrade()
    assert(not d.partner and not A.verify(d) and not A.removeMissing(d))
  `,
  alertSafety: `
    BIND_TRADE_TIME_REMAINING="Trade for %s."
    local reads,alerts=0,0
    local function onTimer(b,s)
        reads=reads+1
        if s==2 then bag[2]="replaced" end
        return {lines={{leftText="Trade for 1 min."}}}
    end
    C_TooltipInfo={GetBagItem=onTimer}
    A.tradeAlert=function() alerts=alerts+1 end
    A.db.tradeAlerts=true
    for i=1,4 do hold(i) end
    advance(1)
    assert(reads==3 and alerts==0)
    A.db.tradeAlerts=false
    A.watchTrades()
    advance(25)
    assert(reads==3 and alerts==0)
    A.db.tradeAlerts=true
    A.watchTrades()
    bag[1],bag[2],bag[3]=nil,"copy2",nil
    local old=C_Container.GetContainerItemInfo
    C_Container.GetContainerItemInfo=function(b,s)
        local info=old(b,s)
        if s==4 then info.hyperlink=variant end
        return info
    end
    advance(2)
    assert(reads==4 and alerts==0)
    bag[2]="copy2"
    C_TooltipInfo.GetBagItem=function() return {lines={{leftText="Trade for 2 days 1 min."}}} end
    advance(20)
    assert(alerts==0)
  `,
  tradeHints: `
    -- Only the reminders count here. tests/owed.mjs covers the other reader.
    A.owed.check=function() end
    A.db.tradeAlerts=nil A.watchTrades()
    GetLocale=function() return "deDE" end
    HOURS_ABBR="%d |4Std.:Std.;"
    MINUTES_ABBR="%1$d Min."
    SECONDS_ABBR="%d |4Sek.:Sek.;"
    assert(A.tradeSeconds("22 Min.")==1320)
    assert(A.tradeSeconds("1 Std. 2 Min. 12 Sek.")==3732)
    assert(A.tradeSeconds("0 Min. 59 Sek.")==59)
    assert(not A.tradeSeconds("1 day 2 Min.") and not A.tradeSeconds("1 Min. ???"))
    assert(not A.tradeSeconds("2 Sek. 5 Min.") and not A.tradeSeconds("1 Min. 65 Sek."))
    assert(not A.tradeSeconds("3 min") and not A.tradeSeconds("0 Sek."))
    local scans,reads,alerts,combat=0,0,{},false
    local times={"5 Min.","4 Min. 15 Sek.","1 Sek.","1 Sek."}
    BIND_TRADE_TIME_REMAINING="Für %1$s (Gruppe)."
    C_TooltipInfo={GetBagItem=function(b,s)
        reads=reads+1
        return {lines={{leftText="Für "..times[s].." (Gruppe)."}}}
    end}
    InCombatLockdown=function() return combat end
    A.tradeAlert=function(msg) alerts[#alerts+1]=msg end
    local a,b=hold(1,target),hold(2)
    local c,d=hold(3),hold(4)
    c.partner=target
    d.award={player=A.me}
    local num=C_Container.GetContainerNumSlots
    C_Container.GetContainerNumSlots=function(b)
        if b==0 then scans=scans+1 end
        return num(b)
    end
    reads=0
    advance(22)
    assert(scans==0 and reads==0)
    A.db.tradeAlerts=true
    combat=true
    A.watchTrades()
    A.watchTrades()
    advance(12)
    assert(scans==0 and reads==0 and #alerts==0)
    combat=false
    advance(10)
    assert(scans==1 and reads==2 and #alerts==1 and alerts[1]:find("4 Min. 15 Sek.  (+1 more)",1,true))
    advance(20)
    assert(#alerts==1)
    times[1]="1 Min."
    times[2]="2 Min."
    bag[1],bag[2]=bag[2],bag[1]
    advance(20)
    assert(#alerts==2 and alerts[2]:find("1 Min.",1,true))
    bag[1]=bag[2]
    times[2]="5 Sek."
    advance(20)
    assert(#alerts==2)
    bag[1]=nil
    advance(20)
    assert(#alerts==3)
    local before=scans
    advance(61)
    assert(scans==before and #alerts==3 and #A.db.history==0)
  `,
  tradeTimer: `
    local d=hold(1,target)
    local slot=A.tradeRows()[1].location
    assert(not A.tradeTimer(slot))
    BIND_TRADE_TIME_REMAINING="Für %1$s (Gruppe)."
    C_TooltipInfo={GetBagItem=function(b,s)
      assert(b==0 and s==1)
      return {lines={{leftText="1 h"},{leftText="|cff0aff73Für 22 Min. (Gruppe).|r"}}}
    end}
    assert(A.tradeTimer(slot)=="22 Min.")
    InCombatLockdown=function() return true end
    assert(not A.tradeTimer(slot))
    InCombatLockdown=nil
    C_TooltipInfo.GetBagItem=function() error("unavailable") end
    assert(not A.tradeTimer(slot))
    C_TooltipInfo=nil
    BIND_TRADE_TIME_REMAINING="Time left %s"
    local function noop() end
    CreateFrame=function(_,name)
      _G[name.."TextLeft1"]={GetText=function() return "Time left 45 sec" end}
      return {SetOwner=noop,ClearLines=noop,SetBagItem=noop,NumLines=function() return 1 end,Hide=noop}
    end
    assert(A.tradeTimer(slot)=="45 sec")
  `,
  tradeScanCost: `
    local d,e=hold(1,target),hold(2,target)
    local info=C_Container.GetContainerItemInfo
    local n=0
    C_Container.GetContainerItemInfo=function(b,s)
      n=n+1
      local x=info(b,s)
      if x and s==2 then x.itemID=17075 x.hyperlink=x.hyperlink:gsub("18832","17075") end
      return x
    end
    e.item,e.link=17075,e.link:gsub("18832","17075")
    GetTradePlayerItemLink=function(i) if i==1 then return link elseif i==2 then return e.link end end
    beginTrade()
    assert(n==4 and A.tradeStatus()=="match")
    bag[1],bag[2]=nil,nil
    finishTrade()
    assert(n==8 and d.partner==target and e.partner==target)
  `,
}
const failures = []
for (const version of [16001,20505,20506]) {
  for (const [name, code] of Object.entries(cases)) {
    const vm = await Lua.create()
    try {
      await vm.doString('A={} who=1 version='+version+'\n'+read('tests/wow.lua'))
      for (const file of files) {
        vm.ctx.src=read('OXMRaid/'+file.replaceAll('\\','/'))
        await vm.doString('assert(loadstring(src,"@'+file.replaceAll('\\','/')+'"))("OXMRaid",A)')
      }
      await vm.doString(setup+'\n'+code)
    } catch (e) {
      failures.push([version,name,e.message.split('\n')[0]])
    } finally {
      vm.global.close()
    }
  }
  const failed=failures.filter(f=>f[0]===version)
  if (failed.length) console.log('FAIL',version,failed.map(f=>f[1]).join(', '))
  else console.log('PASS',version,Object.keys(cases).length,'isolated master, group, identical copy and trade scenarios')
}
assert.deepEqual(failures,[])
