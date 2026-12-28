#!/usr/bin/env node
// Builds the Help pages into <site-folder>/help/ from site/help-src/: pages.json lists the groups and their
// pages, and each page's words are in site/help-src/<group>/<page>.html (h2 for its parts). It adds the
// sidebar, breadcrumbs, previous/next links and the search box, writes help/search.json for that box, and
// adds every Help page to <site-folder>/sitemap.xml when there is one.
// Links written as href="#some-id" go to whichever page holds that id. The Help home sends old links
// (help/#first-launch, which the app and older versions open) to the page that has the id now, so the ids
// in HelpLinks.swift must keep existing: this script stops with an error if one doesn't, or a link is broken.
// Usage: node scripts/build-help.mjs <site-folder>
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const SITE = 'https://sickpancake.github.io/PancakeNotch/'
const ROOT = path.join(path.dirname(fileURLToPath(import.meta.url)), '..')
const SRC = path.join(ROOT, 'site', 'help-src')
const OUT = process.argv[2]
if (!OUT) fail('usage: node scripts/build-help.mjs <site-folder>')
const HELP = path.join(OUT, 'help')

function fail(message) {
  console.error(`build-help: ${message}`)
  process.exit(1)
}
const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
const plain = (html) => html
  .replace(/<a class="anchor"[^>]*>#<\/a>/g, '')
  .replace(/<[^>]+>/g, ' ')
  .replace(/&nbsp;/g, ' ').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&amp;/g, '&')
  .replace(/\s+/g, ' ').trim()
const slugify = (s) => plain(s).toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '')
  .replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '')

// ---------- Read the pages and find which page holds each id ----------

const { categories } = JSON.parse(fs.readFileSync(path.join(SRC, 'pages.json'), 'utf8'))
const pages = categories.flatMap((cat) => cat.pages.map((page) => ({ ...page, cat, url: `${cat.slug}/${page.slug}/` })))
const owner = new Map() // id → page
const claim = (id, page) => {
  if (owner.has(id)) fail(`the id "${id}" is used twice (${owner.get(id).url} and ${page.url})`)
  owner.set(id, page)
}

for (const page of pages) {
  const file = path.join(SRC, page.cat.slug, `${page.slug}.html`)
  if (!fs.existsSync(file)) fail(`${path.relative(ROOT, file)} is missing (listed in pages.json)`)
  claim(page.id, page)
  // Every part gets an id (its own, or one made from its heading), so links and search can point at it.
  page.body = fs.readFileSync(file, 'utf8').replace(/<h2( id="([^"]+)")?>([\s\S]*?)<\/h2>/g, (_, __, id, heading) => {
    id ||= `${page.id}-${slugify(heading)}`
    return `<h2 id="${id}">${heading} <a class="anchor" href="#${id}" aria-label="Link to this section">#</a></h2>`
  })
  for (const [, id] of page.body.matchAll(/\sid="([^"]+)"/g)) claim(id, page)
}

// Links between pages: "#id" becomes the path to the page that holds it, from this page (two folders down).
for (const page of pages) {
  page.body = page.body.replace(/<a\b([^>]*?)href="#([^"]+)"/g, (_, before, id) => {
    const target = owner.get(id)
    if (!target) fail(`${page.url} links to #${id}, which no page has`)
    if (target === page) return `<a${before}href="#${id}"`
    return `<a${before}href="../../${target.url}${id === target.id ? '' : `#${id}`}"`
  })
}

// The app opens help/#<topic>; each of those has to land somewhere.
const helpLinks = fs.readFileSync(path.join(ROOT, 'Sources', 'PancakeNotch', 'HelpLinks.swift'), 'utf8')
const topics = helpLinks.slice(helpLinks.indexOf('enum HelpTopic'), helpLinks.indexOf('enum HelpLinks'))
for (const [, name, raw] of topics.matchAll(/case (\w+)(?: = "([^"]+)")?/g)) {
  if (!owner.has(raw ?? name)) fail(`the app links to help/#${raw ?? name} (HelpLinks.swift), but no page has that id`)
}

// ---------- Page parts ----------

const sprite = `<svg class="sprite" aria-hidden="true" focusable="false">
  <defs>
    <mask id="logo-gap" maskUnits="userSpaceOnUse" x="0" y="0" width="18" height="18">
      <rect width="18" height="18" fill="#fff"/>
      <g fill="#000" stroke="#000" stroke-width="1.6">
        <rect x="4.6" y="5" width="1.7" height="5" rx=".85"/>
        <rect x="7.6" y="5" width="1.7" height="6" rx=".85"/>
        <rect x="10.6" y="5" width="1.7" height="4.4" rx=".85"/>
      </g>
    </mask>
    <symbol id="logo" viewBox="0 0 18 18">
      <g fill="none" stroke="currentColor" stroke-width="1.3" mask="url(#logo-gap)">
        <rect x="1.65" y="8.55" width="14.7" height="2.6" rx="1.3"/>
        <rect x="1.65" y="13.45" width="14.7" height="2.6" rx="1.3"/>
      </g>
      <g fill="currentColor">
        <path fill-rule="evenodd" d="M5 1.5h8a2.5 2.5 0 0 1 0 5H5a2.5 2.5 0 0 1 0-5ZM12.3 4a.9.9 0 1 0 1.8 0 .9.9 0 1 0-1.8 0Z"/>
        <rect x="4.6" y="5" width="1.7" height="5" rx=".85"/>
        <rect x="7.6" y="5" width="1.7" height="6" rx=".85"/>
        <rect x="10.6" y="5" width="1.7" height="4.4" rx=".85"/>
      </g>
    </symbol>
    <symbol id="i-info" viewBox="0 0 24 24"><circle cx="12" cy="12" r="9"/><path d="M12 11v5.5M12 7.6v.1"/></symbol>
    <symbol id="i-search" viewBox="0 0 24 24"><circle cx="10.5" cy="10.5" r="6.5"/><path d="m15.5 15.5 5 5"/></symbol>
  </defs>
</svg>`

// `rel` is the way back to help/ from the page: "", "../" or "../../".
function document({ rel, url, title, description, head = '', main }) {
  const full = `${SITE}help/${url}`
  return `<!doctype html>
<html lang="en" class="no-js" data-help-root="${rel}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(title)}</title>
<meta name="description" content="${esc(description)}">
<meta name="theme-color" content="#000000">
<meta name="color-scheme" content="dark">
<link rel="canonical" href="${full}">
<link rel="icon" href="${rel}../assets/favicon.svg" type="image/svg+xml">
<link rel="icon" href="${rel}../assets/favicon-32.png" sizes="32x32" type="image/png">
<link rel="apple-touch-icon" href="${rel}../assets/apple-touch-icon.png">
<meta property="og:type" content="website">
<meta property="og:site_name" content="PancakeNotch">
<meta property="og:title" content="${esc(title)}">
<meta property="og:description" content="${esc(description)}">
<meta property="og:url" content="${full}">
<meta property="og:image" content="${SITE}assets/og.jpg">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="An open notch playing a song, above the PancakeNotch logo and the words: Your notch, put to work.">
<meta name="twitter:card" content="summary_large_image">
<script>document.documentElement.classList.replace('no-js', 'js');</script>${head}
<link rel="stylesheet" href="${rel}../assets/style.css">
<script src="${rel}../assets/help.js" defer></script>
</head>
<body>
<a class="skip-link" href="#main">Skip to content</a>

${sprite}

<header class="top">
  <a class="brand" href="${rel}../"><svg class="logo" aria-hidden="true"><use href="#logo"/></svg>PancakeNotch</a>
  <nav class="top-links" aria-label="Main">
    <a href="${rel}../">Home</a>
    <a href="${rel || './'}" aria-current="${rel ? 'true' : 'page'}">Help</a>
    <a class="hide-sm" href="https://github.com/sickpancake/PancakeNotch">GitHub</a>
  </nav>
  <a class="btn" href="https://github.com/sickpancake/PancakeNotch/releases/latest/download/PancakeNotch.zip">Download<span class="hide-xs">&nbsp;for Mac</span></a>
</header>

<main id="main">
${main}
</main>

<footer class="help-foot">
  <div class="legal-lines">
    <p>Free software under the <a class="text-link" href="https://github.com/sickpancake/PancakeNotch/blob/main/LICENSE">GPL-3.0 licence</a>. No cookies, no analytics.</p>
    <p>Not affiliated with Apple. Mac, MacBook and macOS are trademarks of Apple&nbsp;Inc.</p>
  </div>
  <ul>
    <li><a href="${rel}../">Home</a></li>
    <li><a href="${rel || './'}">Help</a></li>
    <li><a href="https://github.com/sickpancake/PancakeNotch">Source on GitHub</a></li>
    <li><a href="https://github.com/sickpancake/PancakeNotch/releases">Releases</a></li>
    <li><a href="https://github.com/sickpancake/PancakeNotch/issues/new/choose">Report a problem</a></li>
  </ul>
</footer>
</body>
</html>
`
}

const search = (big = false) => `<div class="search${big ? ' search-lg' : ''}" role="search">
    <label class="visually-hidden" for="help-search">Search Help</label>
    <svg class="icon" aria-hidden="true"><use href="#i-search"/></svg>
    <input id="help-search" type="search" placeholder="Search Help" autocomplete="off" spellcheck="false" enterkeyhint="go" role="combobox" aria-autocomplete="list" aria-expanded="false" aria-controls="help-search-results" aria-describedby="help-search-status">
    <ul id="help-search-results" class="search-results" hidden></ul>
    <p id="help-search-status" class="visually-hidden" aria-live="polite"></p>
  </div>`

// crumbs: [[label, href]…], the last one is this page.
function breadcrumbs(crumbs) {
  const items = crumbs.map(([label, href], i) => i === crumbs.length - 1
    ? `<li><span aria-current="page">${esc(label)}</span></li>`
    : `<li><a href="${href}">${esc(label)}</a></li>`)
  return `<nav class="crumbs" aria-label="Breadcrumb"><ol>${items.join('')}</ol></nav>`
}
const breadcrumbData = (crumbs) => `\n<script type="application/ld+json">${JSON.stringify({
  '@context': 'https://schema.org',
  '@type': 'BreadcrumbList',
  itemListElement: crumbs.map(([name, , url], i) => ({ '@type': 'ListItem', position: i + 1, name, item: `${SITE}help/${url}` })),
})}</script>`

function sidebar(rel, current, currentPage) {
  const groups = categories.map((cat) => {
    const here = cat === current
    const inner = here
      ? `<ol>${cat.pages.map((p) => `<li><a href="${rel}${cat.slug}/${p.slug}/"${p.slug === currentPage?.slug ? ' aria-current="page"' : ''}>${esc(p.title)}</a></li>`).join('')}</ol>`
      : ''
    const mark = here ? (currentPage ? ' aria-current="true"' : ' aria-current="page"') : ''
    return `<li><a href="${rel}${cat.slug}/"${mark}>${esc(cat.title)}</a>${inner}</li>`
  })
  return `<nav class="toc help-nav" aria-label="Help topics">
      <p class="toc-title"><a href="${rel}">All help topics</a></p>
      <ol>${groups.join('')}</ol>
    </nav>`
}

const stuck = `<aside class="cta-box" aria-labelledby="stuck-title">
        <div>
          <h2 id="stuck-title">Still stuck?</h2>
          <p>Tell us what's going on and we'll take a look.</p>
        </div>
        <a class="btn btn-lg" href="https://github.com/sickpancake/PancakeNotch/issues/new/choose">Report a problem</a>
      </aside>`

// ---------- Write the pages ----------

fs.rmSync(HELP, { recursive: true, force: true })
const write = (url, html) => {
  fs.mkdirSync(path.join(HELP, url), { recursive: true })
  fs.writeFileSync(path.join(HELP, url, 'index.html'), html)
}

// Help home: the search box and every group with its pages.
const redirects = Object.fromEntries([...owner].map(([id, page]) => [id, page.url + (id === page.id ? '' : `#${id}`)]))
write('', document({
  rel: '',
  url: '',
  title: 'Help · PancakeNotch',
  description: 'Step-by-step help for PancakeNotch: installing, the notch, Now Playing, Calendar, GitHub, the Shelf, AI agents and usage, timers, Keep Awake, notes, privacy and uninstalling.',
  // Old links (help/#first-launch) go straight to the page that has that part now.
  head: `\n<script>(function (m) { var p = m[decodeURIComponent(location.hash.slice(1))]; if (p) location.replace(p); })(${JSON.stringify(redirects)});</script>`,
  main: `  <div class="help-hero">
    <h1>How can we help?</h1>
    <p class="lede">Search, or pick a topic below. PancakeNotch has a Help page of its own too: open the PancakeNotch window and pick <strong>Help</strong> in the sidebar. It checks how things are on your Mac right now.</p>
    ${search(true)}
  </div>

  <div class="help-groups">
${categories.map((cat) => `    <section class="help-group" aria-labelledby="group-${cat.slug}">
      <h2 id="group-${cat.slug}"><a href="${cat.slug}/">${esc(cat.title)}</a></h2>
      <p>${esc(cat.blurb)}</p>
      <ul>${cat.pages.map((p) => `<li><a class="text-link" href="${cat.slug}/${p.slug}/">${esc(p.title)}</a></li>`).join('')}</ul>
    </section>`).join('\n')}
  </div>

  <div class="help-end">
    ${stuck}
  </div>`,
}))

// A group's page: its pages, each with a line about it.
for (const cat of categories) {
  const crumbs = [['Help', '../', ''], [cat.title, '', `${cat.slug}/`]]
  write(`${cat.slug}/`, document({
    rel: '../',
    url: `${cat.slug}/`,
    title: `${cat.title} · PancakeNotch Help`,
    description: cat.blurb,
    head: breadcrumbData(crumbs),
    main: `  <div class="help-bar">
    ${breadcrumbs(crumbs)}
    ${search()}
  </div>
  <div class="help-layout">
    ${sidebar('../', cat)}
    <div class="help-content">
      <h1 class="help-title">${esc(cat.title)}</h1>
      <p class="lede">${esc(cat.blurb)}</p>
      <ul class="page-list">
${cat.pages.map((p) => `        <li><a href="${p.slug}/"><strong>${esc(p.title)}</strong><span>${esc(p.description)}</span></a></li>`).join('\n')}
      </ul>
      ${stuck}
    </div>
  </div>`,
  }))
}

// Each page: its words, then the previous and next page in the order of pages.json.
pages.forEach((page, i) => {
  const crumbs = [['Help', '../../', ''], [page.cat.title, '../', `${page.cat.slug}/`], [page.title, '', page.url]]
  const link = (p, rel, label) => p
    ? `<a class="pager-${rel}" href="../../${p.url}" rel="${rel}"><span>${label}</span>${esc(p.title)}</a>`
    : '<span></span>'
  write(page.url, document({
    rel: '../../',
    url: page.url,
    title: `${page.title} · PancakeNotch Help`,
    description: page.description,
    head: breadcrumbData(crumbs),
    main: `  <div class="help-bar">
    ${breadcrumbs(crumbs)}
    ${search()}
  </div>
  <div class="help-layout">
    ${sidebar('../../', page.cat, page)}
    <article class="help-content" aria-labelledby="${page.id}">
      <h1 class="help-title" id="${page.id}">${esc(page.title)}</h1>
      <div class="topic">
${page.body.trim()}
      </div>
      <nav class="pager" aria-label="Previous and next">
        ${link(pages[i - 1], 'prev', 'Previous')}
        ${link(pages[i + 1], 'next', 'Next')}
      </nav>
      ${stuck}
    </article>
  </div>`,
  }))
})

// ---------- Search data: one entry per page and per part of a page ----------

const entries = pages.flatMap((page) => {
  const [intro, ...parts] = page.body.split(/(?=<h2 id=")/)
  const where = page.cat.title
  return [
    { t: page.title, p: where, u: page.url, x: `${page.description} ${plain(intro)}`.trim() },
    ...parts.map((part) => {
      const [, id, heading] = part.match(/^<h2 id="([^"]+)">([\s\S]*?)<\/h2>/)
      return { t: plain(heading), p: `${where} › ${page.title}`, u: `${page.url}#${id}`, x: plain(part.slice(part.indexOf('</h2>'))) }
    }),
  ]
})
fs.writeFileSync(path.join(HELP, 'search.json'), JSON.stringify(entries))

// ---------- Sitemap ----------

const sitemap = path.join(OUT, 'sitemap.xml')
if (fs.existsSync(sitemap)) {
  const xml = fs.readFileSync(sitemap, 'utf8')
  const urls = [...categories.map((cat) => `${cat.slug}/`), ...pages.map((p) => p.url)]
    .map((url) => `  <url><loc>${SITE}help/${url}</loc></url>\n`).join('')
  fs.writeFileSync(sitemap, xml.replace('</urlset>', `${urls}</urlset>`))
}

console.log(`Help ready: ${pages.length} pages in ${categories.length} groups, ${entries.length} search entries`)
