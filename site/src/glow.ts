// A port of Glow.swift and the Metal shader in GlowRenderer.swift.
import type { Levels } from "./analyzer"
import { type Light, mix, PALETTES } from "./colors"
import { createProgram, type Program } from "./gl"

export type Uniforms = {
  colors: Light
  tail: number
  length: number
  bass: number
  high: number
  hit: number
  visibility: number
  /** Bass smoothed over a second, for scenery that should breathe and not pulse. */
  swell: number
}

export class GlowState {
  readonly now: Uniforms = {
    colors: PALETTES.Ember,
    tail: 0.86,
    length: 0.52,
    bass: 0.3,
    high: 0,
    hit: 0,
    visibility: 0,
    swell: 0.3,
  }

  advance(level: Levels, lit: boolean, goal: Light, still: boolean, dt: number): void {
    const u = this.now
    u.visibility += ((lit ? 1 : 0) - u.visibility) * Math.min(1, dt / (lit ? 0.35 : 0.9))
    const blend = Math.min(1, dt / 0.4)
    u.colors = [0, 1, 2, 3].map((i) => mix(u.colors[i], goal[i], blend)) as unknown as Light
    if (still) return
    u.hit = level.beat ? 1 : u.hit * Math.exp(-dt * 7)
    u.bass = level.bass
    u.high = level.high
    u.swell += (level.bass - u.swell) * Math.min(1, dt / 1.2)
    const length = 0.4 + 0.38 * level.bass + 0.12 * level.mid
    u.length += (length - u.length) * Math.min(1, dt / (length > u.length ? 0.06 : 0.35))
    u.tail = (u.tail + dt * (0.05 + 0.14 * level.mid + 0.55 * u.hit)) % 1
  }
}

export const GLOW_GLSL = `
uniform vec3 colors[4];
uniform float tail, len, bass, high, hit, visibility;

float roundedBox(vec2 p, vec2 halfSize, float radius) {
  vec2 q = abs(p) - halfSize + radius;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

// How far along the border the nearest edge point is, clockwise from the top left.
float along(vec2 p, vec2 s) {
  float top = p.y, right = s.x - p.x, bottom = s.y - p.y, left = p.x;
  float m = min(min(top, bottom), min(left, right));
  if (m == top) return p.x;
  if (m == right) return s.x + p.y;
  if (m == bottom) return s.x + s.y + (s.x - p.x);
  return 2.0 * s.x + s.y + (s.y - p.y);
}

// The light at p on a screen of size s: colour in rgb, strength in a.
vec4 glow(vec2 p, vec2 s, vec2 notch, float scale) {
  vec2 centre = s * 0.5;
  float d = -roundedBox(p - centre, centre, p.y < centre.y ? 11.0 : 0.0);
  d = min(d, roundedBox(vec2(p.x - centre.x, p.y), notch * vec2(0.5, 1.0), 9.0));
  float width = (5.0 + 7.0 * bass + 5.0 * hit) * scale;
  if (d < -1.0 || d > width * 14.0) return vec4(0.0);
  d = max(d, 0.0);

  // x runs 0...1 from the tail of the arc to its head; past 1 the border is dark.
  float turn = along(p, s) / (2.0 * (s.x + s.y));
  float x = fract(turn - tail) / len;
  float arc = smoothstep(0.0, 0.30, x) * (1.0 - smoothstep(0.86, 1.0, x));
  arc *= 1.0 + 0.35 * high * sin(turn * 170.0 + tail * 60.0);

  vec3 color = mix(colors[0], colors[1], smoothstep(0.05, 0.45, x));
  color = mix(color, colors[2], smoothstep(0.35, 0.72, x));
  color = mix(color, colors[3], smoothstep(0.78, 0.98, x));

  float band = 1.0 - smoothstep(width * 0.35, width, d);
  float halo = 0.42 * exp(-d / (width * 1.1)) + 0.13 * exp(-d / (width * 3.2));
  halo *= 1.0 - smoothstep(width * 9.0, width * 14.0, d);
  float light = arc * (0.62 + 0.30 * bass + 0.35 * hit);
  return vec4(color, clamp((band * 0.85 + halo) * light, 0.0, 1.0));
}
`

export const setGlow = (program: Program, u: Uniforms, visibility: number): void => {
  const { gl, at } = program
  gl.uniform3fv(at("colors"), u.colors.flat())
  gl.uniform1f(at("tail"), u.tail)
  gl.uniform1f(at("len"), u.length)
  gl.uniform1f(at("bass"), u.bass)
  gl.uniform1f(at("high"), u.high)
  gl.uniform1f(at("hit"), u.hit)
  gl.uniform1f(at("visibility"), visibility)
}

/** The light around the edge of the browser window. */
export const windowGlow = (canvas: HTMLCanvasElement, notch: HTMLElement): ((u: Uniforms) => void) | undefined => {
  const program = createProgram(
    canvas,
    `${GLOW_GLSL}
    uniform vec2 size, notch;
    uniform float dpr;
    out vec4 color;
    void main() {
      vec2 p = vec2(gl_FragCoord.x, size.y * dpr - gl_FragCoord.y) / dpr;
      vec4 g = glow(p, size, notch, max(1.0, size.y / 1117.0));
      float noise = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
      float alpha = g.a * visibility;
      alpha = clamp(alpha + noise / 255.0 * step(0.004, alpha), 0.0, 1.0);
      color = vec4(g.rgb * alpha, alpha);
    }`,
  )
  if (!program) return undefined
  const { gl, at } = program
  let dark = false
  return (u) => {
    if (u.visibility < 0.004 && dark) return
    dark = u.visibility < 0.004
    const { width, height, dpr } = program.fit()
    gl.uniform2f(at("size"), width, height)
    gl.uniform2f(at("notch"), notch.offsetWidth, notch.offsetHeight)
    gl.uniform1f(at("dpr"), dpr)
    setGlow(program, u, dark ? 0 : u.visibility)
    gl.drawArrays(gl.TRIANGLES, 0, 3)
  }
}
