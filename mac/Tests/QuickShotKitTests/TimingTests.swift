import XCTest
import CoreMedia
@testable import QuickShotKit
final class TimingTests: XCTestCase {
    static func realtime() {
        var tb = mach_timebase_info(); mach_timebase_info(&tb)
        let ms = { (n: Double) in UInt32(n * 1e6 * Double(tb.denom) / Double(tb.numer)) }
        var p = thread_time_constraint_policy(period: ms(33.3), computation: ms(3), constraint: ms(8), preemptible: 1)
        let n = mach_msg_type_number_t(MemoryLayout<thread_time_constraint_policy>.size / MemoryLayout<integer_t>.size)
        let r = withUnsafeMutablePointer(to: &p) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { thread_policy_set(mach_thread_self(), thread_policy_flavor_t(THREAD_TIME_CONSTRAINT_POLICY), $0, n) } }
        print("TIMING realtime result \(r)")
    }
    func jitter(_ name: String, rt: Bool) {
        let done = expectation(description: name)
        let t = Thread {
            if rt { Self.realtime() }
            var late: [Double] = []
            let clock = CMClockGetHostTimeClock(), start = CMClockGetTime(clock).seconds
            for i in 1...90 {
                let due = start + Double(i) / 30
                let now = CMClockGetTime(clock).seconds
                if due > now { mach_wait_until(CMClockConvertHostTimeToSystemUnits(CMTime(seconds: due, preferredTimescale: 1_000_000_000))) }
                late.append((CMClockGetTime(clock).seconds - due) * 1000)
            }
            late.sort()
            print("TIMING \(name) late ms: median \(Int(late[45])) p90 \(Int(late[81])) max \(Int(late[89])) over33 \(late.filter { $0 > 33 }.count)/90")
            done.fulfill()
        }
        t.qualityOfService = .userInteractive; t.start()
        wait(for: [done], timeout: 20)
    }
    func testTiming() async throws {
        print("TIMING cpus \(ProcessInfo.processInfo.activeProcessorCount)")
        let top = Process(); top.executableURL = URL(fileURLWithPath: "/bin/bash")
        top.arguments = ["-c", "top -l 2 -n 6 -o cpu -stats command,cpu | tail -8 | sed 's/^/TIMING top /'; uptime | sed 's/^/TIMING /'"]
        try top.run(); top.waitUntilExit()
        jitter("idle", rt: false); jitter("idle-rt", rt: true)
        let (id, _) = try await Screenshot.captureDisplays().first!
        for s in ["a", "b"] {
            let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + s + ".mp4")
            let r = Recorder(.init(display: id, area: Box(0, 0, 640, 360), scale: 1, cursor: false, sound: .silent, file: f))
            let task = Task { await r.run() }
            while !r.ready { try await Task.sleep(nanoseconds: 10_000_000) }
            jitter("recording-\(s)", rt: s == "b")
            r.stop(); print("TIMING", await task.value)
        }
    }
}
