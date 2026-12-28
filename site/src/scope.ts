// What the app hears, as a readout: onsets, the beats it predicted, three bands, and where the light is.
import type { BeatTracker, Levels } from "./analyzer"
import { css, type Light, mix } from "./colors"
import type { Uniforms } from "./glow"

const INK = "#efe6dd"
const SOFT = "#a89fac"
const DIM = "#443d50"
const BARS = "▁▂▃▄▅▆▇█"
const TRACE_ROWS = 9
const ROWS = 21

type Reading = {
  readonly onsets: readonly number[]
  readonly beats: readonly boolean[]
  readonly levels: Levels
  readonly tempo: string
}

export const heard = (tracker: BeatTracker, levels: Levels): Reading => ({
  onsets: tracker.onsets,
  beats: tracker.beats,
  levels,
  tempo: tracker.isLocked ? `${tracker.bpm.toFixed(1)} BPM` : "finding the beat",
})

/** The app's own made-up 120 BPM track, for when nothing is playing. */
export const madeUp = (time: number): Reading => {
  const tick = Math.floor(time * 60)
  const at = Array.from({ length: 480 }, (_, i) => tick - 479 + i)
  const phase = time % 0.5
  return {
    onsets: at.map((t) => {
      const beat = ((t % 30) + 30) % 30
      const half = (((t + 15) % 30) + 30) % 30
      return 0.5 * Math.exp(-beat / 3) + 0.2 * Math.exp(-half / 2) + 0.03 * Math.abs(Math.sin(t * 12.9898))
    }),
    beats: at.map((t) => t % 30 === 0),
    levels: { bass: Math.exp(-phase * 5), mid: 0.45 + 0.3 * Math.sin(time * 1.1), high: 0.3 + 0.3 * Math.sin(time * 3.7), beat: false },
    tempo: "120.0 BPM, made up",
  }
}

export const createScope = (canvas: HTMLCanvasElement): ((reading: Reading, u: Uniforms) => void) => {
  const ctx = canvas.getContext("2d")
  return (reading, u) => {
    if (!ctx) return
    const dpr = Math.min(2, devicePixelRatio || 1)
    const width = canvas.clientWidth
    const cols = width < 600 ? 52 : 104
    const cw = width / cols
    const ch = cw * 1.9
    const height = Math.round(ch * ROWS)
    if (canvas.style.height !== `${height}px`) canvas.style.height = `${height}px`
    const [w, h] = [Math.round(width * dpr), Math.round(height * dpr)]
    if (canvas.width !== w || canvas.height !== h) {
      canvas.width = w
      canvas.height = h
    }
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0)
    ctx.clearRect(0, 0, width, height)
    ctx.font = `${cw / 0.602}px Menlo, "Geist Mono", ui-monospace, monospace`
    ctx.textBaseline = "alphabetic"
    const put = (x: number, y: number, text: string, color: string): void => {
      ctx.fillStyle = color
      ;[...text].forEach((c, i) => c !== " " && ctx.fillText(c, (x + i) * cw, (y + 0.78) * ch))
    }
    const accent = css(mix(u.colors[1], [0.94, 0.9, 0.87], 0.2))

    put(0, 0, "sounds starting, last 8 seconds", SOFT)
    put(cols - reading.tempo.length, 0, reading.tempo, INK)

    // Newest on the right. Each column is the loudest onset in its slice of time.
    const perCol = 480 / cols
    const offset = 480 - reading.onsets.length
    const slice = <T>(list: readonly T[], x: number): readonly T[] =>
      list.slice(Math.max(0, Math.floor(x * perCol) - offset), Math.max(0, Math.floor((x + 1) * perCol) - offset))
    const top = Math.max(0.12, ...reading.onsets)
    for (let x = 0; x < cols; x++) {
      const value = Math.max(0, ...slice(reading.onsets, x)) / top
      const beat = slice(reading.beats, x).some(Boolean)
      const units = Math.round(value * TRACE_ROWS * 8)
      const color = beat ? accent : css(mix([0.27, 0.24, 0.32], [0.66, 0.62, 0.68], value))
      for (let r = 0; r * 8 < units; r++) put(x, 1 + TRACE_ROWS - r, BARS[Math.min(7, units - r * 8 - 1)], color)
      put(x, 2 + TRACE_ROWS, beat ? "▲" : "─", beat ? accent : DIM)
    }

    const meters = [["bass", reading.levels.bass], ["mid", reading.levels.mid], ["high", reading.levels.high]] as const
    const long = cols - 7
    meters.forEach(([name, value], i) => {
      const y = 13 + i
      const full = Math.round(Math.max(0, Math.min(1, value)) * long)
      put(0, y, name, SOFT)
      put(7, y, "=".repeat(full), INK)
      put(7 + full, y, "·".repeat(long - full), DIM)
    })

    // The border of the screen, unrolled: top, right, bottom, left.
    put(0, 18, "light", SOFT)
    const hues: Light = u.colors
    for (let x = 0; x < long; x++) {
      const along = (((x / long - u.tail) % 1) + 1) % 1 / u.length
      const lit = along < 1 ? Math.min(1, along / 0.3) * Math.min(1, (1 - along) / 0.14) : 0
      const color = along < 0.4 ? mix(hues[0], hues[1], along / 0.4) : along < 0.75 ? mix(hues[1], hues[2], (along - 0.4) / 0.35) : mix(hues[2], hues[3], (along - 0.75) / 0.25)
      put(7 + x, 18, lit > 0.05 ? " .:-=+*#%@"[Math.min(9, Math.ceil(lit * 9))] : "·", lit > 0.05 ? css(color) : DIM)
    }
    ;["top", "right", "bottom", "left"].forEach((side, i) => put(7 + Math.round((i * long) / 4), 19, side, SOFT))
  }
}
