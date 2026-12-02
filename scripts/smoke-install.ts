// Gate: in a throwaway HOME, register ROOT as a directory marketplace, install every catalog plugin at
// user scope and assert `claude plugin list` shows each installed and enabled (default-off bundles: off
// after install, on after `plugin enable`), and each plugin's dependencies installed by its own install.
// Real ~/.claude untouched. Usage: smoke-install.ts [ROOT]
import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, realpathSync, writeSync } from "node:fs";
import { join, resolve } from "node:path";
import { kitRoot, run, tempDir } from "./lib/harness.ts";
import { isExecutable, which } from "./lib/which.ts";

const say = (s: string) => writeSync(1, `${s}\n`);
const ROOT = realpathSync(resolve(process.argv[2] ?? kitRoot()));
const claude = process.env.CLAUDE_BIN || which("claude") || "";
if (!isExecutable(claude)) { say("FAIL claude CLI not found (set CLAUDE_BIN)"); process.exit(1); }

const readJson = (f: string): any => { try { return JSON.parse(readFileSync(f, "utf8")); } catch { return undefined; } };
const mp = join(ROOT, ".claude-plugin", "marketplace.json");
const cat = readJson(mp);
const name: string | undefined = cat?.name;
const catalog: { name: string; source: unknown }[] = (cat?.plugins ?? []).filter((x: any) => typeof x.source === "string");
if (!name || catalog.length === 0) { say(`FAIL no relative-path plugins in ${mp}`); process.exit(1); }

const realHome = process.env.HOME ?? "";
// checksum or "absent", to prove the real config was not written
const snap = (f: string) => { try { return createHash("sha256").update(readFileSync(f)).digest("hex"); } catch { return "absent"; } };
const watched = ["plugins/known_marketplaces.json", "plugins/installed_plugins.json", "settings.json"].map((f) => join(realHome, ".claude", f));
const before = new Map(watched.map((f) => [f, snap(f)]));

const tmp = tempDir("ak-smoke");
mkdirSync(join(tmp, "home"));
mkdirSync(join(tmp, "tmp"));
// neutral cwd: run from inside the repo and its .claude/settings.json enabledPlugins leak into the sandbox
const cl = (...args: string[]) => {
  const r = run(claude, args, { cwd: tmp, input: "", env: {
    PATH: process.env.PATH ?? "", HOME: join(tmp, "home"), TMPDIR: join(tmp, "tmp"), LANG: "C.UTF-8", TERM: "dumb",
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC: "1", DISABLE_AUTOUPDATER: "1" } });
  return { ok: r.code === 0, out: (r.out + r.err).replace(/\n+$/, "") };
};

let bad = 0;
const fail = (m: string) => { bad++; say(`FAIL ${m}`); };
let r = cl("plugin", "marketplace", "add", ROOT);
if (!r.ok) fail(`marketplace add: ${r.out}`);
const parse = (s: string): any[] | undefined => { try { const v = JSON.parse(s); return Array.isArray(v) ? v : undefined; } catch { return undefined; } };
const off: string[] = [];
for (const { name: p, source } of catalog) {
  r = cl("plugin", "install", "--scope", "user", `${p}@${name}`);
  if (!r.ok) fail(`install ${p}@${name}: ${r.out}`);
  // each dependency arrives with the install itself (ak-core's promise: one install, the default set); ak-core is
  // first in the catalog, so its list is proven before an explicit install masks it
  const manifest = readJson(join(ROOT, source as string, ".claude-plugin", "plugin.json"));
  const deps: string[] = manifest?.dependencies ?? [];
  const now = deps.length ? parse(cl("plugin", "list", "--json").out) ?? [] : [];
  for (const d of deps) if (!now.some((x) => x.id === d)) fail(`${d} not installed by ${p}@${name}`);
  if (String(manifest?.defaultEnabled) === "false") off.push(p);
}
let list = cl("plugin", "list", "--json").out;
for (const p of off) {
  if (parse(list)?.some((x) => x.id === `${p}@${name}` && x.enabled === true)) fail(`${p}@${name} has defaultEnabled false but is enabled right after install`);
  r = cl("plugin", "enable", "--scope", "user", `${p}@${name}`);
  if (!r.ok) fail(`enable ${p}@${name}: ${r.out}`);
}
if (off.length) list = cl("plugin", "list", "--json").out;
const rows = parse(list);
if (!rows) fail(`plugin list --json did not return an array: ${list.slice(0, 300)}`);
else {
  for (const { name: p } of catalog) {
    const row = rows.find((x) => x.id === `${p}@${name}`);
    if (!row) fail(`${p}@${name} not listed`);
    else if (!(row.enabled === true && row.scope === "user")) fail(`${p}@${name} listed but not enabled at user scope: ${JSON.stringify(row)}`);
    else say(`PASS ${p}@${name} installed, enabled, user scope`);
  }
}
if (snap(join(tmp, "home", ".claude", "plugins", "installed_plugins.json")) === "absent") fail("no installed_plugins.json in the temp HOME");
for (const f of watched) if (snap(f) !== before.get(f)) fail(`real config changed: ${f}`);
say(`smoke-install: ${catalog.length} plugin(s) in catalog, ${bad} failure(s)`);
process.exit(bad === 0 ? 0 : 1);
