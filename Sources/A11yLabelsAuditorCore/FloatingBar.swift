import Foundation

extension Rect {
    var maxX: Double { x + width }
    var maxY: Double { y + height }

    func union(_ other: Rect) -> Rect {
        let left = min(x, other.x), top = min(y, other.y)
        return Rect(x: left, y: top, width: max(maxX, other.maxX) - left, height: max(maxY, other.maxY) - top)
    }

    /// What is covered by floating bars, given the frames of their buttons. Buttons on the same row are one bar.
    ///
    /// A bar that takes most of the width covers all of it, and up to the edge of the screen when it is next to it,
    /// because content also fades there. A lone button covers only itself.
    public static func floatingBars(buttons: [Rect], screen: Rect) -> [Rect] {
        var rows: [Rect] = []
        for button in buttons.sorted(by: { $0.y < $1.y }) {
            if let last = rows.last, button.y < last.maxY {
                rows[rows.count - 1] = last.union(button)
            } else {
                rows.append(button)
            }
        }
        return rows.map { row in
            guard row.width >= screen.width / 2 else { return row }
            var area = Rect(x: screen.x, y: row.y, width: screen.width, height: row.height)
            let margin = screen.height / 8
            if screen.maxY - row.maxY < margin { area = area.union(Rect(x: screen.x, y: screen.maxY, width: 0, height: 0)) }
            if row.y - screen.y < margin { area = area.union(Rect(x: screen.x, y: screen.y, width: 0, height: 0)) }
            return area
        }
    }
}
