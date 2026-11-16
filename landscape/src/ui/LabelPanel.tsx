import { DEFAULT_LABELS, LabelMode, LabelShape, LabelStyle, LabelTint } from "../labels";
import { useStore } from "../store";

function Seg<T extends string>({ value, options, onPick, label }: { value: T; options: [T, string][]; onPick: (v: T) => void; label: string }) {
  return (
    <div className="seg" role="group" aria-label={label}>
      {options.map(([v, t]) => <button key={v} aria-pressed={value === v} onClick={() => onPick(v)}>{t}</button>)}
    </div>
  );
}

/** Label look and legibility controls. Changes apply live and are remembered. */
export function LabelPanel({ onClose }: { onClose: () => void }) {
  const L = useStore((s) => s.labels);
  const set = useStore((s) => s.setLabels);
  return (
    <div className="box lpanel" role="dialog" aria-label="Label appearance">
      <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
        <h3>LABELS</h3>
        <button className="act" onClick={onClose} style={{ padding: "3px 10px" }}>Done</button>
      </div>
      <div className="lp-row"><span>Show</span>
        <Seg<LabelMode> label="Which labels" value={L.mode} onPick={(mode) => set({ mode })} options={[["smart", "Smart"], ["all", "All"], ["attention", "Needs you"], ["selected", "Selected"], ["off", "Off"]]} /></div>
      <div className="lp-row"><span>Style</span>
        <Seg<LabelStyle> label="Style" value={L.style} onPick={(style) => set({ style })} options={[["glass", "Frosted glass"], ["solid", "Solid"], ["outline", "Outline"], ["plain", "Text only"]]} /></div>
      <div className="lp-row"><span>Tint</span>
        <Seg<LabelTint> label="Tint" value={L.tint} onPick={(tint) => set({ tint })} options={[["dark", "Dark"], ["light", "Light"], ["amber", "Amber"], ["kind", "By kind"]]} /></div>
      <div className="lp-row"><span>Shape</span>
        <Seg<LabelShape> label="Shape" value={L.shape} onPick={(shape) => set({ shape })} options={[["pill", "Pill"], ["rounded", "Rounded"], ["square", "Square"]]} /></div>
      <div className="lp-row"><label htmlFor="lp-size">Text size {L.size}px</label><input id="lp-size" type="range" min={10} max={26} step={1} value={L.size} onChange={(e) => set({ size: +e.target.value })} /></div>
      <div className="lp-row"><label htmlFor="lp-h">Height {L.height.toFixed(1)}</label><input id="lp-h" type="range" min={-2} max={10} step={0.5} value={L.height} onChange={(e) => set({ height: +e.target.value })} /></div>
      <div className="lp-row"><label htmlFor="lp-o">Opacity {Math.round(L.opacity * 100)}%</label><input id="lp-o" type="range" min={0.15} max={1} step={0.05} value={L.opacity} onChange={(e) => set({ opacity: +e.target.value })} /></div>
      <div className="lp-row"><label htmlFor="lp-b">Frost blur {L.blur}px</label><input id="lp-b" type="range" min={0} max={30} step={1} value={L.blur} onChange={(e) => set({ blur: +e.target.value })} /></div>
      <div className="lp-row"><label htmlFor="lp-i">Icons</label><input id="lp-i" type="checkbox" checked={L.icons} onChange={(e) => set({ icons: e.target.checked })} /></div>
      <div className="lp-row"><label htmlFor="lp-d">Shrink with distance</label><input id="lp-d" type="checkbox" checked={L.depthScale} onChange={(e) => set({ depthScale: e.target.checked })} /></div>
      <div className="lp-row"><label htmlFor="lp-c">High contrast</label><input id="lp-c" type="checkbox" checked={L.contrast} onChange={(e) => set({ contrast: e.target.checked })} /></div>
      <button className="act" onClick={() => set(DEFAULT_LABELS)}>Reset to defaults</button>
    </div>
  );
}
