#!/usr/bin/env node
// Runs the hook decision-table fixtures (tests/README.md). Usage: run-hook-fixtures.ts [--root DIR] [--self-test | --mutate | --red-on-base REF] [case.json | dir ...]
// Refuse a Node older than 24 before loading anything that needs it (scripts/package.json is "type": "module").
const major = Number(process.versions.node.split(".")[0]);
if (major < 24) {
  process.stderr.write(`agent-kit needs Node.js >= 24 (found v${process.versions.node}): install it; ak-doctor names the fix\n`);
  process.exit(1);
}
await import("./lib/hook-runner.ts")
  .then(async (m) => { process.exitCode = await m.main(process.argv.slice(2)); })
  .catch((e) => { console.log(`FAIL run-hook-fixtures — ${String(e?.stack ?? e).replaceAll("\n", " ")}`); process.exitCode = 1; });
