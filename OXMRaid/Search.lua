local _,A=...
local L=A.L
local W=A.W
local c=W.c
local Search={}
A.search=Search

-- Search only the names and IDs already in the export or award list.
-- Reading item metadata for thousands of hidden rows stalls the client.
local box,active,setting
local views={}
local function query(raw)
    local text=raw:match("^%s*(.-)%s*$")
    if text=="" then return end
    local id=text:match("^#?(%d+)$") or text:match("item:(%d+)")
    if id then return tonumber(id) end
    if #text>100 then return false end
    return A.key(text)
end
local lower=strlower or string.lower
local function matches(row,key,needle,kind)
    if type(row)~="table" then return false end
    if type(key)=="number" then
        return (row.item or row.id)==key or row.target==key
    end
    if needle and (lower(row.id or "")==needle or lower(row.title or ""):find(needle,1,true)
        or lower(row.boss or ""):find(needle,1,true) or lower(row.instance or ""):find(needle,1,true)) then
        return true
    end
    if kind=="rolls" and key and key~="" then
        for _,w in ipairs(row.rounds) do
            for name in pairs(w.seats) do if A.key(name):find(key,1,true) then return true end end
            for name in pairs(w.scores) do if not w.seats[name] and A.key(name):find(key,1,true) then return true end end
        end
    end
    if kind=="review" and row.reviewAliases and key and key~="" then
        for alias in pairs(row.reviewAliases) do
            if alias:find(key,1,true) then return true end
        end
    end
    local name=row.player or row.name or row.claim and row.claim.name
    return key and key~="" and name and A.key(name):find(key,1,true)
end
local function update(self)
    local v=active
    if not v or setting then return end
    local s=self:GetText()
    if v.text==s then return end
    local key=query(s)
    if key~=v.key or v.kind=="history" or v.kind=="trades" or v.kind=="rolls" then
        if v.key==nil then v.unfiltered=A.offset end
        v.key,v.rows,v.latest=key,nil,nil
        A.offset=key==nil and v.unfiltered or 0
    end
    v.text=s
    A.refresh(v.kind=="trades" and "tradeSearch" or nil)
end
local function clear()
    box.edit:SetText("")
    box.edit:ClearFocus()
end
local function build(f)
    box=CreateFrame("Frame",nil,f)
    W.position(box,184,515,337,29)
    box.border=W.rect(box,0,0,337,29,c.line)
    box.fill=W.rect(box,1,1,335,27,c.charcoal)
    local title=W.label(box,10,0,48,29,12,"LEFT","title")
    W.text(title,W.ink(c.amber,L["Find"]))
    box.hint=W.label(box,53,0,247,29,13)
    local e=CreateFrame("EditBox",nil,box)
    box.edit=e
    W.position(e,51,2,250,25)
    e.oxSearch=true
    e:SetAutoFocus(false)
    e:SetMaxLetters(512)
    e:SetFontObject(ChatFontNormal)
    W.typeface(e,13)
    e:SetScript("OnTextChanged",update)
    e:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    e:SetScript("OnEscapePressed",clear)
    box.clear=W.iconButton(box,306,2,28,25,"x",12,clear)
    W.tooltip(box.clear,L["Clear search"])
end
function Search.reset(kind)
    if kind then views[kind]=nil else views={} end
end
-- Independent scroll positions for each list, including a trip into
-- item details or an export preview. Only Matches opts into filtered exports.
function Search.list(f,kind,source,first,last,scope)
    if not box then build(f) end
    local v=views[kind]
    if not v or v.scope~=scope then
        v={text="",offset=0,scope=scope,kind=kind}
        views[kind]=v
    end
    if active~=v then
        active=v
        local width=337
        W.position(box,184,515,width,29)
        W.position(box.border,0,0,width,29)
        W.position(box.fill,1,1,width-2,27)
        W.position(box.hint,53,0,width-90,29)
        W.position(box.edit,51,2,width-87,25)
        W.position(box.clear,width-31,2,28,25)
        W.text(box.hint,W.ink(c.quiet,kind=="trades" and L["Player, item, loot 2 or bag 0:2"] or kind=="history" and L["Player, item, boss or raid"] or kind=="rolls" and L["Raider, item or boss"] or L["Raider, item ID or link"]))
        A.offset=v.offset
        setting=true
        box.edit:ClearFocus()
        box.edit:SetText(v.text)
        setting=nil
    end
    f.searching=true
    box:Show()
    box.hint:SetShown(v.text=="")
    box.clear:SetShown(v.text~="")
    local rows=source
    first,last=first or 1,last or #source
    if v.key~=nil then
        local live=kind=="raid" or kind=="trades" or kind=="rolls"
        if live or v.source~=source or v.first~=first or v.last~=last or not v.rows then
            local filtered={}
            local needle=(kind=="history" or kind=="trades" or kind=="rolls") and type(v.key)=="string" and lower(v.text:match("^%s*(.-)%s*$"))
            local origin,bag,slot
            if kind=="trades" and needle then
                origin=tonumber(needle:match("^loot%s+(%d+)$"))
                bag,slot=needle:match("^bag%s+(%d+):(%d+)$")
                bag,slot=tonumber(bag),tonumber(slot)
            end
            for i=first,last do
                local row=source[i]
                local match
                if origin then match=row.drop.originSlot==origin
                elseif bag then match=row.location and row.location.bag==bag and row.location.slot==slot
                else match=matches(row,v.key,needle,kind) end
                if match then filtered[#filtered+1]=row end
            end
            rows=filtered
            if not live then v.rows,v.source,v.first,v.last=filtered,source,first,last end
        else
            rows=v.rows
        end
        first,last=1,#rows
    end
    -- Keep the first visible delivery still when new matches arrive above it.
    -- At the top, follow new awards as usual.
    if kind=="raid" then
        if v.latest and A.offset>0 then
            for i=last,first,-1 do
                if rows[i].seq<=v.latest then break end
                A.offset=A.offset+1
            end
        end
        v.latest=rows[last] and rows[last].seq
    elseif kind=="rolls" then
        if v.latest and A.offset>0 then
            for i=last,first,-1 do
                if rows[i]==v.latest then A.offset=A.offset+last-i break end
            end
        end
        v.latest=rows[last]
    elseif kind=="history" then
        if v.latest and A.offset>0 and last>v.lastShown and rows[v.lastShown]==v.latest then
            A.offset=A.offset+last-v.lastShown
        end
        v.latest,v.lastShown=rows[last],last
    end
    return rows,first,last,v.key~=nil
end
function Search.finish(f)
    if not active then return end
    if f.searching then
        active.offset=A.offset
    else
        active=nil
        box.edit:ClearFocus()
        box:Hide()
    end
end
