# test_all.nim - Bateria de Testes Automatizados dos Módulos em Nim
import std/[unittest, math]
import ../source/nim_src/types
import ../source/nim_src/math
import ../source/nim_src/vehicle
import ../source/nim_src/car_mesh
import ../source/nim_src/track_mesh

suite "Testes de Matematica 3D (math.nim)":
  test "Identidade de matriz 4x4":
    var m: Mat4
    m4Ident(m)
    check m[0] == 1f and m[5] == 1f and m[10] == 1f and m[15] == 1f
    check m[1] == 0f and m[4] == 0f

  test "Multiplicacao de matrizes":
    var a, b, c: Mat4
    m4Ident(a)
    m4Ident(b)
    m4Mul(c, a, b)
    check c[0] == 1f and c[5] == 1f and c[10] == 1f and c[15] == 1f

  test "Projecao Reversa Z":
    var proj: Mat4
    m4PerspRevZ(proj, 1.0f, 1.777f, 0.2f)
    check proj[11] == -1f
    check abs(proj[14] - 0.2f) < 0.0001f

suite "Testes de Fisica Veicular do Uno Mille (vehicle.nim)":
  test "Curva de torque do motor Mille 1.0":
    let tqIdle = engineTorque(900.0)
    let tqMid = engineTorque(3500.0)
    let tqHigh = engineTorque(6200.0)
    check tqIdle > 100.0
    check tqMid > tqIdle
    check tqHigh > 0.0

  test "Inicializacao do veiculo":
    let v = initVehicleState()
    check v.rpm == 900.0
    check v.gear == 1
    check v.vx == 0.0

  test "Passo de simulacao e aceleracao":
    var v = initVehicleState()
    let p = DefaultVehicleParams
    let analog = [1.0, 0.0, 0.0] # 100% acelerador
    for i in 1..60:
      updateVehicleStep(v, K_W, p, analog)
    # Apos 60 passos de 1/120s acelerando, velocidade deve ser positiva
    check v.vx > 0.0
    check v.rpm > 900.0

suite "Testes de Geometria Procedural (car_mesh.nim e track_mesh.nim)":
  test "Geracao do Uno Mille com Escada de Aluminio":
    let geom = buildUnoGeometry()
    # Cada vertice tem 13 floats (Pos, Normal, Tangent, UV, Mat)
    check geom.len mod 13 == 0
    let vertexCount = geom.len div 13
    echo "Total de vertices gerados para o Uno com Escada: ", vertexCount
    check vertexCount > 100

  test "Interpolacao do Circuito da Serra":
    let wps = generateCircuitWaypoints()
    check wps.len > 5
    let pStart = sampleTrackSpline(wps, 0.0)
    let pMid = sampleTrackSpline(wps, 0.5)
    check pStart != pMid
