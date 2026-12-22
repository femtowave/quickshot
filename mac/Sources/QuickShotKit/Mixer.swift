/// Mixes timestamped 48 kHz stereo sources into one continuous track.
/// Gaps become silence, so the sound stays aligned with the video clock.
public struct Mixer {
    public static let rate = 48_000
    /// Smaller timestamp errors than this are jitter, not a gap.
    private static let jitter = 960
    private static let maxAhead = rate * 30

    /// Frames already handed out.
    public private(set) var written = 0
    private var pending: [Float] = []
    private var next: [Int: Int] = [:]

    public init() {}

    /// Forget continuity, for example after a pause.
    public mutating func restart() { next = [:] }

    /// Add interleaved stereo samples whose first frame plays at frame `at`.
    public mutating func add(source: Int, at: Int, _ stereo: [Float]) {
        var pos = at
        if let expected = next[source], abs(at - expected) <= Self.jitter { pos = expected }
        let frames = stereo.count / 2
        next[source] = pos + frames
        guard pos + frames > written, pos <= written + Self.maxAhead else { return }
        let skip = max(0, written - pos)
        let start = (pos + skip - written) * 2, count = (frames - skip) * 2
        if pending.count < start + count {
            pending.append(contentsOf: repeatElement(0, count: start + count - pending.count))
        }
        for i in 0..<count {
            let value = stereo[skip * 2 + i]
            if value.isFinite { pending[start + i] += value }
        }
    }

    /// Remove everything up to frame `end`, padded with silence.
    public mutating func take(until end: Int) -> [Float] {
        guard end > written else { return [] }
        let count = (end - written) * 2
        var out = pending.prefix(count).map { min(max($0, -1), 1) }
        out.append(contentsOf: repeatElement(0, count: count - out.count))
        pending.removeFirst(min(count, pending.count))
        written = end
        return out
    }
}
