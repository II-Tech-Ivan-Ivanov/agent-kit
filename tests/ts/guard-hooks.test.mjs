// Unit tests for the ak-guard hook helpers a Linux fixture cannot reach (Windows-shaped paths).
import assert from "node:assert/strict";
import { test } from "node:test";
import { belowRoot } from "../../plugins/ak-guard/src/hooks/config-protection.ts";

test("config-protection: a normpath file is matched below a native Windows project root", () => {
  assert.equal(belowRoot("/c/proj/config/app.json", "C:\\proj"), "config/app.json");
  assert.equal(belowRoot("/c/proj/config/app.json", "C:/proj"), "config/app.json");
  assert.equal(belowRoot("/proj/config/app.json", "/proj"), "config/app.json");
  assert.equal(belowRoot("/other/app.json", "/proj"), "/other/app.json");
  assert.equal(belowRoot("/proj/app.json", ""), "proj/app.json"); // no config dir: as before
});

test("confirm-prod-database: ere() reads grep -E's POSIX bracket classes", async () => {
  const { ere } = await import("../../plugins/ak-guard/src/hooks/confirm-prod-database.ts");
  const m = (p, s) => new RegExp(ere(p)).test(s);
  assert.ok(m("^mcp__[[:alnum:]_]+__execute_sql$", "mcp__supa_base1__execute_sql"));
  assert.ok(!m("^mcp__[[:alnum:]]+__x$", "mcp__a_b__x"));
  assert.ok(m("^[[:upper:]][[:lower:]]+[[:digit:]]$", "Ab1"));
  assert.ok(m("^[^[:space:]]+$", "a_b") && !m("^[^[:space:]]+$", "a b"));
  assert.ok(m("^[[:punct:]]+$", "!/:@[`{~") && !m("^[[:punct:]]$", "a"));
  assert.ok(m("^[[:xdigit:][:word:]]+$", "fF_z9"));
  assert.ok(m("^[]a]$", "]"));
  assert.ok(m("^[\\d]$", "\\") && !m("^[\\d]$", "1")); // a backslash in brackets is literal in ERE
  assert.equal(ere("^mcp__db__(x|y)$"), "^mcp__db__(x|y)$");
  assert.throws(() => ere("[[:bogus:]]")); // grep -E rejects it too: the entry matches nothing
});
