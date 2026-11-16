import { Component, ReactNode } from "react";

// Keeps one broken view from taking the whole canvas down; logs the real error message.
export class Boundary extends Component<{ children: ReactNode; name: string }, { err: string | null }> {
  state = { err: null as string | null };
  static getDerivedStateFromError(e: Error) { return { err: e.message }; }
  componentDidCatch(e: Error) { console.warn("[view:" + this.props.name + "] " + e.message + "\n" + (e.stack ?? "").split("\n").slice(0, 4).join("\n")); }
  render() { return this.state.err ? null : this.props.children; }
}
