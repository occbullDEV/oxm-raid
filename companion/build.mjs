import {readFileSync,writeFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
const read=name=>readFileSync(new URL(name,import.meta.url))
const source=name=>read(name).toString().replaceAll('\r','')
const classes=Object.fromEntries([...source('../OXMRaid/Theme.lua').split('classes={')[1].split('}')[0].matchAll(/([A-Z]+)="([a-f0-9]{6})"/g)].map(m=>m.slice(1)))
const quality=[...source('../OXMRaid/Widgets.lua').split('local quality={')[1].split('}')[0].matchAll(/"([a-f0-9]{6})"/g)].map(m=>m[1])
if(!classes.WARRIOR||!quality[5]) throw Error('Missing palette')
const code='(()=>{\n"use strict";\nconst palette='+JSON.stringify({classes,quality})+';\n'+['awards.mjs','session.mjs','ui.mjs'].map(p=>source(p).replace(/^import .*$/gm,'').replace(/^export /gm,'')).join('\n')+'\n})()'
if(/<\/script/i.test(code)) throw Error('Embedded script delimiter')
const page=source('index.html').replace('@FONT@',read('../OXMRaid/Fonts/Manrope-SemiBold.ttf').toString('base64'))
  .replace('@HASH@',createHash('sha256').update(code).digest('base64')).replace('@CODE@',()=>code)
  .replace('</body>',()=>'<template id="manrope-license">'+source('../OXMRaid/Fonts/Manrope-OFL.txt').replaceAll('&','&amp;').replaceAll('<','&lt;')+'</template></body>')
writeFileSync(new URL('../OXM-Loot-Companion.html',import.meta.url),page)
