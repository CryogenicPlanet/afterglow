import Foundation
import Testing
@testable import AfterglowCore

private let rate: Float = 48_000

/// Runs `signal` (a function of seconds) through the analyzer at 60 ticks a second.
private func run(seconds: Float, _ signal: (Float) -> Float) -> (beats: [Float], last: Levels) {
    var analyzer = BeatAnalyzer()
    var beats: [Float] = []
    var last = Levels()
    for tick in 3..<Int(seconds * 60) {
        let end = Int(Float(tick) / 60 * rate)
        let window = (end - BeatAnalyzer.windowSize..<end).map { signal(Float($0) / rate) }
        last = analyzer.process(window, sampleRate: rate, dt: 1 / 60)
        if last.beat { beats.append(Float(tick) / 60) }
    }
    return (beats, last)
}

private func kick(_ t: Float, every period: Float) -> Float {
    let phase = t.truncatingRemainder(dividingBy: period)
    return exp(-phase * 14) * sin(2 * .pi * 60 * phase)
}

@Test(arguments: [Float(1), 0.05, 0.01]) func findsEveryKickAtAnyVolume(volume: Float) {
    // 120 BPM under a steady pad: 16 kicks in 8 seconds.
    let (beats, _) = run(seconds: 8) { volume * (0.7 * kick($0, every: 0.5) + 0.1 * sin(2 * .pi * 440 * $0)) }
    #expect((14...17).contains(beats.count))
    let gaps = zip(beats.dropFirst(), beats).map { $0 - $1 }.dropFirst()
    #expect(gaps.allSatisfy { abs($0 - 0.5) < 0.05 })
}

@Test func silenceIsDark() {
    let (beats, last) = run(seconds: 3) { _ in 0 }
    #expect(beats.isEmpty)
    #expect(last == Levels())
}

@Test func steadyToneIsNotABeat() {
    #expect(run(seconds: 5) { 0.5 * sin(2 * .pi * 80 * $0) }.beats.count <= 1)
}

@Test func bandsSeparate() {
    let treble = run(seconds: 2) { 0.4 * sin(2 * .pi * 7_000 * $0) }.last
    #expect(treble.high > 0.9 && treble.bass < 0.1)
}

@Test func locksToTheBeatUnderABusyBassLine() {
    // 164 BPM rock: kick and snare alternate under an eighth-note bass line and a held chord.
    let beat: Float = 60 / 164
    // Fixed pseudo-random noise, so the test always sees the same mix.
    let noise = (0..<9_600).map { sin(Float($0) * 12.9898) * 43_758.547 }.map { ($0 - $0.rounded(.down)) * 2 - 1 }
    let (beats, _) = run(seconds: 14) { t in
        let index = Int(t / beat)
        let phase = t - Float(index) * beat
        let drum = index % 2 == 0
            ? 0.6 * exp(-phase * 18) * sin(2 * .pi * 58 * phase) + 0.15 * exp(-phase * 200) * noise[Int(phase * rate) % 9_600]
            : 0.35 * exp(-phase * 22) * noise[Int(phase * rate) % 9_600]
        let note = t.truncatingRemainder(dividingBy: beat / 2)
        let bass = 0.4 * min(1, note * 150) * exp(-note * 2) * sin(2 * .pi * 98 * t)
        return drum + bass + 0.08 * (sin(2 * .pi * 330 * t) + sin(2 * .pi * 494 * t))
    }
    // The first few seconds go into learning the tempo.
    let settled = beats.filter { $0 > 5 }
    let onGrid = settled.count { time in
        let offset = (time / beat).truncatingRemainder(dividingBy: 1) * beat
        return offset < 0.07 || offset > beat - 0.07
    }
    let expected = Int(9 / beat)
    #expect(onGrid >= expected * 9 / 10, "caught \(onGrid) of \(expected) drum hits")
    #expect(settled.count - onGrid <= expected / 10, "\(settled.count - onGrid) false beats")
}
