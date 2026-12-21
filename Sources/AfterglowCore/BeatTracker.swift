import Foundation

/// Finds the song's tempo and where the beats fall, then predicts the next ones. Reacting to each
/// drum hit looks jittery, because real songs are full of off-beat hits and missing kicks.
struct BeatTracker {
    /// Onset strength is kept on a fixed grid, so a late or early frame doesn't bend the tempo.
    private static let rate: Float = 60
    private static let capacity = 480
    private static let tempos = stride(from: Float(70), through: 180, by: 0.5).map { $0 }

    private var onsets: [Float] = []
    /// The same onsets with the kick drum brought forward; hi-hats often mark the off-beat instead.
    private var kicks: [Float] = []
    private var carry: Float = 0
    private var sinceEstimate = 0
    private var bpm: Float = 0
    /// 0...1 through the current beat.
    private var phase: Float = 0
    private var sinceBeat: Float = 1
    private var disagreements = 0
    private(set) var isLocked = false

    /// Feeds one frame; returns true when a predicted beat falls inside it.
    mutating func advance(onset: Float, kick: Float, dt: Float) -> Bool {
        carry += dt * Self.rate
        while carry >= 0.5 {
            carry -= 1
            onsets.append(onset)
            kicks.append(kick)
            sinceEstimate += 1
        }
        if onsets.count > Self.capacity {
            onsets.removeFirst(onsets.count - Self.capacity)
            kicks.removeFirst(kicks.count - Self.capacity)
        }

        sinceBeat += dt
        phase += dt * bpm / 60
        if sinceEstimate >= 20, onsets.count >= 180 {
            sinceEstimate = 0
            estimate()
        }
        guard phase >= 1 else { return false }
        phase -= phase.rounded(.down)
        guard isLocked, sinceBeat > 0.6 * 60 / bpm else { return false }
        sinceBeat = 0
        return true
    }

    private mutating func estimate() {
        let count = onsets.count
        let mean = onsets.reduce(0, +) / Float(count)
        guard mean > 0.004 else {
            isLocked = false
            return
        }
        // Recent music matters most, so tempo changes and new songs take over within seconds.
        let weighted = onsets.indices.map { (onsets[$0] - mean) * exp(-Float(count - 1 - $0) / 260) }

        // A true tempo also explains the eighth and sixteenth notes; a lookalike such as 5/4 doesn't.
        func strength(_ bpm: Float) -> Float {
            func magnitude(_ cyclesPerTick: Float) -> Float {
                let step = 2 * Float.pi * cyclesPerTick
                var real: Float = 0, imaginary: Float = 0
                for index in weighted.indices {
                    real += weighted[index] * cos(step * Float(index))
                    imaginary += weighted[index] * sin(step * Float(index))
                }
                return (real * real + imaginary * imaginary).squareRoot()
            }
            let frequency = bpm / 60 / Self.rate
            let octaves = log2(bpm / 122) / 0.65
            let familiar: Float = abs(bpm - self.bpm) < 3 ? 1.2 : 1
            return (magnitude(frequency) + 0.7 * magnitude(2 * frequency) + 0.7 * magnitude(4 * frequency)) * exp(-0.5 * octaves * octaves) * familiar
        }
        let best = Self.tempos.map { (bpm: $0, score: strength($0)) }.max { $0.score < $1.score }
        guard let best else { return }

        // Slide a comb with that spacing over the onsets; the best fit is where the beats are.
        let period = 60 * Self.rate / best.bpm
        func fit(_ offset: Float) -> Float {
            var sum: Float = 0, weight: Float = 0
            var position = Float(count - 1) - offset
            while position >= 1 {
                let index = Int(position), fraction = position - Float(index)
                let next = index + 1 < count ? kicks[index + 1] : kicks[index]
                let recency = exp(-(Float(count - 1) - position) / 260)
                sum += (kicks[index] * (1 - fraction) + next * fraction) * recency
                weight += recency
                position -= period
            }
            return weight > 0 ? sum / weight : 0
        }
        let offsets = stride(from: Float(0), to: period, by: 0.5).map { (offset: $0, score: fit($0)) }
        guard let peak = offsets.max(by: { $0.score < $1.score }) else { return }

        // An offset of 0 means a beat is landing right now. Onsets show up late, by `latency`.
        var measured = (peak.offset / Self.rate + Self.latency) * best.bpm / 60
        measured -= measured.rounded(.down)
        var error = measured - phase
        error -= error.rounded()

        if !isLocked || abs(best.bpm - bpm) > 6 || abs(error) > 0.2 {
            // Don't jump to a new reading until it has been seen a few times in a row.
            disagreements += 1
            if !isLocked || disagreements >= 4 {
                bpm = best.bpm
                phase = measured
                disagreements = 0
            }
        } else {
            disagreements = 0
            bpm += (best.bpm - bpm) * 0.4
            phase += error * 0.35
        }
        isLocked = peak.score > kicks.reduce(0, +) / Float(count) * 1.7
    }

    /// Half the analysis window plus the frame differencing.
    static let latency: Float = 0.05
}
