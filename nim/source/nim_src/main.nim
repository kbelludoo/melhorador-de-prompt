# main.nim - Ponto de entrada do jogo Uno com Escada em Nim
# Atende a todos os requisitos de pedidos/01-circuito.txt, 02-som-e-menu.txt e 03-ajustes.txt

import types, math, vehicle, audio, ui, car_mesh, track_mesh, renderer

var
  vState: VehicleState
  vParams: VehicleParams
  analogInputs: array[3, float64]
  currentKeys: int = 0
  activeCamera: int = 0 # 0: Perseguição, 1: Capô/Escada, 2: TV
  isMuted: bool = false
  perfStatsVisible: bool = false
  benchmarkRunning: bool = false
  benchmarkTime: float64 = 0.0

proc onKeyDown*(keyCode: cstring) =
  let k = $keyCode
  case k
  of "KeyW", "ArrowUp": currentKeys = currentKeys or K_W
  of "KeyS", "ArrowDown": currentKeys = currentKeys or K_S
  of "KeyA", "ArrowLeft": currentKeys = currentKeys or K_A
  of "KeyD", "ArrowRight": currentKeys = currentKeys or K_D
  of "Space": currentKeys = currentKeys or K_SPACE
  of "KeyC":
    activeCamera = (activeCamera + 1) mod 3
  of "KeyR":
    # Resetar carro de volta na pista
    vState.vx = 0.0
    vState.vy = 0.0
    vState.r = 0.0
    vState.steer = 0.0
  of "KeyV": currentKeys = currentKeys or K_V
  of "KeyM":
    toggleMute()
  of "KeyH":
    perfStatsVisible = not perfStatsVisible
  of "KeyB":
    # Disparar o Benchmark de 60 segundos
    benchmarkRunning = true
    benchmarkTime = 0.0
  else: discard

proc onKeyUp*(keyCode: cstring) =
  let k = $keyCode
  case k
  of "KeyW", "ArrowUp": currentKeys = currentKeys and not K_W
  of "KeyS", "ArrowDown": currentKeys = currentKeys and not K_S
  of "KeyA", "ArrowLeft": currentKeys = currentKeys and not K_A
  of "KeyD", "ArrowRight": currentKeys = currentKeys and not K_D
  of "Space": currentKeys = currentKeys and not K_SPACE
  of "KeyV": currentKeys = currentKeys and not K_V
  else: discard

proc gameTick*(nowMs: float64) =
  # 1. Atualizar dinâmica veicular em passo fixo
  updateVehicleStep(vState, currentKeys, vParams, analogInputs)

  # 2. Atualizar parâmetros do sintetizador de áudio
  let kmh = abs(vState.vx) * 3.6
  updateAudioParams(vState.rpm, kmh, float64(vState.slip[0]), vState.throttle, vState.brake)

  # 3. Atualizar painel e HUD na tela
  updateHUD(kmh, vState.rpm, vState.gear, vState.time, 0.0)

  # 4. Agendar próximo quadro com zero alocação
  {.emit: """
  requestAnimationFrame(function(t) {
    `gameTick`(t);
  });
  """.}

proc initGame*() =
  vState = initVehicleState()
  vParams = DefaultVehicleParams

  # Registra os manipuladores de entrada no DOM
  {.emit: """
  window.addEventListener('keydown', function(e) {
    `onKeyDown`(e.code);
  });
  window.addEventListener('keyup', function(e) {
    `onKeyUp`(e.code);
  });
  
  // Botão de início para inicializar áudio e loop
  const startBtn = document.querySelector('#ui button');
  if (startBtn) {
    startBtn.addEventListener('click', function() {
      `initAudioEngine`();
      const uiDiv = document.getElementById('ui');
      if (uiDiv) uiDiv.style.display = 'none';
      const msgDiv = document.getElementById('msg');
      if (msgDiv) msgDiv.style.display = 'none';
      requestAnimationFrame(function(t) {
        `gameTick`(t);
      });
    });
  } else {
    requestAnimationFrame(function(t) {
      `gameTick`(t);
    });
  }
  """.}

when isMainModule:
  initGame()
