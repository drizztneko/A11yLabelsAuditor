# A11yLabelsAuditor

**English** · [Español](README.es.md)

Find out which [Accessibility Nutrition Labels](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels) your iOS app is **not** ready to declare.

A11yLabelsAuditor walks through your app's common tasks in a UI test, audits every screen in light mode, dark mode and with large text, and produces a self-contained HTML report organised by App Store label. It opens with a summary of what to fix first. See [an example report](docs/example-report.html) (download it to open it) and [the same report for coding agents](docs/example-report.md).

![Sample report. First, a summary of six kinds of problem to fix. Then, a card for each App Store label with its result. Last, screenshots in light mode, dark mode and large text with each problem outlined and numbered.](docs/report.gif)

> Automated checks can find problems. They cannot prove that an app supports a label, so the report never says that it does. It tells you what to verify by hand.

## Installation

In Xcode, choose **File > Add Package Dependencies**, enter the URL below and add the `A11yLabelsAuditor` product to your **UI test target** only. Requires iOS 17 and Xcode 16 or later.

```
https://github.com/drizztneko/A11yLabelsAuditor
```

Use the rule **Up to Next Minor Version** from `0.2.0`. Before 1.0, a minor version can change how it is used; the [release notes](https://github.com/drizztneko/A11yLabelsAuditor/releases) say what.

## Usage

Describe a task in a UI test:

```swift
import A11yLabelsAuditor
import XCTest

final class AccessibilityLabelTests: XCTestCase {
    @MainActor
    func testLabels() throws {
        let audit = LabelAudit(name: "My App", claiming: [.voiceOver, .darkInterface])

        try audit.task("Add a habit") { step in
            try step.check("Habit list")
            step.app.buttons["add"].tap()
            try step.check("New habit")
        }

        try audit.finish(in: self)
    }
}
```

- The steps run once per configuration, each time from a fresh launch.
- `claiming` lists the labels you declare. The test **always fails if the audit contradicts one**.
- Contrast of emoji and content behind a floating tab bar are left out, because Apple's audit measures them misleadingly. Scroll and `check` again to cover hidden content.
- If your app draws its own floating bar, pass its buttons and contrast and cut-off text behind it are left out too. The report says how many results that hides: `LabelAudit(app: app, name: "My app", floatingBar: [app.buttons["Home"], app.buttons["Settings"]])`.
- The summary separates clear failures from near misses, which are contrast just below what Apple's audit accepts. Both make the test fail.
- Apple's audit sometimes reports low contrast where there is enough, such as on some glass buttons. If the screenshot shows at least 4.5:1, the result goes to a separate "to review" list with a dashed box. It does not fail the test, but the label is not shown as clean either: a person has to look. The clearest part of the element is what counts, so rows with several texts, text in two colors and gradients can end up there with a real problem. The same list takes amounts such as `-$238.05` that the audit calls unreadable, text that it reports without saying where, as on maps, and emoji that it calls cut off, which are often whole. Before iOS 26, it also takes text size results without a location, which the audit gives for lists that are fine: iOS 26 or later gives better results.
- The report warns when two screens look the same or a screen has a different navigation bar in each configuration, which usually means that a step did not get where it should. Apps that reopen where you left them are a common cause.
- Give each audit its own name: the report files are named after it, and a repeated name fails the test.
- `ignore` drops known false positives: `ignore: { $0.check == .contrast && $0.element == "Logo" }`.
- The reports are attached to the test result: HTML for people, Markdown for coding agents and JSON for other tools. To also write them to a folder from a simulator, set `TEST_RUNNER_A11Y_LABELS_OUTPUT=/some/folder` when calling `xcodebuild`.

## What makes the test fail

| `finish(in: self, …)` | The test fails if | Use it for |
|---|---|---|
| Nothing (`enforcing: .all`) | There is any issue | New or clean apps |
| `enforcing: .new(baseline: "main-baseline.json")` | There is an issue that is not in the baseline | Apps with existing issues |
| `enforcing: .none` | A claimed label is contradicted | Reading the report without blocking anything |

There is no maximum number of issues on purpose: a new, serious one could replace another that was fixed without anyone noticing.

### Apps with existing issues

Keep a baseline so that only **new** issues fail the test:

```swift
try audit.finish(in: self, enforcing: .new(baseline: "main-baseline.json"))
```

Record it once on a simulator with `TEST_RUNNER_A11Y_LABELS_RECORD=1`, review the file and commit it next to the test. Remove entries as you fix them. An issue is new if it appears on another screen, in another configuration or on more elements than recorded. Numbers in element names are ignored, so counters do not look like new issues. A baseline never excuses a claimed label.

Apple's audit finds some issues only on some runs. If the report says "No longer found" about one that is still there, add `"intermittent": true` to its entry by hand: the Markdown report lists it apart, and recording again keeps it. This never hides an issue that is not in the baseline, but the entry stays accepted until you remove it.

What it cannot see: if one element is fixed and another appears in the same place, and only a number tells them apart or neither has a name, it counts as the same issue. It is still listed under "Known issues" with its position.

With `.none`, the Markdown report says `NOT ENFORCED` when there are issues, so that a passing test is not mistaken for a clean result.

## Coding agents

[AGENTS.md](AGENTS.md) explains how to add the audit to an app, even one without UI tests, run it before each pull request and act on the result. Point your agent to it.

## What is checked

| Label | Automated evidence |
|---|---|
| VoiceOver | Element detection, descriptions, traits |
| Voice Control | Element detection, descriptions |
| Larger Text | Dynamic Type support, clipped text at AX3 |
| Sufficient Contrast | Contrast in light and dark mode |
| Dark Interface | Screens that stay bright in dark mode |
| Differentiate Without Color Alone, Reduced Motion, Captions, Audio Descriptions | None: manual review only |

Most checks use Apple's `performAccessibilityAudit`. The dark mode check and the mapping to labels are this project's interpretation of Apple's criteria. Small hit regions are reported too, but do not count against any label. Element detection usually gives no location, so it asks for a review instead of failing the test: go through those screens with VoiceOver.

## CI: prepare the simulator first

On a new simulator, a UI test can ask for dark mode and get no visible change (seen with Xcode 27.3 and iOS 27.3). A11yLabelsAuditor detects this and stops with an error rather than blaming your app. Changing the appearance with `simctl` before the test avoids it, which is what this script does:

```sh
Scripts/prepare-simulator.sh <device id>
```

A system alert, such as a permission request, covers the app and stays there for the next tests. A11yLabelsAuditor stops with an error that says which one. Give the permission first with `xcrun simctl privacy <device id> grant <service> <bundle id>`, or answer the alert in the test, the only way for notifications.

Apple's audit can also time out on a slow runner. A11yLabelsAuditor tries three times on each screen and then stops with an error that says so. It never counts a screen that could not be audited as clean.

## Development

```sh
swift test   # label mapping and report
Scripts/prepare-simulator.sh <device id>
xcodebuild test -project Demo/Demo.xcodeproj -scheme Demo -destination 'id=<device id>'
```

The demo app has a variant with planted accessibility bugs and a corrected one. The tests check that the first is caught and that the second comes out clean.

## Feedback

This is an early version, tried on few apps. If it reports something that is not a problem, misses one or is hard to add to your app, please [open an issue](https://github.com/drizztneko/A11yLabelsAuditor/issues/new/choose), in English or Spanish.

## License

[MIT](LICENSE) © Álvaro M. Romero Martínez. Not affiliated with Apple.
