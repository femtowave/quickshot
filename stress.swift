// Which writer setting makes AVAssetWriter fail part-way? 12 real-time writers, 3 for each setting.
import AVFoundation
setvbuf(stdout, nil, _IOLBF, 0)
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
        var next = 0, dropped = 0
        while CACurrentMediaTime() - start < minutes * 60 {
            let n = max(next, Int((CACurrentMediaTime() - start) * 30))
            dropped += n - next
            next = n + 1
            autoreleasepool {
                if writer.status == .writing, input.isReadyForMoreMediaData {
                    _ = adaptor.append(pictures[(n / 3) % 2], withPresentationTime: CMTime(value: CMTimeValue(n * 20), timescale: 600))
                } else { dropped += 1 }
            }
            if writer.status == .failed {
                let e = writer.error! as NSError
                print("BROKE \(name) at \(Double(n) / 30) s: \(e.code) underlying \(String(describing: e.userInfo[NSUnderlyingErrorKey]))")
                return
            }
            Thread.sleep(forTimeInterval: max(0, start + Double(next) / 30 - CACurrentMediaTime()))
        }
        let done = DispatchSemaphore(value: 0)
        input.markAsFinished(); writer.finishWriting { done.signal() }; done.wait()
        print("KEPT \(name) status \(writer.status.rawValue), \(dropped) dropped")
    }
}
let group = DispatchGroup()
for i in 1...3 {
    for (name, f, r) in [("fragments+reorder", true, true), ("fragments", true, false), ("reorder", false, true), ("plain", false, false)] {
        let job = Job("\(name)-\(i)", fragments: f, reorder: r)
        group.enter()
        Thread { job.run(); group.leave() }.start()
    }
}
group.wait()
