export const ranks = ['Undiscovered','Discovered','Familiar','Mastered'];

export function rank(record) {
  if (!record?.correct) return 0;
  const { correct, incorrect = 0 } = record;
  if (record.memory) {
    const accuracy = correct / (correct + incorrect);
    if (record.memory.level >= 5 && accuracy >= 0.8) return 3;
    return record.memory.level >= 3 ? 2 : 1;
  }
  if (correct >= 5 && correct / (correct + incorrect) >= .8) return 3;
  return correct >= 3 ? 2 : 1;
}

export function coverage(atlas, id) {
  return atlas.regions.filter(r => Object.values(r.periods).some(list => list.includes(id)));
}

export function atlasStats(atlas, records, settings, layer, date = new Date()) {
  const month = Number(settings.period) || Math.floor((date.getMonth()+1)/3)*3 || 12;
  const stats = {};
  for (const region of atlas.regions) {
    const ids = region.periods[month].filter(id => !settings.habitat || atlas.habitats[id]?.includes(settings.habitat));
    const previous = new Set(region.periods[month === 3 ? 12 : month-3]);
    const additions = ids.filter(id => !previous.has(id)).length;
    const mastered = ids.filter(id => rank(records[id]) === 3).length;
    const tracks = ids.filter(id => atlas.recordings[id]).length;
    const value = [ids.length, additions, mastered / (ids.length || 1)][layer];
    stats[region.id] = { value, label: region.name+' · '+ids.length+' species · '+tracks+' with audio · '+additions+' seasonal additions · '+mastered+' mastered · '+Math.round(100*mastered/(ids.length || 1))+'%' };
  }
  const max = layer === 2 ? 1 : Math.max(1,...Object.values(stats).map(s => s.value));
  for (const stat of Object.values(stats)) stat.level = Math.sqrt(stat.value/max);
  return stats;
}
