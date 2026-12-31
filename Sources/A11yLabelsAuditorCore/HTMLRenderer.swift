import Foundation

extension Report {
    /// A single self-contained page: no scripts, no external assets.
    public func html() -> String {
        let cards = NutritionLabel.allCases.map(card).joined()
        var seen = Set<[String]>()
        let screenKeys = screens.map { [$0.task, $0.screen] }.filter { seen.insert($0).inserted }
        let anchors = Dictionary(uniqueKeysWithValues: screenKeys.enumerated().map { ($1, "screen-\($0 + 1)") })
        let sections = screenKeys.map { key in
            let results = screens.filter { [$0.task, $0.screen] == key }
            return "<section id=\"\(anchors[key] ?? "")\"><h2>\(esc(key[1]))</h2><p class=muted>Task: \(esc(key[0]))</p><div class=shots>"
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
        \(voiceOverWarning.map { "<p class=\"note alert\"><strong>VoiceOver needs a person.</strong> \(esc($0))</p>" } ?? "")\(coveredByBar.isEmpty ? "" : "<p class=note><strong>Not checked:</strong> contrast and cut-off text behind a floating bar. Scroll and check again. Results left out: \(esc(coveredByBar.joined(separator: " · "))).</p>")\(warnings.map { "<p class=note><strong>Check the screenshots:</strong> \(esc($0))</p>" }.joined())\(summary(anchors))<h2>By label</h2><div class=cards>\(cards)</div>\(sections)</main></body></html>
        """
    }

    /// Answers "what should I fix first?": one row per kind of problem, most clear failures first.
    private func summary(_ anchors: [[String]: String]) -> String {
        let issues = issues
        let screenCount = anchors.count
        let audited = "\(screenCount) \(screenCount == 1 ? "screen" : "screens") audited"
            + (incompleteScreens.isEmpty ? "" : ", \(incompleteScreens.count) not in every configuration")
        guard screenCount > 0 else {
            return "<section class=summary><h2>Summary</h2><p class=lead>No screen was audited.</p></section>"
        }
        guard !issues.isEmpty else {
            return "<section class=summary><h2>Summary</h2><p class=lead>No issues detected. \(audited).</p>\(reviewNote)</section>"
        }
        let new = comparison?.new ?? []
        let rows = Report.ranked(issues).map { check, found in
            let labels = NutritionLabel.allCases.filter(check.labels.contains).map(\.title).joined(separator: ", ")
            // Emoji and bare numbers are hard to locate, so show names with words when there are any.
            let all = found.compactMap(\.element)
            let names = all.filter { $0.contains(where: \.isLetter) } + all.filter { !$0.contains(where: \.isLetter) }
            let examples = names.prefix(3).map { "<code>\(esc($0))</code>" }.joined(separator: ", ")
            let more = names.count > 3 ? " and \(names.count - 3) more" : ""
            var seen = Set<String>()
            let links = found.flatMap { issue in issue.screens.map { [issue.task, $0] } }
                .compactMap { key in anchors[key].map { (key[1], $0) } }
                .filter { seen.insert($0.1).inserted }
                .map { "<a href=\"#\($0.1)\">\(esc($0.0))</a>" }.joined(separator: " · ")
            return """
            <tr><td><strong>\(esc(check.problem))</strong><br>\(esc(check.advice))\
            \(examples.isEmpty ? "" : "<br><span class=muted>For example: \(examples)\(more)</span>")</td>
            <td>\(countText(found))\(newText(new.filter { $0.check == check }.elementCount))</td><td>\(labels.isEmpty ? "No label" : esc(labels))</td><td>\(links)</td></tr>
            """
        }.joined()
        return """
        <section class=summary><h2>Summary</h2><p class=lead>\(countText(issues))\(comparison == nil ? "" : ", \(new.elementCount) new since the baseline"). \(audited).</p>
        <div class=scroll><table><thead><tr><th>What to fix, most failures first</th><th>Found</th>\
        <th>Label affected</th><th>Where</th></tr></thead><tbody>\(rows)</tbody></table></div>
        <p class=muted>The same problem on the same element counts once, even if it appears on several screens. \
        A near miss is contrast just below what Apple’s audit accepts.</p>\(reviewNote)</section>
        """
    }

    private var reviewNote: String {
        let doubtful = doubtful
        guard !doubtful.isEmpty else { return "" }
        let items = Finding.Doubt.allCases.compactMap { doubt -> String? in
            let found = doubtful.filter { $0.doubt == doubt }
            let titles = Check.allCases.filter { check in found.contains { $0.check == check } }.map(\.title)
            return found.isEmpty ? nil : "<li><strong>\(found.elementCount) \(esc(titles.joined(separator: ", "))):</strong> \(esc(doubt.explanation))</li>"
        }.joined()
        return "<p><strong>\(doubtful.elementCount) to review.</strong> These results may be wrong. They do not fail the test, "
            + "but a person has to look at them. Those with a known position have a dashed box on the screenshots.</p><ul>\(items)</ul>"
    }

    private func newText(_ count: Int) -> String {
        count == 0 ? "" : "<br><strong class=new>\(count) new</strong>"
    }

    private func countText(_ issues: [Issue]) -> String {
        let failures = issues.failureCount
        let nearMisses = issues.elementCount - failures
        var parts: [String] = []
        if failures > 0 { parts.append("\(failures) \(failures == 1 ? "issue" : "issues")") }
        if nearMisses > 0 { parts.append("\(nearMisses) near \(nearMisses == 1 ? "miss" : "misses")") }
        return parts.joined(separator: " and ")
    }

    private func card(_ label: NutritionLabel) -> String {
        let status = status(for: label)
        let text = switch status {
        case .issuesFound: "✕ \(countText(issues(for: label)))"
        case .needsReview: "? Doubtful results to review"
        case .noIssuesDetected: hasCoveredResults(for: label) ? "○ No issues detected, some results left out" : "○ No issues detected"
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
                return "<i\(finding.isDoubtful ? " class=doubt" : "") style=\"left:\(pct(f.x, result.width));top:\(pct(f.y, result.height));"
                    + "width:\(pct(f.width, result.width));height:\(pct(f.height, result.height))\"><b>\(index + 1)</b></i>"
            }.joined()
            picture = "<div class=phone><img alt=\"\(esc(result.screen)), \(esc(result.configuration.title))\" "
                + "src=\"data:image/jpeg;base64,\(data.base64EncodedString())\">\(boxes)</div>"
        }
        let items = result.findings.map { finding in
            let labels = NutritionLabel.allCases.filter(finding.check.labels.contains).map(\.title)
            let doubt: String? = switch finding.doubt {
            case .enoughContrast: String(format: " (to review: the screenshot shows %.1f:1)", finding.measuredContrast ?? 0)
            case .amount: " (to review: it is an amount)"
            case .noLocation: " (to review: no location)"
            case .emoji: " (to review: it is an emoji)"
            case .oldSystem: " (to review: no location, and before iOS 26 it is often wrong)"
            case nil: nil
            }
            return "<li><strong>\(esc(finding.summary))</strong>\(doubt ?? "")"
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
    .alert{border-left:4px solid var(--bad);padding:.2rem 0 .2rem 1rem}
    .cards{display:grid;grid-template-columns:repeat(auto-fill,minmax(17rem,1fr));gap:.75rem}
    .card{background:var(--card);border:1px solid var(--line);border-radius:.6rem;padding:1rem;font-size:.9rem}
    .status{font-weight:600;color:var(--muted)}.issuesFound .status{color:var(--bad)}.noIssuesDetected .status{color:var(--ok)}
    .claim{font-size:.75rem;font-weight:500;border:1px solid var(--line);border-radius:.3rem;padding:.1rem .35rem}
    .summary{margin:1.5rem 0 0}.summary h2{margin-top:0}.lead{font-size:1.15rem;font-weight:600}
    .scroll{overflow-x:auto;margin:.75rem 0}table{border-collapse:collapse;width:100%;min-width:44rem;font-size:.9rem}
    th,td{text-align:left;vertical-align:top;padding:.7rem 1rem .7rem 0;border-top:1px solid var(--line)}
    th{border-top:0;color:var(--muted);font-weight:500}td:first-child{width:50%}td:nth-child(2){min-width:7rem}
    .new{color:var(--bad)}.cards{margin-top:.75rem}
    .shots{display:grid;grid-template-columns:repeat(auto-fit,minmax(16rem,1fr));gap:1.5rem;margin-top:1rem}
    .phone{position:relative;max-width:18rem;margin:.6rem 0;border:1px solid var(--line);clip-path:inset(0 0 0 -1.25rem)}
    .phone img{display:block;width:100%}.phone i{position:absolute;border:2px solid #d92d20;background:#d92d201f}
    .phone b{position:absolute;right:100%;top:-2px;background:#b3261e;color:#fff;font:600 .7rem/1.3 system-ui;padding:0 .3rem}
    .phone .doubt{border:2px dashed #475467;background:none}.phone .doubt b{background:#475467}
    ol{padding-left:1.4rem;font-size:.9rem}li{margin:.5rem 0;overflow-wrap:anywhere}
    .sr{position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%)}
    """
}
