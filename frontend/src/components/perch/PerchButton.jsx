import { lazy, Suspense, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import './launcher.css';

const Study = lazy(() => import('./Study.jsx'));

export default function PerchButton({ profileId, mobile = false }) {
  const ref = useRef(null);
  const [open, setOpen] = useState(false);
  function leave() {
    const dialog = ref.current;
    if (!dialog?.open || dialog.dataset.closing) return;
    if (!dialog.animate || matchMedia('(prefers-reduced-motion: reduce)').matches) {
      dialog.close();
      return;
    }
    dialog.dataset.closing = 'true';
    const animation = dialog.animate([{ opacity: 1 }, { opacity: 0, transform: 'scale(.98)' }],
      { duration: 210, easing: 'ease-in' });
    animation.finished.then(() => dialog.close(), () => dialog.close());
  }
  return <>
    <button type="button" className={mobile ? 'perch-launch mobile' : 'perch-launch'}
      aria-label="Open BirdBrain bird study" title="BirdBrain · Bird study" aria-haspopup="dialog"
      onClick={() => { ref.current.showModal(); setOpen(true); }}>
      <span className="birdbrain-mark" aria-hidden="true" />
    </button>
    {createPortal(<dialog ref={ref} className="perch-dialog" aria-label="BirdBrain bird study"
      onCancel={event => { event.preventDefault(); leave(); }}
      onClose={event => { delete event.currentTarget.dataset.closing; setOpen(false); }}>
      <div className="perch-shell">
        <button className="perch-close" type="button" aria-label="Close BirdBrain" onClick={leave}>← Library</button>
        {open && <Suspense fallback={<p role="status">Opening BirdBrain…</p>}>
          <Study key={profileId} profileId={profileId} close={leave} />
        </Suspense>}
      </div>
    </dialog>, document.body)}
  </>;
}
