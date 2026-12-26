local _,A=...
local N=A.N
local L=A.L
-- A small card for raiders: what dropped, what you wear, your answer.
-- It only shows and sends. Every answer runs through the same function as
-- the button in the main window: A.respond, A.sheets or A.roll.
local W=A.W
local c,ink=W.c,W.ink
local Card={}
A.lootCard=Card
local width,pad,top=440,16,40
local maxFull,maxRows=4,8
local resultSeconds,sendSeconds=6,30
local frame
local rows,entries,byKey={},{},{}
local quietUntil,ticking,combatNote=0,false,nil
local words={MS=N"Main spec",OS=N"Off spec",BIS=N"Best in slot",Pass=N"Pass",[1]=N"Need",[2]=N"Greed",[3]=N"Disenchant",[0]=N"Pass"}
local codes={MS=1,OS=2,BIS=3,Pass=4}

-- Values from the game can be secret in a fight. Such a value may not be
-- compared or joined, so treat it as unknown.
local secret=A.safe.secret
local function inCombat() return InCombatLockdown and InCombatLockdown() or false end
local function mainOpen() return OXMRaidWindow~=nil and OXMRaidWindow:IsShown() end
local function shown() return frame~=nil and frame:IsShown() end
function Card.enabled() return A.db~=nil and A.db.lootCard~=false end
local function usable() return UIParent~=nil and Card.enabled() end

-- Your own priority for one item. Only your import, or the copy of your own
-- list the master looter sent you.
local lanes={L=1,M=2,O=3,S=4}
function Card.wish(item)
    item=tonumber(item)
    if not item or not A.db or A.demo then return end
    local list={}
    local function add(source)
        for _,row in ipairs(source or {}) do if row.id==item then list[#list+1]=row end end
    end
    if A.db.loot and not A.db.loot.splitChanged then add(A.personal.localRows()) end
    if #list==0 and A.personal.view then add(A.personal.view.rows) end
    if #list==0 then return end
    table.sort(list,function(a,b)
        if a.lane~=b.lane then return lanes[a.lane]<lanes[b.lane] end
        return a.tier<b.tier
    end)
    local parts={}
    for _,row in ipairs(list) do
        parts[#parts+1]=row.lane=="L" and L["Council pick"] or row.lane=="S" and L(row.count>1 and "Reserved x{1}" or "Reserved",row.count)
            or L(row.lane=="O" and "#{1} off spec" or "#{1} main spec",row.tier)
    end
    return table.concat(parts,", ")
end
-- The one or two items you wear in that slot. nil when the game does not say.
local function worn(item)
    local ok,text=pcall(A.equipped,item)
    if not ok or secret(text) then return end
    local x,y=A.parseGear(text)
    if not x then return end
    local list={}
    for _,id in ipairs({x,y}) do if id>0 then list[#list+1]=id end end
    return list
end
local function rollFlags(d)
    if not GetLootRollItemInfo then return true,true,false end
    local ok,need,greed,shard=pcall(function() return select(6,GetLootRollItemInfo(d.roll)) end)
    if not ok then return true,true,false end
    -- An unknown flag stays clickable. A.roll and the game check again.
    return secret(need) or not not need,secret(greed) or not not greed,not secret(shard) and not not shard
end

-- What is open right now, keyed so an item keeps its place on the card.
local function collect()
    local live,list={},{}
    if A.demo or not A.db then return live,list end
    local function add(key,e)
        e.key=key
        live[key]=e
        list[#list+1]=e
    end
    local r=A.active
    local group=r and r.source=="Group" and A.group.match(r)
    local asking
    if r and not r.call then
        local mine,note=r.replies[A.me],r.notes and r.notes[A.me]
        local checks=r.host==A.me and A.db or r.awardChecks
        local council=A.councilTime(r)
        local e={kind="round",round=r,id=r.id,item=r.item,title=r.title,quality=r.quality,hard=r.hard,answer=mine,sure=mine~=nil,note=note or "",
            source=r.boss and r.boss~="" and r.boss or r.source=="Group" and L["Group roll"] or L["Loot council"],
            needsNote=checks and checks.requireMSNote}
        if r.rolling and r.rollClock then
            e.deadline,e.span=r.rollClock.deadline,r.rollSeconds or 30
            e.canRoll=A.rollAllowed(r,A.me) and not r.scores[A.me] and not A.rollSent(r)
        elseif council then
            -- Server time has whole seconds only. Keep the first reading so the bar runs evenly.
            local old=byKey["round/"..(r.viewId or r.id)]
            e.stop,e.span=r.councilEnd,r.councilSeconds
            e.deadline=old and old.stop==e.stop and old.deadline or GetTime()+r.councilEnd-GetServerTime()
        end
        add("round/"..(r.viewId or r.id),e)
        asking=e
    end
    for _,d in pairs(A.rolls) do
        -- The council asks first. Your own roll follows once you answered.
        local held=asking and group==d and not asking.answer and not (byKey[asking.key] and byKey[asking.key].sent)
        if not held and d.deadline and d.deadline>GetTime() then
            add("roll/"..d.id,{kind="roll",drop=d,item=d.item,title=d.title,quality=d.quality,deadline=d.deadline,
                source=group==d and r.call and (r.call==A.me and L["Council pick: you"] or L("Council pick: {1}",r.call))
                    or d.boss and d.boss~="" and d.boss or N"Group roll"})
        end
    end
    local s=A.sheets.current()
    if s and A.sheets.live(s.rev) then
        for i,row in ipairs(s.rows) do
            if not row.blocked then
                -- Only an answer that left this client counts. A choice made
                -- on the reply page is still a draft.
                local sentTo=s.submission or s.restored and s.confirmed
                local code=codes[row.choice] and 48+codes[row.choice]
                local sent=code and sentTo and sentTo:byte(i)==code
                add("sheet/"..s.rev.."/"..i,{kind="sheet",sheet=s,index=i,item=row.item,title=A.itemName(row.item),quality=row.quality,
                    source=s.bags and L["Up next"] or L("Up next, slot {1}",row.slot),answer=sent and row.choice or nil,draft=row.choice,
                    sure=sent and s.confirmed and s.confirmed:byte(i)==code,failed=sent and s.state=="Retry",note=row.note or ""})
            end
        end
    end
    table.sort(list,function(a,b)
        if a.kind~=b.kind then return a.kind=="round" or a.kind=="roll" and b.kind=="sheet" end
        if a.kind=="roll" then return a.drop.roll<b.drop.roll end
        return (a.index or 0)<(b.index or 0)
    end)
    return live,list
end

-- Who got it, from loot chat or the award list the host shares.
local seen={}
local function findWinner(e)
    local r=e.round
    local feed=A.raidAwards and A.raidAwards.rows
    local last=feed and feed[#feed]
    if e.kind~="roll" and last and last.item==e.item and math.abs(GetServerTime()-last.at)<20 then return last.player end
    local got=seen[e.item]
    -- Loot sent to the host can still be for somebody else.
    if got and GetTime()-got.at<20 and not (r and got.player==r.host) then return got.player end
end
local function finish(e,player)
    if not e.ended then e.ended=GetTime()+resultSeconds end
    if player and not e.winner then e.winner,e.ended=player,GetTime()+resultSeconds end
    e.open,e.noting=nil,nil
end
local function chatPattern(format)
    if type(format)~="string" then return end
    return "^"..A.safe.grammar(format):gsub("%%%d?%$?s","\1"):gsub("(%W)","%%%1"):gsub("%%\1","(.-)").."$"
end
function Card.receipt(message)
    if #entries==0 or secret(message) or type(message)~="string" then return end
    message=A.safe.grammar(message)
    local self=chatPattern(LOOT_ITEM_SELF)
    local player,link=nil,self and message:match(self)
    if link then player=A.me
    else
        local other=chatPattern(LOOT_ITEM)
        if other then player,link=message:match(other) end
        if player and player:find("|Hitem:",1,true) then player,link=link,player end
        player=player and A.safe.named(player:match("|Hplayer:([^:|]+)") or player)
    end
    local item=link and tonumber(link:match("|Hitem:(%d+)"))
    if not player or not item then return end
    seen[item]={player=player,at=GetTime()}
    for _,e in ipairs(entries) do
        if e.item==item and not e.winner and (e.ended or e.kind=="roll" and e.answer) then
            local name=findWinner(e)
            if name then finish(e,name) break end
        end
    end
    Card.update()
end

local function drop(i) byKey[entries[i].key]=nil table.remove(entries,i) end
local function sync()
    local live,list=collect()
    local now=GetTime()
    for i=#entries,1,-1 do
        local e=entries[i]
        local fresh=live[e.key]
        if fresh then
            fresh.draftNote,fresh.noting,fresh.focus,fresh.open,fresh.seen,fresh.hidden=e.draftNote,e.noting,e.focus,e.open,e.seen,e.hidden
            fresh.sent,fresh.sentAt,fresh.gear,fresh.wish=e.sent,e.sentAt,e.gear,Card.wish(e.item)
            fresh.written,fresh.writtenAt=e.written,e.writtenAt
            if fresh.kind=="roll" then fresh.span=e.span end
            if fresh.sent and (fresh.answer==fresh.sent or fresh.id~=e.id or now-fresh.sentAt>sendSeconds) then fresh.sent=nil end
            -- A note needs a moment to come back from the host.
            if fresh.written and fresh.note~=fresh.written and now-fresh.writtenAt<sendSeconds then fresh.note=fresh.written end
            fresh.missing=fresh.needsNote and (fresh.sent or fresh.answer)=="MS" and fresh.note==""
            if fresh.missing and not e.missing then fresh.noting=true end
            entries[i],byKey[e.key]=fresh,fresh
        elseif e.kind=="roll" and e.answer and not e.ended and e.deadline>now then -- Rolled. The game decides.
        elseif not e.ended then
            if e.seen and shown() and (e.kind~="roll" or e.answer) then finish(e,findWinner(e))
            else drop(i) end
        elseif e.ended<=now then drop(i)
        elseif not e.winner then
            local player=findWinner(e)
            if player then finish(e,player) end
        end
    end
    for _,e in ipairs(list) do
        if not byKey[e.key] then
            e.gear,e.wish=worn(e.item),Card.wish(e.item)
            if e.kind=="roll" then e.span=math.max(1,e.deadline-now) end
            -- The open vote has a timer, so it goes on top. A click meant for
            -- the item that was there a moment ago must not count.
            local place=e.kind=="round" and 1 or #entries+1
            if place<=#entries then quietUntil=now+.5 end
            -- A sheet copy that goes to the vote keeps its place.
            for i,old in ipairs(entries) do
                if e.kind=="round" and old.kind=="sheet" and old.ended and old.item==e.item then
                    e.seen,e.hidden=old.seen,old.hidden
                    drop(i)
                    place=i
                    break
                end
            end
            table.insert(entries,place,e)
            byKey[e.key]=e
        end
    end
end
local function answered(e) return e.answer or e.sent end
local function asks(e) return not e.ended and (not answered(e) or e.canRoll or false) end
function Card.waiting()
    local n=0
    for _,e in ipairs(entries) do if asks(e) then n=n+1 end end
    return n
end

local function refuse(message)
    if not A.toast(message,{color=c.red}) then A.notice(message) end
end
local function saveNote(e,text)
    text=text or e.draftNote or ""
    if text==e.note then e.draftNote,e.noting=nil,nil return true end
    if #text>96 or text:find("|",1,true) then refuse(L["Keep the note under 96 letters, without the | sign."]) return false end
    if e.kind=="round" then
        if not A.respond("note",text) then return false end
        e=byKey[e.key] or e
        e.written,e.writtenAt=text,GetTime()
    else
        local choice=e.sheet.rows[e.index].choice
        -- No answer yet: keep it and send both together.
        if not choice or choice=="Pass" then e.draftNote,e.noting=text,nil return true end
        local ok,why=A.sheets.setNote(e.sheet,e.index,text,choice,e.note)
        if ok then ok,why=A.sheets.submit(e.sheet) end
        if not ok then refuse(why) return false end
        e=byKey[e.key] or e
    end
    e.draftNote,e.noting=nil,nil
    return true
end
local function answer(e,value)
    if GetTime()<quietUntil or byKey[e.key]~=e or e.ended then return end
    local ok,why
    if answered(e)==value and not e.failed then ok=true
    elseif e.kind=="round" then
        local now=A.active
        if not now or (now.viewId or now.id)~=(e.round.viewId or e.round.id) then Card.update() return end
        ok=A.respond("reply",value)
        -- Sending can already have refreshed the card.
        e=byKey[e.key] or e
        if ok then e.sent,e.sentAt=value,GetTime() else why=L["Not sent. Check the master looter is online."] end
    elseif e.kind=="sheet" then
        ok=true
        local row=e.sheet.rows[e.index]
        local note=e.draftNote or e.note
        if row.choice~=value then ok,why=A.sheets.choose(e.sheet,e.index,value) end
        if ok and value~="Pass" and note~=(row.note or "") then
            ok,why=A.sheets.setNote(e.sheet,e.index,note,value,row.note or "")
            if not ok then refuse(why) ok=true end
        end
        if ok then
            ok,why=A.sheets.submit(e.sheet)
            e=byKey[e.key] or e
            e.draftNote=nil
        end
    else
        e.answer,e.sure=value,true
        ok,why=A.roll(e.drop,value)
        if not ok then e.answer,e.sure=nil,nil end
    end
    if not ok then if why then refuse(why) end Card.update() return end
    e.open=nil
    if e.kind=="round" and e.draftNote and e.draftNote~=e.note then saveNote(e) end
    e.noting=nil
    -- The next item slides up. A double click must not answer it too.
    quietUntil=GetTime()+.35
    Card.update()
end

local move,savePlace
local function button(parent,x,y,w,h,text)
    local b=W.button(parent,x,y,w,h,text or "",nil,nil,13)
    b.oxCard=true
    return b
end
-- Hover area for an item, with the game's own tooltip.
local function hover(parent,x,y,w,h)
    local b=CreateFrame("Button",nil,parent)
    W.position(b,x,y,w,h)
    -- The item area also moves the card.
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart",function() move() end)
    b:SetScript("OnDragStop",function() savePlace() end)
    b:SetScript("OnEnter",function(self)
        if not GameTooltip or not self.item then return end
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:"..self.item)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave",function(self)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    return b
end
local function icon(item)
    local api=C_Item and C_Item.GetItemIconByID or GetItemIcon
    local file=api and api(item)
    return not secret(file) and file or nil
end
local function art(parent,x,y,size,border)
    local a={size=size,border=border}
    a.edge=W.rect(parent,x,y,size,size,c.line,nil,-2)
    a.back=W.rect(parent,x+border,y+border,size-2*border,size-2*border,"000000",nil,-1)
    a.art=parent:CreateTexture(nil,"ARTWORK")
    W.position(a.art,x+border,y+border,size-2*border,size-2*border)
    function a.set(item,color)
        W.paint(a.edge,color)
        W.setArt(a.art,icon(item))
    end
    return a
end
local function newRow(i)
    local row=CreateFrame("Frame",nil,frame)
    row.rule=W.rect(row,pad,0,width-2*pad,1,c.line)
    local full=CreateFrame("Frame",nil,row)
    row.full=full
    full.wash=W.skin(full,1,0,width-2,72,"fade-right",c.line,.16,-3)
    full.art=art(full,pad,8,56,1)
    full.hover=hover(full,pad,8,width-2*pad,44)
    full.name=W.label(full,84,8,width-84-pad,24,16)
    full.source=W.label(full,84,32,width-84-pad,20,13)
    full.wornLabel=W.label(full,84,56,68,24,13)
    full.worn={}
    for j=1,2 do
        local g=hover(full,152,56+(j-1)*24,width-152-pad,24)
        g.art=art(g,0,2,20,1)
        g.name=W.label(g,28,0,width-152-pad-28,24,13)
        full.worn[j]=g
    end
    full.wishLabel=W.label(full,84,56,68,24,13)
    full.wish=W.label(full,152,56,width-152-pad,24,13)
    full.buttons={}
    for j=1,5 do full.buttons[j]=button(full,pad,0,80,32) end
    local field=CreateFrame("Frame",nil,full)
    full.field=field
    W.position(field,pad,0,width-2*pad,32)
    local edge=W.skin(field,0,0,width-2*pad,32,"fill",c.line,nil,-2)
    W.skin(field,1,1,width-2*pad-2,30,"fill",c.plate,nil,-1)
    local box=CreateFrame("EditBox",nil,field)
    full.box=box
    box.oxSearch="note"
    W.position(box,0,0,width-2*pad,32)
    box.edge=edge
    box.hint=W.label(field,10,0,width-2*pad-20,32,13,"LEFT","body")
    W.text(box.hint,ink(c.dim,L["Short note for the council, Enter saves"]))
    W.typeface(box,13,"body")
    box:SetTextInsets(10,10,0,0)
    box:SetAutoFocus(false)
    box:SetMaxLetters(96)
    box:SetScript("OnTextChanged",function(self)
        local e=row.entry
        box.hint:SetShown(self:GetText()=="")
        if e and e.noting then e.draftNote=self:GetText() end
    end)
    box:SetScript("OnEnterPressed",function(self)
        self:ClearFocus()
        local e=row.entry
        if e and saveNote(e,self:GetText()) and answered(e) then e.open=nil end
        Card.update()
    end)
    box:SetScript("OnEscapePressed",function(self)
        self:ClearFocus()
        local e=row.entry
        if e then e.draftNote,e.noting=nil,nil end
        Card.update()
    end)
    box:SetScript("OnEditFocusGained",function() W.paint(box.edge,c.focus) end)
    box:SetScript("OnEditFocusLost",function() W.paint(box.edge,c.line) end)
    local line=CreateFrame("Frame",nil,row)
    row.line=line
    W.position(line,0,0,width,36)
    line.art=art(line,pad,6,24,1)
    line.hover=hover(line,pad,0,200,36)
    line.name=W.label(line,48,0,184,36,13,"LEFT","title")
    line.answer=W.label(line,240,0,112,36,13,"RIGHT","title")
    line.change=button(line,width-pad-64,6,64,24)
    rows[i]=row
    return row
end

local function setText(label,text,shownNow)
    label:SetShown(shownNow)
    if shownNow then W.text(label,text) end
end
local councilButtons={{"MS",88},{"OS",80},{"BIS",96},{N"Pass",64},{"note",48}}
local function paintButtons(full,e,y)
    local current=answered(e) or e.draft
    local list={}
    if e.kind=="roll" then
        local need,greed,shard=rollFlags(e.drop)
        list={{1,0,need,L["You can't roll need on this item."]},{2,0,greed,L["You can't roll greed on this item."]}}
        if shard then list[3]={3,0,true} end
        list[#list+1]={0,0,true}
        local w=math.floor((width-2*pad-8*(#list-1))/#list)
        for _,v in ipairs(list) do v[2]=w end
        list[#list][2]=width-2*pad-(w+8)*(#list-1)
    else
        for i,v in ipairs(councilButtons) do list[i]={v[1],v[2],true} end
    end
    local x=pad
    for i,b in ipairs(full.buttons) do
        local v=list[i]
        if not v then b:Hide()
        else
            local value=v[1]
            W.resize(b,x,y,v[2],32)
            b.oxAction="card/"..e.key.."/"..value
            if value=="note" then
                local text=e.draftNote or e.note
                W.bind(b,text~="" and ink(c.mint,L["Note"]) or L["Note"],function()
                    e.noting=not e.noting or nil
                    e.focus=e.noting
                    Card.update()
                end,c.raised,text~="" and text or L["Add a short note for the council."])
            else
                W.bind(b,v[3] and L[words[value]] or ink(c.dim,L[words[value]]),v[3] and function() answer(e,value) end or nil,
                    current==value and c.forest or c.raised,not v[3] and v[4] or nil)
            end
            x=x+v[2]+8
        end
    end
    if A.locale.active~="enUS" then W.share(full.buttons,#list,pad,y,width-2*pad,32) end
end
local function paintFull(row,e)
    local full=row.full
    local color=W.itemColor(e.item,e.quality)
    full.art.set(e.item,color)
    full.hover.item=e.item
    W.paint(full.wash,color,.16)
    W.text(full.name,ink(color,e.title))
    W.text(full.source,e.missing and ink(c.amber,L["Main spec needs a short note"])
        or ink(c.quiet,e.source)..(e.hard and ink(c.dim,"  /  ")..ink(c.red,L["Hard reserve"]) or ""))
    local y,gear=56,e.gear
    setText(full.wornLabel,ink(c.dim,L["You wear"]),gear~=nil)
    for j,g in ipairs(full.worn) do
        local id=gear and gear[j]
        local empty=gear and #gear==0 and j==1
        g:SetShown(id~=nil or empty or false)
        if id then
            g.item=id
            local own=W.itemColor(id)
            g.art.set(id,own)
            W.text(g.name,ink(own,A.itemName(id)))
        elseif empty then g.item=nil W.text(g.name,ink(c.dim,L["Nothing in this slot"])) end
        for _,part in ipairs({"edge","back","art"}) do g.art[part]:SetShown(id~=nil) end
        W.position(g.name,id and 28 or 0,0,width-152-pad-(id and 28 or 0),24)
        if id or empty then y=y+24 end
    end
    setText(full.wishLabel,ink(c.dim,L["Your wish"]),e.wish~=nil)
    setText(full.wish,e.wish and ink(c.pearl,e.wish),e.wish~=nil)
    if e.wish then
        W.position(full.wishLabel,84,y,68,24)
        W.position(full.wish,152,y,width-152-pad,24)
        y=y+24
    end
    -- The colour band ends below the text, never through a line of it.
    y=math.max(64,y)+8
    W.position(full.wash,1,0,width-2,y)
    y=y+8
    paintButtons(full,e,y)
    y=y+32
    local box=full.box
    full.field:SetShown(e.noting==true)
    if e.noting then
        y=y+8
        W.position(full.field,pad,y,width-2*pad,32)
        if box.oxKey~=e.key then
            box.oxKey=e.key
            box:SetText(e.draftNote or e.note)
        end
        box.hint:SetShown(box:GetText()=="")
        -- Only after a click on Note. The card itself never takes the keyboard.
        if e.focus then e.focus=nil box:SetFocus() end
        y=y+32
    elseif box.oxKey then box.oxKey=nil box:ClearFocus() end
    return y+16
end
local function paintLine(row,e)
    local line=row.line
    local color=W.itemColor(e.item,e.quality)
    line.art.set(e.item,color)
    line.hover.item=e.item
    W.text(line.name,ink(color,e.title))
    if row.full.box.oxKey then row.full.box.oxKey=nil row.full.box:ClearFocus() end
    local text,right=nil,width-pad-64-8
    line.change:Hide()
    if e.ended then
        right=width-pad
        local class=W.class(e.winner)
        text=e.winner and (e.winner==A.me and ink(c.mint,L["Goes to you"])
            or ink(c.quiet,L["Goes to"].." ")..ink(W.classColors[class] or c.pearl,e.winner)) or ink(c.quiet,L["Closed"])
    else
        local value=answered(e)
        local sure=e.sure and not e.sent
        text=e.failed and ink(c.red,L["Not sent"]) or ink((value=="Pass" or value==0) and c.quiet or sure and c.mint or c.pearl,
            (value=="Pass" or value==0) and L["Passed"] or L[words[value]])
        local b=line.change
        b.oxAction="card/"..e.key.."/change"
        if e.canRoll then
            W.bind(b,L["Roll"],function() if GetTime()>=quietUntil then A.tieRoll(e.round.rollClock) Card.update() end end,c.raised,L("The master looter opened a roll. {1}",A.rollCommand(e.round)))
        elseif e.failed then
            W.bind(b,L["Retry"],function() A.sheets.submit(e.sheet) Card.update() end,c.raised,L["No reply from the master looter. Send your answers again."])
        elseif e.kind~="roll" then
            W.bind(b,L["Change"],function() if GetTime()>=quietUntil then e.open=true Card.update() end end,c.raised,L["Pick another answer."])
        else right=width-pad end
    end
    local wide=e.ended and 192 or 112
    W.position(line.answer,right-wide,0,wide,36)
    W.position(line.name,48,0,right-wide-8-48,36)
    W.text(line.answer,text)
end

local function screenHeight()
    local h=UIParent and UIParent.GetHeight and UIParent:GetHeight()
    return h and h>0 and h or W.height
end
-- A tall card near the bottom moves up, but remembers where you put it.
local function place(x,y)
    if x then frame.atX,frame.atY=x,y end
    if frame.moving then return end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT",UIParent,"TOPLEFT",frame.atX,-math.max(8,math.min(frame.atY,screenHeight()-8-(frame.oxHeight or 0))))
end
function move()
    frame.moving=true
    frame:StartMoving()
end
function savePlace()
    frame.moving=nil
    frame:StopMovingOrSizing()
    if not frame.GetLeft or not frame:GetLeft() then return end
    local x,y=frame:GetLeft(),(UIParent and UIParent:GetTop() or 0)-frame:GetTop()
    A.db.lootCardAt={x=math.floor(x+.5),y=math.floor(y+.5)}
    place(A.db.lootCardAt.x,A.db.lootCardAt.y)
end
local function build()
    frame=CreateFrame("Frame","OXMRaidLootCard",UIParent)
    frame.oxFloat=true
    frame:SetSize(width,200)
    frame:SetFrameStrata("HIGH")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart",move)
    frame:SetScript("OnDragStop",function() savePlace() end)
    -- We keep the position ourselves, the game's layout file must not.
    if frame.SetUserPlaced then frame:SetUserPlaced(false) end
    local at=A.db.lootCardAt
    local screen=UIParent and UIParent.GetWidth and UIParent:GetWidth()
    if type(at)~="table" or type(at.x)~="number" or type(at.y)~="number" then
        -- Right of the middle, clear of the minimap and the raid warnings.
        at={x=math.floor((screen and screen>0 and screen or W.width)/2)+40,y=160}
    end
    place(at.x,at.y)
    frame.card=W.card(frame,0,0,width,200,c.panel,true)
    frame.title=W.label(frame,pad,8,280,24,13,"LEFT","title")
    frame.time=W.label(frame,width-pad-24-8-64,9,64,24,12,"RIGHT","data")
    frame.close=W.iconButton(frame,width-8-24,8,24,24,"x",12,function() Card.dismiss() end)
    W.tooltip(frame.close,L["Close. Your answers stay."])
    frame.more=button(frame,pad,0,width-2*pad,24)
    frame.track=W.rect(frame,8,0,width-16,2,c.line,nil,-1)
    frame.bar=W.rect(frame,8,0,width-16,2,c.accent)
    frame:Hide()
end
local function paintTime()
    local first
    for _,e in ipairs(entries) do
        if asks(e) and not e.hidden and e.deadline and (not first or e.deadline<first.deadline) then first=e end
    end
    frame.track:SetShown(first~=nil)
    frame.bar:SetShown(first~=nil)
    frame.time:SetShown(first~=nil)
    if not first then return end
    local left=math.max(0,first.deadline-GetTime())
    local h=frame.oxHeight
    W.position(frame.track,8,h-3,width-16,2)
    W.position(frame.bar,8,h-3,math.max(1,(width-16)*math.min(1,left/(first.span or left+1))),2)
    local s=math.ceil(left)
    W.text(frame.time,ink(s<=10 and c.red or c.quiet,("%d:%02d"):format(math.floor(s/60),s%60)))
end
local function tick()
    ticking=false
    if not shown() then return end
    for _,e in ipairs(entries) do
        if e.ended and e.ended<=GetTime() or e.kind=="roll" and e.deadline<=GetTime() or e.sent and GetTime()-e.sentAt>sendSeconds then
            Card.update()
            break
        end
    end
    if not shown() then return end
    paintTime()
    ticking=true
    C_Timer.After(.2,tick)
end
local function headline(list)
    local ask,ended,rolling=0,0,false
    for _,e in ipairs(list) do
        if asks(e) then ask=ask+1 end
        if e.ended then ended=ended+1 end
        if e.kind=="roll" and not e.ended then rolling=true end
    end
    if ask>0 then return ask==1 and L["Do you want this item?"] or L("Do you want these {1} items?",ask) end
    if ended==#list then return L["Loot is done"] end
    return rolling and L["You rolled. Waiting for the others."] or L["Answered. The council decides."]
end
local function paint(list)
    local limit=screenHeight()-80
    local y,used,fullRows,rest,after=top,0,0,0,false
    for _,e in ipairs(list) do
        local full=not e.ended and (not answered(e) or e.open or e.missing) or false
        local fits=used<maxRows and (not full or fullRows<maxFull) and (used==0 or y+(full and 160 or 36)<=limit) and rest==0
        if not fits then rest=rest+1
        else
            used=used+1
            local row=rows[used] or newRow(used)
            row.entry=e
            row.full:SetShown(full)
            row.line:SetShown(not full)
            if full then fullRows=fullRows+1 end
            local h=full and paintFull(row,e) or 36
            if not full then paintLine(row,e) end
            W.position(row,0,y,width,h)
            if full then W.position(row.full,0,0,width,h) end
            row.rule:SetShown(used>1 and (full or after))
            after=full
            row:Show()
            y=y+h
        end
    end
    for i=used+1,#rows do rows[i]:Hide() rows[i].entry=nil end
    local held=0
    for _,e in ipairs(entries) do if asks(e) and not e.seen and not e.hidden then held=held+1 end end
    if rest>0 then
        W.position(frame.more,pad,y+4,width-2*pad,24)
        frame.more.oxAction="card/more"
        W.bind(frame.more,L("+{1} more",rest),function()
            local s=A.sheets.current()
            A.show(s and list[#list].kind=="sheet" and "ReplySheet" or "Loot")
        end,c.raised,L["Open the main window for the rest."])
        y=y+36
    elseif held>0 then
        W.position(frame.more,pad,y+4,width-2*pad,24)
        W.bind(frame.more,ink(c.dim,L("+{1} more after this fight",held)),nil,c.panel)
        y=y+36
    else frame.more:Hide() end
    y=y+(rest+held>0 and 4 or used>0 and rows[used].line:IsShown() and 12 or 0)
    frame.oxHeight=y
    frame:SetSize(width,y)
    place()
    W.moveCard(frame.card,0,0,width,y)
    W.text(frame.title,ink(c.quiet,headline(list)))
    paintTime()
end
-- Bring the card in line with the round. Safe to call at any time.
local updating
function Card.update(force)
    if updating or not A.db then return end
    updating=true
    sync()
    local combat=inCombat()
    if force then for _,e in ipairs(entries) do e.hidden=nil end end
    local wasShown=shown()
    local list,ask,fresh={},0,0
    for _,e in ipairs(entries) do
        if not e.hidden and (e.seen or not combat) then
            list[#list+1]=e
            if asks(e) then ask=ask+1 end
        elseif not e.hidden and asks(e) then fresh=fresh+1 end
    end
    updating=false
    if usable() and not mainOpen() and #list>0 and (wasShown or not combat and (ask>0 or force)) then
        if not frame then build() end
        for _,e in ipairs(list) do e.seen=true end
        if not wasShown then W.fadeIn(frame) end
        frame:Show()
        paint(list)
        if not ticking then ticking=true C_Timer.After(.2,tick) end
    elseif wasShown then frame:Hide() end
    if not combat or fresh==0 then combatNote=nil
    elseif not combatNote and not wasShown and not mainOpen() and usable() then
        combatNote=true
        A.notice(L["Loot needs your answer. The card opens after this fight."])
    end
    if A.minimap then A.minimap.refresh() end
end
function Card.setEnabled(on)
    A.db.lootCard=on and true or false
    Card.update()
end
function Card.dismiss()
    for _,e in ipairs(entries) do e.hidden=true end
    if frame then frame:Hide() end
    Card.update()
end
-- The key binding. Returns false when there is nothing to show.
function Card.open()
    if mainOpen() then A.show("Loot") return true end
    if not usable() then A.show("Loot") return true end
    Card.update(true)
    if shown() then return true end
    if inCombat() then A.notice(L["The loot card opens after this fight."])
    else A.notice(L["No loot needs an answer right now."]) end
    return false
end
-- From A.offerLoot and a new reply sheet. True means the main window stays closed.
function Card.offer()
    if not usable() or A.demo or mainOpen() then return false end
    -- The master looter opened a corpse and needs the queue.
    if A.host() and next(A.drops) then return false end
    Card.update()
    -- Known to the card, even if you answered, closed it or have to wait for
    -- the end of a fight. The full window must not jump in on top.
    return #entries>0
end

-- Follow the round without touching the pages.
local syncChanged,sheetChanged,show=A.syncChanged,A.sheetChanged,A.show
function A.syncChanged(kind,defer)
    syncChanged(kind,defer)
    if kind=="round" or kind=="ledger" then Card.update() elseif A.minimap then A.minimap.refresh() end
end
function A.sheetChanged(incoming)
    -- The card asks by itself, so the chat line is not needed.
    sheetChanged(incoming and not Card.offer())
    Card.update()
end
function A.show(...)
    show(...)
    A.clearToasts()
    Card.update()
end
