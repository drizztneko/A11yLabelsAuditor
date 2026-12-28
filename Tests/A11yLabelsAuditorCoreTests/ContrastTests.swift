import Foundation
import Testing
@testable import A11yLabelsAuditorCore

/// `text` pixels of one gray level over a background of another.
private func area(text: UInt8, _ count: Int, on background: UInt8, _ total: Int = 10_000) -> PixelArea {
    PixelArea(rgba: (0..<total).flatMap { index -> [UInt8] in
        let level = index < count ? text : background
        return [level, level, level, 255]
    })
}

private func report(_ findings: [Finding], claimed: Set<NutritionLabel> = []) -> Report {
    Report(app: "App", device: "iPhone", date: Date(timeIntervalSince1970: 0), claimed: claimed,
           screens: Configuration.allCases.map {
               ScreenResult(task: "Task", screen: "Home", configuration: $0,
                            findings: $0 == .standard ? findings : [], width: 400, height: 800)
           })
}

private func contrast(_ element: String, measured: Double?) -> Finding {
    Finding(check: .contrast, summary: "Contrast failed", detail: "", element: element, measuredContrast: measured)
}

@Test func measuresTextAgainstItsBackground() throws {
    let black = try #require(area(text: 0, 500, on: 255).contrast)
    #expect(black > 20.9 && black < 21.1)
    let white = try #require(area(text: 255, 500, on: 0).contrast)
    #expect(white > 20.9)
    let gray = try #require(area(text: 0xAA, 500, on: 255).contrast)
    #expect(gray > 2.31 && gray < 2.33)
    let almost = try #require(area(text: 255, 500, on: 0x77).contrast)
    #expect(almost > 4.4 && almost < 4.5) // 4.48:1, not enough.
}

@Test func fewPixelsAreNoise() throws {
    let noise = try #require(area(text: 0, 10, on: 255).contrast)
    #expect(noise < 1.1)
    let dot = try #require(area(text: 0, 13, on: 255).contrast)
    #expect(dot > 19)
    #expect(PixelArea(rgba: []).contrast == nil)
}

@Test func aPictureBehindTheTextDoesNotHideLowContrast() throws {
    // White text on mid gray, with some black from a drawing.
    var pixels = area(text: 255, 500, on: 0x99)
    pixels.rgba.replaceSubrange(4_000..<6_000, with: area(text: 0, 500, on: 0, 500).rgba)
    let mixed = try #require(pixels.contrast)
    #expect(mixed > 2.5 && mixed < 3.2)
    // A faint light edge, as around a button, does not count as text.
    var button = area(text: 0, 500, on: 0xF0)
    button.rgba.replaceSubrange(4_000..<6_000, with: area(text: 255, 500, on: 255, 500).rgba)
    #expect(try #require(button.contrast) > 15)
}

@Test func doubtfulContrastNeitherFailsNorPasses() {
    let result = report([contrast("5", measured: 12.6)], claimed: [.sufficientContrast])
    #expect(result.issues.isEmpty)
    #expect(result.doubtful.map(\.element) == ["5"])
    #expect(result.outcome == .passed)
    #expect(result.contradictedClaims.isEmpty)
    #expect(result.status(for: .sufficientContrast) == .needsReview)
    #expect(result.markdown().contains("## To review"))
    #expect(result.markdown().contains("1 to review by a person"))
    #expect(result.html().contains("1 to review."))
    #expect(result.html().contains("the screenshot shows 12.6:1"))
}

@Test(arguments: [nil, 1.2, 4.49]) func contrastThatCannotBeRuledOutStillFails(measured: Double?) {
    let result = report([contrast("Total", measured: measured), contrast("5", measured: 12)], claimed: [.sufficientContrast])
    #expect(result.issues.map(\.element) == ["Total"])
    #expect(result.outcome == .failed)
    #expect(result.contradictedClaims == [.sufficientContrast])
    #expect(result.status(for: .sufficientContrast) == .issuesFound)
}

@Test func onlyContrastCanBeDoubtful() {
    var finding = contrast("Pay", measured: 12)
    finding.check = .hitRegion
    #expect(!finding.isDoubtful)
}

@Test func doubtfulResultsAreNotRecordedInTheBaseline() {
    #expect(Baseline(recording: report([contrast("5", measured: 12)])).issues.isEmpty)
}

@Test func warningsReachBothReportsAndSurviveJSON() throws {
    var result = report([])
    result.warnings = ["\"Feeds\" and \"<Article>\" look the same in Dark."]
    #expect(result.markdown().contains("- Check the screenshots: `\"Feeds\" and"))
    #expect(result.html().contains("&lt;Article&gt;"))
    #expect(result.outcome == .passed)
    let copy = try JSONDecoder().decode(Report.self, from: JSONEncoder().encode(result))
    #expect(copy.warnings == result.warnings)
}

@Test func contentThatMovedIsNotMeasured() {
    let before = area(text: 0, 500, on: 255)
    #expect(before.isSame(as: before))
    #expect(!before.isSame(as: area(text: 0, 900, on: 255)))
    #expect(!before.isSame(as: area(text: 0, 500, on: 255, 9_000)))
}

private let screenFrame = Rect(x: 0, y: 0, width: 400, height: 800)

@Test func aFloatingBarCoversItsRowUpToTheEdge() {
    let tabs = [20.0, 120, 220, 320].map { Rect(x: $0, y: 740, width: 60, height: 40) }
    #expect(Rect.floatingBars(buttons: tabs, screen: screenFrame) == [Rect(x: 0, y: 740, width: 400, height: 60)])
}

@Test func barsAtBothEndsDoNotCoverTheMiddle() {
    let bars = Rect.floatingBars(buttons: [20.0, 170, 320].flatMap { x in [60.0, 740].map { Rect(x: x, y: $0, width: 60, height: 40) } }, screen: screenFrame)
    #expect(bars == [Rect(x: 0, y: 0, width: 400, height: 100), Rect(x: 0, y: 740, width: 400, height: 60)])
}

@Test func aLoneFloatingButtonCoversOnlyItself() {
    let button = Rect(x: 320, y: 720, width: 60, height: 60)
    #expect(Rect.floatingBars(buttons: [button], screen: screenFrame) == [button])
    #expect(Rect.floatingBars(buttons: [], screen: screenFrame).isEmpty)
}

@Test func resultsBehindABarAreCountedInBothReports() {
    var result = report([])
    result.screens[0].coveredByBar = 3
    #expect(result.markdown().contains("Results left out: Home (Light): 3."))
    #expect(result.html().contains("Results left out: Home (Light): 3."))
    #expect(!report([]).html().contains("Results left out"))
}

/// A baseline as it was written before doubtful results existed.
private func oldBaseline(_ report: Report) throws -> Baseline {
    var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(Baseline(recording: report))) as? [String: Any])
    json["issues"] = (json["issues"] as? [[String: Any]])?.map { $0.filter { $0.key != "doubtful" } }
    return try JSONDecoder().decode(Baseline.self, from: JSONSerialization.data(withJSONObject: json))
}

@Test func anOldBaselineDoesNotHideARealIssueBehindADoubtfulOne() throws {
    let old = try oldBaseline(report([contrast("Save", measured: nil)]))
    var doubtful = report([contrast("Save", measured: 12)])
    doubtful.baseline = old; doubtful.mode = .baseline
    #expect(doubtful.outcome == .passed)
    #expect(doubtful.comparison?.fixed.isEmpty == true)
    #expect(doubtful.comparison?.needsRecording == true)
    #expect(doubtful.markdown().contains("record it again"))
    var real = report([contrast("Save", measured: 12), contrast("Save", measured: 2)])
    real.screens[0].findings[1].frame = Rect(x: 0, y: 0, width: 50, height: 20)
    real.baseline = old; real.mode = .baseline
    #expect(real.outcome == .failed)
}

@Test func aNewBaselineKeepsWhatItAccepts() {
    var result = report([contrast("Save", measured: 12), contrast("Save", measured: 2)])
    result.baseline = Baseline(recording: result); result.mode = .baseline
    #expect(result.outcome == .passed)
    #expect(result.comparison?.needsRecording == false)
}

@Test func anAcceptedIssueThatBecomesDoubtfulLeavesNoRoom() {
    // Recorded while the content moved, so it could not be measured.
    let baseline = Baseline(recording: report([contrast("Save", measured: nil)]))
    var later = report([contrast("Save", measured: 12), contrast("Save", measured: 2)])
    later.baseline = baseline; later.mode = .baseline
    #expect(later.outcome == .failed)
    var onlyDoubtful = report([contrast("Save", measured: 12)])
    onlyDoubtful.baseline = baseline; onlyDoubtful.mode = .baseline
    #expect(onlyDoubtful.outcome == .passed)
    #expect(onlyDoubtful.comparison?.fixed.isEmpty == true)
}

@Test func buttonsInOppositeCornersDoNotCoverWhatIsBetweenThem() {
    let corners = [20.0, 320].map { Rect(x: $0, y: 740, width: 60, height: 40) }
    #expect(Rect.floatingBars(buttons: corners, screen: screenFrame) == corners)
}

@Test func labelsSayWhenResultsWereLeftOut() {
    var result = report([])
    result.screens[0].coveredByBar = 5 // Light mode: contrast.
    #expect(result.markdown().contains("| Sufficient Contrast | No issues detected, some results left out |"))
    #expect(result.markdown().contains("| Larger Text | No issues detected |"))
    #expect(result.html().contains("No issues detected, some results left out"))
}
