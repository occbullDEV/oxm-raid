// Verify both local deliveries and item routes through the packaged Studio's actual Lua widgets.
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
  const dialog=screen.getByRole('dialog')
  const seats=page.locator('#seats button')
  const drill=page.getByRole('button',{name:'Bank and disenchant',exact:true})
  const hint=text=>page.locator('#activity').filter({hasText:text}).waitFor()
  const rotate=screen.getByRole('switch',{name:'Take turns',exact:true})
  const label=text=>screen.getByText(text,{exact:true})
  const click=text=>label(text).first().click()
  const confirm=()=>dialog.getByRole('button',{name:'Confirm',exact:true}).click()
  async function checkOrder(first,second,de,mode){
    const rows=purpose=>screen.locator('.Button').filter({has:page.getByText(purpose,{exact:true})})
    const bank=rows('Guild bank'),disenchant=rows('Disenchant')
    assert.equal(await bank.count(),2)
    assert.equal(await disenchant.count(),1)
    for(const [row,player,position,status] of [
      [bank.nth(0),first,'#1 '+mode,'First available'],
      [bank.nth(1),second,'#2 '+mode,'Available'],
      [disenchant,de,'#1 Fixed','First available']
    ]){
      await row.getByText(player,{exact:true}).waitFor()
      await row.getByText(position,{exact:true}).waitFor()
      await row.getByText(status,{exact:true}).waitFor()
    }
  }
  async function checkRoutes(screenshot){
    const field=screen.getByLabel('Item ID or link to route',{exact:true})
    const row=id=>screen.locator('.Button').filter({hasText:'#'+id})
    const saved=(id,purpose)=>row(id).getByText(purpose,{exact:true}).waitFor()
    await click('Item routes')
    await saved(17103,'Guild bank')
    await click('Add item')
    await field.fill('2835, 2836')
    await click('Guild bank')
    assert.equal(await field.inputValue(),'2835, 2836')
    await field.fill('2835')
    await click('Guild bank')
    await saved(2835,'Guild bank')
    assert.equal(await row(2836).count(),0)

    await click('Add item')
    await field.fill('#2835')
    await click('Disenchant')
    assert.equal(await field.inputValue(),'#2835')
    await field.fill('|cffa335ee|Hitem:18832:0:0:0:0:0:0:0|h[Brutality Blade]|h|r')
    await click('Disenchant')
    await saved(18832,'Disenchant')
    await saved(2835,'Guild bank')
    await screenshot('item-routes')

    await row(18832).click()
    await click('Guild bank')
    await saved(18832,'Guild bank')
    await row(2835).click()
    await click('Remove')
    await saved(18832,'Guild bank')
    assert.equal(await row(2835).count(),0)
    await row(18832).click()
    await click('Remove')
    await label('Add item').waitFor()
    assert.equal(await row(18832).count(),0)
    await click('Bank / disenchant')
  }
  async function run(profile,bank,de){
    const screenshot=async name=>{
      if(process.argv[3])await screen.screenshot({path:process.argv[3]+name+(profile==='16001'?'':'-tbc')+'.png'})
    }
    if(profile!=='16001')await page.selectOption('#build',profile)
    await seats.nth(2).getByText(de,{exact:true}).waitFor()
    await drill.click()
    await label('Start vote').first().waitFor()
    assert.equal(await label('Start vote').count(),2)
    for(const [slot,action,name,reason,shot] of [
      [1,'Review bank',bank,'Guild bank','bank'],
      [2,'Review disenchant',de,'Disenchant','de']
    ]){
      await click('Start vote')
      await screen.getByText(new RegExp('Slot '+slot+'\\s*/')).first().waitFor()
      if(slot===1)await screenshot('round')
      await click('Bank / disenchant')
      await label(action).first().waitFor()
      assert.equal(await label('Item routes').count(),0)
      if(slot===1){
        await screen.getByText(/Item route suggests Guild bank/).first().waitFor()
        await hint('Edit bank')
        await checkOrder(bank,de,de,'Fixed')
        await click('Edit bank')
        await hint('Turn on Take turns')
        assert.equal(await rotate.getAttribute('aria-checked'),'false')
        await screenshot('rotation-off')
        await rotate.click()
        assert.equal(await rotate.getAttribute('aria-checked'),'true')
        await hint('Done → Review bank')
        await screenshot('rotation-on')
        await click('Done')
        await checkOrder(bank,de,de,'Take turns')
        await screenshot('handoffs')
        await click(action)
        await dialog.getByRole('button',{name:'Back',exact:true}).click()
        await label(action).first().waitFor()
        assert.equal(await label('Check it').count(),0)
        await checkOrder(bank,de,de,'Take turns')
      }else{
        await checkOrder(de,bank,de,'Take turns')
        await screenshot('next-bank')
      }
      await click(action)
      await dialog.getByText('Only in your History. Not sent to oxm.gg.').waitFor()
      assert((await dialog.textContent()).includes(name))
      await screenshot(shot)
      // Confirm directly. The resulting delivery must already have the right reason.
      await confirm()
      if(slot===1){
        await hint('This moves the bank list on.')
        await click('Settings')
        await click('Awards')
        await click('Guild bank and disenchant')
        await checkOrder(bank,de,de,'Take turns')
        await screenshot('pending-bank')
        await click('Loot')
      }
      await click('Check it')
      await dialog.getByText('From slot '+slot,{exact:false}).first().waitFor()
      const delivery=await dialog.textContent()
      assert(delivery.includes(name)&&delivery.includes(reason)&&delivery.includes('Only in your History'),delivery)
      await confirm()
      assert.equal(await label('Start vote').count(),2-slot)
      if(slot===1)await hint(de+' is next for the bank.')
    }

    await click('History')
    await click('Saved awards')
    await click('Bank and disenchant')
    await label('2 awards').waitFor()
    for(const [player,reason] of [[bank,'Guild bank'],[de,'Disenchant']]){
      await label(player).first().waitFor()
      await label(reason).first().waitFor()
    }
    await screenshot('history')
    await click('Loot')
    await click('Settings')
    await click('Awards')
        await click('Guild bank and disenchant')
    await label('Edit bank').first().waitFor()
    await label('Edit disenchant').first().waitFor()
    await checkOrder(de,bank,de,'Take turns')
    await screenshot('settings')
    await click('Edit bank')
    await label('Done').first().waitFor()
    assert.equal(await rotate.getAttribute('aria-checked'),'true')
    await screenshot('edit')
    await click('Done')
    await drill.click()
    await hint('Existing work kept')
    await label('Edit bank').first().waitFor()
    await checkRoutes(screenshot)
    await checkOrder(de,bank,de,'Take turns')
  }
  try{
    await seats.nth(2).waitFor()
    await seats.nth(1).click()
    await screen.locator('.navLink[aria-label="Import"]').click()
    const draft=screen.getByLabel('Import text',{exact:true})
    await draft.fill('Unfinished import')
    await drill.click()
    await hint('Existing work kept')
    assert.equal(await draft.inputValue(),'Unfinished import')

    await page.reload()
    await run('16001','Mira Stone','Kato Dawn')
    await run('20506','Kato','Moon')
    assert.deepEqual(errors,[])
    console.log('PASS offline Studio Forever and TBC bank rotation after verification, disenchant, local history, recipient settings and item routes')
  }catch(e){console.error(errors,await screen.innerText());throw e}
}finally{await browser.close()}
