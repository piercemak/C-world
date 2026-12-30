import sharp from 'sharp';
import {mkdir} from 'node:fs/promises';
const output = new URL('../public/perch/trail/', import.meta.url);
await mkdir(output, {recursive:true});
// Wide, layered landscape headers. Leave the left half quiet for the habitat title.
const stops = {
  feeder:'885346 f4a460 ffd791 fff2bc d57744 a55139 6a3830 321f24',
  woods:'386065 a9ba82 fde398 fff6ca 7f976b 4b795f 245356 123238',
  pond:'466789 9acacc fdebaa fffdde 81aaa7 4e878d 335970 192f45',
  marsh:'8a5757 e58e6d f8c98a fff1ac c57c55 906053 594046 332938',
  ridge:'424868 e28e6d fbb477 fff0bb bf6d61 865269 513e60 2c2643',
  owls:'121933 454673 a47687 ffeac0 585679 424064 262947 12192c'
};
for (const [id,palette] of Object.entries(stops)) {
  let seed=427;
  const random=()=>((seed=seed*16807%2147483647)/2147483647);
  const [sky,middle,base,sun,far,mid,near,ink]=palette.split(' ').map(c=>'#'+c);
  const water=id==='pond'||id==='marsh', night=id==='owls';
  let svg='<svg xmlns="http://www.w3.org/2000/svg" width="1800" height="540" viewBox="0 0 1000 300"><defs>';
  function gradient(name,stops) {
    svg+='<linearGradient id="'+name+'" x2="0" y2="1">'+stops.map((c,i)=>'<stop offset="'+i/(stops.length-1)+'" stop-color="'+c+'"/>').join('')+'</linearGradient>';
  }
  function path(d,fill,opacity=1) { svg+='<path d="'+d+'" fill="'+fill+'" opacity="'+opacity+'"/>'; }
  function disk(x,y,r,fill,opacity=1) { svg+='<circle cx="'+x+'" cy="'+y+'" r="'+r+'" fill="'+fill+'" opacity="'+opacity+'"/>'; }
  gradient('sky',[sky,middle,base,base]);
  gradient('lake',[base,middle,near]);
  svg+='</defs>';
  path('M0 0H1000V300H0Z','url(#sky)');
  const x=id==='feeder'?676:725, y=night?100:128;
  for (let i=0;i<74;i++) disk(x,y,50+2*i,sun,night?.0016:.0036);
  if(night) for(let i=0;i<115;i++) disk(random()*1000,random()*166,random()*1.35,sun,random()*.8+.15);
  disk(x,y,night?43:52,sun);
  if(!night) for(let i=0;i<15;i++){
    const a=random()*1000,b=40+random()*110;
    path('M'+a+' '+b+'q50 -6 86 -2q34 0 56 3q-78 -1 -110 1z',sun,.18);
  }
  function pine(a,b,h,c) {
    let d='M0 0';
    for(let s of [1,-1]) {
      for(let n=1;n<=10;n++){
        const w=s*(3+n*1.55+random()*4);
        d+='L'+w+' '+(9*n)+'l'+(-w*.32)+' -1l'+(w*.12)+' 4l'+(-w*.55)+' -6';
      }
      d+='L'+s*2+' 89v12h'+(-s*2)+'Z M0 0';
    }
    svg+='<g transform="translate('+a+' '+(b-h)+') scale('+(h/100)+')">';
    path(d,c);
    svg+='</g>';
  }
  function ridge(h,amp,c,trees){
    let d='M0 310',v=0,phase=random()*6;
    for(let a=0;a<=1002;a+=3){
      v=v*.92+(random()-.5)*4;
      const b=h+amp*(Math.cos(a*.019+phase)+.3*Math.sin(a*.044))+v;
      d+='L'+a+' '+b;
      if(trees && random()<.78) pine(a,b+5,7+random()*trees,c);
    }
    path(d+'V310Z',c);
  }
  ridge(water?167:156,18,far,0);
  if(id==='ridge'){
    path('M200 280L510 127 550 146 615 88 687 152 756 134 785 140 906 60 1000 145V310H200Z',mid);
    path('M574 124L615 88 657 126 626 113 629 122 611 104 601 115 602 109Z M838 106L906 60 960 109 915 85 921 98 893 82Z',sun,.62);
    path('M615 88L687 152 598 173 629 132Z M906 60L1000 145V210L891 134Z',near,.5);
  } else ridge(water?190:198,16,mid,id==='woods'?48:9);
  if(water) {
    path('M0 192H1000V300H0Z','url(#lake)');
    for(let i=0;i<110;i++) {
      const a=random()*1000,b=192+random()*104;
      path('M'+a+' '+b+'h'+(8+random()*70)+'l-18 1z',near,.34);
    }
    for(let i=0;i<36;i++) path('M'+(675+random()*76)+' '+(193+random()*79)+'h'+(10+random()*56)+'l-14 2z',sun,.64);
    path('M0 210H540Q652 206 669 232L537 235 752 275 700 300H0Z M1000 204L878 216 1000 228Z',near);
    for(let i=0;i<86;i++){
      const a=(random()>.5?815:288)+random()*227,h=random()*(id==='pond'?78:156),w=(random()-.5)*66;
      path('M'+a+' 304q2 '+(-h*.75)+' '+w+' '+(-h)+'q'+(-w*.8)+' 24 '+(9-w)+' '+h+'z',ink);
      if(i%4===0)path('M'+a+' 302v-'+h+'h-2v'+h+'z M'+(a-4)+' '+(312-h)+'v-25q4 -7 7 0v25z',ink);
    }
  } else {
    ridge(251,28,near,id==='woods'||night?64:14);
    path('M0 219Q300 171 588 282T1000 222V310H0Z',ink);
    for(let i=0;i<25;i++){
      const a=807+random()*206;
      pine(a,310,20+random()*(a-800)*(id==='woods'?1.32:.86),ink);
    }
    if(id==='woods'||night) for(let [a,h] of [[526,180],[580,210],[618,139],[844,146],[914,254],[979,315]])pine(a,305,h,ink);
  }
  if(id==='feeder'){
    path('M833 0H836V68H833Z M772 118L834 60 898 118H883L834 78 789 118Z M796 114H802V171H796Z M867 114H873V171H867Z M773 168H896L888 178H781Z M814 168L814 117H854V168Z',ink);
    path('M877 157Q896 150 899 137Q905 122 915 136L922 138 915 141Q912 168 891 161L889 169H886L889 159 860 165Z',ink);
    path('M1000 5Q908 28 856 15L883 8 818 0H1000Z',ink);
  }
  for(const [a,b,r] of [[612,85,1],[656,66,.65],[583,114,.5],[745,108,.44]]){
    svg+='<g transform="translate('+a+' '+b+') scale('+r+')">';
    path('M-28 -7Q-8 -10 0 1Q9 -14 29 -11Q12 -9 1 7Q-6 -3 -28 -7Z',ink);
    svg+='</g>';
  }
  svg+='</svg>';
  await sharp(Buffer.from(svg)).webp({quality:92}).toFile(new URL(id+'.webp',output).pathname);
}
