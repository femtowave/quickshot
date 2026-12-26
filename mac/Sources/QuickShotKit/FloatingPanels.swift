import AppKit

/// The small bar with the timer and the pause and stop buttons.
@MainActor
final class RecordingBar {
    private let panel: NSPanel
    private let view: BarView

    init(origin: CGPoint, pause: @escaping () -> Void, stop: @escaping () -> Void) {
        let size = CGSize(width: Painter.barSize.width, height: Painter.barSize.height)
        view = BarView(frame: CGRect(origin: .zero, size: size))
        view.pause = pause
        view.stop = stop
        panel = floatingPanel(CGRect(origin: origin, size: size))
        panel.isMovableByWindowBackground = true
        panel.contentView = view
        panel.orderFrontRegardless()
    }
    func meter(_ peak: Float, _ minutes: Int?) {
        view.peak = peak; view.minutes = minutes; view.needsDisplay = true
    }
    var state: Painter.BarState {
        get { view.state }
        set { if view.state != newValue { view.state = newValue; view.needsDisplay = true } }
    }
    func close() { panel.orderOut(nil) }
}

@MainActor
private func floatingPanel(_ frame: CGRect) -> NSPanel {
    let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .screenSaver
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    return panel
}

private final class BarView: NSView {
    var peak: Float = 0, minutes: Int?
    var state = Painter.BarState.starting
    var pause: (() -> Void)?, stop: (() -> Void)?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) { Painter(scale: 1).recordingBar(state, peak: peak, minutes: minutes) }

    override func mouseDown(with event: NSEvent) {
        let x = Int(convert(event.locationInWindow, from: nil).x)
        if x >= Painter.stopStart { stop?() }
        else if x >= Painter.pauseStart { pause?() }
        else { window?.performDrag(with: event) }
    }
}

/// A short message under the menu bar. It needs no notification permission
/// and, like all QuickShot windows, never shows up in captures.
@MainActor
final class Toast {
    private var panel: NSPanel?
    private var hide: Task<Void, Never>?

    func show(_ title: String, _ note: String, welcome: Bool = false) {
        close()
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        heading.textColor = Painter.mint
        let body = NSTextField(wrappingLabelWithString: note)
        body.font = .systemFont(ofSize: 12)
        body.textColor = Painter.white
        body.isSelectable = false
        body.preferredMaxLayoutWidth = 320
        let stack = NSStackView(views: [heading, body])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        let card = NSView()
        card.wantsLayer = true
        card.layer?.backgroundColor = Painter.ink.cgColor
        card.layer?.cornerRadius = 12
        if welcome, let image = Bundle.main.image(forResource: "Dawn") {
            let banner = NSImageView(image: image)
            banner.imageScaling = .scaleProportionallyUpOrDown
            banner.translatesAutoresizingMaskIntoConstraints = false
            banner.widthAnchor.constraint(equalToConstant: 300).isActive = true
            banner.heightAnchor.constraint(equalToConstant: 100).isActive = true
            stack.insertArrangedSubview(banner, at: 0)
            stack.setCustomSpacing(12, after: banner)
        }
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: 16),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            card.bottomAnchor.constraint(equalTo: stack.bottomAnchor, constant: 12),
        ])
        let size = card.fittingSize, area = screen.visibleFrame
        let panel = floatingPanel(CGRect(x: area.maxX - size.width - 12, y: area.maxY - size.height - 12,
                                         width: size.width, height: size.height))
        panel.ignoresMouseEvents = true
        panel.contentView = card
        panel.orderFrontRegardless()
        self.panel = panel
        hide = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { self?.close() }
        }
    }
    func close() {
        hide?.cancel()
        panel?.orderOut(nil)
        panel = nil
    }
}
