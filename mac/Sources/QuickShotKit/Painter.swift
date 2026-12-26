import AppKit

public struct Mark {
    var label = ""
    var color = NSColor(srgbRed: 1, green: 83.0/255, blue: 63.0/255, alpha: 1)
    var stroke = 4
    public var kind: Tool
    public var a: Point, b: Point
    public init(kind: Tool, a: Point, b: Point) { self.kind = kind; self.a = a; self.b = b }
}

/// Draws the overlay and the recording bar into the current flipped
/// graphics context, in physical pixels.
struct Painter {
    static let mint = color(169, 217, 199), white = color(251, 249, 242), dim = color(188, 201, 201)
    static let ink = color(29, 45, 54), red = color(255, 139, 116)
    private static let mark = color(255, 83, 63)

    static func color(_ r: Int, _ g: Int, _ b: Int, _ a: Int = 255) -> NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: CGFloat(a) / 255)
    }

    let scale: CGFloat
    func px(_ n: Int) -> Int { Int(CGFloat(n) * scale + 0.5) }

    // MARK: Primitives

    private func fill(_ r: Box, _ radius: Int, _ color: NSColor) {
        color.setFill()
        if radius == 0 { r.cgRect.fill(using: .sourceOver); return }
        NSBezierPath(roundedRect: r.cgRect, xRadius: CGFloat(radius), yRadius: CGFloat(radius)).fill()
    }
    private func frame(_ r: Box, _ width: CGFloat, _ color: NSColor) {
        color.setStroke()
        let path = NSBezierPath(rect: r.cgRect)
        path.lineWidth = width
        path.stroke()
    }
    private func line(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat, _ color: NSColor) {
        color.setStroke()
        let path = NSBezierPath()
        path.move(to: a); path.line(to: b)
        path.lineWidth = width
        path.stroke()
    }
    private func dot(_ r: Box, _ color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: r.cgRect).fill()
    }
    /// One line of text, centred in `r`.
    private func text(_ r: Box, _ s: String, _ size: Int, _ color: NSColor, bold: Bool = false, mono: Bool = false) {
        let weight: NSFont.Weight = bold ? .semibold : .regular
        let font = mono ? NSFont.monospacedSystemFont(ofSize: CGFloat(size), weight: weight)
                        : NSFont.systemFont(ofSize: CGFloat(size), weight: weight)
        let string = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
        let bounds = string.size()
        string.draw(at: CGPoint(x: CGFloat(r.left) + (CGFloat(r.width) - bounds.width) / 2,
                                y: CGFloat(r.top) + (CGFloat(r.height) - bounds.height) / 2))
    }
    private func panel(_ r: Box, _ px: (Int) -> Int) {
        fill(r.inflated(px(3)).offset(0, px(2)), px(15), Self.color(12, 25, 31, 42))
        fill(r, px(12), Self.ink)
    }

    // MARK: Marks

    /// Marks use the same coordinates as `area`, which also clips them.
    func marks(_ list: [Mark], in area: Box, source: CGImage? = nil) {
        guard !list.isEmpty else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        area.cgRect.clip()
        for m in list.filter({ $0.kind != .mask }) + list.filter({ $0.kind == .mask }) {
            let r = Box(min(m.a.x, m.b.x), min(m.a.y, m.b.y), abs(m.a.x - m.b.x), abs(m.a.y - m.b.y))
            switch m.kind {
            case .arrow: arrow(from: CGPoint(x: m.a.x, y: m.a.y), to: CGPoint(x: m.b.x, y: m.b.y), mark: m)
            case .box: frame(r, CGFloat(m.stroke) * scale, m.color)
            case .text:
                let font = NSFont.boldSystemFont(ofSize: CGFloat(px(13 + 2 * m.stroke)))
                (m.label as NSString).draw(at: CGPoint(x: m.a.x, y: m.a.y), withAttributes: [.font: font, .foregroundColor: m.color])
            case .number:
                let radius = px(13 + 2 * m.stroke)
                let circle = Box(m.a.x - radius, m.a.y - radius, radius * 2, radius * 2)
                dot(circle, m.color)
                text(circle, m.label, radius, m.color == NSColor.white ? Self.ink : Self.white, bold: true)
            case .pixelate, .blur:
                let rect = r.cgRect.intersection(area.cgRect)
                if let source, !rect.isEmpty, let part = ImageTools.effect(source, rect: rect, blur: m.kind == .blur, scale: scale) {
                    NSImage(cgImage: part, size: rect.size).draw(in: rect, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
                } else { fill(r, 0, Self.ink) }
            case .mask: fill(Box(r.left, r.top, r.width + 1, r.height + 1), 0, Self.color(12, 17, 23))
            case .undo: break
            }
        }
    }
    private func arrow(from a: CGPoint, to b: CGPoint, mark: Mark) {
        let dx = b.x - a.x, dy = b.y - a.y, length = hypot(dx, dy)
        guard length >= 1 else { return }
        let width = CGFloat(mark.stroke) * scale, ux = dx / length, uy = dy / length
        let head = min(5 * width, length), half = head * 0.4
        let base = CGPoint(x: b.x - ux * head, y: b.y - uy * head)
        if length > head { line(a, CGPoint(x: base.x + ux, y: base.y + uy), width, mark.color) }
        mark.color.setFill()
        let path = NSBezierPath()
        path.move(to: b)
        path.line(to: CGPoint(x: base.x - uy * half, y: base.y + ux * half))
        path.line(to: CGPoint(x: base.x + uy * half, y: base.y - ux * half))
        path.close()
        path.fill()
    }

    // MARK: Selection overlay

    struct Overlay {
        var selection: Selection
        var screen: Box
        var marks: [Mark] = []
        var drawing = false
        var tool: Tool?
        var sound = Sound.silent
        /// Show the hint and guides only on the screen that holds the pointer.
        var pointerHere = true
        var source: CGImage?
        var countdown = 0
    }

    func overlay(_ o: Overlay) {
        let r = o.selection.r, m = o.screen
        let shade = Self.color(19, 32, 39, 106)
        guard o.selection.valid else {
            fill(m, 0, shade)
            if o.pointerHere { hint(o.selection.pointer, m) }
            return
        }
        for part in [Box(left: m.left, top: m.top, right: m.right, bottom: r.top),
                     Box(left: m.left, top: r.bottom, right: m.right, bottom: m.bottom),
                     Box(left: m.left, top: r.top, right: r.left, bottom: r.bottom),
                     Box(left: r.right, top: r.top, right: m.right, bottom: r.bottom)]
        where part.width > 0 && part.height > 0 { fill(part, 0, shade) }

        marks(o.marks, in: r, source: o.source)
        let outline = Box(r.left - 1, r.top - 1, r.width + 2, r.height + 2)
        frame(outline, 4 * scale, Self.color(20, 38, 44, 140))
        frame(outline, 2 * scale, Self.mint)
        let s = px(4)
        for x in [r.left, (r.left + r.right) / 2, r.right] {
            for y in [r.top, (r.top + r.bottom) / 2, r.bottom]
            where x == r.left || x == r.right || y == r.top || y == r.bottom {
                dot(Box(x - s, y - s, 2 * s, 2 * s), Self.white)
            }
        }
        let bar = Toolbar(selection: r, screen: m, scale: scale)
        let badges = bar.badges(selection: r, screen: m)
        let showTools = o.selection.drag == .idle && !o.drawing
        var size = badges.size
        if !showTools {
            let y = r.top >= m.top + bar.px(40) ? r.top - bar.px(40) : r.top + bar.px(9)
            size = Box(fit(r.left, m.left, m.right - size.width), y, size.width, size.height)
        }
        fill(size, bar.px(7), Self.ink)
        text(size, "\(r.width) × \(r.height) px", bar.px(14), Self.mint, bold: true, mono: true)
        guard showTools else { return }
        toolbar(bar, o)
        if o.countdown > 0 {
            let badge = Box(r.left + r.width/2 - px(36), r.top + r.height/2 - px(36), px(72), px(72))
            fill(badge, px(16), Self.ink)
            text(badge, String(o.countdown), px(34), Self.mint, bold: true)
        }
        let names = [UI.pick("Text","文字","文字"), "①", UI.pick("Pin","釘選","置顶"), "OCR", "•••"]
        for (i, button) in bar.extras(badges.audio).enumerated() {
            let active = (i == 0 && o.tool == .text) || (i == 1 && o.tool == .number) ||
                (i == 4 && (o.tool == .blur || o.tool == .pixelate))
            fill(button, bar.px(7), active ? Self.mint : Self.ink)
            text(button, names[i], bar.px(13), active ? Self.ink : Self.white, bold: true)
        }
        do {
            fill(badges.audio, bar.px(7), Self.ink)
            text(badges.audio, UI.audioBadge + o.sound.name, bar.px(13), Self.mint, bold: true)
        }
    }

    private func hint(_ p: Point, _ m: Box) {
        let x = (m.left + m.right - px(398)) / 2, y = m.top + px(37), h = px(54)
        let guide = Self.color(184, 230, 213, 155)
        let cx = CGFloat(p.x) + 0.5, cy = CGFloat(p.y) + 0.5
        line(CGPoint(x: cx, y: CGFloat(m.top)), CGPoint(x: cx, y: CGFloat(m.bottom)), 1, guide)
        line(CGPoint(x: CGFloat(m.left), y: cy), CGPoint(x: CGFloat(m.right), y: cy), 1, guide)
        panel(Box(x, y, px(398), h), px)
        dot(Box(x + px(17), y + px(22), px(10), px(10)), Self.red)
        text(Box(x + px(30), y, px(92), h), "QuickShot", px(16), Self.white, bold: true)
        text(Box(x + px(120), y, px(176), h), UI.select, px(14), Self.white)
        text(Box(x + px(298), y, px(92), h), UI.cancel, px(13), Self.dim)
    }

    private func toolbar(_ bar: Toolbar, _ o: Overlay) {
        let z = bar.px, x = bar.bounds.left, y = bar.bounds.top
        let hover = bar.hit(o.selection.pointer)
        let tile = { (a: Int, w: Int) in Box(x + z(a), y + z(7), z(w), z(42)) }
        let at = { (a: Int, b: Int) in CGPoint(x: x + z(a), y: y + z(b)) }
        let english = UI.current == .english
        let main = z(english ? 13 : 15), pen = 2 * bar.zoom

        panel(bar.bounds, z)
        fill(tile(7, 118), z(9), hover == .copy ? Self.color(199, 235, 219) : Self.mint)
        if hover == .save { fill(tile(132, 98), z(9), Self.color(59, 86, 88)) }
        if hover == .record { fill(tile(236, 114), z(9), Self.color(86, 66, 65)) }
        for offset in [233, 352, 561] {
            line(at(offset, 17), at(offset, 39), bar.zoom, Self.color(74, 93, 98))
        }
        for (tool, name) in zip(Tool.allCases, [UI.arrow, UI.box, UI.mask, UI.undo]) {
            let button = tile(303 + 52 * tool.rawValue, 48), active = o.tool == tool
            if hover == .tool(tool) || active { fill(button, z(8), Self.color(53, 79, 82)) }
            let color = active ? Self.mint : (tool == .undo && o.marks.isEmpty ? Self.dim : Self.white)
            text(Box(button.left, button.top, button.width, z(19)), ["↗","□","■","⌘Z"][tool.rawValue-1], z(13), color)
            text(Box(button.left, button.top + z(19), button.width, z(21)), name, z(english ? 11 : 13), color, bold: true)
        }
        if hover == .cancel { fill(tile(563, 42), z(9), Self.color(53, 79, 82)) }

        frame(Box(x + z(20), y + z(22), z(18), z(13)), pen, Self.ink)
        Self.ink.setStroke()
        let lens = NSBezierPath(ovalIn: Box(x + z(26), y + z(25), z(6), z(6)).cgRect)
        lens.lineWidth = pen
        lens.stroke()
        line(at(26, 19), at(32, 19), pen, Self.ink)
        text(tile(39, 43), UI.snap, main, Self.ink, bold: true)
        text(tile(80, 44), "Enter", z(12), Self.ink, mono: true)
        text(tile(138, 46), UI.saveButton, main, Self.white, bold: true)
        text(tile(184, 40), "⌘S", z(13), Self.dim, mono: true)
        dot(Box(x + z(254), y + z(22), z(12), z(12)), Self.red)
        text(tile(270, 56), UI.record, main, Self.white, bold: true)
        text(tile(325, 21), "R", z(14), Self.dim, mono: true)
        line(at(578, 22), at(590, 34), pen, Self.dim)
        line(at(578, 34), at(590, 22), pen, Self.dim)
    }

    // MARK: Recording bar

    enum BarState: Equatable { case starting, running(ms: Int), paused(ms: Int), saving(ms: Int) }
    static let barSize = (width: 279, height: 48)
    static let pauseStart = 122, stopStart = 190

    func recordingBar(_ state: BarState, peak: Float = 0, minutes: Int? = nil) {
        let cell = { (x: Int, w: Int) in Box(px(x), 0, px(w), px(Self.barSize.height)) }
        fill(Box(0, 0, px(Self.barSize.width), px(Self.barSize.height)), px(11), Self.ink)
        let ms: Int, paused: Bool
        switch state {
        case .starting:
            text(cell(0, 190), UI.starting, px(14), Self.dim)
            text(cell(Self.stopStart, 82), UI.stop, px(14), Self.red, bold: true)
            return
        case .running(let t), .saving(let t): (ms, paused) = (t, false)
        case .paused(let t): (ms, paused) = (t, true)
        }
        let s = ms / 1000
        dot(Box(px(15), px(19), px(10), px(10)), paused ? Self.dim : Self.red)
        text(Box(px(29),0,px(88),px(32)), String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60), px(16), Self.white, bold: true, mono: true)
        if let minutes { text(Box(px(6),px(26),px(75),px(18)), "~\(minutes) min", px(11), Self.dim) }
        if !paused && peak > 0 { fill(Box(px(82),px(32),px(max(2,Int(33 * peak))),px(6)), 0, peak > 0.92 ? Self.red : Self.mint) }
        if case .saving = state { text(cell(119, 155), UI.saving, px(14), Self.dim); return }
        fill(Box(px(Self.pauseStart), px(6), px(61), px(36)), px(8), Self.color(46, 65, 73))
        text(cell(Self.pauseStart, 61), paused ? UI.resume : UI.pause, px(13), Self.white, bold: true)
        fill(Box(px(Self.stopStart), px(6), px(82), px(36)), px(8), Self.red)
        text(cell(Self.stopStart, 82), UI.stopButton, px(14), Self.ink, bold: true)
    }
}
