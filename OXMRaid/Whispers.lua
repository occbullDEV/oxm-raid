local _,A=...
local N=A.N
local L=A.L
local UnitGUID,UnitIsConnected=A.safe.UnitGUID,A.safe.UnitIsConnected
local W=A.W
local c=W.c
local Chat={}
A.whispers=Chat

-- An invitation belongs to one open decision. Its number separates copies
-- and re-openings. Membership and identity come from the game, never the text.
local function available(r)
    return r and r==A.active and not A.demo and not A.pending and not r.call and
        r.host==A.me and IsInGroup() and A.liveHost() and
        (r.source~="Group" or A.group.match(r))
end

local answers={MS="MS",OS="OS",BIS="BIS",PASS=N"Pass"}
-- Players without the addon can ask for their own list. Only the master looter
-- answers, only group members the game has identified, and only after switching
-- it on in Settings.
local perPlayer,window,perWindow=20,10,4
local askedAt,sentAt={},{}
local function room(list)
    local text,left="",#list
    for _,row in ipairs(list) do
        local add=(text=="" and "" or ", ")..A.itemName(row.id)..(row.count>1 and " x"..row.count or "")
        if #text+#add>150 then break end
        text,left=text..add,left-1
    end
    return left>0 and L.chat("{1} and {2} more",text,left) or text
end
local function own(name)
    local reserves,wishes=A.personal.ownRows(name)
    if not reserves then return {L.chat("OXM: The loot list is not ready yet. Try again later.")} end
    if #reserves+#wishes==0 then return {L.chat("OXM: You have no reserves or wishes on this list.")} end
    local lines={}
    if #reserves>0 then lines[1]=L.chat("OXM: Your reserves: {1}",room(reserves)) end
    if #wishes>0 then lines[#lines+1]=L.chat("OXM: Your wishes: {1}",room(wishes)) end
    return lines
end
local function help()
    local text=L.chat("OXM: !sr shows your own reserves and wishes.")
    if A.db.inviteWord then text=text.." "..L.chat("{1} gets you an invite if you are on the roster.",A.db.inviteWord) end
    local r=A.active
    if r and r.invite and available(r) then text=text.." "..L.chat("OXM {1} MS (or OS, BIS, PASS) answers for the current item.",r.invite) end
    return {text}
end
function Chat.command(text,author,guid)
    local word=text:lower():match("^%s*!(%a+)%s*$")
    if word~="sr" and word~="help" then return false end
    if not A.db.whisperAnswers or A.demo or not IsInGroup() or not A.liveHost() then return true end
    local n=A.resolve(author)
    local u=n and A.units[n]
    if not u or n==A.me or UnitGUID(u)~=guid then return true end
    local send=C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    if type(send)~="function" or C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return true end
    -- Silence is the answer to a flood. Nothing is queued for later.
    local now=GetTime()
    while sentAt[1] and now-sentAt[1]>=window do table.remove(sentAt,1) end
    if #sentAt>=perWindow or askedAt[guid] and now-askedAt[guid]<perPlayer then return true end
    askedAt[guid],sentAt[#sentAt+1]=now,now
    for _,line in ipairs(word=="sr" and own(n) or help()) do pcall(send,line,"WHISPER",nil,author) end
    return true
end
function Chat.receive(text,author,...)
    local guid=select(10,...)
    if issecretvalue and (issecretvalue(text) or issecretvalue(author) or issecretvalue(guid)) then return end
    if type(text)~="string" or #text>48 or type(author)~="string" or #author>100
        or type(guid)~="string" or guid=="" then return end
    if A.invites.whisper(text,author) or Chat.command(text,author,guid) then return end
    local r=A.active
    if not r or not r.invite then return end
    local code,word=text:match("^%s*[Oo][Xx][Mm]%s+(%d+)%s+(%a+)%s*$")
    if code~=r.invite then return end
    local reply=answers[word:upper()]
    if not reply then return end
    local n=A.resolve(author)
    local u=n and A.units[n]
    if not u or n==A.me or UnitGUID(u)~=guid or (_G.UnitIsConnected and not UnitIsConnected(u)) then return end
    if r.replies[n] and (not r.fromChat or r.fromChat[n]~=guid or r.replies[n]==reply) then return end
    if available(r) then A.action(n,r.id,"reply",reply,nil,guid) end
end

local box,opened
function Chat.visible() return opened~=nil end
function Chat.rollVisible() return opened~=nil and opened.clock~=nil end
function Chat.close()
    if not opened then return end
    opened=nil
    box.edit.oxRollCopy=nil
    box.edit:ClearFocus()
    box.edit:SetText("")
    box:Hide()
end

local function itemLabel(r)
    local where=A.drop.slot and L.chat("slot {1}",A.drop.slot) or r.source=="Bag" and L.chat("bag") or L.chat("group roll")
    local title=#r.title<=80 and (A.clean(r.title,80).." ") or ""
    return title.."(#"..r.item..", "..where..")"
end
local function invitation(r)
    return itemLabel(r).." - "..L.chat("No addon? Whisper me OXM {1} MS (or OS, BIS, PASS). Your response is public to the group.",r.invite)..(r.source=="Group" and " "..L.chat("Roll separately in game.") or "")
end
local function instructions(r)
    -- Picks and reserves share the same public wording. A retry without
    -- scores also changes the command, but only a tie sets finalists.
    local audience=L.chat(r.finalists and "Tied leaders only" or r.rollScope=="main" and "MS or BIS only" or
        r.rollScope=="slot" and "Slot candidates only" or r.rollScope and "Selected players only" or "Everyone")
    return "OXM - "..itemLabel(r).." - "..L.chat("{1}. Type {2} now. First valid roll counts.",audience,A.rollCommand(r))
end
local function current(view)
    if not view then return false end
    local r=view.round
    if not available(r) or r.id~=view.id or not A.drop or A.drop~=view.drop then return false end
    if not view.clock then return r.invite==view.invite end
    return r.source~="Group" and r.rolling and r.rollClock==view.clock and r.rollNo==view.number and
        GetTime()<view.clock.deadline
end
local function selectText()
    if not current(opened) or not opened.text then Chat.close() return end
    box.edit:SetText(opened.text)
    box.edit:SetFocus()
    box.edit:HighlightText()
end
local function prepare(view,title)
    local r=view.round
    opened=view
    box.oxDialog=title
    W.text(box.heading,title)
    W.text(box.item,W.ink(W.itemColor(r.item,r.quality),r.title))
    box.edit.oxRollCopy=view.clock and true or nil
    box.code:SetShown(view.text~=nil)
    box.edit:SetShown(view.text~=nil)
    box.copy:SetShown(view.text~=nil)
    box.off:SetShown(view.text==nil)
end
local copyHint=N"Copy this line and paste it into group chat. Nothing is sent here."
local function openRoll(view)
    if not current(view) then return end
    view.text=instructions(view.round)
    prepare(view,L["Roll instructions"])
    box.toggle:Hide()
    W.text(box.hint,L[copyHint])
    W.text(box.detail,L["Players can use the command in chat without OXM."])
    box:Show()
    selectText()
    -- Keep the selected text stable. A reopened dialog gets its own timer.
    local function tick()
        if opened~=view then return end
        if not current(view) then Chat.close() return end
        local remaining=view.clock.deadline-GetTime()
        local left=math.ceil(remaining)
        W.text(box.scope,W.ink(left<10 and c.red or c.amber,L("{1}s left in this roll",left)))
        C_Timer.After(math.max(.05,remaining-left+1),tick)
    end
    tick()
end
local function open(r)
    if not available(r) or not A.drop then return end
    local enabled=r.invite
    local view={round=r,id=r.id,drop=A.drop,invite=enabled,text=enabled and invitation(r)}
    prepare(view,L["Whisper replies"])
    W.text(box.hint,enabled and L[copyHint] or
        L["Let players without OXM respond to this copy by whispering you."])
    W.text(box.detail,enabled and L["The group sees the response. Only you see the whisper."] or
        L["Only MS, OS, BIS and Pass with this copy’s code are accepted."])
    W.text(box.scope,enabled and L["A new copy needs a new code. Addon replies take precedence."] or
        L["Responses are public to the group. Voting rights stay the same."])
    box.toggle.oxAction="invite/"..r.id.."/"..(enabled or "start")
    W.bind(box.toggle,enabled and L["Stop replies"] or L["Enable replies"],function()
        if opened~=view then return end
        if not current(view) then Chat.close() return end
        if enabled then
            r.invite=nil
            Chat.close()
            A.refresh()
            A.notice(L["Whisper replies stopped. Existing responses are kept."])
        else
            -- The serial survives ordinary reloads. Add a time suffix in
            -- case SavedVariables had to be restored from an older copy.
            A.db.serial=A.db.serial+1
            r.invite=("%d%03d"):format(A.db.serial,GetServerTime()%1000)
            A.refresh()
            open(r)
        end
    end,enabled and c.raised or c.active)
    box:Show()
    if enabled then selectText() end
end
local function create(shell,scale)
    box=CreateFrame("Frame",nil,shell)
    box:Hide()
    box:SetFrameLevel(shell:GetFrameLevel()+22)
    box.oxLayer=30
    if box.SetScale then box:SetScale(scale) end
    W.position(box,0,0,1032,612)
    box:EnableMouse(true)
    W.rect(box,0,0,1032,612,"05070a",.78)
    W.rect(box,221,154,590,304,c.panel)
    W.rect(box,221,154,590,2,c.amber)
    box.heading=W.label(box,246,173,210,32,20)
    box.item=W.label(box,460,173,325,32,15,"RIGHT")
    box.hint=W.label(box,246,212,540,26,15)
    box.code=W.rect(box,246,249,540,78,c.charcoal)
    box.off=W.label(box,246,249,540,78,16,"CENTER")
    W.text(box.off,W.ink(c.amber,L["Off for this copy"]))
    box.edit=CreateFrame("EditBox",nil,box)
    local e=box.edit
    e.oxInvite=true
    e:SetMultiLine(true)
    e:SetAutoFocus(false)
    e:SetFontObject(ChatFontNormal)
    W.position(e,258,254,516,68)
    e:SetScript("OnEscapePressed",Chat.close)
    e:SetScript("OnTextChanged",function(_,user)
        if user and opened then selectText() end
    end)
    box.detail=W.label(box,246,337,540,24,14)
    box.scope=W.label(box,246,360,540,24,14)
    box.copy=W.button(box,246,403,125,32,L["Select text"],selectText)
    box.toggle=W.button(box,515,403,150,32,"")
    W.button(box,675,403,111,32,L["Back"],Chat.close)
end
function Chat.bind(f,shell,scale,r)
    if not available(r) or not A.drop then return end
    local id=r.id
    local button=f.invite
    button.oxAction="Loot/whispers/"..id
    W.bind(button,r.invite and L["Whispers on"] or L["Whisper replies"],function()
        if not button.bound or r.id~=id then return end
        if not box then create(shell,scale) end
        open(r)
    end,r.invite and c.forest or c.raised,L["Collect public responses from players without OXM."])
    if r.source=="Group" or not r.rolling or not r.rollNo or not r.rollClock or GetTime()>=r.rollClock.deadline then return end
    local clock,number,drop=r.rollClock,r.rollNo,A.drop
    f.rollSetup.oxAction="Loot/copyRoll/"..id.."/"..number
    W.bind(f.rollSetup,L["Copy roll"],function()
        if not f.rollSetup.bound then return end
        if not box then create(shell,scale) end
        openRoll({round=r,id=id,drop=drop,clock=clock,number=number})
    end,c.raised,L["Copy roll instructions for players without OXM."])
end
function Chat.refresh(f)
    if not f.invite.bound then f.invite:Hide() Chat.close()
    elseif opened and not current(opened) then Chat.close() end
    if not f.focusMode and not f.toolbar and not f.jump.bound then
        W.position(f.title,22,47,f.invite.bound and 398 or 550,34)
    end
end
