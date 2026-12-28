import { BeatAnalyzer, type Levels, WINDOW } from "./analyzer"

export type Song = { readonly start: number; readonly key: string; readonly title: string; readonly artist: string }

/** A three-minute mix made by Booth. `start` is when each song takes over, in seconds. */
export const SONGS: readonly Song[] = [
  { start: 0, key: "bb", title: "Isolation", artist: "Balu Brigada" },
  { start: 36, key: "tame", title: "Lost In Yesterday", artist: "Tame Impala" },
  { start: 51.7, key: "trip", title: "Trip", artist: "John Summit & Tombz" },
  { start: 90.1, key: "lady", title: "Lady (Hear Me Tonight)", artist: "Modjo" },
  { start: 105.1, key: "heybaby", title: "Hey Baby", artist: "Pitbull ft. T-Pain" },
  { start: 134.7, key: "memories", title: "Memories", artist: "David Guetta ft. Kid Cudi" },
  { start: 149.3, key: "fym", title: "Free Your Mind", artist: "Prospa & Cloonee" },
  { start: 162, key: "tty", title: "Talk To You", artist: "ANOTR ft. 54 Ultra" },
]

type Graph = { readonly context: AudioContext; readonly analyser: AnalyserNode }

export class Player {
  readonly analyzer = new BeatAnalyzer()
  private readonly audio = new Audio()
  private readonly samples = new Float32Array(WINDOW)
  private graph: Graph | undefined
  private queue: { readonly at: number; readonly levels: Levels }[] = []

  constructor(onChange: () => void) {
    this.audio.preload = "none"
    this.audio.loop = true
    this.audio.src = "/mix/mix.mp3"
    for (const event of ["play", "playing", "pause", "waiting", "seeked", "error"]) this.audio.addEventListener(event, onChange)
  }

  get playing(): boolean {
    return !this.audio.paused
  }
  get failed(): boolean {
    return this.audio.error !== null
  }
  get songIndex(): number {
    return SONGS.findLastIndex((song) => song.start <= this.audio.currentTime + 0.05)
  }

  toggle(): void {
    if (this.playing) this.audio.pause()
    else this.play()
  }

  playSong(index: number): void {
    const seek = (): void => {
      this.audio.currentTime = SONGS[index].start
    }
    if (this.audio.readyState >= 1) seek()
    else this.audio.addEventListener("loadedmetadata", seek, { once: true })
    this.play()
  }

  /** What is coming out of the speakers now, or undefined when nothing is. */
  levels(now: number, dt: number): Levels | undefined {
    if (!this.graph || !this.playing || this.audio.readyState < 3) {
      this.queue = []
      return undefined
    }
    const { analyser, context } = this.graph
    analyser.getFloatTimeDomainData(this.samples)
    this.queue.push({ at: now, levels: this.analyzer.process(this.samples, context.sampleRate, dt) })
    // Bluetooth speakers play late, so hold the light back to match, like the app's Delay slider.
    const due = now - (context.outputLatency || 0)
    const ready = this.queue.filter((entry) => entry.at <= due)
    this.queue = this.queue.slice(ready.length)
    const last = ready.at(-1)
    return last ? { ...last.levels, beat: ready.some((entry) => entry.levels.beat) } : { bass: 0, mid: 0, high: 0, beat: false }
  }

  private play(): void {
    // Browsers only allow sound to start from a click, so the graph is made here.
    this.graph ??= this.connect()
    void this.graph.context.resume()
    // A refusal shows up as an "error" or "pause" event, which redraws the controls.
    this.audio.play().catch((reason: unknown) => console.warn("Afterglow: the mix didn't start", reason))
  }

  private connect(): Graph {
    const context = new AudioContext()
    const analyser = new AnalyserNode(context, { fftSize: WINDOW, smoothingTimeConstant: 0 })
    context.createMediaElementSource(this.audio).connect(analyser).connect(context.destination)
    return { context, analyser }
  }
}
