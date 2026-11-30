// Unit tests for plugins/*/src/lib.ts (gate ts-unit: node --test tests/ts/). The shell readers are held to
// golden/shell.json, what the bash originals made of every Bash command in tests/hooks: it was written by
// tests/ts/make-golden.sh from the bash readers at commit 9ca89c7 (`git show 9ca89c7:plugins/ak-guard/hooks/_lib.sh`;
// both files are gone since), and stays the spec.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { createServer } from "node:net";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import * as lib from "../../plugins/ak-guard/src/lib.ts";

const golden = JSON.parse(readFileSync(new URL("golden/shell.json", import.meta.url), "utf8"));
const env = { home: golden.home, tmp: golden.tmp };

for (const [name, fn] of [
  ["bashSrc", (c) => lib.bashSrc(c.cmd)],
  ["bashLines", (c) => lib.bashLines(c.cmd, env)],
  ["bashPaths", (c) => lib.bashPaths(c.cmd, env)],
  ["dataStripped", (c) => lib.dataStripped(c.src)],
  ["quotedWords", (c) => lib.quotedWords(c.src)],
  ["shellPayloads", (c) => lib.shellPayloads(c.cmd)],
]) {
  const key = { bashSrc: "src", bashLines: "lines", bashPaths: "paths", dataStripped: "scan", quotedWords: "words", shellPayloads: "payloads" }[name];
  test(`${name} matches the bash original on ${golden.cases.length} fixture commands`, () => {
    const bad = golden.cases.filter((c) => JSON.stringify(fn(c)) !== JSON.stringify(c[key]));
    assert.deepEqual(bad.slice(0, 3).map((c) => ({ cmd: c.cmd, want: c[key], got: fn(c) })), []);
  });
}

test("bashSrc drops heredoc bodies unless a shell reads them", () => {
  assert.equal(lib.bashSrc("cat <<EOF > f\nrm -rf /\nEOF\nls"), "cat <<EOF > f\nls");
  assert.equal(lib.bashSrc("cat <<-'X'\n\trm -rf /\n\tX\nls"), "cat <<-'X'\nls");
  assert.equal(lib.bashSrc("bash -e <<EOF\nrm -rf /\nEOF"), "bash -e <<EOF\nrm -rf /\nEOF");
  assert.equal(lib.bashSrc("cat <<EOF | sh\nrm x\nEOF"), "cat <<EOF | sh\nrm x\nEOF");
});

test("bashLines segments, tracks cd and marks substitutions", () => {
  const L = (s) => lib.bashLines(s, { home: "/h", tmp: "/t" });
  assert.deepEqual(L("cd /a && git commit -m x; ls"), ["/a\tcd /a", "/a\tgit commit -m x", "/a\tls"]);
  assert.deepEqual(L("echo $(rm -rf b) | x"), ["\trm -rf b", "\techo @CS@", "\tx"]);
  assert.deepEqual(L('echo "$(rm -rf b)"'), ["\techo @Q@"]); // a double-quoted $(...) is data here; dataStripped() reads it
  assert.deepEqual(L("d=$(mktemp -d) && rm -r $d/x"), ["\td=@TMP@", "\trm -r @TMP@/x"]);
  assert.deepEqual(L("test -d b && cd b; ls"), ["\ttest -d b", "b\tcd b", `${lib.U}\tls`]);
  assert.deepEqual(L("echo 'a b' \"c;d\" ~/x # rm"), [`\techo a${lib.SP}b @Q@ /h/x`]);
});

test("skipWrappers steps over env, nice, timeout and keywords", () => {
  const k = (s) => lib.skipWrappers(s.split(" "));
  assert.deepEqual(k("A=1 env -u X FOO=2 nice -n 5 timeout -s KILL 10 git commit"), { k: 12, chdir: false });
  assert.deepEqual(k("env -C /x git commit"), { k: 3, chdir: true });
  assert.deepEqual(k("command -p exec nohup time git"), { k: 5, chdir: false });
  assert.deepEqual(k("git commit"), { k: 0, chdir: false });
});

test("gitArgs reads -C, -c and --git-dir before the subcommand", () => {
  const r = (p, from) => (p.startsWith("/") ? p : `${from}/${p}`);
  assert.deepEqual(lib.gitArgs("git -C sub -c a=b --no-pager push".split(" "), 0, "/w", r), { sub: "push", i: 6, dir: "/w/sub" });
  assert.deepEqual(lib.gitArgs("git --git-dir=/x commit".split(" "), 0, "/w", r), { sub: "commit", i: 2, dir: "$GIT_DIR" });
  assert.deepEqual(lib.gitArgs(["git", "-C", "@CS@", "commit"], 0, "/w", r), { sub: "commit", i: 3, dir: "$DIR" });
  assert.deepEqual(lib.gitArgs(["git", "--version"], 0, "/w", r), { sub: "", i: 2, dir: "/w" });
});

test("GIT_RE, WRAPPED_RE, prefixRe and attribution", () => {
  const push = new RegExp(`${lib.GIT_RE}push`);
  assert.ok(lib.grepE("x; git -C /a --no-pager push -f", push));
  assert.ok(!lib.grepE("git\npush", push));
  assert.ok(lib.grepE("bash -lc 'rm -rf /'", lib.WRAPPED_RE));
  assert.ok(lib.grepE("PWSH.exe -NoProfile -Command x", lib.WRAPPED_RE));
  assert.ok(!lib.grepE("bashful -c", lib.WRAPPED_RE));
  assert.ok(new RegExp(lib.prefixRe("npm run dev")).test("npm  run\tdev --port 1"));
  assert.ok(!new RegExp(lib.prefixRe("npm run dev")).test("npm run devtools"));
  assert.equal(lib.prefixRe("a.b(c)"), String.raw`\ba\.b\(c\)`);
  assert.ok(lib.attributed('git commit -m "x\\n\\nCo-authored-by: A <a@b>"'));
  assert.ok(lib.attributed("git commit --trailer=Co-authored-by=A"));
  assert.ok(lib.attributed("🤖 Generated with Claude"));
  assert.ok(!lib.attributed("git commit -m 'co-authored-by is banned here'"));
});

test("GIT_RE reads 30 options in well under a second and knows git's other names", () => {
  const push = new RegExp(`${lib.GIT_RE}push`);
  for (const opt of ["--ab ", "-C ", "-c ", "-C x "]) {
    const t = Date.now();
    assert.ok(!push.test(`git ${opt.repeat(30)}x`), opt);
    assert.ok(Date.now() - t < 1000, `${opt}: ${Date.now() - t} ms`);
  }
  for (const g of ["GIT", "git.exe", "Git.EXE", "/c/Git/cmd/git.exe"]) assert.ok(push.test(`${g} push`), g);
  for (const w of ["git", "GIT", "git.exe", "/usr/bin/Git.Exe", "C:/Git/cmd/git.exe"]) assert.ok(lib.isGit(w), w);
  for (const w of ["", "gitk", "git-lfs", "mygit", "git.exe.bak"]) assert.ok(!lib.isGit(w), w);
});

test("branchMatch: an entry with * ? [ is a glob whose * crosses /", () => {
  const p = ["main", "release/*", "hotfix-?", "v[0-9]*"];
  for (const b of ["main", "release/1.2/rc", "hotfix-1", "v2.0"]) assert.ok(lib.branchMatch(b, p), b);
  for (const b of ["", "mainline", "hotfix-12", "vx", "Main"]) assert.ok(!lib.branchMatch(b, p), b);
  assert.ok(lib.branchMatch("a", ["[!b]"]));
  assert.ok(!lib.branchMatch("b", ["[!b]"]));
});

test("protectedNames and devFallback read the config as jq does", () => {
  const cfg = { protectedBranches: ["release/*", "develop", 3], branchStrategy: { development: "dev", production: "prod" } };
  assert.deepEqual(lib.protectedNames(cfg), ["release/*", "develop", "dev", "prod"]);
  assert.equal(lib.devFallback(cfg), "develop");
  assert.deepEqual(lib.protectedNames({ protectedBranches: "main" }), []);
  assert.deepEqual(lib.protectedNames(undefined), []);
});

test("normpath, abspath, secretFile", () => {
  assert.equal(lib.normpath("C:\\w\\b.txt"), "/c/w/b.txt");
  assert.equal(lib.abspath("x/y", "/w/"), "/w/x/y");
  assert.ok(lib.secretFile("/p/.env.local") && lib.secretFile("/h/.aws/credentials") && lib.secretFile("/p/id_ed25519"));
  assert.ok(!lib.secretFile("/p/.env.example") && !lib.secretFile("/p/id_ed25519.pub") && !lib.secretFile("/p/env"));
});

test("realpath and scratch", { skip: process.platform === "win32" && "POSIX paths; Windows temp roots are Task 2" }, () => {
  const d = realpathSync(mkdtempSync(join(tmpdir(), "ak-lib-")));
  try {
    mkdirSync(join(d, "real"));
    symlinkSync(join(d, "real"), join(d, "link"));
    symlinkSync(join(d, "nowhere"), join(d, "dangling"));
    assert.equal(lib.realpath(`${d}/link/../link/new/f`), `${d}/real/new/f`);
    assert.equal(lib.realpath(`${d}/dangling`), `${d}/nowhere`);
    assert.equal(lib.realpath("/"), "");
    const saved = { ...process.env };
    process.env.CLAUDE_CODE_TMPDIR = d;
    const root = join(d, `claude-${process.getuid?.() ?? 0}`);
    mkdirSync(join(root, "s"), { recursive: true });
    assert.ok(lib.scratch(`${root}/s/x`, "/elsewhere"));
    assert.ok(!lib.scratch(`${root}/s/x`, `${root}/s`)); // inside the project: not scratch
    assert.ok(lib.scratch("@TMP@/a", "") && !lib.scratch("@TMP@/../a", ""));
    assert.ok(!lib.scratch("rel/x", ""));
    process.env = saved;
  } finally {
    rmSync(d, { recursive: true, force: true });
  }
});

test("combine: deny > ask > allow, block wins, texts joined; one result untouched", () => {
  const one = lib.deny("a");
  assert.equal(lib.combine([undefined, one]), one);
  const r = JSON.parse(lib.combine([lib.ask("q"), lib.deny("d1"), lib.context("PreToolUse", "c"), lib.deny("d2")]).out);
  assert.deepEqual(r.hookSpecificOutput, { hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: "d1\nd2", additionalContext: "c" });
  assert.deepEqual(lib.combine([lib.ask("q"), { code: 2, err: "stop\n" }]), { code: 2, err: "stop\n" });
  assert.deepEqual(JSON.parse(lib.combine([lib.block("b"), lib.shown("s")]).out), { decision: "block", reason: "b", systemMessage: "s" });
  assert.equal(lib.pretty({ a: "\x7f" }), '{\n  "a": "\\u007f"\n}\n');
});

test("processes: procSource override, cwds, ownPid, listeners", { skip: lib.procSource() === "none" }, async () => {
  const saved = process.env.AK_PROC_SOURCE;
  process.env.AK_PROC_SOURCE = "none";
  assert.equal(lib.cwds(), undefined);
  assert.equal(lib.listeners(), undefined);
  assert.equal(lib.ownPid(String(process.pid), "s"), false);
  if (saved === undefined) delete process.env.AK_PROC_SOURCE;
  else process.env.AK_PROC_SOURCE = saved;
  const child = spawn(process.execPath, ["-e", "setTimeout(() => {}, 5000)"], { cwd: tmpdir(), env: { ...process.env, CLAUDE_CODE_SESSION_ID: "sess-1" } });
  try {
    await new Promise((r) => setTimeout(r, 200));
    assert.ok(lib.ownPid(String(child.pid), "sess-1"));
    assert.ok(!lib.ownPid(String(child.pid), "other"));
    assert.deepEqual(lib.cwds(String(child.pid)), [[String(child.pid), realpathSync(tmpdir())]]);
  } finally {
    child.kill();
  }
  const ls = lib.listeners();
  if (ls === undefined) return; // no ss here
  const srv = createServer().listen(0, "127.0.0.1");
  await new Promise((r) => srv.once("listening", r));
  try {
    const port = String(srv.address().port);
    assert.ok(lib.listeners().some(([p, pid]) => p === port && pid === String(process.pid)));
  } finally {
    srv.close();
  }
});

test("configDir and akConfig merge config.local.json over config.json", () => {
  const d = realpathSync(mkdtempSync(join(tmpdir(), "ak-cfg-")));
  try {
    mkdirSync(join(d, ".agent-kit"));
    mkdirSync(join(d, "sub"));
    writeFileSync(join(d, ".agent-kit/config.json"), '{"a": {"b": 1, "c": [1]}, "d": 1}');
    writeFileSync(join(d, ".agent-kit/config.local.json"), '{"a": {"c": [2]}, "d": null}');
    assert.equal(lib.configDir(join(d, "sub")), d);
    assert.deepEqual(lib.akConfig(join(d, "sub")), { a: { b: 1, c: [2] }, d: null });
    writeFileSync(join(d, ".agent-kit/config.local.json"), " \n"); // jq -s slurps no value: an empty local merges as {}
    assert.deepEqual(lib.akConfig(d), { a: { b: 1, c: [1] }, d: 1 });
    writeFileSync(join(d, ".agent-kit/config.local.json"), "[1]");
    assert.equal(lib.akConfig(d), undefined);
  } finally {
    rmSync(d, { recursive: true, force: true });
  }
});

test("bashLines reads a 200 KB word in linear time", () => {
  const t = Date.now();
  lib.bashLines(`rm -rf src ${"x".repeat(200000)}`);
  assert.ok(Date.now() - t < 2000, `${Date.now() - t} ms`);
});

test("globRe nocase, homeDir and fsPath", () => {
  assert.ok(lib.globRe(".eslintrc*", true).test(".ESLINTRC.json"));
  assert.ok(!lib.globRe(".eslintrc*").test(".ESLINTRC.json"));
  assert.equal(lib.homeDir(), process.env.HOME || homedir());
  assert.equal(lib.fsPath("/c/Users/x"), process.platform === "win32" ? "C:/Users/x" : "/c/Users/x");
  assert.equal(lib.fsPath("/c"), process.platform === "win32" ? "C:/" : "/c");
  assert.equal(lib.fsPath("/tmp/x"), "/tmp/x"); // not a one-letter first segment
});

test("Windows process source: netstat listeners, no cwds or session env", () => {
  const netstat = [
    "Active Connections",
    "  Proto  Local Address          Foreign Address        State           PID",
    "  TCP    0.0.0.0:135            0.0.0.0:0              LISTENING       1044",
    "  TCP    127.0.0.1:3000         0.0.0.0:0              ABHÖREN         4242", // a translated state word
    "  TCP    127.0.0.1:50000        127.0.0.1:3000         ESTABLISHED     77",
    "  TCP    [::]:5173              [::]:0                 LISTENING       99\r",
    "  UDP    0.0.0.0:5353           *:*                                    12",
  ].join("\n");
  assert.deepEqual(lib.netstatListeners(netstat), [["135", "1044"], ["3000", "4242"], ["5173", "99"]]);
  const saved = process.env.AK_PROC_SOURCE;
  process.env.AK_PROC_SOURCE = "win";
  try {
    assert.equal(lib.procSource(), "win");
    assert.equal(lib.cwds(), undefined);
    assert.equal(lib.ownPid(String(process.pid), "s"), false);
    assert.equal(lib.procArgs("x; rm -rf /"), "");
  } finally {
    if (saved === undefined) delete process.env.AK_PROC_SOURCE;
    else process.env.AK_PROC_SOURCE = saved;
  }
});

test("procArgs: the command line of a live process", { skip: lib.procSource() === "none" }, () => {
  assert.match(lib.procArgs(String(process.pid)), /node/i);
  assert.equal(lib.procArgs("999999999"), "");
});

test("gitBash: AK_BASH, else bash off Windows; on Windows Git Bash, never the WSL launcher", () => {
  const has = (...files) => (p) => files.includes(p.replace(/\\/g, "/"));
  assert.equal(lib.gitBash({ AK_BASH: "/opt/bash" }, "linux", has()), "/opt/bash");
  assert.equal(lib.gitBash({}, "darwin", has()), "bash");
  assert.equal(lib.gitBash({}, "win32", has("C:/Program Files/Git/bin/bash.exe")), "C:/Program Files/Git/bin/bash.exe");
  // the WSL launchers on PATH and as AK_BASH are passed over; the Git install beside git.exe wins
  const PATH = "C:\\Windows\\System32;C:\\Users\\user\\AppData\\Local\\Microsoft\\WindowsApps;D:\\Git\\cmd";
  const wsl = ["C:/Windows/System32/bash.exe", "C:/Windows/System32/git.exe", "C:/Users/user/AppData/Local/Microsoft/WindowsApps/bash.exe"];
  const env = { PATH, AK_BASH: "C:\\Windows\\System32\\bash.exe" };
  assert.equal(lib.gitBash(env, "win32", has(...wsl, "D:/Git/cmd/git.exe", "D:/Git/bin/bash.exe")).replace(/\\/g, "/"), "D:/Git/bin/bash.exe");
  assert.equal(lib.gitBash({ PATH: "D:\\Git\\mingw64\\bin" }, "win32", has("D:/Git/mingw64/bin/git.exe", "D:/Git/bin/bash.exe")).replace(/\\/g, "/"), "D:/Git/bin/bash.exe");
  // nothing but WSL: the default path (the spawn fails) rather than a WSL bash
  const got = lib.gitBash({ PATH }, "win32", has(...wsl));
  assert.equal(got, "C:/Program Files/Git/bin/bash.exe");
  assert.doesNotMatch(got, /system32|windowsapps/i);
});

test("startTime: ps lstart squeezed; Windows (no ps) answers empty without spawning", () => {
  const dir = mkdtempSync(join(tmpdir(), "ak-ps-"));
  writeFileSync(join(dir, "ps"), "#!/bin/sh\necho '  Mon Nov 30   10:00:00 2026  '\n", { mode: 0o755 });
  const saved = { PATH: process.env.PATH, AK_PROC_SOURCE: process.env.AK_PROC_SOURCE };
  process.env.PATH = `${dir}:${saved.PATH}`;
  try {
    process.env.AK_PROC_SOURCE = "proc";
    if (process.platform !== "win32") assert.equal(lib.startTime(process.pid), "Mon Nov 30 10:00:00 2026");
    assert.equal(lib.startTime("1; rm -rf /"), "");
    process.env.AK_PROC_SOURCE = "win";
    assert.equal(lib.startTime(process.pid), "");
  } finally {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) delete process.env[k];
      else process.env[k] = v;
    }
    rmSync(dir, { recursive: true, force: true });
  }
});

test("cmdShim: a Windows .cmd/.bat runs through cmd.exe with each word quoted twice for cmd (the shim's %* re-parses)", () => {
  const shim = "C:\\Program Files\\nodejs\\claude.cmd";
  const comspec = process.env.ComSpec || "cmd.exe";
  assert.deepEqual(lib.cmdShim("claude", ["plugin", "update", "ak-guard@agent-kit"], shim, "win32"), {
    cmd: comspec,
    args: ["/d", "/s", "/c", '"C:\\Program^ Files\\nodejs\\claude.cmd ^^^"plugin^^^" ^^^"update^^^" ^^^"ak-guard@agent-kit^^^""'],
    verbatim: true,
  });
  // a quote is CRT-escaped first (\"), a trailing backslash doubled; cmd's metacharacters get ^
  assert.deepEqual(lib.cmdShim("x", ['a "b"&c', "d\\"], "C:\\x.BAT", "win32").args[3], '"C:\\x.BAT ^^^"a^^^ \\^^^"b\\^^^"^^^&c^^^" ^^^"d\\\\^^^""');
  for (const [file, platform] of [["C:\\Git\\cmd\\git.exe", "win32"], ["/usr/bin/claude", "linux"], [undefined, "win32"]])
    assert.deepEqual(lib.cmdShim("claude", ["-v"], file, platform), { cmd: "claude", args: ["-v"], verbatim: false });
});
