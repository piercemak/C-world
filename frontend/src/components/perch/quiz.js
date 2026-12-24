// Rebuilt from the publicly served question and gallery responses.
export function shuffled(items) {
  const copy = [...items];
  for (let i = copy.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [copy[i], copy[j]] = [copy[j], copy[i]];
  }
  return copy;
}

// Preserve historical IDs for progress, but never pit the same taxon against itself.
const aliases = new Map([
  ['hoary-redpoll', 'common-redpoll'],
  ['northwestern-crow', 'american-crow'],
  ['pacific-slope-flycatcher', 'cordilleran-flycatcher'],
]);
export const taxon = id => aliases.get(id) ?? id;

export function question(birds, settings, lastId, target) {
  const pool = birds.filter(b => !settings.selectedGroups.length || settings.selectedGroups.includes(b.groupId));
  const eligible = pool.length ? pool : birds;
  const choices = eligible.length > 1 ? eligible.filter(b => b.id !== lastId) : eligible;
  const bird = target ?? choices[Math.floor(Math.random() * choices.length)];
  const seen = new Set([taxon(bird.id)]);
  const others = shuffled(birds).filter(candidate => {
    const key = taxon(candidate.id);
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
  // As on Perch, small groups can borrow distractors from the rest of the deck.
  if (settings.difficulty === 'diverse') {
    others.sort((a,b) => Number(a.groupId === bird.groupId) - Number(b.groupId === bird.groupId));
  } else if (settings.difficulty === 'normal') {
    others.sort((a, b) => Number(b.group === bird.group) - Number(a.group === bird.group));
  }
  return { bird, options: shuffled([bird, ...others.slice(0, 3)]),
    photos: shuffled(bird.photos).sort((a,b) => Number(!!a.detail_only) - Number(!!b.detail_only)).slice(0, settings.imageCount) };
}

export function regionalBirds(birds, region, date = new Date()) {
  if (!region) return birds;
  const period = Math.floor((date.getMonth() + 1) / 3) * 3 || 12;
  const index = new Map(birds.map(b => [b.id, b]));
  return region.periods[period].map(id => index.get(id)).filter(Boolean);
}
