import AVFoundation
import ScreenCaptureKit

/// Records part of a display to H.264 MP4 at a constant 30 fps.
///
/// ScreenCaptureKit only sends frames when the screen changes, so a clock
/// writes the newest frame at every tick. That keeps still scenes, pauses and
/// the final length correct. Sound is mixed on the same clock.
public final class Recorder: NSObject, @unchecked Sendable {
    public struct Request: Sendable {
        public var display: CGDirectDisplayID
        /// Physical pixels from the display's top-left corner, with even sides.
        public var area: Box
        public var scale: CGFloat
        public var cursor: Bool
        public var sound: Sound
        public var file: URL
        public init(display: CGDirectDisplayID, area: Box, scale: CGFloat, cursor: Bool, sound: Sound, file: URL) {
            self.display = display; self.area = area; self.scale = scale
            self.cursor = cursor; self.sound = sound; self.file = file
        }
    }
    public enum Outcome: Sendable {
        case saved(skipped: Int, interrupted: Bool)
        case canceled
        case failed(String, partial: URL?)
    }

    public static let fps = 30
    private static let videoScale: CMTimeScale = 600
    /// Hold sound back briefly so that late buffers from either source still fit.
    private static let audioDelay = 0.3

    private struct Chunk { let source: Int, time: Double, samples: [Float] }

    private let request: Request
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "QuickShot.capture", qos: .userInteractive)

    // Guarded by `lock`.
    private var latest: CVPixelBuffer?
    private var chunks: [Chunk] = []
    private var stopRequested = false, pauseRequested = false, isReady = false, interrupted = false
    private var elapsedMs = 0, audioProblem: String?

    // Used only by the recording task.
    private var stream: SCStream?
    private var microphone: AVCaptureSession?
    private var microphoneClock: CMClock?
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var audioInput: AVAssetWriterInput?
    private var audioFormat: CMAudioFormatDescription?
    private var mixer = Mixer()
    private var audioBacklog: [CMSampleBuffer] = []
    private(set) var busyTicks = 0
    private var observers: [NSObjectProtocol] = []

    public init(_ request: Request) { self.request = request }

    // MARK: Control, from any thread

    public var ready: Bool { lock.withLock { isReady } }
    public var milliseconds: Int { lock.withLock { elapsedMs } }
    public var paused: Bool {
        get { lock.withLock { pauseRequested } }
        set { lock.withLock { pauseRequested = newValue } }
    }
    public func stop() { lock.withLock { stopRequested = true } }
    private func interrupt() { lock.withLock { interrupted = true; stopRequested = true } }
    private var stopping: Bool { lock.withLock { stopRequested } }

    // MARK: Recording

    public func run() async -> Outcome {
        // Keep the Mac awake, and keep App Nap from delaying the frame clock.
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled, .latencyCritical], reason: "Recording the screen")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        let part = request.file.appendingPathExtension("part.mp4")
        do {
            try prepareWriter(part)
            try await startCapture()
            let skipped = try await runLoop()
            await stopCapture()
            guard let skipped else {
                writer?.cancelWriting()
                try? FileManager.default.removeItem(at: part)
                return .canceled
            }
            try await finishWriter()
            try FileManager.default.moveItem(at: part, to: request.file)
            return .saved(skipped: skipped, interrupted: lock.withLock { interrupted })
        } catch {
            await stopCapture()
            let message = (error as? CaptureError)?.message ?? error.localizedDescription
            if writer?.status == .writing { await writer?.finishWriting() }
            // Keep a non-empty partial file for possible recovery.
            let size = (try? part.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if size == 0 { try? FileManager.default.removeItem(at: part) }
            return .failed(message, partial: size > 0 ? part : nil)
        }
    }

    private func prepareWriter(_ url: URL) throws {
        let w = request.area.width, h = request.area.height
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: min(max(w * h * 5, 1_000_000), 32_000_000),
                AVVideoExpectedSourceFrameRateKey: Self.fps,
                AVVideoMaxKeyFrameIntervalKey: Self.fps * 2,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ] as [String: Any],
        ])
        video.expectsMediaDataInRealTime = true
        guard writer.canAdd(video) else { throw CaptureError(message: "H.264 \(w) × \(h)") }
        writer.add(video)
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)

        if request.sound != .silent {
            let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Mixer.rate,
                AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160_000,
            ])
            audio.expectsMediaDataInRealTime = true
            guard writer.canAdd(audio) else { throw CaptureError(message: "AAC") }
            writer.add(audio)
            audioInput = audio
            var pcm = AudioStreamBasicDescription(
                mSampleRate: Double(Mixer.rate), mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
            try check(CMAudioFormatDescriptionCreate(allocator: nil, asbd: &pcm, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                                     magicCookie: nil, extensions: nil, formatDescriptionOut: &audioFormat))
        }
        guard writer.startWriting() else { throw writer.error ?? CaptureError(message: "AVAssetWriter") }
        writer.startSession(atSourceTime: .zero)
        self.writer = writer
        videoInput = video
    }

    private func startCapture() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == request.display }) else {
            throw CaptureError(message: "Display unavailable")
        }
        let config = SCStreamConfiguration()
        let area = request.area, scale = request.scale
        config.sourceRect = CGRect(x: CGFloat(area.left) / scale, y: CGFloat(area.top) / scale,
                                   width: CGFloat(area.width) / scale, height: CGFloat(area.height) / scale)
        config.width = area.width
        config.height = area.height
        config.captureResolution = .best
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.itur_709
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(Self.fps))
        config.queueDepth = 6
        config.showsCursor = request.cursor
        if request.sound.usesSystem {
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.sampleRate = Mixer.rate
            config.channelCount = 2
        }
        let stream = SCStream(filter: displayFilter(content, display), configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        if request.sound.usesSystem { try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue) }
        try await stream.startCapture()
        self.stream = stream
        if request.sound.usesMicrophone { try startMicrophone() }
    }

    private func startMicrophone() throws {
        guard let device = AVCaptureDevice.default(for: .audio) else { throw CaptureError(message: UI.microphone) }
        let session = AVCaptureSession()
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Mixer.rate, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        guard session.canAddInput(input) else { throw CaptureError(message: UI.microphone) }
        session.addInput(input)
        guard session.canAddOutput(output) else { throw CaptureError(message: UI.microphone) }
        session.addOutput(output)
        output.setSampleBufferDelegate(self, queue: queue)
        lock.withLock { microphoneClock = session.synchronizationClock }
        session.startRunning()
        microphone = session
        // Without this, losing the microphone would silently record the rest without it.
        observers = [(AVCaptureSession.runtimeErrorNotification, session as AnyObject),
                     (AVCaptureDevice.wasDisconnectedNotification, device as AnyObject)].map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { [weak self] _ in self?.interrupt() }
        }
    }

    private func stopCapture() async {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        microphone?.stopRunning()
        microphone = nil
        if let stream { try? await stream.stopCapture() }
        stream = nil
    }

    private static func now() -> Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }
    /// Task.sleep and coalesced timers can be tens of milliseconds late.
    private static func wait(until time: Double) {
        mach_wait_until(CMClockConvertHostTimeToSystemUnits(CMTime(seconds: time, preferredTimescale: 1_000_000_000)))
    }
    private static func wait(_ seconds: Double) { wait(until: now() + seconds) }

    /// On a busy Mac, even the highest ordinary priority wakes up tens of
    /// milliseconds late. Each tick needs little work, but on time.
    private static func requestRealTime() {
        var base = mach_timebase_info()
        mach_timebase_info(&base)
        let ticks = { (ms: Double) in UInt32(ms * 1e6 * Double(base.denom) / Double(base.numer)) }
        var policy = thread_time_constraint_policy(period: ticks(1000 / Double(fps)), computation: ticks(5), constraint: ticks(15), preemptible: 1)
        let count = MemoryLayout<thread_time_constraint_policy>.size / MemoryLayout<integer_t>.size
        withUnsafeMutablePointer(to: &policy) {
            $0.withMemoryRebound(to: integer_t.self, capacity: count) {
                // Recording still works at ordinary priority if this is refused.
                _ = thread_policy_set(pthread_mach_thread_np(pthread_self()), thread_policy_flavor_t(THREAD_TIME_CONSTRAINT_POLICY),
                                      $0, mach_msg_type_number_t(count))
            }
        }
    }

    /// The frame clock blocks, so it gets its own thread instead of a shared one.
    private func runLoop() async throws -> Int? {
        try await withCheckedThrowingContinuation { done in
            let thread = Thread {
                Self.requestRealTime()
                done.resume(with: Result { try self.loop() })
            }
            thread.name = "QuickShot.clock"
            thread.qualityOfService = .userInteractive
            thread.start()
        }
    }

    /// Returns the number of skipped frames, or nil when stopped before the first frame.
    private func loop() throws -> Int? {
        let wait = Self.now()
        while lock.withLock({ latest == nil }) {
            if stopping { return nil }
            if Self.now() - wait > 8 { throw CaptureError(message: "No frames") }
            Self.wait(0.005)
        }
        var origin = Self.now(), resumedAt = origin
        var next = 0, lastWritten = -1, skipped = 0
        lock.withLock { isReady = true; chunks.removeAll() }

        while !stopping {
            if paused {
                let start = Self.now()
                while paused && !stopping {
                    // Sound from before the pause can still be on its way.
                    collect(origin: origin, from: resumedAt, to: start)
                    Self.wait(0.01)
                }
                if stopping { break }
                collect(origin: origin, from: resumedAt, to: start)
                resumedAt = Self.now()
                origin += resumedAt - start
                mixer.restart()
            }
            let elapsed = Self.now() - origin
            let frame = max(next, Int(elapsed * Double(Self.fps)))
            skipped += frame - next
            if try append(frame) { lastWritten = frame } else { skipped += 1; busyTicks += 1 }
            next = frame + 1
            collect(origin: origin, from: resumedAt, to: .infinity)
            try writeSound(until: Int((elapsed - Self.audioDelay) * Double(Mixer.rate)))
            lock.withLock { elapsedMs = frame * 1000 / Self.fps }
            if let problem = lock.withLock({ audioProblem }) { throw CaptureError(message: problem) }

            // A stalled encoder must not look like a working recording.
            if frame - lastWritten > Self.fps * 10 { throw CaptureError(message: "The video encoder stopped responding") }
            Self.wait(until: origin + Double(next) / Double(Self.fps))
        }
        // Let the last sound arrive, then trim it to the length of the video.
        if request.sound != .silent && !paused {
            let end = Self.now()
            Self.wait(Self.audioDelay)
            collect(origin: origin, from: resumedAt, to: end)
        }
        let limit = Self.now() + 5
        while lastWritten < next - 1, Self.now() < limit {
            if try append(next - 1) { lastWritten = next - 1 } else { Self.wait(0.005) }
        }
        guard lastWritten >= 0 else { return nil }
        videoInput?.markAsFinished()
        try writeSound(until: next * Mixer.rate / Self.fps)
        while !audioBacklog.isEmpty, Self.now() < limit {
            Self.wait(0.005)
            try flushSound()
        }
        audioInput?.markAsFinished()
        writer?.endSession(atSourceTime: CMTime(value: CMTimeValue(next * Int(Self.videoScale) / Self.fps), timescale: Self.videoScale))
        return skipped
    }

    private func append(_ frame: Int) throws -> Bool {
        guard writer?.status == .writing else { throw writer?.error ?? CaptureError(message: "AVAssetWriter") }
        guard videoInput?.isReadyForMoreMediaData == true, let buffer = lock.withLock({ latest }) else { return false }
        let time = CMTime(value: CMTimeValue(frame * Int(Self.videoScale) / Self.fps), timescale: Self.videoScale)
        guard adaptor?.append(buffer, withPresentationTime: time) == true else {
            throw writer?.error ?? CaptureError(message: "AVAssetWriter")
        }
        return true
    }

    private func finishWriter() async throws {
        await writer?.finishWriting()
        if writer?.status != .completed { throw writer?.error ?? CaptureError(message: "AVAssetWriter") }
    }

    // MARK: Sound

    /// Move sound captured in [from, to) onto the recording's timeline.
    private func collect(origin: Double, from: Double, to: Double) {
        let arrived = lock.withLock { () -> [Chunk] in
            defer { chunks.removeAll(keepingCapacity: true) }
            return chunks
        }
        for chunk in arrived {
            var time = chunk.time, samples = chunk.samples[...]
            if time < from {
                let cut = Int(((from - time) * Double(Mixer.rate)).rounded(.up)) * 2
                guard cut < samples.count else { continue }
                samples = samples.dropFirst(cut)
                time += Double(cut / 2) / Double(Mixer.rate)
            }
            if to.isFinite {
                let keep = Int((to - time) * Double(Mixer.rate)) * 2
                guard keep > 0 else { continue }
                samples = samples.prefix(keep)
            }
            // Leave headroom for two sources, with the same gain as on Windows.
            let gain: Float = request.sound == .mixed ? 0.64 : 1
            mixer.add(source: chunk.source, at: Int(((time - origin) * Double(Mixer.rate)).rounded()), samples.map { $0 * gain })
        }
    }

    private func writeSound(until frame: Int) throws {
        guard audioInput != nil else { return }
        let start = mixer.written
        let samples = mixer.take(until: frame)
        if !samples.isEmpty { audioBacklog.append(try soundBuffer(samples, at: start)) }
        try flushSound()
    }
    private func flushSound() throws {
        while let first = audioBacklog.first, audioInput?.isReadyForMoreMediaData == true {
            guard audioInput?.append(first) == true else { throw writer?.error ?? CaptureError(message: "AAC") }
            audioBacklog.removeFirst()
        }
    }
    private func soundBuffer(_ samples: [Float], at frame: Int) throws -> CMSampleBuffer {
        let bytes = samples.count * MemoryLayout<Float>.size
        var block: CMBlockBuffer?
        try check(CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                                     customBlockSource: nil, offsetToData: 0, dataLength: bytes,
                                                     flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block))
        guard let block, let audioFormat else { throw CaptureError(message: "PCM") }
        try check(samples.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes)
        })
        var buffer: CMSampleBuffer?
        try check(CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: block, formatDescription: audioFormat, sampleCount: samples.count / 2,
            presentationTimeStamp: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(Mixer.rate)),
            packetDescriptions: nil, sampleBufferOut: &buffer))
        guard let buffer else { throw CaptureError(message: "PCM") }
        return buffer
    }
    private func check(_ status: OSStatus) throws {
        if status != noErr { throw CaptureError(message: "OSStatus \(status)") }
    }

    /// Interleaved 48 kHz stereo from whatever layout the source delivers.
    static func stereo(_ buffer: CMSampleBuffer) -> [Float]? {
        guard let format = buffer.formatDescription?.audioStreamBasicDescription,
              format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32, Int(format.mSampleRate) == Mixer.rate, format.mChannelsPerFrame > 0 else { return nil }
        let frames = buffer.numSamples, channels = Int(format.mChannelsPerFrame)
        let planar = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        return try? buffer.withAudioBufferList { list, _ -> [Float] in
            var out = [Float](repeating: 0, count: frames * 2)
            for side in 0..<2 {
                let channel = min(side, channels - 1)
                let source = list[planar ? min(channel, list.count - 1) : 0]
                guard let data = source.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let step = planar ? 1 : channels, offset = planar ? 0 : channel
                let available = Int(source.mDataByteSize) / MemoryLayout<Float>.size
                for i in 0..<frames where i * step + offset < available { out[i * 2 + side] = data[i * step + offset] }
            }
            return out
        }
    }
    private func receive(_ buffer: CMSampleBuffer, source: Int, time: Double) {
        guard buffer.numSamples > 0 else { return }
        let samples = Self.stereo(buffer)
        lock.withLock {
            guard isReady else { return }
            if let samples { chunks.append(Chunk(source: source, time: time, samples: samples)) }
            else { audioProblem = "Unsupported audio format" }
        }
    }
}

extension Recorder: SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    public func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard buffer.isValid else { return }
        if type == .audio { receive(buffer, source: 0, time: buffer.presentationTimeStamp.seconds); return }
        guard type == .screen, let image = buffer.imageBuffer,
              let info = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let status = info[.status] as? Int, status == SCFrameStatus.complete.rawValue else { return }
        lock.withLock { latest = image }
    }
    /// macOS can end capture itself, for example from its own menu bar control.
    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        interrupt()
    }
    public func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let host = CMClockGetHostTimeClock()
        var time = buffer.presentationTimeStamp
        if let clock = lock.withLock({ microphoneClock }) { time = CMSyncConvertTime(time, from: clock, to: host) }
        receive(buffer, source: 1, time: time.seconds)
    }
}
