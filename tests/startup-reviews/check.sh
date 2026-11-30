#!/usr/bin/env bash
# Proves ak-startup-reviews (ak-startup), the /startup.checkin scan: due reviews with their kill criteria, test or
# launch checks, superseded decisions, a re-tested idea's newest test, every unknown review line (per line, and a
# board/decide file with none; an engineering ADR is skipped), the last earlier check-in's assignment, today's check-in file, and that a bad --today exits 2 with nothing on stdout.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$KIT/plugins/ak-startup/bin/ak-startup-reviews"
pass=0
failn=0
ok() { pass=$((pass + 1)); echo "PASS $1"; }
no() { failn=$((failn + 1)); echo "FAIL $1"; }
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

mkdir -p "$T/docs/decisions" "$T/docs/business/ideas" "$T/docs/business/launches" "$T/docs/business/checkins"
cd "$T" || exit 1
cat >docs/decisions/2026-10-01-board-pricing-tiers.md <<'MD'
# Board: add a third pricing tier

Kill criteria: fewer than 20 paid upgrades to the new tier by 2026-11-01

Review on: 2026-11-01 · open
MD
cat >docs/decisions/2026-10-02-board-office-move.md <<'MD'
# Board: move to a larger office

Kill criteria: headcount above 15 before 2099-01-01

Review on: 2099-01-01 · open
MD
cat >docs/decisions/2026-10-05-board-hire-sales-lead.md <<'MD'
# Board: hire a first sales lead

Review on: early December · open
MD
cat >docs/decisions/2026-10-20-decide-tiers-again.md <<'MD'
# Decision: two tiers after all

> **Supersedes**: docs/decisions/2026-10-01-board-pricing-tiers.md

Kill criteria: churn above 5% by 2026-12-20

Review on: 2026-12-20 · open
MD
cat >docs/decisions/2026-09-01-board-closed.md <<'MD'
# Board: closed and dropped

Review on: 2026-10-01 · done 2026-10-02
Review on: none · 2026-10-02
MD
cat >docs/decisions/2026-09-02-board-no-line.md <<'MD'
# Board: no review line
MD
: >docs/decisions/2026-09-03-board-empty.md
cat >docs/decisions/0001-use-postgres.md <<'MD'
# 1. Use PostgreSQL

Status: accepted
MD
cat >docs/business/ideas/2026-10-20-team-plan.md <<'MD'
# Idea: a team plan for agencies

Verdict: NEEDS EVIDENCE

Next: landing page to 200 agency contacts · pass 10 pre-orders · fail 3 pre-orders · sample 200 · due 2026-11-01

Review on: 2026-11-01 · done 2026-11-02

Next: landing page to 400 agency contacts · pass 20 pre-orders · fail 5 pre-orders · sample 400 · due 2026-11-10

Review on: 2026-11-10 · open
MD
cat >docs/business/ideas/2026-10-21-go-idea.md <<'MD'
# Idea: no review needed

Verdict: GO
MD
cat >docs/business/ideas/2026-10-22-bad-date.md <<'MD'
# Idea: a test with an impossible date

Verdict: NEEDS EVIDENCE

Review on: 2026-02-30 · open
MD
cat >docs/business/launches/2026-08-01-solo-plan.md <<'MD'
# Launch: the solo plan

Success metric: 40 paying solo users · pass 40 · judged 2026-08-29
Retention check: solo users still active · pass 30 · judged 2026-10-30

## Side-effect checks

- Support tickets · pass under 30 a week
- Refunds · pass under 2 a week

Stop threshold: more than 5 refunds in the first week · called by the founder

Review on: 2026-08-29 · done 2026-08-29
Review on: 2026-10-30 · open
Review on: 2026-10-3 · open
MD
cat >docs/business/checkins/2026-10-01.md <<'MD'
# Check-in 2026-10-01

Assignment: talk to 5 customers · due 2026-10-15 · open
MD
cat >docs/business/checkins/2026-11-01.md <<'MD'
# Check-in 2026-11-01

Assignment: ship the pre-order page · due 2026-11-10 · open
MD

want='{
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
}'
got="$("$BIN" --today 2026-11-27 --root "$T" 2>&1 | jq -cS . 2>&1)"
if [ "$got" = "$(jq -cS . <<<"$want")" ]; then ok "scan"; else no "scan: got $got"; fi

empty="$(mktemp -d)"
got="$("$BIN" --today 2026-11-27 --root "$empty" 2>&1 | jq -c . 2>&1)"
rm -rf "$empty"
if [ "$got" = '{"today":"2026-11-27","due":[],"unknown":[],"last_checkin":null,"today_checkin":null}' ]; then ok "empty record"
else no "empty record: got $got"; fi

# a second check-in on the same day: last_checkin is the earlier one, today_checkin today's own file
echo 'Assignment: x · due 2026-12-01 · open' >"$T/docs/business/checkins/2026-11-27.md"
if "$BIN" --today 2026-11-27 --root "$T" | jq -e '.last_checkin.file == "docs/business/checkins/2026-11-01.md"
  and .today_checkin == "docs/business/checkins/2026-11-27.md"' >/dev/null; then ok "same-day re-run"
else no "same-day re-run: $("$BIN" --today 2026-11-27 --root "$T" 2>&1 | jq -c '{last_checkin, today_checkin}' 2>&1)"; fi
rm -f "$T/docs/business/checkins/2026-11-27.md"

# refuse <label> <stderr text> <args...>: exit 2, empty stdout, the reason on stderr
refuse() {
  local label="$1" want="$2" out err rc
  shift 2
  err="$(mktemp)"
  out="$("$BIN" "$@" 2>"$err")"
  rc=$?
  if [ "$rc" = 2 ] && [ -z "$out" ] && grep -qF -- "$want" "$err"; then ok "$label"; else no "$label: rc=$rc out=$out err=$(cat "$err")"; fi
  rm -f "$err"
}
refuse "bad --today format" "--today must be YYYY-MM-DD" --today 27-11-2026 --root "$T"
refuse "unreal --today" "--today is not a real date" --today 2026-02-30 --root "$T"
refuse "missing root" "--root is not a directory" --root "$T/nowhere"
refuse "unknown flag" "unexpected argument" --since 2026-01-01

echo "startup-reviews: $pass passed, $failn failed"
[ "$failn" = 0 ]
