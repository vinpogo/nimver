import { readFileSync } from 'node:fs'
import { defineConfig } from 'vitepress'
import llmstxt from 'vitepress-plugin-llms'

const repository = 'https://github.com/vinpogo/nimver'
const site = 'https://vinpogo.github.io/nimver'
const { version } = JSON.parse(
  readFileSync(new URL('../../package.json', import.meta.url), 'utf8'),
)

export default defineConfig({
  title: 'nimver',
  description:
    'Semantic versioning, changelogs and releases from Conventional Commits',
  lang: 'en-US',
  base: new URL(site).pathname + '/',
  cleanUrls: true,

  vite: {
    plugins: [llmstxt({ baseUrl: site })],
  },

  themeConfig: {
    nav: [
      { text: 'Guide', link: '/guide/getting-started', activeMatch: '/guide/' },
      { text: 'Reference', link: '/reference/cli', activeMatch: '/reference/' },
      {
        text: `v${version}`,
        items: [
          { text: 'Changelog', link: `${repository}/blob/main/CHANGELOG.md` },
          { text: 'Releases', link: `${repository}/releases` },
          { text: 'npm', link: 'https://www.npmjs.com/package/@vingy/nimver' },
        ],
      },
    ],

    sidebar: [
      {
        text: 'Introduction',
        items: [
          { text: 'Installation', link: '/guide/installation' },
          { text: 'Getting started', link: '/guide/getting-started' },
        ],
      },
      {
        text: 'Guide',
        items: [
          { text: 'Status and history', link: '/guide/status-and-history' },
          { text: 'Commit types', link: '/guide/commit-types' },
          { text: 'Below 1.0.0', link: '/guide/below-one' },
          { text: 'Project manifests', link: '/guide/manifests' },
          { text: 'Monorepos', link: '/guide/monorepos' },
          { text: 'Release tracks', link: '/guide/tracks' },
          { text: 'Scripts and CI', link: '/guide/automation' },
        ],
      },
      {
        text: 'Reference',
        items: [
          { text: 'CLI', link: '/reference/cli' },
          { text: 'Configuration', link: '/reference/configuration' },
        ],
      },
    ],

    socialLinks: [{ icon: 'github', link: repository }],

    search: { provider: 'local' },

    editLink: {
      pattern: `${repository}/edit/main/docs/:path`,
      text: 'Edit this page on GitHub',
    },

    footer: {
      message: 'Released under the MIT License.',
    },
  },
})
