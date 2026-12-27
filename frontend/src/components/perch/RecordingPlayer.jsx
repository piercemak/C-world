import { useEffect, useRef, useState } from 'react';
import { Pause, Play, Repeat, RotateCcw, Volume2, VolumeX } from 'lucide-react';

import {describeFocus} from './listening.js';

const idle = [2,5,3,7,9,6,3,5,2];
const hz = 60;
const clock = seconds => Math.floor(seconds / 60) + ':' + String(Math.floor(seconds % 60)).padStart(2,'0');

// BirdBrain recordings are short mono clips. Decode once, then keep only
// a small loudness envelope. Playback stays on the native media element.
async function envelope(blob) {
  const decoder = new OfflineAudioContext(1, 1, 44100);
  const audio = await decoder.decodeAudioData(await blob.arrayBuffer());
  const samples = audio.getChannelData(0);
  const step = audio.sampleRate / hz;
  const levels = new Float32Array(Math.ceil(samples.length / step));
  for (let i = 0; i < levels.length; i++) {
    const start = Math.floor(i * step);
    const end = Math.min(samples.length, Math.floor((i + 1) * step));
    let power = 0;
    for (let j = start; j < end; j++) power += samples[j] * samples[j];
    const db = 10 * Math.log10(Math.max(1e-10, power / (end - start)));
    levels[i] = Math.min(1, Math.max(0, (db + 58) / 52)) ** 2;
  }
  return {levels, samples, rate:audio.sampleRate};
}

export default function RecordingPlayer({ url, onError, focus, level=0 }) {
  const media = useRef(null);
  const graph = useRef(null);
  const [top,setTop] = useState(null);
  const phrase = useRef(null);
  const [loop,setLoop] = useState(null);
  const [point,setPoint] = useState(null);
  const [reveal,setReveal] = useState(false);
  const looping = !!loop;
  function repeatRange(a,b) {
    const start = Math.max(0,Math.min(a,b));
    const end = Math.min(media.current.duration,Math.max(a,b));
    if (!(end-start >= .15)) return;
    phrase.current = {start,end};
    setLoop(phrase.current);
    setPoint(null);
    media.current.currentTime = start;
    if (media.current.paused) play(false);
  }
  function clearPhrase() {
    phrase.current = null;
    setLoop(null);
    setPoint(null);
  }
  function togglePhrase() {
    if (phrase.current) { clearPhrase(); return; }
    const audio = media.current;
    const end = Math.min(audio.duration,Math.max(2,audio.currentTime));
    const start = Math.max(0,end-2);
    repeatRange(start,end);
  }
  const wave = useRef(null);
  const seek = useRef(null);
  const elapsed = useRef(null);
  const [playing, setPlaying] = useState(false);
  const [duration, setDuration] = useState(0);
  const [muted, setMuted] = useState(false);
  const [error, setError] = useState(false);

  useEffect(() => {
    const audio = media.current;
    audio.preservesPitch = true;
    const track = seek.current;
    const bars = Array.from(wave.current.children);
    const label = elapsed.current;
    const reduce = matchMedia('(prefers-reduced-motion: reduce)');
    const controller = new AbortController();
    let frame, objectURL, levels, worker;
    let lastLabel;
    function paint() {
      const length = Number.isFinite(audio.duration) ? audio.duration : 0;
      const time = audio.ended ? length : Math.min(audio.currentTime, length);
      const text = clock(time);
      if (text !== lastLabel) {
        lastLabel = text;
        label.textContent = text;
        track.setAttribute('aria-valuetext', text + ' of ' + clock(length));
      }
      track.value = length ? time / length : 0;
      track.style.setProperty('--played', (100 * Number(track.value)) + '%');
      graph.current?.parentElement.style.setProperty('--cursor',track.style.getPropertyValue('--played'));
      const live = levels && !audio.paused && !audio.ended && !audio.muted && !reduce.matches;
      const sample = Math.floor(time * hz);
      bars.forEach((bar,i) => {
        const level = live ? levels[sample - (bars.length - 1 - i)] || 0 : idle[i] / 10;
        bar.style.transform = 'scaleY(' + (0.09 + 0.91 * level) + ')';
      });
    }
    function tick() {
      const loop = phrase.current;
      if (loop && !audio.paused && audio.currentTime >= loop.end) audio.currentTime = loop.start;
      paint();
      if (!audio.paused && !audio.ended) frame = requestAnimationFrame(tick);
    }
    function sync(event) {
      if (event?.type === 'play') {
        for (const other of audio.ownerDocument.querySelectorAll('.bird-player audio')) {
          if (other !== audio) other.pause();
        }
      }
      if (event?.type === 'ended' && phrase.current) {
        audio.currentTime = phrase.current.start;
        audio.play().catch(() => { clearPhrase(); setError(true); });
      }
      cancelAnimationFrame(frame);
      setPlaying(!audio.paused && !audio.ended);
      setDuration(Number.isFinite(audio.duration) ? audio.duration : 0);
      lastLabel = null;
      tick();
    }
    const events = ['play','pause','ended','loadedmetadata','durationchange','seeked','volumechange'];
    for (const event of events) audio.addEventListener(event, sync);
    async function load() {
      try {
        const response = await fetch(url, {signal:controller.signal});
        if (!response.ok) throw Error('Recording unavailable');
        const blob = await response.blob();
        if (controller.signal.aborted) return;
        objectURL = URL.createObjectURL(blob);
        audio.src = objectURL;
        envelope(blob).then(data => {
          if (controller.signal.aborted) return;
          levels = data.levels;
          if (data.samples.length > 3000000) return;
          worker = new Worker(new URL('./spectrum.worker.js',import.meta.url),{type:'module'});
          worker.onmessage = ({data:{width,height,pixels,top}}) => {
            worker.terminate();
            const canvas = graph.current;
            if (!canvas || controller.signal.aborted) return;
            const ctx = canvas.getContext('2d');
            if (!ctx) return;
            canvas.width=width;
            canvas.height=height;
            ctx.putImageData(new ImageData(pixels,width,height),0,0);
            setTop(top);
          };
          const samples = data.samples.slice();
          worker.postMessage({samples,rate:data.rate},[samples.buffer]);
        }).catch(() => {
          // A browser may support playback but lack an AAC decoder for analysis.
        });
      } catch {
        // Cross-origin hosts can permit media playback without exposing samples.
        if (!controller.signal.aborted) audio.src = url;
      }
    }
    load();
    return () => {
      controller.abort();
      worker?.terminate();
      cancelAnimationFrame(frame);
      for (const event of events) audio.removeEventListener(event, sync);
      audio.pause();
      audio.removeAttribute('src');
      audio.load();
      if (objectURL) URL.revokeObjectURL(objectURL);
    };
  }, [url]);

  function scrub(fraction) {
    const target = duration * Math.max(0, Math.min(1,fraction));
    const loop = phrase.current;
    if (loop && (target < loop.start || target >= loop.end)) clearPhrase();
    media.current.currentTime = target;
  }
  function scrubGraph(event) {
    const rect = event.currentTarget.getBoundingClientRect();
    if (duration && rect.width) scrub((event.clientX - rect.left) / rect.width);
  }
  function play(restart) {
    const audio = media.current;
    if (!restart && !audio.paused) { audio.pause(); return; }
    setError(false);
    if (restart) clearPhrase();
    if (restart || audio.ended) {
      audio.currentTime = 0;
      // Media events are asynchronous. Clear the finished position immediately.
      seek.current.value = 0;
      seek.current.style.setProperty('--played','0%');
      elapsed.current.textContent = '0:00';
    }
    audio.play().catch(e => { if (e.name !== 'AbortError') setError(true); });
  }
  return <div className="bird-player">
    <audio ref={media} preload="metadata" onError={onError}/>
    <div aria-hidden="true" ref={wave} hidden={level>=2 && !reveal} className={'sound-levels' + (playing ? ' live' : '')}>
      {idle.map((value,i) => <i key={i} style={{transform:'scaleY(' + value/10 + ')'}}/>)}
    </div>
    <div className="bird-spectrum" hidden={!top || !duration || (level>0 && !reveal)}>
      <small>Spectrogram · 0–{top?.toFixed(1)} kHz</small>
      <div className="bird-plot">
        <canvas ref={graph} aria-hidden="true"
          onPointerDown={e=>{e.currentTarget.setPointerCapture(e.pointerId);scrubGraph(e);}}
          onPointerMove={e=>{if(e.currentTarget.hasPointerCapture(e.pointerId))scrubGraph(e);}}/>
        {point!=null && <i style={{left:(100*point/duration)+'%',width:2,background:'var(--cream)'}}/>}
        {looping && duration > 0 && phrase.current && <i style={{
          left:(100*phrase.current.start/duration)+'%',width:(100*(phrase.current.end-phrase.current.start)/duration)+'%'
        }}/>}
      </div>
      <small>Higher notes appear higher. Drag to seek.</small>
    </div>
    <div className="bird-position">
      <span ref={elapsed}>0:00</span>
      <input ref={seek} aria-label="Recording position" type="range" min="0" max="1" step="any"
        defaultValue="0" disabled={!duration} onInput={e => {
          scrub(Number(e.currentTarget.value));
          e.currentTarget.style.setProperty('--played', (100 * Number(e.currentTarget.value)) + '%');
        }}/>
      <span>{duration ? clock(duration) : '–:––'}</span>
    </div>
    <div className="bird-transport">
      <button className="primary" disabled={!duration} onClick={()=>play(false)}>
        {playing ? <Pause/> : <Play/>}{playing ? 'Pause' : duration ? 'Play' : 'Loading…'}
      </button>
      <button disabled={!duration} aria-label="Replay from start" onClick={()=>play(true)}><RotateCcw/></button>
      <button disabled={!duration} aria-label="Loop last 2 seconds" aria-pressed={looping}
        title={looping ? 'Stop looping' : 'Loop last 2 seconds'} onClick={togglePhrase}><Repeat/></button>
      <button aria-label={muted ? 'Unmute recording' : 'Mute recording'} onClick={()=>{
        media.current.muted = !muted;
        setMuted(!muted);
      }}>{muted ? <VolumeX/> : <Volume2/>}</button>
      <select aria-label="Playback speed" defaultValue="1" onChange={e=>{media.current.playbackRate = +e.target.value;}}>
        {[0.5,0.75,1,1.25,1.5,2].map(rate=><option key={rate} value={rate}>{rate}×</option>)}
      </select>
    </div>
    {level>0 && <button aria-pressed={reveal} onClick={()=>setReveal(!reveal)}>
      {reveal ? 'Hide visual hints' : 'Show visual hints'}</button>}
    <div className="bird-transport phrase-tools">
      <button disabled={!duration} onClick={()=>{clearPhrase();setPoint(media.current.currentTime);}}>Set A</button>
      <button disabled={point==null} onClick={()=>repeatRange(point,media.current.currentTime)}>Set B</button>
      {(looping || point!=null) && <button onClick={clearPhrase}>Clear</button>}
      {focus && (!level || reveal) && <button disabled={!duration} onClick={()=>repeatRange(focus.start,focus.end)}>Loop highlight</button>}
    </div>
    <small role="status">{loop ? 'Loop · '+loop.start.toFixed(2)+'–'+loop.end.toFixed(2)+' s' :
      point!=null ? 'A · '+point.toFixed(2)+' s · Move at least 0.15 s, then set B' :
      focus && (!level || reveal) ? describeFocus(focus) : 'Set A and B to repeat a phrase.'}</small>
    {error && <small role="alert">Playback interrupted. Press Play to try again.</small>}
  </div>;
}
