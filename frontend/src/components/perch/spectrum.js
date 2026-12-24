// 512-sample Hann windows, linear frequency, low pitches at the bottom.
// Bound the horizontal resolution independently of clip length.
export function spectrum(samples,rate) {
  const n = 512;
  const width = Math.min(768, Math.max(1,Math.ceil(80*samples.length/rate)));
  const height = Math.max(1,Math.min(255,Math.floor(8000*n/rate)));
  const pixels = new Uint8ClampedArray(width*height*4);
  const real = new Float64Array(n), imag = new Float64Array(n);
  const reverse = new Uint16Array(n);
  const cos = new Float64Array(n), sin = new Float64Array(n);
  for (let i=0; i<n; i++) {
    reverse[i] = (reverse[i>>1]>>1) | ((i&1)<<8);
    cos[i] = Math.cos(2*Math.PI*i/n);
    sin[i] = -Math.sin(2*Math.PI*i/n);
  }
  for (let x=0; x<width; x++) {
    const offset = Math.floor((x+0.5)*samples.length/width)-n/2;
    imag.fill(0);
    for (let i=0; i<n; i++) real[reverse[i]] = (samples[offset+i] || 0)*(0.5-0.5*cos[i]);
    for (let span=2; span<=n; span*=2) {
      for (let block=0; block<n; block+=span) {
        for (let j=0; j<span/2; j++) {
          const l=block+j, r=l+span/2, k=j*n/span;
          const a=cos[k]*real[r]-sin[k]*imag[r], b=sin[k]*real[r]+cos[k]*imag[r];
          real[r]=real[l]-a; imag[r]=imag[l]-b;
          real[l]+=a; imag[l]+=b;
        }
      }
    }
    for (let k=1; k<=height; k++) {
      const power = (real[k]**2 + imag[k]**2)/16384;
      const value = Math.max(0, Math.min(1,(10*Math.log10(Math.max(1e-10,power))+82)/64));
      const i=((height-k)*width+x)*4;
      pixels[i]=28+221*value;
      pixels[i+1]=27+193*value;
      pixels[i+2]=25+121*value;
      pixels[i+3]=255;
    }
  }
  return {pixels,width,height,top:height*rate/(1000*n)};
}
