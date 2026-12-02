// Gate (PRs): when docs/constitution.md changes between BASE and HEAD, it must still exist, its
// **Version** line must change, and the new version needs a "- <version> (" Version History entry.
// Usage: node scripts/check-constitution-version.ts <base-ref> [head-ref] | --self-test
import { mkdirSync, writeFileSync, appendFileSync } from "node:fs";
import { join } from "node:path";
import { gitOut } from "./lib/changelog.ts";
import { gitEnv, run, tempDir } from "./lib/harness.ts";

const DOC = "docs/constitution.md";

/** The **Version** value of DOC at rev, empty when absent. */
function versionAt(rev: string): string {
  for (const l of (gitOut(["show", `${rev}:${DOC}`]) ?? "").split("\n")) {
    const m = /^\*\*Version\*\*: *([^ |]*)/.exec(l);
    if (m) return m[1];
  }
  return "";
}

function check(base: string, head: string): number {
  const top = gitOut(["rev-parse", "--show-toplevel"]);
  if (top === null) return 1;
  process.chdir(top.trim());
  const mb = gitOut(["merge-base", base, head])?.trim();
  if (!mb) { console.log(`FAIL no merge-base between ${base} and ${head}`); return 1; }
  if (!(gitOut(["diff", "--name-only", mb, head, "--", DOC]) ?? "").trim()) { console.log("constitution: unchanged"); return 0; }
  const doc = gitOut(["show", `${head}:${DOC}`]);
  if (doc === null) { console.log(`FAIL ${DOC} deleted or renamed in ${head}`); return 1; }
  const old = versionAt(mb);
  const nu = versionAt(head);
  if (!nu) { console.log(`FAIL ${DOC} has no **Version** line`); return 1; }
  if (nu === old) { console.log(`FAIL ${DOC} changed but **Version** is still ${old}`); return 1; }
  if (!doc.includes(`- ${nu} (`)) { console.log(`FAIL ${DOC}: no Version History entry '- ${nu} ('`); return 1; }
  console.log(`constitution: ${old || "none"} -> ${nu}`);
  return 0;
}

function selfTest(): number {
  const tmp = tempDir("constitution-version");
  let bad = 0;
  const g = (...a: string[]) => {
    const r = run("git", ["-C", tmp, "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", ...a], { env: gitEnv() });
    if (r.code !== 0) throw new Error(`git ${a.join(" ")}: ${r.err}`);
    return r.out.trim();
  };
  const doc = (v: string, h: string) => {
    mkdirSync(join(tmp, "docs"), { recursive: true });
    writeFileSync(join(tmp, DOC), `**Version**: ${v} | x\n\n## Version History\n\n- ${h} (d) — e\n`);
  };
  let base = "";
  const expect = (want: "pass" | "fail", name: string, head: string) => {
    const got = run(process.execPath, [import.meta.filename, base, head], { cwd: tmp, env: gitEnv() }).code === 0 ? "pass" : "fail";
    if (got === want) console.log(`ok   ${name}`);
    else { console.log(`FAIL ${name}: expected ${want}, got ${got}`); bad++; }
  };
  g("init", "-q");
  doc("1.0.0", "1.0.0"); g("add", "-A"); g("commit", "-qm", "base");
  base = g("rev-parse", "HEAD");
  writeFileSync(join(tmp, "other"), "x\n"); g("add", "-A"); g("commit", "-qm", "other"); expect("pass", "unchanged", "HEAD");
  g("checkout", "-q", base); doc("1.1.0", "1.1.0"); g("commit", "-qam", "bump"); expect("pass", "changed+bumped", "HEAD");
  g("checkout", "-q", base); appendFileSync(join(tmp, DOC), "more\n"); g("commit", "-qam", "nobump"); expect("fail", "changed-without-bump", "HEAD");
  g("checkout", "-q", base); g("rm", "-q", DOC); g("commit", "-qm", "del"); expect("fail", "deleted", "HEAD");
  console.log(`constitution self-test: ${bad} failure(s)`);
  return bad === 0 ? 0 : 1;
}

const [a, b] = process.argv.slice(2);
if (a === "--self-test") process.exit(selfTest());
if (!a) { console.error("usage: check-constitution-version.ts <base-ref> [head-ref] | --self-test"); process.exit(64); }
process.exit(check(a, b || "HEAD"));
