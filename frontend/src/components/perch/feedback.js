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

// Short prompts name features. Only the individual photo owns ring coordinates.
const prompts = {
  "song-sparrow": {
    "Breast": "Do separate streaks continue down the breast, or is it plain below the throat?",
    "Face": "Trace the cheek. How strong are the dark stripes around it?"
  },
  "purple-finch": {
    "Face": "Compare the eyebrow and cheek pattern, especially on brown birds.",
    "Color": "On a male, how far does the red extend beyond the head?"
  },
  "downy-woodpecker": {
    "Bill": "Use the head as a ruler. How far does the bill project?",
    "Wings": "Compare the wing markings, then confirm with the bill in profile."
  },
  "coopers-hawk": {
    "Head": "Does the head look rounded or flatter across the top?",
    "Chest": "Compare the chest pattern, then check the head shape too."
  },
  "great-egret": {
    "Bill": "Check the bill color before comparing size.",
    "Legs": "Follow the legs down. Can you see the color of the feet?"
  },
  "mourning-dove": {
    "Wing": "Are there dark spots on the folded wing?",
    "Neck": "Look around the back of the neck for a half-collar."
  },
  "red-breasted-nuthatch": {
    "Face": "Does a dark stripe run through the eye?",
    "Breast": "Compare the breast color with the pale areas of the face."
  },
  "eurasian-blue-tit": {
    "Crown": "Does the cap look blue or like part of a black hood?",
    "Breast": "Trace the dark pattern from the chin toward the belly."
  },
  "common-wood-pigeon": {
    "Neck": "Look for a white neck patch. Young birds may lack it.",
    "Eye": "Compare the iris color, then check the neck."
  },
  "eurasian-coot": {
    "Shield": "What color is the shield just above the bill?",
    "Bill": "Is the bill one color, or does the tip contrast?"
  },
  "goldcrest": {
    "Face": "Look below the crown. Is there a bold stripe through the eye?",
    "Crown": "Follow the edge of the cap down to the eyebrow."
  },
  "carrion-crow": {
    "Nape": "Compare the back of the neck with the rest of the head.",
    "Eye": "Does the iris stand out against the dark face?"
  },
  "eurasian-curlew": {
    "Head": "How bold are the stripes across the head?",
    "Bill": "Does the bill curve evenly or bend more near the tip?"
  }
};
const axes = [["bill beak bills", "Compare the bill’s shape and size against the head."], ["breast chest belly underparts", "Follow the pattern from the throat down the breast."], ["eye eyes eyebrow mask face cheek", "Trace the markings around the eye and cheek."], ["wings wing wingbars", "Look for contrasting bars or patches on the folded wing."], ["tail undertail rump", "Compare the shape and markings at the tail."], ["crown crest head hood", "Compare the outline and pattern on top of the head."], ["legs feet", "Compare the length and color of the legs."]];

export function focusPrompt(bird,other,pair,feature,misses) {
  const prompt = prompts[pair?.first]?.[feature];
  if (prompt) return prompt;
  const words = b=>new Set(b.field_cue.toLowerCase().split(/[^a-z]+/));
  const a=words(bird), b=words(other);
  const shared=axes.filter(([keys])=>keys.split(' ').some(k=>a.has(k)) && keys.split(' ').some(k=>b.has(k)));
  const step=Math.max(0,misses-1);
  if (shared.length && step<shared.length) return shared[step][1];
  // When the two cues describe different features, direct attention to
  // each bird separately. A missing detail is not proof of its absence.
  const parts=["bill", "beak", "eyes", "eye", "eyebrow", "mask", "cheek", "face", "crown", "crest", "head", "throat", "nape", "neck", "chin", "breast", "chest", "belly", "wing", "wings", "tail", "rump", "legs", "feet", "back", "flank", "flanks", "underparts", "stripe", "spots", "streaks", "pattern", "silhouette", "shape", "size"];
  function part(words) {
    const matches=parts.filter(p=>words.has(p));
    return matches.length ? matches[step%matches.length] : null;
  }
  const left=part(a), right=part(b);
  if (left && right && left!==right) {
    return step%2 ? 'Start with the '+right+' on '+other.name+'. Then check the '+left+' on '+bird.name+'.'
      : 'Check the '+left+' on '+bird.name+' and the '+right+' on '+other.name+'.';
  }
  return shared.length ? shared[step%shared.length][1] : null;
}

export function comparisonPhotos(bird,original,other,pair,selected,misses=0) {
  const features = b=>new Set(b.photos.flatMap(p=>(p.guideMarks||[]).map(m=>m.feature)));
  const rival = features(other);
  // Keep the quiz photo in place for uncurated pairs. Prefer an alternate
  // of the chosen species that highlights the very same feature.
  const names = pair ? [...features(bird)].filter(name=>rival.has(name)).sort() :
    (original.guideMarks || []).map(m=>m.feature).filter(name=>
      other.photos.some(p=>!p.detail_only && p.guideMarks?.some(m=>m.feature===name)));
  const first = original.guideMarks?.find(m=>names.includes(m.feature))?.feature;
  const feature = names.includes(selected) ? selected : first && names.length ?
    names[(names.indexOf(first)+Math.max(0,misses-1))%names.length] : undefined;
  const supports = p=>p.guideMarks?.some(m=>m.feature===feature);
  const actual = feature && !supports(original) ? bird.photos.find(supports) : original;
  const candidates = feature ? other.photos.filter(p=>(pair || !p.detail_only) && supports(p)) : other.photos.filter(p=>!p.detail_only);
  const reference = candidates.find(p=>p.variant_label?.toLowerCase()===actual.variant_label?.toLowerCase()) || candidates[0] || other.photos[0];
  return {actual,reference,feature,names};
}

// Prioritize a shared comparison axis without revealing the rival's identity.
export function sightHints(bird, options, mistakes={}) {
  const rival=options.filter(o=>o.id!==bird.id && mistakes[o.id]>0)
    .sort((a,b)=>mistakes[b.id]-mistakes[a.id])[0];
  const matches=(b,keys)=>keys.split(' ').some(key=>b?.field_cue?.toLowerCase().split(/[^a-z]+/).includes(key));
  const relevant=axes.filter(([keys])=>matches(bird,keys));
  const shared=relevant.filter(([keys])=>matches(rival,keys));
  const count=mistakes[rival?.id]||0;
  const pool=shared.length?shared:relevant;
  const axis=pool.length?pool[count%pool.length][1]:'Start with the outline. Compare the proportions of the head, body and tail.';
  return [axis, bird.field_cue];
}
