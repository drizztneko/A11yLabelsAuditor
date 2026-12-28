import Foundation

/// Which issues make the test fail. Contradicting a claimed label always does.
public enum Enforcement: Hashable, Sendable {
    /// Any issue, near misses included.
    case all
    /// Only issues missing from this file of known issues, which lives next to the test file. Use one file per audit.
    case new(baseline: String)
    /// Only report them.
    case none
}

/// Issues a team already knows about, stored in its repository so that only new ones fail the test.
public struct Baseline: Codable, Sendable {
    /// Where a known problem is accepted, and how many times. The same problem on another screen, in another
    /// configuration or on one more element is new.
    public struct Entry: Codable, Hashable, Sendable {
        public var task: String
        public var screen: String
        public var configuration: Configuration
        public var check: Check
        /// Element name with every number replaced by `#`, so that counters and dates do not look like new issues.
        public var element: String?
        public var identifier: String?
        public var failures: Int
        public var nearMisses: Int
        /// Doubtful results in the same place when it was recorded. They are not accepted issues: they only tell
        /// later whether one of the accepted issues has become doubtful.
        public var doubtful: Int?

        var total: Int { failures + nearMisses }
    }

    /// Where it was recorded. Results can change with the device, iOS version and language.
    public var device: String
    public var issues: [Entry]

    public init(device: String, issues: [Entry]) {
        self.device = device; self.issues = issues
    }

    /// Accepts everything the report found.
    public init(recording report: Report) {
        var entries: [Occurrence.Place: Entry] = [:]
        for occurrence in report.occurrences {
            let place = occurrence.place.withoutNumbers
            entries[place, default: Entry(place)].add(occurrence)
        }
        for occurrence in report.doubtfulOccurrences {
            let place = occurrence.place.withoutNumbers
            guard var entry = entries[place] else { continue }
            entry.doubtful = (entry.doubtful ?? 0) + 1
            entries[place] = entry
        }
        self.init(device: report.device, issues: entries.values.sorted { $0.sortKey.lexicographicallyPrecedes($1.sortKey) })
    }
}

private extension Baseline.Entry {
    init(_ place: Occurrence.Place) {
        self.init(task: place.task, screen: place.screen, configuration: place.configuration, check: place.check,
                  element: place.element, identifier: place.identifier, failures: 0, nearMisses: 0)
    }

    var place: Occurrence.Place {
        Occurrence.Place(task: task, screen: screen, configuration: configuration, check: check,
                         element: element, identifier: identifier)
    }

    var sortKey: [String] {
        [task, screen, configuration.rawValue, check.rawValue, element ?? "", identifier ?? ""]
    }

    mutating func add(_ occurrence: Occurrence) {
        if occurrence.isNearMiss { nearMisses += 1 } else { failures += 1 }
    }
}

public struct BaselineComparison: Sendable {
    /// More than the baseline accepts in the same place, or a near miss there that is now a clear failure.
    public var new: [Issue]
    public var known: [Issue]
    /// In the baseline but found fewer times or not at all. Update them so that they cannot come back unnoticed.
    public var fixed: [Baseline.Entry]
    /// The baseline accepts results that are now doubtful: record it again.
    public var needsRecording: Bool
}

extension Occurrence.Place {
    var withoutNumbers: Self {
        // Separators inside a number belong to it: "999" and "1,000" are the same counter.
        func clean(_ text: String?) -> String? {
            text?.replacing(/[\p{Nd}]+(?:[.,'’\u{00A0}\u{202F}][\p{Nd}]+)*/, with: "#")
        }
        var copy = self
        copy.element = clean(element)
        copy.identifier = clean(identifier)
        return copy
    }
}

extension Report {
    /// `nil` when the audit has no baseline.
    public var comparison: BaselineComparison? {
        guard let baseline else { return nil }
        func counts(_ entries: [Baseline.Entry]) -> [Occurrence.Place: (failures: Int, total: Int)] {
            entries.reduce(into: [:]) { result, entry in
                let old = result[entry.place] ?? (0, 0)
                result[entry.place] = (old.failures + entry.failures, old.total + entry.total)
            }
        }
        var accepted = counts(baseline.issues)
        // What was accepted there and is now doubtful must not leave room for a real issue, nor look fixed.
        var recorded = baseline.issues.reduce(into: [Occurrence.Place: Int]()) { $0[$1.place, default: 0] += $1.doubtful ?? 0 }
        for occurrence in doubtfulOccurrences {
            let place = occurrence.place.withoutNumbers
            guard let old = accepted[place], old.total > 0 else { continue }
            if let count = recorded[place], count > 0 {
                recorded[place] = count - 1 // Already doubtful when it was recorded.
            } else {
                accepted[place] = (max(0, old.failures - (occurrence.isNearMiss ? 0 : 1)), old.total - 1)
            }
        }
        let before = accepted
        let current = counts(Baseline(recording: self).issues)
        let isNew = { (occurrence: Occurrence) in
            let place = occurrence.place.withoutNumbers
            guard let now = current[place], let known = before[place] else { return true }
            return now.failures > known.failures || now.total > known.total
        }
        return BaselineComparison(
            new: Report.issues(from: occurrences.filter(isNew)),
            known: Report.issues(from: occurrences.filter { !isNew($0) }),
            fixed: baseline.issues.filter { (current[$0.place]?.total ?? 0) < (before[$0.place]?.total ?? 0) },
            needsRecording: before.contains { $0.value.total < (counts(baseline.issues)[$0.key]?.total ?? 0) })
    }

    /// Issues that make the test fail, apart from contradicted claims.
    public var blockingIssues: [Issue] {
        switch mode {
        case .all, .baselineMissing: issues
        case .baseline: comparison?.new ?? issues
        case .baselineRecorded, .reportOnly: []
        }
    }

    public enum Outcome: String, Sendable {
        case failed, passed
        /// Issues were found, but the audit was told only to report them.
        case notEnforced
        /// This run accepted every issue it found, so there was nothing to compare with.
        case baselineRecorded
    }

    public var outcome: Outcome {
        if screens.isEmpty || mode == .baselineMissing || !contradictedClaims.isEmpty || !blockingIssues.isEmpty { return .failed }
        if mode == .baselineRecorded { return .baselineRecorded }
        return mode == .reportOnly && !issues.isEmpty ? .notEnforced : .passed
    }
}
