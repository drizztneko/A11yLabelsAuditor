/// The Accessibility Nutrition Labels an app can declare in App Store Connect.
public enum NutritionLabel: String, CaseIterable, Codable, Sendable {
    // Same order in which Apple recommends evaluating them.
    case voiceOver
    case voiceControl
    case largerText
    case darkInterface
    case differentiateWithoutColor
    case sufficientContrast
    case reducedMotion
    case captions
    case audioDescriptions

    public var title: String {
        switch self {
        case .voiceOver: "VoiceOver"
        case .voiceControl: "Voice Control"
        case .largerText: "Larger Text"
        case .darkInterface: "Dark Interface"
        case .differentiateWithoutColor: "Differentiate Without Color Alone"
        case .sufficientContrast: "Sufficient Contrast"
        case .reducedMotion: "Reduced Motion"
        case .captions: "Captions"
        case .audioDescriptions: "Audio Descriptions"
        }
    }

    /// What a person still has to verify, whatever the automated result says.
    public var manualCheck: String {
        switch self {
        case .voiceOver:
            "Complete every common task using only VoiceOver. Check that labels are accurate and the reading order makes sense."
        case .voiceControl:
            "Complete every common task by voice. Say “Show names” and check that names match the visible text."
        case .largerText:
            "Read each screen at 200% or more. Look for overlapping or severely truncated text."
        case .darkInterface:
            "Look for bright flashes during transitions and while content loads."
        case .differentiateWithoutColor:
            "Turn on the Grayscale color filter and check that no information is lost."
        case .sufficientContrast:
            "Repeat with Bold Text, Increase Contrast and Reduce Transparency on. Include icons and controls."
        case .reducedMotion:
            "Turn on Reduce Motion and check that scaling, spinning and parallax effects stop or change."
        case .captions:
            "Check that all video and audio-only content has accurate captions."
        case .audioDescriptions:
            "Check that video content offers audio descriptions."
        }
    }

    public var criteriaURL: String {
        let page = switch self {
        case .voiceOver: "voiceover"
        case .voiceControl: "voice-control"
        case .largerText: "larger-text"
        case .darkInterface: "dark-interface"
        case .differentiateWithoutColor: "differentiate-without-color-alone"
        case .sufficientContrast: "sufficient-contrast"
        case .reducedMotion: "reduced-motion"
        case .captions: "captions"
        case .audioDescriptions: "audio-descriptions"
        }
        return "https://developer.apple.com/help/app-store-connect/manage-app-accessibility/\(page)-evaluation-criteria"
    }

    /// Automated checks that can produce evidence against this label. Empty means manual review only.
    public var checks: Set<Check> {
        Set(Check.allCases.filter { $0.labels.contains(self) })
    }
}

/// An automated check. All but `brightInDarkMode` come from Apple's `performAccessibilityAudit`.
public enum Check: String, CaseIterable, Codable, Sendable {
    case contrast
    case elementDetection
    case hitRegion
    case elementDescription
    case dynamicType
    case textClipped
    case trait
    case brightInDarkMode

    public var title: String {
        switch self {
        case .contrast: "Contrast"
        case .elementDetection: "Element detection"
        case .hitRegion: "Hit region"
        case .elementDescription: "Element description"
        case .dynamicType: "Dynamic Type"
        case .textClipped: "Clipped text"
        case .trait: "Traits"
        case .brightInDarkMode: "Bright screen in dark mode"
        }
    }

    /// The problem in plain words, for the report summary.
    public var problem: String {
        switch self {
        case .contrast: "Text is hard to read against its background"
        case .elementDetection: "Content may be invisible to assistive technologies"
        case .hitRegion: "Controls are too small to tap comfortably"
        case .elementDescription: "Elements have no useful name"
        case .dynamicType: "Text does not fully follow the user’s text size"
        case .textClipped: "Text is cut off at large sizes"
        case .trait: "Elements announce the wrong role or state"
        case .brightInDarkMode: "Screens stay bright in dark mode"
        }
    }

    public var advice: String {
        switch self {
        case .contrast: "Aim for a contrast ratio of at least 4.5:1. A color shared by several elements may fix many at once."
        case .elementDetection: "Expose the content as an accessibility element, or use real text instead of drawn text."
        case .hitRegion: "Make the tappable area at least 44 × 44 points."
        case .elementDescription: "Add a short accessibility label that says what the element does."
        case .dynamicType: "Use text styles such as .body instead of fixed sizes, and avoid limiting the size range."
        case .textClipped: "Let text wrap and containers grow. Avoid fixed heights and single-line limits."
        case .trait: "Use standard controls, or set the matching accessibility traits."
        case .brightInDarkMode: "Use system or asset colors that adapt to dark mode."
        }
    }

    /// Labels a failure counts against. `hitRegion` is reported but maps to none:
    /// Apple's published criteria do not tie a minimum target size to a label.
    public var labels: Set<NutritionLabel> {
        switch self {
        case .contrast: [.sufficientContrast]
        case .elementDetection, .elementDescription: [.voiceOver, .voiceControl]
        case .trait: [.voiceOver]
        case .dynamicType, .textClipped: [.largerText]
        case .brightInDarkMode: [.darkInterface]
        case .hitRegion: []
        }
    }
}
