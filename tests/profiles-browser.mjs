// Exercise the host and guest views through the packaged Studio's settings widgets.
import {chromium} from 'playwright-core'
import assert from 'node:assert/strict'

const browser=await chromium.launch({executablePath:process.argv[2],headless:true})
try {
  const page=await browser.newPage({viewport:{width:1276,height:733},reducedMotion:'reduce'})
  const errors=[]
  page.on('pageerror',e=>errors.push(String(e)))
  page.on('console',e=>{if(e.type()==='error')errors.push(e.text())})
  await page.route(/^https?:/,route=>route.abort())
  page.setDefaultTimeout(12000)
  await page.goto(new URL('../OXM-Raid-Lab.html',import.meta.url).href)
  const screen=page.locator('#screen'), seats=page.locator('#seats button')
  const label=text=>screen.getByText(text,{exact:true}).first()
  const click=text=>label(text).click()
  const field=screen.getByRole('textbox',{name:'Council profile code'})
  const draft=screen.getByRole('textbox',{name:'Import text'})
  const base='OXR-RULES:1:000000000:0', example='OXR-RULES:1:011110101:60'
  async function open(){
    await click('Loot')
    await click('Settings')
    await click('Council profiles')
  }
  async function capture(view){
    await page.evaluate(()=>document.fonts.ready)
    if(process.argv[3])await screen.screenshot({path:process.argv[3]+view+'.png'})
    const clipped=await screen.locator('.font').evaluateAll(nodes=>
      nodes.filter(n=>n.clientWidth && n.scrollWidth>n.clientWidth+1).map(n=>n.textContent))
    assert.deepEqual(clipped,[],view+' has clipped text')
  }
  try {
    for(const [profile,guest] of [['16001','Kato Dawn'],['20506','Moon']]){
      if(profile!=='16001')await page.selectOption('#build',profile)
      await seats.nth(2).getByText(guest,{exact:true}).waitFor()
      const suffix=profile==='16001'?'':'-tbc'
      await open()
      await click('Save 1')
      await click('Copy my rules')
      assert.equal(await field.evaluate(e=>e.value.slice(e.selectionStart,e.selectionEnd)),base)
      await field.fill(example)
      assert.equal(await screen.getByText('Code selected.',{exact:false}).count(),0)
      await capture('list'+suffix)
      await click('Compare code')
      await label('60 sec').waitFor()
      await capture('diff'+suffix)
      await click('Back')
      assert.equal(await field.inputValue(),example)
      await field.fill('OXR-RULES:2:0000000001:0')
      await click('Compare code')
      await label('Vote before seeing results').waitFor()
      await label('1 change').waitFor()
      await capture('vote-first'+suffix)
      await click('Back')
      await field.fill('unfinished')
      await click('Import')
      await draft.fill(example+'\n'+base)
      await click('Check code')
      await label('Paste one complete council profile code on its own.').waitFor()
      await draft.fill(example)
      await click('Check code')
      await click('Apply profile')
      await click('Confirm apply')
      assert.equal(await field.inputValue(),'unfinished')
      await click('Compare 1')
      await screen.getByText('The whole raid will see votes, notes and gear.').first().waitFor()
      await capture('public'+suffix)
      await click('Back')
      await click('Import')
      assert.equal(await draft.inputValue(),example)
      await click('Check code')
      await label('No changes').waitFor()
      assert.equal(await label('Apply profile').count(),0)
      await seats.nth(2).click()
      await open()
      await click('Copy my rules')
      assert.equal(await field.inputValue(),base)
      await field.fill(example)
      await click('Compare code')
      await screen.getByText('Only your own rules change.').first().waitFor()
      await capture('guest'+suffix)
    }
    assert.deepEqual(errors,[])
    console.log('PASS Studio Forever and TBC council profiles, clipboard, isolated drafts, guest scope and privacy warning')
  }catch(error){console.error(errors,await screen.innerText());throw error}
}finally{await browser.close()}
