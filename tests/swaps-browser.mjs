// Player changes between bosses in the packaged studio: the message after a
// kill, Raid setup on the next boss, the list of bosses, Tonight, the plan page
// and German, on Forever and TBC and without a page error.
import {chromium} from 'playwright-core'
import assert from 'node:assert/strict'
const browser=await chromium.launch({executablePath:process.argv[2],headless:true})
const shots=process.argv[3]
try{
  for(const [build,language] of [['16001',''],['20506',''],['20506','deDE']]){
    const page=await browser.newPage({viewport:{width:1580,height:900}})
    const errors=[]
    page.on('pageerror',e=>errors.push(String(e)))
    page.on('console',e=>{if(e.type()==='error')errors.push(e.text())})
    await page.route(/^https?:/,route=>route.abort())
    page.setDefaultTimeout(12000)
    await page.goto(new URL('../OXM-Raid-Lab.html',import.meta.url).href)
    const screen=page.locator('#screen')
    const de=language==='deDE',say=(en,german)=>de?german:en
    const has=text=>screen.getByText(text).first().waitFor()
    const visible=text=>screen.getByText(text,{exact:true}).first().waitFor()
    const click=text=>screen.getByText(text,{exact:true}).first().click()
    const shot=async name=>{if(shots)await screen.screenshot({path:shots+build+(de?'-de':'')+'-'+name+'.png'})}
    await page.locator('#seats button').first().getByText('Mira').first().waitFor()
    if(build!=='16001'){
      await page.locator('#build').selectOption(build)
      await screen.getByText('TBC Anniversary').first().waitFor()
    }
    if(de){
      await page.locator('#language').selectOption('deDE')
      await screen.getByText('Heute Abend').first().waitFor()
    }
    await page.evaluate(()=>document.querySelector('[data-run="raidSwaps"]').click())
    await has(say(/6 players change\.$/,/6 Spieler wechseln\.$/))
    await has(say(/You play Protection\.$/,/Du spielst Protection\.$/))
    await shot('message')
    await screen.getByText(say(/6 players change\.$/,/6 Spieler wechseln\.$/)).first().click()
    await visible(say('Raid setup','Raidaufstellung'))
    await visible(say('Bosses','Bosse'))
    await has(say(/Comes in for/,/Kommt rein für/))
    await has(say('Sits out','Setzt aus'))
    await page.waitForTimeout(700)
    await shot('setup')
    await click(say('Bosses','Bosse'))
    await visible(say('Raid roster','Raidaufstellung'))
    await page.waitForTimeout(700)
    await shot('bosses')
    await click(say('Back','Zurück'))
    await has(say(/Comes in for/,/Kommt rein für/))
    await click(say('Tonight','Heute Abend'))
    await visible(say('Next boss','Nächster Boss'))
    await visible(say('Changes spec','Wechselt Spec'))
    await visible('Fury → Protection')
    await page.waitForTimeout(700)
    await shot('tonight')
    await click(say('Open plan','Plan öffnen'))
    await has(say('Comes in for','Kommt rein für'))
    await page.waitForTimeout(700)
    await shot('plan')
    assert.deepEqual(errors,[])
    await page.close()
  }
  console.log('PASS player changes in the studio: message, lineup, bosses, Tonight and plan, Forever, TBC and German')
}finally{await browser.close()}
