import AppKit

final class MetricGraphView: NSView {
    var color: NSColor = .systemBlue
    var history: [Double] = [] {
        didSet { needsDisplay = true }
    }
    var secondaryHistory: [Double] = [] {
        didSet { needsDisplay = true }
    }
    var secondaryColor: NSColor = Theme.temperature

    override var isFlipped: Bool { false }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 44) }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        NSColor.white.withAlphaComponent(0.06).setFill()
        NSBezierPath(roundedRect: b, xRadius: 4, yRadius: 4).fill()

        guard history.count > 1 else { return }
        let n = history.count
        let stepX = b.width / CGFloat(n - 1)

        func point(_ value: Double, _ i: Int, _ step: CGFloat) -> NSPoint {
            let v = max(0, min(100, value))
            return NSPoint(
                x: b.minX + CGFloat(i) * step,
                y: b.minY + CGFloat(v / 100) * (b.height - 2) + 1)
        }

        let path = NSBezierPath()
        path.move(to: point(history[0], 0, stepX))
        for i in 1..<n { path.line(to: point(history[i], i, stepX)) }

        color.setStroke()
        path.lineWidth = 1.5
        path.stroke()

        path.line(to: NSPoint(x: b.maxX, y: b.minY))
        path.line(to: NSPoint(x: b.minX, y: b.minY))
        path.close()
        color.withAlphaComponent(0.18).setFill()
        path.fill()

        guard secondaryHistory.count > 1 else { return }
        let m = secondaryHistory.count
        let secondaryStep = b.width / CGFloat(m - 1)
        let secondaryPath = NSBezierPath()
        secondaryPath.move(to: point(secondaryHistory[0], 0, secondaryStep))
        for i in 1..<m { secondaryPath.line(to: point(secondaryHistory[i], i, secondaryStep)) }
        secondaryPath.lineWidth = 1.5
        secondaryColor.setStroke()
        secondaryPath.stroke()
    }
}
