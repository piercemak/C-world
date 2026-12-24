import { rank, ranks, coverage } from './collection.js';
import { PhotoFlag, PhotoQueue } from './PhotoReview.jsx';
import { automaticHabitat, loadHabitats, signedAsset } from './habitats.js';
import Visitor from './Visitor.jsx';
import { ArrowLeft, AudioLines, BookOpen, ChartColumn, Check, ChevronLeft, ChevronRight, Clock3,
  Columns2, Earth, Flame, Globe, Leaf, Play, SlidersHorizontal, Sparkles, Volume2, VolumeX, X } from 'lucide-react';
import font from '@fontsource/poppins/files/poppins-latin-600-normal.woff2?url';
import posts from './posts.json';
import pairs from './pairs.json';
import regions from './regions.json';
import { activity, draw, isDue, studyList, updateRecord } from './learning.js';
import { lazy, Suspense, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import catalog from './catalog.json';
import styles from './perch.css?raw';
const EarthView = lazy(() => import('./EarthView.jsx'));
import Journal from './Journal.jsx';

const { birds, groups } = catalog;
// Reuse signed URLs during a session so the browser can reuse its HTTP image cache.
const signed = new Map();
function mediaUrl(file) {
  const cached = signed.get(file);
  if (cached && cached.until > Date.now()) return cached.url;
  const query = new URLSearchParams({ key: 'perch/v1/' + file, bucket: 'all-shows' });
  const url = fetch('https://c-world.onrender.com/api/signed-url/?' + query, { credentials: 'omit' })
    .then(async response => {
      if (!response.ok) throw new Error('Photo link unavailable');
      const { url } = await response.json();
      if (new URL(url).protocol !== 'https:') throw new Error('Invalid photo link');
      return url;
    }).catch(error => {
      signed.delete(file);
      throw error;
    });
  signed.set(file, { url, until: Date.now() + 15 * 60 * 1000 });
  return url;
}

function BirdImage({ file, preview = false, background = false, onReady }) {
  const [source, setSource] = useState(null);
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let active = true;
    mediaUrl('photos/' + file).then(url => { if (active) setSource(url); },
      () => { if (active) setSource(false); });
    return () => { active = false; };
  }, [file, attempt]);

  // Failed speculative requests must never block the visible card.
  if (background && !source) return null;
  if (preview) return source ? <span className="home-cta-bg" style={{ backgroundImage: 'url("' + source + '")' }} /> : null;
  if (source === false) return <button className="next-button" onClick={() => {
    signed.delete("photos/" + file);
    setSource(null);
    setAttempt(n => n + 1);
  }}>Retry photo</button>;
  if (!source) return <span role="status">Loading photo…</span>;
  return <img className="bird-image" src={source} alt={background ? '' : 'Identify this bird'}
    style={background ? { display: 'none' } : undefined}
    onLoad={e => {
      const image = e.currentTarget;
      if (background && image.decode) image.decode().catch(() => {});
      image.classList.add('loaded');
      if (!background) onReady?.();
    }} onError={() => setSource(false)} />;
}
const defaults = { selectedGroups: [], difficulty: 'normal', imageCount: 3 };
const percent = (correct, total) => Math.round(100 * correct / (total || 1)) + '%';

function useSaved(key, fallback) {
  const [value, set] = useState(() => {
    try { return JSON.parse(localStorage.getItem(key)) ?? fallback; }
    catch { return fallback; }
  });
  const [error, setError] = useState(false);
  function save(next) {
    set(next);
    try { localStorage.setItem(key, JSON.stringify(next)); setError(false); }
    catch { setError(true); }
  }
  return [value, save, error];
}

// Keep BirdBrain's original typography, viewport breakpoints and resets inside its own document.
const frameHtml = '<!doctype html><html lang="en"><head><title>BirdBrain</title><style>' + styles.replace('POPPINS_URL',font) + '</style></head><body></body></html>';
export default function Study({ profileId, close }) {
  const [doc, setDoc] = useState(null);
  const [page, setPage] = useState('Home');
  const prefix = 'perch:' + (profileId ?? 'guest') + ':';
  const [savedSettings, saveSettings, settingsError] = useSaved(prefix + 'settings', defaults);
  const settings = useMemo(()=>({ goal: 10, chime: 'on', haptics: 'on', ...savedSettings }),[savedSettings]);
  const [records, saveRecords, progressError] = useSaved(prefix + 'progress', {});
  useEffect(() => {
    if (!doc) return;
    function escape(e) { if (e.key === 'Escape' && !doc.querySelector('dialog[open]')) close(); }
    doc.addEventListener('keydown', escape);
    return () => doc.removeEventListener('keydown', escape);
  }, [doc, close]);
  useEffect(() => {
    if (!doc) return;
    doc.querySelector('main')?.scrollTo(0, 0);
    doc.querySelector('h1')?.focus({preventScroll:true});
  }, [page, doc]);

  const [atlas, setAtlas] = useState(null);
  const [attempt, retry] = useState(0);
  const [mode, setMode] = useState('Practice');
  const [origin, setOrigin] = useState('Home');
  const [species, setSpecies] = useState(null);
  const [reviewFile, setReviewFile] = useState(null);
  const [habitats, setHabitats] = useState({});
  const [poster, setPoster] = useState(null);
  const choice = settings.background || 'auto';
  const scene = habitats[choice === 'auto' ? automaticHabitat(settings.region, atlas) : choice];
  useEffect(() => {
    const controller = new AbortController();
    loadHabitats(controller.signal).then(setHabitats).catch(()=>{});
    return () => controller.abort();
  }, []);
  useEffect(() => {
    const controller = new AbortController();
    const { signal } = controller;
    async function prepare() {
      const selected = scene && !navigator.connection?.saveData ? scene : undefined;
      const url = selected ? await signedAsset(selected.dir+'poster.jpg',signal) : '/perch/woodland.webp';
      const image = new Image();
      image.src = url;
      await image.decode();
      if (!signal.aborted) setPoster(old => old?.url === url ? old : {scene:selected, url, previous:old?.url});
    }
    prepare().catch(() => {
      if (!signal.aborted) setPoster(old => ({url:'/perch/woodland.webp',previous:old?.url}));
    });
    return () => controller.abort();
  }, [scene]);
  const needsAtlas = (choice === 'auto' && !!settings.region && !!Object.keys(habitats).length) || page === 'Explore' || page === 'Guide' || !!species ||
    (page === 'Practice' && (['Lesson','Ear'].includes(mode) || settings.region || settings.habitat));
  useEffect(() => {
    if (!needsAtlas || atlas) return;
    const controller = new AbortController();
    fetch('/perch/atlas.json?v=4', { signal: controller.signal })
      .then(r => { if (!r.ok) throw Error(); return r.json(); })
      .then(data => {
        if (!data.continentalLists || !data.continents || !data.taxonomy) throw Error('Outdated atlas');
        setAtlas(data);
      }).catch(() => { if (!controller.signal.aborted) setAtlas(false); });
    return () => controller.abort();
  }, [needsAtlas, attempt, atlas]);
  function record(id, hit, unsure, wrong) {
    saveRecords({ ...records, [id]: updateRecord(records[id], hit, unsure, wrong) });
  }
  function start(nextMode = 'Practice') {
    setOrigin(page);
    setMode(nextMode);
    setPage('Practice');
  }
  const shared = { settings, save: saveSettings, records, atlas, start, go: setPage };
  const title = { Blog:'From the Canopy', Explore:'Regional & Birdsong', Guide:'Field Guide' }[page] || page;
  const back = page === 'Practice' ? origin : 'Home';
  return <>
    <iframe title="BirdBrain" srcDoc={frameHtml} onLoad={e => setDoc(e.currentTarget.contentDocument)} />
    {doc && createPortal(<>
      <div aria-hidden="true" className={page === 'Home' ? 'woodland woodland-home' : 'woodland'}>
        {poster?.previous && <img alt="" className="visitor habitat-poster" src={poster.previous}/>}
        {poster && <img key={poster.url} alt="" className="visitor habitat-poster habitat-in" src={poster.url}
          onAnimationEnd={() => setPoster(old => old === poster ? {...old,previous:null} : old)} />}
        {page === 'Home' && poster && poster.scene === scene && <Visitor scene={scene}/>}
      </div>
      <div className="workspace">
        <header className="toolbar">
          <h1 tabIndex={-1}><span className="home-title-icon" aria-hidden="true" />BirdBrain
            {page !== 'Home' && <span className="crumb"> / {title}</span>}
          </h1>
          {page !== 'Home' && <button className="home-back" onClick={() => setPage(back)}><ChevronLeft/>{back === 'Home' ? 'BirdBrain Home' : 'Regional study'}</button>}
          <button className="audio-switch" aria-label="Answer chime" aria-pressed={settings.chime === 'on'}
            onClick={() => saveSettings({...settings,chime:settings.chime === 'on' ? 'off':'on'})}>
            {settings.chime === 'on' ? <Volume2/> : <VolumeX/>}
          </button>
          <button className="library" onClick={close}><ArrowLeft/> Library</button>
        </header>
        <main key={page}>
          {(progressError || settingsError) && <p role="alert">Storage unavailable. Changes will last until you close BirdBrain.</p>}
          {page === 'Home' && <Home {...shared} inspect={setSpecies} />}
          {page === 'Practice' && <Practice {...shared} mode={mode} record={record} />}
          {page === 'Progress' && <Progress {...shared} clear={() => saveRecords({})} />}
          {page === 'Settings' && <Settings {...shared} habitats={habitats} scene={scene} key={reviewFile || "settings"} inspect={(bird,file) => { setReviewFile(file); setSpecies(bird); }} />}
          {page === 'Blog' && <Journal go={setPage} />}
          {['Explore','Guide'].includes(page) && <Directory {...shared} explore={page === 'Explore'} inspect={setSpecies} />}
          {needsAtlas && atlas === false && <button onClick={() => { setAtlas(null); retry(n => n+1); }}>Regional data unavailable · Retry</button>}
        </main>
      </div>
      {species && <Species settings={settings} save={saveSettings} records={records} bird={species} atlas={atlas} initialFile={reviewFile} close={() => { setSpecies(null); setReviewFile(null); }} />}
    </>, doc.body)}
  </>;
}

function Home({ go, settings, save, records, start, inspect }) {
  const studied = birds.filter(b => records[b.id]);
  const unlocked = studied.filter(b => records[b.id].correct);
  const due = studied.filter(b => isDue(records[b.id]));
  const weak = studied.filter(b => records[b.id].correct < 4*records[b.id].incorrect);
  const { today, streak } = activity(records);
  const goal = settings.goal || 10;
  const tiles = [
    ['Guide', Leaf, 'Field Guide', unlocked.length + ' of ' + birds.length + ' in color'],
    ['Progress', ChartColumn, 'Progress', studied.length + ' of ' + birds.length + ' studied'],
    ['Settings', SlidersHorizontal, 'Settings', settings.selectedGroups.length ? settings.selectedGroups.length + ' selected' : 'All groups'],
    ['Blog', BookOpen, 'From the Canopy', posts.length + ' field notes']
  ];
  return <div className="home">
    <div className="opening">
      <section className="cover">
        <h2>Learn to identify<br/>birds by sight.</h2>
        <p>{birds.length} species&ensp;·&ensp;{groups.length} groups</p>
        <div className="row">
          <button className="primary home-cta" onClick={() => start()}><Play fill="currentColor"/>Start Practicing</button>
          <button className="explore" onClick={() => go('Explore')}><Earth/> Explore the globe</button>
          <Region settings={settings} save={save}/>
        </div>
      </section>
      <section className="lesson glass">
        <h3><Sparkles/> Your daily lesson</h3>
        <p>Review tricky pairs and meet new birds. Every third question uses birdsong when available.</p>
        <div className="row">
          <div className="toggle-group" role="group" aria-label="Questions">
            {[10,15,20].map(n => <button key={n} aria-pressed={(settings.length || 10) === n} onClick={() => save({...settings,length:n})}>{n}</button>)}
          </div>
          <button className="primary compact" onClick={() => start('Lesson')}>Start lesson →</button>
        </div>
      </section>
    </div>
    <section className="tools glass">
      <div className="daily">
        <div className="today">
          <div>{today >= goal ? 'Daily goal met · ' + today + ' answers' : 'Today · ' + today + ' of ' + goal + ' answers'}
            <progress aria-label="Daily goal" value={Math.min(today,goal)} max={goal}/></div>
          <span><Flame/> {streak} day streak</span>
          <button disabled={!due.length} onClick={() => start('Due')}><Clock3/>{due.length} due</button>
        </div>
        <div className="row">
          <button onClick={() => go('Explore')}><Globe/>Regional &amp; Birdsong</button>
          <button onClick={() => start('Lookalikes')}><Columns2/>Lookalikes</button>
          {studied.some(b => records[b.id].incorrect) && <button onClick={() => start('Mistakes')}>My mistakes</button>}
        </div>
      </div>
      <div className="tiles">{tiles.map(tile => {
        const [key,Icon,label,note] = tile;
        return (
        <button key={key} onClick={() => go(key)}><Icon/><span>{label}<small>{note}</small></span><ChevronRight/></button>); })}</div>
      {[['Worth another look',weak],['Recent discoveries',unlocked.sort((a,b) => (records[b.id].discovery||0)-(records[a.id].discovery||0))]].map(([name,list]) =>
        list.length > 0 && <section key={name}><h3>{name}</h3><div className="row">
          {list.slice(0,6).map(b => <button key={b.id} onClick={() => inspect(b)}>{b.name}</button>)}</div></section>)}
      <small>Photography courtesy of <a href="https://dl.allaboutbirds.org/nabirds" target="_blank" rel="noreferrer">NABirds</a> and iNaturalist contributors</small>
    </section>
  </div>;
}

function Header({ title, children }) {
  return <header className="section-head"><h2>{title}</h2>{children}</header>;
}

function Practice({ mode, settings, atlas, ...props }) {
  const regional = ['Sight','Ear','Practice','Lesson'].includes(mode);
  const needsAtlas = mode === 'Lesson' || mode === 'Ear' || (regional && (settings.region || settings.habitat));
  const pool = regional ? studyList(birds, atlas, settings, mode === 'Ear') : birds;
  const options = (regional && settings.region) || ['Sight','Ear','Lookalikes','Mistakes','Due'].includes(mode) ? {...settings,selectedGroups:[]} : settings;
  return <div className="practice">
    {needsAtlas && !atlas ? (atlas === null && <p>Loading regional birds…</p>) :
      pool.length < 2 || !pool.some(b => !options.selectedGroups.length || options.selectedGroups.includes(b.groupId))
        ? <p>No matching birds. <button onClick={() => props.go('Explore')}>Change filters</button> <button onClick={() => props.go('Settings')}>Change groups</button></p>
        : <PracticeRound key={settings.region} {...props} settings={options} pool={pool} atlas={atlas} mode={mode}/>}
  </div>;
}

function Region({settings, save}) {
  return <select aria-label="Practice region" value={settings.region || ''}
    onChange={e => save({...settings,region:e.target.value,habitat:''})}>
    <option value="">All regions</option>
    <optgroup label="Continents"><option>North America</option><option>Europe</option><option>South America</option></optgroup>
    {['Countries','US states & DC'].map((name,i) => <optgroup key={name} label={name}>
      {regions.filter(r => r.id.startsWith('US-') === Boolean(i)).map(r =>
        <option value={r.id} key={r.id}>{r.name}</option>)}
    </optgroup>)}
  </select>;
}

function Recording({ bird, atlas, blind }) {
  const [index,setIndex] = useState(0);
  const list = [atlas?.recordings?.[bird.id], ...(!blind && atlas?.alternates?.[bird.id] || [])];
  const track = list[index] || list[0];
  const file = 'clips/' + (track?.file || bird.id) + '.m4a';
  const [url,setUrl] = useState(null);
  const [attempt,retry] = useState(0);
  useEffect(() => {
    if (!track) return;
    let active=true;
    setUrl(null);
    mediaUrl(file).then(value => { if(active) setUrl(value); },
      () => { if(active) setUrl(false); });
    return () => { active=false; };
  },[track,file,attempt]);
  if(!track) return null;
  return <div className="recording">
    <AudioLines size={36}/>
    {list.length>1 && <select aria-label="Recording" value={index} onChange={e=>{setUrl(null);setIndex(+e.target.value);}}>
      {list.map((t,i)=><option key={i} value={i}>{t.kind || 'Recording'} · {i+1} of {list.length}</option>)}
    </select>}
    {url === false ? <button onClick={() => { signed.delete(file);retry(n => n+1); }}>Retry recording</button>
      : url ? <audio controls preload="metadata" src={url} onError={() => setUrl(false)}/> : 'Loading birdsong…'}
    {!blind && <small><a href={track.source} target="_blank" rel="noreferrer">{track.artist}</a> · <a href={track.terms} target="_blank" rel="noreferrer">{track.license}</a></small>}
  </div>;
}

function Species({bird,atlas,close,initialFile,settings,save,records}) {
  const favorites = settings.favorites || [];
  const favorite = favorites.includes(bird.id);
  const taxon = atlas?.taxonomy?.[bird.id];
  const places = useMemo(()=>atlas ? coverage(atlas,bird.id) : [],[atlas,bird.id]);
  const covered = Object.entries(atlas?.continents ?? {}).filter(([,ids])=>places.some(r=>ids.includes(r.country)));
  const center = covered.length===1 ? covered[0][0] : covered.some(([name])=>name==='South America') ? 'Americas' : 'Atlantic';
  const level = rank(records[bird.id]);
  const ref = useRef(null);
  const [index,setIndex] = useState(() => Math.max(0,bird.photos.findIndex(p => p.file === initialFile)));
  useEffect(() => {
    const dialog=ref.current;
    dialog.showModal();
    return () => dialog.close();
  },[]);
  const photo=bird.photos[index];
  return <dialog className="species" ref={ref} onCancel={close} aria-label={bird.name}>
    <div className="section-head"><h2>{bird.name}</h2><button onClick={close} aria-label="Close species"><X/></button></div>
    <div className="row">
      <button aria-pressed={favorite} onClick={()=>save({...settings,favorites:favorite ? favorites.filter(id=>id!==bird.id) : [...favorites,bird.id]})}>{favorite ? '★ Favorite' : '☆ Favorite'}</button>
      <strong>{ranks[level]}</strong>
      {taxon && <i>{taxon.related ? 'Related taxa · ' : ''}{taxon.name} · {taxon.family}</i>}
    </div>
    <div className="bird-image-container">
      <BirdImage key={photo.file} file={photo.file}/>
      {import.meta.env.DEV && <PhotoFlag file={photo.file}/>}
      <span className="photographer-credit"><a href={photo.source} target="_blank" rel="noreferrer">{photo.photographer}</a></span>
      <button className="gallery-arrow gallery-arrow-left" aria-label="Previous photo" onClick={() => setIndex((index+bird.photos.length-1)%bird.photos.length)}><ChevronLeft/></button>
      <span className="gallery-counter">{index+1} / {bird.photos.length}</span>
      <button className="gallery-arrow right" aria-label="Next photo" onClick={() => setIndex((index+1)%bird.photos.length)}><ChevronRight/></button>
    </div>
    <h3>{bird.group}</h3><p>{bird.field_cue}</p><p>{taxon && bird.description?.startsWith(taxon.name+' · '+taxon.family) ? atlas.habitats[bird.id]?.join(' · ') : bird.description}</p>
    <Recording bird={bird} atlas={atlas}/>
    {atlas && <div className="coverage">
      {places.length>0 && <Suspense fallback={null}><EarthView atlas={atlas} coverage={places} continent={center}/></Suspense>}
      <section><h3>Study coverage · {places.length} areas</h3>
        <small>Highlights show appearances in seasonal study lists. Actual ranges may extend beyond these areas.</small>
        <p>{places.map(r=>r.name).join(', ')}</p>
      </section>
    </div>}
  </dialog>;
}

function Directory({explore,settings,save,records,atlas,start,inspect}) {
  const [search,setSearch]=useState('');
  const [filters,setFilters] = useState({});
  const [location,setLocation] = useState('');
  const [ear,setEar]=useState(false);
  const [page,setPage]=useState(0);
  const change = next => { setPage(0);save(next); };
  const choose = useCallback(region => {
    setPage(0);
    setLocation('');
    save({...settings,region,habitat:''});
  },[settings,save]);
  if(explore && !atlas) return atlas === null ? <p>Loading regions…</p> : null;
  const photoList=explore ? studyList(birds,atlas,settings) : birds;
  const mastered = photoList.filter(b => rank(records[b.id]) === 3).length;
  const studied = photoList.filter(b => records[b.id]).length;
  const recordings=explore ? studyList(birds,atlas,settings,true) : [];
  const {continent,country,family,habitat,collection} = filters;
  const areas = atlas && atlas.regions.filter(r=>country ? r.country===country : atlas.continents[continent]?.includes(r.country));
  const allowed = (country || continent) && areas ? new Set(areas.flatMap(r=>Object.values(r.periods).flat())) : null;
  const results=explore ? (ear ? recordings : photoList) : birds.filter(b => {
    const taxon = atlas?.taxonomy?.[b.id];
    const record = records[b.id];
    return (!allowed || allowed.has(b.id)) && (!family || taxon?.family===family) &&
      (!habitat || atlas?.habitats[b.id]?.includes(habitat)) &&
      (!collection || (collection==='Favorites' ? settings.favorites?.includes(b.id) :
        collection==='Recent discoveries' ? record?.discovery : ranks[rank(record)]===collection)) &&
      [b.name,b.group,taxon?.name,taxon?.family].join(' ').toLowerCase().includes(search.trim().toLowerCase());
  });
  if(!explore && collection==='Recent discoveries') results.sort((a,b)=>records[b.id].discovery-records[a.id].discovery);
  function filter(key,label,options) {
    return <select aria-label={label} value={filters[key] || ''} onChange={e=>{
      setPage(0); setFilters({...filters,...(key==='continent'?{country:''}:{}),[key]:e.target.value});
    }}><option value="">{label}</option>{options.map(v=><option key={v}>{v}</option>)}</select>;
  }
  const countries = atlas ? atlas.regions.filter(r=>r.id===r.country) : [];
  const active = atlas && atlas.regions.find(r=>r.id===settings.region);
  const areaNameForSelection = active ? Object.keys(atlas.continents).find(k=>atlas.continents[k].includes(active.country)) : (atlas?.continentalLists?.[settings.region] ? settings.region : '');
  const states = active ? atlas.regions.filter(r=>r.country===active.country && r.id!==active.country) : [];
  const count=Math.ceil(results.length/12);
  const offset=Math.max(0,Math.min(page,count-1))*12;
  return <div className="directory">
    {explore ? <div className="atlas">
      <Suspense fallback={<p>Loading globe…</p>}><EarthView records={records} settings={settings} atlas={atlas} selected={settings.region} continent={areaNameForSelection} choose={choose}/></Suspense>
      <section className="filters glass">
        <h2>Regional &amp; Birdsong</h2>
        <input type="search" aria-label="Find a location" placeholder="Find a country or state" value={location} onChange={e=>setLocation(e.target.value)}/>
        {location && <div className="places">{atlas.regions.filter(r=>r.name.toLowerCase().includes(location.toLowerCase())).map(r=>
          <button key={r.id} onClick={()=>{choose(r.id);setLocation('');}}>{r.name}</button>)}</div>}
        <select aria-label="Continent" value={areaNameForSelection || ''} onChange={e=>choose(e.target.value)}>
          <option value="">All continents</option>
          {Object.entries(atlas.continents).map(([name,ids])=><option key={name} disabled={!ids.length}>{name}{ids.length?'':' · Coming soon'}</option>)}
        </select>
        <select aria-label="Country" value={active?.country || ''} onChange={e=>choose(e.target.value || areaNameForSelection)}>
          <option value="">All countries</option>{countries.filter(r=>!areaNameForSelection || atlas.continents[areaNameForSelection].includes(r.id)).map(r=><option key={r.id} value={r.id}>{r.name}</option>)}
        </select>
        {states.length>0 && <select key={active.country} aria-label="Practice region" value={active.id} onChange={e=>choose(e.target.value)}>
          <option value={active.country}>All regions</option>{states.map(r=><option key={r.id} value={r.id}>{r.name}</option>)}
        </select>}
        <select aria-label="Season" value={settings.period || 0} onChange={e=>change({...settings,period:Number(e.target.value)})}>
          {(areaNameForSelection==='South America' ? ['Current season','Mar–May','Jun–Aug','Sep–Nov','Dec–Feb'] : ['Current season','Spring · Mar–May','Summer · Jun–Aug','Fall · Sep–Nov','Winter · Dec–Feb']).map((label,i)=><option key={label} value={i*3}>{label}</option>)}
        </select>
        <select aria-label="Habitat" value={settings.habitat || ''} onChange={e=>change({...settings,habitat:e.target.value})}>
          <option value="">All habitats</option>
          {[...new Set(Object.values(atlas.habitats).flat())].sort().map(h=><option key={h}>{h}</option>)}
        </select>
        <div className="row"><button className="primary" disabled={photoList.length<2} onClick={()=>start('Sight')}>By sight · {photoList.length}</button>
          <button disabled={recordings.length<2} onClick={()=>start('Ear')}><AudioLines/>By ear · {recordings.length}</button>
        </div>
        <button onClick={()=>{setLocation('');change({...settings,region:'',period:0,habitat:''});}}>Reset filters</button>
        <div className="regional-progress">
          <strong>{photoList.length ? Math.round(100*mastered/photoList.length) : 0}% mastered</strong>
          <progress value={mastered} max={photoList.length || 1} aria-label="Regional mastery"/>
          <small>{mastered} mastered · {studied-mastered} developing · {photoList.length-studied} unseen</small>
          <small>Practice starts with common birds and adapts as you learn.</small>
        </div>
      </section>
    </div> : <div className="section-head"><h2>Field Guide</h2>
      <input type="search" placeholder="Search species or group" aria-label="Search species or group" value={search} onChange={e=>{setSearch(e.target.value);setPage(0);}}/></div>}
    {!explore && atlas && <div className="row guide-filters">
      {filter('collection','All birds',['Favorites','Recent discoveries',...ranks])}
      {filter('continent','All continents',Object.keys(atlas.continents).filter(k=>atlas.continents[k].length))}
      <select aria-label="All countries" value={country || ''} onChange={e=>{setPage(0);setFilters({...filters,country:e.target.value});}}>
        <option value="">All countries</option>{countries.filter(r=>!continent || atlas.continents[continent].includes(r.id)).map(r=><option key={r.id} value={r.id}>{r.name}</option>)}
      </select>
      {filter('family','All families',[...new Set(Object.values(atlas.taxonomy).map(t=>t.family))].sort())}
      {filter('habitat','All habitats',[...new Set(Object.values(atlas.habitats).flat())].sort())}
      <button onClick={()=>{setFilters({});setSearch('');setPage(0);}}>Clear</button>
    </div>}
    <div className="section-head">
      {explore && <div className="toggle-group">{['Photos','Recordings'].map((label,i)=>
        <button key={label} aria-pressed={ear===Boolean(i)} onClick={()=>{setEar(Boolean(i));setPage(0);}}>{label}</button>)}</div>}
      {results.length ? <span>{offset+1}–{Math.min(offset+12,results.length)} of {results.length}</span> : <p>No matching birds. Try a broader selection.</p>}
      {count>1 && <div className="pagination">
        <button aria-label="Previous results" disabled={!page} onClick={()=>setPage(page-1)}><ChevronLeft/></button>
        <select aria-label="Results page" value={page} onChange={e=>setPage(Number(e.target.value))}>
          {Array.from({length:count},(_,i)=><option key={i} value={i}>Page {i+1} of {count}</option>)}
        </select>
        <button aria-label="Next results" disabled={page>=count-1} onClick={()=>setPage(page+1)}><ChevronRight/></button>
      </div>}
    </div>
    <div className="bird-grid" key={page+'-'+ear+'-'+settings.region+'-'+settings.period+'-'+settings.habitat}>
      {results.slice(offset,offset+12).map((b,i)=>
        <button key={b.id} style={{'--i':i}} className={!explore && !records[b.id]?.correct ? 'locked' : ''} onClick={()=>inspect(b)}>
          <BirdImage file={b.photos[0].file} preview/><strong>{settings.favorites?.includes(b.id) && '★ '}{b.name}</strong><small>{b.group}</small>
          {!explore && <><span className={'ring level'+rank(records[b.id])}/><small>{ranks[rank(records[b.id])]}</small></>}
        </button>)}
    </div>
  </div>;
}

function PracticeRound({ settings, save, go, records, record, pool, mode, atlas }) {
  const tone = useRef(null);
  useEffect(() => () => tone.current?.pause(), []);
  const [[card, upcoming], setQueue] = useState(() => {
    const first = draw(pool, settings, records, mode, atlas, 1);
    return [first, draw(pool, settings, records, mode, atlas, 2, first.bird.id)];
  });
  const [index, setIndex] = useState(0);
  const [answer, setAnswer] = useState(null);
  const [picked,setPicked] = useState(null);
  const [discovered,setDiscovered] = useState(false);
  const pending = useRef(null);
  useEffect(()=>()=>clearTimeout(pending.current),[]);
  const [score, setScore] = useState({ total: 0, correct: 0, streak: 0 });
  const [unsure,setUnsure] = useState(false);
  const [zoom,setZoom] = useState(false);
  const [started, setStarted] = useState(false);
  const [finished,setFinished] = useState(false);
  const stage = useRef(null);
  const { bird, photos, options } = card;
  const length = settings.length || 10;
  useEffect(() => {
    const doc=stage.current?.ownerDocument;
    if(!doc) return;
    function keys(e) {
      if (e.repeat || e.altKey || e.ctrlKey || e.metaKey || /INPUT|SELECT|TEXTAREA/.test(e.target.tagName)) return;
      if(answer && e.key === 'Enter' && !['BUTTON','SUMMARY','A','AUDIO'].includes(e.target.tagName)) {
        e.preventDefault(); stage.current.querySelector('.next-button')?.click();
      }
      if(!answer && /^[1-4]$/.test(e.key) && options[Number(e.key)-1]) select(options[Number(e.key)-1].id);
      if(e.code === 'Space' && !card.audio && e.target.tagName !== 'BUTTON') {
        e.preventDefault(); setZoom(z => !z);
      }
    }
    doc.addEventListener('keydown',keys);
    return () => doc.removeEventListener('keydown',keys);
  });
  if(finished) return <section className="recap glass"><Sparkles/><h2>Lesson complete</h2>
    <p>{score.correct} of {score.total} correct · {percent(score.correct,score.total)}</p>
    <button className="primary" onClick={()=>go('Home')}>BirdBrain Home</button>
    <button onClick={()=>go('Progress')}>Progress</button></section>;
  const photo = photos[index];
  // Keep keyed images mounted across Next, including the already decoded first frame.
  const gallery = !started ? [photo.file] : [...new Set([photo.file, upcoming.photos[0].file,
    ...photos.map(p => p.file), ...upcoming.photos.map(p => p.file)])];
  const correct = answer === bird.id;
  const alternative = answer && options.find(o => correct ? card.pair && o.id !== bird.id : o.id === answer);
  const comparison = card.pair || (alternative && pairs.find(p=>
    (p.first===bird.id && p.second===alternative.id) || (p.second===bird.id && p.first===alternative.id)));
  const reference = alternative?.photos.find(p => p.variant_label === photo.variant_label) || alternative?.photos[0];
  const counts = records[bird.id];
  function select(id) {
    if (answer || pending.current) return;
    const hit = id === bird.id;
    if (hit && settings.chime === 'on') {
      const chime = tone.current ??= new Audio('/perch/perch-note.wav');
      chime.currentTime = 0;
      chime.play().catch(() => {});
    }
    if (settings.haptics === 'on') navigator.vibrate?.(hit ? 18 : 9);
    setZoom(false);
    stage.current.closest('main').scrollTo(0,0);
    setPicked(id);
    setDiscovered(hit && !counts?.correct);
    pending.current=setTimeout(()=>{
      // Keep the lock until Next, including the render after a zero-delay timer.
      setAnswer(id);
      setPicked(null);
      stage.current?.closest('main')?.scrollTo(0,0);
    },matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : hit ? 460 : 680);
    record(bird.id, hit, unsure, id);
    setScore({ total: score.total + 1, correct: score.correct + Number(hit), streak: hit ? score.streak + 1 : 0 });
  }
  function next(e) {
    const doc = e.currentTarget.ownerDocument;
    doc.querySelector('main').scrollTo(0,0);
    if(mode === 'Lesson' && score.total >= length) { setFinished(true); return; }
    setZoom(false);
    setUnsure(false);
    setQueue([upcoming, draw(pool, settings, records, mode, atlas, score.total + 2, upcoming.bird.id)]);
    pending.current = null;
    setAnswer(null);
    setIndex(0);
    doc.querySelector('h1').focus({preventScroll:true});
  }
  const session = mode === 'Lesson' ? (card.audio ? 'Listen' : 'Identify') + ' · ' +
    Math.min(length,score.total+Number(!answer)) + ' of ' + length :
    ({Sight:'Regional study',Ear:'Birdsong',Due:'Review',Mistakes:'My mistakes'}[mode] || mode);
  return <div ref={stage}>
    <div className="session row">
      <strong>{session}</strong>
      {mode === 'Practice' && <Region settings={settings} save={save}/>}
      <span>{score.correct} / {score.total} correct</span>
      {score.streak > 1 && <strong>{score.streak} in a row</strong>}
    </div>
    <div className={'practice-content' + (answer && discovered ? ' unlocked' : '') + (answer ? ' reviewed' : '') + (alternative ? ' paired' : '')}>
    {answer && <div className="review-head row">
      <h3 role="status" className={correct ? 'result-correct' : 'result-review'}>
        {correct ? '✓ Correct' : 'Look closer'} · {bird.name}
      </h3>
      <button className="next-button" onClick={next}>{mode==='Lesson' && score.total===length ? 'See results →' : 'Next Bird →'}</button>
    </div>}
    {card.audio && !answer ? <section className="listening glass" key={bird.id}>
      <Recording bird={bird} atlas={atlas} blind/>
      <p>Listen for rhythm, pitch and repeated notes.</p>
    </section> :
      <div className={'bird-image-container' + (zoom ? ' zoom' : '')}
        onClick={e=>{if(e.target.tagName==='IMG') setZoom(!zoom);}}>
        {import.meta.env.DEV && <PhotoFlag file={photo.file}/>}
        {gallery.map(file =>
          <BirdImage key={file} file={file} background={file !== photo.file} onReady={() => setStarted(true)} />)}
        <span className="photographer-credit">{photo.source ? <a href={photo.source} target="_blank" rel="noreferrer">{photo.photographer} · WebP</a> : photo.photographer}</span>
        {photos.length > 1 && <>
          {[-1, 1].map(step => <button key={step} aria-label={step < 0 ? 'Previous photo' : 'Next photo'}
            className={'gallery-arrow gallery-arrow-' + (step < 0 ? 'left' : 'right')}
            onClick={() => { setIndex((index + step + photos.length) % photos.length); }}>{step < 0 ? '‹' : '›'}</button>)}
          <span className="gallery-counter">{index + 1} / {photos.length}</span>
        </>}
        {(answer || photo.variant_label) && <span className="variant-label">{answer ? bird.name : photo.variant_label}</span>}
      </div>}
      {alternative && <div className="bird-image-container">
        <BirdImage key={reference.file} file={reference.file}/>
        {import.meta.env.DEV && <PhotoFlag file={reference.file}/>}
        <span className="variant-label">{alternative.name}</span>
        <span className="photographer-credit"><a href={reference.source} target="_blank" rel="noreferrer">{reference.photographer}</a></span>
      </div>}
      <div className="study-side glass" key={bird.id}>

      {!answer && <><h2>{card.audio ? 'Which bird do you hear?' : 'What bird is this?'}</h2>
        <div className="options-grid">{options.map((o,i) => {
          const selected = picked === o.id;
          const correctOption = picked && o.id === bird.id;
          const state = correctOption ? (selected ? 'hit' : 'reveal') : selected ? 'miss' : '';
          const Mark = correctOption ? Check : selected ? X : ChevronRight;
          return <button disabled={!!picked} className={'option ' + state} key={o.id} onClick={()=>select(o.id)}>
            <span>{i+1}</span>{o.name}<Mark size={22} strokeWidth={state ? 3 : 2} aria-hidden="true"/>
          </button>;
        })}</div>
        <label className="unsure">Unsure · review sooner<input type="checkbox" role="switch" checked={unsure} onChange={e=>setUnsure(e.target.checked)}/></label>
        <small>{card.audio ? 'Play the recording first. Use the number keys to answer.' : 'Use number keys to answer and Space to zoom.'}</small>
      </>}
      {answer && <div className="result-section">
        {discovered && <strong className="discovery" role="status">✦ Added to your Field Guide</strong>}
        <div className="clue"><strong>{bird.name} · {bird.group}</strong>{bird.field_cue}</div>
        {alternative && <div className="clue contrast"><strong>{correct ? 'Compare with' : 'You chose'} {alternative.name}</strong>
          {alternative.field_cue}</div>}
        {comparison && <div className="clue"><strong>{comparison.shared}</strong>{comparison.takeaway}</div>}
        {card.audio && <Recording bird={bird} atlas={atlas}/>}

        <details className="more-info">
          <summary>More about {bird.name}</summary>
          {bird.description && <p>{bird.description}</p>}
          {bird.identification_tips && !bird.identification_tips.includes(bird.field_cue) && <p>{bird.identification_tips}</p>}
          <p>Your record · {counts.correct} correct, {counts.incorrect} incorrect</p>
        </details>
        <div className="stats-bar">


          <span className="stat stat-muted">{Object.keys(records).length} species seen ever</span>
        </div>
      </div>}
      </div>
    </div>
  </div>;
}

function Settings({ go, settings, save, inspect, habitats, scene }) {
  const selected = settings.selectedGroups;
  function toggle(id) {
    const next = selected.includes(id) ? selected.filter(g => g !== id) : [...selected, id];
    save({ ...settings, selectedGroups: next });
  }
  function choice(key, label, description, values) {
    return <section className="setting-item">
      <div className="setting-info"><h3 className="setting-label">{label}</h3><p className="setting-description">{description}</p></div>
      <div className="setting-control"><div className="toggle-group">
        {values.map(value => <button key={value} aria-pressed={settings[key] === value}
          className={'toggle-btn' + (typeof value === 'number' ? ' toggle-btn-compact' : '') + (settings[key] === value ? ' toggle-active' : '')}
          onClick={() => save({...settings, [key]: value})}>{typeof value === 'number' ? value : value[0].toUpperCase() + value.slice(1)}</button>)}
      </div></div>
    </section>;
  }
  return <div className="settings-page">
    <Header title="Settings" go={go} />
    <div className="settings-list">
      <section className="setting-item">
        <div className="setting-info"><h3 className="setting-label">Living habitats</h3>
          <small>{scene?.credit || 'Woodland plays until a matching habitat is available.'}</small></div>
        <select aria-label="Background" value={settings.background || 'auto'} onChange={e=>save({...settings,background:e.target.value})}>
          <option value="auto">Follow practice region</option>
          <option value="woodland">Woodland</option>
          {Object.entries(habitats).map(([id,h])=><option value={id} key={id}>{h.name}</option>)}
        </select>
      </section>
      {import.meta.env.DEV && <PhotoQueue inspect={inspect}/>}
      {choice('goal','Daily goal','Answers per day across photos and recordings.',[5,10,15,20,30])}
      {choice('chime', 'Correct answer chime', 'A soft two-note sound after a correct answer.', ['on', 'off'])}
      {typeof navigator.vibrate === 'function' && choice('haptics', 'Touch feedback', 'A short vibration when you answer.', ['on', 'off'])}
      {choice('difficulty', 'Difficulty', 'Easy shows random species as options. Normal prioritizes birds from the same group.', ['easy', 'normal'])}
      {choice('imageCount', 'Images per Question', 'Number of reference photos shown in the gallery.', [1, 2, 3, 4, 5])}
      <section className="setting-item setting-item-col">
        <div className="setting-info"><h3 className="setting-label">Bird Groups</h3>
          <p className="setting-description">Choose the groups you want to practice. <span className="filter-count">{groups.filter(g => !selected.length || selected.includes(g.id)).reduce((n,g) => n + g.species_count, 0)} species</span></p>
        </div>
        <div className="groups-controls"><button className={'groups-all-btn ' + (!selected.length ? 'groups-all-active' : '')}
          onClick={() => save({...settings, selectedGroups: []})}>All Groups</button></div>
        <div className="groups-grid">{groups.map(g => <button key={g.id} onClick={() => toggle(g.id)}
          aria-pressed={selected.includes(g.id)} className={'group-chip ' + (!selected.length ? 'group-chip-all' : selected.includes(g.id) ? 'group-chip-selected' : '')}>
          {g.name}<span className="group-chip-count">{g.species_count}</span></button>)}</div>
      </section>
    </div>
  </div>;
}

function Progress({ records, go, clear }) {
  const [sort, setSort] = useState({ key: 'name', direction: 1 });
  const rows = birds.filter(b => records[b.id]).map(bird => {
    const { correct, incorrect } = records[bird.id];
    const total = correct + incorrect;
    return { name: bird.name, correct, incorrect, total, accuracy: correct / total };
  });
  rows.sort((a,b) => sort.direction * (sort.key === 'name' ? a.name.localeCompare(b.name) : a[sort.key] - b[sort.key]));
  const total = rows.reduce((sum, row) => sum + row.total, 0);
  const correct = rows.reduce((sum, row) => sum + row.correct, 0);
  function column(key, label) {
    const active = key === sort.key;
    return <th className={key === 'name' ? 'sortable' : 'sortable col-num'}>
      <button onClick={() => setSort({ key, direction: active ? -sort.direction : key === 'name' ? 1 : -1 })}>
        {label}{active && (sort.direction === 1 ? ' ↑' : ' ↓')}
      </button>
    </th>;
  }
  return <div className="progress-page">
    <Header title="Progress" go={go}><button className="clear-btn" disabled={!total}
      onClick={() => { if (window.confirm('Clear all BirdBrain progress for this profile on this device?')) clear(); }}>Clear</button></Header>
    <div className="summary-cards">
      {[[rows.length,'Species Seen'], [total,'Total Answers'], [percent(correct,total),'Accuracy']].map(([value,label]) =>
        <div className="summary-card" key={label}><span className="summary-value">{value}</span><span className="summary-label">{label}</span></div>)}
    </div>
    {!rows.length ? <div className="progress-empty"><p>No birds studied yet.</p><button className="progress-cta" onClick={() => go('Practice')}>Start Practicing</button></div> :
      <div style={{overflowX:'auto'}}><table className="progress-table">
        <thead><tr>{column('name','Species')}{column('total','Seen')}<th className="col-num">✓</th><th className="col-num">✗</th>{column('accuracy','Accuracy')}</tr></thead>
        <tbody>{rows.map(row => <tr key={row.name}><td>{row.name}</td><td className="col-num">{row.total}</td>
          <td className="col-num col-correct">{row.correct}</td><td className="col-num col-incorrect">{row.incorrect}</td>
          <td className="col-num"><span className={row.accuracy >= .8 ? 'accuracy-good' : row.accuracy >= .5 ? 'accuracy-ok' : 'accuracy-bad'}>{percent(row.correct,row.total)}</span></td></tr>)}</tbody>
      </table></div>}
  </div>;
}
