import { atlasStats } from './collection.js';
import { useEffect, useMemo, useRef, useState } from 'react';
import { geoArea, geoOrthographic, geoPath } from 'd3-geo';

function polygon(ring) {
  const coordinates = [...ring];
  const first = coordinates[0], last = coordinates.at(-1);
  if (first[0] !== last[0] || first[1] !== last[1]) coordinates.push(first);
  const shape = {type:'Polygon', coordinates:[coordinates]};
  if (geoArea(shape) > 2 * Math.PI) coordinates.reverse();
  return shape;
}

function destination(area,continent) {
  if (area) {
    const zoom = area.zoom || (area.id.startsWith('US-') ? 4 : 1.6);
    return [-area.longitude,-area.latitude,zoom];
  }
  if (continent === 'South America') return [60,19,1.42];
  if (continent === 'Africa') return [-21,3,1.39];
  if (continent === 'Asia') return [-96,-34,1.15];
  if (continent === 'Oceania') return [-151,26,1.58];
  if (continent === 'Americas') return [78,-12,1];
  if (continent === 'Europe') return [-10,-52,2.45];
  if (continent === 'Atlantic') return [45,-48,1];
  return [97,-36,continent ? 1.45 : 1];
}

export default function EarthView({ atlas, selected, choose, records, settings, coverage, continent }) {
  const [layer,setLayer] = useState(0);
  const [hover,setHover] = useState('');
  const [reset,setReset] = useState(0);

  const stats = useMemo(() => coverage ? Object.fromEntries(coverage.map(r=>[r.id,{level:1}])) :
    atlasStats(atlas, records, settings, layer), [atlas,records,settings,layer,coverage]);
  const canvas = useRef(null);
  const camera = useRef([97,-36,1]);
  const onChoose = useRef(choose);
  useEffect(()=>{onChoose.current=choose;},[choose]);
  const [land, setLand] = useState(null);
  useEffect(() => {
    const controller = new AbortController();
    fetch('/perch/globe.json?v=2',{signal:controller.signal}).then(r => r.json()).then(features => {
      setLand(features.map(({id,rings}) => ({id, shapes:rings.filter(r=>r.length>=3).map(polygon)})));
    }).catch(() => { if (!controller.signal.aborted) setLand(false); });
    return () => controller.abort();
  }, [atlas]);

  useEffect(() => {
    if (!land) return;
    const node = canvas.current;
    const ctx = node.getContext('2d');
    const projection = geoOrthographic().translate([300,300]).precision(.45);
    const path = geoPath(projection,ctx);
    const area = atlas.regions.find(r => r.id === selected);
    const target = destination(area,continent);
    const from = camera.current;
    target[0] = from[0]+((target[0]-from[0])%360+540)%360-180;
    let over = '';
    const hits = [];
    function paint() {
      const [x,y,k] = camera.current;
      projection.rotate([x,y]).scale(283*k);
      ctx.setTransform(node.width/600,0,0,node.height/600,0,0);
      ctx.clearRect(0,0,600,600);
      const ocean = ctx.createRadialGradient(205,150,0,300,300,310);
      ocean.addColorStop(0,'#506065'); ocean.addColorStop(1,'#182327');
      ctx.save();
      ctx.beginPath(); ctx.arc(300,300,283,0,2*Math.PI); ctx.clip();
      ctx.fillStyle=ocean;ctx.fillRect(0,0,600,600);
      hits.length=0;
      for (const feature of land) {
        if (feature.id.startsWith('US-') && k < 1.2) continue;
        ctx.beginPath();
        for(const ring of feature.shapes) path(ring);
        const t = stats[feature.id]?.level;
        ctx.fillStyle=t == null ? '#615e53' : 'rgb('+[112+133*t,68+138*t,50+85*t].join(',')+')';
        ctx.fill();
        ctx.strokeStyle='#271e18aa';ctx.lineWidth=.85;ctx.stroke();
        if (stats[feature.id] && !coverage) hits.push(feature);
      }
      const focus = hits.find(r => r.id === (over || selected));
      if (focus) {
        ctx.beginPath(); for(const ring of focus.shapes) path(ring);
        ctx.strokeStyle='#fff3cd';ctx.lineWidth=3;ctx.stroke();
      }
      ctx.restore();
    }
    let frame, drag;
    const start = performance.now();
    const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
    function animate(now) {
      const t = reduce ? 1 : 1-Math.pow(1-Math.min(1,Math.max(0,(now-start)/650)),3);
      camera.current = from.map((v,i) => v+(target[i]-v)*t);
      paint();
      if (t<1) frame=requestAnimationFrame(animate);
    }
    function down(e) {
      cancelAnimationFrame(frame);
      node.setPointerCapture(e.pointerId);
      drag={x:e.clientX,y:e.clientY,view:camera.current};
    }
    function move(e) {
      if (!drag) {
        const id = hit(e);
        if (id !== over) { over=id; setHover(id); paint(); }
        return;
      }
      drag.velocity = e.movementX * 150/node.clientWidth/drag.view[2];
      drag.time = performance.now();
      const [x,y,k] = drag.view;
      const rate=150/node.clientWidth/k;
      camera.current=[x+(e.clientX-drag.x)*rate, Math.max(-88,Math.min(88,y-(e.clientY-drag.y)*rate)),k];
      cancelAnimationFrame(frame);
      frame=requestAnimationFrame(paint);
    }
    function up(e) {
      if (!drag) return;
      const moved=Math.hypot(e.clientX-drag.x,e.clientY-drag.y);
      let speed = performance.now()-drag.time < 65 ? Math.max(-5,Math.min(5,drag.velocity)) : 0;
      drag=null;
      if (moved>5 && !reduce && e.type==='pointerup') {
        cancelAnimationFrame(frame);
        function coast(){
          camera.current[0]+=speed;
          paint();
          speed*=.88;
          if(Math.abs(speed)>.025) frame=requestAnimationFrame(coast);
        }
        frame=requestAnimationFrame(coast);
      }
      if (moved>5 || e.type==='pointercancel') return;
      const id=hit(e);
      if(id) onChoose.current(id);
    }
    function hit(e) {
      const box=node.getBoundingClientRect();
      const x=(e.clientX-box.left)*node.width/box.width, y=(e.clientY-box.top)*node.height/box.height;
      if(Math.hypot(x-node.width/2,y-node.height/2)>node.width*283/600) return;
      for(const feature of [...hits].reverse()){
        ctx.beginPath(); for(const ring of feature.shapes) path(ring);
        if(ctx.isPointInPath(x,y))return feature.id;
      }
    }
    node.onpointerleave=()=>{ if(over){over='';setHover('');paint();} };
    node.onpointerdown=down;node.onpointermove=move;node.onpointerup=node.onpointercancel=up;
    animate(start);
    return () => { cancelAnimationFrame(frame); node.onpointerleave=node.onpointerdown=node.onpointermove=node.onpointerup=node.onpointercancel=null; };
  }, [atlas,land,selected,stats,coverage,continent,reset]);

  return land === false ? <p>Map unavailable. Choose a region from the list.</p> :
    <div className="world">
      {!coverage && <div className="toggle-group">{['Discover','Seasonal','Mastery'].map((name,i)=>
        <button aria-pressed={layer===i} key={name} onClick={()=>setLayer(i)}>{name}</button>)}</div>}
      <canvas ref={canvas} className="globe" width="1400" height="1400" aria-label={coverage ? 'Study coverage' : 'Study globe. Drag to rotate or choose from the region list.'} />
      {!coverage && <>
        {stats[hover || selected] && <div className="map-info">{stats[hover || selected].label}</div>}
        <div className="row">
          <button onClick={()=>{setReset(reset+1);choose('');}}>World</button>
          {Object.keys(atlas.continentalLists).map(name=><button key={name} aria-pressed={continent===name} onClick={()=>{setReset(reset+1);choose(name);}}>{name}</button>)}
        </div>
        <small>{['Lighter areas have more species this season.', 'Lighter areas have more additions since last season.', 'Lighter areas have a higher share mastered.'][layer]}</small>
      </>}
    </div>;
}
