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
    public struct Entry: Codable, Hashable, Sendable {
        public var task: String
        public var check: Check
        /// Element name with every number replaced by `#`, so that counters and dates do not look like new issues.
        public var element: String?
        /// Only for issues without an element.
        public var screen: String?
        public var isNearMiss: Bool

        var key: [String] { [task, check.rawValue, element.map { "element: \($0)" } ?? "screen: \(screen ?? "")"] }
    }

    /// Where it was recorded. Results can change with the device, iOS version and language.
    public var device: String
    public var issues: [Entry]

    public init(device: String, issues: [Entry]) {
        self.device = device; self.issues = issues
    }

    /// Accepts everything the report found.
    public init(recording report: Report) {
        var entries: [[String]: Entry] = [:]
        for issue in report.issues {
            let entry = issue.baselineEntry
            entries[entry.key, default: entry].isNearMiss = entry.isNearMiss && entries[entry.key]?.isNearMiss != false
        }
        self.init(device: report.device, issues: entries.sorted { $0.key.lexicographicallyPrecedes($1.key) }.map(\.value))
    }
}

public struct BaselineComparison: Sendable {
    /// Not in the baseline, or a near miss there that is now a clear failure.
    public var new: [Issue]
    public var known: [Issue]
    /// In the baseline but no longer found. Remove them so that they cannot come back unnoticed.
    public var fixed: [Baseline.Entry]
}

extension Issue {
    var baselineEntry: Baseline.Entry {
        var name = ""
        for character in element ?? "" {
            if !character.isNumber { name.append(character) } else if name.last != "#" { name.append("#") }
        }
        return Baseline.Entry(task: task, check: check, element: element == nil ? nil : name,
                              screen: element == nil ? screens.first : nil, isNearMiss: isNearMiss)
    }
}

extension Report {
    /// `nil` when the audit has no baseline.
    public var comparison: BaselineComparison? {
        guard let baseline else { return nil }
        let accepted = Dictionary(baseline.issues.map { ($0.key, $0) }, uniquingKeysWith: { a, b in a.isNearMiss ? b : a })
        var result = BaselineComparison(new: [], known: [], fixed: [])
        for issue in issues {
            if let entry = accepted[issue.baselineEntry.key], !entry.isNearMiss || issue.isNearMiss {
                result.known.append(issue)
            } else {
                result.new.append(issue)
            }
        }
        let current = Set(issues.map(\.baselineEntry.key))
        result.fixed = baseline.issues.filter { !current.contains($0.key) }
        return result
    }

    /// Issues that make the test fail, apart from contradicted claims.
    public var blockingIssues: [Issue] {
        isEnforced ? comparison?.new ?? issues : []
    }

    public enum Outcome: String, Sendable {
        case failed, passed
        /// Issues were found, but the audit was told only to report them.
        case notEnforced
    }

    public var outcome: Outcome {
        if !contradictedClaims.isEmpty { return .failed }
        if !blockingIssues.isEmpty { return .failed }
        return isEnforced || issues.isEmpty ? .passed : .notEnforced
    }
}
