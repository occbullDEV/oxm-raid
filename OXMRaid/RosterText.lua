local _,A=...
local N=A.N
local L=A.L
-- OXM's two text exports are intentionally separate from opaque OXM codes.
-- Neither file identifies the expansion. Only the current client is used.
local classes={
    WARRIOR=true,PALADIN=true,HUNTER=true,ROGUE=true,PRIEST=true,
    SHAMAN=true,MAGE=true,WARLOCK=true,DRUID=true,
}
local function sizeAllowed(size)
    return size==10 or (A.forever and (size==20 or size==40)) or (not A.forever and size==25)
end
local function payload(size,source)
    return {version=1,type="roster",expansion=A.forever and "CLASSIC_PLUS" or "TBC",
        raidSize=size,sourceName=source,entries={}}
end
local function chars(value)
    local _,n=value:gsub("[^\128-\191]","")
    return n
end
local function namePart(part)
    if not part or part:find("[^A-Za-z\128-\255]") then return false end
    local n=chars(part)
    return n>=2 and n<=12
end
local function checkName(name,allowMissing)
    if namePart(name) then
        if not A.forever then return true end
        return allowMissing,true
    end
    local main,secondary=name:match("^([^ ]+) ([^ ]+)$")
    return A.forever and namePart(main) and namePart(secondary)
end

-- Read one record, including quoted commas, doubled quotes and embedded
-- newlines. Refuse extra columns and never treat a malformed seat as blank.
local function record(text,i,width)
    width=width or 6
    local fields={}
    while #fields<width do
        if text:sub(i,i)=='"' then
            local value={}
            i=i+1
            while true do
                local j=text:find('"',i,true)
                if not j then return end
                value[#value+1]=text:sub(i,j-1)
                i=j+1
                if text:sub(i,i)~='"' then break end
                value[#value+1]='"'
                i=i+1
            end
            fields[#fields+1]=table.concat(value)
        else
            local j=text:find('[,"\n]',i) or #text+1
            fields[#fields+1]=text:sub(i,j-1)
            i=j
        end
        local sep=text:sub(i,i)
        if sep=="\n" or sep=="" then
            if #fields==width then return fields,i+1 end
            return
        end
        if sep~="," then return end
        i=i+1
    end
end
-- The season report includes unpublished rows, hidden effective ranks and
-- officer-only fields. It is never a source of live contest tiers.
local seasonHeader="Character,Class,Group,Admission,Review state,Publication,Revision,Locked at,Rank,Effective rank,Lane,Item ID,Item,Token target ID,Token target,Claim state,Dispute,Evidence,Note,Strikes"
function A.seasonCsv(text)
    assert(#text<=1050000,N"Paste up to 1 MB")
    text=text:gsub("^\239\187\191",""):gsub("\r\n?","\n")
    local header,i=record(text,1,20)
    assert(header and table.concat(header,",")==seasonHeader,N"Use the complete OXM Wishlist CSV with all columns.")
    local rows={}
    local function id(value)
        local n=tonumber(value)
        assert(n and n>=1 and n<=99999999 and n%1==0,N"Invalid Wishlist CSV number.")
        return n
    end
    while i<=#text do
        local t
        t,i=record(text,i,20)
        assert(t and #rows<15000,N"Invalid or oversized Wishlist CSV row.")
        if t[12]~="" then
            local name=A.clean(t[1],100)
            assert(name~="" and (t[11]=="MS" or t[11]=="OS"),N"Missing character, or the wish is neither MS nor OS.")
            rows[#rows+1]={name=name,item=id(t[12]),target=t[14]~="" and id(t[14]) or nil,
                rank=id(t[9]),effective=t[10]~="" and id(t[10]) or nil,lane=t[11],
                state=A.clean(t[16],48),publication=A.clean(t[6],48)}
        else
            assert(t[9]=="" and t[11]=="" and t[16]=="",N"Wish without an item ID.")
        end
    end
    assert(#rows>0,N"No Wishlist entries in this CSV.")
    table.sort(rows,function(a,b)
        if a.item~=b.item then return a.item<b.item end
        if a.name~=b.name then return a.name<b.name end
        return a.rank<b.rank
    end)
    return rows
end
local function csv(text,size)
    if not sizeAllowed(size) then return nil,L["Select the original raid size. The CSV does not mark bench seats."] end
    local header,i=record(text,1)
    if not header or table.concat(header,",")~="Group,Slot,Name,Class,Spec,Realm" then
        return nil,L["Paste the roster CSV with its Group, Slot, Name, Class, Spec, Realm header."]
    end
    local out=payload(size,"OXM roster CSV")
    local seen,capacity,missing={},math.max(40,size+15),0
    while i<=#text do
        local row
        row,i=record(text,i)
        if not row then return nil,L("Invalid six-column roster CSV row {1}.",(#out.entries+2)) end
        if not row[1]:match("^[1-9]%d?$") or not row[2]:match("^[1-5]$") then
            return nil,L["Expected a positive group number and a slot from 1 to 5."]
        end
        local position=(tonumber(row[1])-1)*5+tonumber(row[2])-1
        if position>=capacity then return nil,L("Seat {1} is more than this raid size plus bench.",(position+1)) end
        if seen[position] then return nil,L("Duplicate group and slot at seat {1}.",(position+1)) end
        seen[position]=true
        local name,class,spec,realm=row[3],row[4]:upper(),row[5],row[6]
        local valid,unresolved=checkName(name,true)
        if not valid then return nil,L("Wrong client or invalid character at seat {1}.",(position+1)) end
        if unresolved then missing=missing+1 end
        if not classes[class] then return nil,L("Unsupported class at seat {1}.",(position+1)) end
        spec=spec:gsub("\n"," ")
        if chars(spec)>40 or chars(realm)>50 or spec:find("[%c|]") or realm:find("[%c|]") then
            return nil,L("Invalid spec or realm at seat {1}.",(position+1))
        end
        out.entries[#out.entries+1]={position=position,name=name,class=class,
            spec=spec~="" and spec or nil,realm=realm~="" and realm or nil}
    end
    if #out.entries==0 then return nil,L["No roster rows found."] end
    table.sort(out.entries,function(a,b) return a.position<b.position end)
    if missing>0 then
        out.sourceName="OXM roster CSV (partial)"
        return out,L("{1} missing secondary names. Check the original Forever roster.",missing)
    end
    return out
end
local function mrt(text,size)
    -- Every line is a seat, including an empty FIRST or LAST line. Never
    -- trim, skip blank lines, or infer a raid size from the last occupant.
    local _,newlines=text:gsub("\n","")
    local count=newlines+1
    if not sizeAllowed(count) or (size~=nil and size~=count) then
        return nil,L("MRT has {1} lines. Paste the entire active roster, including empty seats.",count)
    end
    local out=payload(count,"MRT (active names only)")
    local position=0
    for name in (text.."\n"):gmatch("([^\n]*)\n") do
        if name~="" then
            if not checkName(name,false) then
                return nil,L(A.forever and "Line {1} of the MRT roster needs one name with surname." or "Line {1} of the MRT roster needs one character name.",position+1)
            end
            out.entries[#out.entries+1]={position=position,name=name}
        end
        position=position+1
    end
    if #out.entries==0 then return nil,L["MRT contains no named seats."] end
    return out,L["This list has no bench. Compare empty places with oxm.gg."]
end

function A.rosterText(text,format,raidSize)
    if type(text)~="string" or #text==0 or #text>65536 then return nil,L["Paste a roster export up to 64 KiB."] end
    text=text:gsub("^\239\187\191",""):gsub("\r\n","\n"):gsub("\r","\n")
    if format=="CSV" then return csv(text,raidSize) end
    if format=="MRT" then return mrt(text,raidSize) end
    return nil,L["Choose roster CSV or one-column MRT."]
end
