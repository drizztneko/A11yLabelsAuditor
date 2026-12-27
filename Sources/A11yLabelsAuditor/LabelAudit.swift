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

    /// Attaches the HTML and JSON reports to the test and fails it if a claimed label has issues.
    /// Set `A11Y_LABELS_OUTPUT` in the test runner to also write them to a folder (simulator only).
    public func finish(in testCase: XCTestCase, file: StaticString = #filePath, line: UInt = #line) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let files = [
            ("a11y-labels.html", "public.html", Data(report.html().utf8)),
            ("a11y-labels.json", "public.json", try encoder.encode(report)),
        ]
        let output = ProcessInfo.processInfo.environment["A11Y_LABELS_OUTPUT"].map { URL(filePath: $0) }
        for (name, type, data) in files {
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: type)
            attachment.name = name
            attachment.lifetime = .keepAlways
            testCase.add(attachment)
            if let output {
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                try data.write(to: output.appending(path: name))
            }
        }
        for label in report.contradictedClaims {
            let summaries = Set(report.findings(for: label).map(\.summary)).sorted().joined(separator: "; ")
            XCTFail("\(label.title) is claimed, but the audit found issues: \(summaries)", file: file, line: line)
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
        let image = XCUIScreen.main.screenshot().image
        var findings: [Finding] = []
        let types = XCUIAccessibilityAuditType(configuration.checks.compactMap(\.auditType))
        func runAudit() throws {
            findings = []
            try app.performAccessibilityAudit(for: types) { issue in
                if let finding = Finding(issue) { findings.append(finding) }
                return true // Recorded in the report instead of failing the test here.
            }
        }
        do { try runAudit() } catch { try runAudit() } // Audits can time out on a busy machine.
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

    public var description: String {
        "The device did not switch to dark mode, so the dark results would be meaningless. "
            + "Prepare the simulator before testing: Scripts/prepare-simulator.sh <device id>"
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
        var rect: Rect?
        if let element = issue.element, element.exists {
            name = [element.label, element.identifier].first { !$0.isEmpty }
            let frame = element.frame
            if !frame.isEmpty, !frame.isInfinite {
                rect = Rect(frame)
            }
        }
        self.init(check: check, summary: issue.compactDescription, detail: issue.detailedDescription,
                  element: name, frame: rect)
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
