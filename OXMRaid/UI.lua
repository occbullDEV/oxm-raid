local _,A=...
local N=A.N
local L=A.L
local UnitGUID=A.safe.UnitGUID
A.version="0.7.0"
local W=A.W
local c,ink,icon=W.c,W.ink,W.icon
local shell,f,editor,scroll,confirm
local rows,actions,tabs={},{},{}
local tab,format,lines,answer="Tonight",nil,{},nil
local visible=10
local scale=W.width/1032
local offsets,importDraft={},nil
local noteRound,noteDraft,noteInitial,detail,detailPage,unread
local noteSerial=0
-- A roster replacement invalidates pending clicks, but the same physical
-- drop can remain open. Bind unsent text to its author, audience and copy.
local function sameNote(r)
    local n=noteRound
    return n and r and not r.call and n.view==(r.viewId or r.id)
        and n.item==r.item and n.source==r.source and n.host==r.host and n.hostGuid==r.hostGuid
        and n.private==r.private and n.author==A.me and n.guid==A.guid
        and (A.demo or n.guid and n.guid==UnitGUID("player") and A.liveMember(A.me))
end
local function checkNote()
    if noteRound and not sameNote(A.active) then noteRound,noteDraft,noteInitial=nil,nil,nil end
end
local lootNotice=N"New loot waiting. Open Loot when ready."
local function itemTitle(d)
    return ink(W.itemColor(d.item or d.id,d.quality),d.title)
end
local function playerName(name)
    return ink(W.classColors[W.class(name)] or c.pearl,name)
end
local reasonWords={MS=N"Main spec",OS=N"Off spec",BIS=N"Best in slot",Bank=N"Guild bank",DE=N"Disenchant",Pass=N"Pass"}
local reasonLabels=setmetatable({},{__index=function(_,reason) return L[reasonWords[reason]] end})
local function reviewStatus(s)
    local copy=s.roll and L("Group roll {1}",s.roll) or s.slot and L("Loot slot {1}",s.slot)
        or s.bag and (L("Bag {1}",s.bag).." • "..L("Slot {1}",s.bagSlot)) or L["Held item"]
    local score=s.scores[s.name]
    local roll=score and (L("Roll {1}",score)) or s.rolling and L["Roll open"]
    local votes=s.total==0 and L["No votes yet"] or (L("Votes {1} of {2} cast",s.count,s.total))
    return copy.."    /    #"..s.item.."    /    "..votes..(roll and "    /    "..roll or "")
end
local function councilStatus(s)
    if s.eligible==0 then return ink(c.amber,L["Nobody can vote"]) end
    local abstained=s.abstained or 0
    local waiting=s.eligible-s.total-s.offline-abstained
    local turnout=s.total==s.eligible and L["All votes in"] or L("{1} waiting",waiting)
    if s.offline>0 then turnout=turnout.."   /   "..L("{1} offline",s.offline) end
    if abstained>0 then
        turnout=L("{1} no vote",abstained)..(waiting>0 and " / "..L("{1} waiting",waiting) or "")
            ..(s.offline>0 and " / "..L("{1} offline",s.offline) or "")
    end
    local lead=s.count-s.bestOther
    local result=s.total==0 and "" or lead==0 and L["Tied for first"]
        or lead>0 and L("Leading by {1}",lead) or L("Behind by {1}",(-lead))
    if result~="" and abstained>0 and waiting>0 and s.offline>0 then
        local short=lead==0 and L["Tied"] or lead>0 and L("Lead +{1}",lead) or L("Behind {1}",(-lead))
        return ink(lead>0 and c.mint or c.amber,short).." / "..ink(c.quiet,turnout)
    end
    return ink(lead>0 and c.mint or c.amber,result)..(result~="" and "    /    " or "")..ink(c.quiet,turnout)
end
local function checkReview(accepting)
    if confirm.restart and confirm:IsShown() then
        local why=A.restartVoteChange(confirm.restart)
        if why then
            confirm.restart,answer=nil,nil
            confirm.oxReview="stale"
            confirm.accept:Hide()
            W.text(confirm.text,ink(c.amber,L[why]).."\n"..L["Choose Back to review the current vote."])
            return false
        end
    end
    if confirm.delivery and confirm:IsShown() and not confirm.delivery.valid() then
        confirm.delivery,answer=nil,nil
        confirm.accept:Hide()
        confirm.discard:Hide()
        W.text(confirm.text,ink(c.amber,L["This item changed"]).."\n"..L["Go back and check it again in Loot."])
        return false
    end
    if not confirm.review or not confirm:IsShown() then return true end
    local why=A.reviewChange(confirm.review,accepting)
    if not why and accepting and confirm.review.handoff and not confirm.review.handoff() then
        why=N"Player changed. Check the bank / disenchant list."
    end
    if not why then return true end
    -- Keep Back in the same place. A later update must never re-arm a
    -- confirmation after the reviewed decision was invalidated.
    confirm.review,answer=nil,nil
    confirm.oxReview="stale"
    confirm.accept:Hide()
    W.text(confirm.context,ink(c.amber,L[why]))
    W.text(confirm.ballot,ink(c.quiet,L["No award was made."]))
    confirm.voters:SetShown(why=="Votes changed." or why=="Council changed.")
    for _,b in ipairs(confirm.choices) do if b:IsShown() then W.bind(b,ink(c.dim,b.caption),nil,c.raised) end end
    for _,b in ipairs(confirm.allocations) do if b:IsShown() then W.bind(b,ink(c.dim,b.caption),nil,c.raised) end end
    W.text(confirm.hint,ink(c.amber,L["Choose Back to review the current round."]))
    if why=="Copy options changed." then
        -- This can precede LOOT_SLOT_CHANGED. Paint the current candidate
        -- list immediately, including a recipient who just lost eligibility.
        A.scanCandidates(A.active,A.drop)
        A.refresh()
    end
    return false
end
local function ask(prompt,fn,discard,options,delivery,acceptLabel)
    answer=fn
    confirm.restart=nil
    confirm.delivery=delivery
    confirm.review=options and options.review
    confirm.oxReview=options and "open"
    confirm.context:SetShown(confirm.review~=nil)
    confirm.ballot:SetShown(confirm.review~=nil)
    confirm.voters:SetShown(confirm.review~=nil)
    confirm.label=acceptLabel or L["Confirm"]
    local function ready(on)
        W.bind(confirm.accept,on and confirm.label or ink(c.dim,confirm.label),on and confirm.submit or nil,on and c.primary or c.raised,
            not on and L["Choose a reason first."] or nil)
    end
    ready(fn~=nil and not options)
    confirm.accept:SetShown(fn~=nil)
    -- Measure once on opening, never while a vote, trade timer or reason changes.
    W.text(confirm.text,prompt)
    W.position(confirm.text,268,16,496,0)
    local measured=confirm.text.GetStringHeight and confirm.text:GetStringHeight()
    if not measured or measured<=0 then
        local lines=0
        local plain=prompt:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
        for line in (plain.."\n"):gmatch("(.-)\n") do
            lines=lines+math.max(1,math.ceil(#line/44))
        end
        measured=lines*23
    end
    local reserve=confirm.review and confirm.review.reserved
    local footer=options and (reserve and 346 or 274) or discard and 126 or 84
    -- A reviewed shortcut locks the reason unless a copy warning requires a fresh choice.
    local compact=options and options.handoff and options.default and 44 or 0
    footer=footer-compact
    local body=math.min(576-footer,math.max(options and 28 or 52,math.ceil(measured)+6))
    local height=footer+body
    local top=math.floor((612-height)/2)
    local buttons=top+height-(discard and 95 or 57)
    if options then
        local y=buttons-193-(reserve and 72 or 0)+compact
        W.position(confirm.context,268,y,496,24)
        W.text(confirm.context,ink(c.quiet,reviewStatus(confirm.review)))
        W.position(confirm.ballot,268,y+25,364,28)
        W.text(confirm.ballot,councilStatus(confirm.review))
        W.position(confirm.voters,640,y+25,124,28)
        W.position(confirm.reason,268,buttons-133+compact,496,26)
        W.position(confirm.hint,268,buttons-55,496,42)
        for i,b in ipairs(confirm.choices) do W.position(b,268+(i-1)*125,buttons-99,121,36) end
    end
    W.moveCard(confirm.card,246,top,540,height)
    W.position(confirm.text,268,top+16,496,body)
    W.position(confirm.discard,268,buttons+47,496,31)
    W.position(confirm.back,fn and 268 or 398,buttons,235,36)
    W.position(confirm.accept,515,buttons,249,36)
    confirm.reason:SetShown(options~=nil)
    confirm.hint:SetShown(options~=nil)
    for _,b in ipairs(confirm.choices) do b:Hide() b.callback=nil end
    for _,b in ipairs(confirm.allocations) do b:Hide() b.callback=nil end
    confirm.reserveLabel:SetShown(reserve~=nil)
    local allocation
    if reserve then
        W.position(confirm.reserveLabel,268,buttons-206+compact,496,24)
        W.text(confirm.reserveLabel,ink(c.quiet,L["Reserved copies, last 7 days"].."    /    "..L["Handed over"].."  "..reserve.."    /    "..L["Not yet"].."  "..confirm.review.awaiting))
        for i,b in ipairs(confirm.allocations) do W.position(b,268+(i-1)*250,buttons-176+compact,246,32) end
    end
    if options then
        local choices={options.reply=="BIS" and "BIS" or "MS","OS","Bank","DE"}
        W.text(confirm.reason,ink(c.dim,(compact>0 and reasonLabels[options.handoff] or L["Reason for the award"]).."        "..L["Their answer:"].."  ")..ink(c.quiet,L[options.reply or "none yet"]))
        local function selectReason(key)
            local chosen=key and (not reserve or allocation)
            confirm.oxReview=chosen and "ready" or reserve and not allocation and "reserve" or "open"
            answer=chosen and function() return fn(key,allocation) end or nil
            ready(answer~=nil)
            local hint=reserve and not allocation and L["Choose Reserved copy or Other copy. The OXM reserve stays active."]
                or not key and (options.playerBlock or L["Choose a reason first."])
                or A.exportable({response=key}) and L["This award goes to oxm.gg with your next export."]
                or L["Only in your History. Not sent to oxm.gg."]
            if reserve then
                if allocation=="HR" and confirm.review.quantity and reserve+confirm.review.awaiting>=confirm.review.quantity then
                    hint=L["Local total already meets the OXM count. Check which raid these copies belong to."].." "..hint
                end
                for i,b in ipairs(confirm.allocations) do
                    local choice=i==1 and "HR" or "Other"
                    local selected=allocation==choice
                    b.caption=i==1 and L["Reserved copy"] or L["Other copy"]
                    W.bind(b,selected and ink(c.amber,b.caption) or b.caption,
                        function() allocation=choice selectReason(key) end,selected and c.active or c.raised,
                        i==1 and L["Count this copy as a hard reserve on this character. OXM stays unchanged."] or L["Record this as an extra copy. OXM stays unchanged."])
                end
            end
            W.text(confirm.hint,ink(answer and c.quiet or c.amber,hint))
            if compact>0 then return end
            for i,b in ipairs(confirm.choices) do
                local reason=choices[i]
                b.caption=reasonLabels[reason]
                local selected=key==reason
                local allowed=(not options.handoff or options.handoff==reason)
                    and (not options.playerBlock or reason=="Bank" or reason=="DE")
                W.bind(b,selected and ink(c.amber,b.caption) or allowed and b.caption or ink(c.dim,b.caption),
                    allowed and function() selectReason(reason) end or nil,selected and c.active or c.raised)
            end
        end
        selectReason(options.default)
    end
    if type(discard)=="table" then
        W.bind(confirm.discard,L["Discard saved vote"],function()
            ask(L["Discard the saved replies and votes? The item stays in your bags and loot queue."],discard.clear)
        end)
    elseif discard then
        W.bind(confirm.discard,L["Cancel this award"],function()
            if not checkReview() then return end
            ask(delivery.removal,discard,nil,nil,delivery)
        end)
    else confirm.discard:Hide() end
    if not confirm:IsShown() then W.fadeIn(confirm) end
    confirm:Show()
end
function A.confirmOpen()
    if confirm and confirm:IsShown() then return true,confirm.oxReview end
    return false
end
function A.notice(s,rollClock,recheck,reminder,sheet)
    s=s and L[s]
    if f then
        f.recheckNotice=recheck
        f.rollNotice=rollClock
        f.reminderNotice=reminder
        f.sheetReminder=sheet and {sheet=sheet,seq=sheet.seq,text=ink(c.amber,s)}
        f.progress=nil
        W.text(f.status,ink(c.amber,s))
        if f.focusMode and f.quick and f.quick.key then f.sub:Hide() end
    end
    if (not f or not shell:IsShown()) and not A.toast(s,{onClick=function() A.show(s:find("/oxr plan",1,true) and "Plan" or nil) end}) then
        print(ink(c.amber,"OXM  ")..s)
    end
end
-- Some tabs keep their editor or map mounted during a round update.
-- Clear just this prompt when the vote is sent or the seat changes.
local function checkReminder()
    if not f.reminderNotice then return end
    local r=A.active
    if not r or r.id~=f.reminderNotice or r.call or not A.liveController(r.host)
        or A.pendingVote() or not A.awaitingVote(r,A.me) then
        f.reminderNotice=nil
        W.text(f.status,"")
    end
end
local function run(fn)
    local ok,message=fn()
    if message then A.notice(message) end
    if ok and message and A.shared and message==A.shared.notice then f.progress=A.shared.rev end
    A.refresh()
    return ok
end
-- key keeps the focus identity stable when a label is reworded.
local function action(i,s,fn,glyph,color,tip,key)
    local b=actions[i]
    if b.oxSwitch then
        b.track:Hide()
        b.oxSwitch=nil
        W.resize(b,b.px,b.py,b.pw,b.ph)
    end
    local label=not fn and ink(c.dim,s) or color==c.active and ink(c.amber,s) or s
    local round=(tab=="Loot" or tab=="Response") and A.active
    local target=round and round.id or ""
    if round and s==L["Undo vote"] then
        target=target.."/"..(round.votes[A.me] or "").."/"..(round.voteKeys and round.voteKeys[A.me] or 0)
    elseif round and (s==L["Vote"] or s==L["Award"] or s==L["Call winner"]) then
        target=target.."/"..(A.choice or "")
    end
    actions[i].oxAction=tab.."/"..(key or s).."/"..target
    W.bind(actions[i],label,fn,color,tip)
end
-- The current item is the page's headline: large art, its quality colour behind it.
local function hero(item,quality)
    f.heroItem=item
    local color=W.itemColor(item,quality)
    W.paint(f.hero.wash,color,.17)
    W.paint(f.hero.edge,color)
    local api=C_Item and C_Item.GetItemIconByID or GetItemIcon
    W.setArt(f.hero.art,api and api(item))
end
local function header(s,description,badge)
    W.text(f.title,s)
    W.text(f.sub,ink(c.dim,description))
    W.text(f.badge,badge or "")
end
local function blank(glyph,title,note)
    f.empty:Show()
    W.setGlyph(f.empty.icon,glyph)
    W.text(f.empty.title,title)
    W.text(f.empty.note,ink(c.quiet,note))
end
-- Describe cells independently so long player names cannot push votes off the edge.
-- A row has one name cell and three extra values. Only the visible slice is painted.
local cols
local function columns(a,b,d,e,width,positions,top,fifth,sixth)
    cols=positions or {12,296,497,681}
    f.listWidth=width or 828
    local labels={a,b,d,e,fifth,sixth}
    for i,head in ipairs(f.headings) do
        if labels[i] then
            W.position(head,22+cols[i],top or 135,(cols[i+1] or f.listWidth)-cols[i]-4,24)
            W.text(head,ink(c.dim,labels[i]))
            head:Show()
        else head:Hide() end
    end
end
local function line(name,second,third,fourth,fn,tip,color,item,key)
    lines[#lines+1]={s=name,v={second,third,fourth},fn=fn,tip=tip,color=color,item=item,key=key}
end
local function count(t)
    local n=0
    for _ in pairs(t or {}) do n=n+1 end
    return n
end
local function showRoster(p)
    W.bind(f.teamToggle,A.rosterView=="list" and L["Groups"] or L["List"],function()
        A.rosterView=A.rosterView~="list" and "list" or nil
        A.offset,A.teams.page=0,1
        A.refresh()
    end,A.rosterView=="list" and c.active or c.raised)
    W.bind(f.zoom,A.rosterView=="check" and L["Groups"] or L["Check raid"],function()
        A.rosterView=A.rosterView~="check" and "check" or nil
        A.offset,A.teams.page=0,1
        A.refresh()
    end,A.rosterView=="check" and c.active or c.raised)
    f.queueJump.oxAction="Plan/setup"
    W.bind(f.queueJump,L["Raid setup"],function() A.show("Setup") end,c.raised,L["Invite the players on this roster and sort the groups."])
    if A.rosterView=="check" then
        local state=A.checkRoster(p)
        if not state.live then
            blank("users",L["Join a raid to compare groups"],L["Your roster is saved. The check only reads the current raid groups."])
        else
            columns(L["Player"],L["Planned"],L["In raid"],L["Status"])
            for _,issue in ipairs(state.issues) do
                local mine=A.duties.mine(issue.name)
                if mine or not A.mine then
                    line(W.person(issue.name,mine,issue.class),L.plan(issue.expected),L.plan(issue.actual),ink(c.amber,L[issue.reason]),nil,
                        issue.name.."    /    "..L[issue.reason],mine and c.forest or nil)
                end
            end
            if #lines==0 then
                blank("badge-check",A.mine and L["No personal differences"] or L["No differences"],L("{1} assigned players in their planned groups.",state.ready))
            end
        end
        return true
    end
    if A.rosterView=="list" then return false end
    local n=A.teams.draw(f,p)
    if n==0 then blank("users",L["No matching group"],L["Show all groups to inspect the full roster."]) end
    if A.teams.pages>1 then
        action(4,A.teams.benchPage and L["Raid"] or L["Bench"],function()
            A.teams.page=A.teams.page%A.teams.pages+1
            A.refresh()
        end,"square-stack")
    end
    return true
end
-- A manual review belongs to every page in this revision. Do not redraw
-- the map, move the pin, or discard a draft while waiting for the leader.
local function bindPlanReview()
    local state,rev,timedOut=A.planReviewState()
    local b=f.syncDetails
    local ready=state=="ready"
    local done=state=="reviewed"
    b.oxAction=ready and ("Plan/review/"..rev) or nil
    W.bind(b,ready and L["Mark reviewed"] or done and ink(c.mint,L["Reviewed"]) or state=="sending" and L["Sending..."] or L["Updating..."],
        ready and function()
            if tab~="Plan" or not shell:IsShown() or A.confirmOpen() then return end
            local ok,reason=A.confirmPlanReview(rev)
            if not ok and reason then A.notice(reason) end
        end or nil,ready and c.active or done and c.forest or c.panel,
        ready and timedOut and L["No reply from the leader. Try again or check that the leader has the latest addon."]
            or ready and L["Tell the raid leader you reviewed your assignments for the entire plan."]
            or done and L["The raid leader received your confirmation for this plan."]
            or state=="sending" and L["Waiting for the leader to confirm."]
            or L["Wait until the current plan has arrived."])
end
function A.invalidatePlanReview()
    if not f or not shell:IsShown() then return end
    if tab=="Readiness" then A.invalidate()
    elseif tab=="Plan" and f.reviewWidth and A.received then bindPlanReview() end
end
local function planReceipts()
    if A.received and not A.demo and A.me~=A.leader then
        local b=f.badge
        b:Hide()
        f.reviewWidth=114
        W.position(f.syncCount,b.px,b.py,b.pw-f.reviewWidth-6,b.ph)
        W.text(f.syncCount,b.current)
        f.syncCount:Show()
        W.resize(f.syncDetails,b.px+b.pw-f.reviewWidth,b.py,f.reviewWidth,b.ph)
        bindPlanReview()
        return
    end
    local ack,total=0,0
    for n in pairs(A.units) do
        total=total+1
        if A.acks and A.acks[n] then ack=ack+1 end
    end
    if f.progress then
        if not A.shared or f.progress~=A.shared.rev then
            f.progress=nil
            W.text(f.status,"")
        else
            local reviewed,eligible=A.planReviewCounts()
            W.text(f.status,ack==total and ink(c.mint,L["Everyone has the current plan."])..ink(c.dim,"   "..L("{1} / {2} reviewed",reviewed,eligible))
                or ink(c.amber,L("Waiting for {1} {1|player|players}. Open Sync details to see who is missing.",total-ack)))
        end
    end
    A.planStatus.bind(f,ack,total)
end
-- Receipt bursts affect only two labels and the optional dialog. They
-- must not rebind the map, roster or unrelated loot and import controls.
local receiptPending=false
function A.invalidatePlanStatus()
    if receiptPending or (tab~="Plan" and tab~="Readiness") or not f or not shell:IsShown() then return end
    receiptPending=true
    C_Timer.After(.1,function()
        receiptPending=false
        if not shell:IsShown() or not A.shared then return end
        if tab=="Readiness" then
            A.invalidate()
        elseif tab=="Plan" and f.syncDetails.bound then
            planReceipts()
            A.planStatus.paint()
        end
    end)
end
-- A packet only changes text. Leave the current map, selection and scroll alone.
function A.paintPlanProgress()
    if tab=="Readiness" and f and shell:IsShown() then
        -- Repaint only on transfer start and stop, never for each packet.
        if f.receivingPlan~=(A.planProgress()~=nil) then A.invalidate() end
        return
    end
    if tab~="Plan" or not f or not shell:IsShown() then return end
    local pct,retry=A.planProgress()
    if f.reviewWidth and f.reviewUpdating~=(pct~=nil) then
        f.reviewUpdating=pct~=nil
        bindPlanReview()
    end
    local title=pct and (retry and L["Retrying plan"] or L["Receiving plan"])
    local message=ink(c.dim,f.planDescription or L["The raid leader can send a plan to everyone with OXM Raid."])
    if pct then
        message=ink(c.amber,title.."   "..pct.."%")
        if f.planDescription then
            message=message..ink(c.dim,A.received and "   /   "..L["Showing previous plan"] or "   /   "..L["Showing local plan"])
        end
    end
    W.text(f.sub,message)
    if not f.planDescription then
        W.text(f.empty.title,pct and (retry and L["Waiting for missing parts"] or L["Loading raid assignments"]) or L["No plan loaded"])
        W.text(f.empty.note,ink(c.quiet,pct and L["The map will open when the transfer finishes."] or L["Paste a raid code from oxm.gg or request a sync."]))
    end
end
local function showPlan()
    local data=A.received or A.db.plan
    if A.demo then
        action(5,L["End practice"],A.toggleDemo,"play")
    else
        action(5,L["Request sync"],A.request,"refresh-cw")
    end
    if not data then
        f.planDescription=nil
        header(L["Raid assignments"],"")
        blank("map","","")
        A.paintPlanProgress()
        action(1,L["Import plan"],function() A.show("Import") end,"clipboard-paste",c.primary)
        return
    end
    local i=math.min(A.page or 1,#data.pages)
    local p=data.pages[i]
    local paired,bosses=A.pairCounts(data)
    local origin=A.received and (A.leader and L("Sent by {1}",A.leader) or L["Sent by the raid leader"]) or L["Only you see this"]
    local status=p.compact and L["Copy names"].."   /   "..L["Empty seats left out"] or L["Change it on oxm.gg"]
    if p.paired then status=L["Check names against OXM"] end
    if p.roster then
        local state=A.checkRoster(p)
        status=L("{1} / {2} assigned",state.active,p.roster).."    /    "..L("{1} bench",state.bench)
        if p.partial then status=status.."   /   "..p.partial end
        if state.live then status=status.."    /    "..L("{1} differences",#state.issues) end
        if paired>0 then status=L["Check names against OXM"].."   /   "..status end
    else
        local named=false
        for _,r in ipairs(p.rows) do if r.name~="" then named=true break end end
        if not named then
            for _,map in ipairs(p.maps) do
                for _,pin in ipairs(map.points) do
                    if pin.name and pin.name~="" then named=true break end
                end
                if named then break end
            end
        end
        if not named and (#p.rows>0 or paired>0) then status=L["Template without names"] end
        if paired>0 and bosses>1 then status=status.."   /   "..L("{1} of {2} paired",paired,bosses) end
    end
    if (data.incomplete or 0)>0 then status=status.."   /   "..L("{1} unclear",data.incomplete) end
    local badge=ink(c.amber,(p.roster and L["Roster"] or p.compact and L["Names"] or L("Page {1} of {2}",i,#data.pages)))
    f.planDescription=origin.."     "..status
    header(L.plan(p.title),f.planDescription,badge)
    if A.planProgress() then A.paintPlanProgress() end
    planReceipts()
    A.planIndex.bind(f,data,f.toolbar)
    local function move(by)
        A.page,A.step,A.offset=(i-1+by)%#data.pages+1,1,0
        A.rosterView=nil
        f.splitOffset=0
        A.teams.page=1
        A.refresh()
    end
    if #data.pages>1 then
        action(1,L["Previous"],function() move(-1) end,"chevron-left")
        action(2,L["Next boss"],function() move(1) end,"chevron-right")
    end
    action(3,A.mine and L["Show all"] or L["My positions"],function() A.mine=not A.mine A.offset=0 A.refresh() end,"crosshair",A.mine and c.forest or nil)
    if A.me==A.leader and not A.demo then
        action(5,L["Send to raid"],function()
            local plan=A.db.plan
            local prompt=paired>0 and L["Checked all pasted names against OXM? Share the names and notes with the raid?"] or
                L["Share this read-only plan, including names and notes, with everyone in the group?"]
            if paired>0 and paired<bosses then
                prompt=L("Only {1} of {2} bosses have names. Checked against OXM? Share all pages?",paired,bosses)
            end
            ask(prompt,function()
                if plan~=A.db.plan then return false,L["Plan changed. Check the update before sharing."] end
                return A.push()
            end)
        end,"send",A.shared and c.raised or c.primary)
    end
    if p.roster and showRoster(p) then return end
    local withMap=#p.maps>0
    local hasTeams=false
    for _,row in ipairs(p.rows) do if row.group and row.group~="" then hasTeams=true break end end
    if hasTeams and not p.roster then
        W.bind(f.teamToggle,A.board and L["Assignments"] or L["Groups"],function()
            A.board=not A.board
            A.offset=A.board and 0 or f.splitOffset or 0
            A.refresh()
        end,A.board and c.active or c.raised)
    end
    if A.board and hasTeams and not p.roster then
        local n=A.teams.draw(f,p)
        if n==0 then blank("users",L["No matching group"],L["Show all groups to inspect this boss."]) end
        if A.teams.pages>1 then
            action(4,L("Groups {1}/{2}",A.teams.page,A.teams.pages),function()
                A.teams.page=A.teams.page%A.teams.pages+1 A.refresh()
            end)
        end
        return
    end
    if withMap then
        W.bind(f.zoom,A.wide and L["Split view"] or L["Expand map"],function() A.wide=not A.wide A.offset=A.wide and 0 or f.splitOffset or 0 A.refresh() end)
        A.step=math.min(A.step or 1,#p.maps)
        f.mapVisible=true
        A.map.draw(p.maps[A.step],A.wide)
        if #p.maps>1 then
            action(4,L("Map {1}/{2}",A.step,#p.maps),function() A.step=A.step%#p.maps+1 A.refresh() end,"square-stack")
        end
        if f.focusMode then
            f.identity:Hide()
            actions[3]:Hide()
            return
        end
        columns(L["Raider"],L["Assignment"],nil,nil,416,{12,166})
    else
        columns(L["Raider"],L["Assignment"],L["Notes"],nil,nil,{12,280,534})
    end
    local filtered
    if A.mine then
        filtered={}
        for _,r in ipairs(p.rows) do if A.duties.mine(r.name) then filtered[#filtered+1]=r end end
    end
    local entries=filtered or p.rows
    f.total=#entries
    A.offset=math.min(A.offset,math.max(0,f.total-visible))
    for j=A.offset+1,math.min(f.total,A.offset+visible) do
        local r=entries[j]
        local mine=A.mine or A.duties.mine(r.name)
        do
            local player=r.name~="" and W.person(r.name,mine,r.class) or ink(c.quiet,r.group and L["Unfilled"] or L["Briefing"])
            local tip
            local note=r.note:gsub("{(%w+)}",function(token) local t=W.marker(token) return t~="" and t or token end)
            local marker=note:match("^(%a+)")
            if W.marker(marker)~="" then note=note:gsub("([%a]+),?",function(word) local t=W.marker(word) return t~="" and t or word end) end
            tip=player.."\n"..ink(c.amber,L.plan(r.label)).."\n"..note
            line(player,ink(mine and c.mint or c.pearl,L.plan(r.label))..(withMap and note~="" and ink(c.quiet,"   "..note) or ""),note,nil,
                function() A.readNote(tip) end,tip,mine and c.forest or nil,nil,
                "note/"..i.."/"..j.."/"..r.name.."/"..r.label)
        end
    end
    if #lines==0 then
        f.total=nil
        local hint=L["No matching positions."]
        if withMap then
            for _,pin in ipairs(p.maps[A.step].points) do
                if A.duties.mine(pin.name) then hint=L["Look for YOU on the map."] break end
            end
        end
        line(ink(c.quiet,hint))
    end
end

local function verify(d)
    local award=d.award
    local slot,unknown
    if d.source=="Bag" and not A.demo and not A.inTrade(d) then slot,unknown=A.locateHeld(d) end
    local origin=d.originSlot and L("From slot {1}",d.originSlot).."   /   " or ""
    local copy=ink(c.quiet,origin..L("Item {1}",d.item).."   /   "..(d.guid or d.id))
    local partner,conflict,receipt,guid=d.partner,d.tradeConflict,d.receipt,d.guid
    local returned=d.returnedFrom
    local changed=A.recipientChanged(award)
    local delivery={
        valid=function()
            return A.db.held[d.id]==d and d.award==award and d.guid==guid and d.receipt==receipt
                and d.partner==partner and d.tradeConflict==conflict and d.returnedFrom==returned and not A.inTrade(d)
                and A.recipientChanged(award)==changed
        end,
        removal=L("Cancel the award to {1}?",playerName(award.player)).."\n"..itemTitle(d).."\n"..copy.."\n"..L["Check in game first. This cannot be undone. History stays as it is."]
    }
    local function discard()
        if not delivery.valid() then return false,L["This item changed. Check it again in Loot."] end
        A.cancelRollDelivery(d)
        if d.source=="Bag" then
            d.award,d.partner,d.tradeConflict,d.returnedFrom=nil,nil,nil,nil
            A.watchTrades()
        else A.db.held[d.id]=nil end
        A.owed.changed()
        A.refreshPriorities(d.item)
        return true,L["Award cancelled. History stays as it is."]
    end
    if A.recipientChanged(award) then
        ask(ink(c.red,L["Player changed"]).."   /   "..origin..itemTitle(d).."\n"..L("This is not the same {1} you awarded it to. Check in game before you cancel the award. History stays as it is.",playerName(award.player)),nil,discard,nil,delivery)
        return
    end
    if d.receipt and d.receipt~=award.player then
        ask(ink(c.red,L["Wrong player"]).."   /   "..origin..itemTitle(d).."\n"..L("Loot chat named {1}. You selected {2}. Check in game before you cancel the award. History stays as it is.",d.receipt,playerName(award.player)),nil,discard,nil,delivery)
        return
    end
    if A.waitingReceipt(d) then A.notice(L["Waiting for loot chat. Check again in a few seconds."]) return end
    local receiptText=d.receipt and L("Loot chat named {1}.",d.receipt).."\n" or ""
    local evidence=origin..receiptText
    if d.source=="Bag" and not A.demo then
        local expected=playerName(award.player)
        if A.inTrade(d) then
            ask(L["Waiting for the trade to finish"].."   /   "..itemTitle(d).."\n"..copy.."\n"..L["Check the queue again after the bags update."])
            return
        end
        if award.partnerChanged then
            ask(ink(c.red,L["Partner changed"]).."   /   "..itemTitle(d).."\n"..copy.."\n"..L["The trade partner changed while the window was open."].."\n"..L("Check with {1} in game. No award saved.",expected),nil,discard,nil,delivery)
            return
        end
        if returned then
            local where=partner and L("Traded again to {1}.",playerName(partner))
                or conflict and L("The trade with {1} is unclear.",playerName(conflict))
                or slot and L("Bag {1}",slot.bag).."   /   "..L("Slot {1}",slot.slot) or L["Check your bags and the player."]
            ask(ink(c.red,L["Check return"]).."   /   "..itemTitle(d).."\n"..copy.."\n"..L("This copy came back after trading with {1}.",playerName(returned)).."\n"..where.."\n"..L["Check in game. Cancel the old award before you give it to someone else."],nil,discard,nil,delivery)
            return
        end
        if d.tradeConflict then
            ask(ink(c.red,L["Check who got it"]).."   /   "..itemTitle(d).."\n"..copy.."\n"..L("The trade with {1} is unclear. Expected {2}.",playerName(d.tradeConflict),expected).."\n"..L["Check in game. No award saved."],nil,discard,nil,delivery)
            return
        end
        if d.partner and d.partner~=award.player then
            ask(ink(c.red,L["Wrong partner"]).."   /   "..itemTitle(d).."\n"..copy.."\n"..L("Traded to {1}. Expected {2}.",playerName(d.partner),expected).."\n"..L["Check in game. No award saved."],nil,discard,nil,delivery)
            return
        end
        if unknown or (slot and slot.locked) then
            ask(itemTitle(d).."\n"..copy.."\n"..L["Bag data incomplete or item locked. Check again shortly."])
            return
        end
        if slot and award.player~=A.me then
            local _,block=A.tradeWindow(slot)
            local location=L("Bag {1}",slot.bag).."   /   "..L("Slot {1}",slot.slot)
            local title=d.partner and L["Check return"] or block
            local status=title and L["Still in your bags. Check in game before trading."]
                or L("This copy is still in your bags. Trade it to {1} first.",expected)
            ask((title and ink(c.red,title).."   /   " or "")..itemTitle(d).."\n"..copy.."\n"..location.."\n"..status,nil,discard,nil,delivery)
            return
        end
        if not slot and award.player==A.me then
            ask(ink(c.red,L["Original copy missing"]).."   /   "..itemTitle(d).."\n"..copy.."\n"..L["Check your bags before keeping this item."],nil,discard,nil,delivery)
            return
        end
        evidence=copy.."\n"..(award.nameOnly and ink(c.amber,L["The game shows only the name. Check that it is the right player."]).."\n"
            or d.partner and L("Traded to {1}.",expected).."\n" or receiptText)
    end
    local reason=reasonLabels[award.response] or L["Unknown"]
    if award.reserveCopy then reason=reason..(award.reserveCopy=="HR" and "    /    "..L["Reserved copy"] or "    /    "..L["Other copy"]) end
    if not A.exportable(award) then reason=reason.."    /    "..L["Only in your History"] end
    if award.handoff then
        reason=reason.."\n"..(A.handoffPending(award.response)==d and L["Confirm moves this player to the end of the list."] or L["The list changed. Your saved order stays as it is."])
    end
    ask(evidence..L("Confirm {1} received {2} in game?",playerName(award.player),itemTitle(d)).."\n"..ink(c.amber,reason),function()
        if d.award~=award then return false,L["This item changed. Check it again in Loot."] end
        local ok,msg,reason=A.verify(d)
        if reason=="unobserved" or reason=="missingReceipt" then
            local why=reason=="missingReceipt" and L["No clear loot message."] or award.nameOnly and L["The game shows only the name."] or L["The addon did not see this trade."]
            ask(why.."\n"..copy.."\n"..L("Did {1} tell you they have {2}? This saves the award as checked by hand.",playerName(award.player),itemTitle(d)),function()
                if d.award~=award then return false,L["This item changed. Check it again in Loot."] end
                return A.verify(d,true)
            end,nil,nil,delivery)
        end
        return ok,msg
    end,discard,nil,delivery)
end
-- Display only. One scan covers all copies until the next bag change.
-- Confirm always resolves the GUID again, even if this label is cached.
local bagPositions
local function bagSource(d)
    if not bagPositions or bagPositions[d]==nil then
        bagPositions=setmetatable({},{__mode="k"})
        for _,r in ipairs(A.tradeRows()) do
            local slot=r.location
            bagPositions[r.drop]=slot and r.state~="Check bags" and {label=L("Bag {1} · {2}",slot.bag,slot.slot),
                short=slot.bag..":"..slot.slot} or false
        end
    end
    local pos=bagPositions[d]
    return pos and pos.label or L["Check bags"],pos and pos.short or L["Bag"]
end
local queuePosition,queueFocus
local function offerRecovery(t)
    local d=A.db.held[t.id]
    if not d or t~=A.recovery or d.guid~=t.guid then
        if t==A.recovery then A.recovery=nil A.invalidate() end
        A.notice(L["Check the original bag copy."])
        return
    end
    local voters=t.named and L["Restore named council."] or t.leadersOnly and L["Master looter and leader vote."] or L["Assistants can vote."]
    local details=t.private and L["Resend private votes, notes and gear individually. Only public replies return."] or L["Share replies, notes, gear and votes again."]
    local n,v,a=count(t.replies),count(t.votes),0
    for _,target in pairs(t.votes) do if target=="!" then a=a+1 end end
    v=v-a
    local summary=L("{1} {1|reply|replies}",n)..(t.private and "" or "   /   "..L("{1} {1|vote|votes}",v))
    if not t.private and a>0 then summary=summary.."   /   "..L("{1} no vote",a) end
    ask(L("Resume {1}?",itemTitle(d)).."    "..bagSource(d).."\n"..summary.."    /    "..voters.."\n"..details,function()
        local ok,msg=A.resumeVote(t)
        if ok then
            queueFocus=d.id
            A.show("Loot")
            msg=L["Vote resumed. Select a player."]
        end
        return ok,msg
    end,{clear=function()
        if A.recovery~=t then return false,L["Saved vote unavailable."] end
        A.recovery=nil
        return true,L["Saved vote discarded. Check Settings before the next vote."]
    end})
end
local function startCouncil(d,bagPlan)
    if bagPlan then
        run(function()
            local ok,msg=A.startBagVote(bagPlan,d)
            if ok then
                queueFocus=d.id
                A.selectedRoll,A.offset=nil,0
                if tab~="Loot" then A.show("Loot") end
            end
            return ok,msg
        end)
        return
    end
    if A.checkingVote then A.notice(L["Wait for the saved vote check to finish."]) return end
    local ticket=A.recovery
    local function start()
        if ticket and (ticket~=A.recovery or ticket.roster~=A.councilRoster() or
            (d.slot and A.drops[d.slot]~=d)) then return false,L["The queue changed. Check Loot again."] end
        local ok,msg=A.open(d)
        if ok then
            queueFocus=d.id
            A.selectedRoll,A.offset=nil,0
            if tab~="Loot" then A.show("Loot") end
            if ticket then msg=L["New vote started. Saved replies discarded."] end
        end
        return ok,msg
    end
    if not ticket then run(start) return end
    local copy=d.source=="Bag" and ("    "..bagSource(d)) or ""
    local rules=ticket.named and L["The named council will not carry over."] or L["The saved item stays in Loot."]
    ask(L("Start a new vote for {1}?",itemTitle(d))..copy.."\n"..L["This discards the saved replies and votes."].."\n"..rules,start)
end
-- The game can reuse a numeric roll ID. Bind navigation to the exact
-- drop and keep the council's scroll separate from the claims list.
local selectedCopy,rollReturn,countdown
local function selectRoll(d)
    if A.rolls[d.roll]~=d or d.deadline and d.deadline<=GetTime() then
        A.notice(L["Roll ended. Check the current loot list."])
        A.refresh()
        return
    end
    if A.active and not selectedCopy then
        rollReturn={id=A.active.viewId or A.active.id,host=A.active.host,offset=A.offset}
    end
    selectedCopy,A.selectedRoll,A.offset=d,d.roll,0
    A.refresh()
end
local function rollList()
    local list,now={},GetTime()
    for _,d in pairs(A.rolls) do
        if not d.deadline or d.deadline>now then list[#list+1]=d end
    end
    table.sort(list,function(a,b)
        if a.deadline==b.deadline then return a.roll<b.roll end
        return (a.deadline or math.huge)<(b.deadline or math.huge)
    end)
    return list
end
-- Summarize distinct saved winners once per item per paint. Slot eligibility
-- is checked when council opens. A copy for a non-winner can't use up a pick.
local function councilHint(items,id,deliveries,cache)
    if cache[id] then return cache[id] end
    local delivery=deliveries[id]
    local result={}
    cache[id]=result
    if delivery and delivery.conflict then result.short=ink(c.red,L["Not handed over"]) return result end
    if A.db.stale then
        result.short=ink(c.amber,L["Update picks"])
        result.detail=ink(c.amber,L["Refresh picks on oxm.gg"])
        result.tip=L["Import a fresh council list from oxm.gg before relying on these picks."]
        if not A.host() or not A.itemAwards(id) then return result end
    end
    local seen,left,pending,repeatCount,blocked={},0,0,0,0
    for _,claim in ipairs(items) do
        if claim.origin~="LC" then break end
        local n=A.resolve(claim.name)
        local key=A.key(n or claim.name)
        if not seen[key] then
            seen[key]=true
            if A.db.stale then
                if n and A.sameAward(n,id) then repeatCount=repeatCount+1 end
            elseif n and delivery and delivery.copies[n] then pending=pending+1
            elseif not n or A.unavailable(n) then blocked=blocked+1
            elseif A.sameAward(n,id) then repeatCount=repeatCount+1
            else
                left=left+1
                if #items>5 and left<=4 then
                    result.preview=result.preview or {}
                    result.preview[left]=claim
                end
            end
        end
    end
    if A.db.stale then
        if repeatCount>0 then
            result.detail=ink(c.amber,L("{1} {1|player|players} got this item · 7d",repeatCount))
            result.tip=result.tip.." "..L["Everyone > Item awards shows who got it on this character, across raids."]
        end
        return result
    end
    local total=delivery and delivery.total or 0
    if left>0 and (total>0 or repeatCount>0 or blocked>0) then
        local label=L("{1} {1|pick|picks} left",left)
        local note=total>0 and L("{1} to hand over",total) or blocked>0 and L("{1} to check",blocked)
            or L("{1} {1|repeat|repeats}",repeatCount)
        result.short=ink(c.you,label)
        result.detail=ink(c.amber,label.." · "..note)
        result.tip=L("Council picks in the group who did not get one yet: {1}. Start the vote to see who can get it.",left)
    elseif blocked>0 then result.short=ink(c.amber,L["Check picks"])
    elseif pending>0 then result.short=ink(c.amber,L("{1} to hand over",total))
    elseif repeatCount>0 then result.short=ink(c.amber,L["Check picks"])
    else result.short=ink(c.you,L["Council pick"]) end
    return result
end
local function queue(d,pending,preview,cache)
    local items,hard,splitIssue=A.dropClaims(d)
    if d.slot and items[1] and items[1].origin=="LC" then cache.hasSlots=true end
    local state=d.roll and "ROLL" or d.award and (d.source=="Bag" and d.award.player~=A.me and "TRADE" or "VERIFY") or d.source:upper()
    local icons={ROLL="dices",MASTER="swords",BAG="backpack",TRADE="handshake",VERIFY="badge-check"}
    -- Internal states stay stable for tests and sync; players read these words.
    local words={ROLL=L["Roll now"],MASTER=L["Start vote"],BAG=L["In bags"],TRADE=L["Trade it"],VERIFY=L["Check it"]}
    local display=icon(icons[state],16).."  "..ink(d.award and c.mint or c.amber,words[state] or state)
    local hint=d.award and playerName(d.award.player) or hard and ink(c.red,A.hardLabel(d.item,L["Hard reserve"])) or #items==1 and L["1 wish"] or #items>0 and L("{1} wishes",#items) or ink(c.dim,L["Nobody"])
    if splitIssue and not d.award then hint=ink(c.amber,L[splitIssue]) end
    local summary
    if not d.award and not hard and items[1] and items[1].origin=="LC" then
        summary=councilHint(items,d.item,pending,cache)
        hint=summary.short
    end
    local source=d.partner and ink(d.partner==d.award.player and c.mint or c.red,d.partner) or d.roll and L("Roll #{1}",d.roll) or d.slot and L("Slot {1}",d.slot) or d.boss or "—"
    if d.source=="Bag" and d.guid and not d.partner and not A.demo then source=d.tradeConflict and ink(c.red,L["Check who got it"]) or bagSource(d) end
    local changed=A.recipientChanged(d.award)
    local conflict=changed or d.returnedFrom or d.receipt and d.award and d.receipt~=d.award.player
    if d.award and d.award.partnerChanged then
        display=icon("x",16).."  "..ink(c.red,L["Problem"])
        source=ink(c.red,L["Partner changed"])
    elseif d.returnedFrom then
        display=icon("x",16).."  "..ink(c.red,L["Problem"])
        source=ink(c.red,L["Check return"])
    elseif conflict then
        display=icon("x",16).."  "..ink(c.red,L["Problem"])
        source=ink(c.red,changed and L["Player changed"] or d.receipt)
    elseif d.award and d.award.nameOnly then source=ink(c.amber,L["Name only"])
    elseif d.receipt then source=ink(c.mint,L["Loot chat"])
    elseif d.direct then source=ink(c.amber,A.waitingReceipt(d) and L["Waiting"] or L["Manual"]) end
    local order=cache.order[d]
    if order and d.source=="Bag" then
        local _,position=bagSource(d)
        source=ink(c.mint,(order==1 and L["Next"] or tostring(order)).." · "..position)
    elseif order then source=ink(c.mint,order==1 and L("Next #{1}",d.slot) or order.." · "..L("Slot {1}",d.slot)) end
    if preview then
        local copies,issue=A.pendingCopies(d.item,pending)
        A.inspect(f,d,{claims=items,hard=hard,source=source,selected=d.id==queueFocus,copies=copies,conflict=issue,lc=summary,splitIssue=splitIssue})
    end
    local ticket=A.recovery
    local resume=ticket and ticket.id==d.id and not d.award
    if resume then display=icon("refresh-cw",16).."  "..ink(c.you,L["Continue"]) end
    local function pick()
        if resume then offerRecovery(ticket)
        elseif d.roll then selectRoll(d)
        elseif d.award then queueFocus=d.id verify(d)
        else startCouncil(d) end
    end
    line(display,W.item(d.item,24).."   "..itemTitle(d),hint,ink(c.quiet,source),pick,
        d.returnedFrom and L("This copy returned after trading with {1}. Check it before you give it to someone else.",d.returnedFrom)
            or changed and L["This is not the same player anymore. Check in game."] or conflict and (L("Loot went to {1} instead of {2}.",d.receipt,d.award.player)) or d.award and L["Check that the player has it, then save the award."] or summary and summary.tip or d.title,
        d.award and not conflict and c.forest or preview and c.charcoal or nil,d.item,
        (resume and "RESUME" or state).."/"..d.id)
    local row=lines[#lines]
    row.copy,row.preview=d,preview
    row.view=function()
        queueFocus=d.id
        A.refresh()
    end
end
local function ordered(tbl,list)
    local keys={}
    for k in pairs(tbl) do keys[#keys+1]=k end
    table.sort(keys)
    for _,k in ipairs(keys) do list[#list+1]=tbl[k] end
end
-- Loot shares the tab with council and group rolls. Remember copies, not
-- item IDs or slot numbers, so a new window cannot inherit an old scroll.
local function queuePage(list,pending,queued)
    f.inQueue=true
    f.total=#list
    if queuePosition then
        A.offset=0
        if queuePosition.db==A.db and queuePosition.scrolled then
            local best=visible+1
            for i,d in ipairs(list) do
                local rank=queuePosition.ranks[d.id]
                if rank and rank<best then
                    A.offset=math.max(0,i-rank)
                    best=rank
                    if best==1 then break end
                end
            end
        end
    end
    -- Only explicit navigation may reveal a queued copy. Background arrivals
    -- must leave the visible rows anchored to the user's scroll position.
    if f.revealVote and f.revealVote==queued[1] then
        for i,d in ipairs(list) do
            if d==f.revealVote then
                if i<=A.offset or i>A.offset+visible then A.offset=i-1 end
                break
            end
        end
    end
    A.offset=math.min(A.offset,math.max(0,#list-visible))
    local last=math.min(#list,A.offset+visible)
    if queuePosition and queuePosition.db~=A.db then queueFocus=nil end
    queuePosition={db=A.db,scrolled=A.offset>0,ranks={}}
    local preview=A.offset+1
    for i=preview,last do
        local d=list[i]
        queuePosition.ranks[d.id]=i-A.offset
        if d.id==queueFocus then preview=i end
    end
    if list[preview].id~=queueFocus then queueFocus=nil end
    -- Let the user reach time-sensitive rolls and pending deliveries
    -- without moving the rows automatically when a new one arrives.
    for i,d in ipairs(list) do
        if (i<=A.offset or i>A.offset+visible) and (d.roll or d.award) then
            local target=math.min(i-1,#list-visible)
            f.queueJump.oxAction="Loot/find/"..d.id
            W.bind(f.queueJump,d.roll and L["Find group roll"] or L["Find award"],function()
                queuePosition,A.offset,queueFocus=nil,target,d.id
                A.refresh()
            end,c.active,L("Show the page with {1}.",d.title))
            break
        end
    end
    local cache={order={}}
    for i,d in ipairs(queued) do cache.order[d]=i end
    for i=A.offset+1,last do queue(list[i],pending,i==preview,cache) end
    -- Check the import index for offscreen picks without resolving claims
    -- or allocating an empty claim list for every unseen drop on each paint.
    local loot=A.db.loot
    if not cache.hasSlots and loot and not loot.splitChanged and A.master and A.window and #list>visible then
        for i,d in ipairs(list) do
            if (i<=A.offset or i>last) and d.slot and d.splitScope==loot.planScope then
                local claims=loot.items[tostring(d.item)]
                if claims and claims[1] and claims[1].origin=="LC" then cache.hasSlots=true break end
            end
        end
    end
    if cache.hasSlots and A.master and A.window and A.host() then
        action(12,L["Council picks"],A.compareSlots,nil,c.raised,L["See which council pick can get which slot."])
    end
    return list[preview]
end
function A.settings.toggleJunk()
    A.db.junk=not A.db.junk
    A.notice(A.db.junk and L["From the next window. In a raid only the master looter picks up, with a current loot list."] or L["Auto-loot disabled."])
    A.refresh()
end
function A.settings.toggleAlerts()
    A.db.tradeAlerts=not A.db.tradeAlerts
    A.watchTrades(true)
    A.owed.changed()
    A.refresh()
    A.notice(A.db.tradeAlerts and L["You get a message 30, 10 and 1 minute before the trade time ends."] or L["Trade reminders off."])
end
local function junkAction()
    A.settings.shortcut(actions[2],"junk",L["Junk loot"],A.db.junk,A.settings.toggleJunk,
        L["Pick up grey and white loot nobody wishes for, below the loot threshold, from the next window. In groups this works only for the master looter with a current loot list."])
end
function A.sweepChanged(skipsChanged)
    if tab=="AutoLoot" or (skipsChanged and tab=="Loot" and not A.active) then A.invalidate() end
end
function A.skipPrompt(id,done)
    if not id or id<1 or id>99999999 or id%1~=0 then A.notice(L["Use /oxr skip followed by an item ID or link."]) return end
    local db=A.db
    local remove=db.skipItems and db.skipItems[id]
    local claims,hard=A.claims(id)
    local prompt=remove and L["Treat this item like any other again from the next window?"]
        or L["Skip this item from the next window if nobody wishes for it? Legendary and higher items still get reviewed."]
    if not remove and (hard or #claims>0) then
        prompt=L["Skip this item later if nobody wishes for it? Right now it has a wish or reserve, so you still get asked."]
    end
    ask("#"..id.."    "..ink(W.itemColor(id),A.itemName(id)).."\n"..prompt,function()
        if db~=A.db then return false,L["Character changed."] end
        db.skipItems=db.skipItems or {}
        if db.skipItems[id]~=remove then return false,L["Skip list changed. Check this item again."] end
        if remove then db.skipItems[id]=nil
        elseif count(db.skipItems)>=200 then return false,L["Remove an item first. Limit 200."]
        else db.skipItems[id]=true end
        if done then done() end
        return true,L(remove and "#{1} restored." or "#{1} added to skips. Applies to future loot windows.",id)
    end)
end
local qualityNames=A.settings.qualityNames
local function qualityName(q)
    return ink(W.itemColor(nil,q),L[qualityNames[q] or "Unknown"])
end
local function otherLootAddons()
    local loaded=C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    if not loaded then return N"Unknown" end
    local names={}
    if loaded("Gargul") then names[#names+1]="Gargul" end
    if loaded("RCLootCouncil") or loaded("RCLootCouncil_Classic") then names[#names+1]="RCLC" end
    if loaded("LootReserve") then names[#names+1]="LootReserve" end
    if loaded("SimpleLootCouncil") then names[#names+1]="SLC" end
    if #names>0 then return table.concat(names," + ") end
end
function A.settings.openVoters()
    offsets.Voters=0
    f.voterFilter=nil
    -- Roster rebuilds replace the officer table. Keep this one just for
    -- sorting so a promotion or demotion updates the same row in place.
    f.voterOrder=A.officers
    A.show("Voters")
end
local ui={header=header,action=action,blank=blank,columns=columns,line=line,ask=ask,run=run,person=playerName,quality=qualityName,addons=otherLootAddons}
function ui.route(route)
    if route=="Voters" then return A.settings.openVoters end
    if route=="Personal" then return function() A.show("Settings","junk") end end
    if route then return function() A.show(route) end end
end
local function showSettings() A.settings.draw(f,ui) end
local function showFilters()
    local db=A.db
    f.listX,f.listTop,f.listWidth=A.settings.filters(f,ui)
    visible=math.floor((602-f.listTop)/34)
    cols={12,90,300,470}
    local ids={}
    for id in pairs(db.skipItems or {}) do ids[#ids+1]=id end
    table.sort(ids)
    f.total=#ids
    A.offset=math.min(A.offset,math.max(0,f.total-visible))
    for i=A.offset+1,math.min(f.total,A.offset+visible) do
        local id=ids[i]
        local reason=A.skipProtection(id)
        line("#"..id,ink(W.itemColor(id),A.itemName(id)),reason and ink(c.mint,L("Kept: {1}",L[reason])) or ink(c.quiet,L["Skipped"]),
            ink(c.amber,L["Queue again"]),function() A.skipPrompt(id) end,nil,c.base,id)
    end
end
local function recheckAction(i,ticket)
    action(i,L["Recheck loot"],function() run(function() return A.recheckLoot(ticket) end) end,"refresh-cw",c.active,
        L["Check the remaining slots. No items will be picked up or awarded."])
end
local function showAutoLoot()
    local scan=A.sweep
    local skipped,ready,pending=A.filteredCount(scan)
    local canRestore=skipped>0 and not A.pending and A.master and A.liveHost() and not A.demo
    header(L["Loot check"],A.db.loot and A.db.loot.hostChanged and L["Check who got the last items and import fresh council picks. Queuing a drop does not award it."]
        or canRestore and pending>0 and (L("Queue ready checks {1} of {2} drops again. Queue once adds one copy, even if skipped.",pending,ready))
        or canRestore and ready>0 and (L("Queue ready adds {1} for review. Queue once adds a single copy, even if skipped.",ready))
        or scan and scan.mode=="off" and L["The loot queue is off for this window. Change the loot filters, then open the loot again."]
        or canRestore and L["Select an item to change future skips. Queue once brings back just that copy for review."]
        or L["Select an item to change future skips. A cleared slot does not show who got the item."],
        scan and ink(c.mint,L("{1} requested",scan.requests).."    /    "..L("{1} cleared",scan.cleared)) or "")
    action(1,L["Loot queue"],function() A.show("Loot") end,"chevron-left")
    junkAction()
    action(3,L["Import"],function() A.show("Import") end,"clipboard-paste")
    action(4,L["Loot filters"],function() A.show("Filters") end)
    if scan and scan.recheck and A.window and not A.demo then
        recheckAction(5,scan.recheck)
    elseif canRestore and (ready>0 or scan.mode~="ask") then
        action(5,ready>0 and L["Queue ready"] or L["Queue skipped"],function()
            local _,message=A.restoreFiltered(scan)
            A.notice(message)
            A.refresh()
        end,nil,c.active,pending>0 and L["Check filters again. Drops still missing item data stay here for review."]
            or ready>0 and L("Add {1} for review. Skipped items stay out of the queue.",ready)
            or L("Put {1} skipped items back in the queue once. This does not award them.",skipped))
        actions[5].oxAction="AutoLoot/restore/"..scan.serial..(ready>0 and "/ready/"..ready or "/all")
    end
    if not scan or #scan==0 then
        blank("backpack",L["No items to review"],L["Open a loot window to see how each slot was handled."])
        return
    end
    columns(L["Slot"],L["Item"],L["What happened"],L["Why"],canRestore and 716 or 828,{12,66,302,435})
    for i,r in ipairs(scan) do
        local color=r.state=="Cleared" and c.mint or r.state=="Skipped" and c.dim or c.amber
        local glyph=r.texture and icon(r.texture,23) or r.item and W.item(r.item,23) or icon("inbox",20)
        local id=r.item
        local stale=scan.invalid and r.council and not A.drops[i]
        local reason=r.unsettled and L["Check in game who got this"] or r.removed and L["Slot removed"]
            or scan.recheck and L["Waiting for a new vote"] or L["Leadership changed"]
        if not stale then
            reason=r.reason
            if (r.state=="Review" or r.state=="Master" and A.drops[i]) and not r.removed then
                reason=A.skipProtection(id,r.quality) or (r.override and L["Queued once"]) or reason
            end
        end
        line(ink(c.dim,("%02d"):format(i)),glyph.."   "..ink(W.itemColor(id,r.quality),r.title),
            ink(color,L[stale and "Interrupted" or r.state]),ink(c.quiet,L[reason]),id and function() A.skipPrompt(id) end,r.title,r.state=="Cleared" and c.forest or nil,id)
        if canRestore and r.filtered then
            local slot,entry=i,lines[#lines]
            entry.restoreKey="AutoLoot/restore/"..scan.serial.."/"..slot
            entry.restoreTip=L("Queue slot {1} for council. Keeps your filters and awards nothing.",slot)
            entry.restore=function()
                local _,message=A.restoreFiltered(scan,slot)
                A.notice(message)
                A.refresh()
            end
        end
    end
end
-- Freeze the original slot order for this visit. A duplicate leaving the
-- corpse must never move a different decision under a second click.
local holdList,bagReview
local function pickupAction(index)
    local list=A.pickupReviews()
    if not list[1] then return end
    action(index,#list>1 and L["Review pickups"] or L["Review pickup"],function()
        bagReview=list
        offsets.Bags=0
        A.show("Bags")
    end,"backpack",c.active,#list>1 and (L("Check {1} unconfirmed pickups.",#list)) or (L("Check new copies of item #{1}. Nothing was awarded.",list[1].item)))
    return true
end
local function startHold()
    local drops={}
    ordered(A.drops,drops)
    if not A.window or not A.liveHost() or #drops==0 then A.notice(L["Open master loot first."]) return end
    holdList={scan=A.sweep,db=A.db}
    for _,d in ipairs(drops) do holdList[#holdList+1]={drop=d,slot=d.slot} end
    offsets.Hold=0
    A.show("Hold")
end
local function showHold()
    local list=holdList
    local current=A.window and list.scan==A.sweep and list.db==A.db and A.master and A.liveHost()
    local pause=A.councilReview or A.loadingCouncil
    local done=0
    for _,entry in ipairs(list) do
        if entry.drop.guid and A.db.held[entry.drop.id]==entry.drop then done=done+1 end
    end
    local hint=done==#list and L["Check trade timers in Trades. Open the item in Loot when you are ready to vote."]
        or not current and L["This loot window closed or the master looter changed. Return to Loot queue for current drops."]
        or pause and L["Voting waits. Check who votes in Settings."]
        or A.pending and L["Waiting for the game to confirm the slot and the new bag copy."]
        or L["Select a slot to put one copy in your bags. You can start the vote later."]
    header(L["Assign later"],hint,ink(c.mint,L("{1} / {2} collected",done,#list)))
    columns(L["Source"],L["Item"],L["Priority"],L["Action"],828,{12,108,458,645})
    local deliveries,cache=A.deliveryIndex(),{}
    f.total=#list
    for i=A.offset+1,math.min(A.offset+visible,#list) do
        local entry=list[i]
        local d,slot=entry.drop,entry.slot
        local items,hard,splitIssue=A.dropClaims(d)
        local lc=items[1] and items[1].origin=="LC"
        local summary=lc and not hard and councilHint(items,d.item,deliveries,cache)
        local claim=hard and ink(c.red,A.hardLabel(d.item,L["Hard reserve"])) or summary and (summary.detail or summary.short)
            or #items>0 and L("{1} {1|wish|wishes}",#items) or ink(c.quiet,L["Open"])
        local state,pick,tip,color
        if d.guid and A.db.held[d.id]==d then
            state,color=ink(c.mint,L["Collected"]),c.forest
        elseif A.pending and A.pending.d==d then state=L["Waiting"]
        elseif not current or A.drops[slot]~=d then state=ink(c.dim,L["Unavailable"])
        elseif splitIssue then state,claim=L["Review in Loot"],ink(c.amber,L[splitIssue])
        elseif hard then state=L["Review reserve"]
        elseif pause or A.active or A.pending then state=L["Paused"]
        else
            local guard,warning=A.directOnly(d)
            if guard then state,tip=L["Direct only"],guard
            elseif not A.masterCopy(d) then state=L["Check slot"]
            else
                local priorities=A.db.loot
                state=ink(c.amber,L["Move to bags"])
                tip=warning or L["Review this copy before moving it to your bags."]
                pick=function()
                    ask(L("Slot {1}",slot).."  •  "..itemTitle(d).."  #"..d.item.."\n"..L["Move to your bags for later?"].." "..(warning or L["Check first who you can trade it to."]),function()
                        return A.holdDrop(d,list.scan,slot,priorities,warning)
                    end)
                end
            end
        end
        line(L("Slot {1}",slot),W.item(d.item,24).."   "..itemTitle(d),claim,state,pick,tip or d.title,color,d.item,"hold/"..d.id)
    end
    action(1,L["Loot queue"],function() A.show("Loot") end,"inbox",c.active)
    action(2,L["Trades"],function() A.show("Trades") end,"handshake")
    if A.host() then pickupAction(3) end
end
function A.openVotePlan(sweep)
    if not A.canPlanVotes(sweep) then A.refresh() return end
    f.nextSweep,f.nextRound,offsets.NextVote=sweep,nil,0
    A.show("NextVote")
end
local function showQueue()
    local pickup=A.host() and A.pickupReview()
    local recheck=not A.demo and A.window and A.sweep and A.sweep.recheck
    local num=count(A.rolls)+count(A.drops)+count(A.db.held)
    local skipped,ready=A.filteredCount(A.sweep)
    local review=A.councilReview or (A.hostRules and A.hostRules.review)
    local rules=A.host() and A.councilDefaults() or A.hostRules
    local checking=A.checkingRules()
    local mode=checking and ink(c.amber,L["Checking the voting rules"]) or review and ink(c.amber,L["Check who votes"]) or rules and A.policy and L["Named council"]
        or rules and (rules.leadersOnly and L["Master looter and leader vote"] or L["Assistants can vote"]) or L["Voting rules arrive with the round"]
    if rules and not review then
        if rules.private then mode=mode.."    /    "..L["Private votes"] end
        if (A.policy or rules).noSelf then mode=mode.."    /    "..L["No self-votes"] end
    end
    local badge=ink(c.mint,icon("users",16).."  "..L("{1} in group",count(A.units)))
    if A.host() and not A.demo and IsInGroup() then
        local label,warning=A.announcementIndicator()
        badge=ink(warning and c.amber or c.quiet,label).."    "..badge
    end
    header(L["Loot queue"],A.controller and L["Master looter"].."   "..playerName(A.controller).."     /     "..mode or L["Waiting for a group"],badge)
    if num>0 then
        columns(L["Next step"],L["Item"],L["Wanted by"],L["From"],492,{8,120,288,407})
        local pending=A.deliveryIndex()
        local list=rollList()
        ordered(A.drops,list)
        ordered(A.db.held,list)
        if #list==0 then blank("dices",L["Roll ended"],L["Waiting for the game result."]) return end
        local bags=next(A.db.held) and A.bagVotePlan(nil)
        local queued=bags and A.bagVotes(bags,nil) or A.queuedVotes()
        local staged=queued[1]
        local preview=queuePage(list,pending,queued)
        local sweep=A.sweep
        if bags or next(A.drops) and A.canPlanVotes(sweep) then
            W.position(f.sub,22,84,686,25)
            W.position(f.queueNext,718,84,132,25)
            f.queueNext.oxAction="Loot/planVotes/"..tostring(bags or sweep)
            W.bind(f.queueNext,L["Plan votes"],function()
                if not bags then A.openVotePlan(sweep) return end
                if A.bagVotePlan(nil)~=bags then A.refresh() return end
                f.nextBags,offsets.NextVote=bags,0
                A.show("NextVote")
            end,c.raised,bags and L["Plan council votes for unassigned bag copies. Only you see this list."]
                or L["Choose the order of the master drops before starting a vote. Only you see this list."])
        end
        if preview.roll then countdown(preview) end
        local hint=A.checkingVote and L["Checking saved vote…"]
            or checking and L["Waiting for the previous master looter."]
            or review and (A.host() and L["Choose Review rules to check who votes."] or L["Waiting for council rules."])
            or A.recovery and L["Review the saved vote first."]
            or preview.roll and L["Click Roll now to choose need, greed or pass."]
            or preview.award and L["Click Check it once the player has it."]
            or f.queueJump.bound and L["Another action is offscreen."]
            or preview.slot and L["Click Start vote to ask the raid."]
            or L["Select a copy to review it."]
        if staged then
            local label=(bags and bagSource(staged) or L("Slot {1}",staged.slot)).."   /   "..staged.title
            local id=(bags and tostring(bags).."/" or "")..staged.id
            f.clearNext.oxAction="Loot/clear/"..id
            W.bind(f.clearNext,L["Clear next"],function()
                if bags and A.bagVotes(bags,nil)[1]==staged or not bags and A.nextVote()==staged then
                    if bags then A.changeBagVotes(bags,nil,"remove",staged)
                    else A.dequeueVote(staged) end
                    local following=bags and A.bagVotes(bags,nil)[1] or A.nextVote()
                    if following then queueFocus,f.revealVote=following.id,following end
                end
                A.refresh()
            end,c.raised,L("Remove {1} from the vote order. The item stays in Loot.",label))
            if not (review or checking or A.pending or A.recovery or A.checkingVote or A.loadingCouncil) then
                f.startNext.oxAction="Loot/start/"..id
                W.bind(f.startNext,L["Start next vote"],function()
                    if bags then startCouncil(staged,bags)
                    elseif A.canPlanVotes(sweep) and A.nextVote()==staged then startCouncil(staged)
                    else A.refresh() end
                end,c.primary,L("Start a fresh vote for {1}.",label))
                hint=ink(c.mint,#queued>1 and L("{1} queued",#queued).."   /   " or L["Next"].."   /   ")..label
            end
        end
        f.detail:SetWidth(240)
        W.text(f.detail,ink(c.quiet,hint))
        f.detail:Show()
    else
        queuePosition,A.offset,queueFocus=nil,0,nil
        if checking then
            blank("refresh-cw",L["Checking rules"],L["Waiting for the previous master looter to confirm voting access and privacy."])
        elseif review then
            blank("settings",L["Check who votes"],A.host() and L["Choose Review rules below and check who may vote. Then votes can start."] or L["The master looter has to check who may vote. You do not need to do anything."])
        elseif recheck then
            blank("refresh-cw",L["Leadership changed"],L["Choose Recheck loot, then select a drop for a fresh vote."])
        elseif ready>0 then
            blank("inbox",L["Drops waiting for you"],L["Open Loot check to queue one drop or all of them."])
        elseif skipped>0 then
            blank("inbox",L["Loot skipped"],L["Open Loot check to queue skipped items before the loot window closes."])
        elseif pickup then
            local n=#A.pickupReviews()
            if n>1 then blank("backpack",L("{1} unconfirmed pickups",n),L["Choose Review pickups to check new copies. No awards were recorded."])
            else blank("backpack",L("Check pickup #{1}",pickup.item),L["Choose Review pickup to check new copies. No award was recorded."]) end
        elseif A.sheets.current() then
            blank("inbox",L["Replies requested"],L["Open Reply sheet below to answer for the next drops."])
        elseif A.master and A.host() and (A.window and A.sweep and A.sweep.mode or A.queueMode())=="off" then
            blank("inbox",L["Loot queue off"],L["Choose Ask me or Automatic in Settings before you open the next corpse."])
        else
            blank("inbox",L["Ready for the next drop"],A.host() and L["Open loot, wait for a group roll or use Browse bags to queue an item."] or L["Open Loot when a new item arrives to respond or roll."])
        end
    end
    action(1,L["Import"],function() A.show("Import") end,"clipboard-paste")
    junkAction()
    if not A.demo then
        W.bind(f.teamToggle,L["Trades"],function() A.show("Trades") end,c.raised,L["See items in your bags and who gets them."])
        W.bind(f.zoom,skipped>0 and L("Loot check ({1})",skipped) or L["Loot check"],function() A.show("AutoLoot") end,
            skipped>0 and c.active or c.raised,L["Review the latest loot window and queue skipped items."])
    end
    if A.host() and not A.demo then
        if next(A.drops) and not review and not A.loadingCouncil then
            f.collect.oxAction="Loot/collect"
            W.bind(f.collect,L["Assign later"],startHold,c.raised,L["Collect individual master drops without starting votes."])
        end
        if not pickupAction(3) then action(3,L["Browse bags"],function() A.show("Bags") end,"backpack") end
    end
    if recheck then
        recheckAction(4,recheck)
    elseif A.demo then action(4,L["Loot settings"],function() A.show("Settings") end,"settings")
    else action(4,L["Sync"],A.request,"refresh-cw") end
    local ticket=A.recovery
    if review and A.host() then
        action(5,checking and L["Loot settings"] or L["Review rules"],function() offsets.Settings=0 A.show("Settings") end,"settings",checking and c.raised or c.primary)
    elseif ticket then
        action(5,L["Resume vote"],function() offerRecovery(ticket) end,"refresh-cw",c.primary,L["Review the interrupted vote. Starting another decision clears it."])
    elseif ready>0 and A.host() then
        action(5,L["Review drops"],function() A.show("AutoLoot") end,"inbox",f.startNext.bound and c.active or c.primary)
    elseif A.policy and A.host() then
        action(5,L["View voters"],A.settings.openVoters,"users")
    else action(5,A.demo and L["End practice"] or L["Practice"],A.toggleDemo,"play") end
end
function A.bagsChanged()
    bagPositions=nil
    if tab=="Hold" or tab=="Bags" or tab=="Trades" or tab=="Readiness" or f and f.nextBags
        or (tab=="Loot" and (not A.active or A.active.source=="Bag") and next(A.db.held)) then A.invalidate() end
end
local tradeRefresh,tradeCells
local function tradeTime(duration)
    if not duration then return ink(c.quiet,L["Check in game"]) end
    local seconds=A.tradeSeconds(duration)
    if seconds and seconds<=1800 then
        return ink(seconds<=600 and c.red or c.amber,"!  "..duration)
    end
    return ink(c.pearl,duration)
end
-- Leave row callbacks, pressed state and the open tooltip alone while a
-- clock ticks. Bag events and changes in eligibility still repaint the list.
local tickTrades
local function scheduleTrades()
    if tradeRefresh or not next(tradeCells) then return end
    local delay=10
    for _,cell in pairs(tradeCells) do
        delay=math.min(delay,A.tradeSeconds(cell.duration) or 10)
    end
    tradeRefresh=true
    C_Timer.After(delay,tickTrades)
end
tickTrades=function()
    tradeRefresh=nil
    -- Reply review keeps the bag queue for Back, but reuses its cells for reply totals.
    if tab~="Trades" and tab~="Bags" and not (tab=="NextVote" and f.nextBags) then return end
    if not shell:IsShown() or not next(tradeCells) then return end
    if not (InCombatLockdown and InCombatLockdown()) then
        for i,cell in pairs(tradeCells) do
            local slot=cell.slot
            if A.bagGUID(slot.bag,slot.slot)~=cell.guid then A.refresh() return end
            local duration,block=A.tradeWindow(slot)
            if block~=cell.block then A.refresh() return end
            if duration~=cell.duration then
                cell.duration=duration
                W.text(rows[i].cells[cell.column or 3],tradeTime(duration))
                rows[i].tip=cell.tip..(duration and "   /   "..duration or "")
            end
        end
    end
    scheduleTrades()
end
local function showTrades()
    tradeCells={}
    local pending=f.tradeList or A.sortByTime(A.tradeRows())
    f.tradeList=pending
    local level,message,who,session=A.tradeStatus()
    local hint=L["Select an item to start a vote or to check if it is handed over."]
    if who and not message then
        hint=L["You have nothing to hand over to this player. Check who you are trading with."]
        for _,r in ipairs(pending) do
            if r.player==who then
                hint=L["Check that this player can get it, and the exact copy, before accepting."]
                break
            end
        end
    end
    header(L["Trades"],message or hint,
        who and icon("handshake",16).."  "..who or ink(c.mint,L("{1} held",#pending)))
    if message then W.text(f.sub,ink(level=="match" and c.mint or level=="stop" and c.red or c.amber,message)) end
    action(1,L["Loot queue"],function() A.show("Loot") end,"chevron-left")
    action(2,L["Refresh bags"],A.refresh,"refresh-cw")
    if A.host() then action(3,L["Browse bags"],function() A.show("Bags") end,"backpack") end
    action(4,L["History"],function() A.show("History") end,"history")
    if not A.demo then
        A.settings.shortcut(actions[5],"trade",L["Reminders"],A.db.tradeAlerts,A.settings.toggleAlerts,
            L["A message 30, 10 and 1 minute before the trade time ends. Only for this character, never in a fight."])
    end
    if #pending==0 then
        A.search.reset("trades")
        f.tradePartner=nil
        blank("handshake",L["No items held for later"],L["Choose Assign later on a master drop or queue a copy from your bags."])
        return
    end
    local all=#pending
    local matches,_,_,filtered=A.search.list(f,"trades",pending,nil,nil,A.db)
    pending=matches
    if f.tradeSession~=session or f.tradeWho~=who then f.tradePartner=nil end
    f.tradeSession,f.tradeWho=session,who
    if who then
        if not f.partnerOnly then f.partnerOnly=W.button(f,530,515,145,29,"",nil,nil,13) end
        A.settings.shortcut(f.partnerOnly,"partner/"..session.."/"..who,L["Partner only"],f.tradePartner,function()
            local _,_,name,current=A.tradeStatus()
            if name~=who or current~=session then A.refresh() return end
            f.tradePartner=not f.tradePartner
            A.offset=0
            A.refresh()
        end,L("Limit search results to {1} for this trade.",who))
    end
    if f.tradePartner then
        local selected={}
        for _,r in ipairs(pending) do if r.player==who then selected[#selected+1]=r end end
        pending=selected
    end
    if filtered or f.tradePartner then
        W.text(f.title,L["Trades"].."    "..ink(c.quiet,#pending.." / "..all))
        f.zoom.oxAction="Trades/reset"
        W.bind(f.zoom,L["Show all"],function()
            A.search.reset("trades")
            f.tradePartner=nil
            A.offset=0
            A.refresh()
        end,c.raised,L["Clear search and show every held copy."])
    end
    f.total=#pending
    A.offset=math.min(A.offset,math.max(0,#pending-visible))
    if #pending==0 then
        blank("handshake",L["No matching copies"],L["Choose Show all to clear the search and see every item."])
        return
    end
    columns(L["Bag · slot   /   award   /   item"],L["Goes to"],L["Time left"],L["Next step"],828,{12,314,503,653})
    for i=A.offset+1,math.min(#pending,A.offset+visible) do
        local source=pending[i]
        local r={state=source.state,order=source.order,player=source.player,drop=source.drop,location=source.location}
        local d,slot=r.drop,r.location
        local label=slot and (slot.bag.." · "..slot.slot) or "—"
        local duration,block
        if slot and not slot.locked and r.player~=A.me then
            duration,block=A.tradeWindow(slot)
        end
        local color=r.order<=2 and c.red or r.order<=4 and c.mint or c.amber
        local tip=d.title.."   /   "..(d.boss or L["Bag"]).."   /   "..d.guid
        if d.originSlot then tip=tip.."\n"..L("Original loot slot {1}",d.originSlot) end
        if slot then tip=tip.."\n"..L("Bag {1}",slot.bag).."   /   "..L("Slot {1}",slot.slot) end
        if r.state=="Checking bags" then tip=tip.."\n"..L["Trade complete. Waiting for the bag update before matching copies."] end
        local reason=d.award and d.award.response
        local kind=d.award and d.award.reserveCopy
        local tag=kind=="HR" and "HR / " or kind=="Other" and L["Other"].." / " or ""
        local why=reason and (tag..(reasonLabels[reason] or reason)) or ""
        if r.player then tip=tip.."\n"..L("Goes to {1}",r.player).."   /   "..why end
        if d.award and d.award.partnerChanged then tip=tip.."\n"..L["Trade partner changed. Check in game who got it."]
        elseif d.tradeConflict then tip=tip.."   /   "..L("Unclear trade with {1}",d.tradeConflict) end
        if d.returnedFrom then tip=tip.."\n"..L("Returned after trading with {1}",d.returnedFrom) end
        if d.partner then tip=tip.."   /   "..(d.award.nameOnly and L("Name only {1}",d.partner) or L("Traded to {1}",d.partner)) end
        if slot and not slot.locked and r.player~=A.me then
            tradeCells[i-A.offset]={slot=slot,guid=d.guid,duration=duration,block=block,tip=tip}
        end
        if duration then tip=tip.."   /   "..duration end
        if block then tip=tip.."   /   "..L("{1}. Check in game before trading.",block) end
        local ticket=A.recovery
        local resume=ticket and ticket.id==d.id and not d.award and r.order>2
        if resume then r.state=N"Resume vote" end
        local function pick()
            if d.award then verify(d) return end
            if resume then offerRecovery(ticket) return end
            if r.state=="Remove missing" then
                local origin=d.originSlot and L("Original loot slot {1}",d.originSlot).."   /   " or ""
                ask(L("Remove missing {1} from this queue?",itemTitle(d)).."\n"..ink(c.quiet,origin..d.guid).."\n"..L["No trade or award is saved."],function()
                    return A.removeMissing(d)
                end)
                return
            end
            startCouncil(d)
        end
        local timer=slot and r.player~=A.me and tradeTime(duration) or ink(c.quiet,"—")
        if block then
            timer=ink(c.red,block)
            if r.order>2 then r.state,r.order,color=r.player and N"Review award" or N"Check or keep",2,c.red end
        end
        local key=r.state=="Current partner" and A.offerKey(d)
        line(ink(c.dim,label).."   "..(reason and ink(c.amber,tag..L[reason]).."   " or "")..W.item(d.item,23).."  "..itemTitle(d),
            r.player and playerName(r.player) or ink(c.quiet,L["Nobody yet"]),timer,key and "" or ink(color,L[r.state]),pick,tip,
            r.order<=2 and c.selected or (r.order<=4 and c.forest or nil),d.item,r.state.."/"..d.guid)
        if key then
            if not message then W.text(f.sub,L["Add one copy at a time. Review and accept the trade in WoW."]) end
            local row=lines[#lines]
            row.offerKey=key
            row.offerTip=L("Place {1} from bag {2}, slot {3} in the trade with {4} ({5}). Review and accept in WoW.",d.title,slot.bag,slot.slot,r.player,why)
            if d.originSlot then row.offerTip=row.offerTip.."\n"..L("Original loot slot {1}",d.originSlot) end
            row.offer=function() run(function() return A.stageTrade(d,key) end) end
        end
    end
    scheduleTrades()
end
local function showBags()
    tradeCells={}
    local list,t
    if bagReview then
        local selected={}
        for _,v in ipairs(bagReview) do selected[v]=true end
        list={}
        for _,v in ipairs(A.pickupReviews()) do
            if selected[v] then list[#list+1]=v end
        end
        t=list[1]
    end
    local function finish()
        if list and A.pickupReview() then
            bagReview=A.pickupReviews()
            A.offset=0
            A.refresh()
        else A.show("Loot") end
    end
    action(1,L["Loot queue"],function() A.show("Loot") end,"chevron-left")
    if list then
        if not t or not A.host() then
            header(L["Review pickups"],L["Return to Loot to check current pickups."])
            blank("backpack",L["Review unavailable"],L["This review expired or the master looter changed."])
            return
        end
        if bagReview.dismiss then
            header(L["Dismiss a pickup"],L["Choose a review to remove. The item stays in your bags."])
            action(2,L["Back"],function() bagReview.dismiss=nil A.offset=0 A.refresh() end,"chevron-left")
            columns(L["Item"],L["Item ID"],L["Time"],L["Action"],nil,{12,442,558,664})
            f.total=#list
            A.offset=math.min(A.offset,math.max(0,#list-visible))
            for j=A.offset+1,math.min(#list,A.offset+visible) do
                local v=list[j]
                local name=A.clean(v.link:match("%[(.-)%]") or A.itemName(v.item),256)
                line(W.item(v.item).."   "..name,"#"..v.item,L.date("%H:%M:%S",v.at),L["Dismiss"],
                    function() A.dismissPickup(v) finish() end,name,nil,v.item,"dismiss-"..j)
            end
            return
        end
        if #list>1 then
            header(L["Review pickups"],L["Check the bag and slot. Each new copy appears once. Queueing starts no vote."],L("{1} to check",#list))
        else
            header(L("Review pickup #{1}",t.item),L[t.ambiguous and "Multiple copies possible." or "Pickup unconfirmed."].." "
                ..L["Only new matching copies appear here. Check the bag and slot before queueing."])
        end
        action(2,L["All bags"],function() bagReview=nil A.offset=0 A.refresh() end,"backpack")
        action(5,#list>1 and L["Dismiss one"] or L["Dismiss"],function()
            if #list>1 then bagReview.dismiss=true A.offset=0 A.refresh()
            else A.dismissPickup(t) finish() end
        end,"x",nil,L["Leave the item in your bags without queueing it."])
    else
        header(L["Queue a bag item"],L["Check first who you can trade it to. Locked and stacked items are not listed."])
    end
    local items=A.bagChoices(list)
    if #items==0 then
        if t then blank("backpack",L["No new copy yet"],L["Check your bags. Locked, stacked and previously owned copies are hidden."])
        else blank("backpack",L["Nothing to queue"],L["The master looter can queue an item from their own bags."]) end
        return
    end
    columns(L["Item"],L["Bag"],L["Slot"],t and L["Trade timer"] or L["Wishes"],nil,{12,442,558,664})
    f.total=#items
    A.offset=math.min(A.offset,math.max(0,#items-visible))
    for j=A.offset+1,math.min(#items,A.offset+visible) do
        local d=items[j]
        local function pick()
            local _,block=A.tradeWindow(d)
            local warning=block and ink(c.red,L("{1}. You can only keep it yourself.",block)) or L["Check in game who you can trade it to."]
            local where=t and (L("Bag {1}",d.bag).."   •   "..L("Slot {1}",d.slot).."\n") or ""
            ask(where..L("Queue {1} for council?",itemTitle(d)).." "..warning,function()
                local ok,msg=A.fromBag(d.bag,d.slot,d.guid,d.review)
                if ok then finish() end
                return ok,msg
            end)
        end
        local detail
        if t then
            local duration,block=A.tradeWindow(d)
            detail=block and ink(c.red,block) or tradeTime(duration)
            tradeCells[j-A.offset]={slot=d,guid=d.guid,duration=duration,block=block,tip=d.title,column=4}
        else detail=tostring(#A.claims(d.id)) end
        line(W.item(d.id).."   "..itemTitle(d),tostring(d.bag),tostring(d.slot),detail,pick,d.title,nil,d.id,d.guid)
    end
    scheduleTrades()
end
local clockToken,clockItem
countdown=function(d)
    if not d or not d.deadline then return end
    clockItem=d
    local function tick()
        if not shell:IsShown() or clockItem~=d or tab~="Loot" then return end
        local left=math.max(0,math.ceil(d.deadline-GetTime()))
        W.text(f.timer,ink(left<10 and c.red or c.amber,icon("dices",14).."  "..left.."s"))
        f.timer:Show()
        if left>0 and clockToken~=d then
            clockToken=d
            C_Timer.After(1,function()
                if clockToken==d then clockToken=nil tick() end
            end)
        end
    end
    tick()
end
local function rollActions(d)
    countdown(d)
    for i,v in ipairs({L["Need"],L["Greed"],L["Pass"]}) do
        local choice=i%3
        action(i,v,function() run(function() return A.roll(d,choice) end) end,({"swords","trophy","x"})[i],i==1 and c.active or nil)
        actions[i].oxAction="roll/"..d.id.."/"..v
    end
end
local function showRoll(d)
    local claims,hard,splitIssue=A.dropClaims(d)
    local r=A.active
    local description=L["Group loot"].."   /   "..L["Your roll only. The game gives out the item."]
    if d.ambiguous then description=L["Two rolls for the same item. Roll for yourself and check in game who wins."] end
    if r and r.source=="Group" and A.group.match(r)==d then
        if r.call then
            description=(r.collect and L["Collect for later"] or L["Council pick"]).."    /    "..playerName(r.call)..(r.call==A.me and "   "..L["YOU"] or "").."    /    "..L["Choose your own roll"]
        else description=L["Council is open for this item. View council to respond before rolling."] end
    elseif r then
        description=L["Different roll"].."   /   "..L["The council pick is for another copy."]
    end
    header(W.item(d.item,27).."   "..itemTitle(d),L("Roll #{1}",d.roll).."    /    "..description,
        hard and ink(c.red,L["HARD RESERVE"]) or ink(c.amber,icon("dices").."   "..L["Group roll"]))
    if #claims==0 then blank("dices",L["Choose your roll"],splitIssue and L["Raid group changed. Ask your master looter about this roll."] or L["Nobody wishes for this item."]) end
    columns(L["Raider"],L["Priority"],L["Main spec or off spec"],L["Note"])
    f.total=#claims
    A.offset=math.min(A.offset,math.max(0,#claims-visible))
    for i=A.offset+1,math.min(#claims,A.offset+visible) do
        local claim=claims[i]
        local mine=A.same(claim.name,A.me)
        line(W.person(claim.name,mine),L[claim.origin or ""].."  #"..claim.tier,claim.os and L["Off spec"] or L["Main spec"],claim.note,nil,claim.note,mine and c.forest or nil)
    end
    local list=rollList()
    if #list>1 then
        for i,copy in ipairs(list) do
            if copy==d then
                local target=list[i%#list+1]
                f.queueJump.oxAction="Loot/rollTo/"..d.id.."/"..target.id
                W.bind(f.queueJump,L("Next roll ({1})",#list),function() selectRoll(target) end,c.active,
                    L("Roll #{1}",target.roll).."   "..L("{1}. Switch without rolling.",target.title))
                break
            end
        end
    end
    rollActions(d)
    if not A.active and A.group.canOpen(d) then
        action(4,L["Council"],function() startCouncil(d) end,"vote",c.forest)
        actions[4].oxAction="Loot/council/"..d.id
    end
    action(5,r and L["View council"] or L["Queue"],function() A.selectedRoll=nil A.refresh() end,"chevron-left",r and c.active or nil)
end
local lastRoster,lastTiers,ranked
local function priority(t)
    if not t then return ink(c.dim,"—") end
    local label=t.saved and ink(c.you,t.saved>1 and L("Pick×{1}",t.saved) or L["Pick"]).." " or ""
    if t.ranked then label=label..ink(c.amber,"#"..t.tier).." "..L[t.os and "OS" or "MS"] end
    if t.reserves then label=label..ink(c.quiet,t.reserves>1 and " "..L("SR×{1}",t.reserves) or " SR") end
    return label
end
A.players.priority=priority
local councilRound,councilOrder,councilJump
local function currentCandidate(name)
    -- Unit tokens can be reassigned before GROUP_ROSTER_UPDATE arrives.
    -- Never leave Award pointing at an old selection after a failed click.
    if A.liveMember(name) then return true end
    A.choice=nil
    A.refresh()
    A.notice(L["Roster changed. Check the player and select again."])
    return false
end
local function selectCandidate(name,jump)
    if not currentCandidate(name) then return end
    A.choice,councilJump=name,jump
    A.refresh()
    councilJump=nil
end
local function candidates(r)
    -- Remote snapshots have a fresh empty priorities table on each
    -- ballot. The ordered list is identical until membership changes.
    local tiers=next(r.tiers) and r.tiers or false
    if lastRoster==A.units and lastTiers==tiers then return ranked end
    lastRoster,lastTiers,ranked=A.units,tiers,{}
    for n in pairs(A.units) do
        local name,t=n,r.tiers[n]
        ranked[#ranked+1]={name=name,tier=t and (t.saved and (r.copies[n] and -1 or -2) or t.tier) or 10000,player=W.person(n,n==A.me),
            priority=priority(t),
            select=function() selectCandidate(name) end}
    end
    table.sort(ranked,function(a,b) if a.tier~=b.tier then return a.tier<b.tier end return a.name<b.name end)
    return ranked
end
local function comparison(gear)
    local x,y=A.parseGear(gear)
    if not x then return ink(c.dim,"—"),"" end
    if x+y==0 then return ink(c.dim,L["Empty"]),L["Empty slots"] end
    local images,names={},{}
    for _,id in ipairs({x,y}) do
        if id>0 then
            images[#images+1]=W.item(id,22)
            names[#names+1]=A.itemName(id).." (#"..id..")"
        end
    end
    return table.concat(images,"  "),table.concat(names,"   /   ")
end
local function rankOf(names,name)
    for i,entry in ipairs(names) do if entry.name==name then return i end end
end
local function jumpPlayer(name)
    selectCandidate(name,true)
end
-- The same ballot is editable from Loot and View voters. Revalidate it
-- after a confirmation, even when the host replaced the round in place.
function A.settings.bindAbstain(b,r)
    if not r or not r.canAbstain or r.call or not A.canVote(r,A.me) then return end
    local id,mine,key=r.id,r.votes[A.me],r.voteKeys and r.voteKeys[A.me]
    local undo,sending=mine=="!",A.pendingVote()
    b.oxAction=tab.."/abstain/"..id.."/"..(mine or "").."/"..(key or 0)
    local function submit()
        local now=A.active
        if now and now.id==id and now.hostGuid==r.hostGuid and now.host==r.host and now.canAbstain
            and (now.voteKeys and now.voteKeys[A.me])==key and now.votes[A.me]==mine
            and A.canVote(now,A.me) and not A.pending and not A.pendingVote()
            and A.respond("vote",undo and "~" or "!") then return true end
        return false,L["You cannot vote right now. Check that you are a voter and the vote is still open."]
    end
    local function choose()
        if undo then
            ask(L("Undo No vote on {1}?",itemTitle(r)).."\n"..L["You’ll appear as waiting and can receive a reminder again."],submit)
        elseif mine then
            ask(L("Replace your vote for {1} with No vote on {2}?",playerName(mine),itemTitle(r)).."\n"..L["Your vote no longer counts toward the votes needed."],submit)
        else
            local ok,reason=submit()
            if ok then A.refresh() else A.notice(reason) end
        end
    end
    local label=sending=="!" and L["Sending..."] or undo and L["Undo no vote"] or L["No vote"]
    local tip=undo and L["You chose No vote. Vote for a player to replace it, or undo it to decide later."]
        or L["Skip voting and stop reminders for this item. Your loot reply stays the same. It does not count toward the votes needed."]
    W.bind(b,label,not sending and not A.pending and choose or nil,undo and c.active or c.raised,tip)
end
-- One local tick across both views. Replace only the label and, at zero,
-- the host's button. Never rebuild a candidate list or publish from a tick.
function A.settings.timerAction(r)
    if not r or r.source=="Group" or r.call or r.rollNo or r.rolling or
        A.pending or r.host~=A.me or not A.liveHost() then return end
    local left=A.councilTime(r)
    local seconds=r.councilSeconds or A.db.councilSeconds
    if not A.validCouncilSeconds(seconds) then seconds=60 end
    local running=left and left>0
    local label=running and L["Stop timer"] or left==0 and L["Restart timer"] or L["Start timer"]
    local deadline=r.councilEnd
    action(4,label,function()
        if A.active~=r or r.councilEnd~=deadline then return end
        run(function()
            if running then return A.setCouncilTimer(r,nil) end
            return A.setCouncilTimer(r,seconds)
        end)
    end,nil,c.raised,running and L["Clear the countdown for everyone. Voting stays open."]
        or L("Give the council {1} seconds. Voting stays open when time runs out.",seconds))
    actions[4].oxAction="Voters/"..r.id.."/"..label.."/"..tostring(deadline)
end
function A.settings.councilClock(r)
    if not r or A.active~=r or not shell:IsShown() then return end
    local left=A.councilTime(r)
    if not left then return end
    if not f.timedRound then
        f.timedRound=r
        W.position(f.sub,22,84,686,25)
        W.position(f.timer,714,84,136,25)
    end
    W.text(f.timer,ink(left<=10 and c.amber or c.mint,
        left==0 and L["Time up"] or string.format("Council %d:%02d",math.floor(left/60),left%60)))
    f.timer:Show()
    if left>0 and not f.councilTick then
        f.councilTick=true
        C_Timer.After(1,function()
            f.councilTick=nil
            local current=f.timedRound
            if not current or current~=A.active or not shell:IsShown() then return end
            A.settings.councilClock(current)
            if tab=="Voters" and A.councilTime(current)==0 then A.settings.timerAction(current) end
        end)
    end
end
local function showCouncil(r)
    local first=A.waitForMyVote(r)
    local names=candidates(r)
    local totals={}
    if not first and (not r.private or r.host==A.me) then
        for voter,target in pairs(r.votes) do
            if A.canVote(r,voter,target) then totals[target]=(totals[target] or 0)+1 end
        end
    end
    local warning=r.hard and (r.host==A.me and "   /   "..A.hardLabel(r.item,L["HARD RESERVE"]) or "   /   "..L["HARD RESERVE"]) or r.stale and "   /   "..L["Refresh priorities"] or ""
    if r.splitIssue then warning="   /   "..L[r.splitIssue] end
    if r.private then warning=warning.."   /   "..L["Only the master looter sees details"]
    elseif r.hostPriorities then warning=warning.."   /   "..L["Master looter's list"] end
    local replies=0
    for name in pairs(r.replies) do if A.units[name] then replies=replies+1 end end
    local group=r.source=="Group"
    local live=group and A.group.match(r)
    local description=(r.boss~="" and r.boss or L["Loot council"]).."    /    "..playerName(r.host)..warning
    if r.resumedVote then
        description=L["Resumed"].."    /    "..playerName(r.host)..warning
        if r.private and r.host==A.me then description=description.."    /    "..L["Public replies restored"] end
    end
    if group then
        description=L["Group loot"].."    /    "..playerName(r.host)..warning
        if r.call then
            description=(r.collect and L["Collect for later"] or L["Council pick"]).."    /    "..playerName(r.call)..(r.call==A.me and "   "..L["YOU"] or "")..(live and "    /    "..L["Choose your own roll"] or "    /    "..L["Check the game result"])
        end
    end
    -- Saved winners share priority. Never imply an order for duplicate drops.
    local preassigned,pending,blocked,repeats,only=0,0,r.missing or 0,0
    if not r.call and r.conflict then
        description=ink(c.red,L["Last one not handed over yet"]).."    /    "..description
    elseif not r.call and not r.hard and not r.stale and r.preassigned then
        for _,entry in ipairs(names) do
            if not (r.tiers[entry.name] and r.tiers[entry.name].saved) then break end
            if r.copies[entry.name] then pending=pending+r.copies[entry.name]
            elseif r.replies[entry.name]=="Pass" or A.unavailable(entry.name,r) then blocked=blocked+1
            elseif A.repeatPick(r,entry.name) then repeats=repeats+1
            else preassigned,only=preassigned+1,entry.name end
        end
        local who=preassigned==1 and playerName(only) or L("{1} players (equal priority)",preassigned)
        local label=ink(c.red,L["Council pick cannot get it"])
        if preassigned>0 then label=ink(c.you,L("Council pick: {1}",who))
        elseif pending>0 then label=ink(c.amber,L["Council pick not handed over yet"])
        elseif repeats>0 then label=ink(c.amber,L["Check council pick · got this item in the last 7 days"]) end
        if repeats>0 and (preassigned>0 or pending>0) then
            label=label..ink(c.amber,"    "..L("{1} {1|repeat|repeats}",repeats))
        end
        if blocked>0 then label=label..ink(c.amber,"    "..L("{1} to check",blocked)) end
        description=label.."    /    "..description
    end
    local requirements=r.host==A.me and A.db or r.awardChecks
    local needNote=not r.call and requirements and requirements.requireMSNote and r.replies[A.me]=="MS"
        and (not r.notes[A.me] or r.notes[A.me]=="")
    if needNote then
        description=ink(c.amber,L["MS needs your note"]).."    /    "..description
    elseif not r.call and requirements and requirements.requireReply and not r.replies[A.me] and r.host~=A.me then
        description=ink(c.amber,L["Choose a reply"]).."    /    "..description
    end
    if r.lootSlot then description=L("Slot {1}",r.lootSlot).."    /    "..description end
    hero(r.item,r.quality)
    header(itemTitle(r),description,
        ink(c.amber,icon("users").."   "..L("{1} / {2} replied",replies,#names)))
    A.settings.councilClock(r)
    local bags=r.source=="Bag" and A.bagVotePlan(r)
    if bags then
        local staged=A.hasBagVotes(bags,r)
        f.queueNext.oxAction="Loot/next/"..r.id.."/"..tostring(bags)
        W.position(f.queueNext,582,84,132,25)
        W.position(f.sub,22,84,544,25)
        W.bind(f.queueNext,staged and L["Next bag vote"] or L["Queue next"],function()
            if A.bagVotePlan(r)~=bags then A.refresh() return end
            f.nextRound,f.nextBags,offsets.NextVote=r,bags,0
            A.show("NextVote")
        end,staged and c.forest or c.raised,L["Plan votes for other items in your bags while this vote stays open."])
    end
    if r.source=="Master" and not A.demo and A.host() and not A.pending and A.window and A.master
        and A.drop and A.drops[r.lootSlot]==A.drop and A.sweep and not A.sweep.invalid then
        for slot,d in pairs(A.drops) do
            if slot~=r.lootSlot and d.source=="Master" and not d.award then
                local staged=A.nextVote()
                f.queueNext.oxAction="Loot/next/"..r.id
                W.position(f.queueNext,582,84,132,25)
                W.position(f.sub,22,84,544,25)
                W.bind(f.queueNext,staged and L("Next slot {1}",staged.slot) or L["Queue next"],function()
                    if A.active~=r or not A.liveHost() or A.pending then A.refresh() return end
                    f.nextRound,f.nextSweep,offsets.NextVote=r,A.sweep,0
                    A.show("NextVote")
                end,staged and c.forest or c.raised,staged and (L("Review the vote order. Next up is {1}.",staged.title))
                    or L["Choose upcoming drops while voting continues. You start each vote manually."])
                break
            end
        end
    end
    local total,viewId=#names,r.viewId or r.id
    local changed
    names,changed=A.players.narrow(f,r,names,totals,councilRound~=viewId,councilJump)
    A.inspect(f,r,{round=r,votes=totals,replies=replies,total=total})
    A.whispers.bind(f,shell,scale,r)
    if not group and A.host() and not A.pending and not r.rollNo and not r.rolling then
        f.rollSetup.oxAction="Loot/setup/"..r.id
        W.bind(f.rollSetup,L["Roll setup"],function()
            if A.active~=r or r.rollNo or not A.liveHost() then return end
            f.rollDraft={round=r,id=r.id,scope=r.source=="Master" and "slot" or "main",picks={},seconds=30}
            offsets.RollSetup=0
            A.show("RollSetup")
        end,c.raised,L["Preview who can roll for this copy. Call roll opens the roll to everyone."])
    end
    local high,tied=A.rollTop(r)
    local plus=r.host==A.me and A.plus.on() and A.plus.counts()
    local ahead=A.plus.ahead(r)
    visible=10
    columns(L["Player"],L["Priority"],L["Answer"],L["Votes"],548,{8,156,262,345,402,485},159,L["Wearing"],L["Roll"])
    f.total=#names
    if councilRound~=viewId then
        A.offset=0
    elseif changed then
        local rank=A.choice and rankOf(names,A.choice)
        if not councilJump then A.offset=0 end
        if rank and (rank<=A.offset or rank>A.offset+visible) then
            A.offset=math.max(0,rank-math.ceil(visible/2))
        end
    elseif councilOrder~=names then
        -- Anchor the selected row or the first surviving row on a scrolled
        -- page. Never pull a manually scrolled-away selection back into view.
        local before=A.choice and rankOf(councilOrder,A.choice)
        if before and before>A.offset and before<=A.offset+visible then
            local now=rankOf(names,A.choice)
            if now then A.offset=math.max(0,A.offset+now-before) end
        elseif f.candidateBar.index~=1 and A.offset>0 then
            for i=A.offset+1,math.min(#councilOrder,A.offset+visible) do
                local now=rankOf(names,councilOrder[i].name)
                if now then A.offset=math.max(0,A.offset+now-i) break end
            end
        end
    end
    councilRound,councilOrder=viewId,names
    A.offset=math.min(A.offset,math.max(0,#names-visible))
    for k=A.offset+1,math.min(#names,A.offset+visible) do
        local entry=names[k]
        local n=entry.name
        local response=r.replies[n]
        local votes=totals[n] or 0
        local selected=n==A.choice
        local vote=ink(r.votes[A.me]==n and c.mint or votes>0 and c.pearl or c.dim,tostring(votes))..(r.votes[A.me]==n and "  "..icon("vote",14) or "")
        if first then vote=ink(c.dim,L["Hidden"])
        elseif r.private and r.host~=A.me then vote=r.votes[A.me]==n and ink(c.mint,L["Yours"]) or ink(c.dim,"—") end
        local state=response and ink(response=="Pass" and c.quiet or c.mint,L[response]) or ink(c.dim,L["Waiting"])
        local gear,namesWorn=comparison(r.gear[n])
        local hint=namesWorn..(r.notes[n] and "    "..r.notes[n] or "")
        if r.fromChat and r.fromChat[n] then
            state=state..ink(c.dim,"   /w")
            hint=L["Whisper reply"].."    "..hint
        end
        if r.private and r.host~=A.me and n~=A.me then hint=L["Only the master looter sees gear and notes."] end
        local issue=r.host==A.me and A.unavailable(n,r)
        if r.copies[n] then
            state=response and state..ink(c.amber,"  · "..r.copies[n]) or ink(c.amber,L("{1} owed",r.copies[n]))
            hint=L("{1} of this item not handed over yet.",r.copies[n]).."   "..hint
        elseif issue then
            state=ink(c.amber,L[issue])
            hint=L["Response"].."    "..L[response or "Waiting"].."    "..hint
        end
        local trail=A.rollTrail(r,n)
        if trail then hint=L["Roll"].."    "..trail.."\n"..hint end
        if r.host==A.me then
            local _,copies,stats=A.recentAwards(n,r.item)
            if stats then
                hint=hint.."\n"..L["Local awards in 7 days"].."    "..L("{1} MS",stats.MS).."    "..L("{1} OS",stats.OS).."    "..L("{1} BIS",stats.BIS).."\n"..L["Same item ID"].."    "..copies
            end
        end
        local rank=A.repeatPick(r,n) and ink(c.amber,L["Pick · 7d"]) or entry.priority
        local won=plus and A.plus.of(n,plus)
        if won then
            hint=hint.."\n"..L["Main spec items this raid"].."    "..won
            if won>0 then rank=ink(c.amber,"+"..won).."  "..rank end
        end
        line(entry.player,rank,state,vote,entry.select,n.."   "..hint,selected and c.selected or nil,nil,
            "candidate/"..r.id.."/"..n.."/"..(A.demo and "" or UnitGUID(A.units[n]) or ""))
        lines[#lines].v[4]=gear
        local score=r.scores[n]
        local out=not A.rollAllowed(r,n)
        if out and r.rolling then lines[#lines].tip=L["Outside this roll"].."    /    "..lines[#lines].tip end
        local past=r.rollPast and r.rollPast[n]
        local cell=out and (past and "("..past[#past]..")" or "—") or r.rolling and L["Rolling"] or "—"
        if score then
            local best=not r.rolling and score==high
            local first=ahead and ahead[n]
            cell=ink(best and (not ahead or first) and c.mint or c.amber,best and tied>1 and not (first and #ahead==1) and L("{1} tie",score) or tostring(score))
        else cell=ink(c.dim,cell) end
        lines[#lines].v[5]=cell
    end
    -- Keep other personal rolls accessible even after a call or submission.
    -- A call already exposes Need/Greed/Pass for the matching roll.
    local target=not r.call and live
    if not target and next(A.rolls) then
        for _,d in ipairs(rollList()) do
            if d~=live then target=d break end
        end
    end
    if target then
        action(9,group and target~=live and L["Other rolls"] or L["Group roll"],function() selectRoll(target) end,
            "dices",c.active,L("Roll #{1}",target.roll).."   "..L("{1}. View without rolling.",target.title))
        actions[9].oxAction="Loot/roll/"..r.id.."/"..target.id
    end
    if live and not r.call then countdown(live) end
    if group and r.call then
        if live then rollActions(live) end
        if A.host() then action(6,L["End call"],function()
            ask(L["End the call without saving an award? Your game roll is unaffected."],function()
                if A.active==r then A.close() end
            end)
        end,"x") end
        return
    end
    for i,v in ipairs({"MS","OS","BIS","Pass"}) do
        local val=v
        action(i,L[v],function() A.respond("reply",val) end,({"swords","shield","trophy","x"})[i],r.replies[A.me]==v and c.forest or nil)
    end
    if r.rolling then
        local clock=r.rollClock
        countdown(clock)
        if A.rollAllowed(r,A.me) then
            local label=r.scores[A.me] and L["Rolled"] or A.rollSent(r) and L["Sent"] or L["Roll"]
            action(11,label,function() A.tieRoll(clock) end,"dices",c.active,
                A.rollCommand(r).."    /    "..L["First roll counts. Scores are displayed from 1 to 100."])
        else
            action(11,L["Not eligible"],nil,nil,c.raised,r.finalists and L["Only tied leaders can roll again."]
                or L["You were outside the list when this roll started. You can still reply, and vote if you are a voter."])
        end
    elseif ahead and #ahead==1 then
        action(11,L["Fewest +1"],function() selectCandidate(ahead[1],true) end,"trophy",A.choice==ahead[1] and c.raised or c.active,
            L("Select {1}, who has the fewest main spec items among the tied players. You still confirm the award.",ahead[1]))
    elseif A.host() and not group and tied~=1 and (r.rollNo or 0)<A.rollLimit and (not r.finalists or next(r.finalists)) then
        action(11,tied>1 and L["Roll again"] or r.rollNo and L["Retry roll"] or L["Call roll"],function() A.startRolls(r) end,"dices",
            tied>1 and c.active or nil,ahead and L["Only the tied players with the fewest main spec items roll again."] or tied>1 and L("Give only the tied leaders {1} seconds to roll again.",(r.rollSeconds or 30))
                or r.rollScope and L("Give the original list another {1} seconds.",(r.rollSeconds or 30))
                or L["Everyone can roll for 30 seconds. Use Roll setup to limit who can roll."])
    end
    local resumeNote=sameNote(r) and noteDraft~=nil
    action(10,resumeNote and L["Resume note"] or L["My note"],function()
        if not resumeNote then
            noteSerial=noteSerial+1
            noteRound={view=r.viewId or r.id,item=r.item,source=r.source,host=r.host,hostGuid=r.hostGuid,
                private=r.private,author=A.me,guid=A.guid}
        end
        if not sameNote(A.active) then A.refresh() return end
        noteInitial=r.notes[A.me] or ""
        A.show("Response")
        editor:SetText(resumeNote and noteDraft or noteInitial)
        editor:SetFocus()
        if resumeNote and noteRound.cursor and editor.SetCursorPosition then editor:SetCursorPosition(noteRound.cursor) end
    end,nil,(resumeNote or needNote) and c.active or nil,(needNote and L["MS requires a note."].." " or "")..(r.private and L["Only the master looter receives your note."] or L["Your note is visible to the group."]))
    if A.canVote(r,A.me) then
        local mine,sending=r.votes[A.me],A.pendingVote()
        A.settings.bindAbstain(f.abstain,r)
        if sending and (sending=="!" or sending=="~" or sending==A.choice or not A.choice) then
            action(5,sending=="!" and L["Vote"] or sending=="~" and L["Undoing..."] or L["Voting..."],nil,nil,c.raised,L["Waiting for the master looter to confirm your vote."])
        elseif not sending and mine and mine~="!" and (mine==A.choice or not A.choice) and (A.host() or r.canUndo) then
            local id,key=r.id,r.voteKeys and r.voteKeys[A.me]
            action(5,L["Undo vote"],function()
                ask(L("Withdraw your vote for {1} on {2}?",playerName(mine),itemTitle(r)).."\n"..L["You can vote again while this round is open."],function()
                    local now=A.active
                    if now and now.id==id and now.host==r.host and now.hostGuid==r.hostGuid
                        and (now.voteKeys and now.voteKeys[A.me])==key and now.votes[A.me]==mine
                        and not A.pendingVote() and A.respond("vote","~") then return true end
                    return false,L["Could not withdraw your vote. Check the current round and your voting access."]
                end)
            end,nil,c.raised,L("Withdraw your vote for {1}. Select another player to move your vote.",mine))
        else
            action(5,L["Vote"],function()
                if not A.choice then A.notice(L["Select a player first."])
                elseif r.noSelf and A.choice==A.me then A.notice(L["Self-voting is blocked this round."])
                elseif currentCandidate(A.choice) then A.respond("vote",A.choice) end
            end,"vote",c.forest,mine=="!" and L["Vote for this player instead of No vote."]
                or mine and mine~=A.choice and L("Move your vote from {1} to the selected player.",mine) or L["Vote for the selected player."])
        end
    end
    if A.host() then
        if r.preassigned or r.hard or next(r.tiers) then
            action(12,L["Check item"],function() A.lookupItem(r.item) end,nil,c.raised,L["See everyone who wants this item and who can get it."])
        end
        action(6,L["Cancel"],function() if not A.pending then A.close() end end,"x")
        local function pick(name,collect,kind,valid,revision)
            if not name then A.notice(L["Select a player first."]) return end
            if not collect and not currentCandidate(name) then return end
            if A.unavailable(name) then A.notice(L["Choose a connected raid member."]) return end
            -- A missing player claim may still allow a guild handoff.
            local blocked=not collect and A.awardBlock(r,name,nil,kind or "Bank")
            if blocked then
                ask(L["Award blocked"].."    /    "..playerName(name).."\n"..blocked.."\n"..L["Finish or cancel the round to change award checks."],nil)
                return
            end
            -- Replies mutate in place even while the confirmation is visible.
            local reply,tiers=r.replies[name],r.tiers
            local guard,caution=A.directOnly(A.drop)
            if guard and collect then ask(guard,nil) return end
            local held
            if r.source=="Bag" and not A.demo then
                local ok,msg,item=A.checkHeld(A.drop,name)
                if not ok then ask(msg,nil) return end
                held=item
            end
            local warn=(r.hard and A.hardLabel(r.item,L["Hard reserve"]).."! " or "")..(reply=="Pass" and L["Player passed!"].." " or "")
            if r.hard and not (A.db.loot and A.db.loot.quantities and A.db.loot.quantities[tostring(r.item)]) then
                warn=warn..L["No count in export. Check OXM."].." "
            end
            if r.splitIssue then
                warn=warn..L["Raid group changed. Check the council pick and reserves first."].." "
            elseif r.stale and A.db.loot and A.db.loot.hostChanged then
                warn=warn..L["Master looter changed. Check who already got items and refresh priorities."].." "
            elseif r.stale then warn=warn..L["Priorities need a refresh."].." "
            elseif r.preassigned and not collect and not (r.tiers[name] and r.tiers[name].saved) then
                warn=warn..L["Not the council pick."].." "
            end
            if r.conflict then warn=warn..L["Check who got the last one."].." " end
            if not collect and r.copies[name] then warn=warn..L("Another copy for {1} is not handed over yet.",name).." " end
            if not collect and A.repeatPick(r,name) then warn=warn..L["Same name and item ID awarded in the last 7 days."].." " end
            local prompt=L("Award {1} to {2}?",itemTitle(r),playerName(name))
            if group then
                prompt=(collect and L("Call yourself to collect {1} for later?",itemTitle(r)) or L("Call {1} for {2}?",playerName(name),itemTitle(r))).." "..L["Each player still chooses their own roll."]
            end
            if guard then warn=ink(c.red,guard).." "..warn end
            if collect and caution then warn=ink(c.amber,caution).." "..warn end
            local options=not collect and {reply=reply,default=A.defaultReason(r,name),review=A.reviewDecision(r,name,held)} or nil
            if options and not kind and (A.db.requireReply or A.db.requireMSNote) then
                options.playerBlock=A.awardBlock(r,name)
                if options.playerBlock then options.default=nil end
            end
            local review=options and options.review
            if kind then
                options.default,options.handoff,review.handoff=kind,kind,valid
                prompt=reasonLabels[kind].."    /    "..prompt
                if A.handoffRotates(kind) then
                    prompt=prompt.."\n"..ink(c.quiet,L("Once handed over, {1} moves to the end of this list.",name))
                end
            end
            if review and review.kept and review.kept<review.best then
                warn=ink(c.amber,L("With this choice, only {1} of {2} council picks can get a copy. Slot {3} for {4} keeps all {5} possible.",review.kept,review.best,review.alternative,name,review.best)).."\n"..warn
                options.default=nil
            elseif review and review.fit=="Check slots" then
                warn=ink(c.amber,L["Could not check all matching slots. Check the other copies."]).."\n"..warn
                options.default=nil
            end
            ask(warn..prompt,function(reason,reserveCopy)
                if A.active~=r then return false,L["Round changed. Check the current item."] end
                if r.tiers~=tiers then return false,L["Priorities or roster changed. Check the player again."] end
                if r.replies[name]~=reply then return false,L["The reply changed. Check the player and confirm again."] end
                if group then return A.group.call(r,name,collect,reason,reserveCopy) end
                if kind and reason~=kind then return false,L["Check the bank / disenchant list again."] end
                local ok,msg=A.give(name,false,reason,reserveCopy,revision)
                if ok and kind then A.show("Loot") end
                return ok,msg
            end,nil,options)
        end
        if group then
            action(7,L["Collect later"],function() pick(A.me,true) end,"backpack")
            action(8,L["Call winner"],function() pick(A.choice,false) end,"trophy",A.choice and c.primary or c.active)
            return
        end
        if not target and not A.pending then
            local copy=A.drop
            local suggested=A.roundRoute(r)
            action(9,L["Bank / disenchant"],function()
                if A.active==r and A.drop==copy and A.liveHost() and not A.pending then
                    A.settings.openHandoffs(r,copy,pick)
                end
            end,nil,suggested and c.active or c.raised,suggested and (L("Item route suggests {1}. Check who gets it.",reasonLabels[suggested]))
                or L["Give this copy to your bank character or enchanter."])
        end
        if r.source=="Master" then action(7,L["Assign later"],function()
            local guard,caution=A.directOnly(A.drop)
            if guard then ask(guard,nil) return end
            ask(L("Loot {1} to yourself?",itemTitle(r)).." "..(caution or L["Check the trade window first."]),function()
                if A.active==r then return A.give(nil,true) end
            end)
        end,"backpack") end
        action(8,A.pending and L["Waiting"] or L["Award"],function() pick(A.choice,false) end,"trophy",(A.pending or not A.choice) and c.active or c.primary,
            A.choice and L("Review the award to {1}.",A.choice) or L["Select a player first."])
        if A.choice and not A.pending then W.text(actions[8].txt,ink(c.ink,L("Award to {1}",A.choice))) end
        -- One line of host tools, the decision at its end.
        for i,box in pairs({[10]={22,96},[11]={122,100},[9]={226,146},[7]={376,112},[6]={492,84},[8]={596,254}}) do
            if actions[i].bound then W.resize(actions[i],box[1],i==8 and 515 or 517,box[2],i==8 and 30 or 26) end
        end
    elseif r.private and r.ownCheck then
        local offer=A.resendOffer()
        if offer and not resumeNote then
            action(7,L["Review resend"],function()
                local lines={L("Resend to {1} for {2}?",playerName(r.host),itemTitle(r))}
                if offer.vote then lines[#lines+1]=offer.vote=="!" and L["No vote"] or L("Vote for {1}",offer.vote) end
                if offer.note then lines[#lines+1]=L["Note"].."  "..offer.note end
                if offer.reply then lines[#lines+1]=L("{1} with current gear",L[offer.reply]) end
                lines[#lines+1]=offer.reply and L("The group sees your {1} reply. Other details stay private.",L[offer.reply]) or L["Only the master looter receives these details."]
                ask(table.concat(lines,"\n"),function() return A.confirmResend(offer) end)
            end,nil,c.active,L["Review your previous private details for this resumed item. Nothing is sent until you confirm."])
        end
        if A.checkingOwn() then
            action(8,L["Checking..."],nil,nil,c.raised,L["Waiting for your answer from the master looter."])
        else
            action(8,L["Check mine"],function() A.checkOwn(true) end,"refresh-cw",c.raised,
                L["Ask the master looter for your own vote, note and gear. This does not send an answer."])
        end
    end
end
local function showLoot()
    if selectedCopy and A.selectedRoll and A.rolls[A.selectedRoll]==selectedCopy
        and (not selectedCopy.deadline or selectedCopy.deadline>GetTime()) then
        showRoll(selectedCopy)
        return
    end
    if rollReturn and A.active and (A.active.viewId or A.active.id)==rollReturn.id and A.active.host==rollReturn.host then
        A.offset=rollReturn.offset
    end
    selectedCopy,A.selectedRoll,rollReturn=nil,nil,nil
    if A.active then showCouncil(A.active)
    else showQueue() end
end

local function showEditor(top)
    top=top or 143
    local h=top==143 and 357 or 506-top
    W.position(f.paper,22,top,828,h)
    W.position(f.pasteHint,46,top+16,740,22)
    W.position(scroll,34,top+12,804,h-27)
    editor.oxResize(h-27)
    scroll:Show()
end
local importPreview
local importHelp=N"Paste a code from oxm.gg."
-- Imported claims are immutable. Reuse the same count in Import and Settings,
-- including after a reload of a saved snapshot from an older client.
local function councilTotals(l)
    if not l then return 0,0 end
    local S=A.settings
    if S.snapshot~=l then
        local picks,items=0,0
        for _,claims in pairs(l.items) do
            local before=picks
            for _,claim in ipairs(claims) do
                if claim.origin=="LC" then picks=picks+1 end
            end
            if before<picks then items=items+1 end
        end
        S.snapshot,S.picks,S.items,S.hard=l,picks,items,count(l.hard)
    end
    return S.picks,S.items
end
local function clearImportError()
    if not f.importError then return end
    f.importError=nil
    f.fixLine:Hide()
    if f.status.current==f.importStatus then A.notice("") end
    f.importStatus=nil
end
local function importError(msg,issue)
    if importPreview then A.notice(msg) return end
    clearImportError()
    f.importError={msg=msg,issue=issue}
    W.text(f.sub,ink(c.red,msg))
    A.notice(L["Nothing was changed."])
    f.importStatus=f.status.current
    if issue then
        W.bind(f.fixLine,L("Select line {1}",issue.line),function()
            if not f.importError or f.importError.issue~=issue then return end
            editor:SetFocus()
            if editor.SetCursorPosition then editor:SetCursorPosition(issue.start) end
            editor:HighlightText(issue.start,issue.stop)
        end,c.active,L["Select just this export to replace it. The other lines stay in place."])
    end
end
local function importHint(box)
    if tab=="SkipList" then
        f.pasteHint:SetShown(not f.skipReview and box:GetText()=="")
        return
    end
    if tab=="Response" then
        local used=#box:GetText()
        W.text(f.badge,ink(used>96 and c.red or c.quiet,L("{1} / 96 bytes",used)))
        return
    end
    if tab~="Import" or importPreview then return end
    -- Never read a draft without a click.
    local s=box:GetText()
    f.pasteHint:SetShown(s=="")
    if f.siteRows and f.pasteEmpty~=(s=="") then f.pasteEmpty=s=="" A.invalidate() end
    W.text(f.sub,f.importError and ink(c.red,f.importError.msg) or ink(c.dim,L[importHelp]))
end
local function changeRows(d,preview)
    local suffix=d.personal>0 and ("     /     "..L("{1} for you",d.personal)) or ""
    local amount=d.count>#d.items and L("First {2} of {1} {1|change|changes}",d.count,#d.items) or L("{1} {1|change|changes}",d.count)
    header(preview and L["Preview plan changes"] or L["Plan changes"],
        preview and L["Compared with your current view. Hover for names and notes."] or
        L["Compared with your previous view. Select a row to open the current assignment. Hover for names and notes."],
        ink(c.amber,amount..suffix))
    if d.notesOnly then
        columns(L["Page"],L["Assignment"],L["Player"],L["New note"],828,{12,195,350,480})
    else
        columns(L["Page"],L["Assignment"],L["Before"],L["After"],828,{12,218,462,640})
    end
    f.total=#d.items
    A.offset=math.min(A.offset,math.max(0,f.total-visible))
    for k=A.offset+1,math.min(f.total,A.offset+visible) do
        local r=d.items[k]
        local mine=k<=d.personal
        local tip=L.plan(r.page).."\n"..L.plan(r.what).."\n"..L["Before"].."    "..r.was.."\n"..L["After"].."    "..r.now
        if r.oldNote and r.oldNote~="" then tip=tip.."\n"..L["Previous note"].."    "..r.oldNote end
        if r.newNote and r.newNote~="" then tip=tip.."\n"..L["Current note"].."    "..r.newNote end
        local visit
        if not preview and r.i then
            visit=function()
                if A.planIndex.last~=d then return end
                A.planPosition(r.i,r.phase or 1)
                A.mine,A.rosterView,A.board=false,nil,false
                A.show("Plan")
            end
        end
        local after=ink(r.i and c.mint or c.red,r.now)
        if r.noteChange then
            if r.newNote and r.newNote~="" then
                local note=r.newNote:gsub("{(%w+)}",function(token) local t=W.marker(token) return t~="" and t or token end)
                after=ink(c.mint,(d.notesOnly and "" or L["Note ·"].." ")..note)
            else
                after=ink(c.amber,L["Note removed"])
            end
        end
        line((mine and ink(c.you,L["YOU"].."   ") or "")..r.page,r.what,ink(c.dim,r.was),after,
            visit,tip,mine and c.forest or visit and c.raised,nil,tostring(k))
    end
end
local function pickRows(p)
    local list=p.picks
    local removed=p.rows[1].removed
    header(p.reviewDeliveries and L["Check council picks"] or L["Council pick changes"],
        p.reviewDeliveries and L["Ask the previous master looter what was handed out. Check again means the pick is still on the list."]
        or L["Each row is one copy. You only see picks that change. Go back to use the list."],
        p.reviewDeliveries and ink(c.amber,L("{1} to check",p.rows[1].after))
        or ink(c.red,L("{1} removed",removed)).."   /   "..ink(c.mint,L("{1} added",(#list-removed))))
    columns(L["Change"],L["Item"],L["Player"],L["Spec / rank"],828,{12,132,427,685})
    f.total=#list
    A.offset=math.min(A.offset,math.max(0,f.total-visible))
    for k=A.offset+1,math.min(f.total,A.offset+visible) do
        local row=list[k]
        local id,claim=row.id,row.claim
        local spec=(claim.os and "OS" or "MS").."   /   #"..claim.tier
        local status=row.removed and L["Removed"] or row.unchanged and L["Check again"] or L["Added"]
        line(ink(row.removed and c.red or row.unchanged and c.amber or c.mint,status),
            W.item(id).."   #"..id.."   "..ink(W.itemColor(id),A.itemName(id)),
            W.person(claim.name,A.same(claim.name,A.me)),spec,nil,
            status.."   #"..id.."\n"..claim.name.."   "..spec,nil,id)
    end
end
-- A voter list changes rights for the group. Keep this table on the same
-- snapshot through redraws, then check live authority again on the click.
local function reviewVoters(p,finish,swapBack)
    local a=p.access
    local before,after=a.before,a.after
    local function change(old,new)
        if a.unknown then return L("Unknown to {1}",new) end
        if a.paused then return L("Paused to {1}",new) end
        return old==new and tostring(new) or L("{1} to {2}",old,new)
    end
    local function majority(s) return s.eligible>0 and s.needed or "—" end
    local summary=L["Can vote"].."    "..change(before.eligible,after.eligible).."      ·      "..L["Online"].."    "..change(before.online,after.online).."      ·      "..L["More than half"].."    "..change(majority(before),majority(after)).."      ·      "..L["Voting for yourself"].."    "..change(a.noSelf and L["Off"] or L["On"],p.council.noSelf and L["Off"] or L["On"])
    header(swapBack and L["Replace a voter"] or L["Council list"],summary,ink(c.quiet,a.reason and L["Only to look at"] or L["Not used yet"]))
    columns(L["Player"],L["Raid role"],L["Vote"],swapBack and L["Raid list"] or L["On the list"],828,{12,274,451,648})
    for _,r in ipairs(a.rows) do
        local state=r.after and (r.before and L["Keeps vote"] or L["Gains vote"])
            or r.before and L["Loses vote"] or r.issue=="Needs officer role" and L["Not an assistant"]
            or r.issue=="Check name" and L["Check name"] or L["Cannot vote"]
        local list=r.listed and (r.wasListed and L["Stays"] or L["Added"]) or r.wasListed and L["Removed"] or L["Not on the list"]
        if a.unknown then
            list=r.listed and L["On the list"] or L["Not on the list"]
            if r.after then state=L["Would vote"] end
        end
        local role=L[r.role]..(r.issue=="Offline" and " · "..L["Offline"] or "")
        local tint=r.after and (r.issue=="Offline" and c.amber or r.before and c.dim or c.mint)
            or r.before and c.red or r.listed and c.amber or c.quiet
        local tip=r.name.."    /    "..role.."\n"..list.."    /    "..state
        if r.listed and not r.after then tip=tip.."\n"..L["Only the raid leader, the master looter and assistants can vote."] end
        if r.issue=="Offline" then tip=tip.."\n"..L["Offline voters count for more than half."] end
        local mine=r.name==A.me
        line(W.person(r.name,mine),role,ink(tint,state),list,nil,tip,mine and c.forest or nil)
    end
    local empty=after.eligible==0
    local warning=a.reason and L[a.reason] or empty and L["Nobody can vote with this list. Check the names and raid roles."]
        or after.online<after.needed and L["Too few voters online for more than half."]
    local note=warning or (L("{1} gained",a.gained).."    ·    "..L("{1} lost",a.lost).."    ·    "..L("{1} cannot vote",a.blocked).."    ·    "..L["The raid gets this list when you use it."])
    if swapBack and not warning then note=L["Only for this group. The list on oxm.gg stays the same."] end
    f.detail:SetWidth(655)
    W.text(f.detail,ink(warning and c.amber or c.dim,note))
    f.detail:Show()
    if swapBack then
        action(1,L["Back"],swapBack,"chevron-left")
        if not a.reason and not empty then
            action(5,L["Replace voter"],finish,"check",c.primary,L["Only for this group. The list on oxm.gg stays the same."])
            actions[5].oxAction="SwapVoter/apply/"..tostring(p)
        end
        return
    end
    local function back()
        if importPreview~=p then return end
        importPreview,A.offset=nil,0
        A.notice("")
        A.refresh()
        editor:SetFocus()
    end
    action(1,L["Back"],back,"chevron-left",nil,nil,L["Back to paste"])
    if a.reason then return end
    -- Move the second action away from the first to absorb a double click.
    local confirmEmpty=p.confirmEmpty
    local slot=confirmEmpty and 4 or 5
    local label=confirmEmpty and L["Use it anyway"] or L["Use it"]
    action(slot,label,function()
        if importPreview~=p or p.confirmEmpty~=confirmEmpty then return end
        local draft=editor:GetText()
        if not p.valid(draft) then
            back()
            A.notice(L["Something changed. Check the code again."])
            return
        end
        if empty and not confirmEmpty then
            p.confirmEmpty=true
            A.notice(L["With this list nobody can vote. Use it anyway, or go back to keep the current rules."])
            A.refresh()
            return
        end
        finish(p.apply(draft))
    end,"check",c.primary,L["The raid gets this council. Loot list and assignments stay the same."])
    actions[slot].oxAction="Import/"..label.."/"..tostring(p)
end
local function people(loot)
    local names,items,n=0,0,{}
    for _,claims in pairs(loot.items) do
        items=items+1
        for _,claim in ipairs(claims) do
            local key=A.key(claim.name)
            if not n[key] then n[key]=true names=names+1 end
        end
    end
    return names,items
end
-- What a code is, in one title and one line.
local function describe(p)
    local title,parts,only=L["Assignments"],{},nil
    local plan=p.plan
    if plan and p.scope~="loot" then
        local pages,roster=0,nil
        for _,page in ipairs(plan.pages) do
            if page.roster then roster=page.roster else pages=pages+1 end
        end
        only=roster and pages==0
        title=only and L["Raid roster"] or plan.pages[1].compact and L["List of names"] or L["Assignments"]
        if pages>0 and not plan.pages[1].compact then parts[1]=L("{1} {1|boss or page|bosses and pages}",pages) end
        parts[#parts+1]=plan.seats==0 and L["no players filled in"] or L("{1} {1|place filled|places filled}",plan.seats)
        if roster then parts[#parts+1]=L("raid of {1}",roster) end
    end
    local loot=p.loot
    if loot and p.scope~="plan" then
        title=plan and p.scope~="loot" and (only and L["Raid roster and loot list"] or L["Assignments and loot list"]) or L["Loot list"]
        local names,items=people(loot)
        local hard=count(loot.hard)
        if items>0 then parts[#parts+1]=L("{1} {1|item|items} for {2} {2|player|players}",items,names) end
        if hard>0 then parts[#parts+1]=L("{1} {1|hard reserve|hard reserves}",hard) end
    end
    if p.season then title,parts=L["Wishlist report"],{L("{1} {1|wish|wishes}",#p.season),L["only for you to read, the loot list stays"]} end
    return title,table.concat(parts,", ")
end
local function whichRaid(p)
    if p.raid and p.raid.name then
        return p.raid.name..(p.raid.startsAt and "    "..L.date("%a %d %b, %H:%M",p.raid.startsAt) or "")
    end
    if p.inbox then return p.guild.." / "..p.split end
    local split=p.plan and p.plan.splitScope
    if not split then return L["The code does not name a raid"] end
    return split==A.splitScope() and L["Same raid as your assignments now"] or L["A different raid than your assignments now"]
end
local function resultCard()
    if f.importCard then return f.importCard end
    local card=CreateFrame("Frame",nil,f)
    f.importCard=card
    W.position(card,22,130,828,92)
    W.card(card,0,0,828,92,c.panel)
    card.title=W.label(card,16,10,500,26,18)
    card.raid=W.label(card,470,11,342,24,14,"RIGHT")
    card.summary=W.label(card,16,38,796,22,14)
    card.warning=W.label(card,16,62,796,22,13)
    return card
end
-- A few buttons where one is picked. Used for the parts of a mixed code, the
-- raid size of a roster table and how to read a list of bare names.
local function importChoices(list,picked,choose,key)
    if not f.importOptions then
        f.importOptions={}
        for i=1,3 do
            f.importOptions[i]=W.button(f,0,515,139,28,"",nil,nil,14)
            f.importOptions[i]:Hide()
        end
    end
    for i,opt in ipairs(list) do
        local b=f.importOptions[i]
        W.resize(b,850-(#list-i+1)*150+6,515,144,28)
        b.oxAction="Import/"..key.."/"..opt[2]
        local on=opt[1]==picked
        W.bind(b,on and ink(c.amber,L[opt[2]]) or L[opt[2]],function() if not on then choose(opt[1]) end end,on and c.active or c.raised,opt[3])
    end
end
local function importTime(r)
    local parts={}
    if r.startsAt then parts[1]=L.date("%a %d %b, %H:%M",r.startsAt) end
    if r.plan then parts[#parts+1]=L["Assignments"] end
    if r.roster then parts[#parts+1]=L["Roster"] end
    if r.loot then parts[#parts+1]=L["Loot list"] end
    return table.concat(parts,"    ")
end
local function siteRow(i)
    f.siteRows=f.siteRows or {}
    local b=f.siteRows[i]
    if not b then
        b=CreateFrame("Frame",nil,f)
        f.siteRows[i]=b
        W.position(b,22,156+(i-1)*54,828,50)
        W.card(b,0,0,828,50,c.panel)
        b.title=W.label(b,16,5,560,22,16)
        b.detail=W.label(b,16,27,560,18,13)
        b.use=W.button(b,692,9,124,32,"",nil,nil,14)
        b.state=W.label(b,520,9,160,32,13,"RIGHT")
    end
    b.bound=true
    b:Show()
    return b
end
local function showImport()
    local function finish(ok,msg,issue,keep)
        if not ok then return importError(msg,issue) end
        importPreview=nil
        editor:ClearFocus()
        if not keep then editor:SetText("") end
        if A.lastKind=="council" then A.show("Settings","council")
        else A.show(A.lastKind=="plan" and "Plan" or "Priorities") end
        A.notice(msg)
    end
    local function openPreview(preview)
        clearImportError()
        editor:ClearFocus()
        importPreview,A.offset=preview,0
        A.notice("")
        A.refresh()
    end
    local p=importPreview
    if p then
        scroll:Hide()
        f.paper:Hide()
        local kept=p.site or p.inbox
        if p.council then return reviewVoters(p,finish) end
        if p.inspect then
            if p.inspect=="picks" then pickRows(p) else changeRows(p.changes,true) end
            action(1,L["Back to result"],function()
                p.inspect=nil
                A.offset=p.summaryOffset
                A.refresh()
            end,"chevron-left",nil,nil,p.inspect=="picks" and L["Back from picks"] or L["Back to review"])
            return
        end
        local function back()
            importPreview=nil
            A.offset=0
            A.refresh()
            if not kept then editor:SetFocus() end
        end
        action(1,L["Back"],back,"chevron-left",nil,nil,L["Back to paste"])
        local card=resultCard()
        card.bound=true
        card:Show()
        if p.ask then
            header(L["Import"],L["This is what your code contains. Nothing has changed yet."])
            W.text(card.title,L["Raid roster"])
            W.text(card.raid,"")
            W.text(card.summary,p.ask)
            W.text(card.warning,ink(c.amber,L["Choose the raid size below."]))
        else
            local title,summary=describe(p)
            header(L["Import"],p.site and L["From oxm.gg. Nothing has changed yet."] or p.inbox and L["A newer version of your assignments. Nothing has changed yet."] or L["This is what your code contains. Nothing has changed yet."])
            W.text(card.title,title)
            W.text(card.raid,ink(c.quiet,whichRaid(p)))
            W.text(card.summary,ink(c.quiet,summary))
        end
        local function reread(choice)
            local draft=editor:GetText()
            local preview,msg,issue=A.readPaste(draft,choice)
            if importPreview~=p then return end
            if not preview then back() return importError(msg,issue) end
            importPreview,A.offset=preview,0
            A.notice("")
            A.refresh()
        end
        if p.choices then importChoices(p.choices,p.picked,reread,"read") end
        if p.scope then
            importChoices({
                {"plan",L["Assignments"],L["Only the roster and assignments. If they belong to another raid, your loot list is paused."]},
                {"loot",L["Loot list"],L["Only the loot list. Your assignments stay as they are."]},
                {"both",L["Both"],L["Replaces your assignments and your loot list."]}},p.scope,function(scope)
                    if importPreview~=p or p.inspect or p.scope==scope then return end
                    p.scope=scope
                    A.offset=0
                    A.notice("")
                    A.refresh()
                end,"scope")
        end
        if p.ask then
            action(5,L["Use it"],nil,nil,c.raised,L["Choose the raid size first."])
            return
        end
        local wrongSplit=p.scope=="loot" and p.wrongSplit
        local lootChange=p.rows and p.scope~="plan"
        local warning=wrongSplit and L["This loot list belongs to a different raid. Choose Both, or load that raid's assignments first."]
            or p.reviewDeliveries and lootChange and L["The master looter changed. Open Council picks and check what was already handed over."]
            or p.reviewPicks and lootChange and L["This removes council picks. Check them before you use it."]
            or p.reviewLocks and lootChange and L["This changes hard reserves. Check them below before you use it."]
            or p.warning
            or lootChange and L["This replaces your whole loot list, on this character only."]
            or p.plan and p.sharing and (A.received and L["This replaces the assignments your raid leader sent, only for you."] or L["This stops sharing your current assignments."])
        W.text(card.warning,warning and ink((lootChange and not (wrongSplit or p.reviewDeliveries or p.reviewPicks or p.reviewLocks or p.warning)) and c.quiet or c.amber,warning) or "")
        -- A code can need both. The card keeps the check, the line above it the consequence.
        if p.plan and p.sharing and p.scope~="loot" and (wrongSplit or lootChange and (p.reviewDeliveries or p.reviewPicks or p.reviewLocks) or p.warning) then
            W.text(f.sub,L[A.received and "Nothing has changed yet. Using it replaces your loot list and the assignments your raid leader sent, only for you."
                or "Nothing has changed yet. Using it stops sharing your current assignments."])
        end
        f.listTop=260
        visible=7
        columns(L["What"],L["Now"],L["After"],L["Change"],828,{12,250,380,500},232)
        if p.inbox then line(L["Version"],"","",tostring(p.revision)) end
        if lootChange then
            for _,r in ipairs(p.rows) do
                local added=r.after-r.before+r.removed
                local change=added>0 and ink(c.mint,L("{1} new",added)) or ""
                if r.removed>0 then change=change..(added>0 and "     " or "")..ink(c.red,L("{1} removed",r.removed)) end
                if r.adjusted and r.adjusted>0 then
                    change=change..(change~="" and "   " or "")..ink(c.amber,L("{1} changed",r.adjusted))
                end
                if p.reviewDeliveries and r==p.rows[1] and change=="" then
                    change=ink(c.amber,L["Same, check what was handed over"])
                end
                line(r.label,tostring(r.before),tostring(r.after),change~="" and change or ink(c.quiet,L["Same"]))
            end
        elseif p.plan and A.db.loot and p.plan.splitScope~=A.splitScope() then
            line(L["Loot list"],"","",ink(c.amber,L["Paused until you import the one for this raid"]))
        elseif not p.season then line(L["Loot list"],"","",ink(c.quiet,L["Stays as it is"])) end
        if p.scope~="plan" and p.picks and #p.picks>0 then
            action(3,L["Council picks"],function()
                p.inspect,p.summaryOffset="picks",A.offset
                if p.reviewDeliveries then A.notice("") end
                A.offset=0
                A.refresh()
            end,"list",nil,p.reviewDeliveries and L["Compare each copy with what the previous master looter handed over."]
                or L["See every new or removed council pick."],L["View picks"])
        end
        if p.plan and p.scope~="loot" then
            line(L["Bosses and pages"],tostring(p.current and #p.current.pages or 0),tostring(#p.plan.pages),
                p.sharing and ink(c.amber,A.received and L["Replaced, only for you"] or L["Replaced, sharing stops"]) or ink(c.quiet,L["Replaced"]))
            line(L["Places filled"],tostring(p.current and p.current.seats or 0),tostring(p.plan.seats),
                p.plan.seats==0 and ink(c.amber,L["No players filled in"]) or ink(c.quiet,L["Replaced"]))
            local filled,total=A.pairCounts(p.plan)
            if filled>0 and total>1 then
                line(L["Bosses with names"],"",L("{1} of {2}",filled,total),filled==total and ink(c.quiet,L["Compare the names with oxm.gg"]) or
                    ink(c.amber,L("{1} without names",(total-filled))))
            end
            local changes=p.changes
            if changes and changes.count>0 then
                line(L["Changed assignments"],"",tostring(changes.count),changes.personal>0 and
                    ink(c.you,L("{1} for you",changes.personal)) or ink(c.quiet,L["None for you"]))
                action(2,L["What changed"],function()
                    p.inspect,p.summaryOffset=true,A.offset
                    A.offset=0
                    A.refresh()
                end,"list",nil,nil,L["View changes"])
            elseif changes then
                line(L["Changed assignments"],"","0",ink(c.quiet,L["Same as before"]))
            end
        elseif not p.season then line(L["Assignments"],"","",ink(c.quiet,L["Stay as they are"])) end
        for _,r in ipairs(p.scope~="plan" and p.rows or {}) do
            if r.example then line(ink(c.amber,r.label),L["Removed"],r.removed>1 and L["For example"] or "",r.example,nil,r.example) end
            for _,lock in ipairs(r.changes or {}) do
                local tint=lock.action=="Removed" and c.red or lock.action=="Added" and c.mint or c.amber
                line(ink(c.amber,L("Hard reserve #{1}",lock.id)),tostring(lock.before),tostring(lock.after),ink(tint,L[lock.action]),nil,L["Reserved copies"],nil,lock.id)
            end
            if r.pick then line(ink(c.mint,L["New council pick"]),"",r.after-r.before+r.removed>1 and L["For example"] or "",r.pick,nil,r.pick) end
        end
        action(5,L["Use it"],not wrongSplit and function()
            local preview=importPreview
            if p.inbox and editor:GetText()~="" then
                back()
                A.notice(L["Use or clear the code in the box first."])
                return
            end
            if preview~=p or not preview.valid(editor:GetText()) then
                back()
                A.notice(p.inbox and L["The update changed or is too old. Open it again."] or L["Something changed. Check the code again."])
                return
            end
            local ok,msg,issue=preview.apply(editor:GetText())
            finish(ok,msg,issue,kept)
        end or nil,"check",wrongSplit and c.raised or c.primary,wrongSplit and L["This loot list belongs to a different raid."] or nil)
        return
    end
    header(L["Import"],L[importHelp])
    W.text(f.pasteHint,ink(c.dim,L["Click here and press Ctrl+V"]))
    -- Raids the sync app brought along come first. Pasting stays below.
    local site=A.site
    local raids=site and site.raids and site.raids() or {}
    local status=site and site.status and site.status()
    local top=128
    if not f.importTitles then
        f.importTitles={W.label(f,34,128,400,24,13,nil,"title"),W.label(f,34,128,400,24,13,nil,"title")}
    end
    f.importTitles[1]:SetShown(#raids>0)
    f.importTitles[2]:SetShown(#raids>0)
    f.importTitles.bound=true
    local pasteFirst=editor:GetText()~="" or #raids==0
    if #raids>0 then
        W.text(f.importTitles[1],ink(c.dim,L["From oxm.gg"]))
        f.total,visible=#raids,3
        A.offset=math.min(A.offset,math.max(0,f.total-visible))
        local filled=pasteFirst
        for i=1,math.min(visible,#raids-A.offset) do
            local raid=raids[A.offset+i]
            local b=siteRow(i)
            local pending=raid.pending and raid.pending.count or 0
            W.text(b.title,raid.name..(raid.instanceName and ink(c.quiet,"    "..raid.instanceName) or ""))
            W.text(b.detail,ink(c.quiet,importTime(raid)))
            local parts=(raid.plan and 1 or 0)+(raid.roster and 1 or 0)+(raid.loot and 1 or 0)
            W.text(b.state,pending>0 and pending<parts and ink(c.amber,L["Has changes"]) or "")
            b.use.oxAction="Import/site/"..raid.splitId
            local primary=pending>0 and not filled
            if primary then filled=true end
            W.bind(b.use,parts==0 and L["Empty"] or pending>0 and L["Use it"] or ink(c.mint,L["In use"]),pending>0 and function()
                local ok,msg,preview=site.load(raid.splitId)
                if preview then openPreview(preview) if msg then A.notice(msg) end
                elseif ok then finish(true,msg,nil,true)
                else A.notice(msg) A.refresh() end
            end or nil,primary and c.primary or c.raised,parts==0 and L["Nothing is filled in on oxm.gg yet."] or pending==0 and L["You already use the newest data of this raid."] or nil)
        end
        top=156+math.min(visible,#raids)*54+6
        W.position(f.importTitles[2],34,top,400,24)
        W.text(f.importTitles[2],ink(c.dim,L["Or paste a code"]))
        top=top+26
    end
    showEditor(#raids>0 and top or nil)
    if not f.plainImport then
        W.bind(f.zoom,L["Open update"],function()
            if editor:GetText()~="" then A.notice(L["Use or clear the code in the box first."]) return end
            local _,msg,preview=A.reviewPlan()
            if not preview then A.notice(msg) return end
            openPreview(preview)
        end,c.raised,L["The companion app brought a newer version of your assignments."])
    end
    local saved=A.db.loot
    local winners=councilTotals(saved)
    local locks=saved and A.settings.hard or 0
    W.position(f.savedLoot,#raids>3 and 184 or 34,517,#raids>3 and 420 or 570,25)
    W.text(f.savedLoot,saved and ink(c.dim,L["Your loot list"]).."    "..ink(c.quiet,L("{1} {1|wish|wishes}",saved.count)..", "..
        L("{1} {1|council pick|council picks}",winners)..", "..L("{1} {1|hard reserve|hard reserves}",locks))
        or ink(c.dim,L["No loot list yet"]))
    f.savedLoot:Show()
    W.bind(f.teamToggle,L["Clear text"],function() editor:SetText("") editor:SetFocus() end,c.raised)
    action(1,L["oxm.gg settings"],function() A.show("Settings","site") end,nil,nil,
        status and status.state=="ok" and L["Connected. See what is loaded and saved."] or L["Connect the OXM Sync app, then your raids appear here by themselves."])
    action(5,L["Check code"],function()
        clearImportError()
        local code=editor:GetText()
        if code:find("^%s*OXR%-RULES:") then
            if not A.settings.profiles.parse(code) then return importError(L["Paste one complete council profile code on its own."]) end
            editor:ClearFocus()
            A.notice("")
            A.settings.previewProfileCode(code)
            return
        end
        local preview,msg,issue=A.readPaste(code)
        if not preview then return importError(msg,issue) end
        openPreview(preview)
    end,"clipboard-paste",pasteFirst and c.primary or c.raised,L["Shows what the code contains. Nothing changes yet."])
    importHint(editor)
end
local cache,priorityIndex,councilIndex,byItem,checkOnly,itemFocus,itemReturn
-- The import owns its claims. Count once per snapshot, without asking the
-- client for item names or icons on every settings refresh.
function A.settings.lootLinks(view,db)
    local l=db.loot
    local S=A.settings
    local picks,items=councilTotals(l)
    local loaded=picks>0
    local detail=loaded and ink(db.stale and c.amber or c.quiet,L(db.stale and "{1} {1|pick|picks} for {2} {2|item|items}, import again" or "{1} {1|pick|picks} for {2} {2|item|items}",picks,items)) or ink(c.quiet,L["None, import them"])
    S.row(view,{key=loaded and "winners" or "importPicks",id="picks",title=L["Council picks"],help=L["Items the council decided on oxm.gg"],value=detail,valueWidth=230,fn=function()
        if not loaded then A.show("Import") return end
        if cache~=l then A.invalidateItems() end
        A.search.reset("council")
        itemReturn=nil
        A.reportVisible,offsets.Priorities,checkOnly,itemFocus,f.claimFilter=nil,0,true,nil,nil
        A.show("Priorities")
    end})
end
ui.picks=A.settings.lootLinks
function A.invalidateItems()
    itemReturn=nil
    if f then f.claimFilter,f.claimAnchor=nil,nil end
    A.search.reset("review")
    A.settings.filterLookup=nil
    A.settings.snapshot,A.settings.picks,A.settings.items=nil,nil,nil
    cache,priorityIndex,councilIndex,byItem,checkOnly,itemFocus=nil,nil,nil,nil,nil,nil
    A.search.reset("claims")
    A.search.reset("council")
end
local function noMatches(history)
    blank("list-ordered",L["No matches"],history and L["Try a raider, item, boss, raid or exact award ID. Clear search for the full list."] or
        L["Try a raider name, item ID or item link. Clear the search to see the full list."])
end
function A.lookupItem(id,fromFilters)
    itemReturn=nil
    if cache~=A.db.loot then A.invalidateItems() end
    if f then f.claimFilter=nil end
    A.reportVisible,offsets.Priorities,checkOnly,itemFocus=nil,0,nil,nil
    if tab=="Priorities" then A.offset=0 end
    if id and id>=1 and id<=99999999 and id%1==0 then itemFocus=id end
    A.settings.filterLookup=fromFilters and itemFocus
    A.show("Priorities")
    if not itemFocus then A.notice(L["Use /oxr item followed by an item ID or link."]) end
end
function A.claimState(name,id,hard,pending,conflict,origin,slotCheck)
    local r=slotCheck or A.active
    if not r or r.item~=id or r.host~=A.me or r.call then r=nil end
    local n=A.resolve(name)
    if conflict then return ink(c.red,L["Not handed over"]) end
    if hard then return ink(c.red,L["Hard reserve"]) end
    if not n then return ink(c.amber,L["No raid match"]) end
    if pending[n] then return ink(c.amber,L("{1} to hand over",pending[n])) end
    local issue=A.unavailable(n,r)
    if issue then return ink(c.amber,L[issue]) end
    if r and r.replies[n]=="Pass" then return ink(c.amber,L["Passed"]) end
    if origin=="LC" and A.sameAward(n,id) then return ink(c.amber,L["Same ID · 7d"]) end
    if A.db.stale then return ink(c.amber,L["Refresh"]) end
    return ink(c.mint,r and r.eligible and L["Eligible"] or L["In group"]),r and r.eligible and n or nil
end
-- Freeze the visit by physical copy. Share the authored names across
-- matching drops and scan only slots intersecting the visible page.
function A.compareSlots()
    if not A.window or not A.master or not A.liveHost() then A.notice(L["Open master loot first."]) return end
    local drops,byItem={},{}
    local list={scan=A.sweep,loot=A.db.loot,db=A.db,total=0}
    ordered(A.drops,drops)
    for _,d in ipairs(drops) do
        local names=byItem[d.item]
        if names and #names>0 then list.duplicates=true end
        if not names then
            local seen={}
            names={}
            byItem[d.item]=names
            for _,claim in ipairs(A.dropClaims(d)) do
                if claim.origin~="LC" then break end
                local key=A.key(A.resolve(claim.name) or claim.name)
                if not seen[key] then names[#names+1]=claim.name seen[key]=true end
            end
        end
        if #names>0 then
            list[#list+1]={drop=d,slot=d.slot,names=names,base=list.total}
            list.total=list.total+#names
        end
    end
    if list.total==0 then A.notice(L["No drop in the queue has a council pick."]) return end
    f.comparison,offsets.Copies=list,0
    A.show("Copies")
end
function A.showCopies()
    local list=f.comparison
    local function blocked()
        if not list or f.comparison~=list or not A.window or list.scan~=A.sweep or list.db~=A.db
            or not A.master or not A.liveHost() then return L["Window changed"] end
        if list.loot~=A.db.loot then return L["Import changed"] end
        if list.loot and list.loot.splitChanged then return L["Raid group changed"] end
        if A.active or A.pending or A.recovery or A.checkingVote or A.checkingRules()
            or A.councilReview or A.loadingCouncil then return L["Paused"] end
    end
    local pause=blocked()
    local pairing=list and list.pairing
    header(pairing and L["Check duplicate drops"] or L["Council picks by slot"],pause and L["Return to Loot queue to review the current drops and council."]
        or pairing and L["See how many council picks can get a copy. Select a row to start the vote."]
        or L["Select a player who can get it to start the vote for that slot. You still choose who gets the item."],
        L["Master loot"])
    columns(L["Source"],L["Item"],L["Council pick"],pairing and L["Picks that get one"] or L["Status"],828,{12,108,436,638})
    local function check(entry,reason,pool)
        local d=entry.drop
        if reason then return nil,reason end
        if A.drops[entry.slot]~=d or d.slot~=entry.slot then return nil,L["Unavailable"] end
        if pool then
            if not pool.checks[d] then return nil,L["Check slot"] end
            return pool.checks[d]
        end
        if not A.masterCopy(d) then return nil,L["Check slot"] end
        local r={item=d.item,host=A.me,replies={}}
        A.scanCandidates(r,d)
        if A.demo then r.eligible=A.units end
        return r
    end
    local function status(d,name,r,issue,deliveries)
        if issue then return ink(c.quiet,issue) end
        local _,hard=A.claims(d.item)
        local pending,conflict=A.pendingCopies(d.item,deliveries)
        return A.claimState(name,d.item,hard,pending,conflict,"LC",r)
    end
    local deliveries=A.deliveryIndex()
    local pools={}
    f.total=list and list.total or 0
    for _,entry in ipairs(list or {}) do
        if entry.base>=A.offset+visible then break end
        if entry.base+#entry.names>A.offset then
            local d=entry.drop
            if pairing and not pause and pools[d.item]==nil then pools[d.item]=A.copyPool(d.item) or false end
            local pool=pools[d.item]
            local r,issue=check(entry,pause,pool)
            for i=math.max(1,A.offset+1-entry.base),math.min(#entry.names,A.offset+visible-entry.base) do
                local name=entry.names[i]
                local state,n=status(d,name,r,issue,deliveries)
                local fit,kept,best,other=A.copyFit(pool,d.slot,n)
                local limited=kept and kept<best
                if fit then
                    state=ink((limited or not kept) and c.amber or c.mint,fit)
                    if not kept then n=nil end
                end
                local identity=n and not A.demo and UnitGUID(A.units[n])
                local function pick()
                    local reason=blocked()
                    local current=pairing and not reason and A.copyPool(d.item)
                    local fresh,why=check(entry,reason,current)
                    local _,now=status(d,name,fresh,why)
                    if not now or now~=n or identity and UnitGUID(A.units[now])~=identity or fit~=A.copyFit(current,d.slot,now) then
                        A.notice(L["Something changed for this player. Check the slot again."])
                        A.invalidate()
                        return
                    end
                    startCouncil(d)
                end
                line(L("Slot {1}",entry.slot),W.item(d.item,24).."   "..itemTitle(d),playerName(A.resolve(name) or name),
                    state,n and pick or nil,limited and (L("Slot {1} for {2} keeps all {3} council picks possible. Start the vote to check.",other,n,best))
                        or n and L["Open council for this copy. No player is selected."] or d.title,
                    n and (limited and c.active or c.forest) or nil,d.item,"copies/"..d.id.."/"..name.."/"..(identity or n or "-")..(fit or ""))
            end
        end
    end
    action(1,L["Loot queue"],function() A.show("Loot") end,"inbox",c.active)
    if not pause and list and A.canPlanVotes(list.scan) then
        action(2,L["Plan votes"],function()
            if blocked() then A.refresh() return end
            A.openVotePlan(list.scan)
        end,nil,c.raised,L["Set the vote order. Nobody is picked or awarded."])
        actions[2].oxAction="Copies/planVotes/"..tostring(list.scan)
    end
    if list and list.duplicates and not pause then
        action(4,pairing and L["All slots"] or L["Check pairs"],function()
            list.pairing=not pairing
            A.refresh()
        end,nil,c.raised,pairing and L["Show who can get each slot."] or L["See how many council picks can get one of the same drops."])
    end
    action(5,L["Recheck"],A.invalidate,"refresh-cw",c.raised,L["Check again who can get each slot. The order stays."])
end
local function showMine()
    local m=A.personal
    local loot,scope=A.db.loot,A.councilRoster()
    local sharing=m.sharing()
    local view=m.view
    local remote=not m.localOnly and (view or m.waiting() or m.error)
    local rows=remote and (view and view.rows or {}) or m.localRows()
    local total=remote and (view and view.total or 0) or #rows
    local pages=math.max(1,math.ceil(total/m.size))
    local page=remote and (view and view.page or 1) or math.min(pages,m.page or 1)
    local source=remote and L["From the master looter"].." • "..L["shown for 60 sec"] or L["Your own import"]
    local hint=sharing and L["Requests enabled for this group. Importing or awarding stops sharing."]
        or remote and (m.waiting() and L["Waiting for the master looter..."] or m.error or source.." • "..L["Only you see this"])
        or loot and source.." • "..L["Only you see this. Shows your current character"]
        or A.host() and L["Load priorities before allowing requests from this group."]
        or L["Request a private copy of your priorities from the master looter."]
    local badge=not remote and A.db.stale and L["Refresh required"] or total>0 and (L("Page {1}",page).." / "..pages) or ""
    header(L["My wishes"].."  •  "..A.me,hint,ink(c.amber,badge))
    action(1,L["Back to list"],function() A.show("Priorities") end,"chevron-left")
    if loot and remote then
        action(2,L["Your own import"],function() m.localOnly=true A.refresh() end)
    elseif not loot then
        action(2,L["Import"],function() A.show("Import") end,"clipboard-paste")
    end
    if sharing then
        action(5,L["Stop requests"],function() m.stop() A.refresh() end,nil,c.active)
    elseif scope and A.freshPriorities() then
        action(5,L["Allow requests"],function()
            ask(L["Let each member see their own council picks, ranks, reserve counts and hard-reserve conflicts? Copies last 60 seconds. A group change stops new requests."],function()
                return m.allow(loot,scope)
            end)
        end,nil,c.active)
    elseif m.waiting() then
        action(5,L["Cancel request"],m.cancel,"x",c.active)
    elseif not A.host() and A.liveController(A.controller) and m.membership() then
        action(5,L["Request mine"],function() m.request(1,0) end,"refresh-cw",c.active)
    elseif scope and loot then
        action(5,L["Refresh import"],function() A.show("Import") end,"clipboard-paste",c.active)
    end
    local function move(n)
        if remote then m.request(n,view.rev) else m.page=n A.refresh() end
    end
    if not remote or not m.waiting() then
        if page>1 then action(3,L["Previous"],function() move(page-1) end,"chevron-left") end
        if page<pages then action(4,L["Next page"],function() move(page+1) end,"chevron-right") end
    end
    if total==0 then
        if remote and not view then
            blank("list-ordered",m.error and L["Nothing from the master looter"] or L["Request sent"],m.error or L["You can leave this screen while you wait."])
        elseif loot or view then
            blank("list-ordered",L["No wishes found"],L["Check the exact character and realm in the OXM export."])
        else
            blank("list-ordered",L["No priorities loaded"],A.host() and L["Import raid priorities to allow requests."] or L["Use Request mine in a group or load your own export."])
        end
        return
    end
    columns(L["Item"],L["Source"],L["Your wish"],L["Status"],nil,{12,342,500,655})
    local labels={S=L["Soft reserve"],M=L["Main spec"],O=L["Off spec"],L=L["Loot council"]}
    local first=remote and 1 or (page-1)*m.size+1
    for i=first,math.min(first+m.size-1,#rows) do
        local r=rows[i]
        local label=A.itemName(r.id)
        local title="#"..r.id..(label==L("Item {1}",r.id) and "" or "   "..label)
        local claim=r.lane=="S" and (L("{1} of {2}",r.count,r.total)) or "#"..r.tier..(r.count>1 and "  x"..r.count or "")
        local status=r.hard and ink(c.amber,L["Hard reserved"])
            or r.lane=="L" and (not remote and A.db.stale and ink(c.amber,L["Update picks"]) or ink(c.you,L["Council pick"])) or L["Listed"]
        line(W.item(r.id).."   "..ink(W.itemColor(r.id),title),labels[r.lane],claim,status,nil,title,nil,r.id)
    end
end
-- A roster check doesn't require an open drop. Keep its query separate
-- from the main table and preserve the return path through item details.
do
    local filters={
        {"issues",N"Issues",115,N"Names we cannot find, offline players and wishes on hard-reserved items.",N"No issues found"},
        {"missing",N"Names",111,N"Names that are missing or fit more than one player.",N"No names to check"},
        {"offline",N"Offline",113,N"Players still on the roster who are currently disconnected.",N"Nobody is offline"},
        {"hard",N"Hard reserve",164,N"Items with both a wish and a hard reserve. Check the reserved quantity before awarding.",N"No overlapping hard reserves"},
        {"sr",N"Soft reserves",169,N"Repeated picks by one player share a row. The total includes absent players.",N"No soft reserves"},
        {"all",N"All",156,N"All wishes. Hard reserves without a wish stay in Priorities.",N"No wishes"},
    }
    function A.settings.reviewClaims(loot)
        local view=A.claimReview(loot)
        if not f.claimBar then
            local bar=CreateFrame("Frame",nil,f)
            f.claimBar=bar
            W.position(bar,22,131,828,32)
            local x=0
            bar.buttons={}
            for i,filter in ipairs(filters) do
                bar.buttons[i]=W.button(bar,x,0,filter[3]-2,32,"",nil,nil,13)
                x=x+filter[3]
            end
        end
        f.checkingClaims=true
        f.claimBar:Show()
        local key=f.claimFilter
        local list=view[key]
        local empty
        for i,filter in ipairs(filters) do
            local k=filter[1]
            local b=f.claimBar.buttons[i]
            local label=L[filter[2]].."  "..#view[k]
            if key==k then empty=L[filter[5]] end
            b.oxAction="Priorities/review/"..k
            W.bind(b,key==k and ink(c.amber,label) or label,function()
                if key==k then return end
                f.claimFilter,f.claimAnchor,A.offset=k,nil,0
                A.refresh()
            end,key==k and c.active or c.raised,filter[4])
        end
        local rows,_,_,searching=A.search.list(f,"review",list,nil,nil,loot)
        local hint=loot.splitChanged and L["From another raid group. Import this raid's priorities from oxm.gg."]
            or A.db.stale and L["Refresh required. Import new priorities from oxm.gg before you use this list."]
            or key=="sr" and L["Picks per player and total picks for the item. Repeat picks still give one roll."]
            or key=="hard" and L["Check reserved quantities on each item. A hard reserve can cover fewer copies than dropped."]
            or key=="missing" and L["Check the spelling and realm on oxm.gg. The addon cannot match names it is not sure about."]
            or L["Select an item to see everyone who wants it. In group only means they are in the raid."]
        header(L["Check names"],hint,ink(c.amber,searching and (L("{1} of {2} rows",#rows,#list))
            or L("{1} SR {1|pick|picks}",view.picks).."   /   "..L("{1} {1|row|rows}",#view.all)))
        visible=9
        f.total=#rows
        action(1,L["Priorities"],function()
            f.claimFilter,f.claimAnchor=nil,nil
            A.refresh()
        end,"chevron-left",c.active)
        action(2,L["Import"],function() A.show("Import") end,"clipboard-paste")
        if A.active then action(4,L["Back to loot"],function() A.show("Loot") end) end
        if #rows==0 then
            if searching then noMatches()
            else blank("list-ordered",empty,L["Select another filter or return to Priorities to review the full import."]) end
            f.claimAnchor=nil
            return
        end
        columns(L["Item"],L["Raider"],L["Wish"],L["Roster check"],nil,{12,253,473,606},171)
        local anchor=f.claimAnchor
        if anchor and anchor.source~=list and A.offset>0 then
            for i,row in ipairs(rows) do
                if row.id==anchor.id and row.name==anchor.name and row.origin==anchor.origin then
                    A.offset=i-1
                    break
                end
            end
        end
        A.offset=math.min(A.offset,math.max(0,#rows-visible))
        local top=rows[A.offset+1]
        f.claimAnchor={source=list,id=top.id,name=top.name,origin=top.origin}
        for i=A.offset+1,math.min(#rows,A.offset+visible) do
            local row=rows[i]
            local id=row.id
            local name=A.itemName(id)
            local title="#"..id..(name==L("Item {1}",id) and "" or "  "..name)
            local lane=row.origin=="SR" and (L("SR {1} of {2}",row.count,row.total))
                or row.origin=="LC" and L["Council pick"] or "#"..row.tier.." "..L[row.os and "OS" or "MS"]
            local state=row.issue and ink(c.amber,L[row.issue]) or not row.hard and ink(c.mint,L["In group"]) or ""
            if row.hard then state=state..ink(c.red,row.issue and "  "..L["+ HR"] or L["Hard reserve"]) end
            local mine=row.player==A.me
            local tip=row.name..(row.player and row.name~=row.player and "  /  "..row.player or "").."    "..lane
            if row.hard then tip=tip.."\n"..A.hardLabel(id,L["Hard reserve"]) end
            if row.note~="" then tip=tip.."\n"..row.note end
            line(W.item(id).."  "..ink(W.itemColor(id),title),W.person(row.name,mine),ink(c.amber,lane),state,function()
                itemFocus,A.offset=id,0
                A.refresh()
            end,tip,mine and c.forest or nil,id,"review/"..id.."/"..row.name.."/"..lane)
        end
    end
end
local function showPriorities()
    if A.reportVisible and f.claimFilter then
        f.claimFilter,f.claimAnchor,itemFocus,itemReturn=nil,nil,nil,nil
    end
    if f.claimFilter and not itemFocus and A.db.loot then return A.settings.reviewClaims(A.db.loot) end
    if itemFocus and itemReturn and cache==A.db.loot then
        local awards=A.itemAwards(itemFocus) or {}
        header("#"..itemFocus.."    "..ink(W.itemColor(itemFocus),A.itemName(itemFocus)),
            L["Player awards recorded on this character across raids. Check the raid before counting a copy."],
            ink(c.amber,L["Past 7 days"]))
        columns(L["Player"],L["Reason"],L["Boss"],L["Awarded"],nil,{12,242,380,660})
        f.total=#awards
        A.offset=math.min(A.offset,math.max(0,#awards-visible))
        if #awards==0 then blank("history",L["No recent awards"],L["Earlier awards are available in History."]) end
        for i=A.offset+1,math.min(A.offset+visible,#awards) do
            local e=awards[i]
            local where=e.boss and e.boss~="" and e.boss or e.instance and e.instance~="" and e.instance or L["Unknown"]
            line(W.person(e.player,A.same(e.player,A.me),e.class),ink(c.amber,e.response..(e.manual and "  "..L["Manual"] or "")),
                where,L.date("%d %b   %H:%M",e.at),nil,(e.instance or "").."    "..(e.boss or "").."\n"..e.id,nil,itemFocus)
        end
        action(1,L["Back to item"],function()
            A.offset,itemReturn=itemReturn,nil
            A.refresh()
        end,"chevron-left",c.active)
        action(4,L["Back to loot"],function() A.show("Loot") end)
        return
    end
    if itemFocus and not A.reportVisible and A.itemAwards(itemFocus) then
        action(2,L["Item awards"],function()
            itemReturn,A.offset=A.offset,0
            A.refresh()
        end,"history",nil,L["Check local player awards for this exact ID across raids in the past seven days."])
    elseif A.report and not f.claimFilter then
        action(2,A.reportVisible and L["Live priorities"] or L["Season report"],function()
            A.reportVisible=not A.reportVisible
            A.offset=0
            A.refresh()
        end,"list-ordered")
    end
    if A.report and A.reportVisible then
        local report=A.search.list(f,"season",A.report,nil,nil,A.report)
        header(L["Wishlist season report"],L["Only you see this. Shows the rank on the wishlist and the rank that counts. Use the Gargul export for live priorities."],
            ink(c.amber,L("{1} {1|wish|wishes}",#report)))
        action(1,L["Import"],function() A.show("Import") end,"clipboard-paste",c.active)
        action(5,L["Close report"],function() A.search.reset("season") A.report,A.reportVisible,A.offset=nil,nil,0 A.refresh() end,"x")
        columns(L["Item / token target"],L["Character"],L["Rank / counts as"],L["State"],nil,{12,269,485,654})
        f.total=#report
        if f.total==0 then noMatches() end
        A.offset=math.min(A.offset,math.max(0,f.total-visible))
        for i=A.offset+1,math.min(A.offset+visible,f.total) do
            local r=report[i]
            local label=W.item(r.item).."   "..(r.target and (r.item.." > "..r.target) or ink(W.itemColor(r.item),A.itemName(r.item)))
            line(label,W.person(r.name,A.same(r.name,A.me)),ink(c.amber,r.rank.." / "..(r.effective or L["Hidden"])).."   "..r.lane,r.state,nil,
                r.name.."   /   "..r.publication.."   /   "..r.state,nil,r.item)
        end
        return
    end
    if not A.demo then action(5,L["My wishes"],function() A.show("Mine") end,nil,nil,nil,L["My claims"]) end
    local l=A.db.loot
    local none=not l or not next(l.items) and not next(l.hard)
    header(L[l and l.kind or "Priorities"],none and L["Who gets an item first."] or l and l.splitChanged and L["From another raid group. Import this raid's loot priorities from oxm.gg."] or L["Equal numbers are ties. Refresh from oxm.gg after awards."],
        A.db.stale and ink(c.amber,L["Refresh required"]) or l and ink(c.quiet,A.priorityCounts(l)) or "")
    local host=A.host() or not IsInGroup()
    action(1,L["Import"],function() A.show("Import") end,"clipboard-paste",none and host and c.primary or nil)
    if none then
        blank("list-ordered",L["No priorities loaded"],host and L["Export wishlists, council picks or reserves on oxm.gg, then choose Import."]
            or L["The master looter loads the list. Choose My wishes to ask for yours."])
        return
    end
    if cache~=l then
        local ids={}
        for k in pairs(l.items) do ids[#ids+1]=k end
        for k in pairs(l.hard) do if not l.items[k] then ids[#ids+1]=k end end
        table.sort(ids,function(a,b) return tonumber(a)<tonumber(b) end)
        priorityIndex,councilIndex,byItem={},{},{}
        for _,id in ipairs(ids) do
            local key=tonumber(id)
            local list={}
            byItem[key]=list
            local function add(claim)
                local row={id=key,claim=claim}
                priorityIndex[#priorityIndex+1]=row
                list[#list+1]=row
                if claim and claim.origin=="LC" then councilIndex[#councilIndex+1]=row end
            end
            if l.hard[id] then add() end
            for _,claim in ipairs(l.items[id] or {}) do add(claim) end
        end
        cache=l
    end
    if not itemFocus and #priorityIndex>0 then
        action(12,L["Check names"],function()
            A.search.reset("review")
            f.claimFilter,f.claimAnchor,A.offset="issues",nil,0
            A.refresh()
        end,nil,c.raised,L["Find unmatched names, offline raiders and hard-reserve conflicts."])
    end
    local index=itemFocus and (byItem[itemFocus] or {}) or checkOnly and councilIndex or priorityIndex
    local filtered
    if not itemFocus then
        local rows,first,last,searching=A.search.list(f,checkOnly and "council" or "claims",index,nil,nil,l)
        index,filtered=rows,searching
    end
    if itemFocus or checkOnly then
        local title=itemFocus and ("#"..itemFocus.."    "..ink(W.itemColor(itemFocus),A.itemName(itemFocus))) or L["Council picks"]
        header(title,A.db.stale and (itemFocus and A.itemAwards(itemFocus) and
            L["Item awards shows who already got it. Import fresh priorities from oxm.gg."] or
            L["Import fresh priorities from oxm.gg before you use this list."]) or
            itemFocus and L["Eligible means they can get this drop. In group only means they are in the raid."] or
            L["Select an item to compare players. In group means they are in the raid."],
            A.db.stale and ink(c.amber,L["Refresh required"]) or ink(c.amber,L("{1} {1|entry|entries}",#index)))
        columns(L["Item"],L["Raider"],L["Priority"],L["Status"],nil,{12,283,486,640})
    else
        if filtered then
            header(L[l.kind],L["Select an item to see everyone who wants it."],
                A.db.stale and ink(c.amber,L["Refresh required"]) or ink(c.mint,L("{1} of {2} wishes",#index,#priorityIndex)))
        end
        columns(L["Item"],L["Raider"],L["Priority"],L["Main spec or off spec"],nil,{12,310,553,646})
    end
    if #councilIndex>0 or itemFocus then
        action(3,itemFocus and L["Back to list"] or checkOnly and L["Everyone"] or L["Council picks"],function()
            if itemFocus then itemFocus,A.settings.filterLookup=nil,nil else checkOnly=not checkOnly end
            A.offset=0
            A.refresh()
        end,nil,c.active)
    end
    if itemFocus and A.settings.filterLookup==itemFocus then
        action(4,L["Back to settings"],function() A.show("Filters") end)
    elseif A.active or itemFocus then action(4,L["Back to loot"],function() A.show("Loot") end) end
    if #index==0 then
        if filtered then noMatches() else blank("list-ordered",L["No wishes imported"],L["Check the item ID or load a new export."]) end
    end
    -- Resolve only visible icons and item names, including on a roster refresh.
    f.total=#index
    local pending,conflict,last
    local deliveries=(itemFocus or checkOnly) and A.deliveryIndex()
    A.offset=math.min(A.offset,math.max(0,f.total-visible))
    for j=A.offset+1,math.min(A.offset+visible,f.total) do
        local entry=index[j]
        local claim,id=entry.claim,entry.id
        local title=A.itemName(id)
        if title==L("Item {1}",id) then title="#"..id end
        local function focus()
            itemFocus,A.offset=id,0
            A.refresh()
        end
        local selectItem=not itemFocus and focus or nil
        title=W.item(id).."   "..ink(W.itemColor(id),title)
        if claim then
            local mine=A.same(claim.name,A.me)
            local lane=claim.origin=="LC" and (A.db.stale and ink(c.amber,L["Update picks"]) or ink(c.you,L["Council pick"]))
                or L[claim.origin or ""].."  "..(claim.os and "OS" or "MS")
            local third,fourth=ink(c.amber,"#"..claim.tier),lane
            if itemFocus or checkOnly then
                if last~=id then pending,conflict=A.pendingCopies(id,deliveries) last=id end
                third=claim.origin=="Rank" and L("Rank {1}",third).."   "..(claim.os and "OS" or "MS") or lane
                fourth=A.claimState(claim.name,id,l.hard[tostring(id)],pending,conflict,claim.origin)
            end
            line(title,W.person(claim.name,mine),third,fourth,selectItem,claim.note,
                mine and c.forest or nil,id,"claim/"..id.."/"..claim.name.."/"..lane.."/"..claim.tier)
        else
            local n=l.quantities and l.quantities[tostring(id)]
            line(title,ink(c.red,L["Hard reserve"]),n and L("{1} reserved",n) or L["No count"],L["Review each copy"],selectItem,n and L["Original count from OXM. Review each drop."] or L["Quantity missing. Check hard reserves on OXM."],nil,id,"hard/"..id)
        end
    end
end
local period=1
local periods={{N"Not on oxm.gg yet",nil,N"Show: not sent"},{N"Everything",nil,N"Show: everything"},{N"Last 6 hours",21600,N"Show: 6 hours"},{N"Last 24 hours",86400,N"Show: 24 hours"},{N"Last 7 days",604800,N"Show: 7 days"}}
local pendingCache,review
local function resetHistoryView()
    review,format,A.offset=nil,nil,0
    editor:ClearFocus()
    editor:SetText("")
    A.refresh()
end
local function unsubmitted()
    local h=A.db.history
    if not pendingCache or pendingCache.h~=h or pendingCache.n~=#h or pendingCache.last~=A.db.lastUpload then
        local list={}
    for _,e in ipairs(h) do if type(e)=="table" and not e.uploaded and A.exportable(e) then list[#list+1]=e end end
        pendingCache={h=h,n=#h,last=A.db.lastUpload,list=list}
    end
    return pendingCache.list
end
local function markSubmitted(batch)
    if review~=batch or batch.db~=A.db or editor:GetText()~=batch.csv
        or A.export(batch.format,nil,nil,batch.entries)~=batch.csv then
        return false,L["Preview changed. Reopen the export before marking it."]
    end
    for i,row in ipairs(batch.entries) do
        if (row.splitScope or "legacy")~=batch.key or row.uploaded~=batch.sent[i] then
            return false,L["Award details changed. Reopen the export."]
        end
    end
    local id=(A.db.batchNumber or 0)+1
    A.db.batchNumber,A.db.lastUpload=id,id
    for _,row in ipairs(batch.entries) do
        if not row.uploaded then row.uploaded=id end
    end
    period=1
    A.search.reset("history")
    resetHistoryView()
    return true,L["Marked as sent. Undo mark takes it back."]
end
local raidView
local function showRaidAwards()
    local feed=A.raidAwards
    local rows=feed and feed.rows or {}
    if feed then rows=A.search.list(f,"raid",rows,nil,nil,feed.start) else A.search.reset("raid") end
    local audience=A.awardAudience()
    header(L["Shared awards"],feed and (L("From {1}. The last 40 awards of this raid.",A.controller))
        or L["Everyone with OXM can see the last 40 awards while this is on."],
        feed and ink(c.mint,L("{1} shared",#rows)) or ink(c.dim,L["Not shared"]))
    action(1,L["My history"],function() raidView=nil resetHistoryView() end)
    if feed then
        action(2,L["Shared totals"],function() A.show("SharedTotals") end,nil,c.raised,
            L["How many of the last 40 awards each player got."])
        actions[2].oxAction="History/sharedTotals/"..tostring(feed.start)
    end
    action(3,L["Chat settings"],function() A.show("Settings","chat") end,nil,nil,L["Winners can also be posted in the group chat."])
    if audience then
        action(5,feed and L["Stop sharing"] or L["Start sharing"],function()
            ask(feed and L["Stop sharing and empty this list? Others may still have what was already sent."]
                or L["Share new awards with the whole group? Everyone gets the winner, item, reason and time. Notes, votes and gear are not shared."],function()
                if feed~=A.raidAwards then return false,L["Sharing changed. Look again."] end
                return A.shareAwards(audience,not feed)
            end)
        end,nil,feed and c.raised or c.primary)
    elseif not A.host() and not A.demo and A.controller then
        action(5,L["Ask again"],A.request)
    end
    if #rows==0 then
        if feed and #feed.rows>0 then return noMatches() end
        blank("history",feed and L["Waiting for the next award"] or L["No shared awards"],
            feed and L["Awards from now on appear here."]
            or audience and L["Start sharing before the next award. Older awards are not sent."]
            or L["The master looter can share new awards with the group."])
        return
    end
    columns(L["Item"],L["Player"],L["Reason"],L["When"],nil,{12,310,550,676})
    f.total=#rows
    A.offset=math.min(A.offset,math.max(0,f.total-visible))
    for i=#rows-A.offset,math.max(1,#rows-A.offset-visible+1),-1 do
        local e=rows[i]
        line(W.item(e.item).."   "..itemTitle({item=e.item,title=A.itemName(e.item)}),W.person(e.player,A.same(e.player,A.me)),
            ink(c.amber,reasonLabels[e.reason]),ink(c.quiet,L.date("%d %b   %H:%M",e.at)),nil,
            L("Reported by {1}. Not copied for oxm.gg.",A.controller),nil,e.item)
    end
end
local function openRollReview(entry,award)
    for _,row in ipairs(A.db.rollHistory or {}) do
        if row==entry then
            f.rollReview={entry=entry,index=1,db=A.db,award=award}
            offsets.RollResults=0
            A.show("RollResults")
            return
        end
    end
    A.refresh()
end
-- A local view over the append-only history. Nothing here changes the pending
-- export, marks a batch or contributes to the shared raid feed.
local function historyDate(at,pattern)
    if type(at)~="number" or at<=0 or at%1~=0 or at>time() then return L["Check date"] end
    return L.date(pattern or "%d %b %Y",at)
end
local function stateOf(e)
    local fix=e.fixes and e.fixes[#e.fixes]
    if e.deleted then return ink(c.quiet,L["Deleted"]),L("Deleted {1} by {2}.",L.date("%d %b, %H:%M",e.deleted.at),tostring(e.deleted.by))..(e.siteGone and " "..L["Gone from oxm.gg too."] or e.siteKept and " "..L["Somebody changed it on oxm.gg, so it stayed there."]
        or e.deleted.sent and " "..L[A.site.status().state=="ok" and "Type /reload, then the OXM Sync app deletes it on oxm.gg." or "Delete it on oxm.gg too."] or "") end
    local function same(v) return v and v.player==e.player and v.response==e.response end
    if fix and fix.sent and not same(e.site) then
        return ink(c.amber,L["Changed here"]),same(e.siteKept) and L["Somebody changed this award on oxm.gg, so it stayed as it is there."]
            or A.site.status().state=="ok" and L["Type /reload, then the OXM Sync app sends the change."]
            or L["oxm.gg still has the award as it was before. Change it there too."]
    end
    if e.uploaded==true then return ink(c.mint,L["On oxm.gg"]),L["oxm.gg has this award."] end
    if e.uploaded then return ink(c.quiet,L["Marked as sent"]),L["You marked it as copied to oxm.gg."] end
    if not A.exportable(e) then return ink(c.dim,L["Only here"]),L["Guild bank and disenchant are not sent to oxm.gg."] end
    local site=A.site.status()
    return ink(c.quiet,L["Waiting for upload"]),site.state=="ok" and (e.at>=A.tonight.loadedAt() and L["Type /reload, then the OXM Sync app sends it."] or L["Saved. Keep the OXM Sync app open, it sends the award."])
        or L["Start the OXM Sync app, or use Copy for oxm.gg."]
end
A.awardState=stateOf
local function wholeAward(e)
    return type(e)=="table" and type(e.item)=="number" and type(e.id)=="string" and type(e.player)=="string"
        and type(e.title)=="string" and type(e.response)=="string"
end
local function openAward(e)
    f.award={row=e,db=A.db,back=A.offset}
    A.offset=0
    A.notice("")
    A.refresh()
end
function ui.award(e) A.show("History") openAward(e) end
-- One award with everything known about it. Player and reason can be corrected
-- here, and the award can be deleted. What it said before is never lost.
local function showAward(view)
    local e=view.row
    local where=e.deleted and A.db.deletedAwards or A.db.history
    local found
    for i=#(where or {}),1,-1 do if where[i]==e then found=true break end end
    local function close()
        f.award,A.offset=nil,view.back or 0
        A.refresh()
    end
    if not found then
        header(L["Award"],L["It is not in your history any more."])
        action(1,L["Back"],close,"chevron-left")
        blank("history",L["Award not found"],L["Go back to the list."])
        return
    end
    hero(e.item,e.quality)
    local status,why=stateOf(e)
    local function change(field,value,label)
        ask((field=="player" and L["Change who got this item?"] or L["Change the reason?"]).."\n"..itemTitle(e).."\n"..L("{1}  to  {2}",field=="player" and e.player or reasonLabels[e.response] or e.response,label)..(e.uploaded and "\n"..L["oxm.gg already has this award. Change it there too."] or ""),function()
            if f.award~=view or A.db~=view.db then return false,L["The award changed. Open it again."] end
            local ok,msg=A.fixAward(e,field,value)
            if ok then view.mode,A.offset=nil,0 end
            return ok,msg
        end,nil,nil,nil,L["Change it"])
    end
    header(itemTitle(e),view.mode=="player" and L["Who really got it?"] or view.mode=="response" and L("Why did {1} get it?",e.player)
        or historyDate(e.at,"%A %d %B, %H:%M")..(e.boss and e.boss~="" and "    "..e.boss or ""),not view.mode and status or nil)
    if view.mode then
        action(1,L["Back"],function() view.mode,A.offset=nil,0 A.refresh() end,"chevron-left")
        if view.mode=="response" then
            columns(L["Reason"],"","","",nil,{12,300,500,690})
            for _,key in ipairs({"MS","OS","BIS","Bank","DE"}) do
                local now=key==e.response
                line(reasonLabels[key],now and ink(c.quiet,L["Now"]) or A.exportable({response=key}) and "" or ink(c.quiet,L["Not sent to oxm.gg"]),nil,nil,
                    not now and function() change("response",key,reasonLabels[key]) end or nil,nil,nil,nil,"fix/"..key)
            end
            return
        end
        columns(L["Player"],"","","",nil,{12,300,500,690})
        local names,seen={},{}
        local function add(name,group)
            local key=A.key(name)
            if seen[key] or name=="" then return end
            seen[key]=true
            names[#names+1]={name=name,group=group}
        end
        for name in pairs(A.units) do add(name,true) end
        table.sort(names,function(a,b) return a.name<b.name end)
        for i=#A.db.history,math.max(1,#A.db.history-300),-1 do
            local row=A.db.history[i]
            if wholeAward(row) then add(row.player) end
        end
        f.total=#names
        A.offset=math.min(A.offset,math.max(0,f.total-visible))
        for i=A.offset+1,math.min(f.total,A.offset+visible) do
            local n=names[i]
            local now=A.key(n.name)==A.key(e.player)
            line(W.person(n.name,A.same(n.name,A.me)),ink(c.quiet,now and L["Now"] or n.group and L["In your group"] or L["Got loot before"]),nil,nil,
                not now and function() change("player",n.name,n.name) end or nil,nil,nil,nil,"fix/"..n.name)
        end
        return
    end
    action(1,L["Back"],close,"chevron-left")
    local roll=not e.deleted and A.rollDelivery(e)
    local council=not e.deleted and A.decisionSummary(e)
    action(2,L["Vote details"],council and function() A.openDecision(e) end or nil,nil,nil,not council and L["No council vote was saved for this award."] or nil)
    action(3,L["Roll details"],roll and function() openRollReview(roll,e) end or nil,nil,nil,not roll and L["Nobody rolled for this award."] or nil)
    if e.deleted then
        action(5,L["Restore"],function() run(function() return A.restoreAward(e) end) end,nil,c.primary,L["Puts the award back into your history."])
    else
        action(5,L["Delete award"],function()
            ask(L["Delete this award?"].."\n"..L("{1}  to  {2}",itemTitle(e),e.player).."\n"..L["It no longer counts and is not sent to oxm.gg."]..(e.uploaded and " "..L["oxm.gg already has it, delete it there too."] or "").." "..L["You can restore it under Saved awards."],function()
                if f.award~=view or A.db~=view.db then return false,L["The award changed. Open it again."] end
                return A.deleteAward(e)
            end,nil,nil,nil,L["Delete it"])
        end,nil,nil,L["The item, the player and who deleted it stay saved."])
    end
    f.listTop=131
    visible=11
    cols={12,200,690}
    local edit=not e.deleted
    line(ink(c.quiet,L["Player"]),W.person(e.player,A.same(e.player,A.me),e.class),edit and ink(c.amber,L["Change"]) or "",nil,
        edit and function() view.mode,A.offset="player",0 A.refresh() end or nil,edit and L["Correct who got the item."] or nil,nil,nil,"award/player")
    line(ink(c.quiet,L["Reason"]),reasonLabels[e.response] or e.response,edit and ink(c.amber,L["Change"]) or "",nil,
        edit and function() view.mode,A.offset="response",0 A.refresh() end or nil,edit and L["Correct why the player got it."] or nil,nil,nil,"award/reason")
    local answer=e.reply=="Waiting" and L["No answer"] or (e.reply=="PASS" or e.reply=="Pass") and L["Pass"] or reasonLabels[e.reply] or e.reply or L["Unknown"]
    line(ink(c.quiet,L["Answer"]),answer..(e.note and e.note~="" and ink(c.quiet,"    ")..e.note or ""),nil,nil,nil,e.note)
    line(ink(c.quiet,L["Votes and roll"]),L("{1} {1|vote|votes}",e.votes or 0)..((e.rollTrail or e.roll) and "    "..L("Roll {1}",e.rollTrail or e.roll) or ""))
    if e.reserveCopy then line(ink(c.quiet,L["Hard reserve"]),e.reserveCopy=="HR" and L["The reserved copy"] or L["An extra copy"]) end
    line(ink(c.quiet,L["Raid"]),(e.instance and e.instance~="" and e.instance or L["Unknown"])..(e.boss and e.boss~="" and "    "..e.boss or ""))
    line(ink(c.quiet,L["Handed over"]),e.receipt and L["Loot message from the game"] or e.partner and L("Trade with {1}",e.partner) or e.manual and L["Confirmed by hand"] or L["Confirmed"])
    line(ink(c.quiet,L["oxm.gg"]),status..ink(c.quiet,"    "..why))
    local fixes=e.fixes or {}
    for i=#fixes,1,-1 do
        local fix=fixes[i]
        local what=fix.field=="player" and L("Player was {1}",tostring(fix.was)) or fix.field=="response" and L("Reason was {1}",(reasonLabels[fix.was] or tostring(fix.was))) or L["Restored after it was deleted"]
        line(ink(c.amber,i==#fixes and L["Corrected"] or ""),what..ink(c.quiet,"    "..L("{1} by {2}",L.date("%d %b, %H:%M",fix.at),tostring(fix.by))))
    end
end
-- Keep the exact copy, even if a second delivery lands while the review is open.
function A.openDecision(e)
    if not A.decisionSummary(e) then return end
    local history=A.db.history
    for i=#history,1,-1 do
        if history[i]==e then
            f.decision={history=history,index=i,entry=e}
            A.show("Decision")
            return
        end
    end
end
local function showSavedAwards(view)
    local h=A.db.history
    local p=view.preview
    if not p or view.history~=h or p.total~=#h or view.batch~=A.db.lastUpload or view.days~=p.days then
        p=A.historyPreview(view.days)
        view.preview,view.history,view.batch=p,h,A.db.lastUpload
    end
    local days=L("{1} days",p.days)
    local categories={
        {"unsent",L["Not on oxm.gg yet"],L["For players, not sent and not marked"]},
        {"undo",L["Last marked"],L["Undo mark still works for these"]},
        {"marked",L["Sent, older"],L("Sent or marked, older than {1}",days)},
        {"recent",L["Sent, recent"],L("Sent or marked in the last {1}",days)},
        {"localOnly",L["Bank and disenchant"],L["Never sent to oxm.gg"]},
        {"check",L["Needs a look"],L["Something is missing or wrong in these"],c.amber},
        {"deleted",L["Deleted"],L["You can restore them"]},
    }
    p.groups.deleted=A.db.deletedAwards or {}
    if view.group then
        local group=categories[view.group]
        local list=p.groups[group[1]]
        header(group[2],group[3]..".",ink(c.quiet,#list==1 and L["1 award"] or L("{1} awards",#list)))
        action(1,L["Back"],function() view.group,A.offset=nil,0 A.refresh() end,"chevron-left",nil,nil,L["Back to review"])
        columns(L["Item"],L["Player"],group[1]=="check" and L["What is wrong"] or L["Reason"],L["Date"],nil,{12,302,534,688})
        f.total=#list
        A.offset=math.min(A.offset,math.max(0,#list-visible))
        for i=#list-A.offset,math.max(1,#list-A.offset-visible+1),-1 do
            local e=type(list[i])=="table" and list[i] or {}
            local item=type(e.item)=="number" and e.item>0 and e.item%1==0 and e.item
            local title=type(e.title)=="string" and e.title or (item and L("Item {1}",item) or L["Unknown item"])
            local player=type(e.player)=="string" and e.player
            local detail=reasonLabels[e.response] or L["Unknown"]
            if group[1]=="check" then detail=L[A.historyIssue(list[i],p.now) or "Unknown"] end
            line(item and W.item(item).."   "..ink(W.itemColor(item,e.quality),title) or title,
                player and W.person(player,A.same(player,A.me),e.class) or L["Unknown player"],
                ink(group[4] or c.quiet,detail),ink(c.quiet,historyDate(e.at)),wholeAward(e) and function() openAward(e) end or nil,
                title.."\n"..(player or L["Unknown player"]),nil,item,type(e.id)=="string" and "saved/award/"..e.id or nil)
        end
        return
    end
    header(L["Saved awards"],L["Everything saved on this character."],ink(c.quiet,p.total==1 and L["1 award"] or L("{1} awards",p.total)))
    action(1,L["Back"],function() f.historyReview=nil A.offset=0 A.refresh() end,"chevron-left",nil,nil,L["Back to history"])
    if p.total==0 and #p.groups.deleted==0 then return blank("history",L["No saved awards"],L["Awards appear here when a player got the item."]) end
    action(5,days,function()
        view.days=({[30]=90,[90]=180,[180]=365,[365]=30})[p.days]
        A.refresh()
    end,"history",nil,L["Where older awards start. Nothing is deleted."],"days")
    columns(L["Kind"],L["Awards"],"","",nil,{12,240,330,740})
    for i,group in ipairs(categories) do
        local index,n=i,#p.groups[group[1]]
        local color=n>0 and (group[4] or c.pearl) or c.quiet
        line(ink(color,group[2]),ink(color,n),ink(c.dim,group[3]),n>0 and ink(c.amber,L["Open"]) or "",
            n>0 and function() view.group,A.offset=index,0 A.refresh() end or nil,nil,nil,nil,"saved/"..group[1])
    end
    if p.oldest then
        line(ink(c.quiet,L["Oldest award"]),"",ink(c.dim,L("{1}, {2} older than {3}",historyDate(p.oldest),p.older,days)))
    end
end
-- The list with a line for each day. Rebuilt only when the awards change.
local dayCache
local function dayLines(entries,first,last)
    local top=entries[last]
    if dayCache and dayCache.entries==entries and dayCache.first==first and dayCache.last==last and dayCache.top==top then return dayCache.list end
    local list,day={},nil
    for i=last,first,-1 do
        local e=entries[i]
        local at=type(e)=="table" and e.at
        local key=historyDate(at,"%Y%m%d")
        if key~=day then
            day=key
            list[#list+1]={day=historyDate(at,"%A %d %B %Y")}
        end
        list[#list+1]={i=i}
    end
    dayCache={entries=entries,first=first,last=last,top=top,list=list}
    return list
end
local function awardLine(e,tag)
    if not wholeAward(e) then
        line(ink(c.amber,L["Incomplete award"]),"","",ink(c.quiet,L["See Saved awards"]))
        return
    end
    local status,why=stateOf(e)
    local reason=reasonLabels[e.response] or L["Unknown"]
    local reply=e.reply=="Waiting" and L["No answer"] or reasonLabels[e.reply] or e.reply
    line(W.item(e.item).."   "..itemTitle(e),W.person(e.player,A.same(e.player,A.me),e.class),ink(c.pearl,reason),
        ink(c.quiet,e.boss and e.boss~="" and e.boss or e.instance or ""),function() openAward(e) end,
        historyDate(e.at,"%d %b, %H:%M").."    "..(e.instance or "").."\n"..L("{1} {1|vote|votes}",e.votes or 0)..((e.rollTrail or e.roll) and "    "..L("Roll {1}",e.rollTrail or e.roll) or "").."\n"..L["Answer"].."    "..(reply or L["Unknown"])..(e.manual and "\n"..L["Confirmed by hand"] or "")..(e.reserveCopy and "\n"..(e.reserveCopy=="HR" and L["Reserved copy"] or L["Extra copy"]) or "")..(e.note and e.note~="" and "\n"..e.note or "").."\n"..why,
        nil,e.item,(tag or "award").."/"..e.id)
    lines[#lines].v[4]=status
end
local function showHistory()
    if review and review.db~=A.db then format,review=nil,nil end
    if raidView then return showRaidAwards() end
    if f.historyReview and f.historyReview.db~=A.db then f.historyReview=nil end
    if f.award and f.award.db~=A.db then f.award=nil end
    if f.award then return showAward(f.award) end
    if f.historyReview then return showSavedAwards(f.historyReview) end
    local entries=review and review.source or (period==1 and unsubmitted() or A.db.history)
    local first,last=1,#entries
    local range=periods[period]
    if not review and range[2] then
        local cutoff=time()-range[2]
        first=last+1
        while first>1 and type(entries[first-1])=="table" and type(entries[first-1].at)=="number" and entries[first-1].at>=cutoff do first=first-1 end
    end
    local filtered
    if not format then entries,first,last,filtered=A.search.list(f,"history",entries,first,last,period) end
    local total=last-first+1
    local warning=L["Pick one kind of text for a raid. Importing the same raid twice in two kinds counts it twice."]
    if not format then
        action(12,L["Totals"],function() A.show("Totals") end,nil,c.raised,L["How many items each player got."])
        action(1,filtered and L["Copy matches"] or L["Copy for oxm.gg"],total>0 and function()
            review=filtered and {db=A.db,source=entries,matched=true} or nil
            format="RC"
            A.refresh()
        end or nil,nil,total>0 and c.primary or c.raised,total==0 and L["There is nothing to copy."] or filtered and L["Copies only the awards you found."] or L["Copies this list as text. Paste it into the raid on oxm.gg."],
            filtered and "matches/"..tostring(entries) or "export")
        action(2,L["Shared awards"],not A.demo and function() raidView=true resetHistoryView() end or nil,nil,nil,
            A.demo and L["Not available in practice."] or L["The awards the master looter shares with everyone."],L["Raid awards"])
        action(3,L["Rolls"],function() A.show("RollLog") end,nil,nil,L["The last 40 rolls you started. Only you see them."],L["Roll log"])
        action(4,L["Saved awards"],function()
            f.historyReview,A.offset={days=90,db=A.db},0
            A.refresh()
        end,nil,nil,L["Everything by kind, with deleted awards and the ones that need a look."],L["History review"])
    end
    header(L["History"],period==1 and L["Awards that are not on oxm.gg yet. Click one to see or correct it."] or L["Click an award to see or correct it."],
        ink(c.quiet,L(filtered and "{1} found" or "{1} {1|award|awards}",total)))
    action(5,L[range[3]],function()
        period=period%#periods+1
        resetHistoryView()
    end,"history",nil,L["Changes which awards you see and copy."],"period")
    -- Pin the full period (or search results) before pagination. Otherwise two
    -- different raids could look like valid consecutive pages of the same CSV.
    if format and not (review and (review.groups or review.key)) then
        local groups,blocked=A.exportGroups(entries,first,last)
        local matched=review and review.matched
        if #groups>1 or blocked>0 then
            review={db=A.db,groups=groups,blocked=blocked,matched=matched}
            A.offset=0
        else
            local single=groups[1] or {key="legacy",source={}}
            review={db=A.db,source=single.source,key=single.key,matched=matched}
        end
    end
    if format and review.groups then
        local menu=review
        scroll:Hide()
        f.paper:Hide()
        local badge=menu.blocked>0 and ink(c.red,L("{1} left out",menu.blocked)) or ink(c.quiet,L("{1} raids",#menu.groups))
        header(L["Which raid?"],menu.blocked>0 and L["Some awards are left out. Open Saved awards to see what is wrong with them."] or
            L["These awards come from more than one raid. Copy them one raid at a time."],badge)
        if #menu.groups==0 then
            blank("history",L["Nothing to copy"],L["Go back to the list and open Saved awards."])
        else
            columns(L["Raid"],L["Place"],L["Awards"],L["Last award"],nil,{12,253,515,640})
            local current=A.splitScope()
            f.total=#menu.groups
            A.offset=math.min(A.offset,math.max(0,f.total-visible))
            for i=A.offset+1,math.min(f.total,A.offset+visible) do
                local group=menu.groups[i]
                local key,list=group.key,group.source
                local recent=list[#list]
                local name=key=="legacy" and L["Raid unknown"] or L("Raid {1}",key:sub(1,6))
                local tip=key=="legacy" and L["These awards do not say which raid they are from. Check them yourself."] or L["One raid on oxm.gg."]
                line(name,(key==current and ink(c.mint,L["Now"].."  ") or "")..(recent.instance or ""),
                    tostring(#list),L.date("%d %b   %H:%M",recent.at),function()
                        if review~=menu then return end
                        menu.offset=A.offset
                        review={db=A.db,source=list,key=key,menu=menu,matched=menu.matched}
                        A.offset=0
                        A.refresh()
                    end,tip.."\n"..L["First award"].."    "..L.date("%d %b   %H:%M",list[1].at).."\n"..L["Last player"].."    "..recent.player,
                    nil,nil,"History/split/"..key)
            end
        end
    elseif format then
        showEditor()
        if review.format~=format or review.go then
            -- Pin the entire selection once. New deliveries cannot shift pages or
            -- change the scope when switching formats. Serialize just this page.
            local page=review.go or review.page or 1
            local source=review.source
            local batch={format=format,db=A.db,entries={},marked=0,sent={},source=source,
                key=review.key,menu=review.menu,matched=review.matched,page=page,pages=math.ceil(#source/250)}
            for i=(page-1)*250+1,math.min(page*250,#source) do
                local e=source[i]
                batch.entries[#batch.entries+1]=e
                batch.sent[#batch.entries]=e.uploaded
                if e.uploaded then batch.marked=batch.marked+1 end
            end
            for _,e in ipairs(batch.entries) do
                if (e.splitScope or "legacy")~=batch.key then return resetHistoryView() end
            end
            batch.csv=A.export(format,nil,nil,batch.entries)
            if not batch.csv then return resetHistoryView() end
            review=batch
            editor:SetText(batch.csv)
            editor:SetFocus()
            editor:HighlightText()
        end
        local batch=review
        local n=#batch.entries
        if n==0 then
            warning=L["No awards for players here. Guild bank and disenchant stay on this character."]
        elseif batch.marked>0 then
            warning=L("{1} of these were already sent. Pasting them again can count them twice.",batch.marked)
        elseif format=="Nota" then
            warning=L["Press Ctrl+C. This kind leaves out off spec, so paste it only once."]
        else
            warning=L["Press Ctrl+C, then paste it into the raid on oxm.gg. Choose Mark as sent when it worked."]
        end
        header(L["Copy for oxm.gg"],warning,ink(batch.marked>0 and c.red or c.quiet,L(batch.matched and "{1} {1|award|awards} found" or "{1} {1|award|awards}",n)))
        if batch.menu then
            action(9,L["Other raid"],function()
                if review~=batch then return end
                editor:ClearFocus()
                editor:SetText("")
                review=batch.menu
                A.offset=review.offset
                A.refresh()
            end,nil,c.raised,L["Choose another raid from the same list."])
            actions[9].oxAction="History/change/"..tostring(batch)
        end
        local split=batch.key~="legacy" and L("Raid {1}",batch.key:sub(1,6)) or (batch.menu and L["Raid unknown"] or "")
        if split~="" then
            W.text(f.savedLoot,ink(c.amber,split)..ink(c.dim,"     "..L["Paste it into the right raid on oxm.gg."]))
            f.savedLoot:Show()
        end
        if batch.pages>1 then
            local start=(batch.page-1)*250
            W.text(f.savedLoot,ink(c.amber,(split~="" and split.."     " or "")..L("Part {1} of {2}",batch.page,batch.pages))..
                ink(c.dim,"     "..L("Awards {1}–{2} of {3}",(start+1),(start+n),#batch.source))..(split=="" and "     "..ink(c.dim,L["Oldest first"]) or ""))
            f.savedLoot:Show()
            local function navigate(i,title,step)
                action(i,title,function() batch.go=batch.page+step A.refresh() end,nil,c.raised)
                actions[i].oxAction=title.."/"..tostring(batch)
            end
            if batch.page>1 then navigate(6,L["Previous"],-1) end
            if batch.page<batch.pages then navigate(7,L["Next part"],1) end
        end
        if n>batch.marked then
            action(8,L["Mark as sent"],function()
                ask(n==1 and L["Did oxm.gg take the award? It leaves the list of awards that are not on oxm.gg yet."]
                    or L("Did oxm.gg take all {1} awards? They leave the list of awards that are not on oxm.gg yet.",n),function()
                    return markSubmitted(batch)
                end)
            end,nil,c.raised)
            actions[8].oxAction="History/mark/"..tostring(batch)
        end
    elseif total==0 and filtered then
        noMatches(true)
    elseif total==0 then
        local waiting=period==1 and #A.db.history>0
        blank("history",waiting and L["Nothing is waiting"] or L["No awards yet"],waiting and L["Every award is on oxm.gg. Choose the button below right to see older ones."] or L["Awards appear here when a player got the item."])
    else
        columns(L["Item"],L["Player"],L["Reason"],L["Boss"],nil,{12,290,440,542,684},nil,L["State"])
        local list=dayLines(entries,first,last)
        f.total=#list
        A.offset=math.min(A.offset,math.max(0,f.total-visible))
        for k=A.offset+1,math.min(f.total,A.offset+visible) do
            local entry=list[k]
            if entry.day then line(ink(c.dim,entry.day),nil,nil,nil,nil,nil,c.base) else awardLine(entries[entry.i]) end
        end
    end
    if not format and A.db.lastUpload then
        local db,id=A.db,A.db.lastUpload
        action(8,L["Undo mark"],function()
            ask(L["Put the last marked awards back into the list? Nothing changes on oxm.gg."],function()
                if db~=A.db or id~=A.db.lastUpload then return false,L["History changed."] end
                for _,e in ipairs(db.history) do if type(e)=="table" and e.uploaded==id then e.uploaded=nil end end
                db.lastUpload=nil
                period=1
                A.search.reset("history")
                resetHistoryView()
            end)
        end)
    end
    if not format then return end
    action(1,L["Back to list"],function() review,format=nil,nil A.refresh() end,"chevron-left",nil,nil,L["List"])
    for i,opt in ipairs({{"RC","RCLootCouncil"},{"Gargul","Gargul"},{"Nota","Nota"}}) do
        local key=opt[1]
        action(i+1,opt[2],function() format=key A.refresh() end,nil,format==key and c.active or nil,L["The kind of text. RCLootCouncil carries the most details."],key)
    end
end
local render={Copies=A.showCopies,Hold=showHold,Settings=showSettings,Filters=showFilters,AutoLoot=showAutoLoot,Trades=showTrades,Bags=showBags,Plan=showPlan,Loot=showLoot,Import=showImport,History=showHistory,Priorities=showPriorities,Mine=showMine}
do
    local P=A.settings.profiles
    local rules={
        {"leadersOnly",N"Assistants can vote",N"No",N"Yes"},
        {"noSelf",N"Voting for yourself",N"No",N"Yes"},
        {"private",N"Votes, notes and gear",N"Only the master looter",N"Whole raid"},
        {"quorum",N"Enough votes",N"Needed",N"Not needed"},
        {"requireLead",N"A clear winner",N"Needed",N"Not needed"},
        {"winnerMajority",N"More than half for the winner",N"Needed",N"Not needed"},
        {"requireReply",N"The player has answered",N"Needed",N"Not needed"},
        {"requireMSNote",N"A note for main spec",N"Needed",N"Not needed"},
        {"blockPass",N"Nothing after a pass",N"On",N"Off"},
        {"councilSeconds",N"Vote timer"},
        {"councilVoteFirst",N"Vote before seeing results",N"On",N"Off"},
    }
    local function value(rule,v)
        if rule[1]=="councilSeconds" then return v>0 and (L("{1} sec",v)) or L["Off"] end
        return L[v and rule[3] or rule[4]]
    end
    local function summary(code)
        local r=P.parse(code)
        if not r then return L["Empty slot"] end
        local checks=0
        for i=4,9 do if r[rules[i][1]] then checks=checks+1 end end
        return (r.private and L["Private"] or L["Public"]).."   /   "..L("{1} of 6 checks",checks).."   /   "..L("Timer {1}",value(rules[10],r.councilSeconds)).."   "..(r.councilVoteFirst and "/   "..L["Vote first"] or "")
    end
    local function back()
        f.profileView,f.profileStale=nil,nil
        A.refresh()
    end
    local function codeNotice(message)
        A.notice(message)
        f.profileNotice=f.status.current
    end
    local function clearCodeNotice()
        if f.profileNotice and f.status.current==f.profileNotice then W.text(f.status,"") end
        f.profileNotice=nil
    end
    local function copy(code)
        if f.profileView then back() end
        f.profileCode:SetText(code)
        f.profileCode:SetFocus()
        f.profileCode:HighlightText()
        codeNotice(L["Code selected. Press Ctrl+C to copy it."])
    end
    function A.settings.previewProfileCode(code,slot)
        local view,msg=P.preview(code,slot)
        if not view then codeNotice(msg) return end
        clearCodeNotice()
        if tab~="Profiles" then A.show("Profiles") end
        f.profileCode:ClearFocus()
        f.profileView,f.profileStale=view,nil
        A.refresh()
    end
    -- This editor owns its text for the lifetime of the panel. Never write
    -- to the Import/response editor or reset a paste on a raid update.
    local function createPanel()
        local p=CreateFrame("Frame",nil,f)
        W.position(p,252,128,598,486)
        W.text(W.label(p,12,0,390,26,13,nil,"title"),ink(c.dim,L["Your voting and award rules, saved for later"]))
        W.text(W.label(p,300,0,286,26,13,"RIGHT"),ink(c.quiet,L["Only you"]))
        W.rect(p,0,27,598,1,c.line)
        W.text(W.label(p,12,34,574,21,15,nil,"title"),L["Your rules now"])
        p.current=W.label(p,12,54,574,19,13)
        W.rect(p,0,79,598,1,c.line,.6)
        for i=1,3 do
            local y=80+(i-1)*66
            p[i]={
                title=W.label(p,12,y+10,270,24,15,nil,"title"),
                detail=W.label(p,12,y+36,574,20,13),
                save=W.button(p,290,y+7,92,28,"",nil,nil,13),
                compare=W.button(p,388,y+7,104,28,"",nil,nil,13),
                clear=W.button(p,498,y+7,88,28,"",nil,nil,13),
            }
            W.rect(p,0,y+65,598,1,c.line,.6)
        end
        W.text(W.label(p,12,290,300,26,13,nil,"title"),ink(c.dim,L["Share as a code"]))
        W.rect(p,0,317,598,1,c.line)
        local border=W.rect(p,12,328,336,36,c.line)
        W.rect(p,13,329,334,34,c.charcoal)
        local box=CreateFrame("EditBox",nil,p)
        f.profileCode=box
        box.oxProfile=true
        W.position(box,14,330,332,32)
        box:SetAutoFocus(false)
        box:SetFontObject(ChatFontNormal)
        W.typeface(box,"code")
        box:SetTextInsets(10,10,0,0)
        box:SetMaxLetters(129) -- one beyond the parser limit so truncation cannot validate a prefix
        box:SetScript("OnTextChanged",clearCodeNotice)
        box:SetScript("OnEditFocusGained",function() W.paint(border,c.focus) end)
        box:SetScript("OnEditFocusLost",function() W.paint(border,c.line) end)
        box:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
        box:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
        W.button(p,356,328,108,36,L["Copy my rules"],function() copy(P.code()) end,nil,13)
        local compare=W.button(p,470,328,116,36,"",nil,nil,13)
        W.bind(compare,L["Compare code"],function() A.settings.previewProfileCode(box:GetText()) end,c.raised)
        W.text(W.label(p,12,372,574,22,13),ink(c.quiet,L["Paste a code to compare it with your rules. Nothing changes until you confirm."]))
        f.profilePanel=p
        return p
    end
    local function bindSlot(b,i,db,current)
        local code=P.get(i)
        local key="Profiles/"..i.."/"..(code or "").."/"
        b.save.oxAction,b.compare.oxAction,b.clear.oxAction=key.."save/"..current,key.."compare",key.."clear"
        W.text(b.title,L("Profile {1}",i)..(code==current and ink(c.mint,"    "..L["Same as now"]) or ""))
        W.text(b.detail,ink(c.quiet,summary(code)))
        local function write(clear)
            if db~=A.db then return false,L["Character changed. Check the profile again."] end
            if clear then return P.clear(i,code) end
            return P.save(i,code,current)
        end
        W.bind(b.save,L(code and "Replace {1}" or "Save {1}",i),function()
            f.profileCode:ClearFocus()
            if not code then run(write) return end
            ask(L("Replace profile {1} with your current defaults?",i).."\n"..L["Saved"].."    "..summary(code).."\n"..L["New"].."    "..summary(current),
                write,nil,nil,nil,L["Confirm replace"])
        end,c.raised,L("Save your own defaults to profile {1}.",i))
        W.bind(b.compare,ink(code and c.amber or c.dim,L("Compare {1}",i)),
            code and function() A.settings.previewProfileCode(code,i) end,code and c.active or c.raised)
        W.bind(b.clear,ink(code and c.pearl or c.dim,L("Clear {1}",i)),code and function()
            f.profileCode:ClearFocus()
            ask(L("Clear saved profile {1}?",i).."\n"..summary(code).."\n"..L["Your current rules will stay the same."],
                function() return write(true) end,nil,nil,nil,L["Confirm clear"])
        end)
    end
    local function compare(view)
        local before,after=P.parse(view.before),P.parse(view.code)
        local name=view.slot and L("Profile {1}",view.slot) or L["Pasted code"]
        local scope=A.demo and L["Only your practice rules change."]
            or view.host and L["You are the master looter. The raid gets these rules for the next votes."]
            or view.guest and L["Only your own rules change. The raid keeps the rules of its master looter."]
            or L["They count the next time you are the master looter."]
        header(L["Compare council rules"],scope,ink(c.amber,view.changed==0 and L["No changes"]
            or L("{1} {1|change|changes}",view.changed)))
        columns(L["Rule"],L["Your rules now"],name,"",nil,{14,272,490,704})
        visible=#rules
        for _,rule in ipairs(rules) do
            local old,new=before[rule[1]],after[rule[1]]
            local changed=old~=new
            line(L[rule[2]],ink(c.quiet,value(rule,old)),ink(changed and c.amber or c.quiet,value(rule,new)),
                changed and ink(c.amber,L["Changed"]) or "",nil,nil,changed and c.selected or nil)
        end
        -- An intervening host/roster change permanently retires this review,
        -- even when the previous host returns before the user clicks.
        f.profileStale=f.profileStale or P.stale(view)
        local block=f.profileStale and L["Settings or group changed. Go back and compare again."] or view.blocked
        if f.profileStale and confirm:IsShown() then
            answer=nil
            confirm.accept:Hide()
            W.text(confirm.text,ink(c.amber,block))
        end
        if not f.profileAlert then
            f.profileAlert=W.label(f,22,504,828,24,14)
            f.profileHint=W.label(f,22,528,828,24,13)
        end
        local alertColor=before.private and not after.private and c.red or c.amber
        W.text(f.profileAlert,view.warning and ink(alertColor,view.warning) or "")
        f.profileAlert:Show()
        W.text(f.profileHint,ink(block and c.amber or c.quiet,block or (view.changed==0
            and L["These are already your rules."] or L["Nothing changes until you confirm."])))
        f.profileHint:Show()
        action(1,L["Back"],back)
        action(2,L["Copy code"],function() copy(view.code) end)
        if block or view.changed==0 then return end
        action(5,L["Apply profile"],function()
            if f.profileView~=view or f.profileStale or P.stale(view) then A.refresh() return end
            local warning=view.warning and ("\n"..ink(c.red,view.warning)) or ""
            ask((view.slot and L("Apply profile {1}?",view.slot) or L["Apply the pasted code?"]).."\n"..scope..warning,function()
                if f.profileView~=view or f.profileStale then return false,L["Compare this profile again."] end
                local ok,msg=P.apply(view)
                if ok then f.profileView=nil end
                return ok,msg
            end,nil,nil,nil,L["Confirm apply"])
        end,nil,c.primary)
        actions[5].oxAction="Profiles/apply/"..tostring(view)
    end
    render.Profiles=function()
        local p=f.profilePanel or createPanel()
        p:SetShown(not f.profileView)
        if f.profileView then compare(f.profileView) return end
        header(L["Settings"],A.demo and L["Practice. Your changes are dropped when you leave it."]
            or L["Your changes are saved right away."],
            nil)
        A.settings.finish(A.settings.begin(f,"Profiles"))
        local current=P.code()
        W.text(p.current,ink(c.quiet,summary(current)))
        for i=1,3 do bindSlot(p[i],i,A.db,current) end
    end
end
-- A separate draft shares the multiline editor with Import. Only the visible
-- rows request item names, and a background loot event never parses the paste.
function render.SkipList()
    local db=A.db
    local p=f.skipReview
    if not p then
        header(L["Items to always skip"],L["Paste item numbers or item links, with spaces or commas between them."],
            ink(c.amber,A.demo and L["Practice"] or L["This character"]))
        showEditor()
        W.text(f.pasteHint,ink(c.dim,L["For example 2835, 2836, 18832"]))
        importHint(editor)
        W.text(f.savedLoot,ink(c.pearl,L("{1} / 200 saved",count(db.skipItems)))..
            ink(c.dim,"    "..L["Items someone wishes for or reserved are never skipped."]))
        f.savedLoot:Show()
        f.zoom.oxAction="SkipList/clear"
        W.bind(f.zoom,L["Clear text"],function() editor:SetText("") editor:SetFocus() A.notice("") end,c.raised)
        local function preview(mode)
            if tab~="SkipList" or db~=A.db or f.skipReview then return end
            local nextList,msg=A.previewSkips(editor:GetText(),mode)
            if not nextList then A.notice(msg) editor:SetFocus() return end
            editor:ClearFocus()
            nextList.mode=mode
            f.skipReview,A.offset=nextList,0
            A.notice("")
            A.refresh()
        end
        action(1,L["Back to settings"],function() A.show("Filters") end,"chevron-left")
        action(2,L["Add"],function() preview("add") end,nil,c.active,L["Adds these to your list."])
        action(3,L["Remove"],function() preview("remove") end,nil,nil,L["Takes these off your list."])
        action(4,L["Replace list"],function() preview("replace") end,nil,nil,L["Your list becomes exactly what is in the box."])
        action(5,L["Show saved"],function()
            local saved=A.skipText()
            if saved=="" then A.notice(L["Nothing is saved yet."]) return end
            if editor:GetText()~="" and editor:GetText()~=saved then
                A.notice(L["Clear the text first."]) return
            end
            editor:SetText(saved)
            editor:SetFocus()
            editor:HighlightText()
            A.notice(L["Change it and choose Replace list."])
        end,"clipboard-paste",nil,L["Puts your saved list into the box."])
        return
    end
    scroll:Hide()
    f.paper:Hide()
    local mode=p.mode=="add" and L["Add"] or p.mode=="remove" and L["Remove"] or L["Replace list"]
    local changed=p.added+p.removed>0
    header(L["Check the list"],mode.."    "..L("{1} new",p.added).."    "..L("{1} removed",p.removed).."    "..L("{1} never skipped",p.protected).."    "..(p.duplicates>0 and L("{1} twice in the list",p.duplicates) or ""),
        ink(c.amber,L("{1} to {2}",p.before,p.total).." / 200"))
    columns(L["Number"],L["Item"],L["Change"],L["Next time it drops"],828,{12,123,417,540})
    f.total=#p.rows
    A.offset=math.min(A.offset,math.max(0,f.total-visible))
    for i=A.offset+1,math.min(f.total,A.offset+visible) do
        local row=p.rows[i]
        local id,kind=row.id,row.change
        local removed=kind=="Remove" or kind=="Absent"
        local effect=row.reason and ink(c.mint,L("Never skipped, {1}",L[row.reason]))
            or removed and L["Not skipped"] or L["Skipped if nobody wants it"]
        line("#"..id,ink(W.itemColor(id),A.itemName(id)),ink(kind=="Add" and c.mint or kind=="Remove" and c.amber or c.dim,
            kind=="Absent" and L["Not saved"] or L[kind]),effect,nil,nil,nil,id)
    end
    f.detail:SetWidth(655)
    W.text(f.detail,ink(changed and c.dim or c.amber,not changed and L["Nothing would change."]
        or p.mode=="replace" and L["Your list becomes exactly this. Loot you already have stays."]
        or L["For the next corpse and junk pickup, only on this character."]))
    f.detail:Show()
    local function back()
        if f.skipReview~=p then return end
        f.skipReview,A.offset=nil,0
        A.notice("")
        A.refresh()
        editor:SetFocus()
    end
    action(1,L["Back to list"],back,"chevron-left")
    if changed then
        action(5,L["Save list"],function()
            if f.skipReview~=p then return end
            local ok,msg=p.apply(editor:GetText())
            if not ok then back() A.notice(msg) return end
            f.skipReview=nil
            editor:SetText("")
            offsets.Filters=0
            A.show("Filters")
            A.notice(msg)
        end,"check",c.active)
        actions[5].oxAction="SkipList/apply/"..tostring(p)
    end
end
function A.settings.openHandoffs(r,d,pick,kind)
    f.handoff={round=r,id=r and r.id,drop=d,db=A.db,pick=pick,kind=kind}
    offsets.Handoffs=0
    A.show("Handoffs")
end
-- Routes only suggest a list. A saved item ID never targets a player or
-- changes an award. Keep this editor independent of the import draft.
function A.settings.routes(state,current,showList)
    local draft=state.route
    local function valid()
        return current() and state.kind=="Routes" and draft==state.route and tab=="Handoffs"
    end
    if not draft then
        local saved=A.routeRows()
        header(L["Item routes"],L["Send loot nobody wishes for to the bank or your enchanter. Select a row to change or remove it."],
            ink(c.amber,#saved.." / 200").."    ·    "..L["Local"])
        local function open(row)
            if not valid() then return end
            state.route={id=row and row.id,old=row and row.kind,offset=A.offset}
            A.offset=0
            A.notice("")
            A.refresh()
            if not row and f.routeForm and f.routeForm:IsShown() then f.routeForm.box:SetFocus() end
        end
        if #saved==0 then
            blank("inbox",L["No item routes"],L["Choose Add item to suggest Guild bank or Disenchant for a specific item ID."])
        else
            columns(L["Item ID"],L["Item"],L["Suggestion"],L["Local check"],828,{12,120,408,586})
            f.total=#saved
            A.offset=math.min(A.offset,math.max(0,#saved-visible))
            for i=A.offset+1,math.min(#saved,A.offset+visible) do
                local row=saved[i]
                local id=row.id
                local why=A.db.skipItems and A.db.skipItems[id] and L["Skipped ID"] or A.skipProtection(id)
                line("#"..id,ink(W.itemColor(id),A.itemName(id)),reasonLabels[row.kind],
                    why and ink(c.amber,L[why]) or ink(c.quiet,L["Check at vote"]),
                    function() open(row) end,L["Edit this route"],nil,id,"route/"..id.."/"..row.kind)
            end
        end
        action(1,L["Bank / disenchant"],function() if valid() then A.notice("") showList(nil) end end,"chevron-left")
        action(5,L["Add item"],function() open() end,nil,c.active)
        f.detail:SetWidth(662)
        W.text(f.detail,ink(c.quiet,L["Needs fresh priorities. Wishes, reserves, skipped items and Legendary+ always come first."]))
        f.detail:Show()
        return
    end
    local p=f.routeForm
    if not p then
        p=CreateFrame("Frame",nil,f)
        f.routeForm=p
        W.position(p,22,148,828,308)
        W.rect(p,0,0,828,140,c.panel)
        p.title=W.label(p,18,12,792,25,"caption")
        p.border=W.rect(p,18,47,792,40,c.line)
        p.fill=W.rect(p,19,48,790,38,c.charcoal)
        p.name=W.label(p,18,47,792,40,"title")
        p.check=W.label(p,18,95,792,28,14)
        local box=CreateFrame("EditBox",nil,p)
        p.box=box
        W.position(box,29,49,770,36)
        box.oxSearch="route"
        box:SetAutoFocus(false)
        box:SetMaxLetters(513)
        box:SetFontObject(ChatFontNormal)
        W.typeface(box,15)
        box:SetScript("OnEditFocusGained",function() W.paint(p.border,c.focus) end)
        box:SetScript("OnEditFocusLost",function() W.paint(p.border,c.line) end)
        box:SetScript("OnEscapePressed",function(self) self:SetText("") self:ClearFocus() end)
        box:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
        box:SetScript("OnTextChanged",function(self)
            if self:IsShown() then A.notice("") end
        end)
        W.text(W.label(p,0,165,828,24,"caption"),ink(c.amber,L["When a route is used"]))
        W.text(W.label(p,0,199,828,26,15),L["During a vote, open Bank / disenchant to see who is first in line."])
        W.text(W.label(p,0,230,828,26,14),ink(c.quiet,L["Import fresh priorities first. No suggestion for items with a wish or reserve, or on your skip list."]))
        W.text(W.label(p,0,261,828,26,14),ink(c.quiet,L["Routes stay on this character. They never assign items, trade or change your filters."]))
    end
    f.routeEditing=true
    p:Show()
    local adding=not draft.id
    header(adding and L["Add item route"] or L["Edit item route"],L["Choose a destination below to save the suggestion. Each award still needs your confirmation."],
        ink(c.amber,A.demo and L["Practice"] or L["Per character"]))
    p.box:SetShown(adding)
    p.border:SetShown(adding)
    p.fill:SetShown(adding)
    p.name:SetShown(not adding)
    if p.draft~=draft then
        p.draft=draft
        p.box:SetText("")
    end
    W.text(p.title,ink(c.amber,adding and L["Item ID or link"] or L["Item"]))
    if adding then
        W.text(p.check,ink(c.quiet,L["Enter one ID such as 18832 or paste a single item link."]))
    else
        W.text(p.name,ink(W.itemColor(draft.id),A.itemName(draft.id)).."    "..ink(c.quiet,"#"..draft.id))
        W.text(p.check,L["Saved suggestion"].."    "..ink(c.amber,reasonLabels[draft.old]))
    end
    local function back(msg)
        if not valid() then return end
        state.route,A.offset=nil,draft.offset
        A.refresh()
        A.notice(msg or "")
    end
    local function save(kind)
        if not valid() then return end
        local id=draft.id or A.routeId(p.box:GetText())
        if not id then A.notice(L["Enter one item ID or link."]) p.box:SetFocus() return end
        if adding and A.itemRoute(id) then A.notice(L("Already saved. Select #{1} in Item routes to change it.",id)) return end
        local ok,msg=A.setItemRoute(id,kind,draft.old)
        if ok then back(msg) else A.notice(msg) end
    end
    action(1,L["Item routes"],function() back() end,"chevron-left")
    if not adding then action(2,L["Remove"],function() save(nil) end) end
    for i,kind in ipairs({"Bank","DE"}) do
        action(i+3,reasonLabels[kind],kind~=draft.old and function() save(kind) end or nil,nil,kind~=draft.old and c.active or c.raised)
    end
    for _,i in ipairs({2,4,5}) do actions[i].oxAction="route/"..tostring(draft).."/"..i end
end
function render.Handoffs()
    local state=f.handoff
    local r,d=state and state.round,state and state.drop
    local function current()
        if not state or state~=f.handoff or A.db~=state.db then return false end
        if not r then return A.liveHost() or not (A.demo or IsInGroup()) end
        return A.active==r and r.id==state.id and A.drop==d and A.liveHost() and not A.pending
    end
    action(1,r and L["Back to loot"] or L["Settings"],function() A.show(r and "Loot" or "Settings",not r and "awards" or nil) end,"chevron-left")
    if not current() then
        header(L["Bank / disenchant"],L["Check the current master looter and round."])
        blank("inbox",L["Not available right now"],L["No item was awarded."])
        return
    end
    local editing=state.kind
    local function showList(kind)
        if not current() then A.refresh() return end
        state.kind,A.offset=kind,0
        A.refresh()
    end
    if editing=="Routes" and not r then
        A.settings.routes(state,current,showList)
        return
    elseif editing then
        local saved=A.handoffChoices(editing)
        local rotating,revision=A.handoffRotates(editing),A.handoffRevision(editing)
        local function editable()
            return current() and state.kind==editing and revision==A.handoffRevision(editing)
        end
        local names,entries,positions={},{},{}
        for i,row in ipairs(saved) do
            names[#names+1]=row.name
            entries[row.name],positions[row.name]=row,i
        end
        for name in pairs(A.units) do
            if not entries[name] then names[#names+1]=name end
        end
        -- Keep names in place as their order changes.
        table.sort(names)
        header(L("{1} players",reasonLabels[editing]),L["Select a name to add or remove it. Move first makes that player your first choice."],
            ink(c.amber,L("{1} / 5 saved",#saved)).."    "..ink(c.quiet,L["Only you see this"]))
        columns(L["Player"],L["Order"],L["Availability"],L["Action"],720,{12,248,354,594})
        for _,name in ipairs(names) do
            local row,pos=entries[name],positions[name]
            local guid=row and row.guid or A.handoffGUID(name)
            local issue=row and row.issue or not guid and L["Check identity"] or A.unavailable(name)
            local op=row and "remove" or "add"
            local key="Handoffs/"..editing.."/"..name.."/"..tostring(guid).."/"..op
            local function change(operation)
                if not editable() then A.refresh() return end
                run(function() return A.editHandoff(editing,operation,name,guid) end)
            end
            local enabled=row or guid and #saved<5
            line(playerName(name),pos and ink(c.mint,"#"..pos) or "",
                issue and ink(c.amber,L[issue]) or L["In group"],row and L["Remove"] or enabled and L["Add"] or ink(c.dim,guid and L["List full"] or L["Unavailable"]),
                enabled and function() change(op) end or nil,name,row and c.forest or nil,nil,key)
            if pos and pos>1 then
                local entry=lines[#lines]
                entry.promote=function() change("first") end
                entry.restoreKey=key.."/first"
                entry.promoteTip=L("Move {1} to the top of the {2} list.",name,reasonLabels[editing])
            end
        end
        action(1,L["Done"],function() showList(nil) end,"chevron-left",c.active)
        if not f.rotateRecipients then
            f.rotateRecipients=W.button(f,167,568,206,28,"",nil,nil,14)
            f.rotationHelp=W.label(f,385,568,464,28,12)
        end
        f.rotateRecipients.bound=true
        A.settings.shortcut(f.rotateRecipients,"rotate/"..editing,L["Take turns"],rotating,function()
            if not editable() then A.refresh() return end
            run(function() return A.setHandoffRotation(editing,not rotating) end)
        end,L["A player moves to the end once the item is handed over and checked."])
        local help=A.handoffPending(editing) and L["If you change this list now, nobody moves to the end."]
            or rotating and L["After each item, that player moves to the end."]
            or L["Always use the first player who can get it."]
        W.text(f.rotationHelp,ink(c.quiet,help))
        f.rotationHelp:Show()
    else
        local suggestion,blocked
        if r then suggestion,blocked=A.roundRoute(r)
        else action(5,L["Item routes"],function() showList("Routes") end,nil,c.active,L["Choose where an item goes when nobody wishes for it."]) end
        header(L["Bank / disenchant"],suggestion and (L("Item route suggests {1}. Check who can take it before you confirm.",reasonLabels[suggestion]))
            or blocked and (L("Item route paused. {1}",blocked))
            or r and L["Check who is first in line for this copy. You confirm each award."]
            or L["Save up to five players per list. Item routes choose where loot goes when nobody wishes for it."],
            r and ink(c.amber,d.slot and L("Slot {1}",d.slot) or L["Bag copy"]) or L["Per character"])
        columns(L["For"],L["Player"],L["Availability"],L["Order"],828,{12,180,422,660})
        local view={}
        for i,kind in ipairs({"Bank","DE"}) do
            local list,first=A.handoffChoices(kind,r,d,view)
            local revision=A.handoffRevision(kind)
            local mode=A.handoffRotates(kind) and L["Take turns"] or L["Fixed"]
            local edit=i==1 and L["Edit bank"] or L["Edit disenchant"]
            action(i+1,edit,function() showList(kind) end,nil,c.raised)
            if #list==0 then
                line(reasonLabels[kind],ink(c.dim,L["No one saved"]),L("Choose {1}",edit),"")
            end
            for pos,row in ipairs(list) do
                local status=row.issue and ink(c.amber,L[row.issue]) or row==first and ink(c.mint,L["First available"]) or L["Available"]
                line(reasonLabels[kind],playerName(row.name),status,"#"..pos.."    "..mode,nil,row.detail or row.name,row==first and c.forest or nil)
            end
            if r then
                local function valid()
                    return current() and not state.kind and first and revision==A.handoffRevision(kind)
                        and A.checkHandoff(kind,r,d,first.name,first.guid,true)
                end
                action(i+3,i==1 and L["Review bank"] or L["Review disenchant"],first and function()
                    if not valid() then A.refresh() A.notice(L["The list changed. Check it again."]) return end
                    state.pick(first.name,false,kind,valid,revision)
                end or nil,nil,first and (not suggestion or suggestion==kind) and c.active or c.raised,first and reasonLabels[kind].."    /    "..first.name or L["Nobody on the list can take it."])
                actions[i+3].oxAction="Handoffs/"..state.id.."/"..kind.."/"..(first and first.guid or "").."/"..revision
            end
        end
    end
    local hint=not editing and L["Saved on this character. You check the player and confirm every award."]
        or editing=="Bank" and L["Choose a player who can deposit items in your guild bank."]
        or L["Choose a trusted enchanter. The addon cannot check professions."]
    W.text(f.detail,r and itemTitle(r).."    /    "..ink(c.quiet,L["Only in your History"]) or ink(c.quiet,hint))
    f.detail:SetWidth(662)
    f.detail:Show()
end
-- A sheet is independent of the current ballot. Keep the row order and
-- scroll position when a copy closes or a reply is acknowledged.
local function openSheet(s)
    if s~=A.sheets.current() then A.refresh() return end
    A.show("ReplySheet")
end
local function sheetButton(s)
    f.sheet.oxAction=tab.."/sheet/"..tostring(s)
    W.bind(f.sheet,s.state=="Sent" and ink(c.mint,L["Reply sheet"]) or ink(c.amber,L["Reply sheet"]),
        function() openSheet(s) end,s.state=="Sent" and c.forest or c.active,
        L["Review your replies for upcoming votes. The current vote stays separate."])
end
local function sheetSource(s,row)
    return L(s.bags and "Copy {1}" or "Slot {1}",row.slot)
end
local function reviewButton(s)
    if s.host~=A.me or not A.liveHost() or not A.sheets.live(s.rev) then return end
    f.voters.oxAction=tab.."/review/"..tostring(s)
    W.bind(f.voters,L["Review replies"],function()
        if s~=A.sheets.current() or not A.liveHost() or not A.sheets.live(s.rev) then A.refresh() return end
        f.replyReview={sheet=s,from=tab}
        offsets.ReplyReview=0
        A.show("ReplyReview")
    end,c.raised,L["See who replied and who has yet to answer for each copy. Only you see this."])
end
local function replyCounts(row)
    return L("MS {1}",row.MS).."   "..L("OS {1}",row.OS).."   "..L("BIS {1}",row.BIS).."   "..L("Pass {1}",row.Pass)
end
function render.ReplyReview()
    local view=f.replyReview
    local s=view and view.sheet
    local list=s and s==A.sheets.current() and A.sheets.review(s,view.index)
    if not list then
        action(1,L["Back to loot"],function() A.show("Loot") end,"chevron-left")
        header(L["Upcoming replies"],L["Return to Loot to check the current request."])
        blank("inbox",L["Review unavailable"],L["Only the master looter sees all answers."])
        return
    end
    if view.index then
        action(1,L["Back to replies"],function()
            A.offset,view.index=view.offset,nil
            A.refresh()
        end,"chevron-left")
        -- Never fall through to a different copy when a previous row closes.
        local row
        for _,d in ipairs(list) do if d.index==view.index then row=d break end end
        if not row then
            header(L["Upcoming replies"],L["Return to the list to check remaining copies."])
            blank("inbox",L["Copy closed"],L["This copy is no longer accepting replies."])
            return
        end
        header(sheetSource(s,row).."    /    "..ink(W.itemColor(row.item,row.quality),A.itemName(row.item)),
            replyCounts(row).."      /      "..L("{1} waiting of {2} players",row.waiting,row.eligible),L["Only you see this"])
        columns(L["Player"],L["Reply"],L["Status"],nil,828,{12,414,620})
        for _,p in ipairs(row.players) do
            local label=p.blocked and L["Not eligible"] or L[p.choice or "Waiting"]
            local color=p.blocked and c.quiet or p.choice and c.mint or c.amber
            local tip=p.name.."    /    "..label..(p.note and "\n"..L("Note: {1}",p.note) or "")
            line(W.person(p.name,p.name==A.me),ink(color,label)..(p.note and ink(c.amber,"   "..L["Note"]) or ""),
                p.online and L["Online"] or ink(c.quiet,L["Offline"]),nil,nil,tip)
        end
        return
    end
    action(1,view.from=="NextVote" and L["Back to queue"] or L["Back to sheet"],function() A.show(view.from) end,"chevron-left")
    header(L["Upcoming replies"],L["Select a copy to see each player's reply. Only submitted choices count."],L["Only you see this"])
    columns(L["Source"],L["Item"],L["Replies"],L["Waiting / players"],828,{12,108,406,666})
    f.total=#list
    A.offset=math.min(A.offset,math.max(0,f.total-visible))
    for i=A.offset+1,math.min(f.total,A.offset+visible) do
        local row=list[i]
        local source=sheetSource(s,row)
        local title=A.itemName(row.item)
        local index=row.index
        line(source,W.item(row.item,24).."   "..ink(W.itemColor(row.item,row.quality),title),replyCounts(row),
            ink(row.waiting>0 and c.amber or c.mint,row.waiting.." / "..row.eligible),function()
                view.offset,view.index,A.offset=A.offset,index,0
                A.refresh()
            end,source.."   /   "..title.."   #"..row.item,nil,row.item,tostring(s).."/"..index)
    end
    local why,delay=A.sheets.reminderBlock(s)
    if delay and not view.cooldown then
        view.cooldown=true
        C_Timer.After(delay+.05,function()
            view.cooldown=nil
            if f.replyReview==view and not view.index then A.invalidate() end
        end)
    end
    local hint=why or L["Remind online players with unanswered copies once per sheet. You are skipped."]
    W.text(f.detail,ink(c.quiet,hint))
    f.detail:SetWidth(662)
    f.detail:Show()
    action(5,why and ink(c.dim,L["Remind"]) or L["Remind"],not why and function()
        run(function() return A.sheets.remind(s) end)
    end or nil,nil,why and c.panel or c.active,hint)
    actions[5].oxAction="ReplyReview/remind/"..tostring(s)
end
-- Keep the sheet editor separate from Import and the active ballot. Bind
-- the draft to one physical copy and the reply the player actually saw.
local sheetNote={}
function sheetNote.current(n)
    local s,d=n.sheet,n.row
    return tab=="ReplySheet" and shell:IsShown() and s==A.sheets.current() and A.sheets.live(s.rev)
        and n.author==A.me and n.guid==A.guid and n.guid==UnitGUID("player") and A.liveMember(A.me)
        and s.rows[n.index]==d and d.slot==n.slot and d.item==n.item and not d.closed and not d.blocked
        and d.choice==n.choice and (d.note or "")==n.before
end
function sheetNote.close()
    if not f.sheetNote then return end
    A.offset,f.sheetNote=f.sheetNote.offset,nil
    local p=f.sheetNotePanel
    p.box:ClearFocus()
    p.box:SetText("")
    p:Hide()
end
function sheetNote.entry(s,d,index)
    local n={sheet=s,row=d,index=index,slot=d.slot,item=d.item,choice=d.choice,before=d.note or "",
        author=A.me,guid=A.guid}
    return function()
        if n.open or f.sheetNote or A.confirmOpen() or not sheetNote.current(n) then A.refresh() return end
        n.offset,f.sheetNote=A.offset,n
        A.refresh()
    end
end
function sheetNote.create()
    local p=CreateFrame("Frame",nil,f)
    W.position(p,22,143,828,357)
    W.rect(p,0,0,828,62,c.forest)
    W.rect(p,0,0,3,62,c.mint)
    p.item=W.label(p,20,7,570,48,"title")
    p.reply=W.label(p,598,7,210,48,14,"RIGHT")
    W.rect(p,0,66,828,164,c.panel)
    W.text(W.label(p,20,80,440,24,"caption"),ink(c.amber,L["Note for this copy"]))
    p.count=W.label(p,472,80,336,24,"data","RIGHT")
    local border=W.rect(p,20,111,788,62,c.line)
    W.rect(p,21,112,786,60,c.charcoal)
    local box=CreateFrame("EditBox",nil,p)
    p.box,box.oxSheetNote=box,true
    W.position(box,22,113,784,58)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal)
    W.typeface(box,"body")
    box:SetTextInsets(10,10,0,0)
    box:SetMaxLetters(97) -- Keep an overlong paste invalid even if the client truncates it.
    box:SetScript("OnTextChanged",sheetNote.update)
    box:SetScript("OnEditFocusGained",function() W.paint(border,c.focus) end)
    box:SetScript("OnEditFocusLost",function() W.paint(border,c.line) end)
    box:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    p.hint=W.label(p,20,184,788,26,14)
    W.text(W.label(p,20,254,788,24,"caption"),ink(c.amber,L["Who can see it"]))
    W.text(W.label(p,20,282,788,26,14),L["The host receives your note when you send replies. The group may see it when voting opens."])
    W.text(W.label(p,20,309,788,26,14),ink(c.quiet,L["The host may also include your note in a loot export."]))
    f.sheetNotePanel=p
    return p
end
-- Refresh only the count, hint and button on input. Never rewrite a focused
-- field or move the caret when the host acknowledges an earlier submission.
function sheetNote.update(box)
    local n,p=f.sheetNote,f.sheetNotePanel
    if not n then return end
    local text=box:GetText()
    local why=#text>96 and L["Shorten the note to 96 bytes or less."]
        or text:find("[%c|]") and L["Use a single line without pipes or control characters."]
    W.text(p.count,ink(#text>96 and c.amber or c.pearl,L("{1} / 96 bytes",#text)))
    W.text(p.hint,ink(why and c.amber or c.quiet,why or L["Save an empty note to remove it. Changing or clearing your reply also removes the note."]))
    -- Keep Save away from the underlying Send replies button on a double click.
    action(2,why and ink(c.dim,L["Save note"]) or L["Save note"],not why and function()
        if f.sheetNote~=n or A.confirmOpen() or not sheetNote.current(n) then A.refresh() return end
        local value=box:GetText()
        if #value>96 then A.notice(L["Shorten the note to 96 bytes or less."]) return end
        local ok,message=A.sheets.setNote(n.sheet,n.index,value,n.choice,n.before)
        if ok then sheetNote.close() end
        if message then A.notice(message,nil,nil,nil,ok and n.sheet) end
        A.refresh()
    end or nil,nil,why and c.panel or c.active,why or L["Save locally. Send your answers from the sheet afterwards."])
    actions[2].oxAction="ReplySheet/saveNote/"..tostring(n)
end
function sheetNote.show(n)
    header(L["Reply note"].."    /    "..sheetSource(n.sheet,n.row),L["Save this note on your sheet, then choose Send replies to share it."],L["Draft"])
    local p=f.sheetNotePanel or sheetNote.create()
    W.text(p.item,W.item(n.item,34).."   "..ink(W.itemColor(n.item,n.row.quality),A.itemName(n.item)))
    W.text(p.reply,ink(c.mint,n.choice.."    /    "..reasonLabels[n.choice]))
    if not n.open then
        n.open=true
        p:Show()
        p.box:SetText(n.before)
        p.box:SetFocus()
    end
    action(1,L["Cancel"],function()
        if f.sheetNote==n then sheetNote.close() A.refresh() end
    end)
    actions[1].oxAction="ReplySheet/cancelNote/"..tostring(n)
    sheetNote.update(p.box)
end
function render.ReplySheet()
    if f.sheetNote then
        if sheetNote.current(f.sheetNote) then return sheetNote.show(f.sheetNote) end
        sheetNote.close()
        A.notice(L["The copy or reply changed. Your note was not saved."])
    end
    action(1,L["Back to loot"],function() A.show("Loot") end,"chevron-left")
    local s=A.sheets.current()
    if not s then
        header(L["Reply sheet"],L["Return to Loot for the current vote."])
        blank("inbox",L["Request ended"],L["There are no upcoming copies to reply to."])
        return
    end
    if f.sheetView~=s then f.sheetView,A.offset=s,0 end
    reviewButton(s)
    local state=s.state=="Sent" and ink(c.mint,L["Master looter has it"])
        or s.state=="Sending" and ink(c.amber,L["Waiting for host"])
        or s.state=="Retry" and ink(c.amber,L["Retry"]) or ink(c.quiet,L["Draft"])
    if s.count then state=state.."    /    "..ink(c.mint,L("{1} replied",s.count)) end
    header(L["Reply sheet"],L["Send your choices to the master looter. The group sees each reply when its vote opens."],state)
    columns(L["Source"],L["Item"],L["Your reply"],L["Choose"],828,{12,111,420,564})
    f.listWidth=558
    f.total=#s.rows
    A.offset=math.min(A.offset,math.max(0,f.total-visible))
    local chosen,available=0,0
    for i,d in ipairs(s.rows) do
        local blocked=d.closed or d.blocked
        if not blocked then
            available=available+1
            if d.choice then chosen=chosen+1 end
        end
        if i>A.offset and i<=A.offset+visible then
            local title=A.itemName(d.item)
            local source=sheetSource(s,d)
            local label=d.closed and L["Closed"] or d.blocked and L["Not eligible"] or d.choice and L[d.choice] or "—"
            local reply=ink(blocked and c.quiet or d.choice and c.mint or c.dim,label)
            local edit,key
            local tip=source.."   /   "..title.."   #"..d.item
            if not blocked and d.choice and d.choice~="Pass" then
                reply=reply..ink(c.amber,d.note and "   "..L["Edit note"] or "   "..L["+ Note"])
                edit=sheetNote.entry(s,d,i)
                key="note/"..tostring(s).."/"..i.."/"..d.choice
            end
            line(source,W.item(d.item,24).."   "..ink(blocked and c.dim or W.itemColor(d.item,d.quality),title),
                reply,nil,edit,edit and source.."  ·  "..title.."\n"..(d.note and L("Note: {1}",d.note) or L["Add a note for this copy."]) or tip,
                not blocked and d.choice and c.forest or nil,d.item,key)
            lines[#lines].replyIndex=i
            lines[#lines].choiceTip=tip..(edit and d.note and "\n"..L["Changing this reply clears its note."] or "")
        end
    end
    local hint=available==0 and L["No copies left you can get."]
        or s.state=="Retry" and s.submittedNotes and L["The master looter did not answer. Try again without notes, the addon there may be older."]
        or s.state=="Retry" and L["No confirmation yet. Send your replies again."]
        or s.state=="Sending" and L["Replies sent. Waiting for the master looter."]
        or s.state=="Sent" and L["The host received your replies. Send again to update them."]
        or chosen==0 and s.submitted and L["Send to clear your previous replies."]
        or L["Choose any copies. Click a selected reply again to clear it."]
    W.text(f.detail,ink(c.mint,L("{1} / {2} selected",chosen,available)).."    "..ink(c.quiet,hint))
    f.detail:SetWidth(662)
    f.detail:Show()
    local fill=s.state~="Sending" and chosen<available
    action(4,fill and L["Pass remaining"] or ink(c.dim,L["Pass remaining"]),fill and function()
        local ok,message=A.sheets.passRemaining(s)
        if message then A.notice(message,nil,nil,nil,ok and s) end
        A.refresh()
    end or nil,nil,fill and c.raised or c.panel,L["Fill empty choices with Pass. Review before sending."])
    actions[4].oxAction="ReplySheet/pass/"..tostring(s)
    local ready=s.state~="Sending" and available>0 and (chosen>0 or s.submitted)
    action(5,ready and L["Send replies"] or ink(c.dim,L["Send replies"]),ready and function()
        run(function() return A.sheets.submit(s) end)
    end or nil,"send",ready and c.primary or c.panel,
        ready and L["Send your choices for these copies to the master looter."] or hint)
    actions[5].oxAction="ReplySheet/send/"..tostring(s)
end
local function replyButtons(b,i,row)
    local index=row.replyIndex
    local s=f.sheetView
    local d=s.rows[index]
    local blocked=d.closed or d.blocked
    b.answers=b.answers or {}
    for j,value in ipairs({"MS","OS","BIS","Pass"}) do
        local button=b.answers[j] or W.button(f,584+(j-1)*67,163+(i-1)*34,65,30,"",nil,nil,13)
        b.answers[j]=button
        local selected=not blocked and d.choice==value
        button.oxAction="ReplySheet/choice/"..tostring(s).."/"..index.."/"..value
        W.bind(button,ink(blocked and c.dim or selected and c.mint or c.pearl,value),
            not blocked and function()
                run(function() return A.sheets.choose(s,index,value) end)
            end or nil,blocked and c.panel or selected and c.forest or c.raised,
            d.closed and L["This copy is closed."] or d.blocked and L["You cannot reply to this copy."]
                or (reasonLabels[value] or value).."   /   "..row.choiceTip)
    end
end
function render.NextVote()
    local r,sweep,bags=f.nextRound,f.nextSweep,f.nextBags
    if bags then tradeCells={} end
    local function back()
        local head
        if bags then head=A.bagVotes(bags,r)[1] else head=A.nextVote() end
        queueFocus=head and head.id or A.drop and A.drop.id
        if not r then f.revealVote=head end
        A.show("Loot")
    end
    action(1,L["Back to loot"],back,"chevron-left")
    local function current()
        if bags then return A.bagVotePlan(r)==bags end
        if not r then return A.canPlanVotes(sweep) end
        return A.sweep==sweep and A.active==r and A.liveHost() and not A.pending and A.window and A.master
            and A.drop and A.drops[r.lootSlot]==A.drop and sweep and not sweep.invalid
    end
    local title=bags and L["Bag vote order"] or r and L["Next vote"] or L["Vote order"]
    if not current() then
        if bags and InCombatLockdown and InCombatLockdown() then
            header(title,L["Trade timers are unavailable during combat."])
            blank("inbox",L["Planning paused"],L["Bag copies will be checked again after combat."])
            return
        end
        header(title,L["Return to Loot to check the current decision."])
        blank("inbox",r and L["This round changed"] or L["Loot changed"],L["No new vote was started."])
        return
    end
    -- Keep rows in loot slot order. Clicking a row changes its number in
    -- place, so an incoming response never moves a different item under it.
    local queued,snapshot
    if bags then snapshot,queued=A.bagVoteRows(bags,r)
    else queued=A.queuedVotes() end
    local order,list={},{}
    for i,d in ipairs(queued) do order[d]=i end
    if not bags then ordered(A.drops,list) end
    local many=bags or not r or #list>2
    local hint=bags and (r and L["Select other copies in voting order. The current vote stays open."]
            or L["Select copies in voting order. Select again to remove. Check in game who you can trade it to."])
        or not r and L["Select drops in voting order. Select again to remove. Each vote starts with a click."]
        or many and L("Select drops in voting order. Select again to remove. Slot {1} stays open.",r.lootSlot)
        or L("Select another drop for later. Slot {1} stays open until you finish the current vote.",r.lootSlot)
    header(title,hint,ink(c.mint,L("{1} queued",#queued)).."    /    "..L["Only you see this"])
    local key=(bags and "bags/"..tostring(bags) or r and r.id or tostring(sweep)).."/"
    local loot=A.db.loot
    local hasPicks=false
    local hasReady=false
    local nextSource
    if bags then
        columns(L["Source"],L["Item"],L["Time left"],L["Vote order"],720,{12,118,419,596})
        A.offset=math.min(A.offset,math.max(0,#snapshot-visible))
        for i,row in ipairs(snapshot) do
            local d,slot,issue=row.drop,row.location,row.issue
            local pos=order[d]
            local where=slot and (L("Bag {1} · {2}",slot.bag,slot.slot)) or "—"
            if pos==1 then nextSource=where end
            local marker=""
            local claims,hard,warning=A.dropClaims(d)
            if A.canBagPick(d) then
                if not issue then hasPicks=true end
                marker=ink(c.you,L["Council pick"].."   ")
            elseif warning then marker=ink(c.amber,L[warning].."   ")
            elseif hard then marker=ink(c.amber,"HR   ")
            elseif claims[1] and claims[1].origin=="LC" then marker=ink(c.amber,L["Update picks"].."   ") end
            local tip=where.."   /   "..d.title.."   #"..d.item
            if d.originSlot then tip=tip.."   /   "..L("Loot slot {1}",d.originSlot) end
            if not issue then hasReady=true end
            local label=issue and ink(c.quiet,L["Blocked"]) or pos==1 and ink(c.mint,L["1 · Next"])
                or pos and ink(c.mint,L("{1} · Remove",pos)) or L["Add"]
            local function change(verb)
                run(function() return A.changeBagVotes(bags,r,verb,d) end)
            end
            local verb=pos and "remove" or "add"
            local timer=issue and ink(c.amber,L[issue]) or row.duration and tradeTime(row.duration) or ink(c.quiet,L["Unbound"])
            if not issue and slot and i>A.offset and i<=A.offset+visible then
                tradeCells[i-A.offset]={slot=slot,guid=d.guid,duration=row.duration,tip=tip}
            end
            line(where,W.item(d.item,24).."   "..marker..itemTitle(d),timer,label,
                not issue and function() change(verb) end or nil,
                tip..(issue and "   /   "..L[issue] or row.duration and "   /   "..row.duration or ""),
                pos and c.forest or nil,d.item,key..d.id.."/"..verb)
            if pos and pos>1 then
                local entry=lines[#lines]
                entry.promote=function() change("promote") end
                entry.promoteTip=tip.."   ·   "..L["Put this copy first. Other copies keep their order."]
            end
        end
        scheduleTrades()
    else
        columns(L["Source"],L["Item"],L["Vote order"],L["Action"],720,{12,110,476,611})
    end
    for _,d in ipairs(list) do
        if d~=A.drop and d.source=="Master" and not d.award then
            local pos=order[d]
            local slot=L("Slot {1}",d.slot)
            local label=pos and ink(c.mint,pos==1 and L["1 · Next"] or tostring(pos)) or ink(c.dim,"—")
            local claims,hard,issue=A.dropClaims(d)
            local marker=""
            if A.canQueuePick(d) then
                hasPicks=true
                marker=ink(c.you,L["Council pick"].."   ")
            elseif issue then marker=ink(c.amber,issue.."   ")
            elseif hard then marker=ink(c.amber,"HR   ")
            elseif claims[1] and claims[1].origin=="LC" then marker=ink(c.amber,L["Update picks"].."   ") end
            line(slot,W.item(d.item,24).."   "..marker..itemTitle(d),label,pos and L["Remove"] or many and L["Add"] or L["Select"],
                function()
                    if not current() then A.refresh() return end
                    if pos then A.dequeueVote(d)
                    else
                        local ok,msg=A.queueNext(d,r,sweep)
                        if not ok then A.notice(msg) A.refresh() return end
                    end
                    if many then A.refresh() else back() end
                end,slot.."   /   "..d.title.."   #"..d.item,pos and c.forest or nil,d.item,
                key..d.id..(pos and "/remove" or "/add"))
            if pos and pos>1 then
                local row=lines[#lines]
                row.promote=function()
                    if not current() then A.refresh() return end
                    run(function() return A.promoteVote(d,r,sweep) end)
                end
                row.promoteTip=slot.."   /   "..d.title.."   ·   "..L["Put this copy first. Other drops keep their order."]
            end
        end
    end
    if #lines==0 then
        blank("inbox",L["No other drops available"],r and L["Return to the current vote."] or L["Return to Loot."])
        return
    end
    local function append(lcOnly)
        if not current() or lcOnly and loot~=A.db.loot then A.refresh() return end
        if bags then
            run(function() return A.changeBagVotes(bags,r,lcOnly and "lc" or "all",nil,snapshot) end)
            return
        end
        run(function() return A.queueRemaining(r,sweep,lcOnly) end)
    end
    if many and (not bags or hasReady) then
        if hasPicks then
            action(2,L["Queue picks"],function() append(true) end,nil,c.raised,
                bags and L["Add the items that have a council pick on OXM."]
                or L["Add the drops with a council pick in slot order. Council picks shows who can get them."])
            actions[2].oxAction="NextVote/lc/"..key..tostring(loot)
            if not r and not bags then
                action(12,L["Council picks"],function()
                    if current() and A.db.loot==loot then A.compareSlots() else A.refresh() end
                end,nil,c.raised,L["See which council pick can get which slot. The order stays."])
                actions[12].oxAction="NextVote/compare/"..key..tostring(loot)
            end
        end
        action(3,L["Queue all"],function() append(false) end,nil,c.active,
            bags and L["Add all items in the order shown. You start each vote manually."]
            or L["Add all other drops in slot order. You start each vote manually."])
        actions[3].oxAction="NextVote/all/"..key
    end
    local first=queued[1]
    if first then
        if not bags then nextSource=L("Slot {1}",first.slot) end
        local s=A.sheets.current()
        W.resize(f.sheet,692,517,158,26)
        if s and A.sheets.matches(queued) then
            sheetButton(s)
            reviewButton(s)
            if s.count then W.text(f.badge,ink(c.mint,L("{1} queued",#queued)).."    /    "..L("{1} replied",s.count)) end
        else
            local function request()
                if not current() or A.sheets.current()~=s then return false,L["The queue changed. Check the latest drops."] end
                return A.sheets.request(queued,r,sweep,bags)
            end
            local ids={}
            for i,d in ipairs(queued) do ids[i]=d.id end
            f.sheet.oxAction="NextVote/request/"..key..tostring(s).."/"..table.concat(ids,"/")
            W.bind(f.sheet,ink(c.amber,s and L["New request"] or L["Request replies"]),function()
                if s then
                    ask(L["Replace the current reply sheet?"].."\n"..L["This clears previous replies for upcoming copies. The current vote stays open."],request)
                else run(request) end
            end,c.active,s and L["Replace the sheet and clear replies for upcoming copies."]
                or L["Ask the group for replies to these copies. Each vote still starts with a click."])
        end
        if not r then
            action(4,L["Start next vote"],function()
                if bags then startCouncil(first,bags)
                elseif current() and A.nextVote()==first then startCouncil(first) else A.refresh() end
            end,nil,c.forest,L("Open council for {1}",nextSource).."   /   "..first.title..".")
            actions[4].oxAction="NextVote/start/"..key..first.id
        end
        action(5,#queued>1 and L["Clear queue"] or L["Clear next"],function()
            if not current() then A.refresh() return end
            if bags then
                run(function() return A.changeBagVotes(bags,r,"clear",nil,queued) end)
                return
            end
            local latest=A.queuedVotes()
            if #queued~=#latest then A.refresh() return end
            for i,d in ipairs(queued) do if latest[i]~=d then A.refresh() return end end
            A.clearNext()
            if many then A.refresh() else back() end
        end,"x",nil,L["Clear the vote order. Every drop stays in Loot."])
        actions[5].oxAction="NextVote/clear/"..key..first.id.."/"..#queued
    end
    f.detail:SetWidth(first and 504 or 662)
    W.text(f.detail,first and ink(c.mint,L["Next"].."    /    "..nextSource.."    ·    ")..itemTitle(first)
        or bags and not hasReady and ink(c.amber,L["No copies ready. Check bags and trade timers in Trades."])
        or hasPicks and ink(c.quiet,L["Queue picks adds drops with a council pick. You still confirm every award."])
        or ink(c.quiet,L["Only the master looter sees the queue. Each vote starts with a click."]))
    f.detail:Show()
end
local rollLabels={slot=N"Can loot it",main=N"Main spec",picked=N"Picked players",reserve=N"Soft reserves",open=N"Open roll"}
local function rollOutcome(e)
    local color=e.outcome=="Delivered" and c.mint or e.outcome=="Open" and c.amber or c.dim
    -- Saved values stay as they are. Players read these words.
    local words={Delivered=L["Handed over"],Pending=L["Not handed over"]}
    return ink(color,words[e.outcome] or L[e.outcome])..(e.player and "  "..e.player or "")
end
-- A separate view keeps the history export period, search and offset intact.
render.Totals=function()
    local shared=tab=="SharedTotals"
    local start=shared and A.raidAwards and A.raidAwards.start
    local host=shared and A.controller
    if not f.totals or f.totals.db~=A.db or f.totals.start~=start or f.totals.host~=host then
        f.totals,A.offset={db=A.db,range=3,scope=shared and 2 or 1,start=start,host=host},0
    end
    local v=f.totals
    local range=periods[v.range]
    local periodName=shared and L["Last 40"] or L[range[1]]
    local report
    if shared then report=A.sharedTotals() else report=A.raidTotals(range[2]) end
    if not report then v.player=nil end
    action(1,L["Back"],function()
        if not v.player then A.show("History",shared and "raidAwards" or nil) return end
        v.player,A.offset=nil,v.offset or 0
        A.refresh()
    end,"chevron-left")
    if not report then
        header(L["Shared totals"],L["Only while the master looter shares the awards of this group."])
        blank("history",L["Sharing is off"],L["The master looter can turn it on in History."])
        return
    end
    -- Refresh at the next cutoff. No polling, and never hold history rows
    -- in a delayed callback after the user leaves this character or view.
    if report.expires~=v.expires then
        v.expires=report.expires
        if v.expires<math.huge then
            local expires=v.expires
            C_Timer.After(math.max(0,math.min(604800,expires-time()))+.1,function()
                if tab=="Totals" and shell:IsShown() and f.totals and f.totals.expires==expires then
                    f.totals.expires=nil
                    A.invalidate()
                end
            end)
        end
    end
    for i,index in ipairs(shared and {} or {3,4,5,2}) do
        local id=index
        action(i+1,L[periods[id][1]],function()
            if v.range==id then return end
            v.range,A.offset,v.offset=id,0,0
            A.refresh()
        end,nil,id==v.range and c.active or nil)
    end
    local function badge(n)
        return ink(c.dim,periodName.."    /    ")..ink(c.mint,L("{1} {1|award|awards}",n))
    end
    local function page(rows)
        f.total=#rows
        A.offset=math.min(A.offset,math.max(0,f.total-visible))
        return A.offset+1,math.min(A.offset+visible,f.total)
    end
    if v.player then
        local p=report.byKey[A.key(v.player)]
        local n=p and p.total or 0
        header(L["Player awards"],W.person(v.player,A.key(v.player)==A.key(A.me),p and p.class)..
            ink(c.dim,"     /     "..(shared and L("Shared by {1}",host) or L["All raids on this character"])),badge(n))
        if n==0 then
            blank("history",L["No awards"],shared and L["Nothing among the last 40 shared awards."]
                or L["Nothing was saved for this player in this time."])
            return
        end
        columns(L["Item"],L["Reason"],shared and L["Number"] or L["Boss"],L["When"],nil,{12,310,447,648})
        local first,last=page(p.entries)
        local function safe(s,fallback)
            return type(s)=="string" and #s<=256 and s~="" and not s:find("[%c|]") and s or fallback
        end
        for i=first,last do
            local e=p.entries[i]
            local title=shared and A.itemName(e.item) or safe(e.title,L("Item {1}",e.item))
            local boss=shared and L("Award {1}",e.seq) or safe(e.boss,safe(e.instance,L["Unknown"]))
            line(W.item(e.item).."   "..ink(W.itemColor(e.item,e.quality),title),reasonLabels[shared and e.reason or e.response],
                ink(c.dim,boss),shared and L.date("%d %b %Y  %H:%M",e.at) or historyDate(e.at,"%d %b %Y  %H:%M"),nil,
                title.."    /    "..e.item.."\n"..boss.."\n"..safe(e.instance,""),nil,e.item)
        end
        f.detail:SetWidth(650)
        W.text(f.detail,ink(c.dim,L("{1} main spec",p.MS).."      "..L("{1} off spec",p.OS).."      "..L("{1} best in slot",p.BIS)))
        f.detail:Show()
        return
    end
    local players=({report.players,report.members,report.empty})[v.scope]
    local awards=v.scope==1 and report.total or v.scope==2 and report.memberAwards or 0
    header(shared and L["Shared totals"] or L["Totals"],shared and L("From {1}. The last 40 awards. Click a player to see the items.",host)
        or L["All raids on this character. Click a player to see the items."],badge(awards))
    for i=shared and 2 or 1,3 do
        local title=({L["All players"],L["In group"],L["No awards"]})[i]
        local scope=i
        action(i+5,title,function()
            if v.scope~=scope then v.scope,A.offset=scope,0 A.refresh() end
        end,nil,v.scope==scope and c.active or c.raised,({
            L["Your group and everyone who got loot in this time. Guild bank and disenchant do not count."],
            L["Everyone in your current group, including offline players."],
            shared and L["Players in your group without an item among the last 40."]
                or L["Players in your group without an item in this time."]
        })[i])
    end
    f.detail:SetWidth(345)
    W.text(f.detail,ink(c.dim,L("{1} of {2} in group without awards",#report.empty,report.matched))..
        (report.excluded>0 and ink(c.amber,"    /    "..L("{1} left out",report.excluded)) or ""))
    f.detail:Show()
    if #players==0 then
        if v.scope==3 and report.matched>0 then
            blank("users",L["Everyone has an award"],L["Everyone in your group got at least one item in this time."])
        else
            blank("users",L["No players to show"],shared and L["Waiting for the group."]
                or L["Join a group or choose All players."])
        end
        return
    end
    columns(L["Player"],L["Total"],L["Main spec"],L["Off spec"],nil,{12,270,357,467,573,705},nil,L["Best in slot"],L["Group"])
    local first,last=page(players)
    local function amount(n) return ink(n>0 and c.pearl or c.quiet,n) end
    for i=first,last do
        local p=players[i]
        local name=p.name
        line(W.person(name,A.key(name)==A.key(A.me),p.class),ink(p.total>0 and c.amber or c.quiet,p.total),
            amount(p.MS),amount(p.OS),function()
                v.player,v.offset,A.offset=name,A.offset,0
                A.refresh()
            end,name.."\n"..L["Show the items"],nil,nil,"player/"..A.key(name))
        local cells=lines[#lines].v
        cells[4]=amount(p.BIS)
        cells[5]=p.member and ink(c.mint,L["In group"]) or ink(c.quiet,L["Not in group"])
    end
end
render.SharedTotals=render.Totals
render.Decision=function()
    local view=f.decision
    local e=view and view.history==A.db.history and view.history[view.index]==view.entry and view.entry
    local s=e and A.decisionSummary(e)
    action(1,L["Back"],function() A.show("History") end,"chevron-left")
    if not s then
        header(L["Vote details"],"")
        blank("vote",L["Not found"],L["Go back to History and choose the award again."])
        return
    end
    local roll=A.rollDelivery(e)
    if roll then action(2,L["Roll details"],function() openRollReview(roll,e) end) end
    header(L["Vote details"],W.item(e.item).."   "..itemTitle(e).."    /    "..historyDate(e.at,"%d %b %Y   %H:%M"),
        ink(c.mint,L["Only you see this"]))
    local lead=s.result=="Sole lead"
    local result=({["Sole lead"]=L["Most votes"],["No recipient votes"]=L["No votes for the player"],Behind=L["Fewer votes than another"]})[s.result] or L[s.result]
    local needed=math.floor(s.eligible/2)+1
    local function setting(on) return on and ink(c.mint,L["Needed"]) or ink(c.quiet,L["Off"]) end
    columns(L["Player"],L["Reason"],L["Answer"],L["Result"],nil,{12,266,461,656})
    line(W.person(e.player,A.same(e.player,A.me),e.class),reasonLabels[e.response] or e.response,
        e.reply=="Waiting" and L["No answer"] or e.reply and L[e.reply] or "—",ink(lead and c.mint or c.amber,result))
    line(ink(c.amber,L["Votes"]),s.private and L["Private"] or L["Public"],L["Players with votes"],tostring(s.targets))
    line(L["For this player"],L("{1} of {2}",s.votes,s.cast),L["Next best player"],tostring(s.other))
    line(L["Could vote"],tostring(s.eligible),L["Online"],tostring(s.online))
    line(L["Chose no vote"],tostring(s.abstained),L["Had not voted"],tostring(s.waiting))
    line(ink(c.amber,L["Rules"]),ink(c.quiet,L["Was it needed"]),ink(c.quiet,L["At least"]),ink(c.quiet,L["There were"]))
    line(L["Enough votes"],setting(s.quorum),s.quorum and (L("{1} votes",needed)) or "—",tostring(s.cast))
    line(L["More than half for the winner"],setting(s.winnerMajority),s.winnerMajority and (L("{1} for the player",needed)) or "—",tostring(s.votes))
    line(L["A clear winner"],setting(s.requireLead),s.requireLead and (L("{1} for the player",(s.other+1))) or "—",tostring(s.votes))
    local function flag(name,on) return name.."  "..ink(on and c.mint or c.quiet,L[on and "On" or "Off"]) end
    line(ink(c.amber,L["Answers"]),flag(L["Nothing after a pass"],s.blockPass),flag(L["Has answered"],s.requireReply),flag(L["Main spec note"],s.requireMSNote))
    f.detail:SetWidth(700)
    W.text(f.detail,ink(c.quiet,L["As it was when the item was awarded. Who voted for whom is not saved."]))
    f.detail:Show()
end
render.RollLog=function()
    local rows,first,last,filtered=A.search.list(f,"rolls",A.db.rollHistory or {},nil,nil,A.db)
    header(L["Roll log"],L["Choose an item to see its rolls. Only you can see the last 40 you ran."],
        ink(c.mint,last.." / 40   "..L[filtered and "matches" or "saved"]))
    action(1,L["Back to history"],function() A.show("History") end,"chevron-left")
    action(5,L["Back to loot"],function() A.show("Loot") end)
    f.total=last-first+1
    A.offset=math.min(A.offset,math.max(0,f.total-visible))
    if f.total==0 then
        if filtered then noMatches() else blank("dices",L["No rolls yet"],L["Open Loot and start a roll. It will show up here."]) end
        return
    end
    columns(L["Item"],L["Who could roll"],L["Result"],L["Started"],nil,{12,296,465,674})
    for i=last-A.offset,math.max(first,last-A.offset-visible+1),-1 do
        local e=rows[i]
        local n=#e.rounds
        local rule=L[rollLabels[e.scope]]..(n>1 and "  ×"..n or "")
        local tip=(e.boss or "").."\n"..e.source..(e.slot and "   "..L("Slot {1}",e.slot) or "").."    "..L("Item {1}",e.item).."\n"..rule.."    "..L("{1} sec",e.seconds).."    "..rollOutcome(e)
        line(W.item(e.item).."   "..itemTitle(e),rule,rollOutcome(e),ink(c.quiet,L.date("%d %b   %H:%M",e.at)),
            function() openRollReview(e) end,tip,nil,e.item,"roll/"..e.id)
    end
end
render.RollResults=function()
    local view=f.rollReview
    local e
    if view and view.db==A.db then
        for _,row in ipairs(A.db.rollHistory or {}) do if row==view.entry then e=row break end end
    end
    action(1,L["Back to log"],function() A.show("RollLog") end,"chevron-left")
    action(2,L["Back to history"],function() A.show("History") end)
    if not e then
        header(L["Roll details"],L["Your log keeps the last 40 rolls you ran."])
        blank("dices",L["This roll is gone"],L["Go back to the log for newer rolls."])
        return
    end
    if view.award and A.rollDelivery(view.award)==e and A.decisionSummary(view.award) then
        action(3,L["Vote details"],function() A.openDecision(view.award) end,"vote")
    end
    local i=view.index
    local w=e.rounds[i]
    local base=(i-1)*100
    header(L("Round {1} of {2}",i,#e.rounds).."    /    "..itemTitle(e),
        L[rollLabels[e.scope]].."    /    "..L("{1} sec",e.seconds).."    /    /roll "..(base+1).." "..(base+100).."    /    "..L[e.source]..(e.slot and " "..L("slot {1}",e.slot) or "").."    /    "..L.date("%d %b   %H:%M:%S",w.at),rollOutcome(e))
    local function step(button,label,target)
        if not e.rounds[target] then return end
        action(button,label,function()
            if f.rollReview==view and view.index==i then view.index,A.offset=target,0 A.refresh() end
        end)
        actions[button].oxAction="RollResults/"..e.id.."/"..i.."/"..target
    end
    step(4,L["Prev round"],i-1)
    step(5,L["Next round"],i+1)
    local players,high,ties={},0,0
    for name in pairs(w.seats) do players[#players+1]=name end
    for name,score in pairs(w.scores) do
        if not w.seats[name] then players[#players+1]=name end
        if not w.removed[name] then
            if score>high then high,ties=score,1 elseif score==high then ties=ties+1 end
        end
    end
    -- Keep seats still as scores arrive. Highlight the lead separately from the award.
    table.sort(players)
    columns(L["Player"],L["Score"],L["Round result"],i>1 and L["Actual roll"] or L["Next round"],nil,{12,316,441,664})
    for _,name in ipairs(players) do
        local score=w.scores[name]
        local lead=score==high and not w.removed[name]
        local result=w.removed[name] and L["Removed"] or not score and L["No roll"] or
            lead and (ties>1 and L["Tied lead"] or L["Highest"]) or L["Counted"]
        local nextRound=e.rounds[i+1]
        local extra=i>1 and score and tostring(base+score) or i==1 and nextRound and nextRound.seats[name] and L["Included"] or "—"
        line(W.person(name,A.same(name,A.me)),score and ink(lead and c.mint or c.dim,tostring(score)) or "—",
            result,ink(c.quiet,extra),nil,nil,lead and c.forest or nil)
    end
    local notes={}
    for _,reason in ipairs({L["Duplicate"],L["Wrong range"],L["Not eligible"],L["Unavailable"],L["Late"]}) do
        if w.rejected[reason] then notes[#notes+1]=L[reason].." "..w.rejected[reason] end
    end
    if w.omitted then notes[#notes+1]=L("Old scores omitted {1}",w.omitted) end
    f.detail:SetWidth(655)
    W.text(f.detail,ink(c.quiet,#notes>0 and L["Excluded"].."    "..table.concat(notes,"    ") or L["All scores use the same 1–100 scale. The host chooses who gets it."]))
    f.detail:Show()
end
render.RollSetup=function()
    local draft,r=f.rollDraft,A.active
    action(1,L["Back to loot"],function() A.show("Loot") end,"chevron-left")
    if not draft or not r or draft.round~=r or draft.id~=r.id or not A.liveHost() or r.host~=A.me
        or r.source=="Group" or r.rollNo or r.rolling or A.pending then
        header(L["Roll setup"],L["This preview applies to one item and one round."])
        blank("dices",L["Round changed"],L["Return to Loot to check the current item."])
        return
    end
    local scope,seconds=draft.scope,draft.seconds
    local manual=scope=="picked"
    local seats,issues,problem=A.rollPreview(r,scope,draft.picks)
    local n=count(seats)
    local slot=r.lootSlot and L("Slot {1}",r.lootSlot) or r.source
    local rule=manual and L["Click a player to include or remove them. You can include a player who passed."]
        or scope=="reserve" and L["One roll for each player who reserved it, even with several reserves. Players who passed sit out."]
        or scope=="main" and L["Only players who replied MS or BIS and can get it can roll."]
        or L["Everyone who can get this copy can roll, including players who passed."]
    header(L["Roll setup"].."    /    "..slot.."    /    "..itemTitle(r),rule,
        ink(n>0 and c.mint or c.amber,L("{1} / {2} can roll",n,count(A.units))))
    if not f.rollBar then
        local bar=CreateFrame("Frame",nil,f)
        f.rollBar=bar
        W.position(bar,22,131,828,32)
        bar.tabs={}
        for i=1,4 do bar.tabs[i]=W.button(bar,0,0,152,32,"") end
        W.text(W.label(bar,633,0,66,32,14,"RIGHT"),L["Timer"])
        bar.timer=W.button(bar,710,0,118,32,"")
    end
    local bar=f.rollBar
    bar.bound=true
    bar:Show()
    local function current()
        return f.rollDraft==draft and draft.scope==scope and draft.seconds==seconds and
            r==A.active and r.id==draft.id and not r.rollNo and not A.pending and A.liveHost()
    end
    local stride=r.source=="Master" and 154 or 205
    local i=0
    local function choice(key,label,tip)
        i=i+1
        local b=bar.tabs[i]
        W.resize(b,(i-1)*stride,0,stride-2,32)
        b.oxAction="RollSetup/"..r.id.."/"..key
        W.bind(b,scope==key and ink(c.amber,label) or label,function()
            if not current() or scope==key then return end
            draft.scope=key
            A.offset=0
            A.refresh()
        end,scope==key and c.active or c.raised,tip)
    end
    if r.source=="Master" then choice("slot",L["Can loot it"],L["Everyone the game allows to get this drop."]) end
    choice("main",L["Main spec"],L["Include MS and BIS replies. Later replies cannot join a running roll."])
    choice("reserve",L["Soft reserves"],L["Use the master looter's current soft reserves for this item and raid group."])
    choice("picked",L["Pick players"],L["Choose players by name. Only this list can roll."])
    if i<4 then bar.tabs[4]:Hide() end
    bar.timer.oxAction="RollSetup/"..r.id.."/timer/"..seconds
    W.bind(bar.timer,L("{1} sec",seconds),function()
        if not current() then return end
        draft.seconds=seconds%30+10
        A.refresh()
    end,c.raised,L["Click to cycle through 10, 20 and 30 seconds. Roll again uses the same timer."])
    local names,signature={},{}
    for who in pairs(A.units) do names[#names+1]=who end
    table.sort(names)
    visible=9
    columns(L["Player"],L["Response"],L["Roll access"],L["Reason"],nil,{12,260,400,550},171)
    for _,who in ipairs(names) do
        local allowed=seats[who]
        local guid=A.demo or UnitGUID(A.units[who])
        local reason=issues[who] and L[issues[who]] or (not allowed and L["Check rule"] or manual and L["Selected"]
            or scope=="main" and L["MS or BIS"] or scope=="reserve" and L["Reserved"] or L["Eligible"])
        if allowed then signature[#signature+1]=who.."="..tostring(guid) end
        local toggle,tip,key
        local picked=draft.picks[who]
        if manual and (picked or (guid and issues[who]=="Not selected")) then
            key=r.id.."/"..who.."/"..tostring(guid).."/"..tostring(picked)
            tip=picked and L("Remove {1} from this roll.",who) or L("Include {1} in this roll.",who)
            toggle=function()
                if not current() or draft.picks[who]~=picked then return end
                if picked then draft.picks[who]=nil
                elseif not A.unavailable(who,r) and guid==(A.demo or UnitGUID(A.units[who])) then
                    draft.picks[who]=guid
                end
                A.refresh()
            end
        end
        local access=allowed and ink(c.mint,L["Included"]) or toggle and ink(c.amber,picked and L["Remove"] or L["+ Add"]) or ink(c.quiet,L["Excluded"])
        line(W.person(who,who==A.me),L[r.replies[who] or "Waiting"],access,reason,toggle,
            tip or who.."    /    "..reason,allowed and c.forest or nil,nil,key)
    end
    if manual and next(draft.picks) then
        if n<count(draft.picks) then problem=L["A pick is unavailable. Remove it or clear picks and select again."] end
        action(4,L["Clear picks"],function()
            if not current() then return end
            draft.picks={}
            A.refresh()
        end)
    end
    f.detail:SetWidth(655)
    W.text(f.detail,ink(problem and c.amber or c.quiet,problem or
        L["The list locks at the start. First roll counts. You still choose who gets it."]))
    f.detail:Show()
    local start
    if n>0 and not problem then
        start=function()
            if current() and A.startRolls(r,scope,seats,seconds) then
                A.show("Loot")
                A.notice(L("{1} invited",n).."    /    "..L("{1} sec",seconds).."    /    "..A.rollCommand(r),r.rollClock)
            else A.invalidate() end
        end
    end
    action(5,L["Start roll"],start,"dices",start and c.primary or c.raised,problem or L["Share the included names and count only their first roll."])
    actions[5].oxAction="RollSetup/"..r.id.."/"..scope.."/"..seconds.."/"..table.concat(signature,"/")
end
render.Setup=function()
    ui.action,ui.columns,ui.line,ui.blank=action,columns,line,blank
    A.invites.draw(f,ui)
end
render.Readiness=function()
    f.receivingPlan=A.planProgress()~=nil
    A.settings.raidCheck(f,ui)
end
function A.settings.voterFilters(r,reveal,stats,checks)
    if not f.voterBar then
        local bar=CreateFrame("Frame",nil,f)
        f.voterBar=bar
        W.position(bar,22,130,828,27)
        for i=1,3 do bar[i]=W.button(bar,(i-1)*106,0,104,27,"",nil,nil,14) end
        bar.summary=W.label(bar,326,0,502,27,14,"RIGHT")
    end
    local bar=f.voterBar
    local id=r and r.id
    local mode=f.voterFilter
    if bar.round~=id or bar.host~=A.controller or (mode=="Waiting" and not reveal) then
        f.voterFilter,A.offset=nil,0
    end
    bar.round,bar.host=id,A.controller
    mode=f.voterFilter or L["All"]
    local function bind(i,label,tip)
        local b=bar[i]
        b.oxAction="Voters/filter/"..label.."/"..(id or "")
        W.bind(b,label,function()
            if tab~="Voters" or (A.active and A.active.id)~=id or mode==label then return end
            f.voterFilter,A.offset=label,0
            A.refresh()
        end,mode==label and c.active or c.raised,tip)
    end
    bind(1,L["All"],L["Everyone in the group, and named voters who are missing."])
    bind(2,L["Voters"],L["Only players who can vote, also when they are offline."])
    local summary=""
    if reveal then
        bind(3,L["Waiting"],L["Online players who still have to vote."])
        summary=L("{1} of {2} voted",stats.cast,stats.eligible)
        if stats.abstained>0 then summary=summary.."    "..L("{1} chose no vote",stats.abstained) end
        if checks and checks.winnerMajority then
            summary=summary.."    "..L("Winner needs {1} votes",stats.needed)
        elseif checks and checks.quorum then
            summary=summary.."    "..(stats.cast>=stats.needed and ink(c.mint,L["Enough votes"])
                or ink(c.amber,L("{1} votes needed",stats.needed)))
        end
    else
        bar[3]:Hide()
    end
    W.text(bar.summary,summary)
    bar:Show()
    return mode
end
function A.settings.restartAction(r)
    if not r or r.host~=A.me or r.call or r.rollNo or r.rolling or A.pending
        or (r.source~="Master" and r.source~="Bag") then return end
    -- Keep the button in place even before the first vote. Its availability
    -- must not announce participation to a host using Vote first.
    local id=r.id
    f.rollSetup.oxAction="Voters/restart/"..id
    W.bind(f.rollSetup,L["Restart vote"],function()
        if tab~="Voters" or A.active~=r or r.id~=id then return end
        local view,why=A.restartVoteReview(r)
        if not view then A.notice(why) return end
        local copy=r.source=="Master" and (L("Loot slot {1}",view.slot))
            or view.bag and (L("Bag {1} · Slot {2}",view.bag,view.bagSlot)) or L["Held item"]
        local clear=L["Clear all council votes."]
        if not A.waitForMyVote(r) then
            clear=L("Clear {1} {1|vote|votes} and {2} \"No vote\".",view.count,view.abstained)
        end
        local timer=view.seconds and (" "..L("Restart the {1}s timer.",view.seconds)) or ""
        local invite=r.invite and "\n"..L["The current whisper code will expire."] or ""
        ask(L("Restart voting on {1}?",itemTitle(r)).."\n"..ink(c.quiet,copy.."    /    #"..r.item).."\n"..ink(c.amber,clear)..timer.."\n"..L("Keep all loot replies, notes and gear.{1}",invite),function()
            return A.restartVote(view)
        end,nil,nil,nil,L["Restart vote"])
        confirm.restart=view
    end,c.raised,L["Clear the council votes for this copy after you confirm. Keep loot replies and current rules."])
end
render.SwapVoter=function()
    local v=f.swapVoter
    local function leave() A.show("Voters") end
    local p=v and v.review
    if not v or v.stale or not (p or v).valid(nil) then
        f.swapVoter=nil
        header(L["Replace voter"],L["Only for this group and this master looter."])
        blank("users",L["The voters have changed"],L["Nobody was replaced. Go back and choose again."])
        action(1,L["Back to voters"],leave,"chevron-left")
        return
    end
    if p then
        return reviewVoters(p,function()
            if f.swapVoter~=v or v.review~=p then return end
            local ok,msg=p.apply(nil)
            if not ok then v.stale=true A.refresh() return end
            A.settings.openVoters()
            A.notice(L["Voter replaced for this group. The list on oxm.gg stays the same."])
        end,function()
            if f.swapVoter~=v or v.review~=p then return end
            v.review,A.offset=nil,v.incomingOffset
            A.refresh()
        end)
    end
    local old=v.remove
    action(2,L["Cancel"],leave)
    if old then
        header(L["Choose replacement"],L("Replacing {1}. Choose an online assistant.",old),ink(c.amber,L["2 of 3"]))
        action(1,L["Back"],function()
            if f.swapVoter~=v or v.remove~=old then return end
            v.remove,A.offset=nil,v.outgoingOffset
            A.refresh()
        end,"chevron-left")
        if #v.incoming==0 then
            blank("users",L["No replacement available"],L["You need an online assistant who is not on the list yet."])
            return
        end
    else
        header(L["Replace voter"],L["Choose who to replace in this group. The list on oxm.gg stays the same."],ink(c.amber,L["1 of 3"]))
    end
    columns(L["Player"],L["Raid role"],L["Status"],"",828,{12,274,451,648})
    for _,name in ipairs(old and v.incoming or v.outgoing) do
        local here=A.units[name]
        local role=not here and "—" or name==A.controller and L["Master looter"] or name==A.leader and L["Raid leader"]
            or A.officers[name] and L["Assistant"] or L["Raider"]
        local issue=not here and L["Not in group"] or A.unavailable(name) or not A.liveOfficer(name) and L["Not an assistant"]
        local tip=old and (L("Review {1} in place of {2}",name,old)) or (L("Choose a replacement for {1}",name))
        line(W.person(name,name==A.me),role,ink(issue and c.amber or c.mint,L[issue or "Online"]),
            ink(c.amber,old and L["Choose"] or L["Replace"]),function()
                if f.swapVoter~=v or v.remove~=old or v.review then return end
                if old then
                    local preview,why=v.preview(old,name)
                    if not preview then A.refresh() A.notice(why) return end
                    -- Keep both changed seats visible even on a long council.
                    local rows=preview.access.rows
                    for _,who in ipairs({name,old}) do
                        for i,row in ipairs(rows) do
                            if row.name==who then table.insert(rows,1,table.remove(rows,i)) break end
                        end
                    end
                    v.review,v.incomingOffset=preview,A.offset
                else
                    v.remove,v.outgoingOffset=name,A.offset
                end
                A.offset=0
                A.refresh()
            end,tip,nil,nil,tostring(v).."/"..(old or "").."/"..name)
    end
end

render.Voters=function()
    local r,host=A.active,A.liveHost()
    local p=A.policy
    local remote=not host and A.hostRules
    local rules=r or p or remote or A.councilDefaults()
    local paused=A.councilReview or A.loadingCouncil or (remote and remote.review)
    action(1,L["Back to loot"],function() A.show("Loot") end,"chevron-left")
    action(2,L["Loot settings"],function()
        A.show("Settings")
    end,"settings")
    local checks,current=A.settings.hostChecks()
    if not current then
        f.voterFilter=nil
        if f.voterBar then f.voterBar:Hide() end
        header(L["Who can vote"],L["The master looter decides who votes."])
        local checking=A.checkingRules()
        local issue=A.controller and A.unavailable(A.controller)
        blank("users",checking and L["Checking rules"] or paused and L["Voting is paused"] or L["Waiting for the master looter"],
            checking and L["Waiting for the previous master looter to confirm the rules."]
            or paused and L["The master looter has to check the voting rules in Settings."]
            or issue=="Offline" and L["The master looter is offline. Ask again when they are back."]
            or issue=="Check name" and L["Waiting for the game to show who the master looter is."]
            or IsInGroup() and L["Ask again to get the current voting rules."]
            or L["Join the group first."])
        if not host and not A.demo then action(5,L["Ask again"],A.request) end
        return
    end
    if host then
        A.settings.restartAction(r)
        if p and not r and not paused and A.canSwapVoter() then
            action(5,L["Replace voter"],function()
                if tab~="Voters" or A.policy~=p then A.refresh() return end
                local model,why=A.voterSwap()
                if not model then A.refresh() A.notice(why) return end
                f.swapVoter,offsets.SwapVoter=model,0
                A.show("SwapVoter")
            end,nil,c.raised,L["Give the vote of someone on the list to an online assistant."])
            actions[5].oxAction="Voters/replace/"..tostring(p)
        end
        f.voters.oxAction="Voters/timerSettings"
        W.bind(f.voters,L["Vote timer"],function()
            if A.liveHost() then A.show("Settings","council") else A.refresh() end
        end,c.raised,L["For the next votes. The running timer stays the same."])
    end
    local round=r or {host=A.controller,policy=p,leadersOnly=not p and rules.leadersOnly}
    A.settings.bindAbstain(actions[3],r)
    A.settings.timerAction(r)
    A.settings.councilClock(r)
    if r and host and r.host==A.me and not r.call and not A.pending then
        local block=A.reminderBlock(r)
        action(5,L["Remind"],function()
            local _,message=A.remindVoters(r)
            A.notice(message)
            A.invalidate()
        end,nil,block and c.raised or c.active,block or L["Tells online voters that you are waiting. Once per vote."])
        actions[5].oxAction="Voters/remind/"..r.id
    end
    local names,listed={},{}
    if p then
        for _,n in ipairs(p.voters) do
            local who=A.byName[A.key(n)] or n
            listed[who]=true
            names[#names+1]=who
        end
    end
    for who in pairs(A.units) do
        if not listed[who] then names[#names+1]=who end
    end
    local order=f.voterOrder or A.officers
    table.sort(names,function(a,b)
        if listed[a]~=listed[b] then return listed[a]==true end
        if not p and order[a]~=order[b] then return order[a]==true end
        return a<b
    end)
    local private=(r or remote or A.councilDefaults()).private
    local first=r and A.waitForMyVote(r)
    local reveal=r and not first and (host or not private)
    local stats=A.councilStats(round)
    local mode=A.settings.voterFilters(r,reveal,stats,checks)
    columns(L["Player"],L["Raid role"],L["Can vote"],r and L["Vote"] or L["Online"],nil,{12,253,405,586},159)
    for _,n in ipairs(names) do
        local here=A.units[n]
        local role=not here and "—" or n==A.controller and L["Master looter"] or n==A.leader and L["Raid leader"]
            or A.officers[n] and L["Assistant"] or L["Raider"]
        local allowed=A.canVote(round,n)
        local issue=here and A.unavailable(n)
        local reason=not here and L["Not in group"] or (p and not listed[n]) and L["Not on the list"]
            or issue=="Check name" and issue
            or allowed and (issue or L["Can vote"]) or round.leadersOnly and L["Only leaders"] or L["Not an assistant"]
        local ballot="—"
        if allowed then
            if r then
                local target=r.votes[n]
                if n==A.me and target=="!" then ballot=ink(c.amber,L["Chose no vote"])
                elseif first then ballot=ink(c.dim,L["Vote to reveal"])
                elseif private and not host and n~=A.me then ballot=ink(c.dim,L["Only the master looter"])
                elseif target=="!" then ballot=ink(c.quiet,L["Chose no vote"])
                elseif target and A.canVote(r,n,target) then ballot=W.person(target,target==A.me)
                else ballot=ink(c.quiet,L["No vote yet"]) end
            end
        end
        if not r and here then ballot=L[issue or "Online"] end
        if mode=="All" or (mode=="Voters" and allowed) or (mode=="Waiting" and A.awaitingVote(r,n)) then
            line(W.person(n,n==A.me),role,ink(allowed and not issue and c.mint or listed[n] and c.amber or c.quiet,reason),
                ballot,nil,n.."   /   "..role.."   /   "..reason,n==A.me and c.forest or nil)
        end
    end
    if #lines==0 then
        blank("users",mode=="Waiting" and L["Everyone has voted"] or L["Nobody can vote"],
            mode=="Waiting" and L["Choose Voters to see the votes."] or L["Choose All to see why."])
    end
    local rule=p and L["Named council"] or round.leadersOnly and L["Master looter and raid leader"] or L["With assistants"]
    header(L["Who can vote"],rule.."    "..(rules.noSelf and L["Not for yourself"] or L["Also for yourself"]).."    "..(private and L["Private votes"] or L["Public votes"]).."    "..(r and itemTitle(r) or L["Next vote"]),
        ink(stats.online>0 and c.mint or c.amber,L("{1} of {2} online",stats.online,stats.eligible)))
end
local dirty=false
function A.invalidate()
    if dirty or not f or not shell:IsShown() then return end
    dirty=true
    C_Timer.After(.05,function() if dirty then A.refresh() end end)
end
-- Network activity does not own the active view. Keep unrelated editors,
-- maps and dialogs mounted. Opening a tab always reads the latest state.
-- Leave any queued full refresh intact (e.g. a roster change).
-- The footer is outside the map canvas. Only update it when our own
-- response or the active item changes, never rebuild the plan on a vote.
local function planReply()
    local r=tab=="Plan" and A.active
    local q=f.quick
    local wide=f.focusMode
    if not r or r.host==A.me then
        if q and q.key then
            q.key=nil
            q.item:Hide()
            for _,b in ipairs(q.answers) do b:Hide() end
            if wide then
                W.position(f.status,490,706,476,26)
                W.position(f.sub,12,706,480,26)
                f.sub:Show()
            else
                W.position(f.status,22,621,644,24)
                f.identity:Show()
            end
        end
        return
    end
    if not q then
        q={item=W.button(f,0,0,250,24,"",nil,"LEFT",13),answers={}}
        for i=1,4 do q.answers[i]=W.button(f,0,0,52,24,"",nil,nil,13) end
        f.quick=q
    end
    if f.status.current==ink(c.amber,L[lootNotice]) then W.text(f.status,"") end
    if wide then
        W.position(f.status,12,706,468,26)
        W.position(f.sub,12,706,468,26)
        f.sub:SetShown(not f.status.current or f.status.current=="")
    else
        f.identity:Hide()
        W.position(f.status,22,621,328,24)
    end
    local mode=r.call and L["Group roll"] or r.rolling and (A.rollAllowed(r,A.me) and L["Roll in Loot"] or L["Roll restricted"]) or r.hard and L["Hard reserve"]
    local reply=r.replies[A.me]
    local key=table.concat({r.host,r.hostGuid or "",r.id,r.item,mode or "reply"},"/")
    if q.key==key and q.wide==wide and q.reply==reply and q.title==r.title and q.quality==r.quality then return end
    q.key,q.wide,q.reply,q.title,q.quality=key,wide,reply,r.title,r.quality
    local function current()
        local live=A.active
        return tab=="Plan" and q.key==key and shell:IsShown() and not A.confirmOpen()
            and live and live.id==r.id and live.host==r.host and live.hostGuid==r.hostGuid and live.item==r.item
    end
    local x,y,w,h,step=490,705,476,26,54
    if not wide then x,y,w,h,step=356,621,494,24,54 end
    W.resize(q.item,x,y,mode and w or w-4*step,h)
    q.item.oxAction="Plan/loot/"..key
    local slot=r.lootSlot and L("Slot {1}",r.lootSlot)
    local label=slot and (mode and mode.." · "..slot or slot) or mode or L["Loot"]
    W.bind(q.item,ink(c.amber,label.."  ›  ")..W.item(r.item,16).."  "..itemTitle(r),
        function() if current() then A.show("Loot") end end,c.raised,L("Open Loot for {1}",r.title)..(slot and " • "..slot or ""))
    for i,v in ipairs({"MS","OS","BIS","Pass"}) do
        local b=q.answers[i]
        if mode then b:Hide()
        else
            local val=v
            W.resize(b,x+w-(5-i)*step+2,y,step-2,h)
            b.oxAction="Plan/reply/"..key.."/"..val
            W.bind(b,L[val],function()
                if current() and not A.active.call and not A.active.rolling and not A.active.hard
                    and A.liveMember(A.me) then A.respond("reply",val) end
            end,reply==val and c.forest or c.raised,(reasonLabels[val] or L[val]).." • "..r.title)
        end
    end
end
local sheetUnread
local function paintRail()
    A.rail.paint(tabs,(tab=="ReplySheet" or tab=="ReplyReview") and "Loot" or tab,
        unread or sheetUnread or (tab~="Loot" and A.window and A.sweep and A.sweep.recheck~=nil))
end
function A.sheetChanged(incoming)
    local s=A.sheets.current()
    local reminder=f and f.sheetReminder
    if reminder and (s~=reminder.sheet or s.seq~=reminder.seq) then
        if f.status.current==reminder.text then W.text(f.status,"") end
        f.sheetReminder=nil
    end
    if not s then sheetUnread=nil end
    if f and f.sheetView~=s then f.sheetView=nil end
    if not f or not shell:IsShown() then
        if incoming and s then
            sheetUnread=true
            A.notice(L["Replies requested. Open /oxr loot and choose Reply sheet."])
        end
        return
    end
    if tab=="Loot" or tab=="ReplySheet" or tab=="ReplyReview" or tab=="NextVote" then A.invalidate()
    elseif incoming or not s then
        sheetUnread=s~=nil
        paintRail()
    end
end
function A.lootScopeChanged()
    if tab=="Loot" or tab=="Hold" or tab=="Copies" or tab=="NextVote" or tab=="ReplySheet" or tab=="ReplyReview" or tab=="Handoffs" or tab=="Settings" or tab=="Profiles" and f.profileView or tab=="Readiness" or tab=="Priorities" or tab=="Roll" then A.invalidate() end
end
function A.syncChanged(kind,defer)
    if kind=="round" then checkNote() end
    local visible=f and shell:IsShown()
    if kind=="plan" and (not visible or (tab~="Import" and tab~="Response" and tab~="SkipList")) then
        local diff=A.planIndex.last
        A.notice(diff and diff.personal>0 and L["Your assignments changed. /oxr plan"] or L["Raid assignments updated. /oxr plan"])
    end
    if not visible then return end
    if kind=="round" then
        checkReminder()
        local redraw=A.rail.paused~=A.rail.reviewPending()
        if unread and not A.active and not next(A.drops) and not next(A.rolls) and A.filteredCount(A.sweep)==0 and not (A.window and A.sweep and A.sweep.recheck) then
            unread=nil
            redraw=true
            if f.status:GetText()==ink(c.amber,L[lootNotice]) then W.text(f.status,"") end
        end
        if redraw then
            paintRail()
        end
        if tab=="Plan" then planReply() end
        if tab=="Settings" and not redraw and not f.rollNotice and not A.planStatus.visible()
            and A.settings.unchangedRound(f) then return end
        -- Replies and votes don't change the editor. A rotated ID still
        -- needs a new Send binding even when the draft survives.
        if tab=="Response" and noteRound and not f.rollNotice and noteRound.bound==A.active.id
            and noteRound.title==A.active.title and noteRound.quality==A.active.quality then return end
        if tab~="Loot" and tab~="Hold" and tab~="Copies" and tab~="Settings" and tab~="Readiness" and tab~="Voters" and tab~="SwapVoter" and tab~="RollSetup" and tab~="Priorities" and tab~="Response"
            and tab~="RollResults" and tab~="RollLog" and tab~="Handoffs" and not (tab=="Profiles" and f.profileView) and not f.rollNotice then return end
    elseif kind=="ledger" and tab~="History" and tab~="SharedTotals" then
        if tab=="Loot" then A.refreshSharedAwards() end
        return
    elseif kind=="plan" and tab~="Plan" and tab~="Note" and tab~="Changes" and tab~="Readiness" then return
    end
    if defer then A.invalidate() else A.refresh() end
end
-- The shell and its anchor never move. The map uses native canvas units,
-- while regular panels use the same logical coordinates at every resolution.
-- The bottom row starts at the left edge, whichever of its buttons a page uses.
-- During a vote the master looter's extra button comes and goes with the list, so
-- there every button keeps its place and nothing moves under a click.
local function packActions()
    local keep=tab=="Loot" and A.active and A.host()
    local x=22
    for _,i in ipairs({12,1,2,3,4}) do
        local b=actions[i]
        if b.bound and b.py==568 and not keep then
            if b.px~=x then
                b.unpacked=b.unpacked or b.px
                W.resize(b,x,b.py,b.pw,b.ph)
            end
            x=x+b.pw+4
        end
    end
end
local function unpackActions()
    for _,b in ipairs(actions) do
        if b.unpacked then
            W.resize(b,b.unpacked,568,b.pw,b.ph)
            b.unpacked=nil
        end
    end
end
local function fitWindow(focus,toolbar)
    focus,toolbar=not not focus,not not toolbar
    local plainImport=tab=="Import" and (A.demo or not A.hasInbox())
    local ballot=tab=="Loot" and A.active and A.active.canAbstain and not A.active.call or false
    if f.focusMode==focus and f.toolbar==toolbar and f.plainImport==plainImport and f.ballot==ballot then return end
    f.ballot=ballot
    f.plainImport=plainImport
    f.focusMode,f.toolbar=focus,toolbar
    A.rail.layout(focus)
    f.backdrop:SetShown(focus)
    f.topRule:SetShown(not focus)
    f.bottomRule:SetShown(not focus)
    if f.SetScale then f:SetScale(focus and 1 or scale) end
    if focus then
        W.position(f,52,0,1182,732)
        W.position(f.title,12,1,434,34)
        W.position(f.badge,970,706,198,26)
        W.position(f.sub,12,706,480,26)
        W.position(f.status,490,706,476,26)
    else
        W.position(f,160,-34,872,646)
        W.position(f.title,22,toolbar and 62 or 47,toolbar and 585 or 550,34)
        W.position(f.sub,22,toolbar and 92 or 84,toolbar and 585 or 820,25)
        W.position(f.badge,toolbar and 610 or 575,toolbar and 81 or 49,toolbar and 240 or 236,30)
        W.position(f.status,22,621,644,24)
        if not toolbar then W.resize(f.close,829,49,24,24) end
        W.resize(f.zoom,733,517,117,25)
        W.resize(f.teamToggle,plainImport and 721 or 612,517,plainImport and 129 or 117,25)
        local pitch=ballot and 114 or 145
        for i=1,4 do W.resize(actions[i],126+(i-1)*pitch,568,pitch-4,28) end
        W.resize(actions[5],ballot and 722 or 706,568,ballot and 128 or 144,28)
    end
    if toolbar then
        -- Transform the whole hit box once. Rounding the edges separately
        -- shifts a button under a stationary pointer when the panel scales.
        local function tool(b,x,width)
            if focus then W.resize(b,x,4,width,28)
            else W.resize(b,(x+52)/scale-160,34+4/scale,width/scale,28/scale) end
        end
        tool(f.jump,355,98)
        tool(actions[1],455,96)
        tool(actions[2],553,102)
        tool(actions[4],657,106)
        tool(f.teamToggle,765,120)
        tool(f.zoom,887,119)
        tool(actions[5],1008,136)
        tool(f.close,1149,28)
        W.position(f.close.txt,0,0,f.close.pw,f.close.ph)
    end
end
function A.refresh(mode)
    -- Only a clean search keystroke can reuse the bag snapshot. Staging rechecks the GUID.
    if f and (mode~="tradeSearch" or dirty or tab~="Trades") then f.tradeList=nil end
    dirty=false
    checkNote()
    if not f or not shell:IsShown() then return end
    checkReview()
    checkReminder()
    if f.recheckNotice and (not A.window or not A.sweep or A.sweep.recheck~=f.recheckNotice) then
        f.recheckNotice=nil
        W.text(f.status,"")
    end
    if f.rollNotice and (not A.active or not A.active.rolling or A.active.rollClock~=f.rollNotice) then
        f.rollNotice=nil
        W.text(f.status,"")
    end
    visible=10
    clockItem=nil
    if f.timedRound or f.queueNext.bound then
        f.timedRound=nil
        W.position(f.sub,22,84,820,25)
        W.position(f.timer,745,89,105,24)
    end
    f.timer:Hide()
    f.inspectorBound=false
    if f.heroItem then
        f.heroItem=nil
        W.position(f.title,22,47,550,34)
        W.position(f.sub,22,84,820,25)
    end
    f.lockedRules=nil
    unpackActions()
    A.teams.hide()
    f.zoom.bound,f.teamToggle.bound,f.jump.bound=false,false,false
    if f.importOptions then for _,b in ipairs(f.importOptions) do b:Hide() end end
    if f.importCard then f.importCard.bound=nil end
    if f.importTitles then f.importTitles.bound=nil end
    for _,b in ipairs(f.siteRows or {}) do b.bound=nil end
    f.zoom.oxAction=tab=="Plan" and "Plan/view" or nil
    f.teamToggle.oxAction=tab=="Plan" and "Plan/groups" or nil
    f.players.bound,f.syncDetails.bound,f.checkAddons.bound=false,false,false
    f.reviewWidth,f.reviewUpdating,f.syncDetails.oxAction=nil,nil,nil
    f.canCompare=false
    f.identity:Show() f.title:Show() f.sub:Show() f.badge:Show()
    f.detail:Hide()
    f.note:Hide()
    if f.rotateRecipients then f.rotateRecipients.bound=false end
    for _,b in ipairs(actions) do
        b.bound=false
        if b.home then W.resize(b,b.home[1],b.home[2],b.home[3],b.home[4]) end
    end
    f.sheet.bound=false
    if tab=="Loot" or tab=="ReplySheet" then sheetUnread=nil end
    paintRail()
    W.text(f.identity,ink(c.dim,A.demo and L["Practice"] or A.forever and L["Forever"] or L["TBC Anniversary"]).."    "..ink(c.dim,A.version))
    f.empty:Hide()
    f.mapVisible=false
    f.searching=nil
    f.inQueue=nil
    f.collect.bound=false
    if f.partnerOnly then f.partnerOnly.bound=false end
    f.queueJump.bound=false
    f.queueNext.bound,f.startNext.bound,f.clearNext.bound=false,false,false
    f.invite.bound=false
    f.rollSetup.bound=false
    f.abstain.bound=false
    f.voters.bound,f.voters.oxAction=false,nil
    f.councilList=nil
    f.total=nil
    f.listWidth=828
    f.pasteHint:Hide()
    f.savedLoot:Hide()
    W.position(f.savedLoot,22,517,570,25)
    cols={12}
    for _,t in ipairs(f.headings) do t:Hide() end
    if tab~="Import" and tab~="Response" and tab~="SkipList" and (tab~="History" or not format) then
        scroll:Hide()
        f.paper:Hide()
    end
    lines={}
    A.offset=A.offset or 0
    local plan=A.received or A.db.plan
    local page=tab=="Plan" and plan and plan.pages[math.min(A.page or 1,#plan.pages)]
    local scene=page and page.maps[math.min(A.step or 1,#page.maps)]
    local toolbar=scene and not page.roster
    if page and A.board and not page.roster then
        local groups=false
        for _,row in ipairs(page.rows) do if row.group and row.group~="" then groups=true break end end
        if not groups then A.board=false end
    end
    fitWindow(A.wide and toolbar and not A.board,toolbar)
    editor.oxDraft=tab=="Import" or tab=="SkipList" and "skips" or nil
    editor.oxResponse=tab=="Response" and noteRound and noteSerial or nil
    f.navBound,f.listX,f.listTop=nil,nil,nil
    A.tonight.hide()
    A.raidCheck.hide(tab)
    A.cooldowns.hide(tab)
    if f.profilePanel and tab~="Profiles" then f.profilePanel:Hide() end
    if f.profileAlert then f.profileAlert:Hide() f.profileHint:Hide() end
    f.checkingClaims=nil
    f.routeEditing=nil
    render[tab]()
    if f.options and not f.navBound then f.options:Hide() end
    if f.importCard and not f.importCard.bound then f.importCard:Hide() end
    if f.importTitles and not f.importTitles.bound then f.importTitles[1]:Hide() f.importTitles[2]:Hide() end
    for _,b in ipairs(f.siteRows or {}) do if not b.bound then b:Hide() end end
    f.bottomRule:SetShown(not f.focusMode and not f.navBound)
    if f.routeForm and not f.routeEditing and f.routeForm:IsShown() then
        f.routeForm.box:ClearFocus()
        f.routeForm:Hide()
        f.routeForm.draft=nil
    end
    if f.claimBar and not f.checkingClaims then f.claimBar:Hide() end
    if f.empty:IsShown() then W.position(f.empty,22,f.checkingClaims and 170 or 158,828,329) end
    if f.rotateRecipients and not f.rotateRecipients.bound then
        f.rotateRecipients:Hide()
        f.rotationHelp:Hide()
    end
    f.revealVote=nil
    if f.rollBar and (tab~="RollSetup" or not f.rollBar.bound) then f.rollBar:Hide() end
    if f.rollBar then f.rollBar.bound=nil end
    if not f.inspectorBound then A.hideInspector() end
    if f.candidateBar and not f.councilList then f.candidateBar:Hide() end
    if f.voterBar and tab~="Voters" then f.voterBar:Hide() end
    if not f.voters.bound then f.voters:Hide() end
    if not f.abstain.bound then f.abstain:Hide() end
    if not toolbar then f.phase:Hide() end
    A.planIndex.refresh(tab=="Plan")
    A.planStatus.refresh(f)
    A.players.refresh(f)
    A.whispers.refresh(f)
    if f.rollSetup.bound then
        W.position(f.title,22,47,287,34)
    else f.rollSetup:Hide() end
    f.hero:SetShown(f.heroItem~=nil)
    if f.heroItem then
        W.position(f.title,78,47,f.rollSetup.bound and 231 or 480,34)
        W.position(f.sub,78,f.sub.py,f.sub.pw-56,25)
    end
    if not f.jump.bound then f.jump:Hide() end
    if not f.collect.bound then f.collect:Hide() end
    if f.partnerOnly and not f.partnerOnly.bound then f.partnerOnly:Hide() end
    if not f.queueJump.bound then f.queueJump:Hide() end
    if not f.queueNext.bound then f.queueNext:Hide() end
    if not f.startNext.bound then f.startNext:Hide() end
    if not f.clearNext.bound then f.clearNext:Hide()
    else W.position(f.title,22,47,150,34) end
    if not f.zoom.bound then f.zoom:Hide() end
    if not f.teamToggle.bound then f.teamToggle:Hide() end
    if not f.mapVisible then A.map.frame:Hide() end
    planReply()
    local sheet=tab=="Loot" and A.sheets.current()
    if sheet then
        f.identity:Hide()
        W.resize(f.sheet,675,619,175,26)
        sheetButton(sheet)
    elseif not f.sheet.bound then f.sheet:Hide() end
    if not toolbar then packActions() end
    for _,b in ipairs(actions) do if not b.bound then b:Hide() end end
    local total=f.total or #lines
    A.offset=math.min(A.offset,math.max(0,total-visible))
    A.search.finish(f)
    if page and not A.board and (not A.wide or not scene) then f.splitOffset=A.offset end
    for i,b in ipairs(rows) do
        local r=i<=visible and lines[i+(f.total and 0 or A.offset)]
        if r and r.replyIndex then replyButtons(b,i,r)
        elseif b.answers then for _,button in ipairs(b.answers) do button:Hide() end end
        -- Separate hit targets. Viewing a copy must never open a vote or a trade.
        if r and r.copy then
            local d=r.copy
            if not b.view then b.view=W.button(f,516,163+(i-1)*34,54,30,"",nil,nil,12) end
            b.view.oxAction="Loot/preview/"..d.id
            local source=d.slot and L("Slot {1}",d.slot) or d.roll and L("Roll #{1}",d.roll) or L[d.source]
            W.bind(b.view,L["View"],r.view,r.preview and c.active or c.raised,L("Preview {1} · {2} without taking action.",source,d.title))
        elseif b.view then b.view:Hide() end
        if r and (r.restore or r.promote) then
            if not b.restore then b.restore=W.button(f,744,163+(i-1)*34,106,30,"",nil,nil,13) end
            b.restore.oxAction=r.restoreKey or "NextVote/promote/"..r.key
            W.bind(b.restore,r.promote and L["Move first"] or L["Queue once"],r.restore or r.promote,c.raised,r.restoreTip or r.promoteTip)
        elseif b.restore then b.restore:Hide() end
        if r and r.offer then
            if not b.offer then b.offer=W.button(f,676,163+(i-1)*34,166,30,"",nil,nil,13) end
            b.offer.oxAction=r.offerKey
            W.bind(b.offer,L["Add to trade"],r.offer,c.active,r.offerTip)
        elseif b.offer then b.offer:Hide() end
        b:SetShown(not not r)
        if r then
            local width=f.listWidth
            local compact=f.councilList or tab=="Voters"
            local top=(tab=="RollSetup" or f.checkingClaims) and 197 or compact and 185 or f.listTop or 161
            local height=(compact or tab=="Profiles") and 31 or 34
            W.position(b,f.listX or 22,top+(i-1)*height,width,height)
            W.position(b.bg,0,0,width,height)
            W.position(b.stripe,0,0,3,height-2)
            b.callback,b.interactive=r.fn,r.fn~=nil
            b.oxAction=r.fn and (tab.."/"..(r.key or (r.s.."/"..(r.item or "")))) or nil
            W.tooltip(b,r.tip,r.item)
            W.tint(b,r.color or (i%2==1 and c.panel or c.alt))
            b.stripe:SetShown(r.color~=nil and r.color~=c.base)
            if r.color then W.paint(b.stripe,r.color==c.forest and c.mint or c.amber) end
            for j,t in ipairs(b.cells) do
                local text=j==1 and r.s or r.v[j-1]
                if text and cols[j] then
                    W.position(t,cols[j],0,(cols[j+1] or width)-cols[j]-4,height)
                    W.text(t,text)
                    t:Show()
                else t:Hide() end
            end
        end
    end
    W.text(f.counter,total>visible and (A.offset+1).."–"..(A.offset+visible).." / "..total or "")
    f.up:SetShown(total>visible)
    f.down:SetShown(total>visible)
end

local function build()
    shell=CreateFrame("Frame","OXMRaidWindow",UIParent)
    shell:SetSize(W.width,W.height)
    shell:SetPoint("CENTER")
    A.settings.applyScale()
    shell:SetFrameStrata("DIALOG")
    shell:SetMovable(true)
    shell:SetClampedToScreen(true)
    shell:EnableMouse(true)
    shell:RegisterForDrag("LeftButton")
    shell:SetScript("OnDragStart",shell.StartMoving)
    shell:SetScript("OnDragStop",shell.StopMovingOrSizing)
    shell:EnableMouseWheel(true)
    local function step(d)
        if A.planIndex.visible() then return A.planIndex.scroll(d>0 and 1 or -1) end
        if A.players.visible() or A.planStatus.visible() or A.whispers.visible() then return end
        if A.confirmOpen() then return end
        local limit=math.max(0,(f.total or #lines)-visible)
        local target=math.min(limit,math.max(0,A.offset+d))
        if target==A.offset then return end
        if f.inQueue then queuePosition,queueFocus=nil,nil end
        A.offset=target
        A.refresh()
        return true
    end
    shell:SetScript("OnHide",function()
        sheetNote.close()
        if tab=="SwapVoter" then tab,f.swapVoter,A.offset=L["Voters"],nil,offsets.Voters or 0 end
        importPreview,f.skipReview,f.profileView,f.profileStale=nil,nil,nil,nil
        if f.profileCode then f.profileCode:ClearFocus() end
        A.planIndex.close() A.players.close() A.hideInspector() A.planStatus.close() A.whispers.close()
        A.lootCard.update()
    end)
    shell:SetScript("OnMouseWheel",function(_,d) return step(-3*d) end)
    table.insert(UISpecialFrames,"OXMRaidWindow")
    A.rail.create(shell,tabs,scale)
    f=CreateFrame("Frame",nil,shell)
    f.backdrop=W.rect(f,0,0,1182,732,c.charcoal)
    f.topRule=W.rect(f,22,120,828,1,c.line)
    f.bottomRule=W.rect(f,22,557,828,1,c.line)
    f.hero=CreateFrame("Frame",nil,f)
    W.position(f.hero,2,36,848,84)
    f.hero.wash=W.skin(f.hero,0,0,560,84,"fade-right",c.line,.1,1)
    f.hero.edge=W.rect(f.hero,20,16,46,46,c.line)
    W.rect(f.hero,21,17,44,44,"000000",1,1)
    f.hero.art=f.hero:CreateTexture(nil,"ARTWORK")
    W.position(f.hero.art,22,18,42,42)
    f.hero:Hide()
    f.close=W.iconButton(f,829,57,24,24,"x",14,function() shell:Hide() end)
    W.tooltip(f.close,L["Close oxm.gg"])
    f.title=W.label(f,22,55,550,34,22)
    f.sub=W.label(f,22,87,820,25,14)
    f.badge=W.label(f,575,57,236,30,14,"RIGHT","title")
    A.players.create(f,shell,scale,jumpPlayer)
    f.invite=W.button(f,431,49,135,30,"",nil,nil,13)
    f.rollSetup=W.button(f,315,49,108,30,"",nil,nil,13)
    f.queueNext=W.button(f,575,84,132,25,"",nil,nil,13)
    f.sheet=W.button(f,675,619,175,26,"",nil,nil,13)
    f.startNext=W.button(f,175,49,132,30,"",nil,nil,13)
    f.clearNext=W.button(f,315,49,97,30,"",nil,nil,13)
    f.abstain=W.button(f,594,568,124,28,"",nil,nil,14)
    f.voters=W.button(f,431,49,135,30,"",nil,nil,13)
    A.planStatus.create(f,shell,scale)
    f.timer=W.label(f,745,89,105,24,13,"RIGHT","data")
    f.counter=W.label(f,24,519,103,23,12,nil,"data")
    f.up=W.iconButton(f,125,520,25,22,"chevron-left",14,function() step(-visible) end)
    f.down=W.iconButton(f,149,520,25,22,"chevron-right",14,function() step(visible) end)
    W.tooltip(f.up,L["Previous page"])
    W.tooltip(f.down,L["Next page"])
    f.status=W.label(f,22,589,644,24,12)
    f.identity=W.label(f,675,621,175,24,12,"RIGHT","body")
    f.zoom=W.button(f,733,517,117,25,"")
    f.jump=W.button(f,470,49,94,28,"")
    f.fixLine=W.button(f,410,49,154,28,"")
    f.fixLine:Hide()
    f.phase=W.label(f,22,37,152,24,13)
    f.teamToggle=W.button(f,612,517,117,25,"")
    f.detail=W.label(f,179,517,240,25,12)
    f.collect=W.button(f,420,49,146,30,"")
    f.queueJump=W.button(f,449,517,160,25,"")
    f.note=W.label(f,36,150,800,346,15)
    f.note:SetWordWrap(true)
    f.headings={}
    for i=1,6 do f.headings[i]=W.label(f,0,0,100,24,12,nil,"title") end
    for i=1,11 do -- Profile comparison uses eleven short rows.
        local b=W.button(f,22,161+(i-1)*34,828,32,"",nil,"LEFT",14)
        b.stripe=W.rect(b,0,0,3,32,c.amber)
        b.cells={b.txt}
        for j=2,6 do b.cells[j]=W.label(b,0,0,100,32,14) end
        rows[i]=b
    end
    f.empty=CreateFrame("Frame",nil,f)
    W.position(f.empty,22,158,828,329)
    W.rect(f.empty,0,0,828,329,c.panel)
    f.empty.icon=W.glyph(f.empty,394,93,40)
    f.empty.title=W.label(f.empty,0,152,828,30,19,"CENTER")
    f.empty.note=W.label(f.empty,0,185,828,26,13,"CENTER")
    for i=1,12 do
        local x,y,w
        if i<=5 then x,y,w=126+(i-1)*145,568,i==5 and 144 or 141
        elseif i==12 then x,y,w=22,568,100
        elseif i==10 then x,y,w=184,517,120
        elseif i==11 then x,y,w=309,517,110
        else x,y,w=424+((i-6+1)%4)*107,517,103 end
        actions[i]=W.button(f,x,y,w,(i<=5 or i==12) and 28 or 25,"",nil,nil,i<=5 and 14 or 13)
        actions[i]:Hide()
        if i>5 then actions[i].home={x,y,w,(i==12) and 28 or 25} end
    end
    A.map.create(f)
    f.paper=W.rect(f,22,143,828,357,c.panel)
    f.pasteHint=W.label(f,43,161,740,22,13)
    f.savedLoot=W.label(f,22,517,570,25,13)
    W.text(f.pasteHint,ink(c.dim,L["Paste an OXM code here to preview assignments, loot or a roster."]))
    f.pasteHint:Hide()
    scroll=CreateFrame("ScrollFrame",nil,f)
    W.position(scroll,34,155,804,330)
    editor=CreateFrame("EditBox",nil,scroll)
    editor:SetMultiLine(true)
    editor:SetFontObject(ChatFontNormal)
    W.typeface(editor,13,"data")
    editor:SetWidth(786)
    editor:SetTextInsets(10,8,7,7)
    editor:SetAutoFocus(false)
    editor:SetMaxLetters(1050000)
    editor:SetScript("OnTextChanged",function(box)
        clearImportError()
        importHint(box)
    end)
    editor:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    W.editorScroll(scroll,editor,804,330)
    confirm=CreateFrame("Frame",nil,shell)
    confirm:SetFrameLevel(f:GetFrameLevel()+20)
    confirm.oxLayer=30
    if confirm.SetScale then confirm:SetScale(scale) end
    W.position(confirm,0,0,1032,612)
    confirm:EnableMouse(true)
    confirm.scrim=W.rect(confirm,0,0,1032,612,"060504",.78,-8)
    confirm.card=W.card(confirm,246,178,540,214,c.panel,true)
    confirm.context=W.label(confirm,268,227,496,24,14)
    confirm.ballot=W.label(confirm,268,252,364,28,14)
    confirm.voters=W.button(confirm,640,252,124,28,"",nil,nil,13)
    W.bind(confirm.voters,L["View voters"],A.settings.openVoters,c.raised,L["Closes this review. Return to Loot and choose Award to review again."])
    confirm.reason=W.label(confirm,268,253,496,26,15)
    confirm.hint=W.label(confirm,268,331,496,34,14)
    confirm.hint:SetWordWrap(true)
    confirm.choices={}
    for i=1,4 do confirm.choices[i]=W.button(confirm,268+(i-1)*125,287,121,36,"",nil,nil,14) end
    confirm.reserveLabel=W.label(confirm,268,200,496,24,14)
    confirm.allocations={}
    for i=1,2 do confirm.allocations[i]=W.button(confirm,268+(i-1)*250,230,246,32,"",nil,nil,14) end
    confirm.text=W.label(confirm,268,194,496,88,16)
    confirm.text:SetWordWrap(true)
    confirm.back=W.button(confirm,268,297,235,36,L["Back"],function() answer=nil confirm:Hide() end)
    confirm.accept=W.button(confirm,515,297,249,36,L["Confirm"],function()
        if not checkReview(true) then return end
        local accept=answer
        answer=nil
        confirm:Hide()
        if accept then run(accept) end
    end)
    confirm.submit=confirm.accept.callback
    confirm:SetScript("OnHide",function() confirm.review,confirm.delivery,confirm.restart,answer=nil,nil,nil,nil end)
    confirm.discard=W.button(confirm,268,365,496,31,L["Cancel this award"])
    confirm:Hide()
    A.planIndex.create(shell,scale,f)
end
function A.readNote(text)
    local plan=A.received or A.db.plan
    detailPage=plan and plan.pages[A.page or 1]
    detail=text
    A.show("Note")
end
local viewedChanges
function A.showChanges()
    viewedChanges=A.planIndex.last
    offsets.Changes=0
    if tab=="Changes" then A.offset=0 end
    A.show("Changes")
end
render.Changes=function()
    action(1,L["Back to plan"],function() A.show("Plan") end,"chevron-left")
    if not viewedChanges or viewedChanges~=A.planIndex.last then
        viewedChanges=nil
        header(L["Plan changes"],L["Your previous comparison is out of date."])
        if A.planIndex.last then action(2,L["Refresh list"],A.showChanges,"refresh-cw",c.active) end
        return
    end
    changeRows(viewedChanges,false)
end
render.Tonight=function() A.tonight.draw(f,ui) end
render.RaidCheck=function() A.raidCheck.draw(f,ui) end
render.Cooldowns=function() A.cooldowns.draw(f,ui) end
render.Note=function()
    local plan=A.received or A.db.plan
    if not plan or detailPage~=plan.pages[A.page or 1] then detail,detailPage=nil,nil end
    header(L["Assignment detail"],detail and L["Change it on oxm.gg"] or L["Plan updated"])
    W.text(f.note,detail or ink(c.amber,L["This plan changed. Return to Plan to check your current assignment."]))
    f.note:Show()
    action(1,L["Back to plan"],function() A.show("Plan") end,"chevron-left")
end
render.Response=function()
    local r=A.active
    local scope=not sameNote(r)
    header(scope and L["My response note"] or (L["My note"].."   /   "..itemTitle(r)),scope and L["Round ended. Return to loot."] or
        L[r.private and "Only the master looter sees this note." or "Visible to everyone in this round."].." "..L["Switch tabs to save a draft. Send an empty note to clear it."])
    showEditor()
    importHint(editor)
    local function leave()
        noteRound,noteDraft,noteInitial=nil,nil,nil
        A.show("Loot")
    end
    if scope then
        action(1,L["Back to loot"],leave,"chevron-left")
        return
    end
    local id=r.id
    noteRound.bound,noteRound.title,noteRound.quality=id,r.title,r.quality
    action(1,L["Send note"],function()
        if not sameNote(A.active) or A.active.id~=id then A.refresh() return end
        local msg=editor:GetText()
        if #msg>96 then A.notice(L["Shorten the note to 96 bytes or less."]) return end
        if A.respond("note",msg) then leave() end
    end,"send",c.primary)
    action(2,L["Discard draft"],leave,"x")
end
local liveDraft
function A.swapPracticeView(enter)
    councilRound,councilOrder=nil,nil
    if tab=="Import" or tab=="SkipList" or tab=="Profiles" or tab=="SwapVoter" then A.show("Loot") end
    if f then
        if f.profileCode then
            if enter then f.liveProfile=f.profileCode:GetText() end
            f.profileCode:SetText(enter and "" or f.liveProfile or "")
            if not enter then f.liveProfile=nil end
        end
        if enter then f.liveSkip=f.skipDraft f.skipDraft=nil
        else f.skipDraft=f.liveSkip f.liveSkip=nil end
    end
    if enter then
        liveDraft,importDraft=importDraft,nil
        if f then f.liveCursor,f.draftCursor=f.draftCursor,nil end
    else
        importDraft,liveDraft=liveDraft,nil
        if f then f.draftCursor,f.liveCursor=f.liveCursor,nil end
    end
    importPreview=nil
end
function A.hasImportDraft()
    return (tab=="Import" and editor:GetText() or importDraft or "")~=""
end
function A.hasSkipDraft()
    if tab=="SkipList" then return editor:GetText()~="" end
    return f and f.skipDraft~=nil
end
function A.importMode()
    if importPreview and importPreview.inspect=="picks" then return "picks" end
    if importPreview and importPreview.inspect then return "changes" end
    if importPreview and importPreview.scope then return "batch" end
    if importPreview and importPreview.ask then return "format" end
    if importPreview then return importPreview.inbox and "inbox" or importPreview.council and "council" or "review" end
    return "paste"
end
function A.planPosition(page,step,keep)
    A.page,A.step=page,step
    if keep then return end
    offsets.Plan=0
    if f then f.splitOffset=0 end
    if tab=="Plan" then A.offset=0 end
    A.teams.page=1
end
function A.followEncounter(name)
    if not name or (shell and shell:IsShown() and (tab=="Plan" or tab=="Note" or tab=="Changes")) then return end
    local plan=A.received or A.db.plan
    for i,p in ipairs(plan and plan.pages or {}) do
        if p.title==name and i~=A.page then A.planPosition(i,1) return end
    end
end
function A.offerLoot()
    if A.selectedRoll and not A.rolls[A.selectedRoll] then A.selectedRoll=nil end
    if A.lootCard.offer() then return true end
    local shown=f and shell:IsShown()
    if shown and tab=="Loot" and not confirm:IsShown() then A.refresh() return true end
    if shown or (InCombatLockdown and InCombatLockdown()) then
        if not unread and (not shown or tab~="Import" and tab~="Response" and tab~="SkipList" and not f.progress) then
            A.notice(lootNotice)
        end
        unread=true
        if shown then
            paintRail()
        end
        return
    end
    A.show("Loot")
    return true
end
function A.show(key,settingsPage)
    if not f then build() end
    A.planIndex.close()
    A.planStatus.close()
    A.players.close()
    A.whispers.close()
    if cache and cache~=A.db.loot then A.invalidateItems() end
    -- Opened without a page: a drop that needs you comes first, else go on
    -- where you left off.
    if not key and not shell:IsShown() and (unread or sheetUnread or A.lootCard.waiting()>0) then key=L["Loot"] end
    key=key or tab
    if key=="Settings" and (key~=tab or settingsPage~=nil) then A.settings.openPage(f,settingsPage) end
    if key==tab and shell:IsShown() and not confirm:IsShown() then
        if f.focusMode and A.rail.open then A.rail.open=false A.rail.layout(true,true) end
        if key=="Loot" then unread=nil end
        A.refresh()
        return
    end
    if key~=tab then
        if tab=="Priorities" and itemReturn then A.offset,itemReturn=itemReturn,nil end
        if tab=="Priorities" and A.settings.filterLookup then
            A.settings.filterLookup,itemFocus=nil,nil
        end
        if tab=="Voters" then f.voterOrder=nil end
        if tab=="SwapVoter" then f.swapVoter=nil end
        if tab=="Profiles" then
            f.profileCode:ClearFocus()
            f.profileView,f.profileStale=nil,nil
        end
        if tab=="SkipList" then
            local text=editor:GetText()
            f.skipDraft=text~="" and {text=text,cursor=editor.GetCursorPosition and editor:GetCursorPosition()} or nil
            f.skipReview=nil
        end
        if tab=="History" and key~="Decision" and key~="RollResults" then f.historyReview,f.award=nil,nil end
        if tab=="Totals" or tab=="SharedTotals" then f.totals=nil end
        if tab=="RollSetup" then f.rollDraft=nil end
        if (tab=="NextVote" and key~="ReplyReview") or (tab=="ReplyReview" and key~="NextVote") then
            f.nextRound,f.nextSweep,f.nextBags=nil,nil,nil
        end
        if tab=="ReplyReview" then f.replyReview=nil end
        if tab=="ReplySheet" then sheetNote.close() end
        if tab=="Handoffs" then f.handoff=nil end
        if tab=="RollResults" then f.rollReview=nil end
        if tab=="Decision" then f.decision=nil end
        if tab=="Hold" then holdList=nil end
        if tab=="Copies" then f.comparison=nil end
        if tab=="Bags" then bagReview=nil end
        if tab=="Note" then detail,detailPage=nil,nil end
        if tab=="Changes" then viewedChanges=nil end
        if tab=="Import" then
            clearImportError()
            importDraft,importPreview=editor:GetText(),nil
            f.draftCursor=importDraft~="" and editor.GetCursorPosition and editor:GetCursorPosition()
        end
        if tab=="Response" and sameNote(A.active) then
            local text=editor:GetText()
            noteDraft=text~=noteInitial and text or nil
            noteRound.cursor=noteDraft and editor.GetCursorPosition and editor:GetCursorPosition()
        end
        offsets[tab]=A.offset
        raidView=key=="History" and settingsPage=="raidAwards" or nil
        editor:ClearFocus()
        editor:SetText(key=="Import" and importDraft or key=="SkipList" and f.skipDraft and f.skipDraft.text or "")
        A.offset=offsets[key] or 0
        format,review=nil,nil
    end
    tab=key or tab
    if tab=="Loot" then unread=nil end
    f.rollNotice=nil
    f.reminderNotice=nil
    f.sheetReminder=nil
    f.progress=nil
    W.text(f.status,"")
    answer=nil
    confirm:Hide()
    shell:Show()
    A.refresh()
    if tab=="SkipList" and not f.skipReview then
        editor:SetFocus()
        if f.skipDraft and f.skipDraft.cursor and editor.SetCursorPosition then editor:SetCursorPosition(f.skipDraft.cursor) end
    elseif tab=="Import" and not importPreview then
        editor:SetFocus()
        if f.draftCursor and editor.SetCursorPosition then editor:SetCursorPosition(f.draftCursor) end
        f.draftCursor=nil
    end
end
