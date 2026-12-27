// Analyze the local, cataloged AAC excerpts offline. No audio leaves this machine.
import {execFileSync} from 'node:child_process';
import {readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {homedir} from 'node:os';
import {createHash} from 'node:crypto';
import {spectrum} from '../src/components/perch/spectrum.js';

const path=new URL('../public/perch/atlas.json',import.meta.url);
const atlas=JSON.parse(readFileSync(path));
const manifest=JSON.parse(readFileSync(new URL('../public/perch/media-v1.json',import.meta.url)));
const root=process.argv[2] || join(homedir(),'CworldMedia/Perch/v1');
let count=0;
for(const [id,first] of Object.entries(atlas.recordings)){
  for(const track of [first,...(atlas.alternates[id]||[])]){
    const key='clips/'+(track.file||id)+'.m4a';
    const file=join(root,key);
    if(createHash('sha256').update(readFileSync(file)).digest('hex')!==manifest[key]) throw Error(key+' changed');
    const bytes=execFileSync('ffmpeg',['-v','error','-i',file,'-ac','1','-ar','18000','-f','f32le','pipe:1'],{maxBuffer:5000000});
    const pcm=new Float32Array(bytes.buffer,bytes.byteOffset,bytes.length/4);
    const {width,height,pixels}=spectrum(pcm,18000);
    // Seek a sustained bright band, ignoring low rumble and isolated clicks.
    const step=pcm.length/18000/width;
    const span=Math.min(width,Math.round(1.8/step));
    const columns=Array.from({length:width},(_,x)=>{
      let peak=0,bin=0;
      for(let k=9;k<=height;k++){
        const brightness=pixels[4*((height-k)*width+x)]-28;
        if(brightness>peak){peak=brightness;bin=k;}
      }
      return {peak,bin};
    });
    let start=0,score=0,sum=0;
    columns.forEach(({peak},i)=>{
      sum+=peak*peak;
      if(i>=span) sum-=columns[i-span].peak**2;
      if(i>=span-1 && sum>score){score=sum;start=i-span+1;}
    });
    const part=columns.slice(start,start+span);
    const max=Math.max(...part.map(c=>c.peak));
    const bins=part.filter(c=>c.peak>=max-42 && c.bin).map(c=>c.bin).sort((a,b)=>a-b);
    if(bins.length<3 || max<40) {delete track.focus;continue;}
    const hz=q=>Math.round(bins[Math.floor(q*bins.length)]*18000/512/100)*100;
    track.focus={start:Math.floor(start*step*100)/100,end:Math.floor((start+span)*step*100)/100,
      low:hz(.1),high:hz(.9),activity:Math.round(100*bins.length/span)};
    count++;
  }
}
writeFileSync(path,JSON.stringify(atlas,null,1)+'\n');
console.log(count,'clips with listening cues');
