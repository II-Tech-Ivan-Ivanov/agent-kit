// ak-switch: lists or sets the per-user agent-kit hook switches from a terminal (/config is the in-session menu).
// The registry is each installed kit plugin's userConfig; values are read and saved only through
// `claude plugin configure` (pluginConfigs).
// Usage: ak-switch                list: "<id>  on|off  user|default  <title> (<plugin>)", plus env overrides
//        ak-switch <id> on|off    save the per-user value (every project)
import * as fs from "node:fs";
import { git, onPath, run, shellPwd, truthy } from "../lib.ts";
import { CFG_DIR, INSTALLED, out } from "./_kit-common.ts";

const MKT = "agent-kit";
const top = git(["rev-parse", "--show-toplevel"]);
const ROOT = top.status === 0 ? top.stdout.replace(/\n+$/, "") : shellPwd();
const stop = (m: string, code: number): never => {
  out(`${m}\n`);
  process.exit(code);
};
if (!onPath("claude")) stop("ak-switch: claude CLI not on PATH", 1);

const readJson = (p: string): unknown => {
  try {
    return JSON.parse(fs.readFileSync(p, "utf8"));
  } catch {
    return undefined;
  }
};
const isObj = (v: unknown): v is Record<string, unknown> => v !== null && typeof v === "object" && !Array.isArray(v);
const str = (v: unknown): string => (typeof v === "string" ? v : JSON.stringify(v ?? null)); // jq tostring
const userConfig = (p: string): unknown => {
  const m = readJson(`${p}/.claude-plugin/plugin.json`);
  return isObj(m) ? m.userConfig : undefined;
};

// plugins: [<plugin id>, <install path>] for each user-scope kit plugin whose manifest declares userConfig.
function plugins(): [string, string][] {
  const all = (readJson(INSTALLED) as { plugins?: unknown } | undefined)?.plugins;
  const found: [string, string][] = [];
  for (const [id, rows] of Object.entries(isObj(all) ? all : {})) {
    if (!id.endsWith(`@${MKT}`) || !Array.isArray(rows)) continue;
    for (const r of rows) {
      if (r?.scope !== "user") continue;
      const uc = userConfig(str(r.installPath));
      if (isObj(uc) && Object.keys(uc).length > 0) found.push([id, str(r.installPath)]);
    }
  }
  return found;
}

// envOverride(ID): "<value> in <where>" when a HOOK_* value outside the option wins (lib.ts hookSwitch: env first).
// Settings files first: inside a session their env values are in the process environment too.
function envOverride(id: string): string {
  for (const f of [`${ROOT}/.claude/settings.local.json`, `${ROOT}/.claude/settings.json`, `${CFG_DIR}/settings.json`]) {
    const env = (readJson(f) as { env?: unknown } | undefined)?.env;
    const v = isObj(env) ? env[id] : undefined;
    if (truthy(v) && str(v)) return `${str(v)} in ${f.startsWith(`${ROOT}/`) ? f.slice(ROOT.length + 1) : f} env`;
  }
  return process.env[id] ? `${process.env[id]} in the shell environment` : "";
}

const onoff = (v: string): string => (v === "true" ? "on" : v === "false" ? "off" : v);
const args = process.argv.slice(2);

if (args.length === 0) {
  let n = 0;
  for (const [id] of plugins()) {
    const r = run("claude", ["plugin", "configure", id, "--json"]);
    if (r.status !== 0) {
      out(`ak-switch: claude plugin configure ${id} --json failed\n`);
      continue;
    }
    const js = (() => {
      try {
        return JSON.parse(r.stdout) as Record<string, unknown>;
      } catch {
        return undefined;
      }
    })();
    const c = Array.isArray(js?.configured) ? js.configured : [];
    const i = isObj(js?.inputs) ? js.inputs : {};
    const schema = isObj(js?.schema) ? js.schema : {};
    for (const [key, s] of Object.entries(schema)) {
      if (!isObj(s) || s.type !== "boolean") continue;
      n++;
      const val = str(truthy(i[key]) ? i[key] : truthy(s.default) ? s.default : false);
      const src = c.includes(key) ? "user" : "default";
      const title = s.title === undefined || s.title === null ? "" : str(s.title);
      out(`${key.padEnd(30)} ${onoff(val).padEnd(3)}  ${src.padEnd(7)}  ${title} (${id.slice(0, id.lastIndexOf("@"))})\n`);
      const o = envOverride(key.toUpperCase());
      if (o) out(`  overridden: ${key.toUpperCase()}=${o}\n`);
    }
  }
  if (n === 0) stop(`ak-switch: no installed ${MKT} plugin declares switches (userConfig); update the kit with /kit-update`, 0);
  out("Change: /config (search a title; applies at once) or ak-switch <id> on|off (applies after /reload-plugins or in the next session).\n");
  out("A HOOK_* value in a settings env block wins over the option for that project.\n");
  process.exit(0);
}

const usage = "usage: ak-switch [<id> on|off]";
if (args.length !== 2) stop(usage, 2);
const [key, want] = args;
const val = want === "on" || want === "true" ? "true" : want === "off" || want === "false" ? "false" : stop(usage, 2);
if (!/^[a-z][a-z0-9_]*$/.test(key)) stop(`ak-switch: '${key}' is not a switch id (ak-switch lists them)`, 2);
let owner = "";
for (const [id, p] of plugins()) {
  const uc = userConfig(p);
  if (isObj(uc) && isObj(uc[key]) && uc[key].type === "boolean") owner = id;
}
if (!owner) stop(`ak-switch: no installed ${MKT} plugin has the switch '${key}' (ak-switch lists them)`, 2);
const r = run("claude", ["plugin", "configure", owner, "--values-stdin"], { input: `${JSON.stringify({ [key]: val })}\n` });
if (r.status !== 0) {
  // shortcut: stdout then stderr, not interleaved; the failing claude call's last line is its stderr message.
  stop(`ak-switch: saving ${key} failed: ${(r.stdout + r.stderr).replace(/\n+$/, "").split("\n").pop()}`, 1);
}
out(`${key}: ${onoff(val)} for every project (${owner}). Applies after /reload-plugins or in the next session.\n`);
const o = envOverride(key.toUpperCase());
if (o) out(`Note: ${key.toUpperCase()}=${o} wins over this; remove it there to use the option.\n`);
