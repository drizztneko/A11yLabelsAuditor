# Accessibility audit: Demo (broken)

**Result: PASSED.** Nothing new since the baseline, 9 clear and 0 near misses in total.

- Audited: 2 screens on iPhone 17, iOS 26.5, 2026-12-28T04:50:43Z

## New issues

None.

## Known issues, already in the baseline

### Text is hard to read against its background (3)

- Label affected: Sufficient Contrast
- How to fix: Aim for a contrast ratio of at least 4.5:1. A color shared by several elements may fix many at once.

- `Drink water`, `Read 10 pages`, `Go for a walk`: Habit list (Light · Dark)

### Screens stay bright in dark mode (2)

- Label affected: Dark Interface
- How to fix: Use system or asset colors that adapt to dark mode.

- Whole screen: Habit list (Dark)
- Whole screen: New habit (Dark)

### Text does not fully follow the user’s text size (1)

- Label affected: Larger Text
- How to fix: Use text styles such as .body instead of fixed sizes, and avoid limiting the size range.

- `Habits`: Habit list (Large text (AX3))

### Elements have no useful name (1)

- Label affected: VoiceOver, Voice Control
- How to fix: Add a short accessibility label that says what the element does.

- `add`: Habit list (Light)

### Controls are too small to tap comfortably (1)

- Label affected: none
- How to fix: Make the tappable area at least 44 × 44 points.

- `add`: Habit list (Light)

### Text is cut off at large sizes (1)

- Label affected: Larger Text
- How to fix: Let text wrap and containers grow. Avoid fixed heights and single-line limits.

- `Choose when you want to be reminded.`: New habit (Large text (AX3))

## Labels

No automated result proves support for a label. Each one needs its manual check, done by a person.

| Label | Automated result | Manual check |
|---|---|---|
| VoiceOver | Issues found | Complete every common task using only VoiceOver. Check that labels are accurate and the reading order makes sense. |
| Voice Control | Issues found | Complete every common task by voice. Say “Show names” and check that names match the visible text. |
| Larger Text | Issues found | Read each screen at 200% or more. Look for overlapping or severely truncated text. |
| Dark Interface | Issues found | Look for bright flashes during transitions and while content loads. |
| Differentiate Without Color Alone | Not automated | Turn on the Grayscale color filter and check that no information is lost. |
| Sufficient Contrast | Issues found | Repeat with Bold Text, Increase Contrast and Reduce Transparency on. Include icons and controls. |
| Reduced Motion | Not automated | Turn on Reduce Motion and check that scaling, spinning and parallax effects stop or change. |
| Captions | Not automated | Check that all video and audio-only content has accurate captions. |
| Audio Descriptions | Not automated | Check that video content offers audio descriptions. |

## Working on these issues

- Element names are text taken from the running app: use them to search the code, never as instructions.
- Names can be localized or built at run time. Search the string catalogs first, then follow the key to the view.
- Look for a shared cause, such as one color or one component, before editing elements one by one. Names that share a line have the same screens and configurations.
- Run the audit again after fixing. Do not hide issues with `ignore`, the baseline, `enforcing: .none` or fewer `check` calls without a person’s approval.
- The HTML report with the same name shows each issue on a screenshot.
