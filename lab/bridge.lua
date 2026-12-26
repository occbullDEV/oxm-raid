-- Record the actual Lua widgets and invoke their click handlers. No live WoW globals.
-- The interactive drill uses three characters from one realm. tests/sync.mjs
-- separately models the per-client view of a connected realm.
-- Per-seat game chat stays in this VM, separate from the addon packet queue.
-- A fresh seat starts empty and saveSeat never persists these messages.
labChat={}
-- Studio keeps the same character and Lua VM through an outage. The raid
-- still has a named seat, including on an assistant who reloads mid-outage.
local raiderOffline=false
local function connected(unit) return index(unit)~=2 or not raiderOffline end
UnitIsConnected=connected
function C_ChatInfo.SendChatMessage(msg,channel)
    if not connected("player") then return end
    if #labChat>=40 then table.remove(labChat,1) end
    labChat[#labChat+1]={text=msg,channel=channel}
    if showLabChat then showLabChat(msg,channel) end
end
if version~=16001 then names[3]={"Moon",""} end
if fullRaid then
    for n in ("Aster Aven Beck Brina Calyx Cora Darin Dew Ember Enya Fern Flint Gale Gwen Hale Iris Ivy Juno Kale Lark Lyra Moss Nash Nyx Onyx Petra Quinn Reed Rune Sol Tala Thorn Vale Wren Xara Yara Zora"):gmatch("%S+") do
        names[#names+1]={n,""}
    end
end
if bandalarSeats then
    names={{"Bram",""},{"Briar",""},{"Ash",""}}
    function UnitClass(unit)
        local token=({"WARRIOR","DRUID","PRIEST"})[index(unit)]
        return token,token
    end
end
local prototype=getmetatable(CreateFrame("Frame")).__index
frames={}
local gearIcons={[18832]=135313,[17075]=135316,[17103]=135349}
local gearNames={[18832]="Brutality Blade",[17075]="Vis'kag the Bloodletter",[17103]="Azuresong Mageblade"}
local materials={[2835]={"Rough Stone",90003},[2836]={"Coarse Stone",90004}}
-- Synthetic item IDs, slot qualities, classes and binding flags for the filter drill.
local filterItems={
    {90001,"Emberguard Helm",3,nil,4,2},
    {90002,"Astral Tonic",2,nil,0,3},
    {90003,"Star Ore",3,nil,7,0},
    {90004,"Pattern of Dawn",4,nil,9,3},
    {90005,"Bound Pattern",4,nil,9,1},
    {90006,"Ancient Formula",5,nil,9,0}
}
local fixture
local delayFilterInfo
local info=C_Item.GetItemInfo
function C_Item.GetItemInfo(id)
    local v=filterItems[(tonumber(id) or 0)-90000]
    if delayFilterInfo and v then return end
    if v then return v[2],nil,v[3],nil,nil,nil,nil,1,"",v[1],nil,v[5],0,v[6] end
    if gearNames[id] then return gearNames[id],nil,4,nil,nil,nil,nil,1,"INVTYPE_WEAPON",nil,nil,2,7,1 end
    if materials[tonumber(id)] then return materials[tonumber(id)][1],nil,1,nil,nil,nil,nil,20,"",nil,nil,7,0,0 end
    return info(id)
end
function C_Item.GetItemIconByID(id)
    id=tonumber(id)
    if filterItems[(id or 0)-90000] then return id end
    if gearIcons[id] then return gearIcons[id] end
    if materials[id] then return materials[id][2] end
end
function C_Item.GetItemNameByID(id) return gearNames[tonumber(id)] or C_Item.GetItemInfo(id) end
link=link:gsub("Blade, of Fire",gearNames[18832])
loot[1],loot[2]=link,link
STANDARD_TEXT_FONT=STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local create=CreateFrame
function CreateFrame(kind,name,parent)
    local f=create(kind,name)
    f.kind,f.parent,f.idx=kind,parent,#frames
    return f
end
function prototype:CreateFontString() return CreateFrame("font",nil,self) end
function prototype:CreateTexture() return CreateFrame("texture",nil,self) end
function prototype:CreateLine() return CreateFrame("texture",nil,self) end
function prototype:SetThickness(h) self.h=h end
function prototype:SetStartPoint(_,parent,x,y) self.x,self.y=x,-y end
function prototype:SetEndPoint(_,parent,x,y)
    local dx,dy=x-self.x,-y-self.y
    self.w=math.sqrt(dx*dx+dy*dy)
    self.angle=math.atan2(dy,dx)
end
function prototype:SetPoint(anchor,a,b,c,d)
    if anchor=="CENTER" and not a then self.x,self.y=0,0
    elseif c and b=="TOPLEFT" and anchor=="TOPLEFT" then self.x,self.y=c,-d
    elseif c and b=="TOP" then self.x,self.y=((a.w or 1234)-self.w)/2+c,-d
    elseif c and b=="CENTER" then self.x,self.y=a.w/2+c-self.w/2,a.h/2-d-self.h/2
    elseif c then self.x,self.y=c-self.w/2,-d-self.h/2
    else self.x,self.y=a,-b end
end
function prototype:SetSize(w,h) self.w,self.h=w,h end
-- The screen around floating frames: the loot card, messages and minimap.
UIParent={shown=true,GetHeight=function() return 732 end,GetTop=function() return 732 end}
function prototype:GetLeft() return self.x end
function prototype:GetTop() return 732-self.y end
prototype.RegisterForClicks=function() end
function prototype:SetTexture(path)
    self.artFile=type(path)=="number" and path or nil
    if self.artFile then self.sprite,self.skin,self.room,self.mask=nil,nil,nil,nil return end
    self.skin=path:match("(ui%-[%w%-]+)%.tga$")
    if self.skin then return end
    self.sprite=path:match("([^\\]+)%.tga$")
    self.room=path:match("([^\\]+)%.blp$")
    self.mask=path:match("(zone%-%a+)%.tga$")
end
function prototype:SetTextureSliceMargins(n) self.slice=n end
function prototype:SetAlpha(a) if self.alpha~=a then self.alpha=a changed=true end end
function prototype:SetTexCoord(l,r,t,b) self.uv={l,r,t,b} end
function prototype:SetVertexColor(...) self:SetColorTexture(...) end
function prototype:SetRotation(rad) self.rotation=-rad end
function prototype:SetWidth(w) self.w=w end
function prototype:SetScale(scale) self.scale=scale end
function prototype:SetFont(path,size,flags)
    self.outline=flags
    self.size=size
    self.face=path:find("LiberationSans") and "MapNote" or path:find("Inter_600") and "FallbackTitle" or path:find("Inter_400") and "Fallback" or path:find("SemiBold") and "Display" or path:find("JetBrains") and "Data" or "Body"
    return true
end
function prototype:GetStringHeight()
    if self.wrap and measureWrapped then
        local text=self.text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
        return measureWrapped(self.face,self.size,self.w,text)
    end
end
function prototype:GetUnboundedStringWidth()
    if (self.outline or A.locale.active~="enUS") and measureCaption then
        local width=0
        local text=self.text:gsub("|T[^:|]*:(%d+)[^|]*|t",function(size) width=width+tonumber(size) return "" end)
        return width+measureCaption(self.face,self.size,(text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")))
    end
end
function prototype:SetAllPoints() self.w,self.h=self.parent.w,self.parent.h end
-- Countdown labels update independently of a full panel refresh.
local labelRevision=0
function prototype:SetText(value)
    if self.text~=value then
        self.text=value
        changed=true
        if self.kind=="font" then labelRevision=labelRevision+1 end
        if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
    end
end
function prototype:SetJustifyH(v) self.align=v end
function prototype:SetWordWrap(v) self.wrap=v end
function prototype:CanWordWrap() return self.wrap end
function prototype:SetColorTexture(r,g,b,a)
    -- A confirmed response can change just the fill of an existing button.
    local bg=("rgba(%d,%d,%d,%.3f)"):format(r*255,g*255,b*255,a or 1)
    if self.bg~=bg then self.bg=bg changed=true end
end
-- The browser draws its scrollbar inside the textarea. In WoW the bar
-- occupies a separate strip beside the edit box within this same frame.
function prototype:SetScrollChild(e) e.w,e.h=self.w,self.h end
function prototype:SetFocus() self.focus=true end
function prototype:ClearFocus() self.focus=false end
function prototype:HighlightText(first,last)
    self.highlight=first and {first=first,last=last} or true
end
local function visible(f)
    if not f then return true end
    return f.shown and visible(f.parent)
end
function snapshot()
    local items={}
    for i,f in ipairs(frames) do
        if visible(f) and f.w and f.h then
            items[#items+1]={i=i,p=f.parent and f.parent.idx,k=f.kind,x=f.x or 0,y=f.y or 0,
                w=f.w,h=f.kind=="EditBox" and f.parent and f.parent.kind=="ScrollFrame" and f.parent.h or f.h,room=type(f.room)=="string" and f.room or nil,size=f.size,face=type(f.face)=="string" and f.face or nil,bg=type(f.bg)=="string" and f.bg or nil,align=f.align,
                window=f==OXMRaidWindow,float=f.oxFloat,dialog=type(f.oxDialog)=="string" and f.oxDialog or nil,sprite=f.sprite,outline=type(f.outline)=='string' and f.outline or nil,round=f.oxRound,layer=f.oxLayer,clip=f==A.map.frame,
                switch=f.oxSwitch,thumb=f.oxThumb,slide=f.oxSlide,
                copy=f.oxAction and A.drop and A.drop.id or nil,
                skin=f.skin,art=f.artFile,slice=f.slice,alpha=f.alpha,fade=f.oxFade,mask=f.mask,rotation=f.rotation,uv=f.uv,scale=f.scale,rail=f.oxRail,nav=f.oxNav,selected=f.oxSelected,
                text=type(f.text)=="string" and f.text or nil,wrap=f.wrap,tip=f.tip,action=f.oxAction,invite=f.oxInvite,profile=f.oxProfile,sheetNote=f.oxSheetNote,rollCopy=f.oxRollCopy,
                click=f.scripts.OnClick~=nil and f.interactive~=false,focus=f.focus,highlight=f.highlight,angle=f.angle,draft=f.oxDraft,response=f.oxResponse,search=f.oxSearch}
            f.highlight=nil
        end
    end
    return A.json.encode(items)
end
function labClick(i)
    if not connected("player") then return end
    local f=frames[i]
    if f and visible(f) and f.scripts.OnClick then f.scripts.OnClick(f) end
end
function floatDrop(i,x,y)
    local f=frames[i]
    if not f or not visible(f) or not f.scripts.OnDragStop then return end
    f.x,f.y=math.max(0,math.min(1234-f.w,x)),math.max(0,math.min(732-f.h,y))
    f.scripts.OnDragStop(f)
end
function noteText(i,s) if frames[i] and visible(frames[i]) then frames[i]:SetText(s) end end
function noteKey(i,enter)
    local f=frames[i]
    if f and visible(f) then f.scripts[enter and "OnEnterPressed" or "OnEscapePressed"](f) end
end
function wheel(d) return OXMRaidWindow.scripts.OnMouseWheel(nil,d) end
function editing()
    for _,f in ipairs(frames) do if f.kind=="EditBox" and (not f.oxSearch or f.oxSearch=="route") and visible(f) then return true end end
    return false
end
function searchText(s)
    for _,f in ipairs(frames) do
        if f.oxSearch and visible(f) then f:SetText(s) return end
    end
end
function submitPlanSearch()
    for _,f in ipairs(frames) do
        if f.oxSearch=="plan" and visible(f) then f.scripts.OnEnterPressed(f) return end
    end
end
function submitSkip()
    for _,f in ipairs(frames) do
        if f.oxSearch=="skip" and visible(f) then f.scripts.OnEnterPressed(f) return end
    end
end
function paste(s)
    local before=labelRevision
    for _,f in ipairs(frames) do
        -- The Import draft still owns late edits while a staged plan is in
        -- review. Profile codes and other editors receive only visible input.
        if f.kind=="EditBox" and not f.oxSearch and not f.oxInvite and (visible(f) or f.oxDraft==true) then
            -- The paste prompt changes visibility without changing its text.
            if f.oxDraft and (f:GetText()=="")~=(s=="") then labelRevision=labelRevision+1 end
            f:SetText(s)
        end
    end
    return labelRevision~=before
end
local revision=0
local fileRevision
function revokeFile()
    if OXMRaidInbox and OXMRaidInbox.revision==fileRevision then
        OXMRaidInbox=nil
        if A.importMode()=="paste" and not A.hasImportDraft() and A.rail.tab=="Import" then A.refresh() end
    end
    fileRevision=nil
end
function checkPlanFile(code)
    local ok,data=pcall(A.inboxPlan,code)
    if not ok then return "" end
    return data.pages[1].title.."    /    "..A.planCounts(data)
end
function fileBlocked()
    if awaitingDecision() or A.pending or A.active then return "Finish the open round, award or confirmation first." end
    if A.hasImportDraft() then return "Finish or clear your draft in Import first." end
    if A.importMode()~="paste" then return "Go back to the main Import screen first." end
    return ""
end
function stagePlan(code,file)
    revision=revision+1
    fileRevision=file and revision or nil
    OXMRaidInbox={code=code,character=UnitGUID("player"),guild="Practice",split="Team-1",
        build=select(4,GetBuildInfo()),expires=GetServerTime()+600,revision=revision}
    A.show("Import")
    A.notice(file and "Local file · practice only. Select Open update." or "Simulated companion update. Select Open update.")
end
function fillExample(code,action)
    if A.hasImportDraft() then return false end
    A.show("Import")
    paste(code)
    A.notice("Practice sample ready. Choose "..action..".")
    return true
end
function IsAddOnLoaded(name) return name=="OXMRaid" end
local reminder
function boot()
    local resume=reloadData and restoreSeat(reloadData)
    reloadData=nil
    local alert=A.tradeAlert
    function A.tradeAlert(text,d) reminder=text return alert(text,d) end
    local railPaint=A.rail.paint
    A.rail.paint=function(...) changed=true return railPaint(...) end
    local paintProgress=A.paintPlanProgress
    A.paintPlanProgress=function()
        if A.rail.tab=="Plan" then changed=true end
        paintProgress()
    end
    local refresh,notice=A.refresh,A.notice
    A.refresh=function(...) changed=true return refresh(...) end
    A.notice=function(...) changed=true return notice(...) end
    local cardUpdate,toast=A.lootCard.update,A.toast
    A.lootCard.update=function(...) changed=true return cardUpdate(...) end
    A.toast=function(...) changed=true return toast(...) end
    Minimap=CreateFrame("Frame",nil,UIParent)
    Minimap.x,Minimap.y,Minimap.w,Minimap.h=1098,16,120,120
    local disc=Minimap:CreateTexture()
    disc:SetTexture("ui-pill.tga")
    disc:SetPoint("TOPLEFT",0,0)
    disc:SetSize(120,120)
    disc:SetColorTexture(.12,.15,.12,1)
    local map=Minimap:CreateFontString()
    map:SetPoint("TOPLEFT",0,0)
    map:SetSize(120,120)
    map:SetFont("Manrope-Medium.ttf",12)
    map:SetJustifyH("CENTER")
    map:SetText("|cffaca399Minimap|r")
    Minimap:Hide()
    function updated() local yes=changed changed=false return yes end
    fire("PLAYER_LOGIN")
    if resume then
        fire("PLAYER_ENTERING_WORLD",reconnectSeat==true,reconnectSeat~=true)
        A.show(resume)
        return -- Preserve the real hello queued by world entry.
    end
    A.show("Loot")
    A.notice("Ready for a simulated drop.")
    out={}
end
-- Extra roster members are local fixtures. Their replies use the host's
-- normal validation and publish path. Only the three real VMs send packets.
local lastDrop,seat
local windowShown
function pulse()
    local shownNow=OXMRaidWindow~=nil and OXMRaidWindow:IsShown()
    if shownNow~=windowShown then
        windowShown=shownNow
        Minimap:SetShown(not shownNow)
        A.lootCard.update()
    end
    labElapsed=(labElapsed or 0)+.25
    local r=A.active
    if fullRaid and A.host() and r and not A.demo and not r.resumedVote and not r.call and not A.pending then
        if lastDrop~=r.id then lastDrop,seat=r.id,4 end
        if seat<=40 then
            if seat%6~=0 then
                A.action(unitNameForLab(seat),r.id,"reply",({"BIS","MS","OS","Pass","MS"})[seat%5+1],"17075,17103")
            end
            seat=seat+1
        end
    end
    advance(.25)
    local batch=connected("player") and table.concat(out,"\n") or ""
    out={}
    return batch
end
-- Synthetic clocks start when the item enters the bag. Reuse empty slots.
local clocks,copies={},{}
C_Container.GetContainerNumSlots=function(b) return b==0 and 20 or 0 end
local function storeCopy(guid,drop)
    for s=1,C_Container.GetContainerNumSlots(0) do
        if not bag[s] then
            bag[s],clocks[guid]=guid,GetTime()+600*s+145
            if drop then copies[guid]={item=drop.item,link=drop.link} end
            return
        end
    end
end
local function otherRecipient(target)
    for _,seat in ipairs({2,3,1}) do
        if seat~=who and seat~=target then return seat end
    end
end
function handoff(fail,wrong,early)
    if not A.pending then return end
    local p=A.pending
    if fail then advance(7) return end
    if fixture then fixture[p.d.slot]=true end
    if early and p.before then
        fire("LOOT_CLOSED")
        storeCopy(p.d.id,p.d)
        fire("BAG_UPDATE_DELAYED")
        return "early"
    end
    fire("LOOT_SLOT_CLEARED",p.d.slot)
    if p.later or p.before then
        storeCopy(p.d.id,p.d)
        fire("BAG_UPDATE_DELAYED")
    else
        local who=p.award.player
        if wrong then who=unitNameForLab(otherRecipient(index(A.units[who] or ""))) end
        fire("CHAT_MSG_LOOT",LOOT_ITEM:format(who,p.d.link))
        return true
    end
end
-- These timers are fixture data, unrelated to a real item's trade lifetime.
local staged
local originalGUID=UnitGUID
function UnitGUID(unit)
    if unit=="NPC" and staged then
        if staged.hiddenID then return nil end
        if staged.changedID then return "Player-1-777777" end
    end
    return originalGUID(unit)
end
local getBag=C_Container.GetContainerItemInfo
function C_Container.GetContainerItemInfo(b,s)
    local data=getBag(b,s)
    local copy=copies[bag[s]]
    if data and copy then data.itemID,data.hyperlink=copy.item,copy.link end
    if data and clocks[bag[s]] then data.isBound=true end
    return data
end
function takeReminder()
    local value=reminder
    reminder=nil
    return value
end
function expireWindow(soon)
    if staged then return "Finish or cancel the open trade." end
    local first
    for _,r in ipairs(A.tradeRows()) do
        local guid=r.drop.guid
        if r.location and r.player~=A.me and clocks[guid] and clocks[guid]>GetTime()
            and (not first or clocks[guid]<clocks[first]) then first=guid end
    end
    if not first then return "Collect a copy for later first." end
    if soon then
        clocks[first]=math.min(clocks[first],GetTime()+55)
        A.watchTrades(true)
        return A.db.tradeAlerts and "Under one minute left. Watch the log." or "Under one minute left. Turn on Reminders in Trades for a message."
    end
    clocks[first]=GetTime()
    if not A.active and not A.confirmOpen() and not A.planIndex.visible() then A.show("Trades") end
    A.notice("Trade window expired. Check the bound copy in Trades.")
    return "First trade window expired."
end
BIND_TRADE_TIME_REMAINING="You may trade this item with eligible players for %s."
local tooltipReady=0
C_TooltipInfo={GetBagItem=function(b,s)
    if GetTime()<tooltipReady then return end
    local guid=bag[s]
    if not guid or not clocks[guid] then return end
    local seconds=math.floor(clocks[guid]-GetTime())
    if seconds<=0 then return end
    local text=("%d min %d sec"):format(math.floor(seconds/60),seconds%60)
    return {lines={{leftText=BIND_TRADE_TIME_REMAINING:format(text)}}}
end}
local function ready()
    local items={}
    for _,r in ipairs(A.tradeRows()) do
        if r.player and r.player~=A.me and r.location and not r.drop.partner and r.order>2 and A.units[r.player]
            and connected(A.units[r.player])
            and not select(2,A.tradeWindow(r.location)) then
            items[#items+1]=r.drop
        end
    end
    return items
end
local cursor
TradeFrame={IsShown=function() return staged~=nil end}
function InCombatLockdown() return false end
function IsModifierKeyDown() return false end
function GetTradePlayerItemInfo(i) return GetTradePlayerItemLink(i) or nil end
function GetCursorInfo() if cursor then return "item",cursor.item end end
function ClearCursor() cursor=nil end
function C_Container.PickupContainerItem(b,s)
    if not staged or b~=0 then return end
    for _,d in pairs(A.db.held) do
        if d.guid==bag[s] and d.award then cursor=d return end
    end
end
function ClickTradeButton(slot)
    if slot~=1 or not staged or not cursor or tradeLink then return end
    staged.drop,staged.award=cursor,cursor.award
    tradeLink,cursor=cursor.link,nil
    fire("TRADE_PLAYER_ITEM_CHANGED",slot)
end
local function offer(d,wrong,empty)
    local n=index(A.units[d.award.player])
    tradeIndex=wrong and otherRecipient(n) or n
    staged={drop=d,award=d.award}
    fire("TRADE_SHOW")
    if empty then return end
    tradeLink=d.link
    fire("TRADE_PLAYER_ITEM_CHANGED",1)
end
function previewTrade(wrong,empty)
    if staged then return "Finish or cancel the open trade." end
    if A.demo or A.active or A.pending then return "Finish the current round or end practice in the addon first." end
    local d=ready()[1]
    if not d then return "Use Assign later, then award a bag copy to another player first." end
    offer(d,wrong,empty)
    if empty then A.notice("Trade open. No items offered yet.") end
    A.show("Trades")
    if empty then return "Trade open with no items. Check in Trades who gets what." end
    return "Trade open. Check the player, then complete or cancel."
end
function tradePending() return staged~=nil end
function simulatePartner(change)
    if not staged then return "Preview a trade first." end
    staged.hiddenID=not change
    staged.changedID=change
    fire("TRADE_ACCEPT_UPDATE",0,0)
    if change then
        staged.changedID=false
        fire("TRADE_ACCEPT_UPDATE",0,0)
    end
    A.refresh()
    if change then return "A different ID appeared briefly. Cancel and reopen this trade." end
    return "Only the name is available. Check the player in game."
end
function cancelTrade()
    if not staged then return "No open trade." end
    fire("TRADE_ACCEPT_UPDATE",0,0)
    fire("TRADE_CLOSED")
    staged,tradeIndex,tradeLink=nil,nil,nil
    A.refresh()
    A.notice("Trade canceled. No items moved.")
    return "Trade canceled. No items moved."
end
local lastTrade
local function finish()
    if not tradeLink then return "No item offered. Add a copy in Trades or cancel." end
    local d=staged.drop
    local slot=A.locateHeld(d)
    if A.demo or A.db.held[d.id]~=d or staged.award~=d.award or not slot or select(2,A.tradeWindow(slot)) then return cancelTrade() end
    fire("TRADE_ACCEPT_UPDATE",1,1)
    for i,g in pairs(bag) do if g==d.guid then bag[i]=nil end end
    fire("TRADE_CLOSED")
    fire("UI_INFO_MESSAGE",LE_GAME_ERR_TRADE_COMPLETE)
    lastTrade=d
    fire("BAG_UPDATE_DELAYED")
    staged,tradeIndex,tradeLink=nil,nil,nil
    A.refresh()
end
function returnTrade()
    if staged or A.demo or A.active or A.pending then return "Finish the open round or trade first." end
    local d=lastTrade
    if not d or not d.partner or A.db.held[d.id]~=d then return "Complete a trade first and do not choose Check it yet." end
    if d.partner==unitNameForLab(2) and raiderOffline then return "Reconnect the trade partner first." end
    if A.locateHeld(d) then return "That copy is already back in your bags." end
    for i=C_Container.GetContainerNumSlots(0),1,-1 do
        if not bag[i] then
            bag[i],lastTrade=d.guid,nil
            fire("BAG_UPDATE_DELAYED")
            A.show("Trades")
            return "The last traded copy returned to backpack slot "..i..". Check the return in Trades."
        end
    end
    return "No free backpack slot."
end
function trade(wrong)
    if staged then return finish() or "Practice trade done. Check the player before you confirm." end
    if A.demo then return "End practice in the addon first." end
    local items=ready()
    if #items==0 then return "No trade ready. Check the player and trade window." end
    for _,d in ipairs(items) do offer(d,wrong) finish() end
    if not wrong then A.notice("Practice trade done. Select the row to check it.") end
    return #items.." simulated trades completed."
end
function example(prioritiesOnly)
    local names={unitNameForLab(1),unitNameForLab(2),unitNameForLab(3)}
    local wishlist=A.json.encode({wishlists={["18832"]={names[1].."|1|1|0",names[2].."|1|1|0",names[3].."(OS)|2|1|0"}}})
    local reserves=A.json.encode({hardreserves={{id=2835}},softreserves={{name=names[2],items={{id=2836}}}}})
    assert(A.import(wishlist.."\n"..reserves,true))
    if prioritiesOnly then
        A.show("Priorities")
        A.notice("Sample priorities loaded on this loot host.")
        return
    end
    assert(A.import(A.json.encode({version=3,assignments={{bossName="The Firelord",sections={
        {title="Interrupt",slots={{player=names[1],label="01"},{player=names[2],label="02",notes="Cover the second cast"}}},
        {title="Heals",slots={{player=names[3],label="West"}}},
        {title="Phase 1",sectionType="map",content={width=100,height=100,room=version==16001 and "fv_hyjal_summit_bandalar_summit_guardian-floorplan" or "teron-arena",elements={
            {type="area",shape="circle",x=36,y=13,width=28,height=31,color="#bf6e5e"},
            {type="area",shape="rect",x=32,y=72,width=36,height=25,color="#4d9689"},
            {type="arrow",x1=29,y1=52,x2=40,y2=41},{type="arrow",x1=71,y1=52,x2=60,y2=41},
            {type="boss",art=version==16001 and "fv_hyjal_summit_bandalar_v4" or "teron",x=50,y=25,label="Boss",facing=180},{x=24,y=58,player=names[1],marker="star"},
            {x=76,y=58,player=names[2]},{x=50,y=82,player=names[3]}}}}
    }},{bossName="The Gatekeeper",sections={{title="Dispel",slots={{player=names[3],label="First"},{player=names[2],label="Backup"}}}}}}})))
    A.show("Plan")
    A.notice("Sample imported. Choose Send to raid, then switch to a raider.")
end
function unitNameForLab(i)
    for n,u in pairs(A.units) do if u=="raid"..i then return n end end
end
-- The candidate list exists independently of which row the operator selected.
local excludeRaider
function restrictSlot(value)
    excludeRaider=value
    fire("LOOT_SLOT_CHANGED",1)
end
function GetMasterLootCandidate(slot,index)
    if not GetLootSlotLink(slot) then return end
    if raiderOffline and index==(fullRaid and 2 or 4) then return end
    if fullRaid then
        if excludeRaider and slot==1 and index==2 then return end
        return unitNameForLab(index)
    end
    if excludeRaider and slot==1 and index==4 then return end
    if index==4 then return unitNameForLab(2) end
    if index==6 then return unitNameForLab(1) end
    if index==8 then return unitNameForLab(3) end
end
-- Send each peer's sample reply through the addon's normal packet path,
-- once, only when that seat has received the practice round.
local practiceId,practiceReply,practiceDrill
function labConnection(online)
    raiderOffline=not online
    if who==2 then out,simulatedRoll,practiceReply={},nil,nil end
    fire("UNIT_CONNECTION","raid2",online)
    fire("GROUP_ROSTER_UPDATE")
    if online and who==2 then
        A.request()
        A.resumeSync(false,true)
    end
end
function joinCouncil(id,drill)
    practiceId,practiceDrill=id,drill
    practiceReply=who==2 and "BIS" or "OS"
    A.show("Loot")
end
function eventsIn(from,data,ch)
    if raiderOffline and (who==2 or from==unitNameForLab(2)) then return end
    fire("CHAT_MSG_ADDON",A.prefix,data,ch or "RAID",from)
    if practiceReply and A.active and A.active.id==practiceId then
        A.respond("reply",practiceReply)
        practiceReply=nil
    end
end
function rollText() local result=simulatedRoll simulatedRoll=nil return result end
function systemText(text)
    if connected("player") then fire("CHAT_MSG_SYSTEM",text) end
end
function whisperSample()
    if raiderOffline then return "Reconnect the raider before simulating a whisper." end
    local r=A.active
    if not r or not r.invite then return "Start a vote as master looter and choose Whisper replies, then Enable replies." end
    local n=unitNameForLab(2)
    if r.replies[n] and not (r.fromChat and r.fromChat[n]) then return n.." already replied through OXM." end
    local reply=r.replies[n]=="MS" and "Pass" or "MS"
    fire("CHAT_MSG_WHISPER","OXM "..r.invite.." "..reply,n,"","","","",0,0,"",0,1,UnitGUID("raid2"))
    if r.replies[n]~=reply then return "Whisper ignored. Check the current round." end
    return n.." whispered "..reply..". Look for /w in the master looter’s Answer column."
end
-- Input fixture only. Use the same system messages as in-game rolls.
function tieSample()
    local r=A.active
    if not A.liveHost() or A.pending or not r or r.rollNo~=1 or not r.rolling or
        next(r.scores) or simulatedRoll or GetTime()>=r.rollClock.deadline then return end
    local lines,tied={},0
    for seat=1,3 do
        if connected("raid"..seat) then
            local name,score=unitNameForLab(seat),44
            if tied<2 and A.rollAllowed(r,name) then tied,score=tied+1,89 end
            lines[#lines+1]=RANDOM_ROLL_RESULT:format(name,score,1,100)
        end
    end
    if tied<2 then return end
    return table.concat(lines,"\n")
end
function GetRaidRosterInfo(i)
    local name=unitNameForLab(i)
    if name then
        local cls,token=UnitClass("raid"..i)
        return name,0,i==2 and 2 or 1,70,cls,token,"Raid",connected("raid"..i)
    end
end
function rosterSample(code)
    assert(A.import(code))
    A.show("Plan")
    A.notice("Three live players. Check raid to find the player in the wrong group.")
end
local initialLoot
function showcase(data,initial)
    local ok,message=A.import(data)
    assert(ok,message)
    -- The bootstrap plan only seeds the loot drill and was never shown.
    if initial then A.planIndex.last=nil initialLoot=A.db.loot end
    A.board,A.mine=false,false
    A.show("Plan")
    A.notice(A.wide and "Bandalar   /   Example roster" or "Choose a formation with Jump to.")
end
-- Keep server time common across clients even when a failed handoff advances
-- the local leader's timer queue ahead of the other simulated players.
function GetServerTime() return time()+math.floor(labElapsed or 0) end

-- Only synthetic history, without notes, equipped items or vote details.
function practiceSave()
    local keys={"id","item","quality","title","player","reply","at","response","class","classColor","itemColor",
        "boss","instance","manual","partner","receipt","uploaded","splitScope"}
    local lines={"OXMRaidDB = {history={"}
    for _,row in ipairs(A.db.history) do
        lines[#lines+1]="{"
        for _,k in ipairs(keys) do
            local v=row[k]
            if type(v)=="string" then lines[#lines+1]=k.."="..string.format("%q",v)..","
            elseif type(v)=="number" or type(v)=="boolean" then lines[#lines+1]=k.."="..tostring(v).."," end
        end
        lines[#lines+1]="},"
    end
    lines[#lines+1]="}}"
    return table.concat(lines,"\n")
end
local lootHost=1
local function setLootHost(seat)
    lootHost=seat
    C_PartyInfo.GetLootMethod=function() return mode,nil,lootHost end
    if version~=16001 then function GetLootMethod() return mode==2 and "master" or "group",nil,lootHost end end
end
function labMaster(seat)
    if seat then
        setLootHost(seat)
        fire("PARTY_LOOT_METHOD_CHANGED")
        if who==seat then A.show("Settings") end
    end
    return lootHost
end
function labController() return mode==2 and lootHost or (labLeader()) end
function swapRules()
    if not A.master or masterBusy() or A.pending or A.tradeOpen() or A.confirmOpen() or editing()
        or A.councilReview or A.loadingCouncil or next(A.rolls) then return false end
    local rules=A.host() and A.councilDefaults() or A.hostRules or {}
    if rules.review then return false end
    local p=A.policy
    return (rules.private and "private" or "open").."/"..(p and table.concat(p.voters,",")
        or rules.leadersOnly and "leaders" or "all").."/"..((p and p.noSelf or not p and rules.noSelf) and "other" or "self")
end
local function method(value)
    if mode~=value then
        mode=value
        if version~=16001 then function GetLootMethod() return mode==2 and "master" or "group",nil,lootHost end end
        fire("PARTY_LOOT_METHOD_CHANGED")
    end
end
LOOT_ITEM,LOOT_ITEM_SELF="%s receives loot: %s.","You receive loot: %s."
local gameRoll,pendingRolls=16,{}
local defaultLink,defaultTime=GetLootRollItemLink,GetLootRollTimeLeft
function GetLootRollItemLink(id)
    return pendingRolls[id] and pendingRolls[id].link or defaultLink(id)
end
function GetLootRollTimeLeft(id)
    local roll=pendingRolls[id]
    return roll and math.max(0,(roll.ends-GetTime())*1000) or defaultTime(id)
end
function beginRoll(item)
    method(3)
    gameRoll=gameRoll+1
    item=item or 18832
    pendingRolls[gameRoll]={item=item,ends=GetTime()+60,
        link=link:gsub("18832",tostring(item)):gsub(gearNames[18832],gearNames[item])}
    fire("START_LOOT_ROLL",gameRoll,60000)
end
-- Use real event handlers. Only the game facade supplies synthetic item
-- metadata, a refusal and a lost clearance. Never replace imported priorities.
local baseInfo,baseLink,baseCount,request=GetLootSlotInfo,GetLootSlotLink,GetNumLootItems,LootSlot
local mixed={
    {7073,"Broken Fang",0}, {4604,"Forest Mushroom",1},
    {2835,"Rough Stone",1}, {2836,"Coarse Stone",1},
    {804,"Large Blue Sack",1,"locked"}, {2004,"Grelin's Report",1,"quest"},
    {2512,"Rough Arrow",1,"refuse"}, {7286,"Black Whelp Scale",1,"silent"}
}
function GetNumLootItems() return fixture and #fixture.items or baseCount() end
function GetLootSlotLink(i)
    if not fixture then return baseLink(i) end
    local v=fixture.items[i]
    if v and not fixture[i] then
        local color=({[2]="1eff00",[3]="0070dd",[4]="a335ee",[5]="ff8000"})[v[3]] or "ffffff"
        return "|cff"..color.."|Hitem:"..v[1]..":0:0|h["..v[2].."]|h|r"
    end
end
function GetLootSlotInfo(i)
    if not fixture then return baseInfo(i) end
    local v=fixture.items[i]
    if not v then return end
    return fixture.items==mixed and 90000+i or v[1],v[2],1,nil,v[3],v[4]=="locked",v[4]=="quest"
end
function LootSlot(i)
    request(i)
    if fixture then
        if fixture.items[i][4]=="refuse" then return false end
        if fixture.items[i][4]=="silent" then return end
        fixture[i]=true
    end
    fire("LOOT_SLOT_CLEARED",i)
end
local raidLead=1
local assistant=true
function UnitIsGroupAssistant(u) return assistant and index(u)==3 end
function labAssistant(value)
    if value~=nil then
        assistant=value
        fire("GROUP_ROSTER_UPDATE")
    end
    return assistant
end
function UnitIsGroupLeader(u) return index(u)==raidLead end
function labLeader(seat)
    if seat then
        raidLead=seat
        fire("GROUP_ROSTER_UPDATE")
    end
    return raidLead
end
function changingLeader()
    return A.master and A.window and not A.demo and not A.pending
end
function openDrops(auto)
    method(2)
    fire("LOOT_OPENED",auto or false)
end
function closeDrops()
    fire("LOOT_CLOSED")
    fixture=nil
end
local queueItems={18832,17103,18832,17075,17103}
local bagItems={18832,18832,17103,17075}
-- Neither mageblade has a claim in the starter sample.
local handoffItems={17103,17103}
function readyForCouncil(drill)
    if drill=="handoffs" then
        if fullRaid or A.hasInbox() or A.hasSkipDraft() or editing() or next(A.db.itemRoutes or {})
            or A.db.skipItems and A.db.skipItems[handoffItems[1]]
            or A.db.quorum or A.db.requireLead or #A.handoffList("Bank")>0 or #A.handoffList("DE")>0
            or A.handoffRotates("Bank") or A.handoffRotates("DE") then return false end
    end
    if drill=="planBagVotes" and (next(bag) or A.pickupReview() or A.hasInbox()) then return false end
    if drill=="queueVotes" or drill=="planVotes" or drill=="planBagVotes" then
        if A.hasSkipDraft() then return false end
        for _,id in ipairs(drill=="planBagVotes" and bagItems or queueItems) do
            if A.db.skipItems and A.db.skipItems[id] then return false end
        end
    end
    -- Never replace a user's imported priorities or interrupt a live exercise.
    return lootHost==1 and raidLead==1 and assistant and swapRules()=="open/all/self"
        and not awaitingDecision() and not A.hasImportDraft() and not A.recovery
        and not A.checkingVote and not next(A.db.held) and #A.db.history==0
        and (who~=1 or (A.db.loot==initialLoot and A.queueMode()=="auto" and A.liveHost()))
end
local function importAction(label)
    local prefix="Import/"..label.."/"
    for i,f in ipairs(frames) do
        if f.oxAction and f.oxAction:sub(1,#prefix)==prefix and visible(f) then return i end
    end
end
function practiceVoters(code)
    local blocked=fileBlocked()
    if blocked~="" then return blocked end
    if editing() and A.rail.tab~="Import" then return "Finish editing before reviewing voters." end
    fillExample(code,"Check code")
    -- Take the same preview path as a manual paste. Never install a policy here.
    local preview=importAction("Check code")
    if preview then labClick(preview) else return "Choose Check code to see the council list." end
end
function practicePicks(code)
    if not readyForCouncil() then return "Existing work kept. Use Start over for a fresh practice round." end
    assert(A.import(code))
    -- Follow the real Settings shortcut so the winner list and search open together.
    A.show("Settings","awards")
    for i,f in ipairs(frames) do
        if f.oxAction=="options/winners" and visible(f) then
            labClick(i)
            return "Brutality Blade is assigned to "..unitNameForLab(2)..". Select the item to check the council pick."
        end
    end
    return "Open Council picks to check the sample."
end
local function practiceDrops(ids)
    fixture={items={}}
    for i,id in ipairs(ids) do
        fixture.items[i]={id,gearNames[id],4}
    end
    openDrops(false)
end
function practicePlanVotes(code)
    if not readyForCouncil("planVotes") then return "Existing work kept. Use Start over for a fresh practice round." end
    assert(A.import(code))
    practiceDrops(queueItems)
    A.show("Loot")
    return "Slots 1 and 3 have a council pick. Choose Plan votes, then Queue picks."
end
function practicePlanBagVotes(code)
    if who~=1 or not readyForCouncil("planBagVotes") then return "Existing work kept. Use Start over for a fresh practice round." end
    assert(A.import(code))
    practiceDrops(bagItems)
    -- Collect one slot at a time through Assign later so even identical
    -- blades get distinct GUIDs from the normal bag confirmation path.
    for slot=1,#bagItems do
        local d=A.drops[slot]
        local _,warning=A.directOnly(d)
        assert(A.holdDrop(d,A.sweep,slot,A.db.loot,warning))
        handoff()
        assert(d.guid and A.db.held[d.id]==d)
        if slot==#bagItems then clocks[d.guid]=GetTime() end
    end
    closeDrops()
    A.show("Loot")
    A.notice("Four drops held. The trade window for Vis'kag has expired.")
    return "Both Brutality Blades have a council pick. Choose Plan votes, then Queue picks."
end
function practiceHandoffs()
    if who~=1 or not readyForCouncil("handoffs") then return "Existing work kept. Use Start over for a fresh practice round." end
    local bank,de=unitNameForLab(2),unitNameForLab(3)
    local bankID,deID=A.handoffGUID(bank),A.handoffGUID(de)
    if not bankID or not deID then return "Check the three raid seats before you start." end
    -- Unrelated priorities keep both copies unclaimed. The same saved
    -- suggestion can be followed for one copy and ignored for the next.
    assert(A.import(A.json.encode({wishlists={["18832"]={bank.."|1|1|0"}}})))
    assert(A.setItemRoute(handoffItems[1],"Bank"))
    assert(A.editHandoff("Bank","add",bank,bankID))
    assert(A.editHandoff("Bank","add",de,deID))
    assert(A.editHandoff("DE","add",de,deID))
    practiceDrops(handoffItems)
    fixture.handoffs=true
    A.show("Loot")
    return "Open slot 1 → Bank / disenchant → Edit bank. Turn on Take turns. "..bank.." goes first."
end
function practiceCouncil(code,drill)
    if drill~="queueVotes" then assert(A.import(code,drill~="reserves")) end
    practiceDrops(drill=="queueVotes" and queueItems or {18832})
    assert(A.open(A.drops[1]))
    practiceId,practiceDrill=A.active.id,drill
    assert(A.respond("reply","MS"))
    if drill=="council" then assert(A.respond("vote",unitNameForLab(2))) end
    A.show("Loot")
    if drill=="queueVotes" then
        A.notice("Practice    /    Choose Queue next. Slots 1 and 3 hold identical blades.")
    elseif drill=="reserves" then
        A.notice("Practice    /    "..unitNameForLab(2).." reserved twice. Each player rolls once.")
    else
        A.notice("Practice    /    The master looter voted for "..unitNameForLab(2)..". Try View voters or Roll setup.")
    end
    return practiceId
end
-- A vote and one reply sheet for a raider whose main window is closed.
function practiceLootCard(code)
    C_Item.GetItemInfoInstant=function(id) return id,nil,nil,gearNames[id] and "INVTYPE_WEAPON" or "INVTYPE_FINGER" end
    if who~=1 then
        practiceId,practiceDrill=nil,"lootCard"
        if who==2 then
            assert(A.import(code,true))
            OXMRaidWindow:Hide()
        end
        return
    end
    assert(A.import(code,true))
    A.db.councilSeconds=60
    practiceDrops({18832,17103})
    assert(A.open(A.drops[1]))
    practiceId,practiceDrill=A.active.id,"lootCard"
    assert(A.queueNext(A.drops[2],A.active,A.sweep))
    assert(A.sheets.request(A.queuedVotes(),A.active,A.sweep))
    A.show("Loot")
end
-- The night so far: two bosses down, tries on the next one, loot and a raid
-- from oxm.gg. The recorder and the website file get what the game would write.
local function base64(s)
    local map="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local list={}
    for i=1,#s,3 do
        local a,b,d=s:byte(i,i+2)
        local n=a*65536+(b or 0)*256+(d or 0)
        for j=1,4 do
            local k=math.floor(n/64^(4-j))%64+1
            list[#list+1]=j-2>(b and 1 or 0)+(d and 1 or 0) and "=" or map:sub(k,k)
        end
    end
    return table.concat(list)
end
local dataOptions={scan=true,collect=true}
OXMRaidData={status=function() return {ready=true,scan=dataOptions.scan,collect=dataOptions.collect,records=0} end,
    setScan=function(on) dataOptions.scan=on return true end,setCollect=function(on) dataOptions.collect=on return true end}
function practiceTonight(plan)
    if A.demo or A.active or A.pending or next(A.db.held) or #A.db.history>0 then
        return "Use a fresh Studio session for tonight's raid. Existing work was kept."
    end
    if plan and not A.db.plan then showcase(plan,true) end
    local key=A.forever and "fv_hyjal_summit" or "black_temple"
    local now,bosses,ids=GetServerTime(),nil,{}
    -- The tries are on a boss of the loaded plan, so there is a job to show.
    local try,first,second=3,1,2
    for i,p in ipairs(A.db.plan and A.db.plan.pages or {}) do
        for raid,list in pairs(A.raidBosses) do
            for n,b in ipairs(list) do
                if not bosses and not p.roster and (b[1]==p.boss or b[1]==p.title) then
                    key,bosses,try=raid,list,n
                    first,second=n==1 and 2 or 1,n<=2 and 3 or 2
                    for row=1,math.min(2,#p.rows) do p.rows[row].name=unitNameForLab(who) end
                end
            end
        end
    end
    bosses=bosses or A.raidBosses[key]
    for id,name in pairs(A.encounters) do if not ids[name] or id<ids[name] then ids[name]=id end end
    function GetInstanceInfo() return A.raidList[key].name,"raid",4,"",25,0,false,A.raidList[key].map or 0 end
    local names={}
    for i=1,3 do names[i]=unitNameForLab(i) end
    -- boss, seconds since the pull, length, health left (nil: killed)
    for _,p in ipairs({{first,6900,254},{second,5700,121,48.2},{second,5300,307},{try,4300,95,71.4},{try,3700,188,43.6},{try,2900,143,58},{try,700,221,22.7}}) do
        local boss=bosses[p[1]][1]
        table.insert(OXMRaidSync.pulls,{e=ids[boss] or 0,n=boss,k=p[4]==nil,h=p[4],a=now-p[2],b=now-p[2]+p[3],d=4,s=25,i=A.raidList[key].map or 0,p=names})
    end
    OXMRaidSite="oxs2:"..base64(A.json.encode({v=2,at=now-7200,expires=now+80000,app="1.0.0",account={name="Studio"},uploads={at=now-7300},
        raids={{splitId="tonight",name=A.raidList[key].name.." Main Raid",raidInstance=key,startsAt=now-7500,loot={}}}}))
    A.site.init()
    A.tonight.init(now-7200)
    local function award(i,item,title,to,reason,ago,boss)
        A.db.history[#A.db.history+1]={id="oxr-tonight-"..i,at=now-ago,player=unitNameForLab(to),receipt=unitNameForLab(to),reply=reason,
            class=select(2,UnitClass("raid"..to)),item=item,quality=4,title=title,response=reason,votes=2,boss=bosses[boss][1],instance=A.raidList[key].name}
    end
    award(1,17103,"Azuresong Mageblade",3,"BIS",6500,first)
    award(2,18832,"Brutality Blade",who==2 and 2 or 1,"MS",6400,first)
    award(3,17075,"Vis'kag the Bloodletter",2,"OS",4800,second)
    if who==1 then
        A.db.held["studio-tonight"]={id="studio-tonight",item=17103,quality=4,title="Azuresong Mageblade",link="",source="Bag",guid="Item-studio-tonight",
            award={player=unitNameForLab(2),response="MS",class=select(2,UnitClass("raid2")),at=now-600,recipientGUID=UnitGUID("raid2")}}
        bag[1],copies["Item-studio-tonight"],clocks["Item-studio-tonight"]="Item-studio-tonight",
            {item=17103,link=(link:gsub("18832",17103):gsub(gearNames[18832],gearNames[17103]))},GetTime()+101*60
        A.owed.changed()
    end
    A.show("Tonight")
    A.notice("")
    return "The raid is running. Click a boss to see its assignments."
end
function practiceQuestion()
    if A.demo then return "End the private practice first." end
    function GetInstanceInfo() return A.raidList[A.forever and "fv_hyjal_summit" or "black_temple"].name,"raid",4,"",25,0,false,534 end
    OXMRaidWindow:Hide()
    A.logCard.ask(function(on) A.recorder.set("log",on) print(on and "Combat log on in raids." or "Combat log stays off.") end)
    return "The question appears after a few seconds, once per character."
end
-- Raid setup on the host's seat only. The extra players exist for this client
-- alone: some join a moment after the invite, one says no, one is offline.
ERR_INVITE_PLAYER_S="You have invited %s to join your group."
ERR_DECLINE_GROUP_S="%s declines your group invitation."
ERR_BAD_PLAYER_NAME_S="Cannot find player '%s'."
local labGroup,labAway={},{}
local plainOnline,plainRoster=UnitIsConnected,GetRaidRosterInfo
function UnitIsConnected(u) return plainOnline(u) and not labAway[index(u)] end
function GetRaidRosterInfo(i)
    local n,rank,group,level,class,token,zone,online=plainRoster(i)
    if n then return n,rank,labGroup[i] or group,level,class,token,zone,online and not labAway[i] end
end
local function groupsChanged() C_Timer.After(.3,function() fire("GROUP_ROSTER_UPDATE") end) end
function SetRaidSubgroup(i,g) labGroup[i]=g groupsChanged() end
function SwapRaidSubgroup(i,j)
    local _,_,a=GetRaidRosterInfo(i)
    local _,_,b=GetRaidRosterInfo(j)
    labGroup[i],labGroup[j]=b,a
    groupsChanged()
end
local function freeGroup()
    for g=8,1,-1 do
        local n=0
        for i=1,#names do if select(3,GetRaidRosterInfo(i))==g then n=n+1 end end
        if n<5 and n>0 or n==0 and g<=math.ceil((#names+1)/5) then return g end
    end
    return 8
end
local answered=0
function C_PartyInfo.InviteUnit(name)
    answered=answered+1
    local n=answered
    fire("CHAT_MSG_SYSTEM",(n==5 and ERR_BAD_PLAYER_NAME_S or ERR_INVITE_PLAYER_S):format(name))
    if n==5 or n==7 then return end
    C_Timer.After(n==3 and 2 or 3+n%4,function()
        if n==3 then fire("CHAT_MSG_SYSTEM",ERR_DECLINE_GROUP_S:format(name)) return end
        local group=freeGroup()
        names[#names+1]={name:match("^%S+"),name:match(" (.+)$") or ""}
        labGroup[#names]=group
        fire("GROUP_ROSTER_UPDATE")
    end)
end
function practiceSetup(sorting)
    if who~=1 or A.demo or A.active or A.pending or A.window or fullRaid or #names>3 then return "Use a fresh three-player raid for the raid setup. Existing work was kept." end
    local first,last={},{"Ash","Brook","Cole","Dell","Frost","Grove","Hart"}
    for n in ("Aster Aven Beck Brina Calyx Cora Darin Dew Ember Enya Fern Flint Gale Gwen Hale Iris Ivy Juno Kale Lark Lyra Moss Nash Nyx Petra"):gmatch("%S+") do first[#first+1]=n end
    local token={"WARRIOR","MAGE","PRIEST","HUNTER","PALADIN","ROGUE","SHAMAN","WARLOCK","DRUID"}
    local entries={}
    for i=1,28 do
        local name=i<=3 and unitNameForLab(i) or first[i-3]..(A.forever and " "..last[i%7+1] or "")
        -- Bench players come last. Everyone else is spread over the groups.
        entries[i]={position=i<=25 and (i*7-7)%25 or i-1,name=name,class=token[(i-1)%9+1]}
        if i>3 and i<=(sorting and 25 or 14) then names[i]={name:match("^%S+"),name:match(" (.+)$") or ""} end
    end
    if not sorting then names[#names+1]={"Zora",A.forever and "Quill" or ""} labAway[9]=true end
    for i=1,#names do labGroup[i]=math.floor((i-1)/5)+1 end
    A.adoptPlan(A.fromRoster({version=1,type="roster",expansion=A.forever and "CLASSIC_PLUS" or "TBC",raidSize=25,sourceName="Tuesday raid",entries=entries}))
    fire("GROUP_ROSTER_UPDATE")
    A.invites.review=sorting and A.invites.preview() or nil
    A.show("Setup")
    A.notice("")
    return sorting and "Choose Move players and watch the groups. A click on Stop ends it." or "Choose Invite missing. One player says no and one is offline."
end
-- What the game says about other players' buffs. Only the raid check reads it.
local labBuffs,labGone,labDead,labHidden={},{},{},{}
local veil={}
function issecretvalue(v) return v==veil end
local spells={[1243]={"Power Word: Fortitude",135987},[1126]={"Mark of the Wild",136078},[1459]={"Arcane Intellect",135932},[20217]={"Blessing of Kings",135995},
    [20484]={"Rebirth",136080},[20707]={"Soulstone Resurrection",136210},[29166]={"Innervate",136048},[16190]={"Mana Tide Totem",135861},
    [2825]={"Bloodlust",136012},[32182]={"Heroism",132313},[10060]={"Power Infusion",135939},[34477]={"Misdirection",132180},
    [33206]={"Pain Suppression",135936},[1022]={"Blessing of Protection",135964},[633]={"Lay on Hands",135928},
    [19752]={"Divine Intervention",136106},[6346]={"Fear Ward",135902},[740]={"Tranquility",136107}}
C_Spell=C_Spell or {}
function C_Spell.GetSpellName(id) return spells[id] and spells[id][1] end
function C_Spell.GetSpellTexture(id) return spells[id] and spells[id][2] end
function UnitIsVisible(u) return not labGone[index(u)] end
function UnitIsDeadOrGhost(u) return labDead[index(u)]==true end
function GetInventoryItemDurability(slot) return slot==5 and 64 or 92,100 end
C_UnitAuras={GetAuraDataByIndex=function(u,i)
    if labHidden[index(u)] then return i<=4 and veil or nil end
    local id=(labBuffs[index(u)] or {})[i]
    return id and {spellId=id} or nil
end}
-- 25 players shortly before a pull. Most are ready, a few are not.
function practiceRaidCheck()
    if #names>3 then return "Use a fresh three-player raid for the raid check. Existing work was kept." end
    local why=practiceSetup(true)
    if #names<25 then return why end
    A.invites.review=nil
    local food,battle,guardian=A.forever and 1249519 or 33256,A.forever and 17538 or 28497,not A.forever and 39627 or nil
    local flask=A.forever and 17628 or 28520
    for i=1,25 do labBuffs[i]={food,flask,10938,9885,20217,10157} end
    for i=6,24,3 do labBuffs[i]={food,battle,10938,9885,20217,10157,guardian} end
    local function without(i,...)
        for _,id in ipairs({...}) do for n=#labBuffs[i],1,-1 do if labBuffs[i][n]==id then table.remove(labBuffs[i],n) end end end
    end
    without(4,food,flask) without(8,food) without(13,food,10938) without(17,flask,10938)
    if guardian then without(12,guardian) else without(12,battle) end
    without(20,20217) without(11,10938) without(7,10157)
    labAway[16],labGone[22],labHidden[19],labDead[10]=true,true,true,true
    fire("GROUP_ROSTER_UPDATE")
    A.show("RaidCheck")
    advance(.1)
    A.refresh()
    return "Tell the raid sends one line to raid chat. Nothing is sent before the click."
end
-- 25 players right after a kill. The next boss has other players, so the
-- message is on screen and Raid setup shows that boss.
function practiceSwaps()
    if #names>3 then return "Use a fresh three-player raid for the player changes. Existing work was kept." end
    local why=practiceSetup(true)
    if #names<25 then return why end
    A.invites.review=nil
    local key=A.forever and "fv_hyjal_summit" or "black_temple"
    local bosses,roster,ids=A.raidBosses[key],A.db.plan.pages[1],{}
    for id,name in pairs(A.encounters) do if not ids[name] or id<ids[name] then ids[name]=id end end
    function GetInstanceInfo() return A.raidList[key].name,"raid",4,"",25,0,false,A.raidList[key].map or 0 end
    local seats,class,bench={},{},{}
    for _,row in ipairs(roster.rows) do
        class[row.name]=row.class
        if row.seat<25 then seats[row.seat+1]=row.name else bench[#bench+1]=row.name end
    end
    local out,join={},{}
    local function swap(seat,n)
        out[#out+1]={name=seats[seat],class=class[seats[seat]]}
        join[#join+1]={name=bench[n],class=class[bench[n]],["for"]=seats[seat]}
        seats[seat]=bench[n]
    end
    swap(9,1) swap(17,2)
    seats[4],seats[20]=seats[20],seats[4]
    local me,healer=unitNameForLab(1),unitNameForLab(3)
    local function job(name) return {{title="Front tank",sectionType="logic_group",groups={{title="Front tank",size=1}},slots={{position=0,player=name,class=class[name]}}}} end
    local data=A.plan({version=3,addon=1,assignments={{bossName=bosses[1][1],sections=job(me)},
        {bossName=bosses[2][1],sections=job(me),changes={out=out,join=join,seats=seats,
            spec={{name=me,class=class[me],from="Fury",to="Protection"},{name=healer,class=class[healer],from="Shadow",to="Holy"}}}},
        {bossName=bosses[3][1],sections=job(me)}}})
    table.insert(data.pages,1,roster)
    A.adoptPlan(data)
    fire("ENCOUNTER_START",ids[bosses[1][1]],bosses[1][1],4,25)
    advance(214)
    fire("ENCOUNTER_END",ids[bosses[1][1]],bosses[1][1],4,25,1)
    A.show("Setup")
    A.invites.choose(3)
    OXMRaidWindow:Hide()
    advance(3)
    return "A boss is down. Click the first message to set up the raid for the next one."
end
-- 25 players and their big cooldowns. TBC is in the middle of a boss fight,
-- Forever stands between two pulls after "Ask the raid".
function practiceCooldowns(small)
    if #names>3 then return "Use a fresh three-player raid for the cooldowns. Existing work was kept." end
    local why=practiceSetup(true)
    if #names<25 then return why end
    A.invites.review=nil
    labAway[16],labDead[18]=true,true
    fire("GROUP_ROSTER_UPDATE")
    local byClass={}
    for i=1,#names do
        local class=select(2,UnitClass("raid"..i))
        byClass[class]=byClass[class] or {}
        table.insert(byClass[class],i)
    end
    local function unit(class,n) return "raid"..byClass[class][n] end
    local function said(class,n,text) A.cooldowns.said(A.unitName(unit(class,n)),text) end
    local function cast(class,n,id) A.cooldowns.cast(unit(class,n),id) end
    A.adoptPlan({v=1,title="Tuesday raid",pages={{title="Assigned spells",rows={
        {label="Innervate 1",name=A.unitName(unit("DRUID",2)),note=""},
        {label="Power Infusion",name=A.unitName(unit("PRIEST",1)),note=""}},maps={}}}})
    said("DRUID",1,"a0,c0,m0") said("DRUID",2,"a0,c0,m190") said("PALADIN",1,"i0,j0,k0") said("PALADIN",2,"i0,j1130,k0")
    said("PRIEST",1,"f0,l0") said("WARLOCK",1,"b0") said("SHAMAN",1,A.forever and "d0" or "d0,e0")
    if A.forever then
        said("DRUID",1,"a1325") said("SHAMAN",2,"d95")
        A.show("Cooldowns")
        advance(.1)
        A.refresh()
        return "In a fight the game hides what others use, so ready turns into unknown with the next pull."
    end
    said("PRIEST",2,"h0,l0") said("HUNTER",1,"g0") said("HUNTER",2,"g0") said("SHAMAN",2,"e0")
    fire("PLAYER_REGEN_DISABLED")
    cast("HUNTER",1,34477) advance(4) cast("SHAMAN",1,2825) advance(37) cast("DRUID",1,26994) advance(21) cast("DRUID",2,29166)
    cast("PRIEST",2,33206) advance(9) cast("PALADIN",2,10278) cast("PRIEST",1,10060) advance(3) cast("SHAMAN",1,16190)
    A.show("Cooldowns")
    advance(.6)
    A.refresh()
    if small then
        A.db.cooldownList,A.db.cooldownListAt=true,{x=90,y=180}
        OXMRaidWindow:Hide()
        A.cooldowns.updateList()
        return "The small list with the window closed. Drag it where you like. Reopen the window to lock it."
    end
    return "A boss fight. Names in colour are ready, a time says when the next one is."
end
-- Four items for other players. One runs out soon, one has just been looted.
function practiceTradeTime()
    if who~=1 or A.demo or A.active or A.pending or A.window or next(bag) or #A.db.history>0 then return "Use a fresh Studio session for trade times. Existing work was kept." end
    A.db.tradeAlerts=nil
    for i,v in ipairs({{17103,3,64},{18832,2,31},{17075,3,95},{18832,2,8.5}}) do
        local guid="studio-time-"..i
        local item=link:gsub("18832",v[1]):gsub(gearNames[18832],gearNames[v[1]])
        bag[i],copies[guid],clocks[guid]=guid,{item=v[1],link=item},GetTime()+v[3]*60
        local id="oxr-studio-"..time().."-"..i
        A.db.held[id]={id=id,item=v[1],quality=4,title=gearNames[v[1]],link=item,source="Bag",guid=guid,originSlot=i,
            award={player=unitNameForLab(v[2]),response=i==3 and "OS" or "MS",recipientGUID=UnitGUID("raid"..v[2])}}
    end
    A.db.tradeAlerts=true
    A.watchTrades(true)
    A.owed.changed()
    A.show("Trades")
    A.notice("")
    return "The shortest time is on top. Switch to player 2 to see what they still get."
end
function longQueue(auto)
    if masterBusy() or A.pending then return false end
    local ids={18832,17103,17075}
    fixture={items={}}
    for i=1,24 do
        local id=ids[(i-1)%#ids+1]
        fixture.items[i]={id,gearNames[id],4}
    end
    openDrops(auto)
    A.show("Loot")
    return true
end
function filterDrops(auto,delayed)
    if masterBusy() or A.pending then return false end
    fixture={items={filterItems[1],filterItems[1],filterItems[2],filterItems[3],filterItems[4],
        filterItems[5],filterItems[6],{18832,gearNames[18832],4}}}
    delayFilterInfo=delayed
    openDrops(auto)
    delayFilterInfo=nil
    A.show("AutoLoot")
    A.notice(A.sweep.mode=="off" and "Queue off. No drops added. Change Settings → Loot queue and reopen to try again."
        or delayed and select(3,A.filteredCount(A.sweep))>0 and "Details loaded. Choose Queue ready to apply your filters."
        or delayed and "Load sample priorities, choose Ask and enable a filter. Close loot and repeat."
        or A.sweep.mode=="ask" and "Queue ready adds Review rows only. Use Queue once to add an individual copy."
        or not A.freshPriorities() and "Load sample plan & priorities, close loot and try again."
        or A.filteredCount(A.sweep)>0 and "Queue once restores a single copy. Queue skipped restores all. Neither awards loot."
        or "Open Settings → Loot queue, close the loot window and repeat to see skips.")
    return true
end
function mixedDrops(auto)
    if A.demo or masterBusy() or A.pending then return false end
    fixture={items=mixed}
    openDrops(auto)
    closeDrops()
    A.show("AutoLoot")
    A.notice("Mixed loot practice. Turn Settings → Junk loot on or off, then repeat to compare.")
    return true
end
function masterMode() method(2) end
function awaitingDecision() return A.confirmOpen() or A.planIndex.visible() or A.players.visible() or A.planStatus.visible() or A.whispers.visible() or false end
-- Rehearse WoW's save/login events without leaving the browser. The full
-- saved-variable round trip in tests/sync.mjs also replaces the Lua VM.
function reloadVote(expired,delayed)
    local r=A.active
    if A.recovery and not r and not expired and A.host() and not A.demo and not A.pending
        and not A.tradeOpen() and not A.confirmOpen() and not A.window and not next(A.rolls) then
        fire("PLAYER_LOGOUT")
        fire("PLAYER_LOGIN")
        fire("PLAYER_ENTERING_WORLD",false,true)
        A.show("Loot")
        return A.recovery and "Host reload simulated. The saved vote keeps its original deadline." or "Vote closed. Check the original bag copy."
    end
    if not r or expired then
        if not A.host() or A.demo or r or A.pending or A.tradeOpen() or A.confirmOpen()
            or A.window or next(A.rolls) or A.recovery or not (A.policy or A.councilReview) then
            return "Load Council permissions as master looter and finish live loot first."
        end
        fire("PLAYER_LOGOUT")
        if expired then A.db.savedCouncil.at=A.db.savedCouncil.at-91 end
        fire("PLAYER_LOGIN")
        fire("PLAYER_ENTERING_WORLD",false,true)
        A.show("Loot")
        return A.councilReview and "Check who votes. Choose Review rules or import the council list again." or "Loot host reload simulated. Council list restored."
    end
    if not A.host() or not r or A.demo or r.source~="Bag" or r.rollNo or A.pending or A.tradeOpen()
        or A.confirmOpen() or A.window or next(A.rolls) or A.rail.tab~="Loot" then
        return "Close the loot window, open an In bags row in Loot and collect replies first."
    end
    if not r.private and not next(r.replies) and not next(r.votes) then return "Collect at least one reply first." end
    fire("PLAYER_LOGOUT")
    if delayed then tooltipReady=GetTime()+3 end
    fire("PLAYER_LOGIN")
    fire("PLAYER_ENTERING_WORLD",false,true)
    A.refresh()
    if A.checkingVote then return "Host reload simulated. Waiting for the original bag copy and trade timer." end
    return A.recovery and "Host reload simulated. Review the saved vote in Loot." or "Vote closed. Check the original bag copy."
end
local function councilHint(tab,r)
    local raider,assistantName=unitNameForLab(2),unitNameForLab(3)
    local reserves=practiceDrill=="reserves"
    if practiceDrill=="queueVotes" and tab=="Loot" and not r.rolling then
        if not A.host() then return "Switch to "..r.host.." to arrange the next votes." end
        return A.nextVote() and "Cancel this vote to see the queue. Start next vote opens the first waiting slot."
            or "Choose Queue next. Try slot 3, then slot 2 to set your own voting order."
    end
    if tab=="RollSetup" then
        if reserves then return "Choose Soft reserves, check that only two players can roll, then Start roll." end
        return "Choose Main spec. Check which MS and BIS replies are included, then Start roll."
    elseif tab=="Voters" and A.host() then
        if not A.awaitingVote(r,assistantName) then return "Check the votes, then choose Back to loot → Roll setup." end
        return (r.reminded and "Reminder queued. " or "Choose Remind. ").."Switch to "..assistantName.." to vote."
    elseif tab=="Loot" then
        if r.rolling then
            if not A.rollAllowed(r,A.me) then return "You’re outside this roll. Switch to an included player to roll." end
            if A.host() and r.rollNo==1 and not next(r.scores) then
                return "Try Simulate a top tie now, or choose Roll on each included seat."
            end
        elseif r.rollNo then
            if A.host() and select(2,A.rollTop(r))>1 then return "Choose Roll again. Only the tied players can roll." end
            if reserves then return "Compare scores as master looter. Select a player and choose Award." end
            return "The master looter chooses who gets it. Compare the rolls, the votes and the council pick before awarding."
        elseif A.host() then
            if not r.replies[raider] or not r.replies[assistantName] then return "Waiting for sample replies from the other two seats." end
            if reserves then return "Three reserves, two players. Choose Roll setup → Soft reserves." end
            if r.reminded and A.awaitingVote(r,assistantName) then return "Switch to "..assistantName..", select a player and choose Vote." end
            if A.awaitingVote(r,assistantName) then return "Try View voters → Remind, or Roll setup → Main spec to limit the roll." end
            return "Try Roll setup → Main spec, or select the council pick and choose Award."
        elseif reserves then
            return "Return to "..r.host.." for Roll setup → Soft reserves. Each player rolls once."
        elseif who==3 and A.awaitingVote(r,A.me) then
            return "Select "..raider.." to back the council pick, or choose another player. Click Vote."
        else
            return "Return to "..r.host.." for Roll setup. Only MS and BIS qualify for Main spec."
        end
    end
end
-- Guidance comes from the same client as the visible widgets.
function practiceHint(paused)
    if not OXMRaidWindow:IsShown() and practiceDrill=="lootCard" then return "Answer both items on the card. Drag an empty spot to move it." end
    if not OXMRaidWindow:IsShown() then return "Choose Reopen addon to return to the raid." end
    local modal,review=A.confirmOpen()
    if review=="stale" then return "Choose Back to see what changed. The item hasn’t been awarded." end
    if review=="reserve" then return "Check the reserve on OXM. Choose Reserved copy or Other copy and an award reason." end
    if review=="open" then return "Check the copy and player. Choose an award reason to enable Confirm." end
    if review=="ready" then return "Check the copy, player and reason. Confirm or choose Back to review." end
    if modal then return "Read the prompt, then confirm if available or choose Back." end
    if A.players.visible() then return "Highlight a response, then choose a name to review that player." end
    if A.planStatus.visible() then
        if A.planStatus.auditing() then
            if A.audit and A.audit.sent then return "The match count includes the master looter. Only three seats run clients in Studio. Use Check again for a full comparison." end
            return "Compare versions, plans and voting rules. Between rounds the master looter can share rules and watch confirmations here."
        end
        if paused then return "Unpause the plan in Game conditions, then choose Check missing." end
        local _,ready=A.planCheckState(A.shared)
        if ready then return "Choose Check missing to retry without publishing a new version." end
        return "Switch to a raider and choose Plan → Mark reviewed. Return here to see who has it and who reviewed it."
    end
    local tab,r=A.rail.tab,A.active
    if fixture and fixture.handoffs and not A.pending then
        if tab=="Settings" then return "Choose Awards → Guild bank and disenchant to check your saved players. Return to Loot to review each copy." end
        if tab=="Handoffs" then
            for _,frame in ipairs(frames) do
                if frame.handoff and visible(frame) then
                    if not frame.handoff.kind then break end
                    if frame.handoff.kind=="Routes" then
                        return frame.handoff.route and "Choose a destination to save it, or Item routes to go back."
                            or "Select a saved route to edit it or choose Add item. Your practice changes stay here."
                    end
                    if r and r.lootSlot==1 and frame.handoff.kind=="Bank" then
                        if not A.handoffRotates("Bank") then return "Turn on Take turns, then choose Done." end
                        return "Choose Done → Review bank. The order changes only after you check that it is handed over."
                    end
                    return "Choose Done to return to both lists."
                end
            end
        end
        if tab=="Handoffs" and not r then return "Choose Item routes to check #17103. Edit bank and Edit disenchant change your lists." end
        if r and r.source=="Master" and not r.rolling and (tab=="Loot" or tab=="Handoffs") then
            if r.lootSlot==1 and not A.handoffRotates("Bank") then
                return (tab=="Loot" and "Choose Bank / disenchant → " or "Choose ").."Edit bank. Turn on Take turns, then choose Done."
            end
            local action=r.lootSlot==1 and "Review bank" or "Review disenchant"
            return (tab=="Loot" and "Choose Bank / disenchant → " or "Choose ")..action..". Check the name and reason before confirming."
        end
        if tab=="Loot" and not r then
            if A.handoffPending("Bank") then return "Open the Check it row. Confirm only if the slot and loot message match. This moves the bank list on." end
            if next(A.db.held) then return "Open the Check it row. Check the slot and loot message before you confirm." end
            if A.drops[1] then return "Open slot 1 and choose Bank / disenchant." end
            if A.drops[2] then
                local first=A.handoffList("Bank")[1]
                local nextBank=first and A.handoffRotates("Bank") and first.name.." is next for the bank. " or ""
                return nextBank.."Open slot 2 → Bank / disenchant → Review disenchant."
            end
            return "Check History → Saved awards → Bank and disenchant to see what went to the bank and enchanter."
        end
    end
    if tab=="Hold" then
        if A.pending then return "Wait for the game to confirm the new bag copy." end
        return next(A.drops) and "Select Move to bags for one slot, then confirm. The other copies stay put."
            or "Choose Trades to check timers or Loot queue to open an item in your bags and start voting."
    end
    if tab=="Loot" and (A.councilReview or (A.hostRules and A.hostRules.review)) then
        return A.host() and "Choose Review rules, then Who votes, or import a fresh council list." or "The loot host must check the voting rules."
    end
    if A.whispers.rollVisible() then
        return "Copy the selected line for group chat. Studio sends nothing. Choose Back to watch the rolls."
    end
    if A.whispers.visible() then
        if r and r.invite then return "Choose Back, then Game conditions → Simulate whisper reply. No chat is sent." end
        return "Choose Enable replies to create a code for this copy, or Back to leave it off."
    end
    if tab=="Import" then
        local mode=A.importMode()
        if mode=="picks" then return "Check each changed copy. Back to result changes nothing." end
        if mode=="changes" then return "Hover to compare notes. Back to result changes nothing." end
        if mode=="inbox" then return "Check the raid and what changes. Use it updates this seat only. Share it from Plan." end
        if mode=="council" then
            if importAction("Use it anyway") then return "Use it anyway leaves nobody able to vote. Back keeps the current rules." end
            if not importAction("Use it") then return "Only to look at. The loot host can change voters between votes. Back keeps your draft." end
            return "Check who gains or loses a vote. Only assistants and leaders on the list can vote. Use it shares the rules. Back keeps the current rules."
        end
        if mode=="batch" then return "Choose Assignments, Loot list or Both. Send to raid shares the plan. The loot host loads their own loot list." end
        if mode=="review" then return "Check what changes before you choose Use it. Back keeps your draft and saved data." end
        if mode=="format" then return "Choose the raid size first. Back keeps the draft." end
        if A.hasImportDraft() then return "Check code reads one or more codes and shows what they change. Nothing is used yet." end
        if A.hasInbox() then return "Choose Open update to look at the new version." end
        return (A.host() or A.leader==A.me) and "Open Test codes and choose Fill import, or paste your own export." or "Paste an export, or switch to the loot host or raid leader to try Test codes."
    end
    if tab=="Plan" then
        if paused and who==2 then return "The plan is paused. Resume it in Game conditions, then choose Request sync if needed." end
        if A.planProgress() then return "The leader’s plan is arriving. You can keep using the addon during the transfer." end
        if not (A.received or A.db.plan) then return "Send the plan from the leader first, then open Plan on this seat." end
        if A.planIndex.visible() and A.shared then
            return "Choose a destination to preview it. Reopen Jump to and pin that view for everyone."
        end
        local pin=A.receivedPin
        if pin and pin.page>0 and (pin.page~=(A.page or 1) or pin.step~=(A.step or 1)) then
            return "The leader pinned "..A.received.pages[pin.page].title..". Choose Go to pin when ready."
        end
        if who~=raidLead then
            local state=A.planReviewState()
            if state=="reviewed" then return "Switch back to the leader and open Plan → Sync details to see your confirmation." end
            if state=="sending" then return "Waiting for the leader to confirm your review. You can keep reading." end
            if state=="ready" then return "Check your YOU markers across the plan, then choose Mark reviewed to tell the leader." end
            return "Check your name and the YOU marker on the shared plan."
        end
        if A.shared then
            local _,ready=A.planCheckState(A.shared)
            if ready then return "Open Sync details to see who is still waiting." end
            return "Switch to the raider and open Plan to check the shared assignments."
        end
        return "Send the plan, then switch character to check your assignment."
    end
    if tab=="Mine" then
        if A.host() then
            if A.personal.sharing() then return "Switch to the raider. Open Priorities → My wishes → Request mine." end
            if A.freshPriorities() then return "Choose Allow requests, then Confirm to let each player check their own wishes." end
            return "Load Council + wishlist + reserves from Test codes, then open My wishes."
        end
        if A.personal.waiting() then return "Waiting for a private reply. You can keep using the other tabs." end
        if A.personal.view then return "Only you see this. It disappears after one minute and does not change your own import." end
        return "Choose Request mine after the loot host allows requests in Priorities → My wishes."
    end
    if tab=="Priorities" then
        if r or next(A.drops) or next(A.rolls) or next(A.db.held) then return "Return to Loot to review the current items." end
        return "Try Open two identical drops, then open Loot on the loot host to check the picks."
    end
    if tab=="History" then return "See who got what here. Check Loot → Trades for items in your bags." end
    if tab=="Trades" then
        if staged and not tradeLink then return "Choose Add to trade for the right player. Cancel if the name is wrong." end
        if staged then return "Check the player and item. Complete this trade or cancel." end
        for _,d in pairs(A.db.held) do
            if d.returnedFrom then return "Select Check return. Cancel the award to vote on this copy again." end
        end
        return "After awarding a bag item, use Open empty trade to offer the copy yourself."
    end
    if tab=="Changes" then return "Select a change to open that boss or phase. Back to plan keeps your current view." end
    if tab=="Readiness" then
        return "Choose Who votes to check voters. Import a loot list or raid plan on the loot host, then choose Look again."
    end
    if tab=="Settings" then
        if A.host() then return "Change a council rule, then switch seats to check it synced. Try Loot queue to skip an item." end
        return "The voting rules come from the loot host. Change Notices & display here, then switch seats to check only you see it."
    end
    if tab=="Filters" then
        if not A.freshPriorities() then return "Load priorities on the loot host before testing filters." end
        if A.window then return "Changes apply to new drops. Close loot window before repeating the test." end
        return "Choose categories, then open Game conditions and select Open filter test."
    end
    if tab=="AutoLoot" and A.sweep and A.sweep.mode=="ask" then
        return "Queue ready adds Review rows only. Use Queue once to bring back one skipped copy."
    end
    if tab=="AutoLoot" and A.filteredCount(A.sweep)>0 then
        return "Choose Queue once for one copy, or Queue skipped for all filtered copies."
    end
    if tab=="NextVote" and not A.pending then
        local bags=next(A.db.held) and A.bagVotePlan(r)
        if bags then
            if r then return "Select other bag copies in order, then choose Back to loot. The current vote stays open." end
            if A.hasBagVotes(bags,nil) then return "Choose Start next vote for the first queued copy, or Back to loot to review the order." end
            return "Select tradable copies in order. Queue picks adds copies with a council pick."
        end
        if not r then
            if A.nextVote() then return "Choose Start next vote to open the first slot, or Back to loot to review the queue." end
            return "Select slots in order or use Queue all. Queue picks appears for drops with a council pick."
        end
        return "Select slots in order. Select one again to remove it. Choose Back to loot when ready."
    end
    if tab=="Voters" and r and r.voteRound and not r.rollNo and not r.call and not A.pending and A.awaitingVote(r,A.me) then
        return "Voting restarted. Choose Back to loot, select a player and vote again. Your loot reply stays the same."
    end
    if r and (r.id==practiceId or (practiceId and r.viewId==practiceId)) and not A.pending then
        local hint=councilHint(tab,r)
        if hint then return hint end
    end
    if tab=="Voters" then
        if lootHost==3 then return "Check voting access on each seat. Return loot host before changing the assistant role." end
        if raidLead==3 then return "Restore the original raid leader to try removing the assistant role." end
        if r and A.host() and not A.pending and not r.call and not r.rollNo and r.source~="Group"
            and not A.waitForMyVote(r) and next(r.votes) then
            return "Restart vote clears the votes for this copy. To give voters more time, use the timer instead."
        end
        return "Try Game conditions → "..(assistant and "Remove" or "Restore").." assistant role. Watch voting access update here."
    end
    if tab~="Loot" then return "Use the left sidebar to return to the queue or the plan." end
    if A.demo then return "End practice before using the simulator’s loot events." end
    if A.pending then return "Wait until the item is given out before starting another drop." end
    if A.selectedRoll and A.rolls[A.selectedRoll] then return "Choose a roll on each seat, then use Resolve group roll." end
    if r then
        if r.rolling then
            if A.host() and not A.demo then return "Choose Copy roll for players without OXM, or roll on each seat that can before time runs out." end
            return "Roll on each seat that can before time runs out."
        end
        if A.host() then
            if r.invite and not r.call and not A.choice and not r.replies[unitNameForLab(2)] then
                return "Open Game conditions → Simulate whisper reply to hear from "..unitNameForLab(2).."."
            end
            if r.source=="Group" then return "Pick a player, then choose a group roll on each seat." end
            if A.choice then return "Check the selected player before choosing Award." end
            if fullRaid then return "Choose All players to find Zora as the simulated replies arrive." end
            return "Switch to the raider to respond, then check voting on the council seats."
        end
        if A.resendOffer() then return "Choose Review resend to see what the master looter lost on reload. Confirm sends only your details." end
        return A.canVote(r,A.me) and "Select a player and choose Vote. Return to the loot host to award." or "Choose MS, OS, BIS or Pass. Then switch to a council voter."
    end
    if A.window and A.sweep and A.sweep.recheck then return "Choose Recheck loot, then select a remaining slot for a new vote." end
    if A.recovery then return "Choose Resume vote to review the saved replies. Opening another item clears them." end
    if next(A.rolls) then return "Open the Roll now row on each seat to choose a roll." end
    if next(A.drops) then
        if A.nextVote() then return "Start next vote opens the first waiting slot. Clear next removes only that slot from the voting order." end
        for _,d in pairs(A.db.held) do
            if d.award then return "Open the Check it row once the player has the item. Use Find award if you don’t see it." end
        end
        if fixture and #fixture.items>10 then return "Scroll to preview the first visible copy. Choose a Start vote row to start a vote." end
        return "Choose Start vote to ask the raid about that copy."
    end
    if next(A.db.held) then
        local bags=A.bagVotePlan(nil)
        if bags and A.hasBagVotes(bags,nil) then return "Choose Start next vote for the next bag copy, or Plan votes to change the order." end
        if bags then return "Choose Plan votes to order bag copies, or Trades to check their timers." end
        return "Choose Trades to check the next step for each held copy."
    end
    if lootHost==3 then return "Open two identical drops for the master looter, or choose Return loot host before group rolls." end
    return A.host() and "Try Open two identical drops for council, or Start a group roll." or "Start council on the loot host or try Start a group roll."
end
function masterBusy() return not not (A.demo or A.active or A.window) end
-- Recreate one peer. Only its per-character DB and the simulated game
-- survive. Sparse slot sets and numeric item keys must round-trip as Lua keys.
local function packSeat(v)
    if type(v)~="table" then return v end
    local pairsList={}
    for k,item in pairs(v) do pairsList[#pairsList+1]={k,packSeat(item)} end
    return pairsList
end
local function unpackSeat(v)
    if type(v)~="table" then return v end
    local result={}
    for _,pair in ipairs(v) do result[pair[1]]=unpackSeat(pair[2]) end
    return result
end
function historySample(mixed,review)
    if A.demo or A.active or A.pending or staged or A.hasImportDraft() or editing() or awaitingDecision()
        or next(A.drops) or next(A.db.held) or #A.db.history>0
        or review and (A.window or next(A.rolls) or A.recovery or A.checkingVote
            or A.db.lastUpload or A.db.batchNumber or next(A.db.rollHistory or {})) then
        return "Use a fresh Studio session for the history sample. Existing work was kept."
    end
    local now=time()
    -- The 120-day award moves from Older to Recent at the 180-day cutoff.
    local samples=review and {
        {days=200,uploaded=1},{days=120,uploaded=1},{days=67,reason="Bank"},
        {days=35,uploaded=true},{days=28,reason="DE"},{days=14,tag="invalid"},
        {days=7,uploaded=2},{days=2,uploaded=2},{days=0}
    }
    local size=samples and #samples or mixed and 6 or 505
    for i=1,size do
        local first=i%2==1
        local reason=i==504 and "Bank" or i==505 and "DE" or i%3==0 and "OS" or "MS"
        local unit=first and "raid2" or "raid3"
        local _,class=UnitClass(unit)
        local at=now-(size-i)*120
        local recipient=unitNameForLab(first and 2 or 3)
        local tag=mixed and i>1 and ((i%2==0 and "3ace9b" or "b4f067")..string.rep("0",58)) or nil
        local uploaded=not mixed and i<=251 and 1 or nil
        if samples then
            local sample=samples[i]
            at,reason,tag,uploaded=now-sample.days*86400,sample.reason or reason,sample.tag,sample.uploaded
        end
        A.db.history[i]={id=string.format("oxr-studio-award-%04d-%d-%d",i,at,i),at=at,
            player=recipient,receipt=recipient,reply=reason,splitScope=tag,class=class,item=first and 18832 or 17103,quality=4,
            title=first and "Brutality Blade" or "Azuresong Mageblade",response=reason,votes=2,
            instance=mixed and "Hyjal Summit" or "Studio",boss=first and "Bandalar" or "Ancient of Decay",uploaded=uploaded}
    end
    A.db.batchNumber=review and 2 or 1
    if review then A.db.lastUpload=2 end
    A.show("History")
    A.refresh()
    if review then return "Choose Saved awards. Compare Sent, older at 90 and 180 days. Needs a look has a broken raid group." end
    if mixed then return "Choose Copy for oxm.gg, then RCLootCouncil, Gargul or Nota to compare two raid groups and one award without a group. Review saved loot opens the same history." end
    return "Studio only. 252 not sent, 251 marked as sent and two for the bank and enchanter. Try Copy for oxm.gg → Next part or search for Bandalar."
end
function reloadBlock()
    if not connected("player") then return "Reconnect this raider before reloading." end
    if who==1 or who==raidLead or A.host() then return "Choose a raider who isn’t the leader or loot host." end
    if A.demo then return "End the private practice first." end
    if A.hasImportDraft() then return "Finish or clear this character’s import draft first." end
    if A.hasSkipDraft() then return "Finish or clear the draft under Settings → Loot queue → Edit as list first." end
    if editing() or awaitingDecision() or A.pending or staged then return "Finish editing or close the open prompt first." end
end
function saveSeat()
    local reason=reloadBlock()
    assert(not reason,reason)
    fire("PLAYER_LOGOUT")
    return A.json.encode(packSeat({
        who=who,db=OXMRaidDB,clock=clock,elapsed=labElapsed,lead=raidLead,assistant=assistant,offline=raiderOffline,
        mode=mode,master=lootHost,bag=bag,clocks=clocks,copies=copies,roll=gameRoll,rolls=pendingRolls,
        tab=A.rail.tab=="Plan" and "Plan" or "Loot"
    }))
end
function restoreSeat(data)
    local saved=unpackSeat(A.json.decode(data))
    assert(saved.who==who and who~=1 and who~=saved.lead)
    OXMRaidDB,clock,labElapsed=saved.db,saved.clock,saved.elapsed
    raidLead,assistant=saved.lead,saved.assistant
    raiderOffline=saved.offline==true
    bag,clocks,copies=saved.bag,saved.clocks,saved.copies
    gameRoll,pendingRolls=saved.roll,saved.rolls
    setLootHost(saved.master or 1)
    method(saved.mode)
    return saved.tab
end
function GetActiveLootRollIDs()
    local ids={}
    for id,r in pairs(pendingRolls) do
        if not r.score and r.ends>GetTime() then ids[#ids+1]=id end
    end
    table.sort(ids)
    return ids
end
local submit=RollOnLoot
function RollOnLoot(id,choice)
    submit(id,choice)
    local roll=pendingRolls[id]
    if roll then roll.score=choice==0 and 0 or (choice==1 and 100 or 0)+who*21+12 end
end
function oldestRoll()
    local first
    for id in pairs(pendingRolls) do if not first or id<first then first=id end end
    return first
end
function groupScore()
    local roll=pendingRolls[oldestRoll()]
    if not roll then return -2 end
    if not connected("player") then return 0 end
    return roll.score or (GetTime()>=roll.ends and 0 or -1)
end
function resolveRoll(winner)
    local id=oldestRoll()
    if not id then return end
    local roll=pendingRolls[id]
    fire("CANCEL_LOOT_ROLL",id)
    if winner==who then
        storeCopy("group-"..id,roll)
        fire("CHAT_MSG_LOOT",LOOT_ITEM_SELF:format(roll.link))
        fire("BAG_UPDATE_DELAYED")
    elseif winner>0 and connected("player") then
        fire("CHAT_MSG_LOOT",LOOT_ITEM:format(unitNameForLab(winner),roll.link))
    end
    pendingRolls[id]=nil
end
