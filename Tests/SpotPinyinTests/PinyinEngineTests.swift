import XCTest
@testable import SpotPinyinCore

final class PinyinEngineTests: XCTestCase {
    private let engine = PinyinEngine()

    // MARK: - Basic Apps & Initials (1-6)

    func testBilibiliAliasesAndPrefixes() {
        let r = engine.convert("哔哩哔哩", bundleIdentifier: "com.bilibili.bilibiliPC")
        XCTAssertEqual(r.fullPinyin, "bilibili")
        XCTAssertEqual(r.initials, "blbl")
        XCTAssertEqual(r.titleCasePinyin, "Bilibili")
        XCTAssertTrue(r.prefixes.contains("bili"))
        XCTAssertTrue(r.prefixes.contains("bilibi"))
        XCTAssertTrue(r.dictionaryAliases.contains("b站"))
    }

    func testDouyinAliases() {
        let r = engine.convert("抖音", bundleIdentifier: "com.bytedance.douyin.desktop")
        XCTAssertEqual(r.fullPinyin, "douyin")
        XCTAssertEqual(r.initials, "dy")
        XCTAssertTrue(r.dictionaryAliases.contains("dou"))
        XCTAssertTrue(r.dictionaryAliases.contains("tiktokcn"))
    }

    func testWeChatAndWeCom() {
        let wx = engine.convert("微信", bundleIdentifier: "com.tencent.xinWeChat")
        XCTAssertEqual(wx.fullPinyin, "weixin")
        XCTAssertEqual(wx.initials, "wx")
        XCTAssertTrue(wx.dictionaryAliases.contains("wechat"))

        let qw = engine.convert("企业微信", bundleIdentifier: "com.tencent.WeWorkMac")
        XCTAssertEqual(qw.fullPinyin, "qiyeweixin")
        XCTAssertEqual(qw.initials, "qywx")
        XCTAssertTrue(qw.dictionaryAliases.contains("wecom"))
    }

    func testFeishuAndDingTalk() {
        let fs = engine.convert("飞书")
        XCTAssertEqual(fs.fullPinyin, "feishu")
        XCTAssertEqual(fs.initials, "fs")
        XCTAssertTrue(fs.dictionaryAliases.contains("lark"))

        let dd = engine.convert("钉钉")
        XCTAssertEqual(dd.fullPinyin, "dingding")
        XCTAssertEqual(dd.initials, "dd")
        XCTAssertTrue(dd.dictionaryAliases.contains("dingtalk"))
    }

    func testNeteaseBrandAbbreviationsAndHybridAliases() {
        let wy = engine.convert("网易云音乐", bundleIdentifier: "com.netease.163music")
        XCTAssertEqual(wy.fullPinyin, "wangyiyunyinyue")
        XCTAssertEqual(wy.initials, "wyyyy")
        XCTAssertTrue(wy.dictionaryAliases.contains("wyy"))
        XCTAssertTrue(wy.dictionaryAliases.contains("wyymusic"))
        XCTAssertTrue(wy.dictionaryAliases.contains("netease"))
    }

    func testSingleCharacterChineseName() {
        let r = engine.convert("书")
        XCTAssertEqual(r.fullPinyin, "shu")
        XCTAssertEqual(r.initials, "s")
        XCTAssertTrue(r.prefixes.isEmpty)
    }

    // MARK: - Polyphones (7-17)

    func testPolyphoneYueVsLe() {
        XCTAssertEqual(engine.convert("音乐").fullPinyin, "yinyue")
        XCTAssertEqual(engine.convert("交响乐团").fullPinyin, "jiaoxiangyuetuan")
        XCTAssertEqual(engine.convert("星河音乐厅").fullPinyin, "xingheyinyueting")
        XCTAssertEqual(engine.convert("图乐园").fullPinyin, "tuleyuan")
        XCTAssertEqual(engine.convert("快乐星球").fullPinyin, "kuailexingqiu")
    }

    func testPolyphoneHangVsXing() {
        XCTAssertEqual(engine.convert("重庆银行").fullPinyin, "chongqingyinhang")
        XCTAssertEqual(engine.convert("宁波银行").fullPinyin, "ningboyinhang")
        XCTAssertEqual(engine.convert("命令行工具").fullPinyin, "minglinghanggongju")
        XCTAssertEqual(engine.convert("行情助手").fullPinyin, "hangqingzhushou")
        XCTAssertEqual(engine.convert("飞行模式").fullPinyin, "feixingmoshi")
    }

    func testPolyphoneDiVsDe() {
        XCTAssertEqual(engine.convert("高德地图").fullPinyin, "gaodeditu")
        XCTAssertEqual(engine.convert("离线地图").fullPinyin, "lixianditu")
        XCTAssertEqual(engine.convert("目的地指南").fullPinyin, "mudidizhinan")
        XCTAssertEqual(engine.convert("得到").fullPinyin, "dedao")
    }

    func testPolyphoneChongVsZhong() {
        XCTAssertEqual(engine.convert("重庆").fullPinyin, "chongqing")
        XCTAssertEqual(engine.convert("批量重命名").fullPinyin, "piliangchongmingming")
        XCTAssertEqual(engine.convert("系统重置").fullPinyin, "xitongchongzhi")
        XCTAssertEqual(engine.convert("重要提醒").fullPinyin, "zhongyaotixing")
    }

    func testPolyphoneChangVsZhang() {
        XCTAssertEqual(engine.convert("长桥").fullPinyin, "changqiao")
        XCTAssertEqual(engine.convert("长江证券").fullPinyin, "changjiangzhengquan")
        XCTAssertEqual(engine.convert("成长记录").fullPinyin, "chengzhangjilu")
    }

    func testPolyphoneDiaoVsTiao() {
        XCTAssertEqual(engine.convert("调度中心").fullPinyin, "diaoduzhongxin")
        XCTAssertEqual(engine.convert("接口调用").fullPinyin, "jiekoudiaoyong")
        XCTAssertEqual(engine.convert("调色大师").fullPinyin, "tiaosedashi")
        XCTAssertEqual(engine.convert("代码调试").fullPinyin, "daimatiaoshi")
    }

    func testPolyphoneBianVsPian() {
        let stickies = engine.convert("便笺")
        XCTAssertEqual(stickies.fullPinyin, "bianjian")
        XCTAssertTrue(stickies.dictionaryAliases.contains("bianqian"))
        XCTAssertEqual(engine.convert("便宜好物").fullPinyin, "pianyihaowu")
    }

    func testPolyphoneCangVsZang() {
        XCTAssertEqual(engine.convert("我的收藏").fullPinyin, "wodeshoucang")
        let xz = engine.convert("西藏旅游")
        XCTAssertEqual(xz.fullPinyin, "xizangluyou")
        XCTAssertTrue(xz.dictionaryAliases.contains("xizanglvyou"))
    }

    func testPolyphoneChuanVsZhuan() {
        XCTAssertEqual(engine.convert("文件传输").fullPinyin, "wenjianchuanshu")
        XCTAssertEqual(engine.convert("名人自传").fullPinyin, "mingrenzizhuan")
    }

    func testPolyphoneDanAndKuaiAndHuan() {
        XCTAssertEqual(engine.convert("滴答清单").fullPinyin, "didaqingdan")
        XCTAssertEqual(engine.convert("会计助手").fullPinyin, "kuaijizhushou")
        XCTAssertEqual(engine.convert("视频会议").fullPinyin, "shipinhuiyi")
        XCTAssertEqual(engine.convert("一键还原").fullPinyin, "yijianhuanyuan")
    }

    func testPolyphoneShuAndZhaoAndJue() {
        XCTAssertEqual(engine.convert("数码测色计").fullPinyin, "shumaceseji")
        XCTAssertEqual(engine.convert("朝阳市民云").fullPinyin, "zhaoyangshiminyun")
        XCTAssertEqual(engine.convert("视觉设计").fullPinyin, "shijuesheji")
    }

    // MARK: - Traditional Chinese Normalization (18-21)

    func testTraditionalChineseNeteaseMusic() {
        let r = engine.convert("網易雲音樂")
        XCTAssertEqual(r.normalizedSimplifiedText, "网易云音乐")
        XCTAssertEqual(r.fullPinyin, "wangyiyunyinyue")
        XCTAssertEqual(r.initials, "wyyyy")
        XCTAssertTrue(r.dictionaryAliases.contains("wyy"))
        XCTAssertTrue(r.dictionaryAliases.contains("netease"))
    }

    func testTraditionalChineseChongqingBankAndMaps() {
        XCTAssertEqual(engine.convert("重慶銀行").fullPinyin, "chongqingyinhang")
        XCTAssertEqual(engine.convert("高德地圖").fullPinyin, "gaodeditu")
    }

    func testTraditionalChineseCapCutAndTencentMeeting() {
        let jy = engine.convert("剪映專業版")
        XCTAssertEqual(jy.fullPinyin, "jianyingzhuanyeban")
        XCTAssertTrue(jy.dictionaryAliases.contains("jianying"))

        let tm = engine.convert("騰訊會議")
        XCTAssertEqual(tm.fullPinyin, "tengxunhuiyi")
        XCTAssertTrue(tm.dictionaryAliases.contains("meeting"))
    }

    func testTraditionalUnseenCompoundPhrase() {
        let r = engine.convert("離線地圖工具")
        XCTAssertEqual(r.fullPinyin, "lixianditugongju")
        XCTAssertEqual(r.initials, "lxdtgj")
    }

    // MARK: - Mixed Script, Hybrid Partial Pinyin & Umlaut ü/v (22-27)

    func testMixedLatinPrefixAndHybridInitials() {
        let r = engine.convert("iPhone镜像")
        XCTAssertEqual(r.fullPinyin, "iphonejingxiang")
        XCTAssertEqual(r.initials, "ijx")
        XCTAssertEqual(r.pureChineseFullPinyin, "jingxiang")
        XCTAssertEqual(r.pureChineseInitials, "jx")
        XCTAssertTrue(r.hybridAliases.contains("iphonejx"))
    }

    func testMixedIWorkAppsHybridInitials() {
        XCTAssertTrue(engine.convert("Keynote讲演").hybridAliases.contains("keynotejy"))
        XCTAssertTrue(engine.convert("Numbers表格").hybridAliases.contains("numbersbg"))
        XCTAssertTrue(engine.convert("Pages文稿").hybridAliases.contains("pageswg"))
    }

    func testMixedMiddleLatinAcronym() {
        let r = engine.convert("音频MIDI设置")
        XCTAssertEqual(r.fullPinyin, "yinpinmidishezhi")
        XCTAssertEqual(r.pureChineseFullPinyin, "yinpinshezhi")
        XCTAssertTrue(r.hybridAliases.contains("ypmidisz"))
    }

    func testMixedTrailingLatinBrand() {
        let r = engine.convert("芒果TV")
        XCTAssertEqual(r.fullPinyin, "mangguotv")
        XCTAssertTrue(r.hybridAliases.contains("mgtv") || r.dictionaryAliases.contains("mgtv"))
    }

    func testUmlautVKeyboardVariants() {
        let lv = engine.convert("绿洲")
        XCTAssertEqual(lv.fullPinyin, "luzhou")
        XCTAssertTrue(lv.dictionaryAliases.contains("lvzhou"))

        let nv = engine.convert("女巫")
        XCTAssertEqual(nv.fullPinyin, "nuwu")
        XCTAssertTrue(nv.dictionaryAliases.contains("nvwu"))
    }

    func testOverridesAndEdgeCases() {
        let customSpaced = engine.convert("多音应用", pinyinOverride: "duo yin ying yong")
        XCTAssertEqual(customSpaced.fullPinyin, "duoyinyingyong")
        XCTAssertEqual(customSpaced.initials, "dyyy")

        let customSingle = engine.convert("多音应用", pinyinOverride: "CustomAlias")
        XCTAssertEqual(customSingle.fullPinyin, "customalias")

        let empty = engine.convert("   \n\t  ")
        XCTAssertEqual(empty.fullPinyin, "")
        XCTAssertTrue(empty.syllables.isEmpty)
    }

    // MARK: - Built-in Dictionary Self-Audit (28-32)

    func testBuiltinDictionaryPassesFullIntegrityAudit() {
        let issues = DictionaryValidator.validateBuiltinDictionary()
        XCTAssertTrue(issues.isEmpty, "BuiltinDictionary validation issues:\n" + issues.joined(separator: "\n"))
    }

    func testBuiltinDictionaryHasNoEmptyOrWhitespaceKeys() {
        for (key, entry) in BuiltinDictionary.appsByChineseName {
            XCTAssertFalse(key.isEmpty)
            XCTAssertEqual(key, key.trimmingCharacters(in: .whitespacesAndNewlines))
            XCTAssertFalse(entry.syllables.isEmpty)
        }
    }

    func testBuiltinDictionarySyllablesAreValidMandarinOrBrandTokens() {
        for (name, entry) in BuiltinDictionary.appsByChineseName {
            for syl in entry.syllables {
                XCTAssertTrue(
                    DictionaryValidator.isValidSyllableOrBrandToken(syl),
                    "Invalid syllable '\(syl)' in '\(name)'"
                )
            }
        }
    }

    func testPhrasePolyphonesHaveNoRuleShadowing() {
        let rules = BuiltinDictionary.phrasePolyphones
        for i in 0..<rules.count {
            for earlier in 0..<i {
                XCTAssertFalse(
                    rules[i].phrase != rules[earlier].phrase && rules[i].phrase.contains(rules[earlier].phrase),
                    "Rule '\(rules[i].phrase)' is shadowed by earlier shorter rule '\(rules[earlier].phrase)'"
                )
            }
        }
    }

    func testDeduplicatePreservingOrderIsCaseInsensitive() {
        let deduped = PinyinEngine.deduplicatePreservingOrder(["Bili", "bili", "BLBL", "blbl", "b站"])
        XCTAssertEqual(deduped, ["Bili", "BLBL", "b站"])
    }

    func testMainstreamAppPolyphonesAndBidirectionalLvLuVariants() {
        XCTAssertEqual(engine.convert("番茄小说").fullPinyin, "fanqiexiaoshuo")
        XCTAssertEqual(engine.convert("番茄小说").initials, "fqxs")
        XCTAssertEqual(engine.convert("薄荷健康").fullPinyin, "bohejiankang")
        XCTAssertEqual(engine.convert("音乐弹唱").fullPinyin, "yinyuetanchang")
        XCTAssertEqual(engine.convert("弹窗拦截").fullPinyin, "tanchuanglanjie")
        XCTAssertEqual(engine.convert("拓词").fullPinyin, "tuoci")
        XCTAssertEqual(engine.convert("厦门银行").fullPinyin, "xiamenyinhang")
        XCTAssertEqual(engine.convert("长沙银行").fullPinyin, "changshayinhang")
        XCTAssertEqual(engine.convert("一目了然").fullPinyin, "yimuliaoran")
        XCTAssertEqual(engine.convert("智能泊车").fullPinyin, "zhinengboche")
        XCTAssertEqual(engine.convert("角色扮演").fullPinyin, "juesebanyan")
        XCTAssertEqual(engine.convert("民族器乐").fullPinyin, "minzuqiyue")

        let ctrip = engine.convert("携程旅行")
        XCTAssertEqual(ctrip.fullPinyin, "xiechenglvxing")
        XCTAssertTrue(ctrip.dictionaryAliases.contains("xiechengluxing"))

        let customTravel = engine.convert("山水旅行社")
        XCTAssertEqual(customTravel.fullPinyin, "shanshuilvxingshe")
        XCTAssertTrue(customTravel.dictionaryAliases.contains("shanshuiluxingshe"))
    }
}
