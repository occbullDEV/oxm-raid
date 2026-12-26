local _,A=...
-- Offsets refer to the leader's original JSON bytes, never a peer's re-encoding.
-- Send only replacement bytes. Every failed match falls back to the snapshot.
local D={minParts=10,chunk=180,maxParts=4}
local maxBytes,maxChanges=4096,64
A.planDelta=D
local function nextEdit(old,new,a,b)
    for _,skip in ipairs({12,32,64,96}) do
        if b+skip+15<=#new then
            local match=old:sub(a,a+160):find(new:sub(b+skip,b+skip+15),1,true)
            if match then return match-1,skip end
        end
    end
    if #old-a<96 and #new-b<96 then return #old-a+1,#new-b+1 end
end
function D.message(base,q)
    local old,new=base.raw,q.raw
    if old==new or math.abs(#old-#new)>maxBytes then return end
    local a,b,changes,size=1,1,{},0
    while a<=#old or b<=#new do
        while a+511<=#old and b+511<=#new and old:sub(a,a+511)==new:sub(b,b+511) do
            a,b=a+512,b+512
        end
        while a<=#old and b<=#new and old:byte(a)==new:byte(b) do a,b=a+1,b+1 end
        if a>#old and b>#new then break end
        local cut,put=nextEdit(old,new,a,b)
        if not cut or #changes>=maxChanges then return end
        local i,j=cut,put
        while i>0 and j>0 and old:byte(a+i-1)==new:byte(b+j-1) do i,j=i-1,j-1 end
        local change=a..","..i..","..j..":"..new:sub(b,b+j-1)
        size=size+#change
        if size>maxBytes then return end
        changes[#changes+1]=change
        a,b=a+cut,b+put
    end
    local patch=table.concat(changes)
    local header=q.rev..":"..base.rev..":"..q.proof..":"..A.zip:Adler32(new)..":"
    if size<=160 and #changes<=16 then
        local msg="delta:"..header..A.zip:EncodeForPrint(patch)
        if #msg+#A.prefix+1<=255 then return msg end
    end
    local data=A.zip:EncodeForPrint(A.zip:CompressZlib(patch,{level=1}))
    local n=math.ceil(#data/D.chunk)
    if n>D.maxParts then return end
    local frames={}
    for i=1,n do
        local msg="edits:"..header..i..":"..n..":"..data:sub((i-1)*D.chunk+1,i*D.chunk)
        if #msg+#A.prefix+1>255 then return end
        frames[i]=msg
    end
    return frames
end

function D.apply(old,encoded,sum,compressed)
    if #encoded>D.chunk*D.maxParts then return end
    local patch=A.zip:DecodeForPrint(encoded)
    if compressed and patch then
        local raw,extra=A.zip:DecompressZlib(patch)
        if extra and extra~=0 then return end
        patch=raw
    end
    if not patch or #patch==0 or #patch>(compressed and maxBytes or 160) then return end
    local chunks,at,cursor,size={},1,1,#old
    while at<=#patch do
        local pos,cut,put,start=patch:match("^(%d+),(%d+),(%d+):()",at)
        if not pos or #chunks>=(compressed and 2*maxChanges or 32) then return end
        pos,cut,put=tonumber(pos),tonumber(cut),tonumber(put)
        if pos<cursor or pos+cut>#old+1 or start+put>#patch+1 or cut+put==0 then return end
        chunks[#chunks+1]=old:sub(cursor,pos-1)
        chunks[#chunks+1]=patch:sub(start,start+put-1)
        cursor,at,size=pos+cut,start+put,size-cut+put
    end
    if size>780000 then return end
    chunks[#chunks+1]=old:sub(cursor)
    local raw=table.concat(chunks)
    if A.zip:Adler32(raw)==sum then return raw end
end
