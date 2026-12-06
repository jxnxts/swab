#!/bin/bash
# The release steps. CONTRIBUTING.md has the whole flow.
#   ./scripts/release.sh check           checks that the version is the same in every file that carries it
#   ./scripts/release.sh prepare 2.1.0   on release/2.1.0: writes the version, builds the disk image
#                                        and writes its checksum to the cask
#   ./scripts/release.sh publish         on main, after the release is merged: tags it and publishes
#                                        the GitHub release with the disk image
set -euo pipefail
cd "$(dirname "$0")/.."

INFO=Sources/SwabCore/SwabInfo.swift
PLIST=Resources/Info.plist
FORMULA=Formula/swab.rb
CASK=Casks/swab.rb
DMG=build/Swab.dmg

die() { echo "release: $*" >&2; exit 1; }

# The value between the first pair of double quotes on the first line that matches.
quoted() { grep -m1 -E "$1" "$2" | sed -E 's/^[^"]*"([^"]*)".*$/\1/'; }
# The <string> on the line after a key in the Info.plist.
plist_value() { grep -A1 "<key>$1</key>" "$PLIST" | sed -n 's:.*<string>\(.*\)</string>.*:\1:p'; }

code_version() { quoted 'static let version = "' "$INFO"; }
formula_tag() { sed -nE 's/.*tag: +"([^"]*)".*/\1/p' "$FORMULA" | head -1; }
cask_version() { quoted '^ +version "' "$CASK"; }
cask_sha() { quoted '^ +sha256 "' "$CASK"; }

check() {
    local version failed=0
    version="$(code_version)"
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "$INFO has no version in the form 1.2.3"
    same() {
        if [[ "$2" != "$3" ]]; then
            echo "release: $1 says $2, and $INFO says $3" >&2
            failed=1
        fi
    }
    same "$PLIST (CFBundleShortVersionString)" "$(plist_value CFBundleShortVersionString)" "$version"
    same "$PLIST (CFBundleVersion)" "$(plist_value CFBundleVersion)" "$version"
    same "$FORMULA (tag)" "$(formula_tag)" "v$version"
    same "$CASK (version)" "$(cask_version)" "$version"
    [[ "$(cask_sha)" =~ ^[0-9a-f]{64}$ ]] || { echo "release: $CASK has no sha256" >&2; failed=1; }
    [[ $failed == 0 ]] || exit 1
    echo "Version $version in every file"
}

prepare() {
    local version="${1:-}" branch
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "give the version in the form 1.2.3"
    [[ "$(uname)" == Darwin ]] || die "the disk image needs a Mac"
    branch="$(git branch --show-current)"
    case "$branch" in
        release/*|hotfix/*) ;;
        *) die "prepare runs on a release/ or hotfix/ branch, and this is $branch" ;;
    esac
    if git rev-parse -q --verify "refs/tags/v$version" > /dev/null; then
        die "the tag v$version exists already"
    fi

    sed -i '' -E "s/(static let version = \")[^\"]*/\\1$version/" "$INFO"
    sed -i '' -E "/<key>CFBundle(ShortVersionString|Version)<\\/key>/{n;s:<string>[^<]*</string>:<string>$version</string>:;}" "$PLIST"
    sed -i '' -E "s/(tag: +\"v)[^\"]*/\\1$version/" "$FORMULA"
    sed -i '' -E "s/^( +version \")[^\"]*/\\1$version/" "$CASK"

    ./scripts/build-dmg.sh

    local built
    built="$(build/Swab.app/Contents/Helpers/swab --version)"
    [[ "$built" == "swab $version" ]] || die "the build says \"$built\", not \"swab $version\""

    local sha
    sha="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
    sed -i '' -E "s/^( +sha256 \")[^\"]*/\\1$sha/" "$CASK"

    check
    cat <<EOF

$DMG is the file this release ships. Keep it until you publish: building again
gives a file with another checksum, and the cask on main would not match it.

Next:
  1. Add the release to CHANGELOG.md.
  2. Commit, push, and open a pull request from $branch into main.
  3. After it is merged: git switch main && git pull && ./scripts/release.sh publish
EOF
}

# The section of CHANGELOG.md for one version, without its heading.
notes_for() {
    awk -v heading="## $1" '
        index($0, heading) == 1 { found = 1; next }
        found && /^## / { exit }
        found { print }
    ' CHANGELOG.md | sed -e '/./,$!d'
}

publish() {
    local version tag sha notes
    check
    version="$(code_version)"
    tag="v$version"
    command -v gh > /dev/null || die "publish needs the GitHub CLI, gh"
    [[ "$(git branch --show-current)" == main ]] || die "publish runs on main"
    [[ -z "$(git status --porcelain)" ]] || die "there are changes that are not committed"
    git fetch --quiet --tags origin main
    [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || die "main is not at origin/main. Pull first"
    if git rev-parse -q --verify "refs/tags/$tag" > /dev/null; then
        die "the tag $tag exists already"
    fi
    [[ -f "$DMG" ]] || die "$DMG is missing. It is the file from ./scripts/release.sh prepare"
    sha="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
    [[ "$sha" == "$(cask_sha)" ]] || die "$DMG does not match the sha256 in $CASK. Publish the file that prepare built, or prepare again in a hotfix branch"

    notes="$(mktemp)"
    notes_for "$version" > "$notes"
    [[ -s "$notes" ]] || die "CHANGELOG.md has no section that starts with \"## $version\""

    git tag -a "$tag" -m "Swab $version"
    git push origin "$tag"
    gh release create "$tag" "$DMG" --verify-tag --title "Swab $version" --notes-file "$notes"
    rm -f "$notes"
    cat <<EOF

Published $tag.

Next: bring main back into develop.
  git switch develop && git pull && git merge --no-ff main -m "Merge main into develop after $version" && git push
EOF
}

case "${1:-}" in
    check) check ;;
    prepare) prepare "${2:-}" ;;
    publish) publish ;;
    *)
        echo "Use: release.sh check | prepare <version> | publish" >&2
        exit 2
        ;;
esac
