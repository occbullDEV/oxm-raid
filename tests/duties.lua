local function checkDuties()
    -- edges.lua leaves the client-specific showcase plan loaded.
    local build=A.duties.build
    local sample=build(A.db.plan)
    assert(sample[1].row==1 and sample[1].label:find("First interrupt",1,true))
    assert(sample[#sample-1].search:find("pull",1,true) and sample[#sample-1].step==1)
    assert(sample[#sample].search:find("spread",1,true) and sample[#sample].step==2)

    local me=A.forever and "Mira-Vale" or "Mira"
    local other=A.forever and "Mira Stone" or "Mira-East"
    local plan={pages={
        {title="Boss [A]",rows={
            {name=other,label="Wrong player",note=A.me},
            {name=me,label="Interrupt",group="West",note="After 50%"},
            {name=me,label="Interrupt",group="West",note="Backup"},
        },maps={{title="Pull",points={{name=me}}}}},
        {title="Second",rows={},maps={
            {title="Hold",points={{name=other},{name="",label=A.me}}},
            {title="Move",points={{name=me,group="Front"},{name=me,marker="Moon"},{name=other,marker="Star"}}},
            {title="Move",points={{name=me}}},
        }},
    }}
    local original,sent=A.json.encode(plan),#out
    local list=build(plan)
    assert(#list==5 and list[1].kind=="row" and list[1].row==2 and list[2].row==3)
    assert(list[1].step==1 and list[1].label=="West / Interrupt" and list[1].note=="After 50%")
    for _,text in ipairs({"boss [a]","west","interrupt","after 50%"}) do assert(list[1].search:find(text,1,true)) end
    assert(list[3].kind=="map" and list[3].page==1 and list[3].markers==1)
    assert(list[4].page==2 and list[4].step==2 and list[4].markers==2 and list[4].label=="Move")
    assert(list[4].search:find("front",1,true) and list[4].search:find("moon",1,true) and not list[4].search:find("star",1,true))
    assert(list[5].step==3 and list[5].markers==1)
    assert(original==A.json.encode(plan) and sent==#out)
    plan.pages[2].rows={{name=me,label="Move",note=""},{name=me,label="Move",note="",slot=1}}
    local folded=build(plan)
    assert(#folded==6 and folded[4].row==2 and folded[5].kind=="map")
    plan.pages[2].rows={}
    plan.pages[2].maps[2].points={}
    assert(#build(plan)==4 and #build(nil)==0)

    local _,copied=A.readRosterText(other.."\n"..me,"Names")
    local names=build(copied)
    assert(#names==1 and names[1].kind=="roster" and names[1].row==2 and names[1].label=="List 1 #2")
    local roster=A.fromRoster({version=1,type="roster",expansion=A.forever and "CLASSIC_PLUS" or "TBC",
        raidSize=10,entries={{position=12,name=me,spec="Protection"}}})
    local bench=build(roster)
    assert(#bench==1 and bench[1].kind=="roster" and bench[1].row==13 and bench[1].note=="Protection")
    assert(bench[1].label:find("Bench 1",1,true))
end
checkDuties()

local function checkCoverage()
    local coverage,build=A.duties.coverage,A.duties.build
    local connected=UnitIsConnected
    UnitIsConnected=function(unit) return index(unit)==1 end
    A.roster()
    local me=A.forever and "Mira-Vale" or "Mira-Home"
    local second=A.forever and "Mira Stone" or "Kato"
    local third=A.forever and "Kato Dawn" or "Moon-West"
    local away=A.forever and "Luna Sky" or "Luna-East"
    local plan={pages={
        {title="Lineup",roster=true,rows={{name=A.me},{name="Bench"},{name="",slot=1}},maps={}},
        {title="Names",compact=true,rows={{name=third},{name="Reserve"}},maps={}},
        {title="Pull",rows={
            {name="",label="Briefing",note=third},
            {name="",label="Tank",slot=1},{name="",group="West",slot=2},
            {name=me,label="Interrupt",slot=1},
            {name=second,label="Move",note="Left"}, -- projected from the pin
            {name=second,label="Move",note="Left",slot=2}, -- a separate written seat
            {name=away,label="Backup"},
        },maps={{title="Move",points={
            {name=second,label="Left"},{name=second,marker="Moon"},
            {name=away:lower(),marker="Skull"},{name="",label=third},
        }}}},
        {title="Pull",rows={},maps={{title="Spread",points={{name=second},{name=A.me}}}}},
    }}
    local original,sent=A.json.encode(plan),#out
    local report=coverage(plan)
    assert(report.group==3 and report.assigned==2 and report.offline==1)
    assert(report.missing==1 and report.unnamed==2 and #report.players==4)
    local people={}
    for _,p in ipairs(report.players) do people[A.key(p.name)]=p end
    local own,other,idle,missing=people[A.key(A.me)],people[A.key(second)],people[A.key(third)],people[A.key(away)]
    assert(own.inGroup and not own.offline and own.rows==1 and own.markers==1 and own.pages==2)
    assert(other.inGroup and other.offline and other.rows==1 and other.markers==3 and other.pages==2)
    assert(idle.inGroup and idle.offline and idle.rows==0 and idle.markers==0 and idle.pages==0)
    assert(not missing.inGroup and not missing.ambiguous and not missing.offline and missing.pages==1)
    assert(missing.rows==1 and missing.markers==1 and #build(plan,idle)==0)
    local mine=build(plan,own)
    assert(#mine==2 and mine[1].row==4 and mine[2].page==4 and build(plan)[1].kind=="roster")
    local detail=build(plan,other)
    assert(#detail==3 and detail[1].page==3 and detail[1].row==6)
    assert(detail[2].markers==2 and detail[2].search:find("moon",1,true) and not detail[2].search:find("skull",1,true))
    assert(detail[3].page==4 and detail[3].markers==1)
    local outside=build(plan,missing)
    assert(#outside==2 and outside[1].row==7 and outside[2].markers==1)
    assert(A.json.encode(plan)==original and #out==sent)

    -- Same plan, different group. Reusing the raid slot must not transfer its duties.
    local previous=names[2]
    names[2]={"Luna",A.forever and "Sky" or "East"}
    UnitIsConnected=connected
    A.roster()
    report=coverage(plan)
    assert(report.assigned==2 and report.missing==1 and report.offline==0)
    for _,p in ipairs(report.players) do
        if not p.inGroup then assert(p.name==second and p.markers==3) end
    end
    names[2]=previous
    A.roster()

    if not A.forever then
        -- The local member and the unresolved short name both display as Mira.
        names[4]={"Mira","East"}
        A.roster()
        local twins={pages={{title="Split",rows={
            {name="Mira",label="Unknown"},{name="Mira-Home",label="Local"},{name="Mira-East",label="Remote"},
        },maps={{title="Drop",points={{name="Mira"},{name="Mira-East"},{name="Mira-East"}}}}}}}
        report=coverage(twins)
        assert(#report.players==5 and report.missing==1 and report.assigned==2)
        assert(A.duties.mine("Mira-Home") and not A.duties.mine("Mira") and not A.duties.mine("Mira-East"))
        local personal=build(twins)
        assert(#personal==1 and personal[1].row==2)
        local seen={}
        for _,p in ipairs(report.players) do
            assert(p.key and not seen[p.key])
            seen[p.key]=true
            local entries=build(twins,p)
            if not p.inGroup then
                assert(p.ambiguous and #entries==2 and entries[1].row==1 and entries[2].markers==1)
            elseif p.name=="Mira" then
                assert(not p.ambiguous and #entries==1 and entries[1].row==2)
            elseif p.name=="Mira-East" then
                assert(#entries==2 and entries[1].row==3 and entries[2].markers==2)
            else assert(#entries==0) end
        end
        names[4]=nil
        A.roster()
        report=coverage(twins)
        assert(report.assigned==1 and report.missing==1 and #report.players==4)
        assert(A.duties.mine("Mira") and #build(twins)==3)
    end

    local full={title="Raid",rows={},maps={{title="Stack",points={{name=A.me}}}}}
    for i=4,40 do
        local name=string.format("Zed%02d",44-i)
        names[i]={name,A.forever and "Vale" or ""}
        full.rows[#full.rows+1]={name=A.forever and name.." Vale" or name,slot=i}
    end
    A.roster()
    report=coverage({pages={full}})
    assert(report.group==40 and #report.players==40 and report.assigned==38 and report.missing==0)
    for _,p in ipairs(report.players) do
        if p.name==A.me then assert(p.rows==0 and p.markers==1 and p.pages==1) end
    end
    for i=2,40 do assert(A.key(report.players[i-1].name)<A.key(report.players[i].name)) end
    for i=4,40 do names[i]=nil end
    A.roster()
end
checkCoverage()
