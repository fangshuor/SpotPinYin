import Foundation

public struct DictionaryAppEntry: Equatable, Sendable {
    public let syllables: [String]
    public let aliases: [String]

    public init(_ spacedSyllables: String, aliases: [String] = []) {
        self.syllables = spacedSyllables
            .split(separator: " ")
            .map { $0.lowercased() }
            .filter { !$0.isEmpty }
        self.aliases = aliases.map { $0.lowercased() }
    }
}

public enum BuiltinDictionary {
    /// Exact Simplified Chinese app name -> verified syllables, brand abbreviations, and colloquial aliases.
    public static let appsByChineseName: [String: DictionaryAppEntry] = [
        // Video, Music & Social
        "哔哩哔哩": DictionaryAppEntry("bi li bi li", aliases: ["bili", "b站", "哔站"]),
        "抖音": DictionaryAppEntry("dou yin", aliases: ["dou", "tiktokcn"]),
        "微信": DictionaryAppEntry("wei xin", aliases: ["wechat", "wei"]),
        "企业微信": DictionaryAppEntry("qi ye wei xin", aliases: ["wecom", "wxwork", "qiwei"]),
        "微信读书": DictionaryAppEntry("wei xin du shu", aliases: ["weread"]),
        "微信输入法": DictionaryAppEntry("wei xin shu ru fa", aliases: ["wetype"]),
        "小红书": DictionaryAppEntry("xiao hong shu", aliases: ["rednote", "xiaohong"]),
        "网易云音乐": DictionaryAppEntry("wang yi yun yin yue", aliases: ["wyy", "wyymusic", "wangyi", "netease", "cloudmusic", "yunyinyue"]),
        "QQ音乐": DictionaryAppEntry("qq yin yue", aliases: ["qqyy", "qqmusic", "yinyue"]),
        "酷狗音乐": DictionaryAppEntry("ku gou yin yue", aliases: ["kugou", "kgmusic"]),
        "酷我音乐": DictionaryAppEntry("ku wo yin yue", aliases: ["kuwo", "kwmusic"]),
        "汽水音乐": DictionaryAppEntry("qi shui yin yue", aliases: ["qishui", "sodamusic"]),
        "腾讯视频": DictionaryAppEntry("teng xun shi pin", aliases: ["qqvideo", "tencentvideo"]),
        "爱奇艺": DictionaryAppEntry("ai qi yi", aliases: ["iqiyi", "qiyi"]),
        "优酷": DictionaryAppEntry("you ku", aliases: ["youku"]),
        "芒果TV": DictionaryAppEntry("mang guo tv", aliases: ["mgtv", "mangguo"]),
        "虎牙直播": DictionaryAppEntry("hu ya zhi bo", aliases: ["huya"]),
        "斗鱼": DictionaryAppEntry("dou yu", aliases: ["douyu"]),
        "喜马拉雅": DictionaryAppEntry("xi ma la ya", aliases: ["ximalaya", "xmly"]),
        "小宇宙": DictionaryAppEntry("xiao yu zhou", aliases: ["xiaoyuzhou"]),
        "知乎": DictionaryAppEntry("zhi hu", aliases: ["zhihu"]),

        // Work, Collaboration & AI
        "腾讯会议": DictionaryAppEntry("teng xun hui yi", aliases: ["tengxun", "meeting", "tencentmeeting", "txmeeting", "voov"]),
        "飞书": DictionaryAppEntry("fei shu", aliases: ["lark", "fei"]),
        "钉钉": DictionaryAppEntry("ding ding", aliases: ["dingtalk"]),
        "腾讯文档": DictionaryAppEntry("teng xun wen dang", aliases: ["qqdocs", "tencentdocs"]),
        "金山文档": DictionaryAppEntry("jin shan wen dang", aliases: ["kdocs", "wpsdocs"]),
        "语雀": DictionaryAppEntry("yu que", aliases: ["yuque"]),
        "幕布": DictionaryAppEntry("mu bu", aliases: ["mubu"]),
        "印象笔记": DictionaryAppEntry("yin xiang bi ji", aliases: ["evernote", "yinxiang"]),
        "有道云笔记": DictionaryAppEntry("you dao yun bi ji", aliases: ["youdaonote"]),
        "网易有道词典": DictionaryAppEntry("wang yi you dao ci dian", aliases: ["youdao", "youdaodict", "cidian"]),
        "有道词典": DictionaryAppEntry("you dao ci dian", aliases: ["youdao", "youdaodict"]),
        "欧路词典": DictionaryAppEntry("ou lu ci dian", aliases: ["eudic", "oulu"]),
        "滴答清单": DictionaryAppEntry("di da qing dan", aliases: ["ticktick", "dida"]),
        "豆包": DictionaryAppEntry("dou bao", aliases: ["doubao"]),
        "腾讯元宝": DictionaryAppEntry("teng xun yuan bao", aliases: ["yuanbao"]),
        "剪映专业版": DictionaryAppEntry("jian ying zhuan ye ban", aliases: ["jianying", "jy", "capcutcn"]),
        "剪映": DictionaryAppEntry("jian ying", aliases: ["capcutcn"]),
        "搜狗输入法": DictionaryAppEntry("sou gou shu ru fa", aliases: ["sogou", "sougou"]),
        "网易邮箱大师": DictionaryAppEntry("wang yi you xiang da shi", aliases: ["mailmaster", "wangyiyouxiang"]),

        // Cloud, Utilities & Remote
        "百度网盘": DictionaryAppEntry("bai du wang pan", aliases: ["baiduyun", "wangpan", "pan"]),
        "阿里云盘": DictionaryAppEntry("a li yun pan", aliases: ["aliyundrive", "adrive", "alipan"]),
        "夸克": DictionaryAppEntry("kua ke", aliases: ["quark"]),
        "夸克网盘": DictionaryAppEntry("kua ke wang pan", aliases: ["quarkpan"]),
        "迅雷": DictionaryAppEntry("xun lei", aliases: ["thunder"]),
        "腾讯柠檬清理": DictionaryAppEntry("teng xun ning meng qing li", aliases: ["lemon", "ningmeng"]),
        "向日葵远程控制": DictionaryAppEntry("xiang ri kui yuan cheng kong zhi", aliases: ["sunlogin", "xiangrikui", "xrk"]),
        "福昕PDF编辑器": DictionaryAppEntry("fu xin pdf bian ji qi", aliases: ["foxit", "fuxin", "fuxinpdf"]),

        // Maps, Finance & Shopping
        "支付宝": DictionaryAppEntry("zhi fu bao", aliases: ["zhifu", "alipay"]),
        "高德地图": DictionaryAppEntry("gao de di tu", aliases: ["gaode", "amap"]),
        "百度地图": DictionaryAppEntry("bai du di tu", aliases: ["baidumap"]),
        "重庆银行": DictionaryAppEntry("chong qing yin hang", aliases: ["cqbank"]),
        "招商银行": DictionaryAppEntry("zhao shang yin hang", aliases: ["cmb", "zhaohang"]),
        "工商银行": DictionaryAppEntry("gong shang yin hang", aliases: ["icbc", "gonghang"]),
        "建设银行": DictionaryAppEntry("jian she yin hang", aliases: ["ccb", "jianhang"]),
        "中国银行": DictionaryAppEntry("zhong guo yin hang", aliases: ["boc", "zhonghang"]),
        "农业银行": DictionaryAppEntry("nong ye yin hang", aliases: ["abc", "nonghang"]),
        "交通银行": DictionaryAppEntry("jiao tong yin hang", aliases: ["bocom", "jiaohang"]),
        "同花顺": DictionaryAppEntry("tong hua shun", aliases: ["10jqka"]),
        "东方财富": DictionaryAppEntry("dong fang cai fu", aliases: ["eastmoney", "dongcai"]),
        "富途牛牛": DictionaryAppEntry("fu tu niu niu", aliases: ["futu", "moomoo", "niuniu"]),
        "长桥": DictionaryAppEntry("chang qiao", aliases: ["longbridge"]),
        "淘宝": DictionaryAppEntry("tao bao", aliases: ["taobao"]),
        "京东": DictionaryAppEntry("jing dong", aliases: ["jd"]),
        "拼多多": DictionaryAppEntry("pin duo duo", aliases: ["pdd"]),
        "美团": DictionaryAppEntry("mei tuan", aliases: ["meituan"]),
        "饿了么": DictionaryAppEntry("e le me", aliases: ["eleme"]),
        "闲鱼": DictionaryAppEntry("xian yu", aliases: ["goofish"]),
        "得到": DictionaryAppEntry("de dao", aliases: ["dedao"]),

        // macOS Built-in System Apps
        "音乐": DictionaryAppEntry("yin yue", aliases: []),
        "地图": DictionaryAppEntry("di tu", aliases: []),
        "活动监视器": DictionaryAppEntry("huo dong jian shi qi", aliases: ["renwuguanliqi", "rwglq"]),
        "系统设置": DictionaryAppEntry("xi tong she zhi", aliases: ["shezhi", "xitongpianhaoshezhi", "xtphsz"]),
        "磁盘工具": DictionaryAppEntry("ci pan gong ju", aliases: []),
        "调度中心": DictionaryAppEntry("diao du zhong xin", aliases: []),
        "便笺": DictionaryAppEntry("bian jian", aliases: ["bianqian", "bq"]),
        "快捷指令": DictionaryAppEntry("kuai jie zhi ling", aliases: []),
        "查找": DictionaryAppEntry("cha zhao", aliases: []),
        "无边记": DictionaryAppEntry("wu bian ji", aliases: []),
        "图乐园": DictionaryAppEntry("tu le yuan", aliases: []),
        "手记": DictionaryAppEntry("shou ji", aliases: [])
    ]

    /// Bundle identifier -> extra aliases (for apps whose Chinese name might vary by version).
    public static let extraAliasesByBundleID: [String: [String]] = [
        "com.bilibili.bilibiliPC": ["bili", "b站", "哔站"],
        "com.bytedance.douyin.desktop": ["dou", "tiktokcn"],
        "com.tencent.xinWeChat": ["wechat", "wx"],
        "com.tencent.WeWorkMac": ["wecom", "qiwei"],
        "com.netease.163music": ["wyy", "wyymusic", "netease", "wangyi", "cloudmusic"],
        "com.tencent.meeting": ["meeting", "tengxun", "txmeeting"],
        "com.electron.lark": ["lark", "feishu"],
        "com.bytedance.feishu": ["lark", "feishu"],
        "com.alibaba.DingTalkMac": ["dingtalk"],
        "com.apple.ActivityMonitor": ["renwuguanliqi", "rwglq"],
        "com.apple.systempreferences": ["shezhi", "xitongpianhaoshezhi", "xtphsz"],
        "com.apple.Stickies": ["bianqian", "bq"]
    ]

    /// Ordered phrase-level polyphone replacements applied prior to CFStringTransform.
    /// Longer phrases MUST appear before shorter substring phrases (enforced by DictionaryValidator).
    public static let phrasePolyphones: [(phrase: String, syllables: String)] = [
        ("网易云音乐", "wang yi yun yin yue"),
        ("高德地图", "gao de di tu"),
        ("百度地图", "bai du di tu"),
        ("腾讯地图", "teng xun di tu"),
        ("重庆银行", "chong qing yin hang"),
        ("招商银行", "zhao shang yin hang"),
        ("工商银行", "gong shang yin hang"),
        ("建设银行", "jian she yin hang"),
        ("中国银行", "zhong guo yin hang"),
        ("农业银行", "nong ye yin hang"),
        ("交通银行", "jiao tong yin hang"),
        ("民生银行", "min sheng yin hang"),
        ("浦发银行", "pu fa yin hang"),
        ("兴业银行", "xing ye yin hang"),
        ("中信银行", "zhong xin yin hang"),
        ("光大银行", "guang da yin hang"),
        ("平安银行", "ping an yin hang"),

        // 乐 (yue vs le) — 3-char before 2-char
        ("交响乐", "jiao xiang yue"),
        ("音乐", "yin yue"),
        ("乐曲", "yue qu"),
        ("乐器", "yue qi"),
        ("乐队", "yue dui"),
        ("乐团", "yue tuan"),
        ("乐谱", "yue pu"),
        ("声乐", "sheng yue"),
        ("配乐", "pei yue"),
        ("快乐", "kuai le"),
        ("乐园", "le yuan"),
        ("娱乐", "yu le"),
        ("可乐", "ke le"),
        ("玩乐", "wan le"),

        // 行 (hang vs xing) — 3-char before 2-char
        ("命令行", "ming ling hang"),
        ("银行", "yin hang"),
        ("行业", "hang ye"),
        ("行情", "hang qing"),
        ("同行", "tong hang"),
        ("排行", "pai hang"),
        ("行长", "hang zhang"),
        ("商行", "shang hang"),
        ("分行", "fen hang"),
        ("支行", "zhi hang"),
        ("央行", "yang hang"),
        ("投行", "tou hang"),
        ("发行", "fa xing"),
        ("运行", "yun xing"),
        ("飞行", "fei xing"),
        ("旅行", "lv xing"),
        ("出行", "chu xing"),
        ("执行", "zhi xing"),

        // 地 (di vs de) — 3-char before 2-char
        ("目的地", "mu di di"),
        ("地图", "di tu"),
        ("地球", "di qiu"),
        ("地方", "di fang"),
        ("地址", "di zhi"),
        ("地铁", "di tie"),
        ("地理", "di li"),
        ("地区", "di qu"),
        ("地面", "di mian"),
        ("地盘", "di pan"),
        ("本地", "ben di"),
        ("天地", "tian di"),
        ("基地", "ji di"),

        // 重 (chong vs zhong) — 3-char before 2-char
        ("重命名", "chong ming ming"),
        ("重庆", "chong qing"),
        ("重新", "chong xin"),
        ("重复", "chong fu"),
        ("重置", "chong zhi"),
        ("重装", "chong zhuang"),
        ("重启", "chong qi"),
        ("重要", "zhong yao"),
        ("重量", "zhong liang"),
        ("重点", "zhong dian"),

        // 长 (chang vs zhang)
        ("长桥", "chang qiao"),
        ("长城", "chang cheng"),
        ("长安", "chang an"),
        ("长江", "chang jiang"),
        ("长途", "chang tu"),
        ("长期", "chang qi"),
        ("长度", "chang du"),
        ("成长", "cheng zhang"),
        ("长大", "zhang da"),
        ("院长", "yuan zhang"),
        ("站长", "zhan zhang"),

        // 调 (diao vs tiao)
        ("调度", "diao du"),
        ("调查", "diao cha"),
        ("调用", "diao yong"),
        ("调取", "diao qu"),
        ("音调", "yin diao"),
        ("色调", "se diao"),
        ("强调", "qiang diao"),
        ("调试", "tiao shi"),
        ("调色", "tiao se"),
        ("调节", "tiao jie"),
        ("调整", "tiao zheng"),
        ("空调", "kong tiao"),

        // 便 (bian vs pian)
        ("便笺", "bian jian"),
        ("便签", "bian qian"),
        ("方便", "fang bian"),
        ("便捷", "bian jie"),
        ("便宜", "pian yi"),

        // 藏 (cang vs zang)
        ("收藏", "shou cang"),
        ("隐藏", "yin cang"),
        ("躲藏", "duo cang"),
        ("储藏", "chu cang"),
        ("西藏", "xi zang"),
        ("宝藏", "bao zang"),

        // 传 (chuan vs zhuan)
        ("传输", "chuan shu"),
        ("传送", "chuan song"),
        ("上传", "shang chuan"),
        ("传书", "chuan shu"),
        ("传奇", "chuan qi"),
        ("自传", "zi zhuan"),

        // 单 (dan vs shan)
        ("清单", "qing dan"),
        ("账单", "zhang dan"),
        ("菜单", "cai dan"),
        ("单词", "dan ci"),
        ("简单", "jian dan"),
        ("单元", "dan yuan"),

        // 相 / 数 / 还 / 会 / 朝 / 觉
        ("相机", "xiang ji"),
        ("相册", "xiang ce"),
        ("数码", "shu ma"),
        ("数据", "shu ju"),
        ("数学", "shu xue"),
        ("数字", "shu zi"),
        ("数独", "shu du"),
        ("还原", "huan yuan"),
        ("还款", "huan kuan"),
        ("还是", "hai shi"),
        ("会计", "kuai ji"),
        ("会议", "hui yi"),
        ("朝阳", "zhao yang"),
        ("睡觉", "shui jiao"),
        ("视觉", "shi jue")
    ]
}
