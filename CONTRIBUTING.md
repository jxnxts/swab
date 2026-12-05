# Contributing to Swab

Bug reports, fixes and new cleanup categories are welcome. For anything larger than a fix, open an issue first so we can agree on the shape before you write it.

## Build and test

You need macOS 14 or later and the Xcode Command Line Tools. Xcode itself is not required.

```sh
swift build                 # the swab command and the app
swift test                  # the tests
./scripts/build-app.sh      # build/Swab.app and .build/release/swab
```

`swift run swab status` runs the command without installing it. `swift run SwabApp --window` opens the menu bar panel in a plain window, which is easier to work on than the menu bar.

The parser, the output and the safety rules also build on Linux, where `swift test` runs the same tests. Anything that reads the system or shows a window needs a Mac.

## How the code is laid out

| Folder | What is in it |
| --- | --- |
| `Sources/SwabCore` | Reading the system, the cleanup catalog, the safety rules, quitting unused apps |
| `Sources/SwabCLI` | The commands, their help and their output |
| `Sources/swab` | The entry point of the command |
| `Sources/SwabApp` | The menu bar app |

The commands reach the Mac through the `System` protocol. Tests pass in a fake, so no test measures a real disk or deletes a real file. Keep it that way. A new command gets its system access through `System`.

## Adding a cleanup category

1. Add a `CleanTarget` to `Sources/SwabCore/Catalog.swift`. Give it an id in lowercase with hyphens.
2. Only list folders whose contents get rebuilt. If deleting it breaks a tool until it is reinstalled, set `defaultOn: false`.
3. Check that `Safety.canRemove` accepts the paths, and add a test if the category has rules of its own.

Swab never deletes inside the folders in `Safety.deniedFolders`. A change that removes a folder from that list needs a very good reason.

## Changing the output

The JSON keys in `Sources/SwabCLI/Reports.swift` are an interface that scripts depend on. Add keys freely. Renaming or removing one waits for a major version.

`SWAB_PREVIEW=1 swift test --filter Preview` prints every screen of the command with sample data, so you can read a change to the output without a Mac.

Text output follows a few rules. Color and progress lines only appear in a terminal. Every command that deletes has `--dry-run` and asks first. Messages say what happened and what to do next, without exclamation marks.

## Words in the menu bar app

The app is in English and Brazilian Portuguese. English is in the code: every piece of text goes through `L("English text")`, and the English text is the key. The Portuguese is in `Resources/pt-BR.lproj/Localizable.strings`.

When you add or change text, add or change its line in that file. `swift test` fails if a string has no translation, if a translation is left over, or if a view is handed a quoted string without `L`. Write the Portuguese the way a Brazilian app would say it. A word-for-word translation is usually wrong.

The project uses `.strings` files and not a String Catalog, because it builds with `swift build` and the Command Line Tools, and those do not compile `.xcstrings`.

To see the panel in a language, pass it as a preference for one run:

```sh
./scripts/build-app.sh
build/Swab.app/Contents/MacOS/Swab --window -language pt-BR
```

`./scripts/panel-screenshots.sh build/Swab.app shots` saves pictures of every page in both languages. The Screenshots workflow runs it on pull requests that touch the app, for the branch and for its base, and uploads the pictures as an artifact.

The `swab` command prints English only.

## Checking that unused apps get quit

Unit tests cover the rule that decides when an app is due. The part that watches windows and quits apps only runs on a real Mac:

```sh
./scripts/build-app.sh && ./scripts/check-auto-quit.sh
```

The script opens and quits TextEdit a few times. Quit Swab first, and save anything open in TextEdit.

## Pull requests

Keep a pull request to one change. Say what it does and how you tested it. CI builds on macOS and runs the tests, and it has to pass.
