import Foundation

/// Simulates macOS Simplified Chinese Pinyin IME (`com.apple.inputmethod.SCIM.ITABC`)
/// pre-edit syllable segmentation and generates both ASCII space (`U+0020`) and
/// Six-Per-Em Space (`U+2006`) variants so Spotlight matches live while the IME candidate window is open.
public enum ChineseIMESegmenter {
    /// The exact separator inserted by macOS `SCIM.ITABC` in marked pre-edit text.
    public static let sixPerEmSpace = "\u{2006}"

    private static let validSyllables: Set<String> = [
        "a", "ai", "an", "ang", "ao",
        "ba", "bai", "ban", "bang", "bao", "bei", "ben", "beng", "bi", "bian", "biao", "bie", "bin", "bing", "bo", "bu",
        "ca", "cai", "can", "cang", "cao", "ce", "cen", "ceng", "ci", "cong", "cou", "cu", "cuan", "cui", "cun", "cuo",
        "cha", "chai", "chan", "chang", "chao", "che", "chen", "cheng", "chi", "chong", "chou", "chu", "chua", "chuai", "chuan", "chuang", "chui", "chun", "chuo",
        "da", "dai", "dan", "dang", "dao", "de", "dei", "den", "deng", "di", "dia", "dian", "diao", "die", "ding", "diu", "dong", "dou", "du", "duan", "dui", "dun", "duo",
        "e", "ei", "en", "eng", "er",
        "fa", "fan", "fang", "fei", "fen", "feng", "fo", "fou", "fu",
        "ga", "gai", "gan", "gang", "gao", "ge", "gei", "gen", "geng", "gong", "gou", "gu", "gua", "guai", "guan", "guang", "gui", "gun", "guo",
        "ha", "hai", "han", "hang", "hao", "he", "hei", "hen", "heng", "hong", "hou", "hu", "hua", "huai", "huan", "huang", "hui", "hun", "huo",
        "ji", "jia", "jian", "jiang", "jiao", "jie", "jin", "jing", "jiong", "jiu", "ju", "juan", "jue", "jun",
        "ka", "kai", "kan", "kang", "kao", "ke", "kei", "ken", "keng", "kong", "kou", "ku", "kua", "kuai", "kuan", "kuang", "kui", "kun", "kuo",
        "la", "lai", "lan", "lang", "lao", "le", "lei", "leng", "li", "lia", "lian", "liang", "liao", "lie", "lin", "ling", "liu", "lo", "long", "lou", "lu", "luan", "lun", "luo", "lv", "lve",
        "ma", "mai", "man", "mang", "mao", "me", "mei", "men", "meng", "mi", "mian", "miao", "mie", "min", "ming", "miu", "mo", "mou", "mu",
        "na", "nai", "nan", "nang", "nao", "ne", "nei", "nen", "neng", "ni", "nian", "niang", "niao", "nie", "nin", "ning", "niu", "nong", "nou", "nu", "nuan", "nun", "nuo", "nv", "nve",
        "o", "ou",
        "pa", "pai", "pan", "pang", "pao", "pei", "pen", "peng", "pi", "pian", "piao", "pie", "pin", "ping", "po", "pou", "pu",
        "qi", "qia", "qian", "qiang", "qiao", "qie", "qin", "qing", "qiong", "qiu", "qu", "quan", "que", "qun",
        "ran", "rang", "rao", "re", "ren", "reng", "ri", "rong", "rou", "ru", "rua", "ruan", "rui", "run", "ruo",
        "sa", "sai", "san", "sang", "sao", "se", "sen", "seng", "si", "song", "sou", "su", "suan", "sui", "sun", "suo",
        "sha", "shai", "shan", "shang", "shao", "she", "shei", "shen", "sheng", "shi", "shou", "shu", "shua", "shuai", "shuan", "shuang", "shui", "shun", "shuo",
        "ta", "tai", "tan", "tang", "tao", "te", "tei", "teng", "ti", "tian", "tiao", "tie", "ting", "tong", "tou", "tu", "tuan", "tui", "tun", "tuo",
        "wa", "wai", "wan", "wang", "wei", "wen", "weng", "wo", "wu",
        "xi", "xia", "xian", "xiang", "xiao", "xie", "xin", "xing", "xiong", "xiu", "xu", "xuan", "xue", "xun",
        "ya", "yan", "yang", "yao", "ye", "yi", "yin", "ying", "yo", "yong", "you", "yu", "yuan", "yue", "yun",
        "za", "zai", "zan", "zang", "zao", "ze", "zei", "zen", "zeng", "zi", "zong", "zou", "zu", "zuan", "zui", "zun", "zuo",
        "zha", "zhai", "zhan", "zhang", "zhao", "zhe", "zhei", "zhen", "zheng", "zhi", "zhong", "zhou", "zhu", "zhua", "zhuai", "zhuan", "zhuang", "zhui", "zhun", "zhuo"
    ]

    private static let validSyllablePrefixes: Set<String> = {
        var prefixes = Set<String>()
        for syl in validSyllables {
            for len in 1...syl.count {
                prefixes.insert(String(syl.prefix(len)))
            }
        }
        return prefixes
    }()

    private static let multiCharInitials: Set<String> = ["zh", "ch", "sh"]

    public static func isStandardSyllable(_ token: String) -> Bool {
        validSyllables.contains(token.lowercased())
    }

    /// Generates Spotlight-indexable IME pre-edit variants (`U+0020` and `U+2006` separated)
    /// for a given Pinyin, initial, or English token/phrase.
    public static func generateIMEVariants(for text: String) -> [String] {
        let words = text
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }

        var tokenLists: [[String]] = []

        // 1. Strict complete-syllable greedy maximal-munch
        let strictTokens = words.flatMap { segmentWord($0, allowIncompletePrefixes: false, preferCodaKeep: true) }
        if strictTokens.count >= 2 {
            tokenLists.append(strictTokens)
        }

        // 2. Alternative onset-preferring split for ambiguous Mandarin syllable boundaries (e.g. "fangan" -> "fan gan" vs "fang an")
        let altBoundaryTokens = words.flatMap { segmentWord($0, allowIncompletePrefixes: false, preferCodaKeep: false) }
        if altBoundaryTokens.count >= 2 && altBoundaryTokens != strictTokens {
            tokenLists.append(altBoundaryTokens)
        }

        // 3. Valid-prefix maximal-munch (covers transient intermediate IME states like "ch ro" while typing "chrome" or "cu r so" while typing "cursor")
        let prefixTokens = words.flatMap { segmentWord($0, allowIncompletePrefixes: true, preferCodaKeep: true) }
        if prefixTokens.count >= 2 && !tokenLists.contains(prefixTokens) {
            tokenLists.append(prefixTokens)
        }

        var variants: [String] = []
        for list in tokenLists {
            variants.append(list.joined(separator: " "))
            variants.append(list.joined(separator: sixPerEmSpace))
        }
        return PinyinEngine.deduplicatePreservingOrder(variants)
    }

    /// Formats an already-known syllable array with both ASCII space and `U+2006` Six-Per-Em Space.
    public static func formatKnownSyllables(_ syllables: [String]) -> [String] {
        guard syllables.count >= 2 else { return [] }
        return [
            syllables.joined(separator: " "),
            syllables.joined(separator: sixPerEmSpace)
        ]
    }

    /// Returns true if typing `englishName` inside macOS Chinese Pinyin IME splits a word into multiple pre-edit tokens
    /// (causing native Spotlight to fail matching the original unspaced English app name).
    public static func needsEnglishIMEBridge(_ englishName: String) -> Bool {
        let words = englishName
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        for word in words {
            guard word.unicodeScalars.allSatisfy({ $0.isASCII }) else { continue }
            let tokens = segmentWord(word, allowIncompletePrefixes: false, preferCodaKeep: true)
            if tokens.count >= 2 {
                return true
            }
        }
        return false
    }

    public static func segmentWord(
        _ word: String,
        allowIncompletePrefixes: Bool = false,
        preferCodaKeep: Bool = true
    ) -> [String] {
        let chars = Array(word.lowercased())
        let n = chars.count
        var result: [String] = []
        var i = 0

        while i < n {
            // Digit run stays grouped
            if chars[i].isNumber {
                var j = i + 1
                while j < n && chars[j].isNumber { j += 1 }
                result.append(String(chars[i..<j]))
                i = j
                continue
            }

            let maxLen = min(6, n - i)
            var matchedLen = 0
            let lookupSet = allowIncompletePrefixes ? validSyllablePrefixes : validSyllables

            for len in stride(from: maxLen, through: 1, by: -1) {
                let candidate = String(chars[i..<(i + len)])
                guard lookupSet.contains(candidate) else { continue }

                // Handle ambiguous boundaries when `!preferCodaKeep`:
                // 1) Nasal/r coda before vowel ("fangan" -> "fan"+"gan" vs "fang"+"an")
                if !preferCodaKeep,
                   len >= 3,
                   let lastChar = candidate.last,
                   (lastChar == "n" || lastChar == "g" || lastChar == "r"),
                   i + len < n,
                   isVowel(chars[i + len]) {
                    let shorter = String(candidate.dropLast())
                    if lookupSet.contains(shorter) {
                        continue
                    }
                }
                // 2) Internal hiatus split inside a compound medial syllable ("xian" -> "xi"+"an", "kuai" -> "ku"+"ai")
                if !preferCodaKeep, len >= 4 {
                    var hiatusLeftLen: Int? = nil
                    for splitPos in 2..<(len - 1) {
                        let left = String(candidate.prefix(splitPos))
                        let right = String(candidate.suffix(len - splitPos))
                        if let rFirst = right.first,
                           (rFirst == "a" || rFirst == "e" || rFirst == "o"),
                           validSyllables.contains(left) && validSyllables.contains(right) {
                            hiatusLeftLen = splitPos
                            break
                        }
                    }
                    if let splitLen = hiatusLeftLen {
                        matchedLen = splitLen
                        break
                    }
                }

                matchedLen = len
                break
            }

            if matchedLen == 0 {
                // Try two-letter retroflex initial (zh, ch, sh)
                if i + 2 <= n {
                    let two = String(chars[i..<(i + 2)])
                    if multiCharInitials.contains(two) {
                        matchedLen = 2
                    }
                }
            }

            if matchedLen == 0 {
                matchedLen = 1
            }

            result.append(String(chars[i..<(i + matchedLen)]))
            i += matchedLen
        }

        return result
    }

    private static func isVowel(_ c: Character) -> Bool {
        c == "a" || c == "e" || c == "i" || c == "o" || c == "u" || c == "v"
    }
}
