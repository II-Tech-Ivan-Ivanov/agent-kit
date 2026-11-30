// ak-kit-update: brings the enabled agent-kit plugins up to the marketplace (/kit-update). Fixed lines only:
//   behind|updated|failed  <id> <installed> -> <new>, each update's CHANGELOG range, then ak-doctor.
// Usage: ak-kit-update [check|facts]   check: refresh the marketplace catalog and report; installs nothing.
//   facts: check's lines, then the kit plugin list, claude and OS versions and every ak-doctor line that is
//   not ok, plus "<n> ok lines", with the home folder as ~, the origin repository as <owner>/<repo> (GitLab:
//   <group>/<project>, a self-hosted host as <forge-host>) (/kit-issue's facts: a public issue); installs nothing.
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { fileURLToPath } from "node:url";
import { git, normpath, onPath, run, runBin } from "../lib.ts";
import { err, installPath, lines, out, runBinT, which } from "./_kit-common.ts";

const MKT = "agent-kit";
const mode = process.argv[2] || "update";
if (!["update", "check", "facts"].includes(mode)) {
  out("usage: ak-kit-update [check|facts]\n");
  process.exit(2);
}
const DOCTOR = path.join(path.dirname(fileURLToPath(import.meta.url)), "../../bin/ak-doctor");
const stop = (m: string): never => {
  out(`${m}\n`);
  process.exit(1);
};
if (!onPath("claude")) stop("kit-update: claude CLI not on PATH");
// ak-doctor reads the plugin versions with jq: without it an empty read would look like "current".
if (!onPath("jq")) stop("kit-update: jq is missing (ak-doctor prints the install line)");
// last(r): the last line of a command's output, as `tail -n1 <<<"$(cmd 2>&1)"`.
// shortcut: stdout then stderr, not interleaved; the failing claude call's last line is its stderr message.
const last = (r: { stdout: string; stderr: string }): string => (r.stdout + r.stderr).replace(/\n+$/, "").split("\n").pop() ?? "";

let mktFail = "";
const m = run("claude", ["plugin", "marketplace", "update", MKT]);
if (m.status !== 0) {
  mktFail = `kit-update: claude plugin marketplace update ${MKT} failed: ${last(m)}`;
  if (mode !== "facts") stop(mktFail); // facts goes on: its lines then compare against the old catalog
}
let doc: unknown;
try {
  doc = JSON.parse(runBin(DOCTOR, ["--json"]).stdout);
} catch {
  // not JSON: below
}
if (!Array.isArray(doc)) stop("kit-update: ak-doctor --json printed no JSON array");
const rows = doc as Record<string, unknown>[];
const word = (v: unknown): string => (typeof v === "string" ? v : JSON.stringify(v ?? null)); // jq "\(v)"
// The doctor's "kit plugins current" warn detail starts "<id> <installed> -> <new>".
const behind = rows
  .filter((r) => r?.check === "kit plugins current" && r?.status === "warn" && typeof r?.detail === "string")
  .map((r) => {
    const w = (r.detail as string).split(" ");
    return [word(w[0]), word(w[1]), word(w[3])];
  });
const behindLines = behind.map(([id, from, to]) => `behind  ${id} ${from} -> ${to}`);
const current = `kit-update: every enabled ${MKT} plugin is current`;

if (mode === "facts") {
  const o: string[] = [];
  if (mktFail) o.push(mktFail);
  o.push(...behindLines);
  if (!behind.length) o.push(current);
  const pl = run("claude", ["plugin", "list", "--json"]);
  let plugins: string[] | undefined;
  try {
    const a: unknown = JSON.parse(pl.stdout);
    if (pl.status === 0 && a !== null && typeof a === "object") {
      plugins = Object.values(a)
        .filter((p) => {
          if (typeof p?.id !== "string") throw new Error(); // jq: endswith on a non-string fails
          return p.id.endsWith(`@${MKT}`);
        })
        .map((p) => `${p.id} ${word(p.version)} ${word(p.scope)} enabled=${word(p.enabled)}`);
    }
  } catch {
    plugins = undefined;
  }
  o.push(...(plugins ?? ["claude plugin list --json: failed (plugin versions unknown)"]));
  const v = run("claude", ["--version"]);
  o.push(v.status === 0 && v.stdout.replace(/\n+$/, "") ? v.stdout.split("\n")[0] : "claude --version: failed (unknown)");
  o.push(`${os.type()} ${os.release()}`);
  for (const r of rows) if (r?.status !== "ok") o.push(`${word(r?.status)}  ${word(r?.check)} — ${word(r?.detail)}`);
  o.push(`${rows.filter((r) => r?.status === "ok").length} ok lines`);
  let text = o.join("\n").replace(/\n+$/, "");
  // The doctor's squash-merge line names the GitHub origin, the same way the doctor reads it.
  const url = git(["remote", "get-url", "origin"]).stdout.replace(/\n+$/, "");
  const slug = (/^.*github\.com[^:/]*[:/]+([^/]+\/[^/]+)$/.exec(url)?.[1] ?? "").replace(/\.git$/, "");
  if (slug) text = text.replaceAll(slug, "<owner>/<repo>");
  // ...and the forge's project path and a self-hosted host (ak-git's ak-forge, when on PATH).
  const forge = which("ak-forge");
  const [, fhost = "", ...fp] = forge ? runBinT(20, forge, ["which", "--offline"]).stdout.split("\n")[0].trim().split(/[ \t]+/) : [];
  const fpath = fp.join(" ");
  if (fpath && fpath !== "-") text = text.replaceAll(fpath, "<group>/<project>");
  if (!["", "github.com", "gitlab.com"].includes(fhost)) text = text.replaceAll(fhost, "<forge-host>");
  const home = process.env.HOME ?? "";
  if (home && home !== "/") for (const h of new Set([home, normpath(home), home.replaceAll("\\", "/")])) text = text.replaceAll(h, "~");
  out(`${text}\n`);
  process.exit(0);
}
if (!behind.length) {
  out(`${current}\n`);
  process.exit(0);
}
if (mode === "check") {
  out(behindLines.map((l) => `${l}\n`).join("") + `kit-update: ${behind.length} plugin(s) behind; /kit-update updates them\n`);
  process.exit(0);
}

let rc = 0;
for (const [id, from, to] of behind) {
  const r = run("claude", ["plugin", "update", id, "--scope", "user"]);
  if (r.status !== 0) {
    out(`failed  ${id} ${from} -> ${to}: ${last(r)}\n`);
    rc = 1;
    continue;
  }
  out(`updated  ${id} ${from} -> ${to}\n`);
  const cl = `${installPath(id)}/CHANGELOG.md`;
  out(`--- ${id} CHANGELOG ${from} -> ${to}\n`);
  if (fs.statSync(cl, { throwIfNoEntry: false })?.isFile()) { // the sections above the installed version's heading, newest first
    let on = false;
    for (const l of lines(fs.readFileSync(cl, "utf8"))) {
      if (l.startsWith("## ") && l.trim().split(/[ \t]+/)[1] === from) break;
      if (/^## [0-9]/.test(l)) on = true;
      if (on) out(`${l}\n`);
    }
  } else out("(no CHANGELOG.md in the new install)\n");
  out(`--- end ${id}\n`);
}
const d = runBin(DOCTOR, []);
out(d.stdout);
err(d.stderr);
out("kit-update: restart Claude Code (or /reload-plugins) to load the new versions\n");
process.exitCode = rc;
