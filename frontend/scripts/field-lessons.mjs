// Export the same curated contrast notes used by the native FieldGuide.
import { readFileSync, writeFileSync } from 'node:fs';
const source = readFileSync(new URL('../../ios/CWorldIOS/Features/Mac/PerchLearning.swift',import.meta.url),'utf8');
function rows(name,pattern) {
  const section = source.split('private static let '+name+':')[1].split('\n    ]')[0];
  return section.split('\n').slice(1).map(line=>line.trim()).filter(line=>line && !line.startsWith('//')).map(line=>{
    const match = pattern.exec(line);
    if (!match) throw Error('Unexpected '+name+' line '+line);
    return match.slice(1).map(value=>JSON.parse(value));
  });
}
const contrasts = Object.fromEntries(rows('contrasts',/^("[^"]+"): Lesson\(context: (".*"), next: (".*")\),?$/).map(([key,context,next])=>[key,{context,next}]));
const shared = Object.fromEntries(rows('shared',/^("[^"]+"): (".*"),?$/));
const overlaps = rows('overlaps',/^\((\[.*\]), (".*")\),?$/);
const target = new URL('../src/components/perch/field-lessons.json',import.meta.url);
const json = JSON.stringify({contrasts,shared,overlaps},null,2)+'\n';
if(process.argv.includes('--check')) {
  if (readFileSync(target,'utf8')!==json) throw Error('Refresh with node frontend/scripts/field-lessons.mjs');
} else writeFileSync(target,json);
console.log(Object.keys(contrasts).length,'pairs,',Object.keys(shared).length,'groups,',overlaps.length,'shared traits');
