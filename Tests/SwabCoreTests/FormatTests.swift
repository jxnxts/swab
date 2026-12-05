import XCTest
@testable import SwabCore

final class FormatTests: XCTestCase {
    func testBytesUseDecimalUnits() {
        XCTAssertEqual(formatBytes(Int64(0)), "0 B")
        XCTAssertEqual(formatBytes(Int64(999)), "999 B")
        XCTAssertEqual(formatBytes(Int64(1_000)), "1 KB")
        XCTAssertEqual(formatBytes(Int64(512_400)), "512 KB")
        XCTAssertEqual(formatBytes(Int64(340_000_000)), "340 MB")
        XCTAssertEqual(formatBytes(Int64(24_340_000_000)), "24.3 GB")
        XCTAssertEqual(formatBytes(Int64(16_000_000_000)), "16 GB")
        XCTAssertEqual(formatBytes(Int64(1_020_000_000_000)), "1.02 TB")
    }

    func testBytesStepUpInsteadOfPrintingAThousand() {
        XCTAssertEqual(formatBytes(Int64(999_600)), "1 MB")
        XCTAssertEqual(formatBytes(Int64(999_960_000_000)), "1 TB")
    }

    func testNegativeSizesPrintAsZero() {
        XCTAssertEqual(formatBytes(Int64(-5)), "0 B")
    }

    func testPercentIsClampedAndRounded() {
        XCTAssertEqual(formatPercent(0.714), "71%")
        XCTAssertEqual(formatPercent(1.4), "100%")
        XCTAssertEqual(formatPercent(-1), "0%")
    }

    func testMinutes() {
        XCTAssertEqual(formatMinutes(192), "3h 12m")
        XCTAssertEqual(formatMinutes(180), "3h")
        XCTAssertEqual(formatMinutes(45), "45m")
    }

    func testDockerSizes() {
        XCTAssertEqual(Docker.parseSize("20.88GB"), 20_880_000_000)
        XCTAssertEqual(Docker.parseSize("653.7MB (99%)"), 653_700_000)
        XCTAssertEqual(Docker.parseSize("0B"), 0)
        XCTAssertEqual(Docker.parseSize(""), 0)
    }
}
