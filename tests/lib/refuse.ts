// Shared by the bin suites: a bad invocation exits 2, prints nothing on stdout and says why on stderr.
import assert from "node:assert/strict";
import { run, type RunOpts } from "../../scripts/lib/harness.ts";

export function refuse(bin: string, args: string[], want: string, opts: RunOpts = {}): void {
  const r = run(bin, args, opts);
  const msg = `rc=${r.code} out=${r.out} err=${r.err}`;
  assert.equal(r.code, 2, msg);
  assert.equal(r.out.replace(/\n+$/, ""), "", msg);
  assert.ok(r.err.includes(want), msg);
}
