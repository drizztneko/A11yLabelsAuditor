import Foundation

public struct Rect: Codable, Hashable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    /// Without the outer sixth on each side, where rounded corners show what is behind the element.
    public var center: Rect {
        Rect(x: x + width / 6, y: y + height / 6, width: width * 2 / 3, height: height * 2 / 3)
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
    /// Contrast measured on the screenshot, for contrast findings.
    public var measuredContrast: Double?
    /// Set for text size results without a location before iOS 26, where Apple's audit gives them for lists that are fine.
    public var isFromOldSystem: Bool?

    public init(check: Check, summary: String, detail: String, element: String? = nil,
                identifier: String? = nil, frame: Rect? = nil, measuredContrast: Double? = nil, isFromOldSystem: Bool? = nil) {
        self.check = check; self.summary = summary; self.detail = detail
        self.element = element; self.identifier = identifier; self.frame = frame
        self.measuredContrast = measuredContrast
        self.isFromOldSystem = isFromOldSystem
    }

    /// Why Apple's result may be wrong or cannot be acted on. A person has to look: it never fails the test.
    public enum Doubt: String, CaseIterable, Sendable {
        /// The screenshot shows enough contrast.
        case enoughContrast
        /// The name is an amount, such as "-$238.05" or "0.00mi", which is clear when read aloud.
        case amount
        /// Text that Apple's audit saw somewhere on the screen, without saying where.
        case noLocation
        /// Emoji work as pictures: Apple's audit calls them cut off even when they are whole.
        case emoji
        /// Text size results without a location, before iOS 26.
        case oldSystem

        var explanation: String {
            switch self {
            case .enoughContrast:
                "Apple’s audit reports low contrast, but the screenshot shows at least 4.5:1. "
                    + "Text in two colors, several texts in one element or a gradient can hide a real problem."
            case .amount:
                "Apple’s audit says that the name is not readable, but it is an amount. "
                    + "Check that it is clear what the amount is when VoiceOver reads it."
            case .noLocation:
                "Apple’s audit sees text that VoiceOver may miss, without saying where. It is common on maps. "
                    + "Go through the screen with VoiceOver and check that it reads all the text that matters."
            case .emoji:
                "Apple’s audit reports emoji that are cut off, but it often does so when they are whole. "
                    + "Check them on the screenshot, above all several in a row: the last ones may be missing."
            case .oldSystem:
                "Before iOS 26, Apple’s audit reports text that is cut off or does not follow the text size in lists where it is fine, "
                    + "without saying where. Look at the large text screenshots, or run the audit on iOS 26 or later."
            }
        }
    }

    public var doubt: Doubt? {
        switch check {
        case .contrast where (measuredContrast ?? 0) >= 4.5: .enoughContrast
        // Apple's wording. If it ever changes, these count as clear failures, which is the safe side.
        case .elementDescription where summary.localizedCaseInsensitiveContains("not human-readable") && isAmount: .amount
        case .elementDetection where element == nil && identifier == nil && frame == nil: .noLocation
        case .textClipped where isEmoji: .emoji
        // Later systems also give results without a location, but there they have been real.
        case .dynamicType, .textClipped:
            isFromOldSystem == true && element == nil && identifier == nil && frame == nil ? .oldSystem : nil
        default: nil
        }
    }

    public var isDoubtful: Bool { doubt != nil }

    /// Only well-known units: any other text after a number may be an internal code, such as "48213ab", and still fails.
    private static let units: Set<String> = [
        "%", "‰", "°", "°C", "°F", "mm", "cm", "m", "km", "in", "ft", "yd", "mi", "m/s", "km/h", "mph", "kn",
        "mg", "g", "kg", "oz", "lb", "ml", "mL", "cl", "l", "L", "ms", "s", "sec", "min", "h", "hr",
        "m²", "km²", "m³", "kW", "kWh", "Wh", "Hz", "kHz", "MHz", "GHz", "kJ", "cal", "kcal",
        "KB", "kB", "MB", "GB", "TB", "bpm", "dB", "hPa", "мм", "см", "м", "км", "км/ч", "г", "кг", "م", "كم", "كغ",
    ]

    /// A number with a currency symbol or a known unit. A bare number is not enough: it may be an internal code.
    private var isAmount: Bool {
        guard let element else { return false }
        let number = /[-+−]?\p{Nd}+(?:[.,٫٬'’\u{00A0}\u{202F}]\p{Nd}+)*/
        let text = element.trimmingCharacters(in: .whitespaces)
        guard let match = text.firstMatch(of: number) else { return false }
        let before = text[..<match.range.lowerBound].trimmingCharacters(in: .whitespaces)
        let after = text[match.range.upperBound...].trimmingCharacters(in: .whitespaces)
        let hasCurrency = before.contains { $0.isCurrencySymbol } || after.contains { $0.isCurrencySymbol }
        return before.allSatisfy { $0.isCurrencySymbol || "-+−".contains($0) }
            && (hasCurrency ? after.allSatisfy(\.isCurrencySymbol) : Self.units.contains(after))
    }

    /// Apple reports contrast just below the threshold with its own wording. If that wording ever changes,
    /// these findings count as clear failures, which is the safe side.
    public var isNearMiss: Bool {
        check == .contrast && summary.localizedCaseInsensitiveContains("nearly passed")
    }

    /// Text contrast is meaningless for emoji, which bring their own colors.
    public var isEmojiContrast: Bool { check == .contrast && isEmoji }

    /// Whether the name is only emoji.
    private var isEmoji: Bool {
        guard let element else { return false }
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
    /// Contrast and cut-off text results left out because a floating bar covers the element.
    public var coveredByBar: Int?
    /// Screen size in points, used to place findings on the screenshot.
    public var width, height: Double

    public init(task: String, screen: String, configuration: Configuration, findings: [Finding],
                screenshotJPEG: Data? = nil, coveredByBar: Int? = nil, width: Double, height: Double) {
        self.coveredByBar = coveredByBar
        self.task = task; self.screen = screen; self.configuration = configuration
        self.findings = findings; self.screenshotJPEG = screenshotJPEG
        self.width = width; self.height = height
    }
}

/// One finding on one screen, without exact repeats.
struct Occurrence {
    struct Place: Hashable {
        var task, screen: String
        var configuration: Configuration
        var check: Check
        var element, identifier: String?
    }

    var place: Place
    var frame: Rect?
    var isNearMiss: Bool
    var measuredContrast: Double?
    var doubt: Finding.Doubt?
}

/// One problem to fix, however many screens and configurations it was seen in.
public struct Issue: Sendable {
    public var task: String
    public var check: Check
    public var element: String?
    public var identifier: String?
    /// How many elements it covers: more than one if several on a screen cannot be told apart by name.
    public var count: Int
    /// Position of each of them, when known, on the screen where most were found.
    public var frames: [Rect]
    /// Screens where it was seen, in audit order.
    public var screens: [String]
    public var configurations: [Configuration]
    /// True only if it was never seen as a clear failure.
    public var isNearMiss: Bool
    /// The lowest contrast measured on the screenshots, for contrast issues.
    public var measuredContrast: Double?
    /// Why it is only to review. `nil` for issues.
    public var doubt: Finding.Doubt?
}

extension [Issue] {
    var elementCount: Int { reduce(0) { $0 + $1.count } }
    var failureCount: Int { filter { !$0.isNearMiss }.elementCount }
}

/// There is deliberately no "supported" case: automation can only find evidence against a label.
public enum Status: String, Codable, Sendable {
    case issuesFound
    /// Only doubtful results, which a person has to look at.
    case needsReview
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
    public var mode = Mode.all
    /// Signs that a screen may not be the one its name says. They do not fail the test.
    public var warnings: [String] = []

    /// What the test compared the issues with.
    public enum Mode: String, Codable, Sendable {
        case all, baseline, baselineMissing, baselineRecorded, reportOnly
    }

    public init(app: String, device: String, date: Date, claimed: Set<NutritionLabel>, screens: [ScreenResult] = []) {
        self.app = app; self.device = device; self.date = date
        self.claimed = claimed; self.screens = screens
    }

    /// Also reads reports written before `baseline` and `mode` existed.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        app = try values.decode(String.self, forKey: .app)
        device = try values.decode(String.self, forKey: .device)
        date = try values.decode(Date.self, forKey: .date)
        claimed = try values.decode(Set<NutritionLabel>.self, forKey: .claimed)
        screens = try values.decode([ScreenResult].self, forKey: .screens)
        baseline = try values.decodeIfPresent(Baseline.self, forKey: .baseline)
        mode = try values.decodeIfPresent(Mode.self, forKey: .mode) ?? .all
        warnings = try values.decodeIfPresent([String].self, forKey: .warnings) ?? []
    }

    /// Without doubtful results.
    public func findings(for label: NutritionLabel) -> [Finding] {
        screens.flatMap(\.findings).filter { $0.check.labels.contains(label) && !$0.isDoubtful }
    }

    var occurrences: [Occurrence] { occurrences { !$0.isDoubtful } }

    private func occurrences(where isIncluded: (Finding) -> Bool) -> [Occurrence] {
        screens.flatMap { screen in
            var result: [Occurrence] = []
            for finding in screen.findings where isIncluded(finding) {
                let place = Occurrence.Place(task: screen.task, screen: screen.screen, configuration: screen.configuration,
                                             check: finding.check, element: finding.element, identifier: finding.identifier)
                // Apple's audit can report one element twice. Without a frame there is no way to know, so keep both.
                if let frame = finding.frame, let index = result.firstIndex(where: { $0.place == place && $0.frame == frame }) {
                    result[index].isNearMiss = result[index].isNearMiss && finding.isNearMiss
                } else {
                    result.append(Occurrence(place: place, frame: finding.frame, isNearMiss: finding.isNearMiss,
                                             measuredContrast: finding.measuredContrast, doubt: finding.doubt))
                }
            }
            return result
        }
    }

    /// Findings without repeats: the same problem seen in another configuration or scroll position counts once.
    public var issues: [Issue] { Report.issues(from: occurrences) }

    /// Results that may be wrong or cannot be acted on: see `Finding.Doubt`. They are not in `issues`.
    public var doubtful: [Issue] { Report.issues(from: doubtfulOccurrences) }

    var doubtfulOccurrences: [Occurrence] { occurrences(where: \.isDoubtful) }

    /// Such as "Home (Light): 3", for every screen with results left out because of a floating bar.
    var coveredByBar: [String] {
        screens.compactMap { screen in
            guard let count = screen.coveredByBar, count > 0 else { return nil }
            return "\(screen.screen) (\(screen.configuration.title)): \(count)"
        }
    }

    static func issues(from occurrences: [Occurrence]) -> [Issue] {
        var order: [[String?]] = []
        var groups: [[String?]: [Occurrence]] = [:]
        for occurrence in occurrences {
            let place = occurrence.place
            // Without a name, the screen is the only thing that tells two problems apart.
            let isUnnamed = place.element == nil && place.identifier == nil
            let key = [place.task, place.check.rawValue, place.element, place.identifier, isUnnamed ? place.screen : nil, occurrence.doubt?.rawValue]
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(occurrence)
        }
        return order.compactMap { groups[$0] }.map { group in
            let first = group[0].place
            // Several elements on a screen can share a name or have none: describe the place with the most.
            var perPlace: [Occurrence.Place: [Occurrence]] = [:]
            for occurrence in group { perPlace[occurrence.place, default: []].append(occurrence) }
            let count = perPlace.values.map(\.count).max() ?? 0
            let fullest = group.first { perPlace[$0.place]?.count == count }.flatMap { perPlace[$0.place] } ?? group
            var screens: [String] = [], configurations: [Configuration] = []
            for place in group.map(\.place) {
                if !screens.contains(place.screen) { screens.append(place.screen) }
                if !configurations.contains(place.configuration) { configurations.append(place.configuration) }
            }
            return Issue(task: first.task, check: first.check, element: first.element, identifier: first.identifier,
                         count: count, frames: fullest.compactMap(\.frame),
                         screens: screens, configurations: configurations, isNearMiss: group.allSatisfy(\.isNearMiss),
                         measuredContrast: group.compactMap(\.measuredContrast).min(), doubt: group[0].doubt)
        }
    }

    /// Screens that were not audited in every configuration.
    public var incompleteScreens: [String] {
        var seen = Set<[String]>()
        return screens.filter { seen.insert([$0.task, $0.screen]).inserted }.filter { screen in
            let audited = screens.filter { $0.task == screen.task && $0.screen == screen.screen }.map(\.configuration)
            return Set(audited).count < Configuration.allCases.count
        }.map(\.screen)
    }

    /// Grouped by check: most clear failures first, and within each check, clear failures and widespread issues first.
    static func ranked(_ issues: [Issue]) -> [(check: Check, issues: [Issue])] {
        Dictionary(grouping: issues, by: \.check).map { check, found in
            (check, found.enumerated().sorted { a, b in
                (a.element.isNearMiss ? 1 : 0, -a.element.screens.count, a.offset)
                    < (b.element.isNearMiss ? 1 : 0, -b.element.screens.count, b.offset)
            }.map(\.element))
        }.sorted { a, b in
            (b.1.failureCount, b.1.elementCount, a.0.rawValue) < (a.1.failureCount, a.1.elementCount, b.0.rawValue)
        }
    }

    public func issues(for label: NutritionLabel) -> [Issue] {
        issues.filter { $0.check.labels.contains(label) }
    }

    public func status(for label: NutritionLabel) -> Status {
        if label.checks.isEmpty { return .manualReviewOnly }
        if !findings(for: label).isEmpty { return .issuesFound }
        if doubtful.contains(where: { $0.check.labels.contains(label) }) { return .needsReview }
        // Clean only if, on every audited screen, every configuration relevant to this label ran.
        let relevant = Set(Configuration.allCases.filter { !$0.checks.isDisjoint(with: label.checks) })
        let audited = Dictionary(grouping: screens) { [$0.task, $0.screen] }
        let complete = !audited.isEmpty && audited.values.allSatisfy {
            relevant.isSubset(of: Set($0.map(\.configuration)))
        }
        return complete ? .noIssuesDetected : .notChecked
    }

    /// Shown at the top of the reports, because the test can pass despite it and one of these texts can be a serious problem.
    var voiceOverWarning: String? {
        let found = doubtful.filter { $0.doubt == .noLocation }
        guard !found.isEmpty else { return nil }
        var screens: [String] = []
        for screen in found.flatMap(\.screens) where !screens.contains(screen) { screens.append(screen) }
        let count = found.elementCount
        return "Apple’s audit found \(count) \(count == 1 ? "text" : "texts") that VoiceOver may not read, but it does not say which or where. "
            + "That is the only reason why this does not fail the test: there is nothing to point at. It can still be a serious problem. "
            + "Before declaring VoiceOver or Voice Control, turn VoiceOver on, go through these screens and check that it reads all the text: "
            + screens.joined(separator: " · ") + "."
    }

    /// Whether some results that count for this label were left out because of a floating bar.
    func hasCoveredResults(for label: NutritionLabel) -> Bool {
        let checks = label.checks.intersection([.contrast, .textClipped])
        return screens.contains { ($0.coveredByBar ?? 0) > 0 && !$0.configuration.checks.isDisjoint(with: checks) }
    }

    /// Claimed labels that the audit contradicts.
    public var contradictedClaims: [NutritionLabel] {
        NutritionLabel.allCases.filter { claimed.contains($0) && status(for: $0) == .issuesFound }
    }
}
