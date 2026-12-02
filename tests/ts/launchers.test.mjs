// The hooks launcher (hooks/main.mjs) and the bin launcher (bin/<name>) on a Node.js older than 24: one stderr line
// naming the requirement and exit 1, never a SyntaxError (a fail-closed guard blocks with that line as its reason).
// The old Node is simulated: a preload sets process.versions.node before the launcher runs.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../../", import.meta.url)); // .pathname is /C:/... on Windows
const asNode = (v) => `data:text/javascript,Object.defineProperty(process.versions,"node",{value:"${v}"})`;
const launch = (file, v, ...args) =>
  spawnSync(process.execPath, ["--import", asNode(v), `${root}${file}`, ...args], { input: "{}", encoding: "utf8" });

for (const file of ["plugins/ak-guard/hooks/main.mjs", "plugins/ak-quality/bin/ak-config"]) {
  test(`${file} on Node 20 says Node.js >= 24 is needed and exits 1`, () => {
    const r = launch(file, "20.11.1", "PreToolUse", "block-sensitive-files");
    assert.equal(r.status, 1);
    assert.equal(r.stdout, "");
    assert.equal(r.stderr, "agent-kit needs Node.js >= 24 (found 20.11.1): install it; ak-doctor names the fix\n");
  });

  test(`${file} on Node 24 runs`, () => {
    assert.equal(launch(file, "24.0.0", "PreToolUse", "block-sensitive-files").stderr.includes("needs Node.js"), false);
  });

  test(`${file} imports no named export Node < 24 may lack (a link-time SyntaxError)`, () => {
    assert.doesNotMatch(readFileSync(`${root}${file}`, "utf8"), /import\s*\{[^}]*\}\s*from\s*"node:module"|\{[^}]*enableCompileCache[^}]*\}\s*=\s*require/);
  });
}
