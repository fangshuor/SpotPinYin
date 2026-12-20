import Foundation

public struct PinyinEngine: Sendable {
    public init() {}

    public func convert(
        _ text: String,
        bundleIdentifier: String? = nil,
        pinyinOverride: String? = nil
    ) -> PinyinConversionResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return PinyinConversionResult(
                sourceText: text,
                syllables: [],
                fullPinyin: "",
                spacedPinyin: "",
                initials: "",
                prefixes: [],
                pureChineseFullPinyin: nil,
                pureChineseInitials: nil,
                dictionaryAliases: []
            )
        }

        var dictAliases: [String] = []
        if let entry = BuiltinDictionary.appsByChineseName[trimmed] {
            dictAliases.append(contentsOf: entry.aliases)
        }
        if let bid = bundleIdentifier, let extra = BuiltinDictionary.extraAliasesByBundleID[bid] {
            dictAliases.append(contentsOf: extra)
        }

        let syllables: [String]
        var vVariantAliases: [String] = []

        if let overrideText = pinyinOverride?.trimmingCharacters(in: .whitespacesAndNewlines),
           !overrideText.isEmpty {
            if overrideText.contains(" ") {
                syllables = Self.normalizeTokens(overrideText)
            } else {
                syllables = [overrideText.lowercased()]
            }
        } else if let entry = BuiltinDictionary.appsByChineseName[trimmed] {
            syllables = entry.syllables
        } else {
            let transformed = Self.transformToSyllables(trimmed)
            syllables = transformed.primary
            if let vAlt = transformed.vVariant, vAlt != transformed.primary {
                vVariantAliases.append(vAlt.joined())
            }
        }

        let fullPinyin = syllables.joined()
        let spacedPinyin = syllables.joined(separator: " ")
        let initials = syllables.compactMap { $0.first.map(String.init) }.joined()

        var prefixes: [String] = []
        if syllables.count >= 2 {
            let two = syllables.prefix(2).joined()
            if two.count >= 3 && two != fullPinyin {
                prefixes.append(two)
            }
        }
        if syllables.count >= 4 {
            let three = syllables.prefix(3).joined()
            if three != fullPinyin && !prefixes.contains(three) {
                prefixes.append(three)
            }
        }

        // Pure-Chinese extraction for mixed English + Chinese app names (e.g. "iPhone镜像" -> "jingxiang", "jx")
        let pureChinese = Self.extractChineseOnly(trimmed)
        var pureChineseFull: String? = nil
        var pureChineseInit: String? = nil
        if !pureChinese.isEmpty && pureChinese != trimmed {
            let zhSyllables = BuiltinDictionary.appsByChineseName[pureChinese]?.syllables
                ?? Self.transformToSyllables(pureChinese).primary
            let zhFull = zhSyllables.joined()
            let zhInit = zhSyllables.compactMap { $0.first.map(String.init) }.joined()
            if !zhFull.isEmpty && zhFull != fullPinyin {
                pureChineseFull = zhFull
            }
            if zhInit.count >= 2 && zhInit != initials {
                pureChineseInit = zhInit
            }
        }

        var mergedAliases = Self.deduplicatePreservingOrder(dictAliases + vVariantAliases)
        mergedAliases.removeAll { $0 == fullPinyin || $0 == initials }

        return PinyinConversionResult(
            sourceText: trimmed,
            syllables: syllables,
            fullPinyin: fullPinyin,
            spacedPinyin: spacedPinyin,
            initials: initials,
            prefixes: prefixes,
            pureChineseFullPinyin: pureChineseFull,
            pureChineseInitials: pureChineseInit,
            dictionaryAliases: mergedAliases
        )
    }

    // MARK: - Internal Tokenization & CFStringTransform

    private enum Segment {
        case raw(String)
        case syllables([String])
    }

    private static func transformToSyllables(_ input: String) -> (primary: [String], vVariant: [String]?) {
        var segments: [Segment] = [.raw(input)]

        for rule in BuiltinDictionary.phrasePolyphones {
            var nextSegments: [Segment] = []
            for seg in segments {
                switch seg {
                case .syllables:
                    nextSegments.append(seg)
                case .raw(let str):
                    guard str.contains(rule.phrase) else {
                        nextSegments.append(seg)
                        continue
                    }
                    let parts = str.components(separatedBy: rule.phrase)
                    let ruleTokens = normalizeTokens(rule.syllables)
                    for (idx, part) in parts.enumerated() {
                        if !part.isEmpty {
                            nextSegments.append(.raw(part))
                        }
                        if idx < parts.count - 1 {
                            nextSegments.append(.syllables(ruleTokens))
                        }
                    }
                }
            }
            segments = nextSegments
        }

        var primarySyllables: [String] = []
        var vSyllables: [String] = []
        var hasUmlautV = false

        for seg in segments {
            switch seg {
            case .syllables(let tokens):
                primarySyllables.append(contentsOf: tokens)
                vSyllables.append(contentsOf: tokens)
            case .raw(let str):
                let converted = cfTransformChunk(str)
                primarySyllables.append(contentsOf: converted.primary)
                vSyllables.append(contentsOf: converted.vVariant)
                if converted.hasV {
                    hasUmlautV = true
                }
            }
        }

        return (primarySyllables, hasUmlautV ? vSyllables : nil)
    }

    private static func cfTransformChunk(_ chunk: String) -> (primary: [String], vVariant: [String], hasV: Bool) {
        // Insert spaces between Latin/Digit runs and Han characters so mixed runs tokenize cleanly.
        let separated = separateScriptBoundaries(chunk)

        let mandarin = NSMutableString(string: separated)
        CFStringTransform(mandarin, nil, kCFStringTransformMandarinLatin, false)
        let withTones = mandarin as String

        // Check for ü variants (ǖ, ǘ, ǚ, ǜ, ü) so users typing "lv" for "绿"/"旅" match in addition to "lu".
        let umlautChars: Set<Character> = ["ü", "ǖ", "ǘ", "ǚ", "ǜ", "Ü", "Ǖ", "Ǘ", "Ǚ", "Ǜ"]
        let containsUmlaut = withTones.contains { umlautChars.contains($0) }

        let strippedPrimary = NSMutableString(string: withTones)
        CFStringTransform(strippedPrimary, nil, kCFStringTransformStripCombiningMarks, false)
        let primaryTokens = normalizeTokens(strippedPrimary as String)

        if containsUmlaut {
            let replacedV = String(withTones.map { umlautChars.contains($0) ? "v" : $0 })
            let strippedV = NSMutableString(string: replacedV)
            CFStringTransform(strippedV, nil, kCFStringTransformStripCombiningMarks, false)
            return (primaryTokens, normalizeTokens(strippedV as String), true)
        }

        return (primaryTokens, primaryTokens, false)
    }

    private static func separateScriptBoundaries(_ text: String) -> String {
        var result = ""
        var prevIsASCIIAlphaNum: Bool? = nil
        for scalar in text.unicodeScalars {
            let isASCII = scalar.isASCII && CharacterSet.alphanumerics.contains(scalar)
            if let prev = prevIsASCIIAlphaNum, prev != isASCII {
                result.append(" ")
            }
            result.unicodeScalars.append(scalar)
            prevIsASCIIAlphaNum = isASCII
        }
        return result
    }

    private static func normalizeTokens(_ raw: String) -> [String] {
        let allowed = CharacterSet.alphanumerics
        return raw
            .lowercased()
            .components(separatedBy: allowed.inverted)
            .filter { !$0.isEmpty }
    }

    private static func extractChineseOnly(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
                || (0x20000...0x2A6DF).contains(scalar.value)
                || (0xF900...0xFAFF).contains(scalar.value) {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    public static func deduplicatePreservingOrder(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in items {
            let key = item.lowercased()
            if !key.isEmpty && seen.insert(key).inserted {
                out.append(item)
            }
        }
        return out
    }
}
