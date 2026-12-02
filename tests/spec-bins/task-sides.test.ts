// ak-task-sides: each task's side from its file lines and the scope globs.
import { join } from "node:path";
import { bin, L, Scn, w } from "./_project.ts";

const sides = bin("ak-task-sides");
const s = new Scn();
const md = join(s.tmp, "sides.md");
s.do(() => w(md, L(
  "- [ ] T001 [shared] Api",
  "  - Create `server/api/x.ts`",
  "- [ ] T002 [US-1] Page",
  "  - Modify `app/pages/x.vue`",
  "- [ ] T003 [US-1] Both",
  "  - Modify `server/api/y.ts`",
  "  - Modify `shared/y.ts`",
  "- [ ] T004 [US-1] Docs",
  "  - Modify `README.md`",
  "- [ ] T005 [US-1] Verify TC-1: it works",
  "- [ ] ~~T006~~ [US-1] Old — dropped 2026-11-26: x",
  "  - Modify `server/old.ts`")));
s.use(s.tmp);
s.run(sides, "--side", "backend=server/**", "--side", "frontend=app/**,shared/*.ts", md);
s.exits("task sides", 0);
s.has("a backend task", "T001 backend");
s.has("a frontend task", "T002 frontend");
s.has("a task on both sides", "T003 both");
s.has("a task on no side", "T004 none");
s.has("a Verify task with no file line", "T005 verify");
s.has("a dropped task", "T006 closed");
s.has("the count leaves out verify and closed tasks", "count: 4 implementation tasks");
s.run(sides, "--side", "backend", md);
s.exits("a side without globs is a usage error", 2);
