// Original vector scenery and sample item artwork for the offline preview.
const iconPaths = {
  snowflake:
    '<path d="m10 20-1.25-2.5L6 18" /><path d="M10 4 8.75 6.5 6 6" /><path d="m14 20 1.25-2.5L18 18" /><path d="m14 4 1.25 2.5L18 6" /><path d="m17 21-3-6h-4" /><path d="m17 3-3 6 1.5 3" /><path d="M2 12h6.5L10 9" /><path d="m20 10-1.5 2 1.5 2" /><path d="M22 12h-6.5L14 15" /><path d="m4 10 1.5 2L4 14" /><path d="m7 21 3-6-1.5-3" /><path d="m7 3 3 6h4" />',
  layers:
    '<path d="M12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83z" /><path d="M2 12a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 12" /><path d="M2 17a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 17" />',
  crosshair:
    '<circle cx="12" cy="12" r="10" /><line x1="22" x2="18" y1="12" y2="12" /><line x1="6" x2="2" y1="12" y2="12" /><line x1="12" x2="12" y1="6" y2="2" /><line x1="12" x2="12" y1="22" y2="18" />',
  wallet:
    '<path d="M19 7V4a1 1 0 0 0-1-1H5a2 2 0 0 0 0 4h15a1 1 0 0 1 1 1v4h-3a2 2 0 0 0 0 4h3a1 1 0 0 0 1-1v-2a1 1 0 0 0-1-1" /><path d="M3 5v14a2 2 0 0 0 2 2h15a1 1 0 0 0 1-1v-4" />',
  'settings-2':
    '<path d="M14 17H5" /><path d="M19 7h-9" /><circle cx="17" cy="17" r="3" /><circle cx="7" cy="7" r="3" />',
  bookmark:
    '<path d="M17 3a2 2 0 0 1 2 2v15a1 1 0 0 1-1.496.868l-4.512-2.578a2 2 0 0 0-1.984 0l-4.512 2.578A1 1 0 0 1 5 20V5a2 2 0 0 1 2-2z" />',
  bell: '<path d="M10.268 21a2 2 0 0 0 3.464 0" /><path d="M3.262 15.326A1 1 0 0 0 4 17h16a1 1 0 0 0 .74-1.673C19.41 13.956 18 12.499 18 8A6 6 0 0 0 6 8c0 4.499-1.411 5.956-2.738 7.326" />',
  minus: '<path d="M5 12h14" />',
  'chevron-right': '<path d="m9 18 6-6-6-6" />',
  'chevrons-up-down': '<path d="m7 15 5 5 5-5" /><path d="m7 9 5-5 5 5" />',
  'arrow-up-down':
    '<path d="m21 16-4 4-4-4" /><path d="M17 20V4" /><path d="m3 8 4-4 4 4" /><path d="M7 4v16" />',
  search: '<path d="m21 21-4.34-4.34" /><circle cx="11" cy="11" r="8" />',
  plus: '<path d="M5 12h14" /><path d="M12 5v14" />',
  x: '<path d="M18 6 6 18" /><path d="m6 6 12 12" />',
  check: '<path d="M20 6 9 17l-5-5" />',
  'trash-2':
    '<path d="M10 11v6" /><path d="M14 11v6" /><path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6" /><path d="M3 6h18" /><path d="M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2" />',
  copy: '<rect width="14" height="14" x="8" y="8" rx="2" ry="2" /><path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2" />',
  save: '<path d="M15.2 3a2 2 0 0 1 1.4.6l3.8 3.8a2 2 0 0 1 .6 1.4V19a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2z" /><path d="M17 21v-7a1 1 0 0 0-1-1H8a1 1 0 0 0-1 1v7" /><path d="M7 3v4a1 1 0 0 0 1 1h7" />',
  'circle-check': '<circle cx="12" cy="12" r="10" /><path d="m16 9-5.5 5.5L8 12" />',
  filter:
    '<path d="M10 20a1 1 0 0 0 .553.895l2 1A1 1 0 0 0 14 21v-7a2 2 0 0 1 .517-1.341L21.74 4.67A1 1 0 0 0 21 3H3a1 1 0 0 0-.742 1.67l7.225 7.989A2 2 0 0 1 10 14z" />',
  'scan-line':
    '<path d="M3 7V5a2 2 0 0 1 2-2h2" /><path d="M17 3h2a2 2 0 0 1 2 2v2" /><path d="M21 17v2a2 2 0 0 1-2 2h-2" /><path d="M7 21H5a2 2 0 0 1-2-2v-2" /><path d="M7 12h10" />',
  activity:
    '<path d="M22 12h-2.48a2 2 0 0 0-1.93 1.46l-2.35 8.36a.25.25 0 0 1-.48 0L9.24 2.18a.25.25 0 0 0-.48 0l-2.35 8.36A2 2 0 0 1 4.49 12H2" />',
  radio:
    '<path d="M16.247 7.761a6 6 0 0 1 0 8.478" /><path d="M19.075 4.933a10 10 0 0 1 0 14.134" /><path d="M4.925 19.067a10 10 0 0 1 0-14.134" /><path d="M7.753 16.239a6 6 0 0 1 0-8.478" /><circle cx="12" cy="12" r="2" />',
  sparkles:
    '<path d="M11.017 2.814a1 1 0 0 1 1.966 0l1.051 5.558a2 2 0 0 0 1.594 1.594l5.558 1.051a1 1 0 0 1 0 1.966l-5.558 1.051a2 2 0 0 0-1.594 1.594l-1.051 5.558a1 1 0 0 1-1.966 0l-1.051-5.558a2 2 0 0 0-1.594-1.594l-5.558-1.051a1 1 0 0 1 0-1.966l5.558-1.051a2 2 0 0 0 1.594-1.594z" /><path d="M20 2v4" /><path d="M22 4h-4" /><circle cx="4" cy="20" r="2" />',
  monitor:
    '<rect width="20" height="14" x="2" y="3" rx="2" /><line x1="8" x2="16" y1="21" y2="21" /><line x1="12" x2="12" y1="17" y2="21" />',
  smartphone: '<rect x="6" y="2" width="12" height="20" rx="2" ry="2" /><path d="M12 18h.01" />',
  'shopping-cart':
    '<path d="m2.05 2.05 1.099-.028a1 1 0 0 1 1.008.815l2.69 14.347A1 1 0 0 0 7.83 18H18" /><path d="M4.563 5h16.435a1 1 0 0 1 .981 1.204l-1.026 6.226A2 2 0 0 1 18.962 14H6.25" /><circle cx="18" cy="20" r="2" /><circle cx="8" cy="20" r="2" />',
  target: '<circle cx="12" cy="12" r="10" /><circle cx="12" cy="12" r="6" /><circle cx="12" cy="12" r="2" />',
  'rotate-ccw': '<path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8" /><path d="M3 3v5h5" />',
  'fast-forward':
    '<path d="M12 6a2 2 0 0 1 3.414-1.414l6 6a2 2 0 0 1 0 2.828l-6 6A2 2 0 0 1 12 18z" /><path d="M2 6a2 2 0 0 1 3.414-1.414l6 6a2 2 0 0 1 0 2.828l-6 6A2 2 0 0 1 2 18z" />',
  'circle-dot': '<circle cx="12" cy="12" r="1" /><circle cx="12" cy="12" r="10" />',
  'triangle-alert':
    '<path d="m21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3" /><path d="M12 9v4" /><path d="M12 17h.01" />',
}
function icon(name, size = 20) {
  return `<svg width="${size}" height="${size}" class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${iconPaths[name]}</svg>`
}
const gem = '<span class=gem aria-hidden=true></span>'
function scenery() {
  let seed = 23
  const rand = () => (seed = (seed * 16807) % 2147483647) / 2147483647
  let sky = ''
  for (let i = 0; i < 320; i++) {
    let x = rand() * 1600,
      y = rand() * 760
    sky += `<circle cx="${x}" cy="${y}" r="${rand() * 1.7 + 0.3}" opacity="${rand() * 0.75 + 0.2}" fill="#bafcff"/>`
    if (i % 11 === 0)
      sky += `<path fill="#fff" transform="translate(${x},${y})" d="M0-6 1-1 5 0 1 1 0 6-1 1-5 0-1-1Z"/>`
  }
  let forest = ''
  for (let k = 0; k < 4; k++)
    for (let x = -80; x < 1700; x += 10 + 9 * k + rand() * 12) {
      let h = (65 + rand() * 95) * (1 + k * 0.37)
      let y = 775 + k * 138 + Math.cos(x / 135 + k) * 40 - (155 * Math.abs(x - 800)) / 800
      forest += `<use href="#fir" transform="translate(${x},${y}) scale(${h / 200})" fill="${['#275589', '#1b3968', '#112951', '#091a39'][k]}"/>`
    }
  return `<svg viewBox="0 0 1600 1000" preserveAspectRatio="none" width="100%" height="100%">
  <defs>
   <linearGradient id="night" x2="0" y2="1"><stop stop-color="#081636"/><stop offset=".35" stop-color="#254780"/><stop offset=".63" stop-color="#69c8ed"/><stop offset=".8" stop-color="#506caa"/><stop offset="1" stop-color="#122146"/></linearGradient>
   <linearGradient id="veil"><stop stop-color="#11ebd8" stop-opacity="0"/><stop offset=".36" stop-color="#36ffe2" stop-opacity=".85"/><stop offset=".72" stop-color="#2ab2fc"/><stop offset="1" stop-color="#c586ff" stop-opacity=".12"/></linearGradient>
   <filter id="fog"><feGaussianBlur stdDeviation="32"/></filter>
   <path id="fir" d="M0-200 22-143 13-145 34-103 21-107 43-65 30-69 56-23 42-27 61 10 5 0 5 63H-5V1L-62 10-39-29-53-24-30-70-44-65-23-110-32-106-11-147-22-143Z"/>
  </defs>
  <path fill="url(#night)" d="M0 0H1600V1000H0Z"/>
  <g filter="url(#fog)"><path d="M-50 330Q180 17 490 95T1050 105Q1370 69 1620 -80L1610 8Q1300 211 890 161T-50 400Z" fill="url(#veil)" opacity=".72"/>
  <path d="M-100 45Q160 236 520 18T1000-30" stroke="url(#veil)" fill="none" stroke-width="49" opacity=".4"/>
  <path d="M1300 505Q1430 120 1700 135" stroke="url(#veil)" stroke-width="85" fill="none" opacity=".6"/></g>
  ${sky}
  <path fill="#678fce" d="M0 489 102 406 264 525 632 246 1000 558 1323 308 1600 490V1000H0Z"/>
  <path fill="#b4e1fc" d="M0 489 102 406 264 525 125 460 135 483 100 435 64 470 70 451ZM1323 308 1600 490 1480 435 1505 466 1350 379 1313 419 1299 368 1200 408Z"/>
  <path fill="#3869a8" d="M0 327 228 557 350 450 700 558 1240 412 1350 551 1557 315 1600 361V990H0Z"/>
  <path fill="#9ccdf9" d="M0 327 228 557 110 477 120 511 17 390 43 455 0 421ZM1350 551 1557 315 1600 361 1600 415 1564 376 1540 462 1510 412 1474 476 1482 442Z"/>
  <path fill="#254980" d="M0 387 174 611 365 694 1140 709 1390 526 1456 567 1600 442V1000H0Z"/>
  ${forest}</svg>`
}
const peaks = `<svg class="peaks" viewBox="0 0 300 130" preserveAspectRatio="none" aria-hidden="true">
<path fill="currentColor" opacity=".09" d="M0 34 83 105 145 60 162 78 213 27 238 48 258 26 300 76V130H0Z"/>
<path fill="currentColor" opacity=".19" d="m198 45 15-18 25 21-21-9 5 9-10-10-8 10Zm40 3 20-22 42 50-37-29 1 10-8-18Z"/>
<path fill="currentColor" opacity=".13" d="m0 89 58-19 57 39 61-19 24 14 73-43 27 16v53H0Z"/>
<path fill="currentColor" opacity=".18" d="m0 83 83 31 50-9 52 16 115-27v36H0Z"/>
<path fill="currentColor" d="m68 12 1.8 5L75 19l-5.2 1.5L68 26l-1.6-5.5L61 19l5.4-2Zm23 78 1 3 3 1-3 1-1 4-1-4-4-1 4-1Zm135-74 1 3 3 1-3 1-1 4-1-4-4-1 4-1Z"/>
<g fill="currentColor" opacity=".6"><circle cx="23" cy="24" r="2"/><circle cx="259" cy="97" r="2.2"/><circle cx="184" cy="12" r="1.6"/><circle cx="127" cy="108" r="1.6"/></g></svg>`
// Small collectible badges with a shared dark keyline.
function pet(kind) {
  const shape = {
    egg: `<path fill="#e33368" d="M32 3C19 3 7 27 7 39c0 12 9 22 25 22s25-10 25-22C57 27 45 3 32 3Z"/>
    <path fill="#ffb638" d="M7 34 17 41 32 29 47 41 57 34 56 48 46 54 32 44 17 54 8 47Z"/>
    <path fill="#fffb9b" stroke="#9c2c30" d="M32 14 36 23 46 24 38 31 40 41 32 36 24 41 26 31 18 24 28 23Z"/>
    <path stroke="white" d="M18 22q3-7 8-10"/><path stroke="#fff9ad" d="M47 6v12m-6-6h12M16 31v3m29 12v4"/>`,
    penguin: `<rect x="7" y="6" width="50" height="52" rx="14" fill="#222448"/><path fill="#fff" d="M10 44V29Q11 14 24 19L32 25 40 19Q53 14 54 29V44Q54 55 42 55H22Q10 55 10 44Z"/><path fill="#fcb539" d="M22 40 32 35 42 40 32 47Z"/><path stroke="#ffa4b6" d="M14 39h4m28 0h4"/>`,
    robot: `<path fill="#35deff" d="M31 17V6M4 23h56v18H4Z"/><circle cx="31" cy="7" r="4" fill="#ff65a8"/><rect x="9" y="13" width="46" height="44" rx="9" fill="#bbcdeb"/><rect x="12" y="20" width="40" height="22" rx="6" fill="#1a2450"/><path stroke="#52f9ff" stroke-width="6" d="M22 27v8m20-8v8"/><path d="M26 50h12"/>`,
    gift: `<path fill="#b547eb" d="M10 26h44v30H10Z"/><rect x="5" y="16" width="54" height="14" rx="3" fill="#de77ff"/><path fill="#fff382" d="M26 57V18C-3 17 20-10 32 14 47-8 62 17 38 18V57Z"/><path d="M14 22h3m28 0h5" stroke="white"/>`,
  }
  let face = shape[kind]
  if (!face) {
    const [main, light, dark] =
      kind === 'dragon'
        ? ['#ffad17', '#fff170', '#ea5130']
        : kind === 'owl'
          ? ['#ba83ff', '#f2caff', '#7146d6']
          : kind === 'mint'
            ? ['#2edec8', '#b9fff1', '#2486df']
            : ['#fc759b', '#ffd2ee', '#cc396d']
    face = `<path fill="${main}" d="M7 23 6 5 24 14H40L58 5 57 23V48Q57 57 48 57H16Q7 57 7 48Z"/>
    <path fill="${dark}" stroke="none" d="M9 42Q22 57 55 44V48Q55 55 46 55H18Q9 55 9 47Z"/>
    <path fill="${light}" stroke="none" d="M12 12 21 18 12 21ZM52 12 43 18 52 21ZM18 47Q32 29 46 47Q36 56 18 47Z"/>
    <path d="M26 42Q28 46 32 41Q36 46 38 42" fill="none"/>`
    if (kind === 'dragon')
      face += `<path fill="#fff1a8" d="M17 19 14 3 25 14M47 19 50 3 39 14"/><path fill="#f85522" d="M26 14 32 3 38 14 32 23Z"/><path fill="#ffcf39" d="M7 30 1 27 6 40M57 30 63 27 58 40"/>`
    if (kind === 'owl')
      face += `<path fill="${light}" d="M12 18 30 24 52 18 49 37 32 47 14 37Z"/><path fill="#ffee60" d="m26 39 6-4 6 4-6 8Z"/>`
  }
  if (!['robot', 'gift', 'egg'].includes(kind))
    face += [21, 43]
      .map(
        (x) =>
          `<ellipse cx="${x}" cy="32" rx="4" ry="6" fill="#151933"/><circle cx="${x - 1}" cy="29" r="2" fill="#fff" stroke="none"/>`,
      )
      .join('')
  return `<svg viewBox="0 0 64 64" aria-hidden="true" class="art"><g stroke="#091028" stroke-width="3.1" stroke-linejoin="round" stroke-linecap="round">${face}</g></svg>`
}
