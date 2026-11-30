// ak-guard hook check config-protection (hooks/main.mjs PreToolUse config-protection)
// event: PreToolUse matcher: Edit|Write|NotebookEdit|Bash decisions: ask|pass fails: open
// writes: none network: none switch: HOOK_CONFIG_PROTECTION=off HOOK_CONFIG_PROTECTION_STRICT=on
// Asks before editing an existing protectedConfigs file; strict: any letter case, dangling symlinks, Bash writes, and HOOK_*, hook/plugin-off or kit config loosens.

import * as fs from "node:fs";
import {
  CS,
  Q,
  SP,
  TMP,
  U,
  abspath,
  akConfig,
  ask,
  at,
  bashLines,
  bashPaths,
  bashSrc,
  configDir,
  fsPath,
  git,
  globRe,
  grepE,
  homeDir,
  hookSwitch,
  normpath,
  realpath,
  scratch,
  shellPwd,
  text,
  truthy,
  type Payload,
  type Result,
} from "../lib.ts";

const WHY = "Only the user turns agent-kit guards off or loosens them; confirm this change is theirs.";
const isObj = (v: unknown): v is Record<string, unknown> => v !== null && typeof v === "object" && !Array.isArray(v);

// `$(cat f)`: the file's text with trailing newlines cut; "" when it is no regular file.
function cat(f: string): string {
  try {
    return fs.statSync(fsPath(f)).isFile() ? fs.readFileSync(fsPath(f), "utf8").replace(/\n+$/, "") : "";
  } catch {
    return "";
  }
}

// The file as it will be after this Edit or Write (jq's split/join over the current text); "" where jq errored.
function afterEdit(p: Payload, cur: string): string {
  const ti = p.tool_input;
  if (p.tool_name === "Write") return text(truthy(at(ti, "content")) ? at(ti, "content") : "");
  const o = truthy(at(ti, "old_string")) ? at(ti, "old_string") : "";
  const n = truthy(at(ti, "new_string")) ? at(ti, "new_string") : "";
  if (o === "") return cur;
  if (typeof o !== "string" || typeof n !== "string") return "";
  const parts = cur.split(o);
  if (parts.length < 2) return cur;
  return truthy(at(ti, "replace_all")) ? parts.join(n) : parts[0] + n + parts.slice(1).join(o);
}

// Any HOOK_* entry, "disableAllHooks": true or an agent-kit plugin set false (regex, so JSONC still works).
function switches(s: string): string {
  const re = /"(HOOK_[A-Z0-9_]+)"\s*:\s*"([^"]*)"|"(disableAllHooks)"\s*:\s*(true)|"([^"]+@agent-kit)"\s*:\s*(false)/g;
  const all = [...s.matchAll(re)].map((m) => m.slice(1).filter((g) => g !== undefined).join("="));
  return JSON.stringify([...new Set(all)].sort());
}

// jq's `*`: objects merge deeply, anything else on the right replaces; a non-object on either side at the top errors.
function merge(a: Record<string, unknown>, b: Record<string, unknown>): Record<string, unknown> {
  const o = { ...a };
  for (const [k, v] of Object.entries(b)) o[k] = isObj(o[k]) && isObj(v) ? merge(o[k], v) : v;
  return o;
}

// The guard leaves (protectedBranches, guardrails, qualityGates) of a config.json + config.local.json pair, as
// [path with array indexes as "*", scalar] keys; undefined where jq errored (a non-object config).
function leaves(main: string, local: string): Set<string> | undefined {
  const parse = (s: string): unknown => {
    let v: unknown;
    try {
      v = JSON.parse(s);
    } catch {
      v = {};
    }
    return truthy(v) ? v : {};
  };
  const m = parse(main);
  const l = parse(local);
  if (!isObj(m) || !isObj(l)) return;
  const eff = merge(m, l);
  const out = new Set<string>();
  const walk = (v: unknown, path: string[]) => {
    if (v === null || v === undefined) return;
    if (typeof v !== "object") out.add(JSON.stringify([path, v]));
    else if (Array.isArray(v)) v.forEach((x) => walk(x, [...path, "*"]));
    else for (const [k, x] of Object.entries(v)) walk(x, [...path, k]);
  };
  for (const k of ["protectedBranches", "guardrails", "qualityGates"]) walk(eff[k], [k]);
  return out;
}

// belowRoot(f, root): normpath file f relative to the project root (native on Windows: C:\proj), else f unchanged.
export function belowRoot(f: string, root: string): string {
  const r = normpath(root);
  return f.startsWith(`${r}/`) ? f.slice(r.length + 1) : f;
}

export default function configProtection(p: Payload): Result | undefined {
  if (hookSwitch("HOOK_CONFIG_PROTECTION") === "off") return;
  const strict = hookSwitch("HOOK_CONFIG_PROTECTION_STRICT") === "on";
  const tool = text(p.tool_name);
  const cwd = text(p.cwd);
  const cfgN = normpath(process.env.CLAUDE_CONFIG_DIR || `${homeDir()}/.claude`).replace(/\/$/, "");
  if (tool === "Bash" && !strict) return;

  // Files that hold the kit's own off switches and guard config; the agent must not change them unseen.
  const guardFile = (f: string): boolean =>
    /\/\.claude\/settings(\.local)?\.json$|\/\.agent-kit\/config(\.local)?\.json$/.test(f) ||
    f === `${cfgN}/settings.json` ||
    f === `${cfgN}/settings.local.json`;

  const start = cwd || shellPwd();
  const pc = at(akConfig(start), "guardrails", "protectedConfigs");
  const globs = (Array.isArray(pc) ? pc : isObj(pc) ? Object.values(pc) : [])
    .filter(truthy)
    .flatMap((g) => text(g).split("\n"))
    .filter((g) => g !== "");
  const root = configDir(start) ?? "";

  // protectedConfig(f): ask when an existing file matches a protectedConfigs glob. Globs without a
  // slash match the basename; globs with one match the path below the project root. Strict also asks
  // for a dangling symlink (a write creates its target) and ignores letter case (macOS and Windows
  // file systems do: `.ESLINTRC.json` is `.eslintrc.json` there).
  const protectedConfig = (f: string): Result | undefined => {
    if (!globs.length) return;
    let exists = fs.existsSync(fsPath(f));
    if (!exists && strict) {
      try {
        exists = fs.lstatSync(fsPath(f)).isSymbolicLink();
      } catch {
        // missing
      }
    }
    if (!exists) return;
    const base = f.slice(f.lastIndexOf("/") + 1);
    const rel = belowRoot(f, root);
    for (const glob of globs) {
      if (globRe(glob, strict).test(glob.includes("/") ? rel : base)) {
        return ask(
          `[config-protection] Editing quality-gate config \`${base}\` (protected by \`${glob}\`). If a check is failing, fix the source code — do not loosen the gate. Confirm this config change is genuinely intended. (The user can switch this check off with HOOK_CONFIG_PROTECTION=off.)`,
        );
      }
    }
  };

  if (tool === "Bash") {
    const src = bashSrc(text(at(p.tool_input, "command")));
    // A write into a temp dir (an agent's throwaway test project) passes, unless the command makes a
    // symlink, which can lead from there anywhere.
    const top = git(["-C", start, "rev-parse", "--show-toplevel"]);
    const own = top.status === 0 ? top.stdout.replace(/\n+$/, "") : start;
    const tmpOk = !grepE(src, /(^|[^A-Za-z0-9_.-])ln\s/);
    const paths = bashPaths(src);
    // A line that links into the project and writes anywhere may write a guard file through the link.
    if (!tmpOk && paths.some((l) => l.startsWith("w"))) {
      const o = realpath(own) ?? "";
      for (const line of bashLines(src)) {
        const tab = line.indexOf("\t");
        const d = line.slice(0, tab);
        const t = line.slice(tab + 1).trim().split(/\s+/);
        let i = 0;
        while (i < t.length && /^([A-Za-z_][A-Za-z0-9_]*=.*|sudo|command|env|exec)$/.test(t[i])) i++;
        if ((t[i] ?? "").replace(/^.*\//, "") !== "ln") continue;
        for (let p of t.slice(i + 1).filter((w) => w !== "" && !w.startsWith("-"))) {
          if (p.startsWith(TMP)) continue;
          if (!p.startsWith("/")) p = `${d ? `${d}/` : ""}${p}`;
          if (/[$`]/.test(p) || p.includes(Q) || p.includes(CS) || p.includes(U)) p = "";
          p = realpath(abspath(p.replaceAll(SP, " "), start)) ?? "";
          if (p && p !== o && !p.startsWith(`${o}/`)) continue;
          return ask(
            `[config-protection] A shell command makes a link to \`${p || "an unresolved path"}\` in this project and writes a file; through the link the write can reach agent-kit hook switches or guard config. ${WHY}`,
          );
        }
      }
    }
    for (const line of paths) {
      const tab = line.indexOf("\t");
      if (line.slice(0, tab) !== "w") continue;
      let path = line.slice(tab + 1);
      if (tmpOk && scratch(path, own)) continue;
      path = abspath(path, start);
      if (guardFile(path)) {
        return ask(`[config-protection] A shell command writes \`${path}\`, which holds agent-kit hook switches or guard config. ${WHY}`);
      }
      const r = protectedConfig(path);
      if (r) return r;
    }
    return;
  }

  const fp = at(p.tool_input, "file_path");
  let filePath = text(truthy(fp) ? fp : at(p.tool_input, "notebook_path"));
  if (!filePath) return;
  filePath = normpath(filePath);

  if (strict && guardFile(filePath)) {
    const before = cat(filePath);
    const after = afterEdit(p, before).replace(/\n+$/, "");
    if (filePath.includes("/.claude/") || filePath.startsWith(`${cfgN}/`)) {
      if (switches(before) !== switches(after)) {
        return ask(
          `[config-protection] This edit changes agent-kit hook switches (HOOK_*, disableAllHooks or an agent-kit plugin in enabledPlugins) in \`${filePath}\`. ${WHY}`,
        );
      }
    } else {
      // Merged config before and after (local merges over config.json); a lost or changed guard value asks.
      const dir = filePath.slice(0, filePath.lastIndexOf("/"));
      const mainT = cat(`${dir}/config.json`);
      const localT = cat(`${dir}/config.local.json`);
      const isMain = filePath.endsWith("/config.json");
      const was = leaves(mainT, localT);
      const now = leaves(isMain ? after : mainT, isMain ? localT : after);
      if (!was || !now || [...was].some((x) => !now.has(x))) {
        return ask(
          `[config-protection] This edit removes or changes agent-kit guard config (protectedBranches, guardrails, qualityGates) in \`${filePath}\`. ${WHY}`,
        );
      }
    }
  }

  return protectedConfig(filePath);
}
