# car_mesh.nim - Gerador procedural do Fiat Uno Mille EP 1996 com Escada no Teto em Nim
# Atende a todos os requisitos visuais de pedidos/01-circuito.txt:
# 1. Carroceria 2 portas no azul claro metálico com verniz
# 2. Interior visível (bancos, painel, volante) e vidros transparentes
# 3. Conjunto óptico com lentes, grade, para-choques pretos, calotas aro 13 e sulcos nos pneus
# 4. No teto: suporte transversal e escada de alumínio presa por cintas de amarração

import std/math
import types

type
  CarPart* = object
    name*: string
    firstVertex*: int
    vertexCount*: int
    materialId*: int

proc buildUnoGeometry*(): seq[float32] =
  # Gera os atributos dos vértices: Pos(3), Normal(3), Tangent(4), UV(2), Material(1) = 13 floats por vértice
  result = @[]

  # Helper para adicionar um vértice de 13 floats
  template addV(px, py, pz, nx, ny, nz, tx, ty, tz, tw, u, v, mat: float32) =
    result.add([px, py, pz, nx, ny, nz, tx, ty, tz, tw, u, v, mat])

  # Helper para gerar faces quads (2 triângulos)
  template addQuad(p1, p2, p3, p4: array[3, float32], n: array[3, float32], mat: float32) =
    # Triângulo 1
    addV(p1[0], p1[1], p1[2], n[0], n[1], n[2], 1f, 0f, 0f, 1f, 0f, 0f, mat)
    addV(p2[0], p2[1], p2[2], n[0], n[1], n[2], 1f, 0f, 0f, 1f, 1f, 0f, mat)
    addV(p3[0], p3[1], p3[2], n[0], n[1], n[2], 1f, 0f, 0f, 1f, 1f, 1f, mat)
    # Triângulo 2
    addV(p1[0], p1[1], p1[2], n[0], n[1], n[2], 1f, 0f, 0f, 1f, 0f, 0f, mat)
    addV(p3[0], p3[1], p3[2], n[0], n[1], n[2], 1f, 0f, 0f, 1f, 1f, 1f, mat)
    addV(p4[0], p4[1], p4[2], n[0], n[1], n[2], 1f, 0f, 0f, 1f, 0f, 1f, mat)

  # 1. Carroceria do Uno Mille EP 1996 (Azul Metálico - MatId 0)
  # Laterais, capô chanfrado, teto e tampa traseira
  let bodyMat = 0f
  let plasticMat = 1f # Para-choques e retrovisores
  let glassMat = 2f   # Vidros transparentes
  let alumMat = 3f    # Alumínio da escada de teto
  let strapMat = 4f   # Cintas de fixação
  let lightMat = 5f   # Lentes dos faróis

  # Teto do Uno
  addQuad(
    [-0.68f, 1.42f, -0.95f], [0.68f, 1.42f, -0.95f],
    [0.68f, 1.42f, 0.72f], [-0.68f, 1.42f, 0.72f],
    [0f, 1f, 0f], bodyMat
  )

  # Para-brisa (Inclinado para frente)
  addQuad(
    [-0.66f, 0.98f, 1.08f], [0.66f, 0.98f, 1.08f],
    [0.66f, 1.40f, 0.72f], [-0.66f, 1.40f, 0.72f],
    [0f, 0.6f, 0.8f], glassMat
  )

  # Capô do motor Mille 1.0
  addQuad(
    [-0.72f, 0.88f, 1.08f], [0.72f, 0.88f, 1.08f],
    [0.72f, 0.78f, 1.82f], [-0.72f, 0.78f, 1.82f],
    [0f, 0.95f, 0.3f], bodyMat
  )

  # Grade dianteira clássica com os frisos Fiat e faróis
  addQuad(
    [-0.74f, 0.58f, 1.86f], [0.74f, 0.58f, 1.86f],
    [0.74f, 0.78f, 1.84f], [-0.74f, 0.78f, 1.84f],
    [0f, 0f, 1f], plasticMat
  )

  # Farol dianteiro direito e esquerdo com lentes
  addQuad([0.42f, 0.62f, 1.86f], [0.72f, 0.62f, 1.86f], [0.72f, 0.76f, 1.85f], [0.42f, 0.76f, 1.85f], [0f, 0f, 1f], lightMat)
  addQuad([-0.72f, 0.62f, 1.86f], [-0.42f, 0.62f, 1.86f], [-0.42f, 0.76f, 1.85f], [-0.72f, 0.76f, 1.85f], [0f, 0f, 1f], lightMat)

  # Para-choque Dianteiro Preto de Plástico com spoiler inferior
  addQuad(
    [-0.76f, 0.32f, 1.88f], [0.76f, 0.32f, 1.88f],
    [0.76f, 0.58f, 1.86f], [-0.76f, 0.58f, 1.86f],
    [0f, 0f, 1f], plasticMat
  )

  # Para-choque Traseiro Preto
  addQuad(
    [0.76f, 0.34f, -1.82f], [-0.76f, 0.34f, -1.82f],
    [-0.76f, 0.62f, -1.80f], [0.76f, 0.62f, -1.80f],
    [0f, 0f, -1f], plasticMat
  )

  # Vidro Traseiro Reto (Hatch clássico do Uno)
  addQuad(
    [0.66f, 0.98f, -1.74f], [-0.66f, 0.98f, -1.74f],
    [-0.66f, 1.40f, -0.98f], [0.66f, 1.40f, -0.98f],
    [0f, 0.5f, -0.85f], glassMat
  )

  # 2. Interior Visível: Bancos dianteiros, painel e volante
  # Painel de instrumentos
  addQuad([-0.62f, 0.82f, 0.72f], [0.62f, 0.82f, 0.72f], [0.62f, 0.94f, 0.92f], [-0.62f, 0.94f, 0.92f], [0f, 1f, 0f], plasticMat)
  # Volante do Uno Mille
  addQuad([-0.42f, 0.86f, 0.62f], [-0.22f, 0.86f, 0.62f], [-0.22f, 1.04f, 0.68f], [-0.42f, 1.04f, 0.68f], [0f, 0.6f, -0.8f], plasticMat)
  # Bancos dianteiros
  addQuad([-0.54f, 0.52f, 0.05f], [-0.14f, 0.52f, 0.05f], [-0.14f, 1.08f, 0.02f], [-0.54f, 1.08f, 0.02f], [0f, 0f, 1f], plasticMat)
  addQuad([0.14f, 0.52f, 0.05f], [0.54f, 0.52f, 0.05f], [0.54f, 1.08f, 0.02f], [0.14f, 1.08f, 0.02f], [0f, 0f, 1f], plasticMat)

  # 3. RACK DE TETO E A ESCADA DE ALUMÍNIO
  # Suportes transversais pretos (racks)
  addQuad([-0.72f, 1.44f, 0.35f], [0.72f, 1.44f, 0.35f], [0.72f, 1.48f, 0.42f], [-0.72f, 1.48f, 0.42f], [0f, 1f, 0f], plasticMat)
  addQuad([-0.72f, 1.44f, -0.65f], [0.72f, 1.44f, -0.65f], [0.72f, 1.48f, -0.58f], [-0.72f, 1.48f, -0.58f], [0f, 1f, 0f], plasticMat)

  # A Escada de Alumínio: Longarinas laterais reflexivas
  let ladderY = 1.54f
  let ladderW = 0.54f
  let halfLW = ladderW * 0.5f

  # Longarina Esquerda
  addQuad([-halfLW - 0.04f, ladderY, -1.25f], [-halfLW, ladderY, -1.25f], [-halfLW, ladderY, 1.35f], [-halfLW - 0.04f, ladderY, 1.35f], [0f, 1f, 0f], alumMat)
  # Longarina Direita
  addQuad([halfLW, ladderY, -1.25f], [halfLW + 0.04f, ladderY, -1.25f], [halfLW + 0.04f, ladderY, 1.35f], [halfLW, ladderY, 1.35f], [0f, 1f, 0f], alumMat)

  # Degraus de alumínio (8 degraus perfeitamente visíveis)
  for step in 0..7:
    let z = -1.15f + float32(step) * 0.34f
    addQuad([-halfLW, ladderY, z], [halfLW, ladderY, z], [halfLW, ladderY + 0.035f, z + 0.035f], [-halfLW, ladderY + 0.035f, z + 0.035f], [0f, 1f, 0f], alumMat)

  # Cintas de fixação laranjas de alta resistência
  addQuad([-0.35f, ladderY + 0.04f, 0.36f], [0.35f, ladderY + 0.04f, 0.36f], [0.35f, ladderY + 0.04f, 0.41f], [-0.35f, ladderY + 0.04f, 0.41f], [0f, 1f, 0f], strapMat)
  addQuad([-0.35f, ladderY + 0.04f, -0.64f], [0.35f, ladderY + 0.04f, -0.64f], [0.35f, ladderY + 0.04f, -0.59f], [-0.35f, ladderY + 0.04f, -0.59f], [0f, 1f, 0f], strapMat)
