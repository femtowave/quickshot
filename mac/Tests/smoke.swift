// Drives the built app with real keyboard and mouse events:
//   swiftc mac/Tests/smoke.swift -o smoke && ./smoke path/to/QuickShot.app output-folder
// The terminal needs the Accessibility and Screen Recording permissions.
import AppKit
import AVFoundation

let app = URL(fileURLWithPath: CommandLine.arguments[1]), output = CommandLine.arguments[2]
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
func wait(_ seconds: Double, for condition: () -> Bool) -> Bool {
    let end = Date(timeIntervalSinceNow: seconds)
    while !condition() { if Date() > end { return false }; pause(0.1) }
    return true
}
func files(_ directory: FileManager.SearchPathDirectory, _ ext: String) -> [URL] {
    let folder = FileManager.default.urls(for: directory, in: .userDomainMask)[0].appendingPathComponent("QuickShot")
    return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == ext }
}

let quickShot = Process()
quickShot.executableURL = app.appendingPathComponent("Contents/MacOS/QuickShot")
try quickShot.run()
let pid = quickShot.processIdentifier
pause(3)
screenshot("1-ready")
let scale = Double(CGDisplayCopyDisplayMode(CGMainDisplayID())!.pixelWidth) / Double(CGDisplayBounds(CGMainDisplayID()).width)

key(1, .maskAlternate) // Option + S
check(wait(8) { overlayVisible(pid) }, "Option + S opens the selection")
pause(0.5)
screenshot("2-hint")
drag((200, 150), (600, 400))
pause(0.3)
screenshot("3-selected")
let images = files(.picturesDirectory, "png").count
key(36) // Return
check(wait(3) { !overlayVisible(pid) }, "Return closes the selection")
let copied = NSPasteboard.general.data(forType: .png).flatMap { NSBitmapImageRep(data: $0) }
let width = copied?.pixelsWide ?? 0, height = copied?.pixelsHigh ?? 0
check(abs(Double(width) - 400 * scale) <= 2 * scale && abs(Double(height) - 250 * scale) <= 2 * scale, "Copied \(width) × \(height) pixels")
check(files(.picturesDirectory, "png").count == images, "Copy creates no file")
pause(0.3)
screenshot("4-copied")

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
check(NSPasteboard.general.changeCount == before, "Save leaves the clipboard alone")

let clips = files(.moviesDirectory, "mp4").count
pause(0.5)
key(1, .maskAlternate)
_ = wait(8) { overlayVisible(pid) }
pause(0.5)
drag((200, 150), (600, 400))
key(15) // R
pause(4)
screenshot("6-recording")
key(1, .maskAlternate)
check(wait(10) { files(.moviesDirectory, "mp4").count == clips + 1 && files(.moviesDirectory, "mp4").allSatisfy { !$0.path.hasSuffix(".part.mp4") } }, "R records and Option + S saves an MP4")
if let clip = files(.moviesDirectory, "mp4").max(by: { $0.path < $1.path }) {
    let seconds = AVURLAsset(url: clip).duration.seconds
    check(seconds > 2, "The clip lasts \(seconds) seconds")
    try? FileManager.default.copyItem(atPath: clip.path, toPath: "\(output)/smoke.mp4")
}
pause(0.5)
screenshot("7-saved")

key(1, .maskAlternate)
_ = wait(8) { overlayVisible(pid) }
key(53) // Escape
check(wait(3) { !overlayVisible(pid) }, "Escape cancels")
check(quickShot.isRunning, "QuickShot is still running")
quickShot.terminate()
exit(failures == 0 ? 0 : 1)
