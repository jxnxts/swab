# Swab site

The landing page for [Swab](https://github.com/jxnxts/swab). One static page, built with Vite.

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

- **Vite 8 and TypeScript, no framework.** The page is plain HTML in `index.html`, so it reads in full without JavaScript.
- **CSS by hand** in `src/styles/main.css`: one set of tokens for color, type, spacing and radius at the top of the file.
- **[Motion](https://motion.dev)** for the three things that move by script: the tab indicator and the typed command in the hero, and the statement that turns from grey to ink as it scrolls past. The hero entrance is CSS. All of it stops under `prefers-reduced-motion`.
- **Instrument Sans and DM Mono**, self-hosted from the `@fontsource` packages, so the page makes no request to another host. Both are under the SIL Open Font License.

The whole page is about 215 KB over the wire, and more than half of that is the panel screenshot.

## Where the content comes from

Every claim on the page is in the repository's README or in the output of the `swab` command. The terminal in the hero shows the output from `docs/demo.gif`, which CI records with the real binary, copied character for character. The terminal in the first feature card shows `swab help`.

If a command, a flag or a cleanup category changes, change it here too. `rg -n "autoquit|--dry-run|--json" index.html` finds the places.

## Swap the panel screenshot

The page shows the menu bar panel in two places, and both read one file: `docs/panel.png` in the repository root, the same screenshot the main README uses. The build copies it and reads its size, so nothing in `site/` has to change.

To update it, replace `docs/panel.png` with a new screenshot taken at 2x. Any height works. To try another file without replacing that one:

```sh
PANEL_IMAGE=/path/to/new-panel.png npm run dev
```

The alt text says "The Swab panel, open from the menu bar." and names nothing inside the panel, so it holds when the panel changes.

## Deploy

`npm run build` writes a static site to `site/dist`. It uses relative paths, so the same build works at a domain root and under a project path such as `https://jxnxts.github.io/swab/`.

`.github/workflows/site.yml` builds the site on every pull request and push that touches it. Its deploy job publishes to GitHub Pages and is off until you turn Pages on:

1. In the repository, open Settings, then Pages, and choose **GitHub Actions** as the source.
2. Run the **Site** workflow by hand from the Actions tab, or set the repository variable `SITE_AUTODEPLOY` to `true` to publish on every push to `main`.

Link previews need absolute addresses. If the site moves to its own domain, change `VITE_SITE_URL` in `.env`.

## Images

- `src/assets/horizon-*.avif` and `.webp`: the ground behind the terminal and the panel. Generated with Magnific for this page and cropped to the horizon.
- `src/assets/icon-256.webp` and `public/*.png`: the app icon, from `Resources/AppIcon.icns`.
- `public/og.png`: the link preview, a copy of `docs/cover.png`.
