---
name: swab
description: Inspect and clean a Mac with the swab command (CPU, memory, disk, battery, top processes, cache cleanup, memory purge, quitting unused apps). Use when the user asks about memory pressure, free disk space, battery, heavy processes, safe cache cleanup or quitting unused apps on macOS, or when an agent needs machine-readable system stats from this computer.
---

# swab

Use the `swab` command on this Mac. It shares its code with the Swab menu bar app. Pass `--json` whenever another step will parse the result.

Requires macOS 14 or later and `swab` on `PATH`.

## Commands

| Intent | Command |
| --- | --- |
| CPU, memory, disk, battery | `swab status --json` |
| What is using memory | `swab top --json` |
| What is using CPU | `swab top --sort cpu --limit 15 --json` |
| What a cleanup would delete | `swab clean --dry-run --json` |
| The same, with the off-by-default categories | `swab clean --all --dry-run --json` |
| Preview some categories | `swab clean app-caches dev-caches --dry-run --json` |
| Delete, after the user agreed | `swab clean logs xcode --yes --json` |
| How much file cache a purge would flush | `swab purge --dry-run --json` |
| Flush the file cache from memory | `swab purge --json` |
| Which apps will be quit for being unused, and when | `swab unused --json` |
| Options of one command | `swab help clean` |

Exit status: 0 done, 1 failed, 2 wrong usage, 3 cancelled.

## Cleaning deletes files

`swab clean` asks before deleting when it runs in a terminal. From an agent there is no terminal, so it exits with status 2 unless you pass `--yes` or `--dry-run`.

Do not pass `--yes` unless the user asked for the cleanup. Run `--dry-run` first, show the categories and sizes, and pass `--yes` only after the user agrees.

On by default: `app-caches`, `dev-caches`, `xcode`, `logs`, `docker`, `old-versions`, `claude-temp`.

Off by default, added with `--all` or by name: `tool-downloads`, `trash`, `system-queue`.

- `dev-caches` also runs `brew cleanup`.
- `docker` removes build cache and unused images, never volumes.
- `trash` empties the Finder Trash, and Finder may ask.
- `system-queue` clears `/private/var/dirs_cleaner` and needs the admin password.
- `purge` deletes nothing, and needs the admin password. In a terminal it asks through sudo. Without one it shows the macOS password dialog. A cancelled dialog exits with status 3.

## Safety

The cleaner deletes only what its catalog lists. It stays inside the home folder, apart from the Claude Code temp folder and the system queue, does not follow symlinks, and never deletes inside Documents, Desktop, Downloads, Pictures, Movies, Music, iCloud Drive, Application Support, Containers, Preferences, Keychains, `.ssh`, `.aws`, `.gnupg`, `.kube`, `.docker`, `.claude`, `.config` or `.nvm`.

Do not add delete paths of your own, and do not run `rm` to finish a cleanup.

## Quit unused apps

Swab.app, the menu bar app, does the quitting. `swab unused` reads and changes its settings. Both rules are off until turned on. The command was called `autoquit` before, and that name still works.

| Intent | Command |
| --- | --- |
| Quit apps left unused | `swab unused on`, `swab unused off` |
| Set how long an app can sit unused | `swab unused after 8h` (15m, 30m, 1h, 2h, 4h, 8h, 12h, 24h, 48h) |
| Quit an app when its last window closes | `swab unused last-window on` |
| Keep an app open when unused | `swab unused exclude Xcode` |
| Let an app stay open without windows | `swab unused exclude Xcode --last-window` |
| Take an app off a list | `swab unused include Xcode` |
| Restart an app's timer, or every timer | `swab unused reset Slack`, `swab unused reset` |

Apps are asked to quit the way Command-Q asks. Nothing is force quit. Turn a rule on only when the user asked for it.

## JSON

Keys are camelCase. Sizes are bytes. Percents run from 0 to 100. A value that does not apply is `null`, never left out.

`status`: `version`, `cpu` (`usedPercent`, `userPercent`, `systemPercent`, `cores`), `memory` (`totalBytes`, `usedBytes`, `usedPercent`, `appBytes`, `wiredBytes`, `compressedBytes`, `cachedBytes`, `swapUsedBytes`, `swapTotalBytes`, `pressure` as `normal`, `warning` or `critical`), `disk` (`totalBytes`, `freeBytes`, `usedPercent`), `battery` (`percent`, `charging`, `pluggedIn`, `minutesLeft`), which is `null` on a desktop.

`top`: `sort`, `processes` (`name`, `memoryBytes`, `cpuPercent`, `processCount`, `appPath`). `cpuPercent` is a percent of one core, so 200 means two cores.

`clean`: `mode` (`dry-run` or `deleted`), `selectedBytes`, `categories` (`id`, `title`, `detail`, `defaultOn`, `selected`, `bytes`, `note`, `freedBytes`), and after a delete `freedBytes`, `diskFreeBeforeBytes`, `diskFreeAfterBytes`.

`purge`: `mode` (`dry-run` or `purged`), `cachedBeforeBytes`, `cachedAfterBytes`, `freedBytes`, `memory`.

`unused`: `agentRunning`, `idleQuit`, `idleMinutes`, `idleExclusions`, `lastWindowQuit`, `lastWindowExclusions`, `accessibilityGranted`, `apps` (`name`, `bundleID`, `state` as `in-use`, `counting`, `excluded` or `off`, `idleSeconds`, `secondsLeft`, `excludedFromIdleQuit`, `excludedFromLastWindowQuit`).
