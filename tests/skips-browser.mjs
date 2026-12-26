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
  const tab=name=>screen.locator('.navLink[aria-label="'+name+'"]').click()
  const label=text=>screen.getByText(text,{exact:true})
  const click=text=>label(text).first().click()
  const paste=screen.getByLabel('Import text',{exact:true})
  const editor=screen.getByLabel('Items to always skip',{exact:true})
  const manage=async()=>{
    await tab('Settings')
    await click('Loot queue')
    await click('Edit as list')
  }
  const savedRow=id=>screen.locator('.Button').filter({hasText:'#'+id})
  const protectedRows=async()=>{
    const row=id=>screen.locator('.Button').filter({hasText:'#'+id})
    await row(2835).getByText(/Never skipped, Hard reserve/).waitFor()
    await row(18832).getByText('Never skipped, 3 wishes',{exact:true}).waitFor()
  }
  const apply=async()=>{
    await label('Check the list').waitFor()
    await click('Save list')
    await label('Send drops to the council').waitFor()
  }
  const copyCurrent=async expected=>{
    await click('Edit as list')
    assert.equal(await editor.inputValue(),'')
    await click('Show saved')
    assert.equal(await editor.inputValue(),expected)
  }
  const screenshot=async name=>{
    if(process.argv[3])await screen.screenshot({path:process.argv[3]+name+'.png'})
  }
  try{
    await page.locator('[data-run="sample"]').click()
    await tab('Import')
    const code=JSON.stringify({hardreserves:[{id:17103}]})
    await paste.fill(code)
    await manage()
    assert.equal(await editor.inputValue(),'')
    const draft='18832, 17075\n2835'
    await editor.fill(draft)
    await tab('Import')
    assert.equal(await paste.inputValue(),code)
    await manage()
    assert.equal(await editor.inputValue(),draft)
    await screenshot('editor')

    await click('Add')
    await label('Check the list').waitFor()
    await protectedRows()
    await label('#17075').waitFor()
    await screenshot('preview')
    await click('Back to list')
    assert.equal(await editor.inputValue(),draft)
    await click('Add')
    await apply()
    await savedRow(2835).getByText('Kept: Hard reserve',{exact:true}).waitFor()
    await savedRow(18832).getByText('Kept: 3 wishes',{exact:true}).waitFor()
    await label('Skipped').waitFor()
    await screenshot('applied')
    await copyCurrent('2835, 17075, 18832')

    await editor.fill('2835, 18832')
    await click('Remove')
    await apply()
    await copyCurrent('17075')
    await editor.fill('17103, 18832')
    await click('Replace list')
    await label('#17075').waitFor()
    await label('#17103').waitFor()
    await screenshot('replace')
    await apply()
    await copyCurrent('17103, 18832')
    await tab('Import')
    assert.equal(await paste.inputValue(),code)
    assert.deepEqual(errors,[])
    console.log('PASS offline Studio skip drafts, protected items, add, remove, replace and copy current')
  }catch(e){console.error(errors,await screen.innerText());throw e}
}finally{await browser.close()}
