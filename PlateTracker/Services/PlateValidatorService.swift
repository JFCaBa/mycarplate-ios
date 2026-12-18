//
//  PlateValidatorService.swift
//  PlateTracker
//

import Foundation
import CoreGraphics

enum PlateCountry: String, CaseIterable, Codable {
    case bulgaria = "BG"
    case czechRepublic = "CZ"
    case denmark = "DK"
    case spain = "ES"
    case finland = "FI"
    case france = "FR"
    case croatia = "HR"
    case ireland = "IE"
    case italy = "IT"
    case lithuania = "LT"
    case latvia = "LV"
    case netherlands = "NL"
    case norway = "NO"
    case poland = "PL"
    case portugal = "PT"
    case russia = "RU"
    case turkey = "TR"
    case ukraine = "UA"
    case uk = "UK"

    var displayName: String {
        switch self {
        case .bulgaria: return "Bulgaria"
        case .czechRepublic: return "Czech Republic"
        case .denmark: return "Denmark"
        case .spain: return "Spain"
        case .finland: return "Finland"
        case .france: return "France"
        case .croatia: return "Croatia"
        case .ireland: return "Ireland"
        case .italy: return "Italy"
        case .lithuania: return "Lithuania"
        case .latvia: return "Latvia"
        case .netherlands: return "Netherlands"
        case .norway: return "Norway"
        case .poland: return "Poland"
        case .portugal: return "Portugal"
        case .russia: return "Russia"
        case .turkey: return "Türkiye"
        case .ukraine: return "Ukraine"
        case .uk: return "United Kingdom"
        }
    }

    var flag: String {
        let flagCode = self == .uk ? "GB" : rawValue
        return flagCode.unicodeScalars.compactMap {
            UnicodeScalar(127_397 + Int($0.value)).map(String.init)
        }.joined()
    }

    var menuLabel: String { "\(flag) \(displayName) (\(rawValue))" }
}

final class PlateValidator {

    /// Tokens that may appear on the EU blue band and bleed into Vision's read
    /// of the plate text — country codes plus Spanish regional badges. Single-
    /// letter country codes also catch common Vision mis-reads of the band
    /// glyph (e.g. "E" reads as "D" or "F" on some frames).
    static let euBandPrefixes: Set<String> = [
        // Country codes
        "E", "ES", "F", "FR", "D", "DE", "GB", "UK", "NL",
        "N", "NO", "P", "PT", "I", "IT", "B", "BE", "A", "AT",
        "BG", "CH", "CZ", "HR", "IE", "IRL", "PL", "L", "LT", "LU",
        "LV", "DK", "S", "SE", "FIN", "TR", "UA",
        // EU stars symbol read as the literal letters
        "EU",
        // Spanish regional badges (sometimes prefixed with E)
        "CAT", "AND", "PV", "GAL", "EUS", "VAL", "EXT",
        "ECAT", "EAND", "EPV", "EGAL", "EEUS", "EVAL",
    ]

    /// Removes country-specific OCR noise (the EU blue-band prefix, or Russia's
    /// "RUS" region-box suffix) from a read, but only when the remainder is a
    /// valid plate for the given country — never turning a bad read into a
    /// different-looking bad read. Input is expected pre-filtered to
    /// alphanumerics (see PlateReadResolver.resolve).
    static func sanitizePlateText(_ raw: String, for country: PlateCountry) -> String {
        // Russia has no EU blue band, but the region box on the right of the
        // plate carries the country marker "RUS" (below the 2-3 digit region
        // code). Vision often glues it onto the read, e.g. "A029KC155RUS".
        // Strip a trailing "RUS" when the remainder still validates so the
        // region code survives. Prefix-band logic below never applies to RU.
        if country == .russia {
            if raw.hasSuffix("RUS") {
                let stripped = String(raw.dropLast(3))
                if isValid(plate: stripped, for: country) {
                    return stripped
                }
            }
            return raw
        }

        let maxStrip = min(4, raw.count - 4)
        guard maxStrip > 0 else { return raw }

        // Pass 1: strip a known EU-band token if the remainder validates.
        for length in (1...maxStrip).reversed() {
            let prefix = String(raw.prefix(length))
            guard euBandPrefixes.contains(prefix) else { continue }
            let stripped = String(raw.dropFirst(length))
            // UK: older series are so short that a real plate minus its first
            // letters is often another valid one (DE10ABC → E10ABC), so only a
            // current plate may be left behind — or any 7-character one after
            // GB/UK, since no UK plate is 9 characters long.
            if country == .uk && !matches(ukCurrent, stripped)
                && !(["GB", "UK"].contains(prefix) && stripped.count == 7) { continue }
            if isValid(plate: stripped, for: country) {
                return stripped
            }
        }

        // Pass 2 (Spain only): strip any 1-4 leading letters when the
        // remainder is a STRICT modern plate (4 digits + 3 consonants). The
        // strict shape is specific enough that any letters in front of it
        // are virtually always EU-band noise that the whitelist didn't
        // anticipate (X, R, K, etc.). The historic motorcycle pattern is
        // unaffected — its remainder starts with a letter, not a digit, so
        // it can't accidentally match the modern shape.
        if country == .spain {
            for length in (1...maxStrip).reversed() {
                let prefix = String(raw.prefix(length))
                guard prefix.allSatisfy({ $0.isLetter }) else { continue }
                let stripped = String(raw.dropFirst(length))
                if matches(spainStrictModern, stripped) {
                    return stripped
                }
            }
        }

        return raw
    }

    // Mirrors the backend's explicit-country validator, with iOS-side tightenings:
    // a historic two-line motorcycle pattern, an E/D-prefix reject in isValid
    // (see below), and the omission of two patterns that admit OCR noise — the
    // E-trailer `^E\d{4}[A-Z]$` (unreachable behind the prefix guard) and the
    // catch-all `^[A-Z]{1,2}\d{4}[A-Z]{3}$` (matches non-format reads like
    // X0662CRV; legitimate prefixed reads are recovered by sanitizePlateText).
    //
    // This is deliberately not auto-detection: several formats overlap, so the
    // user-selected country is always sent to the backend.
    private static let croatianCityPrefixes: Set<String> = [
        "BJ", "BM", "DA", "DE", "DJ", "DU", "GS", "IM", "KA", "KC", "KR", "KT",
        "MA", "NA", "NG", "OG", "OS", "PS", "PU", "PZ", "PŽ", "RI", "SB", "SK",
        "SL", "ST", "VK", "VT", "VU", "VZ", "VŽ", "ZD", "ZG", "KŽ", "ČK", "ŠI", "ŽU",
        "KZ", "CK", "SI", "ZU",
    ]

    private static let irishCountyCodes: Set<String> = [
        "C", "CE", "CN", "CW", "D", "DL", "G", "KE", "KK", "KY", "L", "LD", "LH",
        "LM", "LS", "MH", "MN", "MO", "OY", "RN", "SO", "T", "W", "WH", "WX", "WW",
        "TN", "TS", "LK", "WD",
    ]

    private static let patterns: [PlateCountry: [String]] = [
        .bulgaria: [
            #"^[A-Z0-9]{4,8}$"#,
        ],
        .czechRepublic: [
            #"^(?=.*[A-Z])(?=.*\d)[A-FH-PR-VX-Z0-9]{5,8}$"#,
        ],
        .denmark: [
            #"^[A-Z]{2}\d{5}$"#,
        ],
        .spain: [
            #"^\d{4}[BCDFGHJKLMNPRSTVWXYZ]{3}$"#,
            #"^[A-Z]{1,2}\d{4}[A-Z]{1,2}$"#,
            #"^[SPV]\d{4}[A-Z]{3}$"#,
            #"^H\d{4}[A-Z]{3}$"#,
            #"^H[A-Z]{1,2}\d{4}$"#,
            // Historic two-line motorcycle/old-format: province + series letters
            // on top, 4 digits below — joined as e.g. GRAP7726 or MAB1234.
            // Bound to 3-4 letters: 2-letter forms (e.g. LE7302) are
            // overwhelmingly OCR noise rather than real pre-1971 plates.
            #"^[A-Z]{3,4}\d{4}$"#,
        ],
        .portugal: [
            #"^[A-Z]{2}\d{2}[A-Z]{2}$"#,   // 2020-present: AA-00-AA
            #"^\d{2}[A-Z]{2}\d{2}$"#,        // 2005-2020:    00-AA-00
            #"^\d{4}[A-Z]{2}$"#,             // 1992-2005:    00-00-AA
            #"^[A-Z]{2}\d{4}$"#,             // 1937-1992:    AA-00-00
        ],
        .france: [
            #"^[A-Z]{2}\d{3}[A-Z]{2}$"#,    // SIV (2009+): AB123CD after sanitize
        ],
        .finland: [
            #"^[A-ZÅÄÖ]{1,3}\d{1,3}$"#,
        ],
        .italy: [
            #"^[A-Z]{2}\d{3}[A-Z]{2}$"#,
        ],
        .lithuania: [
            #"^[A-Z]{3}\d{3}$"#,
        ],
        .latvia: [
            #"^[A-Z]{2}\d{1,4}$"#,
        ],
        .netherlands: [
            // With dashes (sidecodes 1-12)
            #"^[A-Z]{2}-\d{2}-\d{2}$"#,
            #"^\d{2}-\d{2}-[A-Z]{2}$"#,
            #"^\d{2}-[A-Z]{2}-\d{2}$"#,
            #"^[A-Z]{2}-[A-Z]{2}-\d{2}$"#,
            #"^\d{2}-[A-Z]{2}-[A-Z]{2}$"#,
            #"^[A-Z]{2}-\d{2}-[A-Z]{2}$"#,
            #"^\d-[A-Z]{3}-\d{2}$"#,
            #"^\d{2}-[A-Z]{3}-\d$"#,
            #"^[A-Z]{2}-\d{3}-[A-Z]$"#,
            #"^[A-Z]-\d{3}-[A-Z]{2}$"#,
            #"^[A-Z]{3}-\d{2}-[A-Z]$"#,
            #"^[A-Z]-\d{2}-[A-Z]{3}$"#,
            // Without dashes
            #"^[A-Z]{2}\d{4}$"#,
            #"^\d{4}[A-Z]{2}$"#,
            #"^[A-Z]{2}\d{2}[A-Z]{2}$"#,
            #"^\d{2}[A-Z]{2}\d{2}$"#,
            #"^\d[A-Z]{3}\d{2}$"#,
            #"^\d{2}[A-Z]{3}\d$"#,
            #"^[A-Z]{2}\d{3}[A-Z]$"#,
            #"^[A-Z]\d{3}[A-Z]{2}$"#,
            #"^[A-Z]{3}\d{2}[A-Z]$"#,
            #"^[A-Z]\d{2}[A-Z]{3}$"#,
        ],
        // Mirrors the backend's UK series, minus the shapes a camera produces
        // without a plate in view: halves of a current plate (AB12, 12CDE),
        // road numbers and model badges (A40, M25, 320D).
        .uk: [
            #"^[A-Z]{2}\d{2}[A-Z]{3}$"#,                         // current, 2001+
            #"^[A-Z][1-9]\d{0,2}[A-Z]{3}$"#,                     // prefix, 1983-2001
            #"^[A-Z]{3}[1-9]\d{0,2}[A-Z]$"#,                     // suffix, 1963-1983
            #"^[A-Z]{2}[1-9]\d{2,3}$"#,                          // dateless: AB123, AB1234
            #"^[A-Z]{3}[1-9]\d{0,2}$"#,                          // dateless: BUG1, CSK325
            #"^[1-9]\d{1,3}[A-Z]{2}$"#,                          // dateless: 12AB, 1234AB
            #"^[1-9](?:\d{2})?[A-Z]{3}$"#,                       // dateless: 1FMC, 343NRT
            #"^[A-Z](?:[IZ][A-Z]|[A-Z][IZ])[1-9]\d{3}$"#,        // Northern Ireland: NRZ1640
            #"^[1-9]\d{2}[DX]\d{3}$"#,                          // diplomatic
        ],
        .norway: [
            #"^[A-Z]{2}\d{3,5}$"#,
        ],
        .poland: [
            #"^(?=.*[A-Z])(?=.*\d)[A-Z][A-Z0-9]{3,7}$"#,
        ],
        .turkey: [
            #"^(?:0[1-9]|[1-7]\d|8[01])(?:[A-Z]\d{4,5}|[A-Z]{2}\d{3,4}|[A-Z]{3}\d{2,3})$"#,
        ],
        .ukraine: [
            #"^[A-Z]{2}\d{4}[A-Z]{2}$"#,
        ],
        // Russian type-1 civilian plate: letter + 3 digits + 2 letters + a 2-3
        // digit region code, e.g. A029KC155. Restricted to the 12 Latin
        // look-alikes of the Cyrillic plate alphabet (АВЕКМНОРСТУХ) — Vision
        // reads the Cyrillic glyphs as these Latin letters, and the backend's
        // isRussianPlate pins exactly the same set. The region code is required:
        // it disambiguates A029KC155 from A029KC777. Mirrors
        // api/src/providers/ru/plateFormat.ts.
        .russia: [
            #"^[ABEKMHOPCTYX]\d{3}[ABEKMHOPCTYX]{2}\d{2,3}$"#,
        ],
    ]

    // Compiled once: isValid runs on the video queue for every OCR candidate
    // (and every correction variant), so per-call regex compilation adds up.
    // NSRegularExpression is immutable and safe to share across threads.
    private static let compiledPatterns: [PlateCountry: [NSRegularExpression]] =
        patterns.mapValues { $0.map { try! NSRegularExpression(pattern: $0) } }
    private static let spainStrictModern = try! NSRegularExpression(pattern: #"^\d{4}[BCDFGHJKLMNPRSTVWXYZ]{3}$"#)
    private static let ukCurrent = try! NSRegularExpression(pattern: #"^[A-Z]{2}\d{2}[A-Z]{3}$"#)
    private static let irishModern = try! NSRegularExpression(pattern: #"^(?:1[3-9]|[2-9]\d)[12]([A-Z]{1,2})\d{1,6}$"#)
    private static let irishHistoric = try! NSRegularExpression(pattern: #"^(?:8[7-9]|9\d|0\d|1[0-2])([A-Z]{1,2})\d{1,6}$"#)

    private static func matches(_ expression: NSRegularExpression, _ value: String) -> Bool {
        expression.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
    }

    static func isValid(plate: String, for country: PlateCountry) -> Bool {
        // No legitimate Spanish province code or modern format starts with E
        // or D; if a "valid"-looking plate begins with one, it's almost
        // always the EU blue band's country glyph (E for España, sometimes
        // misread as D) bleeding into Vision's read. Reject up front so a
        // post-strip residue like "U0662CRV" can't sneak through either.
        if country == .spain && (plate.hasPrefix("E") || plate.hasPrefix("D")) {
            return false
        }
        if country == .croatia {
            guard plate.count >= 5, plate.count <= 8 else { return false }
            let prefix = String(plate.prefix(2))
            let body = String(plate.dropFirst(2))
            return croatianCityPrefixes.contains(prefix)
                && body.count >= 3 && body.count <= 6
                && body.allSatisfy { $0.isLetter || $0.isNumber }
                && body.contains { $0.isLetter }
        }
        if country == .ireland {
            let modern = firstCapture(in: plate, expression: irishModern)
            let historic = firstCapture(in: plate, expression: irishHistoric)
            guard let county = modern ?? historic else { return false }
            return irishCountyCodes.contains(county)
        }
        guard let countryPatterns = compiledPatterns[country] else { return false }
        return countryPatterns.contains { matches($0, plate) }
    }

    private static func firstCapture(in value: String, expression: NSRegularExpression) -> String? {
        guard let match = expression.firstMatch(
                in: value,
                range: NSRange(value.startIndex..., in: value)
              ),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: value)
        else { return nil }
        return String(value[range])
    }
}

/// Reassembles multi-part Vision reads into full plate candidates.
///
/// Only Russia needs this today: the 2-3 digit region code (with a small "RUS"
/// marker) sits in a box to the RIGHT of the main text and comes back as its
/// own Vision observation, so the main section validates only once the region
/// is appended (e.g. "A029KC" + "155" → "A029KC155"). Kept out of the camera
/// controller and free of UIKit so the pairing heuristics are unit-tested
/// directly, and gated by country so the O(n²) pairing is skipped entirely for
/// every other country's scans.
enum PlateOCRAssembler {

    struct Observation: Equatable {
        let text: String
        let box: CGRect

        init(text: String, box: CGRect) {
            self.text = text
            self.box = box
        }
    }

    // The Russian main section (letter + 3 digits + 2 letters) that a region
    // box may be appended to — the full plate regex minus the trailing region.
    private static let ruMainSection = #"^[ABEKMHOPCTYX]\d{3}[ABEKMHOPCTYX]{2}$"#

    /// Extra "main + region" candidates for the selected country. Empty for any
    /// country other than Russia, and for Russia whenever no right-adjacent,
    /// same-height region box is found next to a valid main section.
    static func regionJoinCandidates(from observations: [Observation],
                                     country: PlateCountry) -> [Observation] {
        guard country == .russia, observations.count >= 2 else { return [] }

        var result: [Observation] = []
        for left in observations {
            let leftAlnum = left.text.uppercased().filter { $0.isLetter || $0.isNumber }
            // Only pair onto a genuine RU main section, so a stray numeric
            // fragment next to another country's plate can never be glued into
            // an invented plate (e.g. Norway "AB123" + "45").
            guard leftAlnum.range(of: ruMainSection, options: .regularExpression) != nil else { continue }

            for right in observations {
                let rightAlnum = right.text.uppercased().filter { $0.isLetter || $0.isNumber }
                let rightDigits = rightAlnum.filter { $0.isNumber }
                // Region box shape: 2-3 digits, optionally a trailing "RUS".
                guard (2...3).contains(rightDigits.count),
                      rightAlnum == rightDigits || rightAlnum == rightDigits + "RUS" else { continue }
                // Region box begins to the RIGHT of the main text (this also
                // excludes pairing an observation with itself).
                guard right.box.minX >= left.box.maxX else { continue }
                let avgHeight = (left.box.height + right.box.height) / 2
                guard avgHeight > 0 else { continue }
                // Close horizontally and roughly on the same baseline.
                let gap = right.box.minX - left.box.maxX
                guard gap < avgHeight * 1.2,
                      abs(left.box.midY - right.box.midY) < avgHeight * 0.5 else { continue }
                let heightRatio = min(left.box.height, right.box.height) / max(left.box.height, right.box.height)
                guard heightRatio > 0.5 else { continue }

                result.append(Observation(text: left.text + right.text,
                                          box: left.box.union(right.box)))
            }
        }
        return result
    }
}
