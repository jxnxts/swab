# Swab site

The landing page for [Swab](https://github.com/jxnxts/swab). A static page in English and in Portuguese, built with Vite.

## Run it

You need Node 20.19 or later (22 is what CI uses).

```sh
cd site
npm install
npm run dev        # http://localhost:5173
```

| Script | What it does |
| --- | --- |
| `npm run dev` | Starts the dev server on port 5173, with reload on save |
| `npm run build` | Checks the types, then writes the static site to `site/dist` |
| `npm run preview` | Serves `site/dist` on port 4173, to check a build before it ships |
| `npm run typecheck` | Checks the types and builds nothing |

## How it is built

- **Vite 8 and TypeScript, no framework.** The page is plain HTML in `index.html`, so it reads in full without JavaScript. `pt/index.html` is the same page in Portuguese.
- **CSS by hand.** `src/styles/tokens.css` holds every color, size, radius, shadow and timing. `src/styles/main.css` holds the components. [DESIGN.md](DESIGN.md) explains the system: color, type, stickers and motion.
- **[Motion](https://motion.dev)** for what moves by script: the hero tabs, which take turns on their own until you pick one, and the command each one types, the pinned statement where the clutter piles up and a sponge wipes it away, the reveals as sections come into view, and the questions that open and close. The hero entrance is CSS. Under `prefers-reduced-motion`, and without JavaScript, everything sits in its final place.
- **The panel is code.** The Swab panel in the hero and in the feature card is HTML and SVG, drawn from the SwiftUI sources of the app and run by `src/panel.ts`. It shows the same numbers as the terminal next to it, and it answers clicks. The hero draws a MacBook around the two, in HTML and CSS: the lid with its notch and menu bar, a Dock that loses the apps Swab quits, and the base. It opens as the page comes in. [DESIGN.md](DESIGN.md) says how it is kept in step with the app.
- **Instrument Sans and DM Mono**, self-hosted from the `@fontsource` packages. The page makes two kinds of request to another host. The logos of the tools it names come from [logo.dev](https://logo.dev), and the script asks `api.github.com` once for the number of stars. Instrument Sans is the variable file with the width axis: titles use it condensed, text uses it at normal width. Both are under the SIL Open Font License.

The whole page is about 445 KB over the wire. The two Instrument Sans files are 120 KB of that, and the stickers are 110 KB. The logos are a few kilobytes each and load as they come into view.

The page names Claude Code, Codex, Cursor and Docker because Swab cleans up after them. The strip under the hero shows their marks with no heading, and nothing on the page says they endorse Swab.

## Where the content comes from

Every claim on the page is in the repository's README or in the output of the `swab` command. The terminal in the hero shows the output from `docs/demo.gif`, which CI records with the real binary, copied character for character. The terminal in the first feature card shows `swab help`.

If a command, a flag or a cleanup category changes, change it here too. `rg -n "unused|--dry-run|--json|brew " index.html pt/index.html` finds the places.

## The Portuguese page

`pt/index.html` is a translation of `index.html`, kept in step by hand. A change to the copy or the markup of one is a change to both. The two pages share the styles, the script and the images.

- The terminal stays in English on both pages, because the `swab` command prints English.
- The panel is in Portuguese. `src/panel.ts` has the app's own Portuguese strings, from `Resources/pt-BR.lproj/Localizable.strings`, keyed by the English text as they are there. It picks the language from the `lang` of the page.
- Each page names the other in `<link rel="alternate" hreflang>` and links to it from the nav and the footer. The link is the flag of the other language, drawn inline in the sprite at the top of the page.

The download links point at `releases/latest/download/Swab.dmg`, which GitHub sends to the newest release. They need no change when a version ships.

## The panel and its screenshot

The page draws the panel in code, so a change to the app's panel is a change to `src/panel.ts` and `src/styles/panel.css`. The strings, the sizes and the colors there are copied from `Sources/SwabApp`.

`docs/panel.png`, the screenshot the main README uses, is what the feature card shows when the script does not run. The build copies it and reads its size. To try another file:

```sh
PANEL_IMAGE=/path/to/new-panel.png npm run dev
```

## Search and answer engines

`seo.ts` is a build step. It writes what search engines and AI answer engines read besides the page, from the address in `.env` and from the pages themselves:

- **Structured data** in the head of each page: the site, the app (free, MIT, macOS 14 or later, the version read from `Sources/SwabCore/SwabInfo.swift`) and the questions. The questions are read from the page, so the data cannot say something the page does not.
- **`sitemap.xml`** with both pages, each pointing at the other language. The date is the day git last changed the page.
- **`robots.txt`**, which lets every crawler in, names the crawlers of AI search and answer engines, and points at the sitemap.
- **`llms.txt`**, made from `llms.txt` in this folder. It says in plain text what Swab is, how to install it, what it deletes and what it never deletes, and links to the docs. The footer of both pages links to it as "For AI agents". Edit it when a command or a cleanup category changes.

`404.html` is the page for an address that does not exist. With it in the build, the host answers 404 instead of serving the home page with 200. `public/_headers` keeps the `pages.dev` copies of the site out of search.

When a question is added to one page, add it to the other. The title is under 60 characters and the description under 160.

## Logos

The marks come from logo.dev by domain, such as `https://img.logo.dev/npmjs.com`. The `token` in those addresses is a publishable key, which logo.dev means to be public. To change it, replace it in `index.html` and `pt/index.html`. To limit it to this site, turn on "Allowed domains only" in the logo.dev dashboard.

## Deploy

The production site is at `https://swab.jonatas.sh/`, served by the Cloudflare Pages project `swab`. Its other addresses are `https://swab-6zm.pages.dev/` and the earlier `https://swab.jonatassoares.com/`, which serve the same files.

To publish, build and upload `dist`:

```sh
npm run build
npx wrangler pages deploy dist --project-name swab --branch main
```

Wrangler asks you to log in the first time. `--branch main` makes it the production deployment. Any other branch name gives a preview address and leaves production alone.

The domain is a `CNAME` record in the Cloudflare zone of `jonatas.sh`, from `swab` to `swab-6zm.pages.dev`. `public/_headers` tells Cloudflare to cache the hashed files in `assets/` for a year.

`.github/workflows/site.yml` builds the site on every pull request and push that touches it, as a check. Its deploy job targets GitHub Pages and stays off. `public/CNAME` is there for that job.

Link previews need absolute addresses. Production uses `VITE_SITE_URL=https://swab.jonatas.sh/` in `.env`.

## Images

- `src/assets/horizon-*.avif` and `.webp`: the ground behind the terminal and the panel. Generated with Magnific for this page and cropped to the horizon.
- `src/assets/stickers/*.webp`: the mop, the sponge and the small objects set inside the text. Generated with Magnific for this page as one set, cut out on a transparent background, and exported at 256px for inline use and 720px for the large ones. DESIGN.md has the rules for adding one.
- `src/assets/icon-256.webp` and `public/*.png`: the app icon, from `Resources/AppIcon.icns`.
- `public/og.png`: the link preview, a copy of `docs/cover.png`. `docs/cover.html` is its source and says how to render it.
