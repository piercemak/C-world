import { question, shuffled } from './quiz.js';
import pairs from './pairs.json' with { type: 'json' };

export const dayKey = date => [date.getFullYear(), date.getMonth()+1, date.getDate()].join('-');

export function activity(records, now = new Date()) {
  const days = {};
  for (const record of Object.values(records)) {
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
  const ordered = region ? (area?.periods[season] || []).map(id => index.get(id)).filter(Boolean) : birds;
  const results = ordered.filter(b => (!habitat || atlas?.habitats[b.id]?.includes(habitat)) &&
    (!ear || atlas?.recordings[b.id]));
  return region ? results.slice(0,40) : results;
}

export const isDue = record => record && (record.reviewAt ? record.reviewAt <= Date.now() : record.incorrect > record.correct);

export function updateRecord(previous, hit, unsure, wrong, now = new Date()) {
  const date = dayKey(now);
  const days = previous?.days || {};
  return { ...previous, correct: (previous?.correct || 0) + Number(hit),
    incorrect: (previous?.incorrect || 0) + Number(!hit),
    days: { ...days, [date]: (days[date] || 0) + 1 },
    discovery: previous?.discovery || (hit ? +now : undefined),
    confusion: hit ? previous?.confusion : wrong,
    reviewAt: +now + (hit && !unsure ? 86400000 * Math.min(14, 1 + (previous?.correct || 0)) : 0) };
}

export function draw(birds, settings, records, mode, atlas, number, lastId) {
  const ear = mode === 'Ear' || (mode === 'Lesson' && number % 3 === 0);
  const sounds = ear ? birds.filter(b => atlas?.recordings[b.id]) : [];
  const audio = sounds.length >= 2;
  const pool = audio ? sounds : birds;
  if (mode === 'Lookalikes') {
    const pair = shuffled(pairs).find(p => ![p.first,p.second].includes(lastId)) || pairs[0];
    const options = shuffled(pool.filter(b => [pair.first,pair.second].includes(b.id)));
    return { ...question(options,settings), pair };
  }
  let targets = pool.filter(b => !settings.selectedGroups.length || settings.selectedGroups.includes(b.groupId));
  if (!targets.length) targets = pool;
  const reviews = targets.filter(b => isDue(records[b.id]));
  if (mode === 'Mistakes') targets = targets.filter(b => records[b.id]?.incorrect);
  else if (reviews.length && (mode === 'Due' || number % 2 === 1)) targets = reviews;
  else if (mode === 'Lesson' && targets.some(b => !records[b.id])) targets = targets.filter(b => !records[b.id]);
  const candidates = targets.filter(b => b.id !== lastId);
  if (candidates.length) targets = candidates;
  const target = targets[Math.floor(Math.random()*targets.length)];
  const card = question(pool, settings, lastId, target);
  const wrong = pool.find(b => b.id === records[card.bird.id]?.confusion);
  if (wrong && !card.options.includes(wrong)) {
    card.options[card.options.findIndex(b => b !== card.bird)] = wrong;
  }
  return { ...card, audio };
}
