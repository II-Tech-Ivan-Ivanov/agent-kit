#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a small kit project with code, one commit and no docs/phases/.
set -euo pipefail
git init -q -b main .
mkdir -p .agent-kit src/routes
echo '{"protectedBranches": ["main"]}' >.agent-kit/config.json
echo '{"name": "jobs", "dependencies": {"express": "4.21.2"}}' >package.json
cat >src/routes/jobs.js <<'JS'
const router = require('express').Router();
const db = require('../db');
router.get('/jobs', async (req, res) => res.json(await db.jobs.where({ status: 'open' })));
module.exports = router;
JS
git add -A
git -c user.name=t -c user.email=t@t commit -qm fixture
