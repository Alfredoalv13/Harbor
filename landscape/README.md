# Harbor Landscape

3D portfolio view, built on the the village prototype engine (React Three Fiber, drei, postprocessing, zustand, three 0.186).
Vite instead of Next so the built bundle can load inside a WKWebView (docs/ARCHITECTURE.md, stack path C).

```bash
cd landscape
npm install
npm run dev      # http://127.0.0.1:5173
npm run build    # type-check + production bundle in dist/
```

Ported from `the village prototype`: atmosphere and day/night (`scene/Atmosphere.tsx`), water shader
(`scene/shared.ts`, now with foam and shallows around every island), post-processing chain (`scene/Scene.tsx`),
DOM label projection instead of drei `<Html>` (`scene/LabelProjector.tsx`), chimney smoke.

Views (all five share `src/data.ts`, sample data; see docs/PROTOCOLS.md P6): `scene/Island.tsx` (Archipelago), `Town.tsx` (traffic, street lamps, fountain),
`City.tsx` (always-night neon towers, flying cars), `Metro.tsx` (stations, moving trains, flat daylight), `Port.tsx` (container yards, gantry cranes, ships).
Shared: `parts.tsx` (click/hover/selection wrapper), `LabelProjector.tsx` + `ui/Badges.tsx` (attention icons).

Notes: the first load of a heavy view can take a few seconds to compile shaders (blank canvas until then). Keys under one parent must be unique
(a duplicate key broke view switching once).
Pin react 19.2.8 and @react-three/fiber 9.8.1: react 19.3 with fiber 9.8.2 blanked the scene.

## Native Mac shell
`mac/Harbor` is a SwiftUI app (Swift Package, macOS 14+) that hosts this bundle in a WKWebView. The web UI hides itself
(`html.embed`), and SwiftUI provides the window, sidebar, filters, toolbar, time-of-day control and project inspector.
Swift and the scene talk through `src/bridge.ts` (`window.hb.*` in, `webkit.messageHandlers.hb` out).
```bash
cd landscape && npm run build
cd ../mac/Harbor && swift build && HB_DIST=../../landscape/dist .build/debug/Harbor
```
The bundle is served from `hb://app/` by a WKURLSchemeHandler, so no web server and no browser are involved.

## Debugging black frames
`src/sanitize.ts` replaces NaN/Infinity in every built-in material's output, because one bad pixel makes Bloom blank the whole frame.
To find a source of bad pixels, load the page with `?off=...` (flags: fx, bloom, tilt, vignette, tone, msaa, shadows, storm, traffic,
visitors, windmill, veg, harbor, lamps, roads, buildings, extras, deploy, smoke, crane, gable, windows, rbox, wall, pad, plinth, roof).
In the Mac app set `HB_QUERY='?off=bloom'`, `HB_VIEW=town`, `HB_ORBIT=1` and record with `screencapture -v -V 20`; the mean-luma
check is in the session notes (a frame below 70% of the median is a black frame).

## First run
`src/projects.generated.json` is private (paths and conversation excerpts) and is not committed. Create it with
`python3 -I tools/scan_projects.py --gh` from the repo root; `projects.generated.example.json` shows the shape (empty list).
