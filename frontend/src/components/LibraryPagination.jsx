import React, { useEffect, useRef, useState } from "react";
import { LayoutGroup, motion, useReducedMotion } from "framer-motion";

function slotsFor(count, page) {
  if (count <= 7) return Array.from({ length: count }, (_, i) => i + 1);
  if (page <= 4) return [1, 2, 3, 4, 5, [6, count - 1], count];
  if (page >= count - 3) return [1, [2, count - 5], count - 4, count - 3, count - 2, count - 1, count];
  return [1, [2, page - 2], page - 1, page, page + 1, [page + 2, count - 1], count];
}

export default function LibraryPagination({ count, page, onSelect }) {
  const [open, setOpen] = useState(null);
  const nav = useRef(null);
  const trigger = useRef(null);
  const previous = useRef(page);
  const reduced = useReducedMotion();
  const direction = Math.sign(page - previous.current);
  useEffect(() => { previous.current = page; setOpen(null); }, [page, count]);
  useEffect(() => {
    if (open === null) return;
    nav.current.querySelector("[data-picker] button")?.focus({ preventScroll: true });
    function dismiss(event) {
      if (!nav.current?.contains(event.target)) setOpen(null);
    }
    document.addEventListener("pointerdown", dismiss);
    return () => document.removeEventListener("pointerdown", dismiss);
  }, [open]);
  function select(number) {
    setOpen(null);
    onSelect(number);
    if (open !== null) nav.current?.focus({ preventScroll: true });
  }
  return <LayoutGroup id="classic-library-pages">
    <nav ref={nav} className="classic-library-pages" aria-label="Library pages" tabIndex={-1}
      onBlur={e => { if (e.relatedTarget && !e.currentTarget.contains(e.relatedTarget)) setOpen(null); }}
      onKeyDown={e => { if (e.key === "Escape" && open !== null) { setOpen(null); trigger.current?.focus(); } }}>
      {slotsFor(count, page).map((slot, i) => <div className="classic-page-slot" key={i}>
        {Array.isArray(slot) ? <>
          <button aria-label={`Choose a page from ${slot[0]} to ${slot[1]}`} aria-expanded={open === i}
            onClick={e => { trigger.current = e.currentTarget; setOpen(open === i ? null : i); }}>…</button>
          {open === i && <div data-picker role="group" aria-label="Hidden pages">
            {Array.from({ length: slot[1] - slot[0] + 1 }, (_, j) => slot[0] + j).map(n =>
              <button key={n} aria-label={`Page ${n}`} onClick={() => select(n)}>{n}</button>)}
          </div>}
        </> : <button aria-label={`Page ${slot}`} aria-current={slot === page ? "page" : undefined}
          onClick={() => select(slot)}>
          <motion.span key={slot} initial={direction && !reduced ? { x: direction * 6, opacity: 0.4 } : false}
            animate={{ x: 0, opacity: 1 }} transition={{ duration: 0.18 }}><span className="page-prefix">Page </span>{slot}</motion.span>
          {slot === page && <motion.i layoutId="page-underline" transition={{ duration: reduced ? 0 : 0.24 }} />}
        </button>}
      </div>)}
    </nav>
  </LayoutGroup>;
}
