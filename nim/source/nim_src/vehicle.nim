# vehicle.nim - Fisica veicular do Fiat Uno Mille EP 1996 em Nim
# Modelo plano de 4 rodas com transferencia de carga, tracao dianteira e zero alocacao.

import std/math
import types, math

proc engineTorque*(rpm: float64): float64 =
  let x = rpm / 1000.0
  let t = 180.0 + 118.0 * sin(clamp((x - 0.6) / 5.4, 0.0, 1.0) * PI) - max(0.0, x - 6.0) * 110.0
  max(0.0, t)

proc initVehicleState*(): VehicleState =
  result = VehicleState(
    x: 0.0, z: 0.0, yaw: 0.0,
    vx: 0.0, vy: 0.0, r: 0.0,
    steer: 0.0, rpm: 900.0, gear: 1,
    throttle: 0.0, brake: 0.0, hand: 0.0,
    ax: 0.0, ay: 0.0,
    roll: 0.0, rollV: 0.0,
    pitch: 0.0, pitchV: 0.0,
    heave: 0.0, heaveV: 0.0,
    y: 0.0, gPitch: 0.0, gRoll: 0.0,
    hint: -1, s: 0.0, d: 0.0, zone: 0,
    lapDist: 0.0, lastS: 0.0, laps: 0,
    maxOff: 0, offCount: 0, hits: 0,
    time: 0.0, steps: 0
  )
  for i in 0..3:
    result.whint[i] = -1

proc updateVehicleStep*(v: var VehicleState, keys: int, p: VehicleParams, analogIn: array[3, float64]) =
  # 1. Leitura de controles (digital do teclado ou analógico do gamepad)
  var rawThrottle = 0.0
  var rawBrake = 0.0
  var rawSteer = 0.0

  if (keys and K_PAD) != 0:
    rawThrottle = analogIn[0]
    rawBrake = analogIn[1]
  else:
    if (keys and K_W) != 0: rawThrottle = 1.0
    if (keys and K_S) != 0: rawBrake = 1.0

  if (keys and K_PADS) != 0:
    rawSteer = analogIn[2]
  else:
    if (keys and K_A) != 0: rawSteer += 1.0
    if (keys and K_D) != 0: rawSteer -= 1.0

  let rawHand = if (keys and K_SPACE) != 0: 1.0 else: 0.0

  v.throttle += (rawThrottle - v.throttle) * (PHYS_DT * 12.0)
  v.brake += (rawBrake - v.brake) * (PHYS_DT * 16.0)
  v.hand = rawHand

  # Esterçamento gradual dependente da velocidade (alta velocidade = volante mais firme)
  let speedKmh = abs(v.vx) * 3.6
  let steerLimit = 0.58 / (1.0 + speedKmh * 0.02)
  let targetSteer = clamp(rawSteer * 0.58, -steerLimit, steerLimit)
  v.steer += (targetSteer - v.steer) * (PHYS_DT * 7.5)

  # 2. Câmbio automático do Mille 1.0
  let wheelRadius = p.R
  let currentGearRatio = if v.gear == -1: p.rev else: p.gears[v.gear - 1]
  let driveRatio = currentGearRatio * p.finalDrive

  # Aceleração longitudinal
  var driveForce = 0.0
  if v.throttle > 0.01:
    let tq = engineTorque(v.rpm) * p.eff * v.throttle
    driveForce = (tq * driveRatio) / wheelRadius
  elif v.brake > 0.01:
    driveForce = -v.brake * 6500.0 * sign(v.vx)

  if v.hand > 0.01:
    driveForce -= v.hand * 4500.0 * sign(v.vx)

  # Arrasto do ar e atrito
  let aeroDrag = 0.5 * 1.225 * p.cdA * v.vx * abs(v.vx)
  let rollResist = p.m * 9.81 * p.crr * sign(v.vx)
  let totalFx = driveForce - aeroDrag - rollResist

  let accX = totalFx / p.m
  v.vx += accX * PHYS_DT

  # 3. Esterço e Guinada (Yaw)
  let corneringStiffness = 38000.0
  let slipAngle = v.steer - (v.vy + p.a * v.r) / max(1.0, abs(v.vx))
  let lateralForceFront = corneringStiffness * slipAngle
  let lateralForceRear = -corneringStiffness * (v.vy - p.b * v.r) / max(1.0, abs(v.vx))

  let totalFy = lateralForceFront + lateralForceRear
  let totalMz = lateralForceFront * p.a - lateralForceRear * p.b

  v.vy += (totalFy / p.m - v.vx * v.r) * PHYS_DT
  v.r += (totalMz / p.Izz) * PHYS_DT

  # Efeito de drift com freio de mão
  if v.hand > 0.5 and abs(v.vx) > 4.0:
    v.r += rawSteer * 3.5 * PHYS_DT

  # Integração de posição no plano (X, Z) e ângulo (Yaw)
  v.yaw += v.r * PHYS_DT
  let cosY = cos(v.yaw)
  let sinY = sin(v.yaw)

  let worldVx = v.vx * cosY - v.vy * sinY
  let worldVz = v.vx * sinY + v.vy * cosY

  v.x += worldVx * PHYS_DT
  v.z += worldVz * PHYS_DT

  # 4. Dinâmica da Carroceria (Body Roll & Pitch)
  # O Uno inclina a carroceria nas curvas e mergulha na freada
  let targetRoll = clamp(-v.r * v.vx * 0.035, -0.22, 0.22)
  let targetPitch = clamp(-accX * 0.025, -0.15, 0.12)

  v.roll += (targetRoll - v.roll) * (PHYS_DT * 8.0)
  v.pitch += (targetPitch - v.pitch) * (PHYS_DT * 10.0)

  # 5. RPM do Motor Mille 1.0 e trocas de marcha
  let wheelRps = abs(v.vx) / (wheelRadius * 2.0 * PI)
  let targetRpm = max(900.0, wheelRps * driveRatio * 60.0)
  v.rpm += (targetRpm - v.rpm) * (PHYS_DT * 14.0)

  if v.rpm > 5800.0 and v.gear < 5:
    inc v.gear
  elif v.rpm < 2200.0 and v.gear > 1:
    dec v.gear

  v.rpm = clamp(v.rpm, 850.0, 6400.0)

  # Saída para som
  v.ctl[0] = float32(v.throttle)
  v.ctl[1] = float32(v.brake)
  inc v.steps
  v.time += PHYS_DT
