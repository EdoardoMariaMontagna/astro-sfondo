// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Edoardo Maria Montagna

// Riquadro "Clima": riscaldamento globale secondo Copernicus C3S (ERA5), profilo giornaliero
// dell'anno, strisce del riscaldamento dal 1940 e legenda del livello mostrato sul globo.
import { PREINDUSTRIAL_OFFSET, PARIS_15, ANOMALY_SCALE, anomalyColor } from './clima.js';

const num = (x, d = 1) => x.toLocaleString('it-IT', { minimumFractionDigits: d, maximumFractionDigits: d });
const signed = (x, d = 1) => `${x > 0 ? '+' : x < 0 ? '−' : ''}${num(Math.abs(x), d)}`;
const fDay = new Intl.DateTimeFormat('it-IT', { day: 'numeric', month: 'long', timeZone: 'UTC' });
const fTime = new Intl.DateTimeFormat('it-IT', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
const dayLabel = (iso) => fDay.format(new Date(`${iso}T12:00:00Z`));

function sizedCanvas(canvas) {
  const dpr = window.devicePixelRatio || 1;
  const w = canvas.clientWidth, h = canvas.clientHeight;
  canvas.width = Math.round(w * dpr);
  canvas.height = Math.round(h * dpr);
  const g = canvas.getContext('2d');
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  g.clearRect(0, 0, w, h);
  return { g, w, h };
}

// Anomalia giornaliera sul 1991-2020: quest'anno in rosso, l'anno scorso in grigio,
// lo zero del periodo di riferimento e la soglia di 1,5 °C sul preindustriale
function drawProfile(canvas, s) {
  const { g, w, h } = sizedCanvas(canvas);
  const all = [...s.thisYear.points, ...s.prevYear.points].map((p) => p.anom);
  const lo = Math.min(-0.3, ...all) - 0.05, hi = Math.max(PARIS_15 + 0.15, ...all) + 0.05;
  const x = (doy) => ((doy - 1) / 365) * w;
  const y = (v) => h - ((v - lo) / (hi - lo)) * h;
  g.lineWidth = 1;
  g.strokeStyle = 'rgba(205, 214, 238, 0.25)';
  g.beginPath(); g.moveTo(0, y(0)); g.lineTo(w, y(0)); g.stroke();
  g.setLineDash([3, 3]);
  g.strokeStyle = 'rgba(255, 196, 120, 0.7)';
  g.beginPath(); g.moveTo(0, y(PARIS_15)); g.lineTo(w, y(PARIS_15)); g.stroke();
  g.setLineDash([]);
  const line = (pts, style, width) => {
    g.strokeStyle = style;
    g.lineWidth = width;
    g.beginPath();
    pts.forEach((p, i) => (i ? g.lineTo(x(p.doy), y(p.anom)) : g.moveTo(x(p.doy), y(p.anom))));
    g.stroke();
  };
  line(s.prevYear.points, 'rgba(205, 214, 238, 0.35)', 1);
  line(s.thisYear.points, 'rgba(255, 110, 90, 0.95)', 1.6);
  const p = s.thisYear.points.at(-1);
  g.fillStyle = '#ff6e5a';
  g.beginPath(); g.arc(x(p.doy), y(p.anom), 2.4, 0, Math.PI * 2); g.fill();
}

// "Warming stripes": una striscia per anno, colorata con la media annuale dell'anomalia
function drawStripes(canvas, stripes) {
  const { g, w, h } = sizedCanvas(canvas);
  const bw = w / stripes.length;
  stripes.forEach(({ anom }, i) => {
    const [r, gg, b] = anomalyColor((anom + 1) / 2); // da −1 a +1 °C sul 1991-2020
    g.fillStyle = `rgb(${r}, ${gg}, ${b})`;
    g.fillRect(Math.floor(i * bw), 0, Math.ceil(bw) + 1, h);
  });
}

function drawScale(canvas, colors) {
  const { g, w, h } = sizedCanvas(canvas);
  const grad = g.createLinearGradient(0, 0, w, 0);
  colors.forEach((c, i) => grad.addColorStop(i / (colors.length - 1), c));
  g.fillStyle = grad;
  g.fillRect(0, 0, w, h);
}

export function createClimatePanel(root, location) {
  root.innerHTML = `
    <h2>Clima · Copernicus</h2>
    <p class="dim">Temperatura media globale dell'aria</p>
    <p class="big" data-k="warming">—</p>
    <p class="dim" data-k="warmingDetail">Dati non ancora scaricati</p>
    <canvas class="profile" data-k="profile"></canvas>
    <div class="caption"><span data-k="years"></span><span style="color:#ffc478">‐ ‐ 1,5 °C</span><span>anomalia sul 1991-2020</span></div>
    <canvas class="stripes" data-k="stripes"></canvas>
    <div class="caption"><span data-k="stripesFrom"></span><span>riscaldamento globale</span><span data-k="stripesTo"></span></div>
    <div class="layer" data-k="layerBox" hidden>
      <p class="dim" data-k="layerTitle"></p>
      <p class="big" data-k="layerValue"></p>
      <p class="dim" data-k="layerExtra"></p>
      <canvas class="scale" data-k="scale"></canvas>
      <div class="caption"><span data-k="scaleMin"></span><span data-k="scaleMid"></span><span data-k="scaleMax"></span></div>
    </div>
    <p class="source" data-k="source">Copernicus Climate Change Service (C3S) · ERA5</p>`;
  const el = {};
  root.querySelectorAll('[data-k]').forEach((n) => { el[n.dataset.k] = n; });
  const set = (k, text) => { el[k].textContent = text; };
  let series = null;

  return {
    setSeries(s) {
      series = s;
      const { last } = s;
      set('warming', `${signed(last.anom + PREINDUSTRIAL_OFFSET, 2)} °C sul preindustriale`);
      set('warmingDetail', `${signed(last.anom, 2)} °C sul 1991-2020 · ${dayLabel(last.date)}${last.preliminary ? ' (provvisorio)' : ''}`);
      el.years.innerHTML = `<span style="color:#ff6e5a">${s.thisYear.year}</span> · ${s.prevYear.year}`;
      set('stripesFrom', String(s.stripes[0].year));
      set('stripesTo', String(s.stripes.at(-1).year));
      drawProfile(el.profile, s);
      drawStripes(el.stripes, s.stripes);
    },

    // kind: 'none', 't2m' oppure 'o3'; info con i valori o con un messaggio di errore
    setLayer(kind, info = {}) {
      el.layerBox.hidden = kind === 'none';
      if (kind === 'none') { set('source', 'Copernicus Climate Change Service (C3S) · ERA5'); return; }
      if (info.error) {
        set('layerTitle', kind === 't2m' ? 'Anomalia di temperatura' : 'Ozono totale');
        set('layerValue', '—');
        set('layerExtra', info.error);
        return;
      }
      if (kind === 't2m') {
        set('layerTitle', `Anomalia di temperatura · ${dayLabel(info.date)}`);
        set('layerValue', Number.isFinite(info.local) ? `${signed(info.local)} °C a ${location.name}` : '—');
        set('layerExtra', 'rispetto alla media 1991-2020 dello stesso giorno');
        set('scaleMin', `${signed(ANOMALY_SCALE.min, 0)} °C`);
        set('scaleMid', '0');
        set('scaleMax', `${signed(ANOMALY_SCALE.max, 0)} °C`);
        drawScale(el.scale, ANOMALY_SCALE.colors);
        set('source', 'Copernicus Climate Change Service (C3S) · ERA5 · Climate Pulse');
      } else {
        set('layerTitle', `Ozono totale · ${fTime.format(new Date(info.time))}`);
        set('layerValue', info.local ? `${info.local.lo}–${info.local.hi} DU su ${location.name}` : '—');
        const area = info.holeKm2 / 1e6;
        set('layerExtra', area >= 1
          ? `Buco dell'ozono: ${num(area)} milioni di km² (sotto 220 DU)`
          : "Buco dell'ozono antartico: assente (nessuna zona sotto 220 DU)");
        set('scaleMin', `${info.scale.min} DU`);
        set('scaleMid', `${(info.scale.min + info.scale.max) / 2}`);
        set('scaleMax', `${info.scale.max} DU`);
        drawScale(el.scale, info.scale.colors);
        set('source', 'Copernicus Atmosphere Monitoring Service (CAMS) · ECMWF');
      }
    },

    redraw() {
      if (series) { drawProfile(el.profile, series); drawStripes(el.stripes, series.stripes); }
    },
  };
}
