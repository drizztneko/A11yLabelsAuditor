import Foundation
import Testing
@testable import A11yLabelsAuditorCore

private func report(_ findings: [Finding], claimed: Set<NutritionLabel> = [], baseline: Baseline? = nil) -> Report {
    var report = Report(app: "El Niño – Main", device: "iPhone", date: Date(timeIntervalSince1970: 0), claimed: claimed, screens: [
        ScreenResult(task: "Task", screen: "Home", configuration: .standard, findings: findings, width: 400, height: 800),
    ])
    report.baseline = baseline
    if baseline != nil { report.mode = .baseline }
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
    // Names that are equal once numbers are removed share an entry.
    let mixed = Baseline(recording: report([contrast("1"), contrast("2", near: true)]))
    #expect(mixed.issues.map(\.failures) == [1])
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
    result.mode = .reportOnly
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
    #expect(html.contains("2 issues, 1 new since the baseline. 1 screen audited, 1 not in every configuration."))
    #expect(html.contains("<strong class=new>1 new</strong>"))
}

private func screen(_ name: String, _ findings: [Finding]) -> ScreenResult {
    screen(name, .standard, findings)
}

private func screen(_ name: String, _ configuration: Configuration, _ findings: [Finding]) -> ScreenResult {
    ScreenResult(task: "Task", screen: name, configuration: configuration, findings: findings, width: 400, height: 800)
}

private func outcome(_ before: [ScreenResult], _ after: [ScreenResult]) -> Report.Outcome {
    var old = report([]), new = report([])
    old.screens = before
    new.screens = after
    new.baseline = Baseline(recording: old)
    new.mode = .baseline
    return new.outcome
}

private func unnamed(_ x: Double) -> Finding {
    Finding(check: .elementDescription, summary: "Element has no description", detail: "",
            frame: Rect(x: x, y: 20, width: 30, height: 30))
}

@Test func moreUnnamedElementsAreNew() {
    #expect(outcome([screen("Home", [unnamed(1)])], [screen("Home", [unnamed(1)])]) == .passed)
    #expect(outcome([screen("Home", [unnamed(1)])], [screen("Home", [unnamed(1), unnamed(50)])]) == .failed)
    let text = report([unnamed(1), unnamed(50), unnamed(50)]).markdown()
    #expect(text.contains("- 2 unnamed elements at x 1, y 20, 30 × 30; x 50, y 20, 30 × 30 points: Home (Light)"))
}

@Test func sameNameInAnotherPlaceIsNew() {
    var home = contrast("Save"), pay = contrast("Save")
    #expect(outcome([screen("Home", [home])], [screen("Home", [home]), screen("Pay", [pay])]) == .failed)
    #expect(outcome([screen("Home", .dark, [home])], [screen("Home", .dark, [home]), screen("Home", [home])]) == .failed)
    home.identifier = "home.save"
    pay.identifier = "pay.save"
    #expect(outcome([screen("Home", [home])], [screen("Home", [home, pay])]) == .failed)
    #expect(report([home, pay]).markdown().contains("identifier `pay.save`"))
}

@Test func numbersAreCountedAndSeparatorsIgnored() {
    #expect(outcome([screen("Home", [contrast("1")])], [screen("Home", [contrast("1"), contrast("25")])]) == .failed)
    #expect(outcome([screen("Home", [contrast("Visits: 999")])], [screen("Home", [contrast("Visits: 1,000")])]) == .passed)
    #expect(outcome([screen("Home", [contrast("一")])], [screen("Home", [contrast("三")])]) == .failed)
}

@Test func nothingAuditedOrNoBaselineIsAFailure() {
    var empty = report([])
    empty.screens = []
    #expect(empty.outcome == .failed)
    empty.mode = .reportOnly
    #expect(empty.outcome == .failed)
    #expect(!empty.html().contains("No issues detected."))

    var missing = report([])
    missing.mode = .baselineMissing
    #expect(missing.outcome == .failed)
    #expect(missing.markdown().contains("The baseline file does not exist"))
}

@Test func recordingIsNotReportedAsPassed() {
    var result = report([contrast("A")])
    result.baseline = Baseline(recording: result)
    result.mode = .baselineRecorded
    #expect(result.outcome == .baselineRecorded)
    #expect(result.markdown().contains("**Result: BASELINE RECORDED.**"))
}

@Test func partialAuditsAreFlagged() {
    #expect(report([]).markdown().contains("**Incomplete:**"))
    var full = report([])
    full.screens = Configuration.allCases.map { screen("Home", $0, []) }
    #expect(!full.markdown().contains("Incomplete"))
}

@Test func readsReportsWrittenBeforeBaselinesExisted() throws {
    let old = #"{"app":"A","claimed":[],"date":0,"device":"iPhone","screens":[]}"#
    #expect(try JSONDecoder().decode(Report.self, from: Data(old.utf8)).mode == .all)
}

@Test func fileNamesKeepOtherAlphabets() {
    var a = report([]), b = report([])
    a.app = "日本語"
    b.app = "設定"
    #expect(a.fileName != b.fileName)
}

@Test func positionsComeFromTheScreenWithMostElements() {
    var result = report([])
    result.screens = [screen("Home", [unnamed(1)]), screen("Home", .dark, [unnamed(1), unnamed(50)])]
    #expect(result.issues.map(\.count) == [2])
    #expect(result.issues.map(\.frames.count) == [2])
}

private func marked(_ baseline: Baseline) -> Baseline {
    var copy = baseline
    for index in copy.issues.indices { copy.issues[index].intermittent = true }
    return copy
}

@Test func intermittentEntriesAreNotReportedAsFixed() throws {
    // Names included, because the ones that come and go often have none.
    for element in ["A", nil] {
        let baseline = marked(Baseline(recording: report([contrast(element)])))
        let missing = report([], baseline: baseline)
        let comparison = try #require(missing.comparison)
        #expect(comparison.fixed.isEmpty)
        #expect(comparison.notSeen.count == 1)
        #expect(missing.outcome == .passed)
        #expect(missing.markdown().contains("## Intermittent, not found this time"))
        #expect(!missing.markdown().contains("## No longer found"))

        let found = report([contrast(element)], baseline: baseline)
        #expect(found.comparison?.notSeen.isEmpty == true)
        #expect(found.outcome == .passed)
    }
}

@Test func intermittentEntriesDoNotHideNewIssues() {
    let failure = marked(Baseline(recording: report([contrast("A")])))
    #expect(report([contrast("B")], baseline: failure).outcome == .failed)
    #expect(report([contrast("A"), contrast("A")], baseline: failure).outcome == .failed)
    #expect(report([contrast("A")], claimed: [.sufficientContrast], baseline: failure).outcome == .failed)
    let nearMiss = marked(Baseline(recording: report([contrast("A", near: true)])))
    #expect(report([contrast("A")], baseline: nearMiss).outcome == .failed)
}

@Test func intermittentEntriesOfScreensNotAuditedShowAsNoLongerFound() throws {
    var baseline = marked(Baseline(recording: report([contrast("A")])))
    baseline.issues[0].screen = "Old name"
    let comparison = try #require(report([], baseline: baseline).comparison)
    #expect(comparison.fixed.count == 1)
    #expect(comparison.notSeen.isEmpty)
    #expect(Baseline(recording: report([]), keeping: baseline).issues.isEmpty)
}

@Test func aPlaceIsIntermittentOnlyIfAllItsEntriesAre() throws {
    var baseline = marked(Baseline(recording: report([contrast("A")])))
    var other = baseline.issues[0]
    other.intermittent = nil
    baseline.issues.append(other)
    let comparison = try #require(report([], baseline: baseline).comparison)
    #expect(comparison.fixed.count == 2)
    #expect(comparison.notSeen.isEmpty)
}

@Test func recordingAgainKeepsIntermittentEntries() {
    let old = Baseline(recording: report([contrast("A"), contrast("B")]))
    #expect(Baseline(recording: report([contrast("C")]), keeping: old).issues.map(\.element) == ["C"])

    var one = old
    one.issues[0].intermittent = true
    let kept = Baseline(recording: report([contrast("C")]), keeping: one)
    #expect(kept.issues.map(\.element) == ["A", "C"])
    #expect(kept.issues.map(\.intermittent) == [true, nil])

    // A failure before and a near miss now is still one element: accepting two would hide another one.
    let seen = Baseline(recording: report([contrast("A", near: true)]), keeping: one)
    #expect(seen.issues.map(\.failures) == [1])
    #expect(seen.issues.map(\.nearMisses) == [0])
    #expect(seen.issues.map(\.intermittent) == [true])
}

@Test func recordingAgainDropsIntermittentEntriesThatAreNowDoubtful() throws {
    let baseline = marked(Baseline(recording: report([contrast("A")])))
    var doubtful = contrast("A")
    doubtful.measuredContrast = 7
    #expect(report([doubtful], baseline: baseline).comparison?.needsRecording == true)
    let recorded = Baseline(recording: report([doubtful]), keeping: baseline)
    #expect(recorded.issues.isEmpty)
    // Two accepted and one of them doubtful now: the other stays, and recording once is enough.
    let two = marked(Baseline(recording: report([contrast("A"), contrast("A")])))
    let again = Baseline(recording: report([doubtful]), keeping: two)
    #expect(again.issues.map(\.failures) == [1])
    #expect(report([doubtful], baseline: again).comparison?.needsRecording == false)
}

@Test func theMarkIsOptionalInTheFile() throws {
    let plain = Baseline(recording: report([contrast("A")]))
    let json = try JSONEncoder().encode(plain)
    #expect(!String(decoding: json, as: UTF8.self).contains("intermittent"))
    let read = try JSONDecoder().decode(Baseline.self, from: json)
    #expect(read.issues == plain.issues)
    #expect(try JSONDecoder().decode(Baseline.self, from: JSONEncoder().encode(marked(plain))).issues[0].intermittent == true)
}

@Test func recordingAgainRemembersDoubtfulResultsOfIntermittentEntries() {
    var doubtful = contrast("A")
    doubtful.measuredContrast = 7
    let first = marked(Baseline(recording: report([contrast("A"), doubtful])))
    #expect(first.issues.map(\.doubtful) == [1])
    let second = Baseline(recording: report([]), keeping: first) // Neither is seen this time.
    #expect(second.issues.map(\.doubtful) == [1])
    #expect(report([contrast("A"), doubtful], baseline: second).outcome == .passed)
}
