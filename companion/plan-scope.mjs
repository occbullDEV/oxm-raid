// A file tag is a continuity check for accidental replacements, not authentication.
// Keep plain exports distinct from malformed tags and compare the entire digest.
export function planScope(plan){
  if(!plan || typeof plan!=='object')throw Error('Missing assignment data.')
  // Standard website exports carry the instance but no split ID. A named
  // download instead has a hash covering both the instance and the split.
  if(plan.scope==='raid' && Object.hasOwn(plan,'raidInstance')){
    if(typeof plan.raidInstance!=='string' || !plan.raidInstance.trim() || plan.raidInstance.length>100 ||
       !Array.isArray(plan.assignments) || plan.assignments.some(a=>a?.raidInstance!=null && a.raidInstance!==plan.raidInstance))
      throw Error('The raid instance is missing or inconsistent. Download a fresh plan from OXM.')
    if(!Object.hasOwn(plan,'fileScope'))return 'raid:'+plan.raidInstance
  }
  if(!Object.hasOwn(plan,'fileScope'))return 'plain'
  if(typeof plan.fileScope!=='string'||!/^[a-f0-9]{64}$/.test(plan.fileScope)||
      plan.version!==3||plan.scope!=='raid'||plan.addon!==1||plan.incomplete!==0)
    throw Error('Invalid raid or split tag. Download a fresh plan from OXM.')
  return plan.fileScope
}
