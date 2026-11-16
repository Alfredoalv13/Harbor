# Choosing a license: MIT vs Apache-2.0

**Recommendation: MIT.** It is already applied in `LICENSE`.

| | MIT | Apache-2.0 |
|---|---|---|
| Length and clarity | One short paragraph; everyone understands it | Longer; needs a NOTICE file and per-file headers by convention |
| Commercial use, forks, closed-source derivatives | Allowed | Allowed |
| Patent grant | Not explicit | Explicit grant from every contributor, plus termination if someone sues over patents |
| Attribution | Keep the copyright and license text | Same, plus state changes and keep NOTICE |
| Contributor friction | Lowest | Slightly higher |
| Typical for | Small tools, indie apps, front-end and Swift packages | Larger projects with corporate contributors |

**Why MIT fits Harbor:** it is a solo-builder desktop tool with no patented technique at its core. The goal is maximum adoption and easy forking, and MIT is the most familiar license for that. Its dependencies (React, three.js, react-three-fiber, drei, zustand, Vite) are all MIT as well, so there is no license mixing to explain.

**When to switch to Apache-2.0 instead:** if you expect companies to contribute and you want an explicit patent grant and a defence against patent claims from contributors. Switching later is easy while the project has few outside contributors; it gets harder once many people hold copyright.

**Before publishing:** replace "Harbor contributors" in `LICENSE` with your legal name or organisation if you want a named copyright holder. Third-party fonts and icons: the project uses system fonts and a generated placeholder icon, so there is nothing to attribute beyond npm and Swift dependencies (`landscape/package-lock.json`).
