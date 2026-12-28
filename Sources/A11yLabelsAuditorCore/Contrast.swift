import Foundation

/// The pixels of one element, to measure its contrast without relying on Apple's audit.
public struct PixelArea: Sendable {
    /// sRGB, four bytes per pixel. The fourth is ignored.
    public var rgba: [UInt8]

    public init(rgba: [UInt8]) {
        self.rgba = rgba
    }

    /// Contrast between the most common color, taken as the background, and the text, taken as the color farthest from it.
    /// `nil` when there are too few pixels to tell.
    ///
    /// The farthest 0.1% of the pixels is skipped, so that noise does not pass for text.
    /// Several texts, text in two colors or a gradient give the contrast of the clearest part, so a good result is
    /// a doubt, not a pass.
    public var contrast: Double? {
        let count = rgba.count / 4
        guard count >= 100 else { return nil }
        var groups: [Int: (count: Int, luminance: Double)] = [:]
        var luminances = [Double]()
        luminances.reserveCapacity(count)
        for index in stride(from: 0, to: count * 4, by: 4) {
            let (r, g, b) = (Int(rgba[index]), Int(rgba[index + 1]), Int(rgba[index + 2]))
            let luminance = Self.linear[r] * 0.2126 + Self.linear[g] * 0.7152 + Self.linear[b] * 0.0722
            // Similar colors together, but with their real luminance: rounding it could turn a failure into a pass.
            let old = groups[(r >> 3) << 10 | (g >> 3) << 5 | b >> 3] ?? (0, 0)
            groups[(r >> 3) << 10 | (g >> 3) << 5 | b >> 3] = (old.count + 1, old.luminance + luminance)
            luminances.append(luminance)
        }
        // The key breaks ties, so that the same pixels always give the same result.
        guard let common = groups.max(by: { ($0.value.count, $0.key) < ($1.value.count, $1.key) })?.value else { return nil }
        let background = common.luminance / Double(common.count)
        luminances.sort()
        let skipped = count / 1000
        let sides = [luminances[skipped], luminances[count - 1 - skipped]]
            .map { (max($0, background) + 0.05) / (min($0, background) + 0.05) }
        // Darker and lighter than the background: one is the text and the other a picture behind it, or just a faint
        // edge or shadow. There is no telling which, so take the worst one that is clearly visible.
        return sides.filter { $0 >= 1.2 }.min() ?? sides.max()
    }

    /// Whether the content changed between two screenshots, so that measuring it would say nothing.
    public func isSame(as other: PixelArea) -> Bool {
        guard rgba.count == other.rgba.count else { return false }
        let different = zip(rgba, other.rgba).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 12 ? 1 : 0) }
        return Double(different) <= Double(rgba.count) * 0.001
    }

    private static let linear: [Double] = (0...255).map {
        let value = Double($0) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
}
