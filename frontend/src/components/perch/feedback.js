import {taxon} from './quiz.js';
import lessons from './field-lessons.json' with { type: 'json' };

export function feedback(bird, selected, options, record, audio, pair) {
  const correct = bird.id === selected;
  const misses = b => record?.mixups?.[b.id] || 0;
  const rival = correct
    ? options.filter(b=>b.id !== bird.id && misses(b)).sort((a,b)=>misses(b)-misses(a))[0]
    : options.find(b=>b.id === selected);
  let personal = '';
  if (correct && rival) personal = 'You distinguished ' + bird.name + ' from ' + rival.name +
    (audio ? ' by ear' : ' by sight') + ' after a previous mix-up.';
  if (!correct && rival && misses(rival) > 1) personal = 'You’ve chosen ' + rival.name + ' for ' +
    bird.name + ' ' + misses(rival) + (audio ? ' times by ear.' : ' times by sight.');
  if (audio) return {personal, context:correct ? 'Listen again and follow the spacing between notes.' :
    'Compare the two recordings. Loop a phrase and listen for changes in pitch, spacing and note length.'};
  if (pair) return {personal,context:pair.shared,next:pair.takeaway};
  if (!rival) return {personal};
  const a = taxon(bird.id), b = taxon(rival.id);
  const contrast = lessons.contrasts[a+' '+b] ?? lessons.contrasts[b+' '+a];
  if (contrast) return {personal,...contrast};
  const shared = lessons.overlaps.find(([ids])=>ids.includes(a) && ids.includes(b))?.[1] ||
    (bird.groupId===rival.groupId && lessons.shared[bird.groupId]);
  return {personal,context:shared || 'Compare the bill, head and tail shapes before checking color.',
    next:correct ? rival.name + ' · ' + rival.field_cue : ''};
}
