import Foundation

// Selection and toolbar geometry, in physical pixels with a top-left origin.
// It mirrors selection.h and the layout code in main.cpp.

public struct Point: Equatable, Sendable {
    public var x: Int, y: Int
    public init(_ x: Int, _ y: Int) { self.x = x; self.y = y }
}

public struct Box: Equatable, Sendable {
    public var left = 0, top = 0, right = 0, bottom = 0
    public init() {}
    public init(left: Int, top: Int, right: Int, bottom: Int) {
        self.left = left; self.top = top; self.right = right; self.bottom = bottom
    }
    public init(_ x: Int, _ y: Int, _ w: Int, _ h: Int) {
        self.init(left: x, top: y, right: x + w, bottom: y + h)
    }
    public var width: Int { right - left }
    public var height: Int { bottom - top }
    public var cgRect: CGRect { CGRect(x: left, y: top, width: width, height: height) }
    public func contains(_ p: Point) -> Bool { p.x >= left && p.x < right && p.y >= top && p.y < bottom }
    public func inflated(_ d: Int) -> Box { Box(left: left - d, top: top - d, right: right + d, bottom: bottom + d) }
    public func offset(_ dx: Int, _ dy: Int) -> Box { Box(left + dx, top + dy, width, height) }
    public func intersects(_ o: Box) -> Bool { left < o.right && o.left < right && top < o.bottom && o.top < bottom }
}

/// Clamp that tolerates an empty range by preferring the lower bound.
func fit(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(max(v, lo), max(lo, hi)) }

public struct Selection {
    public struct Drag: OptionSet {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let new: Drag = []
        public static let left = Drag(rawValue: 1), top = Drag(rawValue: 2)
        public static let right = Drag(rawValue: 4), bottom = Drag(rawValue: 8)
        public static let move = Drag(rawValue: 16), idle = Drag(rawValue: 32)
    }
    public var drag = Drag.idle
    public var pointer: Point
    public var r = Box()
    private var start: Point, before = Box()
    private let w: Int, h: Int

    public init(width: Int, height: Int, pointer: Point) {
        w = width; h = height; self.pointer = pointer; start = pointer
    }
    public var valid: Bool { r.width > 0 && r.height > 0 }
    public mutating func clear() { r = Box(); drag = .idle }
    public mutating func selectAll() { r = Box(0, 0, w, h) }

    public func hit(_ p: Point, _ d: Int) -> Drag {
        guard valid, r.inflated(d).contains(p) else { return .new }
        var edges = Drag.new
        if abs(p.x - r.left) <= d { edges.insert(.left) } else if abs(p.x - r.right) <= d { edges.insert(.right) }
        if abs(p.y - r.top) <= d { edges.insert(.top) } else if abs(p.y - r.bottom) <= d { edges.insert(.bottom) }
        return edges.isEmpty ? .move : edges
    }
    public mutating func begin(_ p: Point, _ d: Int) {
        drag = hit(p, d); pointer = p; start = p; before = r
        if drag == .new { r = Box() }
    }
    public mutating func shift(_ dx: Int, _ dy: Int) {
        r = r.offset(fit(dx, -r.left, w - r.right), fit(dy, -r.top, h - r.bottom))
    }
    public mutating func update(_ p: Point) {
        pointer = p
        if drag == .idle { return }
        if drag == .new {
            let x = fit(p.x, 0, w - 1), y = fit(p.y, 0, h - 1)
            let sx = fit(start.x, 0, w - 1), sy = fit(start.y, 0, h - 1)
            r = Box(left: min(sx, x), top: min(sy, y), right: max(sx, x) + 1, bottom: max(sy, y) + 1)
            return
        }
        r = before
        let dx = p.x - start.x, dy = p.y - start.y
        if drag == .move { shift(dx, dy); return }
        if drag.contains(.left) { r.left = fit(r.left + dx, 0, r.right - 1) }
        if drag.contains(.top) { r.top = fit(r.top + dy, 0, r.bottom - 1) }
        if drag.contains(.right) { r.right = fit(r.right + dx, r.left + 1, w) }
        if drag.contains(.bottom) { r.bottom = fit(r.bottom + dy, r.top + 1, h) }
    }
    public mutating func end(_ p: Point) {
        update(p)
        if r.width < 2 || r.height < 2 { r = Box() }
        drag = .idle
    }
}

public enum Action: Equatable {
    case none, copy, save, record, cancel
    case tool(Tool), extra(Int)
}
public enum Tool: Int, CaseIterable { case arrow = 1, box, mask, undo, text, number, pixelate, blur }

public struct Toolbar {
    public private(set) var bounds = Box()
    public let zoom: CGFloat

    public func px(_ n: Int) -> Int { Int(CGFloat(n) * zoom + 0.5) }

    public func hit(_ p: Point) -> Action {
        guard bounds.contains(p) else { return .none }
        let dx = p.x - bounds.left
        if dx < px(129) { return .copy }
        if dx < px(233) { return .save }
        if dx < px(353) { return .record }
        for tool in Tool.allCases.prefix(4) where dx < px(353 + 52 * tool.rawValue) { return .tool(tool) }
        return .cancel
    }

    /// Fit the whole strip, including margins, on the screen `m`.
    public init(selection r: Box, screen m: Box, scale: CGFloat) {
        let strip = 612, bar = 56, margin = 13, badge = 30, badgeGap = 7
        let rows = 2 * margin + bar + badgeGap + badge
        zoom = min(scale, CGFloat(m.width) / CGFloat(strip + 2 * margin), CGFloat(m.height) / CGFloat(3 * rows))
        let w = px(strip), h = px(bar)
        let gap = min(px(margin), (m.width - w) / 2, (m.height - h) / 2)
        let row = h + px(badgeGap) + px(badge)
        var y = r.bottom + gap
        if y + h > m.bottom - gap || (y + row > m.bottom && r.top - m.top >= gap + row) { y = r.top - h - gap }
        if y < m.top + gap { y = r.bottom - gap - h }
        bounds = Box(fit(r.right - w, m.left + gap, m.right - gap - w), fit(y, m.top + gap, m.bottom - h - gap), w, h)
    }

    /// Keep the badges outside the toolbar, in separate columns when they share a row.
    public func badges(selection r: Box, screen m: Box) -> (size: Box, audio: Box) {
        let t = bounds, gap = px(7), h = px(30), w = px(142)
        let above = t.top - gap - h, below = t.bottom + gap
        var useBelow = t.top >= r.bottom || (t.bottom > r.top && below + h <= m.bottom)
        if below + h > m.bottom { useBelow = false }
        if above < m.top { useBelow = true }
        let y = useBelow ? below : above
        var size = Box(fit(r.left, m.left, m.right - w), r.top - h - gap, w, h)
        if size.top < m.top || size.intersects(t) { size = Box(t.left, y, w, h) }
        let audio = Box(t.right - px(184), y, px(184), h)
        if size.inflated(gap).intersects(audio) { size = Box(t.left, y, w, h) }
        return (size, audio)
    }
}

public enum RecordingArea {
    public static func allowed(_ r: Box) -> Bool {
        let size = outputSize(r)
        return min(r.width, r.height, size.width, size.height) >= 32
    }

    /// At most 4096 pixels on a side and 4096 × 2160 in total, with even sides.
    public static func outputSize(_ r: Box) -> (width: Int, height: Int) {
        let w = Double(r.width), h = Double(r.height)
        let zoom = min(1, 4096 / w, 4096 / h, (4096 * 2160 / (w * h)).squareRoot())
        if zoom == 1 { return ((r.width + 1) & ~1, (r.height + 1) & ~1) }
        return (Int(w * zoom) & ~1, Int(h * zoom) & ~1)
    }

    /// H.264 needs even sides. Grow by one pixel inside the screen when possible.
    public static func even(_ r: Box, screenWidth: Int, screenHeight: Int) -> Box {
        func axis(_ lo: Int, _ hi: Int, _ limit: Int) -> (Int, Int) {
            if (hi - lo) % 2 == 0 { return (lo, hi) }
            if hi < limit { return (lo, hi + 1) }
            return lo > 0 ? (lo - 1, hi) : (lo, hi - 1)
        }
        let (left, right) = axis(r.left, r.right, screenWidth)
        let (top, bottom) = axis(r.top, r.bottom, screenHeight)
        return Box(left: left, top: top, right: right, bottom: bottom)
    }

    /// Where the recording bar goes: below, above, inside the top edge or beside the area.
    public static func controlOrigin(_ area: Box, screen m: Box, width: Int, height: Int, gap: Int) -> Point {
        var x = fit(area.right - width, m.left + gap, m.right - gap - width)
        var y = area.bottom + gap
        if y + height > m.bottom { y = area.top - gap - height }
        if y < m.top {
            y = m.top + gap
            if area.right + gap + width <= m.right { x = area.right + gap }
            else if area.left - gap - width >= m.left { x = area.left - gap - width }
        }
        return Point(x, y)
    }
}

/// The letter for a shortcut. Chinese input methods may report phonetic
/// symbols, so fall back to the physical ANSI key position.
public func shortcutLetter(_ characters: String?, keyCode: UInt16) -> Character? {
    if let c = characters?.lowercased().first, c.isASCII, c.isLetter { return c }
    return [0: "a", 1: "s", 6: "z", 8: "c", 15: "r", 17: "t", 45: "n", 35: "p", 31: "o", 37: "l", 2: "d", 13: "w", 46: "m"][keyCode]
}
