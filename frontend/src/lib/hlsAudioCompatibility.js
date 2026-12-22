// MediaScraper advertises AAC and optional Dolby in one variant. hls.js
// checks every advertised codec before selecting the default audio track.
const dolbyTracks = new Map([
  ["E-AC-3 Surround", "ec-3"],
  ["AC-3 Surround", "ac-3"],
]);

function attributes(line) {
  const values = new Map();
  // Quoted attributes (including signed URLs and CODECS) can contain commas.
  for (const match of line.matchAll(/(?:^|,)([A-Z0-9-]+)=(?:"([^"]*)"|([^,]*))/g)) {
    values.set(match[1], match[2] ?? match[3]);
  }
  return values;
}

export function compatibleMaster(text, mediaSource) {
  if (!text.includes("#EXT-X-STREAM-INF:") || !text.includes('"AAC Stereo"') ||
      !mediaSource?.isTypeSupported?.('audio/mp4; codecs="mp4a.40.2"')) return text;

  const lines = text.split("\n");
  const audio = [];
  const stereoGroups = new Set();
  lines.forEach((line, index) => {
    if (!line.startsWith("#EXT-X-MEDIA:")) return;
    const attrs = attributes(line.trim().slice("#EXT-X-MEDIA:".length));
    const group = attrs.get("GROUP-ID");
    if (attrs.get("TYPE") !== "AUDIO" || !group || !attrs.get("URI")) return;
    const name = attrs.get("NAME");
    if (name === "AAC Stereo" && attrs.get("DEFAULT") === "YES") stereoGroups.add(group);
    const codec = dolbyTracks.get(name);
    if (codec && attrs.get("DEFAULT") !== "YES") audio.push({ index, group, codec });
  });

  const omit = new Set();
  const unsupported = new Map();
  for (const { index, group, codec } of audio) {
    if (!stereoGroups.has(group) || mediaSource.isTypeSupported('audio/mp4; codecs="' + codec + '"')) continue;
    omit.add(index);
    if (!unsupported.has(group)) unsupported.set(group, new Set());
    unsupported.get(group).add(codec);
  }
  if (!omit.size) return text;

  return lines.filter((_, index) => !omit.has(index)).map(line => {
    if (!line.startsWith("#EXT-X-STREAM-INF:")) return line;
    const attrs = attributes(line.trim().slice("#EXT-X-STREAM-INF:".length));
    const remove = unsupported.get(attrs.get("AUDIO"));
    if (!remove || !attrs.has("CODECS")) return line;
    const codecs = attrs.get("CODECS").split(",").map(c => c.trim());
    const kept = codecs.filter(c => !remove.has(c.toLowerCase()));
    if (kept.length === codecs.length) return line;
    return line.replace(/([:,])CODECS="[^"]*"/, '$1CODECS="' + kept.join(",") + '"');
  }).join("\n");
}
