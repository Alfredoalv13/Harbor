import { Canvas } from "@react-three/fiber";
import { Bloom, EffectComposer, TiltShift2, ToneMapping, Vignette } from "@react-three/postprocessing";
import * as THREE from "three";
import { useStore, useVisible } from "../store";
import { Boundary } from "./Boundary";
import { ViewReady } from "./ViewReady";
import { Atmosphere } from "./Atmosphere";
import { Island } from "./Island";
import { LabelProjector } from "./LabelProjector";
import { Rig } from "./Rig";
import { Sea } from "./Sea";
import { Clouds, Islets } from "./Sky";
import { Port } from "./Port";
import { Town } from "./Town";

// Canvas setup mirrors the village prototype (fov 30, shadows, post-processing chain, no renderer tone mapping).
const OFF = new Set((new URLSearchParams(location.search).get("off") ?? "").split(",")); // debug: ?off=bloom,tilt,vignette,tone,msaa,shadows
export default function Scene() {
  const fx = useStore((s) => s.settings.fx) && !new URLSearchParams(location.search).get("off")?.split(",").includes("fx");
  const select = useStore((s) => s.select);
  const view = useStore((s) => s.view);
  const visible = useVisible();
  return (
    <div className="stage">
      <Canvas
        shadows={!OFF.has("shadows")}
        dpr={[1, 2]}
        camera={{ position: [64, 52, 64], fov: 30, near: 4, far: 900 }}
        gl={{ antialias: false, preserveDrawingBuffer: true, toneMapping: THREE.NoToneMapping }}
        onPointerMissed={() => select(null)}
      >
        <Atmosphere />
        <Rig />
        {(view === "archi" || view === "town" || view === "port") && <Sea />}
        <LabelProjector />
        <Boundary key={"v-" + view} name={view}>
          <ViewReady />
          {view === "archi" && <><Islets />{visible.map((p) => <Island key={p.id} p={p} />)}</>}
          {view === "town" && <Town />}
          {view === "port" && <Port />}
        </Boundary>
        {fx && (
          <EffectComposer key={"fx-" + view} multisampling={OFF.has("msaa") ? 0 : 4}>
            {!OFF.has("bloom") ? <Bloom mipmapBlur intensity={0.55} luminanceThreshold={0.9} luminanceSmoothing={0.2} /> : <></>}
            {!OFF.has("tilt") ? <TiltShift2 blur={0.1} taper={0.6} samples={8} /> : <></>}
            {!OFF.has("vignette") ? <Vignette offset={0.3} darkness={0.45} /> : <></>}
            {!OFF.has("tone") ? <ToneMapping /> : <></>}
          </EffectComposer>
        )}
      </Canvas>
    </div>
  );
}
