'use strict'
const $ = (s) => document.querySelector(s)
const esc = (s) => String(s ?? '').replace(/[<>&"']/g, (c) => `&#${c.charCodeAt(0)};`)
const tiers = ['Huge', 'Titanic', 'Gargantuan'],
  finishes = ['Normal', 'Gold', 'Rainbow', 'Shiny', 'Shiny Gold', 'Shiny Rainbow']
const labels = ['All Huges', 'All Titanics', 'All Gargantuan']
const artList = [
  ['Exclusive Glitter Egg', 'egg', 170e6, 'Egg', 'Exclusive Egg 75'],
  ['Huge Gumdrop Penguin', 'penguin', 182e6],
  ['Titanic Golden Dragon', 'dragon', 2.4e9],
  ['Huge Eclipse Owl', 'owl', 35.5e6],
  ['Titanic Gift', 'gift', 89e6, 'Gift'],
  ['Huge Robot', 'robot', 20.3e6],
  ['Huge Blossom Cat', 'pink', 40e6],
  ['Gargantuan Sea Cat', 'mint', 14e9],
  ['Huge Machine Egg', 'egg', 58e6, 'Egg'],
  ['Huge Expedition Penguin', 'penguin', 27.45e6],
  ['Huge Crystal Dragon', 'dragon', 72e6],
  ['Party Gift', 'gift', 1.8e6, 'Gift'],
  ['Crystal Dragon', 'mint', 18e6],
  ['Glitter Egg', 'egg', 12.5e6, 'Egg'],
  ['Glitter Egg', 'gift', 17e6, 'Gift', 'Glitter Egg Bundle'],
]
const catalog = [
  ...labels.map((name, i) => ({ name, kind: tiers[i], category: 'Pet', tier: tiers[i] })),
  ...artList.map(([name, kind, rap, category = 'Pet', id]) => ({ name, kind, rap, category, id })),
]
const specialStart = catalog.length
for (const [n, p] of [85, 90, 95].entries()) {
  const kind = 'Exclusive' + p
  tiers.push(kind)
  catalog.push({ name: p + '% Exclusives', category: 'Pet', tier: kind, kind })
}
catalog.push(
  { name: 'Sock Corgi', category: 'Pet', level: 90, kind: 'pink', rap: 3.8e6 },
  { name: 'Anime Agony', category: 'Pet', level: 95, kind: 'owl', rap: 5.5e6 },
  { name: 'Tokusatsu Sabertooth', category: 'Pet', level: 85, kind: 'mint', rap: 2.1e6 },
)
let special = false
const sold = new Set()
const rule = (index, max, variant = 'Normal', active = true) => ({
  index,
  max,
  variants: catalog[index].category === 'Pet' ? [variant] : [],
  active,
})
const initial = () => ({
  items: [
    rule(0, 25e6, 'Any'),
    rule(1, 1.8e9, 'Any', false),
    rule(2, 12e9, 'Any', false),
    rule(3, 160e6),
    rule(4, 165e6, 'Rainbow'),
    rule(5, 2.1e9, 'Gold'),
    rule(6, 32e6, 'Shiny', false),
    rule(7, 96e6),
    rule(8, 19e6, 'Normal', false),
    rule(specialStart, 1.9e6, 'Any', false),
    rule(specialStart + 1, 3.3e6, 'Any', true),
    rule(specialStart + 2, 5e6, 'Any', false),
  ],
  mode: 'Item list',
  target: null,
  include: true,
  hop: false,
  buy: false,
  delay: 7,
  interval: 0.5,
  cooldown: 10,
  tries: 5,
  reserve: 100e6,
  cap: 800e6,
  alerts: 6,
  motion: true,
  detail: false,
  hotkey: 'Shift',
})
const nav = [
  ['Watchlist', 'layers'],
  ['Sniping', 'crosshair'],
  ['Budget', 'wallet'],
  ['Presets', 'bookmark'],
  ['Settings', 'settings-2'],
]
let wallet = 1240000000
let state = initial(),
  preset = 'Default',
  saved = { Default: structuredClone(state) },
  dirty = false,
  section = 0,
  filter = 'All',
  search = '',
  order = 'Default',
  sheet = '',
  draft,
  editing,
  targetMode = false,
  query = '',
  choice = 'All',
  mini = false,
  phone = false,
  found = [],
  spent = 218e6,
  historyRows = [],
  unread = false,
  timer,
  focusBack
const money = (n) => {
  for (let [s, k] of [
    ['B', 1e9],
    ['M', 1e6],
    ['K', 1e3],
  ])
    if (n >= k && n % (k / 100) === 0) return n / k + s
  return n.toLocaleString('en-US')
}
const parseMoney = (s) => {
  const m = String(s)
    .replace(/[, ]/g, '')
    .match(/^(\d+(?:\.\d+)?)([kmb]?)$/i)
  const n = m && Number(m[1]) * { '': 1, k: 1e3, m: 1e6, b: 1e9 }[m[2].toLowerCase()]
  return n != null && Number.isSafeInteger(n) && n <= 1e12 ? n : NaN
}
const cash = (n) =>
  `<span class="cash" title="${n.toLocaleString('en-US')} gems">${gem}<span>${money(n)}</span></span>`
const ico = (entry, cls = '') =>
  `<span class="pic ${entry.kind} ${cls}">${entry.tier ? `<img src="assets/${entry.kind}.gif" alt="">` : pet(entry.kind)}</span>`

// A tier has a master switch. Its per-variant caps expand into separate rules,
// so switching pricing modes never leaves a hidden Any rule competing on price.
function expandRules(items) {
  return items.flatMap((r) =>
    r.split
      ? r.prices.flatMap((p, i) => (p.max ? [rule(r.index, p.max, finishes[i], r.active && p.active)] : []))
      : [r],
  )
}
const enabled = () => expandRules(state.items).filter((x) => x.active)
function priceSummary(item) {
  if (!item) return '<small>+ Set price</small>'
  if (!item.split) return cash(item.max)
  const count = item.prices.filter((p) => p.active).length
  return `<span class="splitSummary">${count} ${count === 1 ? 'variant' : 'variants'}</span>`
}
function tierPricing() {
  const rows = finishes.map((name, i) => {
    const p = draft.prices?.[i] || {
      active: draft.variants.includes('Any') || draft.variants.includes(name),
      max: draft.max,
    }
    return `<div class="priceRow">
      <label for="price${i}"><span class="tag ${name}">${name}</span></label>
      <label class="priceInput">${gem}<input id="price${i}" data-price="${i}" value="${p.max ? money(p.max) : ''}" aria-label="${name} max price" autocomplete="off" placeholder="Set price"></label>
      ${sw('finish:' + i, p.active, 'Enable ' + name)}
    </div>`
  })
  return `<div class="pricing">${segment('pricing', ['One price', 'Per variant'], draft.split ? 'Per variant' : 'One price')}</div>
    <div id="separate" ${draft.split ? '' : 'hidden'}>
      <div class="priceLegend"><span>Variant</span><span>Max per pet</span><span>On</span></div>
      ${rows.join('')}
      <small id="enabledSummary"></small>
    </div>`
}
function updatePriceSummary() {
  const count = document.querySelectorAll('#separate [aria-checked=true]').length
  $('#enabledSummary').textContent =
    count +
    ' of 6 selected · ' +
    (draft.active ? 'Only selected variants will match.' : 'This tier is paused.')
}
function validatePrices() {
  const prices = []
  for (const [i, name] of finishes.entries()) {
    const input = $('#price' + i),
      active = $(`[data-do="finish:${i}"]`).getAttribute('aria-checked') === 'true'
    const max = parseMoney(input.value)
    if ((active || input.value.trim()) && !max) {
      $('#issue').textContent = 'Enter a positive price for ' + name + ' or leave it blank and off.'
      input.setAttribute('aria-invalid', 'true')
      input.focus()
      return false
    }
    prices.push({ active, max: max || 0 })
  }
  if (!prices.some((p) => p.active)) {
    $('#issue').textContent = 'Select a variant. Use the tier switch to pause the whole group.'
    return false
  }
  draft.prices = prices
  return true
}

const valid = () => (state.mode === 'Single item' ? !!state.target : enabled().length > 0)
const variant = (r) => (r.variants.length ? r.variants.join(' + ') : 'Standard')
const title = (t, text) => `<div class="pageTitle"><h1>${t}</h1>${text || ''}</div>`
const btn = (a, html, css = '', label = '') =>
  `<button type="button" data-do="${a}" class="${css}" ${label ? `aria-label="${esc(label)}" title="${esc(label)}"` : ''}>${html}</button>`
const sw = (a, value, label) =>
  `<button role="switch" aria-label="${esc(label)}" aria-checked="${!!value}" data-do="${a}" class="switch"><i></i></button>`
const field = (key, label, value, ph = '', hint = '') =>
  `<label class="field">${label}<input id="${key}" autocomplete="off" placeholder="${ph}" value="${esc(value)}">${hint ? `<small>${hint}</small>` : ''}</label>`
const searchBox = (id, val, ph) =>
  `<label class="search">${icon('search', 18)}<input type="search" aria-label="${ph}" id="${id}" value="${esc(val)}" placeholder="${ph}" autocomplete="off"></label>`
const line = (name, caption, control) =>
  `<div class="line"><div><strong>${name}</strong>${caption ? `<small>${caption}</small>` : ''}</div>${control}</div>`
const panel = (label, content) => `<section class="block"><h3>${label}</h3>${content}</section>`
const segment = (key, values, selected) =>
  `<div class="segment">${values.map((v) => btn(`${key}:${v}`, v, selected === v ? 'on' : '')).join('')}</div>`
const currentOffers = () => state.items.filter((r) => !catalog[r.index].tier)
const needsReview = (r) => r.max > (r.rap || catalog[r.index].rap || 0)
function navButtons() {
  return nav
    .map(([name, i], n) =>
      btn(`page:${n}`, icon(i, 21) + `<span>${name}</span>`, section === n ? 'selected' : ''),
    )
    .join('')
}
function updateBar() {
  const status = found.length
    ? `${found.length} ${found.length === 1 ? 'match' : 'matches'}`
    : !valid()
      ? 'Idle'
      : 'Scanning'
  $('#top').innerHTML = `<div class="brand">${icon('snowflake', 36)}Iceylands</div>
    ${btn('activity', `<span class="live ${valid() ? '' : 'idle'}"><b></b>${status}</span><span class="counts">23/23 booths <em></em>432 offers</span>`, 'activity')}
    <div class="tools">${btn('page:2', cash(wallet), 'balance', 'Gem balance & budget')}${btn('inbox', icon('bell', 21) + (unread ? '<b></b>' : ''), 'plain bell', 'Notifications')}${btn('min', icon('minus', 22), 'plain', 'Minimize')}</div>`
  $('#rail').innerHTML = `<nav>${navButtons()}</nav>
    <div class="railStatus"><h4>Quick controls</h4>
    ${line(icon('fast-forward', 18) + 'Auto hop', '', sw('toggle:hop', state.hop, 'Auto hop'))}
    ${line(icon('shopping-cart', 18) + 'Auto buy', '', sw('toggle:buy', state.buy, 'Auto buy'))}</div>
    <div class="foot">${btn('page:3', `${icon('bookmark', 19)}<span>${esc(preset)}${dirty ? ' *' : ''}</span>${icon('chevrons-up-down', 16)}`, 'profile', 'Select preset')}
    ${btn('save', icon('save', 16) + 'Save preset', 'save')}</div>`
  $('#mobile').innerHTML = navButtons()
  $('#preview').innerHTML =
    `<span>${icon('circle-dot', 14)}Interactive preview</span><i></i>${btn('screen', icon(phone ? 'monitor' : 'smartphone', 16) + (phone ? 'Desktop view' : 'Phone view'), 'device')}${btn('reset', icon('rotate-ccw', 14), '', 'Reset sample data')}`
  document.body.classList.toggle('phone', phone)
  $('#app').classList.toggle('still', !state.motion || state.detail)
  $('#sky').classList.toggle('black', state.detail)
  $('#mini').hidden = !mini
  $('#app').classList.toggle('hidden', mini)
  if (mini) drawMini()
}
function drawMini() {
  $('#mini').innerHTML =
    `<div class="miniStatus">${state.hop ? btn('toggle:hop', '<i></i> Stop auto hop', 'stop') : ''}<div>23/23 booths · 432 offers</div>
  ${found.length ? btn('activity', `<strong>${state.hop ? 'Hop paused · ' : ''}${found.length} found  &nbsp; ›</strong><small>${catalog[found[0].index].name} · ${money(found[0].price)}</small>`, 'match') : ''}</div>
  ${btn('restore', icon('snowflake', 36), 'flake', 'Open Iceylands')}`
  const snow = $('.flake')
  let start
  snow.onpointerdown = (e) => {
    snow.setPointerCapture(e.pointerId)
    start = { x: e.clientX, y: e.clientY, left: snow.offsetLeft, top: snow.offsetTop }
  }
  snow.onpointermove = (e) => {
    if (!start) return
    const dx = e.clientX - start.x,
      dy = e.clientY - start.y
    if (Math.hypot(dx, dy) > 6) snow.dataset.drag = '1'
    if (!snow.dataset.drag) return
    snow.style.left = Math.max(0, Math.min($('#mini').clientWidth - 62, start.left + dx)) + 'px'
    snow.style.top = Math.max(0, Math.min($('#mini').clientHeight - 62, start.top + dy)) + 'px'
    if (state.motion && !state.detail) {
      const dot = document.createElement('i')
      dot.className = 'snow'
      snow.append(dot)
      dot.animate(
        [
          { transform: 'translate(0,0)' },
          { opacity: 0, transform: `translate(${Math.random() * 110 - 55}px,${35 + Math.random() * 70}px)` },
        ],
        650,
      ).onfinish = () => dot.remove()
    }
  }
  snow.onpointerup = snow.onpointercancel = () => {
    start = null
    setTimeout(() => delete snow.dataset.drag, 100)
  }
}
function tierCards(picking = false) {
  return `<div class="tiers">${tiers
    .map((t, slot) => {
      if (!picking && special !== slot >= 3) return ''
      const i = slot < 3 ? slot : specialStart + slot - 3
      const item = catalog[i],
        idx = state.items.findIndex((r) => r.index === i),
        r = state.items[idx]
      return `<article class="tier t${slot % 3}">${peaks}
      ${btn(picking ? 'pick:' + i : idx < 0 ? 'new:' + i : 'edit:' + idx, ico(item) + `<span class="tierText"><strong>${item.name}</strong>${picking ? '' : priceSummary(r)}</span>`, 'tierMain')}
      ${!picking && r ? sw('row:' + idx, r.active, item.name) : ''}</article>`
    })
    .join('')}</div>`
}
function watch() {
  const tabs =
    '<div class="tierTabs">' +
    btn('tiers:large', icon('layers', 16) + 'Pet tiers', !special ? 'on' : '') +
    btn('tiers:exclusive', icon('sparkles', 16) + 'Exclusives', special ? 'on' : '') +
    '</div>'
  return (
    title('Watchlist', tabs + btn('add', icon('plus', 20) + 'Add item', 'primary')) +
    tierCards() +
    `
   <section class="items"><div class="toolbar">
    <div id="filters"></div><div class="actions">${searchBox('search', search, 'Search items')}${btn('sort', icon('arrow-up-down', 17), 'square', 'Sort items')}</div>
    </div><div id="rows"></div></section>`
  )
}
function drawList() {
  const list = currentOffers(),
    count = list.filter((r) => r.active).length
  $('#filters').innerHTML = [
    ['All', list.length],
    ['Enabled', count],
    ['Review', list.filter(needsReview).length],
  ]
    .map(([f, n]) =>
      btn('filter:' + f, `${f === 'All' ? 'All items' : f}<span>${n}</span>`, filter === f ? 'on' : ''),
    )
    .join('')
  let rows = list.filter((r) => {
    const i = catalog[r.index]
    return (
      (filter === 'All' || (filter === 'Review' ? needsReview(r) : r.active)) &&
      [i.name, i.category, i.id, variant(r)].join(' ').toLowerCase().includes(search.trim().toLowerCase())
    )
  })
  if (order !== 'Default')
    rows.sort((a, b) =>
      order === 'Name'
        ? catalog[a.index].name.localeCompare(catalog[b.index].name)
        : order === 'Lowest price'
          ? a.max - b.max
          : b.max - a.max,
    )
  $('#rows').innerHTML = rows.length
    ? `<div class="cols head"><span>Item</span><span>Variant</span><span>Max / item</span><span>RAP</span><span>Active</span></div>` +
      rows
        .map((r) => {
          const i = catalog[r.index],
            id = state.items.indexOf(r)
          return `<div class="entry"><button data-do="edit:${id}" class="cols row">
    <span class="identity">${ico(i)}<span><strong>${i.name}</strong><small>${i.category}<span class="compactVariant"> · <span class="tag ${r.variants[0] || 'std'}">${variant(r)}</span></span></small></span></span>
    <span class="variant"><span class="tag ${r.variants[0] || 'std'}">${variant(r)}</span></span>
    ${cash(r.max)}<span class="rap${needsReview(r) ? ' warn' : ''}">${needsReview(r) ? icon('triangle-alert', 15) : ''}${money(r.rap || i.rap)}</span>
    ${icon('chevron-right', 17)}</button>${sw('row:' + id, r.active, i.name)}</div>`
        })
        .join('')
    : `<div class="empty">${icon('search', 26)}<b>${filter === 'Review' && !search ? 'Nothing needs review' : 'No items here'}</b>${btn('clearFilters', 'Show all items', 'subtle')}</div>`
}
function controls() {
  return (
    line('Auto hop', 'Wait here while any matching offer remains.', sw('toggle:hop', state.hop, 'Auto hop')) +
    line(
      'Auto buy',
      state.buy ? 'Scan now simulates purchases within budget.' : 'Manual mode • show matching booths only.',
      sw('toggle:buy', state.buy, 'Auto buy'),
    )
  )
}
function range(k, label, min, max, step, suffix = 's') {
  return `<label class="range">${label}<output>${state[k]}${suffix}</output><input type="range" min="${min}" max="${max}" step="${step}" value="${state[k]}" data-range="${k}" data-unit="${suffix}"></label>`
}
function sniping() {
  let target = state.target
  return (
    title('Sniping', btn('scan', icon('scan-line', 19) + 'Scan now', 'primary')) +
    `<div class="grid"><div>${panel(
      'Search mode',
      segment('mode', ['Item list', 'Single item'], state.mode) +
        (state.mode === 'Item list'
          ? line('Watchlist', enabled().length + ' enabled rules', btn('page:0', 'Edit', 'subtle'))
          : (target
              ? line(
                  catalog[target.index].name,
                  variant(target) + ' · ' + money(target.max),
                  btn('targetEdit', 'Edit', 'subtle'),
                )
              : '') +
            `<div class="pair">${btn('target', icon('search', 17) + (target ? 'Change' : 'Select item'), 'subtle')}${btn('copy', 'From list', 'subtle')}</div>` +
            line(
              'Include watchlist',
              'Also check enabled rules here.',
              sw('toggle:include', state.include, 'Include watchlist'),
            )),
    )}
    ${panel('Automation', controls())}</div><div>${panel(
      'Timing',
      range('interval', 'Scan interval', 0.5, 30, 0.5) +
        range('delay', 'Hop delay', 0.5, 60, 0.5) +
        range('cooldown', 'Retry cooldown', 0, 120, 1) +
        range('tries', 'Attempts per listing', 1, 10, 1, '') +
        `<small>Auto hop checks availability every 0.5 seconds.</small>`,
    )}
    ${panel('Current plaza', line('23 booths · 432 offers', found.length + ' matching listings', btn('activity', 'View', 'subtle')) + btn('hop', icon('fast-forward', 17) + 'Hop now', 'subtle full'))}</div></div>`
  )
}
function budget() {
  const room = Math.max(0, Math.min(wallet - state.reserve, state.cap ? state.cap - spent : Infinity))
  return (
    title('Budget') +
    `<div class="grid">${panel(
      'Current session',
      `<div class="big">${cash(wallet)}</div><small>Gem balance</small>
  <div class="meter"><div style="width:${state.cap ? Math.min(100, (spent / state.cap) * 100) : 0}%"></div></div>` +
        line('Spent', '', cash(spent)) +
        line('Available to spend', '', cash(room)) +
        btn('newSession', 'New session', 'subtle full'),
    )}
  ${panel('Spending limits', field('reserve', 'Minimum gem reserve', money(state.reserve), '100M', 'Always keep this much in your balance.') + field('cap', 'Maximum session spending', money(state.cap), '800M', 'Use 0 for no session limit.') + btn('limits', 'Apply limits', 'primary full'))}</div>`
  )
}
function presets() {
  return (
    title('Presets', btn('create', icon('plus', 18) + 'New preset', 'primary')) +
    panel(
      'Saved in this preview',
      Object.keys(saved)
        .map((name, i) =>
          line(
            esc(name) + (preset === name ? ' · Active' : ''),
            expandRules(saved[name].items).length + ' rules',
            btn('load:' + i, 'Load', 'subtle') +
              btn('delete:' + i, icon('trash-2', 17), 'plain', 'Delete preset'),
          ),
        )
        .join('') + btn('save', icon('save', 17) + 'Save current preset', 'primary full'),
    )
  )
}
function settings() {
  return (
    title('Settings') +
    `<div class="grid"><div>${panel(
      'Display',
      line('Low detail', 'Hide scenery and reduce motion.', sw('toggle:detail', state.detail, 'Low detail')) +
        line('Motion', 'Transitions and snow trail.', sw('toggle:motion', state.motion, 'Motion')) +
        line('Toggle key', 'Open or minimize Iceylands.', btn('key', esc(state.hotkey), 'subtle')),
    )}</div>
  <div>${panel('Notifications', range('alerts', 'Alert duration', 2, 20, 1) + btn('sample', 'Test item alert', 'subtle full'))}
  ${panel('Preview', `<small>All listings, balances, hops and purchases are simulated. Reloading resets this preview.</small>` + btn('reset', 'Reset sample data', 'subtle full'))}</div></div>`
  )
}
function render(resetScroll = false) {
  if (!valid()) state.hop = false
  updateBar()
  $('#content').innerHTML = [watch, sniping, budget, presets, settings][section]()
  if (section === 0) drawList()
  if (resetScroll) $('#content').scrollTop = 0
}

function openSheet(id, name, html, actions = '') {
  $('#notice').hidden = true
  if (!sheet) focusBack = document.activeElement
  sheet = id
  $('#overlay').hidden = false
  for (const node of document.querySelectorAll('#top,#rail,#content,#mobile')) node.inert = true
  $('#drawer').innerHTML =
    `<div class="sheetHead"><h2 id="modalTitle">${name}</h2>${btn('close', icon('x'), 'plain', 'Close')}</div><div class="sheetBody">${html}</div>${actions ? `<div class="bottom">${actions}</div>` : ''}`
  $('#drawer button').focus({ preventScroll: true })
}
function close() {
  sheet = ''
  $('#overlay').hidden = true
  for (const node of document.querySelectorAll('#top,#rail,#content,#mobile')) node.inert = false
  $('#drawer').replaceChildren()
  focusBack?.focus({ preventScroll: true })
}
function toast(msg, match = false) {
  clearTimeout(timer)
  const n = $('#notice')
  n.innerHTML = `${icon(match ? 'scan-line' : 'circle-check', 21)}<div>${msg}</div>${btn('dismiss', icon('x', 17), 'plain', 'Dismiss')}`
  n.hidden = false
  timer = setTimeout(() => (n.hidden = true), state.alerts * 1000)
}
function log(msg) {
  historyRows.unshift(msg)
  unread = true
  toast(msg, true)
  updateBar()
}
function picker(copy = false) {
  query = ''
  choice = 'All'
  openSheet(
    copy ? 'copy' : 'pick',
    copy ? 'Copy from watchlist' : targetMode ? 'Select target' : 'Add item',
    searchBox('query', '', 'Search name or ID') +
      (copy ? '' : tierCards(true) + segment('choice', ['All', 'Pet', 'Egg', 'Gift'], 'All')) +
      '<div id="options"></div>',
  )
  options()
  if (!matchMedia('(pointer:coarse)').matches) $('#query').focus()
}
function options() {
  let copying = sheet === 'copy'
  const rows = (copying ? expandRules(state.items) : catalog).map((obj, i) => {
    const entry = copying ? catalog[obj.index] : obj
    if (!copying && ((entry.tier && !query.trim()) || (choice !== 'All' && choice !== entry.category)))
      return ''
    if (![entry.name, entry.category, entry.id].join(' ').toLowerCase().includes(query.trim().toLowerCase()))
      return ''
    return btn(
      (copying ? 'copyRule:' : 'pick:') + i,
      `${ico(entry)}<span><strong>${entry.name}</strong><small>${copying ? variant(obj) + ' · ' + money(obj.max) : entry.category + (entry.level ? ' · ' + entry.level + '% Exclusive' : '') + (entry.id ? ' / ' + entry.id : '')}</small></span>${icon('chevron-right', 17)}`,
      'option',
    )
  })
  if ($('#drawer .tiers')) $('#drawer .tiers').hidden = !!query.trim() || !['All', 'Pet'].includes(choice)
  $('#options').innerHTML = rows.join('') || '<div class="empty">No results in the sample catalog</div>'
}
function edit(item, idx) {
  editing = idx
  draft = structuredClone(item)
  const entry = catalog[draft.index]
  const tierEditor = entry.tier && !targetMode
  openSheet(
    'edit',
    targetMode ? 'Single target' : tierEditor ? 'Tier prices' : idx >= 0 ? 'Edit rule' : 'New rule',
    `<div class="option hero">${ico(entry)}<span><strong>${entry.name}</strong><small>${entry.tier ? 'Pet tier' : entry.category + (entry.id ? ' · ' + entry.id : '')}</small></span>${tierEditor ? sw('active', draft.active, 'Enable tier') : btn('change', 'Change', 'subtle')}</div>
  ${tierEditor ? tierPricing() : ''}
  <div id="sharedPrice" ${draft.split ? 'hidden' : ''}>
  ${entry.category === 'Pet' ? '<h4>Variants</h4><div class="choices"></div>' : ''}
  ${field('max', 'Max price per item', draft.max ? money(draft.max) : '', 'e.g. 160M', 'K, M and B shortcuts are supported.')}
  ${entry.tier ? '<small>This rule applies only to pets in this tier.</small>' : field('rap', 'RAP · optional', money(draft.rap || entry.rap), '170M')}
  </div>
  ${!targetMode && !tierEditor ? line('Enabled', '', sw('active', draft.active, 'Enabled')) : ''}<small id="issue" role="alert"></small>`,
    (idx >= 0 ? btn('remove', icon('trash-2', 19), 'danger square', 'Remove rule') : '') +
      btn('close', 'Cancel', 'subtle') +
      btn('apply', targetMode ? 'Set target' : idx >= 0 ? 'Save changes' : 'Add item', 'primary'),
  )
  choices()
  if (tierEditor) updatePriceSummary()
}
function choices() {
  if ($('.choices'))
    $('.choices').innerHTML = ['Any', ...finishes]
      .map((v) =>
        btn(
          'variant:' + v,
          (draft.variants.includes(v) ? icon('check', 15) : '') + v,
          draft.variants.includes(v) ? 'on' : '',
        ),
      )
      .join('')
}
function change(msg) {
  found = []
  dirty = true
  close()
  render()
  if (msg) toast(msg)
}
function ask(t, desc, action, label) {
  openSheet('confirm', t, `<p>${desc}</p>`, btn('close', 'Cancel', 'subtle') + btn(action, label, 'primary'))
}
function scan() {
  if (!valid()) {
    toast('Select an item or enable a rule first.')
    return
  }
  let rules = state.mode === 'Item list' ? enabled() : [state.target, ...(state.include ? enabled() : [])]
  const sample = [
    [3, 156e6, 4, ''],
    [4, 159e6, 1, 'Rainbow'],
    [8, 19e6, 1, 'Normal'],
    [6, 34e6, 1, 'Shiny'],
    [5, 2.2e9, 1, 'Gold'],
    [7, 94e6, 1, ''],
    [specialStart + 3, 3e6, 1, 'Rainbow'],
    [specialStart + 4, 4.7e6, 1, 'Shiny'],
    [specialStart + 5, 1.7e6, 1, 'Normal'],
  ]
  found = []
  for (let [index, price, qty, finish] of sample) {
    if (sold.has(index)) continue
    const c = catalog[index]
    const hits = rules.filter((r) => {
      let t = catalog[r.index]
      return (
        (r.index === index ||
          (t.tier &&
            c.category === 'Pet' &&
            (c.level ? t.tier === 'Exclusive' + c.level : c.name.startsWith(t.tier + ' ')))) &&
        (!finish || r.variants.includes('Any') || r.variants.includes(finish))
      )
    })
    if (hits.length && price <= Math.min(...hits.map((r) => r.max))) found.push({ index, price, qty, finish })
  }
  found.sort((a, b) => a.price - b.price)
  if (state.buy && found.length) {
    const bought = []
    found = found.filter((row) => {
      const total = row.price * row.qty
      if (total > wallet - state.reserve || (state.cap && spent + total > state.cap)) return true
      sold.add(row.index)
      spent += total
      wallet -= total
      bought.push(catalog[row.index].name + ' ×' + row.qty)
      return false
    })
    close()
    render()
    return log(
      bought.length
        ? '<b>Simulated purchases</b><small>' + bought.join(' · ') + '</small>'
        : 'Matching offers exceed your budget.',
    )
  }
  close()
  render()
  if (!found.length) return log('No matches in the sample plaza.')
  const r = found[0]
  log(
    `<b>${found.length} ${found.length === 1 ? 'match' : 'matches'} found</b><small>${catalog[r.index].name} ×${r.qty} · ${money(r.price)} each</small>${btn('activity', 'View all', 'link')}`,
  )
}
function activity() {
  if (mini) {
    mini = false
    updateBar()
  }
  openSheet(
    'activity',
    'Plaza activity',
    `<div class="summary">${icon('radio', 21)}23/23 booths · 432 offers</div>
  <h3>${found.length ? found.length + ' matching offers' : 'Sample plaza'}</h3>` +
      (found.length
        ? found
            .map(
              ({ index, price, qty, finish }, i) =>
                `<div class="option">${ico(catalog[index])}<span><strong>${catalog[index].name} ×${qty}</strong><small>${finish || catalog[index].category} · ${money(price)} each</small></span>${btn('simulate:' + i, money(price * qty), 'subtle', 'Simulate purchase')}</div>`,
            )
            .join('')
        : '<small>Scan now to test the enabled rules against sample offers.</small>') +
      '<p>Tap a total to simulate buying that stack. This preview never connects to a server.</p>',
    btn('scan', icon('scan-line', 17) + 'Scan now', 'primary full'),
  )
}
function act(key, b) {
  const [a, v] = key.split(':'),
    i = +v
  switch (a) {
    case 'page':
      $('#notice').hidden = true
      section = i
      close()
      render(true)
      break
    case 'screen':
      phone = !phone
      updateBar()
      break
    case 'min':
    case 'restore':
      mini = a === 'min'
      close()
      updateBar()
      break
    case 'dismiss':
      $('#notice').hidden = true
      break
    case 'close':
      close()
      break
    case 'tiers':
      special = v === 'exclusive'
      render()
      break
    case 'filter':
      filter = v
      drawList()
      break
    case 'clearFilters':
      search = ''
      filter = 'All'
      render()
      break
    case 'sort':
      openSheet(
        'sort',
        'Sort items',
        ['Default', 'Name', 'Lowest price', 'Highest price']
          .map((s) => btn('order:' + s, s + (order === s ? icon('check') : ' '), 'option'))
          .join(''),
      )
      break
    case 'order':
      order = v
      close()
      drawList()
      break
    case 'add':
    case 'target':
    case 'copy':
      targetMode = a !== 'add'
      editing = -1
      picker(a === 'copy')
      break
    case 'edit':
    case 'new':
      targetMode = false
      edit(a === 'new' ? rule(i, 0) : state.items[i], a === 'new' ? -1 : i)
      break
    case 'targetEdit':
      targetMode = true
      edit(state.target, -1)
      break
    case 'change':
      picker()
      break
    case 'pick': {
      const tierSlot =
        catalog[i].tier && !targetMode && editing < 0 ? state.items.findIndex((r) => r.index === i) : -1
      if (tierSlot >= 0) edit(state.items[tierSlot], tierSlot)
      else edit(rule(i, 0), editing)
      break
    }
    case 'copyRule':
      edit({ ...expandRules(state.items)[i], active: true }, -1)
      break
    case 'choice':
      choice = v
      $('#drawer .segment').outerHTML = segment('choice', ['All', 'Pet', 'Egg', 'Gift'], choice)
      options()
      break
    case 'pricing':
      draft.split = v === 'Per variant'
      $('#separate').hidden = !draft.split
      $('#sharedPrice').hidden = draft.split
      for (const button of document.querySelectorAll('.pricing button'))
        button.classList.toggle('on', button === b)
      $('#issue').textContent = ''
      if (draft.split && !draft.prices && !$('#separate').dataset.edited) {
        finishes.forEach((name, j) => {
          $('#price' + j).value = $('#max').value
          $(`[data-do="finish:${j}"]`).setAttribute(
            'aria-checked',
            draft.variants.includes('Any') || draft.variants.includes(name),
          )
        })
      }
      updatePriceSummary()
      break
    case 'finish':
      delete $('#price' + i).dataset.replacing
      $('#separate').dataset.edited = 'true'
      b.setAttribute('aria-checked', b.getAttribute('aria-checked') !== 'true')
      updatePriceSummary()
      break
    case 'variant': {
      let vals = draft.variants.filter((x) => x !== 'Any')
      draft.variants = v === 'Any' ? ['Any'] : vals.includes(v) ? vals.filter((x) => x !== v) : [...vals, v]
      choices()
      break
    }
    case 'active':
      draft.active = !draft.active
      b.setAttribute('aria-checked', draft.active)
      if ($('#separate')) updatePriceSummary()
      break
    case 'apply': {
      if (draft.split) {
        if (!validatePrices()) return
      } else {
        const max = parseMoney($('#max').value),
          rap = $('#rap')?.value.trim()
        if (!max || (rap && !parseMoney(rap)))
          return ($('#issue').textContent = 'Enter a positive whole gem amount, e.g. 160M.')
        if (catalog[draft.index].category === 'Pet' && !draft.variants.length)
          return ($('#issue').textContent = 'Choose at least one variant.')
        draft.max = max
        draft.rap = rap ? parseMoney(rap) : null
      }
      const conflict = state.items.findIndex(
        (r, n) =>
          n !== editing &&
          r.index === draft.index &&
          ([...r.variants].sort().join() === [...draft.variants].sort().join() || catalog[r.index].tier),
      )
      if (!targetMode && conflict >= 0)
        return ($('#issue').textContent = 'This rule already exists. Edit the existing rule.')
      if (targetMode) state.target = draft
      else if (editing >= 0) state.items[editing] = draft
      else {
        state.items.unshift(draft)
        filter = 'All'
        search = ''
      }
      if (!targetMode && catalog[draft.index].tier) special = draft.index >= specialStart
      change(targetMode ? 'Target set' : 'Watchlist updated')
      break
    }
    case 'remove':
      ask('Remove rule?', catalog[draft.index].name, 'removeYes', 'Remove')
      break
    case 'removeYes':
      state.items.splice(editing, 1)
      change('Rule removed')
      break
    case 'mode':
      state.mode = v
      change()
      break
    case 'toggle':
      if (v === 'buy' && !state.buy && !mini)
        return ask(
          'Preview Auto buy?',
          'A sample scan will simulate purchases within your reserve and session limit. Your real balance never changes.',
          'enableBuy',
          'Enable preview',
        )
      if (v === 'hop' && !state.hop && !valid())
        return toast('Select a target or enable a watchlist rule first.')
      state[v] = !state[v]
      if (['hop', 'buy'].includes(v))
        change(`${v === 'hop' ? 'Auto hop' : 'Auto buy'} ${state[v] ? 'on' : 'off'} · Preview`)
      else change()
      break
    case 'enableBuy':
      state.buy = true
      change('Auto buy on · Preview')
      break
    case 'row':
      state.items[i].active = !state.items[i].active
      change()
      break
    case 'activity':
      activity()
      break
    case 'scan':
      scan()
      break
    case 'simulate': {
      const row = found[i],
        total = row.price * row.qty
      if (total > wallet - state.reserve || (state.cap && spent + total > state.cap))
        return toast('This stack exceeds your available budget.')
      sold.add(row.index)
      spent += total
      wallet -= total
      found.splice(i, 1)
      render()
      activity()
      log('Simulated purchase · ' + money(total) + ' gems')
      break
    }
    case 'hop':
      sold.clear()
      close()
      found = []
      render()
      log('Switched sample plaza')
      break
    case 'limits': {
      const r = parseMoney($('#reserve').value),
        c = parseMoney($('#cap').value)
      if (![r, c].every((x) => Number.isFinite(x) && x % 1000 === 0))
        return toast('Use multiples of 1,000 gems.')
      state.reserve = r
      state.cap = c
      change('Limits applied')
      break
    }
    case 'newSession':
      if (state.buy) return toast('Switch to Manual first.')
      spent = 0
      render()
      toast('Session spending reset')
      break
    case 'save':
      saved[preset] = structuredClone(state)
      dirty = false
      render()
      toast('Saved ' + esc(preset) + ' in preview')
      break
    case 'create':
      openSheet(
        'new',
        'New preset',
        field('name', 'Preset name', '', 'Trading plaza', 'Starts with your current rules and settings.'),
        btn('newSave', 'Create preset', 'primary'),
      )
      break
    case 'newSave': {
      const n = $('#name').value.trim()
      if (!n || n.length > 32 || n in saved) return toast('Choose a unique name of 1–32 characters.')
      preset = n
      close()
      act('save')
      break
    }
    case 'delete':
      if (Object.keys(saved)[i] === preset) return toast('Load a different preset first.')
      delete saved[Object.keys(saved)[i]]
      render()
      break
    case 'load':
      if (dirty)
        return ask(
          'Discard unsaved changes?',
          'The selected preset will replace the current rules.',
          'loadYes:' + v,
          'Load preset',
        )
    case 'loadYes':
      close()
      preset = Object.keys(saved)[i]
      state = structuredClone(saved[preset])
      state.buy = state.hop = dirty = false
      found = []
      render()
      toast('Preset loaded · Automation paused')
      break
    case 'inbox':
      unread = false
      updateBar()
      openSheet(
        'inbox',
        'Notifications',
        historyRows.map((h) => `<div class="line"><div>${h}</div></div>`).join('') ||
          '<p>No new notifications. Try a sample scan.</p>',
        btn('scan', 'Scan now', 'primary'),
      )
      break
    case 'key':
      openSheet(
        'keys',
        'Toggle key',
        ['Shift', 'Control', 'F2', 'F4'].map((s) => btn('hotkey:' + s, s, 'option')).join(''),
      )
      break
    case 'hotkey':
      state.hotkey = v
      change()
      break
    case 'reset':
      location.reload()
      break
    case 'sample':
      toast('Glitter Egg ×4 · 156M each · 624M total', true)
      break
  }
}
document.addEventListener('click', (e) => {
  if (e.target === $('#overlay')) return close()
  const b = e.target.closest('button[data-do]')
  if (b && !b.dataset.drag) act(b.dataset.do, b)
})
document.addEventListener('input', (e) => {
  const t = e.target
  if (t.hasAttribute('data-price')) {
    $('#separate').dataset.edited = 'true'
    t.removeAttribute('aria-invalid')
    $('#issue').textContent = ''
    const toggle = $(`[data-do="finish:${t.dataset.price}"]`)
    if (!t.value.trim() && toggle.getAttribute('aria-checked') === 'true') {
      t.dataset.replacing = 'yes'
      toggle.setAttribute('aria-checked', false)
    } else if (t.dataset.replacing && t.value.trim()) {
      delete t.dataset.replacing
      toggle.setAttribute('aria-checked', true)
    }
    updatePriceSummary()
  }
  if (t.id === 'search') {
    search = t.value
    drawList()
  }
  if (t.id === 'query') {
    query = t.value
    options()
  }
  if (t.dataset.range) {
    state[t.dataset.range] = +t.value
    t.previousElementSibling.textContent = t.value + t.dataset.unit
    dirty = true
    updateBar()
  }
})
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') {
    if (sheet) close()
    else $('#notice').hidden = true
  }
  if (sheet && e.key === 'Tab') {
    const list = $('#drawer').querySelectorAll('button,input'),
      start = list[0],
      end = list[list.length - 1]
    if (e.shiftKey && document.activeElement === start) {
      e.preventDefault()
      end.focus()
    } else if (!e.shiftKey && document.activeElement === end) {
      e.preventDefault()
      start.focus()
    }
  }
  if (!sheet && !e.repeat && e.key === state.hotkey && e.target.tagName !== 'INPUT') {
    e.preventDefault()
    act(mini ? 'restore' : 'min')
  }
})
$('#sky').innerHTML = scenery()
render()
