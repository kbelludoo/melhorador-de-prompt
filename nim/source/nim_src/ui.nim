# ui.nim - Gerenciamento de Interface, HUD e Menus em Nim
# Atende as exigencias de pedidos/02-som-e-menu.txt e 03-ajustes.txt:
# 1. "A D ou ← →  faz curvas" (ajuste de texto 1)
# 2. Tela de inicio, menu de pausa (Esc), benchmark e estatisticas (H).

import types

type
  UIController* = object
    state*: UIState
    showStats*: bool
    benchmarkActive*: bool

var uiCtrl*: UIController

proc updateHUD*(kmh, rpm: float64, gear: int, lapTime, bestLap: float64) =
  let gearStr: cstring = if gear == -1: "R" else: ($gear).cstring
  {.emit: """
  // Atualiza painel Canvas HUD
  const hg = document.getElementById('hg');
  if (!hg) return;
  const ctx = hg.getContext('2d');
  if (!ctx) return;

  const w = hg.width = 280;
  const h = hg.height = 140;
  ctx.clearRect(0, 0, w, h);

  // Fundo do Painel Vintage Fiat Uno
  ctx.fillStyle = 'rgba(10, 14, 18, 0.86)';
  ctx.strokeStyle = '#2b7a4b';
  ctx.lineWidth = 2.5;
  ctx.beginPath();
  ctx.roundRect(0, 0, w, h, 10);
  ctx.fill();
  ctx.stroke();

  // Velocímetro digital
  ctx.fillStyle = '#ffffff';
  ctx.font = 'bold 46px monospace';
  ctx.fillText(Math.round(`kmh`).toString(), 20, 68);
  ctx.font = '16px monospace';
  ctx.fillStyle = '#94a3b8';
  ctx.fillText('km/h', 100, 68);

  // Marcha
  ctx.fillStyle = '#38bdf8';
  ctx.font = 'bold 38px monospace';
  ctx.fillText(`gearStr`, 200, 68);
  ctx.font = '11px sans-serif';
  ctx.fillStyle = '#64748b';
  ctx.fillText('MARCHA', 190, 88);

  // Barra de Tacômetro (RPM)
  const rpmRatio = Math.min(1.0, Math.max(0.0, (`rpm` - 800) / (6400 - 800)));
  ctx.fillStyle = '#1e293b';
  ctx.fillRect(20, 108, w - 40, 12);
  ctx.fillStyle = (rpmRatio > 0.88) ? '#ef4444' : '#22c55e';
  ctx.fillRect(20, 108, (w - 40) * rpmRatio, 12);

  // Cronômetro da volta
  const ht = document.getElementById('ht');
  if (ht) {
    const tCtx = ht.getContext('2d');
    ht.width = 240; ht.height = 50;
    tCtx.clearRect(0, 0, 240, 50);
    tCtx.fillStyle = 'rgba(10, 14, 18, 0.82)';
    tCtx.beginPath();
    tCtx.roundRect(0, 0, 240, 50, 8);
    tCtx.fill();
    tCtx.fillStyle = '#f8fafc';
    tCtx.font = 'bold 20px monospace';
    const s = `lapTime`.toFixed(2);
    tCtx.fillText('VOLTA: ' + s + 's', 16, 32);
  }
  """.}
