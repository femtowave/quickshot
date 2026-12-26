import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

struct CaptureError: Error { let message: String }

/// Our own windows never belong in a screenshot or recording.
func displayFilter(_ content: SCShareableContent, _ display: SCDisplay) -> SCContentFilter {
    let pid = ProcessInfo.processInfo.processIdentifier
    let own = content.applications.first { $0.processID == pid }
        ?? content.windows.lazy.compactMap(\.owningApplication).first { $0.processID == pid }
    return SCContentFilter(display: display, excludingApplications: own.map { [$0] } ?? [], exceptingWindows: [])
}

public enum Screenshot {
    /// Freeze every display at its physical resolution.
    public static func captureDisplays() async throws -> [CGDirectDisplayID: CGImage] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var images: [CGDirectDisplayID: CGImage] = [:]
        for display in content.displays {
            let filter = displayFilter(content, display)
            let config = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            config.width = Int((filter.contentRect.width * scale).rounded())
            config.height = Int((filter.contentRect.height * scale).rounded())
            config.captureResolution = .best
            config.showsCursor = false
            images[display.displayID] = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        }
        return images
    }

    /// Crop to the selection and burn in the marks.
    static func compose(_ image: CGImage, area: Box, marks: [Mark], scale: CGFloat) -> CGImage? {
        guard let crop = image.cropping(to: area.cgRect), crop.width == area.width, crop.height == area.height else { return nil }
        let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
        let space = crop.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? sRGB
        guard let ctx = CGContext(data: nil, width: area.width, height: area.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: area.width, height: area.height))
        ctx.translateBy(x: 0, y: CGFloat(area.height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: CGFloat(-area.left), y: CGFloat(-area.top))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        Painter(scale: scale).marks(marks, in: area, source: image)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    static func copy(_ png: Data, to board: NSPasteboard) -> Bool {
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        board.clearContents()
        return board.writeObjects([item])
    }

    /// PNG with a resolution tag, so Retina captures paste at their on-screen size.
    static func png(_ image: CGImage, scale: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        let dpi = 72 * scale
        CGImageDestinationAddImage(out, image, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        return CGImageDestinationFinalize(out) ? data as Data : nil
    }
}
