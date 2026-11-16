import Scene from "./scene/Scene";
import { BadgeLayer } from "./ui/Badges";
import { Overlay } from "./ui/Overlay";
import { Loader } from "./ui/Loader";
import { Workspace } from "./ui/Workspace";
import { Wizard } from "./ui/Wizard";

export function App() {
  return (
    <>
      <Scene />
      <BadgeLayer />
      <Overlay />
      <Loader />
      <Workspace />
      <Wizard />
    </>
  );
}
