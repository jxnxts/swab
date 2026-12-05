# The demo in the README. Recorded with VHS (https://github.com/charmbracelet/vhs)
# against the real swab binary, by .github/workflows/demo.yml on a macOS runner.
# Nothing here is staged: the sizes are whatever the machine that records has.
#
# To record it on your own Mac: put swab on your PATH, then run `vhs docs/demo.tape`.
# The last command deletes your logs and app caches for real.

Output docs/demo.gif

Require swab

Set Shell bash
Set FontSize 18
Set Width 1100
Set Height 640
Set Padding 28
Set TypingSpeed 60ms

Hide
Type "export PS1='$ ' && clear"
Enter
Show

Type "swab status"
Enter
Sleep 4s

Type "swab top --limit 5"
Enter
Sleep 4s

Type "clear"
Enter
Type "swab clean --dry-run"
Enter
Sleep 14s

Type "clear"
Enter
Type "swab clean logs app-caches"
Enter
Sleep 8s
Type "y"
Sleep 1s
Enter
Sleep 10s
