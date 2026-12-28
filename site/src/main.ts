import type { Levels } from "./analyzer"
import { coverScene, heroScene, laptopScene } from "./ascii"
import { colorsOf, css, type Light, mix, type PaletteName, PALETTES } from "./colors"
import { GlowState, windowGlow } from "./glow"
import { Player, SONGS } from "./player"
import { createScope, heard, madeUp } from "./scope"

const find = <T extends Element>(selector: string, type: new () => T): T => {
  const element = document.querySelector(selector)
  if (!(element instanceof type)) throw new Error(`missing ${selector}`)
  return element
}
const canvas = (id: string): HTMLCanvasElement => find(`#${id}`, HTMLCanvasElement)

const PLAY = "M1.5 0.5 9.5 5 1.5 9.5z"
const PAUSE = "M1.5 0.5h2.4v9H1.5zM6.1 0.5h2.4v9H6.1z"
/** With nothing playing, the light drifts around the drawings without a beat. */
const DRIFT: Levels = { bass: 0.3, mid: 0.12, high: 0, beat: false }

const covers = SONGS.map((song) => {
  const image = new Image()
  image.src = `/mix/${song.key}.jpg`
  return image
})
const lights = new Map<number, Light>()
const still = matchMedia("(prefers-reduced-motion: reduce)")
const state: { palette: PaletteName | undefined; started: boolean; song: number } = {
  palette: undefined,
  started: false,
  song: -1,
}

const glow = new GlowState()
const player = new Player(() => refresh())
const notchTitle = find("#notch-title", HTMLElement)
const notchCover = find("#notch-cover", HTMLImageElement)
const swatches = [...document.querySelectorAll<HTMLElement>("#swatches i")]
const cover = coverScene(canvas("cover"))

const goal = (): Light =>
  state.palette ? PALETTES[state.palette] : ((state.started ? lights.get(state.song) : undefined) ?? PALETTES.Ember)

// ── Controls ────────────────────────────────────────────────────────────
const songRows = SONGS.map((song, i) => {
  const row = document.createElement("li")
  const button = document.createElement("button")
  button.type = "button"
  button.className =
    "grid w-full grid-cols-[3rem_minmax(0,1fr)] items-baseline gap-x-2 py-2.5 text-left text-soft transition-[color] hover:text-ink aria-[current=true]:text-ink sm:grid-cols-[3rem_minmax(0,1fr)_auto]"
  const time = document.createElement("span")
  time.className = "text-faint tabular-nums in-aria-[current=true]:text-accent"
  time.textContent = `${Math.floor(song.start / 60)}:${String(Math.floor(song.start % 60)).padStart(2, "0")}`
  const title = document.createElement("span")
  title.className = "truncate"
  title.textContent = song.title
  const artist = document.createElement("span")
  artist.className = "hidden text-faint sm:block"
  artist.textContent = song.artist
  button.append(time, title, artist)
  button.addEventListener("click", () => {
    state.palette = undefined
    player.playSong(i)
  })
  row.append(button)
  return { row, button }
})
find("#songs", HTMLElement).append(...songRows.map(({ row }) => row))

const paletteButtons = [undefined, ...(Object.keys(PALETTES) as PaletteName[])].map((name) => {
  const button = document.createElement("button")
  button.type = "button"
  button.className = "py-1 text-soft underline-offset-[0.4em] transition-[color] hover:text-ink aria-pressed:text-accent aria-pressed:underline"
  button.textContent = name ?? "Album cover"
  button.addEventListener("click", () => {
    state.palette = name
    refresh()
  })
  return { name, button }
})
find("#palettes", HTMLElement).append(...paletteButtons.map(({ button }) => button))

for (const button of document.querySelectorAll("[data-play]")) button.addEventListener("click", () => player.toggle())

const copy = find("#copy", HTMLButtonElement)
copy.addEventListener("click", () => {
  const say = (text: string): void => {
    copy.textContent = text
    setTimeout(() => (copy.textContent = "Copy commands"), 2000)
  }
  navigator.clipboard.writeText(find("#commands", HTMLElement).textContent ?? "").then(
    () => say("Copied"),
    () => say("Couldn't copy"),
  )
})

/** Brings everything outside the canvases in line with the player and the chosen light. */
function refresh(): void {
  const { playing } = player
  state.started ||= playing
  const song = Math.max(0, player.songIndex)
  if (song !== state.song) {
    state.song = song
    const image = covers[song]
    void image.decode().then(
      () => {
        lights.set(song, colorsOf(image))
        if (state.song !== song) return
        cover?.show(image, performance.now() / 1000)
        refresh()
      },
      () => console.error(`Afterglow: couldn't load ${image.src}`),
    )
  }

  for (const icon of document.querySelectorAll("[data-icon]")) icon.setAttribute("d", playing ? PAUSE : PLAY)
  for (const label of document.querySelectorAll("[data-play-label]")) label.textContent = playing ? "Pause the mix" : "Play the mix"
  notchTitle.textContent = playing ? SONGS[song].title : "Play the mix"
  find("#notch", HTMLElement).setAttribute("aria-label", playing ? `Pause ${SONGS[song].title}` : "Play the mix")
  const source = state.started ? covers[song].src : "/icon.png"
  if (notchCover.getAttribute("src") !== source) notchCover.src = source
  find("#trouble", HTMLElement).textContent = player.failed ? "The mix didn't load. Reload the page to try again." : ""
  songRows.forEach(({ button }, i) => button.setAttribute("aria-current", String(state.started && i === song)))
  paletteButtons.forEach(({ name, button }) => button.setAttribute("aria-pressed", String(name === state.palette)))

  const light = goal()
  document.documentElement.style.setProperty("--accent", css(mix(light[1], [0.94, 0.9, 0.87], 0.35)))
  const shown = lights.get(song) ?? light
  swatches.forEach((swatch, i) => (swatch.style.background = css(shown[i])))
}

// ── Drawing ─────────────────────────────────────────────────────────────
const drawEdge = windowGlow(canvas("glow"), find("#notch", HTMLElement))
const drawScope = createScope(canvas("scope"))
const hero = heroScene(canvas("hero"))
const laptop = laptopScene(canvas("laptop"))

const visible = new Set<Element>()
const watcher = new IntersectionObserver((entries) => {
  for (const { target, isIntersecting } of entries) {
    if (isIntersecting) visible.add(target)
    else visible.delete(target)
  }
})
const pieces = [
  { id: "hero", draw: (time: number) => hero?.draw(glow.now, time) },
  { id: "laptop", draw: (time: number) => laptop?.draw(glow.now, time) },
  { id: "cover", draw: (time: number) => cover?.draw(glow.now, time) },
].map((piece) => ({ ...piece, element: canvas(piece.id) }))
const scopeElement = canvas("scope")
for (const element of [...pieces.map((p) => p.element), scopeElement]) watcher.observe(element)

let previous = performance.now() / 1000
let sinceArt = 1
let art = 40
const frame = (): void => {
  requestAnimationFrame(frame)
  const now = performance.now() / 1000
  const dt = Math.min(0.1, now - previous)
  previous = now
  const levels = player.levels(now, dt)
  if (levels && player.songIndex !== state.song) refresh()
  // Like the app, the edge goes dark when the music stops. Before that it hints at what's coming.
  glow.advance(levels ?? DRIFT, levels !== undefined || !state.started, goal(), still.matches, dt)
  drawEdge?.(glow.now)

  // The drawings are slow, so 30 frames a second is plenty.
  sinceArt += dt
  if (sinceArt < 1 / 31) return
  if (!still.matches) art += sinceArt
  sinceArt = 0
  for (const { element, draw } of pieces) if (visible.has(element)) draw(art)
  if (visible.has(scopeElement)) drawScope(levels ? heard(player.analyzer.tracker, levels) : madeUp(art), glow.now)
}
refresh()
requestAnimationFrame(frame)
