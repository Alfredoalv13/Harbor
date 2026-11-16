
import { useEffect, useMemo, useRef, useState } from "react";
import { useFrame } from "@react-three/fiber";
import { RoundedBox as DreiRoundedBox } from "@react-three/drei";
import * as THREE from "three";
import { useVillage } from "./useVillage";
import { AppData, DISTRICTS, levelOf, mulberry32, pick, slotTransform } from "./village";
import { lampMat, windowMat } from "../scene/shared";
import { DeployBurst, Smoke } from "./Life";
import { Storm } from "../scene/Island";
import { anchors } from "../scene/anchors";
import { useStore } from "../store";

const FH = 1.5; // floor height
/** Bevelled box built from ExtrudeGeometry. drei's RoundedBox on the animated wall groups produced NaN pixels that Bloom spread into black frames. */
function SafeBox({ w, h, d, r = 0.07, children, ...rest }: { w: number; h: number; d: number; r?: number; children?: React.ReactNode } & React.ComponentProps<"mesh">) {
  const geo = useMemo(() => {
    const s = new THREE.Shape();
    s.moveTo(-(w / 2 - r), -(d / 2 - r)); s.lineTo(w / 2 - r, -(d / 2 - r)); s.lineTo(w / 2 - r, d / 2 - r); s.lineTo(-(w / 2 - r), d / 2 - r); s.closePath();
    const g = new THREE.ExtrudeGeometry(s, { depth: h - 2 * r, bevelEnabled: true, bevelThickness: r, bevelSize: r, bevelSegments: 2, curveSegments: 4 });
    g.rotateX(-Math.PI / 2);          // shape plane -> floor, extrusion -> up
    g.translate(0, r - h / 2, 0);     // centre on the origin like RoundedBox
    g.computeVertexNormals();
    return g;
  }, [w, h, d, r]);
  return <mesh geometry={geo} {...rest}>{children}</mesh>;
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
function RoundedBox(props: any) {
  const off = new URLSearchParams(location.search).get("off")?.split(",") ?? [];
  if (off.includes("rbox") || (props.t && off.includes(props.t))) {
    const { args, position, castShadow, receiveShadow, children } = props;
    return <mesh position={position} castShadow={castShadow} receiveShadow={receiveShadow}><boxGeometry args={args} />{children}</mesh>;
  }
  return <DreiRoundedBox {...props} />;
}
const OFF = new Set((new URLSearchParams(location.search).get("off") ?? "").split(",")); // debug flags

function Gable({ w, d, h, color, ridgeX }: { w: number; d: number; h: number; color: string; ridgeX: boolean }) {
  if (OFF.has("gable")) return null;
  const geo = useMemo(() => {
    const span = ridgeX ? d : w;
    const len = ridgeX ? w : d;
    const o = 0.28;
    const s = new THREE.Shape();
    s.moveTo(-(span / 2 + o), 0);
    s.lineTo(span / 2 + o, 0);
    s.lineTo(0, h);
    s.closePath();
    const g = new THREE.ExtrudeGeometry(s, { depth: len + o * 2, bevelEnabled: false });
    g.translate(0, 0, -(len + o * 2) / 2);
    if (ridgeX) g.rotateY(Math.PI / 2);
    return g;
  }, [w, d, h, ridgeX]);
  useEffect(() => () => geo.dispose(), [geo]);
  return (
    <mesh geometry={geo} castShadow>
      <meshStandardMaterial color={color} flatShading roughness={0.85} />
    </mesh>
  );
}

function Windows({ w, d, floor }: { w: number; d: number; floor: number }) {
  if (OFF.has("windows")) return null;
  const front = floor === 0 ? [-w * 0.3, w * 0.3] : [-w * 0.3, 0, w * 0.3];
  const side = [-d * 0.22, d * 0.22];
  const y = FH * 0.58;
  return (
    <>
      {front.map((x) => (
        <mesh key={`f${x}`} position={[x, y, d / 2 + 0.02]} material={windowMat}>
          <planeGeometry args={[0.5, 0.7]} />
        </mesh>
      ))}
      {side.map((z) => (
        <group key={`s${z}`}>
          <mesh position={[w / 2 + 0.02, y, z]} rotation={[0, Math.PI / 2, 0]} material={windowMat}>
            <planeGeometry args={[0.5, 0.7]} />
          </mesh>
          <mesh position={[-w / 2 - 0.02, y, z]} rotation={[0, -Math.PI / 2, 0]} material={windowMat}>
            <planeGeometry args={[0.5, 0.7]} />
          </mesh>
        </group>
      ))}
    </>
  );
}

function Crane({ h }: { h: number }) {
  const arm = useRef<THREE.Group>(null);
  const hook = useRef<THREE.Mesh>(null);
  useFrame(({ clock }) => {
    const t = clock.elapsedTime;
    if (arm.current) arm.current.rotation.y = Math.sin(t * 0.9) * 1.2;
    if (hook.current) hook.current.position.y = -0.9 + Math.sin(t * 2.2) * 0.3;
  });
  const top = h + 1.8;
  return (
    <group>
      <mesh position={[0, top / 2, 0]} castShadow>
        <boxGeometry args={[0.18, top, 0.18]} />
        <meshStandardMaterial color="#f2b632" flatShading />
      </mesh>
      <group ref={arm} position={[0, top, 0]}>
        <mesh position={[0.9, 0, 0]} castShadow>
          <boxGeometry args={[2.4, 0.14, 0.14]} />
          <meshStandardMaterial color="#f2b632" flatShading />
        </mesh>
        <mesh ref={hook} position={[1.7, -0.9, 0]}>
          <boxGeometry args={[0.35, 0.3, 0.35]} />
          <meshStandardMaterial color="#c9503a" flatShading />
        </mesh>
        <mesh position={[1.7, -0.45, 0]}>
          <cylinderGeometry args={[0.015, 0.015, 0.9]} />
          <meshStandardMaterial color="#444" />
        </mesh>
      </group>
    </group>
  );
}

function Flag({ color, fast }: { color: string; fast: boolean }) {
  const flag = useRef<THREE.Mesh>(null);
  useFrame(({ clock }) => {
    if (flag.current) flag.current.rotation.y = Math.sin(clock.elapsedTime * (fast ? 7 : 3)) * 0.35;
  });
  return (
    <group>
      <mesh position={[0, 0.7, 0]}>
        <cylinderGeometry args={[0.03, 0.03, 1.4]} />
        <meshStandardMaterial color="#e8e8e8" />
      </mesh>
      <group position={[0, 1.2, 0]}>
        <mesh ref={flag} position={[0.28, 0, 0]}>
          <planeGeometry args={[0.56, 0.32]} />
          <meshStandardMaterial color={color} side={THREE.DoubleSide} />
        </mesh>
      </group>
    </group>
  );
}

export function Building({ app, index }: { app: AppData; index: number }) {
  const district = DISTRICTS[app.district];
  const level = levelOf(app);
  const { x, z, rot } = slotTransform(app.district, index);
  const first = useRef({ x, z, rot }).current;     // where it first appears; later moves glide
  const place = useRef<THREE.Group>(null);
  const extrasRot = useRef<THREE.Group>(null);
  const curRot = useRef(rot);
  const selected = useVillage((s) => s.selectedId === app.id);
  const hovered = useVillage((s) => s.hoveredId === app.id);
  const lastDeploy = useVillage((s) => s.lastDeploy[app.id]);
  const lastCommit = useVillage((s) => s.lastCommit[app.id]);
  const select = useVillage((s) => s.select);
  const hover = useVillage((s) => s.hover);

  const look = useMemo(() => {
    const r = mulberry32(app.seed);
    return {
      wall: pick(r, district.walls),
      roof: pick(r, district.roofs),
      ridgeX: r() > 0.5,
      flatRoof: district.style === "modern" && r() > 0.5,
      bw: 3.2 + r() * 0.5,
      bd: 3.2 + r() * 0.5,
      awning: pick(r, ["#e8554e", "#3f8fd2", "#f2b63d", "#4fb286"]),
      door: pick(r, ["#6e4429", "#2f5d62", "#8a3b3b", "#35557d"]),
    };
  }, [app.seed, district]);

  const w = Math.min(4.9, look.bw + (level - 1) * 0.3);
  const dp = Math.min(4.9, look.bd + (level - 1) * 0.25);
  const floors = level;
  const targetH = floors * FH;
  const roofH = 1.0 + w * 0.17;
  const roofTop = look.flatRoof ? 0.25 : roofH;

  const root = useRef<THREE.Group>(null);
  const roofGroup = useRef<THREE.Group>(null);
  const floorRefs = useRef<(THREE.Group | null)[]>([]);
  const hAnim = useRef(0.05);
  const ring = useRef<THREE.Mesh>(null);

  const P = app.project;
  const stale = P.staleDays > 30;
  const [workingTimer, setWorking] = useState(false);
  const working = workingTimer || P.tasks > 0;
  const [deployed, setDeployed] = useState(false);
  useEffect(() => {
    if (!lastCommit) return;
    setWorking(true);
    const t = setTimeout(() => setWorking(false), 9000);
    return () => clearTimeout(t);
  }, [lastCommit]);
  useEffect(() => {
    if (!lastDeploy) return;
    setDeployed(true);
    const t = setTimeout(() => setDeployed(false), 3500);
    return () => clearTimeout(t);
  }, [lastDeploy]);

  useFrame(({ clock }, dt) => {
    // glide to the plot this project has in the current layout
    const pg = place.current;
    if (pg) {
      const k = 1 - Math.exp(-dt * 3);
      pg.position.x += (x - pg.position.x) * k; pg.position.z += (z - pg.position.z) * k;
      let d = rot - curRot.current; while (d > Math.PI) d -= 2 * Math.PI; while (d < -Math.PI) d += 2 * Math.PI;
      curRot.current += d * k;
      if (root.current) root.current.rotation.y = curRot.current;
      if (extrasRot.current) extrasRot.current.rotation.y = curRot.current;
      const a = anchors[app.id]; if (a) { a.x = pg.position.x; a.z = pg.position.z; }
    }
    hAnim.current = THREE.MathUtils.damp(hAnim.current, targetH, 2.6, dt);
    const h = hAnim.current;
    for (let i = 0; i < floors; i++) {
      const g = floorRefs.current[i];
      if (g) g.scale.y = THREE.MathUtils.clamp((h - i * FH) / FH, 0.001, 1);
    }
    if (roofGroup.current) roofGroup.current.position.y = h + 0.26; // seated on the wall tops; AV used h, which put the roof slab's top face level with the wall tops and z-fought
    if (root.current) {
      const s = hovered || selected ? 1.04 : 1;
      root.current.scale.setScalar(THREE.MathUtils.damp(root.current.scale.x, s, 8, dt));
    }
    if (ring.current) {
      const m = ring.current.material as THREE.MeshBasicMaterial;
      m.opacity = 0.55 + Math.sin(clock.elapsedTime * 3) * 0.2;
    }
  });

  useEffect(() => {
    anchors[app.id] = new THREE.Vector3(first.x, targetH + roofTop + 3.4 + (P.ci === "fail" ? 2.6 : 0), first.z);
  }, [app.id, first, targetH, roofTop, P.ci]);

  const hasChimney = district.style === "timber" || district.style === "industrial" || level >= 3;
  const smokes = district.style === "timber" || district.style === "industrial";
  const wallUpper = useMemo(() => new THREE.Color(look.wall).offsetHSL(0, 0, 0.03).getStyle(), [look.wall]);

  return (
    <group
      ref={place}
      position={[first.x, 0, first.z]}
      onPointerOver={(e) => {
        e.stopPropagation();
        hover(app.id);
      }}
      onPointerOut={() => hover(null)}
      onClick={(e) => {
        e.stopPropagation();
        select(app.id);
      }}
      onDoubleClick={(e) => {
        e.stopPropagation();
        useStore.getState().openProject(app.id);
      }}
    >
      {/* plot pad (not rotated) */}
      <RoundedBox t="pad" args={[5.6, 0.12, 5.6]} radius={0.05} position={[0, 0.06, 0]} receiveShadow>
        <meshStandardMaterial color={district.pad} roughness={0.95} />
      </RoundedBox>

      {(selected || hovered) && (
        <mesh ref={ring} rotation={[-Math.PI / 2, 0, 0]} position={[0, 0.16, 0]}>
          <ringGeometry args={[3.0, 3.35, 48]} />
          <meshBasicMaterial color={selected ? "#fff6c2" : "#ffffff"} transparent opacity={0.6} />
        </mesh>
      )}

      <group ref={root} rotation={[0, first.rot, 0]}>
        {/* plinth */}
        <RoundedBox t="plinth" args={[w + 0.2, 0.2, dp + 0.2]} radius={0.04} position={[0, 0.2, 0]} castShadow receiveShadow>
          <meshStandardMaterial color={district.trim} roughness={0.8} />
        </RoundedBox>

        {Array.from({ length: floors }, (_, i) => (
          <group key={i} ref={(g) => { floorRefs.current[i] = g; }} position={[0, 0.3 + i * FH, 0]} scale={[1, 0.001, 1]}>
            <group position={[0, FH / 2 - 0.05, 0]}>
              <SafeBox w={w} h={FH} d={dp} r={0.07} castShadow receiveShadow>
                <meshStandardMaterial color={i === 0 ? look.wall : wallUpper} roughness={0.85} />
              </SafeBox>
              <group position={[0, -FH / 2, 0]}>
                <Windows w={w} d={dp} floor={i} />
              </group>
            </group>
          </group>
        ))}

        {/* door + steps */}
        <mesh position={[0, 0.95, dp / 2 + 0.03]} castShadow>
          <boxGeometry args={[0.8, 1.2, 0.08]} />
          <meshStandardMaterial color={look.door} />
        </mesh>
        <mesh position={[0, 0.34, dp / 2 + 0.3]} receiveShadow>
          <boxGeometry args={[1.3, 0.14, 0.55]} />
          <meshStandardMaterial color={district.trim} />
        </mesh>

        {district.style === "shop" && (
          <group position={[0, 1.95, dp / 2 + 0.38]} rotation={[0.38, 0, 0]}>
            {Array.from({ length: 6 }, (_, i) => (
              <mesh key={i} position={[(i - 2.5) * (w * 0.85) / 6, 0, 0]} castShadow>
                <boxGeometry args={[(w * 0.85) / 6, 0.07, 0.8]} />
                <meshStandardMaterial color={i % 2 ? "#ffffff" : look.awning} />
              </mesh>
            ))}
          </group>
        )}

        {/* roof assembly rides on top of the animated height */}
        <group ref={roofGroup} position={[0, 0.3, 0]}>
          {look.flatRoof ? (
            <>
              <RoundedBox t="roof" args={[w + 0.3, 0.25, dp + 0.3]} radius={0.05} position={[0, 0.125, 0]} castShadow>
                <meshStandardMaterial color={district.trim} />
              </RoundedBox>
              <mesh position={[-w * 0.2, 0.55, -dp * 0.15]} castShadow>
                <boxGeometry args={[0.9, 0.6, 0.9]} />
                <meshStandardMaterial color={look.roof} flatShading />
              </mesh>
            </>
          ) : (
            <Gable w={w} d={dp} h={roofH} color={look.roof} ridgeX={look.ridgeX} />
          )}

          {hasChimney && (
            <group position={[w * 0.28, look.flatRoof ? 0.25 : roofH * 0.45, -dp * 0.2]}>
              <mesh position={[0, 0.5, 0]} castShadow>
                <boxGeometry args={[0.5, 1.1, 0.5]} />
                <meshStandardMaterial color={district.style === "industrial" ? "#8a8f98" : "#9b5a3d"} flatShading />
              </mesh>
              {smokes && !OFF.has("smoke") && <Smoke position={[0, 1.1, 0]} />}
            </group>
          )}

          {level >= 4 && (
            <group position={[-w * 0.3, roofTop, 0]}>
              <Flag color={district.accent} fast={deployed} />
            </group>
          )}

          {level >= 5 && (
            <mesh position={[0, roofTop + (look.flatRoof ? 0.4 : 0.35), 0]}>
              <sphereGeometry args={[0.28, 12, 12]} />
              <meshStandardMaterial color="#fff2c9" emissive="#ffd34d" emissiveIntensity={2.5} />
            </mesh>
          )}
        </group>

        {level >= 2 && (
          <group position={[w / 2 + 0.6, 0, dp / 2 + 0.3]}>
            <mesh position={[0, 0.9, 0]} castShadow>
              <cylinderGeometry args={[0.05, 0.06, 1.8]} />
              <meshStandardMaterial color="#3a3f4a" />
            </mesh>
            <mesh position={[0, 1.85, 0]} material={lampMat}>
              <sphereGeometry args={[0.16, 10, 10]} />
            </mesh>
          </group>
        )}

        {working && !OFF.has("crane") && (
          <group position={[-w / 2 - 1.2, 0, -dp / 2 + 0.2]}>
            <Crane h={targetH} />
          </group>
        )}
      </group>

      {!OFF.has("extras") && (<>
      {/* Harbor attention props (not in the village prototype): what needs the user at this building */}
      <group ref={extrasRot} rotation={[0, first.rot, 0]}>
        {P.claude > 0 && (
          <group position={[-w / 2 - 0.7, 0, dp / 2 + 0.5]}>
            <mesh position={[0, 1.1, 0]} castShadow><cylinderGeometry args={[0.07, 0.09, 2.2]} /><meshStandardMaterial color="#e6edf2" /></mesh>
            {Array.from({ length: Math.min(P.claude, 4) }, (_, i) => (
              <mesh key={i} position={[0, 2.35 + i * 0.42, 0]} material={lampMat}><sphereGeometry args={[0.2, 10, 10]} /></mesh>
            ))}
          </group>
        )}
        {(P.prs ?? 0) > 0 && (
          <group position={[w / 2 + 0.9, 0, dp / 2 + 0.7]}><Flag color="#6ea8ff" fast={false} /></group>
        )}
        {P.ci === "fail" && (
          <>
            <mesh position={[0, 1.3, dp / 2 + 1.1]} castShadow><boxGeometry args={[0.07, 1.0, 0.07]} /><meshStandardMaterial color="#4a3a2a" /></mesh>
            <mesh position={[0, 1.9, dp / 2 + 1.1]} castShadow><boxGeometry args={[0.8, 0.8, 0.07]} /><meshStandardMaterial color="#ff6b5b" emissive="#ff3b2b" emissiveIntensity={0.7} /></mesh>
            <Storm y={targetH + roofTop + 2.6} />
          </>
        )}
        {P.dirty && [0, 1, 2].map((k) => (
          <mesh key={k} position={[w / 2 + 0.7 + (k % 2) * 0.1, 0.35 + k * 0.5, -dp / 2 - 0.2]} castShadow><boxGeometry args={[0.55, 0.5, 0.55]} /><meshStandardMaterial color="#b8895a" /></mesh>
        ))}
        {(P.mrr ?? 0) > 0 && <mesh position={[0, targetH + roofTop + 0.55, 0]} castShadow><sphereGeometry args={[0.32, 14, 12]} /><meshStandardMaterial color="#f6c945" emissive="#f6c945" emissiveIntensity={1.4} metalness={0.9} roughness={0.2} /></mesh>}
      </group>

      </>)}

      {!OFF.has("deploy") && <DeployBurst trigger={lastDeploy} height={targetH + 1} />}

    </group>
  );
}
