//
//  ScanRecognitionConfig.swift
//  PlateTracker
//

import Foundation

/// User-tunable number of agreeing frames needed before a plate read is
/// accepted (see `PlateReadConsensus`).
///
/// This replaces the old confidence slider: Vision's `.accurate` confidence
/// is quantized (1.0 / 0.5 / 0.3) and misreads come back at 1.0, so a
/// threshold between 0.5 and 0.95 filtered nothing. Requiring the same read
/// on several frames is what actually catches single-character misreads.
enum ScanRecognitionConfig {

    static let requiredReadsDefault = 2
    static let requiredReadsRange: ClosedRange<Int> = 1...5

    /// Observations below this are dropped outright. Fixed, not user-tunable:
    /// with quantized confidence it only discards the 0.3 garbage reads.
    static let minimumObservationConfidence: Float = 0.5

    private static let requiredReadsKey = "plateRecognitionRequiredReads"
    private static let legacyConfidenceKey = "plateRecognitionConfidence"

    static var requiredReads: Int {
        guard UserDefaults.standard.object(forKey: requiredReadsKey) != nil else {
            return requiredReadsDefault
        }
        return UserDefaults.standard.integer(forKey: requiredReadsKey)
    }

    static func setRequiredReads(_ value: Int) {
        let clamped = min(max(value, requiredReadsRange.lowerBound), requiredReadsRange.upperBound)
        UserDefaults.standard.set(clamped, forKey: requiredReadsKey)
    }

    /// Drops the orphaned setting of the removed confidence slider.
    static func removeLegacySettings() {
        UserDefaults.standard.removeObject(forKey: legacyConfidenceKey)
    }
}
