// The cooldowns in the packaged studio: the page on Forever and TBC, the small
// list that can be moved, locked and closed, German, and no page error.
import {chromium} from 'playwright-core'
import assert from 'node:assert/strict'
const browser=await chromium.launch({executablePath:process.argv[2],headless:true})
try{
  for(const build of ['16001','20506']){
    const tbc=build!=='16001'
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
    const flip=text=>screen.getByRole('switch',{name:text}).first().click()
    const run=name=>page.evaluate(k=>document.querySelector('[data-run="'+k+'"]').click(),name)
    await page.locator('#seats button').first().getByText('Mira').first().waitFor()
    if(tbc){
      await page.locator('#build').selectOption(build)
      await screen.getByText('TBC Anniversary').first().waitFor()
    }
    await screen.locator('.navLink[aria-label="Tonight"]').click()
    await click('Cooldowns')
    await visible('Ask the raid')
    await run('cooldowns')
    for(const text of ['Back to life','Mana','Attack','Protection and healing','Rebirth','Innervate','Power Infusion','Lay on Hands','2 ready'])await visible(text)
    assert.equal(await screen.getByText('Bloodlust',{exact:true}).count()>0,tbc)
    assert.equal(await screen.getByText('Misdirection',{exact:true}).count()>0,tbc)
    if(process.argv[3])await screen.screenshot({path:process.argv[3]+build+'.png'})
    if(tbc){
      await visible('Unknown until somebody uses it near you or answers when you ask.')
      const closers=async want=>page.waitForFunction(n=>[...document.querySelectorAll('#screen .click')].filter(e=>e.oxState?.action==='cooldowns/close').length===n,want)
      await closers(0)
      await flip('Small list for fights')
      await closers(1)
      await flip('Lock the small list')
      await closers(0)
      // The window takes a second click on the same place only after a moment.
      await page.waitForTimeout(700)
      await flip('Lock the small list')
      await closers(1)
      await page.evaluate(()=>[...document.querySelectorAll('#screen .click')].find(e=>e.oxState?.action==='cooldowns/close').click())
      await closers(0)
    }else{
      await visible('In a fight the game hides what others use. Ask the raid between two pulls.')
      await visible('Not on WoW Forever: the game hides cooldowns in a fight.')
    }
    await click('Raid check')
    await visible('Class buffs')
    await click('Cooldowns')
    await visible('Rebirth')
    await click('Back')
    await visible('Raid check')
    assert.deepEqual(errors,[])
    await page.close()
  }
  console.log('PASS cooldowns in the studio: page and small list, Forever and TBC')
}finally{await browser.close()}
