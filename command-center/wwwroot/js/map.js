// Leaflet interop (Leaflet is loaded globally from CDN in index.html). ES module.
const COLORS = { critical: '#dc2626', high: '#f97316', medium: '#eab308', low: '#3b82f6' };
const UNIT_COLORS = { available: '#22c55e', dispatched: '#a855f7', offline: '#6b7280' };

let map = null;
let dotNet = null;
let layers = {};
let markers = {};
let showDetailsLink = true;
let picker = null;

function esc(s) {
  return String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

export function initMap(elementId, lat, lng, zoom, dotNetRef, allowDetails = true) {
  destroyMap();
  dotNet = dotNetRef ?? null;
  showDetailsLink = allowDetails;
  map = L.map(elementId, { zoomControl: true }).setView([lat, lng], zoom);
  L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
    maxZoom: 19,
    attribution: '&copy; OpenStreetMap contributors'
  }).addTo(map);
  const incidentLayer = typeof L.markerClusterGroup === 'function'
    ? L.markerClusterGroup({ maxClusterRadius: 45, chunkedLoading: true }).addTo(map)
    : L.layerGroup().addTo(map);
  layers = {
    incidents: incidentLayer,
    units: L.layerGroup().addTo(map),
    evac: L.layerGroup().addTo(map),
    lines: L.layerGroup().addTo(map)
  };
  markers = {};
  setTimeout(() => map && map.invalidateSize(), 200);
  map.on('popupopen', e => {
    const btn = e.popup.getElement()?.querySelector('[data-open-id]');
    if (btn && dotNet) {
      btn.addEventListener('click', () => dotNet.invokeMethodAsync('OnMarkerClicked', 'incident', btn.dataset.openId));
    }
  });
}

export function destroyMap() {
  if (map) { map.remove(); map = null; }
  layers = {}; markers = {}; dotNet = null;
}

function clearLayer(name, keyPrefix) {
  if (!layers[name]) return false;
  layers[name].clearLayers();
  for (const k of Object.keys(markers)) if (k.startsWith(keyPrefix)) delete markers[k];
  return true;
}

export function setIncidents(json) {
  if (!clearLayer('incidents', 'incident:')) return;
  for (const i of JSON.parse(json)) {
    const color = COLORS[i.priorityLabel] ?? COLORS.low;
    const m = L.circleMarker([i.lat, i.lng], {
      radius: 5 + (i.severity ?? 1) * 2, color: '#111827', weight: 1, fillColor: color, fillOpacity: 0.85
    });
    const link = showDetailsLink ? `<br><button data-open-id="${esc(i.id)}" style="margin-top:6px;background:#0284c7;color:#fff;border:none;border-radius:4px;padding:4px 10px;font-size:12px;font-weight:600;cursor:pointer">Open details</button>` : '';
    m.bindPopup(`<b>${esc(i.title)}</b><br>${esc(i.type)} · <b>${esc(i.priorityLabel)}</b><br>Status: ${esc(i.status)}${link}`);
    m.on('click', () => dotNet && dotNet.invokeMethodAsync('OnMarkerClicked', 'incident-select', i.id));
    m.addTo(layers.incidents);
    markers['incident:' + i.id] = m;
  }
}

export function setUnits(json) {
  if (!clearLayer('units', 'unit:')) return;
  for (const u of JSON.parse(json)) {
    const color = UNIT_COLORS[u.status] ?? '#6b7280';
    const icon = L.divIcon({
      className: '',
      html: `<div style="background:${color};width:16px;height:16px;border-radius:3px;border:2px solid #fff;box-shadow:0 0 3px #000"></div>`,
      iconSize: [16, 16]
    });
    const m = L.marker([u.lat, u.lng], { icon });
    m.bindPopup(`<b>${esc(u.name)}</b><br>${esc(u.agency ?? '')}<br>Status: ${esc(u.status)}<br>${esc((u.capability ?? []).join(', '))}`);
    m.addTo(layers.units);
    markers['unit:' + u.id] = m;
  }
}

export function setEvacCenters(json) {
  if (!clearLayer('evac', 'evac:')) return;
  for (const c of JSON.parse(json)) {
    const icon = L.divIcon({
      className: '',
      html: `<div style="background:#16a34a;color:#fff;width:22px;height:22px;border-radius:50%;border:2px solid #fff;display:flex;align-items:center;justify-content:center;font-size:12px;font-weight:700;box-shadow:0 0 3px #000">E</div>`,
      iconSize: [22, 22]
    });
    const m = L.marker([c.lat, c.lng], { icon });
    m.bindPopup(`<b>${esc(c.name)}</b><br>${esc(c.barangay ?? '')}<br>Occupancy: ${c.occupancy} / ${c.capacity}<br>Remaining: ${Math.max(c.capacity - c.occupancy, 0)}<br>Status: ${esc(c.status)}`);
    m.addTo(layers.evac);
    markers['evac:' + c.id] = m;
  }
}

export function setDispatchLines(json) {
  if (!clearLayer('lines', 'line:')) return;
  for (const l of JSON.parse(json)) {
    L.polyline([[l.unitLat, l.unitLng], [l.incidentLat, l.incidentLng]], {
      color: '#a855f7', weight: 3, dashArray: '8 8'
    }).addTo(layers.lines);
  }
}

export function setLayerVisible(name, visible) {
  const g = layers[name];
  if (!g || !map) return;
  if (visible) map.addLayer(g); else map.removeLayer(g);
}

export function flyTo(lat, lng, zoom = 15) {
  if (map) map.flyTo([lat, lng], zoom);
}

export function openPopup(id) {
  const m = markers['incident:' + id];
  if (m) m.openPopup();
}

export function pulseMarker(id) {
  const m = markers['incident:' + id];
  const el = m && m.getElement && m.getElement();
  if (!el) return;
  el.classList.add('marker-pulse');
  setTimeout(() => el.classList.remove('marker-pulse'), 6000);
}

// ---- Location picker (Report & Evac finder pages) ----
export function initPicker(elementId, dotNetRef, lat, lng, zoom = 12) {
  if (picker) { picker.map.remove(); picker = null; }
  const pm = L.map(elementId).setView([lat, lng], zoom);
  L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
    maxZoom: 19, attribution: '&copy; OpenStreetMap contributors'
  }).addTo(pm);
  picker = { map: pm, marker: null, ref: dotNetRef, evacLayer: L.layerGroup().addTo(pm) };
  pm.on('click', e => {
    placePicker(e.latlng.lat, e.latlng.lng);
    dotNetRef.invokeMethodAsync('OnLocationPicked', e.latlng.lat, e.latlng.lng);
  });
  setTimeout(() => pm.invalidateSize(), 200);
}

export function setPickerEvacCenters(json) {
  if (!picker || !picker.evacLayer) return;
  picker.evacLayer.clearLayers();
  for (const c of JSON.parse(json)) {
    const bg = c.status === 'open' ? '#16a34a' : c.status === 'full' ? '#dc2626' : '#64748b';
    const icon = L.divIcon({
      className: '',
      html: `<div style="background:${bg};color:#fff;width:22px;height:22px;border-radius:50%;border:2px solid #fff;display:flex;align-items:center;justify-content:center;font-size:12px;font-weight:700;box-shadow:0 0 3px #000">E</div>`,
      iconSize: [22, 22]
    });
    const m = L.marker([c.lat, c.lng], { icon });
    m.bindPopup(`<b>${esc(c.name)}</b><br>${esc(c.barangay ?? '')}<br>Occupancy: ${c.occupancy} / ${c.capacity}<br>Remaining: ${Math.max(c.capacity - c.occupancy, 0)}<br>Status: ${esc(c.status)}`);
    m.addTo(picker.evacLayer);
  }
}

function placePicker(lat, lng) {
  if (!picker) return;
  if (picker.marker) picker.marker.setLatLng([lat, lng]);
  else picker.marker = L.marker([lat, lng]).addTo(picker.map);
}

export function setPickerLocation(lat, lng) {
  if (!picker) return;
  placePicker(lat, lng);
  picker.map.setView([lat, lng], 14);
}

export function destroyPicker() {
  if (picker) { picker.map.remove(); picker = null; }
}

function geoErrorMessage(err) {
  if (!err) return 'Location unavailable. Click directly on the map to place a pin.';
  switch (err.code) {
    case 1: return 'Location permission denied. Allow location access in your browser/System Settings, or click directly on the map.';
    case 2: return 'Location unavailable on this device. Click directly on the map to place a pin.';
    case 3: return 'Location request timed out. Try again or click directly on the map.';
    default: return (err.message || 'Location unavailable') + ' — click directly on the map instead.';
  }
}

function requestPos(opts) {
  return new Promise((resolve, reject) => {
    navigator.geolocation.getCurrentPosition(
      p => resolve({ lat: p.coords.latitude, lng: p.coords.longitude }),
      err => reject(err),
      opts
    );
  });
}

export async function getLocation() {
  if (!navigator.geolocation) {
    throw new Error('Geolocation is not supported by this browser. Click directly on the map instead.');
  }
  if (typeof window !== 'undefined' && window.isSecureContext === false) {
    throw new Error('Browser geolocation requires HTTPS or localhost. Click directly on the map instead.');
  }
  try {
    // Fast Wi-Fi/network lookup first (reliable on macOS Safari & Chrome laptops)
    return await requestPos({ enableHighAccuracy: false, timeout: 8000, maximumAge: 60000 });
  } catch (firstErr) {
    if (firstErr && firstErr.code === 1) {
      throw new Error(geoErrorMessage(firstErr));
    }
    try {
      return await requestPos({ enableHighAccuracy: true, timeout: 12000, maximumAge: 60000 });
    } catch (secondErr) {
      throw new Error(geoErrorMessage(secondErr));
    }
  }
}
