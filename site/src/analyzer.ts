// A port of BeatAnalyzer.swift and BeatTracker.swift, so the page hears music the way the app does.

export type Levels = { readonly bass: number; readonly mid: number; readonly high: number; readonly beat: boolean }

export const WINDOW = 2048
const HALF = WINDOW / 2
const ONSET_BANDS = 24
const KICK_BANDS = 5
const RATE = 60
const CAPACITY = 480
/** Half the analysis window plus the frame differencing. */
const LATENCY = 0.05
const TEMPOS = Array.from({ length: 221 }, (_, i) => 70 + i * 0.5)

const sum = (xs: readonly number[]): number => xs.reduce((a, b) => a + b, 0)

// ── Spectrum ────────────────────────────────────────────────────────────
const HANN = Float32Array.from({ length: WINDOW }, (_, i) => 0.5 - 0.5 * Math.cos((2 * Math.PI * i) / WINDOW))
const COS = Float32Array.from({ length: HALF }, (_, i) => Math.cos((2 * Math.PI * i) / WINDOW))
const SIN = Float32Array.from({ length: HALF }, (_, i) => -Math.sin((2 * Math.PI * i) / WINDOW))
const REVERSED = Uint16Array.from({ length: WINDOW }, (_, i) =>
  Array.from({ length: 11 }).reduce<number>((r, _b, b) => r | (((i >> b) & 1) << (10 - b)), 0),
)

const spectrum = (samples: Float32Array): Float32Array => {
  const re = Float32Array.from({ length: WINDOW }, (_, i) => samples[REVERSED[i]] * HANN[REVERSED[i]])
  const im = new Float32Array(WINDOW)
  for (let size = 2; size <= WINDOW; size *= 2) {
    const half = size / 2
    const step = WINDOW / size
    for (let start = 0; start < WINDOW; start += size) {
      for (let k = 0; k < half; k++) {
        const a = start + k
        const b = a + half
        const c = COS[k * step]
        const s = SIN[k * step]
        const tr = re[b] * c - im[b] * s
        const ti = re[b] * s + im[b] * c
        re[b] = re[a] - tr
        im[b] = im[a] - ti
        re[a] += tr
        im[a] += ti
      }
    }
  }
  return Float32Array.from({ length: HALF }, (_, i) => (16 * (re[i] * re[i] + im[i] * im[i])) / (HALF * HALF))
}

// ── Tempo and beats ─────────────────────────────────────────────────────
export class BeatTracker {
  readonly onsets: number[] = []
  /** Which ticks a beat landed on, in step with `onsets`. */
  readonly beats: boolean[] = []
  bpm = 0
  isLocked = false
  private readonly kicks: number[] = []
  private carry = 0
  private sinceEstimate = 0
  private phase = 0
  private sinceBeat = 1
  private disagreements = 0

  advance(onset: number, kick: number, dt: number): boolean {
    this.carry += dt * RATE
    while (this.carry >= 0.5) {
      this.carry -= 1
      this.onsets.push(onset)
      this.kicks.push(kick)
      this.beats.push(false)
      this.sinceEstimate += 1
    }
    const extra = this.onsets.length - CAPACITY
    if (extra > 0) for (const list of [this.onsets, this.kicks, this.beats]) list.splice(0, extra)

    this.sinceBeat += dt
    this.phase += (dt * this.bpm) / 60
    if (this.sinceEstimate >= 20 && this.onsets.length >= 180) {
      this.sinceEstimate = 0
      this.estimate()
    }
    if (this.phase < 1) return false
    this.phase -= Math.floor(this.phase)
    if (!this.isLocked || this.sinceBeat <= (0.6 * 60) / this.bpm) return false
    this.sinceBeat = 0
    return true
  }

  private estimate(): void {
    const { onsets, kicks } = this
    const count = onsets.length
    const mean = sum(onsets) / count
    if (mean <= 0.004) {
      this.isLocked = false
      return
    }
    const weighted = onsets.map((v, i) => (v - mean) * Math.exp(-(count - 1 - i) / 260))

    const magnitude = (cyclesPerTick: number): number => {
      const stepCos = Math.cos(2 * Math.PI * cyclesPerTick)
      const stepSin = Math.sin(2 * Math.PI * cyclesPerTick)
      let c = 1
      let s = 0
      let real = 0
      let imaginary = 0
      for (const w of weighted) {
        real += w * c
        imaginary += w * s
        const next = c * stepCos - s * stepSin
        s = s * stepCos + c * stepSin
        c = next
      }
      return Math.hypot(real, imaginary)
    }
    // A true tempo also explains the eighth and sixteenth notes; a lookalike such as 5/4 doesn't.
    const strength = (bpm: number): number => {
      const f = bpm / 60 / RATE
      const octaves = Math.log2(bpm / 122) / 0.65
      const familiar = Math.abs(bpm - this.bpm) < 3 ? 1.2 : 1
      return (magnitude(f) + 0.7 * magnitude(2 * f) + 0.7 * magnitude(4 * f)) * Math.exp(-0.5 * octaves * octaves) * familiar
    }
    const best = TEMPOS.map((bpm) => ({ bpm, score: strength(bpm) })).reduce((a, b) => (b.score > a.score ? b : a))

    // Slide a comb with that spacing over the onsets; the best fit is where the beats are.
    const period = (60 * RATE) / best.bpm
    const fit = (offset: number): number => {
      let total = 0
      let weight = 0
      for (let position = count - 1 - offset; position >= 1; position -= period) {
        const index = Math.floor(position)
        const fraction = position - index
        const next = index + 1 < count ? kicks[index + 1] : kicks[index]
        const recency = Math.exp(-(count - 1 - position) / 260)
        total += (kicks[index] * (1 - fraction) + next * fraction) * recency
        weight += recency
      }
      return weight > 0 ? total / weight : 0
    }
    const peak = Array.from({ length: Math.ceil(period * 2) }, (_, i) => ({ offset: i / 2, score: fit(i / 2) })).reduce(
      (a, b) => (b.score > a.score ? b : a),
    )

    let measured = ((peak.offset / RATE + LATENCY) * best.bpm) / 60
    measured -= Math.floor(measured)
    let error = measured - this.phase
    error -= Math.round(error)

    if (!this.isLocked || Math.abs(best.bpm - this.bpm) > 6 || Math.abs(error) > 0.2) {
      // Don't jump to a new reading until it has been seen a few times in a row.
      this.disagreements += 1
      if (!this.isLocked || this.disagreements >= 4) {
        this.bpm = best.bpm
        this.phase = measured
        this.disagreements = 0
      }
    } else {
      this.disagreements = 0
      this.bpm += (best.bpm - this.bpm) * 0.4
      this.phase += error * 0.35
    }
    this.isLocked = peak.score > (sum(kicks) / count) * 1.7
  }
}

// ── Bands ───────────────────────────────────────────────────────────────
type Band = { readonly low: number; readonly top: number; peak: number; level: number }
const band = (low: number, top: number): Band => ({ low, top, peak: 0, level: 0 })

/** Normalises against a slowly decaying peak, then smooths: fast up, slow down. */
const gain = (b: Band, value: number, floor: number, dt: number): number => {
  b.peak = Math.max(value, b.peak * Math.exp(-dt / 12), floor)
  const normal = Math.min(1, value / b.peak)
  const target = normal * Math.sqrt(normal)
  b.level += (target - b.level) * Math.min(1, dt / (target > b.level ? 0.02 : 0.22))
  return normal
}

export class BeatAnalyzer {
  readonly tracker = new BeatTracker()
  private readonly bass = band(35, 140)
  private readonly mid = band(300, 2000)
  private readonly high = band(4000, 12000)
  private history: number[][] = []
  private bassAverage = 0
  private previousBass = 0
  private sinceBeat = 1

  process(samples: Float32Array, sampleRate: number, dt: number): Levels {
    const { bass, mid, high, tracker } = this
    const power = spectrum(samples)
    const binWidth = sampleRate / WINDOW
    const amplitude = (from: number, to: number): number => {
      const low = Math.max(1, Math.floor(from / binWidth))
      const top = Math.min(HALF - 1, Math.max(low, Math.floor(to / binWidth)))
      let total = 0
      for (let i = low; i <= top; i++) total += power[i]
      return Math.sqrt(total / (top - low + 1))
    }
    const raw = [bass, mid, high].map((b) => amplitude(b.low, b.top))
    const floor = Math.max(0.0005, 0.02 * Math.max(...raw, bass.peak, mid.peak, high.peak))
    const rawBass = gain(bass, raw[0], floor, dt)
    gain(mid, raw[1], floor, dt)
    gain(high, raw[2], floor, dt)

    // Onset strength: energy arriving in many bands at once, whatever the loudness.
    const loudest = Math.max(bass.peak, mid.peak, high.peak)
    const step = Math.pow(10_000 / 40, 1 / ONSET_BANDS)
    const bands = Array.from({ length: ONSET_BANDS }, (_, i) => {
      const low = 40 * Math.pow(step, i)
      const relative = amplitude(low, low * step) / loudest
      return i < KICK_BANDS ? 2 * relative : Math.log1p(30 * relative)
    })
    const before = this.history[0]
    const rises = before ? bands.map((v, i) => Math.max(0, v - before[i])) : bands.map(() => 0)
    const flux = sum(rises) / ONSET_BANDS
    const lowFlux = sum(rises.slice(0, KICK_BANDS)) / KICK_BANDS
    this.history = [...this.history, bands].slice(-2)
    const tracked = tracker.advance(0.7 * flux + 0.3 * lowFlux, 0.5 * flux + 0.5 * lowFlux, dt)

    // Until the tempo is known, flash when the bass jumps clear of its recent average.
    this.sinceBeat += dt
    const jump =
      this.sinceBeat > 0.22 && rawBass > 0.3 && rawBass > this.bassAverage * 1.35 && rawBass > this.previousBass * 1.03
    this.bassAverage += (rawBass - this.bassAverage) * Math.min(1, dt / 0.45)
    this.previousBass = rawBass
    const beat = tracker.isLocked ? tracked : jump
    if (beat) {
      this.sinceBeat = 0
      tracker.beats[tracker.beats.length - 1] = true
    }
    return { bass: bass.level, mid: mid.level, high: high.level, beat }
  }
}
