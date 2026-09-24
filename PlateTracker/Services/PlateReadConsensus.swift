//
//  PlateReadConsensus.swift
//  PlateTracker
//

import Foundation
import CoreGraphics

/// Multi-frame vote that decides when an OCR read is trustworthy enough to act on.
///
/// A single-character misread ("1869KLM" for "0869KLM") is usually a one-frame
/// glitch that passes format validation, and Vision reports it at the same 1.0
/// confidence as a correct read. Requiring the same plate on several frames —
/// and more often than any look-alike read at the same spot — filters those
/// out without a confidence threshold.
///
/// Pure value type with injected time (the sample buffer's presentation
/// timestamp, in seconds); owned and mutated only on the camera's video queue.
struct PlateReadConsensus {

    struct Read: Equatable {
        let plate: String
        /// Vision normalized bounding box of the read.
        let box: CGRect
    }

    /// Reads older than this no longer count toward a vote.
    static let window: TimeInterval = 2.0
    /// A confirmed plate stays confirmed this long after its last read.
    static let confirmedTTL: TimeInterval = 30
    /// A confirmed plate is re-emitted (sighting refresh) at most this often.
    static let reemitInterval: TimeInterval = 1.0
    /// Votes a look-alike needs over a live confirmed neighbour to confirm too
    /// (recovers from a wrong first confirmation).
    static let overrideMargin = 2

    var requiredReads: Int

    private struct TimedRead {
        let read: Read
        let frame: Int
        let time: TimeInterval
    }

    private struct Confirmed {
        var box: CGRect
        var lastSeen: TimeInterval
        var lastEmitted: TimeInterval
    }

    private var reads: [TimedRead] = []
    private var confirmed: [String: Confirmed] = [:]
    private var frameCounter = 0

    init(requiredReads: Int) {
        self.requiredReads = requiredReads
    }

    mutating func reset() {
        reads.removeAll()
        confirmed.removeAll()
    }

    /// Registers one frame's resolved reads (at most one per plate is counted)
    /// and returns those that should be acted on now.
    mutating func register(_ frameReads: [Read], at time: TimeInterval) -> [Read] {
        frameCounter += 1
        let frame = frameCounter
        reads.removeAll { time - $0.time > Self.window }
        confirmed = confirmed.filter { time - $0.value.lastSeen <= Self.confirmedTTL }

        var unique: [Read] = []
        for read in frameReads where !unique.contains(where: { $0.plate == read.plate }) {
            unique.append(read)
        }
        reads += unique.map { TimedRead(read: $0, frame: frame, time: time) }

        var emitted: [Read] = []
        for read in unique {
            if var entry = confirmed[read.plate] {
                entry.lastSeen = time
                entry.box = read.box
                if time - entry.lastEmitted >= Self.reemitInterval {
                    entry.lastEmitted = time
                    emitted.append(read)
                }
                confirmed[read.plate] = entry
                continue
            }
            guard let displaced = confirmation(of: read) else { continue }
            // The look-alikes this read outvoted were the misread: revoke them
            // so a stray read of one later can't re-emit it.
            displaced.forEach { confirmed[$0] = nil }
            confirmed[read.plate] = Confirmed(box: read.box, lastSeen: time, lastEmitted: time)
            emitted.append(read)
        }
        return emitted
    }

    /// nil when `read` can't be confirmed yet; otherwise the confirmed
    /// look-alikes it displaces (usually none).
    private func confirmation(of read: Read) -> [String]? {
        if requiredReads <= 1 { return [] }
        let count = reads.filter { $0.read.plate == read.plate }.count
        guard count >= requiredReads else { return nil }

        // Plates read in the same frame as this one (now or earlier in the
        // window) came from separate boxes, so they're other physical plates —
        // e.g. consecutive fleet registrations parked side by side — never
        // misreads of this one.
        let framesWithRead = Set(reads.filter { $0.read.plate == read.plate }.map(\.frame))
        let coRead = Set(reads.filter { framesWithRead.contains($0.frame) }.map(\.read.plate))

        // Look-alike reads of the same physical plate: close in spelling and in
        // position. This read must outvote every one of them.
        let rivalCounts = Dictionary(
            reads.filter { !coRead.contains($0.read.plate) && Self.isLookAlike($0.read, read) }
                .map { ($0.read.plate, 1) },
            uniquingKeysWith: +
        )
        guard count > rivalCounts.values.max() ?? 0 else { return nil }

        // A live confirmed look-alike at the same spot blocks it, unless this
        // read clearly outvotes it (the confirmation was the misread). The
        // floor keeps a couple of degraded reads of a receding car from
        // confirming a second plate.
        var displaced: [String] = []
        for (plate, entry) in confirmed
        where !coRead.contains(plate)
            && Self.isLookAlike(Read(plate: plate, box: entry.box), read) {
            let confirmedCount = reads.filter { $0.read.plate == plate }.count
            if count < max(confirmedCount, requiredReads) + Self.overrideMargin { return nil }
            displaced.append(plate)
        }
        return displaced
    }

    static func isLookAlike(_ a: Read, _ b: Read) -> Bool {
        isNearby(a.box, b.box) && editDistanceAtMostOne(a.plate, b.plate)
    }

    private static func isNearby(_ a: CGRect, _ b: CGRect) -> Bool {
        let dx = a.midX - b.midX
        let dy = a.midY - b.midY
        let width = max(a.width, b.width)
        return (dx * dx + dy * dy).squareRoot() < width * 1.5
    }

    /// Levenshtein distance ≤ 1: one substitution, insertion or deletion.
    static func editDistanceAtMostOne(_ a: String, _ b: String) -> Bool {
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > 1 { return false }
        if x.count == y.count {
            return zip(x, y).filter { $0 != $1 }.count <= 1
        }
        let (short, long) = x.count < y.count ? (x, y) : (y, x)
        var i = 0, j = 0, skipped = false
        while i < short.count && j < long.count {
            if short[i] == long[j] {
                i += 1; j += 1
            } else {
                if skipped { return false }
                skipped = true
                j += 1
            }
        }
        return true
    }
}
