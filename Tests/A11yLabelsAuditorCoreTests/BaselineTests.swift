import Foundation
import Testing
@testable import A11yLabelsAuditorCore

private func report(_ findings: [Finding], claimed: Set<NutritionLabel> = [], baseline: Baseline? = nil) -> Report {
    var report = Report(app: "El Niño – Main", device: "iPhone", date: Date(timeIntervalSince1970: 0), claimed: claimed, screens: [
        ScreenResult(task: "Task", screen: "Home", configuration: .standard, findings: findings, width: 400, height: 800),
    ])
    report.baseline = baseline
    return report
}

private func contrast(_ element: String?, near: Bool = false) -> Finding {
    Finding(check: .contrast, summary: near ? "Contrast nearly passed" : "Contrast failed", detail: "", element: element)
}

@Test func onlyNewIssuesFail() throws {
    let baseline = Baseline(recording: report([contrast("A"), contrast("B")]))
    #expect(report([contrast("A"), contrast("B")], baseline: baseline).outcome == .passed)

    let changed = report([contrast("B"), contrast("C")], baseline: baseline)
    let comparison = try #require(changed.comparison)
    #expect(changed.outcome == .failed)
    #expect(comparison.new.map(\.element) == ["C"])
    #expect(comparison.known.map(\.element) == ["B"])
    #expect(comparison.fixed.map(\.element) == ["A"])
}

@Test func changingNumbersAreNotNewIssues() {
    let baseline = Baseline(recording: report([contrast("Visits: 9")]))
    #expect(report([contrast("Visits: 12")], baseline: baseline).outcome == .passed)
    #expect(report([contrast("Guests: 12")], baseline: baseline).outcome == .failed)
}

@Test func nearMissThatStartsFailingIsNew() {
    let baseline = Baseline(recording: report([contrast("A", near: true)]))
    #expect(report([contrast("A", near: true)], baseline: baseline).outcome == .passed)
    #expect(report([contrast("A")], baseline: baseline).outcome == .failed)
    // Entries that share a name once numbers are removed keep the worst result.
    let mixed = Baseline(recording: report([contrast("1"), contrast("2", near: true)]))
    #expect(mixed.issues.map(\.isNearMiss) == [false])
}

@Test func issuesWithoutElementAreComparedByScreen() {
    let baseline = Baseline(recording: report([contrast(nil)]))
    #expect(baseline.issues.map(\.screen) == ["Home"])
    #expect(report([contrast(nil)], baseline: baseline).outcome == .passed)
}

@Test func baselineCannotExcuseAClaim() {
    let baseline = Baseline(recording: report([contrast("A")]))
    #expect(report([contrast("A")], claimed: [.sufficientContrast], baseline: baseline).outcome == .failed)
}

@Test func anyIssueFailsByDefault() {
    #expect(report([contrast("A")]).outcome == .failed)
    #expect(report([contrast("A", near: true)]).outcome == .failed)
    #expect(report([]).outcome == .passed)
}

@Test func reportOnlyModeIsNeitherPassedNorFailedUnlessAClaimIsContradicted() {
    var result = report([contrast("A")])
    result.isEnforced = false
    #expect(result.blockingIssues.isEmpty)
    #expect(result.outcome == .notEnforced)
    #expect(result.markdown().contains("**Result: NOT ENFORCED.**"))
    result.claimed = [.darkInterface]
    #expect(result.outcome == .notEnforced)
    result.claimed = [.sufficientContrast]
    #expect(result.outcome == .failed)
}

@Test func markdownIsCompactAndKeepsAppTextInert() {
    var finding = contrast("Bad `name`\n# Heading")
    finding.identifier = "save"
    var result = report([finding])
    result.screens[0].screenshotJPEG = Data(repeating: 1, count: 10_000)
    let text = result.markdown()
    #expect(text.contains("- `Bad 'name' # Heading`, identifier `save`: Home (Light)"))
    #expect(text.contains(Check.contrast.advice))
    #expect(text.utf8.count < 5_000)
    #expect(result.fileName == "a11y-labels-el-nino-main")
}

@Test func htmlSummaryShowsWhatIsNew() {
    let baseline = Baseline(recording: report([contrast("A")]))
    let html = report([contrast("A"), contrast("B")], baseline: baseline).html()
    #expect(html.contains("2 issues, 1 new since the baseline."))
    #expect(html.contains("<strong class=new>1 new</strong>"))
}
