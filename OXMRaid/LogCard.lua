local _,A=...
local L=A.L
-- One question, once: may the addon switch the combat log on in raids? Same
-- look and place as the loot card, never in a fight and never on top of it.
local W=A.W
local c,ink=W.c,W.ink
local Log={}
A.logCard=Log
local width,height,pad=440,152,16
local frame,answer
local function place()
    local at=type(A.db.lootCardAt)=="table" and A.db.lootCardAt or {}
    local screen=UIParent.GetWidth and UIParent:GetWidth()
    local x=type(at.x)=="number" and at.x or math.floor((screen and screen>0 and screen or W.width)/2)+40
    local tall=UIParent.GetHeight and UIParent:GetHeight() or W.height
    local y=math.min(type(at.y)=="number" and at.y or 160,tall-height-8)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT",UIParent,"TOPLEFT",x,-math.max(8,y))
end
local function pick(yes)
    local fn=answer
    answer=nil
    frame:Hide()
    if fn then fn(yes) end
end
local function build()
    frame=CreateFrame("Frame","OXMRaidLogCard",UIParent)
    frame.oxFloat=true
    frame:SetSize(width,height)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    W.card(frame,0,0,width,height,c.panel,true)
    frame.title=W.label(frame,pad,14,width-2*pad,24,16)
    W.text(frame.title,L["Turn on the combat log in raids?"])
    frame.text=W.label(frame,pad,42,width-2*pad,40,14)
    frame.text:SetWordWrap(true)
    W.text(frame.text,ink(c.quiet,L["Your boss kills then show up on oxm.gg by themselves."]))
    frame.hint=W.label(frame,pad,64,width-2*pad,20,13)
    W.text(frame.hint,ink(c.dim,L["You can change this in Settings, oxm.gg."]))
    frame.yes=W.button(frame,pad,height-pad-32,120,32,"",nil,nil,13)
    frame.no=W.button(frame,pad+128,height-pad-32,96,32,"",nil,nil,13)
    frame.yes.oxAction,frame.no.oxAction="card/log/yes","card/log/no"
    W.bind(frame.yes,L["Turn on"],function() pick(true) end,c.primary)
    W.bind(frame.no,L["Not now"],function() pick(false) end,c.raised)
    frame:Hide()
end
local function blocked()
    if A.demo or InCombatLockdown and InCombatLockdown() then return true end
    if OXMRaidWindow and OXMRaidWindow:IsShown() or OXMRaidLootCard and OXMRaidLootCard:IsShown() then return true end
    local _,kind=GetInstanceInfo()
    return A.safe.plain(kind)~="raid"
end
-- Safe to call at any time. The question waits until nothing is in its way.
function Log.update()
    if not answer or not UIParent then if frame then frame:Hide() end return end
    if blocked() then if frame then frame:Hide() end return end
    if not frame then build() end
    place()
    if not frame:IsShown() then W.fadeIn(frame) end
    frame:Show()
end
function Log.ask(fn)
    answer=fn
    C_Timer.After(4,Log.update)
end
local update=A.lootCard.update
function A.lootCard.update(...)
    update(...)
    Log.update()
end
