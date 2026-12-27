# A11yLabelsAuditor

**English** · [Español](README.es.md)

Find out which [Accessibility Nutrition Labels](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels) your iOS app is **not** ready to declare.

A11yLabelsAuditor walks through your app's common tasks in a UI test, audits every screen in light mode, dark mode and with large text, and produces a self-contained HTML report organised by App Store label. See [an example report](docs/example-report.html) (download it to open it).

> Automated checks can find problems. They cannot prove that an app supports a label, so the report never says that it does. It tells you what to verify by hand.

## Installation

In Xcode, choose **File > Add Package Dependencies**, enter the URL below and add the `A11yLabelsAuditor` product to your **UI test target** only. Requires iOS 17 and Xcode 16 or later.

```
https://github.com/drizztneko/A11yLabelsAuditor
```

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
- `claiming` lists the labels you declare. The test **fails if the audit contradicts one**, so it can guard them in CI.
- Contrast of emoji and content behind a floating tab bar are left out, because Apple's audit measures them misleadingly. Scroll and `check` again to cover hidden content.
- `ignore` drops known false positives: `ignore: { $0.check == .contrast && $0.element == "Logo" }`.
- The HTML and JSON reports are attached to the test result. To also write them to a folder from a simulator, set `TEST_RUNNER_A11Y_LABELS_OUTPUT=/some/folder` when calling `xcodebuild`.

## What is checked

| Label | Automated evidence |
|---|---|
| VoiceOver | Element detection, descriptions, traits |
| Voice Control | Element detection, descriptions |
| Larger Text | Dynamic Type support, clipped text at AX3 |
| Sufficient Contrast | Contrast in light and dark mode |
| Dark Interface | Screens that stay bright in dark mode |
| Differentiate Without Color Alone, Reduced Motion, Captions, Audio Descriptions | None: manual review only |

Most checks use Apple's `performAccessibilityAudit`. The dark mode check and the mapping to labels are this project's interpretation of Apple's criteria. Small hit regions are reported too, but do not count against any label.

## CI: prepare the simulator first

On a new simulator, a UI test can ask for dark mode and get no visible change (seen with Xcode 27.3 and iOS 27.3). A11yLabelsAuditor detects this and stops with an error rather than blaming your app. Changing the appearance with `simctl` before the test avoids it, which is what this script does:

```sh
Scripts/prepare-simulator.sh <device id>
```

## Development

```sh
swift test   # label mapping and report
Scripts/prepare-simulator.sh <device id>
xcodebuild test -project Demo/Demo.xcodeproj -scheme Demo -destination 'id=<device id>'
```

The demo app has a variant with planted accessibility bugs and a corrected one. The tests check that the first is caught and that the second comes out clean.

## License

[MIT](LICENSE) © Álvaro M. Romero Martínez. Not affiliated with Apple.
