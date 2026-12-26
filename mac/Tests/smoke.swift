// Drives the built app with real keyboard and mouse events:
//   swiftc mac/Tests/smoke.swift -o smoke && ./smoke path/to/QuickShot.app output-folder
// Options:
//          --first-launch opens the app without its permissions and only takes pictures.
//          --full records the whole screen, --crash kills the app while it records,
//          --disk=DIR records to a small disk with 350 to 550 MB free until it is almost full,
//          --soak=N records N seconds and watches the memory.
// The terminal needs the Accessibility and Screen Recording permissions.
import AppKit
import AVFoundation

setvbuf(stdout, nil, _IOLBF, 0)
let app = URL(fileURLWithPath: CommandLine.arguments[1]), output = CommandLine.arguments[2]
let disk = CommandLine.arguments.first { $0.hasPrefix("--disk=") }.map { URL(fileURLWithPath: String($0.dropFirst(7)), isDirectory: true) }
var failures = 0

func pause(_ seconds: Double) { RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds)) }
func check(_ ok: Bool, _ what: String) {
    print(ok ? "PASS" : "FAIL", what)
    if !ok { failures += 1 }
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        event.flags = flags
        event.post(tap: .cghidEventTap)
        pause(0.05)
    }
}
func mouse(_ type: CGEventType, _ x: Double, _ y: Double) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left)!.post(tap: .cghidEventTap)
    pause(0.05)
}
func drag(_ a: (Double, Double), _ b: (Double, Double)) {
    mouse(.mouseMoved, a.0, a.1)
    mouse(.leftMouseDown, a.0, a.1)
    for t in [0.25, 0.5, 0.75, 1] { mouse(.leftMouseDragged, a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t) }
    mouse(.leftMouseUp, b.0, b.1)
}
func screenshot(_ name: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "\(output)/\(name).png"]
    try? p.run(); p.waitUntilExit()
}
func overlayVisible(_ pid: pid_t) -> Bool {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let screen = CGDisplayBounds(CGMainDisplayID())
    return list.contains {
        guard ($0[kCGWindowOwnerPID as String] as? pid_t) == pid, let b = $0[kCGWindowBounds as String] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: b) else { return false }
        return r.width >= screen.width && r.height >= screen.height
    }
}
func messageVisible(_ pid: pid_t) -> Bool {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return !overlayVisible(pid) && list.contains {
        guard ($0[kCGWindowOwnerPID as String] as? pid_t) == pid, let b = $0[kCGWindowBounds as String] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: b) else { return false }
        return r.width > 200 && r.height > 100
    }
}
func wait(_ seconds: Double, for condition: () -> Bool) -> Bool {
    let end = Date(timeIntervalSinceNow: seconds)
    while !condition() { if Date() > end { return false }; pause(0.1) }
    return true
}
func files(_ directory: FileManager.SearchPathDirectory, _ ext: String) -> [URL] {
    let folder = disk ?? FileManager.default.urls(for: directory, in: .userDomainMask)[0].appendingPathComponent("QuickShot")
    return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == ext }
}

func quadrants(_ image: CGImage) -> [String] {
    // Top left, top right, bottom left, bottom right
    [(0.2, 0.2), (0.8, 0.2), (0.2, 0.8), (0.8, 0.8)].map { x, y in
        var c = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &c, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let px = Int(Double(image.width) * x), py = Int(Double(image.height) * y)
        ctx.draw(image, in: CGRect(x: -px, y: py - image.height + 1, width: image.width, height: image.height))
        switch (c[0] > 150, c[1] > 150, c[2] > 150) {
        case (true, false, false): return "red"
        case (false, true, false): return "green"
        case (false, false, true): return "blue"
        case (true, true, false): return "yellow"
        default: return "\(c)"
        }
    }
}
let expected = ["red", "green", "blue", "yellow"]

/// Four colours around the centre of the test selection, and a square that blinks 10 times a second.
final class Pattern: NSView {
    var on = false, shown = false, changes = 0
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width / 2, h = bounds.height / 2
        let colors: [(CGFloat, CGFloat, NSColor)] = [
            (0, 0, NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)), (w, 0, NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)),
            (0, h, NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)), (w, h, NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1))]
        for (x, y, color) in colors { color.setFill(); CGRect(x: x, y: y, width: w, height: h).fill() }
        if on != shown { shown = on; changes += 1 }
        (on ? NSColor.white : .black).setFill()
        CGRect(x: w - 30, y: h - 30, width: 60, height: 60).fill()
    }
}

let main = CGMainDisplayID()
NSApplication.shared.setActivationPolicy(.accessory)
NSApp.finishLaunching()

if CommandLine.arguments.contains("--first-launch") {
    let open = Process()
    open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    open.arguments = [app.path]
    try open.run(); open.waitUntilExit()
    pause(4)
    screenshot("first-1-ready")
    key(1, .maskAlternate)
    pause(3)
    screenshot("first-2-permission")
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.femtowave.quickshot")
    check(running.count == 1, "QuickShot keeps running without the permission")
    running.forEach { $0.forceTerminate() }
    exit(failures == 0 ? 0 : 1)
}

let top = CGDisplayBounds(main).height
let window = NSWindow(contentRect: CGRect(x: 100, y: top - 450, width: 600, height: 350), styleMask: .borderless, backing: .buffered, defer: false)
let pattern = Pattern()
window.level = .floating
window.contentView = pattern
window.orderFrontRegardless()
let blink = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in pattern.on.toggle(); pattern.needsDisplay = true }

let quickShot = Process()
quickShot.executableURL = app.appendingPathComponent("Contents/MacOS/QuickShot")
if let disk { quickShot.arguments = ["-CaptureDirectory", disk.path] }
try quickShot.run()
let pid = quickShot.processIdentifier
pause(3)
screenshot("1-ready")
let scale = Double(CGDisplayCopyDisplayMode(CGMainDisplayID())!.pixelWidth) / Double(CGDisplayBounds(CGMainDisplayID()).width)

func start() {
    key(1, .maskAlternate)
    _ = wait(8) { overlayVisible(pid) }
    pause(0.5)
}
func newest() -> URL? { files(.moviesDirectory, "mp4").max { $0.path < $1.path } }
func finishExtra() -> Never { quickShot.terminate(); exit(failures == 0 ? 0 : 1) }
let known = files(.moviesDirectory, "mp4").count

if CommandLine.arguments.contains("--full") {
    start()
    key(0, .maskCommand) // Command + A
    pause(0.5)
    screenshot("full-selected")
    key(15)
    pause(5)
    key(1, .maskAlternate)
    check(wait(15) { files(.moviesDirectory, "mp4").count == known + 1 && newest()?.path.hasSuffix(".part.mp4") == false }, "The whole screen is recorded")
    if let clip = newest(), let track = AVURLAsset(url: clip).tracks(withMediaType: .video).first {
        let mode = CGDisplayCopyDisplayMode(main)!, size = track.naturalSize
        print("\(mode.pixelWidth) × \(mode.pixelHeight) screen, \(size) clip")
        check(size.width <= 4096 && size.height <= 4096 && size.width * size.height <= 4096 * 2160
              && abs(size.width / size.height - Double(mode.pixelWidth) / Double(mode.pixelHeight)) < 0.01, "The clip fits the encoder")
        check(AVURLAsset(url: clip).duration.seconds > 3, "The clip lasts \(AVURLAsset(url: clip).duration.seconds) seconds")
    }
    finishExtra()
}
if let disk {
    start()
    drag((200, 150), (600, 400))
    key(15)
    pause(5)
    try Data(count: 260_000_000).write(to: disk.appendingPathComponent("filler"))
    check(wait(15) { newest()?.path.hasSuffix(".part.mp4") == false }, "A disk that fills up stops the recording")
    pause(0.5)
    screenshot("disk-1-stopped")
    let seconds = newest().map { AVURLAsset(url: $0).duration.seconds } ?? 0
    check(seconds > 3, "\(seconds) seconds are saved")
    start()
    drag((200, 150), (600, 400))
    key(15)
    pause(2)
    screenshot("disk-2-refused")
    check(files(.moviesDirectory, "mp4").count == known + 1, "No recording starts on a full disk")
    check(messageVisible(pid), "The message is not hidden by the selection")
    key(36) // Return
    check(wait(3) { overlayVisible(pid) }, "The selection comes back after the message")
    pause(0.5)
    key(15)
    check(wait(3) { messageVisible(pid) }, "R works again after the message")
    // An open message must not hold up quitting.
    NSRunningApplication(processIdentifier: pid)?.terminate()
    check(wait(10) { !quickShot.isRunning }, "QuickShot quits with a message open")
    if quickShot.isRunning { quickShot.terminate() }
    exit(failures == 0 ? 0 : 1)
}
if CommandLine.arguments.contains("--crash") {
    start()
    drag((200, 150), (600, 400))
    key(15)
    pause(14)
    kill(pid, SIGKILL)
    pause(1)
    let left = newest(), seconds = left.map { AVURLAsset(url: $0).duration.seconds } ?? 0
    check(left?.path.hasSuffix(".part.mp4") == true && seconds > 7, "After a crash \(seconds) of 14 seconds still play")
    let frame = left.flatMap { try? AVAssetImageGenerator(asset: AVURLAsset(url: $0)).copyCGImage(at: CMTime(seconds: 4, preferredTimescale: 600), actualTime: nil) }
    check(frame.map(quadrants) == expected, "The partial recording has the right picture")
    if let left { try? FileManager.default.removeItem(at: left) }
    exit(failures == 0 ? 0 : 1)
}
if let soak = CommandLine.arguments.first(where: { $0.hasPrefix("--soak=") }).flatMap({ Double($0.dropFirst(7)) }) {
    func memory() -> Int {
        var info = rusage_info_v4()
        withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { _ = proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
        return Int(info.ri_phys_footprint) / 1_048_576
    }
    start()
    drag((200, 150), (600, 400))
    key(15)
    pause(min(60, soak / 4))
    let first = memory(), begun = Date()
    while Date().timeIntervalSince(begun) < soak {
        pause(10)
        if newest()?.path.hasSuffix(".part.mp4") != true || messageVisible(pid) {
            screenshot("soak-stopped")
            check(false, "The recording ended by itself after \(Int(Date().timeIntervalSince(begun))) seconds")
            finishExtra()
        }
    }
    let last = memory()
    check(last - first < 30, "Memory went from \(first) to \(last) MB")
    key(1, .maskAlternate)
    check(wait(20) { newest()?.path.hasSuffix(".part.mp4") == false && files(.moviesDirectory, "mp4").count == known + 1 }, "The long recording is saved")
    if let clip = newest() {
        let asset = AVURLAsset(url: clip), reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: asset.tracks(withMediaType: .video)[0], outputSettings: nil)
        reader.add(output)
        reader.startReading()
        var frames = 0
        while let buffer = output.copyNextSampleBuffer() { frames += CMSampleBufferGetNumSamples(buffer) }
        check(Double(frames) > asset.duration.seconds * 30 * 0.98, "\(frames) frames in \(asset.duration.seconds) seconds")
    }
    finishExtra()
}

key(1, .maskAlternate) // Option + S
check(wait(8) { overlayVisible(pid) }, "Option + S opens the selection")
pause(0.5)
screenshot("2-hint")
drag((200, 150), (600, 400))
pause(0.3)
screenshot("3-selected")
key(2) // D opens the same size dialog as the selection badge.
check(wait(5) { messageVisible(pid) }, "Screenshot size dialog opens")
pause(0.4)
screenshot("3a-size")
key(53)
check(wait(5) { overlayVisible(pid) }, "Cancel returns to the selection")
pause(0.3)
let images = files(.picturesDirectory, "png").count
key(36) // Return
check(wait(3) { !overlayVisible(pid) }, "Return closes the selection")
let copied = NSPasteboard.general.data(forType: .png).flatMap { NSBitmapImageRep(data: $0) }
let width = copied?.pixelsWide ?? 0, height = copied?.pixelsHigh ?? 0
check(abs(Double(width) - 400 * scale) <= 2 * scale && abs(Double(height) - 250 * scale) <= 2 * scale, "Copied \(width) × \(height) pixels")
check(copied?.cgImage.map(quadrants) == expected, "Copied the selected area: \(copied?.cgImage.map(quadrants) ?? [])")
check(files(.picturesDirectory, "png").count == images, "Copy creates no file")
pause(0.3)
screenshot("4-copied")

key(1, .maskAlternate)
check(wait(8) { overlayVisible(pid) }, "Selection reopened")
pause(0.5)
key(120) // F2
key(45) // N
mouse(.leftMouseDown, 300, 200)
mouse(.leftMouseUp, 300, 200)
pause(0.3)
screenshot("4b-number")
key(51) // Delete
key(36)
check(wait(3) { !overlayVisible(pid) }, "F2 restores selection and Delete clears marks")
let restored = NSPasteboard.general.data(forType: .png).flatMap { NSBitmapImageRep(data: $0) }
check(restored?.pixelsWide == width && restored?.pixelsHigh == height, "Recalled region has original size")
key(1, .maskAlternate)
_ = wait(8) { overlayVisible(pid) }
pause(0.5)
key(120)
key(35) // P
check(wait(3) { !overlayVisible(pid) }, "Pin closes selection")
pause(0.3)
screenshot("4c-pin")
key(53)
pause(0.3)

key(1, .maskAlternate)
_ = wait(8) { overlayVisible(pid) }
pause(0.5)
drag((200, 150), (900, 400))
// The toolbar is 612 points wide, 13 below the selection and right-aligned.
drag((900 - 612 + 379, 440), (900 - 612 + 379, 440))
drag((300, 200), (500, 350))
pause(0.3)
screenshot("5-arrow")
let before = NSPasteboard.general.changeCount
key(1, .maskCommand) // Command + S
check(wait(3) { files(.picturesDirectory, "png").count == images + 1 }, "Command + S saves a PNG")
if let file = files(.picturesDirectory, "png").max(by: { $0.path < $1.path }), let rep = NSBitmapImageRep(data: (try? Data(contentsOf: file)) ?? Data()),
   let image = rep.cgImage {
    var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4), arrow = 0
    CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    for i in stride(from: 0, to: pixels.count, by: 4) where abs(Int(pixels[i + 1]) - 83) < 12 && abs(Int(pixels[i + 2]) - 63) < 12 && pixels[i] > 240 { arrow += 1 }
    check(arrow > 500, "The saved PNG has the arrow (\(arrow) pixels)")
}
check(NSPasteboard.general.changeCount == before, "Save leaves the clipboard alone")

let clips = files(.moviesDirectory, "mp4").count
pause(0.5)
key(1, .maskAlternate)
_ = wait(8) { overlayVisible(pid) }
pause(0.5)
drag((200, 150), (600, 400))
key(15) // R
let pressed = Date(), drawn = pattern.changes
pause(12) // long enough for two fragments
screenshot("6-recording")
let assertions = Process(), text = Pipe()
assertions.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
assertions.arguments = ["-g", "assertions"]
assertions.standardOutput = text
let changed = pattern.changes - drawn // screenshots and commands hold up the drawing
try assertions.run()
let held = String(decoding: text.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").filter { $0.contains("pid \(pid)(") }
check(held.contains { $0.contains("PreventUserIdleDisplaySleep") }, "Recording keeps the Mac awake")
let elapsed = Date().timeIntervalSince(pressed)
key(1, .maskAlternate)
check(wait(10) { files(.moviesDirectory, "mp4").count == clips + 1 && files(.moviesDirectory, "mp4").allSatisfy { !$0.path.hasSuffix(".part.mp4") } }, "R records and Option + S saves an MP4")
if let clip = files(.moviesDirectory, "mp4").max(by: { $0.path < $1.path }) {
    let asset = AVURLAsset(url: clip), seconds = asset.duration.seconds
    // A slow test machine can need seconds to start the capture. OutputTests checks the exact length.
    check(seconds > elapsed - 3 && seconds < elapsed + 1, "The clip lasts \(seconds) seconds, \(elapsed) after pressing R")
    let track = asset.tracks(withMediaType: .video)[0]
    let even = { (n: Int) in (n + 1) & ~1 }
    check(track.naturalSize == CGSize(width: even(width), height: even(height)), "The clip is \(track.naturalSize)")
    let generator = AVAssetImageGenerator(asset: asset)
    let frame = try? generator.copyCGImage(at: CMTime(seconds: 1, preferredTimescale: 600), actualTime: nil)
    check(frame.map(quadrants) == expected, "Recorded the selected area: \(frame.map(quadrants) ?? [])")
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    reader.add(output)
    reader.startReading()
    var frames = 0, flips = 0, last: Bool?
    while let buffer = output.copyNextSampleBuffer(), let image = CMSampleBufferGetImageBuffer(buffer) {
        CVPixelBufferLockBaseAddress(image, .readOnly)
        let row = CVPixelBufferGetBytesPerRow(image)
        let p = CVPixelBufferGetBaseAddress(image)!.advanced(by: row * (CVPixelBufferGetHeight(image) / 2) + 4 * (CVPixelBufferGetWidth(image) / 2))
        let on = p.load(as: UInt8.self) > 127
        CVPixelBufferUnlockBaseAddress(image, .readOnly)
        if let last, last != on { flips += 1 }
        last = on
        frames += 1
    }
    // The Intel test machines share a processor and encode without hardware.
    #if arch(x86_64)
    let share = 0.8
    #else
    let share = 0.9
    #endif
    check(Double(frames) >= seconds * 30 * share, "\(frames) frames in \(seconds) seconds")
    // The display of a test machine without a monitor passes on fewer changes than a virtual one.
    check(changed > 30 && Double(flips) >= Double(changed) * (scale > 1 ? 0.9 : 0.5), "The picture changed \(flips) times, drawn \(changed) times")
    try? FileManager.default.copyItem(atPath: clip.path, toPath: "\(output)/smoke.mp4")
}
pause(0.5)
screenshot("7-saved")

key(1, .maskAlternate)
_ = wait(8) { overlayVisible(pid) }
key(53) // Escape
check(wait(3) { !overlayVisible(pid) }, "Escape cancels")
check(quickShot.isRunning, "QuickShot is still running")

let earlier = files(.moviesDirectory, "mp4").count
pause(0.5)
key(1, .maskAlternate)
_ = wait(8) { overlayVisible(pid) }
pause(0.5)
drag((200, 150), (600, 400))
key(15)
pause(3)
NSRunningApplication(processIdentifier: pid)?.terminate() // the same request as Quit or logging out
check(wait(10) { !quickShot.isRunning }, "Quitting while recording ends the app")
let final = files(.moviesDirectory, "mp4")
check(final.count == earlier + 1 && final.allSatisfy { !$0.path.hasSuffix(".part.mp4") && AVURLAsset(url: $0).duration.seconds > 1 }, "Quitting saves the recording")
if quickShot.isRunning { quickShot.terminate() }
exit(failures == 0 ? 0 : 1)
