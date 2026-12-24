import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { question, regionalBirds, taxon } from '../src/components/perch/quiz.js';

const {birds, groups} = JSON.parse(readFileSync(new URL('../src/components/perch/catalog.json', import.meta.url)));

const media = JSON.parse(readFileSync(new URL('../public/perch/media-v1.json', import.meta.url)));
test('every original group and gallery is playable without the Perch API', () => {
  assert.ok(birds.length >= 1100);
  assert.equal(new Set(birds.map(b => b.id)).size, birds.length);
  assert.ok(groups.length >= 57);
  for (const group of groups) {
    const groupBirds = birds.filter(b => b.groupId === group.id);
    assert.equal(groupBirds.length, group.species_count);
    for (const difficulty of ['normal', 'easy']) {
      for (let imageCount = 1; imageCount <= 5; imageCount++) {
        const card = question(birds, {selectedGroups:[group.id], difficulty, imageCount}, groupBirds[0].id);
        assert.equal(card.bird.groupId, group.id);
        if (groupBirds.length > 1) assert.notEqual(card.bird.id, groupBirds[0].id);
        assert.equal(card.photos.length, Math.min(imageCount, card.bird.photos.length));
        assert.equal(new Set(card.options).size, 4);
        assert.ok(card.options.includes(card.bird));
        if (difficulty === 'normal') {
          assert.equal(card.options.filter(o => o.groupId === group.id).length, Math.min(4, groupBirds.length));
        }
      }
    }
  }
  for (const bird of birds) {
    assert.ok([3, 4, 5].includes(bird.photos.length));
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
  const clipHashes = new Map();
  for (const [id, main] of Object.entries(atlas.recordings)) {
    assert.ok(ids.has(id));
    for (const track of [main, ...(atlas.alternates[id] ?? [])]) {
      assert.ok(track.artist && track.license && track.source && track.terms);
      const name = track.file ?? id;
      assert.ok(!tracks.has(name));
      tracks.add(name);
      const digest = media['clips/' + name + '.m4a'];
      assert.match(digest, /^[a-f0-9]{64}$/);
      assert.ok(!clipHashes.has(digest), 'Duplicate sound: ' + name + ' and ' + clipHashes.get(digest));
      clipHashes.set(digest, name);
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
      assert.deepEqual(pool.map(b => b.id), region.periods[period]);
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
      const mobile = readFileSync(new URL('../../ios/CWorldIOS/Resources/PerchMobile/' + name + '.mp4', import.meta.url));
      assert.ok(mobile.includes('hvc1') && !mobile.includes('soun'));
      assert.ok(mobile.indexOf('moov') > 0 && mobile.indexOf('moov') < mobile.indexOf('mdat'));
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

test('Browser activity preserves old scores and tracks daily answers across month boundaries', async () => {
  const { activity, updateRecord } = await import('../src/components/perch/learning.js');
  const old = { correct: 6, incorrect: 3 };
  const now = new Date(2026, 4, 1, 12);
  assert.deepEqual(activity({ robin: old }, now), { today: 0, streak: 0 });
  const first = updateRecord(old, false, false, 'sparrow', new Date(2026, 3, 30, 12));
  const second = updateRecord(first, true, true, null, now);
  assert.equal(second.correct, 7);
  assert.equal(second.incorrect, 4);
  assert.equal(second.confusion, 'sparrow');
  assert.deepEqual(activity({ robin: second }, now), { today: 1, streak: 2 });
});

test('Browser lessons, lookalikes, regional lists and reviews use playable decks', async () => {
  const { draw, studyList } = await import('../src/components/perch/learning.js');
  const atlas = JSON.parse(readFileSync(new URL('../public/perch/atlas.json', import.meta.url)));
  const regions = JSON.parse(readFileSync(new URL('../src/components/perch/regions.json', import.meta.url)));
  assert.deepEqual(regions, atlas.regions.map(({id,name}) => ({id,name})));
  const settings = {selectedGroups:[],difficulty:'normal',imageCount:3};
  const records = { 'song-sparrow': { correct:0, incorrect:1 } };
  for (let i=1;i<=20;i++) {
    const card=draw(birds,settings,records,'Lesson',atlas,i);
    assert.equal(card.audio,i%3===0);
    if(card.audio) assert.ok(card.options.every(b=>atlas.recordings[b.id]));
    const pair=draw(birds,settings,records,'Lookalikes',atlas,i);
    assert.equal(pair.options.length,2);
    assert.ok(pair.options.includes(pair.bird));
  }
  assert.equal(draw(birds,settings,records,'Mistakes',atlas,2,'song-sparrow').bird.id,'song-sparrow');
  const local=studyList(birds,atlas,{region:'US-NY',period:3,habitat:'Water & wetlands'},true);
  assert.ok(local.length);
  assert.ok(local.every(b=>atlas.recordings[b.id] && atlas.habitats[b.id].includes('Water & wetlands')));
});

test('Photo files, checksums and identifiable sources are unique across all bird groups', () => {
  const photos = birds.flatMap(b => b.photos);
  const hashes = photos.map(p => media['photos/' + p.file]);
  const sources = photos.filter(p => p.source).map(p => {
    const url = new URL(p.source);
    return url.hostname.replace(/^www\./,'') + url.pathname.replace(/\/$/,'');
  });
  assert.equal(new Set(hashes).size, photos.length);
  assert.equal(new Set(sources).size, sources.length);
});

test('collection taxonomy, study coverage and seasonal globe use the same catalog IDs', async () => {
  const { coverage, rank, atlasStats } = await import('../src/components/perch/collection.js');
  const atlas = JSON.parse(readFileSync(new URL('../public/perch/atlas.json', import.meta.url)));
  assert.deepEqual(new Set(Object.keys(atlas.taxonomy)), new Set(birds.map(b => b.id)));
  assert.ok(Object.values(atlas.taxonomy).every(t => t.name && t.family));
  assert.deepEqual(new Set(Object.values(atlas.continents).flat()), new Set(atlas.regions.map(r=>r.country)));
  assert.equal(rank({correct:0,incorrect:4}),0);
  assert.equal(rank({correct:1}),1);
  assert.equal(rank({correct:5,incorrect:3}),2);
  assert.equal(rank({correct:5,incorrect:1}),3);
  const region = atlas.regions[0];
  const id = region.periods[3][0];
  assert.ok(coverage(atlas,id).includes(region));
  const stats = atlasStats(atlas,{[id]:{correct:5}}, {period:3},2);
  assert.equal(stats[region.id].value,1/region.periods[3].length);
  const seasonal = atlasStats(atlas,{}, {period:3},1);
  assert.equal(seasonal[region.id].value, region.periods[3].filter(id=>!region.periods[12].includes(id)).length);
});

test('European practice follows seasonal country coverage and available audio', async () => {
  const { studyList } = await import('../src/components/perch/learning.js');
  const atlas = JSON.parse(readFileSync(new URL('../public/perch/atlas.json', import.meta.url)));
  const areas = atlas.regions.filter(r => atlas.continents.Europe.includes(r.id));
  assert.ok(areas.length >= 16);
  assert.ok(birds.filter(b => b.photos.length === 3).length >= 300);
  for (const period of [3, 6, 9, 12]) {
    const expected = new Set(areas.flatMap(r => r.periods[period]));
    const settings = { region: 'Europe', period };
    const ids = studyList(birds, atlas, settings).map(b => b.id);
    const ranked = atlas.continentalLists.Europe[period];
    assert.deepEqual(new Set(ranked), expected);
    assert.equal(ranked.length, expected.size);
    assert.deepEqual(ids, ranked);
    assert.deepEqual(studyList(birds, atlas, settings, true).map(b => b.id), ranked.filter(id => atlas.recordings[id]));
  }
});

test('regional progression reaches the last bird and redistributes empty categories', async () => {
  const {regionalPick} = await import('../src/components/perch/learning.js');
  const pool = birds.slice(0,100);
  assert.equal(regionalPick(pool, {}, () => .99999), pool.at(-1));
  const records = Object.fromEntries(pool.slice(0,99).map(b=>[b.id,{correct:6,incorrect:0}]));
  assert.equal(regionalPick(pool,records,()=>.5),pool.at(-1));
  assert.equal(regionalPick(pool,records,()=>.99),pool[98]);
  records[pool[0].id]={correct:0,incorrect:2,mixups:{other:2}};
  for (const roll of [.36,.65,.81]) assert.equal(regionalPick(pool,records,()=>roll),pool[0]);
});

test('historical aliases never compete and quarantined photos stay out of practice', () => {
  const atlas = JSON.parse(readFileSync(new URL('../public/perch/atlas.json', import.meta.url)));
  const taxa = new Map();
  for (const bird of birds) {
    const name = atlas.taxonomy[bird.id].name;
    if (taxa.has(name)) assert.equal(taxa.get(name), taxon(bird.id));
    taxa.set(name, taxon(bird.id));
  }
  const sample = birds.filter(b => ['hoary-redpoll','common-redpoll','house-sparrow','song-sparrow','american-crow'].includes(b.id));
  for (const target of sample) {
    const card = question(sample, {selectedGroups:[], imageCount:1}, null, target);
    assert.equal(new Set(card.options.map(b => taxon(b.id))).size, 4);
  }
  const held = JSON.parse(readFileSync(new URL('../../docs/birdbrain-photo-review.json', import.meta.url)));
  const hashes = new Set(Object.values(media));
  for (const photo of held) assert.ok(!hashes.has(photo.sha256), photo.file);
});

test('South America covers each country in every month range without truncating the deck', async () => {
  const atlas = JSON.parse(readFileSync(new URL('../public/perch/atlas.json', import.meta.url)));
  const region = 'South America';
  const countries = atlas.regions.filter(r => atlas.continents[region].includes(r.id));
  assert.equal(countries.length, 12);
  for (const period of [3,6,9,12]) {
    const ids = new Set(countries.flatMap(c=>c.periods[period]));
    assert.ok(ids.size>100);
    assert.deepEqual(new Set(atlas.continentalLists[region][period]),ids);
    assert.deepEqual(new Set((await import('../src/components/perch/learning.js')).studyList(birds, atlas, {region, period}).map(b=>b.id)),ids);
  }
});

test('adaptive intervals match Apple across early, overdue, failed and recovered recalls', async () => {
  const {updateRecord, recall, isDue, activity} = await import('../src/components/perch/learning.js');
  const start = 1800000000000;
  let record, count = 0;
  for (const [elapsed, seconds] of [[0,86400],[5,86400],[86400,259200],[604800,703767],
    [604801,600],[605401,1800],[607201,75130]]) {
    const time = start+elapsed*1000;
    record = JSON.parse(JSON.stringify(updateRecord(record,elapsed!==604801,false,'other',new Date(time),++count)));
    assert.equal(record.memory.seconds,seconds);
    assert.ok(Math.abs(recall(record,record.reviewAt)-0.9)<1e-8);
    if (elapsed===5) assert.equal(record.memory.anchor,start);
    if (elapsed===604801) {
      assert.equal(isDue(record,count+2,time),false);
      assert.equal(isDue(record,count+3,time),true);
    }
  }
  const now = new Date(start);
  const ear = updateRecord(undefined,true,true,null,now,1);
  assert.equal(ear.memory.seconds,1800);
  assert.equal(activity({record},now,{ear}).today,3);
});

test('listening reviews use only hearing history and rotate available recordings', async () => {
  const {draw} = await import('../src/components/perch/learning.js');
  const [a,b] = birds;
  const atlas = {recordings:{[a.id]:{},[b.id]:{}},alternates:{[b.id]:[{file:'second'}]}};
  const due = {correct:0,incorrect:1,reviewAt:0};
  const card = draw([a,b],{selectedGroups:[],imageCount:1},{[a.id]:due},'EarDue',atlas,1,
    undefined,{[b.id]:{...due,file:b.id}});
  assert.equal(card.bird.id,b.id);
  assert.equal(card.track,'second');
});

test('seasonal additions keep the selected order, skill and year boundary', async () => {
  const {studyList, seasonalAdditions} = await import('../src/components/perch/learning.js');
  const atlas = JSON.parse(readFileSync(new URL('../public/perch/atlas.json', import.meta.url)));
  for (const region of atlas.regions) for (const period of [3,6,9,12]) for (const ear of [false,true]) {
    const filter = {region:region.id,period};
    const pool = studyList(birds,atlas,filter,ear);
    const additions = seasonalAdditions(pool,atlas,filter);
    const prior = new Set(region.periods[period===3 ? 12 : period-3]);
    assert.deepEqual(additions,pool.filter(b=>!prior.has(b.id)));
  }
  assert.deepEqual(seasonalAdditions(birds,atlas,{}),[]);
});

test('early repeats preserve legacy deadlines and preloading skips the pending review', async () => {
  const {updateRecord,draw} = await import('../src/components/perch/learning.js');
  const now = new Date(1800000000000);
  const old = {correct:2,incorrect:0,reviewAt:+now+86400000};
  const updated = updateRecord(old,true,false,null,now,3);
  assert.equal(updated.reviewAt,old.reviewAt);
  assert.equal(updated.memory.level,2);
  const [a,b] = birds;
  const card = draw([a,b],{selectedGroups:[],imageCount:1},{[a.id]:{...old,reviewAt:0}},'Practice',null,3,a.id,{},false);
  assert.equal(card.bird.id,b.id);
});

test('spectrogram bounds work, preserves time order and places silence at the floor', async () => {
  const {spectrum} = await import('../src/components/perch/spectrum.js');
  const samples = new Float32Array(16000);
  samples[12000] = 1;
  const {width,height,top,pixels} = spectrum(samples,16000);
  assert.equal(width,80);
  assert.equal(height,255);
  assert.ok(top<=8);
  for (let y=0; y<height; y++) {
    assert.equal(pixels[y*width*4],28);
    assert.ok(pixels[(y*width+60)*4]>28);
  }
  assert.equal(spectrum(new Float32Array(480000),48000).width,768);
});

test('answer feedback distinguishes repeated confusions from a successful comparison', async () => {
  const {feedback} = await import('../src/components/perch/feedback.js');
  const crow = birds.find(b=>b.id==='american-crow');
  const raven = birds.find(b=>b.id==='common-raven');
  const options = [crow,raven];
  const record = {mixups:{[raven.id]:3}};
  const wrong = feedback(crow,raven.id,options,record,false);
  assert.match(wrong.personal,/3 times by sight/);
  assert.match(wrong.next,/wedge/);
  assert.match(feedback(raven,crow.id,options,{},false).next,/wedge/);
  assert.match(feedback(crow,crow.id,options,record,false).personal,/previous mix-up/);
  assert.equal(feedback(crow,crow.id,[crow],record,false).personal,'');
  const ear = feedback(crow,raven.id,options,record,true);
  assert.match(ear.personal,/by ear/);
  assert.ok(!ear.next && ear.context.includes('pitch'));
});

test('field mark targets stay on the photo and can be individually selected', () => {
  for (const photo of birds.flatMap(b=>b.photos)) {
    const features = new Set();
    for (const mark of photo.guideMarks || []) {
      assert.ok(mark.feature && mark.note && !features.has(mark.feature),photo.file);
      features.add(mark.feature);
      assert.ok(mark.x>=0 && mark.x<=1 && mark.y>=0 && mark.y<=1 && mark.diameter>0 && mark.diameter<=1,photo.file);
    }
  }
});

test('ID challenge uses nine distinct birds, valid clues and four choices per question', async () => {
  const {challenge,cropStyle} = await import('../src/components/perch/challenge.js');
  for (let n=0;n<50;n++) {
    const cards=challenge(birds);
    assert.equal(cards.length,9);
    assert.equal(new Set(cards.map(c=>taxon(c.bird.id))).size,9);
    cards.forEach(({bird,options,photos,stage},i)=>{
      assert.equal(stage,Math.floor(i/3));
      assert.equal(photos.length,1);
      assert.equal(new Set(options.map(b=>taxon(b.id))).size,4);
      assert.ok(options.includes(bird));
      if (stage===2) {
        assert.ok(photos[0].outlineHint && photos[0].silhouette.length>=6);
        assert.equal(photos[0].silhouette.length%2,0);
        assert.ok(options.every(b=>b===bird || b.groupId!==bird.groupId));
      } else {
        const mark=photos[0].guideMarks[0];
        for (const size of [{w:640,h:320},{w:320,h:640}]) {
          const style = cropStyle(mark,stage,size);
          for (const [axis,span,start] of [['x','width','left'],['y','height','top']]) {
            const length=parseFloat(style[span]), origin=parseFloat(style[start]);
            assert.ok(origin<=0 && length+origin>=99.999);
            assert.ok(origin+mark[axis]*length>=0 && origin+mark[axis]*length<=100);
          }
        }
      }
    });
  }
});

test('adaptive prompts respect the last photo, easy setting and audio mode', async () => {
  const {draw,difficulty} = await import('../src/components/perch/learning.js');
  const a = {...birds[0],photos:[{file:'adult',silhouette:[0,0,1,1,2,0]}, {file:'other',variant_label:'Juvenile',guideMarks:[{}]}]};
  const b = birds[1];
  const card = (level,file,easy=false,ear=false) => draw([a,b],{selectedGroups:[],imageCount:2,difficulty:easy?'easy':'normal'},
    {[a.id]:{correct:6,memory:{level},file}},ear?'Ear':'Practice',
    {recordings:{[a.id]:{file:'a'},[b.id]:{file:'b'}}},1,b.id);
  assert.equal(card(0).photos[0].file,'adult');
  assert.equal(card(2).difficulty,'Intermediate');
  assert.equal(card(4).photos[0].file,'other');
  assert.equal(card(5,'adult').stage,1);
  assert.equal(card(5,'other').stage,2);
  assert.equal(card(5,'other',true).stage,undefined);
  assert.equal(card(5,'other',false,true).audio,true);
  assert.equal(card(5,'other',false,true).stage,undefined);
  assert.equal(difficulty({correct:1,incorrect:4,memory:{level:5}}),'Beginner');
});
