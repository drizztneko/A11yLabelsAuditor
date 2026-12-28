import Foundation
import Testing
@testable import A11yLabelsAuditorCore

private func report(claimed: Set<NutritionLabel> = [], _ screens: [ScreenResult]) -> Report {
    Report(app: "App", device: "iPhone", date: Date(timeIntervalSince1970: 0), claimed: claimed, screens: screens)
}

private func screen(_ configuration: Configuration, name: String = "Home", _ checks: Check...) -> ScreenResult {
    ScreenResult(task: "Task", screen: name, configuration: configuration,
                 findings: checks.map { Finding(check: $0, summary: "Problem", detail: "") }, width: 400, height: 800)
}

@Test func cleanRunNeverClaimsSupport() {
    let clean = report(Configuration.allCases.map { screen($0) })
    for label in NutritionLabel.allCases {
        #expect(clean.status(for: label) == (label.checks.isEmpty ? .manualReviewOnly : .noIssuesDetected))
    }
}

@Test func missingConfigurationIsNotReportedAsClean() {
    let lightOnly = report([screen(.standard)])
    #expect(lightOnly.status(for: .voiceOver) == .noIssuesDetected)
    #expect(lightOnly.status(for: .sufficientContrast) == .notChecked) // needs dark mode too
    #expect(lightOnly.status(for: .darkInterface) == .notChecked)
    #expect(report([]).status(for: .voiceOver) == .notChecked)
}

@Test func oneIncompleteScreenKeepsLabelUnchecked() {
    let partial = report([screen(.standard), screen(.dark), screen(.standard, name: "Detail")])
    #expect(partial.status(for: .darkInterface) == .notChecked)
}

@Test func findingsCountOnlyAgainstTheirLabels() {
    let result = report([screen(.standard, .elementDescription, .hitRegion), screen(.dark), screen(.largeText)])
    #expect(result.status(for: .voiceOver) == .issuesFound)
    #expect(result.status(for: .voiceControl) == .issuesFound)
    #expect(result.status(for: .largerText) == .noIssuesDetected)
    #expect(result.status(for: .sufficientContrast) == .noIssuesDetected)
}

@Test func onlyClaimedLabelsAreContradicted() {
    let result = report(claimed: [.darkInterface, .largerText], [screen(.dark, .brightInDarkMode, .contrast)])
    #expect(result.contradictedClaims == [.darkInterface])
}

@Test func everyCheckRunsInSomeConfiguration() {
    #expect(Configuration.allCases.reduce(into: Set<Check>()) { $0.formUnion($1.checks) } == Set(Check.allCases))
}

@Test func htmlEscapesAppContentAndPlacesFrames() {
    var result = screen(.standard)
    result.screenshotJPEG = Data([1])
    result.findings = [Finding(check: .contrast, summary: "Low", detail: "", element: "<script>\"x\"&",
                               frame: Rect(x: 100, y: 200, width: 40, height: 80))]
    let html = report([result]).html()
    #expect(!html.contains("<script>"))
    #expect(html.contains("&lt;script&gt;&quot;x&quot;&amp;"))
    #expect(html.contains("left:25.00%;top:25.00%;width:10.00%;height:10.00%"))
}

@Test func reportSurvivesJSONRoundTrip() throws {
    let original = report(claimed: [.voiceOver], [screen(.standard, .trait)])
    let decoded = try JSONDecoder().decode(Report.self, from: JSONEncoder().encode(original))
    #expect(decoded.claimed == [.voiceOver])
    #expect(decoded.status(for: .voiceOver) == .issuesFound)
}

@Test(arguments: [("👑", true), ("👑🚽", true), ("☁️", true), ("🇪🇸", true), ("🇪🇸 Spain", false), ("1", false), ("", false)])
func onlyEmojiContrastIsMisleading(element: String, expected: Bool) {
    #expect(Finding(check: .contrast, summary: "", detail: "", element: element).isEmojiContrast == expected)
    #expect(!Finding(check: .dynamicType, summary: "", detail: "", element: element).isEmojiContrast)
}

@Test func repeatedFindingsCountOnce() {
    var light = screen(.standard), scrolled = screen(.standard, name: "Home, scrolled"), dark = screen(.dark, .brightInDarkMode)
    let title = Finding(check: .contrast, summary: "Low", detail: "", element: "Title")
    light.findings = [title]
    scrolled.findings = [title, Finding(check: .contrast, summary: "Low", detail: "", element: "Footer")]
    dark.findings.append(title)
    let result = report([light, scrolled, dark, screen(.dark, name: "Detail", .brightInDarkMode)])
    #expect(result.issues(for: .sufficientContrast).count == 2)
    #expect(result.issues(for: .darkInterface).count == 2)
}

@Test func rectCenter() {
    #expect(Rect(x: 60, y: 0, width: 120, height: 60).center == Rect(x: 80, y: 10, width: 80, height: 40))
}

@Test func rectIntersection() {
    let bar = Rect(x: 0, y: 790, width: 400, height: 60)
    #expect(Rect(x: 10, y: 780, width: 20, height: 20).intersects(bar))
    #expect(!Rect(x: 10, y: 700, width: 20, height: 90).intersects(bar))
}

@Test func nearMissesAreSeparateUntilTheyFailSomewhere() {
    func finding(_ summary: String, _ element: String) -> Finding {
        Finding(check: .contrast, summary: summary, detail: "", element: element)
    }
    var light = screen(.standard), dark = screen(.dark)
    light.findings = [finding("Contrast nearly passed", "A"), finding("Contrast nearly passed", "B")]
    dark.findings = [finding("Contrast failed", "B")]
    let result = report(claimed: [.sufficientContrast], [light, dark])
    #expect(result.issues.map(\.isNearMiss) == [true, false])
    #expect(result.contradictedClaims == [.sufficientContrast])
    #expect(result.html().contains("1 issue and 1 near miss"))

    light.findings = [finding("Contrast nearly passed", "A")]
    #expect(report(claimed: [.sufficientContrast], [light]).contradictedClaims == [.sufficientContrast])
}

@Test func summaryListsMostFailuresFirstAndLinksToScreens() throws {
    let html = report([
        screen(.standard, .hitRegion),
        screen(.standard, name: "Detail", .elementDescription),
        screen(.standard, name: "More", .elementDescription),
    ]).html()
    let names = try #require(html.range(of: Check.elementDescription.problem))
    let small = try #require(html.range(of: Check.hitRegion.problem))
    #expect(names.lowerBound < small.lowerBound)
    #expect(html.contains("3 issues. 3 screens audited, 3 not in every configuration."))
    #expect(html.contains("<a href=\"#screen-2\">Detail</a> · <a href=\"#screen-3\">More</a>"))
    #expect(html.contains("<section id=\"screen-2\">"))
}

@Test func cleanSummaryDoesNotClaimSupport() {
    #expect(report([screen(.standard)]).html().contains("No issues detected. 1 screen audited, 1 not in every configuration."))
}

@Test func summaryExamplesPreferNamesWithWords() {
    var home = screen(.standard)
    home.findings = ["👑", "1", "2", "Create group"].map {
        Finding(check: .hitRegion, summary: "Small", detail: "", element: $0)
    }
    #expect(report([home]).html().contains("For example: <code>Create group</code>, <code>👑</code>, <code>1</code> and 1 more"))
}
