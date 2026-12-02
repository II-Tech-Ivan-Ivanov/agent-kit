// Proves ak-startup-reviews (ak-startup), the /startup.checkin scan: due reviews with their kill criteria, test or
// launch checks, superseded decisions, a re-tested idea's newest test, every unknown review line (per line, and a
// board/decide file with none; an engineering ADR is skipped), the last earlier check-in's assignment, today's
// check-in file, and that a bad --today exits 2 with nothing on stdout.
import assert from "node:assert/strict";
import { mkdirSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { kitRoot, run, tempDir } from "../../scripts/lib/harness.ts";
import { refuse } from "../lib/refuse.ts";

const BIN = join(kitRoot(), "plugins/ak-startup/bin/ak-startup-reviews");
const T = tempDir("ak-reviews");
const put = (rel: string, body: string): void => {
  mkdirSync(dirname(join(T, rel)), { recursive: true });
  writeFileSync(join(T, rel), body);
};
for (const d of ["docs/decisions", "docs/business/ideas", "docs/business/launches", "docs/business/checkins"]) mkdirSync(join(T, d), { recursive: true });

put("docs/decisions/2026-10-01-board-pricing-tiers.md", `# Board: add a third pricing tier

Kill criteria: fewer than 20 paid upgrades to the new tier by 2026-11-01

Review on: 2026-11-01 · open
`);
put("docs/decisions/2026-10-02-board-office-move.md", `# Board: move to a larger office

Kill criteria: headcount above 15 before 2099-01-01

Review on: 2099-01-01 · open
`);
put("docs/decisions/2026-10-05-board-hire-sales-lead.md", `# Board: hire a first sales lead

Review on: early December · open
`);
put("docs/decisions/2026-10-20-decide-tiers-again.md", `# Decision: two tiers after all

> **Supersedes**: docs/decisions/2026-10-01-board-pricing-tiers.md

Kill criteria: churn above 5% by 2026-12-20

Review on: 2026-12-20 · open
`);
put("docs/decisions/2026-09-01-board-closed.md", `# Board: closed and dropped

Review on: 2026-10-01 · done 2026-10-02
Review on: none · 2026-10-02
`);
put("docs/decisions/2026-09-02-board-no-line.md", `# Board: no review line
`);
put("docs/decisions/0001-use-postgres.md", `# 1. Use PostgreSQL

Status: accepted
`);
put("docs/business/ideas/2026-10-20-team-plan.md", `# Idea: a team plan for agencies

Verdict: NEEDS EVIDENCE

Next: landing page to 200 agency contacts · pass 10 pre-orders · fail 3 pre-orders · sample 200 · due 2026-11-01

Review on: 2026-11-01 · done 2026-11-02

Next: landing page to 400 agency contacts · pass 20 pre-orders · fail 5 pre-orders · sample 400 · due 2026-11-10

Review on: 2026-11-10 · open
`);
put("docs/business/ideas/2026-10-21-go-idea.md", `# Idea: no review needed

Verdict: GO
`);
put("docs/business/ideas/2026-10-22-bad-date.md", `# Idea: a test with an impossible date

Verdict: NEEDS EVIDENCE

Review on: 2026-02-30 · open
`);
put("docs/business/launches/2026-08-01-solo-plan.md", `# Launch: the solo plan

Success metric: 40 paying solo users · pass 40 · judged 2026-08-29
Retention check: solo users still active · pass 30 · judged 2026-10-30

## Side-effect checks

- Support tickets · pass under 30 a week
- Refunds · pass under 2 a week

Stop threshold: more than 5 refunds in the first week · called by the founder

Review on: 2026-08-29 · done 2026-08-29
Review on: 2026-10-30 · open
Review on: 2026-10-3 · open
`);
put("docs/business/checkins/2026-10-01.md", `# Check-in 2026-10-01

Assignment: talk to 5 customers · due 2026-10-15 · open
`);
put("docs/business/checkins/2026-11-01.md", `# Check-in 2026-11-01

Assignment: ship the pre-order page · due 2026-11-10 · open
`);
put("docs/decisions/2026-09-03-board-empty.md", "");

const want = {
  "today": "2026-11-27",
  "due": [
    {"file": "docs/business/launches/2026-08-01-solo-plan.md", "line": 14, "kind": "launch", "date": "2026-10-30",
     "title": "Launch: the solo plan", "superseded_by": [],
     "launch": {"success_metric": "40 paying solo users · pass 40 · judged 2026-08-29",
       "side_effects": ["Support tickets · pass under 30 a week", "Refunds · pass under 2 a week"],
       "stop_threshold": "more than 5 refunds in the first week · called by the founder",
       "retention_check": "solo users still active · pass 30 · judged 2026-10-30", "judges": "retention_check"}},
    {"file": "docs/decisions/2026-10-01-board-pricing-tiers.md", "line": 5, "kind": "decision", "date": "2026-11-01",
     "title": "Board: add a third pricing tier", "superseded_by": ["docs/decisions/2026-10-20-decide-tiers-again.md"],
     "kill_criteria": "fewer than 20 paid upgrades to the new tier by 2026-11-01"},
    {"file": "docs/business/ideas/2026-10-20-team-plan.md", "line": 11, "kind": "idea", "date": "2026-11-10",
     "title": "Idea: a team plan for agencies", "superseded_by": [],
     "next": "landing page to 400 agency contacts · pass 20 pre-orders · fail 5 pre-orders · sample 400 · due 2026-11-10"}
  ],
  "unknown": [
    {"file": "docs/business/ideas/2026-10-22-bad-date.md", "line": 5},
    {"file": "docs/business/launches/2026-08-01-solo-plan.md", "line": 15},
    {"file": "docs/decisions/2026-09-02-board-no-line.md", "line": null},
    {"file": "docs/decisions/2026-09-03-board-empty.md", "line": null},
    {"file": "docs/decisions/2026-10-05-board-hire-sales-lead.md", "line": 3}
  ],
  "last_checkin": {"file": "docs/business/checkins/2026-11-01.md", "assignment": "ship the pre-order page · due 2026-11-10 · open"},
  "today_checkin": null
};

test("scan", () => {
  const r = run(BIN, ["--today", "2026-11-27", "--root", T]);
  assert.deepStrictEqual(JSON.parse(r.out), want, `rc=${r.code} err=${r.err}`);
});

test("empty record", () => {
  const r = run(BIN, ["--today", "2026-11-27", "--root", tempDir("ak-reviews-empty")]);
  // exact text, key order included (the bash suite compared jq -c without sorting)
  assert.equal(JSON.stringify(JSON.parse(r.out)), '{"today":"2026-11-27","due":[],"unknown":[],"last_checkin":null,"today_checkin":null}', `err=${r.err}`);
});

// a second check-in on the same day: last_checkin is the earlier one, today_checkin today's own file
test("same-day re-run", () => {
  put("docs/business/checkins/2026-11-27.md", "Assignment: x · due 2026-12-01 · open\n");
  try {
    const j = JSON.parse(run(BIN, ["--today", "2026-11-27", "--root", T]).out);
    assert.equal(j.last_checkin.file, "docs/business/checkins/2026-11-01.md");
    assert.equal(j.today_checkin, "docs/business/checkins/2026-11-27.md");
  } finally {
    rmSync(join(T, "docs/business/checkins/2026-11-27.md"), { force: true });
  }
});

// a Windows checkout (core.autocrlf) gives CRLF files: the scan reads them as it reads LF ones
test("CRLF record files", () => {
  const W = tempDir("ak-reviews-crlf");
  const crlf = (rel: string, body: string): void => {
    mkdirSync(dirname(join(W, rel)), { recursive: true });
    writeFileSync(join(W, rel), body.replace(/\n/g, "\r\n"));
  };
  crlf("docs/business/launches/2026-08-01-solo-plan.md", `# Launch: the solo plan

Success metric: 40 paying solo users · pass 40 · judged 2026-08-29

## Side-effect checks

- Refunds · pass under 2 a week

Review on: 2026-08-29 · open
`);
  crlf("docs/business/checkins/2026-11-01.md", "# Check-in 2026-11-01\n\nAssignment: ship it · due 2026-11-10 · open\n");
  const j = JSON.parse(run(BIN, ["--today", "2026-11-27", "--root", W]).out);
  assert.equal(j.due[0].title, "Launch: the solo plan");
  assert.equal(j.due[0].launch.success_metric, "40 paying solo users · pass 40 · judged 2026-08-29");
  assert.deepStrictEqual(j.due[0].launch.side_effects, ["Refunds · pass under 2 a week"]);
  assert.equal(j.last_checkin.assignment, "ship it · due 2026-11-10 · open");
});

test("bad --today format", () => refuse(BIN, ["--today", "27-11-2026", "--root", T], "--today must be YYYY-MM-DD"));
test("unreal --today", () => refuse(BIN, ["--today", "2026-02-30", "--root", T], "--today is not a real date"));
test("missing root", () => refuse(BIN, ["--root", join(T, "nowhere")], "--root is not a directory"));
test("unknown flag", () => refuse(BIN, ["--since", "2026-01-01"], "unexpected argument"));
