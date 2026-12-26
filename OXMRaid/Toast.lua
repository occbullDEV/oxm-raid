local _,A=...
-- Short messages at the top of the screen while the main window is closed.
-- They never take the keyboard and never appear in combat.
local W=A.W
local c=W.c
local width,height,gap,limit,top=320,56,8,3,160
local toasts={}
local secret=A.safe.secret
local function close(t)
    t.token=nil
    t:Hide()
end
local function wait(t,seconds)
    local token={}
    t.token,t.ends=token,GetTime()+seconds
    C_Timer.After(seconds,function() if t.token==token then close(t) end end)
end
local function create(i)
    -- No layout file entry: the place on screen is fixed.
    local t=CreateFrame("Button","OXMRaidToast"..i,UIParent)
    t.oxFloat=true
    t:SetSize(width,height)
    t:SetPoint("TOP",UIParent,"TOP",0,-(top+(i-1)*(height+gap)))
    t:SetFrameStrata("HIGH")
    t.card=W.card(t,0,0,width,height,c.panel,true)
    t.edge=W.rect(t,10,10,36,36,c.line,nil,-2)
    t.back=W.rect(t,11,11,34,34,"000000",nil,-1)
    t.art=t:CreateTexture(nil,"ARTWORK")
    t.txt=W.label(t,58,0,width-58-16,height,13,"LEFT","title")
    t.txt:SetWordWrap(true)
    -- Reading a message keeps it open. It gets a moment after the pointer leaves.
    t:SetScript("OnEnter",function(self)
        if self.token then self.left,self.token=self.ends-GetTime(),nil end
    end)
    t:SetScript("OnLeave",function(self)
        if self.left then wait(self,math.max(1,self.left)) self.left=nil end
    end)
    t:SetScript("OnClick",function(self)
        local fn=self.onClick
        close(self)
        if fn then fn() end
    end)
    t:Hide()
    toasts[i]=t
    return t
end
local function pick(text)
    local free,oldest
    for i=1,limit do
        local t=toasts[i]
        if t and t:IsShown() then
            if t.message==text then return t,true end
            if not oldest or t.serial<oldest.serial then oldest=t end
        elseif not free then free=t or create(i) end
    end
    return free or oldest
end
local serial=0
-- icon: a texture file ID, a class or one of our own glyphs.
-- Returns true when the message is on screen.
function A.toast(text,opts)
    if secret(text) or type(text)~="string" or text=="" then return false end
    if not UIParent or InCombatLockdown and InCombatLockdown() then return false end
    opts=opts or {}
    local t,same=pick(text)
    serial=serial+1
    t.message,t.serial,t.onClick,t.left=text,serial,opts.onClick,nil
    local art=type(opts.icon)=="number"
    t.edge:SetShown(art)
    t.back:SetShown(art)
    W.paint(t.edge,opts.color or c.line)
    if art then
        W.position(t.art,12,12,32,32)
        W.setArt(t.art,opts.icon)
    else
        W.position(t.art,12,12,32,32)
        t.art:SetTexture(W.prefix..(opts.icon or "Ox")..".tga")
        t.art:SetTexCoord(0,1,0,1)
    end
    W.typeface(t.txt,13,"title")
    t.txt.current,t.txt.oxAlt=nil,nil
    W.text(t.txt,text)
    -- Three lines still fit in the smaller size.
    local tall=t.txt.GetStringHeight and t.txt:GetStringHeight()
    if tall and tall>38 then
        W.typeface(t.txt,12,"title")
        t.txt.current=nil
        W.text(t.txt,text)
        tall=t.txt:GetStringHeight()
    end
    -- Centred by hand, so one, two and three lines all sit in the middle.
    local h=tall and tall>0 and math.min(height,math.ceil(tall)) or height
    W.position(t.txt,58,math.floor((height-h)/2),width-58-16,h)
    if not same then W.fadeIn(t,.2) end
    t:Show()
    wait(t,opts.seconds or 5)
    return true
end
function A.clearToasts()
    for _,t in ipairs(toasts) do close(t) end
end
