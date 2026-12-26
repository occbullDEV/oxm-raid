// Exercise the packaged Studio with five master drops, including identical copies.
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
  const drill=page.getByRole('button',{name:'Queue several votes',exact:true})
  const label=text=>screen.getByText(text,{exact:true})
  const click=text=>label(text).first().click()
  const screenshot=async name=>{
    if(process.argv[3])await screen.screenshot({path:process.argv[3]+name+'.png'})
  }
  const picker=async (...order)=>{
    await label('Next vote').waitFor()
    assert.equal(await label('Slot 1').count(),0)
    for(const slot of [2,3,4,5]){
      const row=screen.locator('.click').filter({has:page.getByText('Slot '+slot,{exact:true})})
      const pos=order.indexOf(slot)+1
      await row.getByText(pos?'Remove':'Add',{exact:true}).waitFor()
      if(pos)await row.getByText(pos===1?'1 · Next':String(pos),{exact:true}).waitFor()
    }
  }
  const ready=async (...order)=>{
    await label('Start next vote').waitFor()
    assert.equal(await label('Start vote').count(),5)
    for(const [i,slot] of order.entries()){
      await label((i===0?'Next #':(i+1)+' · Slot ')+slot).first().waitFor()
    }
  }
  try{
    await page.locator('#seats button').nth(2).waitFor()
    await drill.click()
    await label('Queue next').waitFor()
    assert.match(await screen.textContent(),/Brutality Blade\s*Slot 1\s*\//)
    await click('Queue next')
    await picker()
    await click('Slot 3')
    await picker(3)
    await click('Slot 2')
    await picker(3,2)
    await click('Slot 3')
    await picker(2)
    await click('Queue all')
    await picker(2,3,4,5)
    await click('Clear queue')
    await picker()
    await click('Slot 3')
    await click('Queue all')
    await picker(3,2,4,5)
    await screenshot('picker')
    await click('Back to loot')
    await label('Next slot 3').waitFor()
    assert.match(await screen.textContent(),/Brutality Blade\s*Slot 1\s*\//)
    await drill.click()
    await page.locator('#activity').filter({hasText:'Existing work kept'}).waitFor()
    await click('Next slot 3')
    await picker(3,2,4,5)
    await click('Back to loot')
    await click('Cancel')
    await ready(3,2,4,5)
    await screenshot('ready')
    await click('Clear next')
    await ready(2,4,5)
    await click('Start next vote')
    await label('Next slot 4').waitFor()
    assert.match(await screen.textContent(),/Azuresong Mageblade\s*Slot 2\s*\//)
    await screenshot('active')
    await click('Cancel')
    await ready(4,5)
    assert.deepEqual(errors,[])
    console.log('PASS offline Studio vote order, toggle, append all, clear, cancel and manual start')
  }catch(e){console.error(errors,await screen.innerText());throw e}
}finally{await browser.close()}
