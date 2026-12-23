import Foundation

/// Automated integrity validator for `BuiltinDictionary`, ensuring contributors never introduce
/// shadowed polyphone phrases, invalid Mandarin syllables, invisible characters, or duplicate aliases.
public enum DictionaryValidator {
    private static let allowedBrandTokens: Set<String> = ["qq", "tv", "pdf", "ai", "os", "pc", "hd", "pro"]

    public static func validateBuiltinDictionary() -> [String] {
        var issues: [String] = []

        // 1. Validate appsByChineseName
        for (appName, entry) in BuiltinDictionary.appsByChineseName {
            if appName.trimmingCharacters(in: .whitespacesAndNewlines) != appName || appName.isEmpty {
                issues.append("App key '\(appName)' is empty or has surrounding whitespace.")
            }
            if containsControlOrInvisibleCharacters(appName) {
                issues.append("App key '\(appName)' contains invisible or control characters.")
            }
            if entry.syllables.isEmpty {
                issues.append("App '\(appName)' has empty syllables.")
            }

            for syl in entry.syllables {
                if !isValidSyllableOrBrandToken(syl) {
                    issues.append("App '\(appName)' contains invalid Pinyin syllable '\(syl)'.")
                }
            }

            var seenAliases = Set<String>()
            for alias in entry.aliases {
                if alias.isEmpty || alias.trimmingCharacters(in: .whitespacesAndNewlines) != alias {
                    issues.append("App '\(appName)' has empty or untrimmed alias '\(alias)'.")
                }
                if containsControlOrInvisibleCharacters(alias) {
                    issues.append("App '\(appName)' alias '\(alias)' contains invisible or control characters.")
                }
                if !seenAliases.insert(alias.lowercased()).inserted {
                    issues.append("App '\(appName)' contains duplicate alias '\(alias)'.")
                }
            }
        }

        // 2. Validate fallbackChineseNameByBundleID
        var seenFallbackIDs = Set<String>()
        for (bundleID, chineseName) in BuiltinDictionary.fallbackChineseNameByBundleID {
            if bundleID.trimmingCharacters(in: .whitespacesAndNewlines) != bundleID || bundleID.isEmpty {
                issues.append("Fallback Bundle ID '\(bundleID)' is empty or has surrounding whitespace.")
            }
            if !seenFallbackIDs.insert(bundleID.lowercased()).inserted {
                issues.append("Fallback Bundle ID '\(bundleID)' has case-insensitive duplicate.")
            }
            if chineseName.trimmingCharacters(in: .whitespacesAndNewlines) != chineseName || chineseName.isEmpty {
                issues.append("Fallback Chinese name for '\(bundleID)' is empty or has surrounding whitespace.")
            }
            if containsControlOrInvisibleCharacters(bundleID) || containsControlOrInvisibleCharacters(chineseName) {
                issues.append("Fallback entry '\(bundleID)' -> '\(chineseName)' contains control characters.")
            }
            if !StringHelpers.containsChinese(chineseName) {
                issues.append("Fallback Chinese name '\(chineseName)' for '\(bundleID)' must contain Chinese characters.")
            }
        }

        // 3. Validate extraAliasesByBundleID
        for (bundleID, aliases) in BuiltinDictionary.extraAliasesByBundleID {
            if bundleID.trimmingCharacters(in: .whitespacesAndNewlines) != bundleID || bundleID.isEmpty {
                issues.append("Bundle ID '\(bundleID)' is empty or has surrounding whitespace.")
            }
            var seen = Set<String>()
            for alias in aliases {
                if alias.isEmpty || containsControlOrInvisibleCharacters(alias) {
                    issues.append("Bundle ID '\(bundleID)' has invalid alias '\(alias)'.")
                }
                if !seen.insert(alias.lowercased()).inserted {
                    issues.append("Bundle ID '\(bundleID)' contains duplicate alias '\(alias)'.")
                }
            }
        }

        // 3. Validate phrasePolyphones: valid syllables, no duplicates, and NO shorter phrase shadowing a later longer phrase!
        var seenPhrases = Set<String>()
        let rules = BuiltinDictionary.phrasePolyphones
        for (idx, rule) in rules.enumerated() {
            if rule.phrase.isEmpty || rule.phrase.trimmingCharacters(in: .whitespacesAndNewlines) != rule.phrase {
                issues.append("Polyphone rule #\(idx) has empty or untrimmed phrase.")
            }
            if containsControlOrInvisibleCharacters(rule.phrase) || containsControlOrInvisibleCharacters(rule.syllables) {
                issues.append("Polyphone rule '\(rule.phrase)' contains invisible or control characters.")
            }
            if !seenPhrases.insert(rule.phrase).inserted {
                issues.append("Duplicate polyphone phrase '\(rule.phrase)'.")
            }

            let tokens = rule.syllables.split(separator: " ").map(String.init)
            if tokens.isEmpty {
                issues.append("Polyphone phrase '\(rule.phrase)' has empty syllables.")
            }
            for token in tokens where !isValidSyllableOrBrandToken(token) {
                issues.append("Polyphone phrase '\(rule.phrase)' contains invalid Mandarin syllable '\(token)'.")
            }

            // Check if any EARLIER rule is a substring of THIS longer rule (which would prematurely split this phrase!)
            for earlierIdx in 0..<idx {
                let earlierPhrase = rules[earlierIdx].phrase
                if rule.phrase != earlierPhrase && rule.phrase.contains(earlierPhrase) {
                    issues.append("Polyphone phrase '\(rule.phrase)' (#\(idx)) is shadowed by shorter earlier phrase '\(earlierPhrase)' (#\(earlierIdx)).")
                }
            }
        }

        return issues
    }

    public static func isValidSyllableOrBrandToken(_ token: String) -> Bool {
        let lower = token.lowercased()
        if allowedBrandTokens.contains(lower) {
            return true
        }
        if lower.allSatisfy({ $0.isNumber }) && !lower.isEmpty {
            return true
        }
        let segmented = ChineseIMESegmenter.segmentWord(lower, allowIncompletePrefixes: false, preferCodaKeep: true)
        return segmented.count == 1 && segmented[0] == lower && lower.count >= 1
            && (ChineseIMESegmenter.isStandardSyllable(lower))
    }

    private static func containsControlOrInvisibleCharacters(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            if CharacterSet.controlCharacters.contains(scalar)
                || scalar.value == 0x200B // Zero-width space
                || scalar.value == 0xFEFF // BOM
                || scalar.value == 0x200E
                || scalar.value == 0x200F {
                return true
            }
        }
        return false
    }
}
