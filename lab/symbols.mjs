// Drawn for this addon at 24 units, 1.7 unit stroke. No icon font.
// map, history and play reuse coordinates from Lucide (ISC): OXMRaid/Media/Lucide-LICENSE.txt
const paths={
  'focus-ring':['M12 0A12 12 0 1 1 11.99 0ZM12 2A10 10 0 1 0 12.01 2Z','M12 0A12 12 0 1 1 11.99 0ZM12 2A10 10 0 1 0 12.01 2Z'],
  'class-ring':['M12 0A12 12 0 1 1 11.99 0ZM12 1A11 11 0 1 0 12.01 1Z',''],
}
// Outline set. Internal negative space has to survive at 16 game pixels.
const line={
  settings:'M3 5h4m4 0h10M3 12h10m4 0h4M3 19h4m4 0h10M11 5a2 2 0 1 1-4 0 2 2 0 1 1 4 0M17 12a2 2 0 1 1-4 0 2 2 0 1 1 4 0M11 19a2 2 0 1 1-4 0 2 2 0 1 1 4 0',
  swords:'M4 20l5-5m-4-3 7 7M7 14 17 4l4-1-1 4-10 10M4 9l-1-6 5 1 2 2m4 10 5 5m-5-3 5-5m-4-2 2 2',
  map:'M3 5l6-2 6 3 6-2v15l-6 2-6-3-6 2zM9 3v15M15 6v15',
  'list-ordered':'M8 5h13M8 12h10M8 19h8M2 5l1 1 2-2M2 12l1 1 2-2M2 19l1 1 2-2',
  history:'M3 5v5h5M3 10a9 9 0 1 1 1 7M12 7v5l4 2',
  'clipboard-paste':'M9 5H5v16h14V5h-4M9 3h6v4H9zM12 10v7m-3-3 3 3 3-3',
  vote:'M7 13 3 16v5h18v-5l-4-3M4 16h16M8 8l4 4 8-9',
  inbox:'M3 11l1-4 3-3h10l3 3 1 4v9H3zM3 11h7m4 0h7M10 10h4v4h-4zM7 5v5m10-5v5M7 13v6m10-6v6',
  'badge-check':'M12 2l9 4-2 10-7 6-7-6L3 6zM8 11l3 3 5-5',
  handshake:'M2 7h18l-4-4M22 17H4l4 4',
  dices:'M12 2l10 6v9l-10 5-10-5V8zM2 8l10 5 10-5M12 13v9M12 7h.2M6 12v.4m2 3v.4m10-3v.4',
  backpack:'M8 6V3h8v3M5 8l3-2h8l3 2 2 12H3zM7 20v-6h10v6M9 10h6',
  users:'M14 8a4 4 0 1 1-8 0 4 4 0 1 1 8 0zM3 20v-2q0-4 7-4t7 4v2M17 5a4 4 0 0 1 0 7m2 3q3 1 3 4',
  'refresh-cw':'M21 5v5h-5M3 19v-5h5M3 9a9 9 0 0 1 17-1M21 15a9 9 0 0 1-17 1',
  'arrow-up-from-line':'M3 15v5h18v-5M12 15V3m-5 5 5-5 5 5',
  'circle-user-round':'M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0M15 9a3 3 0 1 1-6 0 3 3 0 1 1 6 0M6 18q6-8 12 0',
  'chevron-left':'M15 5l-7 7 7 7','chevron-right':'M9 5l7 7-7 7',
  crosshair:'M20 12a8 8 0 1 1-16 0 8 8 0 1 1 16 0M12 1v6m0 10v6M1 12h6m10 0h6',
  x:'M5 5l14 14m0-14L5 19',
  trophy:'M6 3h12v5q0 7-6 7T6 8zM6 5H2q0 7 5 7m11-7h4q0 7-5 7M12 15v5m-5 1h10',
  radio:'M9 12a3 3 0 1 0 6 0 3 3 0 1 0-6 0M7 7q-4 5 0 10M17 7q4 5 0 10M4 4q-6 8 0 16M20 4q6 8 0 16',
  'square-stack':'M2 7l10-5 10 5-10 5zM2 12l10 5 10-5M2 17l10 5 10-5',
  send:'M2 10l20-8-8 20-4-8zM10 14 22 2',play:'M6 3l14 9-14 9z',
  shield:'M12 2l9 4-2 10-7 6-7-6L3 6z',
}
export const symbols=Object.fromEntries([...Object.entries(paths).map(([key,[silver,amber]])=>[key,
  `<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 24 24" fill-rule="evenodd"><path fill="${key==='focus-ring'?'#ffda66':'#e4e6eb'}" d="${silver}"/></svg>`]),
 ...Object.entries(line).map(([id,path])=>[id,`<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 24 24"><path d="${path}" fill="none" stroke="#c5cbd2" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>`])])
