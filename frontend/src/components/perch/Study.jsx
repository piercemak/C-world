import Visitor from './Visitor.jsx';
import { useEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import catalog from './catalog.json';
import styles from './perch.css?raw';
import { question, regionalBirds, shuffled } from './quiz.js';
import Journal from './Journal.jsx';

const { birds, groups } = catalog;
// Reuse signed URLs during a session so the browser can reuse its HTTP image cache.
const signed = new Map();
function photoUrl(file) {
  const cached = signed.get(file);
  if (cached && cached.until > Date.now()) return cached.url;
  const query = new URLSearchParams({ key: 'perch/v1/photos/' + file, bucket: 'all-shows' });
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
    photoUrl(file).then(url => { if (active) setSource(url); },
      () => { if (active) setSource(false); });
    return () => { active = false; };
  }, [file, attempt]);

  // Failed speculative requests must never block the visible card.
  if (background && !source) return null;
  if (preview) return source ? <span className="home-cta-bg" style={{ backgroundImage: 'url("' + source + '")' }} /> : null;
  if (source === false) return <button className="next-button" onClick={() => {
    signed.delete(file);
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
const frameHtml = '<!doctype html><html lang="en"><head><title>BirdBrain</title><style>' + styles + '</style></head><body></body></html>';
export default function Study({ profileId, close }) {
  const [doc, setDoc] = useState(null);
  const [page, setPage] = useState('Home');
  const prefix = 'perch:' + (profileId ?? 'guest') + ':';
  const [savedSettings, saveSettings, settingsError] = useSaved(prefix + 'settings', defaults);
  const settings = { chime: "on", haptics: "on", ...savedSettings };
  const [records, saveRecords, progressError] = useSaved(prefix + 'progress', {});
  useEffect(() => {
    if (!doc) return;
    function escape(e) { if (e.key === 'Escape') close(); }
    doc.addEventListener('keydown', escape);
    return () => doc.removeEventListener('keydown', escape);
  }, [doc, close]);
  useEffect(() => {
    if (!doc) return;
    doc.defaultView.scrollTo(0, 0);
    doc.querySelector('h1')?.focus();
  }, [page, doc]);

  function record(id, correct) {
    const counts = records[id] || { correct: 0, incorrect: 0 };
    const key = correct ? 'correct' : 'incorrect';
    saveRecords({ ...records, [id]: { ...counts, [key]: counts[key] + 1 } });
  }
  return <>
    <iframe title="BirdBrain" srcDoc={frameHtml} onLoad={e => setDoc(e.currentTarget.contentDocument)} />
    {doc && createPortal(<>
      {(progressError || settingsError) && <p role="alert">Storage unavailable. Changes will last until you close BirdBrain.</p>}
      {page === 'Home' && <Home go={setPage} />}
      {page === 'Practice' && <Practice save={saveSettings} go={setPage} settings={settings} records={records} record={record} />}
      {page === 'Progress' && <Progress go={setPage} records={records} clear={() => saveRecords({})} />}
      {page === 'Settings' && <Settings go={setPage} settings={settings} save={saveSettings} />}
      {page === 'Blog' && <Journal go={setPage} />}
      <div aria-hidden="true" className={page === 'Home' ? 'woodland woodland-home' : 'woodland'}>
        {page === 'Home' && <Visitor />}
      </div>
    </>, doc.body)}
  </>;
}

function Home({ go }) {
  const [images] = useState(() => shuffled(birds).slice(0, 12).map(b => b.photos[0].file));
  const [index, setIndex] = useState(null);
  const hovering = index !== null;
  useEffect(() => {
    if (!hovering || window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const timer = setInterval(() => setIndex(i => (i + 1) % images.length), 150);
    return () => clearInterval(timer);
  }, [hovering, images]);
  return <div className="home"><div className="home-content">
    <h1 tabIndex={-1} className="home-title"><span className="home-title-icon" aria-hidden="true" />BirdBrain</h1>
    <p className="home-subtitle">Learn to identify birds by sight.</p>
    <p className="home-description">{birds.length} species · {groups.length} groups</p>
    <div className="home-actions">
      <button className="home-cta" onClick={() => go('Practice')} onMouseEnter={() => setIndex(0)} onMouseLeave={() => setIndex(null)}>
        <span className="home-cta-text">Start Practicing</span>
        {hovering && <BirdImage key={images[index]} file={images[index]} preview />}
      </button>
      {['Progress', 'Settings'].map(p => <button key={p} className="home-secondary" onClick={() => go(p)}>{p}</button>)}
    </div>
    <button className="home-blog-link" onClick={() => go('Blog')}>From the Canopy</button>
    <p className="home-attribution">Bird images courtesy of the <a href="https://dl.allaboutbirds.org/nabirds" target="_blank" rel="noreferrer">NABirds</a> dataset and iNaturalist contributors.</p>
  </div>
  </div>;
}

function Header({ title, go, children }) {
  return <header className={title.toLowerCase() + '-header'}>
    <button className="back-link" onClick={() => go('Home')}>← Home</button>
    <h1 tabIndex={-1}>{title}</h1>{children || <div style={{width: 60}} />}
  </header>;
}

function Practice({ settings, save, go, ...props }) {
  const [regions, setRegions] = useState(null);
  const [retry, setRetry] = useState(0);
  useEffect(() => {
    const controller = new AbortController();
    fetch('/perch/atlas.json', { signal: controller.signal })
      .then(response => {
        if (!response.ok) throw new Error('Region data unavailable');
        return response.json();
      })
      .then(data => setRegions(data.regions))
      .catch(() => { if (!controller.signal.aborted) setRegions([]); });
    return () => controller.abort();
  }, [retry]);
  const id = settings.region || '';
  const region = regions?.find(item => item.id === id);
  const pool = regionalBirds(birds, region);
  const choose = region => save({ ...settings, region });
  return <div className="practice">
    <Header title="Practice" go={go}>
      <label className="practice-region">Region
        <select value={id} onChange={e => choose(e.target.value)}>
          <option value="">All regions</option>
          {id && !region && <option value={id}>{regions ? 'Unavailable' : 'Loading…'}</option>}
          {regions?.length > 0 && ['Countries', 'US states & DC'].map((name, group) =>
            <optgroup key={name} label={name}>
              {regions.filter(r => r.id.startsWith('US-') === Boolean(group)).map(r =>
                <option key={r.id} value={r.id}>{r.name}</option>)}
            </optgroup>)}
        </select>
      </label>
    </Header>
    {regions?.length === 0 && <button className="back-link" onClick={() => {
      setRegions(null);
      setRetry(n => n + 1);
    }}>Regions unavailable · Retry</button>}
    {id && !region ? <p role="status">{regions ? 'Choose All regions to continue.' : 'Loading regional birds…'}</p>
      : region && settings.selectedGroups.length && !pool.some(b => settings.selectedGroups.includes(b.groupId))
        ? <p>No matches for your groups in this seasonal list. <button className="back-link"
            onClick={() => go('Settings')}>Change groups</button></p>
        : <PracticeRound key={id} pool={pool} settings={settings} go={go} {...props} />}
  </div>;
}

function PracticeRound({ settings, go, records, record, pool }) {
  const tone = useRef(null);
  useEffect(() => () => tone.current?.pause(), []);
  const [[card, upcoming], setQueue] = useState(() => {
    const first = question(pool, settings);
    return [first, question(pool, settings, first.bird.id)];
  });
  const [index, setIndex] = useState(0);
  const [answer, setAnswer] = useState(null);
  const [score, setScore] = useState({ total: 0, correct: 0, streak: 0 });
  const { bird, photos, options } = card;
  const photo = photos[index];
  // Keep keyed images mounted across Next, including the already decoded first frame.
  const [started, setStarted] = useState(false);
  const gallery = !started ? [photo.file] : [...new Set([photo.file, upcoming.photos[0].file,
    ...photos.map(p => p.file), ...upcoming.photos.map(p => p.file)])];
  const correct = answer === bird.id;
  const counts = records[bird.id];
  function select(id) {
    if (answer) return;
    const hit = id === bird.id;
    if (hit && settings.chime === 'on') {
      const chime = tone.current ??= new Audio('/perch/perch-note.wav');
      chime.currentTime = 0;
      chime.play().catch(() => {});
    }
    if (settings.haptics === 'on') navigator.vibrate?.(hit ? 18 : 9);
    setAnswer(id);
    record(bird.id, hit);
    setScore({ total: score.total + 1, correct: score.correct + Number(hit), streak: hit ? score.streak + 1 : 0 });
  }
  function next(e) {
    const doc = e.currentTarget.ownerDocument;
    setQueue([upcoming, question(pool, settings, upcoming.bird.id)]);
    setAnswer(null);
    setIndex(0);
    doc.defaultView.scrollTo(0, 0);
    doc.querySelector('h1').focus();
  }
  function optionStyle(id) {
    if (!answer) return 'option';
    if (id === bird.id) return 'option option-correct';
    return id === answer ? 'option option-wrong' : 'option option-dimmed';
  }
  return <div className="practice-content">
      <div className="bird-image-container">
        {gallery.map(file =>
          <BirdImage key={file} file={file} background={file !== photo.file} onReady={() => setStarted(true)} />)}
        <span className="photographer-credit">📷 {photo.source ? <a href={photo.source} target="_blank" rel="noreferrer">{photo.photographer} · WebP</a> : photo.photographer}</span>
        {photos.length > 1 && <>
          {[-1, 1].map(step => <button key={step} aria-label={step < 0 ? 'Previous photo' : 'Next photo'}
            className={'gallery-arrow gallery-arrow-' + (step < 0 ? 'left' : 'right')}
            onClick={() => { setIndex((index + step + photos.length) % photos.length); }}>{step < 0 ? '‹' : '›'}</button>)}
          <span className="gallery-counter">{index + 1} / {photos.length}</span>
        </>}
        {photo.variant_label && <span className="variant-label">{photo.variant_label}</span>}
      </div>
      <div className="study-side" key={bird.id}>
      {!answer && <><p className="question-prompt">What bird is this?</p>
      <div className="options-grid">{options.map(o => <button key={o.id} className={optionStyle(o.id)}
        disabled={!!answer} onClick={() => select(o.id)}>{o.name}</button>)}</div></>}
      {answer && <div className="result-section">
        <p role="status" className={'result-text ' + (correct ? 'result-correct' : 'result-review')}>
          {correct ? '✓ Correct' : 'Look closer'}</p>
        <h2>{bird.name}</h2>
        <p className="group-caption">{bird.group}</p>
        <div className="clue"><strong>Look for</strong>{bird.field_cue}</div>
        {!correct && <div className="clue contrast"><strong>You chose {options.find(o => o.id === answer)?.name}</strong>
          {options.find(o => o.id === answer)?.field_cue}</div>}
        <button className="next-button" onClick={next}>Next Bird →</button>
        <details className="more-info">
          <summary>More about {bird.name}</summary>
          {bird.description && <p>{bird.description}</p>}
          {bird.identification_tips && !bird.identification_tips.includes(bird.field_cue) && <p>{bird.identification_tips}</p>}
          <p>Your record · {counts.correct} correct, {counts.incorrect} incorrect</p>
        </details>
        <div className="stats-bar">
          <span className="stat">Session · {score.correct}/{score.total} ({percent(score.correct, score.total)})</span>
          {score.streak >= 3 && <span className="stat stat-streak">🔥 {score.streak} streak</span>}
          <span className="stat stat-muted">{Object.keys(records).length} species seen ever</span>
        </div>
      </div>}
      </div>
  </div>;
}

function Settings({ go, settings, save }) {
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
