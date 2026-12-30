import habitats from './birdingTrail.json' with { type: 'json' };
import { question, shuffled, taxon } from './quiz.js';
import { facts } from './profileProgress.js';

export const trailSteps = habitats.flatMap((habitat, unit) =>
  ['First sightings', 'New neighbors', 'Field check'].map((title, stage) => {
    const count = stage < 2 ? 4 : unit ? 10 : 8;
    return {habitat, unit, stage, title, count, goal: Math.ceil(count * .75),
      key: 'trail:v1:' + habitat.id + ':' + stage, index: unit * 3 + stage};
  }));

export const bestScore = (step, records) => records[facts]?.[step.key] || 0;

export function currentStep(records) {
  const index = trailSteps.findIndex(step => bestScore(step, records) < step.goal);
  return index < 0 ? trailSteps.length : index;
}

// trackFieldFacts creates a fresh facts object for each answer.
export function finishStep(step, records, correct, total) {
  if (total === step.count && correct <= total && correct > bestScore(step, records))
    records[facts][step.key] = correct;
}

export function trailBirds(step, birds, records) {
  const lookup = new Map(birds.map(bird => [bird.id, bird]));
  let ids = step.habitat.birds;
  if (step.stage < 2) ids = ids.slice(step.stage * 4, step.stage * 4 + 4);
  else if (step.unit) {
    const accuracy = id => {
      const {correct = 0, incorrect = 0} = records[id] || {};
      return correct / Math.max(1, correct + incorrect);
    };
    const older = habitats.slice(0, step.unit).flatMap(h => h.birds);
    ids = ids.concat(older.sort((a,b) => accuracy(a) - accuracy(b)).slice(0,2));
  }
  return ids.map(id => lookup.get(id)).filter(Boolean);
}

export function trailLesson(index, birds, records, imageCount = 3) {
  const step = trailSteps[index];
  if (!step || index > currentStep(records)) return null;
  const pool = trailBirds(step, birds, records);
  if (new Set(pool.map(b => taxon(b.id))).size !== step.count || pool.some(b => !b.photos.length)) return null;
  const options = {selectedGroups:[], imageCount:Math.max(1, Math.min(imageCount, 3))};
  const cards = shuffled(pool).map(bird => question(pool, options, null, bird));
  return {step, cards, pool, replay:index<currentStep(records)};
}

export function trailDestination({step, replay}, {correct,total}) {
  if (replay) return 'replay';
  if (total!==step.count || correct<step.goal) return 'retry';
  if (step.index+1===trailSteps.length) return 'finish';
  return step.stage===2 ? 'unit' : 'lesson';
}
