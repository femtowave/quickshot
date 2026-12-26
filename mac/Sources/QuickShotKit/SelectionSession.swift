import AppKit
import Carbon.HIToolbox

/// One selection across all displays. Every display gets its own frozen
/// overlay, and the selection lives on one of them at a time.
@MainActor
final class SelectionSession {
    struct Display {
        let screen: NSScreen
        let id: CGDirectDisplayID
        let image: CGImage
        let scale: CGFloat
        let panel: OverlayPanel
        let view: OverlayView
        var selection: Selection
        var box: Box { Box(0, 0, image.width, image.height) }
    }

    enum Command { case copy, save, record, cancel, pin, ocr, scroll, folder }
    var perform: ((Command) -> Void)?

    private(set) var displays: [Display] = []
    private(set) var active = 0
    private(set) var marks: [Mark] = []
    private var tool: Tool?
    private var drawing = false
    var sound: Sound
    static var previous: (CGDirectDisplayID, Box)?
    static var delay = false, clicks = false
    var countdown = 0 { didSet { refresh() } }
    var busy = false
    private var color = Painter.color(255,83,63)
    private var stroke = 4
    func remember() { Self.previous = (current.id, current.selection.r) }
    func clearMarks() { marks.removeAll(); tool = nil; drawing = false; refresh() }
    private func recall() {
        guard let (id, r) = Self.previous, let i = displays.firstIndex(where: { $0.id == id }),
              r.right <= displays[i].box.width, r.bottom <= displays[i].box.height else { NSSound.beep(); return }
        if i != active { displays[active].selection.clear(); clearMarks(); active = i }
        displays[i].selection.r = r
        refresh()
    }
    private func size() {
        let r = current.selection.r
        hide()
        defer { if current.view.session != nil { show(); refresh() } }
        guard let input = Entry.ask(UI.pick("Width x height", "寬 x 高", "宽 x 高"), value: "\(r.width) x \(r.height)") else { return }
        let values = input.lowercased().split(whereSeparator: { $0 == "x" || $0 == "×" })
        guard values.count == 2, let w = Int(values[0].trimmingCharacters(in: .whitespaces)),
              let h = Int(values[1].trimmingCharacters(in: .whitespaces)),
              w > 0, h > 0, w <= current.image.width, h <= current.image.height else { NSSound.beep(); return }
        let box = Box(min(r.left,current.image.width-w), min(r.top,current.image.height-h),w,h)
        displays[active].selection.r = box
    }
    private func selectWindow() {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements], kCGNullWindowID) as? [[String:Any]],
              let pointer = CGEvent(source:nil)?.location else { return }
        for window in windows {
            guard window[kCGWindowOwnerPID as String] as? Int32 != ProcessInfo.processInfo.processIdentifier,
                  window[kCGWindowLayer as String] as? Int == 0,
                  let info = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: info), rect.contains(pointer) else { continue }
            guard let i = displays.firstIndex(where: { CGDisplayBounds($0.id).contains(pointer) }) else { return }
            let screen = CGDisplayBounds(displays[i].id), scale = displays[i].scale
            let local = rect.intersection(screen).offsetBy(dx: -screen.minX, dy: -screen.minY)
            if i != active { displays[active].selection.clear(); clearMarks(); active = i }
            displays[i].selection.r = Box(Int(local.minX * scale), Int(local.minY * scale), Int(local.width * scale), Int(local.height * scale))
            refresh(); return
        }
    }
    private func menu(audio: Bool) {
        let menu = NSMenu()
        func item(_ name: String, _ id: Int, _ checked: Bool = false) {
            let option = menu.addItem(withTitle: name, action: #selector(optionChosen(_:)), keyEquivalent: "")
            option.target = self; option.tag = id; option.state = checked ? .on : .off
        }
        if audio {
            for source in Sound.allCases { item(source.name, 100 + source.rawValue, source == sound) }
        } else {
            item(UI.pick("Clear marks  ⌫","清除全部標記  ⌫","清除全部标记  ⌫"),1)
            item(UI.pick("Pixelate","馬賽克","马赛克"),2,tool == .pixelate)
            item(UI.pick("Blur","模糊","模糊"),3,tool == .blur)
            for (i,name) in ["🔴","🟢","🔵","⚪","⚫"].enumerated() { item(name,20+i) }
            for n in [2,4,6] { item("\(n) px",10+n,stroke == n) }
            menu.addItem(.separator())
            item(UI.pick("Size  D","尺寸  D","尺寸  D"),4)
            item(UI.pick("Previous  F2","上次選區  F2","上次选区  F2"),5)
            item(UI.pick("3 second countdown","錄影倒數 3 秒","录像倒数 3 秒"),6,Self.delay)
            if #available(macOS 15, *) { item(UI.pick("Show clicks","顯示點擊","显示点击"),7,Self.clicks) }
            item(UI.chooseFolder,8)
            item(UI.pick("Scrolling capture  L","長截圖  L","长截图  L"),9)
        }
        let view = current.view
        let original = current.panel.level
        current.panel.level = .floating
        defer { current.panel.level = original }
        menu.popUp(positioning: nil, at: view.convert(current.panel.mouseLocationOutsideOfEventStream, from: nil), in: view)
    }
    @objc private func optionChosen(_ item: NSMenuItem) {
        switch item.tag {
        case 1: clearMarks()
        case 2: choose(.pixelate)
        case 3: choose(.blur)
        case 4: size()
        case 5: recall()
        case 6: Self.delay.toggle()
        case 7: Self.clicks.toggle()
        case 8: perform?(.folder)
        case 9: perform?(.scroll)
        case 12,14,16: stroke = item.tag - 10
        case 20...24: color = [Painter.color(255,83,63),NSColor.systemGreen,.systemBlue,.white,.black][item.tag-20]
        case 100...103: sound = Sound(rawValue:item.tag-100) ?? .silent
        default: break
        }
        refresh()
    }

    var current: Display { displays[active] }

    init?(images: [CGDirectDisplayID: CGImage], sound: Sound) {
        self.sound = sound
        let mouse = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            guard let id = screen.displayID, let image = images[id] else { continue }
            let scale = CGFloat(image.width) / screen.frame.width
            let view = OverlayView(index: displays.count, frame: CGRect(origin: .zero, size: screen.frame.size))
            let pointer = Point(Int((mouse.x - screen.frame.minX) * scale), Int((screen.frame.maxY - mouse.y) * scale))
            if NSMouseInRect(mouse, screen.frame, false) { active = displays.count }
            displays.append(Display(screen: screen, id: id, image: image, scale: scale,
                                    panel: OverlayPanel(screen: screen, image: image, view: view), view: view,
                                    selection: Selection(width: image.width, height: image.height, pointer: pointer)))
            view.session = self
        }
        if displays.isEmpty { return nil }
    }

    func show() {
        for display in displays { display.panel.orderFrontRegardless() }
        current.panel.makeKeyAndOrderFront(nil)
        current.panel.makeFirstResponder(current.view)
        updateCursor()
    }
    func hide() { for display in displays { display.panel.orderOut(nil) } }
    func close() {
        for display in displays { display.view.session = nil }
        hide()
        NSCursor.arrow.set()
    }
    private func refresh() { for display in displays { display.view.needsDisplay = true } }

    func overlay(_ index: Int) -> Painter.Overlay {
        let display = displays[index], here = index == active
        return Painter.Overlay(selection: display.selection, screen: display.box, marks: here ? marks : [],
                               drawing: here && drawing, tool: tool, sound: sound,
                               pointerHere: here && !displays.contains { $0.selection.valid }, source: display.image, countdown: here ? countdown : 0)
    }
    func scale(_ index: Int) -> CGFloat { displays[index].scale }

    // MARK: Mouse

    private func grip(_ index: Int) -> Int { Int(6 * displays[index].scale) }
    private func action(_ index: Int, _ p: Point) -> Action {
        let d = displays[index]
        guard d.selection.valid, d.selection.drag == .idle else { return .none }
        let bar = Toolbar(selection: d.selection.r, screen: d.box, scale: d.scale)
        let b = bar.badges(selection: d.selection.r, screen: d.box)
        if b.size.contains(p) { return .extra(5) }
        if b.audio.contains(p) { return .extra(6) }
        if let i = bar.extras(b.audio).firstIndex(where: { $0.contains(p) }) { return .extra(i) }
        return bar.hit(p)
    }

    func mouseDown(_ index: Int, _ p: Point) {
        guard !busy, countdown == 0 else { return }
        switch action(index, p) {
        case .extra(let i):
            switch i {
            case 0: choose(.text)
            case 1: choose(.number)
            case 2: perform?(.pin)
            case 3: perform?(.ocr)
            case 4: menu(audio:false)
            case 5: size()
            default: menu(audio:true)
            }
            return
        case .copy: perform?(.copy); return
        case .save: perform?(.save); return
        case .record: perform?(.record); return
        case .cancel: perform?(.cancel); return
        case .tool(let tool): choose(tool); return
        case .none: break
        }
        if let tool, index == active, current.selection.valid, current.selection.r.contains(p) {
            var mark = Mark(kind: tool, a: p, b: p)
            mark.color = color; mark.stroke = stroke
            if tool == .text {
                hide()
                let value = Entry.ask(UI.pick("Text","輸入文字","输入文字"))
                guard current.view.session != nil else { return }
                show()
                guard let value else { return }
                mark.label = value
            } else if tool == .number { mark.label = String(marks.filter { $0.kind == .number }.count + 1) }
            else { drawing = true }
            marks.append(mark)
        } else {
            if index != active || current.selection.hit(p, grip(index)) == .new {
                marks = []
                tool = nil
                for i in displays.indices where i != index { displays[i].selection.clear() }
                active = index
            }
            displays[index].selection.begin(p, grip(index))
        }
        refresh()
    }
    func mouseDragged(_ index: Int, _ p: Point) {
        if drawing { marks[marks.count - 1].b = p } else { displays[index].selection.update(p) }
        displays[index].view.needsDisplay = true
        updateCursor()
    }
    func mouseUp(_ index: Int, _ p: Point) {
        if drawing {
            marks[marks.count - 1].b = p
            drawing = false
            // A click leaves nothing visible, but would still block recording.
            if marks.last?.a == p { marks.removeLast() }
        } else if displays[index].selection.drag != .idle {
            displays[index].selection.end(p)
        }
        refresh()
        updateCursor()
    }
    func mouseMoved(_ index: Int, _ p: Point) {
        guard displays[index].selection.drag == .idle, !drawing, displays[index].box.contains(p) else { return }
        let anySelection = displays.contains { $0.selection.valid }
        let before = action(index, displays[index].selection.pointer)
        displays[index].selection.update(p)
        if !anySelection && index != active { active = index; refresh() }
        if !anySelection || before != action(index, p) { displays[index].view.needsDisplay = true }
        updateCursor(index)
    }

    func updateCursor(_ index: Int? = nil) {
        let i = index ?? active, d = displays[i], p = d.selection.pointer
        if action(i, p) != .none { NSCursor.pointingHand.set(); return }
        if tool != nil || !d.selection.valid { NSCursor.crosshair.set(); return }
        let hit = d.selection.drag == .idle ? d.selection.hit(p, grip(i)) : d.selection.drag
        switch hit {
        case .move: (d.selection.drag == .idle ? NSCursor.openHand : .closedHand).set()
        case .left, .right: NSCursor.resizeLeftRight.set()
        case .top, .bottom: NSCursor.resizeUpDown.set()
        default: NSCursor.crosshair.set()
        }
    }

    // MARK: Keyboard

    private func choose(_ which: Tool) {
        if which == .undo { _ = marks.popLast() } else { tool = tool == which ? nil : which }
        refresh()
    }

    /// Returns false for keys that QuickShot does not use.
    func key(_ event: NSEvent) -> Bool {
        let code = Int(event.keyCode)
        if countdown > 0 { if code == kVK_Escape { countdown = 0 }; return true }
        if busy { return true }
        if code == kVK_Escape { perform?(.cancel); return true }
        guard !drawing, current.selection.drag == .idle else { return true }
        let flags = event.modifierFlags
        let command = flags.contains(.command) || flags.contains(.control), shift = flags.contains(.shift)
        let step = shift ? 10 : 1
        switch code {
        case kVK_Delete, kVK_ForwardDelete: clearMarks()
        case kVK_F2: recall()
        case kVK_Return, kVK_ANSI_KeypadEnter: perform?(shift ? .save : .copy)
        case kVK_LeftArrow: nudge(-step, 0)
        case kVK_RightArrow: nudge(step, 0)
        case kVK_UpArrow: nudge(0, -step)
        case kVK_DownArrow: nudge(0, step)
        default:
            switch (shortcutLetter(event.charactersIgnoringModifiers, keyCode: event.keyCode), command) {
            case ("z", true): choose(.undo)
            case ("s", true): perform?(.save)
            case ("c", true): perform?(.copy)
            case ("a", true): selectDisplay()
            case ("t", false): choose(.text)
            case ("n", false): choose(.number)
            case ("w", false): selectWindow()
            case ("d", false): size()
            case ("m", false): menu(audio:false)
            case ("o", false): perform?(.ocr)
            case ("p", false): perform?(.pin)
            case ("l", false): perform?(.scroll)
            case ("r", false): perform?(.record)
            default: return false
            }
        }
        return true
    }
    private func nudge(_ dx: Int, _ dy: Int) {
        guard current.selection.valid else { return }
        displays[active].selection.shift(dx, dy)
        refresh()
    }
    private func selectDisplay() {
        let mouse = NSEvent.mouseLocation
        let index = displays.firstIndex { NSMouseInRect(mouse, $0.screen.frame, false) } ?? active
        if index != active { marks = []; displays[active].selection.clear(); active = index }
        displays[index].selection.selectAll()
        refresh()
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

/// Takes keyboard input without activating QuickShot, so the previous app
/// keeps its focus and is ready for the paste.
final class OverlayPanel: NSPanel {
    init(screen: NSScreen, image: CGImage, view: OverlayView) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        hasShadow = false
        acceptsMouseMovedEvents = true
        let background = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        let layer = CALayer()
        layer.contents = image
        layer.contentsGravity = .resize
        background.layer = layer
        background.wantsLayer = true
        view.autoresizingMask = [.width, .height]
        background.addSubview(view)
        contentView = background
        setFrame(screen.frame, display: false)
    }
    override var canBecomeKey: Bool { true }
    /// Cover the menu bar and the camera housing too.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class OverlayView: NSView {
    weak var session: SelectionSession?
    private let index: Int

    init(index: Int, frame: CGRect) {
        self.index = index
        super.init(frame: frame)
        wantsLayer = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let session, let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = session.scale(index)
        context.scaleBy(x: 1 / scale, y: 1 / scale)
        Painter(scale: scale).overlay(session.overlay(index))
    }

    private func pixel(_ event: NSEvent) -> Point {
        let p = convert(event.locationInWindow, from: nil), scale = session?.scale(index) ?? 1
        return Point(Int((p.x * scale).rounded(.down)), Int((p.y * scale).rounded(.down)))
    }
    override func mouseDown(with event: NSEvent) { session?.mouseDown(index, pixel(event)) }
    override func mouseDragged(with event: NSEvent) { session?.mouseDragged(index, pixel(event)) }
    override func mouseUp(with event: NSEvent) { session?.mouseUp(index, pixel(event)) }
    override func mouseMoved(with event: NSEvent) { session?.mouseMoved(index, pixel(event)) }
    override func rightMouseDown(with event: NSEvent) { session?.perform?(.cancel) }
    override func cursorUpdate(with event: NSEvent) { session?.updateCursor(index) }
    override func keyDown(with event: NSEvent) {
        if session?.key(event) != true { super.keyDown(with: event) }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !event.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
        return session?.key(event) ?? false
    }
}
