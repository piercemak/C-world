// Swift Codable dates count seconds from 2001. JS dates count milliseconds from 1970.
const epoch = Date.UTC(2001, 0, 1);
const toApple = ms => ms == null ? undefined : (ms - epoch) / 1000;
const fromApple = seconds => seconds == null ? undefined : seconds * 1000 + epoch;
export const facts = Symbol('field badge history');
export const calendar = Symbol('daily scores');

export function readHistory(mode) {
  const records = { [facts]:mode.badgeFacts || {}, [calendar]: mode.daily || {} };
  for (const [id, score] of Object.entries(mode.scores)) {
    const r = mode.reviews?.[id];
    const { due, file, priorPhotos, anchor, ...memory } = r || {};
    records[id] = {
      correct: score.correct, incorrect: score.total - score.correct,
      lastCorrectDay: mode.lastCorrectDay?.[id], discovery: fromApple(mode.discoveries?.[id]),
      mixups: mode.confusions?.[id], file, priorPhotos, reviewAt: fromApple(due),
      memory: r && { ...memory, anchor: fromApple(anchor) },
    };
  }
  return records;
}

export function writeHistory(records, previous = {}) {
  const mode = { easy:false, imageCount:3, groups:[], ...previous, scores:{}, reviews:{},
    lastCorrectDay:{}, discoveries:{}, confusions:{}, daily:{...records[calendar]} };
  if (records[facts]) mode.badgeFacts = records[facts];
  else delete mode.badgeFacts;
  for (const [id, r] of Object.entries(records)) {
    const correct = r.correct || 0;
    mode.scores[id] = { correct, total:correct + (r.incorrect || 0) };
    if (r.lastCorrectDay) mode.lastCorrectDay[id] = r.lastCorrectDay;
    if (r.discovery != null) mode.discoveries[id] = toApple(r.discovery);
    if (r.mixups) mode.confusions[id] = r.mixups;
    if (r.reviewAt != null) {
      const m = r.memory || {};
      mode.reviews[id] = { level:0, last:0, ...m, after:m.after ?? undefined,
        due:toApple(r.reviewAt), anchor:toApple(m.anchor), file:r.file || '', priorPhotos:r.priorPhotos };
    }
    for (const [day, n] of Object.entries(r.days || {})) {
      const old = mode.daily[day] || { total:0, correct:0 };
      mode.daily[day] = { total:old.total+n, correct:old.correct+(r.correctDays?.[day] || 0) };
    }
  }
  return mode;
}

export function preferences(s) {
  return { easy:s.difficulty === 'easy', groups:s.selectedGroups || [], favorites:s.favorites || [],
    lessonLength:s.length || 10, dailyGoal:s.goal || 10, retention:s.retention || 90, imageCount:s.imageCount || 3,
    localFilter:{ region:s.region || '', period:Number(s.period || 0), habitat:s.habitat || '' } };
}

export function readSettings(s) {
  return { difficulty:s.easy ? 'easy':'normal', selectedGroups:s.groups, favorites:s.favorites || [],
    length:s.lessonLength || 10, goal:s.dailyGoal || 10, retention:s.retention || 90, imageCount:s.imageCount,
    region:s.localFilter?.region || '', period:s.localFilter?.period || 0, habitat:s.localFilter?.habitat || '' };
}

// Preserve unacknowledged milestones without retrying additive counters or
// resurrecting a cleared profile. A concurrent edit needs a sent-state baseline.
export function reconcileProgress(sent, remote, again) {
  let current = remote, base = again ? sent.current : remote;
  for (const mode of ['sight','audio']) {
    const before = sent.base[mode].badgeFacts || {};
    const accepted = remote[mode].badgeFacts || {};
    const facts = {...accepted};
    const pending = {...sent.current[mode].badgeFacts};
    let changed = false;
    for (const [key,value] of Object.entries(pending)) {
      if (value === before[key]) continue;
      const saved = accepted[key];
      if (saved != null && (key.startsWith('at:') ? saved <= value : saved >= value)) continue;
      changed = true;
      facts[key] = value;
      if (saved == null) delete pending[key];
      else pending[key] = saved;
    }
    if (changed) {
      current = {...current,[mode]:{...remote[mode],badgeFacts:facts}};
      if (again) base = {...base,[mode]:{...base[mode],badgeFacts:pending}};
    }
  }
  return {base,current,waitingForFacts:current!==remote};
}
