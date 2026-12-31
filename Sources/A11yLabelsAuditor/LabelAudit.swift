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
    private let floatingBar: [XCUIElement]
    private var darkModeVerified = false
    private var looks: [Look] = []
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
    ///   - floatingBar: The buttons of your own bars that float over the content. The system tab bar needs nothing.
    ///     Contrast and cut-off text behind them are left out, and the report says how many: scroll and check again.
    ///   - ignore: Return `true` to drop a known false positive.
    public init(
        app: XCUIApplication = XCUIApplication(),
        name: String,
        claiming: Set<NutritionLabel> = [],
        configurations: [Configuration] = Configuration.allCases,
        floatingBar: [XCUIElement] = [],
        ignore: @escaping (Finding) -> Bool = { _ in false }
    ) {
        self.app = app
        self.configurations = configurations
        self.floatingBar = floatingBar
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
        var baselineError: LabelAuditError?
        report.baseline = nil
        report.mode = enforcing == .none ? .reportOnly : .all
        if case .new(let baseline) = enforcing {
            let url = URL(filePath: "\(file)").deletingLastPathComponent().appending(path: baseline)
            do {
                let isRecording = environment["A11Y_LABELS_RECORD"] == "1"
                if isRecording {
                    // Read it first: it may have entries marked by hand, which must not be lost.
                    let previous = try readBaseline(at: url)
                    try encoder.encode(Baseline(recording: report, keeping: previous)).write(to: url)
                }
                guard let known = try readBaseline(at: url) else {
                    throw LabelAuditError.baselineNotFound(url.path(percentEncoded: false))
                }
                report.baseline = known
                report.mode = isRecording ? .baselineRecorded : .baseline
            } catch let error as LabelAuditError {
                baselineError = error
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
        // Only now, so that the reports are there to review.
        if let baselineError { throw baselineError }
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

    /// `nil` if there is no file.
    private func readBaseline(at url: URL) throws -> Baseline? {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
        do {
            return try JSONDecoder().decode(Baseline.self, from: Data(contentsOf: url))
        } catch {
            throw LabelAuditError.baselineUnreadable(url.path(percentEncoded: false), reason: "\(error)")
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
    /// - Returns: How many results were left out because of a bar.
    private func removeMisleading(_ findings: inout [Finding]) -> Int {
        findings.removeAll(where: \.isEmojiContrast)
        var areas: [Rect] = []
        var names: Set<String> = []
        // A bar covered by a sheet still exists, but nothing on the sheet is seen through it.
        let tabBar = app.tabBars.firstMatch
        if tabBar.exists {
            let tabs = tabBar.buttons.allElementsBoundByIndex
            if tabs.contains(where: \.isHittable) {
                areas.append(Rect(tabBar.frame))
                names.formUnion(tabs.map(\.label))
            }
        }
        let own = floatingBar.filter { $0.exists && $0.isHittable }
        if !own.isEmpty {
            areas += Rect.floatingBars(buttons: own.map { Rect($0.frame) }, screen: Rect(app.frame))
            names.formUnion(own.map(\.label))
        }
        let total = findings.count
        findings.removeAll { finding in
            guard finding.check == .contrast || finding.check == .textClipped, let frame = finding.frame else { return false }
            return areas.contains(where: frame.intersects) && !names.contains(finding.element ?? "")
        }
        return total - findings.count
    }

    /// What a screen looked like, to notice when a step did not get where its name says.
    fileprivate struct Look {
        let key: [String]
        let screen: String
        let configuration: Configuration
        /// Title and buttons of the navigation bar. The title alone can belong to a covered screen.
        let bar: [String]
        let pixels: [UInt8]
    }

    private func warnAboutWrongScreens(_ look: Look) {
        for other in looks {
            let text: String
            if other.configuration == look.configuration, other.key != look.key, look.isSame(as: other) {
                text = "\"\(other.screen)\" and \"\(look.screen)\" look the same in \(look.configuration.title)."
            } else if other.key == look.key, other.bar != look.bar {
                text = "\"\(look.screen)\" has a different navigation bar in \(other.configuration.title) (\(other.bar.joined(separator: ", "))) "
                    + "and in \(look.configuration.title) (\(look.bar.joined(separator: ", ")))."
            } else {
                continue
            }
            if !report.warnings.contains(text) { report.warnings.append(text) }
        }
        looks.append(look)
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
        } catch {
            // Apple's audit cannot reach an app behind a system alert, and its error does not say so.
            let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if alert.exists { throw LabelAuditError.coveredBySystemAlert(screen: screen, alert: alert.label) }
            let cause = error as NSError
            if cause.domain == "com.apple.xcode.xctest.accessibilityAudit", cause.code == -56 {
                throw LabelAuditError.auditTimedOut(screen: screen)
            }
            throw error
        }
        let coveredByBar = removeMisleading(&findings)
        if findings.contains(where: { $0.check == .contrast }) {
            let after = XCUIScreen.main.screenshot().image
            for index in findings.indices where findings[index].check == .contrast {
                // If it moved during the audit, what is there now may be something else.
                guard let area = findings[index].frame?.center, let pixels = image.pixels(in: area),
                      let pixelsAfter = after.pixels(in: area), pixels.isSame(as: pixelsAfter) else { continue }
                findings[index].measuredContrast = pixels.contrast
            }
        }
        let bar = app.navigationBars.firstMatch
        warnAboutWrongScreens(Look(
            key: [task, screen], screen: screen, configuration: configuration,
            // Without numbers, so that a counter does not look like another screen.
            bar: bar.exists ? ([bar.identifier] + bar.buttons.allElementsBoundByIndex.map(\.label)).map { $0.filter { !$0.isNumber } } : ["none"],
            pixels: image.grayPixels(side: 256) ?? []))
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
            screenshotJPEG: image.reportJPEG, coveredByBar: coveredByBar, width: image.size.width, height: image.size.height))
    }
}

private extension LabelAudit.Look {
    /// Ignores the top, where the clock changes.
    func isSame(as other: Self) -> Bool {
        guard !pixels.isEmpty, pixels.count == other.pixels.count else { return false }
        let start = pixels.count / 12
        let different = zip(pixels[start...], other.pixels[start...]).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 12 ? 1 : 0) }
        return Double(different) / Double(pixels.count) < 0.002
    }
}

public enum LabelAuditError: Error, CustomStringConvertible {
    case darkModeNotApplied
    case baselineNotFound(String)
    case baselineUnreadable(String, reason: String)
    case duplicateName(String)
    case auditTimedOut(screen: String)
    case coveredBySystemAlert(screen: String, alert: String)

    public var description: String {
        switch self {
        case .darkModeNotApplied:
            "The device did not switch to dark mode, so the dark results would be meaningless. "
                + "Prepare the simulator before testing: Scripts/prepare-simulator.sh <device id>"
        case .auditTimedOut(let screen):
            "Apple's audit did not finish on \"\(screen)\" after three attempts, so it has no result. "
                + "The device is probably too busy: run the test again with fewer things running at once. "
                + "If it always happens on this screen, the screen may be too complex or never stop changing."
        case .coveredBySystemAlert(let screen, let alert):
            "A system alert covers the app on \"\(screen)\", so it could not be audited: \"\(alert)\". "
                + "It stays on screen for the next tests too. Give the permission before the test with "
                + "xcrun simctl privacy <device id> grant <service> <bundle id>, or answer the alert in the test before calling check."
        case .duplicateName(let name):
            "Another audit already uses the name \"\(name)\" or one that gives the same file name. Give each audit its own."
        case .baselineUnreadable(let path, let reason):
            "The baseline at \(path) cannot be read, so it was neither used nor replaced. "
                + "Fix it, or delete it to record it from scratch. \(reason)"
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
        if check == .dynamicType || check == .textClipped, element == nil, frame == nil {
            // 19, because tests built with an older SDK can see iOS 26 as 19. There is no real iOS 19.
            if #unavailable(iOS 19) { isFromOldSystem = true }
        }
    }
}

private extension UIImage {
    /// Average gray level, from 0 (black) to 1 (white).
    var meanBrightness: Double? {
        grayPixels(side: 64).map { Double($0.reduce(0) { $0 + Int($1) }) / Double($0.count * 255) }
    }

    /// The image squeezed into a square of gray levels.
    func grayPixels(side: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: side * side)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let cgImage, let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? pixels : nil
    }

    /// The part of a screenshot inside `rect`, in points, at full resolution.
    func pixels(in rect: Rect) -> PixelArea? {
        let area = CGRect(x: rect.x * scale, y: rect.y * scale, width: rect.width * scale, height: rect.height * scale).integral
        guard imageOrientation == .up, let part = cgImage?.cropping(to: area),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 0, count: part.width * part.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: part.width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
            return true
        }
        return drawn ? PixelArea(rgba: bytes) : nil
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
