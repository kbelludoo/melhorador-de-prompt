# ==============================================================================
# FIAT UNO MILLE EP 1996 COM ESCADA - SERRA DO LUME
# Pure Standalone Native Desktop 3D Engine in Nim (Win32 + Hardware OpenGL)
# ==============================================================================

import std/[math, strutils, times]

# ------------------------------------------------------------------------------
# Win32 & OpenGL Minimal Declarations (opengl32, gdi32, user32)
# ------------------------------------------------------------------------------
type
  HWND* = pointer
  HDC* = pointer
  HGLRC* = pointer
  HINSTANCE* = pointer
  HICON* = pointer
  HCURSOR* = pointer
  HBRUSH* = pointer
  HMENU* = pointer
  LPARAM* = int
  WPARAM* = uint
  LRESULT* = int

  WNDPROC* = proc(hwnd: HWND, msg: uint32, wparam: WPARAM, lparam: LPARAM): LRESULT {.stdcall.}

  POINT* {.pure.} = object
    x*, y*: int32

  MSG* {.pure.} = object
    hwnd*: HWND
    message*: uint32
    wParam*: WPARAM
    lParam*: LPARAM
    time*: uint32
    pt*: POINT

  WNDCLASSEXW* {.pure.} = object
    cbSize*: uint32
    style*: uint32
    lpfnWndProc*: WNDPROC
    cbClsExtra*: int32
    cbWndExtra*: int32
    hInstance*: HINSTANCE
    hIcon*: HICON
    hCursor*: HCURSOR
    hbrBackground*: HBRUSH
    lpszMenuName*: WideCString
    lpszClassName*: WideCString
    hIconSm*: HICON

  PIXELFORMATDESCRIPTOR* {.pure.} = object
    nSize*: uint16
    nVersion*: uint16
    dwFlags*: uint32
    iPixelType*: uint8
    cColorBits*: uint8
    cRedBits*, cRedShift*: uint8
    cGreenBits*, cGreenShift*: uint8
    cBlueBits*, cBlueShift*: uint8
    cAlphaBits*, cAlphaShift*: uint8
    cAccumBits*: uint8
    cAccumRedBits*, cAccumGreenBits*, cAccumBlueBits*, cAccumAlphaBits*: uint8
    cDepthBits*: uint8
    cStencilBits*: uint8
    cAuxBuffers*: uint8
    iLayerType*: uint8
    bReserved*: uint8
    dwLayerMask*, dwVisibleMask*, dwDamageMask*: uint32

  RECT* {.pure.} = object
    left*, top*, right*, bottom*: int32

const
  CS_VREDRAW = 1'u32
  CS_HREDRAW = 2'u32
  CS_OWNDC = 0x0020'u32
  WS_OVERLAPPEDWINDOW = 0x00CF0000'u32
  WS_VISIBLE = 0x10000000'u32
  SW_SHOW = 5
  PM_REMOVE = 1'u32
  WM_DESTROY = 0x0002'u32
  WM_KEYDOWN = 0x0100'u32
  WM_KEYUP = 0x0101'u32
  WM_SIZE = 0x0005'u32

  PFD_TYPE_RGBA = 0'u8
  PFD_DOUBLEBUFFER = 0x00000001'u32
  PFD_DRAW_TO_WINDOW = 0x00000004'u32
  PFD_SUPPORT_OPENGL = 0x00000020'u32

  # OpenGL Constants
  GL_COLOR_BUFFER_BIT* = 0x00004000'u32
  GL_DEPTH_BUFFER_BIT* = 0x00000100'u32
  GL_TRIANGLES* = 0x0004'u32
  GL_QUADS* = 0x0007'u32
  GL_LINES* = 0x0001'u32
  GL_LINE_STRIP* = 0x0003'u32
  GL_TRIANGLE_FAN* = 0x0006'u32
  GL_DEPTH_TEST* = 0x0B71'u32
  GL_CULL_FACE* = 0x0B44'u32
  GL_BACK* = 0x0405'u32
  GL_LIGHTING* = 0x0B50'u32
  GL_LIGHT0* = 0x4000'u32
  GL_LIGHT1* = 0x4001'u32
  GL_COLOR_MATERIAL* = 0x0B57'u32
  GL_SMOOTH* = 0x1D01'u32
  GL_POSITION* = 0x1203'u32
  GL_DIFFUSE* = 0x1201'u32
  GL_SPECULAR* = 0x1202'u32
  GL_AMBIENT* = 0x1200'u32
  GL_FRONT_AND_BACK* = 0x0408'u32
  GL_AMBIENT_AND_DIFFUSE* = 0x1602'u32
  GL_SHININESS* = 0x1601'u32
  GL_LIGHT_MODEL_AMBIENT* = 0x0B53'u32
  GL_FOG* = 0x0B60'u32
  GL_FOG_MODE* = 0x0B65'u32
  GL_FOG_START* = 0x0B63'u32
  GL_FOG_END* = 0x0B64'u32
  GL_FOG_COLOR* = 0x0B66'u32
  GL_LINEAR* = 0x2601'u32
  GL_PROJECTION* = 0x1701'u32
  GL_MODELVIEW* = 0x1700'u32
  GL_BLEND* = 0x0BE2'u32
  GL_SRC_ALPHA* = 0x0302'u32
  GL_ONE_MINUS_SRC_ALPHA* = 0x0303'u32

proc registerClassExW(lpwcx: ptr WNDCLASSEXW): uint16 {.stdcall, dynlib: "user32.dll", importc: "RegisterClassExW".}
proc createWindowExW(dwExStyle: uint32, lpClassName, lpWindowName: WideCString, dwStyle: uint32, x, y, nWidth, nHeight: int32, hWndParent: HWND, hMenu: HMENU, hInstance: HINSTANCE, lpParam: pointer): HWND {.stdcall, dynlib: "user32.dll", importc: "CreateWindowExW".}
proc showWindow(hWnd: HWND, nCmdShow: int32): bool {.stdcall, dynlib: "user32.dll", importc: "ShowWindow".}
proc updateWindow(hWnd: HWND): bool {.stdcall, dynlib: "user32.dll", importc: "UpdateWindow".}
proc setForegroundWindow(hWnd: HWND): bool {.stdcall, dynlib: "user32.dll", importc: "SetForegroundWindow".}
proc defWindowProcW(hWnd: HWND, Msg: uint32, wParam: WPARAM, lParam: LPARAM): LRESULT {.stdcall, dynlib: "user32.dll", importc: "DefWindowProcW".}
proc peekMessageW(lpMsg: ptr MSG, hWnd: HWND, wMsgFilterMin, wMsgFilterMax, wRemoveMsg: uint32): bool {.stdcall, dynlib: "user32.dll", importc: "PeekMessageW".}
proc translateMessage(lpMsg: ptr MSG): bool {.stdcall, dynlib: "user32.dll", importc: "TranslateMessage".}
proc dispatchMessageW(lpMsg: ptr MSG): LRESULT {.stdcall, dynlib: "user32.dll", importc: "DispatchMessageW".}
proc postQuitMessage(nExitCode: int32) {.stdcall, dynlib: "user32.dll", importc: "PostQuitMessage".}
proc getDC(hWnd: HWND): HDC {.stdcall, dynlib: "user32.dll", importc: "GetDC".}
proc releaseDC(hWnd: HWND, hDC: HDC): int32 {.stdcall, dynlib: "user32.dll", importc: "ReleaseDC".}
proc choosePixelFormat(hdc: HDC, ppfd: ptr PIXELFORMATDESCRIPTOR): int32 {.stdcall, dynlib: "gdi32.dll", importc: "ChoosePixelFormat".}
proc setPixelFormat(hdc: HDC, iPixelFormat: int32, ppfd: ptr PIXELFORMATDESCRIPTOR): bool {.stdcall, dynlib: "gdi32.dll", importc: "SetPixelFormat".}
proc swapBuffers(hdc: HDC): bool {.stdcall, dynlib: "gdi32.dll", importc: "SwapBuffers".}
proc wglCreateContext(hdc: HDC): HGLRC {.stdcall, dynlib: "opengl32.dll", importc: "wglCreateContext".}
proc wglMakeCurrent(hdc: HDC, hglrc: HGLRC): bool {.stdcall, dynlib: "opengl32.dll", importc: "wglMakeCurrent".}
proc wglDeleteContext(hglrc: HGLRC): bool {.stdcall, dynlib: "opengl32.dll", importc: "wglDeleteContext".}
proc sleep(dwMilliseconds: uint32) {.stdcall, dynlib: "kernel32.dll", importc: "Sleep".}

# OpenGL 1.1 Core API Functions
proc glViewport*(x, y, width, height: int32) {.stdcall, dynlib: "opengl32.dll", importc: "glViewport".}
proc glClearColor*(red, green, blue, alpha: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glClearColor".}
proc glClear*(mask: uint32) {.stdcall, dynlib: "opengl32.dll", importc: "glClear".}
proc glEnable*(cap: uint32) {.stdcall, dynlib: "opengl32.dll", importc: "glEnable".}
proc glDisable*(cap: uint32) {.stdcall, dynlib: "opengl32.dll", importc: "glDisable".}
proc glShadeModel*(mode: uint32) {.stdcall, dynlib: "opengl32.dll", importc: "glShadeModel".}
proc glCullFace*(mode: uint32) {.stdcall, dynlib: "opengl32.dll", importc: "glCullFace".}
proc glColorMaterial*(face, mode: uint32) {.stdcall, dynlib: "opengl32.dll", importc: "glColorMaterial".}
proc glLightfv*(light, pname: uint32, params: ptr float32) {.stdcall, dynlib: "opengl32.dll", importc: "glLightfv".}
proc glLightModelfv*(pname: uint32, params: ptr float32) {.stdcall, dynlib: "opengl32.dll", importc: "glLightModelfv".}
proc glMaterialfv*(face, pname: uint32, params: ptr float32) {.stdcall, dynlib: "opengl32.dll", importc: "glMaterialfv".}
proc glMaterialf*(face, pname: uint32, param: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glMaterialf".}
proc glFogi*(pname: uint32, param: int32) {.stdcall, dynlib: "opengl32.dll", importc: "glFogi".}
proc glFogf*(pname: uint32, param: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glFogf".}
proc glFogfv*(pname: uint32, params: ptr float32) {.stdcall, dynlib: "opengl32.dll", importc: "glFogfv".}
proc glMatrixMode*(mode: uint32) {.stdcall, dynlib: "opengl32.dll", importc: "glMatrixMode".}
proc glLoadIdentity*() {.stdcall, dynlib: "opengl32.dll", importc: "glLoadIdentity".}
proc glPushMatrix*() {.stdcall, dynlib: "opengl32.dll", importc: "glPushMatrix".}
proc glPopMatrix*() {.stdcall, dynlib: "opengl32.dll", importc: "glPopMatrix".}
proc glTranslatef*(x, y, z: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glTranslatef".}
proc glRotatef*(angle, x, y, z: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glRotatef".}
proc glScalef*(x, y, z: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glScalef".}
proc glMultMatrixf*(m: ptr float32) {.stdcall, dynlib: "opengl32.dll", importc: "glMultMatrixf".}
proc glBegin*(mode: uint32) {.stdcall, dynlib: "opengl32.dll", importc: "glBegin".}
proc glEnd*() {.stdcall, dynlib: "opengl32.dll", importc: "glEnd".}
proc glVertex3f*(x, y, z: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glVertex3f".}
proc glVertex2f*(x, y: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glVertex2f".}
proc glNormal3f*(nx, ny, nz: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glNormal3f".}
proc glColor3f*(red, green, blue: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glColor3f".}
proc glColor4f*(red, green, blue, alpha: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glColor4f".}
proc glLineWidth*(width: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glLineWidth".}
proc glPointSize*(size: float32) {.stdcall, dynlib: "opengl32.dll", importc: "glPointSize".}
proc glOrtho*(left, right, bottom, top, zNear, zFar: float64) {.stdcall, dynlib: "opengl32.dll", importc: "glOrtho".}
proc glFrustum*(left, right, bottom, top, zNear, zFar: float64) {.stdcall, dynlib: "opengl32.dll", importc: "glFrustum".}
proc glBlendFunc*(sfactor, dfactor: uint32) {.stdcall, dynlib: "opengl32.dll", importc: "glBlendFunc".}

# ------------------------------------------------------------------------------
# Linear Math Helpers
# ------------------------------------------------------------------------------
type
  Vec3* = object
    x*, y*, z*: float32

proc v3*(x, y, z: float32): Vec3 = Vec3(x: x, y: y, z: z)
proc `+`*(a, b: Vec3): Vec3 = v3(a.x + b.x, a.y + b.y, a.z + b.z)
proc `-`*(a, b: Vec3): Vec3 = v3(a.x - b.x, a.y - b.y, a.z - b.z)
proc `*`*(a: Vec3, s: float32): Vec3 = v3(a.x * s, a.y * s, a.z * s)
proc dot*(a, b: Vec3): float32 = a.x * b.x + a.y * b.y + a.z * b.z
proc cross*(a, b: Vec3): Vec3 =
  v3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
proc length*(a: Vec3): float32 = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
proc norm*(a: Vec3): Vec3 =
  let l = a.length
  if l > 0.0001f: a * (1.0f / l) else: v3(0, 1, 0)

proc gluPerspective(fovy, aspect, zNear, zFar: float64) =
  let fH = tan(fovy / 360.0 * PI) * zNear
  let fW = fH * aspect
  glFrustum(-fW, fW, -fH, fH, zNear, zFar)

proc gluLookAt(eyeX, eyeY, eyeZ, centerX, centerY, centerZ, upX, upY, upZ: float32) =
  let forward = norm(v3(centerX - eyeX, centerY - eyeY, centerZ - eyeZ))
  let up = norm(v3(upX, upY, upZ))
  let side = norm(cross(forward, up))
  let newUp = cross(side, forward)

  var m: array[16, float32]
  m[0] = side.x;     m[4] = side.y;     m[8] = side.z;     m[12] = 0.0f
  m[1] = newUp.x;    m[5] = newUp.y;    m[9] = newUp.z;    m[13] = 0.0f
  m[2] = -forward.x; m[6] = -forward.y; m[10] = -forward.z; m[14] = 0.0f
  m[3] = 0.0f;       m[7] = 0.0f;       m[11] = 0.0f;      m[15] = 1.0f

  glMultMatrixf(addr m[0])
  glTranslatef(-eyeX, -eyeY, -eyeZ)

# ------------------------------------------------------------------------------
# Procedural 3D Mesh & Primitives
# ------------------------------------------------------------------------------
proc drawBox(cx, cy, cz, sx, sy, sz, r, g, b: float32) =
  let hx = sx * 0.5f; let hy = sy * 0.5f; let hz = sz * 0.5f
  glColor3f(r, g, b)

  glBegin(GL_QUADS)
  # Frente
  glNormal3f(0, 0, 1)
  glVertex3f(cx - hx, cy - hy, cz + hz)
  glVertex3f(cx + hx, cy - hy, cz + hz)
  glVertex3f(cx + hx, cy + hy, cz + hz)
  glVertex3f(cx - hx, cy + hy, cz + hz)
  # Trás
  glNormal3f(0, 0, -1)
  glVertex3f(cx + hx, cy - hy, cz - hz)
  glVertex3f(cx - hx, cy - hy, cz - hz)
  glVertex3f(cx - hx, cy + hy, cz - hz)
  glVertex3f(cx + hx, cy + hy, cz - hz)
  # Topo
  glNormal3f(0, 1, 0)
  glVertex3f(cx - hx, cy + hy, cz + hz)
  glVertex3f(cx + hx, cy + hy, cz + hz)
  glVertex3f(cx + hx, cy + hy, cz - hz)
  glVertex3f(cx - hx, cy + hy, cz - hz)
  # Base
  glNormal3f(0, -1, 0)
  glVertex3f(cx - hx, cy - hy, cz - hz)
  glVertex3f(cx + hx, cy - hy, cz - hz)
  glVertex3f(cx + hx, cy - hy, cz + hz)
  glVertex3f(cx - hx, cy - hy, cz + hz)
  # Direita
  glNormal3f(1, 0, 0)
  glVertex3f(cx + hx, cy - hy, cz + hz)
  glVertex3f(cx + hx, cy - hy, cz - hz)
  glVertex3f(cx + hx, cy + hy, cz - hz)
  glVertex3f(cx + hx, cy + hy, cz + hz)
  # Esquerda
  glNormal3f(-1, 0, 0)
  glVertex3f(cx - hx, cy - hy, cz - hz)
  glVertex3f(cx - hx, cy - hy, cz + hz)
  glVertex3f(cx - hx, cy + hy, cz + hz)
  glVertex3f(cx - hx, cy + hy, cz - hz)
  glEnd()

proc drawCylinderX(cx, cy, cz, radius, width, r, g, b: float32, segs = 14) =
  let hw = width * 0.5f
  glColor3f(r, g, b)

  glBegin(GL_QUADS)
  for i in 0 ..< segs:
    let th0 = float32(i) * 2.0f * PI / float32(segs)
    let th1 = float32(i + 1) * 2.0f * PI / float32(segs)
    let y0 = sin(th0) * radius; let z0 = cos(th0) * radius
    let y1 = sin(th1) * radius; let z1 = cos(th1) * radius

    glNormal3f(0, sin(th0), cos(th0))
    glVertex3f(cx - hw, cy + y0, cz + z0)
    glVertex3f(cx + hw, cy + y0, cz + z0)
    glNormal3f(0, sin(th1), cos(th1))
    glVertex3f(cx + hw, cy + y1, cz + z1)
    glVertex3f(cx - hw, cy + y1, cz + z1)
  glEnd()

  # Tampas laterais
  for sign in [-1.0f, 1.0f]:
    glBegin(GL_TRIANGLE_FAN)
    glNormal3f(sign, 0, 0)
    glVertex3f(cx + hw * sign, cy, cz)
    for i in 0 .. segs:
      let th = float32(i) * 2.0f * PI / float32(segs) * sign
      glVertex3f(cx + hw * sign, cy + sin(th) * radius, cz + cos(th) * radius)
    glEnd()

# ------------------------------------------------------------------------------
# Detailed Fiat Uno Mille EP 1996 with Roof Ladder
# ------------------------------------------------------------------------------
proc drawUnoMille(steerAngle, wheelRot: float32) =
  glPushMatrix()

  # Cores principais
  let carBlueR = 0.12f; let carBlueG = 0.38f; let carBlueB = 0.72f # Azul Metálico EP 96
  let plasticR = 0.18f; let plasticG = 0.18f; let plasticB = 0.19f # Pára-choques cinza fosco
  let glassR   = 0.15f; let glassG = 0.22f; let glassB = 0.28f # Vidros fumê
  let ladderR  = 0.88f; let ladderG = 0.89f; let ladderB = 0.92f # Alumínio brilhante
  let strapR   = 0.96f; let strapG = 0.42f; let strapB = 0.05f # Cinta de catraca laranja

  # 1. Chassi e Carroceria Principal
  drawBox(0.0f, 0.52f, 0.0f, 1.54f, 0.55f, 3.65f, carBlueR, carBlueG, carBlueB)

  # 2. Cabine com Vidros e Colunas Giugiaro
  drawBox(0.0f, 1.02f, -0.22f, 1.38f, 0.50f, 2.10f, carBlueR, carBlueG, carBlueB)
  # Vidro Parabrisa dianteiro (inclinado)
  drawBox(0.0f, 0.98f, 0.76f, 1.32f, 0.40f, 0.22f, glassR, glassG, glassB)
  # Vidro Traseiro Reto
  drawBox(0.0f, 1.02f, -1.22f, 1.30f, 0.38f, 0.10f, glassR, glassG, glassB)
  # Vidros Laterais
  drawBox(0.66f, 1.02f, -0.22f, 0.10f, 0.38f, 1.85f, glassR, glassG, glassB)
  drawBox(-0.66f, 1.02f, -0.22f, 0.10f, 0.38f, 1.85f, glassR, glassG, glassB)

  # 3. Pára-choques Preto / Grafite Envolventes
  # Dianteiro
  drawBox(0.0f, 0.38f, 1.86f, 1.58f, 0.28f, 0.24f, plasticR, plasticG, plasticB)
  # Traseiro
  drawBox(0.0f, 0.42f, -1.86f, 1.58f, 0.32f, 0.24f, plasticR, plasticG, plasticB)
  # Frisos laterais de proteção
  drawBox(0.78f, 0.48f, 0.0f, 0.04f, 0.08f, 3.40f, plasticR, plasticG, plasticB)
  drawBox(-0.78f, 0.48f, 0.0f, 0.04f, 0.08f, 3.40f, plasticR, plasticG, plasticB)

  # 4. Faróis e Grade Frontal (As 5 Barras Diagonais da Fiat)
  # Faróis dianteiros
  drawBox(0.55f, 0.58f, 1.84f, 0.32f, 0.18f, 0.06f, 0.95f, 0.95f, 0.90f)
  drawBox(-0.55f, 0.58f, 1.84f, 0.32f, 0.18f, 0.06f, 0.95f, 0.95f, 0.90f)
  # Piscas âmbar nos cantos
  drawBox(0.72f, 0.58f, 1.83f, 0.10f, 0.17f, 0.06f, 0.95f, 0.58f, 0.08f)
  drawBox(-0.72f, 0.58f, 1.83f, 0.10f, 0.17f, 0.06f, 0.95f, 0.58f, 0.08f)
  # Grade frontal central
  drawBox(0.0f, 0.58f, 1.84f, 0.65f, 0.14f, 0.05f, 0.10f, 0.10f, 0.10f)

  # 5. Lanternas Traseiras Verticais
  drawBox(0.64f, 0.68f, -1.84f, 0.16f, 0.42f, 0.06f, 0.88f, 0.12f, 0.12f)
  drawBox(-0.64f, 0.68f, -1.84f, 0.16f, 0.42f, 0.06f, 0.88f, 0.12f, 0.12f)
  # Luz da ré e placa
  drawBox(0.0f, 0.45f, -1.85f, 0.38f, 0.14f, 0.04f, 0.90f, 0.90f, 0.90f)

  # ============================================================================
  # 6. A LENDÁRIA ESCADA NO TETO COM RACK E CINTAS
  # ============================================================================
  # Barras transversais do bagageiro de teto
  drawBox(0.0f, 1.30f, 0.45f, 1.34f, 0.04f, 0.06f, 0.15f, 0.15f, 0.15f)
  drawBox(0.0f, 1.30f, -0.65f, 1.34f, 0.04f, 0.06f, 0.15f, 0.15f, 0.15f)

  # Longarinas da Escada Extensível (2 Lances em Alumínio)
  drawBox(-0.24f, 1.36f, -0.05f, 0.06f, 0.08f, 3.20f, ladderR, ladderG, ladderB)
  drawBox(0.24f, 1.36f, -0.05f, 0.06f, 0.08f, 3.20f, ladderR, ladderG, ladderB)
  # Segundo lance superior
  drawBox(-0.21f, 1.44f, 0.15f, 0.05f, 0.07f, 2.90f, ladderR * 0.95f, ladderG * 0.95f, ladderB * 0.95f)
  drawBox(0.21f, 1.44f, 0.15f, 0.05f, 0.07f, 2.90f, ladderR * 0.95f, ladderG * 0.95f, ladderB * 0.95f)

  # Degraus da Escada (8 degraus estriados)
  for i in 0 .. 7:
    let z = -1.40f + float32(i) * 0.42f
    drawBox(0.0f, 1.36f, z, 0.44f, 0.04f, 0.04f, ladderR, ladderG, ladderB)
    drawBox(0.0f, 1.44f, z + 0.20f, 0.38f, 0.04f, 0.04f, ladderR, ladderG, ladderB)

  # Cintas de Fixação Laranja (Tie-Downs)
  drawBox(0.0f, 1.38f, 0.45f, 0.54f, 0.03f, 0.08f, strapR, strapG, strapB)
  drawBox(0.0f, 1.38f, -0.65f, 0.54f, 0.03f, 0.08f, strapR, strapG, strapB)
  # Fivelas pretas da catraca
  drawBox(0.28f, 1.39f, 0.45f, 0.07f, 0.06f, 0.09f, 0.1f, 0.1f, 0.1f)
  drawBox(0.28f, 1.39f, -0.65f, 0.07f, 0.06f, 0.09f, 0.1f, 0.1f, 0.1f)

  # ============================================================================
  # 7. As 4 Rodas Aro 13 (Giram com a Velocidade e Esterçam)
  # ============================================================================
  let wheelR = 0.28f; let wheelW = 0.20f
  let wheelPos = [
    (x: 0.76f,  z: 1.15f, isFront: true),
    (x: -0.76f, z: 1.15f, isFront: true),
    (x: 0.76f,  z: -1.15f, isFront: false),
    (x: -0.76f, z: -1.15f, isFront: false)
  ]

  for w in wheelPos:
    glPushMatrix()
    glTranslatef(w.x, wheelR, w.z)
    if w.isFront:
      glRotatef(steerAngle * 57.295f, 0, 1, 0)
    glRotatef(wheelRot * 57.295f, 1, 0, 0)
    # Pneu de Borracha Preta
    drawCylinderX(0.0f, 0.0f, 0.0f, wheelR, wheelW, 0.14f, 0.14f, 0.15f)
    # Calota Prata de Aço Aro 13
    drawCylinderX(0.0f, 0.0f, 0.0f, wheelR * 0.65f, wheelW + 0.01f, 0.78f, 0.80f, 0.82f)
    # Parafusos centrais
    drawBox(0.0f, 0.0f, 0.0f, wheelW + 0.02f, 0.08f, 0.08f, 0.2f, 0.2f, 0.2f)
    glPopMatrix()

  glPopMatrix()

# ------------------------------------------------------------------------------
# Circuit Generator: Serra do Lume (Catmull-Rom Spline Track)
# ------------------------------------------------------------------------------
type
  TrackNode = object
    pos, right, fwd: Vec3

var trackPoints: seq[TrackNode] = @[]

proc buildTrack() =
  let keypts = [
    v3(0, 0, 0), v3(40, 0, 80), v3(110, 2, 160), v3(210, 6, 210),
    v3(310, 10, 190), v3(380, 8, 110), v3(390, 4, 10), v3(340, 2, -90),
    v3(270, 0, -170), v3(180, 0, -220), v3(80, 2, -230), v3(-30, 4, -200),
    v3(-120, 6, -130), v3(-180, 8, -40), v3(-210, 6, 60), v3(-180, 3, 160),
    v3(-110, 1, 120), v3(-60, 0, 40)
  ]
  let n = keypts.len

  trackPoints.setLen(0)
  let steps = 400
  for i in 0 ..< steps:
    let tTotal = float32(i) / float32(steps) * float32(n)
    let idx = int(tTotal) mod n
    let u = tTotal - float32(int(tTotal))

    let p0 = keypts[(idx + n - 1) mod n]
    let p1 = keypts[idx]
    let p2 = keypts[(idx + 1) mod n]
    let p3 = keypts[(idx + 2) mod n]

    # Catmull-Rom interpolation
    let tt = u * u
    let ttt = tt * u
    let pos = (p1 * 2.0f + (p2 - p0) * u + (p0 * 2.0f - p1 * 5.0f + p2 * 4.0f - p3) * tt +
              (p1 * 3.0f - p0 - p2 * 3.0f + p3) * ttt) * 0.5f

    # Tangent
    let dpos = ((p2 - p0) + (p0 * 2.0f - p1 * 5.0f + p2 * 4.0f - p3) * (2.0f * u) +
               (p1 * 3.0f - p0 - p2 * 3.0f + p3) * (3.0f * tt)) * 0.5f

    let fwd = norm(dpos)
    let right = norm(cross(fwd, v3(0, 1, 0)))
    trackPoints.add(TrackNode(pos: pos, right: right, fwd: fwd))

proc drawTrackAndScenery() =
  let hw = 6.2f # Meia largura da pista (12.4m total)
  let curbW = 1.2f
  let grassW = 55.0f
  let count = trackPoints.len

  glDisable(GL_CULL_FACE)

  # 1. Asfalto Escuro com Linha Central Tracejada
  glBegin(GL_QUADS)
  for i in 0 ..< count:
    let p0 = trackPoints[i]
    let p1 = trackPoints[(i + 1) mod count]

    # Asfalto
    glColor3f(0.18f, 0.18f, 0.20f)
    glNormal3f(0, 1, 0)
    let aL0 = p0.pos - p0.right * hw
    let aR0 = p0.pos + p0.right * hw
    let aL1 = p1.pos - p1.right * hw
    let aR1 = p1.pos + p1.right * hw

    glVertex3f(aL0.x, aL0.y, aL0.z)
    glVertex3f(aL1.x, aL1.y, aL1.z)
    glVertex3f(aR1.x, aR1.y, aR1.z)
    glVertex3f(aR0.x, aR0.y, aR0.z)

    # Zebras Vermelhas e Brancas
    let isRed = (i div 4) mod 2 == 0
    if isRed: glColor3f(0.85f, 0.14f, 0.12f) else: glColor3f(0.95f, 0.95f, 0.95f)

    # Zebra Esquerda
    let cL0 = aL0 - p0.right * curbW + v3(0, 0.06f, 0)
    let cL1 = aL1 - p1.right * curbW + v3(0, 0.06f, 0)
    glVertex3f(cL0.x, cL0.y, cL0.z)
    glVertex3f(cL1.x, cL1.y, cL1.z)
    glVertex3f(aL1.x, aL1.y, aL1.z)
    glVertex3f(aL0.x, aL0.y, aL0.z)

    # Zebra Direita
    let cR0 = aR0 + p0.right * curbW + v3(0, 0.06f, 0)
    let cR1 = aR1 + p1.right * curbW + v3(0, 0.06f, 0)
    glVertex3f(aR0.x, aR0.y, aR0.z)
    glVertex3f(aR1.x, aR1.y, aR1.z)
    glVertex3f(cR1.x, cR1.y, cR1.z)
    glVertex3f(cR0.x, cR0.y, cR0.z)

    # Grama Verde
    glColor3f(0.20f, 0.48f, 0.22f)
    let gL0 = cL0 - p0.right * grassW - v3(0, 0.4f, 0)
    let gL1 = cL1 - p1.right * grassW - v3(0, 0.4f, 0)
    glVertex3f(gL0.x, gL0.y, gL0.z)
    glVertex3f(gL1.x, gL1.y, gL1.z)
    glVertex3f(cL1.x, cL1.y, cL1.z)
    glVertex3f(cL0.x, cL0.y, cL0.z)

    let gR0 = cR0 + p0.right * grassW - v3(0, 0.4f, 0)
    let gR1 = cR1 + p1.right * grassW - v3(0, 0.4f, 0)
    glVertex3f(cR0.x, cR0.y, cR0.z)
    glVertex3f(cR1.x, cR1.y, cR1.z)
    glVertex3f(gR1.x, gR1.y, gR1.z)
    glVertex3f(gR0.x, gR0.y, gR0.z)
  glEnd()

  # Árvores procedurais na beira da serra
  for i in countup(0, count - 1, 8):
    let p = trackPoints[i]
    let side = if i mod 16 == 0: 1.0f else: -1.0f
    let treePos = p.pos + p.right * ((hw + curbW + 9.0f) * side)
    # Tronco
    drawBox(treePos.x, treePos.y + 1.8f, treePos.z, 0.5f, 3.6f, 0.5f, 0.36f, 0.22f, 0.12f)
    # Copa de pinheiro
    drawBox(treePos.x, treePos.y + 4.5f, treePos.z, 3.2f, 3.2f, 3.2f, 0.14f, 0.42f, 0.18f)

# ------------------------------------------------------------------------------
# 2D Orthographic HUD (Velocímetro, Conta-Giro, Mapa e Marcha)
# ------------------------------------------------------------------------------
proc drawHUD(width, height: int32, speedKmh, rpm: float32, gear: int, carPos: Vec3) =
  glMatrixMode(GL_PROJECTION)
  glPushMatrix()
  glLoadIdentity()
  glOrtho(0, float64(width), float64(height), 0, -1, 1)

  glMatrixMode(GL_MODELVIEW)
  glPushMatrix()
  glLoadIdentity()

  glDisable(GL_LIGHTING)
  glDisable(GL_DEPTH_TEST)
  glEnable(GL_BLEND)
  glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA)

  # Fundo do Velocímetro (Painel Circular Inferior Direito)
  let cx = float32(width) - 140.0f
  let cy = float32(height) - 130.0f
  let rad = 95.0f

  glColor4f(0.08f, 0.10f, 0.12f, 0.85f)
  glBegin(GL_TRIANGLE_FAN)
  glVertex2f(cx, cy)
  for i in 0 .. 32:
    let a = float32(i) * 2.0f * PI / 32.0f
    glVertex2f(cx + cos(a) * rad, cy + sin(a) * rad)
  glEnd()

  # Arco de escala do velocímetro
  glLineWidth(4.0f)
  glBegin(GL_LINE_STRIP)
  for i in 0 .. 20:
    let angle = PI * 0.75f + float32(i) * (PI * 1.5f / 20.0f)
    if i < 15: glColor3f(0.2f, 0.8f, 0.4f) else: glColor3f(0.9f, 0.2f, 0.2f)
    glVertex2f(cx + cos(angle) * (rad - 12.0f), cy + sin(angle) * (rad - 12.0f))
  glEnd()

  # Ponteiro Vermelho do Velocímetro
  let speedAngle = PI * 0.75f + (clamp(speedKmh, 0.0f, 180.0f) / 180.0f) * (PI * 1.5f)
  glColor3f(1.0f, 0.2f, 0.1f)
  glLineWidth(3.0f)
  glBegin(GL_LINES)
  glVertex2f(cx, cy)
  glVertex2f(cx + cos(speedAngle) * (rad - 18.0f), cy + sin(speedAngle) * (rad - 18.0f))
  glEnd()

  # Barra de Conta-Giros / RPM
  let bx = cx - 70.0f; let by = cy + 50.0f; let bw = 140.0f; let bh = 12.0f
  glColor4f(0.1f, 0.1f, 0.1f, 0.9f)
  glBegin(GL_QUADS)
  glVertex2f(bx, by); glVertex2f(bx + bw, by); glVertex2f(bx + bw, by + bh); glVertex2f(bx, by + bh)
  glEnd()

  let fillRpm = (clamp(rpm, 800.0f, 7000.0f) - 800.0f) / (7000.0f - 800.0f)
  if fillRpm > 0.85f: glColor3f(0.95f, 0.15f, 0.15f) else: glColor3f(0.2f, 0.75f, 0.95f)
  glBegin(GL_QUADS)
  glVertex2f(bx, by); glVertex2f(bx + bw * fillRpm, by); glVertex2f(bx + bw * fillRpm, by + bh); glVertex2f(bx, by + bh)
  glEnd()

  # Minimapa do Circuito (Canto Inferior Esquerdo)
  let mx = 120.0f; let my = float32(height) - 120.0f; let mScale = 0.22f
  glColor4f(0.06f, 0.08f, 0.10f, 0.82f)
  glBegin(GL_QUADS)
  glVertex2f(mx - 95.0f, my - 95.0f); glVertex2f(mx + 95.0f, my - 95.0f)
  glVertex2f(mx + 95.0f, my + 95.0f); glVertex2f(mx - 95.0f, my + 95.0f)
  glEnd()

  glColor3f(0.55f, 0.58f, 0.62f)
  glLineWidth(2.0f)
  glBegin(GL_LINE_STRIP)
  for pt in trackPoints:
    glVertex2f(mx + pt.pos.x * mScale, my + pt.pos.z * mScale)
  glEnd()

  # Posição do Uno no Minimapa (Ponto Vermelho Piscante)
  glColor3f(1.0f, 0.2f, 0.1f)
  glPointSize(8.0f)
  glBegin(GL_LINES)
  let ux = mx + carPos.x * mScale; let uy = my + carPos.z * mScale
  glVertex2f(ux - 3, uy); glVertex2f(ux + 3, uy)
  glVertex2f(ux, uy - 3); glVertex2f(ux, uy + 3)
  glEnd()

  # Banner Superior de Título e Controles
  glColor4f(0.06f, 0.08f, 0.10f, 0.75f)
  glBegin(GL_QUADS)
  glVertex2f(20.0f, 15.0f); glVertex2f(440.0f, 15.0f); glVertex2f(440.0f, 65.0f); glVertex2f(20.0f, 65.0f)
  glEnd()

  glEnable(GL_DEPTH_TEST)
  glEnable(GL_LIGHTING)
  glDisable(GL_BLEND)

  glMatrixMode(GL_PROJECTION)
  glPopMatrix()
  glMatrixMode(GL_MODELVIEW)
  glPopMatrix()

# ------------------------------------------------------------------------------
# Input State & Physics Engine
# ------------------------------------------------------------------------------
var
  keyW, keyS, keyA, keyD, keySpace: bool
  carPos = v3(0.0f, 0.0f, 0.0f)
  carYaw = 0.0f
  carSpeed = 0.0f
  steerAngle = 0.0f
  wheelRot = 0.0f
  cameraMode = 0 # 0: Chase, 1: Hood/Ladder, 2: Free Orbit
  windowWidth: int32 = 1280
  windowHeight: int32 = 720
  isRunning = true

proc updatePhysics(dt: float32) =
  # Aceleração e Freio
  let maxSpeed = 46.0f # ~165 km/h para o Mille EP
  let accel = 18.0f
  let brake = 28.0f
  let friction = 4.2f

  if keyW:
    carSpeed += accel * dt
  elif keyS:
    if carSpeed > 1.0f:
      carSpeed -= brake * dt
    else:
      carSpeed -= (accel * 0.6f) * dt # Ré
  else:
    if carSpeed > 0.0f:
      carSpeed = max(0.0f, carSpeed - friction * dt)
    elif carSpeed < 0.0f:
      carSpeed = min(0.0f, carSpeed + friction * dt)

  carSpeed = clamp(carSpeed, -12.0f, maxSpeed)

  # Esterçamento com redução em alta velocidade
  let steerSpeed = 3.2f
  let maxSteer = 0.58f / (1.0f + abs(carSpeed) * 0.03f)

  if keyA:
    steerAngle = clamp(steerAngle + steerSpeed * dt, -maxSteer, maxSteer)
  elif keyD:
    steerAngle = clamp(steerAngle - steerSpeed * dt, -maxSteer, maxSteer)
  else:
    steerAngle *= max(0.0f, 1.0f - 8.0f * dt)

  # Drift com barra de espaço
  var driftFactor = 1.0f
  if keySpace and abs(carSpeed) > 4.0f:
    driftFactor = 2.4f
    carSpeed *= max(0.0f, 1.0f - 0.6f * dt)

  carYaw += (steerAngle * (carSpeed / 3.4f) * driftFactor) * dt

  # Atualiza posição do carro
  carPos.x += sin(carYaw) * carSpeed * dt
  carPos.z += cos(carYaw) * carSpeed * dt

  # Rotação das rodas
  wheelRot += (carSpeed / 0.28f) * dt

# ------------------------------------------------------------------------------
# Win32 Window Procedure
# ------------------------------------------------------------------------------
proc wndProc(hwnd: HWND, msg: uint32, wParam: WPARAM, lParam: LPARAM): LRESULT {.stdcall.} =
  case msg
  of WM_DESTROY:
    isRunning = false
    postQuitMessage(0)
    return 0
  of WM_SIZE:
    windowWidth = int32(lParam and 0xFFFF)
    windowHeight = int32((lParam shr 16) and 0xFFFF)
    return 0
  of WM_KEYDOWN:
    case wParam
    of 0x57, 0x26: keyW = true      # W ou Seta Cima
    of 0x53, 0x28: keyS = true      # S ou Seta Baixo
    of 0x41, 0x25: keyA = true      # A ou Seta Esquerda
    of 0x44, 0x27: keyD = true      # D ou Seta Direita
    of 0x20: keySpace = true        # Espaço (Drift)
    of 0x43:                        # C (Trocar Câmera)
      cameraMode = (cameraMode + 1) mod 3
    of 0x52:                        # R (Resetar Uno)
      carPos = v3(0, 0, 0)
      carSpeed = 0.0f
      carYaw = 0.0f
    of 0x1B:                        # Esc
      isRunning = false
      postQuitMessage(0)
    else: discard
    return 0
  of WM_KEYUP:
    case wParam
    of 0x57, 0x26: keyW = false
    of 0x53, 0x28: keyS = false
    of 0x41, 0x25: keyA = false
    of 0x44, 0x27: keyD = false
    of 0x20: keySpace = false
    else: discard
    return 0
  else:
    return defWindowProcW(hwnd, msg, wParam, lParam)

# ------------------------------------------------------------------------------
# Main Native Entry Point
# ------------------------------------------------------------------------------
proc main() =
  echo "=========================================================="
  echo "  FIAT UNO MILLE EP 1996 - SERRA DO LUME (DESKTOP NATIVO)"
  echo "  Motor 3D OpenGL Puro em Nim com Iluminacao e HUD"
  echo "=========================================================="

  buildTrack()
  carPos = trackPoints[0].pos
  carYaw = arctan2(trackPoints[0].fwd.x, trackPoints[0].fwd.z)

  let className = newWideCString("UnoMille3DWindowClass")
  let windowTitle = newWideCString("Uno com Escada - Serra do Lume (Nativo Desktop 3D)")

  var wc: WNDCLASSEXW
  wc.cbSize = uint32(sizeof(WNDCLASSEXW))
  wc.style = CS_HREDRAW or CS_VREDRAW or CS_OWNDC
  wc.lpfnWndProc = wndProc
  wc.hInstance = nil
  wc.hCursor = nil
  wc.lpszClassName = className

  if registerClassExW(addr wc) == 0:
    echo "[ERRO] Falha ao registrar classe da janela Win32."
    quit(1)

  let hwnd = createWindowExW(
    0,
    className,
    windowTitle,
    WS_OVERLAPPEDWINDOW or WS_VISIBLE,
    100, 80,
    1280, 720,
    nil, nil, nil, nil
  )

  if hwnd == nil:
    echo "[ERRO] Falha ao criar janela Win32."
    quit(1)

  discard showWindow(hwnd, SW_SHOW)
  discard updateWindow(hwnd)
  discard setForegroundWindow(hwnd)

  let hdc = getDC(hwnd)

  var pfd: PIXELFORMATDESCRIPTOR
  pfd.nSize = uint16(sizeof(PIXELFORMATDESCRIPTOR))
  pfd.nVersion = 1
  pfd.dwFlags = PFD_DRAW_TO_WINDOW or PFD_SUPPORT_OPENGL or PFD_DOUBLEBUFFER
  pfd.iPixelType = PFD_TYPE_RGBA
  pfd.cColorBits = 32
  pfd.cDepthBits = 24

  let pixelFormat = choosePixelFormat(hdc, addr pfd)
  discard setPixelFormat(hdc, pixelFormat, addr pfd)

  let hglrc = wglCreateContext(hdc)
  discard wglMakeCurrent(hdc, hglrc)

  # Configurações do OpenGL
  glEnable(GL_DEPTH_TEST)
  glShadeModel(GL_SMOOTH)
  glDisable(GL_CULL_FACE)

  # Iluminação Solar PBR
  glEnable(GL_LIGHTING)
  glEnable(GL_LIGHT0)
  glEnable(GL_LIGHT1)
  glEnable(GL_COLOR_MATERIAL)
  glColorMaterial(GL_FRONT_AND_BACK, GL_AMBIENT_AND_DIFFUSE)

  var sunPos = [0.6f, 0.85f, 0.45f, 0.0f]
  var sunDiff = [1.0f, 0.96f, 0.88f, 1.0f]
  var sunSpec = [0.8f, 0.8f, 0.8f, 1.0f]
  glLightfv(GL_LIGHT0, GL_POSITION, addr sunPos[0])
  glLightfv(GL_LIGHT0, GL_DIFFUSE, addr sunDiff[0])
  glLightfv(GL_LIGHT0, GL_SPECULAR, addr sunSpec[0])

  var skyDiff = [0.35f, 0.45f, 0.55f, 1.0f]
  var skyPos  = [-0.6f, 0.5f, -0.4f, 0.0f]
  glLightfv(GL_LIGHT1, GL_POSITION, addr skyPos[0])
  glLightfv(GL_LIGHT1, GL_DIFFUSE, addr skyDiff[0])

  var ambientLight = [0.32f, 0.35f, 0.38f, 1.0f]
  glLightModelfv(GL_LIGHT_MODEL_AMBIENT, addr ambientLight[0])

  # Efeito de Neblina da Serra
  glEnable(GL_FOG)
  glFogi(GL_FOG_MODE, int32(GL_LINEAR))
  glFogf(GL_FOG_START, 70.0f)
  glFogf(GL_FOG_END, 260.0f)
  var fogColor = [0.65f, 0.78f, 0.88f, 1.0f]
  glFogfv(GL_FOG_COLOR, addr fogColor[0])

  glClearColor(0.65f, 0.78f, 0.88f, 1.0f)

  echo "[Desktop] Janela nativa iniciada com sucesso!"
  echo "  Comandos: W/S acelera/freia | A/D esterca | Espaco: Drift | C: Camera | R: Reset"

  var msg: MSG
  var lastTime = epochTime()

  while isRunning:
    while peekMessageW(addr msg, nil, 0, 0, PM_REMOVE):
      if msg.message == 0x0012: # WM_QUIT
        isRunning = false
        break
      discard translateMessage(addr msg)
      discard dispatchMessageW(addr msg)

    let now = epochTime()
    let dt = float32(min(0.05, now - lastTime))
    lastTime = now

    updatePhysics(dt)

    # Render Frame
    glViewport(0, 0, windowWidth, windowHeight)
    glClear(GL_COLOR_BUFFER_BIT or GL_DEPTH_BUFFER_BIT)

    glMatrixMode(GL_PROJECTION)
    glLoadIdentity()
    let aspect = float64(windowWidth) / float64(max(1, windowHeight))
    gluPerspective(58.0, aspect, 0.5, 400.0)

    glMatrixMode(GL_MODELVIEW)
    glLoadIdentity()

    # Câmera Dinâmica
    if cameraMode == 0:
      # Perseguição Suave
      let camDist = 6.2f; let camH = 2.6f
      let camX = carPos.x - sin(carYaw) * camDist
      let camY = carPos.y + camH
      let camZ = carPos.z - cos(carYaw) * camDist
      gluLookAt(camX, camY, camZ, carPos.x, carPos.y + 0.9f, carPos.z, 0, 1, 0)
    elif cameraMode == 1:
      # Visão do Capô / Embaixo da Escada
      let camX = carPos.x + sin(carYaw) * 0.4f
      let camY = carPos.y + 1.25f
      let camZ = carPos.z + cos(carYaw) * 0.4f
      let lookX = carPos.x + sin(carYaw) * 12.0f
      let lookZ = carPos.z + cos(carYaw) * 12.0f
      gluLookAt(camX, camY, camZ, lookX, carPos.y + 1.1f, lookZ, 0, 1, 0)
    else:
      # Visão Aérea / TV
      gluLookAt(carPos.x + 12.0f, carPos.y + 14.0f, carPos.z + 12.0f, carPos.x, carPos.y, carPos.z, 0, 1, 0)

    # 1. Desenha Pista e Cenário
    drawTrackAndScenery()

    # 2. Desenha o Uno Mille
    glPushMatrix()
    glTranslatef(carPos.x, carPos.y, carPos.z)
    glRotatef(carYaw * 57.295f, 0, 1, 0)

    # Inclinação dinâmica da suspensão em curvas
    let roll = -steerAngle * (carSpeed / 12.0f) * 8.0f
    glRotatef(roll, 0, 0, 1)

    drawUnoMille(steerAngle, wheelRot)
    glPopMatrix()

    # 3. Desenha HUD 2D
    let speedKmh = abs(carSpeed) * 3.6f
    let rpm = 900.0f + (speedKmh / 160.0f) * 5800.0f
    let gear = int(min(5.0f, max(1.0f, speedKmh / 32.0f + 1.0f)))
    drawHUD(windowWidth, windowHeight, speedKmh, rpm, gear, carPos)

    discard swapBuffers(hdc)
    sleep(1)

  discard wglMakeCurrent(nil, nil)
  discard wglDeleteContext(hglrc)
  discard releaseDC(hwnd, hdc)

when isMainModule:
  main()
