import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEnv, type Plugin } from 'vite';

// What search engines and answer engines read besides the page: the sitemap,
// robots.txt, llms.txt and the structured data in the head of each page. All
// of it is made here at build time, from the address in .env and from the
// pages themselves, so none of it can say something the page does not.

const here = dirname(fileURLToPath(import.meta.url));
const REPO = 'https://github.com/jxnxts/swab';

const PAGES = [
  { file: 'index.html', path: '', lang: 'en' },
  { file: 'pt/index.html', path: 'pt/', lang: 'pt-BR' },
];

// The crawlers of AI search and answer engines, named so the choice is on
// record: they may read the page and quote it.
const AI_CRAWLERS = [
  'GPTBot',
  'OAI-SearchBot',
  'ChatGPT-User',
  'ClaudeBot',
  'Claude-SearchBot',
  'Claude-User',
  'PerplexityBot',
  'Perplexity-User',
  'Google-Extended',
  'Applebot-Extended',
];

const ENTITIES: Record<string, string> = {
  '&amp;': '&',
  '&lt;': '<',
  '&gt;': '>',
  '&quot;': '"',
  '&#39;': "'",
  '&nbsp;': ' ',
};

/** The text a reader sees in a piece of HTML. */
const text = (html: string) =>
  html
    .replace(/<[^>]+>/g, ' ')
    .replace(/&[a-z#0-9]+;/g, (entity) => ENTITIES[entity] ?? entity)
    .replace(/\s+/g, ' ')
    .replace(/ ([.,;:?!])/g, '$1')
    .trim();

/** The questions of a page and their answers, as the page shows them. */
function questions(html: string): { name: string; answer: string }[] {
  const each =
    /<details class="qa"[^>]*>[\s\S]*?<h3>([\s\S]*?)<\/h3>[\s\S]*?<div class="qa__in">([\s\S]*?)<\/div>\s*<\/div>\s*<\/details>/g;
  return [...html.matchAll(each)].map((match) => ({ name: text(match[1]), answer: text(match[2]) }));
}

/** The version of the app, read from the source so it never falls behind a release. */
function appVersion(): string | undefined {
  const source = resolve(here, '../Sources/SwabCore/SwabInfo.swift');
  if (!existsSync(source)) return undefined;
  return /version = "([^"]+)"/.exec(readFileSync(source, 'utf8'))?.[1];
}

/** The day a file last changed, from git. Without git the sitemap leaves the date out. */
function lastChange(file: string): string | undefined {
  try {
    const day = execFileSync('git', ['log', '-1', '--format=%cs', '--', file], { cwd: here, encoding: 'utf8' }).trim();
    return /^\d{4}-\d{2}-\d{2}$/.test(day) ? day : undefined;
  } catch {
    return undefined;
  }
}

function structuredData(html: string, site: string, page: (typeof PAGES)[number]): string {
  const url = site + page.path;
  const description = /<meta\s+name="description"\s+content="([^"]*)"/.exec(html)?.[1];
  const faq = questions(html);
  const version = appVersion();

  const graph: Record<string, unknown>[] = [
    {
      '@type': 'WebSite',
      '@id': `${site}#website`,
      url: site,
      name: 'Swab',
      inLanguage: PAGES.map((each) => each.lang),
    },
    {
      '@type': 'SoftwareApplication',
      '@id': `${site}#app`,
      name: 'Swab',
      url,
      ...(description ? { description: text(description) } : {}),
      inLanguage: page.lang,
      applicationCategory: 'DeveloperApplication',
      operatingSystem: 'macOS 14 or later',
      ...(version ? { softwareVersion: version } : {}),
      isAccessibleForFree: true,
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
      license: `${REPO}/blob/main/LICENSE`,
      downloadUrl: `${REPO}/releases/latest/download/Swab.dmg`,
      releaseNotes: `${REPO}/blob/main/CHANGELOG.md`,
      image: `${site}og.png`,
      sameAs: [REPO],
      author: { '@type': 'Person', name: 'Jonatas Soares', url: 'https://github.com/jxnxts' },
    },
  ];

  if (faq.length > 0) {
    graph.push({
      '@type': 'FAQPage',
      '@id': `${url}#faq`,
      inLanguage: page.lang,
      mainEntity: faq.map((each) => ({
        '@type': 'Question',
        name: each.name,
        acceptedAnswer: { '@type': 'Answer', text: each.answer },
      })),
    });
  }

  return JSON.stringify({ '@context': 'https://schema.org', '@graph': graph }).replace(/</g, '\\u003c');
}

function sitemap(site: string): string {
  const links = PAGES.map((page) => `    <xhtml:link rel="alternate" hreflang="${page.lang}" href="${site}${page.path}" />`)
    .concat(`    <xhtml:link rel="alternate" hreflang="x-default" href="${site}" />`)
    .join('\n');
  const urls = PAGES.map((page) => {
    const day = lastChange(page.file);
    return [
      '  <url>',
      `    <loc>${site}${page.path}</loc>`,
      ...(day ? [`    <lastmod>${day}</lastmod>`] : []),
      links,
      '  </url>',
    ].join('\n');
  });
  return [
    '<?xml version="1.0" encoding="UTF-8"?>',
    '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">',
    ...urls,
    '</urlset>',
    '',
  ].join('\n');
}

function robots(site: string): string {
  return [
    'User-agent: *',
    'Allow: /',
    '',
    '# AI search and answer engines may read the page and quote it.',
    ...AI_CRAWLERS.map((name) => `User-agent: ${name}`),
    'Allow: /',
    '',
    `Sitemap: ${site}sitemap.xml`,
    '',
  ].join('\n');
}

export function seo(): Plugin {
  let site = 'https://swab.jonatas.sh/';

  return {
    name: 'swab-seo',
    configResolved(config) {
      const address = loadEnv(config.mode, here, 'VITE_').VITE_SITE_URL;
      if (address) site = address.endsWith('/') ? address : `${address}/`;
    },
    transformIndexHtml: {
      order: 'pre',
      handler(html, context) {
        const file = relative(here, context.filename).split('\\').join('/');
        const page = PAGES.find((each) => each.file === file);
        if (!page) return html;
        return [
          {
            tag: 'script',
            attrs: { type: 'application/ld+json' },
            children: structuredData(html, site, page),
            injectTo: 'head',
          },
        ];
      },
    },
    generateBundle() {
      const llms = readFileSync(resolve(here, 'llms.txt'), 'utf8').replaceAll('%SITE_URL%', site);
      const files: Record<string, string> = {
        'sitemap.xml': sitemap(site),
        'robots.txt': robots(site),
        'llms.txt': llms,
      };
      for (const [fileName, source] of Object.entries(files)) {
        this.emitFile({ type: 'asset', fileName, source });
      }
    },
  };
}
