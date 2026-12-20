import XCTest
@testable import SpotPinyinCore

final class ChineseIMESegmenterTests: XCTestCase {
    private let s = ChineseIMESegmenter.sixPerEmSpace

    func testFullPinyinSegmentationGeneratesBothASCIIAndU2006() {
        let bili = ChineseIMESegmenter.generateIMEVariants(for: "bilibili")
        XCTAssertTrue(bili.contains("bi li bi li"))
        XCTAssertTrue(bili.contains("bi\(s)li\(s)bi\(s)li"))
    }

    func testInitialsSegmentation() {
        let blbl = ChineseIMESegmenter.generateIMEVariants(for: "blbl")
        XCTAssertTrue(blbl.contains("b l b l"))
        XCTAssertTrue(blbl.contains("b\(s)l\(s)b\(s)l"))
    }

    func testTwoLetterInitialsSegmentation() {
        let wx = ChineseIMESegmenter.generateIMEVariants(for: "wx")
        XCTAssertTrue(wx.contains("w x"))
        XCTAssertTrue(wx.contains("w\(s)x"))
    }

    func testFiveLetterInitialsSegmentation() {
        let hdjsq = ChineseIMESegmenter.generateIMEVariants(for: "hdjsq")
        XCTAssertTrue(hdjsq.contains("h d j s q"))
        XCTAssertTrue(hdjsq.contains("h\(s)d\(s)j\(s)s\(s)q"))
    }

    func testRetroflexInitialsZhChShGrouping() {
        let shzs = ChineseIMESegmenter.generateIMEVariants(for: "shzs")
        XCTAssertTrue(shzs.contains("sh z s"))
        XCTAssertTrue(shzs.contains("sh\(s)z\(s)s"))

        let zhc = ChineseIMESegmenter.generateIMEVariants(for: "zhchsh")
        XCTAssertTrue(zhc.contains("zh ch sh"))
        XCTAssertTrue(zhc.contains("zh\(s)ch\(s)sh"))
    }

    func testZeroInitialVowelSyllables() {
        let aiai = ChineseIMESegmenter.generateIMEVariants(for: "aiai")
        XCTAssertTrue(aiai.contains("ai ai"))
        XCTAssertTrue(aiai.contains("ai\(s)ai"))

        let erou = ChineseIMESegmenter.generateIMEVariants(for: "erou")
        XCTAssertTrue(erou.contains("er ou"))
    }

    func testAmbiguousNasalBoundaryFangan() {
        let fangan = ChineseIMESegmenter.generateIMEVariants(for: "fangan")
        XCTAssertTrue(fangan.contains("fang an"))
        XCTAssertTrue(fangan.contains("fan gan"))
        XCTAssertTrue(fangan.contains("fang\(s)an"))
        XCTAssertTrue(fangan.contains("fan\(s)gan"))
    }

    func testAmbiguousNasalBoundaryXianyu() {
        let xianyu = ChineseIMESegmenter.generateIMEVariants(for: "xianyu")
        XCTAssertTrue(xianyu.contains("xian yu"))
        XCTAssertTrue(xianyu.contains("xi an yu"))
    }

    func testAmbiguousNasalBoundaryChangan() {
        let changan = ChineseIMESegmenter.generateIMEVariants(for: "changan")
        XCTAssertTrue(changan.contains("chang an"))
        XCTAssertTrue(changan.contains("chan gan"))
    }

    func testSafariIMESegmentation() {
        let safari = ChineseIMESegmenter.generateIMEVariants(for: "Safari")
        XCTAssertTrue(safari.contains("sa fa ri"))
        XCTAssertTrue(safari.contains("sa\(s)fa\(s)ri"))
    }

    func testChromeIntermediateAndFinalIMESegmentation() {
        let chrome = ChineseIMESegmenter.generateIMEVariants(for: "Chrome")
        XCTAssertTrue(chrome.contains("ch\(s)r\(s)o\(s)me"))
        XCTAssertTrue(chrome.contains("ch\(s)ro\(s)me"))
    }

    func testCursorIntermediateAndFinalIMESegmentation() {
        let cursor = ChineseIMESegmenter.generateIMEVariants(for: "Cursor")
        XCTAssertTrue(cursor.contains("cu\(s)r\(s)s\(s)o\(s)r"))
        XCTAssertTrue(cursor.contains("cu\(s)r\(s)so\(s)r"))
    }

    func testWeChatIntermediateAndFinalIMESegmentation() {
        let wechat = ChineseIMESegmenter.generateIMEVariants(for: "WeChat")
        XCTAssertTrue(wechat.contains("w\(s)e\(s)cha\(s)t"))
        XCTAssertTrue(wechat.contains("we\(s)cha\(s)t"))
    }

    func testTelegramIntermediateAndFinalIMESegmentation() {
        let tg = ChineseIMESegmenter.generateIMEVariants(for: "Telegram")
        XCTAssertTrue(tg.contains("te\(s)le\(s)g\(s)r\(s)a\(s)m"))
        XCTAssertTrue(tg.contains("te\(s)le\(s)g\(s)ra\(s)m"))
    }

    func testTyporaAndXcodeSegmentation() {
        let typora = ChineseIMESegmenter.generateIMEVariants(for: "Typora")
        XCTAssertTrue(typora.contains("t\(s)y\(s)po\(s)r\(s)a") || typora.contains("ty\(s)po\(s)ra"))

        let xcode = ChineseIMESegmenter.generateIMEVariants(for: "Xcode")
        XCTAssertTrue(xcode.contains("x\(s)c\(s)o\(s)de") || xcode.contains("x\(s)co\(s)de"))
    }

    func testAlipayAndNeteaseAliasSegmentation() {
        let alipay = ChineseIMESegmenter.generateIMEVariants(for: "alipay")
        XCTAssertTrue(alipay.contains("a\(s)li\(s)pa\(s)y"))

        let netease = ChineseIMESegmenter.generateIMEVariants(for: "netease")
        XCTAssertTrue(netease.contains("ne\(s)te\(s)a\(s)se"))
    }

    func testDigitRunPreservation() {
        let onePass = ChineseIMESegmenter.generateIMEVariants(for: "1Password")
        XCTAssertTrue(onePass.contains { $0.hasPrefix("1 ") || $0.hasPrefix("1\(s)") })

        let jqka = ChineseIMESegmenter.segmentWord("10jqka")
        XCTAssertEqual(jqka.first, "10")
    }

    func testMultiWordEnglishAppSegmentation() {
        let gc = ChineseIMESegmenter.generateIMEVariants(for: "Google Chrome")
        XCTAssertFalse(gc.isEmpty)
        XCTAssertTrue(gc.contains { $0.contains(s) })
    }

    func testSingleSyllableWordProducesNoSpacedVariant() {
        // "bob" -> "bo" + "b" (2 tokens, needs bridge)
        XCTAssertTrue(ChineseIMESegmenter.needsEnglishIMEBridge("Bob"))
        // "mi" -> 1 single valid syllable, never split by IME!
        XCTAssertFalse(ChineseIMESegmenter.needsEnglishIMEBridge("Mi"))
        XCTAssertTrue(ChineseIMESegmenter.generateIMEVariants(for: "mi").isEmpty)
    }

    func testNeedsEnglishIMEBridgeClassification() {
        XCTAssertTrue(ChineseIMESegmenter.needsEnglishIMEBridge("Safari"))
        XCTAssertTrue(ChineseIMESegmenter.needsEnglishIMEBridge("Cursor"))
        XCTAssertTrue(ChineseIMESegmenter.needsEnglishIMEBridge("Telegram"))
        XCTAssertFalse(ChineseIMESegmenter.needsEnglishIMEBridge("An"))
        XCTAssertFalse(ChineseIMESegmenter.needsEnglishIMEBridge(""))
    }

    func testFormatKnownSyllablesHelper() {
        let formatted = ChineseIMESegmenter.formatKnownSyllables(["wei", "xin"])
        XCTAssertEqual(formatted, ["wei xin", "wei\(s)xin"])
        XCTAssertTrue(ChineseIMESegmenter.formatKnownSyllables(["shu"]).isEmpty)
    }

    func testStandardSyllableLookup() {
        XCTAssertTrue(ChineseIMESegmenter.isStandardSyllable("zhuang"))
        XCTAssertTrue(ChineseIMESegmenter.isStandardSyllable("lv"))
        XCTAssertFalse(ChineseIMESegmenter.isStandardSyllable("we"))
        XCTAssertFalse(ChineseIMESegmenter.isStandardSyllable("rom"))
    }
}
