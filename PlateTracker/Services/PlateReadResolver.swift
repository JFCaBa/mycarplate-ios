//
//  PlateReadResolver.swift
//  PlateTracker
//

import Foundation

/// Turns a raw Vision string into a valid plate for the selected country, fixing
/// at most one letter/digit confusion (8↔B, 0↔O, 5↔S…) when the country's
/// format says which class each position must be.
///
/// Vision's `.accurate` confidence is quantized (1.0 / 0.5 / 0.3) and misreads
/// such as "0B69KLM" come back at 1.0, so confidence can't catch them — but the
/// plate format can: a "B" where Spain requires a digit is almost surely an "8".
///
/// Safety rules, because an invented plate is worse than a missed one:
/// - a read that is already valid is returned untouched (a wrong-but-valid read
///   like "1869KLM" is for `PlateReadConsensus` to outvote, not for us to guess);
/// - only one substitution, only at a position whose class is wrong for a
///   format skeleton of the exact same length;
/// - the text must already mix letters and digits (a bare "1234" never becomes
///   Finnish "I234");
/// - countries with permissive formats (BG, CZ, PL, HR) are never corrected;
/// - if the corrections disagree (more than one distinct valid plate), nil.
enum PlateReadResolver {

    /// First candidate, in Vision's ranking order, that resolves to a plate.
    static func resolveFirst(_ candidates: [String], for country: PlateCountry) -> String? {
        for candidate in candidates {
            if let plate = resolve(candidate, for: country) { return plate }
        }
        return nil
    }

    static func resolve(_ text: String, for country: PlateCountry) -> String? {
        // Drop spaces, dashes, dots, slashes — anything that isn't a letter or
        // digit. Historic Spanish motorcycle plates render as "GR-AP" / "7726"
        // and Vision may emit either "GR-AP" or "GR AP" depending on the font.
        let raw = text.uppercased().filter { $0.isLetter || $0.isNumber }
        let sanitized = PlateValidator.sanitizePlateText(raw, for: country)
        if PlateValidator.isValid(plate: sanitized, for: country) {
            return sanitized
        }
        return corrected(raw, for: country)
    }

    // MARK: - Correction

    private enum Slot { case letter, digit }

    private static let letterToDigit: [Character: Character] = [
        "O": "0", "D": "0", "Q": "0", "I": "1", "L": "1", "Z": "2",
        "A": "4", "S": "5", "G": "6", "T": "7", "B": "8",
    ]

    private static let digitToLetter: [Character: [Character]] = [
        "0": ["O"], "1": ["I"], "2": ["Z"], "4": ["A"],
        "5": ["S"], "6": ["G"], "7": ["T"], "8": ["B"],
    ]

    /// Modern Spanish plates have no vowels, so a letter-slot "0"/"1" is far
    /// more likely a D/L than O/I. isValid still decides which survive.
    private static let spainDigitToLetterExtra: [Character: [Character]] = [
        "0": ["D"], "1": ["L"],
    ]

    private static func letters(for digit: Character, country: PlateCountry) -> [Character] {
        let base = digitToLetter[digit] ?? []
        guard country == .spain else { return base }
        return base + (spainDigitToLetterExtra[digit] ?? [])
    }

    private static func corrected(_ raw: String, for country: PlateCountry) -> String? {
        guard let countrySkeletons = skeletons[country] else { return nil }

        // Bodies are tried in order (the full read first, then with noise
        // stripped), each judged on its own: pooling them would make e.g.
        // "GRAP772G" ambiguous, since "RAP7726" is also a valid historic plate.
        for body in bodies(of: raw, for: country) {
            let results = corrections(of: body, skeletons: countrySkeletons, country: country)
            if results.count == 1, let plate = results.first {
                // Same output shape as a read that was valid to begin with.
                return PlateValidator.sanitizePlateText(plate, for: country)
            }
            if results.count > 1 { return nil }
        }
        return nil
    }

    private static func corrections(of body: String, skeletons countrySkeletons: [[Slot]],
                                    country: PlateCountry) -> Set<String> {
        var results = Set<String>()
        let chars = Array(body)
        guard chars.contains(where: { $0.isLetter }),
              chars.contains(where: { $0.isNumber }) else { return results }
        for skeleton in countrySkeletons where skeleton.count == chars.count {
            let mismatches = chars.indices.filter { i in
                switch skeleton[i] {
                case .letter: return !chars[i].isLetter
                case .digit: return !chars[i].isNumber
                }
            }
            guard mismatches.count == 1, let i = mismatches.first else { continue }

            let replacements: [Character]
            switch skeleton[i] {
            case .digit: replacements = letterToDigit[chars[i]].map { [$0] } ?? []
            case .letter: replacements = letters(for: chars[i], country: country)
            }
            for replacement in replacements {
                var variant = chars
                variant[i] = replacement
                let plate = String(variant)
                if PlateValidator.isValid(plate: plate, for: country) {
                    results.insert(plate)
                }
            }
        }
        return results
    }

    /// The raw read plus the same read with known non-plate noise removed —
    /// mirrors what `PlateValidator.sanitizePlateText` strips, but without its
    /// "remainder must already be valid" condition, since here the remainder
    /// is exactly what we're about to correct.
    private static func bodies(of raw: String, for country: PlateCountry) -> [String] {
        var result = [raw]
        if country == .russia {
            if raw.hasSuffix("RUS") { result.append(String(raw.dropLast(3))) }
            return result
        }
        let maxStrip = min(4, raw.count - 4)
        guard maxStrip > 0 else { return result }
        for length in 1...maxStrip {
            let prefix = raw.prefix(length)
            let isBand = PlateValidator.euBandPrefixes.contains(String(prefix))
            let isSpanishLetterNoise = country == .spain && prefix.allSatisfy { $0.isLetter }
            if isBand || isSpanishLetterNoise {
                result.append(String(raw.dropFirst(length)))
            }
        }
        return result
    }

    // MARK: - Format skeletons

    /// Letter/digit layout of every format in `PlateValidator.patterns` that is
    /// strict enough to say which class each position must hold. Countries
    /// missing here (BG, CZ, PL, HR) are never corrected.
    private static let skeletons: [PlateCountry: [[Slot]]] = {
        func s(_ layouts: String...) -> [[Slot]] {
            layouts.map { $0.map { $0 == "L" ? Slot.letter : Slot.digit } }
        }
        /// Every skeleton `prefix + L{letters} + D{digits}` over the given ranges.
        func runs(_ prefix: String, letters: ClosedRange<Int>, digits: ClosedRange<Int>) -> [[Slot]] {
            var out: [[Slot]] = []
            for l in letters {
                for d in digits {
                    out += s(prefix + String(repeating: "L", count: l) + String(repeating: "D", count: d))
                }
            }
            return out
        }
        return [
            .spain: s("DDDDLLL", "LDDDDL", "LDDDDLL", "LLDDDDL", "LLDDDDLL", "LDDDDLLL",
                      "LLDDDD", "LLLDDDD", "LLLLDDDD"),
            .uk: s("LLDDLLL"),
            .france: s("LLDDDLL"),
            .italy: s("LLDDDLL"),
            .portugal: s("LLDDLL", "DDLLDD", "DDDDLL", "LLDDDD"),
            .netherlands: s("LLDDDD", "DDDDLL", "LLDDLL", "DDLLDD", "DLLLDD", "DDLLLD",
                            "LLDDDL", "LDDDLL", "LLLDDL", "LDDLLL"),
            .denmark: s("LLDDDDD"),
            .norway: runs("", letters: 2...2, digits: 3...5),
            .ukraine: s("LLDDDDLL"),
            .russia: s("LDDDLLDD", "LDDDLLDDD"),
            .lithuania: s("LLLDDD"),
            .latvia: runs("", letters: 2...2, digits: 1...4),
            .finland: runs("", letters: 1...3, digits: 1...3),
            .turkey: s("DDLDDDD", "DDLDDDDD", "DDLLDDD", "DDLLDDDD", "DDLLLDD", "DDLLLDDD"),
            .ireland: runs("DDD", letters: 1...2, digits: 1...6) + runs("DD", letters: 1...2, digits: 1...6),
        ]
    }()
}
