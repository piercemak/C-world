import { signedAsset } from './habitats.js';
import { useEffect, useRef } from 'react';
import { sceneQuality } from './quality.js';

export default function Visitor({scene}) {
  const stage = useRef(null);
  useEffect(() => {
    const doc = stage.current.ownerDocument;
    const view = doc.defaultView;
    const reduce = view.matchMedia('(prefers-reduced-motion: reduce)');
    const videos = [...stage.current.querySelectorAll('video')];
    let controller, previous, timeout;
    const connection = view.navigator.connection;
    function watchBuffer() {
      clearTimeout(timeout);
      timeout = setTimeout(stop, 6000);
    }

    function stop() {
      controller?.abort();
      clearTimeout(timeout);
      for (const video of videos) {
        video.onwaiting = video.onplaying = video.onended = video.onerror = null;
        video.hidden = true;
        if (video.hasAttribute('src')) {
          video.pause();
          video.removeAttribute('src');
          video.load();
        }
      }
    }

    async function reset() {
      stop();
      if (doc.hidden || reduce.matches || connection?.saveData) return;
      const quality = sceneQuality(connection, performance.getEntriesByType('resource'), performance.now());
      if (!quality) return;
      const folder = quality === 1080 ? '' : quality + '/';
      let stalls = 0;
      controller = new AbortController();
      const { signal } = controller;
      const fail = () => { if (!signal.aborted) stop(); };
      try {
        const names = scene ? scene.species.map((_,i)=>String(i+1)) :
          await (await fetch('/perch/visits.json', { signal })).json();
        const links = new Map();
        async function link(name) {
          if (!scene) return '/perch-scenes/' + folder + name + '.mp4';
          if (!links.has(name)) links.set(name, signedAsset(scene.dir + quality + '-' + (name === 'clearing' ? 0 : name) + '.mp4',signal));
          return links.get(name);
        }
        if (signal.aborted || !Array.isArray(names) || !names.length) return;
        // The signed poster is frame zero of the clearing, which may itself contain a bird.
        let pauses = scene ? 1 : 0;
        let firstFrame = true;
        function next() {
          if (pauses > 0) {
            pauses--;
            return 'clearing';
          }
          // Keep tall and far-left birds clear of the stacked menu and portrait crop.
          const available = names.filter(name => (name !== 'arrival-2' || view.innerWidth >= 900) && (name !== 'arrival-11' || view.innerWidth > view.innerHeight));
          const choices = available.filter(name => name !== previous);
          previous = choices[Math.floor(Math.random() * choices.length)] ?? available[0];
          pauses = Math.random() < 0.5 ? 1 : 2;
          return previous;
        }

        // Hold the outgoing frame until the next scene is playing.
        async function prepare(index) {
          const video = videos[index];
          const other = videos[1 - index];
          video.muted = true;
          video.onerror = fail;
          video.onwaiting = () => {
            if (signal.aborted || video.hidden) return;
            if (++stalls >= 2) stop();
            else watchBuffer();
          };
          video.onplaying = () => {
            if (signal.aborted) return;
            clearTimeout(timeout);
            if (!video.hidden) return;
            video.hidden = false;
            if (firstFrame && !reduce.matches) {
              firstFrame = false;
              video.animate([{opacity:0},{opacity:1}], {duration:600,easing:'ease-in-out'});
            }
            other.hidden = true;
            if (quality > 360) upcoming = prepare(1 - index).catch(fail);
          };
          video.onended = async () => {
            if (signal.aborted) return;
            if (quality === 360) upcoming = prepare(1 - index).catch(fail);
            watchBuffer();
            await upcoming;
            if (!signal.aborted) other.play().catch(fail);
          };
          const url = await link(next());
          if (!signal.aborted) video.src = url;
        }
        let upcoming;
        watchBuffer();
        await prepare(0);
        if (signal.aborted) return;
        await videos[0].play();
      } catch {
        fail();
      }
    }

    function onConnectionChange() {
      if (connection.saveData || connection.downlink < 1) stop();
    }
    connection?.addEventListener?.('change', onConnectionChange);
    doc.addEventListener('visibilitychange', reset);
    reduce.addEventListener('change', reset);
    reset();
    return () => {
      connection?.removeEventListener?.('change', onConnectionChange);
      doc.removeEventListener('visibilitychange', reset);
      reduce.removeEventListener('change', reset);
      stop();
    };
  }, [scene]);
  return <div ref={stage} className="visitor-stage" aria-hidden="true">
    {[0, 1].map(index => <video key={index} className="visitor" hidden muted playsInline
      preload="auto" disablePictureInPicture disableRemotePlayback />)}
  </div>;
}
