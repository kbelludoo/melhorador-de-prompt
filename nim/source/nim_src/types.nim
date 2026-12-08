# types.nim - Definicoes fundamentais e estruturas de dados em Nim
# Conforme especificacao de pedidos/01-circuito.txt, 02-som-e-menu.txt e 03-ajustes.txt

const
  PHYS_DT* = 1.0 / 120.0
  K_W* = 1
  K_S* = 2
  K_A* = 4
  K_D* = 8
  K_SPACE* = 16
  K_C* = 32
  K_R* = 64
  K_V* = 128
  K_PAD* = 256
  K_PADS* = 512

type
  Mat4* = array[16, float32]
  Vec3* = array[3, float32]
  Vec4* = array[4, float32]

  VehicleParams* = object
    m*: float64        # massa (900 kg)
    Izz*: float64      # momento de inércia em guinada
    L*: float64        # entre-eixos (2.362 m)
    a*: float64        # distância CG ao eixo dianteiro (0.96 m)
    b*: float64        # distância CG ao eixo traseiro (1.402 m)
    tw*: float64       # bitola (1.33 m)
    h*: float64        # altura do CG (0.50 m)
    R*: float64        # raio da roda (0.281 m)
    mu*: float64       # coeficiente de atrito
    B*: float64        # rigidez do pneu Pacejka
    C*: float64        # fator de forma Pacejka
    gears*: array[5, float64] # relações de marcha [3.91, 2.16, 1.48, 1.12, 0.90]
    finalDrive*: float64      # relação diferencial (4.07)
    rev*: float64             # ré (3.90)
    eff*: float64             # eficiência da transmissão (0.90)
    cdA*: float64             # arrasto aerodinâmico com a escada (0.62)
    crr*: float64             # resistência ao rolamento (0.014)
    brakeF*: float64          # distribuição de freio dianteira (0.64)
    halfW*: float64
    front*: float64
    rear*: float64

  VehicleState* = object
    x*, z*, yaw*: float64
    vx*, vy*, r*: float64
    steer*: float64
    rpm*: float64
    gear*: int
    throttle*, brake*, hand*: float64
    ax*, ay*: float64
    roll*, rollV*: float64
    pitch*, pitchV*: float64
    heave*, heaveV*: float64
    y*, gPitch*, gRoll*: float64
    spin*: array[4, float32]
    omega*: array[4, float32]
    susp*: array[4, float32]
    slip*: array[4, float32]
    wx*, wy*, wz*: array[4, float32]
    wzone*: array[4, uint8]
    whint*: array[4, int32]
    fz*: array[4, float32]
    hint*: int32
    s*, d*: float64
    zone*: int
    lapDist*, lastS*: float64
    laps*: int
    maxOff*, offCount*, hits*: int
    time*: float64
    steps*: int
    ctl*: array[2, float32]
    # Estado anterior para interpolação
    px*, pz*, pyaw*, py*: float64
    proll*, ppitch*, pheave*, pgPitch*, pgRoll*: float64
    psteer*: float64
    pspin*, psusp*: array[4, float32]

  ZoneType* {.pure.} = enum
    Track = 0,
    Apron = 1,
    Kerb = 2,
    Gravel = 3,
    Grass = 4,
    Wall = 5,
    Off = 6

  UIState* {.pure.} = enum
    Start,
    Running,
    Paused,
    Benchmark,
    Replay

const DefaultVehicleParams* = VehicleParams(
  m: 900.0,
  Izz: 1250.0,
  L: 2.362,
  a: 0.96,
  b: 1.402,
  tw: 1.33,
  h: 0.50,
  R: 0.281,
  mu: 1.42,
  B: 9.5,
  C: 1.42,
  gears: [3.91, 2.16, 1.48, 1.12, 0.90],
  finalDrive: 4.07,
  rev: 3.90,
  eff: 0.90,
  cdA: 0.62,
  crr: 0.014,
  brakeF: 0.64,
  halfW: 0.78,
  front: 1.92,
  rear: 1.72
)
