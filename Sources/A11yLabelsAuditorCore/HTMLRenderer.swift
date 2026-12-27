import Foundation

extension Report {
    /// A single self-contained page: no scripts, no external assets.
    public func html() -> String {
        let cards = NutritionLabel.allCases.map(card).joined()
        var seen = Set<[String]>()
        let screenKeys = screens.map { [$0.task, $0.screen] }.filter { seen.insert($0).inserted }
        let sections = screenKeys.map { key in
            let results = screens.filter { [$0.task, $0.screen] == key }
            return "<section><h2>\(esc(key[1]))</h2><p class=muted>Task: \(esc(key[0]))</p><div class=shots>"
                + results.map(shot).joined() + "</div></section>"
        }.joined()
        return """
        <!DOCTYPE html><html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(esc(app)) – Accessibility label report</title><style>\(Self.css)</style></head><body><main>
        <h1>\(esc(app))</h1>
        <p class=muted>\(esc(device)) · \(date.formatted(.iso8601))</p>
        <p class=note>Automated checks can find problems, but they cannot prove that an app supports a label. \
        Complete the manual check on each card before declaring support in App Store Connect.</p>
        <div class=cards>\(cards)</div>\(sections)</main></body></html>
        """
    }

    private func card(_ label: NutritionLabel) -> String {
        let status = status(for: label)
        let count = distinctIssueCount(for: label)
        let text = switch status {
        case .issuesFound: "✕ \(count) \(count == 1 ? "issue" : "issues") found"
        case .noIssuesDetected: "○ No issues detected"
        case .manualReviewOnly: "◇ Manual review only"
        case .notChecked: "– Not fully checked"
        }
        return """
        <article class="card \(status.rawValue)"><h3>\(esc(label.title))\
        \(claimed.contains(label) ? " <span class=claim>Claimed</span>" : "")</h3>
        <p class=status>\(text)</p><p>\(esc(label.manualCheck))</p>
        <a href="\(label.criteriaURL)">Apple’s criteria<span class=sr> for \(esc(label.title))</span></a></article>
        """
    }

    private func shot(_ result: ScreenResult) -> String {
        var picture = ""
        if let data = result.screenshotJPEG {
            let boxes = result.findings.enumerated().compactMap { index, finding -> String? in
                guard let f = finding.frame, result.width > 0, result.height > 0 else { return nil }
                func pct(_ value: Double, _ total: Double) -> String { String(format: "%.2f%%", value / total * 100) }
                return "<i style=\"left:\(pct(f.x, result.width));top:\(pct(f.y, result.height));"
                    + "width:\(pct(f.width, result.width));height:\(pct(f.height, result.height))\"><b>\(index + 1)</b></i>"
            }.joined()
            picture = "<div class=phone><img alt=\"\(esc(result.screen)), \(esc(result.configuration.title))\" "
                + "src=\"data:image/jpeg;base64,\(data.base64EncodedString())\">\(boxes)</div>"
        }
        let items = result.findings.map { finding in
            let labels = NutritionLabel.allCases.filter(finding.check.labels.contains).map(\.title)
            return "<li><strong>\(esc(finding.summary))</strong>"
                + (finding.element.map { "<br><code>\(esc($0))</code>" } ?? "")
                + "<br><span class=muted>\(esc(finding.check.title)) → "
                + "\(labels.isEmpty ? "general, no label" : esc(labels.joined(separator: ", ")))</span></li>"
        }.joined()
        return "<div class=shot><h3>\(esc(result.configuration.title))</h3>\(picture)"
            + (items.isEmpty ? "<p class=muted>No issues detected</p>" : "<ol>\(items)</ol>") + "</div>"
    }

    private func esc(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let css = """
    :root{color-scheme:light dark;--bg:#f6f7f9;--fg:#17202a;--muted:#55606d;--card:#fff;--line:#d5dae1;--bad:#b3261e;--ok:#175cd3}
    @media(prefers-color-scheme:dark){:root{--bg:#12161b;--fg:#edf0f4;--muted:#a9b4c0;--card:#1c2229;--line:#38414c;--bad:#ff9b92;--ok:#8ab8ff}}
    *{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:1rem/1.5 system-ui,sans-serif}
    main{max-width:72rem;margin:auto;padding:2.5rem 1.25rem}h1{margin:0;font-size:2rem}h2{margin:3rem 0 0}h3{margin:0;font-size:1rem}
    p{margin:.4rem 0}.muted{color:var(--muted)}.note{max-width:44rem;margin:1.25rem 0}a{color:var(--ok)}
    .cards{display:grid;grid-template-columns:repeat(auto-fill,minmax(17rem,1fr));gap:.75rem}
    .card{background:var(--card);border:1px solid var(--line);border-radius:.6rem;padding:1rem;font-size:.9rem}
    .status{font-weight:600;color:var(--muted)}.issuesFound .status{color:var(--bad)}.noIssuesDetected .status{color:var(--ok)}
    .claim{font-size:.75rem;font-weight:500;border:1px solid var(--line);border-radius:.3rem;padding:.1rem .35rem}
    .shots{display:grid;grid-template-columns:repeat(auto-fit,minmax(16rem,1fr));gap:1.5rem;margin-top:1rem}
    .phone{position:relative;max-width:18rem;margin:.6rem 0;border:1px solid var(--line);overflow:hidden}
    .phone img{display:block;width:100%}.phone i{position:absolute;border:2px solid #d92d20;background:#d92d201f}
    .phone b{position:absolute;left:0;top:0;background:#b3261e;color:#fff;font:600 .7rem/1.3 system-ui;padding:0 .3rem}
    ol{padding-left:1.4rem;font-size:.9rem}li{margin:.5rem 0;overflow-wrap:anywhere}
    .sr{position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%)}
    """
}
