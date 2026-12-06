<div align="center">

<a href="https://swab.jonatassoares.com/"><img src="docs/cover.png" alt="Swab the deck. Clean up your Mac from the terminal." width="820"></a>

<br><br>

Swab is a command for macOS. It shows what is filling your disk and memory,
deletes the caches that get rebuilt anyway, and quits the apps you left open.
A menu bar app comes with it, for when you would rather click.

[![CI](https://github.com/jxnxts/swab/actions/workflows/ci.yml/badge.svg)](https://github.com/jxnxts/swab/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](#install)

[**Website**](https://swab.jonatassoares.com/) &nbsp;·&nbsp; [**Install**](#install) &nbsp;·&nbsp; [**Usage**](#usage) &nbsp;·&nbsp; [**Menu bar app**](#menu-bar-app) &nbsp;·&nbsp; [**FAQ**](#faq)

</div>

<div align="center">
  <img src="docs/demo.gif" alt="A terminal running swab status, swab top, swab clean --dry-run and swab clean" width="820">
</div>

## Why Swab

A Mac used for development <img src="docs/stickers/laptop.webp" alt="" height="22" align="absmiddle"> fills up on its own. Xcode <img src="docs/stickers/hammer.webp" alt="" height="22" align="absmiddle"> leaves DerivedData behind, every package manager <img src="docs/stickers/box.webp" alt="" height="22" align="absmiddle"> keeps a cache, Docker keeps images no container uses, and the app you opened on Monday <img src="docs/stickers/calendar.webp" alt="" height="22" align="absmiddle"> still holds memory <img src="docs/stickers/ram.webp" alt="" height="22" align="absmiddle"> on Friday. *All of it can go.* Finding it takes a handful of paths and commands that you look up again every time.

Swab knows those paths. `swab clean` lists what it found, with sizes, and asks before it deletes. It only removes files that are rebuilt when something needs them, and there is a list of folders it never enters.

It is also built to be scripted. Every command prints JSON with `--json`, the exit status tells done from failed from cancelled, and a command that deletes will not run unattended unless you pass `--yes`.

## Features

| Command | What it does |
| --- | --- |
| `swab status` | CPU, memory, disk and battery, one line each |
| `swab top` | What is using the most memory or CPU. An app and its helpers count as one entry |
| `swab clean` | Deletes caches, logs, Docker leftovers and old tool versions, after showing sizes and asking |
| `swab purge` | Flushes the file cache from memory |
| `swab unused` | Quits apps you have not used for a set time, or when their last window closes |

- `--dry-run` on every command that deletes or flushes.
- `--json` on every command, with keys that only change in a major version.
- Color and progress lines only in a terminal. A pipe gets plain text, and `NO_COLOR` is respected.
- A [skill](skills/swab/SKILL.md) that teaches a coding agent to use `swab`.

## Install

Swab needs macOS 14 (Sonoma) or later.

### Homebrew

```sh
brew tap jxnxts/swab https://github.com/jxnxts/swab
brew install --cask jxnxts/swab/swab
```

This installs Swab.app and the `swab` command, for Apple silicon and Intel.

To install only the command, leave out `--cask`:

```sh
brew tap jxnxts/swab https://github.com/jxnxts/swab
brew install jxnxts/swab/swab
```

Homebrew builds the command on your Mac, and for that it needs the Xcode Command Line Tools. Add `--HEAD` to build from `develop`, which has what the next release will have. Install the cask or the formula, not both, because both put `swab` in your PATH.

### Download

[Download Swab.dmg](https://github.com/jxnxts/swab/releases/latest/download/Swab.dmg), open it and drag Swab to Applications. Older versions are on the [releases page](https://github.com/jxnxts/swab/releases).

The `swab` command is inside the app. To put it in your PATH:

```sh
sudo mkdir -p /usr/local/bin
sudo ln -sf /Applications/Swab.app/Contents/Helpers/swab /usr/local/bin/swab
```

### The first time you open it

Swab.app is not notarized by Apple yet, so macOS stops it the first time and says it could not verify the app. Open Swab once, then go to System Settings > Privacy & Security and choose Open Anyway. You do this once. If macOS stops the `swab` command from the cask or the disk image, allow it in the same place.

The formula has no such step, because it builds the command on your Mac.

### Build from source

```sh
git clone https://github.com/jxnxts/swab.git
cd swab
./scripts/build-app.sh --install
```

The script builds the command and the menu bar app, copies Swab.app to `/Applications` and puts `swab` in `/opt/homebrew/bin`, `/usr/local/bin` or `~/.local/bin`, whichever it can write to first. Pass `--install-cli` instead to install only the command.

You need the Xcode Command Line Tools (`xcode-select --install`). Xcode itself is not required.

## Usage

```sh
swab status                # CPU, memory, disk and battery
swab top                   # the ten biggest users of memory
swab top --sort cpu -n 5   # the five biggest users of CPU
swab clean --dry-run       # what a cleanup would delete
swab clean                 # delete it, after asking
swab purge                 # flush the file cache from memory
swab unused                # which apps will be quit for being unused, and when
swab help clean            # the options of one command
```

### Clean

`swab clean` measures each category, prints a table with the sizes and asks once before it deletes. With `--dry-run` it stops after the table.

Name categories to clean only those, as in `swab clean xcode docker`. Add `--all` to include the ones that are off by default.

| Category | What it deletes |
| --- | --- |
| `app-caches` | `~/Library/Caches`, except what belongs to Apple and iCloud |
| `dev-caches` | The npm, yarn, bun, uv, pip, Poetry, Gradle, Cargo and node-gyp caches. It also runs `brew cleanup` |
| `xcode` | DerivedData, simulator caches and previews |
| `logs` | `~/Library/Logs` |
| `docker` | Build cache and images no container uses. Volumes are never touched |
| `old-versions` | Old releases of Codex and cursor-agent. The current one stays, and so does any that is running |
| `claude-temp` | Claude Code sessions in `/private/tmp` that are closed and at least a day old |
| `tool-downloads` | Hugging Face models and the browsers Playwright and Puppeteer download. Off by default |
| `trash` | The Trash. Off by default |
| `system-queue` | `/private/var/dirs_cleaner`, where macOS queues old temporary files. Off by default, and it needs the admin password |

### Quit unused apps

Swab can quit the apps you stopped using. There are two rules, and both are off until you turn them on.

The first quits an app that has not been in front for a set time, 8 hours unless you change it. The second quits an app when you close its last window.

```sh
swab unused on                           # quit apps left unused
swab unused after 4h                     # 15m, 30m, 1h, 2h, 4h, 8h, 12h, 24h or 48h
swab unused last-window on               # quit an app when its last window closes
swab unused exclude Xcode Slack          # keep these open when unused
swab unused exclude Mail --last-window   # let Mail stay open without windows
swab unused reset Figma                  # start Figma's timer again
swab unused                              # the settings, and the time each app has left
```

Apps are quit the way Command-Q quits them. An app with unsaved changes asks you to save, and stays open until you answer. Swab never force quits. It leaves Finder alone, along with anything that has no Dock icon. Music, Spotify, Podcasts and VLC start out on the last-window list, because they are meant to keep playing with no window open.

Swab.app does the quitting, so it has to be running in the menu bar. The `swab unused` command reads and changes its settings. Counting windows goes through the Accessibility API, and macOS asks you to allow that the first time.

The command was called `swab autoquit` before, and that name still works.

### Scripts and agents

```sh
swab status --json | jq .disk.freeBytes
swab clean --dry-run --json | jq -r '.categories[] | select(.bytes > 1e9) | .id'
swab clean xcode logs --yes
```

Sizes are in bytes and percents run from 0 to 100. A value that does not apply, such as the battery of a desktop, is `null` and never missing.

| Exit status | Meaning |
| --- | --- |
| 0 | Done |
| 1 | Failed |
| 2 | Wrong usage, including `clean` without `--yes` where it cannot ask |
| 3 | Cancelled, by answering no or by closing the password dialog |

Where there is no terminal to ask in, `swab clean` stops with status 2 before it measures anything, unless you pass `--yes` or `--dry-run`.

## Menu bar app

<div align="center">
  <img src="docs/panel.png" alt="The Swab panel in English: rings for CPU, memory and disk, the Clean up and Free memory buttons, and the Quit unused apps section with its two switches and a Keep open switch for each open app" width="350">
  &nbsp;
  <img src="docs/panel-pt.png" alt="The same panel in Brazilian Portuguese" width="350">
</div>

Swab.app sits in the menu bar and shows the same numbers as `swab status`, with a chart of the last few minutes of CPU and memory. The panel has three sections, and one is open at a time.

| Section | What it is for |
| --- | --- |
| Processes | What is using the most memory or CPU. The button on a row quits that app, after asking |
| What to clean | The categories of `swab clean`, each with its size and a switch. Clean up lists what is switched on, with the total, and deletes after you confirm |
| Quit unused apps | The two rules of `swab unused`, and every open app with the time it has left. Switch on Keep open and Swab never quits that app |

Free memory does what `swab purge` does. The gear opens the settings: memory or CPU use next to the icon, a notification when memory pressure turns critical or the disk is almost full, and opening at login. All of them are off until you turn them on.

Command-1, Command-2 and Command-3 open the sections, Command-comma opens the settings, and Escape cancels a question. Every control has a name for VoiceOver.

### Languages

The app is in English and Brazilian Portuguese. It follows the language of your Mac, and Settings has a Language menu if you want the other one. The `swab` command prints English.

## What Swab never deletes

<img src="docs/stickers/lock.webp" alt="" width="104" align="right">

Swab deletes what is inside the folders of its catalog and nothing else. Those folders are in your home folder, with two exceptions that have narrow rules of their own: closed Claude Code sessions in `/private/tmp`, and the macOS cleanup queue, which only an admin can clear.

It does not follow symbolic links. It never deletes inside Documents, Desktop, Downloads, Pictures, Movies, Music, iCloud Drive, Application Support, Containers, Preferences or Keychains, and it stays out of `~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.kube`, `~/.docker`, `~/.claude`, `~/.config` and `~/.nvm`.

The rules are in [`Safety.swift`](Sources/SwabCore/Safety.swift), and the tests for them are in [`SafetyTests.swift`](Tests/SwabCoreTests/SafetyTests.swift).

## FAQ

### Will I lose anything by cleaning?

Nothing you made. The default categories hold files that apps and tools rebuild or download again. The cost is time. The next Xcode build starts from zero, and the next `npm install` downloads its packages again. The categories that are off by default cost more to get back. Models and browsers are large downloads, and the Trash is gone for good.

### Can I undo a cleanup?

No. Swab deletes the files and does not move them to the Trash. Run `swab clean --dry-run` first. It lists what a cleanup would delete and deletes nothing.

### Does Swab uninstall apps or delete `node_modules`?

No. Swab does not uninstall apps, and it does not look inside your projects. It cleans the folders of its catalog, such as the npm cache in your home folder, and leaves the `node_modules` of a project alone.

### Why does Swab ask for my password?

Two things need root: `swab purge`, because the `purge` tool in macOS does, and the `system-queue` category, because only root can read that folder. In a terminal Swab asks through `sudo`. Without a terminal it shows the macOS password dialog. Nothing else asks.

### Does `swab purge` make my Mac faster?

Usually not. macOS gives the file cache back on its own when an app needs memory. A purge helps right before a job that needs a lot of memory at once, and it makes the number in `swab status` easier to read. Run `swab purge --dry-run` to see how much cache there is first.

### Quit unused apps is on. Why is an app still open?

Check these, in order. Swab.app has to be running, because the command does not quit anything by itself. The app in front is in use and never counts as unused. The app may be set to Keep open, which `swab unused` shows. The app may have asked you to save and be waiting for an answer. To quit an app when its last window closes, Swab.app needs Accessibility permission in System Settings, under Privacy & Security.

That rule only knows the windows it has seen. A window on a Space you have not visited since Swab started is unknown to it.

### Does Swab send anything over the network?

No. Swab has no network code. It reads the system, deletes local files and runs local tools such as `docker` and `brew`, which may use the network themselves.

### Does it run on Linux?

No. Swab reads macOS and nothing else. The parser, the output and the safety rules are tested on Linux in CI, so you can work on those parts there.

## Contributing

Bug reports and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains how to build, how to test, and how to add a cleanup category.

## Acknowledgements

Swab was written from scratch, with ideas from three projects.

- [Stats](https://github.com/exelban/stats) for how to read memory, CPU and battery, and for grouping helper processes under their app.
- [PureMac](https://github.com/momenbasel/PureMac) for which caches are safe to delete.
- [MagicQuit](https://github.com/BigBerny/magicquit) for quitting unused apps. Swab's version follows the behavior MagicQuit describes in its README and shares no code with it.

## License

[MIT](LICENSE). Copyright (c) 2026 Jonatas Soares.
