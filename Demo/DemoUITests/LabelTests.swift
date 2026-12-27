import A11yLabelsAuditor
import XCTest

final class LabelTests: XCTestCase {
    @MainActor
    private func audit(variant: String, claiming: Set<NutritionLabel>) throws -> LabelAudit {
        let app = XCUIApplication()
        app.launchArguments = ["-variant", variant]
        let audit = LabelAudit(app: app, name: "Demo (\(variant))", claiming: claiming)
        try audit.task("Add a habit") { step in
            XCTAssertTrue(step.app.staticTexts["Habits"].firstMatch.waitForExistence(timeout: 10))
            try step.check("Habit list")
            step.app.buttons["add"].firstMatch.tap()
            XCTAssertTrue(step.app.staticTexts["New habit"].firstMatch.waitForExistence(timeout: 10))
            try step.check("New habit")
        }
        return audit
    }

    /// How an app would use the library: the test fails if a claimed label has issues.
    @MainActor
    func testFixedVariantKeepsItsClaims() throws {
        let audit = try audit(variant: "fixed", claiming: [.voiceOver, .voiceControl, .largerText, .darkInterface, .sufficientContrast])
        try audit.finish(in: self)
    }

    /// Checks the library itself: the planted bugs must be found.
    @MainActor
    func testBrokenVariantIsDetected() throws {
        let audit = try audit(variant: "broken", claiming: [])
        try audit.finish(in: self)
        for label in [NutritionLabel.voiceOver, .voiceControl, .largerText, .darkInterface, .sufficientContrast] {
            XCTAssertEqual(audit.report.status(for: label), .issuesFound, label.title)
        }
    }
}
