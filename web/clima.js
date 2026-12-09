// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Edoardo Maria Montagna

// Dati Copernicus scaricati dall'app nella cartella dati/:
// - serie giornaliera della temperatura media globale dell'aria ERA5 (Copernicus C3S, Climate Pulse)
// - mappa giornaliera dell'anomalia di temperatura ERA5, in formato "rg16" (valori a 16 bit)
// - ozono a colonna totale CAMS (Copernicus Atmosphere Monitoring Service) dal servizio WMS di ECMWF
// Qui si leggono, si decodificano e si trasformano in texture per il globo.
import * as THREE from './vendor/three.module.min.js';

// C3S: nel 1991-2020 l'aria al suolo era in media 0,88 °C più calda che nel 1850-1900
// (preindustriale). Esempio dai Global Climate Highlights 2024: +0,72 °C e +1,60 °C.
export const PREINDUSTRIAL_OFFSET = 0.88;
// Soglia di 1,5 °C dell'Accordo di Parigi, espressa come anomalia sul 1991-2020
export const PARIS_15 = 1.5 - PREINDUSTRIAL_OFFSET;

async function fetchOk(path) {
  const response = await fetch(path, { cache: 'no-store' });
  if (!response.ok) throw new Error(`${path}: ${response.status}`);
  return response;
}

const dayOfYear = (y, m, d) => (Date.UTC(y, m - 1, d) - Date.UTC(y, 0, 1)) / 86400000 + 1;

// ---------------------------------------------------------------- serie della temperatura globale
export async function loadSeries() {
  const text = await (await fetchOk('dati/t2m_globale.csv')).text();
  const byYear = new Map();
  let last = null;
  for (const line of text.split('\n')) {
    if (!line || line[0] === '#') continue;
    const [date, abs, , anom, status] = line.split(',');
    const value = Number(anom);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || !Number.isFinite(value)) continue; // intestazione
    const [y, m, d] = date.split('-').map(Number);
    if (!byYear.has(y)) byYear.set(y, []);
    byYear.get(y).push({ doy: dayOfYear(y, m, d), anom: value });
    last = { date, year: y, abs: Number(abs), anom: value, preliminary: (status || '').trim() !== 'FINAL' };
  }
  if (!last) throw new Error('serie vuota');
  const mean = (pts) => pts.reduce((s, p) => s + p.anom, 0) / pts.length;
  // medie annuali solo per gli anni completi
  const stripes = [...byYear].filter(([y, pts]) => y < last.year && pts.length >= 360)
    .map(([year, pts]) => ({ year, anom: mean(pts) }));
  const record = stripes.reduce((a, b) => (b.anom > a.anom ? b : a), stripes[0]);
  return {
    last,
    thisYear: { year: last.year, points: byYear.get(last.year), mean: mean(byYear.get(last.year)) },
    prevYear: { year: last.year - 1, points: byYear.get(last.year - 1) || [] },
    stripes,
    record,
  };
}

// ---------------------------------------------------------------- lettura dei pixel di un'immagine
async function imagePixels(path) {
  const blob = await (await fetchOk(path)).blob();
  let bitmap;
  try {
    // i valori sono codificati nei colori: nessuna conversione di colore né alfa premoltiplicato
    bitmap = await createImageBitmap(blob, { premultiplyAlpha: 'none', colorSpaceConversion: 'none' });
  } catch {
    bitmap = await createImageBitmap(blob);
  }
  const canvas = document.createElement('canvas');
  canvas.width = bitmap.width;
  canvas.height = bitmap.height;
  const g = canvas.getContext('2d', { willReadFrequently: true });
  g.drawImage(bitmap, 0, 0);
  bitmap.close?.();
  return { data: g.getImageData(0, 0, canvas.width, canvas.height).data, width: canvas.width, height: canvas.height };
}

// ---------------------------------------------------------------- anomalia di temperatura (rg16)
// Riga 0: intestazione di 32 byte nel canale rosso ("RG", versione, bit, minimo, massimo, nodata,
// longitudine iniziale, unità, controllo XOR). Righe successive: valore = R·256 + G, blu > 127 = nessun dato.
export async function loadAnomaly() {
  const { data, width, height } = await imagePixels('dati/t2m_anomalia.webp');
  const h = new Uint8Array(32);
  for (let i = 0; i < 32; i++) h[i] = data[i * 4];
  let xor = 0;
  for (let i = 0; i < 31; i++) xor ^= h[i];
  if (h[0] !== 82 || h[1] !== 71 || h[2] !== 2 || xor !== h[31]) throw new Error('rg16: intestazione non valida');
  const dv = new DataView(h.buffer);
  const bits = h[3], vmin = dv.getFloat32(4, false), vmax = dv.getFloat32(8, false), lon0 = dv.getFloat32(13, false);
  const rows = height - 1, step = 1 << (16 - bits), scale = (vmax - vmin) / 65536;
  const values = new Float32Array(width * rows);
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < width; c++) {
      const k = ((r + 1) * width + c) * 4;
      values[r * width + c] = data[k + 2] > 127 ? NaN : vmin + (data[k] * 256 + data[k + 1] + step / 2) * scale;
    }
  }
  const day = (await (await fetchOk('dati/t2m.data')).text()).trim(); // AAAAMMGG
  return { width, rows, lon0, values, date: `${day.slice(0, 4)}-${day.slice(4, 6)}-${day.slice(6, 8)}` };
}

export function anomalyAt(grid, lat, lon) {
  const dx = 360 / grid.width;
  const col = Math.floor(((((lon - (grid.lon0 - dx / 2)) % 360) + 360) % 360) / dx) % grid.width;
  const row = Math.min(grid.rows - 1, Math.max(0, Math.round((90 - lat) / (180 / (grid.rows - 1)))));
  return grid.values[row * grid.width + col];
}

// ---------------------------------------------------------------- ozono CAMS
// Colori delle 18 classi della legenda CAMS (sh_all_tco3) e relativi intervalli in Dobson
const OZONE_CLASSES = [
  [[0, 0, 0], 100, 125], [[0, 0, 102], 125, 150], [[0, 0, 255], 150, 175], [[0, 128, 255], 175, 200],
  [[115, 163, 255], 200, 220], [[0, 255, 255], 220, 240], [[0, 255, 128], 240, 260], [[128, 255, 0], 260, 280],
  [[218, 255, 0], 280, 300], [[255, 255, 0], 300, 320], [[255, 218, 0], 320, 340], [[255, 176, 0], 340, 360],
  [[255, 128, 0], 360, 380], [[255, 79, 0], 380, 400], [[255, 0, 0], 400, 425], [[153, 21, 7], 425, 450],
  [[104, 16, 0], 450, 475], [[81, 2, 0], 475, 500],
];
export const OZONE_HOLE_DU = 220; // definizione convenzionale del buco dell'ozono

export async function loadOzone() {
  const { data, width, height } = await imagePixels('dati/ozono.png');
  const cls = new Int8Array(width * height).fill(-1);
  const cache = new Map();
  for (let i = 0; i < width * height; i++) {
    const k = i * 4;
    if (data[k + 3] < 128) continue;
    const key = (data[k] << 16) | (data[k + 1] << 8) | data[k + 2];
    let c = cache.get(key);
    if (c === undefined) {
      let best = -1, bestD = 90; // oltre questa distanza è un bordo o una linea, non una classe
      OZONE_CLASSES.forEach(([rgb], j) => {
        const d = Math.abs(rgb[0] - data[k]) + Math.abs(rgb[1] - data[k + 1]) + Math.abs(rgb[2] - data[k + 2]);
        if (d < bestD) { bestD = d; best = j; }
      });
      cache.set(key, (c = best));
    }
    cls[i] = c;
  }
  // bordi tra le fasce di colore e linee della mappa: prendono la classe del pixel accanto
  for (let i = 0; i < width * height; i++) {
    if (cls[i] < 0 && data[i * 4 + 3] >= 128) cls[i] = i % width > 0 ? cls[i - 1] : cls[i + 1];
  }
  const time = (await (await fetchOk('dati/ozono.ora')).text()).trim();
  return { width, height, cls, time };
}

export function ozoneAt(oz, lat, lon) {
  const col = Math.min(oz.width - 1, Math.floor(((lon + 180) / 360) * oz.width));
  const row = Math.min(oz.height - 1, Math.floor(((90 - lat) / 180) * oz.height));
  const c = oz.cls[row * oz.width + col];
  return c < 0 ? null : { lo: OZONE_CLASSES[c][1], hi: OZONE_CLASSES[c][2] };
}

// Area del buco dell'ozono: celle a sud di 40°S sotto 220 DU, pesate per la loro superficie
export function ozoneHole(oz) {
  const R = 6371, dlat = Math.PI / oz.height, dlon = (2 * Math.PI) / oz.width;
  let area = 0;
  for (let r = 0; r < oz.height; r++) {
    const lat = 90 - ((r + 0.5) * 180) / oz.height;
    if (lat > -40) continue;
    const cell = R * R * Math.cos((lat * Math.PI) / 180) * dlat * dlon;
    for (let c = 0; c < oz.width; c++) {
      const k = oz.cls[r * oz.width + c];
      if (k >= 0 && OZONE_CLASSES[k][2] <= OZONE_HOLE_DU) area += cell;
    }
  }
  return area;
}

// ---------------------------------------------------------------- scale di colori e texture
function palette(hexes) {
  const rgb = hexes.map((h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16)));
  return (t) => {
    const x = Math.min(1, Math.max(0, t)) * (rgb.length - 1);
    const i = Math.min(rgb.length - 2, Math.floor(x)), f = x - i;
    return rgb[i].map((v, j) => Math.round(v + (rgb[i + 1][j] - v) * f));
  };
}

// Divergente blu-bianco-rosso (ColorBrewer RdBu), leggibile anche da chi non distingue rosso e verde
export const ANOMALY_SCALE = {
  min: -10, max: 10, unit: '°C',
  colors: ['#053061', '#2166ac', '#4393c3', '#92c5de', '#d1e5f0', '#f7f7f7', '#fddbc7', '#f4a582', '#d6604d', '#b2182b', '#67001f'],
};
// Sequenziale viridis: il buco dell'ozono è viola scuro, i valori alti gialli
export const OZONE_SCALE = {
  min: 150, max: 450, unit: 'DU',
  colors: ['#440154', '#472d7b', '#3b528b', '#2c728e', '#21918c', '#28ae80', '#5ec962', '#addc30', '#fde725'],
};
export const anomalyColor = palette(ANOMALY_SCALE.colors);
export const ozoneColor = palette(OZONE_SCALE.colors);

function canvasTexture(width, height, fill) {
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  const g = canvas.getContext('2d');
  const img = g.createImageData(width, height);
  fill(img.data);
  g.putImageData(img, 0, 0);
  const t = new THREE.CanvasTexture(canvas);
  t.colorSpace = THREE.SRGBColorSpace;
  t.wrapS = THREE.RepeatWrapping;
  return t;
}

// La mappa ERA5 parte dal meridiano lon0 (0°): la si ruota perché la colonna 0 sia a 180°W, come le altre texture
export function anomalyTexture(grid) {
  const { width: w, rows: h, lon0 } = grid, dx = 360 / w;
  return canvasTexture(w, h, (out) => {
    for (let r = 0; r < h; r++) {
      for (let i = 0; i < w; i++) {
        const c = ((Math.round((-180 + i * dx - lon0) / dx) % w) + w) % w;
        const v = grid.values[r * w + c], k = (r * w + i) * 4;
        if (Number.isNaN(v)) continue;
        const [R, G, B] = anomalyColor((v - ANOMALY_SCALE.min) / (ANOMALY_SCALE.max - ANOMALY_SCALE.min));
        out[k] = R; out[k + 1] = G; out[k + 2] = B; out[k + 3] = 255;
      }
    }
  });
}

export function ozoneTexture(oz) {
  const mid = OZONE_CLASSES.map(([, lo, hi]) => ozoneColor(((lo + hi) / 2 - OZONE_SCALE.min) / (OZONE_SCALE.max - OZONE_SCALE.min)));
  return canvasTexture(oz.width, oz.height, (out) => {
    for (let i = 0; i < oz.width * oz.height; i++) {
      const c = oz.cls[i];
      if (c < 0) continue;
      const k = i * 4;
      out[k] = mid[c][0]; out[k + 1] = mid[c][1]; out[k + 2] = mid[c][2]; out[k + 3] = 255;
    }
  });
}
