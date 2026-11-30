#!/usr/bin/env node
// Runs the fixtures of ported hooks (hooks.json: node ".../hooks/main.mjs" <event> <check>) on Linux, macOS and Windows,
// with the decision rules of scripts/test-hooks.sh (tests/README.md): same fixture format, sweeps, sealed HOME.
// shortcut: no coverage, entry, TMPDIR-writes, mutate or red-on-base checks and no gh stub; test-hooks.sh runs those on Linux.
// Usage: run-hook-fixtures.mjs [--root DIR] [case.json | dir ...]   (no target = every ported hook's fixtures)
import { spawn } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, rmSync, statSync, writeFileSync } from "node:fs";
import { availableParallelism, tmpdir } from "node:os";
import { delimiter, join, relative, resolve } from "node:path";
import { gitBash, which } from "../plugins/ak-guard/src/lib.ts";

const args = process.argv.slice(2);
let root = resolve(import.meta.dirname, "..");
if (args[0] === "--root") {
  root = resolve(args[1]);
  args.splice(0, 2);
}
const KEYS = ["hook", "setup", "config", "localConfig", "env", "payload", "expect", "reasonContains", "noContext", "shown", "shownLacks", "description", "sweep", "os"];
const TIMEOUT = 1000 * Number(process.env.AK_HOOK_TIMEOUT || 60);
const JOBS = Math.max(1, Number(process.env.AK_PARALLEL_JOBS) || Math.floor(availableParallelism() / 2) || 1);
const WIN = process.platform === "win32";
const slash = (p) => p.replaceAll("\\", "/"); // {{PROJ}} lands in bash setup lines: no backslashes
const BASH = gitBash(); // setup lines run in bash: AK_BASH, else Git Bash on Windows, never the WSL launcher
// setsid (util-linux) for fixture setups that start a detached process; macOS and Git Bash have none, perl does the
// same (as scripts/test-hooks.sh). Setup lines find it first on PATH.
const STUBS = mkdtempSync(join(tmpdir(), "ak-hookstub-"));
if (!which("setsid"))
  writeFileSync(
    join(STUBS, "setsid"),
    `#!/bin/sh\nexec perl -MPOSIX -e 'POSIX::setsid() > 0 or do { exit if fork; POSIX::setsid() }; exec @ARGV or die "setsid: $ARGV[0]: $!\\n"' "$@"\n`,
    { mode: 0o755 },
  );

// ported: "plugins/<p>/hooks/<check>.sh" (the fixture's hook name) -> { pluginRoot, check, events }
const ported = new Map();
for (const p of existsSync(join(root, "plugins")) ? readdirSync(join(root, "plugins")) : []) {
  const hj = join(root, "plugins", p, "hooks/hooks.json");
  if (!existsSync(hj)) continue;
  for (const [event, groups] of Object.entries(JSON.parse(readFileSync(hj, "utf8")).hooks ?? {})) {
    for (const h of groups.flatMap((g) => g.hooks ?? [])) {
      const w = Array.isArray(h.args) ? [String(h.command), ...h.args.map(String)] : String(h.command ?? "").split(" "); // exec form or a command line
      if (w.length < 4 || w[0] !== "node" || !/\/hooks\/main\.mjs"?$/.test(w[1])) continue;
      for (const check of w.slice(3)) {
        const key = `plugins/${p}/hooks/${check}.sh`;
        if (!ported.has(key)) ported.set(key, { pluginRoot: join(root, "plugins", p), check, events: [] });
        ported.get(key).events.push(event);
      }
    }
  }
}

const walk = (d) => readdirSync(d, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? walk(join(d, e.name)) : e.name.endsWith(".json") ? [join(d, e.name)] : []));
const targets = args.length ? args.map((a) => resolve(a)) : [join(root, "tests/hooks")];
let files = targets.flatMap((t) => (existsSync(t) ? (statSync(t).isDirectory() ? walk(t) : [t]) : []));
files = files.filter((f) => {
  try {
    return ported.has(JSON.parse(readFileSync(f, "utf8")).hook);
  } catch {
    return true; // unreadable: reported as invalid below
  }
});
files.sort();

const subst = (v, proj) =>
  typeof v === "string" ? v.split("{{PROJ}}").join(proj) : Array.isArray(v) ? v.map((x) => subst(x, proj)) : v && typeof v === "object" ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, subst(x, proj)])) : v;

function run(cmd, argv, { cwd, env, input = "" }) {
  return new Promise((done) => {
    const c = spawn(cmd, argv, { cwd, env, stdio: ["pipe", "pipe", "pipe"], windowsHide: true });
    let out = "";
    let err = "";
    const timer = setTimeout(() => c.kill("SIGKILL"), TIMEOUT);
    c.stdout.on("data", (d) => (out += d));
    c.stderr.on("data", (d) => (err += d));
    c.on("error", (e) => {
      clearTimeout(timer);
      done({ code: -1, out, err: err + String(e) });
    });
    c.on("close", (code) => {
      clearTimeout(timer);
      done({ code: code ?? -1, out, err });
    });
    c.stdin.on("error", () => {}); // a hook that exits before reading stdin
    c.stdin.end(input);
  });
}

const listing = (d) => (existsSync(d) ? walkAll(d).map((p) => `${relative(d, p)}\t${statSync(p).size}\t${statSync(p).mtimeMs}`).sort().join("\n") : "");
const walkAll = (d) => readdirSync(d, { withFileTypes: true }).flatMap((e) => [join(d, e.name), ...(e.isDirectory() ? walkAll(join(d, e.name)) : [])]);
const strip = (s) => (typeof s === "string" ? s : s === undefined || s === null ? "" : JSON.stringify(s)).replace(/\n+$/, "");

async function runCase(f, fx, label) {
  const rel = label ?? slash(relative(root, f));
  if (
    !fx || typeof fx !== "object" || typeof fx.hook !== "string" || !fx.payload || typeof fx.payload !== "object" ||
    !["deny", "ask", "block", "pass"].includes(fx.expect) || Object.keys(fx).some((k) => !KEYS.includes(k)) ||
    ("os" in fx && (!Array.isArray(fx.os) || !fx.os.length || fx.os.some((o) => !["linux", "darwin", "win32"].includes(o))))
  )
    return ["FAIL", rel, `invalid fixture: needs hook, payload, expect (deny|ask|block|pass); allowed keys ${JSON.stringify(KEYS)}`];
  if (fx.os && !fx.os.includes(process.platform)) return ["SKIP", rel, `runs on ${fx.os.join(" ")} only`];
  const hook = ported.get(fx.hook);
  if (!hook) return ["FAIL", rel, `not a ported hook: ${fx.hook}`];
  const work = realpathSync(mkdtempSync(join(tmpdir(), "ak-hookfx-"))); // physical: macOS /var is /private/var, and git prints that
  try {
    const proj = slash(join(work, "proj"));
    const dirs = { tmp: join(work, "tmp"), home: join(work, "home") };
    for (const d of [proj, dirs.tmp, dirs.home]) mkdirSync(d, { recursive: true });
    writeFileSync(join(work, "gitconfig"), "");
    const base = {
      PATH: process.env.PATH ?? "", HOME: dirs.home, LANG: "C.UTF-8", TMPDIR: dirs.tmp, SHELL: "/bin/bash",
      CLAUDE_CODE_TMPDIR: join(work, "claude-tmp"), GIT_CONFIG_NOSYSTEM: "1", GIT_CONFIG_GLOBAL: join(work, "gitconfig"),
      GIT_AUTHOR_NAME: "agent-kit-test", GIT_AUTHOR_EMAIL: "agent-kit-test@example.invalid",
      GIT_COMMITTER_NAME: "agent-kit-test", GIT_COMMITTER_EMAIL: "agent-kit-test@example.invalid",
      CLAUDE_PLUGIN_ROOT: hook.pluginRoot, CLAUDE_PLUGIN_DATA: join(work, "plugin-data"),
    };
    if (WIN) {
      for (const k of ["SystemRoot", "windir", "ComSpec", "PATHEXT", "SystemDrive", "ProgramFiles", "ProgramData"]) if (process.env[k]) base[k] = process.env[k];
      Object.assign(base, { USERPROFILE: dirs.home, TEMP: dirs.tmp, TMP: dirs.tmp });
    }
    const caseEnv = subst(fx.env ?? {}, proj);
    for (const [k, v] of Object.entries(caseEnv)) {
      if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(k) || typeof v !== "string") return ["FAIL", rel, `bad env entry: ${k}`];
    }
    for (const cmd of subst(fx.setup ?? [], proj)) {
      const r = await run(BASH, ["-c", cmd], { cwd: proj, env: { ...base, ...caseEnv, PATH: `${STUBS}${delimiter}${base.PATH}` } });
      if (r.code !== 0) return ["FAIL", rel, `setup failed: ${cmd} :: ${(r.out + r.err).split("\n").slice(-3).join(" ")}`];
    }
    if ("config" in fx || "localConfig" in fx) mkdirSync(join(proj, ".agent-kit"), { recursive: true });
    if ("config" in fx) writeFileSync(join(proj, ".agent-kit/config.json"), JSON.stringify(fx.config, null, 2) + "\n");
    if ("localConfig" in fx) writeFileSync(join(proj, ".agent-kit/config.local.json"), JSON.stringify(fx.localConfig, null, 2) + "\n");
    const payload = subst(fx.payload, proj);
    const event = typeof payload.hook_event_name === "string" ? payload.hook_event_name : "";
    const homeBefore = listing(dirs.home);
    const r = await run(process.execPath, [join(hook.pluginRoot, "hooks/main.mjs"), hook.events.includes(event) ? event : hook.events[0], hook.check], {
      cwd: proj, env: { ...base, ...caseEnv }, input: JSON.stringify(payload),
    });
    if (listing(dirs.home) !== homeBefore) return ["FAIL", rel, "hook changed $HOME"];

    let got;
    let reason = "";
    let shown = "";
    if (r.code === 2) got = "block";
    else if (r.code !== 0) return ["FAIL", rel, `hook exited ${r.code} (only 0 and 2 are decisions) :: ${r.err.split("\n").slice(-3).join(" ")}`];
    else if (/^(SessionStart|UserPromptSubmit)$/.test(event) && r.out.trim() && !r.out.trim().startsWith("{")) {
      got = "pass";
      reason = r.out.replace(/\n+$/, "");
    } else {
      let o = {};
      if (r.out.trim()) {
        try {
          o = JSON.parse(r.out);
        } catch {
          o = undefined;
        }
      }
      if (!o || typeof o !== "object" || Array.isArray(o)) return ["FAIL", rel, `stdout must be empty or one JSON object, got: ${r.out.slice(0, 120).replaceAll("\n", " ")}`];
      const h = o.hookSpecificOutput ?? {};
      got = ["deny", "ask"].includes(h.permissionDecision) ? h.permissionDecision : o.decision === "block" ? "block" : "pass";
      reason = strip(h.permissionDecisionReason ?? h.additionalContext ?? o.reason ?? o.systemMessage ?? "");
      shown = strip(o.systemMessage ?? "");
    }
    const ctx = reason;
    reason = `${reason}\n${r.err.replace(/\n+$/, "")}`;
    const short = (s) => s.slice(0, 300).replaceAll("\n", " ");
    const lacks = (fx.shownLacks ?? []).find((t) => shown.includes(t));
    if (got !== fx.expect) return ["FAIL", rel, `expected ${fx.expect}, got ${got} :: ${short(reason)}`];
    if (fx.noContext === true && ctx) return ["FAIL", rel, `decision ${got}, but noContext and the hook added: ${short(ctx)}`];
    if (fx.reasonContains && !reason.includes(fx.reasonContains)) return ["FAIL", rel, `decision ${got}, but reason lacks '${fx.reasonContains}' :: ${short(reason)}`];
    if (fx.shown === false && shown) return ["FAIL", rel, `decision ${got}, but shown is false and the hook showed: ${short(shown)}`];
    if (typeof fx.shown === "string" && !shown.includes(fx.shown)) return ["FAIL", rel, `decision ${got}, but the systemMessage lacks '${fx.shown}' :: ${short(shown)}`];
    if (lacks) return ["FAIL", rel, `decision ${got}, but the systemMessage shows '${lacks}' :: ${short(shown)}`];
    return ["PASS", rel, got];
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}

// Sweeps ("sweep": true): the harmless rewrites of the Bash command test-hooks.sh runs (its jq_sweep).
function sweeps(fx) {
  const c = fx.payload?.tool_input?.command;
  if (typeof c !== "string") return [];
  const d = fx.payload.cwd ?? "{{PROJ}}";
  const val = /(?<f>(^|\s)-[A-Za-z-]+\s+)(?<v>[A-Za-z0-9_./:=@+][A-Za-z0-9_./:=@+-]*)(?=\s|$)/g;
  const out = [["name-prefix", `AK_SWEEP=1 ${c}`], ["spaces", `  ${c.replaceAll(" ", "   ")}  `], ["tabs", c.replaceAll(" ", "\t")], ["cd-same-dir", `cd ${d} && ${c}`]];
  if (!/["']/.test(c)) {
    out.push(["double-quotes", c.replace(val, (...m) => `${m.at(-1).f}"${m.at(-1).v}"`)], ["single-quotes", c.replace(val, (...m) => `${m.at(-1).f}'${m.at(-1).v}'`)]);
  } else if (!c.includes("'")) out.push(["swap-quotes", c.replaceAll('"', "'")]);
  else if (!c.includes('"')) out.push(["swap-quotes", c.replaceAll("'", '"')]);
  return out.filter(([, v]) => v !== c);
}

const jobs = [];
for (const f of files) {
  let fx;
  try {
    fx = JSON.parse(readFileSync(f, "utf8"));
  } catch {
    fx = undefined;
  }
  jobs.push(() => runCase(f, fx));
  if (fx?.sweep === true) {
    if (typeof fx.payload?.tool_input?.command !== "string") {
      jobs.push(async () => ["FAIL", slash(relative(root, f)), '"sweep": true needs a Bash payload (.payload.tool_input.command)']);
      continue;
    }
    for (const [name, cmd] of sweeps(fx)) {
      const { sweep: _, ...rest } = fx;
      jobs.push(() => runCase(f, { ...rest, payload: { ...rest.payload, tool_input: { ...rest.payload.tool_input, command: cmd } } }, `${slash(relative(root, f))} [sweep ${name}]`));
    }
  }
}
const results = new Array(jobs.length);
let next = 0;
await Promise.all(
  Array.from({ length: Math.min(JOBS, jobs.length) }, async () => {
    while (next < jobs.length) {
      const i = next++;
      results[i] = await jobs[i]().catch((e) => ["FAIL", `job ${i}`, String(e)]);
    }
  }),
);
rmSync(STUBS, { recursive: true, force: true });
let pass = 0;
let fail = 0;
let skip = 0;
for (const [s, rel, detail] of results) {
  s === "PASS" ? pass++ : s === "SKIP" ? skip++ : fail++;
  console.log(`${s} ${rel}${detail ? ` — ${detail}` : ""}`);
}
if (!jobs.length) {
  fail++;
  console.log(`FAIL ${args.join(" ") || "tests/hooks"} — no cases of a ported hook found`);
}
console.log(`run-hook-fixtures: ${pass} passed, ${fail} failed, ${skip} skipped (${files.length} cases, ${ported.size} ported hook(s), ${process.platform})`);
process.exitCode = fail ? 1 : 0;
