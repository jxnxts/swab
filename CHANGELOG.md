# Changelog

Every release of Swab, newest first. Versions follow [Semantic Versioning](https://semver.org).

## 2.0.0 (2026-12-05)

The first release under the name Swab. Before it, the project was a menu bar app called Faxina.

- The `swab` command: `status`, `top`, `clean`, `purge` and `unused`. Every command prints JSON with `--json`, and the ones that delete or flush take `--dry-run`.
- Swab.app in the menu bar, in English and Brazilian Portuguese, with Quit unused apps and a Keep open switch for each app.
- A Homebrew cask for the app and the command, a formula for the command alone, and a disk image for Apple silicon and Intel.

The disk image is signed ad hoc and is not notarized, so macOS asks before the first open. The README says how to allow it.
