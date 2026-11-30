# Work state: feat-login

- Branch: feat/login
- Worktree: (the repo root)
- Commit: 1a2b3c4 login redirect fix
- PR: none
- Saved: 2026-11-26 09:00

## Where it stopped

Login redirect loop fixed; stopped while writing the test for expired tokens.

## Next step

Write the expired-token test in tests/auth.test.ts.

## Done (with evidence)

- Fixed the login redirect loop — src/auth.ts:42; `npm test` passed, 12 passing.

## Failed — do not retry

- Upgrading jose to v5 — the build broke with ERR_REQUIRE_ESM; reverted.

## Open questions

1. Should we drop Node 18 support?

## Files touched

none

## Last failing gate

none
