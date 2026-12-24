import { rank } from './collection.js';
import { question, shuffled, taxon } from './quiz.js';
import pairs from './pairs.json' with { type: 'json' };

export const dayKey = date => [date.getFullYear(), date.getMonth()+1, date.getDate()].join('-');

export function activity(records, now = new Date(), earRecords = {}) {
  const days = {};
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

// Keep this schedule in sync with PerchProgress.record. Stability is the
// interval in seconds at which our estimated recall falls to 90%.
export const clock = records => Object.values(records).reduce((sum,r) => sum + (r.correct || 0) + (r.incorrect || 0), 0);
export const isDue = (record, count = 0, now = Date.now()) => !!record &&
  ((record.reviewAt != null ? record.reviewAt <= now : record.incorrect > record.correct) ||
    (record.memory?.after != null && count >= record.memory.after));

export function recall(record, now = Date.now()) {
  const m = record?.memory;
  if (!m?.seconds) return null;
  return 1 / (1 + Math.max(0, now - m.anchor) / (9000 * m.seconds));
}

export function schedule(previous, hit, unsure, now, count) {
  const old = previous?.memory;
  // Older browser scores have no memory anchor or modality.
  const level = old?.level ?? (rank(previous) === 3 ? 5 : rank(previous) === 2 ? 3 : previous?.correct >= 2 ? 2 : 1);
  if (!old && hit && !unsure && previous?.reviewAt > now) {
    // Recover the original anchor from the previous linear, day-based schedule.
    const seconds = Math.min(14, Math.max(1, previous.correct || 1)) * 86400;
    return {reviewAt:previous.reviewAt, memory:{level, seconds, anchor:previous.reviewAt - seconds*1000, lapses:0, after:null}};
  }
  const lapses = (old?.lapses ?? 0) + Number(!hit && level >= 2);
  const short = !hit || unsure || level === 0;
  if (!short && old && !isDue(previous, count - 1, now)) {
    return { memory:old, reviewAt:previous.reviewAt };
  }
  const next = short ? Number(hit) : Math.min(6, level + 1);
  const base = [600,1800,86400,259200,604800,1209600,2592000][next];
  const forgotten = level >= 2 && old ? Math.max(0, 0.9 - recall(previous, now)) : 0;
  const growth = level === 6 ? Math.max(base, old.seconds * 1.6) : base;
  const seconds = short ? base : Math.min(180 * 86400,
    Math.round(growth * (1 + Math.min(0.5, forgotten * 2)) / (1 + Math.min(4,lapses) * 0.15)));
  const after = short ? count + (hit ? 6 : 3) : null;
  return {memory:{level:next, anchor:now, seconds, lapses, after}, reviewAt:now + seconds * 1000};
}

export function updateRecord(previous, hit, unsure, wrong, now = new Date(), count = 1, file) {
  const date = dayKey(now);
  const days = previous?.days || {};
  return { ...previous, correct: (previous?.correct || 0) + Number(hit),
    incorrect: (previous?.incorrect || 0) + Number(!hit),
    days: { ...days, [date]: (days[date] || 0) + 1 },
    discovery: previous?.discovery || (hit ? +now : undefined),
    mixups: hit ? previous?.mixups : {...previous?.mixups, [wrong]: (previous?.mixups?.[wrong] || 0) + 1},
    confusion: hit ? previous?.confusion : wrong,
    file, ...schedule(previous, hit, unsure, +now, count) };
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
  // Regional lists are ordered by observation frequency. Flatten the bias as coverage grows.
  const coverage = (pool.length - unseen + learned) / (2 * pool.length);
  const power = category === 0 ? 1 + 2 * (1 - Math.min(1, coverage * 2)) : 1;
  return choices[Math.floor(random() ** power * choices.length)];
}

export function difficulty(record, easy = false) {
  const level = record?.memory?.level || 0;
  const hits = record?.correct || 0;
  const accuracy = hits / (hits + (record?.incorrect || 0) || 1);
  if (easy || level < 2 || accuracy < .5) return 'Beginner';
  if (level >= 5 && accuracy >= .8) return 'Expert';
  if (level >= 4 && accuracy >= .65) return 'Advanced';
  return 'Intermediate';
}

function adaptPhoto(card, history, level) {
  card.difficulty = level;
  const full = shuffled(card.bird.photos.filter(p => !p.detail_only));
  const fresh = full.filter(p => p.file !== history?.file);
  const pool = fresh.length ? fresh : full;
  const variant = p => /female|juvenile|immature|nonbreeding|eclipse/i.test(p.variant_label || '');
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

export function draw(birds, settings, records, mode, atlas, number, lastId, earRecords = {}, anticipatingAudio) {
  const ear = mode === 'Ear' || mode === 'EarDue' || mode === 'SeasonEar' || (mode === 'Lesson' && number % 3 === 0);
  const sounds = ear ? birds.filter(b => atlas?.recordings[b.id]) : [];
  const audio = sounds.length >= 2;
  if (audio) records = earRecords;
  const count = clock(records) + Number(anticipatingAudio === audio);
  const pool = audio ? sounds : birds;
  if (mode === 'Lookalikes') {
    const pair = shuffled(pairs).find(p => ![p.first,p.second].includes(lastId)) || pairs[0];
    const options = shuffled(pool.filter(b => [pair.first,pair.second].includes(b.id)));
    return { ...question(options,settings), pair };
  }
  let targets = pool.filter(b => !settings.selectedGroups.length || settings.selectedGroups.includes(b.groupId));
  if (!targets.length) targets = pool;
  const regional = !!settings.region && ['Sight','Ear','Practice','Lesson','SeasonSight','SeasonEar'].includes(mode);
  // Exclude the current card before prioritizing reviews. Its pending answer
  // can change its due status before the preloaded question is displayed.
  if (targets.length > 1 && mode !== 'Mistakes') targets = targets.filter(b => b.id !== lastId);
  const reviews = targets.filter(b => isDue(records[b.id],count));
  if (mode === 'Mistakes') targets = targets.filter(b => records[b.id]?.incorrect);
  else if (!regional && reviews.length && (mode === 'Due' || mode === 'EarDue' || number % 2 === 1)) targets = reviews;
  else if (!regional && mode === 'Lesson' && targets.some(b => !records[b.id])) targets = targets.filter(b => !records[b.id]);
  const candidates = targets.filter(b => b.id !== lastId);
  if (candidates.length) targets = candidates;
  const target = regional ? regionalPick(targets, records, Math.random, count) : targets[Math.floor(Math.random()*targets.length)];
  const history = records[target.id];
  const level = difficulty(history, settings.difficulty === 'easy');
  const beginner = !audio && level === 'Beginner';
  const card = question(pool, beginner ? {...settings,difficulty:'diverse'} : settings, lastId, target);
  if (!audio) adaptPhoto(card, history, level);
  const common = Object.entries(history?.mixups || {}).sort((a,b)=>b[1]-a[1]);
  const wrong = common.map(([id])=>pool.find(b=>b.id===id)).find(Boolean) || pool.find(b=>b.id===history?.confusion);
  if (wrong && taxon(wrong.id) !== taxon(card.bird.id) && card.options.length > 1 && !card.options.some(option => taxon(option.id) === taxon(wrong.id))) {
    card.options[card.options.findIndex(b => b !== card.bird)] = wrong;
  }
  if (!audio) return { ...card, audio };
  const id = card.bird.id;
  const files = [atlas.recordings[id], ...(atlas.alternates?.[id] || [])].map(t => t.file || id);
  const fresh = files.filter(file => file !== history?.file);
  return { ...card, audio, track: fresh.length ? shuffled(fresh)[0] : files[0] };
}
