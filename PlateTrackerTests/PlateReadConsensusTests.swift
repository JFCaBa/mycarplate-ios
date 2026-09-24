import XCTest
import CoreGraphics
@testable import PlateTracker

final class PlateReadConsensusTests: XCTestCase {

    private let here = CGRect(x: 0.40, y: 0.40, width: 0.20, height: 0.05)
    private let farAway = CGRect(x: 0.05, y: 0.80, width: 0.20, height: 0.05)
    /// Close enough to count as "the same spot" — only same-frame co-occurrence
    /// tells these two plates apart.
    private let nextSpot = CGRect(x: 0.62, y: 0.40, width: 0.20, height: 0.05)

    private func read(_ plate: String, _ box: CGRect? = nil) -> PlateReadConsensus.Read {
        PlateReadConsensus.Read(plate: plate, box: box ?? here)
    }

    private func plates(_ reads: [PlateReadConsensus.Read]) -> [String] {
        reads.map(\.plate)
    }

    func testSingleRequiredReadConfirmsImmediately() {
        var consensus = PlateReadConsensus(requiredReads: 1)
        XCTAssertEqual(plates(consensus.register([read("0869KLM")], at: 0)), ["0869KLM"])
    }

    func testTwoRequiredReadsNeedTwoFrames() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        XCTAssertEqual(consensus.register([read("0869KLM")], at: 0), [])
        XCTAssertEqual(plates(consensus.register([read("0869KLM")], at: 0.2)), ["0869KLM"])
    }

    func testDuplicateReadsInOneFrameCountOnce() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        XCTAssertEqual(consensus.register([read("0869KLM"), read("0869KLM")], at: 0), [])
    }

    func testReadsOutsideTheWindowDoNotCount() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("0869KLM")], at: 0)
        XCTAssertEqual(consensus.register([read("0869KLM")], at: 2.5), [])
        XCTAssertEqual(plates(consensus.register([read("0869KLM")], at: 3.0)), ["0869KLM"])
    }

    func testOneFrameMisreadNeverConfirms() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        XCTAssertEqual(consensus.register([read("1869KLM")], at: 0), [])
        XCTAssertEqual(consensus.register([read("0869KLM")], at: 0.2), [])
        XCTAssertEqual(plates(consensus.register([read("0869KLM")], at: 0.4)), ["0869KLM"])
        // The misread is now a look-alike of a live confirmed plate.
        XCTAssertEqual(consensus.register([read("1869KLM")], at: 0.6), [])
    }

    func testAlternatingLookAlikeDoesNotConfirmToo() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("0869KLM")], at: 0)
        _ = consensus.register([read("0869KLN")], at: 0.2)
        _ = consensus.register([read("0869KLM")], at: 0.4)
        // KLM confirmed at 0.4 (2 vs 1); a 50/50 alternation must not add KLN.
        XCTAssertEqual(consensus.register([read("0869KLN")], at: 0.6), [])
    }

    func testMajorityWinsOverLookAlike() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("0869KLN")], at: 0)
        _ = consensus.register([read("0869KLM")], at: 0.2)
        XCTAssertEqual(plates(consensus.register([read("0869KLM")], at: 0.4)), ["0869KLM"])
    }

    func testLookAlikeIncludesDroppedCharacter() {
        XCTAssertTrue(PlateReadConsensus.editDistanceAtMostOne("A029KC155", "A029KC15"))
        XCTAssertTrue(PlateReadConsensus.editDistanceAtMostOne("A029KC155", "A029KC156"))
        XCTAssertTrue(PlateReadConsensus.editDistanceAtMostOne("A029KC155", "029KC155"))
        XCTAssertFalse(PlateReadConsensus.editDistanceAtMostOne("A029KC155", "A029KC1"))
        XCTAssertFalse(PlateReadConsensus.editDistanceAtMostOne("0869KLM", "1869KLN"))
    }

    func testDroppedCharacterReadIsBlockedByConfirmedPlate() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("A029KC155")], at: 0)
        _ = consensus.register([read("A029KC155")], at: 0.2)
        XCTAssertEqual(consensus.register([read("A029KC15")], at: 0.4), [])
        XCTAssertEqual(consensus.register([read("A029KC15")], at: 0.6), [])
    }

    func testConfirmedLookAlikeBlocksForTheWholeTTLAtTheSameSpot() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("0869KLM")], at: 0)
        _ = consensus.register([read("0869KLM")], at: 0.2)
        // The good reads have aged out of the vote window, but the plate is
        // still confirmed: two degraded reads later must not confirm.
        XCTAssertEqual(consensus.register([read("0869KLN")], at: 10), [])
        XCTAssertEqual(consensus.register([read("0869KLN")], at: 10.2), [])
    }

    func testLookAlikeCanOverrideAWrongConfirmationByAMargin() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("0869KLW")], at: 0)
        XCTAssertEqual(plates(consensus.register([read("0869KLW")], at: 0.1)), ["0869KLW"])
        // Correct reads keep coming; the wrong one has 2 in-window votes.
        XCTAssertEqual(consensus.register([read("0869KLM")], at: 0.3), [])
        XCTAssertEqual(consensus.register([read("0869KLM")], at: 0.5), [])
        XCTAssertEqual(consensus.register([read("0869KLM")], at: 0.7), [])
        XCTAssertEqual(plates(consensus.register([read("0869KLM")], at: 0.9)), ["0869KLM"])
    }

    func testRevokedWrongConfirmationIsNotReemittedByAStrayRead() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("0869KLW")], at: 0)
        _ = consensus.register([read("0869KLW")], at: 0.1)
        for t in [0.3, 0.5, 0.7, 0.9] { _ = consensus.register([read("0869KLM")], at: t) }
        XCTAssertEqual(consensus.register([read("0869KLW")], at: 2.0), [])
    }

    func testPlatesCoReadEarlierInTheWindowAreNotRivals() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("1234BCD"), read("1235BCD", nextSpot)], at: 0)
        // 1235BCD missed on this frame; 1234BCD confirms.
        XCTAssertEqual(plates(consensus.register([read("1234BCD")], at: 0.2)), ["1234BCD"])
        XCTAssertEqual(
            Set(plates(consensus.register([read("1234BCD"), read("1235BCD", nextSpot)], at: 0.4))),
            ["1235BCD"],
            "1234BCD is throttled; 1235BCD must confirm despite its neighbour's extra vote"
        )
    }

    func testCoReadNeighbourIsNotARivalEvenWhenAbsentFromTheCurrentFrame() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("1234BCD"), read("1235BCD", nextSpot)], at: 0)
        XCTAssertEqual(plates(consensus.register([read("1234BCD")], at: 0.2)), ["1234BCD"])
        // Only 1235BCD this frame: frame 1 already proved they're two plates.
        XCTAssertEqual(plates(consensus.register([read("1235BCD", nextSpot)], at: 0.4)), ["1235BCD"])
    }

    func testDistinctPlatesInTheSameFrameAreNotRivals() {
        // Consecutive fleet registrations parked side by side.
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("1234BCD"), read("1235BCD", nextSpot)], at: 0)
        XCTAssertEqual(
            Set(plates(consensus.register([read("1234BCD"), read("1235BCD", nextSpot)], at: 0.2))),
            ["1234BCD", "1235BCD"]
        )
    }

    func testLookAlikesFarApartAreNotRivals() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("1234BCD")], at: 0)
        _ = consensus.register([read("1234BCD")], at: 0.2)
        _ = consensus.register([read("1235BCD", farAway)], at: 0.4)
        XCTAssertEqual(plates(consensus.register([read("1235BCD", farAway)], at: 0.6)), ["1235BCD"])
    }

    func testConfirmedPlateIsReemittedAtMostOncePerInterval() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("0869KLM")], at: 0)
        XCTAssertEqual(plates(consensus.register([read("0869KLM")], at: 0.1)), ["0869KLM"])
        XCTAssertEqual(consensus.register([read("0869KLM")], at: 0.5), [])
        XCTAssertEqual(plates(consensus.register([read("0869KLM")], at: 1.2)), ["0869KLM"])
    }

    func testConfirmationExpiresAfterTTL() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("0869KLM")], at: 0)
        _ = consensus.register([read("0869KLM")], at: 0.1)
        XCTAssertEqual(consensus.register([read("0869KLM")], at: 40), [],
                       "after the TTL it has to be re-confirmed")
        XCTAssertEqual(plates(consensus.register([read("0869KLM")], at: 40.2)), ["0869KLM"])
    }

    func testResetForgetsEverything() {
        var consensus = PlateReadConsensus(requiredReads: 2)
        _ = consensus.register([read("0869KLM")], at: 0)
        consensus.reset()
        XCTAssertEqual(consensus.register([read("0869KLM")], at: 0.2), [])
    }
}
