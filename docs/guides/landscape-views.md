# Landscape views: Archipelago, Container port, Small town

The **Landscape** section renders your whole portfolio as a 3D world. All three views use the same data, filters and time-of-day control, so you can switch freely.

## What it is for

A list of 40 projects is hard to scan. A landscape lets you answer "where should I look first?" in a second: size, colour, smoke and flags carry meaning, and you can orbit, zoom and click.

## The three views

### Archipelago
Each project is an **island** in one shared sea, clustered into groups by kind (mobile, Mac, web, content, experiments). Adding or removing a project never reshuffles the others. Use it as your default overview, to spot dormant clusters, and to see which kinds of work get your time.

### Container port
Projects are **container stacks** on a quay with gantry cranes and ships. It reads as a pipeline: what is loaded and shipping, what sits idle. Use it for release-oriented weeks.

### Small town
Projects are **buildings** in a village with streets, lamps and traffic. Attention props show what needs you at each building: smoke and signs for stale work, flags for open pull requests, lamps for unanswered Claude questions. Use it when you want a calm, readable "who needs me" view.

## Reading the scene

- **Size and level** grow with recent activity (commits, conversations).
- **Badges** (floating icons) show *needs you* signals: a question Claude is waiting on, a failing CI run, an open PR, uncommitted work, stale, tasks.
- **Time of day**: the toolbar slider moves the sun. Night makes lit windows and lamps easier to read.
- **Filters** hide or show signal types so you can look at one thing, for example only failing CI.
- Click a project to open the inspector; double-click or *Open* goes to its dashboard.

## How to get the most from it

- Keep project **kinds** accurate (Connections > Projects) because they decide the cluster.
- Use **hide** for things you want out of sight without deleting, and **remove** for things that are finished.
- Leave Landscape on a second display; it updates on every scan.

## Under the hood

The scenes are React + three.js (`landscape/`), bundled with Vite and shown in a `WKWebView` through a custom `hb://app/` scheme, so no server is involved. Swift talks to the scene through `landscape/src/bridge.ts`. To tweak a scene, run `npm run dev` in `landscape/`; it shows a fictional sample portfolio (`src/projects.sample.json`) unless you drop a scan in `src/projects.generated.json`.
