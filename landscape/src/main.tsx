import { createRoot } from "react-dom/client";
import "./sanitize";
import "./index.css";
import "./bridge";
import { App } from "./App";

createRoot(document.getElementById("root")!).render(<App />);
