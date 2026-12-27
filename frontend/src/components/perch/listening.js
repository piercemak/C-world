// These measurements describe the excerpt, including background sounds.
export function describeFocus({low,high,activity}) {
  const khz = hz => (hz/1000).toFixed(1);
  const band = low===high ? khz(low) : khz(low)+'–'+khz(high);
  return band+' kHz · '+(activity>=70 ? 'Listen for sustained sound' : 'Listen for gaps between bursts');
}

export function contrast(a,b) {
  if (!a || !b) return 'Listen to each clip twice. Compare the gaps, then the pitch.';
  const delta = (a.low+a.high-b.low-b.high)/2;
  if (Math.abs(delta)>=400)
    return 'Listen for the higher band in '+(delta>0?'A':'B')+'. Trace the brightest notes in each highlighted phrase.';
  if (Math.abs(a.activity-b.activity)>=15)
    return 'Similar pitch bands. Listen for more space between sounds in '+(a.activity<b.activity?'A':'B')+'.';
  return 'These phrases have similar energy patterns. Slow both down and compare how each note starts and ends.';
}

// Quarantine individual source recordings, never entire species.
export function playableAtlas(atlas) {
  const held = new Set(['iNaturalist sound 1266073','iNaturalist sound 1585893','iNaturalist sound 2259601']);
  const recordings={}, alternates={};
  for (const [id,main] of Object.entries(atlas.recordings)) {
    const [first,...more]=[main,...(atlas.alternates?.[id]||[])].filter(t=>!held.has(t.title));
    if(first) recordings[id]=first;
    if(more.length) alternates[id]=more;
  }
  return {...atlas,recordings,alternates};
}

export function listeningDrill(a,b) {
  if(!a || !b) return null;
  const gap=a.activity-b.activity;
  const pitch=(a.low+a.high-b.low-b.high)/2;
  if(Math.abs(pitch)>=400)
    return {prompt:'Which highlight has the higher frequency band?',answer:pitch>0?'A':'B'};
  if(Math.abs(gap)>=15)
    return {prompt:'Which highlight has more gaps between sounds?',answer:gap<0?'A':'B'};
  return null;
}
