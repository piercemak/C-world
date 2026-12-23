// Read-only preflight. Only run against a complete, verified local media copy.
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join } from 'node:path';
import sharp from 'sharp';

const [queue, target, candidate, source] = process.argv.slice(2);
const root = process.env.BIRDBRAIN_PHOTOS || join(homedir(), 'CworldMedia/Perch/v1/photos');
const digest = bytes => createHash('sha256').update(bytes).digest('hex');
const json = async path => JSON.parse(await readFile(path, 'utf8'));

// Horizontal and vertical intensity differences tolerate a resize or recompression.
// A near match requires inspection, and a non-match cannot prove uniqueness.
async function signature(bytes) {
  const pixels = await sharp(bytes).rotate().resize(9,9,{fit:'fill'}).greyscale().raw().toBuffer();
  const bits = [];
  for (let i=0; i<81; i++) {
    if (i%9 < 8) bits.push(pixels[i] < pixels[i+1]);
    if (i<72) bits.push(pixels[i] < pixels[i+9]);
  }
  return bits;
}
function identity(link) {
  const url = new URL(link);
  if (url.protocol !== 'https:') throw Error('Supply a direct HTTPS photo source.');
  const id = url.pathname.match(/^\/photos\/(\d+)(?:\/|$)/)?.[1];
  if (id && /(^|\.)inaturalist\.org$|^inaturalist-open-data\.s3\.amazonaws\.com$/.test(url.hostname)) return 'inat:' + id;
  return url.origin + url.pathname;
}

async function check() {
  if (!source) throw Error('Usage: node scripts/check-birdbrain-photo.mjs flags.json old.webp candidate.webp https://source/photo');
  const { birds } = await json(new URL('../src/components/perch/catalog.json', import.meta.url));
  const manifest = await json(new URL('../public/perch/media-v1.json', import.meta.url));
  const held = await json(new URL('../../docs/birdbrain-photo-review.json', import.meta.url));
  const flag = (await json(queue)).find(row => row.file === target);
  const bird = birds.find(b => b.id === flag?.species && b.photos.some(p => p.file === target));
  const archived = held.find(row => row.file === target);
  if (!bird && !archived) throw Error('Flag missing or no longer current. Export the latest review list.');
  const photos = birds.flatMap(b => b.photos);
  const bytes = await readFile(candidate);
  const hash = digest(bytes);
  const key = identity(source);
  if (held.some(p => p.sha256 === hash || (p.source && identity(p.source) === key)))
    throw Error('Candidate matches a quarantined photo or source.');
  const match = photos.find(p => manifest['photos/' + p.file] === hash || (p.source && identity(p.source) === key));
  if (match) throw Error('Duplicate file or source already in catalog: ' + match.file);
  const {width,height,format} = await sharp(bytes).metadata();
  if (format !== 'webp' || Math.max(width,height) < 1000 || Math.min(width,height) < 600)
    throw Error('Use a full-resolution WebP of at least 1000 × 600 (either orientation). Do not upscale.');
  const proposed = await signature(bytes);
  let closest = {distance: Infinity};
  let cursor = 0;
  async function scan() {
    while (cursor < photos.length) {
      const {file} = photos[cursor++];
      const data = await readFile(join(root, file));
      if (digest(data) !== manifest['photos/' + file]) throw Error('Local copy does not match manifest: ' + file);
      const bits = await signature(data);
      const distance = bits.reduce((n,v,i) => n + Number(v !== proposed[i]),0);
      if (distance < closest.distance) closest = {file,distance};
    }
  }
  await Promise.all(Array.from({length:4},scan));
  if (closest.distance <= 12) throw Error('Possible visual duplicate: ' + closest.file + '. Select a different image.');
  console.log({species: bird?.name ?? archived.species, reason: flag?.reason ?? archived.reason, target, source, hash, width, height, checked:photos.length, closest});
  console.log('Ready for human review. Verify identity, visibility, field marks, credit and license before publication.');
}
check().catch(error => { console.error(error.message); process.exitCode=1; });
