// Studio's Plan file: watches a plan saved on disk, refuses another raid's plan, stages and publishes updates.
// Chrome's file chooser is replaced; the file is a variable of this test.
import {chromium} from 'playwright-core'
import {readFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {pathToFileURL} from 'node:url'
import assert from 'node:assert/strict'
const sample={...JSON.parse(Buffer.from(readFileSync('tests/v3.txt','utf8').trim().slice(4),'base64')),fileScope:'a'.repeat(64)}
delete sample.splitScope
const encode=data=>'OXM:'+Buffer.from(JSON.stringify(data)).toString('base64')
const text=encode(sample)
const swapped=structuredClone(sample)
const [first,second]=swapped.assignments[0].sections[0].slots
;[first.player,second.player]=[second.player,first.player]
const updated=encode(swapped)
let file=text
const browser=await chromium.launch({executablePath:process.argv[2],headless:true})
try{
  const context=await browser.newContext({viewport:{width:950,height:930}})
  const errors=[]
  context.on('request',req=>{if(/^https?:/.test(req.url()))errors.push('network request')})
  const studio=await context.newPage()
  studio.setDefaultTimeout(15000)
  studio.on('pageerror',err=>{errors.push(err.message);console.error(err.message)})
  await studio.goto(pathToFileURL(resolve('OXM-Raid-Lab.html')).href)
  await studio.locator('#planOpen').click()
  await studio.exposeFunction('readSample',()=>file)
  await studio.evaluate(()=>{
    window.showOpenFilePicker=async()=>[{name:'OXM-Raid.txt',getFile:async()=>new File([await window.readSample()],'OXM-Raid.txt')}]
  })
  await studio.locator('#planPick').click()
  await studio.locator('#planOpen[data-state="new"]').waitFor({state:'attached'})
  const otherSplit='OXM:'+Buffer.from(JSON.stringify({...sample,fileScope:'b'.repeat(64)})).toString('base64')
  file=otherSplit
  await studio.locator('#planStage').click()
  await studio.locator('#planInfo').filter({hasText:/raid or split changed/i}).waitFor()
  assert(await studio.locator('#planStage').isDisabled())
  assert(await studio.locator('#planFile').isVisible())
  file=text
  await studio.locator('#planWatch').check()
  const action=name=>studio.getByRole('button',{name,exact:true}).click()
  async function publish(){
    await studio.locator('#planStage').click()
    await action('Open update')
    await action('Use it')
    await action('Send to raid')
    await action('Confirm')
    await studio.locator('#screen').getByText(/3 \/ 3 synced/).first().waitFor()
  }
  await publish()
  file=updated
  await studio.locator('#planOpen[data-state="new"]').click()
  await publish()
  await studio.locator('#seats button').nth(1).click()
  await action('Plan')
  await studio.locator('#screen').getByText(/YOU/).first().waitFor()
  assert.deepEqual(errors,[])
  console.log('PASS Studio plan file: another raid blocked on staging, recovery, two manual publishes, 3 / 3 synced and YOU')
}finally{await browser.close()}
