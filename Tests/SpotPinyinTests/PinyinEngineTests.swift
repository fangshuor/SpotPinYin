import XCTest
@testable import SpotPinyinCore

final class PinyinEngineTests: XCTestCase {
    private let engine = PinyinEngine()

    func testBasicChineseAppNames() {
        let bili = engine.convert("哔哩哔哩", bundleIdentifier: "com.bilibili.bilibiliPC")
        XCTAssertEqual(bili.fullPinyin, "bilibili")
        XCTAssertEqual(bili.initials, "blbl")
        XCTAssertEqual(bili.titleCasePinyin, "Bilibili")
        XCTAssertTrue(bili.prefixes.contains("bili"))
        XCTAssertTrue(bili.dictionaryAliases.contains("b站"))

        let douyin = engine.convert("抖音", bundleIdentifier: "com.bytedance.douyin.desktop")
        XCTAssertEqual(douyin.fullPinyin, "douyin")
        XCTAssertEqual(douyin.initials, "dy")
        XCTAssertTrue(douyin.dictionaryAliases.contains("dou"))
    }

    func testCriticalPolyphones() {
        // 网易云音乐 -> yinyue (NOT yinle)
        let netease = engine.convert("网易云音乐")
        XCTAssertEqual(netease.fullPinyin, "wangyiyunyinyue")
        XCTAssertEqual(netease.initials, "wyyyy")
        XCTAssertTrue(netease.prefixes.contains("wangyi"))
        XCTAssertTrue(netease.dictionaryAliases.contains("netease"))

        // 重庆银行 -> chongqingyinhang (NOT chongqingyinxing or zhongqingyinxing)
        let cqBank = engine.convert("重庆银行")
        XCTAssertEqual(cqBank.fullPinyin, "chongqingyinhang")
        XCTAssertEqual(cqBank.initials, "cqyh")

        // 高德地图 -> gaodeditu (NOT gaodedetu)
        let amap = engine.convert("高德地图")
        XCTAssertEqual(amap.fullPinyin, "gaodeditu")
        XCTAssertEqual(amap.initials, "gddt")
        XCTAssertTrue(amap.dictionaryAliases.contains("amap"))

        // Unseen compound apps containing polyphone phrases
        let unknownMusic = engine.convert("星河音乐厅")
        XCTAssertEqual(unknownMusic.fullPinyin, "xingheyinyueting")
        XCTAssertEqual(unknownMusic.initials, "xhyyt")

        let unknownMap = engine.convert("离线地图助手")
        XCTAssertEqual(unknownMap.fullPinyin, "lixiandituzhushou")
        XCTAssertEqual(unknownMap.initials, "lxdtzs")

        let unknownBank = engine.convert("宁波银行")
        XCTAssertEqual(unknownBank.fullPinyin, "ningboyinhang")
        XCTAssertEqual(unknownBank.initials, "nbyh")

        // 图乐园 -> le (NOT yue)
        let playground = engine.convert("图乐园")
        XCTAssertEqual(playground.fullPinyin, "tuleyuan")
        XCTAssertEqual(playground.initials, "tly")

        // 调度中心 -> diaodu (NOT tiaodu)
        let missionControl = engine.convert("调度中心")
        XCTAssertEqual(missionControl.fullPinyin, "diaoduzhongxin")
        XCTAssertEqual(missionControl.initials, "ddzx")
    }

    func testMixedLatinAndChineseAppNames() {
        let mirroring = engine.convert("iPhone镜像")
        XCTAssertEqual(mirroring.fullPinyin, "iphonejingxiang")
        XCTAssertEqual(mirroring.initials, "ijx")
        XCTAssertEqual(mirroring.pureChineseFullPinyin, "jingxiang")
        XCTAssertEqual(mirroring.pureChineseInitials, "jx")

        let qqMusic = engine.convert("QQ音乐")
        XCTAssertEqual(qqMusic.fullPinyin, "qqyinyue")
        XCTAssertEqual(qqMusic.initials, "qyy")
        XCTAssertEqual(qqMusic.pureChineseFullPinyin, "yinyue")
        XCTAssertEqual(qqMusic.pureChineseInitials, "yy")
    }

    func testUmlautVInputVariant() {
        // 绿洲 -> primary "luzhou", v-variant alias "lvzhou"
        let lvzhou = engine.convert("绿洲")
        XCTAssertEqual(lvzhou.fullPinyin, "luzhou")
        XCTAssertTrue(lvzhou.dictionaryAliases.contains("lvzhou"))
    }

    func testUserPinyinOverride() {
        let custom = engine.convert("某多音字应用", pinyinOverride: "mou duo yin zi")
        XCTAssertEqual(custom.fullPinyin, "mouduoyinzi")
        XCTAssertEqual(custom.initials, "mdyz")
    }
}
