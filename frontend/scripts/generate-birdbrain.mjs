// One immutable document keeps native photos, annotations, atlas and hashes in sync.
import { createHash } from 'node:crypto';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const root = fileURLToPath(new URL('../', import.meta.url));
const json = async file => JSON.parse(await readFile(path.join(root, file), 'utf8'));
const catalog = await json('src/components/perch/catalog.json');
const atlas = await json('public/perch/atlas.json');
// Version 1 clients require this field even after Field Notes was retired.
const posts = [];
const media = await json('public/perch/media-v1.json');
const ids = new Set();
function checkMedia(key) {
  if (!/^[a-f0-9]{64}$/.test(media[key])) throw Error('Missing BirdBrain media digest for ' + key);
}
for (const bird of catalog.birds) {
  if (!bird.id || ids.has(bird.id) || !bird.photos.some(p => !p.detail_only)) throw Error('Invalid bird ' + bird.id);
  ids.add(bird.id);
  for (const photo of bird.photos) checkMedia('photos/' + photo.file);
}
for (const [id, track] of Object.entries(atlas.recordings)) {
  for (const clip of [track, ...(atlas.alternates?.[id] || [])]) checkMedia('clips/' + (clip.file || id) + '.m4a');
}
const bytes = Buffer.from(JSON.stringify({ version: 1, catalog, atlas, posts, media }));
if (bytes.length > 32 * 1024 * 1024) throw Error('BirdBrain exceeds the Apple v1 download limit');
const sha256 = createHash('sha256').update(bytes).digest('hex');
const out = process.argv[2] || path.join(root, 'dist/perch/apple-v1');
await mkdir(out, {recursive:true});
await writeFile(path.join(out, sha256 + '.json'), bytes);
await writeFile(path.join(out, 'latest.json'), JSON.stringify({sha256, size:bytes.length}));
console.log('BirdBrain Apple snapshot', sha256, ids.size, 'species', bytes.length, 'bytes');
