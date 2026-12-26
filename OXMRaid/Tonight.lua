local _,A=...
local N=A.N
local L=A.L
-- The page to open between two pulls: bosses, your job on the next one, loot
-- and whether all of it reaches oxm.gg. It only reads what other modules keep.
local W=A.W
local c,ink=W.c,W.ink
local Night={}
A.tonight=Night
local evening,week=36000,7*86400
local words={MS=N"Main spec",OS=N"Off spec",BIS=N"Best in slot",Bank=N"Guild bank",DE=N"Disenchant"}
local bossLimit,rowHeight,lootTop,height=13,31,220,427
local leftWidth,rightX,rightWidth=404,428,400
local loadedAt

function Night.length(seconds)
    seconds=math.floor(seconds or 0)
    return ("%d:%02d"):format(math.floor(seconds/60),seconds%60)
end
function Night.ago(seconds)
    if seconds<60 then return L["just now"] end
    local n=math.floor(seconds/60)
    if n<60 then return L("{1} {1|minute|minutes} ago",n) end
    n=math.floor(n/60)
    if n<24 then return L("{1} {1|hour|hours} ago",n) end
    return L("{1} {1|day|days} ago",math.floor(n/24))
end

-- Raids and bosses ---------------------------------------------------------
local raidOf,idOf
local function index()
    if raidOf then return end
    raidOf,idOf={},{}
    for id,name in pairs(A.encounters) do
        if not idOf[name] or id<idOf[name] then idOf[name]=id end
    end
    for raid,bosses in pairs(A.raidBosses) do
        for _,b in ipairs(bosses) do raidOf[b[1]]=raid end
    end
end
-- The oxm.gg id of the raid the player stands in, or nil.
local function standing()
    if A.demo then return end
    local name,kind,_,_,_,_,_,id=GetInstanceInfo()
    name,kind,id=A.safe.plain(name),A.safe.plain(kind),A.safe.plain(id)
    if kind~="raid" then return end
    for key,raid in pairs(A.raidList) do if raid.map and raid.map==id then return key,name end end
    for key,raid in pairs(A.raidList) do
        -- Both games have a Hyjal Summit. Only the one of this client counts.
        if raid.name==name and (key:find("^fv_")~=nil)==(A.forever==true) then return key,name end
    end
    return nil,name
end
local function bossPages(plan)
    local list={}
    for i,p in ipairs(plan and plan.pages or {}) do
        if not p.roster and not p.compact and p.title~="" then list[#list+1]={page=i,title=p.title,boss=p.boss,id=p.encounter} end
    end
    return list
end
local function english(name,id)
    return id and (A.encounters[id] or A.encounters[id%50000]) or name
end
-- The website's raid for now, else the next one that is still to come. A raid
-- without a roster is only named here, so its time and place are enough.
local function planned(key,inside)
    local r=A.site.match()
    if r or A.demo then return r end
    local now,best=GetServerTime(),nil
    local running,several
    for _,raid in ipairs(A.site.raids()) do
        if raid.startsAt and now>=raid.startsAt-3600 and now<=raid.startsAt+28800 and (not inside or raid.raidInstance==key) then
            several,running=running~=nil,raid
        end
    end
    if running and not several then return running end
    for _,raid in ipairs(A.site.raids()) do
        if raid.startsAt and raid.startsAt>now and (not best or raid.startsAt<best.startsAt) then best=raid end
    end
    return best,best~=nil
end
-- The boss after this one in the list, without those that are done.
function Night.after(bosses,at,done)
    for step=1,#bosses do
        local b=bosses[(at+step-1)%#bosses+1]
        if not done(b) then return b end
    end
end
function Night.raid()
    index()
    local plan=A.received or A.db.plan
    local pulls=A.demo and {} or A.recorder.tonight(A.me)
    local key,place=standing()
    local site,later=planned(key,place~=nil)
    local last
    for _,row in ipairs(pulls) do if not last or row.last>last.last then last=row end end
    if not key and not place and last then key=raidOf[english(last.name,last.encounter)] end
    if not key and not place and site then key=site.raidInstance end
    local pages=bossPages(plan)
    if not key and not place then
        for _,p in ipairs(pages) do key=key or raidOf[english(p.boss or p.title,p.id)] end
    end
    local info=key and A.raidList[key]
    local result={site=site,later=later,place=place or info and info.name,plan=plan,bosses={},down=0,inside=place~=nil}
    local byName={}
    local function add(name,art,page,id)
        local b={name=name,title=name,art=art,page=page,id=id or idOf[name],pulls=0,kills=0}
        result.bosses[#result.bosses+1]=b
        byName[name]=b
        return b
    end
    for _,b in ipairs(key and A.raidBosses[key] or {}) do add(b[1],b[2]) end
    -- A raid without a known boss list still has the plan's own pages.
    if #result.bosses==0 and not key then
        for _,p in ipairs(pages) do
            local name=english(p.boss or p.title,p.id)
            if not byName[name] then add(name,nil,p.page,p.id).title=p.title end
        end
    end
    local current=not A.demo and A.recorder.status().current
    for _,row in ipairs(pulls) do
        local name=english(row.name,row.encounter)
        local home=raidOf[name]
        if not key or not home or home==key then
            local b=byName[name] or add(name)
            -- The game's own name, so it reads the same in every language.
            b.title,b.id=row.name,row.encounter
            b.pulls,b.kills=b.pulls+row.pulls,b.kills+row.kills
            if row.best then b.best=math.min(b.best or 100,row.best) end
            if not b.last or row.last>=b.last then b.last,b.length=row.last,row.length end
        end
    end
    for _,b in ipairs(result.bosses) do
        b.page=b.page or (A.encounterPage(b.id,b.title))
        if b.kills>0 then result.down=result.down+1 end
        if current and (current.name==b.title or current.name==b.name) then b.fighting,result.next=true,b end
    end
    -- What you are working on beats the order of the list.
    if not result.next then
        local tried,reached
        for i,b in ipairs(result.bosses) do
            if b.last and (not tried or b.last>tried.last) then tried,reached=b,i end
        end
        if tried and tried.kills==0 then result.next=tried
        else result.next=Night.after(result.bosses,reached or 0,function(b) return b.kills>0 end) end
    end
    return result
end

-- Your job on one page. The whole plan is indexed once per version.
local jobs
function Night.job(plan,page)
    if not plan or not page then return {} end
    if not jobs or jobs.plan~=plan or jobs.me~=A.me then jobs={plan=plan,me=A.me,list=A.duties.build(plan)} end
    local rows,maps,seen={},{},{}
    for _,e in ipairs(jobs.list) do
        if e.page==page then
            -- Rows named "Map / 1" come from a pin and say nothing by themselves.
            local pin=e.kind=="map" or e.label:find("^Map / %d+$")~=nil
            local job={pin=pin,text=pin and (e.kind=="map" and e.label or e.note) or e.label,note=pin and "" or e.note}
            local id=(pin and "pin" or job.text).."\0"..(pin and job.text or job.note)
            local list=pin and maps or rows
            if not seen[id] then seen[id]=true list[#list+1]=job end
        end
    end
    for _,e in ipairs(maps) do
        if e.text~="" or #maps==1 then rows[#rows+1]=e end
    end
    return rows
end

-- Loot ---------------------------------------------------------------------
local function pattern(format)
    if type(format)~="string" then return end
    return "^"..A.safe.grammar(format):gsub("%%%d?%$?s","\1"):gsub("(%W)","%%%1"):gsub("%%\1","(.-)").."$"
end
local colours={["0070dd"]=3,a335ee=4,ff8000=5}
-- What you picked up yourself. Rare and better, only in a raid.
function Night.receipt(message)
    if A.demo or not A.db or A.safe.secret(message) or type(message)~="string" then return end
    local own=pattern(LOOT_ITEM_SELF)
    local link=own and A.safe.grammar(message):match(own)
    local item=link and tonumber(link:match("|Hitem:(%d+)"))
    if not item then return end
    local quality=tonumber(link:match("|cnIQ(%d)")) or colours[(link:match("|cff(%x%x%x%x%x%x)") or ""):lower()]
    if not quality or quality<3 then return end
    local _,kind=GetInstanceInfo()
    if A.safe.plain(kind)~="raid" then return end
    local list=type(A.db.pickedUp)=="table" and A.db.pickedUp or {}
    A.db.pickedUp=list
    list[#list+1]={item=item,quality=quality,title=link:match("%[(.-)%]"),at=GetServerTime()}
    while #list>30 do table.remove(list,1) end
    if A.rail.tab=="Tonight" then A.invalidate() end
end
function Night.loot()
    local from,rows=GetServerTime()-evening,{}
    local mine={}
    local function add(e)
        e.mine=A.same(e.player,A.me)
        if e.mine then mine[e.item]=(mine[e.item] or 0)+1 end
        rows[#rows+1]=e
    end
    local seen={}
    for i=#A.db.history,1,-1 do
        local e=A.db.history[i]
        if type(e)=="table" and type(e.at)=="number" and type(e.item)=="number" and type(e.player)=="string" and type(e.id)=="string" then
            if e.at<from then break end
            local key=e.item.."/"..A.key(e.player)
            seen[key]=(seen[key] or 0)+1
            add({item=e.item,quality=e.quality,title=e.title,player=e.player,class=e.class,reason=e.response,at=e.at,boss=e.boss,row=e})
        end
    end
    -- The master looter's shared list, without the awards already known here.
    for _,e in ipairs(not A.demo and A.raidAwards and A.raidAwards.rows or {}) do
        local key=e.item.."/"..A.key(e.player)
        if e.at>=from then
            if (seen[key] or 0)>0 then seen[key]=seen[key]-1
            else add({item=e.item,player=e.player,reason=e.reason,at=e.at}) end
        end
    end
    for _,e in ipairs(not A.demo and type(A.db.pickedUp)=="table" and A.db.pickedUp or {}) do
        if e.at>=from then
            if (mine[e.item] or 0)>0 then mine[e.item]=mine[e.item]-1
            else rows[#rows+1]={item=e.item,quality=e.quality,title=e.title,player=A.me,at=e.at,mine=true,own=true} end
        end
    end
    table.sort(rows,function(a,b)
        if a.mine~=b.mine then return a.mine==true end
        if a.at~=b.at then return a.at>b.at end
        return a.item<b.item
    end)
    return rows
end
-- Items you still have to hand over. Owed.lua tells the winners about theirs.
function Night.owed()
    local rows={}
    for _,d in pairs(A.db.held or {}) do
        local a=d.award
        if a and type(a.player)=="string" and not A.same(a.player,A.me) then
            rows[#rows+1]={item=d.item,quality=d.quality,title=d.title,player=a.player,class=a.class,reason=a.response,check=d.partner~=nil,id=d.id}
        end
    end
    table.sort(rows,function(a,b)
        if a.player~=b.player then return a.player<b.player end
        return a.id<b.id
    end)
    return rows
end

-- oxm.gg -------------------------------------------------------------------
function Night.init(at) loadedAt=at or GetServerTime() end
function Night.loadedAt() return loadedAt end
-- Awards and pulls oxm.gg has not confirmed. fresh: made since the last save,
-- so only /reload or logout can bring them to the app.
function Night.unsent()
    local now,r=GetServerTime(),{awards=0,pulls=0,freshAwards=0,freshPulls=0,newest=0}
    local s=A.site.status()
    local db=OXMRaidDB
    for _,e in ipairs(type(db)=="table" and db.history or {}) do
        if type(e)=="table" and type(e.at)=="number" and now-e.at<week and not e.uploaded and A.exportable(e) then
            r.awards,r.newest=r.awards+1,math.max(r.newest,e.at)
            if e.at>=loadedAt then r.freshAwards=r.freshAwards+1 end
        end
    end
    for _,p in ipairs(A.recorder.enabled("pulls") and A.recorder.pulls() or {}) do
        local ended=p.at+p.duration
        if now-ended<week and ended>(s.uploadedAt or 0) then
            r.pulls,r.newest=r.pulls+1,math.max(r.newest,ended)
            if ended>=loadedAt then r.freshPulls=r.freshPulls+1 end
        end
    end
    return r,s
end
local function amounts(awards,pulls)
    if awards>0 and pulls>0 then return L("{1} {1|award|awards} and {2} {2|pull|pulls}",awards,pulls) end
    return awards>0 and L("{1} {1|award|awards}",awards) or L("{1} {1|pull|pulls}",pulls)
end
-- One sentence: does it arrive, and what to do if not. Second: when it last did.
function Night.website()
    local r,s=Night.unsent()
    if s.state=="none" then return ink(c.quiet,L["Not connected to oxm.gg. Start the OXM Sync app, then type /reload."]) end
    if s.state=="invalid" then return ink(c.amber,L["The data from oxm.gg cannot be read. Update the OXM Sync app, then type /reload."]) end
    if s.state=="expired" then return ink(c.amber,L["The data from oxm.gg is too old. Start the OXM Sync app, then type /reload."]) end
    local last=s.uploadedAt and s.uploadedAt>0 and L("Last upload {1}",Night.ago(math.max(0,GetServerTime()-s.uploadedAt))) or L["No upload yet"]
    if r.freshAwards+r.freshPulls>0 then
        return ink(c.amber,L("{1} not sent yet. Type /reload to send.",amounts(r.freshAwards,r.freshPulls))),last
    elseif r.awards+r.pulls>0 then
        return ink(c.pearl,L("{1} waiting for oxm.gg. Keep the OXM Sync app open.",amounts(r.awards,r.pulls))),last
    end
    return ink(c.mint,L["Everything is on oxm.gg."]),last
end
-- After logging in, not after /reload: the app has had its chance by then.
function Night.entered(login)
    if not login or A.demo then return end
    C_Timer.After(8,function()
        local r,s=Night.unsent()
        if s.state~="ok" or r.awards+r.pulls==0 or r.freshAwards+r.freshPulls>0 or A.db.unsentTold==r.newest then return end
        if A.toast(L("{1} from your last raid {2|is|are} not on oxm.gg yet. Open the OXM Sync app.",amounts(r.awards,r.pulls),r.awards+r.pulls),
            {seconds=10,onClick=function() A.show("Tonight") end}) then A.db.unsentTold=r.newest end
    end)
end

-- Page ---------------------------------------------------------------------
local page
local function icon(item)
    local api=C_Item and C_Item.GetItemIconByID or GetItemIcon
    local file=api and api(item)
    return not A.safe.secret(file) and file or nil
end
local function row(parent,x,y,w)
    local b=W.button(parent,x,y,w,rowHeight-1,"",nil,"LEFT",14)
    b.art=b:CreateTexture(nil,"ARTWORK",nil,1)
    b:Hide()
    return b
end
local function framed(parent,x,y,size)
    local a={}
    a.edge=W.rect(parent,x,y,size,size,c.line,nil,1)
    a.back=W.rect(parent,x+1,y+1,size-2,size-2,"000000",nil,2)
    a.art=parent:CreateTexture(nil,"ARTWORK",nil,1)
    W.position(a.art,x+1,y+1,size-2,size-2)
    return a
end
local function showFramed(a,on) for _,t in pairs(a) do t:SetShown(on) end end
local function heading(parent,x,y,w,key)
    local h={title=W.label(parent,x+8,y,w-150,24,13,"LEFT","title")}
    h.more=W.button(parent,x+w-142,y,140,24,"",nil,"RIGHT",13)
    h.more.oxAction="Tonight/"..key
    return h
end
local function paintHeading(h,x,y,title,more,fn,tip)
    h.title:SetShown(title~=nil)
    h.more:SetShown(title~=nil and more~=nil)
    if not title then return end
    W.position(h.title,x+8,y,rightWidth-150,24)
    W.text(h.title,ink(c.dim,title))
    if more then
        W.position(h.more,x+rightWidth-142,y,140,24)
        W.bind(h.more,ink(c.quiet,more),fn,c.base,tip)
    end
end
local function build(f)
    page=CreateFrame("Frame",nil,f)
    W.position(page,22,128,828,430)
    page.bossTitle=W.label(page,8,0,180,24,13,"LEFT","title")
    page.triesTitle=W.label(page,274,0,50,24,12,"RIGHT","title")
    page.lastTitle=W.label(page,322,0,74,24,12,"RIGHT","title")
    W.text(page.triesTitle,ink(c.dim,L["Tries"]))
    W.text(page.lastTitle,ink(c.dim,L["Last pull"]))
    page.noBoss=W.label(page,8,24,leftWidth-16,60,14)
    page.noBoss:SetWordWrap(true)
    page.bosses={}
    for i=1,bossLimit do
        local b=row(page,0,24+(i-1)*rowHeight,leftWidth)
        W.position(b.art,8,3,24,24)
        W.position(b.txt,40,0,166,rowHeight-1)
        b.result=W.label(b,210,0,76,rowHeight-1,14)
        b.tries=W.label(b,286,0,38,rowHeight-1,14,"RIGHT")
        b.last=W.label(b,326,0,70,rowHeight-1,14,"RIGHT")
        page.bosses[i]=b
    end
    local card=CreateFrame("Frame",nil,page)
    page.card=card
    W.position(card,rightX,0,rightWidth,208)
    W.card(card,0,0,rightWidth,208,c.panel)
    W.skin(card,1,1,rightWidth-2,86,"fade-right",c.line,.35,-3)
    card.art=framed(card,16,16,56)
    card.label=W.label(card,84,14,300,18,13)
    card.name=W.label(card,84,31,300,24,17,"LEFT","title")
    card.stats=W.label(card,84,54,300,20,13)
    card.jobs={}
    for i=1,3 do
        local j=CreateFrame("Frame",nil,card)
        W.position(j,16,92+(i-1)*22,rightWidth-32,22)
        j.label=W.label(j,0,0,130,22,14,"LEFT","title")
        j.note=W.label(j,138,0,rightWidth-32-138,22,14)
        card.jobs[i]=j
    end
    card.open=W.button(card,16,164,120,30,"",nil,nil,13)
    card.more=W.label(card,148,164,rightWidth-164,30,13)
    page.getTitle=heading(page,rightX,lootTop,rightWidth,"get")
    page.owedTitle,page.lootTitle=heading(page,rightX,lootTop,rightWidth,"trades"),heading(page,rightX,lootTop,rightWidth,"history")
    page.noLoot=W.label(page,rightX+8,lootTop+24,rightWidth-16,28,14)
    page.loot={}
    for i=1,5 do
        local b=row(page,rightX,lootTop+24+(i-1)*rowHeight,rightWidth)
        W.position(b.art,8,4,22,22)
        W.position(b.txt,40,0,194,rowHeight-1)
        b.who=W.label(b,238,0,rightWidth-246,rowHeight-1,14,"RIGHT")
        b.left=W.label(b,314,0,78,rowHeight-1,14,"RIGHT")
        page.loot[i]=b
    end
    -- Beside the buttons of the bottom row, so the page itself stays calm.
    page.site=W.label(page,8,440,470,28,13)
    page.upload=W.label(page,480,440,196,28,13,"RIGHT")
    page.help=W.button(page,248,-79,146,30,"")
end
function Night.hide() if page then page:Hide() end end
local function openPlan(i)
    A.planPosition(i,1)
    A.rosterView=nil
    A.show("Plan")
end
local function paintBosses(r)
    local list=r.bosses
    W.text(page.bossTitle,ink(c.dim,L["Bosses"]))
    local pulled=false
    for _,b in ipairs(list) do if b.pulls>0 then pulled=true end end
    page.triesTitle:SetShown(pulled)
    page.lastTitle:SetShown(pulled)
    page.noBoss:SetShown(#list==0)
    if #list==0 then
        W.text(page.noBoss,ink(c.quiet,A.recorder.enabled("pulls") and L["Your boss pulls appear here after the first one."]
            or L["Boss pulls are not saved. Turn that on in Settings, oxm.gg."]))
    end
    local first=0
    if #list>bossLimit then
        for i,b in ipairs(list) do if b==r.next then first=math.max(0,math.min(#list-bossLimit,i-5)) end end
    end
    for i,row in ipairs(page.bosses) do
        local b=list[first+i]
        row:SetShown(b~=nil)
        if b then
            local now=b==r.next
            row.oxAction="Tonight/boss/"..b.name
            row.art:SetShown(b.art~=nil)
            if b.art then row.art:SetTexture(W.prefix.."boss-"..b.art..".tga") end
            W.position(row.txt,b.art and 40 or 8,0,b.art and 166 or 198,rowHeight-1)
            local plan=b.page and function() openPlan(b.page) end or nil
            W.bind(row,ink(now and c.pearl or b.kills>0 and c.quiet or c.pearl,b.title),plan,now and c.raised or c.base,
                b.title..(plan and "\n"..L["Open the assignments"] or "\n"..L["No assignments for this boss"]))
            W.text(row.result,b.fighting and ink(c.amber,L["In fight"]) or b.kills>0 and ink(c.mint,L["Killed"])
                or b.best and ink(c.pearl,L("Best {1}%",math.max(1,math.floor(b.best+.5)))) or b.pulls>0 and ink(c.quiet,L["Not down"]) or "")
            W.text(row.tries,b.pulls>0 and ink(c.quiet,b.pulls) or "")
            W.text(row.last,b.length and ink(c.quiet,Night.length(b.length)) or "")
        end
    end
end
local function paintNext(r)
    local card,b=page.card,r.next
    local all=not b and #r.bosses>0
    local art=b and b.art
    showFramed(card.art,art~=nil)
    if art then card.art.art:SetTexture(W.prefix.."boss-"..art..".tga") end
    local x=art and 84 or 16
    for key,label in pairs({label=card.label,name=card.name,stats=card.stats}) do
        W.position(label,x,label.py,rightWidth-x-16,label.ph)
    end
    W.text(card.label,ink(c.dim,b and (b.fighting and L["Fighting now"] or L["Next boss"]) or L["Bosses"]))
    W.text(card.name,b and b.title or all and L["Everything is down"] or L["No raid yet"])
    local stats=not b and (all and L("{1} {1|boss|bosses} killed tonight",#r.bosses) or L["The next boss and your job appear here."])
        or b.pulls==0 and L["Not pulled yet tonight"]
        or L("{1} {1|try|tries}",b.pulls)..(b.best and ", "..L("best {1}%",math.max(1,math.floor(b.best+.5))) or "")..(b.length and ", "..L("last pull {1}",Night.length(b.length)) or "")
    W.text(card.stats,ink(c.quiet,stats))
    local list=b and Night.job(r.plan,b.page) or {}
    local note=not b and "" or not r.plan and L["No assignments loaded. Import them or ask the raid leader."]
        or not b.page and L["Your assignments do not include this boss."] or L["You have no job of your own here."]
    for i,line in ipairs(card.jobs) do
        local e=list[i]
        line:SetShown(e~=nil or i==1)
        line.label:SetShown(e~=nil)
        W.position(line.note,e and 138 or 0,0,rightWidth-32-(e and 138 or 0),22)
        if e then
            W.text(line.label,e.pin and ink(c.quiet,L["On the map"]) or L.plan(e.text))
            local mark=not e.pin and W.marker(e.note) or ""
            if mark=="" then mark=nil end
            W.text(line.note,mark or ink(c.quiet,e.pin and (e.text~="" and L.plan(e.text) or L["Your spot is marked"]) or e.note))
            -- Without a note the job itself may use the whole line.
            local whole=not e.pin and e.note==""
            line.note:SetShown(not whole)
            W.position(line.label,0,0,whole and rightWidth-32 or 130,22)
        elseif i==1 then line.note:Show() W.text(line.note,ink(c.quiet,note)) end
    end
    local importing=b and not r.plan
    card.open.oxAction="Tonight/plan"
    if importing then W.bind(card.open,L["Import"],function() A.show("Import") end,c.raised,L["Paste a code or use a raid from oxm.gg."])
    else
        local target=b and b.page
        W.bind(card.open,L["Open plan"],r.plan and function() if target then openPlan(target) else A.show("Plan") end end or nil,
            target and c.primary or c.raised,not r.plan and L["No assignments loaded."] or nil)
    end
    W.text(card.more,#list>3 and ink(c.quiet,L("{1} more {1|job|jobs} in the plan",#list-3)) or "")
end
local function paintLoot(ui)
    local owed,loot=Night.owed(),Night.loot()
    local y,used=lootTop,0
    local get,more=A.owed.rows()
    local shown=math.min(#owed,#get>0 and 1 or #loot>0 and 2 or 5)
    local function paint(e,key)
        used=used+1
        local b=page.loot[used]
        W.position(b,rightX,y,rightWidth,rowHeight-1)
        y=y+rowHeight
        local color=W.itemColor(e.item,e.quality)
        W.setArt(b.art,icon(e.item))
        b.oxAction="Tonight/"..key
        -- Items still to get have three columns: item, holder and time.
        local name,who=e.left and e.wide and 126 or e.left and 160 or 194,e.left and (e.wide and 142 or 106) or rightWidth-246
        W.position(b.txt,40,0,name,rowHeight-1)
        W.position(b.who,44+name,0,who,rowHeight-1)
        b.left:SetShown(e.left~=nil)
        W.text(b.left,e.left or "")
        W.bind(b,ink(color,e.title or A.itemName(e.item)),e.fn,c.base,e.tip)
        W.tooltip(b,e.tip,e.item)
        W.text(b.who,e.who)
        b:Show()
    end
    local all={}
    for i,r in ipairs(get) do all[i]=A.itemName(r.item)..", "..r.from..(r.left and not r.over and ", "..A.owed.length(r.left) or "") end
    paintHeading(page.getTitle,rightX,y,#get>0 and L["Still to get"] or nil,L("{1} {1|item|items}",#get+more),nil,table.concat(all,"\n"))
    if #get>0 then
        y=y+24
        for i=1,math.min(#get,#owed>0 and 2 or 4) do
            local r=get[i]
            local short=r.from:match("^[^%s%-]+") or r.from
            local e={item=r.item,quality=r.quality,tip=A.owed.tip(r),fn=function() A.owed.open(r) end,wide=r.state~="here"}
            e.who=r.state=="offline" and ink(c.amber,L("{1} is offline",short)) or r.state=="away" and ink(c.amber,L("{1} is not here",short)) or W.person(r.from)
            e.left=r.over and ink(c.red,L["Too late"]) or r.left and ink(r.left<=1800 and c.amber or c.quiet,A.owed.length(r.left))
                or ink(c.quiet,r.free and L["No limit"] or "")
            paint(e,"get/"..r.key)
        end
        y=y+8
    end
    paintHeading(page.owedTitle,rightX,y,#owed>0 and L["Still to hand over"] or nil,
        L("{1} {1|item|items}",#owed),function() A.show("Trades") end,L["Open Trades"])
    if #owed>0 then
        y=y+24
        for i=1,shown do
            local e=owed[i]
            e.fn=function() A.show("Trades") end
            e.who=e.check and ink(c.amber,L["Check the trade"]) or W.person(e.player,false,e.class)
            e.tip=e.check and L("Was it handed to {1}? Check it in Trades.",e.player)
                or L("For {1}",e.player)..(words[e.reason] and ", "..L[words[e.reason]] or "")
            paint(e,"owed/"..e.id)
        end
        y=y+8
    end
    paintHeading(page.lootTitle,rightX,y,L["Loot tonight"],#loot>0 and L("{1} {1|item|items}",#loot) or nil,function() A.show("History") end,L["Open History"])
    y=y+24
    page.noLoot:SetShown(#loot==0)
    W.position(page.noLoot,rightX+8,y,rightWidth-16,28)
    W.text(page.noLoot,ink(c.quiet,L["Nothing yet."]))
    local room=math.min(#page.loot-used,math.floor((height-y)/rowHeight))
    for i=1,math.min(#loot,math.max(0,room)) do
        local e=loot[i]
        e.who=e.mine and ink(c.you,L["YOU"]) or W.person(e.player,false,e.class)
        e.fn=e.row and function() ui.award(e.row) end or nil
        e.tip=(e.own and L["Picked up by you"] or (e.mine and L["You"] or e.player)..(words[e.reason] and ", "..L[words[e.reason]] or ""))..", "..date("%H:%M",e.at)..(e.boss and e.boss~="" and "\n"..e.boss or "")
        paint(e,"loot/"..(e.row and e.row.id or e.item.."/"..e.at.."/"..i))
    end
    for i=used+1,#page.loot do page.loot[i]:Hide() end
    return #get+#owed+#loot
end
local function starts(at,later)
    local day=date("%Y%m%d",at)==date("%Y%m%d",GetServerTime())
    return L(later and "Starts {1}" or "Started {1}",L.date(day and "%H:%M" or "%a %d %b, %H:%M",at))
end
function Night.draw(f,ui)
    if not page then build(f) end
    page:Show()
    local r=Night.raid()
    local parts={}
    if r.site then parts[1]=r.later and L("Next raid: {1}",r.site.name) or r.site.name end
    if r.place and not (r.site and r.site.name:find(r.place,1,true)) then parts[#parts+1]=r.place end
    if r.site and r.site.startsAt then parts[#parts+1]=starts(r.site.startsAt,r.site.startsAt>GetServerTime()) end
    f.collect.oxAction="Tonight/check"
    W.bind(f.collect,L["Raid check"],not A.demo and function() A.show("RaidCheck") end or nil,c.raised,
        A.demo and L["Not available in practice."] or L["Food, flasks and class buffs before a pull."])
    page.help.oxAction="Tonight/cooldowns"
    W.bind(page.help,L["Cooldowns"],not A.demo and function() A.show("Cooldowns") end or nil,c.raised,
        A.demo and L["Not available in practice."] or L["Who has a big help ready."])
    ui.header(L["Tonight"],#parts>0 and table.concat(parts,"    ") or IsInGroup() and L["No raid from oxm.gg for tonight."] or L["You are not in a raid."],
        #r.bosses>0 and ink(c.quiet,L("{1} of {2} down",r.down,#r.bosses)) or nil)
    local things=paintLoot(ui)
    local empty=things==0 and #r.bosses==0
    for _,part in ipairs({page.card,page.bossTitle,page.triesTitle,page.lastTitle,page.noBoss}) do part:SetShown(not empty) end
    if empty then
        for _,h in ipairs({page.getTitle,page.owedTitle,page.lootTitle}) do h.title:Hide() h.more:Hide() end
        for _,b in ipairs(page.bosses) do b:Hide() end
        page.noLoot:Hide()
        ui.blank("swords",IsInGroup() and L["Nothing here yet"] or L["No raid right now"],L["In a raid you see the bosses, your job on the next one and tonight's loot."])
    else
        paintBosses(r)
        paintNext(r)
    end
    local load=empty and not r.site and not r.plan
    if load then ui.action(1,L["Load a raid"],function() A.show("Import") end,"clipboard-paste",c.primary,L["Paste a code or use a raid from oxm.gg."]) end
    local line,last=Night.website()
    W.text(page.site,line)
    W.text(page.upload,last and ink(c.dim,last) or "")
    -- Next to the button, when there is one.
    local left=load and 157 or 8
    W.position(page.site,left,440,(last and 478 or 678)-left,28)
    ui.action(5,L["oxm.gg settings"],function() A.show("Settings","site") end,nil,nil,L["The connection and what is saved while you play."])
end
