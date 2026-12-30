import { calendar, facts } from './profileProgress.js';
import { rank } from './collection.js';
import { question, shuffled, taxon } from './quiz.js';
import pairs from './pairs.json' with { type: 'json' };

export const dayKey = date => [date.getFullYear(), date.getMonth()+1, date.getDate()].join('-');

export function activity(records, now = new Date(), earRecords = {}) {
  const days = {};
  for (const mode of [records, earRecords]) {
    for (const [date, score] of Object.entries(mode[calendar] || {})) days[date] = (days[date] || 0) + score.total;
  }
  for (const record of [...Object.values(records), ...Object.values(earRecords)]) {
    for (const [day, count] of Object.entries(record.days || {})) days[day] = (days[day] || 0) + count;
  }
  const today = days[dayKey(now)] || 0;
  const cursor = new Date(now);
  if (!today) cursor.setDate(cursor.getDate()-1);
  let streak = 0;
  while (days[dayKey(cursor)]) {
    streak++;
    cursor.setDate(cursor.getDate()-1);
  }
  return { today, streak };
}

export function studyList(birds, atlas, settings, ear = false, now = new Date()) {
  const { region, period, habitat } = settings;
  const area = atlas?.regions.find(r => r.id === region);
  const season = Number(period) || Math.floor((now.getMonth()+1)/3)*3 || 12;
  const index = new Map(birds.map(b => [b.id, b]));
  const ordered = region ? (area?.periods[season] || atlas?.continentalLists?.[region]?.[season] || []).map(id => index.get(id)).filter(Boolean) : birds;
  const results = ordered.filter(b => (!habitat || atlas?.habitats[b.id]?.includes(habitat)) &&
    (!ear || atlas?.recordings[b.id]));
  return results;
}

// Input is the current filtered study list. Compare list membership only.
export function seasonalAdditions(pool, atlas, settings, now = new Date()) {
  const {region,period} = settings;
  if (!region) return [];
  const month = Number(period) || Math.floor((now.getMonth()+1)/3)*3 || 12;
  const prior = month === 3 ? 12 : month - 3;
  const previous = atlas?.regions.find(r => r.id === region)?.periods[prior] ?? atlas?.continentalLists?.[region]?.[prior];
  if (!previous) return [];
  const ids = new Set(previous);
  return pool.filter(b => !ids.has(b.id));
}

// Use the ordered, filtered list before seasonal boosts or spacing remove
// birds. Each distinct encounter opens two more ranks, even after a miss.
// Only count progress within the currently reachable prefix.
export function regionalFocus(pool, records) {
  let end = Math.min(pool.length, Math.max(12, Math.ceil(pool.length / 4)));
  for (let i = 0; i < end && end < pool.length; i++) {
    const r = records[pool[i].id];
    if (r?.correct || r?.incorrect) end = Math.min(pool.length, end + 2);
  }
  return pool.slice(0, end);
}

// The list already reflects the chosen habitat, region, season and practice mode.
export function recommendations(pool, additions, records) {
  const fresh = regionalFocus(pool,records).filter(b=>!records[b.id]);
  const seasonal = new Set(additions.map(b=>b.id));
  const arrival = fresh.find(b=>seasonal.has(b.id));
  return arrival ? [arrival,...fresh.filter(b=>b.id!==arrival.id).slice(0,2)] : fresh.slice(0,3);
}

export function recordingSimilarity(a,b) {
  if (!a || !b) return null;
  const edges = Math.abs(a.low-b.low)+Math.abs(a.high-b.high);
  return Math.max(0,20-Math.floor(edges/200)-Math.floor(Math.abs(a.activity-b.activity)/5));
}

export function comparison(bird,pool,atlas,history) {
  let chosen, best=-1;
  for (const b of pool) {
    if (!atlas.recordings[b.id] || taxon(b.id)===taxon(bird.id)) continue;
    const misses = (history[bird.id]?.mixups?.[b.id]||0)+(history[b.id]?.mixups?.[bird.id]||0);
    const match = recordingSimilarity(atlas.recordings[bird.id]?.focus,atlas.recordings[b.id].focus);
    const score = Math.min(10,misses)*30 + (match ?? 0) + (bird.groupId===b.groupId ? 3 : 0);
    if (score>best) { best=score; chosen=b; }
  }
  return chosen;
}

// Keep this schedule in sync with PerchProgress.record. Stability is the
// interval in seconds at which our estimated recall falls to 90%.
export const clock = records => Object.values(records).reduce((sum,r) => sum + (r.correct || 0) + (r.incorrect || 0), 0);
// The count argument remains for older callers. Only time can make a card due.
export const isDue = (record, count = 0, now = Date.now()) => !!record &&
  (record.reviewAt != null ? record.reviewAt <= now : record.incorrect > record.correct);

// FSRS-6 default parameters (open-spaced-repetition/py-fsrs v6.1.0).
// Stability is stored in seconds for backwards compatibility. The model uses days.
const day = 86400;
const factor = .9 ** -5 - 1;
const clamp = x => Math.max(1,Math.min(10,x));
const initial = grade => 8.0114 - Math.exp(.57*(grade-1));

export function recall(record, now = Date.now()) {
  const m = record?.memory;
  if (!m?.seconds || !Number.isFinite(m.anchor)) return null;
  const elapsed = Math.max(0,now-m.anchor)/(1000*m.seconds);
  return m.model===6 ? (1+factor*elapsed)**(-.2) : 1/(1+elapsed/9);
}

export function schedule(previous, hit, unsure, now, count, retention=90, effortless=false) {
  const old = previous?.memory;
  const level = old?.level ?? (rank(previous) === 3 ? 5 : rank(previous) === 2 ? 3 : previous?.correct >= 2 ? 2 : 1);
  const grade = !hit ? 1 : unsure ? 2 : effortless ? 4 : 3;
  // An extra practice win cannot indefinitely push a scheduled review away.
  if (grade>=3 && level>0 && previous?.reviewAt>now) {
    const seconds = Math.min(14,Math.max(1,previous.correct || 1))*day;
    const prior = old ?? {level,seconds,anchor:previous.reviewAt-seconds*1000};
    return {reviewAt:previous.reviewAt,memory:{...prior,last:count,after:null}};
  }
  let stability = [.2172,1.1771,3.2602,16.1507][grade-1];
  let difficulty = clamp(initial(grade));
  if (old?.seconds>0 && Number.isFinite(old.anchor)) {
    const s = old.seconds/day;
    const d = old.difficulty ?? clamp(initial(level<2 ? level+1 : 3));
    const r = recall(previous,now);
    difficulty = clamp(.0069*initial(4)+.9931*(d-2.0966*(grade-3)*(10-d)/9));
    if (now-old.anchor<day*1000) {
      const growth = Math.exp(.7536*(grade-3+.3332))*s**(-.1437);
      stability = s*(grade>=3 ? Math.max(1,growth) : growth);
    } else if (!hit) {
      stability = Math.min(1.849*d**(-.1133)*((s+1)**.3127-1)*Math.exp((1-r)*2.2934),s/Math.exp(.7536*.3332));
    } else {
      const bonus = grade===2 ? .2191 : grade===4 ? 3.0004 : 1;
      stability = s*(1+Math.exp(1.5261)*(11-d)*s**(-.112)*Math.expm1((1-r)*1.0178)*bonus);
    }
  }
  const seconds = Math.max(.001,stability)*day;
  const target = [85,90,95].includes(retention) ? retention/100 : .9;
  const misses = hit ? 0 : (old?.misses ?? 0)+1;
  const floor = hit ? (grade===2 ? 12 : 24) : [6,24,48][Math.min(2,misses-1)];
  const interval = Math.min(365*day,Math.max(floor*3600,Math.round(seconds*(target**(-5)-1)/factor)));
  const next = !hit ? 0 : unsure ? 1 : Math.min(6,Math.max(2,level+1));
  return {reviewAt:now+interval*1000,memory:{model:6,grade,difficulty,seconds,level:next,
    anchor:now,last:count,misses,lapses:(old?.lapses??0)+Number(!hit && level>=2)}};
}

export function updateRecord(previous, hit, unsure, wrong, now = new Date(), count = 1, file, retention=90, effortless=false) {
  const date = dayKey(now);
  const days = previous?.days || {};
  return { ...previous, lastCorrectDay: hit ? date : previous?.lastCorrectDay, correct: (previous?.correct || 0) + Number(hit),
    incorrect: (previous?.incorrect || 0) + Number(!hit),
    correctDays: { ...previous?.correctDays, [date]: (previous?.correctDays?.[date] || 0) + Number(hit) },
    days: { ...days, [date]: (days[date] || 0) + 1 },
    discovery: previous?.discovery || (hit ? +now : undefined),
    mixups: hit ? previous?.mixups : {...previous?.mixups, [wrong]: (previous?.mixups?.[wrong] || 0) + 1},
    confusion: hit ? previous?.confusion : wrong,
    file, priorPhotos: file?.endsWith('.webp') ? [previous?.file,...(previous?.priorPhotos || [])]
      .filter(f=>f && f!==file).slice(0,4) : undefined,
    ...schedule(previous, hit, unsure, +now, count, retention, effortless) };
}

// Draw a nonempty learning category first, so a large unseen pool cannot crowd out reviews.
export function regionalPick(pool, records, random = Math.random, count = clock(records)) {
  const groups = [[], [], [], [], []];
  let learned = 0;
  for (const bird of pool) {
    const r = records[bird.id];
    if (!r) { groups[0].push(bird); continue; }
    if (rank(r) === 3) { groups[4].push(bird); learned++; }
    else {
      if (r.incorrect) groups[1].push(bird);
      if (Object.values(r.mixups || {}).some(n => n >= 2)) groups[3].push(bird);
    }
    if (isDue(r,count)) groups[2].push(bird);
  }
  const unseen = groups[0].length;
  if (!unseen) groups[0] = pool.filter(b => rank(records[b.id]) < 3);
  const weights = [35,25,20,15,5].map((n,i) => groups[i].length ? n : 0);
  let roll = random() * weights.reduce((a,b) => a+b,0);
  const category = weights.findIndex(w => (roll -= w) < 0);
  const choices = groups[category] || pool;
  // Preserve observation order inside the eligible discovery range.
  const coverage = (pool.length - unseen + learned) / (2 * pool.length);
  const power = category === 0 ? 1 + 2 * (1 - Math.min(1, coverage * 2)) : 1;
  return choices[Math.floor(random() ** power * choices.length)];
}

export function difficulty(record, easy = false, records) {
  if (!record && !easy && records) {
    const total = clock(records);
    const hits = Object.values(records).reduce((n,r)=>n+(r.correct||0),0);
    if (total >= 30 && hits >= .85*total) return 'Intermediate';
  }
  const level = record?.memory?.level || 0;
  const hits = record?.correct || 0;
  const accuracy = hits / (hits + (record?.incorrect || 0) || 1);
  if (easy || level < 2 || accuracy < .5) return 'Beginner';
  if (level >= 5 && accuracy >= .8) return 'Expert';
  if (level >= 4 && accuracy >= .65) return 'Advanced';
  return 'Intermediate';
}

function adaptPhoto(card, history, level, count) {
  card.difficulty = level;
  const full = shuffled(card.bird.photos.filter(p => !p.detail_only));
  // Use every full view before recycling. Old profiles only have the last file.
  const recent = [history?.file,...(history?.priorPhotos || [])];
  const oldest = Math.max(...full.map(p=>recent.indexOf(p.file)<0 ? Infinity : recent.indexOf(p.file)));
  const fresh = full.filter(p=>!recent.includes(p.file) || recent.indexOf(p.file)===oldest);
  const label = p=>p?.variant_label?.trim().toLowerCase();
  const prior = label(full.find(p=>p.file===history?.file));
  const varied = fresh.filter(p=>label(p) && label(p)!==prior);
  const pool = level!=='Beginner' && varied.length ? varied : fresh;
  const variant = p => /female|juvenile|immature|nonbreeding|eclipse/i.test(p.variant_label || '');
  if (level === 'Advanced' && count % 3 === 0 && !pool.some(variant)) {
    const marked = pool.find(p => p.guideMarks?.length);
    if (marked) {
      card.stage = 0;
      card.photos = [marked];
      return;
    }
  }
  if (level === 'Expert') {
    const prompt = pool.find(p => p.guideMarks?.length || p.silhouette?.length >= 6);
    if (prompt) {
      card.stage = prompt.silhouette?.length >= 6 ? 2 : 1;
      card.photos = [prompt];
      return;
    }
  }
  const preferred = level === 'Beginner' ? pool.find(p => !variant(p)) :
    level === 'Intermediate' ? null : pool.find(variant);
  const first = preferred || pool[0];
  if (first) card.photos = [first,...card.photos.filter(p => p.file !== first.file)].slice(0,card.photos.length);
}

export function personalPairs(birds, records) {
  const ids = new Set(birds.map(b => b.id));
  const pairs = new Map();
  for (const [id, record] of Object.entries(records)) {
    if (!ids.has(id)) continue;
    for (const [other, misses] of Object.entries(record.mixups || {})) {
      if (!ids.has(other) || taxon(other) === taxon(id)) continue;
      const [first, second] = [id, other].sort();
      const key = first+' '+second;
      pairs.set(key, {first, second, misses:(pairs.get(key)?.misses || 0)+misses});
    }
  }
  return [...pairs.values()].filter(p => p.misses >= 2).sort((a,b) => b.misses-a.misses);
}

export function weaknesses(birds, records) {
  const groups = new Map();
  for (const {id,group} of birds) {
    if (!records[id]) continue;
    const {correct=0,incorrect=0} = records[id];
    const row = groups.get(group) || {group, correct:0, total:0};
    row.correct += correct;
    row.total += correct+incorrect;
    groups.set(group,row);
  }
  return [...groups.values()].filter(r => r.total >= 5 && r.correct/r.total < .8)
    .sort((a,b) => a.correct/a.total-b.correct/b.total || a.group.localeCompare(b.group));
}

const marks = new Set('white black gray grey yellow brown blue red green pink orange purple buff pale dark rusty streaked spotted striped barred mask bib crest crown patch spots stripes streaks bars ring eyebrow long short curved pointed forked thick thin hooked rounded'.split(' '));
const traitCache = new WeakMap();
function traits(b) {
  if (!traitCache.has(b)) {
    traitCache.set(b,new Set([b.field_cue,b.identification_tips].join(' ').toLowerCase().split(/[^a-z]+/).filter(t=>marks.has(t))));
  }
  return traitCache.get(b);
}

export function alternatives(pool, bird, history, atlas, beginner, audio, level = difficulty(history)) {
  const features = audio ? new Set() : traits(bird);
  const habitats = new Set(atlas?.habitats?.[bird.id]);
  const nearby = new Set();
  for (const seasons of Object.values(atlas?.continentalLists || {})) {
    for (const ids of Object.values(seasons)) if (ids.includes(bird.id)) for (const id of ids) nearby.add(id);
  }
  const pair = pairs.find(p => p.first === bird.id || p.second === bird.id);
  function score(other) {
    const misses = history?.mixups?.[other.id] || Number(history?.confusion === other.id);
    let value = misses ? 100 + Math.min(10,misses)*30 : 0;
    if (bird.groupId === other.groupId) value += audio ? 3 : 9;
    if (audio) {
      const match = recordingSimilarity(atlas?.recordings?.[bird.id]?.focus,atlas?.recordings?.[other.id]?.focus);
      if (match!=null) value += level==='Beginner' ? Math.floor((20-match)/2) : match;
    }
    if (!audio && (pair?.first === other.id || pair?.second === other.id)) value += 25;
    if (features.size) value += Math.min(8,[...traits(other)].filter(t => features.has(t)).length*2);
    if (atlas?.habitats?.[other.id]?.some(h => habitats.has(h))) value += 3;
    if (nearby.has(other.id)) value += 4;
    return value;
  }
  const seen = new Set([taxon(bird.id)]);
  const ranked = shuffled(pool).filter(b => !seen.has(taxon(b.id))).map(b => ({b, score:score(b)}))
    .sort((a,b) => b.score-a.score).map(r => r.b);
  const first = ranked[0];
  if (!first) return [];
  const lock = history?.mixups?.[first.id] || history?.confusion === first.id ||
    (!audio && pair && [pair.first,pair.second].includes(first.id));
  const peers = ranked.filter(b=>b.groupId===bird.groupId);
  const choices = [];
  function add(b) {
    if (seen.has(taxon(b.id))) return;
    choices.push(b);
    seen.add(taxon(b.id));
  }
  // Keep the strongest mix-up and vary the other options without signaling
  // the answer through a single pair of birds from the same group.
  if (!beginner && peers.length>=3 && peers[0]===first) {
    add(first);
    for (const b of shuffled(peers.slice(1,9))) {
      add(b);
      if (choices.length===3) return choices;
    }
  } else if (lock || ranked.length<=3) add(first);
  const groups = new Set([bird.groupId,...choices.map(b=>b.groupId)]);
  const shortlist = [first,...shuffled(ranked.slice(1,11)),...ranked.slice(11)];
  for (const varied of [true,false]) {
    for (const b of shortlist) {
      if (varied && groups.has(b.groupId)) continue;
      add(b);
      groups.add(b.groupId);
      if (choices.length===3) return choices;
    }
  }
  return choices;
}

export function draw(birds, settings, records, mode, atlas, number, lastId, earRecords = {}, anticipatingAudio, recent = []) {
  const ear = mode === 'Ear' || mode === 'EarDue' || mode === 'SeasonEar' || (mode === 'Lesson' && number % 3 === 0);
  const sounds = ear ? birds.filter(b => atlas?.recordings[b.id]) : [];
  const audio = sounds.length >= 2;
  if (audio) records = earRecords;
  const count = clock(records) + Number(anticipatingAudio === audio);
  const pool = audio ? sounds : birds;
  if (mode === 'Personal') {
    const personal = personalPairs(pool,records);
    const fresh = personal.filter(p => p.first !== lastId && p.second !== lastId);
    const choices = fresh.length ? fresh : personal;
    const pair = choices[Math.floor(Math.random() ** 2 * choices.length)];
    if (pair) {
      const options = pool.filter(b => b.id === pair.first || b.id === pair.second);
      const card = question(options, {...settings,selectedGroups:[]});
      adaptPhoto(card,records[card.bird.id],'Intermediate',count);
      return card;
    }
  }
  if (mode === 'Lookalikes') {
    const pair = shuffled(pairs).find(p => ![p.first,p.second].includes(lastId)) || pairs[0];
    const options = shuffled(pool.filter(b => [pair.first,pair.second].includes(b.id)));
    const card = question(options,settings);
    adaptPhoto(card,records[card.bird.id],'Intermediate',count);
    return { ...card, pair };
  }
  let targets = pool.filter(b => !settings.selectedGroups.length || settings.selectedGroups.includes(b.groupId));
  if (!targets.length) targets = pool;
  const regional = !!settings.region && ['Sight','Ear','Practice','Lesson','SeasonSight','SeasonEar'].includes(mode);
  const optionPool = regional ? regionalFocus(targets, records) : pool;
  if (regional) {
    // A previously studied bird outside the discovery range can still be due.
    targets = optionPool.concat(targets.slice(optionPool.length).filter(b=>isDue(records[b.id],count)));
  }
  // Exclude the current card before prioritizing reviews. Its pending answer
  // can change its due status before the preloaded question is displayed.
  if (targets.length > 1 && mode !== 'Mistakes') targets = targets.filter(b => b.id !== lastId);
  let trail = [];
  if (mode === 'Lesson' && lastId) {
    trail = [...recent.slice(-2),lastId];
    const avoid = new Set(trail.map(taxon));
    const fresh = targets.filter(b=>!avoid.has(taxon(b.id)));
    const distinct = fresh.length ? fresh : targets.filter(b=>taxon(b.id)!==taxon(lastId));
    if (distinct.length) targets = distinct;
  }
  if (mode==='Lesson') {
    // Leave due dates intact for explicit reviews. Never empty a small deck.
    const now = Date.now();
    const rested = targets.filter(b=>{
      const m = records[b.id]?.memory;
      return !(m?.misses>=2 && count-m.last<30 && now-m.anchor<6*86400000);
    });
    if (rested.length) targets = rested;
  }
  const due = targets.filter(b => isDue(records[b.id],count));
  const oldestDue = due.reduce((min,b)=>Math.min(min,records[b.id].reviewAt ?? 0),Infinity);
  const reviews = due.filter(b=>(records[b.id].reviewAt ?? 0)<=oldestDue+12*3600000);
  const interval = mode!=='Lesson' || due.length<5 ? 2 : due.length<16 ? 4 : 8;
  const unseen = targets.filter(b => !records[b.id]);
  if (mode === 'Mistakes') targets = targets.filter(b => records[b.id]?.incorrect);
  else if (mode === 'Due' || mode === 'EarDue') {
    if (reviews.length) targets = reviews;
  } else if (unseen.length && (!reviews.length || count%interval===interval-1)) targets = unseen;
  else if (reviews.length) targets = reviews;
  else {
    // A fully studied small deck stays playable. Rotate oldest first.
    const last = b => records[b.id]?.memory?.last ?? -1;
    const oldest = Math.min(...targets.map(last));
    targets = targets.filter(b => last(b)===oldest);
  }
  const candidates = targets.filter(b => b.id !== lastId);
  if (candidates.length) targets = candidates;
  // Seasonal weighting can only refine an already scheduled unseen slot.
  if (regional && count%4===3 && targets.every(b=>!records[b.id])) {
    const arrivals = seasonalAdditions(targets,atlas,settings);
    if (arrivals.length) targets=arrivals;
  }
  const target = regional ? regionalPick(targets, records, Math.random, count) : targets[Math.floor(Math.random()*targets.length)];
  const history = records[target.id];
  const level = difficulty(history, settings.difficulty === 'easy', records);
  const beginner = !audio && level === 'Beginner';
  const ranked = settings.difficulty !== 'easy' || mode === 'Mistakes';
  const choices = ranked ? [target,...alternatives(optionPool,target,history,atlas,beginner,audio,level)] : optionPool;
  const card = question(choices, settings, lastId, target);
  if (mode==='Lesson') card.trail = trail;
  if (!audio) adaptPhoto(card, history, level, count);
  if (!audio) return { ...card, audio };
  const id = card.bird.id;
  const files = [atlas.recordings[id], ...(atlas.alternates?.[id] || [])].map(t => t.file || id);
  const fresh = files.filter(file => file !== history?.file);
  return { ...card, audio, track: fresh.length ? shuffled(fresh)[0] : files[0] };
}

// Use local calendar dates, including across daylight-saving and year boundaries.
// Facts stay separate from species IDs and never affect scheduling.
export const expeditions = [
  ['Winter Wings', 'ducks-geese-and-swans'],
  ['Birds of Prey', 'hawks-kites-eagles-and-allies'],
  ['Spring Migration', 'wood-warblers'],
  ['Dawn Chorus', 'thrushes'],
  ['Tropical Colors', 'parrots'],
  ['Coastal Birds', 'plovers-sandpipers-and-allies'],
  ['Summer Skies', 'swifts-and-hummingbirds'],
  ['River Watch', 'pelicans-herons-ibises-and-allies'],
  ['Forest Rhythms', 'woodpeckers'],
  ['Moonlit Flight', 'owls'],
  ['Clever Corvids', 'jays-magpies-and-crows'],
  ['Winter Finches', 'finches-and-allies']
];
export const titles = ['Fledgling','Birdwatcher','Observer','Field Birder','Naturalist','Field Expert','Ornithologist','Master Birder'];
export const ranksAt = [0,10,25,50,100,250,500,1000];

export function trackFieldFacts(next, previous, {id, hit, run, length, correct, area, choices, now, group}) {
  const book = next[facts] = {...next[facts]};
  book.run = Math.max(book.run || 0, run);
  if (length) {
    book.flight = 1;
    if (length === 20 && correct === length) book.perfect = 1;
    if (now.getHours() < 8) book.early = 1;
    if (now.getHours() >= 20) book.owl = 1;
  }
  if (!hit) {
    book['miss:'+id] = Math.floor(+now/1000);
    return;
  }
  if (area) {
    book['area:'+area] = 1;
    const monday = new Date(now);
    monday.setDate(now.getDate() - (now.getDay()+6)%7);
    const week = dayKey(monday).split('-').map(x=>x.padStart(2,'0')).join('-');
    book['visit:'+week+':'+area] = 1;
  }
  if (group===expeditions[now.getMonth()][1])
    book['trip:'+now.getFullYear()+'-'+(now.getMonth()+1)+':'+id] = 1;
  if (rank(next[id]) === 3) book['master:'+id] = 1;
  const miss = book['miss:'+id];
  if (miss && +now/1000 - miss >= 86400) {
    book['recall:'+id] = 1;
    for (const other of choices) if (previous?.mixups?.[other])
      book['pair:'+ [id,other].sort().join('|')] = 1;
  }
}

export function missions(birds, sight, ear, goal = 10, now = new Date()) {
  const key = dayKey(now), weekday = (now.getDay()+6)%7;
  const active = new Set(), hits = new Set();
  function history(records) {
    const species = new Set();
    let answers = records[calendar]?.[key]?.total || 0;
    for (const [date, score] of Object.entries(records[calendar] || {})) if (score.total) active.add(date);
    for (const [id,r] of Object.entries(records)) {
      if (r.correct > 0) species.add(id);
      if (r.lastCorrectDay === key) hits.add(id);
      answers += r.days?.[key] || 0;
      for (const [date,n] of Object.entries(r.days || {})) if (n>0) active.add(date);
    }
    return {species,answers};
  }
  const visual = history(sight), audio = history(ear);
  const both = [...visual.species].filter(id=>audio.species.has(id)).length;
  const groups = new Set(birds.filter(b=>hits.has(b.id)).map(b=>b.groupId));
  const week = Array.from({length:7},(_,i)=>{
    const day = new Date(now);
    day.setDate(day.getDate()+i-weekday);
    return i<=weekday && active.has(dayKey(day));
  });
  function item(id,title,count,levels,unit) {
    const tier = levels.filter(n=>count>=n).length;
    const target = levels[tier] ?? levels.at(-1);
    return {id,title,count,tier,target,unit,levels,complete:count>=target};
  }
  const quests = [
    item('goal','Daily goal',visual.answers+audio.answers,[goal]),
    item('identify','Identify 3 species',hits.size,[3]),
    now.getDate()%2 ? item('groups','Identify 3 groups',groups.size,[3]) : item('ear','Try 2 by ear',audio.answers,[2])
  ];
  const book = {...sight[facts]};
  for (const [key,n] of Object.entries(ear[facts] || {})) {
    book[key] = key.startsWith('at:') ? Math.min(book[key] ?? n,n) : Math.max(book[key] || 0,n);
  }
  for (const mode of [sight,ear]) {
    for (const [id,entry] of Object.entries(mode)) if (rank(entry)===3) book['master:'+id] = 1;
  }
  const totals = {};
  for (const key of Object.keys(book)) {
    const prefix = key.split(':')[0];
    totals[prefix] = (totals[prefix] || 0)+1;
  }
  const badges = [
    item('sight','Sharp eyes',visual.species.size,[1,10,25,50,100,250,500,1000],'species by sight'),
    item('sound','Song finder',audio.species.size,[1,5,15,30,75,150,300],'species by ear'),
    item('both','Sight & sound',both,[1,5,10,25,50,100,200],'species both ways'),
    item('days','Field regular',active.size,[3,7,14,30,60,100,365],'active days'),
    item('flight','First Flight',book.flight || 0,[1],'completed lesson'),
    item('fire','On Fire',book.run || 0,[3, 5, 10, 15],'correct in a row'),
    item('perfect','Flawless',book.perfect || 0,[1],'perfect 20-question lesson'),
    item('globe','Globe Trotter',totals.area || 0,[2, 3, 4, 6],'continents in regional practice'),
    item('owl','Night Owl',book.owl || 0,[1],'lesson after 8 pm'),
    item('early','Early Bird',book.early || 0,[1],'lesson before 8 am'),
    item('pair','Double Take',totals.pair || 0,[1, 3, 5, 10],'mix-ups corrected on a later day'),
    item('recall','Total Recall',totals.recall || 0,[1, 5, 10, 25],'missed species recalled after a day'),
    item('natural','Naturalist',totals.master || 0,[5, 20, 50, 100],'species mastered'),
    item('brain','BirdBrain',new Set([...visual.species,...audio.species]).size,[100, 250, 500, 1000],'unique species identified')
  ];
  for (const b of badges) b.earnedAt = book['at:'+b.id+':'+b.tier];
  const cursor = new Date(now);
  if (!active.has(key)) cursor.setDate(cursor.getDate()-1);
  let streak = 0;
  while (active.has(dayKey(cursor))) {
    streak++;
    cursor.setDate(cursor.getDate()-1);
  }
  const mastered = totals.master || 0;
  const tier = ranksAt.filter(x=>x<=mastered).length-1;
  const title = titles[tier], nextRank = ranksAt[tier+1];
  const month = now.getFullYear()+'-'+(now.getMonth()+1);
  const trips = {};
  for (const k of Object.keys(book)) if (k.startsWith('trip:')) {
    const key = k.split(':')[1];
    trips[key] = (trips[key] || 0)+1;
  }
  const awards = Object.keys(trips).filter(k=>trips[k]>=5);
  const expedition = {month, count:trips[month]||0, awards, name:expeditions[now.getMonth()][0]};
  return {mastered,title,nextRank,tier,expedition,quests,badges,weekday,week,days:week.filter(Boolean).length,streak};
}

export function rewards(before,after) {
  const messages = after.badges.filter((b,i)=>b.tier>before.badges[i].tier).map(b=>b.title+' · Level '+b.tier);
  if (after.streak > before.streak) {
    const n = after.streak;
    const milestone = [3,7,14,30,60,100,365].includes(n) || n%100===0;
    messages.unshift(n===1 ? 'Streak started' : n+'-day streak'+(milestone?' · Milestone!':''));
  }
  if (after.days>=4 && before.days<4) messages.push('Weekly goal reached');
  const finished = after.quests.filter((q,i)=>q.complete && !before.quests[i].complete);
  if (finished.length) messages.push(after.quests.every(q=>q.complete) ? 'All daily quests complete' :
    'Quest complete · '+finished.map(q=>q.title).join(' + '));
  return messages;
}
