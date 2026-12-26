local _,A=...
local N=A.N
local L=A.L
local UnitIsConnected=A.safe.UnitIsConnected
local W=A.W
local c=W.c
local Status={}
A.planStatus=Status
local box,shared,audit

-- Receipt counts include the sender. Review is an explicit action for
-- everyone else, including members who have since gone offline.
function A.planReviewCounts()
    local reviewed,eligible=0,0
    local replies=A.shared and A.shared.reviewed
    for n in pairs(A.units) do
        if n~=A.me then
            eligible=eligible+1
            if replies and replies[n] then reviewed=reviewed+1 end
        end
    end
    return reviewed,eligible
end

function Status.auditing() return audit end
function Status.visible() return audit or shared~=nil end
function Status.close()
    if not Status.visible() then return end
    shared,audit=nil,nil
    box:Hide()
end

local function retry()
    if audit then A.startAudit() else A.checkPlan(shared) end
    Status.paint()
end

local function reportText(r,leader,host,status)
    local plan,rules
    if r.rev>0 and r.pct<100 then plan=W.ink(c.amber,L("Plan {1}%",r.pct))
    elseif not leader then plan=L["Plan unknown"]
    elseif leader.rev~=r.rev then plan=W.ink(c.amber,r.rev==0 and L["No plan"] or L["Plan differs"])
    elseif r.rev==0 then plan=L["No raid plan"]
    else plan=W.ink(c.mint,L["Plan synced"]) end
    if status then rules=W.ink(c.amber,status)
    elseif r==host then rules=L["Raid rules"]
    elseif not host or host.rules==0 then rules=L["Rules unknown"]
    elseif r.rules==0 then rules=L["Rules unseen"]
    elseif r.rules~=host.rules then rules=W.ink(c.amber,L["Rules differ"])
    else rules=W.ink(c.mint,L["Rules match"]) end
    return plan.."    /    "..rules
end
local function share()
    A.shareAuditRules()
    Status.paint()
end
local function paintAudit()
    local key,delay=A.auditState()
    local t=A.audit
    if not key or not t then Status.close() return end
    local reports,count=t.reports,0
    local waiting=t.sent and next(t.pending) and GetTime()<t.expires
    for i,n in ipairs(box.roster) do
        local row,r=box.rows[i],reports[n]
        local status=t.sent and t.pending[n] and (waiting and L["Checking rules"] or L["Not checked"])
        if r then
            if not t.sent or not status and r.rules==reports[A.me].rules then count=count+1 end
            W.text(row.state,W.ink(r.version==A.version and c.mint or c.amber,r.version))
            W.text(row.detail,reportText(r,reports[A.leader],reports[A.controller],status))
        else
            W.text(row.state,"")
            local offline=_G.UnitIsConnected and not UnitIsConnected(A.units[n])
            W.text(row.detail,W.ink(offline and c.dim or c.amber,offline and L["Offline"] or status or t.changed and L["Out of date"] or delay>0 and L["Waiting"] or L["No reply"]))
        end
    end
    local all=count==#box.roster
    W.text(box.count,W.ink(all and c.mint or c.amber,L(t.sent and "{1} / {2} match" or "{1} / {2} reported",count,#box.roster)))
    local hint=L["Older builds may not reply. Check again after sharing a plan."]
    if t.changed then hint=L["Local settings or plan changed. Check again for fresh reports."]
    elseif waiting then hint=L["Waiting for players with missing or different voting rules."]
    elseif t.sent and all then hint=L["Everyone reported the same voting rules. Pickup filters stay local."]
    elseif t.sent then hint=L["Check again for fresh reports. Older builds may not confirm changes."] end
    W.bind(box.check,delay>0 and L("Check again in {1}s",delay) or L["Check again"],delay==0 and retry or nil,delay==0 and c.active or c.panel)
    local host=A.liveHost() and not A.councilReview and not A.loadingCouncil
    if host and (A.active or A.pending) then
        hint=L["Finish the current loot decision to share voting rules."]
        W.bind(box.share,L["Share voting rules"],nil,c.panel,hint)
    elseif host then
        local collecting=not t.changed and not all and delay>0
        local label=waiting and L["Checking rules"] or all and L["Rules matched"] or L["Check needed"]
        local enabled=not t.sent and not collecting
        W.bind(box.share,t.sent and label or collecting and L["Collecting reports"] or L["Share voting rules"],enabled and share or nil,enabled and c.raised or c.panel,
            L["Share voting rules and named voters. Only missing or differing clients need to confirm."])
    else box.share:Hide() end
    W.text(box.hint,W.ink(c.dim,hint))
end

-- Keep the rows in name order. Receipts and connection changes only update
-- their right-hand labels. Never rebuild a map to animate packet progress.
function Status.paint()
    if audit then paintAudit() return end
    if not shared then return end
    local action,ready=A.planCheckState(shared)
    if not action then Status.close() return end
    local roster=box.roster
    local count=0
    for n in pairs(A.units) do count=count+1 end
    if count~=#roster then Status.close() return end
    local synced=0
    for i,n in ipairs(roster) do
        local unit=A.units[n]
        if not unit or A.unitName(unit)~=n then Status.close() return end
        local got=A.acks[n]
        if got then synced=synced+1 end
        local offline=_G.UnitIsConnected and not UnitIsConnected(unit)
        local state=n==A.me and L["Leader"] or got and L["Synced"] or offline and L["Offline"] or L["Waiting"]
        local row=box.rows[i]
        W.text(row.state,W.ink(got and c.mint or offline and c.dim or c.amber,state))
        local reviewed=shared.reviewed and shared.reviewed[n]
        W.text(row.detail,n==A.me and "" or reviewed and W.ink(c.mint,L["Reviewed"])
            or got and W.ink(c.quiet,L["No review yet"]) or "")
    end
    local reviewed,eligible=A.planReviewCounts()
    W.text(box.reviewed,W.ink(reviewed==eligible and c.mint or c.amber,L("{1} / {2} reviewed",reviewed,eligible)))
    W.text(box.count,W.ink(synced==count and c.mint or c.amber,L("{1} / {2} synced",synced,count)))
    W.bind(box.check,L[action],ready and retry or nil,ready and c.active or c.panel)
end

local function create(shell,scale)
    box=CreateFrame("Frame",nil,shell)
    box:SetFrameLevel(shell:GetFrameLevel()+22)
    box.oxLayer,box.oxDialog=30,"Plan sync"
    if box.SetScale then box:SetScale(scale) end
    W.position(box,0,0,1032,612)
    box:EnableMouse(true)
    W.rect(box,0,0,1032,612,"05070a",.78)
    box.panel=W.rect(box,0,0,1,1,c.base)
    box.rule=W.rect(box,0,0,1,1,c.amber)
    box.heading=W.label(box,0,0,190,32,20)
    box.reviewed=W.label(box,0,0,155,32,15,"RIGHT","title")
    box.count=W.label(box,0,0,145,32,15,"RIGHT","title")
    box.desc=W.label(box,0,0,500,24,14)
    box.hint=W.label(box,0,0,500,24,14)
    box.back=W.button(box,0,0,91,32,L["Back"],Status.close)
    box.check=W.button(box,0,0,212,32,"")
    box.share=W.button(box,0,0,170,32,"")
    box.rows={}
end

local function poll(roster)
    if not Status.visible() or box.roster~=roster then return end
    Status.paint()
    if Status.visible() then C_Timer.After(1,function() poll(roster) end) end
end

local function open(shell,scale,check)
    if Status.visible() or (not check and not A.planCheckState(A.shared)) then return end
    if check then
        A.startAudit()
        if not A.audit or not A.canAudit() then A.notice(L["Wait for the group to settle, then check again."]) return end
    end
    local roster={}
    for n in pairs(A.units) do roster[#roster+1]=n end
    if #roster==0 or #roster>40 then return end
    table.sort(roster)
    if not box then create(shell,scale) end
    shared,audit,box.roster=A.shared,check,roster
    box.oxDialog=check and N"Addon check" or N"Plan sync"
    W.text(box.heading,W.icon("radio",18).."   "..L[box.oxDialog])
    W.text(box.desc,check and L["Compare addon versions, the leader's shared plan and the master looter's voting rules."]
        or L["Sync is automatic. Players confirm their own review of this plan."])
    if not check then W.text(box.hint,W.ink(c.dim,L["Review totals exclude you. Older addons only report that the plan arrived."])) end
    local columns=math.ceil(#roster/10)
    local height=math.ceil(#roster/columns)
    local strideY=check and 44 or 39
    local w=math.max(check and 656 or 576,columns*(check and 246 or 233)+32)
    local h=height*strideY+168
    local x,y=math.floor((1032-w)/2),math.floor((612-h)/2)
    W.position(box.panel,x,y,w,h)
    W.position(box.rule,x,y,w,2)
    W.position(box.heading,x+20,y+14,190,32)
    W.position(box.reviewed,x+w-335,y+14,155,32)
    box.reviewed:SetShown(not check)
    W.position(box.count,x+w-165,y+14,145,32)
    W.position(box.desc,x+20,y+46,w-40,24)
    W.position(box.hint,x+20,y+h-83,w-40,24)
    W.resize(box.back,x+w-111,y+h-48,91,32)
    W.resize(box.check,x+20,y+h-48,212,32)
    W.resize(box.share,x+240,y+h-48,170,32)
    box.share:Hide()
    local stride=math.floor((w-32)/columns)
    for i,n in ipairs(roster) do
        local row=box.rows[i]
        if not row then
            row={bg=W.rect(box,0,0,1,1,i%2==1 and c.alt or c.panel),
                name=W.label(box,0,0,1,1,14),state=W.label(box,0,0,1,1,13,"RIGHT","title")}
            box.rows[i]=row
        end
        local left,top=x+20+math.floor((i-1)/height)*stride,y+78+(i-1)%height*strideY
        W.position(row.bg,left,top,stride-8,strideY-3)
        W.position(row.name,left+9,top,stride-86,check and 22 or 19)
        W.position(row.state,left+stride-78,top,61,check and 22 or 19)
        row.detail=row.detail or W.label(box,0,0,1,1,13)
        W.position(row.detail,left+9,top+(check and 20 or 18),stride-26,check and 20 or 18)
        row.detail:Show()
        W.text(row.name,W.person(n,n==A.me))
        row.bg:Show() row.name:Show() row.state:Show()
    end
    for i=#roster+1,#box.rows do
        local row=box.rows[i]
        row.bg:Hide() row.name:Hide() row.state:Hide()
        if row.detail then row.detail:Hide() end
    end
    box:Show()
    poll(roster)
end

function Status.create(f,shell,scale)
    f.syncDetails=W.button(f,0,0,100,26,"",nil,nil,13)
    f.syncDetails.pick=function() open(shell,scale) end
    f.syncCount=W.label(f,0,0,100,26,13,"RIGHT","title")
    f.checkAddons=W.button(f,0,0,120,28,"",nil,nil,13)
    f.checkAddons.pick=function() open(shell,scale,true) end
end
function Status.bindAudit(f)
    if not A.canAudit() then return end
    local b=f.badge
    b:Hide()
    W.position(f.syncCount,b.px,b.py,b.pw-122,b.ph)
    W.text(f.syncCount,b.current)
    f.syncCount:Show()
    W.resize(f.checkAddons,b.px+b.pw-113,b.py,113,b.ph)
    W.bind(f.checkAddons,L["Check addons"],f.checkAddons.pick,c.raised,L["Ask the group for addon versions, plan progress and council rule checks."])
end
function Status.bind(f,ack,total)
    if not A.shared or not A.acks or A.me~=A.leader or A.demo then return end
    local b=f.badge
    b:Hide()
    W.position(f.syncCount,b.px,b.py,b.pw-106,b.ph)
    W.text(f.syncCount,W.ink(ack==total and c.mint or c.amber,L("{1} / {2} synced",ack,total)))
    f.syncCount:Show()
    W.resize(f.syncDetails,b.px+b.pw-100,b.py,100,b.ph)
    W.bind(f.syncDetails,L["Sync details"],f.syncDetails.pick,c.raised,L["See who received the plan and check missing players."])
end
function Status.refresh(f)
    if not f.syncDetails.bound then f.syncDetails:Hide() end
    if not f.checkAddons.bound then f.checkAddons:Hide() end
    if not f.syncDetails.bound and not f.checkAddons.bound then f.syncCount:Hide() end
    if audit and not f.checkAddons.bound or not audit and not f.syncDetails.bound then Status.close()
    else Status.paint() end
end
