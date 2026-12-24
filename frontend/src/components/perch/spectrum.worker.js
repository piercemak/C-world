import { spectrum } from './spectrum.js';
self.onmessage = ({data}) => {
  const result = spectrum(data.samples,data.rate);
  self.postMessage(result,[result.pixels.buffer]);
};
