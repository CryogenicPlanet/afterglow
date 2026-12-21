import Accelerate
import Foundation

/// What the glow needs to know about the music right now. Bands are 0...1.
public struct Levels: Sendable, Equatable {
    public var bass: Float = 0
    public var mid: Float = 0
    public var high: Float = 0
    /// True only on the tick a kick/onset is detected.
    public var beat = false
    public init() {}
}

/// Turns the most recent window of mono samples into band levels and beats.
/// Levels are auto-gained, so quiet and loud tracks (and any system volume) glow alike.
public struct BeatAnalyzer {
    public static let windowSize = 2048
    private static let onsetBands = 24
    /// The lowest bands, about 40 to 130 Hz.
    private static let kickBands = 5

    private struct Band {
        let range: ClosedRange<Float>
        var peak: Float = 0
        var level: Float = 0
    }

    private let fft = vDSP.FFT(log2n: 11, radix: .radix2, ofType: DSPSplitComplex.self)
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized,
                                     count: BeatAnalyzer.windowSize, isHalfWindow: false)
    private var bass = Band(range: 35...140)
    private var mid = Band(range: 300...2_000)
    private var high = Band(range: 4_000...12_000)
    /// Log energy in 24 bands for the last two ticks, for spotting onsets.
    private var history: [[Float]] = []
    private var tracker = BeatTracker()
    private var bassAverage: Float = 0
    private var previousBass: Float = 0
    private var sinceBeat: Float = 1

    public init() {}

    public mutating func process(_ samples: [Float], sampleRate: Float, dt: Float) -> Levels {
        guard samples.count == Self.windowSize, sampleRate > 0 else { return Levels() }
        let power = spectrum(samples)

        func amplitude(_ range: ClosedRange<Float>) -> Float {
            let binWidth = sampleRate / Float(Self.windowSize)
            let low = max(1, Int(range.lowerBound / binWidth))
            let top = min(power.count - 1, max(low, Int(range.upperBound / binWidth)))
            return (power[low...top].reduce(0, +) / Float(top - low + 1)).squareRoot()
        }
        let raw = (bass: amplitude(bass.range), mid: amplitude(mid.range), high: amplitude(high.range))
        // Without a floor tied to the loudest band, auto-gain would turn leakage into fake bass.
        let floor = max(0.0005, 0.02 * max(raw.bass, raw.mid, raw.high, bass.peak, mid.peak, high.peak))
        let rawBass = Self.gain(&bass, raw.bass, floor: floor, dt)
        _ = Self.gain(&mid, raw.mid, floor: floor, dt)
        _ = Self.gain(&high, raw.high, floor: floor, dt)

        // Onset strength: energy arriving in many bands at once, whatever the loudness.
        let loudest = max(bass.peak, mid.peak, high.peak)
        let bands = (0..<Self.onsetBands).map { index in
            let step = powf(10_000 / 40, 1 / Float(Self.onsetBands))
            let low = 40 * powf(step, Float(index))
            let relative = amplitude(low...(low * step)) / loudest
            // The kick is judged by real loudness: compressed, a soft bass note looks just as big.
            return index < Self.kickBands ? 2 * relative : log1p(30 * relative)
        }
        var flux: Float = 0
        var lowFlux: Float = 0
        if let before = history.first {
            for index in bands.indices {
                let rise = max(0, bands[index] - before[index])
                flux += rise
                if index < Self.kickBands { lowFlux += rise }
            }
            flux /= Float(Self.onsetBands)
            lowFlux /= Float(Self.kickBands)
        }
        history = Array((history + [bands]).suffix(2))
        let tracked = tracker.advance(onset: 0.7 * flux + 0.3 * lowFlux, kick: 0.5 * flux + 0.5 * lowFlux, dt: dt)

        // Until the tempo is known, flash when the bass jumps clear of its recent average.
        sinceBeat += dt
        let jump = sinceBeat > 0.22 && rawBass > 0.3
            && rawBass > bassAverage * 1.35 && rawBass > previousBass * 1.03
        bassAverage += (rawBass - bassAverage) * min(1, dt / 0.45)
        previousBass = rawBass
        let isBeat = tracker.isLocked ? tracked : jump
        if isBeat { sinceBeat = 0 }

        var levels = Levels()
        levels.bass = bass.level
        levels.mid = mid.level
        levels.high = high.level
        levels.beat = isBeat
        return levels
    }

    /// Normalises against a slowly decaying peak, then smooths: fast up, slow down.
    private static func gain(_ band: inout Band, _ value: Float, floor: Float, _ dt: Float) -> Float {
        band.peak = max(value, band.peak * exp(-dt / 12), floor)
        let normal = min(1, value / band.peak)
        let target = normal * normal.squareRoot()
        band.level += (target - band.level) * min(1, dt / (target > band.level ? 0.02 : 0.22))
        return normal
    }

    private func spectrum(_ samples: [Float]) -> [Float] {
        let half = Self.windowSize / 2
        guard let fft else { return Array(repeating: 0, count: half) }
        let windowed = vDSP.multiply(samples, window)
        var real = [Float](repeating: 0, count: half)
        var imag = [Float](repeating: 0, count: half)
        var power = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { realBuffer in
            imag.withUnsafeMutableBufferPointer { imagBuffer in
                guard let realBase = realBuffer.baseAddress, let imagBase = imagBuffer.baseAddress else { return }
                var split = DSPSplitComplex(realp: realBase, imagp: imagBase)
                windowed.withUnsafeBytes { bytes in
                    vDSP.convert(interleavedComplexVector: Array(bytes.bindMemory(to: DSPComplex.self)),
                                 toSplitComplexVector: &split)
                }
                fft.forward(input: split, output: &split)
                vDSP.squareMagnitudes(split, result: &power)
            }
        }
        // Scale so a full-scale sine reads as roughly 1.
        return vDSP.multiply(1 / Float(half * half / 4), power)
    }
}
