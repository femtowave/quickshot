// Which writer setting makes AVAssetWriter fail part-way? 12 real-time writers, 3 for each setting.
import AVFoundation
setvbuf(stdout, nil, _IOLBF, 0)
let paced = CommandLine.arguments.contains("paced")
let minutes = Double(CommandLine.arguments[1])!, folder = CommandLine.arguments[2], w = 400, h = 250
func buffer(_ v: UInt8) -> CVPixelBuffer {
    var b: CVPixelBuffer?
    CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &b)
    CVPixelBufferLockBaseAddress(b!, [])
    memset(CVPixelBufferGetBaseAddress(b!)!, Int32(v), CVPixelBufferGetDataSize(b!))
    CVPixelBufferUnlockBaseAddress(b!, [])
    return b!
}
let pictures = [buffer(20), buffer(220)]
final class Job: @unchecked Sendable {
    let name: String, writer: AVAssetWriter, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor
    init(_ name: String, fragments: Bool, reorder: Bool) {
        self.name = name
        let url = URL(fileURLWithPath: folder).appendingPathComponent(name + ".mp4")
        try? FileManager.default.removeItem(at: url)
        writer = try! AVAssetWriter(outputURL: url, fileType: .mp4)
        if fragments { writer.movieFragmentInterval = CMTime(value: 5, timescale: 1) }
        var c: [String: Any] = [AVVideoAverageBitRateKey: 1_000_000, AVVideoExpectedSourceFrameRateKey: 30, AVVideoMaxKeyFrameIntervalKey: 60,
                                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]
        if !reorder { c[AVVideoAllowFrameReorderingKey] = false }
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h, AVVideoCompressionPropertiesKey: c])
        input.expectsMediaDataInRealTime = true
        writer.add(input)
        adaptor = .init(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        precondition(writer.startWriting()); writer.startSession(atSourceTime: .zero)
    }
    func run() {
        let start = CACurrentMediaTime()
        var n = 0, state = UInt32(name.hashValue & 0xffff) | 1
        while CACurrentMediaTime() - start < minutes * 60 {
            guard writer.status == .writing else {
                let e = writer.error! as NSError
                print("BROKE \(name) at \(Double(n) / 30) s: \(e.code) underlying \(String(describing: e.userInfo[NSUnderlyingErrorKey]))")
                return
            }
            if paced { usleep(useconds_t(max(0, start + Double(n) / 30 - CACurrentMediaTime()) * 1e6)) }
            guard input.isReadyForMoreMediaData else { usleep(1000); continue }
            autoreleasepool { _ = adaptor.append(pictures[(n / 3) % 2], withPresentationTime: CMTime(value: CMTimeValue(n * 20), timescale: 600)) }
            state = state &* 1664525 &+ 1013904223
            n += skips && (state >> 16) % 100 == 0 ? 3 : 1
        }
        let done = DispatchSemaphore(value: 0)
        input.markAsFinished(); writer.finishWriting { done.signal() }; done.wait()
        print("KEPT \(name) status \(writer.status.rawValue), \(n / 30) s of video")
    }
    var skips: Bool { name.contains("skips") }
}
let group = DispatchGroup()
for i in paced ? ["1"] : ["1", "2-skips"] {
    for (name, f, r) in [("fragments+reorder", true, true), ("fragments", true, false), ("reorder", false, true)] {
        let job = Job("\(name)-\(i)", fragments: f, reorder: r)
        group.enter()
        Thread { job.run(); group.leave() }.start()
    }
}
group.wait()
