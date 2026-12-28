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
    /// Text in two colors gives the contrast of the clearest one, so a good result is a doubt, not a pass.
    public var contrast: Double? {
        let count = rgba.count / 4
        guard count >= 100 else { return nil }
        var histogram: [Int: Int] = [:]
        var luminances = [Double]()
        luminances.reserveCapacity(count)
        for index in stride(from: 0, to: count * 4, by: 4) {
            let (r, g, b) = (Int(rgba[index]), Int(rgba[index + 1]), Int(rgba[index + 2]))
            histogram[(r >> 3) << 10 | (g >> 3) << 5 | b >> 3, default: 0] += 1
            luminances.append(Self.linear[r] * 0.2126 + Self.linear[g] * 0.7152 + Self.linear[b] * 0.0722)
        }
        // The key breaks ties, so that the same pixels always give the same result.
        guard let common = histogram.max(by: { ($0.value, $0.key) < ($1.value, $1.key) })?.key else { return nil }
        func channel(_ shift: Int) -> Double { Self.linear[(common >> shift & 31) << 3 | 4] }
        let background = channel(10) * 0.2126 + channel(5) * 0.7152 + channel(0) * 0.0722
        luminances.sort()
        let skipped = count / 1000
        let sides = [luminances[skipped], luminances[count - 1 - skipped]]
            .map { (max($0, background) + 0.05) / (min($0, background) + 0.05) }
        // Darker and lighter than the background: one is the text and the other a picture behind it, or just a faint
        // edge or shadow. There is no telling which, so take the worst one that is clearly visible.
        return sides.filter { $0 >= 1.5 }.min() ?? sides.max()
    }

    private static let linear: [Double] = (0...255).map {
        let value = Double($0) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
}
