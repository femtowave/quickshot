import AppKit
import Vision
import CoreImage

extension Toolbar {
    func extras(_ audio: Box) -> [Box] {
        (0..<5).map { Box(bounds.left + px(150 + 55 * $0), audio.top, px(51), audio.height) }
    }
}

enum ImageTools {
    static let context = CIContext()
    static func effect(_ source: CGImage, rect: CGRect, blur: Bool, scale: CGFloat) -> CGImage? {
        guard let crop = source.cropping(to: rect) else { return nil }
        let image = CIImage(cgImage: crop)
        let filtered = image.clampedToExtent().applyingFilter(blur ? "CIGaussianBlur" : "CIPixellate",
            parameters: [blur ? kCIInputRadiusKey : kCIInputScaleKey: (blur ? 7 : 14) * scale])
        return context.createCGImage(filtered, from: image.extent)
    }

    static func read(_ image: CGImage, language: String) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = language == "en" ? ["en-US"] : [language, "en-US"]
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    // Normalize both images in the same color space before comparing rows.
    static func bitmap(_ image: CGImage) -> CGContext? {
        guard let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return c
    }
    static func stitch(_ top: CGImage, _ next: CGImage) -> CGImage? {
        let w = next.width, h = next.height, row = w * 4
        guard top.width == w, top.height >= h, h >= 32, top.height * w <= 32_000_000,
              let tail = top.cropping(to: CGRect(x: 0, y: top.height - h, width: w, height: h)),
              let a = bitmap(tail), let b = bitmap(next) else { return nil }
        return withExtendedLifetime((a, b)) { () -> CGImage? in
            guard let p = a.data, let q = b.data, memcmp(p, q, h * row) != 0 else { return nil }
            var overlap = 0
            for n in stride(from: h - 1, through: max(16, h / 5), by: -1) {
                let start = p.advanced(by: (h - n) * row)
                if memcmp(start, q, row) != 0 || memcmp(p.advanced(by: (h - 1) * row), q.advanced(by: (n - 1) * row), row) != 0 { continue }
                if memcmp(start, q, n * row) == 0 {
                    guard overlap == 0 else { return nil }
                    overlap = n
                }
            }
            let height = top.height + h - overlap
            guard overlap > 0, height <= 32000, height * w <= 32_000_000,
                  let c = CGContext(data: nil, width: w, height: height, bitsPerComponent: 8, bytesPerRow: row,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            c.draw(next, in: CGRect(x: 0, y: 0, width: w, height: h))
            c.draw(top, in: CGRect(x: 0, y: h - overlap, width: w, height: top.height))
            return c.makeImage()
        }
    }
}

@MainActor
final class PinnedImage: NSPanel {
    private let original: CGSize
    init(image: CGImage, frame: CGRect) {
        original = frame.size
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = NSImageView(image: NSImage(cgImage: image, size: frame.size))
        view.imageScaling = .scaleProportionallyUpOrDown
        view.frame = CGRect(origin: .zero, size: frame.size)
        view.autoresizingMask = [.width, .height]
        contentView = view
    }
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown: performDrag(with: event)
        case .rightMouseDown: close()
        case .keyDown where event.keyCode == 53: close()
        case .scrollWheel:
            let zoom = min(4, max(0.1, frame.width / original.width * (event.scrollingDeltaY > 0 ? 1.1 : 1 / 1.1)))
            let size = CGSize(width: original.width * zoom, height: original.height * zoom)
            setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height), display: true)
        default: super.sendEvent(event)
        }
    }
}

@MainActor
enum Entry {
    static func ask(_ title: String, value: String = "", multiline: Bool = false) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 200))
        let text = NSTextView(frame: scroll.bounds)
        let field = NSTextField(string: value)
        if multiline {
            text.isRichText = false
            text.string = value
            text.autoresizingMask = [.width]
            text.isVerticallyResizable = true
            text.textContainer?.widthTracksTextView = true
            scroll.hasVerticalScroller = true
            scroll.documentView = text
            alert.accessoryView = scroll
        } else {
            field.frame = NSRect(x: 0, y: 0, width: 280, height: 26)
            alert.accessoryView = field
        }
        alert.addButton(withTitle: multiline ? UI.snap : "OK")
        alert.addButton(withTitle: UI.pick("Cancel", "取消", "取消"))
        alert.window.initialFirstResponder = multiline ? text : field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let answer = multiline ? text.string : field.stringValue
        return answer.isEmpty ? nil : answer
    }
}

