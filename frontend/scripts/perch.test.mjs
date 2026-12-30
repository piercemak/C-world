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
  for (const [elapsed, seconds] of [[0,281681],[5,281681],[86400,281681],[604800,1565422],
    [604801,293983],[605401,316922],[607201,316922]]) {
    const time = start+elapsed*1000;
    record = JSON.parse(JSON.stringify(updateRecord(record,elapsed!==604801,false,'other',new Date(time),++count)));
    assert.equal(Math.round(record.memory.seconds),seconds);
    assert.ok(Math.abs(recall(record,record.reviewAt)-0.9)<1e-5);
    if (elapsed===5) assert.equal(record.memory.anchor,start);
    assert.equal(isDue(record,count+500,time),false);
  }
  const now = new Date(start);
  const ear = updateRecord(undefined,true,true,null,now,1);
  assert.equal(ear.memory.grade,2);
  assert.equal(activity({record},now,{ear}).today,3);
});

test('misses back off, old three-question triggers expire and retention controls spacing', async () => {
  const {schedule,isDue,recall}=await import('../src/components/perch/learning.js');
  let r,now=1800000000000;
  for (const hours of [6,24,48,48]) {
    r=schedule(r,false,false,now,1);
    assert.equal(r.reviewAt-now,hours*3600000);
    assert.equal(isDue(r,10000,now+1000),false);
    assert.ok(isDue(r,0,r.reviewAt));
    now=r.reviewAt;
  }
  assert.equal(schedule(r,true,false,now,5).memory.misses,0);
  assert.equal(isDue({reviewAt:now+1,memory:{after:3}},999,now),false);
  const times=[85,90,95].map(target=>{
    const x=schedule(null,true,false,now,1,target);
    assert.ok(Math.abs(recall(x,x.reviewAt)-target/100)<.00001);
    return x.reviewAt;
  });
  assert.ok(times[0]>times[1] && times[1]>times[2]);
  assert.equal(schedule(null,true,false,now,1,90,true).memory.grade,4);
});

test('miss-heavy practice keeps introducing species even with a review backlog',async()=>{
  const {draw,updateRecord}=await import('../src/components/perch/learning.js');
  for (const region of ['', 'South America']) {
    const pool=birds.slice(0,100);
    const records=Object.fromEntries(pool.slice(0,50).map(b=>[b.id,{reviewAt:0,incorrect:4,mixups:{other:4}}]));
    const seen=new Set();
    let discoveries=0,previous;
    for(let i=1;i<=60;i++){
      const {bird}=draw(pool,{region,selectedGroups:[],imageCount:1},records,'Practice',null,49+i,previous);
      assert.ok(!seen.has(bird.id));
      seen.add(bird.id);
      if(!records[bird.id]) discoveries++;
      records[bird.id]=updateRecord(records[bird.id],false,false,'other',new Date(),50+i);
      previous=bird.id;
    }
    assert.ok(discoveries>=30);
  }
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

test('song fingerprint follows changing frequencies and highlights stronger notes', async () => {
  const {spectrum} = await import('../src/components/perch/spectrum.js');
  const rate = 32000;
  const signal = Float32Array.from({length:rate}, (_,i) =>
    (i < rate/2 ? 0.05 : 0.6)*Math.sin(2*Math.PI*(i < rate/2 ? 1000 : 4000)*i/rate));
  const {width,height,pixels} = spectrum(signal,rate);
  function peak(column) {
    let bin=0, intensity=-1;
    for (let k=1;k<=height;k++) {
      const green=pixels[((height-k)*width+column)*4+1];
      if (green>intensity) { intensity=green; bin=k; }
    }
    return {frequency:bin*rate/512,intensity};
  }
  const low=peak(width/4), high=peak(3*width/4);
  assert.equal(low.frequency,1000);
  assert.equal(high.frequency,4000);
  assert.ok(high.intensity>low.intensity);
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

test('listening highlights and comparisons describe clips, including alternates', async () => {
  const {describeFocus,contrast} = await import('../src/components/perch/listening.js');
  const atlas=JSON.parse(readFileSync(new URL('../public/perch/atlas.json',import.meta.url)));
  const clips=[...Object.values(atlas.recordings), ...Object.values(atlas.alternates).flat()];
  assert.ok(clips.filter(t=>t.focus).length>=579);
  for(const {focus:f} of clips) {
    if (!f) continue;
    assert.ok(f.start>=0 && f.end-f.start>=.15 && f.end-f.start<=2);
    assert.ok(f.low>0 && f.high>=f.low && f.high<=8000 && f.activity>=0 && f.activity<=100);
    assert.match(describeFocus(f),/kHz/);
  }
  const a={low:1000,high:1500,activity:50};
  assert.match(contrast(a,{...a,low:3000,high:4000}),/higher band in B/);
  assert.match(contrast(a,{...a,activity:80}),/sounds in A/);
  assert.ok(contrast(a,null));
});

test('personal drills combine both directions, reject aliases and stay separate from regular draws', async () => {
  const {draw,personalPairs,weaknesses,alternatives}=await import('../src/components/perch/learning.js');
  const [a,b,c,d,e]=birds.slice(0,5);
  const records={
    [a.id]:{correct:1,incorrect:4,mixups:{[b.id]:1,missing:3}},
    [b.id]:{mixups:{[a.id]:1}}, [c.id]:{mixups:{[d.id]:3}},
    'common-redpoll':{mixups:{'hoary-redpoll':7}}
  };
  assert.deepEqual(personalPairs(birds,records).map(p=>p.misses),[3,2]);
  const card=draw(birds,{selectedGroups:[],imageCount:1},records,'Personal',null,1,c.id);
  assert.deepEqual(new Set(card.options),new Set([a,b]));
  assert.ok(card.options.includes(card.bird));
  assert.equal(weaknesses([a],records)[0].total,5);
  assert.equal(weaknesses([a],{}).length,0);
  assert.equal(alternatives([a,b,c,d,e],a,records[a.id],null,true,false)[0],b);
  const similar={...a,id:'similar',groupId:'other'};
  const plain={...similar,id:'plain',field_cue:'',identification_tips:''};
  const atlas={habitats:{[a.id]:['woods'],similar:['woods']},continentalLists:{region:{3:[a.id,'similar']}}};
  assert.equal(alternatives([a,plain,similar],a,null,atlas,false,false)[0],similar);
});

test('field badges and quests combine both skills and credit each day and species once', async () => {
  const {missions,rewards,updateRecord}=await import('../src/components/perch/learning.js');
  const day=new Date(2026,11,24,12);
  const id=birds[0].id;
  const sight={[id]:{correct:3,days:{'2026-12-21':1,'2026-12-22':1,'2026-12-23':1}}};
  const ear={};
  const report=(date=day)=>missions(birds,sight,ear,10,date);
  const old=report();
  assert.equal(old.days,3);
  assert.equal(old.quests[1].count,0);
  ear[id]=updateRecord(undefined,true,false,null,day);
  const first=report();
  assert.ok(rewards(old,first).includes('Weekly goal reached'));
  assert.equal(first.streak,4);
  assert.ok(rewards(old,first).includes('4-day streak'));
  assert.equal(report(new Date(2026,11,25,12)).streak,4);
  assert.equal(report(new Date(2026,11,26,12)).streak,0);
  assert.equal(first.badges[2].tier,1);
  sight[id]=updateRecord(sight[id],true,false,null,day);
  ear[id]=updateRecord(ear[id],false,false,'wrong',day);
  assert.equal(report().quests[1].count,1);
  assert.ok(report().quests[2].complete);
  assert.equal(report().badges[3].count,4);
  assert.deepEqual(rewards(report(),report()),[]);
  const monday=report(new Date(2026,11,28,12));
  assert.equal(monday.days,0);
  assert.equal(monday.badges[0].tier,1);
  const friday=new Date(2026,11,25,12);
  const distinct=[...new Map(birds.map(b=>[b.groupId,b])).values()].slice(0,3);
  for(const b of distinct) sight[b.id]=updateRecord(undefined,true,false,null,friday);
  assert.deepEqual(report(friday).quests.map(q=>q.count),[3,3,3]);
});

test('studio prefers heard mix-ups and falls back to similar excerpts inside the chosen pool',async()=>{
  const {comparison,recordingSimilarity}=await import('../src/components/perch/learning.js');
  const [a,b,c]=birds;
  const focus={low:500,high:1400,activity:40};
  const atlas={recordings:{[a.id]:{focus},[b.id]:{focus:{...focus,high:6000}},[c.id]:{focus}}};
  assert.equal(recordingSimilarity(focus,focus),20);
  assert.equal(recordingSimilarity(focus,null),null);
  assert.equal(comparison(a,[a,b,c],atlas,{}),c);
  const history={[b.id]:{mixups:{[a.id]:1}}};
  assert.equal(comparison(a,[a,b,c],atlas,history),b);
  assert.equal(comparison(a,[a,c],atlas,history),c);
});

test('seasonal recommendations only select unseen birds from the filtered deck',async()=>{
  const {draw,recommendations,seasonalAdditions}=await import('../src/components/perch/learning.js');
  const [a,b,c,d]=birds;
  const pool=[a,b,c];
  const atlas={regions:[{id:'area',periods:{12:[a.id,b.id]}}]};
  const settings={region:'area',period:3,selectedGroups:[],imageCount:1};
  const records={[d.id]:{correct:3,incorrect:0}};
  const arrivals=seasonalAdditions(pool,atlas,settings);
  assert.deepEqual(recommendations(pool,arrivals,records),[c,a,b]);
  assert.equal(draw(pool,settings,records,'Sight',atlas,1).bird,c);
  records[c.id]={correct:0,incorrect:1,reviewAt:Date.now()+86400000};
  assert.deepEqual(recommendations(pool,arrivals,records),[a,b]);
  assert.notEqual(draw(pool,settings,records,'Sight',atlas,2).bird,c);
});

test('lessons prioritize older work, allow discovery and rest repeated misses without hiding explicit reviews',async()=>{
  const {draw}=await import('../src/components/perch/learning.js');
  const pool=birds.slice(0,7), first=pool[0].id, now=Date.now();
  const records=Object.fromEntries(pool.slice(0,5).map((b,i)=>[b.id,{incorrect:1,reviewAt:now-(i?1:4)*86400000}]));
  const card=(mode='Lesson')=>draw(pool,{selectedGroups:[],imageCount:1},records,mode,null,1).bird.id;
  assert.equal(card(),first);
  records[first].memory={misses:2,last:5,anchor:now-2*86400000};
  assert.equal(card('Due'),first);
  records[first].incorrect=2;
  assert.notEqual(card(),first);
  records[first].incorrect=3;
  assert.equal(records[card()],undefined);
  records[first].incorrect=32;
  assert.equal(card(),first);
});

test('lesson queue excludes recent birds across modes and transfers confidence only for unfamiliar birds',async()=>{
  const {draw,difficulty}=await import('../src/components/perch/learning.js');
  const pool=birds.slice(0,4), [a,b,c,d]=pool;
  const atlas={recordings:Object.fromEntries(pool.map(b=>[b.id,{}]))};
  const experienced={[a.id]:{correct:27,incorrect:3}};
  const card=draw(pool,{selectedGroups:[],imageCount:1},experienced,'Lesson',atlas,3,c.id,{},false,[a.id,b.id]);
  assert.equal(card.audio,true);
  assert.equal(card.bird.id,d.id);
  assert.equal(difficulty(undefined,false,experienced),'Intermediate');
  assert.equal(difficulty(undefined,true,experienced),'Beginner');
  assert.equal(difficulty({memory:{level:0}},false,experienced),'Beginner');
  assert.equal(difficulty(undefined,false,{}),'Beginner');
});

test('coaching rotates matched clues and never borrows coordinates from another angle',async()=>{
  const {comparisonPhotos,focusPrompt}=await import('../src/components/perch/feedback.js');
  const {default:pairs}=await import('../src/components/perch/pairs.json',{with:{type:'json'}});
  const left={name:'A',field_cue:'long bill and bright feet'}, right={name:'B',field_cue:'dark crown and short tail'};
  assert.equal(focusPrompt(left,right,null,null,1),'Check the bill on A and the crown on B.');
  assert.equal(focusPrompt(left,right,null,null,2),'Start with the tail on B. Then check the feet on A.');
  for (const pair of pairs) for(const id of [pair.first,pair.second]){
    const bird=birds.find(b=>b.id===id), other=birds.find(b=>b.id===(id===pair.first?pair.second:pair.first));
    for(const original of bird.photos){
      const a=comparisonPhotos(bird,original,other,pair,null,1);
      const b=comparisonPhotos(bird,original,other,pair,null,2);
      if (!original.guideMarks?.length) {
        assert.equal(a.actual,original);
        assert.equal(b.actual,original);
        assert.equal(b.feature,undefined);
        for(const name of a.names) {
          const angle=comparisonPhotos(bird,original,other,pair,name);
          assert.ok(angle.actual.guideMarks.some(m=>m.feature===name));
          assert.ok(angle.reference.guideMarks.some(m=>m.feature===name));
        }
        continue;
      }
      assert.notEqual(a.feature,b.feature);
      for(const match of [a,b]){
        assert.ok(focusPrompt(bird,other,pair,match.feature,2));
        for(const photo of [match.actual,match.reference])assert.ok(photo.guideMarks.some(m=>m.feature===match.feature));
      }
      assert.equal(comparisonPhotos(bird,original,other,pair,a.feature,2).actual,original);
    }
  }
});

test('full views rotate before repeating even after profile reload',async()=>{
  const {draw,updateRecord}=await import('../src/components/perch/learning.js');
  for(const bird of birds){
    const other=birds.find(b=>taxon(b.id)!==taxon(bird.id));
    const records={}, seen=new Set();
    for(const photo of bird.photos.filter(p=>!p.detail_only)){
      const card=draw([bird,other],{selectedGroups:[],imageCount:1},records,'Practice',null,1,other.id);
      const first=card.photos[0];
      assert.ok(!first.detail_only && !seen.has(first.file),bird.id);
      seen.add(first.file);
      records[bird.id]=JSON.parse(JSON.stringify(updateRecord(records[bird.id],true,false,null,new Date(),seen.size,first.file)));
    }
  }
});

test('listening checks use meaningful differences and omit held takes',async()=>{
  const {listeningDrill,playableAtlas}=await import('../src/components/perch/listening.js');
  const a={low:1000,high:2000,activity:20};
  assert.equal(listeningDrill(a,{...a,low:2000}).answer,'B');
  assert.equal(listeningDrill(a,{...a,activity:60}).answer,'A');
  assert.equal(listeningDrill(a,a),null);
  const safe=playableAtlas({recordings:{bird:{title:'iNaturalist sound 1585893'}},alternates:{bird:[{title:'ok',file:'other'}]}});
  assert.equal(safe.recordings.bird.file,'other');
});
test('sight hints prefer a shared trait with the most confused option',async()=>{
  const {sightHints}=await import('../src/components/perch/feedback.js');
  const a={id:'a',field_cue:'yellow bill and short tail'},b={id:'b',field_cue:'long tail'};
  const hints=sightHints(a,[a,b],{b:2});
  assert.match(hints[0],/tail/);assert.equal(hints[1],a.field_cue);
});

test('Africa, Asia and Oceania use the union of seasonal reports and playable tracks', async()=>{
  const {playableAtlas}=await import('../src/components/perch/listening.js');
  const {studyList}=await import('../src/components/perch/learning.js');
  const atlas=playableAtlas(JSON.parse(readFileSync(new URL('../public/perch/atlas.json', import.meta.url))));
  for(const region of ['Africa','Asia','Oceania']){
    const countries=atlas.regions.filter(r=>atlas.continents[region].includes(r.country));
    assert.ok(countries.length>=2);
    for(const period of [3,6,9,12]){
      const ids=new Set(countries.flatMap(r=>r.periods[period]));
      assert.deepEqual(new Set(studyList(birds,atlas,{region,period}).map(b=>b.id)),ids);
      assert.deepEqual(new Set(studyList(birds,atlas,{region,period},true).map(b=>b.id)),
        new Set([...ids].filter(id=>atlas.recordings[id])));
    }
  }
});

test('unlisted comparisons keep the original and find a matching marked photo',async()=>{
 const {comparisonPhotos}=await import('../src/components/perch/feedback.js');
 const photo={file:'a',guideMarks:[{feature:'Neck'}]};
 const match={file:'c',guideMarks:[{feature:'Neck'}]};
 const other={photos:[{file:'b'},match]};
 const pair=comparisonPhotos({photos:[photo]},photo,other,null,null);
 assert.equal(pair.actual,photo);
 assert.equal(pair.reference,match);
 assert.equal(pair.feature,'Neck');
});

test('New Jersey discovery uses seasonal rank before arrivals and alternatives, preserving due reviews', async () => {
  const {studyList, regionalFocus, draw, recommendations, seasonalAdditions} =
    await import('../src/components/perch/learning.js');
  const atlas=JSON.parse(readFileSync(new URL('../public/perch/atlas.json',import.meta.url)));
  const settings={region:'US-NJ',period:12,selectedGroups:[],difficulty:'normal',imageCount:3};
  const pool=studyList(birds,atlas,settings);
  const focus=regionalFocus(pool,{});
  const rare=pool.find(b=>b.id==='dovekie');
  assert.ok(rare && !focus.includes(rare));
  assert.equal(focus.length,Math.ceil(pool.length/4));
  assert.ok(!studyList(birds,atlas,{...settings,period:6}).includes(rare));
  assert.deepEqual(regionalFocus(pool.slice(0,5),{}),pool.slice(0,5));
  const history={outside:{correct:3,incorrect:0}};
  const arrivals=seasonalAdditions(pool,atlas,settings);
  assert.ok(arrivals.includes(rare));
  assert.ok(recommendations(pool,[rare],history).every(b=>focus.includes(b)));
  for(const mode of ['Sight','Practice','Ear','Lesson']){
    const deck=mode==='Ear'?studyList(birds,atlas,settings,true):pool;
    const allowed=regionalFocus(deck,history);
    for(let n=0;n<8;n++){
      const q=draw(deck,settings,history,mode,atlas,1,null,history);
      assert.ok(allowed.includes(q.bird)&&q.options.every(b=>allowed.includes(b)));
    }
  }
  history.dovekie={correct:0,incorrect:1,reviewAt:0};
  assert.equal(draw(pool,settings,history,'Sight',atlas,1).bird.id,'dovekie');
  history[pool[0].id]={correct:0,incorrect:30};
  assert.equal(regionalFocus(pool,history).length,focus.length+2);
  for(const bird of pool.slice(0,Math.ceil(pool.length/2)))history[bird.id]={correct:1};
  assert.deepEqual(regionalFocus(pool,history),pool);
});

import {recordHonor, summarizeHonors, streakMilestone} from '../src/components/perch/honors.js';

test('session honors distinguish discovery, mastery and repeat sightings', () => {
  const honors = new Map();
  const bird = { id: 'cardinal', name: 'Northern Cardinal' };
  recordHonor(honors, bird, 'song', true, 0, 1);
  recordHonor(honors, bird, 'first', false, 0, 0);
  assert.equal(summarizeHonors(honors), null);
  recordHonor(honors, bird, 'first', false, 0, 1);
  recordHonor(honors, bird, 'second', false, 1, 2);
  assert.equal(summarizeHonors(honors).file, 'first');
  recordHonor(honors, bird, 'song', true, 2, 3);
  recordHonor(honors, bird, 'song', true, 3, 3);
  assert.equal(summarizeHonors(honors).summary, 'Northern Cardinal by ear · 1 new in Field Guide');
  recordHonor(honors, bird, 'second', false, 2, 3);
  assert.equal(honors.size, 3);
  recordHonor(honors, bird, 'song', true, 3, 2);
  assert.equal(summarizeHonors(honors).summary, 'Northern Cardinal by sight · 1 new in Field Guide');
});

test('special streak art is reserved for milestone days', () => {
  for (const day of [7,30,50,100,365]) {
    assert.equal(streakMilestone(day), true);
    assert.equal(streakMilestone(day - 1), false);
    assert.equal(streakMilestone(day + 1), false);
  }
});

import {facts, readHistory, writeHistory, reconcileProgress} from '../src/components/perch/profileProgress.js';
test('Catalyst daily scores, review dates and new web answers survive profile sync', async () => {
  const { activity, updateRecord } = await import('../src/components/perch/learning.js');
  const day = new Date(2026, 11, 28, 12);
  const mode = { scores:{ jay:{correct:2,total:3} }, daily:{'2026-12-28':{correct:2,total:3}},
    reviews:{ jay:{due:800000000,anchor:799999999,level:2,last:3,file:'jay.webp'} } };
  const records = readHistory(mode);
  assert.equal(records.jay.reviewAt, Date.UTC(2001,0,1) + 800000000000);
  assert.equal(activity(records, day).today, 3);
  const updated = {...records, wren:updateRecord(null,true,false,null,day,4,'wren.webp')};
  const result = writeHistory(updated,mode);
  assert.deepEqual(result.daily['2026-12-28'], {correct:3,total:4});
  assert.equal(activity(readHistory(result),day).today,4);
  assert.equal(result.reviews.jay.due,800000000);
  assert.deepEqual(writeHistory({},mode).scores,{});
});

test('listening prefetch is bounded and never caches failed requests', async t => {
  const {warmClip} = await import('../src/components/perch/listening.js');
  const {signal} = new AbortController();
  let downloads = 0;
  t.mock.method(globalThis, 'fetch', async () => {
    downloads++;
    return new Response('sample', {status:downloads === 1 ? 503 : 200});
  });
  await assert.rejects(warmClip('sample-1',signal));
  const first = await warmClip('sample-1',signal);
  assert.equal(await warmClip('sample-1',signal),first);
  assert.equal(downloads,2);
  for (let n=2;n<=6;n++) await warmClip('sample-'+n,signal);
  assert.notEqual(await warmClip('sample-1',signal),first);
  assert.equal(downloads,8);
});

test('habitat refresh picks up a new Europe release without restarting unchanged scenes', async () => {
  const {mergeHabitats} = await import('../src/components/perch/habitats.js');
  const old = {europe:{version:'v1',species:['Red Breast']},other:{version:'v2'}};
  assert.equal(mergeHabitats(old,structuredClone(old)),old);
  assert.equal(mergeHabitats(old,{}),old);
  const updated = mergeHabitats(old,{europe:{version:'v3',species:['Sparrow','Red Breast']},other:{version:'v2'}});
  assert.deepEqual(updated.europe.species,['Sparrow','Red Breast']);
  assert.equal(updated.other,old.other);
});

test('field pins persist, deduplicate across skills and require delayed recall', async () => {
  const {trackFieldFacts,missions} = await import('../src/components/perch/learning.js');
  const {facts,readHistory,writeHistory} = await import('../src/components/perch/profileProgress.js');
  const now = new Date(2026, 11, 15, 7);
  const sight = {}, ear = {};
  const event = {id:'jay',hit:true,run:15,length:20,correct:20,area:'Asia',choices:['crow'],now};
  const history = {mixups:{crow:1}};
  const badge = id => missions(birds,sight,ear,10,now).badges.find(b=>b.id===id);
  trackFieldFacts(sight,history,{...event,hit:false,run:0,length:0});
  trackFieldFacts(sight,history,event);
  assert.equal(badge('recall').count,0);
  assert.equal(badge('early').tier,1);
  assert.equal(badge('perfect').tier,1);
  assert.equal(badge('fire').tier,4);
  trackFieldFacts(sight,history,{...event,now:new Date(+now+86400000)});
  trackFieldFacts(ear,history,{...event,run:1,length:0});
  assert.equal(badge('globe').count,1);
  assert.equal(badge('pair').count,1);
  assert.equal(badge('recall').count,1);
  assert.equal(badge('fire').count,15);
  const saved = writeHistory(sight);
  assert.deepEqual(readHistory(saved)[facts],sight[facts]);
  assert.equal(writeHistory({},saved).badgeFacts,undefined);
});

test('expeditions roll over locally, rank and monthly awards deduplicate both skills', async () => {
  const {expeditions,missions,trackFieldFacts} = await import('../src/components/perch/learning.js');
  const {facts} = await import('../src/components/perch/profileProgress.js');
  const sight={}, ear={}, now=new Date(2026,11,31,12);
  for (const [,group] of expeditions) assert.ok(birds.filter(b=>b.groupId===group).length>=8);
  const group=expeditions[11][1];
  const event={group,now,run:1,hit:true,area:'Europe',length:0,choices:[]};
  for(let i=0;i<5;i++) for(const history of [sight,ear])
    trackFieldFacts(history,null,{...event,id:'bird'+i});
  for(let i=0;i<10;i++) sight[facts]['master:bird'+i]=1;
  ear[facts]['master:bird1']=1;
  const result=missions(birds,sight,ear,10,now);
  assert.equal(result.mastered,10);
  assert.equal(result.title,'Birdwatcher');
  assert.equal(result.expedition.count,5);
  assert.equal(sight[facts]['visit:2026-12-28:Europe'],1);
  const january=missions(birds,sight,ear,10,new Date(2027,0,1)).expedition;
  assert.equal(january.count,0);
  assert.deepEqual(january.awards,['2026-12']);
});

import { currentStep, trailSteps, trailLesson, finishStep, bestScore, trailDestination } from '../src/components/perch/trail.js';

test('Birding Trail gates, replay, field checks and synced scores', () => {
  const records = {[facts]:{}};
  const introduced = new Set();
  assert.equal(trailSteps.length,18);
  for (const {habitat,stage} of trailSteps) {
    if (stage !== 0) continue;
    const image = readFileSync(new URL('../public/perch/trail/'+habitat.id+'.webp', import.meta.url));
    assert.equal(image.toString('ascii', 8, 12),'WEBP',habitat.name);
  }
  assert.equal(trailLesson(1,birds,records),null);
  for (const step of trailSteps) {
    const run = trailLesson(step.index,birds,records);
    assert.equal(currentStep(records),step.index);
    assert.equal(run.cards.length,step.count);
    const pass = {correct:step.goal,total:step.count};
    const destination = step.index+1===trailSteps.length ? 'finish' : step.stage===2 ? 'unit' : 'lesson';
    assert.equal(trailDestination(run,pass),destination);
    assert.equal(trailDestination(run,{...pass,correct:step.count}),destination);
    assert.equal(trailDestination(run,{...pass,total:step.count-1}),'retry');
    assert.equal(trailDestination(run,{...pass,correct:step.goal-1}),'retry');
    assert.equal(new Set(run.cards.map(c=>taxon(c.bird.id))).size,step.count);
    for (const card of run.cards) {
      assert.ok(card.photos.length && card.options.includes(card.bird));
      assert.equal(new Set(card.options.map(b=>taxon(b.id))).size,4);
      if (step.stage===2) assert.ok(introduced.has(card.bird.id));
      else introduced.add(card.bird.id);
    }
    finishStep(step,records,step.goal,step.count-1);
    finishStep(step,records,step.goal-1,step.count);
    assert.equal(currentStep(records),step.index);
    finishStep(step,records,step.goal,step.count);
    finishStep(step,records,1,step.count);
    assert.equal(bestScore(step,records),step.goal);
    assert.equal(trailDestination(trailLesson(step.index,birds,records),pass),'replay');
    assert.equal(currentStep(readHistory(writeHistory(records))),step.index+1);
  }
  assert.equal(introduced.size,48);
  const ids = trailSteps[0].habitat.birds;
  for (const id of ids) records[id]={correct:3};
  records[ids[6]]={incorrect:4};
  records[ids[7]]={incorrect:1};
  assert.deepEqual(trailLesson(5,birds,records).pool.slice(-2).map(b=>b.id),ids.slice(-2));
  assert.equal(trailLesson(0,[],records),null);
});

test('a stale profile reply cannot undo 4/4 or duplicate answer totals on retry', () => {
  const key = trailSteps[0].key;
  const base = {sight:{},audio:{}};
  const current = {sight:{badgeFacts:{[key]:4},scores:{jay:{total:4,correct:4}}},audio:{}};
  const stale = {sight:{scores:current.sight.scores},audio:{}};
  for (const again of [true,false]) {
    const pending = reconcileProgress({current,base},stale,again);
    assert.ok(pending.waitingForFacts);
    assert.equal(currentStep(readHistory(pending.current.sight)),1);
    assert.equal(pending.base.sight.badgeFacts?.[key],undefined);
    assert.deepEqual(pending.base.sight.scores,current.sight.scores);
    const accepted = reconcileProgress(pending,current,false);
    assert.equal(accepted.waitingForFacts,false);
    assert.equal(accepted.base,current);
    assert.equal(reconcileProgress(accepted,base,false).current,base);
  }
});
