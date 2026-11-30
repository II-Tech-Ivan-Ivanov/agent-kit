// Proves the skills INSTALL.md lists as working on their own (the Skills CLI copies only a skill's folder): each is
// copied alone into a temp dir, with no plugin beside it and no kit bin on PATH, then
//  (a) every ${CLAUDE_SKILL_DIR}/<path> its SKILL.md names exists in the copy, and every plugin dependency
//      (${CLAUDE_PLUGIN_ROOT}, a ../ path, a kit bin such as ak-state, "this plugin") sits in a paragraph or list
//      item that guards it ("if the ak-git plugin is installed", "when ak-state is not on PATH", ...);
//  (b) its scripts run from the copy: vet-scan.mts prints its patterns, and on a fixture with a zero-width
//      character exits 1 with a scan-1 hit (needs rg and jq: skipped without them, failed on CI).
// It also checks that a plugin reference file copied into a skill (references/<f> beside plugins/<p>/references/<f>)
// stays identical to that one source, and that INSTALL.md's standalone table names exactly the skills tested. Usage: node tests/standalone/check.mjs [KIT]
import { spawnSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";

const KIT = path.resolve(process.argv[2] ?? path.join(import.meta.dirname, "../.."));
const TARGETS = [
  "ak-discipline/clarify-first",
  "ak-discipline/aside",
  "ak-discipline/loop-check",
  "ak-discipline/vet-external-agent-content",
  "ak-quality/fixing-found-bugs",
  "ak-quality/code-review-semantic",
  "ak-git/worktree-coordination",
  "ak-spec/implementation-from-spec",
  "ak-startup/startup.doc",
  "ak-startup/startup.record",
  "ak-startup/startup.brand",
];
// INSTALL.md's standalone table names exactly these skills (first column of the "| Skill | On its own |" table)
const table = fs.readFileSync(path.join(KIT, "INSTALL.md"), "utf8").split("| Skill | On its own |")[1]?.split("\n\n")[0] ?? "";
const listed = [...table.matchAll(/^\| ([^|]*)\|/gm)].flatMap((m) => [...m[1].matchAll(/`([^`]+)`/g)].map((x) => x[1]));
const ci = process.env.CI === "true" || process.env.GITHUB_ACTIONS === "true";
let fail = 0;
const ok = (m) => console.log(`PASS ${m}`);
const bad = (m) => {
  fail++;
  console.log(`FAIL ${m}`);
};

const bins = fs
  .readdirSync(path.join(KIT, "plugins"))
  .flatMap((p) => (fs.existsSync(path.join(KIT, "plugins", p, "bin")) ? fs.readdirSync(path.join(KIT, "plugins", p, "bin")) : []))
  .filter((b) => b.startsWith("ak-"));
const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const DEP = new RegExp(String.raw`\$\{CLAUDE_PLUGIN_ROOT\}|(^|[\s\`"(])\.\./|\bthis plugin\b|(?<![\w-])(${bins.map(esc).join("|")})(?![\w-])`);
const GUARD = /\b(is|are) installed\b|\bnot installed\b|\bnot on PATH\b|\bis absent\b/i;

// units(md): paragraphs and list items (a code fence belongs to the one before it), each with its first line number
function units(md) {
  const out = [];
  let cur = null;
  let fence = false;
  md.split("\n").forEach((l, i) => {
    const start = !fence && (/^\s*$/.test(l) || /^#/.test(l) || /^\s*([-*]|\d+\.)\s/.test(l));
    if (start && cur) out.push(cur), (cur = null);
    if (/^\s*```/.test(l)) {
      if (!fence && !cur && out.length) cur = out.pop(); // a fence belongs to the paragraph that introduces it
      fence = !fence;
    }
    if (!/^\s*$/.test(l) || fence) (cur ??= { line: i + 1, text: "" }).text += `${l}\n`;
  });
  if (cur) out.push(cur);
  return out;
}

const names = TARGETS.map((t) => t.split("/")[1]);
if (listed.length && [...listed].sort().join() === [...names].sort().join()) ok(`INSTALL.md's standalone table lists the ${names.length} skills tested here`);
else bad(`INSTALL.md's standalone table lists [${listed.join(", ")}], this test checks [${names.join(", ")}]`);

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "ak-standalone-"));
process.on("exit", () => fs.rmSync(tmp, { recursive: true, force: true }));
// PATH with no kit bin: drop every entry holding an ak-* bin of the kit
const PATH = (process.env.PATH ?? "")
  .split(path.delimiter)
  .filter((d) => !bins.some((b) => fs.existsSync(path.join(d, b))))
  .join(path.delimiter);
const has = (t) => PATH.split(path.delimiter).some((d) => [t, `${t}.exe`].some((f) => fs.existsSync(path.join(d || ".", f))));
const node = (args, cwd) => spawnSync(process.execPath, args, { cwd, env: { ...process.env, PATH }, encoding: "utf8" });

for (const t of TARGETS) {
  const [plugin, skill] = t.split("/");
  const src = path.join(KIT, "plugins", plugin, "skills", skill);
  const copy = path.join(tmp, "skills", skill);
  fs.cpSync(src, copy, { recursive: true });
  const md = fs.readFileSync(path.join(copy, "SKILL.md"), "utf8");
  let n = 0;
  for (const m of md.matchAll(/\$\{CLAUDE_SKILL_DIR\}\/([^\s`"')]+)/g)) {
    if (/[<>*]/.test(m[1])) continue; // a placeholder, not a path
    if (!fs.existsSync(path.join(copy, m[1].replace(/[.,]$/, "")))) n++, bad(`${skill}: \${CLAUDE_SKILL_DIR}/${m[1]} is not in the skill folder`);
  }
  for (const u of units(md)) {
    const m = u.text.match(DEP);
    if (m && !GUARD.test(u.text)) n++, bad(`${skill}: SKILL.md:${u.line} needs "${m[0].trim()}" from the plugin with no "if installed" branch`);
  }
  if (!n) ok(`${skill}: every path is in its folder, every plugin dependency guarded`);
}

// (b) the vet scan runs from the copy
const scan = path.join(tmp, "skills", "vet-external-agent-content", "scripts", "vet-scan.mts");
let r = node([scan, "--patterns"], tmp);
if (r.status === 0 && /^VET_UNICODE\t/m.test(r.stdout)) ok("vet-scan.mts runs from the copied skill folder (--patterns)");
else bad(`vet-scan.mts --patterns from the copy (exit ${r.status}):\n${r.stdout}${r.stderr}`);
if (has("rg") && has("jq")) {
  const fx = path.join(tmp, "fixture");
  fs.mkdirSync(fx);
  fs.writeFileSync(path.join(fx, "README.md"), "See\u200bthis.\n");
  r = node([scan, fx], tmp);
  if (r.status === 1 && /^\[1\] .*README\.md:1:/m.test(r.stdout)) ok("vet-scan.mts from the copy: zero-width hit, exit 1");
  else bad(`vet-scan.mts on the fixture (exit ${r.status}):\n${r.stdout}${r.stderr}`);
} else if (ci) bad("vet-scan scan: rg or jq not on PATH on CI");
else console.log("SKIP vet-scan scan: rg or jq not on PATH (on CI this fails)");

// Shared reference copies stay identical to their one source
for (const p of fs.readdirSync(path.join(KIT, "plugins"))) {
  const skills = path.join(KIT, "plugins", p, "skills");
  if (!fs.existsSync(skills)) continue;
  for (const s of fs.readdirSync(skills)) {
    const dir = path.join(skills, s, "references");
    if (!fs.existsSync(dir)) continue;
    for (const f of fs.readdirSync(dir)) {
      const one = path.join(KIT, "plugins", p, "references", f);
      if (!fs.existsSync(one)) continue;
      if (fs.readFileSync(one).equals(fs.readFileSync(path.join(dir, f)))) ok(`${p}/skills/${s}/references/${f} = ${p}/references/${f}`);
      else bad(`${p}/skills/${s}/references/${f} differs from ${p}/references/${f} (the source): cp ${p}/references/${f} ${p}/skills/${s}/references/`);
    }
  }
}

console.log(fail ? `standalone-skills: ${fail} failure(s)` : "standalone-skills: all passed");
process.exit(fail ? 1 : 0);
