import Foundation

extension Rect {
    var maxX: Double { x + width }
    var maxY: Double { y + height }

    func union(_ other: Rect) -> Rect {
        let left = min(x, other.x), top = min(y, other.y)
        return Rect(x: left, y: top, width: max(maxX, other.maxX) - left, height: max(maxY, other.maxY) - top)
    }

    /// What is covered by floating bars, given the frames of their buttons. Buttons on the same row are one bar,
    /// unless there is a gap of more than a third of the screen between them, where content can be seen.
    ///
    /// A bar that takes most of the width covers all of it, and up to the edge of the screen when it is next to it,
    /// because content also fades there. A lone button covers only itself.
    public static func floatingBars(buttons: [Rect], screen: Rect) -> [Rect] {
        var rows: [[Rect]] = []
        for button in buttons.sorted(by: { $0.y < $1.y }) {
            if let bottom = rows.last?.map(\.maxY).max(), button.y < bottom {
                rows[rows.count - 1].append(button)
            } else {
                rows.append([button])
            }
        }
        let bars = rows.flatMap { row in
            row.sorted { $0.x < $1.x }.reduce(into: [Rect]()) { bars, button in
                if let last = bars.last, button.x - last.maxX <= screen.width / 3 {
                    bars[bars.count - 1] = last.union(button)
                } else {
                    bars.append(button)
                }
            }
        }
        return bars.map { bar in
            guard bar.width >= screen.width / 2 else { return bar }
            var area = Rect(x: screen.x, y: bar.y, width: screen.width, height: bar.height)
            let margin = screen.height / 8
            if screen.maxY - bar.maxY < margin { area = area.union(Rect(x: screen.x, y: screen.maxY, width: 0, height: 0)) }
            if bar.y - screen.y < margin { area = area.union(Rect(x: screen.x, y: screen.y, width: 0, height: 0)) }
            return area
        }
    }
}
