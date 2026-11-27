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
  layers = {
    incidents: L.layerGroup().addTo(map),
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
    const link = showDetailsLink ? `<br><button data-open-id="${esc(i.id)}" style="color:#2563eb;text-decoration:underline">Open details</button>` : '';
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

// ---- Location picker (Report page) ----
export function initPicker(elementId, dotNetRef, lat, lng, zoom = 12) {
  if (picker) { picker.map.remove(); picker = null; }
  const pm = L.map(elementId).setView([lat, lng], zoom);
  L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
    maxZoom: 19, attribution: '&copy; OpenStreetMap contributors'
  }).addTo(pm);
  picker = { map: pm, marker: null, ref: dotNetRef };
  pm.on('click', e => {
    placePicker(e.latlng.lat, e.latlng.lng);
    dotNetRef.invokeMethodAsync('OnLocationPicked', e.latlng.lat, e.latlng.lng);
  });
  setTimeout(() => pm.invalidateSize(), 200);
}

function placePicker(lat, lng) {
  if (!picker) return;
  if (picker.marker) picker.marker.setLatLng([lat, lng]);
  else picker.marker = L.marker([lat, lng]).addTo(picker.map);
}

export function setPickerLocation(lat, lng) {
  if (!picker) return;
  placePicker(lat, lng);
  picker.map.setView([lat, lng], 15);
}

export function destroyPicker() {
  if (picker) { picker.map.remove(); picker = null; }
}

export function getLocation() {
  return new Promise((resolve, reject) => {
    if (!navigator.geolocation) { reject('Geolocation not supported'); return; }
    navigator.geolocation.getCurrentPosition(
      p => resolve({ lat: p.coords.latitude, lng: p.coords.longitude }),
      err => reject(err.message || 'Location unavailable'),
      { enableHighAccuracy: true, timeout: 10000 });
  });
}
