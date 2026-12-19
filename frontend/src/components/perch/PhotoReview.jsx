import { useState } from 'react';
import { Flag } from 'lucide-react';
import catalog from './catalog.json';

const key = 'birdbrain:photo-review:v1';
const reasons = ['Bird not visible', 'Too small or distant', 'Blurry or pixelated', 'Wrong species', 'Other'];

function readFlags() {
  const flags = JSON.parse(localStorage.getItem(key) || '{}');
  if (!flags || typeof flags !== 'object' || Array.isArray(flags)) throw Error('Invalid review queue');
  return flags;
}

function useFlags() {
  const [flags, setFlags] = useState(() => {
    try { return readFlags(); } catch { return null; }
  });
  const [error, setError] = useState(false);
  function update(file, reason) {
    try {
      const next = readFlags();
      if (reason) next[file] = reason;
      else delete next[file];
      localStorage.setItem(key, JSON.stringify(next));
      setFlags(next);
      setError(false);
    } catch { setError(true); }
  }
  return { flags, update, error };
}

export function PhotoFlag({ file }) {
  const { flags, update, error } = useFlags();
  return <label className="photo-flag" data-flagged={!!flags?.[file]} title={flags?.[file] || 'Flag this photo'}>
    <Flag size={16} />
    <select aria-label="Flag this photo" value={flags?.[file] || ''} onChange={e => update(file,e.target.value)}>
      <option value="">{flags?.[file] ? 'Remove flag' : 'Flag photo…'}</option>
      {reasons.map(reason => <option key={reason}>{reason}</option>)}
    </select>
    {(!flags || error) && <span role="alert">Storage unavailable</span>}
  </label>;
}

export function PhotoQueue({ inspect }) {
  const { flags, update, error } = useFlags();
  if (!flags) return <p role="alert">Cannot read photo flags.</p>;
  const rows = Object.entries(flags).map(([file,reason]) => {
    const bird = catalog.birds.find(b => b.photos.some(p => p.file === file));
    return { file, reason, bird };
  });
  function download() {
    const data = rows.map(({file,reason,bird}) => ({file,reason,species:bird?.id || null}));
    const url = URL.createObjectURL(new Blob([JSON.stringify(data,null,2)],{type:'application/json'}));
    const link = document.createElement('a');
    link.href = url;
    link.download = 'birdbrain-flags.json';
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 10000);
  }
  return <section className="setting-item setting-item-col">
    <div className="section-head"><h3>Developer · Flagged photos ({rows.length})</h3>
      <button disabled={!rows.length} onClick={download}>Export JSON</button>
    </div>
    <small>Stored in this browser only. Flags do not change the published photos.</small>
    {error && <p role="alert">Could not save the change.</p>}
    {rows.map(({file,reason,bird}) => <div className="row" key={file}>
      <button disabled={!bird} onClick={() => inspect(bird,file)}>{bird?.name || 'Retired photo'} · {reason}</button>
      <small>{file}</small>
      <button onClick={() => update(file,'')}>Remove</button>
    </div>)}
  </section>;
}
