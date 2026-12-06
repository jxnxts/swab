import XCTest
import SwabCore

/// The menu bar app only builds on a Mac, but its words are plain files, so
/// these checks read the sources and the .strings tables and run anywhere.
final class LocalizationTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func read(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    private func appSources() throws -> [(name: String, text: String)] {
        let folder = Self.root.appendingPathComponent("Sources/SwabApp")
        return try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasSuffix(".swift") }.sorted()
            .map { ($0, try String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8)) }
    }

    private func matches(_ pattern: String, in text: String, group: Int = 1) -> [String] {
        let regex = try! NSRegularExpression(pattern: pattern)
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: group), in: text).map { String(text[$0]) }
        }
    }

    private func unescaped(_ literal: String) -> String {
        literal.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
    }

    /// Reads `"key" = "value";` lines. Fails on a line that is neither that, a comment, nor empty.
    private func table(_ path: String) throws -> [String: String] {
        var table: [String: String] = [:]
        var inComment = false
        for (number, line) in try read(path).components(separatedBy: "\n").enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if inComment {
                if trimmed.hasSuffix("*/") { inComment = false }
                continue
            }
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("/*") {
                inComment = !trimmed.hasSuffix("*/")
                continue
            }
            let pair = matches(#"^"((?:[^"\\]|\\.)*)" = "((?:[^"\\]|\\.)*)";$"#, in: trimmed, group: 0)
            guard pair.count == 1,
                  let key = matches(#"^"((?:[^"\\]|\\.)*)" = "#, in: trimmed).first,
                  let value = matches(#" = "((?:[^"\\]|\\.)*)";$"#, in: trimmed).first
            else {
                XCTFail("\(path):\(number + 1) is not a \"key\" = \"value\"; line")
                continue
            }
            XCTAssertNil(table[unescaped(key)], "\(path) has \"\(key)\" twice")
            table[unescaped(key)] = unescaped(value)
        }
        return table
    }

    /// The English text of every `L("…")` call in the app.
    private func keysInCode() throws -> Set<String> {
        var keys: Set<String> = []
        for source in try appSources() {
            keys.formUnion(matches(#"\bL\(\s*"((?:[^"\\]|\\.)*)""#, in: source.text).map(unescaped))
        }
        return keys
    }

    /// The words of the catalog, which the panel translates when it shows them.
    private var catalogKeys: Set<String> {
        var keys: Set<String> = []
        for target in Catalog.targets {
            keys.insert(target.title)
            keys.insert(target.unmeasured)
            if !target.detail.isEmpty { keys.insert(target.detail) }
        }
        return keys
    }

    /// The values a format takes, in the order they are passed: ["@", "lld"].
    private func arguments(of format: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: #"%(?:(\d+)\$)?(@|lld|%)"#)
        var inOrder: [String] = []
        var byPosition: [Int: String] = [:]
        for match in regex.matches(in: format, range: NSRange(format.startIndex..., in: format)) {
            let kind = String(format[Range(match.range(at: 2), in: format)!])
            if kind == "%" { continue }
            if let position = Range(match.range(at: 1), in: format).flatMap({ Int(format[$0]) }) {
                byPosition[position] = kind
            } else {
                inOrder.append(kind)
            }
        }
        if byPosition.isEmpty { return inOrder }
        XCTAssertTrue(inOrder.isEmpty, "\"\(format)\" mixes %1$@ with plain %@")
        return byPosition.keys.sorted().map { byPosition[$0]! }
    }

    func testEveryStringHasAPortugueseTranslation() throws {
        let portuguese = try table("Resources/pt-BR.lproj/Localizable.strings")
        let needed = try keysInCode().union(catalogKeys)
        XCTAssertGreaterThan(needed.count, 100)
        for key in needed.sorted() {
            XCTAssertNotNil(portuguese[key], "pt-BR has no translation of \"\(key)\"")
        }
        for key in portuguese.keys.sorted() where !needed.contains(key) {
            XCTFail("pt-BR translates \"\(key)\", which the app no longer uses")
        }
    }

    func testTranslationsTakeTheSameValues() throws {
        for (key, value) in try table("Resources/pt-BR.lproj/Localizable.strings") {
            XCTAssertEqual(arguments(of: value), arguments(of: key), "\"\(key)\" and \"\(value)\" take different values")
            XCTAssertFalse(value.isEmpty, "\"\(key)\" has an empty translation")
        }
    }

    func testOnlyKnownFormatsAreUsed() throws {
        // The check above only knows %@, %lld and %%.
        for key in try keysInCode() {
            let other = matches(#"%(?!(?:\d+\$)?(?:@|lld)|%)"#, in: key.replacingOccurrences(of: "%%", with: ""), group: 0)
            XCTAssertTrue(other.isEmpty, "\"\(key)\" uses a format other than %@, %lld and %%")
        }
    }

    func testNoTextSkipsTheTable() throws {
        // A quoted literal handed straight to a view would stay English in every language.
        let pattern = #"(?:\b(?:Text|Button|Toggle|Picker|Label)\(|\.(?:help|accessibilityLabel|accessibilityValue|accessibilityHint)\()\s*"[^"]"#
        for source in try appSources() {
            let found = matches(pattern, in: source.text, group: 0)
            XCTAssertTrue(found.isEmpty, "\(source.name) shows text that is not looked up: \(found)")
        }
    }

    func testThePermissionTextIsInBothLanguages() throws {
        let english = try table("Resources/en.lproj/InfoPlist.strings")
        let portuguese = try table("Resources/pt-BR.lproj/InfoPlist.strings")
        XCTAssertEqual(Set(english.keys), ["NSAppleEventsUsageDescription"])
        XCTAssertEqual(Set(portuguese.keys), Set(english.keys))

        let plist = try read("Resources/Info.plist")
        XCTAssertTrue(plist.contains("<string>pt-BR</string>"), "Info.plist does not list pt-BR")
        XCTAssertTrue(plist.contains(english["NSAppleEventsUsageDescription"] ?? "?"),
                      "Info.plist and en.lproj/InfoPlist.strings say different things")
    }
}
