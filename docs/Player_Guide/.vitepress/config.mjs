// Builds the website straight from the guide's Markdown, so there is no second copy to keep.
import { cpSync, readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { defineConfig } from 'vitepress'

const root = fileURLToPath(new URL('..', import.meta.url))
const repo = 'https://github.com/DavoDC/SSF2_Resources'

// The same anchors GitHub gives headings, so one set of links works in both places.
const slugify = (text) => text.trim().toLowerCase().replace(/[^\p{L}\p{N}_\- ]/gu, '').replaceAll(' ', '-')

const plain = (text) => text.replace(/<[^>]*>/g, '').replace(/\[([^\]]*)\]\([^)]*\)/g, '$1').replace(/\\(.)/g, '$1').replace(/[*`]/g, '').trim()

// One sidebar group per section file, listing its second-level headings.
const sidebar = readdirSync(root)
  .filter((name) => /^0\d-.*\.md$/.test(name))
  .sort()
  .map((name) => {
    const lines = readFileSync(join(root, name), 'utf8').split('\n')
    const page = '/' + name.replace(/\.md$/, '')
    const headings = (mark) => lines.filter((line) => line.startsWith(mark + ' ')).map((line) => plain(line.slice(mark.length)))
    const items = headings('##').filter(Boolean).map((text) => ({ text, link: `${page}#${slugify(text)}` }))
    return { text: headings('#')[0], link: page, collapsed: true, items }
  })

export default defineConfig({
  title: 'SSF2 Player Guide',
  description: 'Install, set up and play Super Smash Flash 2: controls, online play, replays and resources.',
  base: '/SSF2_Resources/',
  head: [['link', { rel: 'icon', type: 'image/png', href: '/SSF2_Resources/images/favicon.png' }]],
  appearance: 'dark',
  srcExclude: ['README.md', 'CLAUDE.md', 'sync/**', 'RAW/**'],
  markdown: {
    anchor: { slugify },
    headers: { slugify },
  },
  // Keep image paths as written: images/ is copied next to the pages by buildEnd.
  vue: { template: { transformAssetUrls: false } },
  themeConfig: {
    nav: [{ text: 'Contents', link: '/' }],
    sidebar,
    search: { provider: 'local' },
    outline: { level: [2, 3] },
    socialLinks: [{ icon: 'github', link: repo }],
  },
  // Pages link to images by relative path, which the bundler does not follow.
  buildEnd: ({ outDir }) => cpSync(join(root, 'images'), join(outDir, 'images'), { recursive: true }),
})
