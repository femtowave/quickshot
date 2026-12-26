import AppKit
import AVFoundation
import XCTest
@testable import QuickShotKit

/// Checks against the real frameworks. Set QUICKSHOT_OUTPUT to keep the images and clips.
final class OutputTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = ProcessInfo.processInfo.environment["QUICKSHOT_OUTPUT"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("QuickShotTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func render(_ w: Int, _ h: Int, _ draw: () -> Void) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }
    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [Int] {
        // Read raw bytes. NSColor conversions go through calibrated RGB and shift the values.
        var bytes = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return bytes[..<3].map(Int.init)
    }

    @MainActor func testScreenshotOutput() throws {
        for (i, size) in [(1280,720), (1920,1080), (2560,1440), (3840,2160)].enumerated() {
            let output = ScreenshotOutput(choice: i + 1)
            let landscape = try XCTUnwrap(output.pixels(1600,900))
            let portrait = try XCTUnwrap(output.pixels(900,1600))
            XCTAssertEqual([landscape.0, landscape.1], [size.0, size.1])
            XCTAssertEqual([portrait.0, portrait.1], [size.1, size.0])
        }
        for bad in ["", "0x20", "-1x5", "20x10x2", "16384x16384", "17000x1"] {
            XCTAssertNil(ScreenshotOutput(choice: 5, customSize: bad).pixels(100,100))
        }
        let input = render(480,160) {
            NSColor.white.setFill()
            CGRect(x: 0, y: 0, width: 480, height: 160).fill()
        }
        let mask = Mark(kind: .mask, a: Point(10,20), b: Point(50,60))
        let image = try XCTUnwrap(Screenshot.compose(input, area: Box(0,0,480,160), marks: [mask], scale: 1))
        XCTAssertTrue(ScreenshotOutput().render(image) === image)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        for (lock, size, w, h) in [(true,"240 × 120",240,80), (false,"960x480",960,480)] {
            let output = ScreenshotOutput(choice: 5, locked: lock, customSize: size)
            let result = try XCTUnwrap(output.render(image))
            XCTAssertEqual(pixel(result, w/24, h/5), [12,17,23])
            XCTAssertEqual(pixel(result, 0, 0), [255,255,255])
            let png = try XCTUnwrap(Screenshot.png(result, scale: 2))
            let file = folder.appendingPathComponent("resized-\(w).png")
            try png.write(to: file)
            XCTAssertTrue(Screenshot.copy(png, to: board))
            for bytes in [try Data(contentsOf: file), try XCTUnwrap(board.data(forType: .png)), try XCTUnwrap(board.data(forType: .tiff))] {
                let bitmap = try XCTUnwrap(NSBitmapImageRep(data: bytes))
                XCTAssertEqual([bitmap.pixelsWide,bitmap.pixelsHigh], [w,h])
            }
        }
    }

    func testOverlayInAllLanguages() throws {
        defer { UI.current = .english }
        for language in Language.allCases {
            UI.current = language
            for (scale, name) in [(1, "1x"), (2, "2x")] as [(CGFloat, String)] {
                let s = Int(scale), w = 860 * s, h = 520 * s
                var selection = Selection(width: w, height: h, pointer: Point(0, 0))
                selection.begin(Point(100 * s, 66 * s), 6); selection.end(Point(741 * s, 358 * s))
                var o = Painter.Overlay(selection: selection, screen: Box(0, 0, w, h), sound: .mixed)
                o.marks = [Mark(kind: .arrow, a: Point(570 * s, 126 * s), b: Point(492 * s, 200 * s)),
                           Mark(kind: .box, a: Point(180 * s, 240 * s), b: Point(250 * s, 300 * s)),
                           Mark(kind: .mask, a: Point(600 * s, 160 * s), b: Point(650 * s, 280 * s))]
                o.tool = .arrow
                let image = render(w, h) {
                    NSColor(srgbRed: 0.6, green: 0.7, blue: 0.85, alpha: 1).setFill()
                    CGRect(x: 0, y: 0, width: w, height: h).fill()
                    Painter(scale: scale).overlay(o)
                }
                XCTAssertEqual(pixel(image, 620 * s, 200 * s), [12, 17, 23])
                try Screenshot.png(image, scale: scale)!.write(to: folder.appendingPathComponent("overlay-\(language.tag)-\(name).png"))
            }
            let empty = render(860, 300) {
                NSColor.gray.setFill(); CGRect(x: 0, y: 0, width: 860, height: 300).fill()
                Painter(scale: 1).overlay(.init(selection: Selection(width: 860, height: 300, pointer: Point(200, 200)), screen: Box(0, 0, 860, 300)))
            }
            try Screenshot.png(empty, scale: 1)!.write(to: folder.appendingPathComponent("hint-\(language.tag).png"))
            for (i, state) in [Painter.BarState.starting, .running(ms: 65_000), .paused(ms: 3_725_000), .saving(ms: 5000)].enumerated() {
                let bar = render(558, 96) { Painter(scale: 2).recordingBar(state) }
                try Screenshot.png(bar, scale: 2)!.write(to: folder.appendingPathComponent("bar-\(language.tag)-\(i).png"))
            }
        }
    }

    func testComposeKeepsPixelsAndOrientation() throws {
        let source = render(200, 100) {
            NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill(); CGRect(x: 0, y: 0, width: 200, height: 50).fill()
            NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1).setFill(); CGRect(x: 0, y: 50, width: 200, height: 50).fill()
        }
        let area = Box(20, 30, 100, 40)
        let marks = [Mark(kind: .mask, a: Point(30, 35), b: Point(40, 40))]
        let shot = try XCTUnwrap(Screenshot.compose(source, area: area, marks: marks, scale: 1))
        XCTAssertEqual([shot.width, shot.height], [100, 40])
        XCTAssertEqual(pixel(shot, 50, 5), [255, 0, 0])
        XCTAssertEqual(pixel(shot, 50, 35), [0, 0, 255])
        XCTAssertEqual(pixel(shot, 15, 7), [12, 17, 23])
        XCTAssertEqual(pixel(shot, 15, 15), [255, 0, 0])
        let png = try XCTUnwrap(Screenshot.png(shot, scale: 2))
        let rep = try XCTUnwrap(NSBitmapImageRep(data: png))
        XCTAssertEqual([rep.pixelsWide, rep.pixelsHigh, Int(rep.size.width.rounded())], [100, 40, 50])
    }

    func testScrollJoinAndDuplicateRejection() throws {
        let source = render(128, 180) {
            for y in 0..<180 {
                NSColor(srgbRed: CGFloat(y)/200, green: 0, blue: 0, alpha: 1).setFill()
                CGRect(x: 0, y: y, width: 128, height: 1).fill()
            }
        }
        let a = try XCTUnwrap(source.cropping(to: CGRect(x: 0, y: 0, width: 128, height: 120)))
        let b = try XCTUnwrap(source.cropping(to: CGRect(x: 0, y: 60, width: 128, height: 120)))
        let joined = try XCTUnwrap(ImageTools.stitch(a,b))
        XCTAssertEqual(joined.height,180)
        for y in [1,59,90,170] {
            XCTAssertLessThanOrEqual(abs(pixel(joined,10,y)[0] - pixel(source,10,y)[0]), 2)
        }
        XCTAssertNil(ImageTools.stitch(a,a))
        XCTAssertNil(ImageTools.stitch(b,a))
    }

    func testMaskPrecedenceAndTools() throws {
        let image = render(600,200) {
            NSColor.white.setFill()
            CGRect(x:0,y:0,width:600,height:200).fill()
        }
        var number = Mark(kind:.number, a:Point(300,90), b:Point(300,90))
        number.label = "1"
        var label = Mark(kind:.text, a:Point(350,80), b:Point(350,80))
        label.label = "QuickShot"
        let marks = [Mark(kind:.mask,a:Point(10,10),b:Point(70,70)),
                     Mark(kind:.pixelate,a:Point(20,20),b:Point(120,120)),
                     Mark(kind:.blur,a:Point(30,30),b:Point(200,150)), number, label]
        let output = try XCTUnwrap(Screenshot.compose(image,area:Box(0,0,600,200),marks:marks,scale:1))
        XCTAssertEqual(pixel(output,50,50),[12,17,23])
        XCTAssertLessThan(pixel(output,288,90)[1],150)
        try Screenshot.png(output,scale:1)?.write(to:folder.appendingPathComponent("new-tools.png"))
    }

    func testVisionText() throws {
        let image = render(700,140) {
            NSColor.white.setFill()
            CGRect(x:0,y:0,width:700,height:140).fill()
            ("QuickShot 2026" as NSString).draw(at:CGPoint(x:30,y:30),withAttributes:[.font:NSFont.systemFont(ofSize:54),.foregroundColor:NSColor.black])
        }
        let text = try ImageTools.read(image,language:"en")
        XCTAssertTrue(text.contains("2026"),text)
    }

    private func needScreen() throws {
        try XCTSkipUnless(CGPreflightScreenCaptureAccess(), "Screen recording permission is not granted here")
    }

    /// Float32 buffers in the layouts that microphones and ScreenCaptureKit deliver.
    func testAudioLayouts() throws {
        func buffer(_ data: [Float], channels: UInt32, planar: Bool, rate: Double = 48_000) throws -> CMSampleBuffer {
            let size: UInt32 = planar ? 4 : 4 * channels
            var asbd = AudioStreamBasicDescription(
                mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | (planar ? kAudioFormatFlagIsNonInterleaved : 0),
                mBytesPerPacket: size, mFramesPerPacket: 1, mBytesPerFrame: size, mChannelsPerFrame: channels, mBitsPerChannel: 32, mReserved: 0)
            var format: CMAudioFormatDescription?
            CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
            var block: CMBlockBuffer?
            CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: data.count * 4, blockAllocator: nil, customBlockSource: nil,
                                               offsetToData: 0, dataLength: data.count * 4, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
            _ = data.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: data.count * 4) }
            var out: CMSampleBuffer?
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: format!,
                                                                 sampleCount: data.count / Int(channels), presentationTimeStamp: .zero, packetDescriptions: nil, sampleBufferOut: &out)
            return try XCTUnwrap(out)
        }
        XCTAssertEqual(Recorder.stereo(try buffer([1, 2, 3], channels: 1, planar: false)), [1, 1, 2, 2, 3, 3])
        XCTAssertEqual(Recorder.stereo(try buffer([1, 2, 3, 4], channels: 2, planar: false)), [1, 2, 3, 4])
        XCTAssertEqual(Recorder.stereo(try buffer([1, 2, 3, 4], channels: 2, planar: true)), [1, 3, 2, 4])
        XCTAssertEqual(Recorder.stereo(try buffer([1, 2, 3, 4, 5, 6], channels: 3, planar: false)), [1, 2, 4, 5])
        XCTAssertNil(Recorder.stereo(try buffer([1, 2], channels: 1, planar: false, rate: 44_100)))
    }

    func testCaptureDisplays() async throws {
        try needScreen()
        let images = try await Screenshot.captureDisplays()
        XCTAssertFalse(images.isEmpty)
        for (id, image) in images {
            let mode = try XCTUnwrap(CGDisplayCopyDisplayMode(id))
            XCTAssertEqual([image.width, image.height], [mode.pixelWidth, mode.pixelHeight])
            try Screenshot.png(image, scale: 1)!.write(to: folder.appendingPathComponent("display-\(id).png"))
        }
    }

    private func peak(_ asset: AVAsset, _ track: AVAssetTrack) throws -> Float {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        reader.add(output)
        reader.startReading()
        var peak: Float = 0
        while let buffer = output.copyNextSampleBuffer() { peak = max(peak, Recorder.stereo(buffer)?.map(abs).max() ?? 0) }
        return peak
    }

    func testRecordWithPause() async throws {
        try needScreen()
        for sound in [Sound.silent, .system] {
            let images = try await Screenshot.captureDisplays()
            let (id, image) = try XCTUnwrap(images.first)
            let bounds = CGDisplayBounds(id)
            let file = folder.appendingPathComponent("record-\(sound).mp4")
            try? FileManager.default.removeItem(at: file)
            let recorder = Recorder(.init(display: id, area: Box(40, 20, 640, 360), scale: CGFloat(image.width) / bounds.width,
                                          cursor: true, sound: sound, file: file))
            let player = Process()
            player.executableURL = URL(fileURLWithPath: "/bin/bash")
            player.arguments = ["-c", "for i in 1 2 3 4 5 6; do afplay /System/Library/Sounds/Submarine.aiff || exit; done"]
            if sound == .system { try player.run() }
            defer { if player.isRunning { player.terminate() } }
            let task = Task { await recorder.run() }
            for _ in 0..<1000 where !recorder.ready { try await Task.sleep(nanoseconds: 10_000_000) }
            XCTAssertTrue(recorder.ready)
            try await Task.sleep(nanoseconds: 1_500_000_000)
            recorder.paused = true
            try await Task.sleep(nanoseconds: 2_000_000_000)
            recorder.paused = false
            try await Task.sleep(nanoseconds: 1_500_000_000)
            recorder.stop()
            let outcome = await task.value
            guard case .saved(let skipped, nil) = outcome else { XCTFail("\(outcome)"); continue }
            let expected = Double(recorder.milliseconds * Recorder.fps / 1000)
            XCTAssertLessThan(Double(skipped - recorder.busyTicks), max(3, expected * 0.1), "The frame clock is late")
            // The Intel test machines share a processor and encode without hardware.
            #if arch(x86_64)
            let share = 0.25
            #else
            let share = 0.1
            #endif
            XCTAssertLessThan(Double(recorder.busyTicks), max(3, expected * share), "The encoder is too slow")
            print("\(sound): \(skipped) frames skipped, \(recorder.busyTicks) while the encoder was busy")

            let asset = AVURLAsset(url: file)
            let duration = try await asset.load(.duration).seconds
            XCTAssertEqual(duration, 3, accuracy: 0.5) // the pause is left out
            let videos = try await asset.loadTracks(withMediaType: .video)
            let video = try XCTUnwrap(videos.first)
            let size = try await video.load(.naturalSize)
            XCTAssertEqual(size, CGSize(width: 640, height: 360))
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            XCTAssertEqual(tracks.count, sound == .silent ? 0 : 1)
            if let audio = tracks.first {
                let range = try await audio.load(.timeRange)
                XCTAssertEqual(range.duration.seconds, duration, accuracy: 0.1)
                print("system audio peak \(try peak(asset, audio))")
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path + ".part.mp4"))
        }
    }
}
