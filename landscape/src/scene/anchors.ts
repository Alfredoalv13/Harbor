import * as THREE from "three";

// World-space anchors for in-scene badges, and the DOM nodes that follow them.
// Badges are plain DOM positioned by LabelProjector each frame (the village prototype does the same instead of drei <Html>,
// which logs React root-unmount errors under React 19).
export const anchors: Record<string, THREE.Vector3> = {};
export const badgeEls = new Map<string, HTMLElement>();
