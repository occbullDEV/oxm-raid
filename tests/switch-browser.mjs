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
  page.setDefaultTimeout(12000)
  await page.goto(new URL('../OXM-Raid-Lab.html',import.meta.url).href)
  const screen=page.locator('#screen')
  const run=key=>page.locator('[data-run="'+key+'"]').click()
  const click=text=>screen.getByText(text,{exact:true}).first().click()
  const settings=()=>screen.locator('.navLink[aria-label="Settings"]').click()
  await run('sample')
  await settings()
  await page.waitForTimeout(300)
  await page.evaluate(()=>{
    window.slides=[]
    document.addEventListener('transitionrun',e=>{
      if(e.propertyName==='left'&&e.target.classList.contains('switchThumb'))window.slides.push(e.target.closest('[role=switch]')?.getAttribute('aria-label'))
    })
  })
  const slides=async()=>{
    await page.waitForTimeout(280)
    return page.evaluate(()=>window.slides.splice(0))
  }
  await click('Loot queue')
  assert.deepEqual(await slides(),[],'Switches must open in their saved positions')
  const boe=screen.getByRole('switch',{name:'Skip BoE gear'})
  await boe.click()
  assert.deepEqual(await slides(),['Skip BoE gear'],'Only the clicked thumb should move')
  await page.emulateMedia({reducedMotion:'reduce'})
  await boe.click()
  assert.deepEqual(await slides(),[])
  assert.deepEqual(errors,[])
  console.log('PASS Stable filter page, animated toggle click, reduced motion')
} finally { await browser.close() }
