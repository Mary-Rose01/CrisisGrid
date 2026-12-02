import { useEffect, useRef, useState } from 'react';
import L from 'leaflet';
import 'leaflet/dist/leaflet.css';
import { supabase } from '../lib/supabase';
import { esc, getBrowserLocation } from '../lib/geo';
import { t, titleCase } from '../lib/i18n';

const PRIORITY_COLORS = { critical: '#dc2626', high: '#f97316', medium: '#eab308', low: '#3b82f6' };

export default function PublicMapView({ lang }) {
  const mapElRef = useRef(null);
  const mapRef = useRef(null);
  const layersRef = useRef({ incidents: null, evac: null, pin: null });

  const [nearest, setNearest] = useState([]);
  const [rtStatus, setRtStatus] = useState('connecting');
  const [locating, setLocating] = useState(false);
  const [error, setError] = useState(null);

  async function findNearest(lat, lng) {
    setError(null);
    if (layersRef.current.pin && mapRef.current) {
      layersRef.current.pin.clearLayers();
      L.marker([lat, lng]).addTo(layersRef.current.pin);
    }
    const { data, error: rpcErr } = await supabase.rpc('nearest_open_evac_centers', {
      p_lat: lat,
      p_lng: lng,
      p_limit: 5,
    });
    if (rpcErr) setError(rpcErr.message);
    else setNearest(data ?? []);
  }

  async function refreshLayers() {
    if (!layersRef.current.incidents || !layersRef.current.evac) return;
    const [{ data: incs }, { data: evacs }] = await Promise.all([
      supabase.from('public_incidents').select('*'),
      supabase.from('evac_centers').select('id,name,barangay,lat,lng,capacity,occupancy,status'),
    ]);

    layersRef.current.incidents.clearLayers();
    for (const i of incs ?? []) {
      const color = PRIORITY_COLORS[i.priority_label] ?? PRIORITY_COLORS.low;
      L.circleMarker([i.lat, i.lng], {
        radius: 5 + (i.severity ?? 1) * 2,
        color: '#111827',
        weight: 1,
        fillColor: color,
        fillOpacity: 0.85,
      })
        .bindPopup(
          `<b>${esc(i.title)}</b><br>${esc(titleCase(i.type))} · <b>${esc(titleCase(i.priority_label))}</b><br>Status: ${esc(titleCase(i.status))}`
        )
        .addTo(layersRef.current.incidents);
    }

    layersRef.current.evac.clearLayers();
    for (const c of evacs ?? []) {
      const bg = c.status === 'open' ? '#16a34a' : c.status === 'full' ? '#dc2626' : '#64748b';
      const icon = L.divIcon({
        className: '',
        html: `<div style="background:${bg};color:#fff;width:22px;height:22px;border-radius:50%;border:2px solid #fff;display:flex;align-items:center;justify-content:center;font-size:12px;font-weight:700;box-shadow:0 0 3px #000">E</div>`,
        iconSize: [22, 22],
      });
      L.marker([c.lat, c.lng], { icon })
        .bindPopup(
          `<b>${esc(c.name)}</b><br>${esc(c.barangay ?? '')}<br>Occupancy: ${c.occupancy} / ${c.capacity}<br>Remaining: ${Math.max(c.capacity - c.occupancy, 0)}<br>Status: ${esc(titleCase(c.status))}`
        )
        .addTo(layersRef.current.evac);
    }
  }

  useEffect(() => {
    if (!mapElRef.current) return;
    const map = L.map(mapElRef.current).setView([10.3157, 123.8854], 12);
    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
      maxZoom: 19,
      attribution: '&copy; OpenStreetMap contributors',
    }).addTo(map);

    layersRef.current = {
      incidents: L.layerGroup().addTo(map),
      evac: L.layerGroup().addTo(map),
      pin: L.layerGroup().addTo(map),
    };
    mapRef.current = map;

    map.on('click', e => {
      findNearest(e.latlng.lat, e.latlng.lng);
    });

    refreshLayers();

    const channel = supabase
      .channel('citizen-public-live')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'incidents' }, refreshLayers)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'evac_centers' }, refreshLayers)
      .subscribe(status => {
        setRtStatus(status === 'SUBSCRIBED' ? 'connected' : 'syncing');
      });

    return () => {
      supabase.removeChannel(channel);
      map.remove();
    };
  }, []);

  async function handleUseLocation() {
    setError(null);
    setLocating(true);
    try {
      const { lat, lng } = await getBrowserLocation();
      mapRef.current?.setView([lat, lng], 14);
      await findNearest(lat, lng);
    } catch (err) {
      setError(err.message);
    } finally {
      setLocating(false);
    }
  }

  return (
    <div className="stack">
      <div className="banner">
        <span>{t(lang, 'banner')}</span>
        <span className="pill">
          <span className={`dot ${rtStatus === 'connected' ? 'dot-green' : 'dot-amber'}`} />
          {rtStatus === 'connected' ? 'Live' : 'Syncing'}
        </span>
      </div>

      <div className="card stack">
        <div className="row-between">
          <p className="muted">{t(lang, 'findEvac')}</p>
          <button type="button" className="btn btn-primary" disabled={locating} onClick={handleUseLocation}>
            {locating ? t(lang, 'locating') : t(lang, 'useLocation')}
          </button>
        </div>
        {error && <p className="alert-warn" role="alert">{error}</p>}
        <div ref={mapElRef} className="map-box map-tall" />
      </div>

      {nearest.length > 0 && (
        <div className="card stack">
          <h2 className="h2">{t(lang, 'nearestTitle')}</h2>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>Center</th>
                  <th>Distance</th>
                  <th>Remaining</th>
                  <th>Medical</th>
                </tr>
              </thead>
              <tbody>
                {nearest.map(c => (
                  <tr key={c.center_id}>
                    <td>
                      <strong>{c.name}</strong>
                      <div className="muted-xs">{c.barangay}</div>
                    </td>
                    <td className="text-sky">{c.distance_km} km</td>
                    <td>{c.remaining} / {c.capacity}</td>
                    <td>{c.has_medical ? 'Yes' : 'No'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}
    </div>
  );
}
