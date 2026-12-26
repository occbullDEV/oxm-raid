import {readFileSync} from 'node:fs'
const fixture=f=>readFileSync('tests/'+f,'utf8').trim()
const samples={}
for(const [id,{names,wish,lc,pair,sr,ranked,hard}] of Object.entries(JSON.parse(readFileSync('lab/sample-loot.json','utf8')))){
  const [lead,raider,assistant]=names
  const rows=samples[id]=[]
  const single='Check code → Use it'
  const sample=loot=>(title,code,expect,action=single)=>rows.push({title,code,expect,action,loot})
  const add=sample(false), addLoot=sample(true)
  const drop='Choose Open two identical drops. Open Loot and click Start vote for Slot 1. '
  const award=' Select '+raider+', then Award → Main spec → Confirm → Check it → Confirm. Check History for one award. Refresh priorities before the next copy.'
  const combined=[wish,sr,lc].join('\n')
  const missing=id==='16001'?'Yara Lake':'Yara'
  const mixedReserves={hardreserves:[{id:2835},{id:2836}],softreserves:[
    {name:raider,items:[{id:18832},{id:18832}]},
    {name:lead,items:[{id:18832},{id:2836}]},
    {name:missing,items:[{id:17103}]}
  ]}
  const council=voters=>JSON.stringify({type:'council',version:1,forever:id!=='20506',voters,noSelf:true})
  addLoot('Council preassignment',lc,'Check removed picks and reserves before you use it. Open Settings → Awards → Council picks to see '+raider+' for Brutality Blade (#18832). '+drop+award.trimStart())
  addLoot('Council permissions',council([assistant]),
    'Check the council list before a vote. Only '+assistant+' can vote, and only for another player. Check Settings on each seat. Try Council changes next, or return to the host. '+drop+'The host still controls awards. After the vote, open Settings → Who votes to go back to your own rules.',single)
  addLoot('Council changes',council([lead,raider,missing]),
    'Apply Council permissions first to see the swap. '+lead+' gains a vote and '+assistant+' loses one. '+raider+' is not an assistant and '+missing+' is absent. Back keeps the current rules.',single)
  addLoot('Council + wishlist + reserves',combined,'Look for six claims and one hard reserve. Open Priorities → My wishes → Allow requests → Confirm. Switch to '+raider+' and open Priorities → My wishes → Request mine. Expect a council pick, rank 1 and a soft reserve. Return to the master looter. '+drop,single)
  rows.at(-1).drill='council'
  addLoot('Two council winners',pair,drop+raider+' and '+assistant+' are both council picks with equal priority. Select '+raider+' → Award → Main spec → Confirm. Before you choose Check it, look for 1 pick left on Slot 2. Open Assign later to see 1 pick left · 1 to hand over. Return to Loot queue and click Start vote for Slot 2. Look for '+assistant+' in the header and 1 owed beside '+raider+'.')
  addLoot('Replace council picks',JSON.stringify({groups:{1:'Lab'},wishlists:{18832:[assistant+'|1|1|1'],17075:[lead+'|1|1|1']}}),'After Two council winners, check the change for '+raider+' on #18832. '+assistant+' keeps a copy. '+lead+' gains #17075. Back changes nothing.','Check code → Council picks → Back to result → Use it')
  addLoot('Wishlist tie',wish,drop+lead+' and '+raider+' tie for first. '+assistant+' has off-spec priority 2. Try Call roll.')
  addLoot('Soft reserves & junk loot',sr,'Turn on Settings → Junk loot → Pick up junk loot, then run Test mixed auto-loot. Rough Stone and Coarse Stone should be skipped. '+raider+' also reserves Brutality Blade.')
  const repeated={type:'reserves',version:1,forever:id!=='20506',equalWeight:true,
    picks:[lead,raider,raider].map(name=>({id:18832,name,tier:1})),locks:[]}
  addLoot('Three reserves, two players','OXM:'+Buffer.from(JSON.stringify(repeated)).toString('base64'),
    drop+'Look for SR×2 on '+raider+'. Choose Roll setup → Soft reserves. Only '+lead+' and '+raider+' can roll, once each.')
  rows.at(-1).drill='reserves'
  addLoot('Check names',[JSON.stringify(mixedReserves),JSON.stringify({wishlists:{17075:[raider+'|1|1|0']}})].join('\n'),
    'Open Priorities → Check names. Look for '+missing+' and the hard reserve on #2836. Under Soft reserves, '+raider+' has 2 of 3 picks for #18832. In Game conditions, disconnect '+raider+' and look under Offline for two wishes. Reconnect to clear them.',single)
  addLoot('Ranked reserves',ranked,drop+assistant+' is first, '+raider+' second and '+lead+' third.')
  addLoot('Hard reserve',hard,drop+'The export has no count. Select '+raider+' → Award and check for No count in export.')
  addLoot('Filter override',[JSON.stringify({wishlists:{90001:[raider+'|1|1|1']},groups:{1:'Lab'}}),
    JSON.stringify({hardreserves:[{id:90002}],softreserves:[]})].join('\n'),
    'First load the sample priorities. Turn on Skip BoE gear, Skip consumables and Skip trade goods in Settings → Loot queue. Open filter test and leave loot open. Fill this code and use it. In Loot check, slots 1 and 2 have a council pick for '+raider+', slot 3 is reserved and slot 4 stays skipped. Use Queue once to bring back just slot 4.',single)
  const preflight=JSON.stringify({wishlists:{18832:[raider+'|1|1|1',missing+'|1|1|1'],2835:[assistant+'|1|1|1']},groups:{1:'Lab'}})
  addLoot('Council availability',[preflight,wish,JSON.stringify({hardreserves:[{id:2835}],softreserves:[]})].join('\n'),
    'Open Settings → Awards → Council picks. #2835 conflicts with a hard reserve. For #18832, '+missing+' is missing and '+raider+' is in the raid. '+drop+'Look for 1 to check. Turn on Raider ineligible for slot 1 and click Check item. Look for Not eligible and No raid match.',single)
  if(id==='bandalar'){
    add('Bandalar with names',fixture('bandalar.txt'),'Send to raid and confirm. Switch to Briar or Ash, open Plan, and find YOU. Check Groups on all three seats.')
    add('Bandalar template',fixture('bandalar-template.txt'),'Send again. This version has no player names. Check that the old YOU markers disappear.')
  }else{
    const forever=id==='16001'
    if(forever) add('Raid with section lists',fixture('raid-paired.txt'),'Check that two of three bosses have names. Send to raid and confirm. Mira Stone appears under Roots on Bandalar. Mira Vale switches tank slots on Ancient of Decay. The last page stays unnamed.',single)
    if(forever) add('Bandalar sections',fixture('bandalar-paired.txt'),'Check the tank names above the healer lists, then Send to raid → Confirm. Open Plan as Mira Stone and look for YOU under Roots. Kato Dawn heals Mira Vale.',single)
    const suffix=forever?'CLASSIC_PLUS.txt':'TBC.txt'
    const roster=fixture('roster-'+suffix),plan=fixture(suffix)
    add('Full raid batch',[roster,plan,combined].join('\n'),'It loads the roster, the assignments and the loot list. If the raid leader is not the master looter, the leader uses Assignments and the master looter uses Loot list. Select Next boss to check the map. Check Priorities for the three loot sources.',single)
    rows.at(-1).mixed=true
    add('Assignments & map',plan,'Select Send to raid → Confirm. Switch to '+raider+' and open Plan. Look for YOU in Groups and on the map.')
    add('Roster & bench',roster,'Check raid should flag '+raider+' in the wrong group. Open Groups → Bench for the three reserves.')
    add('Template + roster + names',fixture('paired-roster-'+suffix),'Check the named assignments against OXM. Try the second map step.',single)
    add('Two linked names',lead+' > '+raider,'Find Target '+raider+' in Plan.',single)
    const bench=forever?'Yara Lake':'Yara'
    add('Ten-player roster CSV',['Group,Slot,Name,Class,Spec,Realm','1,1,'+lead+',Warrior,Protection,Home','1,2,'+raider+',Mage,Frost,Home','2,1,'+assistant+',Priest,Shadow,Home','3,1,'+bench+',Druid,Restoration,Home'].join('\n'),'Check groups 1 and 2, then find '+bench+' on the bench.','Check code → 10 players → Use it')
    add('MRT with gaps',[lead,'',assistant,'','',raider,'','','',bench].join('\n'),'Keep the blank lines. '+assistant+' belongs in group 1, seat 3. '+bench+' belongs in group 2, seat 5.','Check code → Raid roster → Use it')
    if(forever){
      add('Garr map',fixture('v3.txt'),'Send to raid → Confirm. Switch to Mira Stone, open Plan and compare Pull and Stack.')
      addLoot('Wishlist season CSV',fixture('season.csv'),'Check token 18832 → 17103 and the hidden rank. Live priorities should be unchanged.',single)
      addLoot('Three-line JSON example',"{\"wishlists\":{\"18832\":[\"Mira Vale|1|1|0\",\"Mira Stone|1|1|0\",\"Kato Dawn(OS)|2|1|0\"]}}\n{\"hardreserves\":[{\"id\":2835}],\"softreserves\":[{\"name\":\"Mira Stone\",\"items\":[{\"id\":2836}]}]}\n{\"wishlists\":{\"18832\":[\"Mira Stone|1|1|1\"]},\"groups\":{\"1\":\"Lab\"},\"loot\":\"\",\"notes\":[],\"tiers\":[]}",'Five wishes plus Rough Stone as a hard reserve. '+drop+'Mira Stone should appear first with Pick and #1 MS.'+award,single)
    }
  }
  const swap=after=>{
    const steps=['Pull','Stack'].map(label=>({label,elements:[
      {type:'player',role:'dps',x:after&&label==='Stack'?700:300,y:200,player:raider,fontSize:18}]}))
    const assignments=[{bossName:'Encounter 1',sections:[{title:'Guard',slots:[{player:lead}]}]},
      {bossName:'Encounter 2',sections:[{title:'Soak',slots:[
        {label:'Left',player:after?assistant:raider,notes:'Cover the left side'},
        {label:'Right',player:after?raider:assistant}]},
        {sectionType:'map',title:'Route',content:{width:1000,height:550,steps:after?steps.reverse():steps}}]}]
    return 'OXM:'+Buffer.from(JSON.stringify({version:3,scope:'raid',assignments:after?assignments.reverse():assignments})).toString('base64')
  }
  add('Assignment swap · Before',swap(false),'Send to raid → Confirm. On the leader and '+raider+', open Plan → Jump to → Encounter 2 / Stack. Then load After on the leader.')
  add('Assignment swap · After',swap(true),'Review the two players swapping sides and the updated Stack map. Send to raid again. On '+raider+', open Jump to → Plan changes and look for three YOU rows.','Check code → What changed → Back to result → Use it')
  const raidEdit=changed=>{
    const assignments=Array.from({length:13},(_,i)=>({
      bossName:'Practice boss '+(i+1),
      sections:[{title:'Interrupts',slots:Array.from({length:15},(_,j)=>({
        label:'Cast '+(j+1),player:[raider,assistant,lead][j%3],
        notes:changed==='batch' && !j?'Cover '+['north','west','south','east'][i%4]+' at '+(17+i*3)+' sec, then help group '+(i%5+1):
          changed && !i && !j?'Cover right instead':
          ['West','North','East','South'][(i+j)%4]+' at '+(10+(i*11+j*17)%47)+' sec, backup '+(1+(j*7+i)%15)
      }))}]
    }))
    return 'OXM:'+Buffer.from(JSON.stringify({version:3,scope:'raid',assignments})).toString('base64')
  }
  add('Raid sync · Original',raidEdit(false),'Send to raid → Confirm. Wait for 3 / 3 synced, then load One change on the raid leader.')
  add('Raid sync · One change',raidEdit(true),'Send to raid → Confirm. Check Message log for one delta and two replies. On '+raider+' open Plan → Jump to → Plan changes. The first interrupt now says “Cover right instead”.')
  add('Raid sync · 13 changes',raidEdit('batch'),'After either previous raid plan reaches 3 / 3 synced, send this one. Check Message log for edits packets. On '+raider+' open Plan → Jump to → Plan changes to see all 13 new interrupt notes together.')
  const native={type:'reserves',version:1,forever:id!=='20506',equalWeight:false,
    picks:[{id:2836,name:assistant,tier:2,note:'Backup'},{id:2836,name:raider,tier:1,note:'First choice'}],
    locks:[{id:18832,quantity:2}]}
  addLoot('Ranked + two hard copies','OXM:'+Buffer.from(JSON.stringify(native)).toString('base64'),
    'Check #2836 for the two ranks. #18832 should show 2 reserved. '+drop+'Look for HARD RESERVE x2. Each copy needs review.',single)
  addLoot('One of two reserved','OXM:'+Buffer.from(JSON.stringify({...native,locks:[{id:18832,quantity:1}]})).toString('base64'),
    drop+'Select '+raider+' → Award → Reserved copy → Main spec → Confirm → Check it → Confirm. Open Slot 2 and select '+assistant+' → Award. Look for Handed over 1. Use Other copy for the extra drop. The OXM count stays at one.',single)
  addLoot('Duplicate format error',wish+'\n'+ranked,'Expected rejection. Wishlist and ranked reserves share one format. The previous priorities should remain intact.',single)
  addLoot('Private council profile','OXR-RULES:1:011110101:60','Compare private voting, no self-votes, a 60-second timer, quorum, a clear winner, required replies and a Pass block. Use Apply profile → Confirm apply between rounds with no named council. Only the host shares changes. Your loot list stays the same.','Check code')
}
export default samples
