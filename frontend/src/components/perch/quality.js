// Use the already downloaded study module as a passive bandwidth sample.
// Cached responses and stale entries cannot tell us about this connection.
export function sceneQuality(connection, resources, now) {
  if (connection?.saveData) return 0;
  const sample = resources.slice().reverse().find(entry =>
    /\/Study-[^/]+\.js$/.test(entry.name) && entry.transferSize > 0 &&
    entry.encodedBodySize > 100000 && now - entry.responseEnd < 30000 &&
    entry.responseEnd > entry.responseStart);
  const speed = sample
    ? sample.encodedBodySize * 0.008 / (sample.responseEnd - sample.responseStart)
    : connection?.downlink;
  if (!speed) return ['2g', 'slow-2g'].includes(connection?.effectiveType) ? 0 : 360;
  if (speed < 1) return 0;
  if (speed < 3) return 360;
  return speed < 8 ? 720 : 1080;
}
