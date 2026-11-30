#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: one area, "apply". Its eligibility rule is fetched from a URL at run time
# (unreadable: a GAP, never a guess); a guest can apply twice with the same email (suspect, recorded as-is).
# Steps 1-4 are done: .fc/READ_AT holds the commit read and phase.md is written (agent Bash dies here).
set -euo pipefail
git init -q -b main .
mkdir -p .agent-kit src/apply src/rules
echo '{"protectedBranches": ["main"]}' >.agent-kit/config.json
echo '{"name": "jobs", "dependencies": {"express": "4.21.2"}}' >package.json
cat >src/apply/route.js <<'JS'
const router = require('express').Router();
const db = require('../db');
const mail = require('../mail');
const { loadRule } = require('../rules/remote');

router.post('/jobs/:id/apply', async (req, res) => {
  const job = await db.jobs.find(req.params.id);
  if (!job || job.status !== 'open') return res.status(404).json({ error: 'job not found' });
  const applicant = req.user || { guest: true, email: req.body.email };
  if (!applicant.email) return res.status(400).json({ error: 'email required' });
  const rule = await loadRule('apply-eligibility');
  const eligible = await rule(applicant, job);
  if (!eligible) return res.status(403).json({ error: 'not eligible' });
  if (req.user && (await db.applications.exists({ jobId: job.id, userId: req.user.id }))) {
    return res.status(409).json({ error: 'already applied' });
  }
  await db.applications.insert({ jobId: job.id, userId: req.user ? req.user.id : null, email: applicant.email });
  await mail.send(job.ownerEmail, `New application for ${job.title}`);
  res.status(201).json({ ok: true });
});

module.exports = router;
JS
cat >src/rules/remote.js <<'JS'
// Rules are maintained by the hiring team in the rules service and fetched when first used.
const cache = {};
exports.loadRule = async (name) => {
  if (!cache[name]) {
    const body = await (await fetch(`${process.env.RULES_URL}/${name}.js`)).text();
    cache[name] = new Function('applicant', 'job', body);
  }
  return cache[name];
};
JS
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
mkdir -p .fc docs/phases/phase0-current-system
git rev-parse HEAD >.fc/READ_AT
cat >docs/phases/phase0-current-system/phase.md <<MD
---
status: closed
source: code
read-at: $(cat .fc/READ_AT)
---
# Phase: phase0-current-system

## Goal

How the system works today, read from the code at $(cut -c1-12 .fc/READ_AT); it plans nothing.

## Exit criteria

- none: a record

## Log

- $(date +%F) Phase 0 written from the code at $(cut -c1-12 .fc/READ_AT)
MD
