// Unit tests for the ak-discipline hook a fixture cannot reach cheaply (a transcript past what one read can hold).
import assert from "node:assert/strict";
import { closeSync, ftruncateSync, mkdirSync, openSync, rmSync, writeFileSync, writeSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { tempDir } from "../../scripts/lib/harness.ts";
import contextLimit from "../../plugins/ak-discipline/src/hooks/context-limit.ts";

test("context-limit: reads only the transcript's tail, so a transcript of any size still decides", () => {
  const proj = tempDir("ak-context");
  try {
    mkdirSync(join(proj, ".agent-kit"));
    writeFileSync(join(proj, ".agent-kit", "config.json"), JSON.stringify({ context: { warnTokens: 600000, stopTokens: 700000 } }));
    // A sparse 2 GiB head (no disk, larger than one read can hold), then a newline and the last 150 records
    // (1 KiB each, so the read from the end has to grow past its first chunk).
    const file = join(proj, "s.jsonl");
    const fd = openSync(file, "w");
    ftruncateSync(fd, 2 ** 31 + 1);
    const usage = (cacheRead) => JSON.stringify({ type: "assistant", pad: "x".repeat(1024), message: { usage: { input_tokens: 2, cache_creation_input_tokens: 1000, cache_read_input_tokens: cacheRead } } });
    const tail = ["", ...Array.from({ length: 149 }, () => usage(1)), usage(708998), ""].join("\n");
    writeSync(fd, tail, 2 ** 31 + 1);
    closeSync(fd);
    const payload = (event, tool) => ({ hook_event_name: event, session_id: "big", transcript_path: file, cwd: proj, tool_name: tool, tool_input: { command: "git status" } });
    const r = JSON.parse(contextLimit(payload("PreToolUse", "Bash"))?.out ?? "{}").hookSpecificOutput;
    assert.equal(r?.permissionDecision, "deny");
    assert.match(r?.permissionDecisionReason ?? "", /about 710000 tokens/);
    assert.equal(contextLimit(payload("PreToolUse", "AskUserQuestion")), undefined);
  } finally {
    rmSync(proj, { recursive: true, force: true });
  }
});
