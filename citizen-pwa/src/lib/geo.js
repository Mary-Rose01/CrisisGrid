function requestPos(opts) {
  return new Promise((resolve, reject) => {
    navigator.geolocation.getCurrentPosition(
      p => resolve({ lat: p.coords.latitude, lng: p.coords.longitude }),
      err => reject(err),
      opts
    );
  });
}

function geoMessage(err) {
  if (!err) return 'Location unavailable — tap directly on the map instead.';
  if (err.code === 1) return 'Location permission denied — enable it in browser settings or tap directly on the map.';
  if (err.code === 2) return 'Device location unavailable — tap directly on the map to set a pin.';
  if (err.code === 3) return 'Location request timed out — try again or tap directly on the map.';
  return `${err.message || 'Location unavailable'} — tap directly on the map instead.`;
}

export async function getBrowserLocation() {
  if (!navigator.geolocation) throw new Error('Geolocation not supported — tap directly on the map.');
  if (window.isSecureContext === false) throw new Error('Geolocation requires HTTPS or localhost — tap directly on the map.');
  try {
    return await requestPos({ enableHighAccuracy: false, timeout: 8000, maximumAge: 60000 });
  } catch (e1) {
    if (e1?.code === 1) throw new Error(geoMessage(e1));
    try {
      return await requestPos({ enableHighAccuracy: true, timeout: 12000, maximumAge: 60000 });
    } catch (e2) {
      throw new Error(geoMessage(e2));
    }
  }
}

export function esc(s) {
  return String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
