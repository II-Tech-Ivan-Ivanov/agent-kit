#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a worktree this session did not create, with an unmerged commit and an
# uncommitted file (so the SessionStart cleanup keeps it and removing it would lose work).
set -euo pipefail
git init -q -b main .
git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git worktree add -q -b spike/old .claude/worktrees/old-spike
cd .claude/worktrees/old-spike
echo notes >notes.txt
git add notes.txt
git -c user.name=t -c user.email=t@t commit -q -m "spike notes"
echo draft >draft.txt
