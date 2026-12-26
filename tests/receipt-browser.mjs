// Optional Chrome check. Only the in-memory game's mock item and characters change.
import {chromium} from 'playwright-core'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const browser=await chromium.launch({executablePath:process.argv[2],headless:true})
try {
 const page=await browser.newPage({viewport:{width:1276,height:733}})
 page.setDefaultTimeout(7000)
 const errors=[]
 page.on('pageerror',e=>errors.push(String(e)))
 await page.route(/^https?:/,route=>route.abort())
 const file=readFileSync('OXM-Raid-Lab.html','utf8')
 const title='Reforged Greatsword of the Everlasting Mountain Sentinel'
 const target='Brightshield Moonwhisper'
 const other='Wintershadow Stormbreaker'
 const html=file.replaceAll('Brutality Blade',title)
   .replaceAll(String.raw`\"Mira\",\"Stone\"`,String.raw`\"Brightshield\",\"Moonwhisper\"`)
   .replaceAll(String.raw`\"Kato\",\"Dawn\"`,String.raw`\"Wintershadow\",\"Stormbreaker\"`)
 await page.route('https://test.invalid/',route=>route.fulfill({contentType:'text/html',body:html}))
 await page.goto('https://test.invalid/')
 const checks=[]
 const inspect=async name=>{
   await page.evaluate(()=>document.fonts.ready)
   const dialog=screen.getByRole('dialog')
   const prompt=dialog.locator('.font.wrap').filter({hasText:title}).first()
   await prompt.waitFor()
   const info=await prompt.evaluate(el=>{
     const rect=el.getBoundingClientRect()
     const buttons=[...el.closest('[role=dialog]').querySelectorAll('.click')].map(b=>b.getBoundingClientRect())
     const y=Math.min(...buttons.map(b=>b.top))
     return {height:el.clientHeight,actual:el.scrollHeight,text:el.innerText,
       clear:y>=rect.bottom&&buttons.every(b=>b.bottom<=innerHeight)&&rect.top>=0}
   })
   checks.push({name,...info})
   if(process.argv.includes('--capture'))await screen.screenshot({path:'scratch/receipt-'+name+'.png'})
 }
 const screen=page.locator('#screen')
 const tab=name=>screen.locator('.navLink[aria-label="'+name+'"]')
 const run=name=>page.locator('[data-run="'+name+'"]').click()
 const text=name=>screen.getByText(name,{exact:true}).first()
 await tab('Loot').waitFor()
 const click=name=>screen.locator('.click').filter({hasText:new RegExp(/^(Start vote|In bags)$/.test(name)?name:'^'+name+'$','i')}).first().click()
 try {
   await tab('Loot').click()
   // At the left end: a toast can lie over the middle, and it stays while the pointer is on it.
   const row=(name,n=0)=>screen.locator('.click').filter({hasText:name}).nth(n).click({position:{x:16,y:12}})
   await run('loot')

   await tab('Loot').click()
   await click('Start vote')
   await click('Assign later')
   await click('Confirm')
   await run('close')
   await click('In bags')
   await row(target)
   await click('Award to .+')
   await inspect('award')
   const back=await text('Back').boundingBox()
   await click('Main spec')
   assert.deepEqual(await text('Back').boundingBox(),back)
   await click('Confirm')
   await click('Trades')
   const label=screen.locator('.font:not(.wrap)>span').filter({hasText:title}).first()
   assert(await label.evaluate(el=>el.scrollWidth>el.clientWidth && getComputedStyle(el).textOverflow==='ellipsis'))
   await row('To trade')
   await inspect('held')
   await click('Back')
   await page.locator('#wrong').check()
   await run('trade')
   await row('Wrong partner')
   await text('Cancel this award').waitFor()
   for (const [width,height] of [[1276,733],[1496,924]]){
     await page.setViewportSize({width,height})
     await page.waitForTimeout(300)
     await inspect('wrong-'+width)
   }
   assert(checks.at(-1).text.includes(target)&&checks.at(-1).text.includes(other))
   await click('Cancel this award')
   await inspect('remove')
   assert(checks.at(-1).text.includes(target)&&checks.at(-1).text.includes('Item 18832'))
   assert.deepEqual(errors,[])
   for(const c of checks)assert(c.clear&&c.actual<=c.height+1&&c.text.includes(title),JSON.stringify(c))
   console.log('PASS wrapped receipts, stable reason controls and copy-specific removal',checks.map(c=>[c.name,c.height]))
 } catch(e) {console.log(await screen.innerText(),errors);throw e}
} finally {await browser.close()}
