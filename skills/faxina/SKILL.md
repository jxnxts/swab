---
name: faxina
description: Inspect and clean a Mac with the faxina CLI (CPU, memory, disk, battery, top processes, cache cleanup, RAM purge). Use when the user asks about memory pressure, free disk, battery, heavy processes, or safe cache cleanup on macOS, or when an agent needs machine-readable system stats from this computer.
---

# Faxina CLI

Use the `faxina` command on this Mac. It shares its core with the Faxina menu-bar app (`com.jonatassoares.faxina`). Prefer `--json` whenever another step will parse the result.

Requires macOS 14+ and `faxina` on `PATH` (installed to `/opt/homebrew/bin/faxina` or `~/.local/bin/faxina` by `./scripts/build-app.sh --install-cli`).

## Commands

| Intent | Command |
| --- | --- |
| CPU, memory, disk, battery | `faxina status --json` |
| Human-readable status | `faxina status` |
| Who is using memory | `faxina top --json` |
| Who is using CPU | `faxina top --sort cpu -n 15 --json` |
| What a cleanup would remove | `faxina clean --dry-run --json` |
| Include default-off categories in the preview | `faxina clean --all --dry-run --json` |
| Preview specific categories | `faxina clean --only appCaches,dev --dry-run --json` |
| Free file cache from RAM | `faxina ram --json` |
| Version | `faxina --version` |

## Cleaning (destructive)

`faxina clean` **never deletes anything unless `--yes` is present**. `faxina clean` and `faxina clean --dry-run` only measure.

Do **not** run `faxina clean --yes` unless the user explicitly asked to clean. Then show the dry-run first, confirm the categories, and only afterwards run `--yes`.

Default-on categories: `appCaches`, `dev`, `xcode`, `logs`, `docker`, `oldTools`, `claudeTemp`.

Default-off (need `--all` or `--only`): `downloads`, `trash`, `systemQueue`.

- `dev` also runs `brew cleanup` when executed.
- `docker` prunes build cache and unused images, never volumes.
- `trash` empties the Finder Trash (may prompt).
- `systemQueue` clears `/private/var/dirs_cleaner` and asks for the admin password.
- `ram` also asks for the admin password, like the app button. It is not a `sudo` prompt in the terminal. If the user cancels, the command exits with status 1.

## Safety (do not work around this)

The cleaner only deletes catalog contents, stays inside the home folder (except the narrow Claude Code temp and system-queue cases), does not follow symlinks, and never touches Documents, Desktop, Downloads, iCloud, Application Support, Containers, Preferences, Keychains, `.ssh`, `.aws`, `.claude`, or `.config`.

Do not invent extra delete paths. Do not run `rm` yourself to "finish" a cleanup.

## JSON shape (stable fields)

`status`: `version`, `cpu` (`used`, `user`, `system`, `cores`, `usedPercent`), `memory` (byte counts, `pressure`, `pressureLabel`), `disk`, `battery` (or `null` on desktops), `sensors` (cpu + battery again).

`top`: `sort`, `count`, `processes` (`name`, `memoryBytes`, `cpuPercent`, `pids`, `appPath`).

`clean`: `mode` (`dry-run` or `executed`), `selectedBytes`, `categories` (each with `id`, `selected`, `bytes`, `bytesLabel`), `message`. After `--yes`, also `freedBytes` and `diskGainedBytes`.

`ram`: `ok`, `freedBytes`, `cachedBeforeBytes`, `cachedAfterBytes`, `memory`, `message`.

Byte values are integers. Percents are 0–100. CPU `used`/`user`/`system` are 0–1 fractions; `cpuPercent` in `top` is Activity Monitor style (100 = one full core).
