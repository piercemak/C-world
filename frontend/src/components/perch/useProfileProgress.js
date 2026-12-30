import { useEffect, useMemo, useState } from 'react';
import { apiFetch, getApiBase, getAuthContext } from '../../lib/apiClient.js';
import { reconcileProgress, preferences, readHistory, readSettings, writeHistory } from './profileProgress.js';

function createStore(profileId) {
  const prefix = 'perch:' + (profileId ?? 'guest') + ':';
  const key = prefix + 'sync:' + getApiBase();
  let failed = false;
  function read(name) {
    try { return JSON.parse(localStorage.getItem(name)); }
    catch { failed = true; return null; }
  }
  // Leave pre-sync keys untouched as a recovery copy.
  const settings = read(prefix+'settings') || {};
  const legacy = { sight:writeHistory(read(prefix+'progress') || {}, preferences(settings)),
    audio:writeHistory(read(prefix+'progress.audio') || {}) };
  let state = read(key) || { current:legacy, base:legacy, settings };
  let running = false;
  const listeners = new Set();
  function persist(offline = false) {
    try { localStorage.setItem(key, JSON.stringify(state)); failed = false; }
    catch { failed = true; }
    listeners.forEach(fn => fn({ ...state, failed, offline }));
  }
  async function sync() {
    if (running || !profileId || !getAuthContext().token) return;
    running = true;
    try {
      for (;;) {
        const retry = !!state.pending;
        state.pending ??= { id:crypto.randomUUID(), current:state.current, base:state.base };
        persist();
        const sent = state.pending;
        const res = await apiFetch('/api/birdbrain/progress/', {
          auth:true, profileId, method:'POST', body:JSON.stringify(sent),
        });
        if (!res?.ok) throw new Error('Sync unavailable');
        const remote = await res.json();
        const again = retry || sent.current !== state.current;
        const merged = reconcileProgress(sent, remote, again);
        state.base = merged.base;
        if (!again) {
          state.current = merged.current;
          state.waitingForFacts = merged.waitingForFacts;
        }
        delete state.pending;
        persist();
        if (!again) break;
      }
    } catch { persist(true); }
    finally { running = false; }
  }
  function edit(patch) {
    state.current = { ...state.current, ...patch };
    persist();
    sync();
  }
  return {
    initial:{ ...state, failed }, sync,
    subscribe(fn) {
      listeners.add(fn);
      window.addEventListener('online', sync);
      window.addEventListener('focus', sync);
      sync();
      return () => {
        listeners.delete(fn);
        window.removeEventListener('online', sync);
        window.removeEventListener('focus', sync);
      };
    },
    saveSettings(next) {
      state.settings = next;
      edit({ sight:{ ...state.current.sight, ...preferences(next) } });
    },
    clear:() => edit({ sight:writeHistory({}, state.current.sight), audio:writeHistory({}, state.current.audio) }),
    saveRecords:records => edit({ sight:writeHistory(records, state.current.sight) }),
    saveEar:records => edit({ audio:writeHistory(records, state.current.audio) }),
  };
}

export function useProfileProgress(profileId) {
  const store = useMemo(() => createStore(profileId), [profileId]);
  const [state, set] = useState(store.initial);
  useEffect(() => store.subscribe(set), [store]);
  const { sight, audio } = state.current;
  const records = useMemo(() => readHistory(sight), [sight]);
  const earRecords = useMemo(() => readHistory(audio), [audio]);
  const settings = useMemo(() => ({ chime:'on', haptics:'on', autoplay:'off', ...state.settings, ...readSettings(sight) }), [state.settings,sight]);
  const syncLabel = !profileId || !getAuthContext().token || state.offline ? 'Saved on this device'
    : state.waitingForFacts ? 'Milestones saved on this device' : state.pending || state.base !== state.current ? 'Syncing profile…' : 'Synced to profile';
  return { ...store, syncLabel, settings, records, earRecords, failed:state.failed, offline:state.offline };
}
