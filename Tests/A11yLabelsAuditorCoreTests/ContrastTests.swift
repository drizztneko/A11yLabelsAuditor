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
    #expect(black > 19 && black <= 21.1)
    let white = try #require(area(text: 255, 500, on: 0).contrast)
    #expect(white > 17) // Backgrounds are grouped in steps of 8 levels.
    let gray = try #require(area(text: 0xAA, 500, on: 255).contrast)
    #expect(gray > 2.1 && gray < 2.5)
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
    var button = area(text: 0, 500, on: 0xE4)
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
    #expect(result.markdown().contains("- Check the screenshots: \"Feeds\" and"))
    #expect(result.html().contains("&lt;Article&gt;"))
    #expect(result.outcome == .passed)
    let copy = try JSONDecoder().decode(Report.self, from: JSONEncoder().encode(result))
    #expect(copy.warnings == result.warnings)
}
