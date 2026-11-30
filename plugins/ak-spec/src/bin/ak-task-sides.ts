// Usage: ak-task-sides --side <name>=<glob>[,<glob>...]... <tasks.md>
// Phase 3 of /spec.implement, no model tokens: the side of each task of tasks.md from its Create/Modify/Delete paths
// against each side's scope globs (** spans folders, * and ? do not). One line per task: T<NNN> <side>|both|none, or
// verify (a Verify/Run task with no file line) or closed (struck: dropped or moved). Last line:
// count: <n> implementation tasks (every task but verify and closed ones). Exit 0; 2: usage.
import { closed, fileLine, filePath, pathGlobRe, taskLine } from "./_spec-common.ts";
import { fail, isFile, lines, print } from "./_spec-io.ts";

const usage = (): never => fail("Usage: ak-task-sides --side <name>=<glob>[,<glob>...]... <tasks.md>", 2);
const args = process.argv.slice(2);
const sides: { name: string; res: RegExp[] }[] = [];
while (args.length && args[0].startsWith("-")) {
  if (args[0] !== "--side" || args.length < 2 || !/^.+=.+$/s.test(args[1])) usage();
  const v = args[1];
  const eq = v.indexOf("=");
  sides.push({ name: v.slice(0, eq), res: v.slice(eq + 1).split(",").filter((g) => g).map((g) => new RegExp(pathGlobRe(g))) });
  args.splice(0, 2);
}
if (args.length !== 1 || !isFile(args[0])) usage();

const ids: string[] = [];
const kind = new Map<string, string>();
const side = new Map<string, string[]>();
let id = "";
for (const l of lines(args[0])) {
  if (taskLine(l)) {
    const m = /T[0-9]+/.exec(l)!;
    id = m[0];
    const d = l.slice(m.index + id.length).replace(/^(\s*\[[^\]]*\])*\s*/, "");
    ids.push(id);
    kind.set(id, closed(l) ? "closed" : /^(Verify|Run)\s/.test(d) ? "verify" : "task");
    continue;
  }
  if (!fileLine(l) || !id) continue;
  const p = filePath(l);
  if (!p) continue;
  const s = side.get(id) ?? [];
  for (const { name, res } of sides) if (res.some((re) => re.test(p)) && !s.includes(name)) s.push(name);
  side.set(id, s);
  if (kind.get(id) === "verify") kind.set(id, "task"); // a Verify task with a file line is built like any other
}

let n = 0;
for (const t of ids) {
  const k = kind.get(t)!;
  if (k === "verify" || k === "closed") {
    print(`${t} ${k}\n`);
    continue;
  }
  n++;
  const s = side.get(t) ?? [];
  print(`${t} ${s.length === 0 ? "none" : s.length > 1 ? "both" : s[0]}\n`);
}
print(`count: ${n} implementation tasks\n`);
