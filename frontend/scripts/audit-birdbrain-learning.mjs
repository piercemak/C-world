// Run from repo root with ios/tests/audit-learning.sh. Synthetic records only.
import fs from 'node:fs';
import assert from 'node:assert/strict';
import { draw, difficulty, studyList, updateRecord, clock } from '../src/components/perch/learning.js';
import { taxon } from '../src/components/perch/quiz.js';
import catalog from '../src/components/perch/catalog.json' with {type:'json'};
import atlas from '../public/perch/atlas.json' with {type:'json'};

const profiles = ['Beginner','Intermediate','Advanced','Persistent'];
const start = 1772366400;
const settings = scenario => ({selectedGroups:[], difficulty:'normal',imageCount:3,
  region:scenario==='global'?'':'US-NY', period:3, habitat:scenario==='scrub'?'Scrub':''});
function generator(seed) {
  return () => ((seed = (Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
}
function simulate(scenario) {
  const config=settings(scenario), pool=studyList(catalog.birds,atlas,config);
  const emit=(...values)=>console.log(values.join('\t'));
  // draw and regionalPick read wall time internally. Scope clock and RNG to this CLI process.
  const RealDate=Date, random=Math.random;
  let time=start*1000;
  globalThis.Date=class extends RealDate {
    constructor(...args){super(...(args.length ? args : [time]));}
    static now(){return time;}
  };
  try {
    for(const [p,base] of [0.45,0.70,0.93,0.80].entries()){
      Math.random=generator(8391+p);
      const answer=generator(339+p), trouble=new Set(), sight={}, ear={};
      const pick=(n,last)=>draw(pool,config,sight,'Lesson',atlas,n,last?.bird.id,ear,last?.audio,last?.trail);
      for(let day=0;day<90;day++){
        time=(start+day*86400)*1000;
        // Match PracticeRound's two-card queue, including the unanswered upcoming card.
        let card=pick(1), next=pick(2,card);
        for(let i=0;i<10;i++){
          time=(start+day*86400+i*15)*1000;
          const audio=Number(card.audio), state=audio?ear:sight, id=card.bird.id;
          const old=state[id], ids=card.options.map(o=>o.id), key=audio+id;
          if(trouble.size<5)trouble.add(key);
          const n=old?old.correct+old.incorrect:0;
          const chance=p===3&&trouble.has(key)?0.1:Math.min(.98,base+Math.min(.2,n*.04)-audio*.1);
          const hit=answer()<chance;
          emit(p,day,i,audio,id,ids.join(','),+hit,(old?.reviewAt||0)/1000,difficulty(old,false,state));
          state[id]=updateRecord(old,hit,false,hit?id:ids.find(o=>o!==id),new Date(),clock(state)+1,
            audio?card.track:card.photos[0].file);
          card=next;
          if(i<8)next=pick(i+3,card);
        }
        for(const [a,state] of [sight,ear].entries()){
          const pending=Object.values(state).map(r=>start+day*86400+150-r.reviewAt/1000).filter(s=>s>=0);
          emit(p,day,'end',a,pending.length,Math.max(0,...pending));
        }
      }
    }
  } finally {globalThis.Date=RealDate;Math.random=random;}
}
if(process.argv[2]==='simulate')simulate(process.argv[3]);

const index=new Map(catalog.birds.map(b=>[b.id,b]));
const pct=(n,d)=>d?+(100*n/d).toFixed(2):null;
function analyze(engine,scenario,file){
  const rows=fs.readFileSync(file,'utf8').trim().split('\n').map(s=>s.split('\t'));
  assert.equal(rows.length,4320);
  const pools=[false,true].map(a=>new Set(studyList(catalog.birds,atlas,settings(scenario),a).map(b=>b.id)));
  return profiles.map((profile,p)=>{
    const series=rows.filter(row=>+row[0]===p);
    const seen=[new Map(),new Map()], levels={}, positions={3:[0,0,0],4:[0,0,0,0]}, backlog=[];
    const lastWrong=new Set(), lastMiss=new Map(), sets=new Map(), counts=new Map(), lesson=[];
    let chance=0,groupGuess=0,repeatSet=0,rapid=0,miss=0,early=0,repeat=0,lowVariety=0,within=0,hard=0;
    let recentMiss=0,duplicate=0,outside=0,adjacent=0,prev,correct=0,sim=0,late=0;
    const levelCounts={};
    for(const [,d,i,a,id,list,h,due,level] of series){
      const day=+d, audio=+a;
      if(i==='end'){
        (backlog[day]??=[]).push({pending:+id,oldestDays:+(+list/86400).toFixed(1)});
        continue;
      }
      const slot=+i, turn=day*10+slot, key=a+id, opts=list.split(',');
      assert.equal(audio,Number(slot%3===2));
      assert(opts.includes(id));
      if(opts.some(o=>!pools[audio].has(o)))outside++;
      if(new Set(opts.map(taxon)).size!==opts.length)duplicate++;
      positions[opts.length][opts.indexOf(id)]++;
      correct+=+h;
      if(slot===0)lesson.length=0;
      if(lesson.includes(id))within++;
      if(lesson.slice(-3).includes(id) && lastWrong.has(id))recentMiss++;
      if(+h)lastWrong.delete(id);else lastWrong.add(id);
      if(slot && prev===id)adjacent++;
      prev=id;lesson.push(id);
      if(slot===9 && new Set(lesson).size<=5)lowVariety++;
      if(turn-(lastMiss.get(key)??-100)<=3)rapid++;
      lastMiss.delete(key);
      if(!+h){miss++;lastMiss.set(key,turn);}
      if(seen[audio].has(id)){
        repeat++;
        if(+due>start+day*86400+slot*15)early++;
        if(+due<start+(day-7)*86400+slot*15)late++;
        if(sets.get(key)===opts.slice().sort().join())repeatSet++;
      }
      sets.set(key,opts.slice().sort().join());
      seen[audio].set(id,turn);
      counts.set(id,(counts.get(id)||0)+1);
      levels[level]=(levels[level]||0)+1;
      if(day>=60)levelCounts[level]=(levelCounts[level]||0)+1;
      if(level==='Advanced'||level==='Expert')hard++;
      // Expected accuracy if a guesser chooses a bird in the most represented group, ties split evenly.
      const groups=opts.map(o=>index.get(o).groupId);
      const scores=groups.map(g=>groups.filter(o=>o===g).length);
      const top=Math.max(...scores);
      if(scores[opts.indexOf(id)]===top)groupGuess+=1/scores.filter(s=>s===top).length;
      chance+=1/opts.length;
      sim++;
    }
    assert.equal(sim,900);assert.equal(backlog.flat().length,180);
    return {engine,scenario,profile,questions:sim,syntheticHits:correct,sight:seen[0].size,ear:seen[1].size,
      pool:pools.map(s=>s.size),miss,rapid,recentMiss,within,adjacent,lowVariety,duplicate,outside,
      topFivePct:pct([...counts.values()].sort((a,b)=>b-a).slice(0,5).reduce((a,b)=>a+b),sim),
      repeat,early,late,repeatSet,positions,chancePct:pct(chance,sim),groupGuessPct:pct(groupGuess,sim),
      levels,final30Levels:levelCounts,advancedOrExpertPct:pct(hard,sim),
      backlog:[29,59,89].map(i=>backlog[i])};
  });
}
if(process.argv[2]==='report'){
  const runs=['bb','web'].flatMap(engine=>['global','ny','scrub'].flatMap(s=>
    analyze(engine,s,process.argv[3]+'/'+engine+'90-'+s+'.tsv')));
  console.log(JSON.stringify(runs,null,2));
}
