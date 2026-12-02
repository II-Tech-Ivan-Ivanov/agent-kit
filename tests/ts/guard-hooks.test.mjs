// Unit tests for the ak-guard hook helpers a Linux fixture cannot reach (Windows-shaped paths).
import assert from "node:assert/strict";
import { homedir } from "node:os";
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

test("careful-destructive-commands: a long run of git words stays linear (a hook past its timeout fails open)", async () => {
  const { default: careful } = await import("../../plugins/ak-guard/src/hooks/careful-destructive-commands.ts");
  const strict = process.env.HOOK_CAREFUL_STRICT;
  try {
    for (const on of ["off", "on"]) {
      process.env.HOOK_CAREFUL_STRICT = on;
      for (const [pad, tail, want] of [
        ['git -c "a=b" ', "clean -fd", "ask"],
        ["git checkout a ", "x", undefined],
        ["git commit a ", "x", undefined],
      ]) {
        const t = performance.now();
        // cwd: the home dir, not this linked worktree (its own scope lets clean -f pass)
        const r = careful({ tool_name: "Bash", tool_input: { command: pad.repeat(20000) + tail }, cwd: homedir() });
        const ms = performance.now() - t;
        assert.ok(ms < 3000, `${pad}… strict=${on}: ${Math.round(ms)} ms`);
        assert.equal(JSON.parse(r?.out ?? "{}").hookSpecificOutput?.permissionDecision, want, `${pad}… strict=${on}`);
      }
    }
  } finally {
    if (strict === undefined) delete process.env.HOOK_CAREFUL_STRICT;
    else process.env.HOOK_CAREFUL_STRICT = strict;
  }
});

// A fixture's command is fixed text: a literal PID of a live process is only reachable from here.
test("careful-destructive-commands: kill passes only for literal PIDs this session started", { skip: process.platform === "win32" }, async () => {
  const { spawn } = await import("node:child_process");
  const { default: careful } = await import("../../plugins/ak-guard/src/hooks/careful-destructive-commands.ts");
  const lead = (env) => spawn(process.execPath, ["-e", "setTimeout(() => {}, 10000)"], { detached: true, stdio: "ignore", env: { ...process.env, ...env } });
  const own = lead({ CLAUDE_CODE_SESSION_ID: "sess-g" });
  const other = lead({ CLAUDE_CODE_SESSION_ID: "someone-else" });
  const decide = (command) => JSON.parse(careful({ tool_name: "Bash", tool_input: { command }, cwd: homedir(), session_id: "sess-g" })?.out ?? "{}").hookSpecificOutput;
  try {
    await new Promise((r) => setTimeout(r, 300));
    assert.equal(decide(`kill -TERM ${own.pid}`), undefined);
    assert.equal(decide(`kill -s TERM ${own.pid} 2>/dev/null`), undefined);
    assert.match(decide(`kill ${other.pid}`)?.permissionDecisionReason ?? "", new RegExp(`PID ${other.pid}`));
    // a process group (even its own) or every process (-1) asks; so does a PID the guard cannot read literally
    assert.match(decide(`kill -TERM -${own.pid}`)?.permissionDecisionReason ?? "", /process group/);
    assert.match(decide(`kill -9 -1`)?.permissionDecisionReason ?? "", /every process/);
    // a PID from a variable: a plain NAME=value fills it in; one in a subshell, behind && or ||, or unset does not
    assert.equal(decide(`P=${own.pid}; kill -TERM $P`), undefined);
    for (const pre of [`(P=${own.pid}); `, `false && P=${own.pid}; `, `true || P=${own.pid}; `, `P=${own.pid}; unset P; `])
      assert.match(decide(`${pre}kill -TERM $P`)?.permissionDecisionReason ?? "", /not a literal PID/, pre);
  } finally {
    own.kill();
    other.kill();
  }
});

test("ownPid: on macOS a process whose environment ps hides is judged by its nearest parent that shows one", { skip: process.platform !== "darwin" }, async () => {
  const { spawn } = await import("node:child_process");
  const lib = await import("../../plugins/ak-guard/src/lib.ts");
  // node (environment shown) starts /bin/sleep (a platform binary: environment hidden) and prints its pid
  const parent = spawn(process.execPath, ["-e", "const c = require('child_process').spawn('/bin/sleep', ['10'], { stdio: 'ignore' }); console.log(c.pid); setTimeout(() => c.kill(), 9000)"], {
    stdio: ["ignore", "pipe", "ignore"],
    env: { ...process.env, CLAUDE_CODE_SESSION_ID: "sess-h" },
  });
  try {
    const pid = (await new Promise((r) => parent.stdout.once("data", r))).toString().trim();
    await new Promise((r) => setTimeout(r, 200));
    assert.ok(lib.ownPid(pid, "sess-h"));
    assert.ok(!lib.ownPid(pid, "other"));
  } finally {
    parent.kill();
  }
});
