import CoreGraphics

enum DockSide { case bottom, left, right }

/// Pure geometry for the picker. Screen rects use top-left-origin coordinates.
struct PickerLayout {
    static let pad: CGFloat = 10, gap: CGFloat = 8, header: CGFloat = 32
    let card: CGSize
    let columns: Int
    let rows: Int
    let count: Int

    /// Uses the largest cards that fit `available`, wrapping onto extra rows when needed.
    init(count: Int, available: CGSize) {
        let n = max(1, count)
        var width: CGFloat = 240
        while true {
            let height = Self.header + (width * 0.62).rounded()
            let cols = min(n, max(1, Int((available.width - 2 * Self.pad + Self.gap) / (width + Self.gap))))
            let rows = (n + cols - 1) / cols
            let total = 2 * Self.pad + CGFloat(rows) * (height + Self.gap) - Self.gap
            if total <= available.height || width <= 110 {
                card = CGSize(width: width, height: height)
                columns = cols; self.rows = rows; self.count = count
                return
            }
            width -= 10
        }
    }

    var size: CGSize {
        CGSize(width: 2 * Self.pad + CGFloat(columns) * (card.width + Self.gap) - Self.gap,
               height: 2 * Self.pad + CGFloat(rows) * (card.height + Self.gap) - Self.gap)
    }

    func frame(_ i: Int) -> CGRect {
        CGRect(x: Self.pad + CGFloat(i % columns) * (card.width + Self.gap),
               y: Self.pad + CGFloat(i / columns) * (card.height + Self.gap),
               width: card.width, height: card.height)
    }

    func index(at p: CGPoint) -> Int? { (0..<count).first { frame($0).contains(p) } }

    static func side(icon: CGRect, screen: CGRect) -> DockSide {
        let d: [(DockSide, CGFloat)] = [(.bottom, screen.maxY - icon.midY), (.left, icon.midX - screen.minX), (.right, screen.maxX - icon.midX)]
        return d.min { $0.1 < $1.1 }!.0
    }

    static func origin(size: CGSize, icon: CGRect, side: DockSide, screen: CGRect) -> CGPoint {
        var p: CGPoint
        switch side {
        case .bottom: p = CGPoint(x: icon.midX - size.width / 2, y: icon.minY - size.height - 14)
        case .left: p = CGPoint(x: icon.maxX + 14, y: icon.midY - size.height / 2)
        case .right: p = CGPoint(x: icon.minX - size.width - 14, y: icon.midY - size.height / 2)
        }
        p.x = max(screen.minX + 8, min(p.x, screen.maxX - size.width - 8))
        p.y = max(screen.minY + 8, min(p.y, screen.maxY - size.height - 8))
        return p
    }
}
