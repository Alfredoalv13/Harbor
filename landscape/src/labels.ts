// Label appearance preferences. Everything here is a plain setting so SwiftUI and the web panel can drive the same thing.
export type LabelMode = "smart" | "all" | "attention" | "selected" | "off";
export type LabelStyle = "glass" | "solid" | "outline" | "plain";
export type LabelTint = "dark" | "light" | "amber" | "kind";
export type LabelShape = "pill" | "rounded" | "square";

export interface LabelPrefs {
  mode: LabelMode;       // which labels are shown
  size: number;          // font size in px
  height: number;        // extra height above the project, in world units
  style: LabelStyle;
  tint: LabelTint;
  opacity: number;       // 0.2..1 background strength
  blur: number;          // px, glass only
  shape: LabelShape;
  icons: boolean;        // show the attention icons
  depthScale: boolean;   // labels shrink with distance
  contrast: boolean;     // high contrast text and borders
}

export const DEFAULT_LABELS: LabelPrefs = {
  mode: "smart", size: 14, height: 1, style: "glass", tint: "dark", opacity: 0.5, blur: 14, shape: "pill", icons: true, depthScale: true, contrast: false,
};

const KEY = "hb-label-prefs-v1";
export function loadLabels(): LabelPrefs {
  try { return { ...DEFAULT_LABELS, ...JSON.parse(localStorage.getItem(KEY) ?? "{}") }; } catch { return DEFAULT_LABELS; }
}
export function saveLabels(p: LabelPrefs) { try { localStorage.setItem(KEY, JSON.stringify(p)); } catch { /* private mode */ } }

const TINTS: Record<Exclude<LabelTint, "kind">, [number, number, number]> = { dark: [11, 20, 29], light: [244, 246, 248], amber: [245, 181, 68] };
export const isLightTint = (t: LabelTint) => t === "light" || t === "amber";

/** CSS variables for the current preferences, applied on the document root. */
export function labelVars(p: LabelPrefs): Record<string, string> {
  const rgb = p.tint === "kind" ? null : TINTS[p.tint];
  const light = isLightTint(p.tint);
  const text = p.contrast ? (light ? "#000000" : "#ffffff") : light ? "#0b141d" : "#ffffff";
  const op = p.contrast ? Math.max(p.opacity, 0.9) : p.opacity;
  return {
    "--lbl-size": p.size + "px",
    "--glyph": Math.round(p.size * 2.4) + "px",
    "--lbl-text": text,
    "--lbl-bg": rgb ? `rgba(${rgb[0]},${rgb[1]},${rgb[2]},${op})` : `color-mix(in srgb, var(--kind) ${Math.round(op * 100)}%, transparent)`,
    "--lbl-border": p.contrast ? (light ? "rgba(0,0,0,.9)" : "rgba(255,255,255,.95)") : light ? "rgba(0,0,0,.18)" : "rgba(255,255,255,.34)",
    "--lbl-blur": (p.style === "glass" ? p.blur : 0) + "px",
    "--lbl-radius": p.shape === "pill" ? "999px" : p.shape === "rounded" ? "12px" : "3px",
    "--lbl-shadow": p.style === "plain" ? (light ? "0 0 3px #fff, 0 0 6px #fff" : "0 0 3px #000, 0 0 8px #000, 0 1px 2px #000") : "none",
  };
}
