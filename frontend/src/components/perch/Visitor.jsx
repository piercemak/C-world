import { useEffect, useRef } from 'react';
import { sceneQuality } from './quality.js';

export default function Visitor() {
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
        const response = await fetch('/perch/visits.json', { signal });
        const names = await response.json();
        if (signal.aborted || !Array.isArray(names) || !names.length) return;
        let pauses = 0;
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
        function prepare(index) {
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
            other.hidden = true;
            if (quality > 360) prepare(1 - index);
          };
          video.onended = () => {
            if (signal.aborted) return;
            if (quality === 360) prepare(1 - index);
            watchBuffer();
            other.play().catch(fail);
          };
          video.src = '/perch-scenes/' + folder + next() + '.mp4';
        }
        watchBuffer();
        prepare(0);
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
  }, []);
  return <div ref={stage} className="visitor-stage" aria-hidden="true">
    {[0, 1].map(index => <video key={index} className="visitor" hidden muted playsInline
      preload="auto" disablePictureInPicture disableRemotePlayback />)}
  </div>;
}
