import { apiFetch } from '../../lib/apiClient.js';
import { expeditions,titles,ranksAt } from './learning.js';
import habitats from './birdingTrail.json';
import { currentStep, bestScore, finishStep, trailBirds, trailSteps, trailLesson, trailDestination } from './trail.js';
import { TreePine, Mountain, Waves, Flag, Lock, LockOpen } from 'lucide-react';
import { facts } from './profileProgress.js';
import { Bird, Crown, MoonStar, Sunrise, Feather, Send, Copy, RotateCcw } from 'lucide-react';
import { useProfileProgress } from './useProfileProgress.js';
import { recordHonor, summarizeHonors, streakMilestone } from './honors.js';
import { rank, ranks, coverage } from './collection.js';
import { PhotoFlag, PhotoQueue } from './PhotoReview.jsx';
import { automaticHabitat, loadHabitats, mergeHabitats, signedAsset } from './habitats.js';
import Visitor from './Visitor.jsx';
import { ArrowLeft, ArrowRight, AudioLines, ChartColumn, Check, ChevronLeft, ChevronRight, Clock3,
  CalendarDays, Eye, Target, Star, Columns2, Earth, Flame, Leaf, Play, SlidersHorizontal, Sparkles, Volume2, VolumeX, X } from 'lucide-react';
import font from '@fontsource/poppins/files/poppins-latin-600-normal.woff2?url';
import { challenge, stages, prompts, cropStyle } from './challenge.js';
import { feedback, comparisonPhotos, focusPrompt, sightHints } from './feedback.js';
import pairs from './pairs.json';
import regions from './regions.json';
import { comparison as songComparison, recommendations, missions, trackFieldFacts, rewards, clock, draw, personalPairs, weaknesses, recall, seasonalAdditions, isDue, studyList, updateRecord } from './learning.js';
import { lazy, Suspense, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import catalog from './catalog.json';
import styles from './perch.css?raw';
const EarthView = lazy(() => import('./EarthView.jsx'));
import {contrast, listeningDrill, playableAtlas, warmClip} from './listening.js';
import RecordingPlayer from './RecordingPlayer.jsx';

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

function useVerdict(settings) {
  const tone = useRef(null);
  useEffect(() => () => tone.current?.pause(), [settings.chime]);
  return (hit,run=0) => {
    if (settings.haptics === 'on') navigator.vibrate?.(hit ? run >= 3 ? [12, 60, 22, 65, Math.min(5,run)*5] : [12, 65, 24] : [21, 90, 10]);
    if (settings.chime !== 'on') return;
    const src = hit ? '/perch/perch-note.wav?v=2413c8ce' : '/perch/perch-retry.wav';
    if (!tone.current?.src.endsWith(src)) {
      tone.current?.pause();
      tone.current = new Audio(src);
    }
    const chime = tone.current;
    chime.currentTime = 0;
    chime.play().catch(() => {});
  };
}

function tick(settings) {
  if (settings.haptics === 'on') navigator.vibrate?.(8);
}

function MasteryMeter({level, advanced}) {
  return <span className={'mastery-meter level' + level} role="status">
    <span aria-hidden="true">{[1,2,3].map(n =>
      <i key={n} className={n <= level ? 'earned' : ''} style={{'--step':n}}/>)}</span>
    {advanced && <span className="rank-up">↑ Advanced to </span>}{ranks[level]}
  </span>;
}

function useMarks(settings) {
  const [feature, choose] = useState(null);
  const [shown, show] = useState(true);
  function forPhotos(photo, other, guide) {
    const marks = [...(photo.guideMarks || []), ...(other?.guideMarks || [])];
    if (!marks.length && !guide?.names.length) return {};
    const names = guide?.names.length ? guide.names : [...new Set(marks.map(m => m.feature))];
    const active = guide?.names.length ? guide.feature : (names.includes(feature) ? feature : names[0]);
    const controls = <div className="mark-controls row" role="group" aria-label="Field marks">
      <button onClick={()=>{tick(settings);show(!shown);}}>{shown ? 'Hide marks' : 'Show marks'}</button>
      {names.map(name => <button key={name} aria-pressed={shown && name === active}
        onClick={()=>{tick(settings);choose(name);show(true);}}>{name}</button>)}
    </div>;
    const find = image => shown && image?.guideMarks?.find(m => m.feature === active);
    return {controls, actualMark:find(photo), otherMark:find(other)};
  }
  return {forPhotos, feature, shown, choose, reset: () => {choose(null);show(true);}};
}

function BirdImage({ file, preview = false, background = false, onReady, mark, challenge, onGuess, crop }) {
  const [size, setSize] = useState(null);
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
  return <><img className="bird-image" src={source} alt={background ? '' : 'Identify this bird'}
    style={background || (crop && !size) ? { display: 'none' } : crop ? cropStyle(crop.photos[0].guideMarks[0],crop.stage,size) : challenge ? {cursor:'crosshair'} : undefined}
    onClick={e=>{
      if (!challenge || !size) return;
      const rect = e.currentTarget.getBoundingClientRect();
      const scale = Math.min(rect.width/size.w,rect.height/size.h);
      const w = size.w*scale, h = size.h*scale;
      const x = e.clientX - rect.left - (rect.width-w)/2;
      const y = e.clientY - rect.top - (rect.height-h)/2;
      if (x<0 || y<0 || x>w || y>h) return;
      onGuess(Math.hypot(x-w*challenge.x,y-h*challenge.y) <= Math.max(16,w*challenge.diameter/2));
    }}
    onLoad={e => {
      const image = e.currentTarget;
      if (background && image.decode) image.decode().catch(() => {});
      setSize({w:image.naturalWidth,h:image.naturalHeight});
      image.classList.add('loaded');
      if (!background) onReady?.();
    }} onError={() => setSource(false)} />
    {!background && mark && size && <svg key={mark.feature} className="field-ring" aria-hidden="true"
      viewBox={`0 0 ${size.w} ${size.h}`} preserveAspectRatio="xMidYMid meet">
      <circle cx={size.w * mark.x} cy={size.h * mark.y} r={size.w * mark.diameter / 2}
        pathLength="1" vectorEffect="non-scaling-stroke"/>
    </svg>}
  </>;
}
const percent = (correct, total) => Math.round(100 * correct / (total || 1)) + '%';

// Keep BirdBrain's original typography, viewport breakpoints and resets inside its own document.
const frameHtml = '<!doctype html><html lang="en"><head><title>BirdBrain</title><style>' + styles.replace('POPPINS_URL',font) + '</style></head><body></body></html>';
function usePhotos(count, initial = 0) {
  const [state, set] = useState({ index: initial, direction: 0 });
  const touch = useRef(null);
  const move = useCallback(delta => {
    if (count > 1) set(prev => ({ index: (prev.index + count + delta) % count, direction: delta }));
  }, [count]);
  const gestures = {
    'data-slide': state.direction,
    onTouchStart(e) {
      touch.current = e.touches.length === 1 && !e.target.closest('a,button,.zoom') ? e.touches[0] : null;
    },
    onTouchEnd(e) {
      const start = touch.current;
      touch.current = null;
      if (!start || e.touches.length) return;
      const dx = e.changedTouches[0].clientX - start.clientX;
      const dy = e.changedTouches[0].clientY - start.clientY;
      if (Math.abs(dx) > Math.max(48, 1.6 * Math.abs(dy))) move(dx < 0 ? 1 : -1);
    },
    onTouchCancel() { touch.current = null; },
  };
  return { index: state.index, move, gestures, reset: () => set({ index: 0, direction: 0 }) };
}

function PhotoControls({count, index, move}) {
  if (count < 2) return null;
  return <>
    <button className="gallery-arrow gallery-arrow-left" aria-label="Previous photo" onClick={() => move(-1)}><ChevronLeft/></button>
    <span className="gallery-counter" aria-live="polite" aria-atomic="true">
      {index + 1} / {count}
      {count <= 7 && <span className="photo-dots" aria-hidden="true">
        {Array.from({length:count}, (_, i) => <i key={i} className={index === i ? 'current' : ''}/>)}
      </span>}
    </span>
    <button className="gallery-arrow gallery-arrow-right" aria-label="Next photo" onClick={() => move(1)}><ChevronRight/></button>
  </>;
}

function DiscoveryBadge() {
  return <strong className="discovery" role="status">
    <span className="discovery-mark" aria-hidden="true">
      {Array.from({length:6}, (_, i) => <i key={i} style={{'--angle': (i * 60 + 15) + 'deg'}}>✦</i>)}
    </span>
    Added to your Field Guide
  </strong>;
}

function cyclePhoto(e, count, move) {
  if (count < 2 || e.defaultPrevented || e.altKey || e.ctrlKey || e.metaKey || e.shiftKey ||
      e.target.isContentEditable || e.target.closest?.('input,textarea,select,audio,video,[role="slider"],[role="radiogroup"]')) return;
  const step = e.key === 'ArrowLeft' ? -1 : e.key === 'ArrowRight' ? 1 : 0;
  if (!step) return;
  e.preventDefault();
  if (!e.repeat) move(step);
}

export default function Study({ profileId, close }) {
  const [doc, setDoc] = useState(null);
  const [page, setPage] = useState('Home');
  const [motion, setMotion] = useState('');
  // Keep the earned day through region changes and consume it once at results or exit.
  const earnedDay = useRef(null);
  const milestones = useRef({});
  const pins = useRef(new Map());
  const sessionHonors = useRef(new Map());
  const [celebration, celebrate] = useState(null);
  const dismissCelebration = useCallback(() => celebrate(null), []);
  const finishSession = useCallback((score, challenge) => {
    let honors = summarizeHonors(sessionHonors.current);
    if (pins.current.size) {
      const pin = [...pins.current.values()].at(-1);
      const more = pins.current.size-1;
      const title = pin.title+' · Level '+pin.tier+(more ? ' +'+more : '');
      honors = {...honors, pin, extraPins:[...pins.current.values()].slice(0,-1), headline: more ? 'Badges unlocked' : 'Badge unlocked',
        summary:[title,honors?.summary].filter(Boolean).join(' · ')};
      pins.current.clear();
    }
    const {promotion,trip} = milestones.current;
    if (promotion || trip) {
      honors = {...honors, promotion, trip, headline:promotion || 'Expedition complete',
        summary:[promotion && 'New rank · '+promotion, trip, honors?.summary].filter(Boolean).join(' · ')};
      milestones.current = {};
    }
    if (score || honors || earnedDay.current)
      celebrate({score, challenge, honors, report: earnedDay.current});
    earnedDay.current = null;
    sessionHonors.current.clear();
  },[]);
  const navigate = useCallback((next, back = false) => {
    if (next !== 'Practice') finishSession();
    setMotion(back || next === 'Home' ? 'back' : 'forward');
    setPage(next);
  }, [finishSession]);
  const {settings, saveSettings, earRecords, saveEar, records, saveRecords, failed, offline, sync, syncLabel, clear} = useProfileProgress(profileId);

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
  const habitatId = choice === 'auto' ? automaticHabitat(settings.region, atlas) : choice;
  const scene = habitats[habitatId];
  useEffect(() => {
    if (page !== 'Home' && page !== 'Settings') return;
    const controller = new AbortController();
    const {signal} = controller;
    let timer, pending=false;
    async function refresh() {
      clearTimeout(timer);
      if (document.hidden || signal.aborted || pending) return;
      pending=true;
      try {
        const latest = await loadHabitats(signal);
        if (!signal.aborted) setHabitats(old => mergeHabitats(old,latest));
      } catch { /* Keep playing the last known playlist while offline. */ }
      finally {
        pending=false;
        if (!signal.aborted && !document.hidden) timer=setTimeout(refresh,120000);
      }
    }
    document.addEventListener('visibilitychange',refresh);
    refresh();
    return () => {
      controller.abort();
      clearTimeout(timer);
      document.removeEventListener('visibilitychange',refresh);
    };
  }, [page,habitatId]);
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
    page === 'Practice';
  useEffect(() => {
    if (!needsAtlas || atlas) return;
    const controller = new AbortController();
    fetch('/perch/atlas.json?v=5', { signal: controller.signal })
      .then(r => { if (!r.ok) throw Error(); return r.json(); })
      .then(data => {
        if (!data.continentalLists || !data.continents || !data.taxonomy) throw Error('Outdated atlas');
        setAtlas(playableAtlas(data));
      }).catch(() => { if (!controller.signal.aborted) setAtlas(false); });
    return () => controller.abort();
  }, [needsAtlas, attempt, atlas]);
  useEffect(() => {
    if (!celebration) return;
    const {score, honors} = celebration;
    if (!score && !honors) return;
    const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (settings.haptics === 'on') {
      const perfect = score && score.total === score.correct;
      navigator.vibrate?.(reduced ? 15 : perfect ? [12,105,14,85,19,92,32] :
        honors?.pin ? [10,118,20,55,12] : [12,95,20]);
    }
    const chime = settings.chime === 'on' ? new Audio('/perch/perch-finish.wav') : null;
    chime?.play().catch(()=>{});
    return () => { chime?.pause(); };
  },[celebration,settings.chime,settings.haptics]);
  function record(bird, hit, unsure, wrong, audio, file, effortless, result) {
    const id = bird.id;
    const history = audio ? earRecords : records;
    const write = audio ? saveEar : saveRecords;
    const now = new Date();
    const next = { ...history, [id]: updateRecord(history[id], hit, unsure, wrong, now, clock(history)+1, file, settings.retention, effortless) };
    trackFieldFacts(next, history[id], {...result,id,hit,now,group:bird.groupId});
    if (result.step) finishStep(result.step, next, result.correct, result.length);
    recordHonor(sessionHonors.current, bird, file, audio, rank(history[id]), rank(next[id]));
    const before = missions(birds,records,earRecords,settings.goal,now);
    const after = missions(birds,audio ? records : next,audio ? next : earRecords,settings.goal,now);
    for (const [i,b] of after.badges.entries()) {
      if (b.tier <= before.badges[i].tier) continue;
      next[facts]['at:'+b.id+':'+b.tier] = Math.floor(+now/1000);
      pins.current.delete(b.id);
      pins.current.set(b.id,b);
    }
    if (after.tier>before.tier) milestones.current.promotion=after.title;
    if (after.expedition.count>=5 && before.expedition.count<5) milestones.current.trip=after.expedition.name;
    write(next);
    if (after.streak > before.streak) earnedDay.current = after;
    return rewards(before,after);
  }
  function start(nextMode = 'Practice') {
    if (page!=='Practice') setOrigin(page);
    setMode(nextMode);
    navigate('Practice');
  }
  const shared = { settings, save: saveSettings, earRecords, records, atlas, start, go: next => next === 'Practice' ? start() : navigate(next) };
  const title = { Explore:'Regional & Birdsong', Guide:'Field Guide' }[page] || page;
  const back = page === 'Practice' ? origin : 'Home';
  const destination = ({ Home:'BirdBrain Home', Explore:'Regional study', Guide:'Field Guide' })[back] || back;
  useEffect(() => {
    if (!doc) return;
    function escape(e) {
      if (e.key !== 'Escape' || e.repeat || e.defaultPrevented || doc.querySelector('dialog[open]') ||
          e.target.closest?.('input,select,textarea,[contenteditable]')) return;
      e.preventDefault();
      if (page === 'Home') close();
      else navigate(back, true);
    }
    doc.addEventListener('keydown', escape);
    return () => doc.removeEventListener('keydown', escape);
  }, [doc, close, page, back, navigate]);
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
          {page !== 'Home' && <button className="home-back" aria-label={'Back to ' + destination}
            onClick={() => navigate(back, true)}><ChevronLeft/><span>{destination}</span></button>}
          <h1 key={page} tabIndex={-1}>{page === 'Home' ? <><span className="home-title-icon" aria-hidden="true"/>BirdBrain</> : title}</h1>
          <button className="audio-switch" aria-label="Answer sounds" aria-pressed={settings.chime === 'on'}
            onClick={() => saveSettings({...settings,chime:settings.chime === 'on' ? 'off':'on'})}>
            {settings.chime === 'on' ? <Volume2/> : <VolumeX/>}
          </button>
          {page === 'Home' && <button className="library" aria-label="Back to Library" onClick={close}><ArrowLeft/><span>Library</span></button>}
        </header>
        <main key={page} data-motion={motion}>
          {offline && <button onClick={sync}>Saved locally · Retry profile sync</button>}
          {failed && <p role="alert">Storage unavailable. Changes will last until you close BirdBrain.</p>}
          {page === 'Birding Trail' && <BirdingTrail {...shared}/>}
          {page === 'Home' && <Home {...shared} inspect={setSpecies} />}
          {page === 'Practice' && <Practice key={mode} {...shared} celebrating={!!celebration} mode={mode} record={record} finishSession={finishSession} />}
          {page === 'Progress' && <Progress {...shared} profileId={profileId} clear={clear} syncLabel={syncLabel} />}
          {page === 'Settings' && <Settings {...shared} habitats={habitats} scene={scene} key={reviewFile || "settings"} inspect={(bird,file) => { setReviewFile(file); setSpecies(bird); }} />}
          {['Explore','Guide'].includes(page) && <Directory {...shared} explore={page === 'Explore'} inspect={setSpecies} />}
          {needsAtlas && atlas === false && <button onClick={() => { setAtlas(null); retry(n => n+1); }}>Regional data unavailable · Retry</button>}
        </main>
      </div>
      {celebration && (celebration.report
        ? <BrainStreak {...celebration} dismiss={dismissCelebration}/>
        : <LessonCelebration {...celebration} dismiss={dismissCelebration}/>)}
      {species && <Species settings={settings} save={saveSettings} records={records} earRecords={earRecords} bird={species} atlas={atlas} initialFile={reviewFile} close={() => { setSpecies(null); setReviewFile(null); }} />}
    </>, doc.body)}
  </>;
}

function StreakRibbon({report}) {
  const {week,weekday,days,streak} = report;
  const active = week[weekday];
  const [replay,setReplay] = useState(null);
  const Count = active ? 'button' : 'div';
  return <section className="streak-ribbon" aria-label="Study streak">
    {replay && <BrainStreak report={replay} dismiss={()=>setReplay(null)}/>}
    <Count className="streak-count" onClick={active ? ()=>setReplay(report) : undefined}>
      <Flame size={36} aria-hidden="true"/>
      <span><strong>{streak} day streak</strong>
        <small>{active?'Today secured · Replay':streak?'One answer to extend':'Start with one answer'}</small></span>
    </Count>
    <ol className="streak-week">{['Mon','Tue','Wed','Thu','Fri','Sat','Sun'].map((day,i)=>
      <li key={day} aria-current={i===weekday?'date':undefined} style={{'--step':i}}
        aria-label={day+(i===weekday?', today':'')+(week[i]?', studied':', no practice')}
        className={week[i] && week[i-1]?'linked':''}>
        {day}<span>{week[i] && <b><Check size={15} strokeWidth={3.5}/></b>}</span>
      </li>)}</ol>
    <div className="streak-goal">{days>=4?'Weekly goal met · '+days+' days':'This week · '+days+'/4 days'}
      <div aria-hidden="true"><span style={{width:Math.min(100,days*25)+'%'}}/></div>
    </div>
  </section>;
}

function Fold({title,detail,children}) {
  const [open,setOpen] = useState(false);
  return <div className="study-fold">
    <button className="fold-trigger" aria-expanded={open} onClick={()=>setOpen(!open)}>
      {title}<small>{detail}</small><ChevronRight aria-hidden="true"/>
    </button>
    {open && <div className="fold-body">{children}</div>}
  </div>;
}

const emblems = {sight:Eye,sound:AudioLines,both:Sparkles,days:CalendarDays,
  flight:Send,fire:Flame,perfect:Crown,globe:Earth,owl:MoonStar,early:Sunrise,
  pair:Copy,recall:RotateCcw,natural:Leaf,brain:Bird};

function FieldPin({goal}) {
  const Icon = emblems[goal.id];
  const finish = Math.ceil(4*goal.tier/goal.levels.length);
  return <span aria-hidden="true" className={'field-pin metal-'+finish}>
    <Icon strokeWidth={2.3}/>
    {Array.from({length:goal.tier},(_,i)=><span key={i} style={{transform:'rotate('+((i-(goal.tier-1)/2)*14)+'deg)'}}/>) }
  </span>;
}

function BadgeTile({goal}) {
  const [open,setOpen] = useState(false);
  return <button className="field-goal pin-tile" aria-expanded={open} onClick={()=>setOpen(!open)}>
    <span><FieldPin goal={goal}/><span>{goal.title}
      <small>{goal.tier ? 'Level '+goal.tier+' · '+(goal.complete?'Complete':goal.count+'/'+goal.target) : 'Locked'}</small>
    </span><ChevronRight size={15}/></span>
    {open && <small>{goal.count} / {goal.target} {goal.unit}
      {goal.earnedAt && <span>Earned {new Date(goal.earnedAt*1000).toLocaleDateString()}</span>}
      {goal.levels.length>1 && <span>Levels · {goal.levels.join(' · ')}</span>}
    </small>}
    <progress aria-label={goal.title+' progress'} value={Math.min(goal.count,goal.target)} max={goal.target}/>
  </button>;
}

function FieldGoals({records,earRecords,settings,start,badges=false}) {
  const [now,setNow] = useState(()=>new Date());
  useEffect(()=>{
    const timer = setInterval(()=>setNow(new Date()),30000);
    return ()=>clearInterval(timer);
  },[]);
  const report = useMemo(()=>missions(birds,records,earRecords,settings.goal,now),[records,earRecords,settings.goal,now]);
  const items = badges ? report.badges : report.quests;
  const icons = {goal:Target,identify:Eye,ear:AudioLines,groups:Leaf,sight:Eye,sound:AudioLines,both:Sparkles,days:CalendarDays};
  return <section className="field-goals">
    <StreakRibbon report={report}/>
    <Fold title={badges?'Field badges':'Daily quests'}
      detail={items.filter(q=>q.tier>0).length+'/'+items.length+(badges?' earned':' done')}>
    <div className="field-grid">{items.map(q=>{
      if (badges) return <BadgeTile key={q.id} goal={q}/>;
      const Icon = q.complete ? Check : icons[q.id];
      const Tag = q.complete ? 'div' : 'button';
      return <Tag key={q.id} className={'field-goal'+(q.tier?' earned':'')}
        onClick={Tag==='button'?()=>start(q.id==='ear'?'QuestEar':q.id==='groups'?'QuestGroups':'Practice'):undefined}>
        <span><Icon size={17}/>{q.title}<b>{q.complete?(q.id==='goal'?'✓ '+q.count+' answers':'Done'):q.count+'/'+q.target}</b></span>
        <progress aria-label={q.title+' progress'} max={q.target} value={Math.min(q.count,q.target)}/>
      </Tag>;
    })}</div>
    </Fold>
  </section>;
}

function Home({ go, settings, save, records, earRecords, start, inspect }) {
  const studied = birds.filter(b => records[b.id]);
  const unlocked = studied.filter(b => records[b.id].correct);
  const visualCount = clock(records), audioCount = clock(earRecords);
  const [now,setNow] = useState(Date.now);
  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()),30000);
    return () => clearInterval(timer);
  },[]);
  const due = studied.filter(b => isDue(records[b.id],visualCount,now));
  const soundDue = birds.filter(b => isDue(earRecords[b.id],audioCount,now));
  const drills = useMemo(()=>personalPairs(birds,records),[records]);
  const weak = studied.filter(b => records[b.id].correct < 4*records[b.id].incorrect);
  const tiles = [
    ['Guide', Leaf, 'Field Guide', unlocked.length + ' of ' + birds.length + ' in color'],
    ['Progress', ChartColumn, 'Progress', studied.length + ' of ' + birds.length + ' studied'],
    ['Settings', SlidersHorizontal, 'Settings', settings.selectedGroups.length ? settings.selectedGroups.length + ' selected' : 'All groups'],
  ];
  return <div className="home">
    <div className="opening">
      <section className="cover">
        <h2>PUT THAT BIRDBRAIN<br/>TO GOOD USE</h2>
        <p>{birds.length} species&ensp;·&ensp;{groups.length} groups</p>
        <div className="row">
          <button className="primary home-cta" onClick={() => go('Birding Trail')}><Feather/>Birding Trail · {currentStep(records)}/{trailSteps.length}<ChevronRight/></button>
          <button onClick={() => start()}><Play fill="currentColor"/>Free practice</button>
          <button className="explore" onClick={() => go('Explore')}><Earth/> Explore the globe</button>
          <Region settings={settings} save={save}/>
        </div>
      </section>
      <section className="lesson glass" aria-label="Daily lesson">
        <div className="lesson-heading">
          <svg width="38" height="32" viewBox="0 0 38 32" aria-hidden="true">
            <defs><linearGradient id="lesson-sun" x2="0" y2="1">
              <stop stopColor="var(--cream)"/><stop offset="1" stopColor="var(--clay)"/>
            </linearGradient></defs>
            <path fill="url(#lesson-sun)" d="M5 23a12 12 0 0 1 24 0Z"/>
            <path d="M2 25h30M9 29h16M17 4q4 0 6 3q1-3 6-4M29 11q2 0 4 3q1-3 4-4"
              fill="none" stroke="var(--cream)" strokeWidth="1.6" strokeLinecap="round"/>
          </svg>
          <h3>Daily lesson</h3>
          <span key={settings.length || 10}>{settings.length || 10} questions</span>
        </div>
        <div className="lesson-actions">
          <div className="toggle-group" role="group" aria-label="Questions"
            style={{'--slot': ((settings.length || 10) - 10) / 5}}>
            {[10,15,20].map(n => <button key={n} aria-label={n+' questions'} aria-pressed={(settings.length || 10) === n}
              onClick={() => { if ((settings.length || 10) !== n) { tick(settings); save({...settings,length:n}); } }}>{n}</button>)}
          </div>
          <button className="primary lesson-launch" onClick={() => start('Lesson')}
            title="New birds, familiar faces and birdsong when available.">
            Start lesson <ArrowRight aria-hidden="true"/>
          </button>
        </div>
      </section>
    </div>
    <section className="tools glass">
      <FieldGoals {...{records,earRecords,settings,start}}/>
      {(due.length>0 || soundDue.length>0) && <div className="row">
        {due.length>0 && <button onClick={()=>start('Due')}><Clock3/>Review {due.length} by sight</button>}
        {soundDue.length>0 && <button onClick={()=>start('EarDue')}><AudioLines/>Review {soundDue.length} by ear</button>}
      </div>}
      <Fold title="More practice">
        <div className="row">
          <button onClick={()=>start('Challenge')}><Sparkles/>ID challenge · 9 birds</button>
          <button onClick={()=>start('Lookalikes')}><Columns2/>Lookalikes</button>
          {drills.length>0 && <button onClick={()=>start('Personal')}>My lookalikes · {drills.length}</button>}
          {studied.some(b=>records[b.id].incorrect) && <button onClick={()=>start('Mistakes')}>My mistakes</button>}
        </div>
      {[['Worth another look',weak],['Recent discoveries',unlocked.sort((a,b) => (records[b.id].discovery||0)-(records[a.id].discovery||0))]].map(([name,list]) =>
        list.length > 0 && <section key={name}><h3>{name}</h3><div className="row">
          {list.slice(0,6).map(b => <button key={b.id} onClick={() => inspect(b)}>{b.name}</button>)}</div></section>)}
      </Fold>
      <div className="tiles">{tiles.map(tile => {
        const [key,Icon,label,note] = tile;
        return (
        <button key={key} onClick={() => go(key)}><Icon/><span>{label}<small>{note}</small></span><ChevronRight/></button>); })}</div>
      <small>Photography courtesy of <a href="https://dl.allaboutbirds.org/nabirds" target="_blank" rel="noreferrer">NABirds</a> and iNaturalist contributors</small>
    </section>
  </div>;
}

function Header({ title, children }) {
  return <header className="section-head"><h2>{title}</h2>{children}</header>;
}

function BirdingTrail({ records, start, settings }) {
  const current = currentStep(records);
  const [selection, setSelection] = useState(null);
  const [focus, showClue] = useState(null);
  const [page, setPage] = useState(0);
  const selected = Math.min(selection ?? current, trailSteps.length - 1);
  const step = trailSteps[selected];
  const group = trailBirds(step, birds, records);
  const best = bestScore(step, records);
  const featured = group.find(b=>b.id===focus);
  const offset = page * 4;
  const locked = selected > current;
  const prerequisite = trailSteps[selected-1];
  const swipe = useRef(null);
  const preview = useRef(null);
  function choose(index) {
    if (index===selected) return;
    tick(settings);
    setSelection(index);
    setPage(0);
    showClue(null);
  }
  function visit(unit) {
    if (!habitats[unit]) return;
    choose(Math.floor(current/3)===unit ? current : unit*3);
  }
  function endSwipe(event) {
    const from = swipe.current;
    swipe.current = null;
    if (!from || event.touches.length) return;
    const to = event.changedTouches[0];
    const dx = to.clientX - from.clientX;
    if (Math.abs(dx)>Math.max(46,Math.abs(to.clientY-from.clientY)*1.5)) visit(step.unit+(dx<0 ? 1 : -1));
  }
  function turn(delta) {
    tick(settings);
    setPage(n=>n+delta);
    showClue(null);
  }
  return <section className="bird-trail">
    <nav className="trail-route" aria-label="Habitats">
      <div className="trail-counter"><strong>North America</strong>
        <span>{current===trailSteps.length ? 'Trail complete' : current+' / '+trailSteps.length+' lessons'}</span>
      </div>
      <div className="trail-meter" role="progressbar" aria-label="Lessons passed" aria-valuenow={current} aria-valuemin={0} aria-valuemax={trailSteps.length}>
        <span style={{width:100*current/trailSteps.length+'%'}}/>
      </div>
      <div className="trail-stops">
        {habitats.map((unit,i)=>{
          const Icon = [Sunrise, TreePine, Waves, Leaf, Mountain, MoonStar][i] || Bird;
          const passed = Math.min(3,Math.max(0,current-i*3));
          const future = i*3>current;
          const State = future ? Lock : passed===3 ? Check : Play;
          const label = 'Unit '+(i+1)+' · '+unit.name+' · '+(future?'Preview only':passed+' of 3 lessons passed');
          return <button key={unit.id} className="trail-stop" aria-pressed={i===step.unit}
            aria-label={label} title={label} onClick={()=>visit(i)}>
            <span className="trail-marker" style={{'--segment':passed*120+'deg'}}><Icon/></span>
            <span className="trail-location"><small>Unit {i+1}</small>{unit.name}</span>
            <State aria-hidden="true"/>
          </button>;
        })}
      </div>
    </nav>
    <section className="trail-preview" ref={preview}>
      <div className="trail-scene"
        onTouchStart={e=>{swipe.current=e.touches.length===1?e.touches[0]:null;}}
        onTouchEnd={endSwipe} onTouchCancel={()=>{swipe.current=null;}}>
        <img key={step.habitat.id} draggable={false} alt="" src={'/perch/trail/'+step.habitat.id+'.webp'}/>
        <div aria-live="polite"><small>Unit {step.unit+1} &nbsp; / &nbsp; {habitats.length}</small>
          <h2>{step.habitat.name}</h2>
        </div>
      </div>
      <div className="trail-chain" role="group" aria-label="Lessons">
        {trailSteps.slice(step.unit*3,step.unit*3+3).map(s=>{
          const future=s.index>current, perfect=bestScore(s,records)===s.count;
          const Glyph = future ? Lock : perfect ? Star : s.index<current ? Check : s.stage===2 ? Flag : Play;
          const label=s.title+' · '+(future?'Preview only':perfect?'Perfect':s.index<current?'Passed':'Up next');
          return <button key={s.key} aria-label={label} title={label}
            data-locked={future} aria-current={s.index===current?'step':undefined} aria-pressed={s.index===selected}
            onClick={()=>choose(s.index)}><Glyph fill={perfect&&!future?'currentColor':'none'}/>{s.title}</button>;
        })}
      </div>
      <div className="trail-study">
        <div className="trail-meet">
          <h3>{step.stage===2?'Field check':'Meet the birds'}</h3>
          {group.length>4 ? <div className="trail-pages">
            <button aria-label="Previous birds" disabled={!page} onClick={()=>turn(-1)}><ChevronLeft/></button>
            <span aria-live="polite">{offset+1}–{Math.min(offset+4,group.length)} of {group.length}</span>
            <button aria-label="More birds" disabled={offset+4>=group.length} onClick={()=>turn(1)}><ChevronRight/></button>
          </div> : <small>Select for clues</small>}
        </div>
        <div key={step.key+'-'+page} className="trail-birds" role="group" aria-label="Birds to study">
          {group.slice(offset,offset+4).map((b,i)=><button key={b.id} aria-pressed={focus===b.id}
            style={{'--i':i}} aria-label={b.name+' · Show field clue'}
            onClick={()=>{tick(settings);showClue(focus===b.id ? null : b.id);}}>
            <span className="trail-photo"><BirdImage preview file={b.photos[0]?.file}/></span>{b.name}
          </button>)}
        </div>
        <div className="trail-clue" aria-live="polite"><Feather/>
          <span key={featured?.id || step.key}>{featured?<><strong>{featured.name}</strong> · {featured.field_cue}</>:step.habitat.tip}</span>
        </div>
        {step.stage===2 && step.unit>0 && <small>Includes two birds from earlier units.</small>}
        <div className="row">
          {locked ? <>
            <span>Pass “{prerequisite.title}” in {prerequisite.habitat.name} to unlock.</span>
            <button onClick={()=>{choose(current);preview.current.closest('main').scrollTo({top:0,behavior:matchMedia('(prefers-reduced-motion: reduce)').matches?'instant':'smooth'});}}>Back to next lesson</button>
          </> : <>
            <strong>Pass with {step.goal} of {step.count}{best>0 && <small>Best {best}/{step.count}</small>}</strong>
            {group.length===step.count ? <button className="primary" onClick={()=>start('Trail:'+selected)}>
              <Play fill="currentColor"/>{selected < current ? 'Replay lesson' : 'Start lesson'}
            </button> : <span>Some birds in this lesson are unavailable.</span>}
          </>}
        </div>
      </div>
    </section>
  </section>;
}

function TrailRound({ index, settings, ...props }) {
  const [attempt, retry] = useState(0);
  return <TrailAttempt key={attempt} {...props} settings={settings} index={index} again={()=>retry(n=>n+1)}/>;
}

function TrailAttempt({ index, settings, ...props }) {
  const [run] = useState(()=>trailLesson(index, birds, props.records, settings.imageCount));
  if (!run) return <button onClick={()=>props.go('Birding Trail')}>Return to the trail</button>;
  return <div className="practice"><PracticeRound {...props} mode="Lesson" course={run}
    pool={run.pool} settings={{...settings,length:run.step.count}}/></div>;
}

function Practice({ mode, settings, atlas, ...props }) {
  if (mode.startsWith('Trail:')) return <TrailRound {...props} atlas={atlas} settings={settings} index={Number(mode.slice(6))}/>;
  if (mode==='Expedition') {
    const group = expeditions[new Date().getMonth()][1];
    return <div className="practice"><PracticeRound {...props} settings={{...settings,region:'',habitat:'',selectedGroups:[]}}
      expedition={expeditions[new Date().getMonth()][0]} pool={birds.filter(b=>b.groupId===group)} atlas={atlas} mode="Sight"/></div>;
  }
  if (mode==='QuestEar' || mode==='QuestGroups') {
    settings = {...settings,selectedGroups:[],region:'',habitat:''};
    mode = mode==='QuestEar' ? 'Ear' : 'Sight';
  }
  if (mode==='Challenge') return <ChallengeRound {...props} settings={settings}/>;
  const seasonal = mode === 'SeasonSight' || mode === 'SeasonEar';
  const regional = seasonal || ['Sight','Ear','Practice','Lesson'].includes(mode);
  const needsAtlas = mode === 'Lesson' || mode === 'Ear' || mode === 'EarDue' || (regional && (settings.region || settings.habitat));
  const available = regional ? studyList(birds, atlas, settings, mode === 'Ear' || mode === 'SeasonEar') : mode === 'EarDue' ? birds.filter(b => atlas?.recordings[b.id]) : birds;
  const pool = seasonal ? seasonalAdditions(available,atlas,settings) : available;
  const options = (regional && settings.region) || ['Sight','Ear','Lookalikes','Personal','Mistakes','Due','EarDue'].includes(mode) ? {...settings,selectedGroups:[]} : settings;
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
    <optgroup label="Continents"><option>North America</option><option>Europe</option><option>South America</option><option>Africa</option><option>Asia</option><option>Oceania</option></optgroup>
    {['Countries','US states & DC'].map((name,i) => <optgroup key={name} label={name}>
      {regions.filter(r => r.id.startsWith('US-') === Boolean(i)).map(r =>
        <option value={r.id} key={r.id}>{r.name}</option>)}
    </optgroup>)}
  </select>;
}

function Recording({ bird, atlas, answered=false, onSkip, autoPlay=false, blind, initialTrack, level=0, onTrack, fixed=false, compact=false }) {
  const list = [atlas?.recordings?.[bird.id], ...(atlas?.alternates?.[bird.id] || [])];
  const [index,setIndex] = useState(() => Math.max(0,list.findIndex(t => (t?.file || bird.id) === initialTrack)));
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
    {!blind && !fixed && list.length>1 && <select aria-label="Recording" value={index} onChange={e=>{setUrl(null);setIndex(+e.target.value);onTrack?.(+e.target.value);}}>
      {list.map((t,i)=><option key={i} value={i}>{t.kind || 'Recording'} · {i+1} of {list.length}</option>)}
    </select>}
    {!blind && (track.region || track.kind && track.kind!=='Recording') &&
      <small>{[track.kind,track.region].filter(Boolean).join(' · ')}</small>}
    {url === false ? <div role="alert">Recording unavailable.
      <button onClick={() => { signed.delete(file);retry(n => n+1); }}>Retry recording</button>
      {onSkip && <button onClick={onSkip}>Skip recording</button>}</div>
      : url ? <RecordingPlayer photo={answered && !blind && bird.photos[0] ? <BirdImage file={bird.photos[0].file} preview/> : null} autoPlay={autoPlay} compact={compact || blind} level={level} focus={track.focus} key={url} url={url} onError={() => setUrl(false)}/> : 'Loading birdsong…'}
    {!blind && <small><a href={track.source} target="_blank" rel="noreferrer">{track.artist}</a> · <a href={track.terms} target="_blank" rel="noreferrer">{track.license}</a></small>}
  </div>;
}

function reviewLabel(record,count) {
  if (isDue(record,count)) return 'Ready for review';
  if (!record?.reviewAt) return '';
  const date = new Date(record.reviewAt).toLocaleString(undefined,{month:'short',day:'numeric',hour:'numeric',minute:'2-digit'});
  return 'Next review · ' + date;
}

function Species({bird,atlas,close,initialFile,settings,save,records,earRecords}) {
  const verdict = useVerdict(settings);
  const favorites = settings.favorites || [];
  const favorite = favorites.includes(bird.id);
  const taxon = atlas?.taxonomy?.[bird.id];
  const places = useMemo(()=>atlas ? coverage(atlas,bird.id) : [],[atlas,bird.id]);
  const covered = Object.entries(atlas?.continents ?? {}).filter(([,ids])=>places.some(r=>ids.includes(r.country)));
  const center = covered.length===1 ? covered[0][0] : covered.some(([name])=>name==='South America') ? 'Americas' : 'Atlantic';
  const level = rank(records[bird.id]);
  const ref = useRef(null);
  const {index, move, gestures} = usePhotos(bird.photos.length, Math.max(0,bird.photos.findIndex(p => p.file === initialFile)));
  useEffect(() => {
    const dialog=ref.current;
    dialog.showModal();
    const keys = e => cyclePhoto(e, bird.photos.length, move);
    dialog.ownerDocument.addEventListener('keydown', keys);
    return () => {
      dialog.ownerDocument.removeEventListener('keydown', keys);
      dialog.close();
    };
  },[bird.photos.length, move]);
  const photo=bird.photos[index];
  const marks = useMarks(settings);
  const {controls, actualMark:mark} = marks.forPhotos(photo);
  const [attempt,setAttempt] = useState(null);
  const finding = attempt === 'finding';
  useEffect(() => {
    if (finding) ref.current?.querySelector('.bird-image-container')?.scrollIntoView({block:'nearest'});
  },[finding]);
  useEffect(()=>setAttempt(null),[photo.file,mark?.feature]);
  return <dialog className="species" ref={ref} onCancel={close} aria-label={bird.name}>
    <div className="section-head"><h2>{bird.name}</h2><button onClick={close} aria-label="Close species"><X/></button></div>
    <div className="row">
      <button className="favorite" aria-pressed={favorite} aria-label="Favorite" onClick={()=>{
        tick(settings);
        save({...settings,favorites:favorite ? favorites.filter(id=>id!==bird.id) : [...favorites,bird.id]});
      }}><span aria-hidden="true">{favorite ? '★' : '☆'}</span>{favorite ? 'Saved' : 'Favorite'}</button>
      <MasteryMeter level={level}/>
      {[records,earRecords].map((history,i) => {
        const record = history[bird.id];
        const estimate = recall(record);
        return record && <small key={i}>{i ? 'By ear' : 'By sight'} · {reviewLabel(record,clock(history))}
          {estimate != null && ' · Estimated recall ' + Math.round(estimate*100) + '%'}</small>;
      })}
      {taxon && <i>{taxon.related ? 'Related taxa · ' : ''}{taxon.name} · {taxon.family}</i>}
    </div>
    <div className="bird-image-container" {...gestures}>
      <BirdImage key={photo.file} file={photo.file} mark={finding ? null : mark} challenge={finding ? mark : null} onGuess={hit=>{verdict(hit);setAttempt(hit);}}/>
      {import.meta.env.DEV && <PhotoFlag file={photo.file}/>}
      <span className="photographer-credit"><a href={photo.source} target="_blank" rel="noreferrer">{photo.photographer}</a></span>
      <PhotoControls count={bird.photos.length} index={index} move={move}/>
    </div>
    {!finding && controls}
    {mark && <div className="row">
      <button onClick={()=>{tick(settings);setAttempt(finding ? null : 'finding');}}>{finding ? 'Reveal location' : 'Find the mark'}</button>
      <p className="mark-note" aria-live="polite">{finding ? 'Find the mark · ' + mark.feature :
        <>{attempt === true ? 'You found it! ' : attempt === false ? 'Look inside the circle. ' : ''}{mark.feature} · {mark.note}</>}</p>
    </div>}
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

function ListeningReview({bird,alternative,atlas,track,correct}) {
  const [side,setSide]=useState(0);
  const players=useRef(null);
  function switchTo(i) {
    const replay = players.current.children[i]?.querySelector('[aria-label="Replay from start"]');
    players.current.querySelectorAll('audio').forEach(player=>player.pause());
    setSide(i);
    replay?.click();
  }
  const pair=alternative ? [bird,alternative] : [bird];
  const [clips,choose]=useState(()=>pair.map((b,i)=>i?0:Math.max(0,[atlas.recordings[b.id],...(atlas.alternates[b.id]||[])].findIndex(t=>(t.file||b.id)===track))));
  const cues=pair.map((b,i)=>[atlas.recordings[b.id],...(atlas.alternates[b.id]||[])][clips[i]]?.focus);
  return <section className="listening-review">
    <p aria-live="polite">{alternative ? contrast(...cues) : "Listen again for the rhythm and spacing."}</p>
    {alternative && <div className="compare-switch" role="group" aria-label="Compare recordings">
      {pair.map((b,i)=><button key={b.id} aria-pressed={side===i} onClick={()=>switchTo(i)}>
        <span>{i ? (correct ? 'B · Similar' : 'B · Your choice') : 'A · Correct'}</span>{b.name}
      </button>)}
    </div>}
    <div ref={players} className={alternative?'song-pair':''}>{pair.map((b,i)=><section key={b.id}
      data-current={side===i} onPlayCapture={()=>setSide(i)}>
      {alternative && <strong>{i ? (correct ? 'B · Similar · ' : 'B · Your choice · ') : 'A · Correct · '}{b.name}</strong>}
      <Recording compact answered bird={b} atlas={atlas} initialTrack={i?undefined:track}
        onTrack={idx=>choose(old=>old.map((n,j)=>j===i?idx:n))}/>
    </section>)}</div>
  </section>;
}

function EarCheck({cues,settings}) {
  const [choice,pick]=useState(null);
  const verdict = useVerdict(settings);
  const drill=listeningDrill(...cues);
  if(!drill) return <p>{contrast(...cues)}</p>;
  return <div className="clue" aria-live="polite">
    {choice ? <>
      <strong>{choice==='reveal'?'Answer':choice===drill.answer?'Correct':'Listen again'} · {drill.answer}</strong>
      <p>{contrast(...cues)}</p>
      <button onClick={()=>pick(null)}>Try again</button>
    </> : <>
      <strong>{drill.prompt}</strong>
      <small>Loop both highlights. Follow the brightest band for pitch and the pauses for rhythm.</small>
      <div className="toggle-group">
        {['A','B'].map(letter=><button className="toggle-btn" key={letter} onClick={()=>{
          pick(letter); verdict(letter===drill.answer);
        }}>{letter}</button>)}
        <button onClick={()=>pick('reveal')}>Show comparison</button>
      </div>
    </>}
  </div>;
}

function BirdsongStudio({pool,atlas,settings,earRecords}) {
  const suggest = bird => songComparison(bird,pool,atlas,earRecords) ?? pool.find(b=>b.id!==bird.id);
  const [ids,setIds] = useState(()=>[pool[0].id,suggest(pool[0]).id]);
  const [tracks,setTracks] = useState([0,0]);
  const [takes,setTakes] = useState(false);
  const sorted = [...pool].sort((a,b)=>a.name.localeCompare(b.name));
  const pair = (takes ? [ids[0],ids[0]] : ids).map(id=>pool.find(b=>b.id===id));
  const cues = pair.map((b,i)=>[atlas.recordings[b.id],...(atlas.alternates[b.id]||[])][tracks[i]]?.focus);
  return <section className="glass song-studio">
    <h2>Birdsong Studio</h2>
    {!!atlas.alternates?.[ids[0]]?.length && <button aria-pressed={takes} onClick={()=>{
      tick(settings);setTakes(!takes);setTracks(takes?[0,0]:[0,1]);
    }}>{takes?'Compare two species':'Compare two recordings of A'}</button>}
    <EarCheck key={JSON.stringify([ids,tracks,takes])} cues={cues} settings={settings}/>
    <div className="song-pair">{pair.map((bird,i)=><section key={i}>
      {takes ? <strong>{i?'B':'A'} · {bird.name}</strong> : <label>{i?'B':'A'} <select aria-label={'Bird '+(i?'B':'A')} value={bird.id} onChange={e=>{
        tick(settings);
        const next=pool.find(b=>b.id===e.target.value);
        setTracks(i ? [tracks[0],0] : [0,0]);
        setIds(i ? [ids[0],next.id] : [next.id,suggest(next).id]);
      }}>{sorted.map(b=><option key={b.id} value={b.id} disabled={b.id===ids[1-i]}>{b.name}{atlas.alternates?.[b.id]?.length ? " · 2 clips" : ""}</option>)}</select></label>}
      <Recording key={ids[0]+bird.id+String(takes)} fixed={takes} initialTrack={takes && i ? atlas.alternates[bird.id][0].file : undefined} bird={bird} atlas={atlas} onTrack={idx=>setTracks(old=>old.map((n,j)=>j===i?idx:n))}/>
    </section>)}</div>
    <small>Changing A suggests a comparison based on past mix-ups and recording similarity. Background sounds can affect the match.</small>
  </section>;
}

function Directory({explore,settings,save,records:sightRecords,earRecords,atlas,start,inspect}) {
  const [search,setSearch]=useState('');
  const [filters,setFilters] = useState({});
  const [location,setLocation] = useState('');
  const [ear,setEar]=useState(false);
  const [studio,setStudio]=useState(false);
  const [page,setPage]=useState(0);
  const change = next => { setPage(0);save(next); };
  const choose = useCallback(region => {
    setPage(0);
    setLocation('');
    save({...settings,region,habitat:''});
  },[settings,save]);
  if(explore && !atlas) return atlas === null ? <p>Loading regions…</p> : null;
  const photoList=explore ? studyList(birds,atlas,settings) : birds;
  const recordings=explore ? studyList(birds,atlas,settings,true) : [];
  const records = explore && ear ? earRecords : sightRecords;
  const pool = explore && ear ? recordings : photoList;
  const additions = explore ? seasonalAdditions(pool,atlas,settings) : [];
  const picks = explore && settings.region ? recommendations(pool,additions,records) : [];
  const mastered = pool.filter(b => rank(records[b.id]) === 3).length;
  const target = [5,25,50,pool.length].find(n=>n>mastered && n<=pool.length);
  const studied = pool.filter(b => records[b.id]).length;
  const {continent,country,family,habitat,collection,group} = filters;
  const areas = atlas && atlas.regions.filter(r=>country ? r.country===country : atlas.continents[continent]?.includes(r.country));
  const allowed = (country || continent) && areas ? new Set(areas.flatMap(r=>Object.values(r.periods).flat())) : null;
  const results=explore ? (ear ? recordings : photoList) : birds.filter(b => {
    const taxon = atlas?.taxonomy?.[b.id];
    const record = records[b.id];
    return (!group || b.group===group) && (!allowed || allowed.has(b.id)) && (!family || taxon?.family===family) &&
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
    {explore ? <><div className="atlas">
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
          {(['South America','Africa','Oceania'].includes(areaNameForSelection) ? ['Current season','Mar–May','Jun–Aug','Sep–Nov','Dec–Feb'] : ['Current season','Spring · Mar–May','Summer · Jun–Aug','Fall · Sep–Nov','Winter · Dec–Feb']).map((label,i)=><option key={label} value={i*3}>{label}</option>)}
        </select>
        <select aria-label="Habitat" value={settings.habitat || ''} onChange={e=>change({...settings,habitat:e.target.value})}>
          <option value="">All habitats</option>
          {[...new Set(Object.values(atlas.habitats).flat())].sort().map(h=><option key={h}>{h}</option>)}
        </select>
        <div className="row"><button className="primary" disabled={photoList.length<2} onClick={()=>start('Sight')}>By sight · {photoList.length}</button>
          <button disabled={recordings.length<2} onClick={()=>start('Ear')}><AudioLines/>By ear · {recordings.length}</button>
        </div>
        <button aria-expanded={studio} disabled={recordings.length<2} onClick={event=>{
          tick(settings);setStudio(!studio);
          const doc=event.currentTarget.ownerDocument;
          if(!studio)requestAnimationFrame(()=>doc?.querySelector('.song-studio')?.scrollIntoView({block:'nearest'}));
        }}><AudioLines/>{studio?'Close studio':'Birdsong Studio'}</button>
        <button onClick={()=>{setLocation('');change({...settings,region:'',period:0,habitat:''});}}>Reset filters</button>
        <div className="regional-progress">
          <strong>{pool.length ? Math.round(100*mastered/pool.length) : 0}% mastered</strong>
          {!!pool.length && <small>{target ? (target-mastered)+' more to '+({5:'Bronze',25:'Silver',50:'Gold'}[target] || 'master this region') : 'Region mastered'}</small>}
          <div className="row">
            <span aria-hidden="true" className="atlas-medal" style={{'--fill':100*mastered/(pool.length || 1)+'%'}}><Earth size={20}/></span>
            <div style={{flex:1}}><small>{mastered>=50?'Gold':mastered>=25?'Silver':mastered>=5?'Bronze':'Regional mastery'}</small>
              <progress value={mastered} max={pool.length || 1} aria-label="Regional mastery"/>
            </div>
          </div>
          <small>{mastered} mastered · {studied-mastered} developing · {pool.length-studied} unseen</small>
          {!!picks.length && <small>New for you · {picks.map(b=>b.name).join(' · ')}</small>}
          {!!additions.length && <>
            <strong>{additions.length} new to the list since the previous season</strong>
            {additions.length > 1 && <button onClick={()=>start(ear ? 'SeasonEar' : 'SeasonSight')}>
              Practice additions by {ear ? 'ear' : 'sight'}</button>}
          </>}
        </div>
      </section>
    </div>
    {studio && recordings.length>=2 && <BirdsongStudio key={recordings.map(b=>b.id).join(',')} pool={recordings} settings={settings} atlas={atlas} earRecords={earRecords}/>}
    </> : <div className="section-head guide-heading"><h2>Field Guide</h2>
      <input type="search" placeholder="Search birds, scientific names or groups" aria-label="Search birds, scientific names or groups" value={search} onChange={e=>{setSearch(e.target.value);setPage(0);}}/></div>}
    {!explore && atlas && <div className="row guide-filters">
      {filter('collection','All birds',['Favorites','Recent discoveries',...ranks])}
      {filter('group','All groups',groups.map(g=>g.name).sort())}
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

function ChallengeRound(props) {
  const [{run,cards},setRound] = useState(()=>({run:0,cards:challenge(birds)}));
  return <div className="practice">{cards.length===9 ?
    <PracticeRound {...props} key={run} round={cards} mode="Challenge" again={()=>setRound({run:run+1,cards:challenge(birds)})}/> :
    <p>Challenge photos unavailable.</p>}</div>;
}

function Outline({points}) {
  const xs = points.filter((_,i)=>i%2===0), ys = points.filter((_,i)=>i%2);
  const x = Math.min(...xs), y = Math.min(...ys);
  const box = [x,y,Math.max(...xs)-x,Math.max(...ys)-y].join(' ');
  return <svg className="challenge-outline" role="img" aria-label="Bird silhouette" viewBox={box}>
    <polygon points={points.join(' ')}/>
  </svg>;
}

function CoachCheck({card, alternative, reference, evidence, settings}) {
  const verdict = useVerdict(settings);
  // Local only. Keep the same photo through zoom and gallery changes.
  const [trial] = useState(() => {
    const used = new Set([...card.photos.map(p => p.file), reference.file, evidence.file]);
    const choices = Math.random() < .5 ? [card.bird, alternative] : [alternative, card.bird];
    const candidates = choices.flatMap(bird => bird.photos
      .filter(p => !p.detail_only && !used.has(p.file)).map(photo => ({bird,photo,choices})));
    return candidates[Math.floor(Math.random()*candidates.length)];
  });
  const [pick,setPick] = useState(null);
  if (!trial) return null;
  const {bird,photo,choices} = trial;
  return <section className="clue coach-check">
    <strong>Try a different photo · Unscored</strong>
    <div className="bird-image-container">
      <BirdImage file={photo.file} mark={pick && photo.guideMarks?.[0]}/>
      <span className="photographer-credit">{photo.photographer}</span>
    </div>
    <div className="row">{choices.map(b => <button key={b.id} disabled={!!pick}
      onClick={()=>{setPick(b.id);verdict(b.id===bird.id);}}>
      {pick && (b.id===bird.id ? '✓ ' : b.id===pick ? '✕ ' : '')}{b.name}
    </button>)}</div>
    <div role="status">{pick && <><strong>{pick===bird.id ? 'Correct' : 'Look again'} · {bird.name}</strong>
      {photo.guideMarks?.[0]?.note || bird.field_cue}</>}</div>
  </section>;
}

function drawStreak(ctx, w, h, age, level, still) {
  const beat = age * (5.5 + level);
  const pop = Math.sin(Math.min(1, age / .52) * Math.PI);
  const height = 32 + level*4 + 2*Math.sin(beat*2) + pop*(4+level);
  const width = 27 + level*3 - Math.sin(beat*2);
  const lean = .11*Math.sin(beat);
  const x = w/2, y = h/2+19;
  const p = (a,b) => [x+width*a,y-height*b];
  const color = ctx.createLinearGradient(...p(0,1), ...p(0,0));
  color.addColorStop(0,'#ffd643');
  color.addColorStop(.5,'#ff730f');
  color.addColorStop(1,'#d92608');
  ctx.fillStyle = color;
  ctx.beginPath();
  ctx.moveTo(...p(0,0));
  ctx.bezierCurveTo(...p(-.29,0),...p(-.5,.17),...p(-.5,.4));
  ctx.bezierCurveTo(...p(-.5,.7),...p(lean-.15,.67),...p(lean-.13,.96));
  ctx.bezierCurveTo(...p(lean-.12,1.1),...p(.24,.85),...p(.18,.59));
  ctx.bezierCurveTo(...p(.27,.65),...p(.25,.73+lean*.4),...p(.32,.69+lean*.4));
  ctx.bezierCurveTo(...p(.62,.54),...p(.56,0),...p(0,0));
  ctx.fill();
  if(still) return;
  ctx.fillStyle='#ff9414';
  for(let i=0;i<=level;i++){
    const u=(age*1.4+i*.37)%1;
    const radius=1.8*Math.sin(u*Math.PI);
    ctx.beginPath();
    ctx.ellipse(x+(i===1?-1:1)*(11+6*u),y-27-19*u,radius,radius*1.4,0,0,2*Math.PI);
    ctx.fill();
  }
}

function drawFlameBar(ctx,w,h,age,still) {
  if(w<=40 || h<=40) return;
  ['#a12609','#f05409','#ffba24'].forEach((color,d)=>{
    const step=100-d*21;
    const fill=ctx.createLinearGradient(0,h*.55,0,h);
    fill.addColorStop(0,d===1 ? color+'6b' : color);
    fill.addColorStop(1,color);
    ctx.fillStyle=fill;
    ctx.beginPath();
    ctx.moveTo(-step,h);
    for(let i=-1;i<=Math.floor(w/step)+1;i++){
      const x=i*step+d*13, t=age*(4+d)-i*1.87+d;
      const ignition=Math.min(1,Math.max(0,(age-x/Math.max(w,1)*.48)*3));
      const height=h*(.78-d*.29)*(.82+.17*Math.sin(t))*ignition;
      const lean=.1*Math.sin(t*.76);
      const p=(a,b)=>[x+a*step,h-height*b];
      ctx.bezierCurveTo(...p(.12,.64),...p(.31+lean,.5),...p(.4+lean,.94));
      ctx.bezierCurveTo(...p(.47+lean,1.12),...p(.65,.75),...p(.62,.48));
      ctx.bezierCurveTo(...p(.72,.54),...p(.70,.79),...p(.77,.68));
      ctx.bezierCurveTo(...p(.91,.53),...p(.87,.34),...p(1,.28));
    }
    ctx.lineTo(w+step*3,h);
    ctx.closePath();
    ctx.fill();
  });
  ctx.save();
  ctx.beginPath();
  ctx.roundRect(1.5,1.5,w-3,h-3,18.5);
  ctx.strokeStyle='#ff94148c';
  ctx.stroke();
  if(!still){
    const perimeter=2*(w+h-80)+37*Math.PI;
    const head=perimeter*((age/4.2)%1);
    ctx.lineCap='round';
    for(const [length,width,color] of [[90,7,'#ff94143b'],[62,3,'#ffdc4785'],[28,2,'#fff']]){
      ctx.lineWidth=width;
      ctx.strokeStyle=color;
      ctx.setLineDash([length,perimeter-length]);
      ctx.lineDashOffset=length-head;
      ctx.stroke();
    }
  }
  ctx.restore();
}

function HonorPortrait({honors}) {
  if (!honors) return null;
  if (honors.promotion || honors.trip) return <div className="rank-medal">{honors.promotion?<Crown/>:<Earth/>}</div>;
  if (honors.pin) return <FieldPin goal={honors.pin}/>;
  if (honors.mastery) return <svg className="honor-feather" viewBox="0 0 100 100" fill="none"
    stroke="currentColor" strokeLinecap="round" strokeLinejoin="round" strokeWidth="7">
    <path pathLength="1" d="M8 92L76 24M25 75C15 38 52 4 93 7Q94 33 83 48L62 53L76 57Q57 81 25 75"/>
  </svg>;
  return <div className="honor-portrait"><BirdImage file={honors.file} preview/></div>;
}

function HonorDetails({honors}) {
  const {pin,extraPins,trip,rewards} = honors;
  return <div className="reward-lines">
    {trip && <span>{trip}</span>}
    {pin && <div className="earned-pin">{pin.title} <span>Level {pin.tier}</span></div>}
    {!!extraPins?.length && <details>
      <summary>{extraPins.length} more {extraPins.length===1?'badge':'badges'}</summary>
      {extraPins.map(b=><div key={b.id}>{b.title} · Level {b.tier}</div>)}
    </details>}
    {rewards?.map((label,i)=><span key={i}>{label}</span>)}
  </div>;
}

function FinishCount({value}) {
  const [count,set] = useState(value);
  useEffect(()=>{
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const start = performance.now()+710;
    let frame;
    function roll(t) {
      const p = Math.min(1, Math.max(0, (t-start)/550));
      set(Math.round(value*(1-(1-p)**3)));
      if (p < 1) frame=requestAnimationFrame(roll);
    }
    frame=requestAnimationFrame(roll);
    // Background tabs may suspend animation frames during the reveal.
    const settle = setTimeout(()=>{cancelAnimationFrame(frame);set(value)},1300);
    return ()=>{cancelAnimationFrame(frame);clearTimeout(settle)};
  },[value]);
  return <strong aria-label={String(value)}>{count}</strong>;
}

function LessonCelebration({score, challenge, honors, dismiss}) {
  const ref = useRef(null);
  const perfect = score?.total > 0 && score.correct === score.total;
  const title = perfect
    ? (challenge ? 'Perfect round' : 'Perfect lesson')
    : honors?.headline || (challenge ? 'Challenge complete' : 'Lesson complete');
  useEffect(() => {
    const dialog = ref.current;
    dialog.showModal();
    dialog.querySelector('.brain-continue')?.focus({preventScroll:true});
    return () => dialog.close();
  }, [dismiss]);
  return <dialog ref={ref} className={'brain-day lesson-finish'+(perfect?' perfect-finish':'')}
    aria-label={[title, honors?.summary, score && score.correct + ' of ' + score.total + ' correct'].filter(Boolean).join('. ')}
    onCancel={e=>{ e.preventDefault(); dismiss(); }}>
    <div className="brain-stack">
      <div className="lesson-medal" aria-hidden="true">
        <HonorPortrait honors={honors}/>
        <svg viewBox="0 0 188 188" width="100%" height="100%" fill="none">
          <circle cx="94" cy="94" r="90" stroke="currentColor" strokeWidth="5"
            strokeLinecap="round" pathLength="1" transform="rotate(-90 94 94)"/>
        </svg>
        {Array.from({length:12}, (_,i)=>
          <i key={i} style={{'--angle': (i*30+15)+'deg'}}>{i%3 ? '•' : perfect ? <Feather size={22}/> : '✦'}</i>)}
        <span><Check strokeWidth={4}/></span>
      </div>
      <div className="brain-title">{title}</div>
      {honors && <div className="honor-summary"><HonorDetails honors={honors}/></div>}
      {score && <div className="lesson-tally"><FinishCount value={score.correct}/> of {score.total} correct</div>}
      <button autoFocus className="brain-continue" onClick={dismiss}>Continue →</button>
    </div>
    <button className="brain-close" onClick={dismiss} aria-label="Close celebration"><X size={20}/></button>
  </dialog>;
}

function BrainStreak({report, dismiss, score, honors, challenge}) {
  const milestone = streakMilestone(report.streak);
  const ref = useRef(null);
  const exit = useRef(null);
  function proceed(e) {
    if (exit.current !== null) return;
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) return dismiss();
    e.currentTarget.classList.add('pressed');
    exit.current = setTimeout(dismiss, 110);
  }
  useEffect(()=>{
    const dialog = ref.current;
    dialog.showModal();
    dialog.querySelector('.brain-continue')?.focus({preventScroll:true});
    return ()=>{clearTimeout(exit.current); dialog.close();};
  },[]);
  return <dialog ref={ref} className={'brain-day' + (score || honors ? ' combined-reward' : '')} aria-label={report.streak+' day Brain Streak'}
    onCancel={e=>{e.preventDefault(); dismiss();}}>
    <div className="brain-stack">
      <div className="brain-mascot">
        {[7,30,100,365].filter(n=>n<=report.streak).map((n,i)=><div key={n} className="day-orbit" aria-hidden="true"
          style={{inset:(-4-i*4)+'%',animationDelay:(.46+i*.09)+'s'}}/>)}
        {milestone && <div className="milestone-rays" aria-hidden="true">
          {Array.from({length:18}, (_,i)=><i key={i} style={{'--angle':i*20+'deg'}}>{i%3 ? '•' : '✦'}</i>)}
        </div>}
        <StreakFlame count={5} celebration/>
      </div>
      <div className="brain-digits" aria-hidden="true"><span>{report.streak-1}</span><strong>{report.streak}</strong></div>
      <div className="brain-title">{milestone ? 'Day ' + report.streak + ' milestone' : 'Brain Streak'}</div>
      {(score || honors) && <div className="honor-strip">
        {honors && <div className="honor-mini" aria-hidden="true"><HonorPortrait honors={honors}/></div>}
        <div>{(honors || score) && <strong>{score?.total && score.correct===score.total ? (challenge?'Perfect round':'Perfect lesson') : honors?.headline}</strong>}
          {honors && <HonorDetails honors={honors}/>}
          {score && <div>Lesson · {score.correct} of {score.total} correct</div>}
        </div>
      </div>}
      <ol>{['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'].map((day,i)=>
        <li key={day} aria-current={i===report.weekday?'date':undefined} aria-label={day+(report.week[i]?', complete':'')}>
          {day[0]}<span>{report.week[i] && <Check size={16} strokeWidth={4}/>}</span>
        </li>)}</ol>
      <button autoFocus className="brain-continue" onClick={proceed}>Continue →</button>
    </div>
    <button className="brain-close" aria-label="Close celebration" onClick={dismiss}><X size={20}/></button>
  </dialog>;
}

function StreakFlame({count,banner=false,celebration=false}) {
  const ref=useRef(null);
  const level=Math.min(count,5);
  useEffect(()=>{
    const canvas=ref.current, ctx=canvas.getContext('2d');
    const motion=matchMedia('(prefers-reduced-motion: reduce)');
    const start=performance.now();
    let frame,last=-Infinity,w,h,visible=true;
    function draw(now){
      if(now-last>=32 || motion.matches){
        last=now;
        ctx.clearRect(0,0,w,h);
        const age=motion.matches ? 2 : Math.max(0,(now-start)/1000);
        if(banner) drawFlameBar(ctx,w,h,age,motion.matches);
        else if(celebration){
          ctx.save();
          ctx.scale(w/54,h/54);
          drawStreak(ctx,54,54,age,level-3,motion.matches);
          ctx.restore();
        } else drawStreak(ctx,w,h,age,level-3,motion.matches);
      }
      if(visible && !motion.matches) frame=requestAnimationFrame(draw);
    }
    function resize(){
      cancelAnimationFrame(frame);
      const scale=Math.min(devicePixelRatio,2);
      w=canvas.clientWidth; h=canvas.clientHeight;
      canvas.width=Math.round(w*scale); canvas.height=Math.round(h*scale);
      ctx.setTransform(scale,0,0,scale,0,0);
      last=-Infinity;
      draw(performance.now());
    }
    const visibility=new IntersectionObserver(([entry])=>{
      visible=entry.isIntersecting;
      if (visible) resize(); else cancelAnimationFrame(frame);
    });
    visibility.observe(canvas);
    const observer=new ResizeObserver(resize);
    observer.observe(canvas);
    motion.addEventListener('change',resize);
    resize();
    return ()=>{visibility.disconnect();observer.disconnect();cancelAnimationFrame(frame);motion.removeEventListener('change',resize)};
  },[banner,level,celebration]);
  return <canvas ref={ref} aria-hidden="true" className={banner?'streak-wave':'streak-fire'} data-level={level}/>;
}


function TrailFlight({step, outcome, settings, go, start}) {
  const modal = useRef(null);
  const next = trailSteps[step.index+1];
  const unit = outcome==='unit';
  const title = !next ? 'Trail complete' : unit ? 'New unit unlocked' : 'Lesson unlocked';
  const target = !next ? 'North America' : unit ? next.habitat.name : next.title;
  const exit = () => go('Birding Trail');
  const Goal = !next ? Star : unit ? Mountain : LockOpen;
  useEffect(()=>{
    const dialog = modal.current;
    dialog.showModal();
    dialog.querySelector('.brain-continue').focus({preventScroll:true});
    const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
    const timer = setTimeout(()=>{
      if (settings.haptics==='on' && !dialog.ownerDocument.hidden)
        navigator.vibrate?.(reduced?12:unit||!next?[16,75,22,80,28]:[12,60,18]);
    },reduced?0:1110);
    return ()=>{clearTimeout(timer);dialog.close();};
  },[next,unit,settings.haptics]);
  function proceed() {
    if (!next) return exit();
    const doc=modal.current.ownerDocument;
    doc.querySelector('main').scrollTo(0,0);
    start('Trail:'+next.index);
    doc.querySelector('h1').focus({preventScroll:true});
  }
  return <dialog ref={modal} className="brain-day trail-flight" aria-label={title+' · '+target}
    onCancel={e=>{e.preventDefault();exit();}}>
    <div className="flight-center">
      <strong>{title}</strong>
      <div className="flight-scene" aria-hidden="true">
        <img src={'/perch/trail/'+step.habitat.id+'.webp'} alt=""/>
        {unit && <img src={'/perch/trail/'+next.habitat.id+'.webp'} className="new-habitat" alt=""/>}
        <svg className="flight-arc" viewBox="0 0 100 100" preserveAspectRatio="none" fill="none" strokeLinecap="round">
          <path d="M14 69 Q50 -24 86 69" stroke="#ffffffab" strokeWidth="3" strokeDasharray="2 9" vectorEffect="non-scaling-stroke"/>
          <path d="M14 69 Q50 -24 86 69" stroke="var(--cream)" strokeWidth="4" vectorEffect="non-scaling-stroke"/>
        </svg>
        <span className="takeoff"><Check/></span>
        <span className="landing"><Lock/><Goal/></span>
        <Bird className="flight-bird" fill="currentColor"/>
      </div>
      <div className="flight-target">
        <h2>{target}</h2>
        {next && <p>{unit?next.title:next.habitat.name} · {next.count} birds</p>}
        <small>{step.index+1} of {trailSteps.length} lessons passed</small>
      </div>
    </div>
    <div className="brain-stack">
      <button className="brain-continue" onClick={proceed}>{next?'Start next lesson':'See completed trail'} →</button>
      {next && <button className="flight-return" onClick={exit}>View trail</button>}
    </div>
    <button className="brain-close" onClick={exit} aria-label="Return to trail"><X/></button>
  </dialog>;
}

function RecapFlock({results}) {
  const [focus,select]=useState(null);
  const row=results[focus];
  return <>
    <div className="recap-flock">
      {results.map((r,i)=><button key={i} style={{'--i':Math.min(i,6)}} onClick={()=>select(focus===i?null:i)}
        aria-pressed={focus===i} title={r.bird.name} data-outcome={!r.hit?'miss':r.unsure?'unsure':'hit'}
        aria-label={r.bird.name+(!r.hit?', incorrect':r.unsure?', unsure':', correct')}>
        {r.file && <BirdImage preview file={r.file}/>}
        <span aria-hidden="true">{!r.hit?<X/>:r.unsure?'?':<Check/>}</span>
      </button>)}
    </div>
    {row && <p aria-live="polite"><strong>{row.bird.name}</strong> · {row.clue || row.bird.field_cue}</p>}
  </>;
}

function LessonReview({course, start, records, score, results, reviewing, round, again, go, atlas, settings}) {
  const ratio = score.correct / Math.max(1,score.total);
  const [progress,setProgress] = useState(() => matchMedia('(prefers-reduced-motion: reduce)').matches ? 1 : 0);
  const haptics = settings.haptics;
  useEffect(() => {
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    let frame;
    const start = performance.now();
    function draw(now) {
      const t = Math.min(1, Math.max(0,(now-start)/880));
      setProgress(1-(1-t)**3);
      if (t<1) frame=requestAnimationFrame(draw);
      else if (document.visibilityState==='visible') tick({haptics});
    }
    frame=requestAnimationFrame(draw);
    // Also settle the score in suspended windows that don't deliver animation frames.
    const settle = setTimeout(() => {
      cancelAnimationFrame(frame);
      setProgress(1);
    }, 1000);
    return () => { clearTimeout(settle); cancelAnimationFrame(frame); };
  },[haptics]);
  const review = results.filter(r=>!r.hit || r.unsure);
  const [flight,showFlight] = useState(false);
  const step=course?.step;
  const outcome=course && trailDestination(course,score);
  const next=step && trailSteps[step.index+1];
  const habitat=step?.habitat || habitats[0];
  return <section className="lesson-review">
    <section className="recap-card">
      <div className="review-score">
        <img src={'/perch/trail/'+habitat.id+'.webp'} alt=""/>
        <div><small>{step?.habitat.name || (round?'Field skills':'BirdBrain')}</small>
          <h2>{step?.title || (round?'ID challenge':reviewing?'Review complete':'Daily lesson')}</h2>
          <strong>{score.correct} of {score.total} correct</strong>
        </div>
        <div className="accuracy-dial" aria-label={'Accuracy '+percent(score.correct,score.total)} role="img">
          <svg viewBox="0 0 100 100" fill="none" stroke="currentColor" strokeWidth="6" aria-hidden="true">
            <circle cx="50" cy="50" r="46" opacity=".14"/>
            <circle cx="50" cy="50" r="46" pathLength="1" strokeLinecap="round" strokeDasharray="1"
              strokeDashoffset={1-ratio*progress} transform="rotate(-90 50 50)"/>
          </svg>
          <strong aria-hidden="true">{Math.round(ratio*progress*100)}%</strong>
        </div>
      </div>
      <div className="recap-body">
        <div className="recap-status">
          <strong>{review.length ? review.length+' to revisit' : 'All birds identified'}</strong>
          {step && <span>{outcome==='retry'?'Goal '+step.goal+'/'+step.count:
            outcome==='replay'?'Best '+bestScore(step,records)+'/'+step.count:'Passed ✓'}</span>}
        </div>
        <RecapFlock results={results}/>
        {step && <section className="trail-result">
          {outcome==='retry'?<p>Get {step.goal} of {step.count} to unlock the next lesson.</p> :
           outcome==='replay'?<p>Your previous progress is safe.</p> :
           outcome==='finish'?<strong>Trail complete</strong> :
           <><small>{outcome==='unit'?'Next habitat':'Up next'}</small>
             <strong>{outcome==='unit'?next.habitat.name:next.title}</strong></>}
          <button className="primary" onClick={()=>{
            if (outcome==='retry') return again();
            if (outcome==='replay') return go('Birding Trail');
            tick(settings);
            showFlight(true);
          }}>{outcome==='retry'?'Try again':outcome==='replay'?'Back to trail':'Continue'} <ArrowRight/></button>
        </section>}
      </div>
    </section>
    {flight && <TrailFlight {...{step,outcome,settings,go,start}}/>}
    {!!review.length && <h3>Worth revisiting</h3>}
    {review.map((r,i)=><article className="glass" key={i} style={{'--delay':Math.min(4,i)*60+'ms'}}>
      <div className="review-id">
        {r.file && <div aria-hidden="true"><BirdImage preview file={r.file}/></div>}
        <div><strong>{r.bird.name}</strong><small>{r.heard?'By ear · ':''}{r.hit?'Marked unsure':'You chose '+r.choice}</small></div>
      </div>
      <p>{r.clue}</p>
      {r.heard && <Recording compact bird={r.bird} atlas={atlas} initialTrack={r.track}/>}
    </article>)}
    <details className="glass">
      <summary>Lesson details</summary>
      {round ? <>
        {stages.map((name,i)=><p key={name}>{name} · {results.filter(r=>r.stage===i && r.hit).length} / 3</p>)}
        <small>Challenge scores are separate from your review schedule.</small>
      </> : [false,true].map(ear=>{
        const rows=results.filter(r=>!!r.heard===ear);
        return rows.length ? <p key={String(ear)}>{ear?'By ear':'By sight'} · {rows.filter(r=>r.hit).length} / {rows.length}</p> : null;
      })}
    </details>
    <div className="review-actions">
      {round && <button className="primary" onClick={again}>Another challenge</button>}
      <button className={round || course?'':'primary'} onClick={()=>go('Home')}>BirdBrain Home</button>
      {!round && <button onClick={()=>go('Progress')}>Progress</button>}
    </div>
  </section>;
}

function PracticeRound({ course, start, expedition, celebrating, round, again, settings, save, go, records:sightRecords, earRecords, record, finishSession, pool, mode, atlas }) {
  const verdict = useVerdict(settings);
  const [[card, upcoming], setQueue] = useState(() => {
    if (course) return course.cards.slice(0,2);
    if (round) return round.slice(0,2);
    const first = draw(pool, settings, sightRecords, mode, atlas, 1, undefined, earRecords);
    return [first, draw(pool, settings, sightRecords, mode, atlas, 2, first.bird.id, earRecords, !!first.audio)];
  });
  const {index, move, gestures, reset} = usePhotos(card.photos.length);
  const [answer, setAnswer] = useState(null);
  const [picked,setPicked] = useState(null);
  const [awards,setAwards] = useState([]);
  const [discovered,setDiscovered] = useState(false);
  const [previousLevel,setPreviousLevel] = useState(0);
  const marks = useMarks(settings);
  const pending = useRef(null);
  const leaving = useRef(null);
  useEffect(()=>()=>{clearTimeout(pending.current);clearTimeout(leaving.current);},[]);
  const [score, setScore] = useState({ total: 0, correct: 0, streak: 0 });
  const [hintStep,setHintStep]=useState(0);
  const [confidence,setConfidence] = useState('Good');
  const unsure = confidence==='Unsure';
  const [zoom,setZoom] = useState(false);
  const [started, setStarted] = useState(false);
  const [heard,setHeard] = useState(false);
  const [finished,setFinished] = useState(false);
  const stage = useRef(null);
  const { bird, photos, options } = card;
  const length = round?.length || settings.length || 10;
  const [results,setResults] = useState([]);
  const [coachZoom,setCoachZoom] = useState(1);
  const masked = card.stage != null && !answer;
  useEffect(()=>{
    if (finished || (mode==='Lesson' && score.total>=length) || !upcoming || navigator.connection?.saveData || /2g/.test(navigator.connection?.effectiveType || '')) return;
    const controller = new AbortController();
    const id = setTimeout(async()=>{
      if (document.hidden) return;
      try {
        if (upcoming.audio) {
          const url = await mediaUrl('clips/'+(upcoming.track || upcoming.bird.id)+'.m4a');
          if (!controller.signal.aborted) await warmClip(url,controller.signal);
        } else if (card.audio && upcoming.photos[0]) {
          const url = await mediaUrl('photos/'+upcoming.photos[0].file);
          if (!controller.signal.aborted) {
            const photo = new Image();
            photo.fetchPriority='low';
            photo.src=url;
            await photo.decode();
          }
        }
      } catch { /* The visible player can retry on demand. */ }
    },350);
    return ()=>{clearTimeout(id); controller.abort();};
  },[card,upcoming,finished,mode,score.total,length]);
  useEffect(() => {
    const doc=stage.current?.ownerDocument;
    if(!doc) return;
    function keys(e) {
      if (finished || leaving.current || picked) return;
      if (doc.querySelector('dialog[open]') || e.defaultPrevented || e.target.isContentEditable) return;
      if (!card.audio) cyclePhoto(e, photos.length, move);
      if (e.repeat || e.altKey || e.ctrlKey || e.metaKey || /INPUT|SELECT|TEXTAREA/.test(e.target.tagName)) return;
      if (card.audio && !/SUMMARY|AUDIO/.test(e.target.tagName)) {
        const root=stage.current;
        const side = e.key.toLowerCase();
        if (answer && (side==='a' || side==='b')) {
          const button=root.querySelectorAll('.compare-switch button')[side==='a'?0:1];
          if (button) { e.preventDefault(); button.click(); }
        }
        if (e.code==='Space' && (!e.target.closest('button') || e.target.closest('.bird-transport .primary,.compare-switch'))) {
          const button=root.querySelector('[data-current="true"] .bird-transport .primary') || root.querySelector('.bird-transport .primary');
          if (button) { e.preventDefault(); button.click(); }
        }
      }
      if(answer && e.key === 'Enter'  && !['BUTTON','SUMMARY','A','AUDIO'].includes(e.target.tagName)) {
        e.preventDefault(); stage.current.querySelector('.next-button')?.click();
      }
      if(!answer && /^[1-4]$/.test(e.key) && options[Number(e.key)-1]) select(options[Number(e.key)-1].id);
      if(e.code === 'Space' && !alternative && !masked && !card.audio && e.target.tagName !== 'BUTTON') {
        e.preventDefault(); setZoom(z => !z);
      }
    }
    doc.addEventListener('keydown',keys);
    return () => doc.removeEventListener('keydown',keys);
  });
  const reviewing = mode === 'Due' || mode === 'EarDue';
  if (finished) return celebrating ? null : <LessonReview course={course} start={start} records={sightRecords} {...{score,results,reviewing,round,again,go,atlas,settings}}/>;
  const original = photos[index];
  const records = card.audio ? earRecords : sightRecords;
  const counts = round ? undefined : records[bird.id];
  const correct = answer === bird.id;
  const rival = correct && !card.audio && options.filter(o=>o.id!==bird.id && counts?.mixups?.[o.id])
    .sort((a,b)=>counts.mixups[b.id]-counts.mixups[a.id])[0];
  const alternative = answer && (correct ? rival || options.find(o=>(card.pair || mode==='Personal') && o.id!==bird.id)
    : options.find(o=>o.id===answer));
  const comparison = alternative && pairs.find(p=>
    (p.first===bird.id && p.second===alternative.id) || (p.second===bird.id && p.first===alternative.id));
  const misses = counts?.mixups?.[alternative?.id] || 0;
  const guide = alternative && comparisonPhotos(bird,original,alternative,card.audio || round ? null : comparison,marks.feature,misses);
  const photo = guide?.actual || original;
  const reference = guide?.reference;
  const prompt = alternative && !card.audio && focusPrompt(bird,alternative,comparison,guide.feature,misses);
  // Keep the answered view mounted when a second angle shows the chosen mark.
  const gallery = !started ? [photo.file] : [...new Set([photo.file, upcoming.photos[0].file,
    ...photos.map(p => p.file), ...upcoming.photos.map(p => p.file)])];
  const pairStyle = mark => alternative ? {
    transform:'scale('+coachZoom+')',
    transformOrigin:((mark?.x ?? .5)*100)+'% '+((mark?.y ?? .5)*100)+'%'
  } : undefined;
  const earLevel = (counts?.memory?.level || 0) >= 4 ? 2 : (counts?.memory?.level || 0) >= 2 ? 1 : 0;
  const advice = answer && feedback(bird,answer,options,counts,card.audio,comparison);
  const distinction = alternative && !card.audio && advice.next &&
    !advice.next.includes(bird.field_cue) && !advice.next.includes(alternative.field_cue) ? advice.next : prompt;
  const {controls, actualMark, otherMark} = answer ? marks.forPhotos(photo, reference, guide) : {};
  function skipUnavailable() {
    if (!card.audio || answer || picked) return;
    const remaining = pool.filter(b=>b.id!==bird.id);
    if (mode!=='Lesson' && (remaining.filter(b=>atlas.recordings[b.id]).length<2 ||
        (reviewing && !remaining.some(b=>isDue(earRecords[b.id],clock(earRecords)))))) {
      go('Home');
      return;
    }
    const replacement = draw(mode==='Lesson' ? pool : remaining, settings, sightRecords,
      mode==='Lesson' ? 'Practice' : mode, atlas, score.total+1, bird.id, earRecords);
    setQueue([replacement,draw(pool,settings,sightRecords,mode,atlas,score.total+2,replacement.bird.id,earRecords,!!replacement.audio,replacement.trail)]);
    setHeard(false);
    setConfidence('Good');
    reset();
  }
  function select(id) {
    if (answer || pending.current || (card.audio && !heard)) return;
    const hit = id === bird.id;
    if (card.audio) stage.current.querySelectorAll('audio').forEach(el=>el.pause());
    verdict(hit,score.streak+1);
    setZoom(false); setCoachZoom(1);
    // Keep the selected option in view until feedback replaces it.
    setPicked(id);
    setPreviousLevel(rank(counts));
    setDiscovered(!round && !card.audio && hit && !counts?.correct);
    pending.current=setTimeout(()=>{
      // Keep the lock until Next, including the render after a zero-delay timer.
      setAnswer(id);
      setPicked(null);
      stage.current?.closest('main')?.scrollTo(0,0);
    },matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : hit ? 430 : 630);
    if (round || mode === 'Lesson' || reviewing) setResults(rows=>[...rows,{
      bird,stage:card.stage,hit,unsure,heard:card.audio,track:card.track,choice:options.find(o=>o.id===id)?.name,
      file:card.audio ? bird.photos[0]?.file : photo.file,
      clue:card.stage===2 ? photo.outlineHint : photo.guideMarks?.[0]?.note || bird.field_cue
    }]);
    if (!round) {
      const country = atlas?.regions?.find(r=>r.id===settings.region)?.country;
      const area = atlas?.continentalLists?.[settings.region] ? settings.region :
        Object.keys(atlas?.continents || {}).find(k=>atlas.continents[k].includes(country));
      const outcome = record(bird, hit, unsure, id, card.audio, card.audio ? card.track : photo.file, confidence==='Easy', {
        run:hit ? score.streak+1 : 0, correct:score.correct+Number(hit), choices:options.map(o=>o.id),
        length:mode==='Lesson' && score.total+1===length ? length : 0,
        step:course?.step,
        area:!course && ['Sight','Ear','SeasonSight','SeasonEar','Practice','Lesson'].includes(mode) ? area : ''
      });
      setAwards(outcome);
    }
    setScore({ total: score.total + 1, correct: score.correct + Number(hit), streak: hit ? score.streak + 1 : 0 });
  }
  function next(e) {
    if (!answer || leaving.current) return;
    const doc = e.currentTarget.ownerDocument;
    tick(settings);
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) {
      leaving.current = setTimeout(()=>advance(doc), 0);
      return;
    }
    stage.current.querySelector('.practice-content').classList.add('departing');
    leaving.current = setTimeout(()=>advance(doc), 145);
  }
  function advance(doc) {
    leaving.current = null;
    doc.querySelector('main').scrollTo(0,0);
    if((round || mode === 'Lesson') && score.total >= length) { setFinished(true); finishSession(score, !!round); return; }
    setZoom(false); setCoachZoom(1);
    setHintStep(0);
    setConfidence('Good');
    setHeard(false);
    let nextCard = upcoming;
    if (reviewing) {
      const count = clock(records);
      if (!pool.some(b => isDue(records[b.id],count))) { setFinished(true); finishSession(); return; }
      if (!isDue(records[upcoming.bird.id],count)) {
        nextCard = draw(pool, settings, sightRecords, mode, atlas, score.total+1, bird.id, earRecords);
      }
    }
    const fixed = course?.cards || round;
    if (fixed) setQueue([nextCard,fixed[score.total+1] || nextCard]);
    else setQueue([nextCard, draw(pool, settings, sightRecords, mode, atlas, score.total + 2, nextCard.bird.id, earRecords, !!nextCard.audio, nextCard.trail)]);
    pending.current = null;
    setAnswer(null);
    reset();
    marks.reset();
    doc.querySelector('h1').focus({preventScroll:true});
  }
  const reviewClock=reviewing ? clock(records) : 0;
  const session = round ? stages[card.stage]+' · '+(round.indexOf(card)+1)+' of '+length : mode === 'Lesson' ? (course?.step.title || (card.audio ? 'Listen' : 'Identify')) + ' · ' +
    Math.min(length,score.total+Number(!answer && !picked)) + ' of ' + length :
    ({Sight:expedition || 'Regional study',Ear:'Birdsong',EarDue:'Birdsong review',SeasonSight:'Seasonal additions',SeasonEar:'Seasonal birdsong',Due:'Review',Personal:'My lookalikes',Mistakes:'My mistakes'}[mode] || mode);
  return <div ref={stage}>
    <div className="session row">
      <strong>{session}</strong>
      {settings.region && ['Sight','Ear','SeasonSight','SeasonEar'].includes(mode) &&
        <small className="practice-place">{regions.find(r=>r.id===settings.region)?.name || settings.region}</small>}
      {mode === 'Practice' && <Region settings={settings} save={save}/>}
      {reviewing ? <span className="answer-count">{pool.filter(b=>isDue(records[b.id],reviewClock)).length} due</span>
        : !(round || mode==='Lesson') && <span className="answer-count" key={score.total}>{score.correct} / {score.total} correct</span>}
      {score.streak >= 2 && (!answer || score.streak===2) && <strong className="run-count" aria-label={score.streak+' correct in a row'}>
        <StreakFlame count={Math.max(3,score.streak)} celebration/>{score.streak}<span> in a row</span>
      </strong>}
    </div>
    {(round || mode==='Lesson') && <div className="lesson-track" role="progressbar" aria-label="Lesson progress"
      aria-valuemin={0} aria-valuenow={score.total} aria-valuemax={length}>
      <i style={{width:Math.min(100,100*score.total/length)+'%'}}>{score.total>0 && <span key={score.total}/>}</i>
    </div>}
    <div key={score.total - Number(!!(answer || picked))}
      onPlayingCapture={card.audio && !answer ? ()=>setHeard(true) : undefined}
      className={'practice-content' + (card.audio ? ' by-ear' : '') + (score.total && !answer && !picked ? ' incoming' : '') + (answer && discovered ? ' unlocked' : '') + (answer ? ' reviewed' : '') + (alternative ? ' paired' : '')}>
    {answer && <div className={"review-head row " + (correct ? "success" : "retry") + (score.streak>=5 ? " blazing" : "")}>
      {score.streak>=5 && <StreakFlame count={score.streak} banner/>}
      <h3 role="status" className={correct ? 'result-correct' : 'result-review'}>
        <span className={score.streak>=3 ? "verdict-seal lit" : "verdict-seal"} aria-hidden="true">
          {score.streak>=3 ? <StreakFlame count={score.streak}/> : correct ? <Check size={24} strokeWidth={3.5}/> : <X size={23} strokeWidth={3}/>}
        </span>
        <span><small>{correct ? (score.streak>=3 ? 'Correct! · '+score.streak+' in a row' : 'Correct!') : 'Not quite · Correct answer'}</small>{bird.name}</span>
      </h3>
      <button className="next-button" onClick={next}>{(round || mode==='Lesson') && score.total===length ? 'See results →' : 'Next Bird →'}</button>
    </div>}
    {answer && correct && ['Personal','Mistakes'].includes(mode) && <strong className="practice-recovery">You recognized a bird you mixed up before</strong>}
    {distinction && <div className="focus-question" aria-live="polite">
      <Eye size={19}/><strong>{distinction}</strong>
      {guide.feature && marks.shown && <button aria-pressed={coachZoom>1}
        onClick={()=>{tick(settings);setCoachZoom(coachZoom>1 ? 1 : 1.8);}}>{coachZoom>1 ? 'Full view' : 'Look closer'}</button>}
    </div>}
    {answer && !card.audio && (controls || alternative) && <Fold title="Field marks & zoom">
    {!!guide?.names.length && !guide.feature && <small className="mark-controls">Choose a feature to see it on a marked photo. Plumage may differ.</small>}
    {photo.file!==original.file && <div className="row mark-controls"><small>Another view of {bird.name} shows this mark. Plumage may differ.</small>
      <button onClick={()=>{marks.reset();setCoachZoom(1);marks.choose(original.guideMarks?.[0]?.feature);}}>Original photo</button></div>}
    {controls}
    {alternative && <div className="mark-controls row">
      <label>Zoom both photos <input type="range" min="1" max="2.75" step=".05" value={coachZoom}
        onChange={e=>setCoachZoom(Number(e.target.value))}/></label>
      <button disabled={coachZoom===1} onClick={()=>setCoachZoom(1)}>Reset</button>
    </div>}
    </Fold>}
    {masked ? <div className={'bird-image-container challenge-view stage-'+card.stage}>
      {card.stage===2 ? <Outline points={photo.silhouette}/> :
        <div className="challenge-crop"><BirdImage key={photo.file} file={photo.file} crop={card} onReady={()=>setStarted(true)}/></div>}
      {upcoming!==card && <BirdImage key={upcoming.photos[0].file} file={upcoming.photos[0].file} background/>}
    </div> : card.audio && !answer ? <section className="listening glass" key={"audio-"+bird.id}>
      <Recording bird={bird} atlas={atlas} initialTrack={card.track} level={earLevel} blind onSkip={skipUnavailable} autoPlay={settings.autoplay==='on'}/>
      <p>{['Guided · Follow the pitch and gaps.', 'Rhythm · Follow the pulses by ear.', 'Ear only · Listen for the shape of each phrase.'][earLevel]}</p>
    </section> :
      card.audio ? <ListeningReview correct={correct} bird={bird} alternative={alternative} atlas={atlas} track={card.track}/> :
      <div {...gestures} className={'bird-image-container' + (zoom ? ' zoom' : '')}
        onClick={e=>{if(!alternative && e.target.tagName==='IMG') setZoom(!zoom);}}>
        {import.meta.env.DEV && <PhotoFlag file={photo.file}/>}
        <div className="coach-layer" style={pairStyle(actualMark)}>
        {gallery.map(file =>
          <BirdImage key={file} file={file} background={file !== photo.file} mark={actualMark} onReady={() => setStarted(true)} />)}</div>
        <span className="photographer-credit">{photo.source ? <a href={photo.source} target="_blank" rel="noreferrer">{photo.photographer} · WebP</a> : photo.photographer}</span>
        {photo.file===original.file && <PhotoControls count={photos.length} index={index} move={move}/>}
        {(answer || photo.variant_label) && <span className="variant-label">{answer ? [bird.name,photo.variant_label].filter(Boolean).join(' · ') : photo.variant_label}</span>}
      </div>}
      {alternative && !card.audio && <div className="bird-image-container">
        <div className="coach-layer" style={pairStyle(otherMark)}>
          <BirdImage key={reference.file} file={reference.file} mark={otherMark}/>
        </div>
        {import.meta.env.DEV && <PhotoFlag file={reference.file}/>}
        <span className="variant-label">{[alternative.name,reference.variant_label].filter(Boolean).join(' · ')}</span>
        <span className="photographer-credit"><a href={reference.source} target="_blank" rel="noreferrer">{reference.photographer}</a></span>
      </div>}
      <div className="study-side glass" key={bird.id}>

      {!answer && <>{card.difficulty && <small className="practice-level" data-level={card.difficulty}>{card.difficulty}{masked && ' · '+stages[card.stage]}</small>}<h2>{picked ? (picked===bird.id ? 'Correct!' : 'Not quite') : card.audio ? 'Which bird do you hear?' : 'What bird is this?'}</h2>
        <div className="options-grid">{options.map((o,i) => {
          const selected = picked === o.id;
          const correctOption = picked && o.id === bird.id;
          const state = correctOption ? (selected ? 'hit' : 'reveal') : selected ? 'miss' : '';
          const Mark = correctOption ? Check : selected ? X : ChevronRight;
          return <button disabled={!!picked || (card.audio && !heard)} aria-label={o.name} aria-keyshortcuts={String(i+1)} className={'option ' + state} key={o.id} onClick={()=>select(o.id)}>
            <span>{i+1}</span>{o.name}<Mark size={22} strokeWidth={state ? 3 : 2} aria-hidden="true"/>
          </button>;
        })}</div>
        {round ? <><strong>{prompts[card.stage]}</strong><small>Challenge only · No impact on reviews</small></> : <>
        {!masked && !card.audio && <div className="sight-hint">
          {hintStep>0 && <p role="status">{sightHints(bird,options,counts?.mixups)[hintStep-1]}</p>}
          <button disabled={!!picked} onClick={()=>{
            tick(settings);
            setHintStep((hintStep+1)%3);
            if(hintStep===0) setConfidence('Unsure');
          }}>{['Hint','Show field clue','Hide hint'][hintStep]}</button>
        </div>}
        <div className="toggle-group confidence" role="group" aria-label="Confidence before answering">
          {['Unsure','Good','Easy'].map(value=><button key={value} disabled={!!picked} aria-pressed={confidence===value}
            className={'toggle-btn'+(confidence===value?' toggle-active':'')} onClick={()=>{tick(settings);setConfidence(value);}}>{value}</button>)}
        </div>
        <small>{masked ? prompts[card.stage] : <><span className="keys-hint">{card.audio ? 'Listen first · Number keys to answer' : 'Number keys to answer · Space to zoom'}</span><span className="touch-hint">{card.audio ? 'Listen, then tap your answer.' : 'Tap the photo to zoom.'}</span></>}</small></>}
      </>}
      {answer && <div className="result-section">
        {!card.audio && <div className="field-cues">
          <div className="clue"><strong>{bird.name}</strong>
            {actualMark ? actualMark.feature+' · '+actualMark.note : bird.field_cue}</div>
          {alternative && <div className="clue contrast"><strong>{correct ? 'Compare with' : 'You chose'} {alternative.name}</strong>
            {otherMark ? otherMark.feature+' · '+otherMark.note : alternative.field_cue}</div>}
        </div>}
        {card.stage===2 && <div className="clue"><strong>Read the outline</strong>{photo.outlineHint}</div>}
        {discovered && <DiscoveryBadge/>}
        <Fold title="More details & progress">
          {card.audio && <div className="reference-photos">
            {[photo,reference].filter(Boolean).map((pic,i)=><div key={pic.file} className="bird-image-container">
              <BirdImage file={pic.file}/>
              <span className="variant-label">{i ? alternative.name : bird.name}</span>
              <span className="photographer-credit"><a href={pic.source} target="_blank" rel="noreferrer">{pic.photographer}</a></span>
            </div>)}
          </div>}
          {advice.context && <p>{advice.context}</p>}
          {advice.next!==distinction && advice.next && <strong>{advice.next}</strong>}
          {advice.personal && <small>{advice.personal}</small>}
          {!round && !correct && alternative && !card.audio &&
            <CoachCheck evidence={photo} card={card} alternative={alternative} reference={reference} settings={settings}/>}
          {bird.description && <p>{bird.description}</p>}
          {bird.identification_tips && !bird.identification_tips.includes(bird.field_cue) && <p>{bird.identification_tips}</p>}
          {!round && <MasteryMeter level={rank(counts)} advanced={previousLevel > 0 && rank(counts) > previousLevel}/>}

          {awards.length>0 && <div className="field-reward">{awards.map(text=><span key={text}><Star size={16}/>{text}</span>)}</div>}
          {counts && <small>Your record · {counts.correct} correct, {counts.incorrect} incorrect</small>}
          {!round && <small>{reviewLabel(counts,clock(records))}</small>}
        </Fold>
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
      {choice('retention','Target recall (%)','Applies to new reviews by sight and ear. Higher targets mean more frequent reviews.',[85,90,95])}
      {choice('autoplay', 'Automatic playback', 'Start each listening question when its recording is ready.', ['on','off'])}
      {choice('chime', 'Answer sounds', 'Play a chirp for correct answers and a soft cue for retries.', ['on', 'off'])}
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

function Friends({profileId,badges}) {
  const [data,setData]=useState(null), [code,setCode]=useState(''), [busy,setBusy]=useState(false), [note,setNote]=useState('');
  const send=useCallback(async(action='status',value='')=>{
    if (!profileId) return;
    setBusy(true);setNote('');
    try {
      const res=await apiFetch('/api/birdbrain/circle/',{auth:true,profileId,method:'POST',body:JSON.stringify({action,value:String(value),offset:-new Date().getTimezoneOffset()})});
      if (!res?.ok) throw Error();
      setData(await res.json());
      if(action==='request'||action==='leave') setCode('');
    } catch { setNote(action==='request'?'Check the code. Invites expire after 24 hours.':'Friends unavailable. Check your profile and connection.'); }
    finally {setBusy(false)}
  },[profileId]);
  useEffect(()=>{send()},[send]);
  if(!profileId) return <p>Sign in to use Friends.</p>;
  return <fieldset className="bird-circle" disabled={busy}>
    {data && !data.enabled && <>
      <p>Friends see your profile name, featured badge, discoveries, weekly score and shared goals. Your name appears on friend requests.</p>
      <button className="primary" onClick={()=>send('join')}>Enable Friends</button></>}
    {data?.enabled && <>
      {data.incoming.map(row=><div className="friend-request" key={row.id}><b>{row.name} wants to connect</b>
        <button className="primary" onClick={()=>send('accept',row.id)}>Accept</button>
        <button onClick={()=>send('decline',row.id)}>Decline</button></div>)}
      {data.outgoing?.map(row=><div key={row.id} className="friend-request"><b>{row.name} · Pending</b>
        <button onClick={()=>send('cancel',row.id)}>Cancel</button></div>)}
      <b>This week · Resets Monday</b>
      {[data.me,...data.friends].sort((a,b)=>b.weekly-a.weekly || a.id-b.id).map((row,i)=>
        <div key={row.id} className="circle-row" data-self={row.id===data.me.id}>
          <div className="friend-score">
            <b aria-label={'Rank '+(row.position??i+1)}>{row.position??i+1}</b>
            <div><strong>{row.id===data.me.id?'You':row.name}</strong>
              <small>{[row.discoveries+' discoveries',badges.find(b=>b.id===row.featured)?.title,row.received && 'Cheered you today'].filter(Boolean).join(' · ')}</small>
            </div>
            <strong>{row.weekly}<small>correct</small></strong>
          </div>
          {row.id!==data.me.id && <details><summary>{row.streak ? row.streak+' days together · ' : ''}Shared goals</summary>
            {[['Correct this week',row.together,50],['Continents this week',row.regions,3],['Species this month',row.expedition,8]].map(([label,n,max])=>
              <label key={label} className="shared-goal">{label}<b>{Math.min(n,max)}/{max}</b>
                <progress value={Math.min(n,max)} max={max}/></label>)}
            <button className="primary" disabled={row.cheered} onClick={()=>send('cheer',row.id)}>{row.cheered?'Cheered':'Cheer'}</button>
            <button onClick={()=>window.confirm('Remove this friend?')&&send('remove',row.id)}>Remove friend</button>
          </details>}
        </div>)}
      {!data.friends.length && <small>Create an invite or enter a friend’s code to get started.</small>}
      <details className="circle-settings"><summary>Add a friend</summary>
        {data.invite ? <>
          <code>{data.invite}</code><small>Single use · Valid for 24 hours</small>
          <div className="row"><button onClick={async()=>{
            try { await navigator.clipboard.writeText(data.invite); setNote('Invite copied'); }
            catch { setNote('Select the code to copy it manually.'); }
          }}><Copy size={16}/> Copy code</button>
          <button onClick={()=>send('revoke')}>Revoke</button></div>
        </>:<button onClick={()=>send('invite')}>Create invite</button>}
        <form className="row" onSubmit={e=>{e.preventDefault();send('request',code)}}>
          <input placeholder="Friend’s invite code" aria-label="Friend’s invite code" value={code} onChange={e=>setCode(e.target.value)}/>
          <button disabled={!/^[0-9a-f]{16}$/i.test(code.replace(/[-\s]/g,''))}>Send request</button>
        </form>
      </details>
      <details className="circle-settings"><summary>Sharing and privacy</summary>
      <label>Featured badge <select value={data.me.featured} onChange={e=>send('feature',e.target.value)}>
        <option value="">None</option>{badges.filter(b=>b.tier>0).map(b=><option key={b.id} value={b.id}>{b.title}</option>)}
      </select></label>
      <button onClick={()=>window.confirm('Remove all friendships and invites?')&&send('leave')}>Leave Friends</button></details>
    </>}
    <div role="status">{busy?'Updating…':note}</div>
    <button onClick={()=>send()}>Refresh</button>
  </fieldset>;
}

const rankIcons = [Bird,Eye,Target,Earth,Leaf,Star,Feather,Crown];

function FlightPath({report}) {
  const [selected,select] = useState(Math.min(report.tier+1,titles.length-1));
  const remaining = ranksAt[selected]-report.mastered;
  return <div className="flight-path" id="flight-path" role="region" aria-label="Rank flight path">
    <div aria-live="polite" aria-atomic="true">
      <b>Flight path · Rank {selected+1}</b>
      <div className="flight-info"><strong>{titles[selected]}</strong>
        <span>{remaining>0 ? remaining+' more species to unlock' : selected===report.tier?'Current rank':'Earned'}</span>
      </div>
    </div>
    <div className="flight-route">
      {titles.map((title,i)=>{
        const Icon = rankIcons[i];
        const status = i===report.tier?', current rank':i<report.tier?', earned':'';
        return <button key={title} aria-pressed={selected===i} title={title}
          aria-label={title+', '+ranksAt[i]+' species'+status}
          data-earned={i<=report.tier} onClick={()=>select(i)}>
          {i>0 && <svg aria-hidden="true" viewBox="0 0 100 18" preserveAspectRatio="none">
            <path d="M0 16 C50 16 50 2 100 2" vectorEffect="non-scaling-stroke"/>
          </svg>}
          <span><Icon/></span>{ranksAt[i].toLocaleString()}
        </button>;
      })}
    </div>
    <small>Reach review level 5 with at least 80% accuracy by sight or ear. Each species counts once.</small>
  </div>;
}

function Progress({ records:sightRecords, earRecords, settings, go, clear, syncLabel, profileId, start }) {
  const [today,setToday]=useState(()=>new Date());
  useEffect(()=>{
    const timer=setInterval(()=>setToday(new Date()),60000);
    return ()=>clearInterval(timer);
  },[]);
  const report=missions(birds,sightRecords,earRecords,settings.goal,today);
  const trip=report.expedition;
  const Insignia=rankIcons[report.tier];
  const [panel,setPanel]=useState(null);
  function panelButton(id,label) {
    return <button className="flight-toggle" aria-expanded={panel===id}
      aria-controls={panel===id?id:undefined} onClick={()=>setPanel(panel===id?null:id)}>
      {label}<ChevronRight size={15}/>
    </button>;
  }
  const [ear,setEar] = useState(false);
  const records = ear ? earRecords : sightRecords;
  const count = clock(records);
  const [query,setQuery] = useState('');
  const [limit,setLimit] = useState(30);
  const [sort, setSort] = useState({ key: 'name', direction: 1 });
  const now = Date.now();
  const weak = weaknesses(birds,records).slice(0,3);
  const forecast = [0,0,0,0];
  const rows = birds.filter(b => records[b.id]).map(bird => {
    const r = records[bird.id];
    const days = (r.reviewAt-now)/86400000;
    if(isDue(r,count,now)) forecast[0]++;
    else if(days<=7) forecast[days<=1?1:days<=3?2:3]++;
    const strength = recall(r,now);
    const { correct, incorrect } = records[bird.id];
    const total = correct + incorrect;
    return { strength, review: reviewLabel(records[bird.id],count), name: bird.name, correct, incorrect, total, accuracy: correct / total };
  });
  rows.sort((a,b) => sort.direction * (sort.key === 'name' ? a.name.localeCompare(b.name) : a[sort.key] - b[sort.key]));
  const total = rows.reduce((sum, row) => sum + row.total, 0);
  const correct = rows.reduce((sum, row) => sum + row.correct, 0);
  const needle = query.trim().toLocaleLowerCase();
  const matches = needle ? rows.filter(row=>row.name.toLocaleLowerCase().includes(needle)) : rows;
  function column(key, label) {
    const active = key === sort.key;
    return <th aria-sort={active ? (sort.direction === 1 ? 'ascending' : 'descending') : 'none'} className={key === 'name' ? 'sortable' : 'sortable col-num'}>
      <button onClick={() => setSort({ key, direction: active ? -sort.direction : key === 'name' ? 1 : -1 })}>
        {label}{active && (sort.direction === 1 ? ' ↑' : ' ↓')}
      </button>
    </th>;
  }
  return <div className="progress-page">
    <Header title="Progress" go={go}><button className="clear-btn" disabled={!clock(sightRecords) && !clock(earRecords)}
      onClick={() => { if (window.confirm('Clear all BirdBrain progress for this profile across all devices?')) clear(); }}>Clear</button></Header>
    <small role="status">{syncLabel}</small>
    <section className="rank-strip">
      <article className="rank-card">
        <Bird className="rank-flight" aria-hidden="true" size={108} fill="currentColor" strokeWidth={1}/>
        <div className="rank-heading">
          <span aria-hidden="true"><svg viewBox="0 0 64 64">
            <circle cx="32" cy="32" r="29" pathLength="100" strokeDasharray={report.nextRank?100*report.mastered/report.nextRank+' 100':'100 100'}/>
          </svg><Insignia size={27}/></span>
          <div><b>Rank {report.tier+1}</b><strong>{report.title}</strong><small>{report.mastered} species mastered</small></div>
        </div>
        {panelButton('flight-path',report.nextRank ? (report.nextRank-report.mastered)+' more to '+titles[report.tier+1] : 'Highest rank earned')}
      </article>
      {panel==='flight-path' && <FlightPath report={report}/>}
      <article className="trip-card">
        <b>Monthly expedition</b><strong>{trip.name}</strong>
        <small>{trip.count>=5?'Complete · Medal earned':'Identify 5 species by sight or sound'}</small>
        <div className="trip-actions">
          <span role="img" aria-label={Math.min(trip.count,5)+' of 5 species'}>
            {[0,1,2,3,4].map(i=><i key={i} style={{animationDelay:i*65+'ms'}}>{i<trip.count && <Check size={14}/>}</i>)}
          </span>
          <button className="primary" onClick={()=>start('Expedition')}>{trip.count>=5?'Replay':'Practice'} <ArrowRight size={16}/></button>
        </div>
        {!!trip.awards.length && panelButton('trip-medals','Medals · '+trip.awards.length)}
      </article>
      {panel==='trip-medals' && <div className="flight-path" id="trip-medals">
        {trip.awards.map(k=><div className="row" key={k}><Star/>{expeditions[Number(k.split('-')[1])-1]?.[0]} · {k}</div>)}
      </div>}
    </section>
    <Fold title="Friends" detail="Weekly leaderboard"><Friends key={profileId} profileId={profileId} badges={report.badges}/></Fold>
    <FieldGoals records={sightRecords} earRecords={earRecords} settings={settings} badges/>
    <div className="toggle-group">{['By sight','By ear'].map((label,i) =>
      <button key={label} aria-pressed={ear===!!i} onClick={()=>{setEar(!!i);setLimit(30);setQuery("")}}>{label}</button>)}</div>
    {!ear && <small>Earlier sessions without a recorded practice type are included here.</small>}
    {weak.length > 0 && <section className="clue"><strong>{ear ? 'Listening focus' : 'Identification focus'}</strong>
      {weak.map(row => <div key={row.group}>{row.group} · {row.correct}/{row.total} · {percent(row.correct,row.total)}</div>)}
    </section>}
    <div className="summary-cards">
      {[[rows.length,ear ? 'Species Heard' : 'Species Seen'], [total,'Total Answers'], [percent(correct,total),'Accuracy']].map(([value,label]) =>
        <div className="summary-card" key={label}><span className="summary-value">{value}</span><span className="summary-label">{label}</span></div>)}
    </div>
    {!!rows.length && <section className="glass review-forecast">
      <strong>Review forecast</strong>
      <div>{['Due now','Next 24h','Days 2–3','Days 4–7'].map((label,i)=><span key={label}><b>{forecast[i]}</b>{label}</span>)}</div>
    </section>}
    {!rows.length ? <div className="progress-empty"><p>No birds studied yet.</p><button className="progress-cta" onClick={() => go(ear ? 'Explore' : 'Practice')}>Start Practicing</button></div> :
      <section className="study-history">
      <input type="search" placeholder="Find a studied bird" aria-label="Find a studied bird" value={query}
        onChange={e=>{setQuery(e.target.value);setLimit(30)}}/>
      <small role="status">{matches.length ? Math.min(limit,matches.length)+' of '+matches.length : 'No matching birds'}</small>
      <div style={{overflowX:'auto'}}><table className="progress-table">
        <thead><tr>{column('name','Species')}{column('total','Seen')}<th className="col-num" aria-label="Correct">✓</th><th className="col-num" aria-label="Incorrect">✗</th>{column('accuracy','Accuracy')}</tr></thead>
        <tbody>{matches.slice(0,limit).map(row => <tr key={row.name}><td>{row.name}{row.strength!=null && <div className="recall-meter">
            <progress max="1" value={row.strength} aria-label="Estimated recall"/> {Math.round(row.strength*100)}% recall
          </div>}{row.review && <div><small>{row.review}</small></div>}</td><td className="col-num">{row.total}</td>
          <td className="col-num col-correct">{row.correct}</td><td className="col-num col-incorrect">{row.incorrect}</td>
          <td className="col-num"><span className={row.accuracy >= .8 ? 'accuracy-good' : row.accuracy >= .5 ? 'accuracy-ok' : 'accuracy-bad'}>{percent(row.correct,row.total)}</span></td></tr>)}</tbody>
      </table></div>
      {matches.length>limit && <button onClick={()=>setLimit(n=>n+30)}>Show more · {limit} of {matches.length}</button>}
      </section>}
  </div>;
}
