// The raid check in the packaged studio: Forever and TBC, leader and raider,
// one line of chat after a click, another language and no page error.
import {chromium} from 'playwright-core'
import assert from 'node:assert/strict'
const browser=await chromium.launch({executablePath:process.argv[2],headless:true})
try{
  for(const build of ['16001','20506']){
    const page=await browser.newPage({viewport:{width:1580,height:900}})
    const errors=[]
    page.on('pageerror',e=>errors.push(String(e)))
    page.on('console',e=>{if(e.type()==='error')errors.push(e.text())})
    await page.route(/^https?:/,route=>route.abort())
    page.setDefaultTimeout(12000)
    await page.goto(new URL('../OXM-Raid-Lab.html',import.meta.url).href)
    const screen=page.locator('#screen')
    const visible=text=>screen.getByText(text,{exact:true}).first().waitFor()
    const click=text=>screen.getByText(text,{exact:true}).first().click()
    const seats=page.locator('#seats button')
    const chat=()=>page.evaluate(()=>document.querySelector('#state').closest('body').innerText.match(/Simulated RAID[^\n]*/g)||[])
    await seats.first().getByText('Mira').first().waitFor()
    if(build!=='16001'){
      await page.locator('#build').selectOption(build)
      await screen.getByText('TBC Anniversary').first().waitFor()
    }
    // A raider sees one row and cannot write to the raid.
    await seats.nth(1).click()
    await screen.locator('.navLink[aria-label="Tonight"]').click()
    await click('Raid check')
    await visible('This is only you. The raid leader and assistants see everyone.')
    await visible('Class buffs on you')
    assert.equal(await screen.getByText('Tell the raid',{exact:true}).count(),0)
    await seats.first().click()
    await page.evaluate(()=>document.querySelector('[data-run="raidCheck"]').click())
    for(const text of ['Food','Offline','Dead','Far away','Unknown','Class buffs','Paladin blessing','Ask the raid'])await visible(text)
    await screen.getByText(/^16 of 25 ready/).waitFor()
    if(build!=='16001')await visible('No guardian elixir')
    assert.deepEqual(await chat(),[],'nothing in chat before the click')
    if(process.argv[3])await screen.screenshot({path:process.argv[3]+build+'.png'})
    await click('Tell the raid')
    await visible('The raid was told.')
    const said=await chat()
    assert.equal(said.length,1)
    assert.match(said[0],/No food: .+ No flask .+ Too far away: /)
    await click('Back')
    await visible('Raid check')
    assert.deepEqual(errors,[])
    await page.close()
  }
  console.log('PASS raid check in the studio: leader, raider, one line of chat, Forever and TBC')
}finally{await browser.close()}
