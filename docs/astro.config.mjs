import { defineConfig } from 'astro/config'
import starlight from '@astrojs/starlight'
import shiki from './src/grammar.mjs'

export default defineConfig({
  site: 'https://ks250206.github.io',
  base: process.env.SHIKI_BASE || '/',
  trailingSlash: 'always',
  integrations: [
    starlight({
      title: 'Shazo',
      description: '列定義からレコード・型付き操作関数・SQLite / PostgreSQL 用 SQL とマイグレーションを生成する Shiki ライブラリ Shazo（写像）の公式ガイド',
      locales: { root: { label: '日本語', lang: 'ja' } },
      favicon: '/mark.svg',
      logo: { src: './public/mark.svg', alt: '' },
      social: [{ icon: 'github', label: 'GitHub', href: 'https://github.com/ks250206/shazo' }],
      customCss: ['./src/styles/theme.css'],
      expressiveCode: { shiki: { langs: [shiki] } },
      sidebar: [
        {
          label: 'ガイド',
          items: [
            'guide/start',
            'guide/models',
            'guide/codegen',
            'guide/migrations',
            'guide/dialects',
          ],
        },
        {
          label: 'リファレンス',
          items: ['reference/api'],
        },
      ],
    }),
  ],
})
