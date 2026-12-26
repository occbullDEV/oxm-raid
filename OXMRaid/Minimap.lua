local _,A=...
local N=A.N
local L=A.L
-- The round button on the minimap, the entry in the game's addon menu and
-- the key bindings. All three open the same places.
local W=A.W
local c,ink=W.c,W.ink
local M={}
A.minimap=M
local button
local size=32
local secret=A.safe.secret
-- The button is real during practice too, so its place and "hidden" never come
-- from the throw-away table.
local function settings()
    local db=A.demo and OXMRaidDB or A.db
    local t=db.minimap
    if type(t)~="table" then t={} db.minimap=t end
    if type(t.angle)~="number" or t.angle~=t.angle then t.angle=205 end
    return t
end
local function toggle()
    if not A.db then return end
    if OXMRaidWindow and OXMRaidWindow:IsShown() then
        OXMRaidWindow:Hide()
        A.lootCard.update()
    else A.show() end
end
local function click(which)
    if not A.db then return end
    if which=="RightButton" then A.show("Settings") else toggle() end
end

local function age(seconds)
    if seconds<3600 then return L("{1} min ago",math.max(1,math.floor(seconds/60))) end
    if seconds<172800 then return L("{1} h ago",math.floor(seconds/3600)) end
    return L("{1} days ago",math.floor(seconds/86400))
end
local function websiteLine()
    if not A.site or not A.site.status then return end
    local ok,s=pcall(A.site.status)
    if not ok or type(s)~="table" then return end
    if s.state=="ok" then
        return type(s.age)=="number" and L("Website data from {1}",age(s.age)) or L["Website data loaded"]
    elseif s.state=="expired" then return L["Website data is old. Start OXM Sync."]
    elseif s.state=="invalid" then return L["Website data could not be read."] end
end
-- What needs you, most urgent first.
function M.waiting()
    local list={}
    local n=A.lootCard.waiting()
    if n>0 then list[1]=n==1 and L["1 item needs your answer"] or L("{1} items need your answer",n) end
    if A.planReviewState and A.planReviewState()=="ready" then list[#list+1]=L["New plan from your raid leader"] end
    return list
end
function M.tooltip(owner,anchor)
    if not GameTooltip or not A.db then return end
    GameTooltip:SetOwner(owner,anchor or "ANCHOR_LEFT")
    GameTooltip:AddLine(L["OXM Raid"],1,1,1)
    local list=M.waiting()
    for _,text in ipairs(list) do GameTooltip:AddLine(text,.92,.64,.36) end
    if #list==0 then GameTooltip:AddLine(L["Nothing is waiting for you"],.73,.70,.67) end
    local site=websiteLine()
    if site then GameTooltip:AddLine(site,.73,.70,.67) end
    GameTooltip:AddLine(L["Click to open, right-click for settings"],.67,.64,.60)
    GameTooltip:Show()
end

function M.place(angle)
    local w=Minimap.GetWidth and Minimap:GetWidth()
    local radius=(w and w>0 and w or 140)/2+5
    local x,y=math.cos(math.rad(angle))*radius,math.sin(math.rad(angle))*radius
    if GetMinimapShape and GetMinimapShape()=="SQUARE" then
        local reach=math.sqrt(2)
        x,y=math.max(-radius,math.min(radius,x*reach)),math.max(-radius,math.min(radius,y*reach))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER",Minimap,"CENTER",x,y)
end
-- The angle from the middle of the minimap to the pointer.
function M.follow()
    local x,y=GetCursorPosition()
    local mx,my=Minimap:GetCenter()
    local scale=Minimap:GetEffectiveScale()
    if secret(x) or secret(mx) or not x or not mx or not scale or scale==0 then return end
    local t=settings()
    t.angle=math.deg(math.atan2(y/scale-my,x/scale-mx))%360
    M.place(t.angle)
end
function M.create()
    if button or not Minimap then return end
    local b=CreateFrame("Button","OXMRaidMinimapButton",Minimap)
    button=b
    b:SetSize(size,size)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    -- The disc is a full texture of its own, so it is round on every client.
    local function disc(x,s,color,level)
        local t=b:CreateTexture(nil,"BACKGROUND",nil,level)
        W.position(t,x,x,s,s)
        t:SetTexture(W.prefix.."ui-pill.tga")
        t.oxSkin="pill"
        W.paint(t,color)
        return t
    end
    disc(0,size,c.edge,-3)
    b.ring=disc(1,size-2,c.line,-2)
    disc(2,size-4,c.charcoal,-1)
    local mark=b:CreateTexture(nil,"ARTWORK")
    W.position(mark,6,6,20,20)
    mark:SetTexture(W.prefix.."Ox.tga")
    b.dot=CreateFrame("Frame",nil,b)
    W.position(b.dot,21,1,10,10)
    for i,color in ipairs({c.edge,c.accent}) do
        local t=b.dot:CreateTexture(nil,"ARTWORK",nil,i)
        W.position(t,i-1,i-1,12-2*i,12-2*i)
        t:SetTexture(W.prefix.."ui-pill.tga")
        t.oxSkin="pill"
        W.paint(t,color)
    end
    b.dot:Hide()
    b:RegisterForClicks("LeftButtonUp","RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnClick",function(_,which) click(which) end)
    b:SetScript("OnEnter",function(self)
        W.paint(self.ring,c.accent)
        if not self.moving then M.tooltip(self) end
    end)
    b:SetScript("OnLeave",function(self)
        W.paint(self.ring,c.line)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    b:SetScript("OnDragStart",function(self)
        self.moving=true
        if GameTooltip then GameTooltip:Hide() end
        self:SetScript("OnUpdate",M.follow)
    end)
    b:SetScript("OnDragStop",function(self)
        self.moving=nil
        self:SetScript("OnUpdate",nil)
    end)
    M.place(settings().angle)
    M.refresh()
end
function M.refresh()
    if not button or not A.db then return end
    button:SetShown(not settings().hide)
    button.dot:SetShown(#M.waiting()>0)
end
function M.setHidden(hide)
    settings().hide=hide and true or nil
    M.refresh()
end
function M.hidden() return settings().hide==true end

-- Named in the .toc. Clients without the addon menu never call these.
function OXMRaid_OnMenuClick(_,which) click(which) end
function OXMRaid_OnMenuEnter(_,owner) if type(owner)=="table" then M.tooltip(owner) end end
function OXMRaid_OnMenuLeave() if GameTooltip then GameTooltip:Hide() end end

-- Bindings.xml calls these.
BINDING_HEADER_OXMRAID="OXM Raid"
function M.bindings()
    BINDING_NAME_OXMRAID_TOGGLE=L["Open OXM Raid"]
    BINDING_NAME_OXMRAID_LOOT=L["Show loot card"]
    BINDING_NAME_OXMRAID_PLAN=L["Show assignments"]
end
function OXMRaid_Binding(name)
    if not A.db then return end
    if name=="loot" then A.lootCard.open()
    elseif name=="plan" then A.show("Plan")
    else toggle() end
end
