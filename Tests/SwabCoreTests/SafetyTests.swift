import XCTest
@testable import SwabCore

final class SafetyTests: XCTestCase {
    private var home = ""

    override func setUpWithError() throws {
        // Resolved, because the temporary folder itself sits behind a symlink on macOS.
        let base = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath()
        home = base.appendingPathComponent("swab-tests-\(UUID().uuidString)").path
        for folder in ["Library/Caches/com.example.app", "Documents", ".ssh", "Library/Application Support/App"] {
            try FileManager.default.createDirectory(atPath: "\(home)/\(folder)", withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(atPath: home)
    }

    func testCacheItemsCanBeRemoved() {
        XCTAssertTrue(Safety.canRemove("\(home)/Library/Caches/com.example.app", home: home))
    }

    func testPersonalFoldersAreRefused() {
        XCTAssertFalse(Safety.canRemove("\(home)/Documents", home: home))
        XCTAssertFalse(Safety.canRemove("\(home)/Documents/report.pdf", home: home))
        XCTAssertFalse(Safety.canRemove("\(home)/.ssh/id_ed25519", home: home))
        XCTAssertFalse(Safety.canRemove("\(home)/Library/Application Support/App", home: home))
    }

    func testPathsOutsideHomeAreRefused() {
        XCTAssertFalse(Safety.canRemove("/etc/hosts", home: home))
        XCTAssertFalse(Safety.canRemove(home, home: home))
        XCTAssertFalse(Safety.canRemove("\(home)/Library/Caches/../../../etc", home: home))
    }

    func testSymlinkedFoldersAreNotCleaned() throws {
        #if canImport(Darwin)
        let target = "\(home)/Documents"
        let link = "\(home)/Library/Logs"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: target)
        XCTAssertFalse(Safety.isCleanableRoot(link, home: home))
        XCTAssertFalse(Safety.canRemove("\(link)/report.pdf", home: home))
        #else
        // Foundation on Linux resolves symlinks in standardizingPath, and swab only cleans on macOS.
        throw XCTSkip("the symlink check is macOS behavior")
        #endif
    }

    func testHomeItselfIsNotACleanableFolder() {
        XCTAssertFalse(Safety.isCleanableRoot(home, home: home))
        XCTAssertTrue(Safety.isCleanableRoot("\(home)/Library/Caches", home: home))
    }

    func testCatalogIdsAreUnique() {
        let ids = Catalog.targets.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }
}
