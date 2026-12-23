// Run from frontend. Optional --inventory points to AWS CLI [Key,Size,ETag] JSON.
import { taxon } from '../src/components/perch/quiz.js';
import sharp from 'sharp';
import { readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';

const json = file => JSON.parse(readFileSync(file));
const {birds} = json('src/components/perch/catalog.json');
const atlas = json('public/perch/atlas.json');
const manifest = json('public/perch/media-v1.json');
const root = process.env.BIRDBRAIN_MEDIA || join(homedir(),'CworldMedia/Perch/v1');
const arg = process.argv.indexOf('--inventory');
const remote = arg < 0 ? null : new Map(json(process.argv[arg+1]).map(([key,size,etag])=>[key,[size,etag?.replaceAll('"','')]]));
const hash = (bytes,algo='sha256')=>createHash(algo).update(bytes).digest('hex');
const errors=[], photos=[], clips=[], near=[], seen=new Map(), used=new Set();
const ids=new Set(birds.map(b=>b.id));
function unique(key,label) {
  if(seen.has(key)) errors.push([label,'duplicate',seen.get(key)]);
  seen.set(key,label);
}
function bytesFor(key,id) {
  const file=join(root,key);
  used.add(key);
  const bytes=readFileSync(file);
  const digest=hash(bytes);
  if(manifest[key]!==digest) errors.push([key,'checksum mismatch']);
  unique(digest,id+'/'+key);
  if(remote){
    const entry=remote.get('perch/v1/'+key);
    if(!entry || entry[0]!==bytes.length || (entry[1] && !entry[1].includes('-') && entry[1]!==hash(bytes,'md5')))
      errors.push([key,'check remote size or ETag']);
  }
  return bytes;
}
function signature(pixels){
  const sig=new Uint32Array(8);
  for(let i=0;i<256;i++) if(pixels[i+Math.floor(i/16)]>pixels[i+Math.floor(i/16)+1]) sig[i>>5]|=1<<(i%32);
  return sig;
}
function distance(a,b){
  let count=0;
  for(let i=0;i<a.length;i++){
    let xor=a[i]^b[i];
    while(xor){ xor&=xor-1; count++; }
    if(count>18) break;
  }
  return count;
}
for(const bird of birds){
  const {id}=bird;
  unique('id:'+id,id);
  unique('name:'+bird.name,id);
  if(!atlas.taxonomy[id]?.name) errors.push([id,'missing taxonomy']);
  else if(taxon(id)===id) unique('taxon:'+atlas.taxonomy[id].name,id);
  for(const photo of bird.photos){
    const key='photos/'+photo.file;
    if(photo.source) unique('source:'+photo.source,id+'/'+key);
    if(!photo.photographer || (photo.source && !photo.license)) errors.push([key,'missing credit']);
    try{
      const bytes=bytesFor(key,id);
      const image=sharp(bytes,{failOn:'warning'});
      const {width,height,format}=await image.metadata();
      if(format!=='webp') errors.push([key,'unexpected format']);
      const px=await image.resize(256,256,{fit:'fill'}).greyscale().raw().toBuffer();
      let energy=0;
      for(let i=257;i<px.length-257;i++) if(i%256 && i%256!==255)
        energy+=(4*px[i]-px[i-1]-px[i+1]-px[i-256]-px[i+256])**2;
      const sig=signature(await sharp(px,{raw:{width:256,height:256,channels:1}}).resize(17,16,{fit:'fill'}).greyscale().raw().toBuffer());
      for(const other of photos) if(distance(sig,other.sig)<=18) near.push([key,other.key]);
      photos.push({id,key,width,height,detail:Math.round(energy/64516),sig});
    }catch(e){errors.push([key,e.message])}
  }
}
for(const [id,main] of Object.entries(atlas.recordings)){
  if(!ids.has(id)) errors.push([id,'unknown species']);
  for(const track of [main,...(atlas.alternates[id]||[])]){
    const key='clips/'+(track.file??id)+'.m4a';
    if(!track.artist||!track.source||!track.license||!track.terms) errors.push([key,'missing credit']);
    try{
      bytesFor(key,id);
      const pcm=execFileSync('ffmpeg',['-nostdin','-v','error','-xerror','-i',join(root,key),'-ac','1','-ar','24000','-f','s16le','-'],{maxBuffer:16000000});
      let peak=0,sum=0;
      for(let i=0;i<pcm.length;i+=2){const x=pcm.readInt16LE(i); peak=Math.max(peak,Math.abs(x)); sum+=x*x;}
      if(!peak) errors.push([key,'silent']);
      clips.push({id,key,seconds:pcm.length/48000,rms:Math.round(10*Math.log10(sum/(pcm.length/2)/32768**2))});
    }catch(e){errors.push([key,e.message.slice(0,160)])}
  }
}
for(const key in manifest) if(!used.has(key)) errors.push([key,'unreferenced']);
for(const id in atlas.alternates) if(!atlas.recordings[id]) errors.push([id,'orphan alternates']);
photos.sort((a,b)=>a.detail-b.detail);
console.log(JSON.stringify({species:ids.size,photos:photos.length,clips:clips.length,inventory:!!remote,errors,near,
  lowDetail:photos.slice(0,60).map(({sig,...row})=>row),
  small:photos.filter(p=>Math.min(p.width,p.height)<300).map(({sig,...row})=>row),
  audioReview:clips.filter(c=>c.rms < -35||c.seconds<2)} ,null,2));
if(errors.length) process.exitCode=1;
