import { useStore } from "../store";

const NAMES = { archi: "Archipelago", town: "Small town", port: "Container port" } as const;

export function Loader() {
  const ready = useStore((s) => s.ready);
  const view = useStore((s) => s.view);
  return (
    <div className={"loader" + (ready ? " done" : "")} role="status" aria-live="polite">
      <div className="loadbox"><span className="spin" aria-hidden="true" />Building the {NAMES[view]}</div>
    </div>
  );
}
