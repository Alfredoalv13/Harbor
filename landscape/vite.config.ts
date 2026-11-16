import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// base "./" so the built bundle also loads from a WKWebView file URL (see docs/ARCHITECTURE.md, stack path C).
export default defineConfig({ plugins: [react()], base: "./" });
