// The app's palettes, and a port of AlbumColors.swift.

export type Rgb = readonly [number, number, number]
/** Deep tail, mid tone, pale hot spot, head. */
export type Light = readonly [Rgb, Rgb, Rgb, Rgb]

const rgb = (hex: number): Rgb => [(hex >> 16) / 255, ((hex >> 8) & 255) / 255, (hex & 255) / 255]
const light = (a: number, b: number, c: number, d: number): Light => [rgb(a), rgb(b), rgb(c), rgb(d)]

export const PALETTES = {
  Ember: light(0xff2410, 0xff7448, 0xffede4, 0xff4a2e),
  Ice: light(0x1e6bff, 0x4fd8ff, 0xd5f3ff, 0x3c3cff),
  Neon: light(0xff1f9c, 0x8a2bff, 0x19d3ff, 0xff5ac8),
  Aurora: light(0x18e08a, 0x2ac7d9, 0x7a5cff, 0xa8ff9e),
  Rainbow: light(0xff3b30, 0xffc02e, 0x2bd9a0, 0x5b5bff),
  Moonlight: light(0xffffff, 0xcbd6e8, 0xfff1e0, 0xa9b8d4),
} as const

export type PaletteName = keyof typeof PALETTES

export const mix = (a: Rgb, b: Rgb, t: number): Rgb => [
  a[0] + (b[0] - a[0]) * t,
  a[1] + (b[1] - a[1]) * t,
  a[2] + (b[2] - a[2]) * t,
]
export const css = (c: Rgb): string => `rgb(${c.map((v) => Math.round(v * 255)).join(" ")})`

const WHITE: Rgb = [1, 1, 1]
const BUCKETS = 24

const hue = (c: Rgb): number => {
  const value = Math.max(...c)
  const chroma = value - Math.min(...c)
  if (chroma <= 0) return 0
  const [r, g, b] = c
  const sector = value === r ? (g - b) / chroma : value === g ? 2 + (b - r) / chroma : 4 + (r - g) / chroma
  return (sector < 0 ? sector + 6 : sector) / 6
}

/** Full brightness and at least 75% saturation: dull ink colours make a muddy light. */
const asLight = (c: Rgb): Rgb => {
  const top = Math.max(...c, 0.001)
  const bright: Rgb = [c[0] / top, c[1] / top, c[2] / top]
  const low = Math.min(...bright)
  return low > 0.25 ? mix(WHITE, bright, 0.75 / (1 - low)) : bright
}

/** Undefined for art with no real colour in it. */
const albumColors = (rgba: Uint8ClampedArray): Light | undefined => {
  const weights = new Array<number>(BUCKETS).fill(0)
  const sums = weights.map(() => [0, 0, 0])
  for (let i = 0; i < rgba.length; i += 4) {
    const color: Rgb = [rgba[i] / 255, rgba[i + 1] / 255, rgba[i + 2] / 255]
    const value = Math.max(...color)
    const chroma = value - Math.min(...color)
    if (value <= 0.12 || chroma / value <= 0.18) continue
    const bucket = Math.min(BUCKETS - 1, Math.floor(hue(color) * BUCKETS))
    const weight = chroma * chroma
    weights[bucket] += weight
    color.forEach((v, k) => (sums[bucket][k] += v * weight))
  }
  if (weights.reduce((a, b) => a + b, 0) / (rgba.length / 4) <= 0.0015) return undefined

  // Strongest hues first, each at least 45 degrees from the ones already taken.
  const strongest = Math.max(...weights)
  const picks = weights
    .map((_, i) => i)
    .sort((a, b) => weights[b] - weights[a])
    .reduce<number[]>((taken, bucket) => {
      const distinct = taken.every((p) => Math.min(Math.abs(p - bucket), BUCKETS - Math.abs(p - bucket)) >= 3)
      return taken.length < 3 && weights[bucket] > strongest * 0.06 && distinct ? [...taken, bucket] : taken
    }, [])
  const [main, second, third] = picks.map((i) =>
    asLight([sums[i][0] / weights[i], sums[i][1] / weights[i], sums[i][2] / weights[i]]),
  )
  return [main, second ?? mix(main, WHITE, 0.3), mix(main, WHITE, 0.78), third ?? main]
}

export const colorsOf = (image: HTMLImageElement): Light => {
  const side = 48
  const canvas = new OffscreenCanvas(side, side)
  const ctx = canvas.getContext("2d", { willReadFrequently: true })
  if (!ctx) return PALETTES.Moonlight
  ctx.drawImage(image, 0, 0, side, side)
  // The app falls back to Moonlight for black and white covers too.
  return albumColors(ctx.getImageData(0, 0, side, side).data) ?? PALETTES.Moonlight
}
