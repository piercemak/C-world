import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { question, regionalBirds } from '../src/components/perch/quiz.js';

const {birds, groups} = JSON.parse(readFileSync(new URL('../src/components/perch/catalog.json', import.meta.url)));

const media = JSON.parse(readFileSync(new URL('../public/perch/media-v1.json', import.meta.url)));
test('every original group and gallery is playable without the Perch API', () => {
  assert.equal(birds.length, 800);
  assert.equal(new Set(birds.map(b => b.id)).size, 800);
  assert.equal(groups.length, 57);
  for (const group of groups) {
    const groupBirds = birds.filter(b => b.groupId === group.id);
    assert.equal(groupBirds.length, group.species_count);
    for (const difficulty of ['normal', 'easy']) {
      for (let imageCount = 1; imageCount <= 5; imageCount++) {
        const card = question(birds, {selectedGroups:[group.id], difficulty, imageCount}, groupBirds[0].id);
        assert.equal(card.bird.groupId, group.id);
        if (groupBirds.length > 1) assert.notEqual(card.bird.id, groupBirds[0].id);
        assert.equal(card.photos.length, imageCount);
        assert.equal(new Set(card.options).size, 4);
        assert.ok(card.options.includes(card.bird));
        if (difficulty === 'normal') {
          assert.equal(card.options.filter(o => o.groupId === group.id).length, Math.min(4, groupBirds.length));
        }
      }
    }
  }
  for (const bird of birds) {
    assert.equal(bird.photos.length, 5);
    for (const photo of bird.photos) {
      assert.match(photo.file, /^[a-f0-9]+\.webp$/);
      assert.match(media['photos/' + photo.file], /^[a-f0-9]{64}$/);
    }
  }
});

test('the regional atlas has four seasons, map geometry and credited media', () => {
  for (const folder of ['photos', 'clips']) {
    assert.ok(!existsSync(new URL('../public/perch/' + folder, import.meta.url)), 'Keep ' + folder + ' outside the app bundle');
  }
  const resource = path => readFileSync(new URL('../public/perch/' + path, import.meta.url));
  const atlas = JSON.parse(resource('atlas.json'));
  const shapes = new Set(JSON.parse(resource('globe.json')).map(shape => shape.id));
  const ids = new Set(birds.map(bird => bird.id));
  assert.ok(atlas.regions.length >= 57);
  for (const region of atlas.regions) {
    assert.ok(shapes.has(region.id), region.name);
    for (const season of [3, 6, 9, 12]) {
      const list = region.periods[season];
      assert.ok(list.length >= 2 && list.every(id => ids.has(id)));
      assert.equal(new Set(list).size, list.length);
    }
  }
  const tracks = new Set();
  for (const [id, main] of Object.entries(atlas.recordings)) {
    assert.ok(ids.has(id));
    for (const track of [main, ...(atlas.alternates[id] ?? [])]) {
      assert.ok(track.artist && track.license && track.source && track.terms);
      const name = track.file ?? id;
      assert.ok(!tracks.has(name));
      tracks.add(name);
      assert.match(media['clips/' + name + '.m4a'], /^[a-f0-9]{64}$/);
    }
  }
  assert.ok(tracks.size >= 340);
  const photos = birds.flatMap(bird => bird.photos);
  assert.equal(new Set(photos.map(photo => photo.file)).size, photos.length);
  assert.equal(Object.keys(media).length, photos.length + tracks.size);
  const additions = photos.filter(photo => photo.source);
  assert.ok(additions.length >= 1980);
  for (const photo of additions) {
    assert.ok(photo.photographer && ['cc0', 'cc-by', 'cc-by-sa'].includes(photo.license));
  }
});

test('practice uses seasonal local birds for both answers and alternatives', () => {
  const { regions } = JSON.parse(readFileSync(new URL('../public/perch/atlas.json', import.meta.url)));
  assert.equal(regionalBirds(birds, null), birds);
  for (const region of regions) {
    for (const [month, period] of [[1,12], [3,3], [6,6], [9,9], [12,12]]) {
      const pool = regionalBirds(birds, region, new Date(2026, month - 1, 15));
      assert.ok(pool.length >= 4);
      assert.deepEqual(pool.map(b => b.id), region.periods[period].slice(0, 40));
      const card = question(pool, {selectedGroups: [], difficulty: 'normal', imageCount: 3});
      assert.ok(pool.includes(card.bird) && card.options.every(b => pool.includes(b)));
    }
  }
});

test('woodland visits reference unique, fast-start local video clips', () => {
  const asset = file => new URL('../public/perch/' + file, import.meta.url);
  const clips = JSON.parse(readFileSync(asset('visits.json')));
  assert.ok(clips.length >= 2);
  assert.equal(new Set(clips).size, clips.length);
  for (const name of clips) assert.match(name, /^arrival-[0-9]+$/);
  for (const name of ['clearing', ...clips]) {
    for (const folder of ['', '720/', '360/']) {
      const data = readFileSync(new URL('../public/perch-scenes/' + folder + name + '.mp4', import.meta.url));
    assert.equal(data.toString('ascii', 4, 8), 'ftyp');
      assert.ok(data.indexOf('moov') > 0 && data.indexOf('moov') < data.indexOf('mdat'));
      assert.ok(data.includes('avc1') && !data.includes('soun'));
    }
    if (existsSync(new URL('../../ios/CWorldIOS/', import.meta.url))) {
      const mac = readFileSync(new URL('../../ios/CWorldIOS/Resources/Perch4K/' + name + '.mp4', import.meta.url));
      assert.ok(mac.includes('hvc1') && !mac.includes('soun'));
    }
  }
});

test('Perch picks one scene tier and ignores cached or stale speed samples', async () => {
  const { sceneQuality } = await import('../src/components/perch/quality.js');
  for (const [downlink, expected] of [[0.75, 0], [1.5, 360], [5, 720], [10, 1080]]) {
    assert.equal(sceneQuality({ downlink }, [], 0), expected);
  }
  const entry = { name: '/assets/Study-abc.js', transferSize: 250300,
    encodedBodySize: 250000, responseStart: 10, responseEnd: 1510 };
  assert.equal(sceneQuality({ saveData: true }, [entry], 1600), 0);
  assert.equal(sceneQuality(undefined, [entry], 1600), 360);
  assert.equal(sceneQuality({ downlink: 10 }, [{ ...entry, transferSize: 0 }], 1600), 1080);
  assert.equal(sceneQuality({ downlink: 5 }, [entry], 40000), 720);
});
