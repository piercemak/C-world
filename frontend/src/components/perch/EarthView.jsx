import { useEffect, useRef, useState } from 'react';
import { geoArea, geoOrthographic, geoPath } from 'd3-geo';

function polygon(ring) {
  const coordinates = [...ring];
  const first = coordinates[0], last = coordinates.at(-1);
  if (first[0] !== last[0] || first[1] !== last[1]) coordinates.push(first);
  const shape = {type:'Polygon', coordinates:[coordinates]};
  if (geoArea(shape) > 2 * Math.PI) coordinates.reverse();
  return shape;
}

export default function EarthView({ atlas, selected, choose }) {
  const canvas = useRef(null);
  const camera = useRef([97,-36,1]);
  const [land, setLand] = useState(null);
  useEffect(() => {
    const controller = new AbortController();
    fetch('/perch/globe.json',{signal:controller.signal}).then(r => r.json()).then(features => {
      const counts = new Map(atlas.regions.map(r => [r.id, r.periods[6].length]));
      const max = Math.max(...counts.values());
      setLand(features.map(({id,rings}) => {
        const t = (counts.get(id) || 0)/max;
        return {id, shapes:rings.filter(r => r.length >= 3).map(polygon),
          color: counts.has(id) ? 'rgb(' + [125+120*t,71+135*t,51+84*t].join(',') + ')' : '#746b59'};
      }));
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
    const target = area ? [-area.longitude,-area.latitude,selected.startsWith('US-') ? 4 : 1.6] : [97,-36,1];
    const from = camera.current;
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
        ctx.fillStyle=feature.color;ctx.fill();
        ctx.strokeStyle='#271e18aa';ctx.lineWidth=.85;ctx.stroke();
        if (atlas.regions.some(r => r.id===feature.id)) hits.push(feature);
      }
      const focus = hits.find(r => r.id === selected);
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
      if (!drag) return;
      const [x,y,k] = drag.view;
      const rate=150/node.clientWidth/k;
      camera.current=[x+(e.clientX-drag.x)*rate, Math.max(-88,Math.min(88,y-(e.clientY-drag.y)*rate)),k];
      cancelAnimationFrame(frame);
      frame=requestAnimationFrame(paint);
    }
    function up(e) {
      if (!drag) return;
      const moved=Math.hypot(e.clientX-drag.x,e.clientY-drag.y);
      drag=null;
      if (moved>5 || e.type==='pointercancel') return;
      const box=node.getBoundingClientRect();
      const x=(e.clientX-box.left)*node.width/box.width, y=(e.clientY-box.top)*node.height/box.height;
      if(Math.hypot(x-node.width/2,y-node.height/2)>node.width*283/600) return;
      for(const feature of [...hits].reverse()){
        ctx.beginPath(); for(const ring of feature.shapes) path(ring);
        if(ctx.isPointInPath(x,y)){ choose(feature.id); break; }
      }
    }
    node.onpointerdown=down;node.onpointermove=move;node.onpointerup=node.onpointercancel=up;
    animate(start);
    return () => { cancelAnimationFrame(frame); node.onpointerdown=node.onpointermove=node.onpointerup=node.onpointercancel=null; };
  }, [atlas,land,selected,choose]);

  return land === false ? <p>Map unavailable. Choose a region from the list.</p> :
    <canvas ref={canvas} className="globe" width="1400" height="1400" aria-label="Study globe. Drag to rotate or choose from the region list." />;
}
