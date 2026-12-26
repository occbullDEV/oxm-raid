local _,A=...
local N=A.N
local L=A.L
local W=A.W
local c=W.c
local M={lines={},pins={},fills={},bands={}}
A.map=M
function M.expanded(data)
    local maps=data.pages[1].maps
    return maps and maps[1] and maps[1].units~=nil or false
end
function M.room(value)
    if type(value)~="string" then return end
    local id=value:match("/arenas/([%w_'%-]+)%.webp") or value:match("^([%w_'%-]+)%.webp$") or value
    id=A.roomAliases and A.roomAliases[id] or id
    if A.arenas and A.arenas[id] then return id end
end
function M.label(value,kind)
    if kind~="text" then return A.clean(value,256) end
    assert(type(value)=="string" and #value<=1024,N"Invalid map text")
    local lines={}
    for line in (value.."\n"):gmatch("(.-)\n") do
        assert(#lines<24,N"Too many lines in one map note")
        lines[#lines+1]=A.clean(line,1024)
    end
    return table.concat(lines,"\n")
end
function M.validateGroups(page)
    for _,m in ipairs(page.maps) do
        m.room=M.room(m.room)
        if m.units then assert(m.units>=1 and m.units<=100000) end
        if m.background then assert(type(m.background)=="string" and m.background:match("^%x%x%x%x%x%x$")) end
        if m.view then
            local v=m.view
            assert(v.w>=.01 and v.h>=.01 and v.w<=10 and v.h<=10 and math.abs(v.x)<=10 and math.abs(v.y)<=10)
        end
        local vertices=0
        assert(#(m.regions or {})<=100)
        for _,region in ipairs(m.regions or {}) do
            assert(type(region.color)=="string" and region.color:match("^%x%x%x%x%x%x$"))
            assert(type(region.a)=="number" and region.a>=0 and region.a<=1)
            assert(type(region.points)=="table" and #region.points>=3 and #region.points<=160)
            vertices=vertices+#region.points
            assert(vertices<=1024)
            for _,p in ipairs(region.points) do assert(p[1]>=0 and p[1]<=1 and p[2]>=0 and p[2]<=1) end
        end
        for _,zone in ipairs(m.zones or {}) do
            assert(type(zone.shape)=="string" and zone.shape:match("^%a+$"))
            assert(zone.color:match("^%x%x%x%x%x%x$") and zone.a>=0 and zone.a<=1)
            assert(zone.x>=0 and zone.y>=0 and zone.w>0 and zone.h>0 and zone.x+zone.w<=1.00001 and zone.y+zone.h<=1.00001)
            assert(math.abs(zone.angle)<1000)
            if zone.ring~=nil then assert(zone.ring==true and zone.shape=="circle" and zone.angle==0) end
            if zone.uv then
                local u=zone.uv
                assert(u[1]>=0 and u[2]<=1 and u[1]<u[2] and u[3]>=0 and u[4]<=1 and u[3]<u[4])
            end
        end
        assert(#(m.zones or {})<=80)
        for _,l in ipairs(m.paths or {}) do if l.headSize then assert(l.headSize>=0 and l.headSize<=512) end if l.stroke then assert(l.stroke>=1 and l.stroke<=10) end end
    end
    for _,row in ipairs(page.rows) do
        if row.group then row.group=A.clean(row.group,200) end
        if row.slot then assert(type(row.slot)=="number" and row.slot>=1 and row.slot<=500) end
        if row.class and not W.classColors[row.class] then row.class=nil end
    end
end
function M.validatePoint(e)
    for _,key in ipairs({"kind","side","style","group","art","role","spec","badgeRole","spell","align","iconStyle"}) do
        if e[key] then e[key]=A.clean(e[key],key=="group" and 200 or 120) end
    end
    if e.color then assert(type(e.color)=="string" and e.color:match("^%x%x%x%x%x%x$")) end
    for _,field in ipairs({"size","fontSize","labelSize","maxLabelChars"}) do
        local n=e[field]
        if n~=nil then assert(type(n)=="number" and n>=0 and n<=4096,N"Invalid map size") end
    end
    if e.titleColor then assert(type(e.titleColor)=="string" and e.titleColor:match("^%x%x%x%x%x%x$")) end
    if e.spell and not A.spellArt[e.spell] then e.spell=nil end
    if e.art and e.kind=="boss" and not A.portraits["boss-"..e.art] then
        -- The website can be ahead of the addon: take the newest picture there is.
        local name=e.art:gsub("_v%d+$","")
        for revision=30,2,-1 do
            local alt=name.."_v"..revision
            if A.portraits["boss-"..alt] then e.art=alt break end
        end
        if not A.portraits["boss-"..e.art] then e.art=name end
    end
    if e.art and (not A.portraits or not A.portraits[(e.kind or "").."-"..e.art]) then e.art=nil end
    if e.class and not W.classColors[e.class] then e.class=nil end
    if e.slot then assert(type(e.slot)=="number" and e.slot>=1 and e.slot<=500) end
    if e.facing then assert(type(e.facing)=="number" and math.abs(e.facing)<36000) end
end
-- Convert OXM geometry once at import. All peers receive the same normalized
-- scene, including rotated zones, arrowheads and freehand paths.
local poly={
    rect={{0,0},{1,0},{1,1},{0,1}},up={{.5,0},{1,1},{0,1}},down={{0,0},{1,0},{.5,1}},
    left={{0,.5},{1,0},{1,1}},right={{0,0},{1,.5},{0,1}},circle={}
}
for i=1,20 do
    local angle=i*math.pi/10
    poly.circle[i]={.5+.5*math.cos(angle),.5+.5*math.sin(angle)}
end
-- Clip a line to the normalized viewport without snapping the endpoints to
-- unrelated corners. Drop the arrowhead if its real destination is offscreen.
local function clip(e,v)
    local x,y=(e.x-v.x)/v.w,(e.y-v.y)/v.h
    local dx,dy=(e.tx-e.x)/v.w,(e.ty-e.y)/v.h
    local lo,hi=0,1
    local function limit(p,q)
        if p==0 then return q>=0 end
        if p<0 then lo=math.max(lo,q/p) else hi=math.min(hi,q/p) end
        return lo<=hi
    end
    if not (limit(-dx,x) and limit(dx,1-x) and limit(-dy,y) and limit(dy,1-y)) then return false end
    local function inside(a) return math.max(0,math.min(1,a)) end
    e.x,e.y,e.tx,e.ty=inside(x+dx*lo),inside(y+dy*lo),inside(x+dx*hi),inside(y+dy*hi)
    e.head=e.head and hi==1
    return true
end
-- Clip filled polygons as geometry. Cropping the unrotated texture box first
-- changes the rotation center and can leave paint outside the visible map.
local full={x=0,y=0,w=1,h=1}
local function cut(points,axis,bound,sign)
    local result={}
    local a=points[#points]
    for _,b in ipairs(points) do
        local da,db=(a[axis]-bound)*sign,(b[axis]-bound)*sign
        if (da<0)~=(db<0) then
            local t=da/(da-db)
            local p={a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t}
            p[axis]=bound
            result[#result+1]=p
        end
        if db>=0 then result[#result+1]=b end
        a=b
    end
    return result
end
local function addRegion(list,pts,color,alpha,v)
    if alpha<=0 or #pts<3 then return end
    local points={}
    for i,p in ipairs(pts) do points[i]={(p[1]-v.x)/v.w,(p[2]-v.y)/v.h} end
    for axis=1,2 do
        points=cut(points,axis,0,1)
        points=cut(points,axis,1,-1)
    end
    if #points>=3 then list[#list+1]={color=color,a=alpha,points=points} end
end
local function corners(key,cx,cy,w,h,angle,scaleX,scaleY)
    local pts={}
    local co,si=math.cos(angle),math.sin(angle)
    local visible=true
    for i,p in ipairs(poly[key] or poly.rect) do
        local dx,dy=(p[1]-.5)*w,(p[2]-.5)*h
        local x,y=(cx+co*dx-si*dy)/scaleX,(cy+si*dx+co*dy)/scaleY
        if x<0 or y<0 or x>1 or y>1 then visible=false end
        pts[i]={x,y}
    end
    return pts,visible
end
function M.geometry(m,e,width,height,coord)
    local color=type(e.color)=="string" and e.color:match("^#(%x%x%x%x%x%x)$") or "4488ff"
    local alpha=math.min(1,math.max(0,e.opacity or .25))
    local function connect(a,b)
        if m.units and e.strokeWidth==0 then return end
        assert(#m.paths<320,N"Map has too many segments. Simplify the route on oxm.gg.")
        local edge={x=a[1],y=a[2],tx=b[1],ty=b[2],color=color,
            stroke=math.min(10,math.max(1,e.strokeWidth or (e.type=="area" and 1 or 2))),head=false}
        if clip(edge,full) then m.paths[#m.paths+1]=edge end
    end
    local pts,x,y={},0,0
    local minX,maxX,minY,maxY=math.huge,-math.huge,math.huge,-math.huge
    if e.type=="area" then
        local key=e.shape=="triangle" and (e.pointDirection or "up") or e.shape
        key=poly[key] and key or "rect"
        assert(e.width>0 and e.height>0,N"Invalid area dimensions")
        x,y=e.x+e.width/2,e.y+e.height/2
        minX,maxX,minY,maxY=e.x,e.x+e.width,e.y,e.y+e.height
        local angle=(e.rotation or 0)*math.pi/180
        local inside
        pts,inside=corners(key,x,y,e.width,e.height,angle,width,height)
        if inside and minX>=0 and minY>=0 and maxX<=width and maxY<=height then
            m.zones=m.zones or {}
            m.zones[#m.zones+1]={shape=key,x=e.x/width,y=e.y/height,w=e.width/width,h=e.height/height,
                a=alpha,angle=angle,color=color}
            if m.units and key=="circle" and angle==0 and (e.strokeWidth or 1)==1 then
                m.zones[#m.zones].ring=true
                return
            end
        else
            m.regions=m.regions or {}
            addRegion(m.regions,pts,color,alpha,full)
        end
        connect(pts[#pts],pts[1])
    else
        local points=e.points or {}
        if #points<2 then return end
        -- Preserve the endpoints while limiting traffic from sampled pencil strokes.
        local count=math.min(65,#points)
        for i=1,count do
            local p=points[1+math.floor((i-1)*(#points-1)/(count-1))]
            pts[i]={p.x/width,p.y/height}
            minX,maxX=math.min(minX,p.x),math.max(maxX,p.x)
            minY,maxY=math.min(minY,p.y),math.max(maxY,p.y)
            x,y=x+p.x/count,y+p.y/count
        end
        -- The web freeform path closes, but a straight stroke needs no return line.
        local a,b=pts[1],pts[2]
        for j=3,count do
            local p=pts[j]
            if math.abs((b[1]-a[1])*(p[2]-a[2])-(p[1]-a[1])*(b[2]-a[2]))>1e-10 then
                m.regions=m.regions or {}
                addRegion(m.regions,pts,color,alpha,full)
                connect(pts[#pts],pts[1])
                break
            end
        end
    end
    for i=2,#pts do connect(pts[i-1],pts[i]) end
    if e.label and e.label~="" then
        local side=e.side or e.labelPosition or "center"
        if side=="left" then x=minX elseif side=="right" then x=maxX
        elseif side=="top" then y=minY elseif side=="bottom" then y=maxY end
        if x>=0 and y>=0 and x<=width and y<=height then
            m.points[#m.points+1]={x=coord(x,width),y=coord(y,height),kind="area",side=side,
                marker="",name="",label=A.clean(e.label,256)}
        end
    end
end

function M.crop(m,view,w,h)
    if not view then return end
    local v={x=view.x/w,y=view.y/h,w=view.width/w,h=view.height/h}
    assert(v.w>=.01 and v.h>=.01,N"Invalid map viewport")
    local points,paths,zones={},{},{}
    for _,p in ipairs(m.points) do
        p.x,p.y=(p.x-v.x)/v.w,(p.y-v.y)/v.h
        if p.x>=0 and p.x<=1 and p.y>=0 and p.y<=1 then points[#points+1]=p end
    end
    for _,e in ipairs(m.paths) do if clip(e,v) then paths[#paths+1]=e end end
    local regions={}
    for _,region in ipairs(m.regions or {}) do addRegion(regions,region.points,region.color,region.a,v) end
    for _,z in ipairs(m.zones or {}) do
        z.x,z.y,z.w,z.h=(z.x-v.x)/v.w,(z.y-v.y)/v.h,z.w/v.w,z.h/v.h
        local x,y=math.max(0,z.x),math.max(0,z.y)
        local r,b=math.min(1,z.x+z.w),math.min(1,z.y+z.h)
        local pts,inside
        if z.angle~=0 then
            local sw,sh=view.width,view.height
            pts,inside=corners(z.shape,(z.x+z.w/2)*sw,(z.y+z.h/2)*sh,z.w*sw,z.h*sh,z.angle,sw,sh)
        end
        if z.x>=0 and z.y>=0 and z.x+z.w<=1 and z.y+z.h<=1 and inside~=false then
            zones[#zones+1]=z
        elseif pts then addRegion(regions,pts,z.color,z.a,full)
        elseif z.angle==0 and x<r and y<b then
            z.uv={(x-z.x)/z.w,math.min(1,(r-z.x)/z.w),(y-z.y)/z.h,math.min(1,(b-z.y)/z.h)}
            z.x,z.y,z.w,z.h=x,y,r-x,b-y
            zones[#zones+1]=z
        end
    end
    m.regions=#regions>0 and regions or nil
    m.view,m.points,m.paths,m.zones=v,points,paths,zones
    m.ratio=math.min(5,math.max(.2,view.width/view.height))
end

function M.create(parent)
    local f=CreateFrame("Frame",nil,parent)
    W.position(f,452,136,398,366)
    f.bg=W.rect(f,0,0,398,366,c.map)
    f.grid={}
    for i=1,17 do f.grid[i]=W.rect(f,0,0,1,1,c.grid) end
    f.room=f:CreateTexture(nil,"BACKGROUND",nil,2)
    f.shade=W.rect(f,0,0,1,1,c.plate,.31)
    f.bar=W.rect(f,0,0,398,34,c.raised)
    f.title=W.label(f,12,0,375,34,13)
    M.frame=f
end
local function segment(i,x,y,u,v,color,stroke)
    local map=M.frame
    if not map.CreateLine then return end
    local l=M.lines[i]
    if not l then
        l=map:CreateLine(nil,"ARTWORK")
        M.lines[i]=l
    end
    l:SetThickness(stroke or 2)
    W.paint(l,color or c.amber,M.last.units and 1 or .86)
    l:SetStartPoint("TOPLEFT",map,x,-y)
    l:SetEndPoint("TOPLEFT",map,u,-v)
    l:Show()
end
-- Only non-rectangular, clipped or hand-drawn shapes need scan conversion.
-- Horizontal bands reuse a fixed pool. A pathological drawing always keeps its
-- outline and cannot allocate an arbitrary number of game textures.
local function drawRegions(f,regions,ox,oy,w,h)
    local used=0
    local maxBands=240
    for _,region in ipairs(regions or {}) do
        if used==maxBands then break end
        local points,top,bottom=region.points,1,0
        for _,p in ipairs(points) do top,bottom=math.min(top,p[2]),math.max(bottom,p[2]) end
        local bands=math.min(80,math.ceil((bottom-top)*h/2))
        local step=(bottom-top)/math.max(1,bands)
        local xs={}
        for i=1,bands do
            if used==maxBands then break end
            local y=top+(i-.5)*step
            local a=points[#points]
            for k=#xs,1,-1 do xs[k]=nil end
            for _,b in ipairs(points) do
                if (a[2]<y)~=(b[2]<y) then
                    xs[#xs+1]=a[1]+(b[1]-a[1])*(y-a[2])/(b[2]-a[2])
                end
                a=b
            end
            table.sort(xs)
            for k=1,#xs-1,2 do
                if used==maxBands then break end
                if xs[k+1]>xs[k] then
                    used=used+1
                    local t=M.bands[used] or f:CreateTexture(nil,"ARTWORK",nil,-2)
                    M.bands[used]=t
                    W.position(t,ox+xs[k]*w,oy+(top+(i-1)*step)*h,(xs[k+1]-xs[k])*w,step*h)
                    W.paint(t,region.color,region.a)
                    t:Show()
                end
            end
        end
    end
    for i=used+1,#M.bands do M.bands[i]:Hide() end
end

-- Small collision index by vertical band. A typical player checks two buckets
-- instead of walking every marker and label on the map for each candidate.
local function reserve(index,x,y,w,h)
    local box={x=x,y=y,r=x+w,b=y+h}
    for line=math.floor(y/20),math.floor((y+h)/20) do
        local bucket=index[line] or {}
        index[line]=bucket
        bucket[#bucket+1]=box
    end
end
local function free(index,x,y,w)
    for line=math.floor(y/20),math.floor((y+18)/20) do
        local bucket=index[line]
        if bucket then
            for _,box in ipairs(bucket) do
                if box.x<x+w and box.r>x and box.y<y+18 and box.b>y then return false end
            end
        end
    end
    return true
end
local sides={"bottom","top","left","right"}
local offsets={0,1,-1,2,-2}
local function position(index,p,width,fw,fh)
    local x,y,gap=p.cx,p.cy,p.gap
    local preferred=p.side or (gap==0 and "center" or "bottom")
    for _,shift in ipairs(offsets) do
        for k=0,4 do
            local side=k==0 and preferred or sides[k]
            if k==0 or side~=preferred then
                local l,t=x-width/2,y-9
                if side=="left" or side=="right" then
                    l=side=="left" and x-width-gap or x+gap
                    t=t+shift*20
                else
                    if side=="top" then t=y-gap-18 elseif side~="center" then t=y+gap end
                    l=l+shift*width*.5
                end
                l=math.min(fw-width-2,math.max(2,math.floor(l)))
                t=math.min(fh-20,math.max(35,math.floor(t)))
                if free(index,l,t,width) then return l,t end
            end
        end
    end
    -- One nearby lane beyond a tight cluster, with a leader line.
    for dist=1,3 do
        for direction=-1,1,2 do
            local t=y-9+direction*(gap+9+dist*20)
            if t>=35 and t<=fh-20 then
                for _,shift in ipairs(offsets) do
                    local l=math.min(fw-width-2,math.max(2,math.floor(x-width/2+shift*width*.25)))
                    if free(index,l,t,width) then return l,t end
                end
            end
        end
    end
    -- Avoid placing distant names by the wrong character. Keep the viewer
    -- visible even in a pile-up, and count hidden labels in the map header.
    if p.mine then
        for dist=1,22 do
            for dir=-1,1,2 do
                local t=y-9+dir*dist*20
                if t>=35 and t<=fh-20 then
                    for l=2,fw-width-2,10 do if free(index,l,t,width) then return l,t end end
                end
            end
        end
        return math.max(2,math.min(x-width/2,fw-width-2)),math.max(35,math.min(y+gap,fh-20))
    end
end
local function labelWidth(t,name,hasMarker)
    if t.GetUnboundedStringWidth then
        local measured=t:GetUnboundedStringWidth()
        if measured and measured>0 then return math.ceil(measured)+10 end
    end
    -- Without font metrics, allow for the inline marker before counting glyphs.
    local width=hasMarker and 28 or 10
    for i=1,#name do
        local b=name:byte(i)
        if b>=224 then width=width+12
        elseif b>=192 then width=width+9
        elseif b<128 then
            local ch=name:sub(i,i)
            width=width+(ch:match("[MWmw@]") and 11 or ch:match("[iljtI .]") and 4 or 8)
        end
    end
    return width
end
local roles={tank=true,healer=true,dps=true,rdps=true,mdps=true}
function M.draw(m,wide)
    local f=M.frame
    f:Show()
    if M.last==m and M.roster==A.units and M.wide==wide then return end
    M.last,M.roster,M.wide=m,A.units,wide
    local fw,fh=wide and 1180 or 398,wide and 668 or 366
    W.position(f,wide and 1 or 452,wide and 37 or 136,fw,fh)
    W.paint(f.bg,m.background or c.map)
    f.title:SetShown(not m.units)
    f.bar:SetShown(not m.units)
    if f.SetClipsChildren then f:SetClipsChildren(true) end
    A.canvas.clear()
    W.position(f.bg,0,0,fw,fh)
    W.position(f.bar,0,0,fw,34)
    W.position(f.title,12,0,fw-24,34)
    for i,t in ipairs(f.grid) do
        t:SetShown(not m.units)
        if i<=9 then W.position(t,math.floor(i*fw/10),34,1,fh-34)
        else W.position(t,0,34+math.floor((i-9)*(fh-34)/9),fw,1) end
    end
    for _,l in ipairs(M.lines) do l:Hide() end
    for _,p in ipairs(M.pins) do p:Hide() end
    W.text(f.title,W.icon("map").."   "..W.ink(c.amber,L.plan(m.title)))
    local ratio=m.ratio or 1.16
    local w,h=math.min(fw-8,(fh-40)*ratio),math.min(fh-40,(fw-8)/ratio)
    local ox,oy=(fw-w)/2,34+(fh-34-h)/2
    if m.units then
        w,h=math.min(fw,fh*ratio),math.min(fh,fw/ratio)
        ox,oy=(fw-w)/2,(fh-h)/2
    end
    local v=m.view or {x=0,y=0,w=1,h=1}
    local l,r,t,b=math.max(0,v.x),math.min(1,v.x+v.w),math.max(0,v.y),math.min(1,v.y+v.h)
    if m.room and M.room(m.room) and l<r and t<b then
        local x,y,rw,rh=ox+w*(l-v.x)/v.w,oy+h*(t-v.y)/v.h,w*(r-l)/v.w,h*(b-t)/v.h
        W.position(f.room,x,y,rw,rh)
        W.position(f.shade,x,y,rw,rh)
        f.room:SetTexCoord(l,r,t,b)
        if f.shade.SetDrawLayer then f.shade:SetDrawLayer("BACKGROUND",3) end
        f.room:SetTexture("Interface\\AddOns\\OXMRaid\\Arenas\\"..m.room..".blp")
        f.room:Show()
        f.shade:SetShown(not m.units)
    else f.room:Hide() f.shade:Hide() end
    for _,z in ipairs(M.fills) do z:Hide() end
    for i,zone in ipairs(m.zones or {}) do
        local z=M.fills[i] or f:CreateTexture(nil,"ARTWORK",nil,-2)
        M.fills[i]=z
        W.position(z,ox+w*zone.x,oy+h*zone.y,w*zone.w,h*zone.h)
        z:SetTexture(W.prefix.."zone-"..(poly[zone.shape] and zone.shape or "rect")..".tga")
        z:SetRotation(0)
        if zone.uv then z:SetTexCoord(unpack(zone.uv,1,4))
        else z:SetTexCoord(0,1,0,1) end
        if zone.angle~=0 then z:SetRotation(-zone.angle) end
        local hex=zone.color
        z:SetVertexColor(tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5),16)/255,zone.a)
        z:Show()
    end
    drawRegions(f,m.regions,ox,oy,w,h)
    if m.units then return A.canvas.draw(f,m,ox,oy,w,h,segment) end
    local n=0
    for _,e in ipairs(m.paths or {}) do
        local x,y,u,v=ox+w*e.x,oy+h*e.y,ox+w*e.tx,oy+h*e.ty
        local dx,dy=u-x,v-y
        local len=math.sqrt(dx*dx+dy*dy)
        if len>1 then
            n=n+1
            segment(n,x,y,u,v,e.color,e.stroke)
            if e.head then
                dx,dy=dx/len,dy/len
                segment(n+1,u,v,u-8*dx-4*dy,v-8*dy+4*dx,e.color)
                segment(n+2,u,v,u-8*dx+4*dy,v-8*dy-4*dx,e.color)
                n=n+2
            end
        end
    end
    local occupied,ordered,other={},{},{}
    for _,p in ipairs(m.points) do
        local group=A.duties.mine(p.name) and ordered or other
        group[#group+1]=p
    end
    local mineCount=#ordered
    for _,p in ipairs(other) do ordered[#ordered+1]=p end
    for i,point in ipairs(ordered) do
        local pin=M.pins[i]
        if not pin then
            pin=CreateFrame("Frame",nil,f)
            pin.dot=W.glyph(pin,0,0,40)
            pin.face=W.glyph(pin,0,0,36,nil,1)
            pin.plate=W.rect(pin,0,0,1,1,c.plate,.85)
            pin.txt=W.label(pin,0,0,118,22,12,"CENTER")
            M.pins[i]=pin
        end
        local mine=i<=mineCount
        pin:SetFrameLevel(f:GetFrameLevel()+(mine and 4 or 2))
        local x,y=ox+w*point.x,oy+h*point.y
        local class=point.class or W.class(point.name)
        local color=mine and c.you or W.classColors[class] or point.color or point.kind=="boss" and c.red or point.kind=="group" and c.amber or c.pearl
        local name=mine and L["YOU"] or point.name~="" and point.name or point.label
        if point.slot then name="#"..point.slot.."  "..name end
        local badge=point.art and point.kind.."-"..point.art or A.classArt[class]
        if class and point.spec then
            local spec=class.."-"..point.spec:lower():gsub("[^a-z]","")
            badge=A.specs[spec] or badge
        end
        if not badge and roles[point.role] then badge="role-"..point.role end
        local marker=W.marker(point.marker)
        local dot=point.kind=="group" or point.kind=="text" or point.kind=="area" or (not badge and point.name=="" and point.marker=="" and not point.kind)
        local size=(point.kind=="boss" and 32 or point.kind=="add" and 25 or wide and 21 or 17)
        if not badge and point.name~="" then badge="circle-user-round" end
        if marker~="" and not badge then badge="mark-"..point.marker marker="" end
        if name==point.marker or name=="world_marker" then name="" end
        local ring=size+(mine and 12 or 6)
        W.position(pin.dot,20-ring/2,20-ring/2,ring,ring)
        W.setGlyph(pin.dot,mine and "focus-ring" or badge and "class-ring")
        local face=badge and size or 13
        W.position(pin.face,20-face/2,20-face/2,face,face)
        W.setGlyph(pin.face,badge or not dot and "crosshair")
        local visible=badge or not dot
        local radius=visible and math.ceil(size/2)+(mine and 6 or 3) or 0
        local pad=point.facing and math.ceil(size/2)+10 or radius
        x=math.floor(math.max(pad+1,math.min(fw-pad-1,x)))
        y=math.floor(math.max(35+pad,math.min(fh-pad-1,y)))
        W.position(pin,x-20,y-20,40,40)
        if visible then reserve(occupied,x-radius-1,y-radius-1,2*radius+2,2*radius+2) end
        if point.facing then
            local angle=math.rad(point.facing)
            local ux,uy=math.sin(angle),-math.cos(angle)
            local a,b=x+ux*(size/2+8),y+uy*(size/2+8)
            segment(n+1,a,b,a-ux*6+uy*6,b-uy*6-ux*6,c.red)
            segment(n+2,a,b,a-ux*6-uy*6,b-uy*6+ux*6,c.red)
            n=n+2
        end
        pin.cx,pin.cy,pin.mine,pin.side=x,y,mine,point.side
        pin.gap=visible and radius+2 or 0
        W.text(pin.txt,marker..W.ink(color,name))
        pin.labelWidth=name~="" and math.min(fw-4,math.max(mine and 38 or 32,labelWidth(pin.txt,name,marker~=""))) or nil
        pin:Show()
    end
    local hidden=0
    for i=1,#ordered do
        local pin=M.pins[i]
        local width=pin.labelWidth
        local left,top
        if width then left,top=position(occupied,pin,width,fw,fh) end
        if left then
            reserve(occupied,left-1,top-1,width+2,20)
            W.position(pin.txt,left-pin.px,top-pin.py,width,18)
            W.position(pin.plate,pin.txt.px,pin.txt.py,width,18)
            W.paint(pin.plate,pin.mine and "402c09" or c.plate,.90)
            -- Connect displaced labels when the nearest point of the plate
            -- is outside the marker. Never redirect the actual pin itself.
            local dx=math.min(left+width,math.max(left,pin.cx))-pin.cx
            local dy=math.min(top+18,math.max(top,pin.cy))-pin.cy
            local distance=math.sqrt(dx*dx+dy*dy)
            if distance>pin.gap+6 then
                n=n+1
                segment(n,pin.cx+dx*pin.gap/distance,pin.cy+dy*pin.gap/distance,
                    pin.cx+dx,pin.cy+dy,pin.mine and c.you or c.dim,1)
            end
        elseif width then hidden=hidden+1 end
        pin.txt:SetShown(left~=nil)
        pin.plate:SetShown(left~=nil)
    end
    if hidden>0 then
        W.text(f.title,W.icon("map").."   "..W.ink(c.amber,L.plan(m.title))..W.ink(c.quiet,"    "..L("{1} labels hidden",hidden)))
    end
end
