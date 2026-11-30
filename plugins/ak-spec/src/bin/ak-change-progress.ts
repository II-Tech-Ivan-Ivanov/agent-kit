// Usage: ak-change-progress <CHANGE_DIR>
// The entry status and resume point of /spec.implement (Phase 0), no model tokens. Status: .change.yaml status:;
// planning or none → inferred (4-alignment/alignment.md: aligned, else 1-requirements/user-stories.md: specified, else
// none). Progress: the `- <step> · <result> · <sha>` lines under ## Progress of 5-implementation/tasks.md, in order;
// a line whose sha is a commit is done (a later line of the same step replaces it); the first that is not stops the
// scan (missing). Resume: no baseline gate run → Phase 4 step 2; then Phase 4 step 3 (the built seats), 6 after verify
// and merge, 7 after simplify, 8 after review. Prints one JSON object; exit 2 on usage.
import { compact } from "../lib.ts";
import { changeKey } from "./_spec-common.ts";
import { fail, isDir, isFile, lines, out, print, real } from "./_spec-io.ts";

const args = process.argv.slice(2);
if (args.length !== 1 || !isDir(args[0])) fail("Usage: ak-change-progress <CHANGE_DIR>", 2);
const dir = real(args[0]);
const key = (k: string) => changeKey(dir, k);

let status = key("status");
let src = "yaml";
if (!status || status === "planning") {
  src = "inferred";
  status = isFile(`${dir}/4-alignment/alignment.md`) ? "aligned" : isFile(`${dir}/1-requirements/user-stories.md`) ? "specified" : "none";
}
const baseline = key("baseline");
const tasks = `${dir}/5-implementation/tasks.md`;
const twb = isFile(tasks) && !baseline;

// the step lines of ## Progress (HTML comments skipped): step, sha, the line
const steps: [string, string, string][] = [];
let p = false;
let c = false;
for (const l of lines(tasks)) {
  if (l.startsWith("## ")) {
    p = l.startsWith("## Progress");
    continue;
  }
  if (!p) continue;
  if (l.includes("<!--")) c = true;
  if (c) {
    if (l.includes("-->")) c = false;
    continue;
  }
  if (!l.startsWith("- ")) continue;
  const f = l.slice(2).split(" · ");
  const st = f[0].replace(/\s+$/, "");
  if (st) steps.push([st, f[f.length - 1].replace(/[`\s]/g, ""), l.replace(/[ \t]+$/, "")]);
}

const shaOf = new Map<string, string>();
let missing = "";
let last = "";
for (const [step, sha, line] of steps) {
  if (!sha || out(["-C", dir, "cat-file", "-t", sha]).s !== "commit") {
    missing = line;
    break;
  }
  shaOf.set(step, sha);
  last = step;
}
const done = [...shaOf].map(([step, sha]) => ({ step, sha }));
const built = [...shaOf.keys()].filter((s) => s.startsWith("build ")).map((s) => s.slice(6));

const has = (s: string) => shaOf.has(s);
const [phase, step] = !has("baseline gate run")
  ? [4, "2"]
  : has("review")
    ? [8, "1"]
    : has("simplify")
      ? [7, "1"]
      : has("verify and merge")
        ? [6, "1"]
        : [4, "3"];
const why = missing ? `the line whose SHA is missing: ${missing}` : last ? `${last} ${shaOf.get(last)}` : "no Progress line";

print(
  compact({
    status,
    status_source: src,
    blocked_reason: key("blocked_reason"),
    blocked_loop: key("blocked_loop"),
    baseline,
    tasks_without_baseline: twb,
    done,
    missing,
    resume: { phase, step, ...(phase === 4 && step === "3" ? { built } : {}) },
    say: `Resuming at Phase ${phase} (step ${step}): ${why}`,
  }),
);
