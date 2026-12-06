import Foundation
import SwabCore

enum Help {
    static func text(for command: CommandName?) -> String {
        switch command {
        case nil: general
        case .status: status
        case .top: top
        case .clean: clean
        case .purge: purge
        case .unused: unused
        }
    }

    static let general = """
        swab \(SwabInfo.version)
        Frees disk space and memory on a Mac, and quits the apps you stopped using.

        Usage: swab <command> [options]

        Commands:
          status     CPU, memory, disk and battery
          top        What is using the most memory or CPU
          clean      Delete caches, logs and other files that get rebuilt
          purge      Flush the file cache from memory
          unused     Quit apps you have stopped using
          help       Show the options of one command

        Options:
          --json         Print JSON instead of text
          --no-color     Print without color
          -h, --help     Show help
          -V, --version  Show the version

        Exit status: 0 done, 1 failed, 2 wrong usage, 3 cancelled.

        """

    static let status = """
        Usage: swab status [--json]

        Shows how busy the CPU is, how much memory and disk are in use, and the
        battery charge. Takes about half a second, because CPU use is measured
        over a short interval.

        Options:
          --json      Print JSON instead of text
          --no-color  Print without color

        """

    static let top = """
        Usage: swab top [--sort memory|cpu] [--limit <count>] [--json]

        Lists what is using the most memory or CPU. An app and its helper
        processes count as one entry, the way Activity Monitor groups them.
        Only your own processes are listed.

        Options:
          --sort memory|cpu    Order by memory or by CPU. The default is memory
          -n, --limit <count>  How many entries to list, 1 to 100. The default is 10
          --json               Print JSON instead of text
          --no-color           Print without color

        CPU is a percent of one core, so 200% means two cores are busy.

        """

    static var clean: String {
        func rows(_ targets: [CleanTarget]) -> String {
            let width = (Catalog.targets.map(\.id.count).max() ?? 0) + 2
            return targets.map { target in
                let about = target.detail.isEmpty ? target.title : "\(target.title). \(target.detail)"
                return "  " + target.id.padding(toLength: width, withPad: " ", startingAt: 0) + about
            }.joined(separator: "\n")
        }
        return """
            Usage: swab clean [<category> ...] [--all] [--dry-run] [--yes] [--json]

            Deletes caches, logs and other files that apps and tools rebuild when
            they need them. With no category named, it cleans the ones that are on
            by default.

            swab lists what it found and asks before it deletes. Where it cannot
            ask, in a pipe or with --json, it stops unless you pass --yes or --dry-run.

            Options:
              -a, --all   Add the categories that are off by default
              --dry-run   List what would be deleted, and delete nothing
              -y, --yes   Delete without asking
              --json      Print JSON instead of text
              --no-color  Print without color

            Categories:
            \(rows(Catalog.targets.filter(\.defaultOn)))

            Off by default:
            \(rows(Catalog.targets.filter { !$0.defaultOn }))

            swab never deletes inside Documents, Desktop, Downloads, Pictures, Movies,
            Music, iCloud Drive, Application Support, Preferences, Keychains, or
            ~/.ssh, ~/.aws, ~/.gnupg, ~/.kube, ~/.docker, ~/.claude, ~/.config and ~/.nvm.

            """
    }

    static let purge = """
        Usage: swab purge [--dry-run] [--json]

        Flushes the file cache from memory by running the purge tool that comes
        with macOS. No file is deleted. macOS refills the cache as you work, so
        this helps most right before something that needs a lot of memory.

        purge runs as root, so swab asks for your password with sudo. Without a
        terminal it shows the macOS password dialog instead.

        Options:
          --dry-run   Show how much cache would be flushed, and change nothing
          --json      Print JSON instead of text
          --no-color  Print without color

        """

    static let unused = """
        Usage: swab unused [<command>] [--json]

        Quits apps you have stopped using. There are two rules, both off until
        you turn them on:

          When unused                  An app that has not been in front for a set time is quit
          When its last window closes  An app is quit when you close its last window

        Apps are quit the way Command-Q quits them, so an app with unsaved changes
        asks you to save first. Nothing is force quit. Finder and background
        processes are never touched.

        The quitting is done by Swab.app in the menu bar, which has to be running.
        This command reads and changes its settings.

        Commands:
          status                     Show the settings and the time each app has left
          on, off                    Turn quitting unused apps on or off
          after <time>               Set how long an app can sit unused: \(AutoQuit.stepList)
          last-window on|off         Turn quitting on last window close on or off
          exclude <app> ...          Keep these apps open when unused
          include <app> ...          Take these apps off that list
          reset [<app> ...]          Start the timer of these apps again, or of all apps

        An <app> is a name such as Safari, or a bundle id such as com.apple.Safari.

        Options:
          --last-window  With exclude or include, use the last-window list instead.
                         Music, Spotify, Podcasts and VLC start out on it
          --json         Print the settings and timers as JSON, also after a change
          --no-color     Print without color

        Counting windows goes through the Accessibility API. macOS asks you to
        allow Swab.app under Privacy & Security the first time.

        The command was called autoquit before, and 'swab autoquit' still works.

        """
}
