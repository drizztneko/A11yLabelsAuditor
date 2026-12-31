import Foundation
import Testing
@testable import A11yLabelsAuditorCore

private func name(_ element: String?, _ summary: String = "Label not human-readable") -> Finding {
    Finding(check: .elementDescription, summary: summary, detail: "", element: element)
}

private func report(_ findings: [Finding], claimed: Set<NutritionLabel> = []) -> Report {
    Report(app: "App", device: "iPhone", date: Date(timeIntervalSince1970: 0), claimed: claimed,
           screens: Configuration.allCases.map {
               ScreenResult(task: "Task", screen: "Home", configuration: $0,
                            findings: $0 == .standard ? findings : [], width: 400, height: 800)
           })
}

@Test(arguments: ["-$238.05", "−$1,234.50", "$-5", "238,05 €", "-1.234,50 €", "0.00mi", "0m", "12 km/h", "50%", "21°C", "١٢٫٥ كم"])
func amountsAreClearWhenReadAloud(element: String) {
    #expect(name(element).doubt == .amount)
}

@Test(arguments: ["banknote.fill", "plus.forwardslash.minus", "iphone.gen3.radiowaves.left.and.right", "48213", "IMG_2031", "btn2x",
                  "4 items", "48213ab", "12btn", "1a", "2x", "3x", "5 KM/H", "4K", "48213A", "3.circle", "0x1F", "12-34", "$", "", "id 5 km"])
func otherUnreadableNamesStillFail(element: String) {
    #expect(name(element).doubt == nil)
    #expect(report([name(element)]).outcome == .failed)
}

@Test func onlyThatWordingIsDoubtful() {
    #expect(name("0.00mi", "Image name used in description").doubt == nil)
    #expect(name(nil).doubt == nil)
}

@Test func textWithoutLocationGoesToReview() {
    var finding = Finding(check: .elementDetection, summary: "Potentially inaccessible text", detail: "")
    #expect(finding.doubt == .noLocation)
    finding.frame = Rect(x: 0, y: 0, width: 10, height: 10)
    #expect(finding.doubt == nil)
    finding.frame = nil
    finding.element = "Total"
    #expect(finding.doubt == nil)
}

@Test func eachDoubtIsExplainedInBothReports() {
    let text = Finding(check: .elementDetection, summary: "Potentially inaccessible text", detail: "")
    let result = report([text, text, name("0.00mi"), name("folder.fill")], claimed: [.voiceOver])
    #expect(result.doubtful.map(\.count) == [2, 1])
    #expect(result.issues.map(\.element) == ["folder.fill"])
    #expect(result.contradictedClaims == [.voiceOver])
    let markdown = result.markdown(), html = result.html()
    #expect(markdown.contains("Another 3 to review by a person."))
    #expect(markdown.contains("- `0.00mi`: Home (Light)"))
    #expect(markdown.contains("- 2 unnamed elements: Home (Light)"))
    #expect(html.contains("3 to review."))
    #expect(html.contains("(to review: it is an amount)"))
    #expect(!markdown.contains("4.5:1"))
    var amount = name("0.00mi")
    amount.identifier = "distance"
    #expect(report([amount]).markdown().contains("- `0.00mi`, identifier `distance`: Home (Light)"))
    let onlyDoubts = report([text, name("0.00mi")], claimed: [.voiceOver])
    #expect(onlyDoubts.outcome == .passed)
    #expect(onlyDoubts.status(for: .voiceOver) == .needsReview)
}

/// The test can pass with a text that VoiceOver does not read, so the reports must say it, and why, before anything else.
@Test func aPassingReportStartsByAskingToCheckVoiceOver() throws {
    var text = Finding(check: .elementDetection, summary: "Potentially inaccessible text", detail: "")
    let result = report([text, text])
    #expect(result.outcome == .passed)
    for (page, summary) in [(result.markdown(), "## Issues"), (result.html(), "<h2>Summary</h2>")] {
        let warning = try #require(page.range(of: "Apple’s audit found 2 texts that VoiceOver may not read"))
        let body = try #require(page.range(of: summary))
        #expect(warning.lowerBound < body.lowerBound)
        #expect(page.contains("the only reason why this does not fail the test"))
        #expect(page.contains("check that it reads all the text: Home."))
    }
    text.frame = Rect(x: 0, y: 0, width: 10, height: 10)
    #expect(report([text]).voiceOverWarning == nil)
    #expect(report([]).voiceOverWarning == nil)
}

/// Apple's audit often calls emoji cut off when they are whole. One that does not grow is a real problem.
@Test func clippedEmojiGoesToReview() {
    func finding(_ check: Check, _ element: String?) -> Finding { Finding(check: check, summary: "", detail: "", element: element) }
    #expect(finding(.textClipped, "👑🚽").doubt == .emoji)
    #expect(finding(.textClipped, "☁️").doubt == .emoji)
    for text in ["⭐️ Favorites", "4", "·", "OK", "", " ", nil] { #expect(finding(.textClipped, text).doubt == nil) }
    for check in Check.allCases where check != .textClipped { #expect(finding(check, "👑").doubt == nil) }
    #expect(report([finding(.dynamicType, "😀")], claimed: [.largerText]).outcome == .failed)

    let result = report([finding(.textClipped, "🪨"), finding(.textClipped, "🌰")], claimed: [.largerText])
    #expect(result.outcome == .passed)
    #expect(result.status(for: .largerText) == .needsReview)
    #expect(result.markdown().contains("- `🪨`, `🌰`: Home (Light)"))
    #expect(result.html().contains("(to review: it is an emoji)"))
}

@Test func baselineWithAClippedEmojiAsksToBeRecordedAgain() throws {
    var result = report([Finding(check: .textClipped, summary: "", detail: "", element: "👑")])
    result.mode = .baseline
    result.baseline = Baseline(device: "iPhone", issues: [Baseline.Entry(
        task: "Task", screen: "Home", configuration: .standard, check: .textClipped, element: "👑", failures: 1, nearMisses: 0)])
    let comparison = try #require(result.comparison)
    #expect(comparison.new.isEmpty)
    #expect(comparison.fixed.isEmpty)
    #expect(comparison.needsRecording)
    #expect(result.outcome == .passed)
}

@Test func onlyEqualPlacesAndNotesShareALine() {
    func contrast(_ element: String, _ summary: String = "Contrast failed", measured: Double? = nil) -> Finding {
        Finding(check: .contrast, summary: summary, detail: "", element: element, measuredContrast: measured)
    }
    let limit = String(repeating: "a", count: 30), over = String(repeating: "b", count: 31)
    let text = report([contrast("One"), contrast(limit), contrast(over), contrast("Near", "Contrast nearly passed"),
                       contrast("Five", measured: 5), contrast("Six", measured: 6)]).markdown()
    #expect(text.contains("- `One`, `\(limit)`: Home (Light)\n"))
    #expect(text.contains("- `\(over)`: Home (Light)\n"))
    #expect(text.contains("- `Near`: Home (Light), near miss"))
    #expect(text.contains("- `Five`: Home (Light), measured 5.0:1"))
    #expect(text.contains("- `Six`: Home (Light), measured 6.0:1"))

    var twoTasks = report([])
    twoTasks.screens = [("First", "One"), ("Second", "Two")].map { task, element in
        ScreenResult(task: task, screen: "Home", configuration: .standard, findings: [contrast(element)], width: 400, height: 800)
    }
    #expect(twoTasks.markdown().contains("- `One`: Home (Light)\n- `Two`: Home (Light)"))
}

@Test func shortNamesInTheSamePlacesShareALine() {
    func clipped(_ element: String?, identifier: String? = nil) -> Finding {
        Finding(check: .textClipped, summary: "", detail: "", element: element, identifier: identifier)
    }
    let long = "A sentence that is long enough to need its own line"
    let first = [clipped("One"), clipped(long), clipped("Two"), clipped("Three", identifier: "three"), clipped("Everywhere"), clipped(nil)]
    let screens = [("Home", first), ("Profile", [clipped("Everywhere")])].map { screen, findings in
        ScreenResult(task: "Task", screen: screen, configuration: .largeText, findings: findings, width: 400, height: 800)
    }
    let result = Report(app: "App", device: "iPhone", date: Date(timeIntervalSince1970: 0), claimed: [], screens: screens)
    let lines = result.markdown().split(separator: "\n").map(String.init)
    let place = ": Home (Large text (AX3))"
    #expect(lines.contains("### Text is cut off at large sizes (6)"))
    #expect(lines.contains("- `One`, `Two`" + place))
    #expect(lines.contains("- `\(long)`" + place))
    #expect(lines.contains("- `Three`, identifier `three`" + place))
    #expect(lines.contains("- `Everywhere`: Home · Profile (Large text (AX3))"))
    #expect(lines.contains("- 1 unnamed element" + place))
}

@Test func textSizeWithoutLocationIsDoubtfulOnlyBeforeIOS26() {
    func finding(_ check: Check, old: Bool?) -> Finding { Finding(check: check, summary: "", detail: "", isFromOldSystem: old) }
    for check in [Check.dynamicType, .textClipped] {
        #expect(finding(check, old: true).doubt == .oldSystem)
        #expect(finding(check, old: nil).doubt == nil)
        var located = finding(check, old: true)
        located.frame = Rect(x: 0, y: 0, width: 10, height: 10)
        #expect(located.doubt == nil)
        located = finding(check, old: true)
        located.element = "Total"
        #expect(located.doubt == nil)
    }
    #expect(finding(.trait, old: true).doubt == nil)

    let emoji = Finding(check: .textClipped, summary: "", detail: "", element: "👑")
    let result = report([finding(.dynamicType, old: true), finding(.dynamicType, old: true), finding(.textClipped, old: true), emoji],
                        claimed: [.largerText])
    #expect(result.outcome == .passed)
    #expect(result.status(for: .largerText) == .needsReview)
    #expect(result.voiceOverWarning == nil)
    let markdown = result.markdown(), html = result.html()
    #expect(markdown.contains("Another 4 to review by a person."))
    #expect(markdown.contains("- 2 unnamed elements: Home (Light), Dynamic Type"))
    #expect(markdown.contains("- 1 unnamed element: Home (Light), Clipped text"))
    #expect(markdown.contains("- `👑`: Home (Light)\n"))
    #expect(html.contains("<strong>3 Dynamic Type, Clipped text:</strong>"))
    #expect(html.contains("<strong>1 Clipped text:</strong>"))
}
