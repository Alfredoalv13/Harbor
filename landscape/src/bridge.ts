import { GLYPH_KEYS, GlyphKey, PROJECTS, replaceProjects } from "./data";
import { ViewId, clock, useStore } from "./store";
import { labelVars } from "./labels";

/*
 * Bridge for the native Mac shell (WKWebView). When the page runs inside the app it hides its own web UI
 * (`html.embed`), posts state to Swift through `webkit.messageHandlers.hb`, and exposes `window.hb` so Swift
 * can drive the scene: hb.setView('port'), hb.select('sprout'), hb.setHour(21), hb.setFilter('pr', false) ...
 */
type Handler = { postMessage: (m: unknown) => void };
const w = window as unknown as { webkit?: { messageHandlers?: { hb?: Handler } }; hb?: unknown };
const native = w.webkit?.messageHandlers?.hb;
const embed = !!native || new URLSearchParams(location.search).has("embed");

if (embed) document.documentElement.classList.add("embed");
function applyLabelVars() {
  const L = useStore.getState().labels, r = document.documentElement;
  Object.entries(labelVars(L)).forEach(([k, v]) => r.style.setProperty(k, v));
  r.dataset.lstyle = L.style;
}
applyLabelVars();

export const postNative = (m: unknown) => { try { native?.postMessage(m); } catch { /* not in the app */ } };
export const inApp = !!native;
const post = (m: unknown) => { try { native?.postMessage(m); } catch { /* not in the app */ } };

w.hb = {
  setView: (v: ViewId) => useStore.getState().setView(v),
  select: (id: string | null) => useStore.getState().select(id),
  setHour: (h: number) => useStore.getState().setHour(h),
  setAuto: (on: boolean) => useStore.getState().set("auto", on),
  setOrbit: (on: boolean) => useStore.getState().set("orbit", on),
  setFx: (on: boolean) => useStore.getState().set("fx", on),
  setFilter: (k: GlyphKey, on: boolean) => { if (GLYPH_KEYS.includes(k) && useStore.getState().filter[k] !== on) useStore.getState().toggleGlyph(k); },
  home: () => useStore.getState().goHome(),
  setLabels: (p: Record<string, unknown>) => { useStore.getState().setLabels(p); applyLabelVars(); },
  camera: (px: number, py: number, pz: number, tx: number, ty: number, tz: number) => {
    const w2 = window as unknown as { __cam?: { position: { set: (x: number, y: number, z: number) => void } }; __ctl?: { target: { set: (x: number, y: number, z: number) => void }; update: () => void } };
    w2.__cam?.position.set(px, py, pz); w2.__ctl?.target.set(tx, ty, tz); w2.__ctl?.update();
  },
  hide: (id: string) => useStore.getState().hide(id),
  unhide: (id: string) => useStore.getState().unhide(id),
  remove: (id: string) => useStore.getState().remove(id),
  restore: (id: string) => useStore.getState().restore(id),
  addNode: (projectId: string, text: string, kind?: string, extra?: Record<string, unknown>) => useStore.getState().addNode(projectId, text, (kind as never) ?? "task", undefined, extra as never),
  setNode: (id: string, patch: Record<string, unknown>) => useStore.getState().setNode(id, patch as never),
  deleteNode: (id: string) => useStore.getState().deleteNode(id),
  setQuery: (q: string) => useStore.getState().setQuery(q),
  openProject: (id: string, tab?: string) => useStore.getState().openProject(id, tab as never),
  openScreen: (k: "cards" | "connections") => useStore.getState().openScreen(k),
  closeScreen: () => useStore.getState().closeScreen(),
  setSources: (s: Record<string, { status: string; detail: string }>) => useStore.getState().setSources(s as never),
  setConfig: (c: Record<string, unknown>) => useStore.getState().setConfig(c as never),
  testResult: (id: string, ok: boolean, message: string) => useStore.getState().setTest(id as never, { ok, message }),
  openWizard: (step?: string) => useStore.getState().openWizard(step),
  setProjects: (list: unknown) => { replaceProjects(list); const st = useStore.getState(); st.setMetrics(Object.values(st.metrics)); st.bumpProjects(); },
  setMetrics: (m: unknown[]) => useStore.getState().setMetrics(m as never),
  setKeys: (k: string[]) => useStore.getState().setKeys(k as never),
  projects: () => PROJECTS,
};

post({ type: "ready", mapping: useStore.getState().mapping, projects: PROJECTS, view: useStore.getState().view, hidden: useStore.getState().hidden, removed: useStore.getState().removed, nodes: useStore.getState().nodes });
useStore.subscribe((s, prev) => {
  if (s.nodes !== prev.nodes) post({ type: "nodes", nodes: s.nodes });
  if (s.hidden !== prev.hidden || s.removed !== prev.removed) post({ type: "visibility", hidden: s.hidden, removed: s.removed });
  if (s.projectsTick !== prev.projectsTick) post({ type: "projects", projects: PROJECTS });
  if (!!s.wizard !== !!prev.wizard) post({ type: "wizard", open: !!s.wizard });
  if (s.mapping !== prev.mapping) post({ type: "mapping", mapping: s.mapping });
  if (s.screen !== prev.screen) post({ type: "screen", screen: s.screen });
  if (s.selectedId !== prev.selectedId) post({ type: "select", id: s.selectedId });
  if (s.view !== prev.view) post({ type: "view", view: s.view });
  if (s.ready !== prev.ready) post({ type: "sceneReady", ready: s.ready });
  if (s.view !== prev.view || s.ready !== prev.ready || s.homeTick !== prev.homeTick) post({ type: "log", msg: `view=${s.view} ready=${s.ready} homeTick=${s.homeTick} sel=${s.selectedId} t=${(performance.now() / 1000).toFixed(2)}` });
});
void clock;
