#!/usr/bin/env node

/**
 * Theme contrast check
 *
 * Opens real pages as root in the dev site, puts each theme on them in turn, and lists the text
 * whose contrast with what's behind it is under a limit. The CSS comes from this checkout's
 * www/css, so an edit can be checked without a rebuild. About 20 seconds for every theme.
 *
 * Usage:
 *   node tools/theme-contrast.js                          # every theme, text under 3:1
 *   node tools/theme-contrast.js --themes 1855548,2000528 # some of them
 *   node tools/theme-contrast.js --min 4.5 --top 30       # the WCAG AA limit, longer lists
 *   node tools/theme-contrast.js --pages /,/title/Settings
 *   node tools/theme-contrast.js --save before.json       # keep the numbers
 *   node tools/theme-contrast.js --against before.json    # totals before and now, and what is new
 *
 * It looks at background colors only: text over an image, or over a sibling placed behind it
 * (the Rich/HTML switch in the editor), is judged against the wrong background. Disabled controls
 * are listed too.
 */

const { chromium } = require('playwright')
const fs = require('fs')
const path = require('path')

const arg = (name, fallback) => { const i = process.argv.indexOf(`--${name}`); return i > 0 ? process.argv[i + 1] : fallback }
const BASE = arg('url', 'http://localhost:9080')
const CSS_DIR = path.join(__dirname, '..', 'www', 'css')
const MIN = +arg('min', 3)
const TOP = +arg('top', 10)
const PAGES = arg('pages', '/,/title/tomato,/node/superdoc/Settings,/title/Drafts,/title/Fresh+Blood,/title/What+Does+What,/user/root,/title/Message+Inbox,/title/Cool+Archive,/title/The+Everything2+Registry').split(',')
const NAMES = {
  1973976: 'Kernel Blue', 1855548: 'jukka', 1997697: 'dim jukka', 1905818: 'Gunpowder Green', 1926437: 'mikoyan25',
  1951961: 'mikoyan25 flipped', 1983570: 'mikoyan25 light', 1965235: 'Understatement', 1965286: 'Bare', 1926578: 'Cool',
  1946242: 'Warm', 1965449: 'Monochrome', 1928497: 'bookworm', 2000528: 'Bookwormier', 1996378: 'Deep Ice',
  1997552: 'e2gle', 2029380: 'Pamphleteer', 2041900: 'Simplicity'
}
const THEMES = arg('themes', Object.keys(NAMES).join()).split(',')

// Runs in the page: { 'tag.class': { n, ratio, colors, text } } for text under the limit
const probe = (min) => {
  const parse = (c) => { const m = c.match(/[\d.]+/g).map(Number); return [m[0], m[1], m[2], m[3] === undefined ? 1 : m[3]] }
  const channel = (v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4 }
  const luminance = ([r, g, b]) => 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
  const over = (a, b) => [0, 1, 2].map((i) => a[i] * a[3] + b[i] * (1 - a[3])).concat(1)
  const classes = (el) => (el && typeof el.className === 'string' ? el.className.trim().split(/\s+/).join('.') : '')
  const out = {}
  for (const el of document.querySelectorAll('body *')) {
    const text = [...el.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim())
    const control = el.matches('input:not([type=checkbox]):not([type=radio]):not([type=hidden]),textarea,select')
    if (!(text || control) || el.closest('svg,script,style,noscript')) continue
    const box = el.getBoundingClientRect()
    const style = getComputedStyle(el)
    if (box.width < 2 || box.height < 2 || style.visibility !== 'visible' || +style.opacity === 0) continue
    const layers = []
    for (let p = el; p; p = p.parentElement) {
      const color = parse(getComputedStyle(p).backgroundColor)
      if (color[3] > 0) layers.push(color)
      if (color[3] === 1) break
    }
    const bg = layers.reverse().reduce((below, layer) => over(layer, below), [255, 255, 255, 1])
    const [a, b] = [luminance(over(parse(style.color), bg)), luminance(bg)]
    const ratio = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05)
    if (ratio >= min) continue
    const key = el.tagName.toLowerCase() + (classes(el) ? `.${classes(el)}` : ` in .${classes(el.parentElement)}`)
    const seen = out[key] = out[key] || { n: 0, ratio: 99 }
    seen.n++
    if (ratio < seen.ratio) Object.assign(seen, { ratio: +ratio.toFixed(1), colors: `${style.color} on ${bg.slice(0, 3).map(Math.round).join(',')}`, text: (el.textContent || el.placeholder || '').trim().slice(0, 25) })
  }
  return out
}

const useTheme = (id) => new Promise((resolve) => {
  document.querySelectorAll('#zensheet').forEach((l) => l.remove())
  if (id === '1973976') return resolve()
  const link = Object.assign(document.createElement('link'), { id: 'zensheet', rel: 'stylesheet', onload: resolve, onerror: resolve, href: `/css/${id}.css` })
  return document.getElementById('basesheet').after(link)
})

const total = (pages) => Object.values(pages).flatMap(Object.values).reduce((sum, o) => sum + o.n, 0)

async function main () {
  const browser = await chromium.launch()
  const context = await browser.newContext({ viewport: { width: 1280, height: 1000 } })
  await context.request.post(`${BASE}/api/sessions/create`, { data: { username: 'root', passwd: 'blah' } })
  await context.route('**/css/*.css*', (route) => {
    const file = path.join(CSS_DIR, path.basename(new URL(route.request().url()).pathname))
    return fs.existsSync(file) ? route.fulfill({ path: file, contentType: 'text/css' }) : route.continue()
  })
  const all = Object.fromEntries(THEMES.map((t) => [t, {}]))
  await Promise.all(PAGES.map(async (address) => {
    const page = await context.newPage()
    await page.goto(BASE + address, { waitUntil: 'load' })
    await page.waitForTimeout(2500)
    await page.addStyleTag({ content: '*{transition:none!important;animation:none!important}' })
    for (const theme of THEMES) {
      await page.evaluate(useTheme, theme)
      await page.waitForTimeout(60)
      all[theme][address] = await page.evaluate(probe, MIN)
    }
  }))
  await browser.close()
  if (arg('save')) fs.writeFileSync(arg('save'), JSON.stringify(all))

  const before = arg('against') && JSON.parse(fs.readFileSync(arg('against'), 'utf8'))
  for (const theme of THEMES) {
    const was = before && before[theme]
    const kinds = {}
    for (const [address, found] of Object.entries(all[theme])) {
      for (const [key, o] of Object.entries(found)) {
        if (was && was[address] && was[address][key]) continue
        const kind = kinds[key] = kinds[key] || { ...o, n: 0 }
        kind.n += o.n
        if (o.ratio < kind.ratio) Object.assign(kind, { ratio: o.ratio, colors: o.colors, text: o.text })
      }
    }
    console.log(`\n${NAMES[theme] || theme} (${theme}): ${was ? `${total(was)} -> ` : ''}${total(all[theme])} under ${MIN}:1${was ? '; new:' : ''}`)
    for (const [key, o] of Object.entries(kinds).sort((a, b) => b[1].n - a[1].n).slice(0, TOP)) {
      console.log(`  ${o.ratio} x${o.n} ${key.slice(0, 80)} | ${o.colors} | ${o.text}`)
    }
  }
}

main().catch((e) => { console.error(e.message); process.exit(1) })
