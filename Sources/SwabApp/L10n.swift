import Foundation
import SwabCore

// The panel's words. English is in the code, as the key of every string, and
// Resources/<language>.lproj/Localizable.strings holds the other languages.
// Tests/SwabCoreTests/LocalizationTests.swift checks that no key is missing.

/// The language picked in Settings.
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case english = "en"
    case portuguese = "pt-BR"

    var id: String { rawValue }

    /// Each language under its own name, the way macOS lists them.
    var name: String {
        switch self {
        case .system: L("System")
        case .english: "English"
        case .portuguese: "Português"
        }
    }
}

enum L10n {
    static let languages = ["en", "pt-BR"]
    static let defaultsKey = "language"

    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var code = "en"
        private var table: [String: String] = [:]

        func set(code: String, table: [String: String]) {
            lock.lock()
            self.code = code
            self.table = table
            lock.unlock()
        }

        func text(_ key: String) -> String {
            lock.lock()
            defer { lock.unlock() }
            return table[key] ?? key
        }

        var current: String {
            lock.lock()
            defer { lock.unlock() }
            return code
        }
    }

    private static let state: State = {
        let state = State()
        let saved = UserDefaults.standard.string(forKey: defaultsKey).flatMap(AppLanguage.init(rawValue:))
        let code = resolve(saved ?? .system)
        state.set(code: code, table: table(for: code))
        return state
    }()

    /// The language in use, "en" or "pt-BR".
    static var code: String { state.current }

    /// For numbers: Portuguese writes 24,3 GB.
    static var locale: Locale { Locale(identifier: code) }

    static func use(_ language: AppLanguage) {
        let code = resolve(language)
        state.set(code: code, table: table(for: code))
    }

    static func text(_ key: String) -> String {
        state.text(key)
    }

    /// The first language of the Mac that Swab has, or English.
    private static func resolve(_ language: AppLanguage) -> String {
        guard language == .system else { return language.rawValue }
        return Bundle.preferredLocalizations(from: languages, forPreferences: Locale.preferredLanguages).first ?? "en"
    }

    private static func table(for code: String) -> [String: String] {
        guard code != "en" else { return [:] }
        let bundled = Bundle.main.url(
            forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: code)
        // `swift run SwabApp` has no bundle, so it reads the file from the checkout.
        let url = bundled ?? URL(fileURLWithPath: "Resources/\(code).lproj/Localizable.strings")
        return (NSDictionary(contentsOf: url) as? [String: String]) ?? [:]
    }
}

/// The text for `key` in the language in use, with the arguments filled in.
/// A key with arguments is a format: %@ for text, %lld for a whole number, %% for a percent sign.
func L(_ key: String, _ arguments: CVarArg...) -> String {
    let format = L10n.text(key)
    return arguments.isEmpty ? format : String(format: format, locale: L10n.locale, arguments: arguments)
}

/// Numbers and times the way the language in use writes them.
enum Wording {
    /// "24.3 GB" in English, "24,3 GB" in Portuguese.
    static func bytes(_ bytes: Int64) -> String {
        let text = formatBytes(bytes)
        let separator = L10n.locale.decimalSeparator ?? "."
        return separator == "." ? text : text.replacingOccurrences(of: ".", with: separator)
    }

    static func bytes(_ bytes: UInt64) -> String {
        self.bytes(Int64(clamping: bytes))
    }

    /// 192 as "3 h 12 min", 180 as "3 h", 45 as "45 min".
    static func duration(minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        if hours > 0 && rest > 0 { return L("%lld h %lld min", hours, rest) }
        if hours > 0 { return L("%lld h", hours) }
        return L("%lld min", rest)
    }

    /// Seconds an app has left as "7 h 42 min", "12 min" or "under 1 min".
    static func timeLeft(seconds: Int) -> String {
        seconds < 60 ? L("under 1 min") : duration(minutes: seconds / 60)
    }

    /// A step of the unused time in full: "15 minutes", "1 hour", "8 hours".
    static func step(_ minutes: Int) -> String {
        if minutes < 60 { return L("%lld minutes", minutes) }
        return minutes == 60 ? L("1 hour") : L("%lld hours", minutes / 60)
    }

    static func pressure(_ pressure: MemoryPressure) -> String {
        switch pressure {
        case .normal: L("Normal pressure")
        case .warning: L("High pressure")
        case .critical: L("Critical pressure")
        }
    }

    /// "1 category" or "7 categories".
    static func categories(_ count: Int) -> String {
        count == 1 ? L("1 category") : L("%lld categories", count)
    }
}
