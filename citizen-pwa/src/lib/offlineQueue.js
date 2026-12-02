const QUEUE_KEY = 'crisisgrid_offline_report_queue_v1';

export function getQueuedReports() {
  try {
    const raw = localStorage.getItem(QUEUE_KEY);
    return raw ? JSON.parse(raw) : [];
  } catch {
    return [];
  }
}

export function enqueueReport(report) {
  const list = getQueuedReports();
  const item = { ...report, _queuedId: crypto.randomUUID(), _queuedAt: new Date().toISOString() };
  list.push(item);
  localStorage.setItem(QUEUE_KEY, JSON.stringify(list));
  return list;
}

export function removeQueuedReport(queuedId) {
  const next = getQueuedReports().filter(r => r._queuedId !== queuedId);
  localStorage.setItem(QUEUE_KEY, JSON.stringify(next));
  return next;
}

export async function syncQueuedReports(supabase, userId) {
  const queue = getQueuedReports();
  if (!queue.length || !userId || !navigator.onLine) return { synced: 0, remaining: queue.length };

  let synced = 0;
  for (const item of queue) {
    const { _queuedId, _queuedAt, ...payload } = item;
    const { error } = await supabase.from('incidents').insert({
      ...payload,
      reporter_id: userId,
      status: 'reported',
    });
    if (!error) {
      removeQueuedReport(_queuedId);
      synced += 1;
    }
  }
  return { synced, remaining: getQueuedReports().length };
}
