// Supabase Realtime WebSocket bridge for Blazor WASM.
// Subscribes to postgres_changes on operational tables and notifies .NET with debouncing.
let client = null;
let channel = null;
let debounceTimer = null;

export async function subscribe(url, anonKey, accessToken, tables, dotNetRef) {
  await unsubscribe();
  try {
    const sb = window.supabase;
    if (!sb || !sb.createClient) {
      await dotNetRef.invokeMethodAsync('OnRealtimeStatus', 'fallback');
      return;
    }
    client = sb.createClient(url, anonKey, {
      auth: { persistSession: false, autoRefreshToken: false },
      realtime: { params: { eventsPerSecond: 10 } }
    });
    if (accessToken) {
      client.realtime.setAuth(accessToken);
    }

    let ch = client.channel('crisisgrid-live');
    for (const table of tables) {
      ch = ch.on(
        'postgres_changes',
        { event: '*', schema: 'public', table },
        payload => {
          clearTimeout(debounceTimer);
          debounceTimer = setTimeout(() => {
            dotNetRef.invokeMethodAsync('OnRealtimeChange', payload.table ?? table);
          }, 250);
        }
      );
    }

    channel = ch.subscribe(status => {
      if (status === 'SUBSCRIBED') {
        dotNetRef.invokeMethodAsync('OnRealtimeStatus', 'connected');
      } else if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT' || status === 'CLOSED') {
        dotNetRef.invokeMethodAsync('OnRealtimeStatus', 'reconnecting');
      }
    });
  } catch (err) {
    console.warn('Realtime fallback to polling:', err);
    try { await dotNetRef.invokeMethodAsync('OnRealtimeStatus', 'fallback'); } catch { }
  }
}

export async function unsubscribe() {
  clearTimeout(debounceTimer);
  debounceTimer = null;
  if (client && channel) {
    try { await client.removeChannel(channel); } catch { }
  }
  channel = null;
  client = null;
}
