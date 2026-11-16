import { layoutState } from "../layout";
import { useOffIds, useStore } from "../store";
import { AppData, assignDistricts, toApp } from "./village";

interface VillageState {
  apps: AppData[];
  selectedId: string | null;
  hoveredId: string | null;
  lastDeploy: Record<string, number>;
  lastCommit: Record<string, number>;
  select: (id: string | null) => void;
  hover: (id: string | null) => void;
}
const EMPTY: Record<string, number> = {};

let cache: { ver: number; apps: AppData[] } = { ver: -1, apps: [] };
/** The visible projects as village apps, with districts assigned for exactly this set. */
export function currentApps(): AppData[] {
  if (cache.ver !== layoutState.version) {
    const d = assignDistricts(layoutState.visible);
    cache = { ver: layoutState.version, apps: layoutState.visible.map((p) => toApp(p, d.get(p.id))) };
  }
  return cache.apps;
}

// Adapter so the village prototype components keep their `useVillage` selectors while reading Harbor state.
export function useVillage<T>(sel: (s: VillageState) => T): T {
  useOffIds(); // re-render when the visible set changes
  const selectedId = useStore((s) => s.selectedId);
  const hoveredId = useStore((s) => s.hoveredId);
  const select = useStore((s) => s.select);
  const hover = useStore((s) => s.hover);
  return sel({ apps: currentApps(), selectedId, hoveredId, lastDeploy: EMPTY, lastCommit: EMPTY, select, hover });
}
