import { shuffled,taxon } from './quiz.js';

export const stages = ['Partial view','Close-up','Silhouette'];
export const prompts = ['Use the visible colors and feather patterns.',
  'Study the shape and edges of this field mark.', 'Compare the bill, posture, wings and tail.'];

export function challenge(birds) {
  const shapes = birds.filter(b=>b.photos.some(p=>p.silhouette?.length>=6));
  const final = shuffled(shapes).slice(0,3);
  const reserved = new Set(final.map(b=>taxon(b.id)));
  const marked = birds.filter(b=>!reserved.has(taxon(b.id)) && b.photos.some(p=>p.guideMarks?.length));
  if (final.length<3 || marked.length<6) return [];
  return [...shuffled(marked).slice(0,6), ...final].map((bird,i)=>{
    const stage = Math.floor(i/3);
    const outline = stage===2;
    const photos = bird.photos.filter(p=>outline ? p.silhouette?.length>=6 : p.guideMarks?.length);
    const seen = new Set([taxon(bird.id)]);
    const choices = shuffled(outline ? shapes : birds).filter(b=>{
      const id = taxon(b.id);
      if (seen.has(id) || (outline && b.groupId===bird.groupId)) return false;
      seen.add(id);
      return true;
    });
    if (stage===1) choices.sort((a,b)=>Number(b.groupId===bird.groupId)-Number(a.groupId===bird.groupId));
    return {bird,stage,photos:[shuffled(photos)[0]],options:shuffled([bird,...choices.slice(0,3)])};
  });
}

// A square viewport, clamped to the actual photograph even at the edges.
export function cropStyle(mark,stage,{w,h}) {
  const fraction = stage===0 ? 0.65 : Math.min(.45,Math.max(.28,mark.diameter*2));
  const side = Math.min(w*fraction,h);
  const offset = (v,span) => -100*Math.max(0,Math.min(span-side,span*v-side/2))/side+'%';
  return {width:100*w/side+'%',height:100*h/side+'%',left:offset(mark.x,w),top:offset(mark.y,h)};
}
