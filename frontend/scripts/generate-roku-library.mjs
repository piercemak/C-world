// Build only the public presentation layer. Playback and title availability stay on the API.
import { createHash } from 'node:crypto';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import sharp from 'sharp';
import { buildLibraryShows } from '../src/data/libraryShowsData.js';
import { VIDEO_PLAYER_SIDEBAR_ITEMS, VIDEO_PLAYER_CARD_ID_TO_SLUG } from '../src/data/videoPlayerCatalogData.js';
import { newMedia } from '../src/components/newMedia.js';

const publicDir = fileURLToPath(new URL('../public/', import.meta.url));
const out = path.resolve(process.argv[2] || fileURLToPath(new URL('../dist/roku/', import.meta.url)));
const mask = Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" width="384" height="384"><rect width="384" height="384" rx="29" fill="white"/></svg>');
async function exportImage(url, card) {
  const relative = decodeURIComponent(new URL(url, 'https://cearaworld.com').pathname).replace(/^\/+/, '');
  const file = path.resolve(publicDir, relative);
  if (!file.startsWith(publicDir)) throw Error('Invalid Roku artwork path');
  const source = await readFile(file);
  if (source.length > 128 * 1024 * 1024) throw Error('Oversized Roku artwork');
  // Large embedded SVG images need the same XML text allowance as Apple artwork.
  const image = sharp(source, { unlimited: true, limitInputPixels: 64000000 }).rotate();
  const data = await (card
    ? image.resize(384, 384).composite([{ input: mask, blend: 'dest-in' }]).png()
    : image.resize(1280, 720, {fit:'inside',withoutEnlargement:true}).jpeg({ quality: 88 })
  ).toBuffer();
  const name = createHash('sha256').update(data).digest('hex').slice(0,24) + (card ? '.png' : '.jpg');
  await writeFile(path.join(out, name), data);
  return name;
}

if (!process.env.TAURI_ENV_PLATFORM) {
  const catalog = JSON.parse(await readFile(path.join(publicDir, 'catalog-v1.json'), 'utf8'));
  const shows = buildLibraryShows({videoDataByShow:{}, generateSeasonVideos:()=>[]});
  const feed = {
    version: 1,
    order: VIDEO_PLAYER_SIDEBAR_ITEMS.map(item => VIDEO_PLAYER_CARD_ID_TO_SLUG[item.cardId]).filter(Boolean),
    newMedia: newMedia.map(({showSlug}) => ({id:showSlug})),
    cards: {}, details: {},
  };
  sharp.cache(false);
  sharp.concurrency(2);
  await mkdir(out, {recursive:true});
  for (const item of catalog.items) {
    for (const [kind, url] of [['cards',item.artwork.card],['details',shows[item.id]?.background]]) {
      if (!url) continue;
      try {
        feed[kind][item.id] = await exportImage(url, kind === 'cards');
      } catch (error) {
        console.warn('Roku fallback for', item.id, kind, error.message);
      }
    }
  }
  if (!Object.keys(feed.cards).length || !Object.keys(feed.details).length) throw Error('No Roku artwork exported');
  await writeFile(path.join(out, 'library.json'), JSON.stringify(feed));
  console.log('Roku library:', Object.keys(feed.cards).length, 'cards and', Object.keys(feed.details).length, 'covers for', catalog.items.length, 'titles');
}
