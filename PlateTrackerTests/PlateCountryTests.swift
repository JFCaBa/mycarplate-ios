import XCTest
@testable import PlateTracker

final class PlateCountryTests: XCTestCase {
    func testCountryCatalogContainsEveryCountryCurrentlyPublishedByBackend() {
        XCTAssertEqual(
            Set(PlateCountry.allCases.map(\.rawValue)),
            Set(["BG", "CZ", "DK", "ES", "FI", "FR", "HR", "IE", "IT", "LT", "LV", "NL", "NO", "PL", "PT", "RU", "TR", "UA", "UK"])
        )
    }

    func testRepresentativePlateForEverySupportedCountry() {
        let samples: [PlateCountry: String] = [
            .bulgaria: "CB1234AB",
            .czechRepublic: "6SV4591",
            .denmark: "AB12345",
            .spain: "1234BCD",
            .finland: "CIP530",
            .france: "AB123CD",
            .croatia: "ZG2006PI",
            .ireland: "161D11111",
            .italy: "AB123CD",
            .lithuania: "JCP954",
            .latvia: "GZ3425",
            .netherlands: "12AB34",
            .norway: "DN99999",
            .poland: "KTTRJ07",
            .portugal: "12AB34",
            .russia: "A029KC155",
            .turkey: "06TTL06",
            .ukraine: "AM4855YA",
            .uk: "AB12CDE",
        ]

        for (country, plate) in samples {
            XCTAssertTrue(
                PlateValidator.isValid(plate: plate, for: country),
                "Expected \(plate) to be valid for \(country.rawValue)"
            )
        }
    }

    func testAmbiguousShapeRequiresSelectedCountry() {
        XCTAssertTrue(PlateValidator.isValid(plate: "AB123CD", for: .france))
        XCTAssertTrue(PlateValidator.isValid(plate: "AB123CD", for: .italy))
        XCTAssertFalse(PlateValidator.isValid(plate: "AB123CD", for: .uk))
    }

    func testVehicleURLAlwaysContainsExplicitCountry() throws {
        let url = try XCTUnwrap(VehicleRequestURL.make(
            baseURL: "https://example.test",
            plate: "AB 123 CD",
            country: .italy,
            latitude: 41.9,
            longitude: 12.5
        ))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item in
            item.value.map { (item.name, $0) }
        })

        XCTAssertEqual(query["plate"], "AB 123 CD")
        XCTAssertEqual(query["country"], "IT")
        XCTAssertEqual(query["lat"], "41.9")
        XCTAssertEqual(query["lng"], "12.5")
    }

    func testEUCountryBandCleanupUsesSelectedCountry() {
        XCTAssertEqual(
            PlateValidator.sanitizePlateText("ITAB123CD", for: .italy),
            "AB123CD"
        )
    }

    func testRussianPlateAcceptsTwoAndThreeDigitRegionCodes() {
        // Region code is 2-3 digits; both A029KC77 and A029KC155 are valid.
        XCTAssertTrue(PlateValidator.isValid(plate: "A029KC77", for: .russia))
        XCTAssertTrue(PlateValidator.isValid(plate: "A029KC155", for: .russia))
    }

    func testRussianPlateRejectsOutOfAlphabetAndMissingRegion() {
        // Region code required (main section alone is not enough).
        XCTAssertFalse(PlateValidator.isValid(plate: "A029KC", for: .russia))
        // Only the 12 Cyrillic look-alike letters are allowed; "G"/"Z" are not.
        XCTAssertFalse(PlateValidator.isValid(plate: "G029KC155", for: .russia))
        XCTAssertFalse(PlateValidator.isValid(plate: "A029KZ155", for: .russia))
    }

    func testRussianCountryMarkerStrippedFromRegionBox() {
        // Vision glues the "RUS" country marker onto the region box read.
        XCTAssertEqual(
            PlateValidator.sanitizePlateText("A029KC155RUS", for: .russia),
            "A029KC155"
        )
        // A clean one-line read passes through untouched.
        XCTAssertEqual(
            PlateValidator.sanitizePlateText("A029KC155", for: .russia),
            "A029KC155"
        )
        // A stray trailing "RUS" that would not leave a valid plate is left as-is.
        XCTAssertEqual(
            PlateValidator.sanitizePlateText("RUS", for: .russia),
            "RUS"
        )
    }

    // MARK: - PlateOCRAssembler (Russian region-box reassembly)

    private func obs(_ text: String, _ box: CGRect) -> PlateOCRAssembler.Observation {
        PlateOCRAssembler.Observation(text: text, box: box)
    }

    func testRegionJoinPairsMainSectionWithRightRegionBox() {
        let main = obs("A029KC", CGRect(x: 0.30, y: 0.50, width: 0.20, height: 0.08))
        let region = obs("155", CGRect(x: 0.51, y: 0.50, width: 0.05, height: 0.08))
        let joined = PlateOCRAssembler.regionJoinCandidates(from: [main, region], country: .russia)
        XCTAssertEqual(joined.map(\.text), ["A029KC155"])
        XCTAssertTrue(PlateValidator.isValid(plate: "A029KC155", for: .russia))
    }

    func testRegionJoinAppendsRusMarkerForDownstreamStrip() {
        let main = obs("A029KC", CGRect(x: 0.30, y: 0.50, width: 0.20, height: 0.08))
        let region = obs("155RUS", CGRect(x: 0.51, y: 0.50, width: 0.05, height: 0.08))
        let joined = PlateOCRAssembler.regionJoinCandidates(from: [main, region], country: .russia)
        XCTAssertEqual(joined.map(\.text), ["A029KC155RUS"])
        // The glued marker is removed downstream, leaving a valid plate.
        XCTAssertEqual(PlateValidator.sanitizePlateText("A029KC155RUS", for: .russia), "A029KC155")
    }

    func testRegionJoinProducesNothingForOtherCountries() {
        // Norway "AB123" beside a stray "45" must NOT be glued into "AB12345".
        let main = obs("AB123", CGRect(x: 0.30, y: 0.50, width: 0.20, height: 0.08))
        let region = obs("45", CGRect(x: 0.51, y: 0.50, width: 0.05, height: 0.08))
        XCTAssertTrue(PlateOCRAssembler.regionJoinCandidates(from: [main, region], country: .norway).isEmpty)
        // Even under Russia, a non-RU-shaped left fragment is rejected.
        XCTAssertTrue(PlateOCRAssembler.regionJoinCandidates(from: [main, region], country: .russia).isEmpty)
    }

    func testRegionJoinRequiresRightAdjacencyAndSimilarHeight() {
        let main = obs("A029KC", CGRect(x: 0.30, y: 0.50, width: 0.20, height: 0.08))
        // Region-shaped box sitting to the LEFT of the main text — not a region.
        let leftRegion = obs("155", CGRect(x: 0.00, y: 0.50, width: 0.05, height: 0.08))
        XCTAssertTrue(PlateOCRAssembler.regionJoinCandidates(from: [main, leftRegion], country: .russia).isEmpty)
        // Right-adjacent but a clearly different character height (band/sticker).
        let shortRegion = obs("155", CGRect(x: 0.51, y: 0.50, width: 0.05, height: 0.03))
        XCTAssertTrue(PlateOCRAssembler.regionJoinCandidates(from: [main, shortRegion], country: .russia).isEmpty)
    }

    func testCountryRawValueKeepsPersistedQueueCompatibility() throws {
        let country = try JSONDecoder().decode(PlateCountry.self, from: Data(#""IT""#.utf8))
        XCTAssertEqual(country, .italy)
    }

    func testRecordsFromPreviousVersionsRemainDecodable() throws {
        let json = #"{"plate":"1234BCD","vehicleData":null,"sightings":[],"lastLookupAttempt":null}"#
        let record = try JSONDecoder().decode(PlateScanRecord.self, from: Data(json.utf8))

        XCTAssertEqual(record.plate, "1234BCD")
        XCTAssertNil(record.country)
    }

    func testUKAcceptsOlderPersonalisedAndNorthernIrishPlates() {
        for plate in ["AB12CDE", "DE10ABC", "M150HPF", "A1ABC", "ATK117B", "ABC1D", "BUG1", "1FMC", "CSK325", "343NRT", "RF7829", "1234AB", "NRZ1640", "EMZ3867", "101D234"] {
            XCTAssertTrue(PlateValidator.isValid(plate: plate, for: .uk), plate)
        }
    }

    func testUKRejectsPartialReadsRoadNumbersAndForeignShapes() {
        for plate in ["AB12", "12CDE", "F1", "M25", "A40", "A4074", "320D", "1234KXL", "ABC1234", "0123KXL", "XHJ52TN", "LKI6USM", "A01AAA", "ABCDEFG"] {
            XCTAssertFalse(PlateValidator.isValid(plate: plate, for: .uk), plate)
        }
    }

    func testUKBandCleanupNeverShortensAReadIntoAnOlderPlate() {
        XCTAssertEqual(PlateValidator.sanitizePlateText("GBAB12CDE", for: .uk), "AB12CDE")
        XCTAssertEqual(PlateValidator.sanitizePlateText("GBNRZ1640", for: .uk), "NRZ1640")
        XCTAssertEqual(PlateValidator.sanitizePlateText("UKM150HPF", for: .uk), "M150HPF")
        for plate in ["DE10ABC", "FR12ABC", "A123BCD", "DE10AB", "NO12", "GB12AB"] {
            XCTAssertEqual(PlateValidator.sanitizePlateText(plate, for: .uk), plate)
        }
    }
}
