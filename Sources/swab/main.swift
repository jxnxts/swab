import Foundation
import SwabCLI

#if canImport(AppKit)
exit(CLI.run(arguments: Array(CommandLine.arguments.dropFirst()), console: .standard(), host: LiveSystem()).rawValue)
#else
FileHandle.standardError.write(Data("swab: swab only runs on macOS\n".utf8))
exit(1)
#endif
