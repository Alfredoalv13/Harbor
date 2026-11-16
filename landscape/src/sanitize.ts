import * as THREE from "three";

/*
 * Every built-in material ends with this chunk. A single NaN or Infinity pixel (from a degenerate normal, a zero-length
 * vector, a specular spike) would otherwise travel through Bloom's blur chain and turn the whole frame black for one
 * frame. Replacing bad values and capping the HDR range at the source removes that flicker for all materials at once.
 */
THREE.ShaderChunk.dithering_fragment = /* glsl */ `
#ifdef DITHERING
  gl_FragColor.rgb = dithering( gl_FragColor.rgb );
#endif
  if (any(isnan(gl_FragColor.rgb)) || any(isinf(gl_FragColor.rgb))) gl_FragColor.rgb = vec3(0.0);
  gl_FragColor.rgb = clamp(gl_FragColor.rgb, vec3(0.0), vec3(48.0));
  if (isnan(gl_FragColor.a)) gl_FragColor.a = 1.0;
`;
