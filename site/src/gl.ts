export type Program = {
  readonly gl: WebGL2RenderingContext
  readonly at: (name: string) => WebGLUniformLocation | null
  /** Matches the drawing buffer to the element and returns its size in CSS pixels. */
  readonly fit: () => { readonly width: number; readonly height: number; readonly dpr: number }
}

const VERTEX = `#version 300 es
void main() { gl_Position = vec4(vec2((gl_VertexID << 1) & 2, gl_VertexID & 2) * 2.0 - 1.0, 0.0, 1.0); }`

/** One full-canvas fragment shader. Undefined when the browser has no WebGL 2: the page still reads. */
export const createProgram = (canvas: HTMLCanvasElement, fragment: string): Program | undefined => {
  const gl = canvas.getContext("webgl2", { antialias: false })
  if (!gl) return undefined
  const program = gl.createProgram()
  const sources = [
    [gl.VERTEX_SHADER, VERTEX],
    [gl.FRAGMENT_SHADER, `#version 300 es\nprecision highp float;\n${fragment}`],
  ] as const
  for (const [type, source] of sources) {
    const shader = gl.createShader(type)
    if (!shader) return undefined
    gl.shaderSource(shader, source)
    gl.compileShader(shader)
    gl.attachShader(program, shader)
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) console.error(gl.getShaderInfoLog(shader))
  }
  gl.linkProgram(program)
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
    console.error(gl.getProgramInfoLog(program))
    return undefined
  }
  gl.useProgram(program)
  const locations = new Map<string, WebGLUniformLocation | null>()
  return {
    gl,
    at: (name) => {
      if (!locations.has(name)) locations.set(name, gl.getUniformLocation(program, name))
      return locations.get(name) ?? null
    },
    fit: () => {
      const dpr = Math.min(2, devicePixelRatio || 1)
      const { clientWidth: width, clientHeight: height } = canvas
      const [w, h] = [Math.round(width * dpr), Math.round(height * dpr)]
      if (canvas.width !== w || canvas.height !== h) {
        canvas.width = w
        canvas.height = h
        gl.viewport(0, 0, w, h)
      }
      return { width, height, dpr }
    },
  }
}
