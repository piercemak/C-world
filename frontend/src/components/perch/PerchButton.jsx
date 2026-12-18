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
      aria-label="Open Perch bird study" title="Perch · Bird study" aria-haspopup="dialog"
      onClick={() => { ref.current.showModal(); setOpen(true); }}>
      <svg aria-hidden="true" viewBox="0 0 24 24" width="23" height="23" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinejoin="round" strokeLinecap="round">
        <path d="M2 20 9 9c2-3 3-6 7-6 2 0 3.5 1.3 4 3l2 1-3 1c-1 7-5 10-11 10L2 20Z"/>
        <path d="m8 14 4-4m-2 8 1 3m2-4 2 4M7 21h11"/><circle cx="16.5" cy="6.5" r=".95" fill="currentColor" stroke="none"/>
      </svg>
    </button>
    {createPortal(<dialog ref={ref} className="perch-dialog" aria-label="Perch bird study"
      onCancel={event => { event.preventDefault(); leave(); }}
      onClose={event => { delete event.currentTarget.dataset.closing; setOpen(false); }}>
      <div className="perch-shell">
        <button className="perch-close" type="button" aria-label="Close Perch" onClick={leave}>← Library</button>
        {open && <Suspense fallback={<p role="status">Opening Perch…</p>}>
          <Study key={profileId} profileId={profileId} close={leave} />
        </Suspense>}
      </div>
    </dialog>, document.body)}
  </>;
}
