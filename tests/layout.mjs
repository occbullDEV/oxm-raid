// Standalone geometry and label tests. Uses the same Lua frame recorder as the
// practice room so positions are inspected after actual widget binding.
import {Lua} from 'wasmoon-lua5.1'
import {readFileSync as file} from 'node:fs'
import {strict as assert} from 'node:assert'
const read=f=>file(f,'utf8')
const scripts=read('OXMRaid/OXMRaid.toc').split(/\r?\n/).filter(f=>f.endsWith('.lua'))
for (const version of [16001,20506]) {
  const vm=await Lua.create()
  try {
    const run=s=>vm.doString(s)
    await run('A={} who=1 version='+version+'\n'+read('tests/wow.lua')+'\n'+read('lab/bridge.lua'))
    for(const f of scripts) {
      vm.ctx.src=read('OXMRaid/'+f.replaceAll('\\','/'))
      await run('assert(loadstring(src,"@'+f.replaceAll('\\','/')+'"))("OXMRaid",A)')
    }
    vm.ctx.sample=read(version===16001?'tests/CLASSIC_PLUS.txt':'tests/TBC.txt').trim()
    const result=JSON.parse(await run(`
      boot()
      local M=A.map
      local function near(x,y) return math.abs(x-y)<1e-6 end
      local function bounded(t,w,h)
          assert(t.x>=-1e-6 and t.x+t.w<=w+1e-6,"horizontal overflow")
          assert(t.y>=34-1e-6 and t.y+t.h<=h+1e-6,"vertical overflow")
      end
      local function overlap(a,b)
          return a.x<b.x+b.w and b.x<a.x+a.w and a.y<b.y+b.h and b.y<a.y+a.h
      end
      local function inspect(map,wide)
          M.draw(map,wide)
          local w,h=M.frame.pw,M.frame.ph
          local markers,labels={},{}
          for i=1,#map.points do
              local pin=M.pins[i]
              assert(pin:IsShown())
              if pin.gap>0 then
                  local r=pin.gap-2
                  local marker={x=pin.cx-r,y=pin.cy-r,w=2*r,h=2*r}
                  bounded(marker,w,h)
                  markers[#markers+1]=marker
              end
              if pin.mine then assert(pin.txt:IsShown() and pin.txt:GetText():find("YOU")) end
              assert(pin.plate:IsShown()==pin.txt:IsShown())
              if pin.plate:IsShown() then
                  local text=pin.plate
                  local plate={x=pin.px+text.px,y=pin.py+text.py,w=text.pw,h=text.ph}
                  bounded(plate,w,h)
                  for _,prev in ipairs(labels) do assert(not overlap(plate,prev),"labels overlap") end
                  labels[#labels+1]=plate
              end
          end
          for _,a in ipairs(markers) do
              for _,b in ipairs(labels) do assert(not overlap(a,b),"covered marker") end
          end
          for _,t in ipairs(M.bands) do if t:IsShown() then bounded(t,w,h) end end
          return #labels
      end
      assert(A.import(sample))
      A.show("Plan")
      local summary={}
      for i,m in ipairs(A.db.plan.pages[1].maps) do
          summary[i]={points=#m.points,split=inspect(m,false),expanded=inspect(m,true)}
      end
      local function point(x,y,name)
          return {x=x,y=y,name=name,label="",marker="",kind="player",class="MAGE"}
      end
      -- A wide roster with four corners and a central stack.
      local dense={title="Raid",ratio=1.6,paths={},points={}}
      for i=0,39 do
          dense.points[i+1]=point((i%8)/7,math.floor(i/8)/4,i==39 and A.me or "A"..i)
      end
      summary.dense={split=inspect(dense,false),expanded=inspect(dense,true)}
      assert(summary.dense.expanded==40 and summary.dense.split==40)
      assert(summary[2].split==13 and summary[2].expanded==13)
      local stack={title="Stack",ratio=1,paths={},points={}}
      for i=1,120 do stack.points[i]=point(.5,.5,i==120 and A.me or "Mage "..i) end
      assert(inspect(stack,false)<120 and M.frame.title:GetText():find("hidden"))
      inspect(stack,true)
      local before=#frames
      for i=1,8 do M.draw(stack,i%2==0) end
      assert(#frames==before,"stack allocated during redraw")
      local function scene() return {title="Test",ratio=2,points={},paths={}} end
      local function coord(x,w) return x/w end
      local function geometry(m,e) M.geometry(m,e,200,100,coord) end
      local m=scene()
      geometry(m,{type="freeform",label="Add",side="left",opacity=.35,
          points={{x=5,y=10},{x=150,y=10},{x=150,y=80},{x=5,y=80}}})
      assert(#m.paths==4 and #m.regions==1 and near(m.regions[1].a,.35))
      assert(m.points[1].side=="left" and near(m.points[1].x,.025))
      assert(near(m.paths[1].x,m.paths[4].tx) and near(m.paths[1].y,m.paths[4].ty))
      geometry(m,{type="area",shape="rect",x=55,y=20,width=80,height=50,rotation=35})
      M.crop(m,{x=80,y=15,width=80,height=60},200,100)
      assert(#m.points==0 and #m.regions==2 and #m.zones==0)
      M.validateGroups({rows={},maps={m}})
      local decoded=A.json.decode(A.json.encode(m))
      M.validateGroups({rows={},maps={decoded}})
      inspect(decoded,false)
      assert(#M.bands>0 and #M.bands<=240)
      for _,t in ipairs(M.bands) do
          if t:IsShown() then
              local width=(366-40)*decoded.ratio
              assert(t.px>=math.max(4,(398-width)/2)-.01 and t.px+t.pw<=394.01)
          end
      end
      decoded.regions[1].points[1][1]=-10
      assert(not pcall(M.validateGroups,{rows={},maps={decoded}}))
      local edge=scene()
      geometry(edge,{type="area",shape="triangle",x=-20,y=10,width=40,height=70,pointDirection="left"})
      assert(#edge.regions==1 and #edge.paths==3)
      inspect(edge,true)
      local normal=scene()
      geometry(normal,{type="area",shape="circle",x=20,y=5,width=30,height=50})
      M.crop(normal,{x=35,y=5,width=140,height=80},200,100)
      inspect(normal,true)
      assert(near(M.fills[1].uv[1],.5))
      local rotated=scene()
      geometry(rotated,{type="area",shape="rect",x=35,y=30,width=30,height=30,rotation=45})
      inspect(rotated,true)
      assert(near(M.fills[1].uv[1],0) and near(M.fills[1].uv[2],1))
      for _,t in ipairs(M.bands) do assert(not t:IsShown()) end
      -- A long multibyte surname keeps the conspicuous YOU and original tooltip.
      local teams=A.teams
      local person="Éowyn Stormwatcher"
      A.me=person
      local page={rows={}}
      for i=1,11 do
          page.rows[i]={group="Long group title from the website "..i,slot=1,name=i==10 and person or "Raider"..i,class="MAGE",label="Interrupt",note="Third cast"}
      end
      A.mine=false
      teams.hide()
      assert(teams.draw(OXMRaidWindow,page)==11 and teams.pages==2)
      local index=teams.all
      A.mine=true
      teams.hide()
      assert(teams.draw(OXMRaidWindow,page)==1 and teams.pages==1 and teams.all==index)
      local b=teams.cards[1].rows[1]
      local function personal(button)
          assert(button.edge:IsShown() and button.edge.pw==1)
          assert(button.you:IsShown() and button.you:GetText():find("YOU"))
          assert(button.badge:IsShown() and button.badge.px==button.you.px and button.badge.pw==button.you.pw)
          assert(button.you.px==button.pw-40 and button.txt.px+button.txt.pw<=button.you.px-6)
          assert(button.normal==A.W.c.alt)
      end
      local function labels(button)
          local boxes={}
          for _,label in ipairs({button.txt,button.order,button.art,button.you,button.detail}) do
              if label:IsShown() then
                  assert(label.px>=0 and label.px+label.pw<=button.pw)
                  assert(label.py>=0 and label.py+label.ph<=button.ph)
                  local box={x=label.px,y=label.py,w=label.pw,h=label.ph}
                  for _,prev in ipairs(boxes) do assert(not overlap(box,prev),"seat labels overlap") end
                  boxes[#boxes+1]=box
              end
          end
          assert(button.border:IsShown() and button.border.pw==button.pw and button.border.ph==button.ph)
          assert(button.bg.px==1 and button.bg.py==1 and button.bg.pw==button.pw-2 and button.bg.ph==button.ph-2)
          assert(button.edge:IsShown()==button.you:IsShown() and button.edge:IsShown()==button.badge:IsShown())
      end
      local function art(button,key)
          assert(button.art:IsShown() and button.art.artFile==(A.specs[key] or A.classArt[key]) and button.art.ph==18)
          assert(button.art.pw==18 and button.art.px+button.art.pw+6==button.txt.px)
      end
      personal(b)
      labels(b)
      art(b,"MAGE")
      assert(b.order:IsShown() and b.order:GetText():find("01") and b.order.face=="Data")
      assert(b.txt.px==52 and b.txt.pw==103 and b.txt:GetText():find("É") and b.txt:GetText():find("er"))
      assert(b.tip:find(person) and b.tip:find("Third cast"))
      summary.name=b.txt:GetText()

      -- Exercise the same pool as boss cards. Feed rows in reverse order to
      -- verify that seat identity and bench gaps survive transport.
      A.mine=false
      local function split(size,bench)
          local p={roster=size,rows={}}
          for seat=size+bench-1,0,-1 do
              local group=math.floor(seat/5)+1
              local name="Player"..seat
              if seat==1 or seat==3 or seat==size+3 then name="" end
              if seat==size+bench-1 then name=person end
              p.rows[#p.rows+1]={
                  name=name,class="MAGE",spec=seat==2 and "../unknown" or "Frost",seat=seat,
                  group=seat<size and "Group "..group or "Bench "..(group-size/5),
                  slot=seat%5+1,label="Position "..seat,note=name=="" and "" or "Roster"
              }
          end
          return p
      end
      local function draw(p)
          teams.hide()
          return teams.draw(OXMRaidWindow,p)
      end
      local function grid(count,columns)
          local boxes={}
          for i,f in ipairs(teams.cards) do
              assert(f:IsShown()==(i<=count),"stale card")
              if f:IsShown() then
                  assert(f.px>=22 and f.px+f.pw<=850 and f.py>=136 and f.py+f.ph<=501)
                  assert(f.title.align=="CENTER" and f.title.px*2+f.title.pw==f.pw)
                  assert(f.title.px+f.title.pw<=f.total.px and f.total.px+f.total.pw<=f.pw)
                  assert(f.total.face=="Data" and f.total.align=="RIGHT")
                  local box={x=f.px,y=f.py,w=f.pw,h=f.ph}
                  assert((i<=columns)==(f.py==136),"mismatched columns")
                  for _,prev in ipairs(boxes) do assert(not overlap(box,prev),"roster cards overlap") end
                  boxes[#boxes+1]=box
                  local bottom=f.title.py+f.title.ph
                  for j,button in ipairs(f.rows) do
                      assert(button:IsShown() and button.pw==f.pw and button.py+button.ph<=f.ph)
                      assert(button.py>=bottom+(j==1 and 2 or 3))
                      bottom=button.py+button.ph
                      assert(not button.order:IsShown(),"assignment number leaked into roster")
                      labels(button)
                  end
              end
          end
      end
      for _,size in ipairs({10,20,25,40}) do
          local p=split(size,15)
          local active=size/5
          assert(draw(p)==active+3)
          local first=teams.cards[1]
          assert(first.total:GetText():find("3/5",1,true))
          art(first.rows[1],"MAGE-frost")
          art(first.rows[3],"MAGE")
          assert(first.rows[1].txt.px==31 and first.rows[1].normal==A.W.c.charcoal)
          assert(not first.rows[3].art:GetText():find("../",1,true))
          assert(not first.rows[3].txt:GetText():find("../",1,true))
          local open=first.rows[2]
          assert(not open.callback and not open.interactive and not open.tip)
          assert(not open.art:IsShown() and not open.you:IsShown() and open.txt.align=="CENTER")
          assert(open.txt:GetText():find("02    Open seat",1,true))
          local benchStart
          if size==40 then
              assert(teams.pages==2 and not teams.benchPage)
              grid(8,4)
              teams.page=2
              draw(p)
              assert(teams.benchPage)
              grid(3,3)
              benchStart=1
          else
              assert(teams.pages==1 and not teams.benchPage)
              grid(active+3,active)
              benchStart=active+1
          end
          assert(teams.cards[benchStart].title:GetText():find("Bench 1",1,true))
          assert(teams.cards[benchStart].total:GetText():find("4/5",1,true))
          local mine=teams.cards[benchStart+2].rows[5]
          personal(mine)
          assert(mine.tip:find(person))
          A.mine=true
          assert(draw(p)==1 and teams.pages==1)
          grid(1,1)
          assert(teams.cards[1].title:GetText():find("Bench 3",1,true))
          A.mine=false
          local onlyActive=split(size,0)
          assert(draw(onlyActive)==active)
          grid(active,size==40 and 4 or active)
          if size<40 then
              local rich=teams.cards[active].rows[5]
              personal(rich)
              assert(rich.detail:IsShown() and rich.detail:GetText():find("Frost",1,true))
              assert(rich.detail.px==rich.txt.px and rich.detail.py>=rich.txt.py+rich.txt.ph)
          end
      end
      local sparse=split(25,2)
      assert(draw(sparse)==6)
      grid(6,5)
      assert(teams.cards[6].total:GetText():find("2/5",1,true))
      assert(not teams.cards[6].rows[3].interactive)
      local ten=split(10,30)
      draw(ten)
      grid(2,2)
      teams.page=2
      draw(ten)
      grid(6,3)
      local twentyFive=split(25,15)
      local forty=split(40,15)
      draw(twentyFive)
      draw(forty)
      teams.page=2
      draw(forty)
      local warmed=#frames
      for i=1,20 do
          draw(twentyFive)
          draw(forty)
          teams.page=2
          draw(forty)
      end
      assert(#frames==warmed)
      -- Resolve actual sparse OXM roster entries through the addon reader.
      local sparseInput={type="roster",version=1,expansion=A.forever and "CLASSIC_PLUS" or "TBC",raidSize=25,entries={
          {name=A.forever and "Kato Dawn" or "Kato",position=24,class="Mage",spec="Frost"},
          {name=A.forever and "Mira Stone" or "Mira",position=39,class="Druid",spec="Feral (Bear)"},
      }}
      if A.forever then sparseInput.entries[3]={name="Missing",position=0,class="MAGE"} end
      local imported=A.fromRoster(sparseInput).pages[1]
      assert(draw(imported)==8)
      grid(8,5)
      art(teams.cards[5].rows[5],"MAGE-frost")
      art(teams.cards[8].rows[5],"DRUID-feralbear")
      assert(teams.cards[1].total:GetText():find("0/5",1,true))
      if A.forever then
          assert(teams.cards[1].rows[1].txt:GetText():find("Check name",1,true))
          assert(teams.cards[1].rows[1].tip:find("Missing surname",1,true))
      end
      sparseInput.raidSize=7
      sparseInput.entries[1].position=6
      sparseInput.entries[2].position=7
      assert(draw(A.fromRoster(sparseInput).pages[1])==3)
      assert(teams.cards[2].total:GetText():find("1/2",1,true))
      assert(not teams.cards[2].rows[3]:IsShown() and not teams.cards[2].rows[3].border:IsShown())
      art(teams.cards[3].rows[1],"DRUID-feralbear")
      local broken=split(10,0)
      broken.rows[1].seat=broken.rows[2].seat
      assert(draw(broken)==0)
      teams.page=1
      draw(page)
      assert(teams.cards[8]:IsShown() and not teams.cards[1].rows[2]:IsShown())
      assert(teams.cards[1].pw==201 and teams.cards[1].rows[1].txt.pw==142)
      assert(not teams.cards[1].rows[2].border:IsShown())
      assert(teams.cards[1].rows[1].order:IsShown() and not teams.cards[1].rows[1].you:IsShown())
      local threeDigits={rows={
          {name=person,slot=500,group="Flank",class="MAGE",label="Cast",note="Third cast"},
          {name="",slot=501,group="Flank",label="Cast",note="Unfilled"},
      }}
      assert(draw(threeDigits)==1 and teams.cards[1].title:GetText():find("FLANK"))
      labels(b)
      personal(b)
      assert(b.order:GetText():find("500") and b.order.pw>=20)
      local empty=teams.cards[1].rows[2]
      assert(not empty.art:IsShown() and empty.txt:GetText():find("Unfilled") and empty.interactive)
      labels(empty)
      return A.json.encode({maps={summary[1],summary[2]},dense=summary.dense,name=summary.name})
    `))
    assert(!result.name.includes('\ufffd') && result.name.includes('…'))
    console.log('PASS',version,'visible labels',result.maps,'40-player grid',result.dense,'clipping, marker clearance, stack, group filter, UTF-8, roster 10/20/25/40, bench and seat gaps')
  } finally { vm.global.close() }
}
