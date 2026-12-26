local _,A=...
local L=A.L
local UnitClass=A.safe.UnitClass
local T=A.theme
local W={prefix=T.media,width=T.width,height=T.height,c=T.colors,theme=T}
A.W=W
local c=W.c
-- Cache the fixed palette only. User-defined route colors may change on every pull.
local rgb={}
local function components(color)
    return tonumber(color:sub(1,2),16)/255,tonumber(color:sub(3,4),16)/255,tonumber(color:sub(5),16)/255
end
for _,color in pairs(c) do rgb[color]={components(color)} end
for _,state in pairs(T.states) do
    for _,color in pairs(state) do rgb[color]={components(color)} end
end
function W.paint(t,color,alpha)
    if t.lastColor==color and t.lastAlpha==alpha then return end
    local v=rgb[color]
    local r,g,b
    if v then r,g,b=v[1],v[2],v[3] else r,g,b=components(color) end
    if t.oxSkin then t:SetVertexColor(r,g,b,alpha or 1)
    else t:SetColorTexture(r,g,b,alpha or 1) end
    t.lastColor,t.lastAlpha=color,alpha
end
function W.ink(color,text)
    return "|cff"..color..tostring(text).."|r"
end
-- One sentence with coloured names in it. Each name is followed by the base colour again.
function W.wrap(color,text)
    return W.ink(color,(text:gsub("|r","|r|cff"..color)))
end
-- Resolve once per session. Use Blizzard's formatted text color in preference
-- to reconstructing it from rounded RGB components.
local function hex(s)
    if type(s)~="string" then return end
    s=s:gsub("^|c",""):gsub("^#","")
    if (#s==6 or #s==8) and s:match("^%x+$") then return s:sub(-6):lower() end
end
local function colorOf(t)
    if not t then return end
    local text=hex(t.colorStr) or hex(t.hex) or (t.GenerateHexColor and hex(t:GenerateHexColor()))
    if text then return text end
    local function byte(v)
        return math.floor(math.max(0,math.min(1,v))*255+.5)
    end
    if t.r and t.g and t.b then return ("%02x%02x%02x"):format(byte(t.r),byte(t.g),byte(t.b)) end
end
local classColors={}
local getClass=C_ClassColor and C_ClassColor.GetClassColor
for token,fallback in pairs(T.classes) do
    local native
    if getClass then
        local ok,value=pcall(getClass,token)
        if ok then native=colorOf(value) end
    end
    classColors[token]=native or colorOf(RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]) or fallback
end
W.classColors=classColors
local quality={[0]="9d9d9d","ffffff","1eff00","0070dd","a335ee","ff8000","e6cc80","00ccff","00ccff"}
local getQuality=C_Item and C_Item.GetItemQualityColor or GetItemQualityColor
for q,fallback in pairs(quality) do
    local native=ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    local value
    if getQuality and (q<=5 or native) then
        local ok,r,g,b,code=pcall(getQuality,q)
        if ok then value=hex(code) or colorOf(native) or colorOf({r=r,g=g,b=b}) end
    end
    quality[q]=value or colorOf(native) or fallback
end
function W.itemColor(id,known)
    local fn=C_Item and C_Item.GetItemInfo or GetItemInfo
    if known==nil and id and fn then known=select(3,fn(id)) end
    return quality[known] or c.pearl
end
local markers={star=true,circle=true,diamond=true,triangle=true,moon=true,square=true,cross=true,skull=true}
function W.icon(name,size)
    if not name then return "" end
    size=size or T.icon.action
    -- The same crop as W.setArt, in 64ths.
    if type(name)=="number" then return "|T"..name..":"..size..":"..size..":0:0:64:64:5:59:5:59|t" end
    return "|T"..W.prefix..name..".tga:"..size.."|t"
end
function W.marker(name)
    if not markers[name] then return "" end
    return W.icon("mark-"..name,T.icon.marker).." "
end
function W.class(name)
    if not name or name=="" then return end
    if A.demo then
        return A.demoClasses and A.demoClasses[name]
    end
    local unit=A.units[name]
    if not unit then return end
    local _,key=UnitClass(unit)
    if classColors[key] then return key end
end
function W.person(name,mine,class)
    if name=="" then return W.ink(c.dim,L["Unfilled"]) end
    local key=classColors[class] and class or W.class(name)
    name=A.shown(name)
    local lead=mine and #name>10
    return W.icon(A.classArt[key] or "circle-user-round",T.icon.person).."  "..(lead and W.ink(c.you,L["YOU"].."  ") or "")..
        W.ink(classColors[key] or c.pearl,name)..(mine and not lead and W.ink(c.you,"   "..L["YOU"]) or "")
end
function W.item(id,size)
    local api=C_Item and C_Item.GetItemIconByID or GetItemIcon
    local file=api and api(id)
    return W.icon(type(file)=="number" and file or "swords",size or T.icon.item)
end
function W.rect(f,x,y,w,h,color,alpha,level)
    local t=f:CreateTexture(nil,"BACKGROUND",nil,level or 0)
    t:SetPoint("TOPLEFT",x,-y)
    t:SetSize(w,h)
    W.paint(t,color,alpha)
    return t
end
-- Shaped surfaces. Clients without slice margins keep the same flat rectangle,
-- so no layout may depend on the rounding.
local skins={fill=5,card=9,pill=16,shadow=48,["fade-down"]=0,["fade-right"]=0}
function W.skin(f,x,y,w,h,name,color,alpha,level,layer)
    local t=f:CreateTexture(nil,layer or "BACKGROUND",nil,level or 0)
    t:SetPoint("TOPLEFT",x,-y)
    t:SetSize(w,h)
    t.px,t.py,t.pw,t.ph=x,y,w,h
    local margin=skins[name]
    if margin==0 or t.SetTextureSliceMargins then
        t:SetTexture(W.prefix.."ui-"..name..".tga")
        if margin>0 then
            margin=math.min(margin,math.floor(math.min(w,h)/2))
            t:SetTextureSliceMargins(margin,margin,margin,margin)
        end
        t.oxSkin=name
    elseif name=="shadow" then t:Hide() end
    W.paint(t,color,alpha)
    return t
end
-- A raised panel: soft shadow, hairline border, fill and a faint light from above.
function W.card(f,x,y,w,h,color,shadow)
    local card={}
    if shadow then card.shadow=W.skin(f,x-24,y-18,w+48,h+48,"shadow",c.plate,.9,-7) end
    card.line=W.skin(f,x,y,w,h,"card",c.line,1,-6)
    card.fill=W.skin(f,x+1,y+1,w-2,h-2,"card",color or c.panel,1,-5)
    card.light=W.skin(f,x+2,y+2,w-4,math.min(90,h-4),"fade-down","ffffff",.035,-4)
    return card
end
function W.moveCard(card,x,y,w,h)
    if card.shadow then W.position(card.shadow,x-24,y-18,w+48,h+48) end
    W.position(card.line,x,y,w,h)
    W.position(card.fill,x+1,y+1,w-2,h-2)
    W.position(card.light,x+2,y+2,w-4,math.min(90,h-4))
end
function W.showCard(card,shown)
    for _,key in ipairs({"line","fill","light"}) do card[key]:SetShown(shown) end
    if card.shadow then card.shadow:SetShown(shown and card.shadow.oxSkin~=nil) end
end
-- One shared driver for short fades. It sleeps when nothing is moving.
local fading,driver={}
function W.fadeIn(frame,seconds)
    if not frame.SetAlpha then return end
    frame.oxFade=(frame.oxFade or 0)+1
    if not driver then driver=CreateFrame("Frame") end
    if not driver.SetClipsChildren then return end
    frame:SetAlpha(0)
    fading[frame]={0,seconds or .12}
    driver:SetScript("OnUpdate",function(self,elapsed)
        for region,step in pairs(fading) do
            step[1]=step[1]+elapsed
            region:SetAlpha(math.min(1,step[1]/step[2]))
            if step[1]>=step[2] then fading[region]=nil end
        end
        if not next(fading) then self:SetScript("OnUpdate",nil) end
    end)
end
-- German, French or Russian need more room than English. A text that does not
-- fit its box gets a slightly smaller font, never much smaller than four fifths.
local function fit(t)
    if A.locale.active=="enUS" or not t.current or t.current=="" or not t.pw or t.pw<=0 then return end
    local full,now=t.oxSize,t.oxFit or t.oxSize
    local least,size=math.max(9,full*.78),full
    if t.CanWordWrap and t:CanWordWrap() then
        while true do
            if size~=now then t:SetFont(t.oxFile,size,"") now=size end
            local tall=t.GetStringHeight and t:GetStringHeight()
            if not tall or tall<=t.ph+1 or size<=least then break end
            size=math.max(least,size-1)
        end
    else
        local measure=t.GetUnboundedStringWidth or t.GetStringWidth
        -- Icons in a text keep their size, so look again after each step.
        for step=1,4 do
            local long=measure and measure(t)
            if not long then return end
            if step==1 and now~=full then size,long=full,long*full/now end
            local room=t.pw-1
            if long>room then size=math.max(least,math.floor(size*room/long*4)/4) end
            if size==now then break end
            t:SetFont(t.oxFile,size,"")
            now=size
        end
    end
    t.oxFit=size
end
function W.position(widget,x,y,w,h)
    if widget.px==x and widget.py==y and widget.pw==w and widget.ph==h then return end
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT",x,-y)
    widget:SetSize(w,h)
    widget.px,widget.py,widget.pw,widget.ph=x,y,w,h
    if widget.oxSize then fit(widget) end
end
-- Small icon-only FontStrings are ellipsized by the game at fractional UI
-- scales. Use a real region with a fixed box and independent draw order.
function W.setGlyph(t,name)
    if not name then t:Hide() return end
    if name~=t.oxGlyph then
        W.setPicture(t,name)
        t.oxGlyph=name
    end
    t:Show()
end
-- Item art fills its frame without the game's own bevelled border.
function W.setArt(t,file)
    if type(file)=="number" then t:SetTexture(file) t:SetTexCoord(.08,.92,.08,.92)
    else t:SetTexture(W.prefix.."swords.tga") t:SetTexCoord(0,1,0,1) end
end
-- A file ID is an icon of the game, a name is a file in Media.
function W.setPicture(t,name)
    if type(name)=="number" then W.setArt(t,name)
    else t:SetTexture(W.prefix..name..".tga") t:SetTexCoord(0,1,0,1) end
end
function W.glyph(parent,x,y,size,name,level)
    local t=parent:CreateTexture(nil,"ARTWORK",nil,level or 0)
    W.position(t,x,y,size,size)
    W.setGlyph(t,name)
    return t
end
local wide=A.locale.wide
local paths={}
for name,file in pairs(T.faces) do paths[name]=T.fonts..file end
function W.typeface(t,size,face)
    -- Accept a role in place of a number, while preserving the original size API.
    if type(size)=="string" then
        face=face or T.roles[size]
        size=T.size[size]
    end
    size=size or T.size.body
    face=face or (size>=T.size.title and "title" or "body")
    t.oxSize,t.oxFace=size,face
    local file=paths[face]
    if wide() then file=A.locale.font() end
    if not file or t:SetFont(file,size,"")==false then
        file=STANDARD_TEXT_FONT
        t:SetFont(file,size,"")
    end
    t.oxFile,t.oxFit=file,size
    fit(t)
end
function W.label(f,x,y,w,h,size,align,face)
    local t=f:CreateFontString(nil,"OVERLAY","GameFontNormal")
    W.typeface(t,size,face)
    t:SetTextColor(components(c.pearl))
    W.position(t,x,y,w,h)
    t:SetJustifyH(align or "LEFT")
    t:SetWordWrap(false)
    return t
end
function W.text(t,value)
    if value==t.current then return end
    if t.oxFace and not wide() then
        -- Greek and Cyrillic have their own faces, Korean and Chinese use the font of the game.
        local alt=type(value)=="string" and (value:find("[\227-\237][\128-\191][\128-\191]") and "game"
            or t.oxFace~="data" and value:find("[\206-\212]") and "alt") or false
        if alt~=(t.oxAlt or false) then
            local file=alt=="game" and A.locale.font() or paths[alt and (t.oxFace=="title" and "fallbackTitle" or "fallback") or t.oxFace]
            if t:SetFont(file,t.oxSize,"")==false then
                file=STANDARD_TEXT_FONT
                t:SetFont(file,t.oxSize,"")
            end
            t.oxAlt,t.oxFile,t.oxFit=alt,file,t.oxSize
        end
    end
    t:SetText(value)
    t.current=value
    fit(t)
end
local function applyState(b)
    local fill=b.normal
    local palette=T.states[fill] or c
    local hover=b.over and b.interactive
    local pressed=hover and b.pressed
    W.paint(b.bg,pressed and palette.pressed or hover and palette.hover or fill)
    -- Rows already have their own leading stripe and tabs own their underline.
    if b.rim then
        W.paint(b.rim,fill==c.active and c.accent or b.bg.lastColor)
        W.paint(b.outline,fill==c.primary and palette.pressed or hover and (palette.edge==c.edge and c.dim or palette.edge) or c.line)
    end
end
function W.tint(b,color)
    b.normal=color
    applyState(b)
end
-- A pooled row may change hands during a mouse press. Match the intent
-- across repaints, even when the new callback is a fresh closure.
function W.actionKey(b)
    if b.interactive then return b.oxAction or b.oxNav or b.txt.current end
end
local function down(self,button)
    if button=="LeftButton" then self.pressKey=W.actionKey(self) or false end
    if button=="LeftButton" and self.interactive then self.pressed=true applyState(self) end
end
local function up(self)
    if self.pressed then self.pressed=nil applyState(self) end
end
local function enter(self)
    self.over=true
    if self.interactive then applyState(self) end
    if not GameTooltip then return end
    if self.tip or self.item then
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        if self.item then GameTooltip:SetHyperlink("item:"..self.item) end
        if self.tip then GameTooltip:AddLine(self.tip,1,1,1,true) end
        GameTooltip:Show()
    end
end
function W.tooltip(b,tip,item)
    if b.tip==tip and b.item==item then return end
    b.tip,b.item=tip,item
    if not b.over or not GameTooltip then return end
    if GameTooltip:IsOwned(b) then GameTooltip:Hide() end
    if tip or item then enter(b) end
end
local function leave(self)
    self.over,self.pressed=nil,nil
    applyState(self)
    if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end
local function click(b)
    local key=b.pressKey
    b.pressKey=nil
    if key~=nil and (not key or key~=W.actionKey(b)) then return end
    if b.interactive and b.callback then b.callback() end
end
function W.button(f,x,y,w,h,text,fn,align,size)
    local b=CreateFrame("Button",nil,f)
    W.position(b,x,y,w,h)
    if align then b.bg=W.rect(b,0,0,w,h,c.raised) end
    if not align then
        b.outline=W.skin(b,0,0,w,h,"fill",c.line,nil,-2)
        b.bg=W.skin(b,1,1,w-2,h-2,"fill",c.raised,nil,-1)
        b.light=W.skin(b,2,1,w-4,h/2,"fade-down","ffffff",.045)
        b.rim=W.rect(b,4,h-2,w-8,1,c.raised,nil,1)
    end
    b.txt=W.label(b,T.inset,0,w-2*T.inset,h,size or T.size.button,align or "CENTER",not align and "title" or nil)
    W.text(b.txt,text)
    b.normal,b.callback,b.interactive=c.raised,fn,fn~=nil
    b:SetScript("OnMouseDown",down)
    b:SetScript("OnMouseUp",up)
    b:SetScript("OnEnter",enter)
    b:SetScript("OnLeave",leave)
    b:SetScript("OnHide",leave)
    b:SetScript("OnClick",click)
    return b
end
-- Use the same plain editor for imports, response notes and CSV exports.
-- The native multiline edit box sizes its own scroll child as text wraps.
function W.editorScroll(scroll,box,width,height)
    local edge={}
    edge[1]=W.rect(scroll,0,0,width,1,c.line)
    edge[2]=W.rect(scroll,0,height-1,width,1,c.line)
    edge[3]=W.rect(scroll,0,1,1,height-2,c.line)
    edge[4]=W.rect(scroll,width-1,1,1,height-2,c.line)
    local function focus(color)
        for _,line in ipairs(edge) do W.paint(line,color) end
    end
    box:SetScript("OnEditFocusGained",function() focus(c.focus) end)
    box:SetScript("OnEditFocusLost",function() focus(c.line) end)
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown",function() box:SetFocus() end)
    local bar=CreateFrame("Frame",nil,scroll)
    W.position(bar,width-16,4,14,height-8)
    bar:EnableMouse(true)
    local track=height-8
    local rail=W.rect(bar,5,0,4,track,c.plate)
    local thumb=W.rect(bar,3,0,8,track,c.dim)
    bar:Hide()
    local function move(y)
        local target=math.max(0,math.min(scroll:GetVerticalScrollRange(),y))
        if target~=scroll:GetVerticalScroll() then scroll:SetVerticalScroll(target) end
    end
    local function paint()
        local range=scroll:GetVerticalScrollRange()
        if range<=0 then bar:Hide() return end
        local size=math.max(24,track*height/(height+range))
        W.position(thumb,3,(track-size)*scroll:GetVerticalScroll()/range,8,size)
        bar:Show()
    end
    scroll:SetScript("OnScrollRangeChanged",function()
        move(scroll:GetVerticalScroll())
        paint()
    end)
    scroll:SetScript("OnVerticalScroll",paint)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel",function(_,d) move(scroll:GetVerticalScroll()-48*d) end)
    box:SetScript("OnCursorChanged",function(_,x,y,w,h)
        local top=-y
        local offset=scroll:GetVerticalScroll()
        if top<offset then move(top)
        elseif top+h>offset+height then move(top+h-height) end
    end)
    -- The same box can be shorter when something else shares the page.
    function box.oxResize(h)
        if h==height then return end
        height,track=h,h-8
        W.position(edge[2],0,h-1,width,1)
        W.position(edge[3],0,1,1,h-2)
        W.position(edge[4],width-1,1,1,h-2)
        W.position(bar,width-16,4,14,h-8)
        W.position(rail,5,0,4,track)
        paint()
    end
    local function pointer()
        local _,y=GetCursorPosition()
        return bar:GetTop()-y/bar:GetEffectiveScale()
    end
    local function release()
        bar:SetScript("OnUpdate",nil)
        W.paint(thumb,c.dim)
    end
    bar:SetScript("OnMouseDown",function(_,button)
        if button~="LeftButton" then return end
        local y=pointer()
        if y<thumb.py or y>thumb.py+thumb.ph then
            move(scroll:GetVerticalScroll()+(y<thumb.py and -1 or 1)*(height-20))
            return
        end
        local grab=y-thumb.py
        W.paint(thumb,c.focus)
        bar:SetScript("OnUpdate",function()
            if not IsMouseButtonDown("LeftButton") then release() return end
            move((pointer()-grab)*scroll:GetVerticalScrollRange()/(track-thumb.ph))
        end)
    end)
    bar:SetScript("OnMouseUp",release)
    bar:SetScript("OnHide",release)
    scroll:SetScrollChild(box)
end
function W.iconButton(f,x,y,w,h,name,size,fn)
    local b=W.button(f,x,y,w,h,"",fn)
    b.oxAction="icon/"..name
    b.glyph=W.glyph(b,(w-size)/2,(h-size)/2,size,name)
    return b
end
function W.resize(b,x,y,w,h)
    W.position(b,x,y,w,h)
    if b.glyph then
        local size=b.glyph.pw
        W.position(b.glyph,(w-size)/2,(h-size)/2,size,size)
    end
    W.position(b.bg,0,0,w,h)
    if b.rim then
        W.position(b.outline,0,0,w,h)
        W.position(b.bg,1,1,w-2,h-2)
        W.position(b.light,2,1,w-4,h/2)
        W.position(b.rim,4,h-2,w-8,1)
    end
    -- The label stays clear of a switch on the same button.
    local x=b.oxSwitch and b.track and math.max(102,w-42)
    W.position(b.txt,x and 3 or T.inset,0,x and x-6 or w-2*T.inset,h)
    if x then W.position(b.track,x,5,34,18) end
end
-- Buttons next to each other in another language: the longer word gets the
-- wider button. The row as a whole keeps its width.
function W.share(buttons,n,x,y,w,h)
    local wide,sum={},0
    for i=1,n do
        local t=buttons[i].txt
        local long=(t.GetUnboundedStringWidth or t.GetStringWidth)(t)*t.oxSize/(t.oxFit or t.oxSize)
        wide[i]=math.max(28,long)+20
        sum=sum+wide[i]
    end
    local room=w-8*(n-1)
    for i=1,n do
        local own=i==n and room or math.floor(wide[i]*room/sum)
        room,sum=room-own,sum-wide[i]
        W.resize(buttons[i],x,y,own,h)
        x=x+own+8
    end
end
function W.bind(b,text,fn,color,tip)
    b.bound=true
    b.callback,b.interactive=fn,fn~=nil
    W.tooltip(b,tip)
    -- Dark text on the one filled button, whatever ink the caller used.
    if color==c.primary then text=W.ink(c.ink,(text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))) end
    W.text(b.txt,text)
    W.tint(b,color or c.raised)
    b:Show()
end
