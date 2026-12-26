local _,A=...
local L=A.L
local W=A.W
local C={pools={}}
A.canvas=C
-- All geometry stays in the website's coordinate system until the last
-- transform. Manually positioned notes are never candidates for decluttering.
local roles={tank="tank",healer="healer",dps="mdps",mdps="mdps",rdps="rdps"}
function C.clear()
    for _,pool in pairs(C.pools) do
        for i=1,pool.n do pool[i]:Hide() end
        pool.n=0
    end
end
local function take(f,key,layer,round)
    local pool=C.pools[key]
    if not pool then pool={n=0} C.pools[key]=pool end
    pool.n=pool.n+1
    local t=pool[pool.n]
    if not t then
        if key=="text" then
            t=f:CreateFontString(nil,"OVERLAY","GameFontNormal")
            t:SetWordWrap(false)
        else
            t=f:CreateTexture(nil,"ARTWORK",nil,layer)
            if round and f.CreateMaskTexture and t.AddMaskTexture then
                local mask=f:CreateMaskTexture()
                mask:SetTexture(W.prefix.."zone-circle.tga","CLAMPTOBLACKADDITIVE","CLAMPTOBLACKADDITIVE")
                mask:SetAllPoints(t)
                t:AddMaskTexture(mask)
                t.oxClip=mask
            end
        end
        t.oxRound,t.oxLayer=round,layer
        pool[pool.n]=t
    end
    t:Show()
    return t
end
local function tint(t,color,a)
    t:SetVertexColor(tonumber(color:sub(1,2),16)/255,tonumber(color:sub(3,4),16)/255,tonumber(color:sub(5),16)/255,a or 1)
end
local function tile(f,key,x,y,r,layer,color,angle,round,opacity)
    local t=take(f,(round and "round" or "square")..layer,layer,round)
    W.position(t,x-r,y-r,2*r,2*r)
    -- Turning a texture can replace its crop, so an upright one is cropped last.
    t:SetRotation(0)
    W.setPicture(t,key)
    if angle then t:SetRotation(angle) end
    tint(t,color or "ffffff",opacity)
end
local function caption(f,str,x,baseline,fs,color,align,note,limit)
    if not str or str=="" then return end
    local width=f.pw
    local start=align=="RIGHT" and x-width or align=="CENTER" and x-width/2 or x
    local t=take(f,"text",8)
    W.position(t,start,baseline-fs*1.10,width,fs*1.45)
    t:SetJustifyH(align or "LEFT")
    local face=A.theme.fonts..(note and A.theme.faces.note or A.theme.faces.fallbackTitle)
    local flags=note and "THICKOUTLINE" or "OUTLINE"
    if str:find("[\224-\239][\128-\191][\128-\191]") and STANDARD_TEXT_FONT then face=STANDARD_TEXT_FONT end
    if t:SetFont(face,fs,flags)==false then face=STANDARD_TEXT_FONT t:SetFont(face,fs,flags) end
    t:SetText(W.ink(color or "ffffff",str))
    if limit then
        local measure=t.GetUnboundedStringWidth or t.GetStringWidth
        local actual=measure and measure(t)
        if actual and actual>limit then
            t:SetFont(face,math.max(fs*.8,fs*limit/actual),flags)
            W.position(t,align=="RIGHT" and x-limit or x,baseline-fs*1.10,limit,fs*1.45)
        end
    end
end
local function tag(f,x,y,fs,align)
    fs=math.max(4.5,fs*.75)
    local width,height=3.1*fs,1.5*fs
    local left=align=="RIGHT" and x-width or align=="LEFT" and x or x-width/2
    for i=0,1 do
        local t=take(f,"chip"..i,5+i)
        W.position(t,left+i,y-height/2+i,width-2*i,height-2*i)
        W.paint(t,i==0 and "ffd700" or "111111")
    end
    caption(f,L["YOU"],left+width/2,y+fs*.35,fs,"ffd700","CENTER")
end
local function unitArt(class,spec)
    if not class then return end
    local id=class.."-"..(spec or ""):lower():gsub("[^a-z]","")
    if id=="DRUID-guardian" then id="DRUID-feralbear" elseif id=="DRUID-feral" then id="DRUID-feralcat" end
    return A.specs[id] or A.classArt[class]
end
-- Only limit linked bar labels. Keep the anchors from the website and let
-- the font string elide very long names after a maximum 20% reduction.
local function barLimits(points,w,h,s)
    local bars,limits={},{}
    for _,p in ipairs(points) do
        if p.kind=="player" and p.style=="bar" then bars[#bars+1]=p end
    end
    table.sort(bars,function(a,b) return a.x<b.x end)
    for i,p in ipairs(bars) do
        local dir=p.side=="left" and -1 or p.side=="right" and 1
        if dir then
            for j=i+dir,dir==1 and #bars or 1,dir do
                local q=bars[j]
                if math.abs(p.y-q.y)*h < math.max(p.labelSize or 12,q.labelSize or 12)*s*.85 then
                    -- Two radii, 3 units to our icon, 6 before the next.
                    local room=math.abs(q.x-p.x)*w-((p.size or 16)+(q.size or 16)+9)*s
                    if room>0 then limits[p]=room end
                    break
                end
            end
        end
    end
    return limits
end
local function drawPoint(f,p,x,y,s,limit)
    local kind=p.kind
    local fs=math.min(100,math.max(3,(p.fontSize or p.labelSize or (kind=="text" and 16 or 12))*s))
    if kind=="text" then
        local align=p.align=="right" and "RIGHT" or p.align=="center" and "CENTER" or "LEFT"
        for line in (p.label.."\n"):gmatch("(.-)\n") do
            caption(f,line,x,y,fs,p.color,align,true)
            y=y+fs*1.2
        end
        return
    end
    local role=roles[p.role]
    local spell=p.spell and A.spellArt[p.spell]
    local glyph=spell or role and "role-"..role
    if kind=="group" then
        if p.style=="bar" then
            x,y=x+5*s,y+5*s
            if glyph then
                tile(f,glyph,x+fs*.5,y+fs*.5,fs*.5,3,nil,nil,true)
                x=x+fs+3*s
            end
            caption(f,p.label,x,y+fs*.85,fs,p.titleColor)
        else caption(f,p.label,x,y,fs,p.titleColor,"CENTER") end
        return
    end
    local boss=kind=="boss"
    local r=math.max(1,math.min(500,(p.size or (boss and 28 or kind=="add" and 12 or 16))*s))
    local class=p.class or W.class(p.name)
    local mine=A.duties.mine(p.name)
    local col=W.classColors[class] or p.color
    local label=p.name~="" and p.name or p.label
    if p.style and p.name~="" and p.label~="" and p.label~="player" then label=p.label end
    if p.slot then label="#"..p.slot.."  "..label end
    if kind=="area" or not kind then
        caption(f,label,x,y+fs*.35,fs,nil,"CENTER")
        return
    elseif kind=="empty" then
        tile(f,"zone-circle",x,y,r,1,"b0c5d6",nil,nil,.6)
        tile(f,"zone-circle",x,y,r*.92,2,"101723",nil,nil,.85)
        return
    elseif boss or kind=="add" then
        if p.art then
            tile(f,kind.."-"..p.art,x,y,r*.92,2,nil,nil,true)
        elseif spell then
            if p.iconStyle~="bare" then tile(f,"zone-circle",x,y,r+s,1,col or "ffffff") end
            tile(f,spell,x,y,p.iconStyle=="bare" and r or r*.92,2,nil,nil,p.iconStyle~="bare")
        else
            tile(f,"zone-circle",x,y,r,1,col or "a32929")
        end
        if p.facing then
            local angle=math.rad(p.facing)
            local distance=r*(boss and 1.04 or 1.14)
            tile(f,"map-facing",x+math.sin(angle)*distance,y-math.cos(angle)*distance,r*(boss and .63 or .69),4,nil,-angle)
        end
    elseif kind=="world_marker" and W.marker(p.marker)~="" then
        tile(f,"mark-"..p.marker,x,y,r,2)
        if label==p.marker then label="" end
    else
        local art=unitArt(class,p.spec)
        if art then
            tile(f,"zone-circle",x,y,r+s,1,mine and "ffd700" or col)
            tile(f,art,x,y,math.max(1,r-(p.style=="bar" and 0 or s)),2,nil,nil,true)
        elseif glyph then tile(f,glyph,x,y,r,2)
        else tile(f,"zone-circle",x,y,r,1,col or "778899") end
        if roles[p.badgeRole] then
            local b=math.max(5*s,.35*r)
            tile(f,"role-"..roles[p.badgeRole],x+r-b+s,y-r+b-s,b,3)
        end
        if label==p.role or label=="player" then label="" end
    end
    local align="CENTER"
    local gap=p.style=="bar" and 3*s or fs*.25+s
    if p.side=="left" then x,align=x-r-gap,"RIGHT"
    elseif p.side=="right" then x,align=x+r+gap,"LEFT"
    elseif p.side=="top" then y=y-r-gap-fs*.35
    elseif p.side~="center" then y=y+r+fs*.65+s end
    if mine then tag(f,x,y,fs,align)
    else caption(f,label,x,y+fs*.35,fs,(kind=="player" and class) and col or "ffffff",align,false,limit) end
end
function C.draw(f,m,ox,oy,w,h,segment)
    local s=math.min(8,w/m.units)
    for _,zone in ipairs(m.zones or {}) do
        if zone.ring then
            local t=take(f,"ring",-1)
            W.position(t,ox+w*zone.x,oy+h*zone.y,w*zone.w,h*zone.h)
            t:SetTexture(W.prefix.."zone-ring.tga")
            if zone.uv then t:SetTexCoord(unpack(zone.uv,1,4)) else t:SetTexCoord(0,1,0,1) end
            tint(t,zone.color)
        end
    end
    for i,e in ipairs(m.paths) do
        local x,y,u,v=ox+w*e.x,oy+h*e.y,ox+w*e.tx,oy+h*e.ty
        local dx,dy=u-x,v-y
        local len=math.sqrt(dx*dx+dy*dy)
        if len>.01 then
            if e.head then
                local head=math.min(200,(e.headSize or 12)*s,len)
                local d=head*.866
                dx,dy=dx/len,dy/len
                tile(f,"zone-right",u-dx*d*.5, v-dy*d*.5,head*.5,1,e.color or "ffffff",-math.atan2(dy,dx))
                u,v=u-dx*d*.93,v-dy*d*.93
            end
            segment(i,x,y,u,v,e.color or "ffffff",math.max(.5,(e.stroke or 3)*s))
        end
    end
    local limits=barLimits(m.points,w,h,s)
    for _,point in ipairs(m.points) do drawPoint(f,point,ox+w*point.x,oy+h*point.y,s,limits[point]) end
end
