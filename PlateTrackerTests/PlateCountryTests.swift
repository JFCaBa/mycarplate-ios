import XCTest
@testable import PlateTracker

final class PlateCountryTests: XCTestCase {
    func testCountryCatalogContainsEveryCountryCurrentlyPublishedByBackend() {
        XCTAssertEqual(
            Set(PlateCountry.allCases.map(\.rawValue)),
            Set(["BG", "CZ", "DK", "ES", "FI", "FR", "HR", "IE", "IT", "LT", "LV", "NL", "NO", "PL", "PT", "TR", "UA", "UK"])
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
            PlateValidator.cleanEUBandPrefix("ITAB123CD", for: .italy),
            "AB123CD"
        )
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
}
