// Gate: every plugins/*/src/lib.ts is byte-identical to scripts/lib.canonical.ts, every plugins/*/hooks/main.mjs to
// scripts/hooks-main.canonical.mjs and the bin/<name> of every plugins/*/src/bin/<name>.ts (but ak-doctor's) to
// scripts/bin-launcher.canonical. Usage: node scripts/check-lib-identical.ts [ROOT]
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { basename, join, resolve } from "node:path";

const ROOT = resolve(process.argv[2] || join(import.meta.dirname, ".."));
let n = 0;
let bad = 0;
const rel = (f: string) => f.slice(ROOT.length + 1).replaceAll("\\", "/");
const plugins = existsSync(join(ROOT, "plugins")) ? readdirSync(join(ROOT, "plugins")).sort() : [];

function check(canon: string, copies: string[]): void {
  for (const f of copies) {
    if (!existsSync(f)) continue;
    n++;
    if (!existsSync(canon) || !statSync(canon).isFile()) { bad++; console.log(`FAIL ${rel(f)}: ${rel(canon)} missing`); continue; }
    if (readFileSync(canon).equals(readFileSync(f))) console.log(`PASS ${rel(f)}`);
    else { bad++; console.log(`FAIL ${rel(f)} differs from ${rel(canon)}`); }
  }
}
const per = (sub: string) => plugins.map((p) => join(ROOT, "plugins", p, sub));
check(join(ROOT, "scripts/lib.canonical.ts"), per("src/lib.ts"));
check(join(ROOT, "scripts/hooks-main.canonical.mjs"), per("hooks/main.mjs"));
// every TypeScript bin (src/bin/<name>.ts, not a _helper) runs through the shared launcher bin/<name>
const launchers: string[] = [];
for (const p of plugins) {
  const dir = join(ROOT, "plugins", p, "src/bin");
  if (!existsSync(dir)) continue;
  for (const name of readdirSync(dir).filter((x) => x.endsWith(".ts")).sort()) {
    // ak-doctor.ts runs from an sh preflight (bin/ak-doctor), not the launcher: the doctor must report a missing node
    if (name.startsWith("_") || name === "ak-doctor.ts") continue;
    const b = join(ROOT, "plugins", p, "bin", basename(name, ".ts"));
    if (existsSync(b) && statSync(b).isFile()) launchers.push(b);
    else { bad++; n++; console.log(`FAIL ${rel(join(dir, name))}: no launcher ${rel(b)}`); }
  }
}
check(join(ROOT, "scripts/bin-launcher.canonical"), launchers);
console.log(`check-lib-identical: ${n - bad} identical, ${bad} differ (${n} copies)`);
process.exit(bad === 0 ? 0 : 1);
