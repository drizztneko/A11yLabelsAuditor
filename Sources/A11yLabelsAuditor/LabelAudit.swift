#if os(iOS)
@_exported import A11yLabelsAuditorCore
import UIKit
import XCTest

/// Walks through an app's common tasks and audits each screen in light mode, dark mode and with large text.
@MainActor
public final class LabelAudit {
    public let app: XCUIApplication
    public private(set) var report: Report

    private let configurations: [Configuration]
    private let ignore: (Finding) -> Bool
    private var darkModeVerified = false
    /// Which audit wrote each file, to catch two audits that would overwrite each other.
    private static var writers: [String: Writer] = [:]

    private struct Writer {
        weak var audit: LabelAudit?
        weak var testCase: XCTestCase?
        let testName: String

        /// The same audit can finish again, and a test can be repeated.
        @MainActor
        func conflicts(with audit: LabelAudit, in testCase: XCTestCase) -> Bool {
            self.audit !== audit && (testName != testCase.name || self.testCase === testCase)
        }
    }

    /// - Parameters:
    ///   - claiming: Labels you declare in App Store Connect. `finish` fails the test if the audit contradicts one.
    ///   - ignore: Return `true` to drop a known false positive.
    public init(
        app: XCUIApplication = XCUIApplication(),
        name: String,
        claiming: Set<NutritionLabel> = [],
        configurations: [Configuration] = Configuration.allCases,
        ignore: @escaping (Finding) -> Bool = { _ in false }
    ) {
        self.app = app
        self.configurations = configurations
        self.ignore = ignore
        let device = UIDevice.current
        let model = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? device.model
        report = Report(app: name, device: "\(model), \(device.systemName) \(device.systemVersion)",
                        date: .now, claimed: claiming)
    }

    /// Runs `steps` once per configuration, relaunching the app each time.
    /// Steps must therefore work from a fresh launch.
    public func task(_ name: String, steps: (Step) throws -> Void) throws {
        let originalAppearance = XCUIDevice.shared.appearance
        let baseArguments = app.launchArguments
        defer {
            XCUIDevice.shared.appearance = originalAppearance
            app.launchArguments = baseArguments
        }
        for configuration in configurations {
            if configuration == .dark {
                try enterDarkMode()
            } else {
                XCUIDevice.shared.appearance = .light
            }
            // AX3 is the first Dynamic Type size above the 200% that Apple asks for.
            app.launchArguments = baseArguments + (configuration == .largeText
                ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] : [])
            app.launch()
            try steps(Step(audit: self, task: name, configuration: configuration))
        }
    }

    /// New simulators can accept the appearance change without applying it, which would blame
    /// the app for staying bright. The Settings app follows the system, so use it as an independent witness.
    private func enterDarkMode() throws {
        XCUIDevice.shared.appearance = .dark
        guard !darkModeVerified else { return }
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        defer { settings.terminate() }
        for _ in 0..<5 {
            if let brightness = XCUIScreen.main.screenshot().image.meanBrightness, brightness < 0.5 {
                darkModeVerified = true
                return
            }
            Thread.sleep(forTimeInterval: 1)
        }
        throw LabelAuditError.darkModeNotApplied
    }

    /// Attaches the reports to the test (HTML for people, Markdown for coding agents, JSON for tools) and fails it
    /// if it finds issues that `enforcing` does not allow or that contradict a claimed label.
    ///
    /// Set `A11Y_LABELS_OUTPUT` in the test runner to also write the reports to a folder, and
    /// `A11Y_LABELS_RECORD=1` to accept the current issues as the baseline. Both need a simulator.
    /// - Parameter enforcing: Which issues fail the test. All of them by default.
    public func finish(
        in testCase: XCTestCase, enforcing: Enforcement = .all, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let environment = ProcessInfo.processInfo.environment
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        var missingBaseline: String?
        report.baseline = nil
        report.mode = enforcing == .none ? .reportOnly : .all
        if case .new(let baseline) = enforcing {
            let url = URL(filePath: "\(file)").deletingLastPathComponent().appending(path: baseline)
            if environment["A11Y_LABELS_RECORD"] == "1" {
                try encoder.encode(Baseline(recording: report)).write(to: url)
                report.mode = .baselineRecorded
            } else {
                report.mode = .baseline
            }
            if let data = try? Data(contentsOf: url) {
                report.baseline = try JSONDecoder().decode(Baseline.self, from: data)
            } else {
                missingBaseline = url.path(percentEncoded: false)
                report.mode = .baselineMissing
            }
        }
        let files = [
            ("a11y-labels.md", "net.daringfireball.markdown", Data(report.markdown().utf8)),
            ("a11y-labels.html", "public.html", Data(report.html().utf8)),
            ("a11y-labels.json", "public.json", try encoder.encode(report)),
        ]
        if let writer = Self.writers[report.fileName], writer.conflicts(with: self, in: testCase) {
            throw LabelAuditError.duplicateName(report.app)
        }
        Self.writers[report.fileName] = Writer(audit: self, testCase: testCase, testName: testCase.name)
        let output = environment["A11Y_LABELS_OUTPUT"].map { URL(filePath: $0) }
        for (name, type, data) in files {
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: type)
            attachment.name = name
            attachment.lifetime = .keepAlways
            testCase.add(attachment)
            if let output {
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                // Named after the audit, so that several audits can share the folder.
                try data.write(to: output.appending(path: "\(report.fileName).\(URL(filePath: name).pathExtension)"))
            }
        }
        // Only now, so that the reports are there to review before recording it.
        if let missingBaseline { throw LabelAuditError.baselineNotFound(missingBaseline) }
        if report.screens.isEmpty {
            XCTFail("No screen was audited. Call check in every task.", file: file, line: line)
        }
        for label in report.contradictedClaims {
            let summaries = Set(report.findings(for: label).map(\.summary)).sorted().joined(separator: "; ")
            XCTFail("\(label.title) is claimed, but the audit found issues: \(summaries)", file: file, line: line)
        }
        let blocking = report.blockingIssues
        if !blocking.isEmpty {
            let count = blocking.reduce(0) { $0 + $1.count }
            let list = blocking.prefix(5).map { "\($0.check.title): \($0.element ?? "\($0.count) on \($0.screens[0])")" }.joined(separator: "; ")
            XCTFail("\(count) \(report.baseline == nil ? "" : "new ")accessibility \(count == 1 ? "issue" : "issues")\(report.baseline == nil ? "" : " since the baseline"): \(list)\(blocking.count > 5 ? "…" : ".") "
                + "See a11y-labels.md in the test attachments.", file: file, line: line)
        }
    }

    @MainActor
    public struct Step {
        public var app: XCUIApplication { audit.app }
        public let configuration: Configuration
        fileprivate let audit: LabelAudit
        fileprivate let task: String

        fileprivate init(audit: LabelAudit, task: String, configuration: Configuration) {
            self.audit = audit; self.task = task; self.configuration = configuration
        }

        /// Audits what is on screen right now.
        public func check(_ screen: String) throws {
            try audit.check(screen: screen, task: task, configuration: configuration)
        }
    }

    /// Drops results that say nothing about the app: contrast of emoji, and content seen through the floating
    /// tab bar, which is measured blended with it. Scroll and check again to audit that content.
    private func removeMisleading(_ findings: inout [Finding]) {
        findings.removeAll(where: \.isEmojiContrast)
        let tabBar = app.tabBars.firstMatch
        guard tabBar.exists else { return }
        let bar = Rect(tabBar.frame)
        let tabs = Set(tabBar.buttons.allElementsBoundByIndex.map(\.label))
        findings.removeAll { finding in
            guard finding.check == .contrast || finding.check == .textClipped, let frame = finding.frame else { return false }
            return frame.intersects(bar) && !tabs.contains(finding.element ?? "")
        }
    }

    private func check(screen: String, task: String, configuration: Configuration) throws {
        var image = UIImage()
        var findings: [Finding] = []
        let types = XCUIAccessibilityAuditType(configuration.checks.compactMap(\.auditType))
        func runAudit() throws {
            findings = []
            image = XCUIScreen.main.screenshot().image // Taken again on a retry, to match the findings.
            try app.performAccessibilityAudit(for: types) { issue in
                if let finding = Finding(issue) { findings.append(finding) }
                return true // Recorded in the report instead of failing the test here.
            }
        }
        do {
            // Audits can time out on a busy machine, such as a shared CI runner. Give it time to recover.
            try retrying(waits: [2, 10], runAudit)
        } catch let error as NSError where error.domain == "com.apple.xcode.xctest.accessibilityAudit" && error.code == -56 {
            throw LabelAuditError.auditTimedOut(screen: screen)
        }
        removeMisleading(&findings)
        if configuration.checks.contains(.brightInDarkMode), let brightness = image.meanBrightness, brightness > 0.5 {
            findings.append(Finding(
                check: .brightInDarkMode,
                summary: "Screen stays bright in dark mode",
                detail: "Mean brightness is \(Int(brightness * 100))%."))
        }
        findings.removeAll(where: ignore)
        // The audit does not guarantee an order; sort so that reports can be compared.
        findings.sort { ($0.frame?.y ?? -1, $0.frame?.x ?? -1, $0.check.rawValue) < ($1.frame?.y ?? -1, $1.frame?.x ?? -1, $1.check.rawValue) }
        report.screens.append(ScreenResult(
            task: task, screen: screen, configuration: configuration, findings: findings,
            screenshotJPEG: image.reportJPEG, width: image.size.width, height: image.size.height))
    }
}

public enum LabelAuditError: Error, CustomStringConvertible {
    case darkModeNotApplied
    case baselineNotFound(String)
    case duplicateName(String)
    case auditTimedOut(screen: String)

    public var description: String {
        switch self {
        case .darkModeNotApplied:
            "The device did not switch to dark mode, so the dark results would be meaningless. "
                + "Prepare the simulator before testing: Scripts/prepare-simulator.sh <device id>"
        case .auditTimedOut(let screen):
            "Apple's audit did not finish on \"\(screen)\" after three attempts, so it has no result. "
                + "The device is probably too busy: run the test again with fewer things running at once. "
                + "If it always happens on this screen, the screen may be too complex or never stop changing."
        case .duplicateName(let name):
            "Another audit already uses the name \"\(name)\" or one that gives the same file name. Give each audit its own."
        case .baselineNotFound(let path):
            "There is no baseline at \(path). Review the current issues, then record them on a simulator "
                + "by running the test once with TEST_RUNNER_A11Y_LABELS_RECORD=1."
        }
    }
}

private extension Rect {
    init(_ rect: CGRect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }
}

private extension Check {
    var auditType: XCUIAccessibilityAuditType? {
        switch self {
        case .contrast: .contrast
        case .elementDetection: .elementDetection
        case .hitRegion: .hitRegion
        case .elementDescription: .sufficientElementDescription
        case .dynamicType: .dynamicType
        case .textClipped: .textClipped
        case .trait: .trait
        case .brightInDarkMode: nil
        }
    }
}

private extension Finding {
    @MainActor
    init?(_ issue: XCUIAccessibilityAuditIssue) {
        guard let check = Check.allCases.first(where: { $0.auditType == issue.auditType }) else { return nil }
        var name: String?
        var identifier: String?
        var rect: Rect?
        if let element = issue.element, element.exists {
            name = [element.label, element.identifier].first { $0.contains { !$0.isWhitespace } }
            identifier = element.identifier.isEmpty ? nil : element.identifier
            let frame = element.frame
            if !frame.isEmpty, !frame.isInfinite {
                rect = Rect(frame)
            }
        }
        self.init(check: check, summary: issue.compactDescription, detail: issue.detailedDescription,
                  element: name, identifier: identifier, frame: rect)
    }
}

private extension UIImage {
    /// Average gray level, from 0 (black) to 1 (white).
    var meanBrightness: Double? {
        let side = 64
        var pixels = [UInt8](repeating: 0, count: side * side)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let cgImage, let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? Double(pixels.reduce(0) { $0 + Int($1) }) / Double(pixels.count * 255) : nil
    }

    /// One pixel per point keeps the self-contained report small.
    var reportJPEG: Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format)
            .jpegData(withCompressionQuality: 0.8) { _ in draw(in: CGRect(origin: .zero, size: size)) }
    }
}
#endif
