import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { compileNative } from "../../../scripts/build/native-javascript.mjs";

const panel = new URL("./PackageSources/html_ui/InGamePanels/AeroScienceP01Radar/", import.meta.url);
const digest = contents => createHash("sha256").update(contents).digest("hex");
const files = ["RadarSession.js", "Research.js"].map(name => {
  const source = readFileSync(new URL(name, panel), "utf8");
  const compiled = compileNative(source, name);
  return { name, sourceSha256: digest(source), compiledSha256: digest(compiled) };
});

console.log(JSON.stringify({ target: "ES2017", files }, null, 2));
