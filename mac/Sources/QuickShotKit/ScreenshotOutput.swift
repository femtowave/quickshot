import AppKit

/// A limit for one capture, independent of the selected screen rectangle.
struct ScreenshotOutput {
    static let presets = ["720p   ·   1280 × 720", "1080p   ·   1920 × 1080",
                          "2K   ·   2560 × 1440", "4K   ·   3840 × 2160"]
    static let sizes = [(1280,720), (1920,1080), (2560,1440), (3840,2160)]
    static let custom = sizes.count + 1
    var choice = 0
    var locked = true
    var customSize = ""

    static func parse(_ text: String) -> (Int, Int)? {
        let parts = text.lowercased().split(omittingEmptySubsequences: false, whereSeparator: { $0 == "x" || $0 == "×" })
        guard parts.count == 2, let w = Int(parts[0].trimmingCharacters(in: .whitespaces)),
              let h = Int(parts[1].trimmingCharacters(in: .whitespaces)), w > 0, h > 0 else { return nil }
        return (w,h)
    }

    func pixels(_ width: Int, _ height: Int) -> (Int, Int)? {
        guard width > 0, height > 0 else { return nil }
        if choice == 0 { return (width, height) }
        guard (1...Self.custom).contains(choice) else { return nil }
        var w: Int, h: Int
        if choice == Self.custom {
            guard let size = Self.parse(customSize) else { return nil }
            (w,h) = size
        } else {
            (w,h) = Self.sizes[choice - 1]
            if locked && height > width { swap(&w, &h) }
        }
        guard w <= 16384, h <= 16384, w * h <= 32_000_000 else { return nil }
        if locked {
            let factor = min(Double(w) / Double(width), Double(h) / Double(height))
            w = max(1, Int((Double(width) * factor).rounded()))
            h = max(1, Int((Double(height) * factor).rounded()))
        }
        return (w,h)
    }

    // Resize only the flattened image so masks, annotations and pixels stay together.
    func render(_ image: CGImage) -> CGImage? {
        guard let (w,h) = pixels(image.width, image.height) else { return nil }
        if w == image.width && h == image.height { return image }
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}

@MainActor
final class SizeDialog: NSObject, NSTextFieldDelegate {
    let area = NSTextField(string: "")
    let preset = NSPopUpButton(frame: .zero, pullsDown: false)
    let custom = NSTextField(string: "")
    let lock = NSButton(checkboxWithTitle: UI.pick("Lock aspect ratio", "鎖定長寬比例", "锁定宽高比"), target: nil, action: nil)
    let preview = NSTextField(labelWithString: "")
    let alert = NSAlert()
    var maxWidth = 0, maxHeight = 0

    var output: ScreenshotOutput {
        ScreenshotOutput(choice: preset.indexOfSelectedItem, locked: lock.state == .on, customSize: custom.stringValue)
    }
    var selection: (Int,Int)? {
        guard let (w,h) = ScreenshotOutput.parse(area.stringValue), w <= maxWidth, h <= maxHeight else { return nil }
        return (w,h)
    }

    func controlTextDidChange(_ obj: Notification) { update() }

    @objc func update() {
        let value = output
        lock.isEnabled = value.choice != 0
        custom.isEnabled = value.choice == ScreenshotOutput.custom
        let result = selection.flatMap { value.pixels($0.0, $0.1) }
        alert.buttons.first?.isEnabled = result != nil
        if let (w,h) = result {
            preview.textColor = .secondaryLabelColor
            preview.stringValue = "PNG   ·   \(w) × \(h) px"
        } else {
            preview.textColor = .systemRed
            preview.stringValue = selection == nil
                ? UI.pick("Check selection size", "請確認框選尺寸", "请检查选区尺寸")
                : UI.pick("Max 16384 px per side · 32 MP", "每邊上限 16384 px · 3200 萬像素", "每边上限 16384 px · 3200 万像素")
        }
    }

    func ask(_ rect: Box, screen: Box, value: ScreenshotOutput) -> (Int, Int, ScreenshotOutput)? {
        maxWidth = screen.width
        maxHeight = screen.height
        alert.messageText = UI.pick("Screenshot size", "截圖尺寸", "截图尺寸")
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 336, height: 205))
        func row(_ label: String, _ field: NSControl, _ y: Int) {
            let title = NSTextField(labelWithString: label)
            title.frame = NSRect(x: 0, y: y + 4, width: 108, height: 20)
            field.frame = NSRect(x: 110, y: y, width: 226, height: 26)
            field.setAccessibilityLabel(label)
            view.addSubview(title)
            view.addSubview(field)
        }
        area.stringValue = "\(rect.width) × \(rect.height)"
        custom.stringValue = value.customSize.isEmpty ? area.stringValue : value.customSize
        area.delegate = self
        custom.delegate = self
        preset.addItems(withTitles: [UI.pick("Original", "原始解析度", "原始分辨率")] + ScreenshotOutput.presets + [UI.pick("Custom", "自訂", "自定义")])
        preset.selectItem(at: value.choice)
        lock.state = value.locked ? .on : .off
        preset.target = self
        preset.action = #selector(update)
        lock.target = self
        lock.action = #selector(update)
        row(UI.pick("Selection (px)", "框選範圍 (px)", "选区范围 (px)"), area, 172)
        row(UI.pick("Output", "輸出解析度", "输出分辨率"), preset, 132)
        row(UI.pick("Custom (px)", "自訂尺寸 (px)", "自定义尺寸 (px)"), custom, 94)
        lock.frame = NSRect(x: 108, y: 56, width: 228, height: 24)
        view.addSubview(lock)
        preview.frame = NSRect(x: 0, y: 10, width: 336, height: 24)
        view.addSubview(preview)
        alert.accessoryView = view
        alert.addButton(withTitle: UI.pick("Apply", "套用", "应用"))
        alert.addButton(withTitle: UI.pick("Cancel", "取消", "取消"))
        update()
        alert.window.initialFirstResponder = area
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn, let (w,h) = selection, output.pixels(w,h) != nil else { return nil }
        return (w,h,output)
    }
}
