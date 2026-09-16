//
//  PlateValidatorService.swift
//  PlateTracker
//

import Foundation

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
    private static let euBandPrefixes: Set<String> = [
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

    /// Country-specific variant: only strips if the remainder is valid for the given country.
    static func cleanEUBandPrefix(_ raw: String, for country: PlateCountry) -> String {
        let maxStrip = min(4, raw.count - 4)
        guard maxStrip > 0 else { return raw }

        // Pass 1: strip a known EU-band token if the remainder validates.
        for length in (1...maxStrip).reversed() {
            let prefix = String(raw.prefix(length))
            guard euBandPrefixes.contains(prefix) else { continue }
            let stripped = String(raw.dropFirst(length))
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
                if stripped.range(of: #"^\d{4}[BCDFGHJKLMNPRSTVWXYZ]{3}$"#,
                                  options: .regularExpression) != nil {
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
    // X0662CRV; legitimate prefixed reads are recovered by cleanEUBandPrefix).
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
        .uk: [
            #"^[A-Z]{2}\d{2}[A-Z]{3}$"#,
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
    ]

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
            let modern = firstCapture(in: plate, pattern: #"^(?:1[3-9]|[2-9]\d)[12]([A-Z]{1,2})\d{1,6}$"#)
            let historic = firstCapture(in: plate, pattern: #"^(?:8[7-9]|9\d|0\d|1[0-2])([A-Z]{1,2})\d{1,6}$"#)
            guard let county = modern ?? historic else { return false }
            return irishCountyCodes.contains(county)
        }
        guard let countryPatterns = patterns[country] else { return false }
        return countryPatterns.contains { pattern in
            plate.range(of: pattern, options: .regularExpression) != nil
        }
    }

    private static func firstCapture(in value: String, pattern: String) -> String? {
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(
                in: value,
                range: NSRange(value.startIndex..., in: value)
              ),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: value)
        else { return nil }
        return String(value[range])
    }
}
