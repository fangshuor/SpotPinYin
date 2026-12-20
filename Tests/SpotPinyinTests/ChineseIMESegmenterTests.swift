import XCTest
@testable import SpotPinyinCore

final class ChineseIMESegmenterTests: XCTestCase {
    func testPinyinAndInitialIMESegmentation() {
        let s = ChineseIMESegmenter.sixPerEmSpace

        let bili = ChineseIMESegmenter.generateIMEVariants(for: "bilibili")
        XCTAssertTrue(bili.contains("bi li bi li"))
        XCTAssertTrue(bili.contains("bi\(s)li\(s)bi\(s)li"))

        let blbl = ChineseIMESegmenter.generateIMEVariants(for: "blbl")
        XCTAssertTrue(blbl.contains("b l b l"))
        XCTAssertTrue(blbl.contains("b\(s)l\(s)b\(s)l"))

        // Retroflex initial awareness (sh + z + s)
        let shzs = ChineseIMESegmenter.generateIMEVariants(for: "shzs")
        XCTAssertTrue(shzs.contains("sh z s"))
        XCTAssertTrue(shzs.contains("sh\(s)z\(s)s"))

        // Ambiguous Pinyin syllable boundary ("fangan" -> both "fan gan" and "fang an")
        let fangan = ChineseIMESegmenter.generateIMEVariants(for: "fangan")
        XCTAssertTrue(fangan.contains("fan\(s)gan") || fangan.contains("fang\(s)an"))
        XCTAssertTrue(fangan.contains("fang an"))
        XCTAssertTrue(fangan.contains("fan gan"))
    }

    func testEnglishWordIMESegmentationCoversIntermediateAndFinalStates() {
        let s = ChineseIMESegmenter.sixPerEmSpace

        let safari = ChineseIMESegmenter.generateIMEVariants(for: "Safari")
        XCTAssertTrue(safari.contains("sa fa ri"))
        XCTAssertTrue(safari.contains("sa\(s)fa\(s)ri"))

        // "chrome" -> strict "ch r o me" AND transient prefix "ch ro me"
        let chrome = ChineseIMESegmenter.generateIMEVariants(for: "Chrome")
        XCTAssertTrue(chrome.contains("ch\(s)r\(s)o\(s)me"))
        XCTAssertTrue(chrome.contains("ch\(s)ro\(s)me"))

        // "cursor" -> strict "cu r s o r" AND transient prefix "cu r so r"
        let cursor = ChineseIMESegmenter.generateIMEVariants(for: "Cursor")
        XCTAssertTrue(cursor.contains("cu\(s)r\(s)s\(s)o\(s)r"))
        XCTAssertTrue(cursor.contains("cu\(s)r\(s)so\(s)r"))

        // "wechat" -> strict "w e cha t" AND transient prefix "we cha t"
        let wechat = ChineseIMESegmenter.generateIMEVariants(for: "WeChat")
        XCTAssertTrue(wechat.contains("w\(s)e\(s)cha\(s)t"))
        XCTAssertTrue(wechat.contains("we\(s)cha\(s)t"))
    }
}
