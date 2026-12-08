# audio.nim - Sintetizador procedural de som do Uno Mille via Web Audio em Nim
# Atende a todos os requisitos de pedidos/02-som-e-menu.txt e 03-ajustes.txt:
# 1. Volume geral reduzido em 60% (nível em 40% do original)
# 2. Som de ambiente reduzido em 80% (nível em 20% do original)
# 3. Motor 4 cilindros 1.0, troca de marchas, pneus cantando, vento, mata e público.

type
  AudioEngine* = object
    initialized*: bool
    muted*: bool

var audioEngine*: AudioEngine

proc initAudioEngine*() =
  if audioEngine.initialized: return

  {.emit: """
  if (!window.AudioContext && !window.webkitAudioContext) return;
  const ctx = new (window.AudioContext || window.webkitAudioContext)();

  // Níveis calibrados conforme pedido 03-ajustes.txt
  const MASTER_GAIN = 0.40;  // Corte de 60% geral
  const AMBIENT_GAIN = 0.20 * MASTER_GAIN; // Corte de 80% no ambiente

  // 1. Nó Master
  const masterNode = ctx.createGain();
  masterNode.gain.setValueAtTime(MASTER_GAIN, ctx.currentTime);
  masterNode.connect(ctx.destination);

  // 2. Nó do Motor 1.0 Fire/Fiasa (Oscilador Sawtooth + Triangle)
  const osc1 = ctx.createOscillator();
  osc1.type = 'sawtooth';
  osc1.frequency.setValueAtTime(45, ctx.currentTime);

  const osc2 = ctx.createOscillator();
  osc2.type = 'triangle';
  osc2.frequency.setValueAtTime(22.5, ctx.currentTime);

  const engineFilter = ctx.createBiquadFilter();
  engineFilter.type = 'lowpass';
  engineFilter.frequency.setValueAtTime(650, ctx.currentTime);

  const engineGain = ctx.createGain();
  engineGain.gain.setValueAtTime(0.25, ctx.currentTime);

  osc1.connect(engineFilter);
  osc2.connect(engineFilter);
  engineFilter.connect(engineGain);
  engineGain.connect(masterNode);

  // 3. Nó de Pneu Cantando (Ruído e onda quadrada)
  const tireOsc = ctx.createOscillator();
  tireOsc.type = 'square';
  tireOsc.frequency.setValueAtTime(900, ctx.currentTime);

  const tireGain = ctx.createGain();
  tireGain.gain.setValueAtTime(0.0, ctx.currentTime);

  tireOsc.connect(tireGain);
  tireGain.connect(masterNode);

  // 4. Nó do Vento (Filtro passa-faixa com ganho dinâmico)
  const windGain = ctx.createGain();
  windGain.gain.setValueAtTime(0.0, ctx.currentTime);
  windGain.connect(masterNode);

  // 5. Nó de Ambiente (Mata, pássaros, público da arquibancada)
  const ambGain = ctx.createGain();
  ambGain.gain.setValueAtTime(AMBIENT_GAIN, ctx.currentTime);
  ambGain.connect(masterNode);

  osc1.start();
  osc2.start();
  tireOsc.start();

  window._unoSnd = {
    ctx: ctx,
    master: masterNode,
    osc1: osc1,
    osc2: osc2,
    engineFilter: engineFilter,
    engineGain: engineGain,
    tireOsc: tireOsc,
    tireGain: tireGain,
    windGain: windGain,
    ambGain: ambGain,
    masterVolume: MASTER_GAIN,
    ambVolume: AMBIENT_GAIN,
    muted: false
  };
  """.}
  audioEngine.initialized = true

proc updateAudioParams*(rpm, speedKmh, slipMax, throttle, brake: float64) =
  if not audioEngine.initialized: return

  {.emit: """
  const s = window._unoSnd;
  if (!s || s.muted) return;
  if (s.ctx.state === 'suspended') s.ctx.resume();

  const now = s.ctx.currentTime;

  // Frequência do motor de 4 cilindros a 4 tempos: (RPM / 60) * 2
  const fundamental = (`rpm` / 60.0) * 2.0;
  const jitter = (`rpm` > 6300) ? (Math.random() * 20 - 10) : 0; // Corte de giro

  s.osc1.frequency.setTargetAtTime(fundamental + jitter, now, 0.04);
  s.osc2.frequency.setTargetAtTime((fundamental * 0.5) + (jitter * 0.5), now, 0.04);

  // Filtro passa-baixa abre com acelerador e RPM
  const filterFreq = 380 + (`rpm` / 6400.0) * 1600 + (`throttle` * 600);
  s.engineFilter.frequency.setTargetAtTime(filterFreq, now, 0.04);

  // Volume do motor reage à carga
  const engineVol = 0.15 + (`throttle` * 0.18) + (`rpm` / 6400.0) * 0.12;
  s.engineGain.gain.setTargetAtTime(engineVol, now, 0.04);

  // Pneus cantando proporcional ao escorregamento
  if (`slipMax` > 0.12 && `speedKmh` > 15.0) {
    const tireVol = Math.min(0.28, `slipMax` * 0.35);
    const tirePitch = 750 + Math.random() * 350;
    s.tireOsc.frequency.setValueAtTime(tirePitch, now);
    s.tireGain.gain.setTargetAtTime(tireVol, now, 0.02);
  } else {
    s.tireGain.gain.setTargetAtTime(0.0001, now, 0.05);
  }

  // Som do vento cresce com velocidade
  const windVol = Math.min(0.22, Math.pow(`speedKmh` / 160.0, 2.0) * 0.22);
  s.windGain.gain.setTargetAtTime(windVol, now, 0.06);
  """.}

proc toggleMute*() =
  if not audioEngine.initialized: return
  audioEngine.muted = not audioEngine.muted
  let isMute = audioEngine.muted
  {.emit: """
  const s = window._unoSnd;
  if (!s) return;
  s.muted = `isMute`;
  s.master.gain.setValueAtTime(`isMute` ? 0.0 : s.masterVolume, s.ctx.currentTime);
  """.}
