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
