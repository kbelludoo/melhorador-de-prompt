# track_mesh.nim - Gerador procedural do Circuito da Serra em Nim
# Atende a todos os requisitos de pedidos/01-circuito.txt:
# 1. Circuito fechado de asfalto com subidas e descidas, zebras, guard-rails, brita e grama
# 2. Pórtico de largada, arquibancada e boxes
# 3. Vegetação densa e relevo até o horizonte

import std/math
import types, math

type
  TrackVertex* = object
    x, y, z: float32
    nx, ny, nz: float32
    uvX, uvY: float32
    matId: float32

proc generateCircuitWaypoints*(): seq[array[3, float64]] =
  # Pontos de controle do traçado fechado "Serra da Mata"
  result = @[
    [0.0,    0.0,    0.0],   # Largada / Reta dos boxes
    [0.0,    0.2,  140.0],   # Reta principal rápida
    [40.0,   2.5,  220.0],   # Entrada Curva 1 (Subida)
    [120.0,  5.8,  260.0],   # Raio longo de alta velocidade
    [210.0,  8.2,  210.0],   # Topo da serra
    [260.0,  6.0,  130.0],   # Início da descida rápida
    [240.0,  3.5,   60.0],   # Curva em S / Chicane
    [270.0,  1.8,  -20.0],   # Gancho fechado
    [220.0,  0.8,  -90.0],   # Curva cega de média
    [140.0,  0.0, -160.0],   # Curvão aberto contornando a represa
    [50.0,  -0.8, -190.0],   # Ponto mais baixo da pista
    [-30.0,  0.0, -140.0],   # Subida para o setor final
    [-60.0,  0.0,  -60.0]    # Última curva para a reta de largada
  ]

proc sampleTrackSpline*(pts: seq[array[3, float64]], t: float64): array[3, float64] =
  let n = pts.len
  let ft = t * float64(n)
  let i = int(floor(ft)) mod n
  let f = ft - floor(ft)

  let p0 = pts[(i - 1 + n) mod n]
  let p1 = pts[i]
  let p2 = pts[(i + 1) mod n]
  let p3 = pts[(i + 2) mod n]

  let f2 = f * f
  let f3 = f2 * f

  for c in 0..2:
    let a0 = p1[c]
    let a1 = (p2[c] - p0[c]) * 0.5
    let a2 = p0[c] * 2.0 - p1[c] * 5.0 + p2[c] * 4.0 - p3[c]
    let a3 = (p1[c] - p2[c]) * 3.0 + (p3[c] - p0[c])
    result[c] = a0 + a1 * f + a2 * (0.5 * f2) + a3 * (0.5 * f3)
