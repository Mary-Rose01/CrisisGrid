import { useEffect, useRef, useState } from 'react';
import L from 'leaflet';
import 'leaflet/dist/leaflet.css';
import { supabase } from '../lib/supabase';
import { getBrowserLocation } from '../lib/geo';
import { enqueueReport, getQueuedReports, syncQueuedReports } from '../lib/offlineQueue';
import { INCIDENT_TYPES, t, titleCase } from '../lib/i18n';

export default function ReportView({ lang, user, online }) {
  const pickerElRef = useRef(null);
  const pickerMapRef = useRef(null);
  const markerRef = useRef(null);

  const [type, setType] = useState('flood');
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [severity, setSeverity] = useState(3);
  const [affectedCount, setAffectedCount] = useState(0);
  const [hasVulnerable, setHasVulnerable] = useState(false);
  const [barangay, setBarangay] = useState('');
  const [coords, setCoords] = useState(null);

  const [busy, setBusy] = useState(false);
  const [locating, setLocating] = useState(false);
  const [error, setError] = useState(null);
  const [notice, setNotice] = useState(null);
  const [queued, setQueued] = useState(() => getQueuedReports());
  const [myReports, setMyReports] = useState([]);

  async function loadMyReports() {
    if (!user || !navigator.onLine) return;
    const { data } = await supabase
      .from('incidents')
      .select('id,title,type,priority_label,priority_score,status,created_at')
      .eq('reporter_id', user.id)
      .order('created_at', { ascending: false })
      .limit(20);
    if (data) setMyReports(data);
  }

  useEffect(() => {
    if (!pickerElRef.current) return;
    const map = L.map(pickerElRef.current).setView([10.3157, 123.8854], 12);
    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
      maxZoom: 19,
      attribution: '&copy; OpenStreetMap contributors',
    }).addTo(map);

    map.on('click', e => {
      const { lat, lng } = e.latlng;
      setCoords({ lat, lng });
      setError(null);
      if (markerRef.current) markerRef.current.setLatLng([lat, lng]);
      else markerRef.current = L.marker([lat, lng]).addTo(map);
    });

    pickerMapRef.current = map;
    return () => {
      map.remove();
      markerRef.current = null;
    };
  }, []);

  useEffect(() => {
    if (!user) return;
    loadMyReports();
    if (online && getQueuedReports().length > 0) {
      syncQueuedReports(supabase, user.id).then(res => {
        setQueued(getQueuedReports());
        if (res.synced > 0) {
          setNotice(`${res.synced} ${t(lang, 'syncedMsg')}`);
          loadMyReports();
        }
      });
    }
  }, [user, online]);

  async function handleUseLocation() {
    setError(null);
    setLocating(true);
    try {
      const { lat, lng } = await getBrowserLocation();
      setCoords({ lat, lng });
      if (pickerMapRef.current) {
        pickerMapRef.current.setView([lat, lng], 14);
        if (markerRef.current) markerRef.current.setLatLng([lat, lng]);
        else markerRef.current = L.marker([lat, lng]).addTo(pickerMapRef.current);
      }
    } catch (err) {
      setError(err.message);
    } finally {
      setLocating(false);
    }
  }

  async function handleSubmit(e) {
    e.preventDefault();
    setError(null);
    setNotice(null);
    if (!user) {
      setError(t(lang, 'signInPrompt'));
      return;
    }
    if (!title.trim()) {
      setError('Please enter a title.');
      return;
    }
    if (affectedCount < 0) {
      setError('People affected cannot be negative.');
      return;
    }
    if (!coords) {
      setError('Please tap the map or use GPS to set the location.');
      return;
    }

    const payload = {
      type,
      title: title.trim(),
      description: description.trim() || null,
      severity: Number(severity),
      affected_count: Number(affectedCount) || 0,
      has_vulnerable: hasVulnerable,
      barangay: barangay.trim() || null,
      lat: coords.lat,
      lng: coords.lng,
    };

    if (!navigator.onLine) {
      const next = enqueueReport(payload);
      setQueued(next);
      setNotice(t(lang, 'queuedSaved'));
      setTitle('');
      setDescription('');
      return;
    }

    setBusy(true);
    try {
      const { data, error: insErr } = await supabase
        .from('incidents')
        .insert({ ...payload, reporter_id: user.id, status: 'reported' })
        .select('priority_label,priority_score')
        .single();
      if (insErr) throw insErr;
      setNotice(`Report submitted! Computed priority: ${titleCase(data.priority_label)} (score ${data.priority_score}).`);
      setTitle('');
      setDescription('');
      await loadMyReports();
    } catch (err) {
      if (!navigator.onLine || String(err.message || '').toLowerCase().includes('fetch')) {
        const next = enqueueReport(payload);
        setQueued(next);
        setNotice(t(lang, 'queuedSaved'));
      } else {
        setError(err.message || 'Failed to submit report.');
      }
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="stack">
      {queued.length > 0 && (
        <div className="card card-amber row-between">
          <span>
            <strong>{queued.length}</strong> offline report(s) waiting to sync.
          </span>
          <button
            type="button"
            className="btn btn-ghost"
            disabled={!online || !user}
            onClick={async () => {
              const res = await syncQueuedReports(supabase, user.id);
              setQueued(getQueuedReports());
              if (res.synced > 0) {
                setNotice(`${res.synced} ${t(lang, 'syncedMsg')}`);
                loadMyReports();
              }
            }}
          >
            Sync now
          </button>
        </div>
      )}

      <form className="grid-2" onSubmit={handleSubmit}>
        <div className="card stack">
          <h2 className="h2">{t(lang, 'reportHeading')}</h2>

          <label className="field">
            <span>{t(lang, 'type')}</span>
            <select name="type" value={type} onChange={e => setType(e.target.value)}>
              {INCIDENT_TYPES.map(opt => (
                <option key={opt.value} value={opt.value}>
                  {lang === 'fil' ? opt.fil : opt.en}
                </option>
              ))}
            </select>
          </label>

          <label className="field">
            <span>{t(lang, 'title')}</span>
            <input name="title" value={title} onChange={e => setTitle(e.target.value)} required placeholder="e.g. Flood rising along Mabolo River" />
          </label>

          <label className="field">
            <span>{t(lang, 'description')}</span>
            <textarea name="description" rows={3} value={description} onChange={e => setDescription(e.target.value)} />
          </label>

          <label className="field">
            <span>{t(lang, 'severity')}: {severity} / 5</span>
            <input name="severity" type="range" min={1} max={5} value={severity} onChange={e => setSeverity(Number(e.target.value))} />
          </label>

          <label className="field">
            <span>{t(lang, 'affected')}</span>
            <input name="affectedCount" type="number" min={0} value={affectedCount} onChange={e => setAffectedCount(Number(e.target.value))} />
          </label>

          <label className="check-row">
            <input name="hasVulnerable" type="checkbox" checked={hasVulnerable} onChange={e => setHasVulnerable(e.target.checked)} />
            <span>{t(lang, 'vulnerable')}</span>
          </label>

          <label className="field">
            <span>{t(lang, 'barangay')}</span>
            <input name="barangay" value={barangay} onChange={e => setBarangay(e.target.value)} placeholder="e.g. Mabolo" />
          </label>
        </div>

        <div className="card stack">
          <span className="label">{t(lang, 'location')}</span>
          <div ref={pickerElRef} className="map-box" />
          <div className="row-between">
            <button type="button" className="btn btn-ghost" disabled={locating} onClick={handleUseLocation}>
              {locating ? t(lang, 'locating') : t(lang, 'useLocation')}
            </button>
            <span className="muted-xs">
              {coords ? `Pinned: ${coords.lat.toFixed(5)}, ${coords.lng.toFixed(5)}` : 'Tap map to set pin'}
            </span>
          </div>

          {error && <p className="alert-err" role="alert">{error}</p>}
          {notice && <p className="alert-ok">{notice}</p>}

          <button type="submit" className="btn btn-primary btn-lg" disabled={busy}>
            {busy ? t(lang, 'submitting') : t(lang, 'submit')}
          </button>
        </div>
      </form>

      {user && myReports.length > 0 && (
        <div className="card stack">
          <h2 className="h2">{t(lang, 'myReports')}</h2>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>Title</th>
                  <th>Type</th>
                  <th>Priority</th>
                  <th>Status</th>
                </tr>
              </thead>
              <tbody>
                {myReports.map(r => (
                  <tr key={r.id}>
                    <td>{r.title}</td>
                    <td>{titleCase(r.type)}</td>
                    <td><strong>{titleCase(r.priority_label)}</strong> ({r.priority_score})</td>
                    <td>{titleCase(r.status)}</td>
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
