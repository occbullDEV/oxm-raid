-- Narrow Classic facade. Unsupported UI methods deliberately fail.
local object={}
local function noop() end
for name in ("SetPoint SetTexCoord SetVertexColor SetRotation SetTexture SetSize SetColorTexture SetFont SetTextColor SetJustifyH SetWordWrap SetWidth SetFrameStrata SetMovable SetClampedToScreen EnableMouse RegisterForDrag StartMoving StopMovingOrSizing EnableMouseWheel SetFrameLevel SetAllPoints SetMultiLine SetFontObject SetAutoFocus SetMaxLetters SetScrollChild ClearFocus SetFocus HighlightText ClearAllPoints RegisterEvent SetOwner AddLine SetAlpha"):gmatch("%S+") do object[name]=noop end
frames={}
function CreateFrame(kind,name)
    local f=setmetatable({scripts={},shown=true},{__index=object})
    if name then _G[name]=f end
    frames[#frames+1]=f
    return f
end
function object:GetFrameLevel() return 1 end
function object:SetTextInsets(l,r,t,b) self.insets={l,r,t,b} end
function object:GetVerticalScrollRange() return self.range or 0 end
function object:GetVerticalScroll() return self.offset or 0 end
function object:SetVerticalScroll(n)
    assert(n>=0 and n<=self:GetVerticalScrollRange())
    self.offset=n
    if self.scripts.OnVerticalScroll then self.scripts.OnVerticalScroll(self,n) end
end
function object:CreateFontString() return CreateFrame("font") end
function object:CreateTexture() return CreateFrame("texture") end
function object:SetText(s) self.text=s end
function object:GetText() return self.text or "" end
function object:Show() self.shown=true end
function object:Hide() self.shown=false end
function object:SetShown(b) self.shown=b end
function object:IsShown() return self.shown end
function object:SetScript(k,v) self.scripts[k]=v end
function click(text)
    -- Prefer the exact action over a partial label such as Vote / Votes 0.
    for _,f in ipairs(frames) do
        if f.shown and f.scripts.OnClick and f.txt and f.txt:GetText()==text then f.scripts.OnClick(f) return end
    end
    for _,f in ipairs(frames) do
        if f.shown and f.scripts.OnClick and f.txt and f.txt:GetText():find(text,1,true) then f.scripts.OnClick(f) return end
    end
    error("No button "..text)
end
function fire(event,...) frames[1].scripts.OnEvent(nil,event,...) end
UISpecialFrames,SlashCmdList={},{}
time=function() return 1800000000 end
date=os.date
GetServerTime=time
clock=1
GetTime=function() return clock end
timers={}
C_Timer={After=function(t,fn) timers[#timers+1]={at=clock+t,fn=fn} end}
function advance(t)
    local goal=clock+t
    while true do
        local n
        for i,k in ipairs(timers) do if k.at<=goal and (not n or k.at<timers[n].at) then n=i end end
        if not n then break end
        local timer=table.remove(timers,n)
        clock=timer.at
        timer.fn()
    end
    clock=goal
end
out={}
C_ChatInfo={RegisterAddonMessagePrefix=noop,SendAddonMessage=function(prefix,msg,ch,target)
    assert(#msg<=255 and ((ch=="RAID" and not target) or (ch=="WHISPER" and target and target~="")))
    out[#out+1]=target and (target.."\t"..msg) or msg
end}
function GetBuildInfo() return "","","",version end
function GetNormalizedRealmName() return "Home" end
function IsInRaid() return true end
function IsInGroup(kind) return kind==nil end
LE_PARTY_CATEGORY_INSTANCE=2
names=version==16001 and {{"Mira","Vale"},{"Mira","Stone"},{"Kato","Dawn"}} or {{"Mira",""},{"Kato",""},{"Moon","West"}}
function GetNumGroupMembers() return #names end
function index(u) return u=="NPC" and tradeIndex or u=="player" and who or tonumber(u:match("%d+")) end
function UnitName(u) if names[index(u)] then return unpack(names[index(u)]) end end
function UnitGUID(u) return "Player-1-"..index(u) end
function UnitClass(u)
    local token=({"WARRIOR","MAGE","PRIEST","HUNTER","PALADIN","ROGUE","SHAMAN","WARLOCK","DRUID"})[(index(u)-1)%9+1]
    return token,token
end
function UnitIsGroupLeader(u) return index(u)==1 end
function UnitIsGroupAssistant(u) return index(u)==3 end
mode=2
C_PartyInfo={GetLootMethod=function() return mode,nil,1 end}
if version~=16001 then function GetLootMethod() return "master",nil,1 end end
function GetInstanceInfo() return "Molten Core" end
function GetLootThreshold() return 2 end
LOOT_ITEM,LOOT_ITEM_SELF="%s receives loot: %s.","You receive loot: %s."
function GetNumLootItems() return #loot end
function GetLootSlotLink(i) return loot[i] end
function GetLootSlotInfo(i) return 1,"",1,nil,i>2 and 1 or 4,false end
link="|cffa335ee|Hitem:18832:0:0|h[Blade, of Fire]|h|r"
loot={link,link,"item:123","item:987"}
given,auto,rolled={},{},{}
function LootSlot(i) auto[#auto+1]=i end
function GetMasterLootCandidate(slot,i)
    if i==4 then return candidate end
    if i==6 then return A.me end
end
function GiveMasterLoot(s,i) given[#given+1]={s,i} end
function GetLootRollItemLink() return link end
function GetLootRollTimeLeft() return 60000 end
function GetLootRollItemInfo() return nil,nil,nil,4,nil,true,true end
function RollOnLoot(i,n) rolled[#rolled+1]={i,n} end
bag={}
ItemLocation={CreateFromBagAndSlot=function(self,b,s) return s end}
C_Item={GetItemInfo=function(i)
    return "Item "..i,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,7,0,0
end,DoesItemExist=function(s) return bag[s]~=nil end,GetItemGUID=function(s) return bag[s] end}
C_Container={GetContainerNumSlots=function(b) return b==0 and 4 or 0 end,
    GetContainerItemInfo=function(b,s) if bag[s] then return {itemID=18832,stackCount=1,hyperlink=link,isBound=false} end end}
RANDOM_ROLL_RESULT="%s rolls %d (%d-%d)"
function GetInventoryItemID(unit,slot)
    assert(unit=="player")
    return ({[16]=17075,[17]=17103,[11]=18821,[12]=19138})[slot]
end
function C_Item.GetItemInfoInstant(id) return id,nil,nil,id==18832 and "INVTYPE_WEAPON" or "INVTYPE_FINGER" end
function RandomRoll(lo,hi)
    assert(lo>=1 and hi<=800 and hi-lo==99 and hi%100==0)
    simulatedRoll=RANDOM_ROLL_RESULT:format(A.me,lo-1+who*21+12,lo,hi)
end
function object:CreateLine() return CreateFrame("Line") end
object.SetThickness,object.SetStartPoint,object.SetEndPoint=noop,noop,noop
LE_GAME_ERR_TRADE_COMPLETE=413
function GetTradePlayerItemLink(i) return i==1 and tradeLink end
