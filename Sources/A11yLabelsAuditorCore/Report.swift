import Foundation

public struct Rect: Codable, Hashable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public func intersects(_ other: Rect) -> Bool {
        x < other.x + other.width && other.x < x + width && y < other.y + other.height && other.y < y + height
    }
}

public struct Finding: Codable, Hashable, Sendable {
    public var check: Check
    public var summary: String
    public var detail: String
    /// Label or identifier of the affected element, when XCTest can resolve it.
    public var element: String?
    /// Accessibility identifier, the most reliable way to find the element in code.
    public var identifier: String?
    /// Element frame in screen points.
    public var frame: Rect?

    public init(check: Check, summary: String, detail: String, element: String? = nil,
                identifier: String? = nil, frame: Rect? = nil) {
        self.check = check; self.summary = summary; self.detail = detail
        self.element = element; self.identifier = identifier; self.frame = frame
    }

    /// Apple reports contrast just below the threshold with its own wording. If that wording ever changes,
    /// these findings count as clear failures, which is the safe side.
    public var isNearMiss: Bool {
        check == .contrast && summary.localizedCaseInsensitiveContains("nearly passed")
    }

    /// Text contrast is meaningless for emoji, which bring their own colors.
    public var isEmojiContrast: Bool {
        guard check == .contrast, let element else { return false }
        let visible = element.filter { !$0.isWhitespace }
        return !visible.isEmpty && visible.allSatisfy { character in
            character.unicodeScalars.contains {
                $0.properties.isEmojiPresentation || $0.value == 0xFE0F // Emoji variation selector.
            }
        }
    }
}

/// How the device was set up when a screen was audited.
public enum Configuration: String, CaseIterable, Codable, Sendable {
    case standard
    case dark
    case largeText

    public var title: String {
        switch self {
        case .standard: "Light"
        case .dark: "Dark"
        case .largeText: "Large text (AX3)"
        }
    }

    /// Each check runs only where its result is meaningful, which also keeps the test fast.
    public var checks: Set<Check> {
        switch self {
        case .standard: [.contrast, .elementDetection, .hitRegion, .elementDescription, .trait]
        case .dark: [.contrast, .brightInDarkMode]
        case .largeText: [.dynamicType, .textClipped]
        }
    }
}

public struct ScreenResult: Codable, Sendable {
    public var task: String
    public var screen: String
    public var configuration: Configuration
    public var findings: [Finding]
    public var screenshotJPEG: Data?
    /// Screen size in points, used to place findings on the screenshot.
    public var width, height: Double

    public init(task: String, screen: String, configuration: Configuration, findings: [Finding],
                screenshotJPEG: Data? = nil, width: Double, height: Double) {
        self.task = task; self.screen = screen; self.configuration = configuration
        self.findings = findings; self.screenshotJPEG = screenshotJPEG
        self.width = width; self.height = height
    }
}

/// One problem to fix, however many screens and configurations it was seen in.
public struct Issue: Hashable, Sendable {
    public var task: String
    public var check: Check
    public var element: String?
    public var identifier: String?
    /// Screens where it was seen, in audit order.
    public var screens: [String]
    public var configurations: [Configuration]
    /// True only if it was never seen as a clear failure.
    public var isNearMiss: Bool
}

/// There is deliberately no "supported" case: automation can only find evidence against a label.
public enum Status: String, Codable, Sendable {
    case issuesFound
    case noIssuesDetected
    case manualReviewOnly
    case notChecked
}

public struct Report: Codable, Sendable {
    public var app: String
    public var device: String
    public var date: Date
    /// Labels the team declares, or plans to declare, in App Store Connect.
    public var claimed: Set<NutritionLabel>
    public var screens: [ScreenResult]
    /// Issues accepted before this run, if the team keeps a baseline.
    public var baseline: Baseline?
    /// `false` if issues are only reported. A contradicted claim is a failure either way.
    public var isEnforced = true

    public init(app: String, device: String, date: Date, claimed: Set<NutritionLabel>, screens: [ScreenResult] = []) {
        self.app = app; self.device = device; self.date = date
        self.claimed = claimed; self.screens = screens
    }

    public func findings(for label: NutritionLabel) -> [Finding] {
        screens.flatMap(\.findings).filter { $0.check.labels.contains(label) }
    }

    /// Findings without repeats: the same problem seen in another configuration or scroll position counts once.
    public var issues: [Issue] {
        var order: [[String]] = []
        var issues: [[String]: Issue] = [:]
        for screen in screens {
            for finding in screen.findings {
                // Without an element, the screen is the only thing that tells two problems apart.
                let key = [screen.task, finding.check.rawValue, finding.element ?? "screen: \(screen.screen)"]
                if issues[key] == nil {
                    order.append(key)
                    issues[key] = Issue(task: screen.task, check: finding.check, element: finding.element,
                                        identifier: finding.identifier, screens: [], configurations: [],
                                        isNearMiss: true)
                }
                if !finding.isNearMiss { issues[key]?.isNearMiss = false }
                if issues[key]?.screens.contains(screen.screen) == false { issues[key]?.screens.append(screen.screen) }
                if issues[key]?.configurations.contains(screen.configuration) == false {
                    issues[key]?.configurations.append(screen.configuration)
                }
            }
        }
        return order.compactMap { issues[$0] }
    }

    /// Grouped by check: most clear failures first, and within each check, clear failures and widespread issues first.
    static func ranked(_ issues: [Issue]) -> [(check: Check, issues: [Issue])] {
        Dictionary(grouping: issues, by: \.check).map { check, found in
            (check, found.enumerated().sorted { a, b in
                (a.element.isNearMiss ? 1 : 0, -a.element.screens.count, a.offset)
                    < (b.element.isNearMiss ? 1 : 0, -b.element.screens.count, b.offset)
            }.map(\.element))
        }.sorted { a, b in
            let (failuresA, failuresB) = (a.1.count { !$0.isNearMiss }, b.1.count { !$0.isNearMiss })
            return (failuresB, b.1.count, a.0.rawValue) < (failuresA, a.1.count, b.0.rawValue)
        }
    }

    public func issues(for label: NutritionLabel) -> [Issue] {
        issues.filter { $0.check.labels.contains(label) }
    }

    public func status(for label: NutritionLabel) -> Status {
        if label.checks.isEmpty { return .manualReviewOnly }
        if !findings(for: label).isEmpty { return .issuesFound }
        // Clean only if, on every audited screen, every configuration relevant to this label ran.
        let relevant = Set(Configuration.allCases.filter { !$0.checks.isDisjoint(with: label.checks) })
        let audited = Dictionary(grouping: screens) { [$0.task, $0.screen] }
        let complete = !audited.isEmpty && audited.values.allSatisfy {
            relevant.isSubset(of: Set($0.map(\.configuration)))
        }
        return complete ? .noIssuesDetected : .notChecked
    }

    /// Claimed labels that the audit contradicts.
    public var contradictedClaims: [NutritionLabel] {
        NutritionLabel.allCases.filter { claimed.contains($0) && status(for: $0) == .issuesFound }
    }
}
