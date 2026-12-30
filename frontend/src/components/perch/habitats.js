const base = 'perch/v1/habitats/';

export async function signedAsset(path, signal) {
  const q = new URLSearchParams({key: base + path, bucket: 'all-shows'});
  const response = await fetch('https://c-world.onrender.com/api/signed-url/?' + q, {signal, credentials:'omit'});
  if (!response.ok) throw Error('Habitat unavailable');
  const {url} = await response.json();
  if (new URL(url).protocol !== 'https:') throw Error('Invalid link');
  return url;
}

export async function loadHabitats(signal) {
  const response = await fetch(await signedAsset('index.json', signal), {signal,cache:'no-store', credentials:'omit'});
  if (!response.ok) throw Error('Missing index');
  const index = await response.json();
  if (index.schema !== 1) return {};
  return Object.fromEntries(Object.entries(index.habitats).filter(([id,h])=>
    /^[a-z-]+$/.test(id) && /^[a-f0-9]{24}$/.test(h?.version) && typeof h.name === 'string' &&
    typeof h.credit === 'string' && Array.isArray(h.species) && h.species.length > 0 && h.species.length <= 24
  ).map(([id,h])=>[id,{...h,dir:id+'/'+h.version+'/'}]));
}

export function automaticHabitat(region, atlas) {
  if (!region) return '';
  if (['GT','PA','BZ','CR','HN','NI','SV'].includes(region)) return 'central-america';
  if (/^US-(AK|AZ|CA|CO|HI|ID|MT|NM|NV|OR|UT|WA|WY)$/.test(region)) return 'north-america-west';
  if (region === 'KE') return 'east-africa';
  if (region === 'NZ') return 'new-zealand';
  if (['IN','LK','NP','BT','PK','BD'].includes(region)) return 'south-asia';
  const country = atlas?.regions?.find(r=>r.id===region)?.country ?? region;
  const continent = Object.entries(atlas?.continents || {}).find(([,ids])=>ids.includes(country))?.[0] ?? region;
  return {'North America':'north-america-east','South America':'south-america',Europe:'europe',
    Oceania:'australia',Asia:'east-asia',Africa:'southern-africa'}[continent] || '';
}

// Retain the playing scene by identity so a refresh doesn't restart its video.
export function mergeHabitats(previous, latest) {
  const ids = Object.keys(latest);
  if (!ids.length) return previous;
  const entries = ids.map(id => [id, previous[id]?.version === latest[id].version ? previous[id] : latest[id]]);
  if (ids.length === Object.keys(previous).length && entries.every(([id,h]) => h === previous[id])) return previous;
  return Object.fromEntries(entries);
}
