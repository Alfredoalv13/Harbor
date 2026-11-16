import { GLYPHS, GlyphKey } from "../data";

const INK = "#0b141d";

/** Attention glyphs. One icon per thing that needs the user; same set in every view. */
export function GlyphIcon({ k, size }: { k: GlyphKey; size?: number }) {
  const col = GLYPHS[k].color;
  return (
    <svg viewBox="0 0 128 128" width={size ?? "100%"} height={size ?? "100%"} role="img" aria-label={GLYPHS[k].label}>
      <circle cx="64" cy="64" r="60" fill={INK} />
      <circle cx="64" cy="64" r="54" fill={col} />
      <g stroke={INK} fill="none" strokeWidth="9" strokeLinecap="round" strokeLinejoin="round">
        {k === "claude" && (
          <>
            <path d="M34 40H94Q100 40 100 46V76Q100 82 94 82H62L44 98L46 82H34Q28 82 28 76V46Q28 40 34 40Z" />
            <g fill={INK} stroke="none"><circle cx="46" cy="61" r="5" /><circle cx="64" cy="61" r="5" /><circle cx="82" cy="61" r="5" /></g>
          </>
        )}
        {k === "tasks" && (
          <g strokeWidth="7">
            {[40, 62, 84].map((y) => (
              <g key={y}><path d={`M34 ${y}L40 ${y + 6}L50 ${y - 6}`} /><path d={`M60 ${y}H96`} /></g>
            ))}
          </g>
        )}
        {k === "pr" && (
          <g strokeWidth="8">
            <circle cx="42" cy="36" r="8" /><circle cx="42" cy="94" r="8" /><path d="M42 44V86" />
            <circle cx="88" cy="94" r="8" /><path d="M88 86V54Q88 46 78 46H66" /><path d="M74 34L62 46L74 58" />
          </g>
        )}
        {k === "ci" && <path d="M72 24L40 70H62L54 104L90 56H68Z" fill={INK} />}
        {k === "dirty" && (
          <g>
            <g transform="translate(64 64) rotate(-45)" fill={INK} stroke="none">
              <rect x="-9" y="-40" width="18" height="56" /><path d="M-9 18H9L0 36Z" />
            </g>
            <path d="M34 100H60" strokeWidth="7" />
          </g>
        )}
        {k === "stale" && <text x="64" y="82" textAnchor="middle" fontSize="54" fontWeight="800" fill={INK} stroke="none" fontFamily="sans-serif">Zz</text>}
      </g>
    </svg>
  );
}
