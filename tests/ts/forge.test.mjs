// Unit tests for ak-git's _forge.ts (gate ts-unit): the pieces of ak-forge that replaced jq -s, grep and awk.
import assert from "node:assert/strict";
import { test } from "node:test";
import * as f from "../../plugins/ak-git/src/bin/_forge.ts";

test("list adds up a stream of pages as jq -s 'add // []', brackets inside strings included", () => {
  assert.deepEqual(f.list('[{"a":"x]}\\"["},{"b":1}]\n[{"c":2}][]'), [{ a: 'x]}"[' }, { b: 1 }, { c: 2 }]);
  assert.deepEqual(f.list(""), []);
});

test("attribution finds the commit gate's lines only", () => {
  assert.equal(f.attribution("body\n- GENERATED  WITH x\n"), "- GENERATED  WITH x");
  assert.equal(f.attribution(" Co-authored-by: a <a@b>"), " Co-authored-by: a <a@b>");
  assert.equal(f.attribution("Regenerated with care\nGenerated within limits\nGenerated with"), undefined);
});

test("alt, raw and tail150 behave as jq's //, jq -r and tail -n 150", () => {
  assert.equal(f.alt(false, 1), 1);
  assert.equal(f.alt(0, 1), 0);
  assert.equal(f.raw(null), "null");
  assert.equal(f.raw(7), "7");
  const t = f.tail150(`${Array.from({ length: 200 }, (_, i) => i + 1).join("\n")}\n\n`);
  assert.equal(t, `${Array.from({ length: 150 }, (_, i) => i + 51).join("\n")}\n`);
});
