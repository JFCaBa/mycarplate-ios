import XCTest
@testable import PlateTracker

final class PlateReadResolverTests: XCTestCase {

    // MARK: - Valid reads are never touched

    func testValidReadIsReturnedUntouchedEvenIfItMightBeAMisread() {
        // "1869KLM" may be a misread of "0869KLM", but it's a valid plate:
        // outvoting it is the consensus' job, not the resolver's.
        XCTAssertEqual(PlateReadResolver.resolve("1869 KLM", for: .spain), "1869KLM")
    }

    func testValidReadKeepsExistingBandStripping() {
        XCTAssertEqual(PlateReadResolver.resolve("E 1234 BCD", for: .spain), "1234BCD")
    }

    // MARK: - Single confusions observed on real Vision output

    func testFixesLetterInDigitSlot() {
        XCTAssertEqual(PlateReadResolver.resolve("0B69 KLM", for: .spain), "0869KLM")
    }

    func testFixesDigitInLetterSlot() {
        XCTAssertEqual(PlateReadResolver.resolve("5501 DR8", for: .spain), "5501DRB")
        XCTAssertEqual(PlateReadResolver.resolve("1234BC8", for: .spain), "1234BCB")
    }

    func testSpainPrefersConsonantsForZeroAndOne() {
        // Modern Spanish plates have no vowels: 0 → D, 1 → L.
        XCTAssertEqual(PlateReadResolver.resolve("1234BC0", for: .spain), "1234BCD")
        XCTAssertEqual(PlateReadResolver.resolve("1234B1M", for: .spain), "1234BLM")
    }

    func testFixesConfusionBehindEUBand() {
        XCTAssertEqual(PlateReadResolver.resolve("E1234BC8", for: .spain), "1234BCB")
        // Band letter not in the whitelist: Spain strips any leading letters.
        XCTAssertEqual(PlateReadResolver.resolve("X0B69KLM", for: .spain), "0869KLM")
        // Corrected on the full read, then band-stripped like a valid read.
        XCTAssertEqual(PlateReadResolver.resolve("S1234BC8", for: .spain), "1234BCB")
    }

    func testFullReadCorrectionWinsOverShorterStrippedBody() {
        // "RAP7726" would also be valid; the full read is tried first.
        XCTAssertEqual(PlateReadResolver.resolve("GRAP772G", for: .spain), "GRAP7726")
    }

    func testFixesOtherStrictFormats() {
        XCTAssertEqual(PlateReadResolver.resolve("AB1Z CDE", for: .uk), "AB12CDE")
        XCTAssertEqual(PlateReadResolver.resolve("AB-1Z3-CD", for: .france), "AB123CD")
        XCTAssertEqual(PlateReadResolver.resolve("A029KC1S5", for: .russia), "A029KC155")
        XCTAssertEqual(PlateReadResolver.resolve("A029KC1S5RUS", for: .russia), "A029KC155")
        XCTAssertEqual(PlateReadResolver.resolve("JCP9S4", for: .lithuania), "JCP954")
    }

    // MARK: - Never invent

    func testAmbiguousCorrectionReturnsNil() {
        // Old Spanish format allows vowels: a trailing 0 could be O or D.
        XCTAssertNil(PlateReadResolver.resolve("M1234A0", for: .spain))
    }

    func testTwoConfusionsAreNotCorrected() {
        XCTAssertNil(PlateReadResolver.resolve("0B69KL1", for: .spain))
    }

    func testTextWithoutLettersOrWithoutDigitsIsNeverCorrected() {
        XCTAssertNil(PlateReadResolver.resolve("1234", for: .finland))
        XCTAssertNil(PlateReadResolver.resolve("12345", for: .norway))
        XCTAssertNil(PlateReadResolver.resolve("1234567", for: .denmark))
        XCTAssertNil(PlateReadResolver.resolve("2310123", for: .ireland))
        XCTAssertNil(PlateReadResolver.resolve("1234567", for: .poland))
        XCTAssertNil(PlateReadResolver.resolve("ABCDEFG", for: .uk))
    }

    func testPermissiveFormatsAreNeverCorrected() {
        // Would become "I KTRJ07" / "6S04591" with a correction pass.
        XCTAssertNil(PlateReadResolver.resolve("1KTRJ07", for: .poland))
        XCTAssertNil(PlateReadResolver.resolve("6SQ4591", for: .czechRepublic))
    }

    func testDigitOnlyAndLetterOnlyJunkNeverResolvesToACorrection() {
        let junk = ["1234", "12345", "123456", "1234567", "12345678", "123456789",
                    "ABCD", "ABCDE", "ABCDEF", "ABCDEFG", "ABCDEFGH", "STOP", "PARKING"]
        for country in PlateCountry.allCases {
            for text in junk {
                guard let result = PlateReadResolver.resolve(text, for: country) else { continue }
                // Only allowed when the text is already a valid plate as-is.
                XCTAssertEqual(result, PlateValidator.sanitizePlateText(text, for: country),
                               "\(text) was corrected to \(result) for \(country.rawValue)")
            }
        }
    }

    // MARK: - Property: one map-consistent confusion restores the original or gives up

    func testInjectedConfusionResolvesToOriginalOrNil() {
        let samples: [PlateCountry: [String]] = [
            .spain: ["1234BCD", "0869KLM", "5501DRB", "M1234AB"],
            .uk: ["AB12CDE"],
            .france: ["AB123CD"],
            .italy: ["GA456TS"],
            .portugal: ["AB12CD", "12AB34", "1234AB", "AB1234"],
            .netherlands: ["12AB34", "AB1234", "1ABC23"],
            .denmark: ["AB12345"],
            .norway: ["DN99999", "AB123"],
            .ukraine: ["AM4855YA"],
            .russia: ["A029KC155", "B123OP77"],
            .lithuania: ["JCP954"],
            .latvia: ["GZ3425"],
            .finland: ["CIP530", "AB12"],
            .turkey: ["06TTL06", "34A1234"],
            .ireland: ["161D11111"],
        ]
        let digitFor: [Character: Character] = [
            "O": "0", "I": "1", "Z": "2", "A": "4", "S": "5", "G": "6", "T": "7", "B": "8",
            "D": "0", "L": "1",
        ]
        let lettersFor: [Character: [Character]] = [
            "0": ["O", "D", "Q"], "1": ["I", "L"], "2": ["Z"], "4": ["A"],
            "5": ["S"], "6": ["G"], "7": ["T"], "8": ["B"],
        ]

        for (country, plates) in samples {
            for plate in plates {
                XCTAssertTrue(PlateValidator.isValid(plate: plate, for: country), "bad sample \(plate)")
                let chars = Array(plate)
                for i in chars.indices {
                    let injections: [Character]
                    if chars[i].isNumber {
                        injections = lettersFor[chars[i]] ?? []
                    } else {
                        // D→0 / L→1 only map back outside Spain's modern format
                        // ambiguously; still must resolve to original or nil.
                        injections = digitFor[chars[i]].map { [$0] } ?? []
                    }
                    for injected in injections {
                        var misread = chars
                        misread[i] = injected
                        let text = String(misread)
                        // A misread that is itself valid is the consensus' job.
                        guard !PlateValidator.isValid(plate: text, for: country) else { continue }
                        let result = PlateReadResolver.resolve(text, for: country)
                        if let result {
                            XCTAssertTrue(PlateValidator.isValid(plate: result, for: country))
                            XCTAssertEqual(
                                zip(Array(result), misread).filter { $0 != $1 }.count, 1,
                                "\(text) → \(result) (\(country.rawValue)) changed more than one character"
                            )
                        }
                        // Confusions the map reverses exactly must restore the original.
                        let isExactReverse = chars[i].isNumber
                            ? true
                            : ["O", "I", "Z", "A", "S", "G", "T", "B"].contains(chars[i])
                                || (country == .spain && ["D", "L"].contains(chars[i]))
                        if isExactReverse, let result {
                            XCTAssertEqual(result, plate, "\(text) (\(country.rawValue))")
                        }
                    }
                }
            }
        }
    }

    // MARK: - resolveFirst

    func testResolveFirstPicksFirstResolvableCandidateInOrder() {
        XCTAssertEqual(
            PlateReadResolver.resolveFirst(["HELLO", "0B69KLM", "0869KLN"], for: .spain),
            "0869KLM"
        )
        XCTAssertNil(PlateReadResolver.resolveFirst(["HELLO", "WORLD"], for: .spain))
    }

    func testResolveIsFastEnoughForTheVideoQueue() {
        let texts = ["0B69KLM", "E1234BC8", "HELLO WORLD", "1234", "AB1ZCDE", "ABCDEFGHIJKL"]
        measure {
            for _ in 0..<200 {
                for country in PlateCountry.allCases {
                    _ = PlateReadResolver.resolveFirst(texts, for: country)
                }
            }
        }
    }
}
