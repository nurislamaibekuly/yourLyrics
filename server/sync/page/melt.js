// One cover melting into the next, as in the app (assets/shaders/cover_melt.frag).
const VERTEX = `#version 300 es
out vec2 uv;
void main() {
  vec2 p = vec2(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0);
  uv = vec2(p.x, -p.y) * 0.5 + 0.5;
  gl_Position = vec4(p, 0.0, 1.0);
}`
const FRAGMENT = `#version 300 es
precision highp float;
in vec2 uv;
out vec4 fragColor;
uniform float progress, seed;
uniform vec2 fromCrop, toCrop;
uniform sampler2D from, to;
const int TAPS = 14;
float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
vec4 softly(sampler2D picture, vec2 at0, vec2 crop, float radius) {
  vec4 sum = vec4(0.0);
  for (int i = 0; i < TAPS; ++i) {
    float r = sqrt((float(i) + 0.5) / float(TAPS)) * radius;
    float a = float(i) * 2.39996323;
    vec2 at = clamp(at0 + vec2(cos(a), sin(a)) * r, 0.0, 1.0);
    sum += texture(picture, (at - 0.5) * crop + 0.5);
  }
  return sum / float(TAPS);
}
void main() {
  vec2 at = uv * vec2(3.2, 1.7) + vec2(seed, seed * 1.7);
  float n = noise(at) * 0.68 + noise(at * 2.3 + 7.0) * 0.32;
  float run = noise(vec2(uv.x * 4.5 + seed * 3.0, 1.5));
  const float soft = 0.42;
  float arrival = uv.y * 0.58 + n * 0.42;
  float mixed = smoothstep(arrival, arrival + soft, progress * (1.0 + soft));
  float gone = progress * progress;
  float left = (1.0 - progress) * (1.0 - progress);
  vec2 bend = (vec2(n, noise(at + 19.0)) - 0.5) * 0.10;
  vec2 fromUv = uv + bend * gone - vec2(0.0, gone * (0.10 + 0.24 * run));
  vec2 toUv = (uv - 0.5) * (1.0 - 0.07 * left) + 0.5 - bend * left - vec2(0.0, left * 0.08 * run);
  vec4 c = mix(softly(from, fromUv, fromCrop, 0.030 * gone), softly(to, toUv, toCrop, 0.030 * left), mixed);
  c.rgb += c.rgb * mixed * (1.0 - mixed) * 0.55;
  fragColor = vec4(min(c.rgb, vec3(1.0)), 1.0);
}`

let gl, at, textures

function prepare(canvas) {
  if (gl && !gl.isContextLost()) return true
  gl = canvas.getContext('webgl2', { alpha: false, antialias: false, depth: false })
  if (!gl || gl.isContextLost()) return false
  const program = gl.createProgram()
  for (const [type, source] of [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, FRAGMENT]]) {
    const shader = gl.createShader(type)
    gl.shaderSource(shader, source)
    gl.compileShader(shader)
    gl.attachShader(program, shader)
  }
  gl.linkProgram(program)
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) { gl = null; return false }
  gl.useProgram(program)
  at = name => gl.getUniformLocation(program, name)
  textures = [0, 1].map(unit => {
    gl.activeTexture(gl.TEXTURE0 + unit)
    gl.bindTexture(gl.TEXTURE_2D, gl.createTexture())
    for (const [name, value] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]])
      gl.texParameteri(gl.TEXTURE_2D, name, value)
    return unit
  })
  gl.uniform1i(at('from'), 0)
  gl.uniform1i(at('to'), 1)
  return true
}

// Draws the change on the canvas, which is only seen while it lasts.
export async function melt(canvas, from, to, covered, duration = 1150) {
  if (matchMedia('(prefers-reduced-motion: reduce)').matches || document.hidden || !prepare(canvas)) { covered(); return }
  const side = Math.min(1200, Math.round(canvas.clientWidth * devicePixelRatio)) || 1
  canvas.width = canvas.height = side
  gl.viewport(0, 0, side, side)
  for (const [unit, picture, crop] of [[0, from, 'fromCrop'], [1, to, 'toCrop']]) {
    gl.activeTexture(gl.TEXTURE0 + unit)
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, picture)
    const aspect = picture.naturalWidth / picture.naturalHeight
    gl.uniform2f(at(crop), Math.min(1, 1 / aspect), Math.min(1, aspect))
  }
  gl.uniform1f(at('seed'), Math.random() * 50)
  const draw = t => { gl.uniform1f(at('progress'), 0.5 - Math.cos(t * Math.PI) / 2); gl.drawArrays(gl.TRIANGLES, 0, 3) }
  draw(0)
  canvas.style.visibility = 'visible'
  covered()
  const began = performance.now()
  await new Promise(done => {
    const step = now => {
      const t = Math.min(1, Math.max(0, (now - began) / duration))
      draw(t)
      if (t < 1 && !document.hidden) requestAnimationFrame(step)
      else done()
    }
    requestAnimationFrame(step)
    setTimeout(done, duration + 400) // a page in the background gets no frames
  })
  canvas.style.visibility = 'hidden'
}
