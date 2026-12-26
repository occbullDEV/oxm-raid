local _,A=...
local N=A.N
local L=A.L
local W=A.W
local c=W.c
local Rail={}
A.rail=Rail
local links={
    {N"Tonight","swords",82},{N"Loot","inbox",113},{N"Plan","map",144},{N"Priorities","list-ordered",175},
    {N"History","history",231},{N"Import","clipboard-paste",262},
    {N"Settings","settings",506},
}
local function fixed(f,x,y,w,h,size,text,color)
    local label=W.label(f,x,y,w,h,size,nil,"title")
    W.text(label,W.ink(color or c.dim,text))
    return label
end
local railWidth,railTarget
local function updateTips()
    -- In the wide drawer a duplicate title would obscure the page header.
    for key,b in pairs(Rail.tabs) do
        local tip=railTarget==44 and L[key] or nil
        if key=="Loot" and Rail.unread then
            tip=L["Loot"].." • "..L["New items waiting"]
        elseif key=="Settings" and Rail.paused then
            tip=A.host() and L["Settings"].." • "..L["Check who votes"] or L["Settings"].." • "..L["Waiting for the master looter"]
        end
        W.tooltip(b,tip)
    end
end
local function setWidth(w)
    railWidth=w
    Rail.frame:SetWidth(w)
    Rail.border:SetWidth(w)
    Rail.fill:SetWidth(w-2)
    Rail.rule:SetWidth(w-25)
    for _,v in ipairs(links) do
        -- Keep the actual hit targets inside the visible drawer.
        Rail.tabs[v[1]]:SetWidth(w-10)
    end
end
-- Keep glyphs still and let the labels appear once there's room for them.
local function labelAlpha(alpha)
    if not Rail.content.SetAlpha or Rail.alpha==alpha then return end
    Rail.alpha=alpha
    Rail.content:SetAlpha(alpha)
    Rail.logo:SetAlpha(alpha)
    Rail.raid:SetAlpha(alpha)
    Rail.records:SetAlpha(alpha)
    for _,v in ipairs(links) do Rail.tabs[v[1]].txt:SetAlpha(alpha) end
end
local function slide(self,elapsed)
    self.elapsed=math.min(.16,self.elapsed+elapsed)
    local remainder=1-self.elapsed/.16
    setWidth(railTarget+(self.from-railTarget)*remainder^3)
    if railTarget==162 then labelAlpha(math.max(0,1-2*remainder)) end
    if remainder==0 then self:SetScript("OnUpdate",nil) end
end
function Rail.layout(focus,animate)
    local box=Rail.frame
    -- Never cover an incoming map or leave a new page without labels.
    -- Only a deliberate drawer toggle should slide over existing content.
    box.oxSlide=animate or nil
    if not focus then Rail.open=false end
    local compact=focus and not Rail.open
    local target=compact and 44 or 162
    Rail.content:SetShown(not compact)
    Rail.raid:SetShown(not compact)
    Rail.records:SetShown(not compact)
    Rail.logo:SetShown(not compact)
    Rail.toggle:SetShown(focus)
    W.setGlyph(Rail.toggle.glyph,compact and "chevron-right" or "chevron-left")
    W.tooltip(Rail.toggle,compact and L["Expand navigation"] or L["Collapse navigation"])
    W.position(Rail.logo,focus and 46 or 16,7,focus and 113 or 140,45)
    W.position(Rail.tabs.Loot.dot,compact and 26 or 136,8,6,6)
    W.position(Rail.tabs.Settings.dot,compact and 26 or 136,8,6,6)
    if target==railTarget and (animate or railWidth==target) then return end
    box:SetScript("OnUpdate",nil)
    railTarget=target
    updateTips()
    local sliding=animate and box.SetClipsChildren and railWidth
    labelAlpha((compact or sliding) and 0 or 1)
    if sliding then
        box.elapsed,box.from=0,railWidth
        box:SetScript("OnUpdate",slide)
    else
        setWidth(target)
    end
end
function Rail.create(shell,tabs,scale)
    -- Everything above the window's own frame is drawn over this shadow.
    W.skin(shell,-26,-20,1286,784,"shadow",c.plate,.9,-7)
    W.rect(shell,0,0,1234,732,c.edge,nil,-6)
    W.rect(shell,1,1,1232,730,c.line,nil,-5)
    W.rect(shell,2,2,1230,728,c.base,nil,-4)
    W.skin(shell,2,2,1230,150,"fade-down","ffffff",.03,-3)
    W.rect(shell,1,702,1232,29,c.charcoal)
    W.rect(shell,1,701,1232,1,c.plate)
    local box=CreateFrame("Frame",nil,shell)
    Rail.frame,Rail.tabs=box,tabs
    box.oxRail,box.oxLayer=true,12
    box:SetFrameLevel(shell:GetFrameLevel()+12)
    box:EnableMouse(true)
    if box.SetScale then box:SetScale(scale) end
    if box.SetClipsChildren then box:SetClipsChildren(true) end
    W.position(box,0,0,162,612)
    shell=box
    Rail.border=W.rect(shell,0,0,162,612,c.edge,nil,-2)
    Rail.fill=W.rect(shell,1,1,160,610,c.charcoal,nil,-1)
    Rail.toggle=W.iconButton(shell,5,12,34,34,"chevron-right",16,function()
        Rail.open=not Rail.open
        Rail.layout(true,true)
    end)
    Rail.toggle.oxAction="navigation/drawer"
    local logo=W.label(shell,16,7,140,45,23,"LEFT","title")
    Rail.logo=logo
    W.text(logo,W.ink(c.pearl,"OXM")..W.ink(c.amber,".GG"))
    Rail.rule=W.rect(shell,12,56,137,1,c.line)
    Rail.raid=fixed(shell,16,59,128,22,11,L["Raid"])
    Rail.records=fixed(shell,16,208,128,22,11,L["Records"])
    for _,v in ipairs(links) do
        local key=v[1]
        local b=W.button(shell,5,v[3],152,30,"",function() A.show(key) end,"LEFT",15)
        W.position(b.txt,39,0,110,30)
        b.glyph=W.glyph(b,8,6,18,v[2])
        b.underline=W.rect(b,0,0,2,30,c.accent,nil,1)
        b.oxNav=key
        tabs[key]=b
    end
    tabs.Loot.dot=W.rect(tabs.Loot,136,12,6,6,c.amber)
    tabs.Settings.dot=W.rect(tabs.Settings,136,8,6,6,c.amber)
    local content=CreateFrame("Frame",nil,shell)
    W.position(content,0,0,162,612)
    Rail.content=content
    shell=content
    W.rect(shell,12,304,137,1,c.line)
    Rail.heading=fixed(shell,16,316,132,22,11,"")
    Rail.members={}
    for i=1,6 do Rail.members[i]=W.label(shell,16,340+(i-1)*23,135,23,13) end
    Rail.extra=W.label(shell,16,479,130,19,12)
    W.rect(shell,12,545,137,1,c.line)
    Rail.identity=W.label(shell,14,557,138,25,14)
    Rail.mode=W.label(shell,15,587,144,24,12)
end
function Rail.reviewPending()
    return not not (A.councilReview or (A.hostRules and A.hostRules.review))
end
function Rail.paint(tabs,tab,unread)
    Rail.tab=tab
    local view=({RaidCheck="Tonight",Cooldowns="Tonight",Mine="Priorities",Note="Plan",Setup="Plan",Changes="Plan",Bags="Loot",Hold="Loot",Copies="Loot",NextVote="Loot",Handoffs=A.active and "Loot" or "Settings",RollSetup="Loot",RollLog="History",RollResults="History",Decision="History",Totals="History",SharedTotals="History",Trades="Loot",AutoLoot="Loot",Response="Loot",Filters="Settings",SkipList="Settings",Voters="Settings",SwapVoter="Settings",Readiness="Settings",Profiles="Settings"})[tab] or tab
    for key,b in pairs(tabs) do
        local on=key==view
        b.oxSelected=on
        W.tint(b,on and c.selected or c.charcoal)
        W.text(b.txt,W.ink(on and c.pearl or c.quiet,L[key]))
        b.underline:SetShown(on)
    end
    Rail.unread=not not unread
    tabs.Loot.dot:SetShown(Rail.unread)
    Rail.paused=Rail.reviewPending()
    tabs.Settings.dot:SetShown(Rail.paused)
    updateTips()
    if Rail.units~=A.units or Rail.me~=A.me then
        Rail.units,Rail.me=A.units,A.me
        local names={}
        for name in pairs(A.units) do names[#names+1]=name end
        table.sort(names,function(a,b)
            -- Pin the two hosts. Assistant changes should never reorder the group.
            local function order(n) return n==A.leader and 1 or n==A.controller and 2 or 3 end
            return order(a)<order(b) or (order(a)==order(b) and a<b)
        end)
        W.text(Rail.heading,W.ink(c.dim,L["Group"].."    "..#names))
        for i,t in ipairs(Rail.members) do
            local n=names[i]
            local class=n and W.class(n)
            W.text(t,n and (W.icon(A.classArt[class] or "circle-user-round",15).."  "..W.ink(W.classColors[class] or c.pearl,n)) or "")
        end
        W.text(Rail.extra,#names>6 and W.ink(c.dim,L("+ {1} more",(#names-6))) or "")
        local class=W.class(A.me)
        W.text(Rail.identity,W.icon(A.classArt[class] or "circle-user-round",19).."  "..W.ink(W.classColors[class] or c.pearl,A.me or ""))
        -- Group rank and permission to vote can differ under the host's rules.
        local role=A.demo and L["Practice"] or A.host() and A.master and L["Master looter"]
            or A.me and A.me==A.leader and L["Raid leader"] or A.officers[A.me] and L["Assistant"] or L["Raider"]
        W.text(Rail.mode,W.ink(c.dim,role))
    end
end
