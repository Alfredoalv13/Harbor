import * as THREE from "three";

// Shared materials so day/night drives them in one place (pattern taken from the village prototype lib/shared.ts).
export const windowMat = new THREE.MeshStandardMaterial({
  color: "#8fb7d9", emissive: "#ffc978", emissiveIntensity: 0, roughness: 0.25, metalness: 0.1,
});
export const lampMat = new THREE.MeshStandardMaterial({
  color: "#fff2c9", emissive: "#ffd98a", emissiveIntensity: 0.4,
});

export const MAX_ISLANDS = 48;

// Open-sea water shader. Adapted from the village prototype: instead of one square island edge, the shallow
// turquoise halo and the foam ring follow every island (uIslands = x, z, radius per island).
export const waterMat = new THREE.ShaderMaterial({
  uniforms: {
    uTime: { value: 0 },
    uShallow: { value: new THREE.Color("#8fe6e6") },
    uDeep: { value: new THREE.Color("#2a6fb8") },
    uFog: { value: new THREE.Color("#bde6ff") },
    uBright: { value: 1 },
    uRect: { value: new THREE.Vector4(0, 0, 0, 0) },
    uRectC: { value: new THREE.Vector2(0, 0) },
    uIslands: { value: Array.from({ length: MAX_ISLANDS }, () => new THREE.Vector3(0, 0, 0)) },
  },
  vertexShader: /* glsl */ `
    varying vec3 vWorld;
    void main() {
      vec4 w = modelMatrix * vec4(position, 1.0);
      vWorld = w.xyz;
      gl_Position = projectionMatrix * viewMatrix * w;
    }
  `,
  fragmentShader: /* glsl */ `
    uniform float uTime; uniform vec3 uShallow; uniform vec3 uDeep; uniform vec3 uFog; uniform float uBright;
    uniform vec3 uIslands[${MAX_ISLANDS}]; uniform vec4 uRect; uniform vec2 uRectC;
    varying vec3 vWorld;
    void main() {
      float md = 1e5;
      for (int i = 0; i < ${MAX_ISLANDS}; i++) {
        vec3 isl = uIslands[i];
        if (isl.z > 0.0) md = min(md, length(vWorld.xz - isl.xy) - isl.z);
      }
      if (uRect.w > 0.5) {
        vec2 q = abs(vWorld.xz - uRectC) - uRect.xy;
        md = min(md, max(q.x, q.y));
      }
      float depth = smoothstep(0.0, 26.0, md);
      vec3 col = mix(uShallow, uDeep, depth);
      float w1 = sin(vWorld.x * 0.35 + uTime * 0.6) * sin(vWorld.z * 0.42 - uTime * 0.5);
      float w2 = sin(vWorld.x * 0.8 - uTime * 0.9 + vWorld.z * 0.3) * sin(vWorld.z * 0.7 + uTime * 0.7);
      float ripple = w1 * 0.5 + w2 * 0.5;
      col += smoothstep(0.35, 0.8, ripple) * 0.12 * (1.0 - depth * 0.6);
      col += pow(max(ripple, 0.0), 6.0) * 0.18;
      float foam = (1.0 - smoothstep(0.0, 2.6, md)) * (0.55 + 0.45 * sin(uTime * 1.4 + vWorld.x * 0.6 + vWorld.z * 0.6));
      col = mix(col, vec3(1.0), clamp(foam, 0.0, 0.85));
      col *= uBright;
      float dist = length(vWorld.xz);
      col = mix(col, uFog, smoothstep(170.0, 420.0, dist));
      if (any(isnan(col)) || any(isinf(col))) col = uFog;
      gl_FragColor = vec4(clamp(col, 0.0, 4.0), 1.0);
    }
  `,
});
