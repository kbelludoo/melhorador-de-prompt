# math.nim - Operacoes matematicas de alto desempenho sem alocacao por quadro em Nim
import std/math
import types

const
  PI32* = float32(PI)
  TAU32* = float32(TAU)

proc clamp*(x, a, b: float64): float64 {.inline.} =
  if x < a: a elif x > b: b else: x

proc clamp32*(x, a, b: float32): float32 {.inline.} =
  if x < a: a elif x > b: b else: x

proc lerp*(a, b, t: float64): float64 {.inline.} =
  a + (b - a) * t

proc lerp32*(a, b, t: float32): float32 {.inline.} =
  a + (b - a) * t

proc sat*(x: float64): float64 {.inline.} =
  if x < 0.0: 0.0 elif x > 1.0: 1.0 else: x

proc sat32*(x: float32): float32 {.inline.} =
  if x < 0f: 0f elif x > 1f: 1f else: x

proc smooth*(a, b, x: float64): float64 {.inline.} =
  let t = sat((x - a) / (b - a))
  t * t * (3.0 - 2.0 * t)

proc fract*(x: float64): float64 {.inline.} =
  x - floor(x)

proc sign*(x: float64): float64 {.inline.} =
  if x < 0.0: -1.0 else: 1.0

proc wrapPi*(a: float64): float64 =
  var res = (a + PI) mod TAU
  if res < 0.0: res += TAU
  res - PI

proc m4Ident*(o: var Mat4) {.inline.} =
  for i in 0..15: o[i] = 0f
  o[0] = 1f; o[5] = 1f; o[10] = 1f; o[15] = 1f

proc m4Copy*(o: var Mat4, a: Mat4) {.inline.} =
  for i in 0..15: o[i] = a[i]

proc m4Mul*(o: var Mat4, a, b: Mat4) =
  let a00 = a[0]; let a01 = a[1]; let a02 = a[2]; let a03 = a[3]
  let a10 = a[4]; let a11 = a[5]; let a12 = a[6]; let a13 = a[7]
  let a20 = a[8]; let a21 = a[9]; let a22 = a[10]; let a23 = a[11]
  let a30 = a[12]; let a31 = a[13]; let a32 = a[14]; let a33 = a[15]
  for i in 0..3:
    let b0 = b[i * 4 + 0]; let b1 = b[i * 4 + 1]; let b2 = b[i * 4 + 2]; let b3 = b[i * 4 + 3]
    o[i * 4 + 0] = a00 * b0 + a10 * b1 + a20 * b2 + a30 * b3
    o[i * 4 + 1] = a01 * b0 + a11 * b1 + a21 * b2 + a31 * b3
    o[i * 4 + 2] = a02 * b0 + a12 * b1 + a22 * b2 + a32 * b3
    o[i * 4 + 3] = a03 * b0 + a13 * b1 + a23 * b2 + a33 * b3

# Projeção com Z invertido (Reverse Z) e plano distante no infinito
# Padrão moderno em WebGPU para eliminar z-fighting e dar precisão máxima
proc m4PerspRevZ*(o: var Mat4, fovy, aspect, near: float32) =
  let f = 1f / tan(fovy * 0.5f)
  for i in 0..15: o[i] = 0f
  o[0] = f / aspect
  o[5] = f
  o[11] = -1f
  o[14] = near

proc m4LookAt*(o: var Mat4, ex, ey, ez, tx, ty, tz, ux, uy, uz: float32) =
  var zx = ex - tx; var zy = ey - ty; var zz = ez - tz
  var l = 1f / sqrt(zx * zx + zy * zy + zz * zz)
  zx *= l; zy *= l; zz *= l

  var xx = uy * zz - uz * zy
  var xy = uz * zx - ux * zz
  var xz = ux * zy - uy * zx
  l = 1f / sqrt(xx * xx + xy * xy + xz * xz)
  xx *= l; xy *= l; xz *= l

  let yx = zy * xz - zz * xy
  let yy = zz * xx - zx * xz
  let yz = zx * xy - zy * xx

  o[0] = xx; o[1] = yx; o[2] = zx; o[3] = 0f
  o[4] = xy; o[5] = yy; o[6] = zy; o[7] = 0f
  o[8] = xz; o[9] = yz; o[10] = zz; o[11] = 0f
  o[12] = -(xx * ex + xy * ey + xz * ez)
  o[13] = -(yx * ex + yy * ey + yz * ez)
  o[14] = -(zx * ex + zy * ey + zz * ez)
  o[15] = 1f
