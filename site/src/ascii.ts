// Scenes drawn as characters. A scene says how bright and what colour each cell is; the brightness
// picks the character.
import { createProgram, type Program } from "./gl"
import { GLOW_GLSL, setGlow, type Uniforms } from "./glow"

const GLYPHS = " .·:-~=+*oxX%#@"

const COMMON = `
${GLOW_GLSL}
uniform vec2 size, cell;
uniform float time, swell, dpr;
uniform sampler2D glyphs;
out vec4 result;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
  return 0.5 * noise(p) + 0.27 * noise(p * 2.1 + 7.0) + 0.15 * noise(p * 4.3 + 19.0) + 0.08 * noise(p * 8.7 + 3.0);
}

// The sky just after sunset, over water. uv is 0...1 from the top left; colour in rgb, brightness in a.
vec4 dusk(vec2 uv, float aspect, float horizon, float sun) {
  float across = (uv.x - sun) * aspect;
  float ridge = horizon - 0.012 - 0.17 * fbm(vec2(uv.x * aspect * 1.7 + 4.0, 1.0)) * smoothstep(0.12, 0.95, abs(across));
  bool water = uv.y > horizon;
  float up = water ? (uv.y - horizon) * 1.15 : horizon - uv.y;
  vec2 q = vec2(across, up);
  float ripple = 0.0;
  if (water) {
    float depth = (uv.y - horizon) / (1.0 - horizon);
    float row = 1.0 / (depth + 0.06);
    ripple = noise(vec2(uv.x * aspect * row * 0.9 + time * 0.12, row * 2.6 - time * 0.5));
    q.x += (ripple - 0.5) * (0.25 + 0.5 * swell) * (0.4 + depth);
  }
  // Rings of light around where the sun went down, broken up by slow cloud.
  float cloud = fbm(vec2(q.x * 1.3 - time * 0.018, up * 6.5 + time * 0.006));
  float r = length(q * vec2(0.62, 1.55)) + (cloud - 0.5) * 0.34;
  float reach = 0.92 + 0.22 * swell;
  float shine = exp(-r * r * 5.2 / (reach * reach));
  vec3 tint = mix(colors[2], colors[1], smoothstep(0.02, 0.26, r));
  tint = mix(tint, colors[0], smoothstep(0.22, 0.52, r));
  tint = mix(tint, vec3(0.36, 0.30, 0.52), smoothstep(0.5, 0.95, r));
  float level = shine * (0.62 + 0.5 * cloud);
  if (water) {
    level *= 0.35 + 0.95 * smoothstep(0.36, 0.74, ripple);
  } else {
    float star = step(0.988, hash(floor(uv * size / cell))) * smoothstep(0.35, 0.8, r);
    level = max(level + 0.05 * cloud, star * (0.22 + 0.16 * sin(time * 0.7 + 60.0 * hash(floor(uv * size / cell) + 3.0))));
    if (uv.y > ridge) { level = 0.09 + 0.10 * shine; tint = mix(tint, vec3(0.34, 0.28, 0.46), 0.8); }
  }
  return vec4(tint, level);
}
`

const MAIN = `
void main() {
  vec2 px = vec2(gl_FragCoord.x, size.y * dpr - gl_FragCoord.y);
  vec2 cellPx = cell * dpr;
  vec2 index = floor(px / cellPx);
  vec4 s = scene((index + 0.5) * cell);
  float count = ${GLYPHS.length}.0;
  float level = clamp(s.a, 0.0, 0.999);
  // A little unevenness, so slow gradients don't turn into stripes.
  float glyph = floor(clamp(level * count + DITHER * (hash(index) - 0.5), 0.0, count - 1.0));
  vec2 inside = (floor(px - index * cellPx) + 0.5) / cellPx;
  float ink = texture(glyphs, vec2((glyph + inside.x) / count, inside.y)).a;
  result = vec4(GROUND + s.rgb * (ink * (0.34 + 0.8 * level) + level * level * 0.07), 1.0);
}`

const HERO = `
#define GROUND vec3(0.051, 0.043, 0.071)
#define DITHER 1.5
vec4 scene(vec2 p) {
  vec2 uv = p / size;
  float wide = smoothstep(600.0, 1000.0, size.x);
  return dusk(uv, size.x / size.y, mix(0.36, 0.52, wide), mix(0.5, 0.66, wide));
}`

const LAPTOP = `
#define GROUND vec3(0.051, 0.043, 0.071)
#define DITHER 0.0
const vec2 SCREEN = vec2(760.0, 474.0);

// A window full of writing: x, y, width, height.
vec4 page(vec2 q, vec4 box, float seed, vec4 behind) {
  vec2 w = q - box.xy;
  if (w.x < 0.0 || w.y < 0.0 || w.x > box.z || w.y > box.w) return behind;
  vec2 unit = cell * 1000.0 / size.x;
  vec2 c = floor(w / unit);
  vec2 last = floor(box.zw / unit);
  vec3 paper = vec3(0.70, 0.66, 0.74);
  if (c.y < 1.0) return vec4(paper, c.x >= 1.0 && c.x < 6.0 && mod(c.x, 2.0) < 1.0 ? 0.62 : 0.24);
  if (c.x < 1.0 || c.x >= last.x || c.y >= last.y) return vec4(paper, 0.12);
  float line = c.y - 1.0;
  if (mod(line, 2.0) < 1.0) return vec4(paper, 0.0);
  float indent = 2.0 + 2.0 * floor(3.0 * hash(vec2(line, seed)));
  float end = last.x * (0.45 + 0.45 * hash(vec2(line, seed + 9.0)));
  float letter = hash(vec2(c.x, line + seed));
  bool ink = c.x >= indent && c.x < end && letter > 0.17;
  return vec4(mix(paper, colors[1], step(0.8, hash(vec2(floor(c.x / 7.0), line + seed)))), ink ? 0.32 + 0.3 * letter : 0.0);
}

vec4 scene(vec2 at) {
  vec2 p = at * 1000.0 / size.x;
  vec2 q = p - vec2(120.0, 26.0);
  vec2 centre = SCREEN * 0.5;
  float lid = roundedBox(q - centre, centre + 16.0, 20.0);
  float inner = roundedBox(q - centre, centre, 4.0);
  vec3 metal = vec3(0.42, 0.38, 0.48);

  if (inner <= 0.0) {
    vec2 notch = vec2(112.0, 24.0);
    if (roundedBox(vec2(q.x - centre.x, q.y), notch * vec2(0.5, 1.0), 6.0) < 0.0) return vec4(0.0);
    vec4 c = dusk(q / SCREEN, SCREEN.x / SCREEN.y, 0.6, 0.55);
    c.a *= 0.62;
    c = page(q, vec4(76.0, 84.0, 330.0, 270.0), 3.0, c);
    c = page(q, vec4(352.0, 172.0, 336.0, 220.0), 21.0, c);
    vec4 g = glow(q, SCREEN, notch, 2.6);
    float lit = g.a * visibility * 1.3;
    return vec4(mix(c.rgb, g.rgb, smoothstep(0.04, 0.4, lit)), max(c.a * (1.0 - lit), lit));
  }
  if (lid <= 0.0) return vec4(metal * 1.3, 0.30);

  // The base, seen edge on.
  float half_ = 460.0;
  vec2 b = vec2(abs(p.x - 500.0), p.y - 522.0);
  if (b.y > 0.0 && b.y < 26.0 && b.x < half_ - b.y * 0.5) return vec4(metal, b.x < 62.0 && b.y < 11.0 ? 0.12 : b.y < 12.0 ? 0.55 : 0.34);

  // What the light does to the room: the nearest point of the screen's edge, dimmed by distance.
  vec2 nearest = clamp(q, vec2(2.0), SCREEN - 2.0);
  if (p.y > 535.0) nearest = vec2(clamp(q.x, 2.0, SCREEN.x - 2.0), SCREEN.y - 2.0);
  vec4 spill = glow(nearest, SCREEN, vec2(0.0), 2.6);
  float away = p.y > 535.0 ? (p.y - 535.0) * 1.5 : lid;
  float grain = p.y > 535.0 ? 0.35 + 1.0 * noise(vec2(p.x * 0.02, p.y * 0.16 - time * 0.15)) : 0.8 + 0.4 * noise(p * 0.03);
  return vec4(spill.rgb, spill.a * visibility * 0.7 * exp(-away / 85.0) * grain);
}`

const COVER = `
#define GROUND vec3(0.051, 0.043, 0.071)
#define DITHER 0.0
uniform sampler2D coverA, coverB;
uniform float turned;
vec4 scene(vec2 p) {
  vec2 uv = p / size;
  // Cells turn over one by one, left to right.
  float when = 0.65 * uv.x + 0.35 * hash(floor(p / cell));
  vec3 c = when < turned ? texture(coverB, uv).rgb : texture(coverA, uv).rgb;
  float value = max(max(c.r, c.g), c.b);
  float glint = exp(-pow((uv.x + uv.y * 0.6 - fract(time * 0.05) * 2.4 + 0.4) * 5.0, 2.0));
  return vec4(c / max(value, 0.05), value * (0.80 + 0.16 * swell) + 0.10 * glint * value);
}`

type Scene = { readonly program: Program; readonly draw: (u: Uniforms, time: number) => void }

const createScene = (canvas: HTMLCanvasElement, source: string, visibility: number): Scene | undefined => {
  const program = createProgram(canvas, COMMON + source + MAIN)
  if (!program) return undefined
  const { gl, at } = program
  const atlas = gl.createTexture()
  let drawn = ""

  const drawGlyphs = (width: number, height: number): void => {
    const sheet = new OffscreenCanvas(width * GLYPHS.length, height)
    const ctx = sheet.getContext("2d")
    if (!ctx) return
    ctx.font = `${Math.round(height * 0.86)}px Menlo, "Geist Mono", ui-monospace, monospace`
    ctx.textAlign = "center"
    ctx.textBaseline = "middle"
    ctx.fillStyle = "#fff"
    ;[...GLYPHS].forEach((g, i) => ctx.fillText(g, (i + 0.5) * width, height * 0.54))
    gl.activeTexture(gl.TEXTURE0)
    gl.bindTexture(gl.TEXTURE_2D, atlas)
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, sheet)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
  }

  return {
    program,
    draw: (u, time) => {
      const { width, height, dpr } = program.fit()
      if (width === 0) return
      // Whole device pixels, so every character is as sharp as text.
      const small = width < 700
      const w = Math.round((small ? 5 : 7) * dpr)
      const h = Math.round((small ? 9 : 12) * dpr)
      if (drawn !== `${w}x${h}`) {
        drawGlyphs(w, h)
        drawn = `${w}x${h}`
      }
      gl.uniform1i(at("glyphs"), 0)
      gl.uniform2f(at("size"), width, height)
      gl.uniform2f(at("cell"), w / dpr, h / dpr)
      gl.uniform1f(at("dpr"), dpr)
      gl.uniform1f(at("time"), time)
      gl.uniform1f(at("swell"), u.swell)
      setGlow(program, u, visibility)
      gl.drawArrays(gl.TRIANGLES, 0, 3)
    },
  }
}

export const heroScene = (canvas: HTMLCanvasElement): Scene | undefined => createScene(canvas, HERO, 0)
export const laptopScene = (canvas: HTMLCanvasElement): Scene | undefined => createScene(canvas, LAPTOP, 1)

/** An album cover in characters. `show` turns it over to another cover. */
export const coverScene = (
  canvas: HTMLCanvasElement,
): (Scene & { readonly show: (image: HTMLImageElement, now: number) => void }) | undefined => {
  const scene = createScene(canvas, COVER, 0)
  if (!scene) return undefined
  const { gl, at } = scene.program
  const [a, b] = [gl.createTexture(), gl.createTexture()]
  let shown: { readonly image: HTMLImageElement; readonly at: number } | undefined

  const upload = (unit: number, texture: WebGLTexture, image: HTMLImageElement): void => {
    gl.activeTexture(gl.TEXTURE0 + unit)
    gl.bindTexture(gl.TEXTURE_2D, texture)
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, image)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
  }
  return {
    program: scene.program,
    show: (image, now) => {
      upload(1, a, shown?.image ?? image)
      upload(2, b, image)
      shown = { image, at: now }
    },
    draw: (u, time) => {
      if (!shown) return
      gl.uniform1i(at("coverA"), 1)
      gl.uniform1i(at("coverB"), 2)
      gl.uniform1f(at("turned"), Math.min(1.01, (performance.now() / 1000 - shown.at) / 1.6))
      scene.draw(u, time)
    },
  }
}
