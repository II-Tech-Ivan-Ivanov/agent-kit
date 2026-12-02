// ak-archive apply (a phase or epic, every ready item bottom-up) and a CRLF phase 0 with an ignored file.
import { existsSync, mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { ap, bin, commit, fullyStaged, g, rd, Scn, TODAY, w } from "./_project.ts";

const archive = bin("ak-archive");
const mk = (...p: string[]) => mkdirSync(join(...p), { recursive: true });

// --- apply (/spec.archive <phase | epic>): every ready item bottom-up; a blocked one keeps its ancestors ---
{
  const s = new Scn();
  const P = s.newproj("deep");
  const f = (r: string) => join(P, r);
  s.do(() => {
    const b = g(P, "commit-tree", "-p", "HEAD", "-m", "feat: rounding (#7)", "HEAD^{tree}");
    g(P, "merge", "-q", "--ff-only", b);
    ap(f("docs/changes/CR-1-cart-rounding/.change.yaml"), `merged: ${b}\n`);
    ap(f("docs/phases/phase1-mvp/cart/.change.yaml"), `merged: ${b}\n`);
    commit(P, "record the merge");
    g(P, "push", "-q", "origin", "main");
    g(P, "rm", "-rq", "docs/phases/phase1-mvp/account");
    g(P, "commit", "-qm", "drop the account epic");
  });
  s.run(archive, "plan", "phase1-mvp");
  s.exits("plan of a phase with a blocked epic", 1);
  s.has("plan: the shipped change of a clean epic is ready", "ready    change  CR-1-cart-rounding  docs/changes/CR-1-cart-rounding/");
  s.has("plan: the clean epic is ready", "ready    epic  phase1-mvp/cart  docs/phases/phase1-mvp/cart/");
  s.has("plan: the open epic is blocked", "blocked  epic  phase1-mvp/loose  docs/phases/phase1-mvp/loose/");
  s.has("plan: the phase waits for the blocked epic", "  child     phase1-mvp/loose  docs/phases/phase1-mvp/loose/  epic blocked (above)");
  s.hasnt("plan: a ready epic does not block the phase", "  child     phase1-mvp/cart");
  s.hasnt("plan: a phase scope takes no unlisted change", "wishlist");
  s.run(archive, "apply", "phase1-mvp");
  s.exits("apply with a blocked epic", 1);
  s.has("apply: the change moved first", "moved docs/changes/CR-1-cart-rounding -> docs/archive/changes/CR-1-cart-rounding");
  s.has("apply: then its epic", "moved docs/phases/phase1-mvp/cart -> docs/archive/phases/phase1-mvp/cart");
  s.ok("apply: the phase above a blocked epic stays", (p) => existsSync(join(p, "docs/phases/phase1-mvp/phase.md")) && existsSync(join(p, "docs/phases/phase1-mvp/loose")));
  s.holds("apply: staged, not committed", () => fullyStaged(P));
  s.do(() => {
    g(P, "reset", "-q", "--hard");
    g(P, "rm", "-rq", "docs/phases/phase1-mvp/loose");
    g(P, "commit", "-qm", "drop the loose epic");
  });
  s.run(archive, "apply", "phase1-mvp");
  s.exits("apply: everything ready, one run", 0);
  s.has("apply: the phase moves after its epic, in the same run", "moved docs/phases/phase1-mvp/phase.md -> docs/archive/phases/phase1-mvp/phase.md");
  s.ok("apply: the whole phase is archived", (p) => existsSync(join(p, "docs/archive/phases/phase1-mvp/phase.md")) && existsSync(join(p, "docs/archive/phases/phase1-mvp/cart/requirements.md")) && existsSync(join(p, "docs/archive/changes/CR-1-cart-rounding/.change.yaml")) && !existsSync(join(p, "docs/phases/phase1-mvp")));
  s.holds("apply: staged, not committed", () => fullyStaged(P));
  s.run(archive, "apply");
  s.exits("apply needs a scope", 1);
}

// --- a CRLF phase 0; a phase with an ignored file and a folder that is no epic ---
{
  const s = new Scn();
  const P = s.newproj("arc");
  const Z = join(P, "docs/phases/phase0-x");
  s.do(() => {
    mk(Z, "area");
    mk(P, "docs/phases/p9/assets");
    w(join(Z, "phase.md"), "---\r\nstatus: closed\r\nsource: code\r\nread-at: 0123456\r\n---\r\n# Phase\r\n");
    w(join(Z, "area/requirements.md"), "---\r\nid: EP-9\r\nchanges: []\r\n---\r\n# Epic\r\n");
    w(join(P, "docs/phases/p9/phase.md"), "---\r\nstatus: active\r\n---\r\n# Phase p9\r\n\r\n## Exit criteria\r\n\r\n- [x] Done\r\n");
    w(join(P, "docs/phases/p9/assets/logo.txt"), "logo\n");
    w(join(P, ".gitignore"), ".DS_Store\n");
    commit(P, "crlf phase 0, p9");
    writeFileSync(join(P, "docs/phases/p9/.DS_Store"), "");
  });
  s.run(archive, "epic", "phase0-x/area");
  s.exits("CRLF: an epic of a source: code phase is refused", 1);
  s.has("CRLF: says why", "source: code");
  s.run(archive, "plan", "p9");
  s.hasnt("plan: a folder without requirements.md is no epic", "epic  p9/assets");
  s.has("plan: the phase is ready", "ready    phase  p9");
  s.run(archive, "phase", "p9");
  s.exits("a phase with an ignored file and a non-epic folder archives", 0);
  s.has("names the ignored file it left", "left in docs/phases/p9 (ignored, not tracked): docs/phases/p9/.DS_Store");
  s.ok("phase.md and assets/ moved", (p) => existsSync(join(p, "docs/archive/phases/p9/phase.md")) && existsSync(join(p, "docs/archive/phases/p9/assets/logo.txt")));
  const md = join(P, "docs/archive/phases/p9/phase.md");
  s.holds("CRLF front matter: one archived: line, inside it", () => {
    let n = 0;
    for (const l of rd(md).replaceAll("\r", "").split("\n").slice(1)) { if (l === "---") break; if (l.startsWith("archived:")) n++; }
    return n === 1;
  });
  s.holds("CRLF: the new line ends in CR too", () => rd(md).split("\n").some((l) => l === `archived: ${TODAY}\r`));
}
