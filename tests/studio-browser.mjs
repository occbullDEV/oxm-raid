// The studio around the addon: scenario list, search, keys, views, sizes and tooltips.
import {chromium} from 'playwright-core'
import assert from 'node:assert/strict'

const browser=await chromium.launch({executablePath:process.argv[2],headless:true})
try{
  const page=await browser.newPage({viewport:{width:1440,height:900}})
  const errors=[]
  page.on('pageerror',e=>errors.push(String(e)))
  page.on('console',e=>{if(e.type()==='error')errors.push(e.text())})
  await page.route(/^https?:/,route=>route.abort())
  page.setDefaultTimeout(12000)
  await page.goto(new URL('../OXM-Raid-Lab.html',import.meta.url).href)
  const seats=page.locator('#seats button'),activity=page.locator('#activity')
  const run=key=>page.locator('[data-run="'+key+'"]')
  const pressed=i=>page.locator('#seats button[aria-pressed=true]').nth(0).evaluate((el,i)=>[...el.parentElement.children].indexOf(el)===i,i)
  const ready=()=>page.locator('#screen .Frame').first().waitFor()
  await seats.nth(2).waitFor()
  await ready()

  // No page scroll, and the whole window stays inside the stage.
  for(const [width,height] of [[1100,800],[1440,900],[1920,1080],[2560,1440]]){
    await page.setViewportSize({width,height})
    await page.waitForFunction(()=>{
      const a=document.querySelector('#screen').getBoundingClientRect(),b=document.querySelector('#stage').getBoundingClientRect()
      return a.left>=b.left&&a.right<=b.right&&a.top>=b.top&&a.bottom<=b.bottom
    })
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth&&document.documentElement.scrollHeight<=innerHeight),width+' scrolls')
    assert.equal(await page.evaluate(()=>[...document.querySelectorAll('header>*,.toolbar>*,#sizes')].every(el=>el.getBoundingClientRect().right<=innerWidth)),true,width+' cuts off a control')
  }
  const wide=n=>page.waitForFunction(n=>Math.round(document.querySelector('#screen').getBoundingClientRect().width)===n,n)
  await wide(1234) // 1:1 when it fits
  await page.setViewportSize({width:1440,height:900})
  await page.getByRole('button',{name:'125%',exact:true}).click()
  await wide(1543)
  await page.locator('#sizes [data-size=fit]').click()
  await page.locator('#backdrop').uncheck()
  assert.equal(await page.locator('main').getAttribute('data-backdrop'),'off')

  // Every action has a name and a description, once.
  const actions=await page.locator('[data-run]').evaluateAll(nodes=>nodes.map(b=>[b.dataset.run,b.textContent.trim(),document.getElementById(b.getAttribute('aria-describedby'))?.textContent]))
  assert.equal(new Set(actions.map(row=>row[0])).size,actions.length)
  for(const [key,name,text] of actions)assert(name&&text,key+' needs a name and a description')

  // Search and keys.
  await page.keyboard.press('/')
  await page.keyboard.type('soft reserves')
  assert.equal(await page.locator('#scenes .scene:visible').count(),1)
  await page.keyboard.press('Enter')
  assert.equal(await run('reserves').getAttribute('aria-current'),'true')
  await page.locator('#seats [data-waiting]:not([data-waiting=""])').first().waitFor()
  await page.locator('#find').fill('expired rules')
  await page.locator('#conditions[open]').waitFor()
  await run('expiredRules').waitFor()
  await page.keyboard.press('Escape')
  assert.equal(await page.locator('#conditions[open]').count(),0)
  await page.keyboard.press('2')
  assert.equal(await page.locator('#find').inputValue(),'2','typing in the search never switches players')
  await page.keyboard.press('Escape')
  await page.keyboard.press('Escape')
  await page.keyboard.press('3')
  assert(await pressed(2))
  await page.keyboard.press('1')
  assert(await pressed(0))

  // A refused scenario offers a fresh start.
  await run('council').click()
  await activity.filter({hasText:'Start over'}).waitFor()
  assert.equal(await run('council').getAttribute('aria-current'),null)
  await page.locator('#retry').click()
  await page.locator('[data-run=council][aria-current]').waitFor()
  assert.equal(await page.locator('#retry').isVisible(),false)

  // Tooltip: ours, not the browser's, and the title attribute stays put.
  const tipped=page.locator('#screen .click[title]:not([title=""]):visible').first()
  const title=await tipped.getAttribute('title')
  await tipped.hover()
  await page.locator('#tip').waitFor()
  assert((await page.locator('#tip').boundingBox()).width<=320)
  assert.equal(await tipped.getAttribute('title'),title)
  assert.equal(await tipped.evaluate(el=>{const b=el.getBoundingClientRect();return document.elementFromPoint(b.x+b.width/2,b.y+b.height/2).title}),'')
  await page.locator('#find').hover()
  await page.locator('#tip').waitFor({state:'hidden'})

  // Side by side is live and opens a player.
  await page.getByRole('button',{name:'Side by side',exact:true}).click()
  await page.waitForFunction(()=>[...document.querySelectorAll('#all .miniPicture')].every(el=>el.textContent.includes('Brutality Blade')))
  await page.locator('#all button.tile').nth(1).click()
  assert(await pressed(1))
  assert(await page.locator('#screen').isVisible())

  // Screens: every page has a picture, and a card opens the page.
  await page.getByRole('button',{name:'Screens',exact:true}).click()
  await page.waitForFunction(()=>[...document.querySelectorAll('#screens .miniPicture')].every(el=>el.childElementCount),null,{timeout:30000})
  assert.deepEqual(await page.locator('#screens .card[data-found=false] strong').allTextContents(),[],'A button that leads to this page was renamed. Update press in lab/studio.js')
  await page.locator('#screens .card').filter({hasText:'Award history'}).click()
  await page.locator('#screen .navLink[aria-label=History][aria-current=page]').waitFor()

  // Start over, also while a change of client is still loading.
  await page.keyboard.press('r')
  await page.locator('#build').selectOption('bandalar')
  await seats.nth(1).getByText('Briar',{exact:true}).waitFor()
  await seats.nth(2).waitFor()
  assert.equal(await seats.count(),3)
  assert.equal(await page.locator('#scenes [aria-current]').count(),0)
  assert.deepEqual(errors,[])
  console.log('PASS Studio sizes, search, keys, fresh start, tooltip, side by side and screens')
}finally{await browser.close()}
