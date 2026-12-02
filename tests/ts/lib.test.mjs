// Unit tests for plugins/*/src/lib.ts and ak-guard's src/shell.ts (gate ts-unit: node --test tests/ts/).
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { createServer } from "node:net";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import * as core from "../../plugins/ak-guard/src/lib.ts";
import * as shell from "../../plugins/ak-guard/src/shell.ts";

const lib = { ...core, ...shell };

test("shellParse reads words, heredocs and pipes as bash does", () => {
  const W = (s) => lib.shellParse(s).cmds.map((c) => c.w.map((w) => w.v));
  // quotes and escapes: values as bash passes them
  assert.deepEqual(W(`a 'b c' "d \\" \\$ \\x" e\\ f g\\\\h $'i\\tj\\x41\\'' "$x"`), [["a", "b c", 'd " $ \\x', "e f", "g\\h", "i\tjA'", "$x"]]);
  assert.deepEqual(W(`\\" ; rm -rf x ; echo \\"`), [['"'], ["rm", "-rf", "x"], ["echo", '"']]);
  assert.deepEqual(W("b''ash \"ba\"sh ba\\sh"), [["bash", "bash", "bash"]]);
  // operators, comments, redirections (a target is no word: `redirs`)
  assert.deepEqual(W("a;b&&c||d|e|&f&g # h; rm"), [["a"], ["b"], ["c"], ["d"], ["e"], ["f"], ["g"]]);
  assert.deepEqual(W("cat >out/at 2>&1 <in &>x x#y"), [["cat", "x#y"]]);
  assert.deepEqual(lib.shellParse("cat >out/at 2>&1 <in").cmds[0].redirs.map((r) => [r.op, r.t.v]), [[">", "out/at"], [">&", "1"], ["<", "in"]]);
  // $(…), `…` and <(…) are commands of their own; $((…)) and ((…)) open no heredoc, their words read as commands too
  assert.deepEqual(W('x "$(rm -r a)" `rm -r b` <(rm -r c)'), [["x", "$(rm -r a)", "`rm -r b`", "<(rm -r c)"], ["rm", "-r", "a"], ["rm", "-r", "b"], ["rm", "-r", "c"]]);
  assert.deepEqual(W("echo $((1<<X))\nrm y\nX"), [["echo", "$((1<<X))"], ["1", "X"], ["rm", "y"], ["X"]]);
  assert.deepEqual(W("((x<<2)); rm y"), [["x", "2"], ["rm", "y"]]);
  assert.deepEqual(W("((rm -rf x))"), [["rm", "-rf", "x"]]);
  // blanks are a space and a tab, as for bash: a no-break space is part of the word
  assert.deepEqual(W("rm\u00a0-rf x"), [["rm\u00a0-rf", "x"]]);
  assert.deepEqual(W("$( (rm a) )"), [["$( (rm a) )"], ["rm", "a"]]);
  // continuations, not inside '…'
  assert.deepEqual(W("rm \\\n -rf x 'a\\\nb'"), [["rm", "-rf", "x", "a\\\nb"]]);
  // subshells: each ( … ) its own id
  const G = lib.shellParse("(a); (b && (c))").cmds.map((c) => c.grps.length);
  assert.deepEqual(G, [1, 1, 2]);
  // heredoc tags: the whole word, quotes removed; quoted tag = literal body
  const D = (s) => lib.shellParse(s).docs.map((d) => [d.tag, d.quoted, d.closed, d.code, d.body]);
  assert.deepEqual(D('cat <<"EOF X" > f\ndata\nEOF X\nrm y'), [["EOF X", true, true, false, "data\n"]]);
  assert.deepEqual(D("cat <<EOF\\ X\ndata\nEOF X\n"), [["EOF X", true, true, false, "data\n"]]);
  assert.deepEqual(D("cat <<-E'O'F\n\tx\n\tEOF\n"), [["EOF", true, true, false, "\tx\n"]]);
  assert.deepEqual(D('echo "x <<EOF" # <<A\nrm y'), []);
  assert.deepEqual(D("cat <<< 'x'\nrm y"), []);
  // \⏎ joins lines of an unquoted-tag body (its tag line is then no tag line), never of a quoted one
  assert.deepEqual(D("cat <<EOF\nl\\\nEOF\nrm y\nEOF\n"), [["EOF", false, true, false, "l\\\nEOF\nrm y\n"]]);
  assert.deepEqual(D("cat <<'EOF'\nl\\\nEOF\nrm y\nEOF\n"), [["EOF", true, true, false, "l\\\n"]]);
  // only `EOF` ends an <<EOF body; one bash never closes ends at a blank-padded tag line, else stays code
  assert.deepEqual(D("cat <<EOF\n  EOF\nrm y\nEOF"), [["EOF", false, true, false, "  EOF\nrm y\n"]]);
  assert.deepEqual(D("cat <<EOF\nx\nEOF  \nrm y"), [["EOF", false, true, false, "x\n"]]);
  assert.deepEqual(D("cat <<EOF\nrm y"), [["EOF", false, false, true, ""]]);
  // fed to a shell: its command, a command it pipes into or one around it runs code (quoted names too)
  for (const head of ['"bash"', "'sh' -s", "cat | b''ash", "tee \\\" | bash -s \\\"", 'cat | "/bin/sh"', "x \"$(bash", "bash -c \"$(cat", "source /dev/stdin"])
    assert.equal(lib.shellParse(`${head} <<'EOF'\nrm y\nEOF\n)"`).docs[0].code, true, head);
  for (const head of ["cat > jobs/batch <<'EOF'", "mysql db <<'EOF' > out/at", 'gh pr create --title "bash x" --body-file - <<\'EOF\'', "cat <<'EOF' # bash", "exec 3<<'EOF'"])
    assert.equal(lib.shellParse(`${head}\nrm y\nEOF\nbash <&3`).docs[0].code, false, head);
});

test("read(): every command once, the code a shell is handed, dirs and variables", () => {
  const C = (s) => lib.read(s, "/s", { home: "/h", tmp: "/t" }).runs.map((r) => r.w.map((y) => y.v).join(" "));
  const R = (s) => lib.read(s, "/s", { home: "/h", tmp: "/t" }).runs.map((r) => [r.dir, r.code, r.w.map((y) => y.v).join(" ")]);
  assert.deepEqual(C("bash -lc 'git push -f'"), ["bash -lc git push -f", "git push -f"]);
  assert.deepEqual(C("'sh' -c \"rm -r x\""), ["sh -c rm -r x", "rm -r x"]);
  assert.deepEqual(C("eval 'git checkout' -- ."), ["eval git checkout -- .", "git checkout -- ."]);
  assert.deepEqual(C("\"bash\" <<< 'rm -r x'"), ["bash", "rm -r x"]);
  assert.deepEqual(C("cat <<EOF | sh\nrm -r x\nEOF"), ["cat", "sh", "rm -r x"]);
  assert.deepEqual(C("echo 'rm -r x' | bash"), ["echo rm -r x", "bash", "rm -r x"]);
  assert.deepEqual(C("echo 'rm -r x'"), ["echo rm -r x"]);
  assert.deepEqual(C("cat <<EOF > f\nrm -r x\nEOF"), ["cat"]); // a heredoc body is data
  assert.deepEqual(C("cat <<EOF\r\nrm -r x\r\nEOF\r\n"), ["cat"]); // CRLF lines read as LF
  // an expansion left in a command word may be a shell; code with an expansion has its blank words read as code
  assert.deepEqual(C("$SHELL -c 'rm -r x'"), ["$SHELL -c rm -r x", "rm -r x"]);
  assert.ok(C("bash -c \"$1\" _ 'rm -r x'").includes("rm -r x"));
  // nested past the limit: deep (the guards ask or deny), never read on
  let nest = "rm -r x";
  for (let k = 0; k < 4; k++) nest = `bash -c '${nest.replaceAll("'", `'"'"'`)}'`;
  assert.ok(lib.read(nest, "/s").deep);
  assert.ok(!lib.read("bash -c 'bash -c \"rm -r x\"'", "/s").deep);
  assert.ok(lib.read(`${'"$('.repeat(9)}rm -r x${')"'.repeat(9)}`, "/s").deep);
  // dirs: a plain cd, one behind a test until its && chain ends, a subshell's until it closes; code from its command's
  assert.deepEqual(R("cd /a && git commit; ls"), [["/s", 0, "cd /a"], ["/a", 0, "git commit"], ["/a", 0, "ls"]]);
  assert.deepEqual(R("cd b && x"), [["/s", 0, "cd b"], ["/s/b", 0, "x"]]);
  assert.deepEqual(R("test -d b && cd b && x; y").map((r) => r[0]), ["/s", "/s", "/s/b", undefined]);
  assert.deepEqual(R("(cd /a && x); y").map((r) => r[0]), ["/s", "/a", "/s"]);
  assert.deepEqual(R("cd $(pwd); x").map((r) => r[0]), ["/s", "/s", undefined]);
  assert.deepEqual(R("cd /a; bash -c 'cd b && rm -r c'").slice(2), [["/a", 1, "cd b"], ["/a/b", 1, "rm -r c"]]);
  // variables: NAME=value, $HOME, $TMPDIR, ~, NAME=$(mktemp …); an unknown one stays an expansion
  assert.deepEqual(C('S=/x; d=$(mktemp -d); rm -r "$S/y" $d/z ~/w $TMPDIR/v $NOPE/u'), ["S=/x", "d=$(mktemp -d)", "mktemp -d", "rm -r /x/y @TMP@/z /h/w /t/v $NOPE/u"]);
  assert.deepEqual(lib.read("rm -r $NOPE/u '$HOME'", "/s").runs[0].w.map((y) => y.x), [false, false, true, false]);
});

test("paths(): what a command writes and reads", () => {
  const P = (s) => lib.paths(lib.read(s, "/s", { home: "/h", tmp: "/t" }).runs);
  assert.deepEqual(P("echo x >> .env 2>&1; cat < in"), [["w", "/s/.env"], ["r", "/s/in"]]);
  assert.deepEqual(P("cp a b && sed -i s/x/y/ c && tee -a ~/d"), [["r", "/s/a"], ["w", "/s/b"], ["w", "/s/c"], ["w", "/h/d"]]);
  assert.deepEqual(P("cd $(x) && cat f"), [["r", "f"]]); // an unknown dir: as written
  assert.deepEqual(P("git commit -m \"cat .env > out\""), []);
});

// A budget about 30x the local time: a quadratic read takes far longer at these sizes, while a loaded CI runner
// (once 1343 ms against the old 1000 ms) stays well under it. A growth-ratio check was tried and dropped: garbage
// collection makes the "a|" case grow unevenly.
test("read() stays linear on adversarial input", () => {
  for (const s of ["$(".repeat(50000), "${".repeat(50000), '"$('.repeat(30000), "cat <<A\n".repeat(12000), "a|".repeat(50000), "'".repeat(100001), "`".repeat(100000), `rm -rf src ${"x".repeat(200000)}`]) {
    const t = performance.now();
    lib.read(s, "/s");
    assert.ok(performance.now() - t < 5000, `${JSON.stringify(s.slice(0, 6))}…: ${Math.round(performance.now() - t)} ms`);
  }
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
  const W = (s) => s.split(" ").map((v) => ({ v, x: v.includes("$") }));
  assert.deepEqual(lib.gitArgs(W("git -C sub -c a=b --no-pager push"), 0, "/w", r), { sub: "push", i: 6, dir: "/w/sub" });
  assert.deepEqual(lib.gitArgs(W("git --git-dir=/x commit"), 0, "/w", r), { sub: "commit", i: 2, dir: "$GIT_DIR" });
  assert.deepEqual(lib.gitArgs(W("git -C $(x) commit"), 0, "/w", r), { sub: "commit", i: 3, dir: "$DIR" });
  assert.deepEqual(lib.gitArgs(W("git --version"), 0, "/w", r), { sub: "", i: 2, dir: "/w" });
});

test("prefixRe and attribution", () => {
  assert.ok(new RegExp(lib.prefixRe("npm run dev")).test("npm  run\tdev --port 1"));
  assert.ok(!new RegExp(lib.prefixRe("npm run dev")).test("npm run devtools"));
  assert.equal(lib.prefixRe("a.b(c)"), String.raw`\ba\.b\(c\)`);
  assert.ok(lib.attributed('git commit -m "x\\n\\nCo-authored-by: A <a@b>"'));
  assert.ok(lib.attributed("git commit --trailer=Co-authored-by=A"));
  assert.ok(lib.attributed("git\tcommit\t--trailer\tCo-authored-by=A"));
  assert.ok(lib.attributed("git commit --trai=Co-authored-by=A"));
  assert.ok(lib.attributed('git commit --trailer="Co-authored-by"=A'));
  assert.ok(lib.attributed("git commit --trailer Co-authored-by\\:A"));
  assert.ok(!lib.attributed("git commit -m 'docs: mention --trailer Co-authored-by is banned'"));
  assert.ok(lib.attributed("🤖 Generated with Claude"));
  assert.ok(!lib.attributed("git commit -m 'co-authored-by is banned here'"));
});

test("isGit knows git's other names", () => {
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
    const saved = process.env.CLAUDE_CODE_TMPDIR;
    process.env.CLAUDE_CODE_TMPDIR = d;
    const root = join(d, `claude-${process.getuid?.() ?? 0}`);
    mkdirSync(join(root, "s"), { recursive: true });
    assert.ok(lib.scratch(`${root}/s/x`, "/elsewhere"));
    assert.ok(!lib.scratch(`${root}/s/x`, `${root}/s`)); // inside the project: not scratch
    assert.ok(lib.scratch("@TMP@/a", "") && !lib.scratch("@TMP@/../a", ""));
    assert.ok(!lib.scratch("rel/x", ""));
    // restore in place: reassigning process.env leaves the real environment, which spawn's PATH lookup reads, behind
    if (saved === undefined) delete process.env.CLAUDE_CODE_TMPDIR;
    else process.env.CLAUDE_CODE_TMPDIR = saved;
  } finally {
    rmSync(d, { recursive: true, force: true });
  }
});

test("ask: AK_UNATTENDED=on denies with the same reason; unset, it asks", () => {
  const d = (r) => JSON.parse(r.out).hookSpecificOutput;
  const saved = process.env.AK_UNATTENDED;
  try {
    delete process.env.AK_UNATTENDED;
    assert.deepEqual([d(lib.ask("why")).permissionDecision, d(lib.ask("why")).permissionDecisionReason], ["ask", "why"]);
    process.env.AK_UNATTENDED = "on";
    assert.equal(d(lib.ask("why")).permissionDecision, "deny");
    assert.match(d(lib.ask("why")).permissionDecisionReason, /^why\nUnattended run \(AK_UNATTENDED=on\)/);
  } finally {
    if (saved === undefined) delete process.env.AK_UNATTENDED;
    else process.env.AK_UNATTENDED = saved;
  }
});

test("runCheck: a throw fails open, or denies for a check marked closed", () => {
  const boom = () => {
    throw new Error("boom");
  };
  assert.deepEqual(lib.runCheck("x", { events: [], run: boom }, {}), { err: "[agent-kit hook] x: boom\n" });
  const r = lib.runCheck("x", { events: [], run: boom, closed: true }, {});
  assert.equal(JSON.parse(r.out).hookSpecificOutput.permissionDecision, "deny");
  assert.equal(r.err, "[agent-kit hook] x: boom\n");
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

test("which: on Windows a PATHEXT file beats its extensionless sibling (npm's sh shim beside pnpm.cmd)", () => {
  const dir = mkdtempSync(join(tmpdir(), "ak-which-"));
  for (const f of ["pnpm", "pnpm.CMD", "ak-forge"]) writeFileSync(join(dir, f), "", { mode: 0o755 });
  const saved = { PATH: process.env.PATH, PATHEXT: process.env.PATHEXT };
  Object.assign(process.env, { PATH: dir, PATHEXT: ".EXE;.CMD" });
  try {
    assert.equal(lib.which("pnpm", "win32"), join(dir, "pnpm.CMD")); // cmdShim then starts it through cmd.exe
    assert.equal(lib.which("ak-forge", "win32"), join(dir, "ak-forge")); // a kit bin has no PATHEXT sibling
    if (process.platform !== "win32") assert.equal(lib.which("pnpm"), join(dir, "pnpm"));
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
