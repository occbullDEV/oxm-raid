// Optional smoke test of the packaged single-file Studio using local Chromium.
import {chromium} from 'playwright-core'
import assert from 'node:assert/strict'
const browser=await chromium.launch({executablePath:process.argv[2],headless:true})
try {
  const page=await browser.newPage({viewport:{width:1276,height:733}})
  const errors=[]
  page.on('pageerror',e=>errors.push(String(e)))
  page.on('console',e=>{if(e.type()==='error')errors.push(e.text())})
  await page.route(/^https?:/,route=>route.abort())
  page.setDefaultTimeout(5000)
  await page.goto(new URL('../OXM-Raid-Lab.html',import.meta.url).href)
  const screen=page.locator('#screen')
  const visible=text=>screen.getByText(text,{exact:true}).first().waitFor()
  const click=text=>screen.getByText(text,{exact:true}).first().click()
  const run=key=>page.locator('[data-run="'+key+'"]').click()
  const screenshot=async name=>{
    if(process.argv[3])await screen.screenshot({path:process.argv[3]+name+'.png'})
  }
  const seats=page.locator('#seats button')
  const tab=name=>screen.locator('.navLink[aria-label="'+name+'"]').click()
  try{
    await page.locator('#build').selectOption('raid40')
    await seats.first().getByText('Mira Vale',{exact:true}).waitFor()
    await run('loot')
    await tab('Loot')
    await click('Start vote')
    await visible('All 40')
    await screenshot('council')
    await click('Votes 0')
    await visible('No matches. Choose All to see everyone.')
    await screenshot('empty')
    await click('On the list 3')
    await click('Mira Stone')
    await visible('Compare')
    await click('Vote')
    await click('Votes 1')
    await visible('Mira Stone')
    await screenshot('votes')
    await screen.getByText(/^Wants\s+\d+$/).first().click()
    await visible('Pick a player')
    await click('All 40')
    await visible('1–10 / 40')
    await tab('Import')
    assert.equal(await screen.getByText('All 40',{exact:true}).count(),0)
    assert.deepEqual(errors,[])
    console.log('PASS Studio 40-player candidate filters, ballot review and selection reset')
  } catch(e){console.log(errors,await screen.innerText());throw e}
} finally {await browser.close()}
