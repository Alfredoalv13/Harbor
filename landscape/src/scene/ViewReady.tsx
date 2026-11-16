import { useEffect, useRef } from "react";
import { useFrame } from "@react-three/fiber";
import { useStore } from "../store";

/** Flags the view as ready once a few frames have rendered, so the first (shader-compiling) frame can hide behind a loader. */
export function ViewReady() {
  const n = useRef(0);
  const setReady = useStore((s) => s.setReady);
  useEffect(() => { n.current = 0; }, []);
  useFrame(() => {
    n.current++;
    if (n.current === 4) setReady(true);
  });
  return null;
}
