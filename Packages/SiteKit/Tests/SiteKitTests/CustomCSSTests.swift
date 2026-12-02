import Foundation
import XCTest
@testable import SiteKit

final class CustomCSSTests: XCTestCase {
    let css = ".sqs-audio-embed { margin: 0; }"

    func testWrapHasBeginEndAndMarker() {
        let block = CustomCSSBlock.wrap(css, name: "Music page")
        XCTAssertTrue(block.hasPrefix("/* ===== Website app: Music page (begin) ===== */"))
        XCTAssertTrue(block.hasSuffix("/* ===== Website app: Music page (end) ===== */"))
        XCTAssertTrue(block.contains(css))
        XCTAssertTrue(block.contains(".\(CustomCSSBlock.marker(for: css)) { display: none; }"))
    }

    func testMarkerChangesWithCSS() {
        XCTAssertEqual(CustomCSSBlock.marker(for: css), CustomCSSBlock.marker(for: "  \(css)\n"))
        XCTAssertNotEqual(CustomCSSBlock.marker(for: css), CustomCSSBlock.marker(for: css + " p { color: red; }"))
        XCTAssertTrue(CustomCSSBlock.marker(for: css).hasPrefix("website-app-"))
    }

    func testIsLiveFindsCompiledMarker() {
        let marker = CustomCSSBlock.marker(for: css)
        XCTAssertTrue(CustomCSSBlock.isLive(css: css, siteCSS: "body{margin:0}.\(marker){display:none}"))
        XCTAssertFalse(CustomCSSBlock.isLive(css: css + " ", siteCSS: "body{margin:0}"))
    }

    func testHasContentIgnoresComments() {
        XCTAssertFalse(CustomCSSBlock.hasContent("/* nothing yet */\n  "))
        XCTAssertTrue(CustomCSSBlock.hasContent("/* note */ p { color: red; }"))
    }

    func testMergeReplacesEarlierBlockAndKeepsTheRest() {
        let earlier = CustomCSSBlock.wrap("p { color: blue; }", name: "Music page")
        let existing = "h1 { font-size: 2em; }\n\n" + earlier + "\n\nfooter { opacity: 0.8; }"
        let merged = CustomCSSBlock.merge(css, name: "Music page", into: existing)
        XCTAssertTrue(merged.contains("h1 { font-size: 2em; }"))
        XCTAssertTrue(merged.contains("footer { opacity: 0.8; }"))
        XCTAssertTrue(merged.contains(css))
        XCTAssertFalse(merged.contains("p { color: blue; }"))
        XCTAssertEqual(merged.components(separatedBy: "(begin)").count, 2)

        let appended = CustomCSSBlock.merge(css, name: "Music page", into: "h1 { font-size: 2em; }")
        XCTAssertTrue(appended.hasPrefix("h1 { font-size: 2em; }\n\n/* ===== Website app"))
        XCTAssertEqual(CustomCSSBlock.merge(css, name: "Music page", into: "  "), CustomCSSBlock.wrap(css, name: "Music page"))
    }
}
