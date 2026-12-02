// ak-doctor's tool lines on every OS through faked uname, jq, bash, python3 and node: Git Bash's jq -b, the bash on
// PATH (old, WSL launchers, CLAUDE_CODE_GIT_BASH_PATH), --tools in text and --json, the Windows Store python3 alias,
// Node.js >= 24 (absent, too old, ok); and the vet note on a companion update.
import { existsSync, rmSync, symlinkSync } from "node:fs";
import { join } from "node:path";
import { fakeBin, pathWithout } from "../../scripts/lib/fakes.ts";
import { run } from "../../scripts/lib/harness.ts";
import { BASH, check, Doc, DOCTOR, json, md, parse, PATH0, pre, shBin, which } from "./_doctor.ts";

const d = new Doc();
const { cfg, proj, tmp } = d;
const toolNames = (o: string): string => o.split("\n").map((l) => l.replace(/^[a-z]+  (.*) — .*/, "$1")).join("|");

// Git Bash: the hooks call jq -b (a native jq.exe writes CRLF without it); a jq that rejects -b is missing.
const win = d.at("win");
fakeBin(win, "uname", 'console.log("MINGW64_NT-10.0-19045");');
const winJq = fakeBin(win, "jq", `const a = process.argv.slice(2);
if (a[0] === "-b") { console.error("jq: Unknown option -b"); process.exitCode = 2; }
else process.exitCode = require("child_process").spawnSync(${JSON.stringify(which("jq"))}, a, { stdio: "inherit" }).status ?? 1;`);
d.out = d.run(["--tools"], { OSTYPE: "msys", PATH: pre(win, PATH0) });
d.has("windows: a jq without -b is missing", "missing  jq >= 1.6 — jq-");
d.has("windows: the -b line names jq 1.7", "rejects -b (--binary)");
rmSync(winJq);
d.out = d.run(["--tools"], { OSTYPE: "msys", PATH: pre(win, PATH0) });
d.has("windows: a jq with -b is ok", "ok  jq >= 1.6");

// bash: the bash on PATH is what #!/usr/bin/env bash runs, so the doctor checks it, not the bash running it (the
// doctor runs under the test's own bash, as $BASH did); the WSL launcher stubs note only the version probe (scripts
// the doctor runs, such as ak-forge, start it via env bash).
const oldbash = d.at("oldbash");
fakeBin(oldbash, "bash", 'console.log("3 2 3.2.57(1)-release");');
const wslRan = d.at("wsl.ran");
const sys32 = md(tmp, "wsl", "Windows", "System32");
const winApps = md(tmp, "wslapps", "WindowsApps");
for (const dir of [sys32, winApps]) {
  fakeBin(dir, "bash.exe", `if (process.argv.slice(2).join(" ").includes("BASH_VERSINFO")) require("fs").writeFileSync(${JSON.stringify(wslRan)}, "ran\\n");`);
  symlinkSync("bash.exe", join(dir, "bash"));
}
d.out = d.run(["--tools"], { PATH: pre(oldbash, PATH0) });
d.has("bash: an old bash first on PATH is missing", `missing  bash >= 4.4 — ${oldbash}/bash is bash 3.2.57(1)-release, too old`);
d.out = d.run(["--tools"], { PATH: pre(win, oldbash, PATH0) });
d.has("bash: the Git Bash fix on Windows", "install or update Git for Windows (gitforwindows.org) and start Claude Code from Git Bash");
const mac = d.at("mac");
fakeBin(mac, "uname", 'console.log("Darwin");');
d.out = d.run(["--tools"], { PATH: pre(mac, oldbash, PATH0) });
d.has("bash: the Homebrew fix on macOS", "brew install bash, then put Homebrew first on PATH");
d.out = d.run(["--tools"], { PATH: pre(sys32, PATH0) });
d.has("bash: the System32 WSL launcher on PATH is missing", `missing  bash >= 4.4 — the bash on PATH is the WSL launcher (${sys32}/bash)`);
d.out = d.run(["--tools"], { PATH: pre(winApps, PATH0) });
d.has("bash: the WindowsApps WSL launcher on PATH is missing", `the bash on PATH is the WSL launcher (${winApps}/bash)`);
d.out = d.run(["--tools"], { CLAUDE_CODE_GIT_BASH_PATH: join(sys32, "bash.exe") });
d.has("bash: CLAUDE_CODE_GIT_BASH_PATH at the WSL launcher is missing", "CLAUDE_CODE_GIT_BASH_PATH is the WSL launcher");
d.out = d.run(["--tools"], { CLAUDE_CODE_GIT_BASH_PATH: d.at("nope", "bash.exe") });
d.has("bash: CLAUDE_CODE_GIT_BASH_PATH naming no file is missing", "CLAUDE_CODE_GIT_BASH_PATH names no file");
check("bash: the version check never runs the WSL launcher", !existsSync(wslRan), "bash: the version check ran the WSL launcher");
const newbash = d.at("newbash");
fakeBin(newbash, "bash", 'console.log("5 2 5.2.37(1)-release");');
d.out = d.run(["--tools"], { PATH: pre(newbash, PATH0) });
d.has("bash: a current bash on PATH is ok with its path", `ok  bash >= 4.4 — bash 5.2.37(1)-release (${newbash}/bash)`);
// the machine's own bash, probed for real: a macOS runner's PATH may hold only Apple's bash 3.2
d.out = d.run(["--tools"]);
const [bashVersion, major, minor] = run("bash", ["-c", 'echo "$BASH_VERSION ${BASH_VERSINFO[0]} ${BASH_VERSINFO[1]}"']).out.trim().split(" ");
const current = Number(major) > 4 || (Number(major) === 4 && Number(minor) >= 4);
d.has("bash: the real bash on PATH is judged by its version", current ? `ok  bash >= 4.4 — bash ${bashVersion} (${which("bash")})` : `missing  bash >= 4.4 — ${which("bash")} is bash ${bashVersion}, too old`);

// --tools: only the required-tool lines, in text and --json.
const tools = "bash >= 4.4|git present|perl present|readlink -f works|gh present|ripgrep present|python3 present|Node.js >= 24|jq >= 1.6";
d.out = d.run(["--tools"]);
check("--tools prints the 9 tool lines only", toolNames(d.out) === tools, `--tools:\n${d.out}`);
const js = d.run(["--tools", "--json"]);
const arr = parse(js);
check("--tools --json is the same 9 checks", Array.isArray(arr) && arr.map((o) => o.check).join("|") === tools, `--tools --json:\n${js}`);

// python3: the Windows Store alias (prints a hint, exits non-zero) is not Python 3.
const pystub = d.at("pystub");
fakeBin(pystub, "python3", 'console.log("Python was not found; run without arguments to install from the Microsoft Store"); process.exitCode = 9;');
d.out = d.exec(proj, BASH, [DOCTOR, "--tools"], d.env({ PATH: pre(d.at("linux"), pystub, PATH0) }));
d.has("python3: the Store alias warns with the install line", "warn  python3 present — /reflect and /context-audit run Python 3 scripts: sudo apt install python3");

// A kit companion with an update available still says to vet: the doctor cannot map a version to the vetted ref.
json(join(cfg, "plugins", "installed_plugins.json"), { plugins: { "ponytail@ponytail": [{ scope: "user", version: "1.0.0", installPath: "/nonexistent" }] } });
md(cfg, "plugins", "marketplaces", "ponytail", ".claude-plugin");
json(join(cfg, "plugins", "marketplaces", "ponytail", ".claude-plugin", "marketplace.json"), { plugins: [{ name: "ponytail", version: "1.1.0" }] });
json(join(cfg, "settings.json"), { enabledPlugins: { "ponytail@ponytail": true } });
d.out = d.run();
d.has("companion update says to vet", "warn  companion:ponytail — update available (1.0.0 -> 1.1.0): claude plugin marketplace update ponytail; claude plugin update ponytail@ponytail (vet before installing: the new version may be past the vetted ref)");

// Node.js >= 24: the hooks run on it; missing or older is a missing line with the OS install hint. Both fakes here
// are sh files: with no node on PATH a node fake cannot start, and a `#!/usr/bin/env node` fake named node would
// run itself.
const nonode = pathWithout(["node"], d.at("nonode"));
d.out = d.run(["--tools"], { PATH: pre(d.at("linux"), nonode) });
d.has("node absent: missing with the install hint", "missing  Node.js >= 24 — install Node.js 24 or later (install Node.js 24 from your distro or NodeSource, or nodejs.org / nvm (nvm install 24)); the agent-kit hooks run on it");
const oldnode = d.at("oldnode");
shBin(oldnode, "node", "echo v22.11.0\n");
d.out = d.run(["--tools"], { PATH: pre(oldnode, nonode) });
d.has("node 22: missing, too old", "missing  Node.js >= 24 — v22.11.0 is too old");
d.out = d.run(["--tools"]);
d.has("node 24+: ok", "ok  Node.js >= 24 — v");
