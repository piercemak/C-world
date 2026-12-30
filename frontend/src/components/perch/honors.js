export function recordHonor(honors, bird, file, audio, before, after) {
  if (!audio && before === 0 && after > 0)
    honors.set('photo:' + bird.id, { name: bird.name, file });
  const key = (audio ? 'ear:' : 'sight:') + bird.id;
  if (before !== 3 && after === 3)
    honors.set(key, { mastered: true, name: bird.name + (audio ? ' by ear' : ' by sight') });
  if (after !== 3) honors.delete(key);
}

export function summarizeHonors(honors) {
  const entries = [...honors.values()];
  if (!entries.length) return null;
  const mastered = entries.filter(e => e.mastered);
  const birds = entries.filter(e => !e.mastered);
  const headline = mastered.length
    ? mastered.length === 1 ? 'Species mastered' : mastered.length + ' skills mastered'
    : birds.length === 1 ? 'New species unlocked' : birds.length + ' species unlocked';
  const rewards = [
    mastered.length === 1 ? mastered[0].name : mastered.length ? mastered.length + ' mastered' : '',
    birds.length === 1 && !mastered.length ? birds[0].name : birds.length ? birds.length + ' new in Field Guide' : ''
  ].filter(Boolean);
  return { headline, rewards, summary: rewards.join(' · '), mastery: !!mastered.length, file: birds[0]?.file };
}

export const streakMilestone = days => [7, 30, 50, 100, 365].includes(days);
