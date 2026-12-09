import XCTest

final class ProxyFlagTests: XCTestCase {
    func testRegionalIndicatorsDecodeWithoutRelyingOnFontOrLocale() {
        XCTAssertEqual(ProxyFlag.regionCode(for: "🇹🇼"), "TW")
        XCTAssertEqual(ProxyFlag.regionCode(for: "🇺🇸"), "US")
        XCTAssertEqual(ProxyFlag.regionCode(for: "🇪🇺"), "EU")
        XCTAssertNil(ProxyFlag.regionCode(for: "🇹"))
    }

    func testInlineFlagsPreserveOrderWhitespaceAndOtherEmoji() {
        let name = "🇹🇼 台湾🚀 🇺🇸 / 🇯🇵 01"
        XCTAssertEqual(ProxyFlag.segments(in: name), [
            .flag("TW"), .text(" 台湾🚀 "), .flag("US"), .text(" / "), .flag("JP"), .text(" 01")
        ])
        XCTAssertEqual(ProxyFlag.plainName(name), "[TW] 台湾🚀 [US] / [JP] 01")
        XCTAssertEqual(ProxyFlag.segments(in: "节点 🏳️‍🌈 🚀"), [.text("节点 🏳️‍🌈 🚀")])
        XCTAssertEqual(ProxyFlag.segments(in: ""), [])
    }

    func testSubdivisionFlagsAndUnknownCodesHaveReadableNames() {
        let scotland = "\u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}"
        XCTAssertEqual(ProxyFlag.segments(in: scotland + " Glasgow"), [.flag("GB-SCT"), .text(" Glasgow")])
        XCTAssertEqual(ProxyFlag.plainName("🇿🇿 Example"), "[ZZ] Example")
    }

    func testDisplaySegmentsAndPlainNameAddReadableSpacingAroundFlags() {
        XCTAssertEqual(ProxyFlag.displaySegments(in: "🇬🇧United Kingdom 01"), [
            .flag("GB"), .text(ProxyFlag.flagGap + "United Kingdom 01")
        ])
        XCTAssertEqual(ProxyFlag.displaySegments(in: "🇬🇧 United Kingdom 01"), [
            .flag("GB"), .text(ProxyFlag.flagGap + "United Kingdom 01")
        ])
        XCTAssertEqual(ProxyFlag.displaySegments(in: "🇭🇰香港01"), [
            .flag("HK"), .text(ProxyFlag.flagGap + "香港01")
        ])
        XCTAssertEqual(ProxyFlag.displaySegments(in: "🇭🇰🇺🇸IPLC 01"), [
            .flag("HK"), .text(ProxyFlag.adjacentFlagGap), .flag("US"), .text(ProxyFlag.flagGap + "IPLC 01")
        ])
        XCTAssertEqual(ProxyFlag.displaySegments(in: "VIP🇭🇰Hong Kong"), [
            .text("VIP"), .text(" "), .flag("HK"), .text(ProxyFlag.flagGap + "Hong Kong")
        ])
        XCTAssertEqual(ProxyFlag.displaySegments(in: "[🇭🇰]Hong Kong 01"), [
            .text("["), .flag("HK"), .text("]Hong Kong 01")
        ])
        XCTAssertEqual(ProxyFlag.displaySegments(in: "🇭🇰"), [.flag("HK")])
        XCTAssertEqual(ProxyFlag.displaySegments(in: "自动选择"), [.text("自动选择")])
        XCTAssertEqual(ProxyFlag.displaySegments(in: "DIRECT"), [.text("DIRECT")])

        XCTAssertEqual(ProxyFlag.plainName("🇬🇧United Kingdom 01"), "[GB] United Kingdom 01")
        XCTAssertEqual(ProxyFlag.plainName("🇭🇰🇺🇸IPLC 01"), "[HK] [US] IPLC 01")
        XCTAssertEqual(ProxyFlag.plainName("VIP🇭🇰Hong Kong"), "VIP [HK] Hong Kong")
        XCTAssertEqual(ProxyFlag.plainName("[🇭🇰]Hong Kong 01"), "[[HK]]Hong Kong 01")
        XCTAssertEqual(ProxyFlag.plainName("🇭🇰"), "[HK]")
        XCTAssertEqual(ProxyFlag.plainName("自动选择"), "自动选择")
    }

    func testLeadingFlagExtractsSingleLeadingFlagAndRemainder() {
        let tw = ProxyFlag.leadingFlag(in: "🇹🇼Taiwan 04")
        XCTAssertEqual(tw?.code, "TW")
        XCTAssertEqual(tw?.remainder, "Taiwan 04")

        let gb = ProxyFlag.leadingFlag(in: "  🇬🇧 United Kingdom 01")
        XCTAssertEqual(gb?.code, "GB")
        XCTAssertEqual(gb?.remainder, "United Kingdom 01")

        XCTAssertNil(ProxyFlag.leadingFlag(in: "🇭🇰🇺🇸IPLC 01"))
        XCTAssertNil(ProxyFlag.leadingFlag(in: "[🇭🇰]Hong Kong 01"))
        XCTAssertNil(ProxyFlag.leadingFlag(in: "🇹🇼"))
        XCTAssertNil(ProxyFlag.leadingFlag(in: "DIRECT"))
    }
}
