# Swab design system

How the landing page looks and moves, and why. The values live in `src/styles/tokens.css`. The components live in `src/styles/main.css`. If a value is not a token, it is local to one component.

## The idea

Swab cleans a Mac, so the page is about a clean surface. White paper, navy ink, pale sea, and one blue. The only loud things on it are the stickers and one sweep of a sponge.

Three rules follow from that:

1. **One accent.** Blue is the Clean up button in the app. On the page it marks focus, hover and the open question. It never fills a section.
2. **One dark section.** Safety is navy, because it is the part to read slowly. Everything else is light.
3. **One big move.** The statement pins, the clutter piles up while you read, and a sponge wipes it away. Nothing else on the page competes with it.

## Color

| Token | Use |
| --- | --- |
| `--paper` | Page and card background |
| `--mist`, `--mist-2` | Section background, insets inside cards, pills on mist |
| `--sea` | The horizon behind the product shots |
| `--ink` | All text |
| `--ink-2` | Secondary text. 6.4:1 on paper |
| `--line` | Hairlines |
| `--deep`, `--deep-2` | The safety section and its chips |
| `--on-deep`, `--on-deep-2`, `--on-deep-line` | Text and lines on navy |
| `--term` | Terminal windows |
| `--accent`, `--accent-soft` | Focus ring, hover ring, the open chevron |

Every hue sits between 218 and 262 in OKLCH, so the neutrals read as sea and navy and never as grey. Shadows are tinted with the ink. There is no pure black on the page.

## Type

One family at two widths. Instrument Sans is a variable font with a width axis, so display and text come from the same file.

| Role | Token | Setting |
| --- | --- | --- |
| Hero | `--t-hero` | Width 82%, weight 600, tracking -0.035em |
| Section title | `--t-h2` | Same display setting |
| Statement | `--t-statement` | Same display setting, sized by both viewport width and height so it fits the pinned screen |
| Card title | `--t-h3` | Normal width, weight 600 |
| Lead, body, small | `--t-lead`, `--t-body`, `--t-small` | Normal width, weight 400 |
| Code and labels | `--t-mono` | DM Mono |

Emphasis inside a title is the italic of the same family at weight 500: *deck.*, *All of it can go.*, *dry run*. One emphasis per title.

Titles use `text-wrap: balance`. Paragraphs use `text-wrap: pretty`.

## Space, radius and elevation

Space is a 4px scale, `--s-1` to `--s-10`. `--gut` is the page margin, `--gap` is the gap between cards, and `--section` is the padding above and below a section. All three grow at 640, 1024 and 1200 pixels.

Radius has two families. Controls are pills (`--r-pill`). Surfaces have soft corners: `--r-xl` for the stage and the closing card, `--r-lg` for cards, `--r-md` for insets, `--r-sm` and `--r-xs` for code.

Elevation has three steps. `--shadow-1` is a card at rest, `--shadow-2` is a card under the pointer or the nav after you scroll, and `--shadow-3` is the terminal and the panel. Each one starts with a 1px ring in place of a border, so edges stay sharp on any background.

## Stickers

The illustrations are small 3D objects: mop and bucket, sponge, laptop, hammer, box, calendar, memory stick, padlock. They are the page's emoji.

- **Inline** (`.stk`): set in the middle of a sentence at 1.02em, right after the word they picture. Tilted 6 or 7 degrees, alternating. On a dark background use `.stk--tile`, which puts the sticker on a white tile.
- **Art** (`.float`, `.card__art`, `.cta__art`): one large sticker resting on the corner of a surface, half on and half off.

Rules:

- A sticker repeats the word next to it and adds no meaning, so its `alt` is empty.
- At most one sticker per title, and none in body text, labels or buttons.
- Only the mop and the sponge appear large. They are the brand.
- New stickers must match the set: soft clay render, navy, white and sea blue with one warm color, lit from the top left, transparent background. Export at 256px for inline use and 720px for art, as WebP.

## The panel

The menu bar panel on the page is not a screenshot. It is drawn in HTML and SVG from the SwiftUI sources of the app, `Sources/SwabApp/PanelView.swift` and `PanelComponents.swift`, and it works: the gauges tick, the sections open, the switches switch, and Clean up asks before it deletes. `src/panel.ts` runs it and `src/styles/panel.css` draws it.

- **Same measures as the app.** Spacing steps of 4, 6, 8, 12 and 16, radius 10 for boxes and 6 for rows, a 44 point ring with a 4 point line, system type at 13, 11 and 10 points, and the system colors of the dark appearance. When the app changes, change these with it.
- **One unit.** Every length is a multiple of `--u`, one point of the real panel. In a narrow card `--u` shrinks and the whole panel shrinks with it.
- **Same numbers as the terminal.** The panel shows the Mac of the hero terminal: 18% CPU, 6.1 GB of 15 GB, 47.1 GB free of 343.1 GB, and 403 MB to clean. In the hero it follows the tabs. A dry run measures, a cleanup deletes, a status check shows the CPU.
- **Same words as the app.** Every string in the panel is a string of the app, from the same sources.
- **The stage sets its height in the hero.** Next to the terminal the panel keeps one section open, and its top edge is on the line of the terminal's. On a tall stage it ends 24 pixels above the edge of the stage and the open list scrolls inside it, so the three sections stay in view. On a short stage it runs off the edge, as the terminal always does. It is never a short card over empty water, and never cut in the middle by accident.
- **A pointer shows it in use.** In the feature card a pointer clicks through the panel until the visitor does. It waits while the pointer is over the panel or the panel is off screen, and it stops for good at the first click or key.
- The app icons in its lists are small drawings made for this page, not the icons of the apps.

## Logos

The marks next to the names of tools, on the clutter chips and in the list of categories, come from [logo.dev](https://logo.dev) and load from `img.logo.dev`. They are the only requests the page makes to another host.

- A mark stands next to the name of its tool and never replaces it, so its `alt` is empty. If one fails to load, the script removes it and the name stays.
- Marks are 16 or 18 pixels, on a white tile with rounded corners. They keep their own colors, and nothing else on the page takes a color from them.
- No tool mark in a title, a button or the nav.

The nav has one mark of its own, GitHub's, drawn inline in the ink color. It stands in place of the word, so its link has an `aria-label`.

## Motion

Motion says one thing: something gets wiped clean. There are four kinds, and the page does not add a fifth.

| Kind | Where | How |
| --- | --- | --- |
| Pinned scrub | The statement | Scroll position drives it. Words light up, chips appear, then the sponge crosses and pushes the chips off |
| Enter | Titles, cards, rows, the closing card | Runs once when the element comes into view. Titles rise word by word, cards rise out of a 4px blur, the closing card wipes in from the left |
| Parallax | The stage, the floating sponge, the mop | A few percent of travel tied to scroll. The terminal and the panel travel the same distance, so their top edges stay on one line |
| Live | The panel | A reading a second, as in the app. The chart slides one step, the rings follow, a countdown runs |

Timing and easing are tokens:

- `--ease-out` for anything that enters or answers the pointer.
- `--ease-in-out` for anything that travels across the screen.
- `--ease-swap` for an icon that changes in place, such as copy to check.
- `--d-press` 150ms, `--d-fast` 180ms, `--d-base` 300ms, `--d-enter` 600ms, `--d-wipe` 900ms.

Rules:

- A press scales to 0.96. Hover effects sit behind `(hover: hover) and (pointer: fine)`, so a tap never leaves one stuck.
- Animate `transform`, `opacity`, `filter` and `clip-path`. The one exception is the height of an open question.
- The hero tabs play on their own, 7 seconds each, and the pill under the active tab fills to show the time left. They wait while the pointer or the focus is on the stage and while the stage is off screen, and they stop for good at the first click or arrow key. Under `prefers-reduced-motion` they never start.
- Scroll effects use Motion's `scroll()` and `inView()`. No scroll listeners on the window.
- Hidden starting states apply only when the script has run (`.js` on the root) and the visitor has not asked for less motion. Without JavaScript, or under `prefers-reduced-motion`, every element is in its final place, the statement is a plain paragraph, and the questions are native `<details>`.

## Components

| Component | Class | Notes |
| --- | --- | --- |
| Nav | `.nav` | A floating pill. Gains a shadow after 12px of scroll. The GitHub link is the mark alone, `.nav__icon` |
| Button | `.btn`, `.btn--primary`, `.btn--secondary` | 52px tall pill. `.btn--nav` is the small one, `.btn--xl` the large one. One label per action across the page |
| Stage | `.stage` | The horizon with the tabs, the terminal and the panel |
| Panel | `.swp` | The Swab panel, working. See "The panel" |
| Mark | `.lg` | A tool's logo next to its name |
| Statement | `.statement` | The pinned scene |
| Card | `.card` | Bento cell. A soft light follows the pointer |
| Never chip | `.never` | The list of what Swab does not delete |
| Fact row | `.fact` | Label left, proof right |
| Question | `.qa` | A `<details>` card. One open at a time when the script runs |
| Closing card | `.cta` | The horizon again, with the mop |

## Writing

- Sentences are short and say what the command does. No slogans.
- No em dashes. Use a full stop or a comma.
- Commands, flags and paths are in mono.
- One name per thing: "Install with Homebrew" is the same label in the nav, the hero and the closing card. The disk image is "Download the app" on a button and "Download Swab.dmg" where the file is named.
