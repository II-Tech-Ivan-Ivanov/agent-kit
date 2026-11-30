// ak-guard hook check careful-destructive-commands (hooks/main.mjs PreToolUse careful-destructive-commands)
// event: PreToolUse matcher: Bash decisions: deny|ask|pass fails: open
// writes: none network: none switch: HOOK_CAREFUL=off HOOK_DEV_SERVERS=off HOOK_CAREFUL_STRICT=on
// Asks on recursive rm, history rewrites, stopping a process this session did not start, destructive SQL, destructiveCommands (strict: hook skips, data wipes, publish) outside own worktree/temp; denies devServers (strict: attribution trailers, gh pr merge with no body, glab mr merge with no message).

import * as fs from "node:fs";
import * as path from "node:path";
import {
  abspath,
  akConfig,
  ask,
  at,
  attributed,
  bashLines,
  bashSrc,
  branchMatch,
  CS,
  dataStripped,
  deny,
  fsPath,
  git,
  GIT_RE,
  grepE,
  hookSwitch,
  isGit,
  onPath,
  ownPid,
  type Payload,
  prefixRe,
  Q,
  quotedWords,
  readlinkF,
  realpath,
  type Result,
  run,
  scratch,
  shellPwd,
  SP,
  text,
  U,
  under,
  WRAPPED_RE,
} from "../lib.ts";

const lines = (s: string): string[] => s.split("\n");
const out = (r: { status: number | null; stdout: string }): string | undefined =>
  r.status === 0 ? r.stdout.replace(/\n+$/, "") : undefined;
const gitIn = (dir: string, ...args: string[]) => out(git(["-C", fsPath(dir), ...args]));
// list(cfg, ...keys): `ak_config '.<keys>[]?'`, one value per line (null and false dropped).
const list = (cfg: unknown, ...keys: string[]): string[] => {
  const v = at(cfg, ...keys);
  const vals = Array.isArray(v) ? v : v !== null && typeof v === "object" ? Object.values(v) : [];
  return vals.flatMap((x) => (x === null || x === false ? [] : lines(text(x))));
};
// git(…) patterns: GIT_RE plus the subcommand part, tested per line.
const G = (re: string): RegExp => new RegExp(GIT_RE + re);
const firstSplit = (l: string): string => l.slice(l.indexOf("\t") + 1);
const words = (l: string): string[] => firstSplit(l).split(/[ \t\n]+/).filter(Boolean);
const base = (p: string): string => p.slice(p.lastIndexOf("/") + 1);

export default function carefulDestructiveCommands(p: Payload): Result | undefined {
  const command = text(at(p, "tool_input", "command"));
  const cwd = text(at(p, "cwd"));
  if (!command) return;

  // Heredoc bodies are data (file contents) unless fed to a shell: drop them before scanning.
  const src = bashSrc(command);
  // Quoted text is data, also across lines (a multi-line commit message); a $(...) or `...` holding no ( ) moves to
  // a line after its command's (dataStripped in lib.ts).
  // A quote-split git name (g''it, "git", g"i"t) is git to the shell: it reads as git, not as quoted data.
  let scan = dataStripped(
    src.replace(/(?<=^|[\s;&|(`])[^\s;&|()<>`'"\\]*['"\\][^\s;&|()<>`]*(?=\s)/gm, (w) => (isGit(w.replace(/['"\\]/g, "")) ? "git" : w)),
  );
  // Shell -c payloads (sh -c, bash -lc, zsh -ec, cmd /c, powershell -Command, pwsh -c), eval arguments and SQL client
  // arguments are code, not data — their quoted content is scanned although quotes are stripped.
  const wrapped = grepE(scan, WRAPPED_RE);
  // Heredoc bodies stay out: a Python heredoc that mentions psql is data.
  if (wrapped || grepE(src, /(^|[^A-Za-z0-9_-])(psql|mysql|mariadb|sqlite3|sqlcmd|duckdb|clickhouse-client)([^A-Za-z0-9_-]|$)/))
    scan = `${scan} ; ${src}`;
  const hasPrefix = (prefix: string): boolean => {
    try {
      return grepE(scan, new RegExp(prefixRe(prefix)));
    } catch {
      return false; // grep -E rejects the pattern: no match
    }
  };

  const start = cwd || shellPwd();
  const cfg = akConfig(fsPath(start));
  if (hookSwitch("HOOK_DEV_SERVERS") !== "off") {
    for (const prefix of list(cfg, "guardrails", "devServers", "commands")) {
      if (!prefix || !hasPrefix(prefix)) continue;
      const ports = list(cfg, "guardrails", "devServers", "ports").join(", ");
      return deny(
        `Only the user starts dev servers (\`${prefix}\`${ports ? `; theirs listen on ${ports}` : ""}). A second instance can displace the running one. Verify with the project's checks or read-only calls to the running server instead.`,
      );
    }
  }

  if (hookSwitch("HOOK_CAREFUL") === "off") return;
  const strict = hookSwitch("HOOK_CAREFUL_STRICT") === "on";

  // A quoted word with no space is still that word to git (`-c "core.hooksPath=x"`); spaced text stays data.
  const qwords = quotedWords(src);

  // --- Attribution in commit, merge and PR text (strict; deny: no Co-authored-by of any kind) ---
  if (strict) {
    // each separator becomes a newline: one simple command per line
    const segs = scan.replace(/[;&|]/g, "\n");
    const wsegs = qwords.replace(/[;&|\x01]/g, "\n");
    const R = String.raw`(\s+(-R|--repo)(=|\s+)[^\s]*)?`; // -R may precede the subcommand; a quoted value is dropped as data
    const msgRe = new RegExp(
      String.raw`(^|[^A-Za-z0-9_.-])(${GIT_RE}(commit|merge)|gh\s+pr${R}\s+(merge|create|edit)|glab\s+mr${R}\s+(merge|accept|create|update))(\s|$)`,
    );
    // shortcut: the whole command (heredocs included) is the message text once it holds a commit, merge or PR
    // command; an unrelated text with such a line in the same command denies too.
    if (grepE(segs, msgRe)) {
      let hit = attributed(command);
      const files: string[] = [];
      for (const l of lines(wsegs).filter((x) => msgRe.test(x)))
        for (const m of l.matchAll(/\s(-F|--file|--body-file|--description-file)(=|\s+)[^\s]+/g))
          files.push(m[0].replace(/^\s*(-F|--file|--body-file|--description-file)(=|\s+)/, ""));
      // stdin (`< file`, `cat file |`) and `$(cat file)` carry message text too: every such file of the command
      const bare = src.replace(/["']/g, "");
      for (const l of lines(bare)) {
        for (const m of l.matchAll(/(^|[^<0-9])<\s*[^\s<>&|;()]+/g)) files.push(m[0].replace(/^[^<]*<\s*/, ""));
        for (const m of l.matchAll(/(^|[^A-Za-z0-9_.-])cat(\s+[^\s;&|<>()]+)+/g))
          files.push(...m[0].replace(/^.?cat\s+/, "").split(/[ \t]+/).filter((x) => !x.startsWith("-")));
      }
      for (const f of files) {
        if (!f) continue;
        try {
          const fp = fsPath(abspath(f, start));
          if (fs.statSync(fp).isFile() && attributed(fs.readFileSync(fp, "utf8"))) hit = true;
        } catch {
          // missing or unreadable: no message text
        }
      }
      if (hit)
        return deny(
          '[careful] This message carries an attribution line (a Co-authored-by: trailer or a "Generated with" line). No Co-authored-by trailer of any kind (human or AI) and no tool attribution in commit, merge or PR text: remove the line and run the command again.',
        );
    }
    // gh's -m is --merge, not a message; without --body GitHub writes the body from the repo default.
    if (
      lines(segs)
        .filter((l) => new RegExp(String.raw`(^|[^A-Za-z0-9_.-])gh\s+pr${R}\s+merge(\s|$)`).test(l))
        .filter((l) => /\s(--squash|--merge|-[dmrs]*[ms][dmrs]*)([^A-Za-z0-9_-]|$)/.test(l))
        .some((l) => !/\s(--body(-file)?([^A-Za-z0-9_-]|$)|-[dmrs]*[bF])/.test(l))
    )
      return deny(
        '[careful] gh pr merge --squash/--merge without a body lets GitHub write the commit body from the repository default, which can list the commits with Co-authored-by trailers. Pass an explicit body: --body-file <path> or --body "..." (merge-pr skill Step 4).',
      );
    // glab mr merge (alias accept): -m is --message (gh's is --merge), -d --remove-source-branch. Without --message glab
    // writes the MR title alone; a squash message GitLab writes comes from the project's template (Co-authored-by).
    const glabMerge = lines(segs)
      .filter((l) => new RegExp(String.raw`(^|[^A-Za-z0-9_.-])glab\s+mr${R}\s+(merge|accept)(\s|$)`).test(l))
      .filter((l) => !/\s(-h|--help)(\s|$)/.test(l));
    if (glabMerge.some((l) => !/\s(--message([=\s]|$)|-[dsry]*m)/.test(l)))
      return deny(
        '[careful] glab mr merge without --message writes the MR title alone as the merge commit message, without the See merge request line ak-roadmap reads; the kit\'s merge messages are always explicit. Pass an explicit message: --message "..." (-m).',
      );
    if (
      glabMerge
        .filter((l) => /\s(--squash([=\s]|$)|-[dry]*s)/.test(l))
        .filter((l) => !/\s(--squash|-[dry]*s)=false(\s|$)/.test(l))
        .some((l) => !/\s--squash-message([=\s]|$)/.test(l))
    )
      return deny(
        '[careful] glab mr merge --squash without --squash-message lets GitLab write the squash commit message from the project\'s template, which can carry Co-authored-by trailers. Pass an explicit one: --squash-message "<title> (!<n>)...".',
      );
  }

  // --- The agent's own scope ---
  // A linked worktree (never the primary checkout) on a branch outside protectedBranches is the agent's own:
  // recursive rm and working-tree resets inside it pass, and so does recursive rm in its temp dirs. Shared git state
  // (refs, reflog, objects, remote) still asks. Paths resolve through bashLines (NAME=value, NAME=$(mktemp ...), cd);
  // anything it cannot resolve asks, as before.
  let recs: string[] | undefined;
  const inScope = (kind: "R" | "G"): boolean => {
    if (wrapped && grepE(src, /['"][^'"]*(^|[^A-Za-z0-9_.-])(rm|git)\s/)) return false;
    if (grepE(src, /(^|[^A-Za-z0-9_.-])ln\s/)) return false;
    recs ??= scopeRecs(src, start);
    const own = gitIn(start, "rev-parse", "--show-toplevel") ?? start;
    const b = recs.find((r) => r.startsWith("B\t"))?.slice(2) || start;
    const root = b.includes(U) ? "" : (ownWorktree(b) ?? "");
    let any = false;
    for (const rec of recs) {
      const k = rec.split("\t")[0];
      let p = rec.slice(k.length + 1);
      if (k === "X" && kind === "R") return false;
      if (k !== kind) continue;
      any = true;
      if (p.includes(U)) return false;
      // A glob is judged by the directory it expands in, which must itself be inside.
      if (/[*?[]/.test(p)) {
        p = p.slice(0, p.search(/[*?[]/));
        if (p.includes("/")) p = p.slice(0, p.lastIndexOf("/"));
      }
      if (kind === "R" && scratch(p, own)) continue;
      const r = realpath(p);
      if (r === undefined) return false;
      if (kind === "G" ? r !== root && !under(r, root) : !under(r, root)) return false;
    }
    return any;
  };

  // --- Recursive rm ---
  if (grepE(scan, /(^|[;&|\s'"\\/(])rm(\s+-[^\s;&|]*)*\s+(-[a-zA-Z]*[rR]|--recursive)/)) {
    // Safe exception: single-command `rm -rf <build artifacts only>`
    if (grepE(command, /^\s*rm\s+-[a-zA-Z]+\s+[^;&|]+$/)) {
      // shortcut: the targets are not glob-expanded as the bash hook's unquoted loop did; a glob that only names
      // build dirs asks now. Upgrade if that ask turns out to be noise.
      const targets = lines(command)
        .map((l) => l.replace(/^\s*rm\s+(-[a-zA-Z]+\s+)+/, ""))
        .join("\n")
        .split(/[ \t\n]+/)
        .filter(Boolean);
      const safe = targets.every((t) => {
        // Relative only: an absolute, ~ or $VAR path named build/ or .cache/ can be anywhere (~/.cache).
        if (/^[/~$"']/.test(t)) return false;
        const s = `/${t.replace(/\/$/, "")}/`;
        return !s.includes("/../") && /\/(node_modules|dist|\.turbo|\.nuxt|\.output|coverage|\.cache|build)\//.test(s);
      });
      if (safe) return;
    }
    if (!inScope("R"))
      return ask(
        `[careful] Recursive rm detected: \`${command}\`. Confirm the targets are correct and state a one-line rollback (e.g. restorable from git/backup) before proceeding.`,
      );
  }

  // --- Git history / working-tree destroyers ---
  const has = (re: RegExp): boolean => grepE(scan, re);
  if (has(G(String.raw`push[^;&|]*(\s--force(\s|$)|\s-[a-zA-Z]*f[a-zA-Z]*(\s|$)|\s\+[^\s;&|]+)`)))
    return ask("[careful] git push --force rewrites remote history. Use --force-with-lease if you must, and confirm the branch.");
  if (has(G(String.raw`reset[^;&|]*\s--hard([^A-Za-z0-9_-]|$)`)) && !inScope("G"))
    return ask("[careful] git reset --hard discards local changes irrecoverably. Confirm nothing uncommitted is needed.");
  if (has(G(String.raw`(checkout\s+([^-;&|\s][^;&|\s]*\s+)?(--\s+)?\.|restore\s+\.)(\s|$)`)) && !inScope("G"))
    return ask("[careful] Discarding ALL uncommitted working-tree changes. Confirm nothing in progress is lost.");
  // filter-branch with no rev-list arguments rewrites only the current branch; filter-repo, all refs.
  if (
    has(G(String.raw`filter-repo(\s|$)`)) ||
    (has(G(String.raw`filter-branch(\s|$)`)) && (has(G(String.raw`filter-branch[^;&|]*\s--(\s|$)`)) || !inScope("G")))
  )
    return ask(
      "[careful] git filter-branch / filter-repo rewrites every matching commit (new hashes, filter-repo drops the remote). Confirm the branch and that a backup or the reflog keeps the old history.",
    );
  if (has(G(String.raw`reflog\s+expire(\s|$)`)))
    return ask("[careful] git reflog expire drops the reflog, the only way back to reset or rebased-away commits. Confirm nothing needs recovering.");
  if (has(G(String.raw`gc[^;&|]*\s--prune(=|\s+)(now|all)(\s|$)`)))
    return ask("[careful] git gc --prune=now deletes unreachable commits at once instead of after the grace period. Confirm nothing lost needs recovering.");
  if (has(G(String.raw`update-ref[^;&|]*\s-d(\s|$)`)))
    return ask("[careful] git update-ref -d deletes a ref directly (no reflog entry, no merged check). Confirm the ref and that its commits are reachable elsewhere.");
  if (has(G(String.raw`clean[^;&|]*\s(-[a-zA-Z]*f|--force)`)) && !inScope("G"))
    return ask("[careful] git clean -f deletes untracked files permanently. Confirm the scope (-n first to preview).");

  // --- Stopping a process: only the user stops one this session did not start ---
  // kill (literal PIDs; %job and $! are the command's own), pkill/killall (targets resolved with pgrep), fuser -k
  // (resolved with fuser): a target without this session's CLAUDE_CODE_SESSION_ID in its environment (ownPid) asks,
  // and so does a target the hook cannot resolve ($VAR, $(...), xargs, a shell -c or eval payload).
  if (has(/(^|[^A-Za-z0-9_.-])(kill|pkill|killall|fuser)(\s|$)/)) {
    const why = stopsForeign(src, wrapped, text(at(p, "session_id")));
    if (why)
      return ask(
        `[careful] This stops a process this session did not start (${why}). Only the user stops processes they started (a dev server, an editor's helper, another session's work): ask them first. A process this session started (its CLAUDE_CODE_SESSION_ID) stops without asking.`,
      );
  }

  // --- Skipping the project's git hooks (strict) ---
  // git takes any unambiguous prefix: --no-veri for commit/push/rebase (--no-ver clashes with --no-verbose), --no-v
  // for am; merge/pull need the full word (--no-verify-signatures).
  if (
    strict &&
    (has(
      G(
        String.raw`([^;&|]*\s)?((commit|push|merge|rebase|am|cherry-pick|revert|pull)[^;&|]*\s--no-verify|(commit|push|rebase)[^;&|]*\s--no-verif?|am[^;&|]*\s--no-v(e(r(i(f)?)?)?)?)([\s=]|$)`,
      ),
    ) ||
      has(G(String.raw`([^;&|]*\s)?commit[^;&|]*\s-[a-ln-zA-Z]*n[a-zA-Z]*(\s|$)`)) ||
      has(G(String.raw`([^;&|]*\s)?am[^;&|]*\s-[3cikmqrsu]*n`)) ||
      has(/core\.hookspath/i) ||
      grepE(qwords, /core\.hookspath/i) ||
      grepE(command, /GIT_CONFIG_KEY_[0-9]+=["']?core\.hookspath/i))
  )
    return ask(
      "[careful] This skips the project's git hooks (--no-verify, commit -n or core.hooksPath). Fix what the hook reports instead; confirm only if the user wants the hooks skipped.",
    );

  // --- Data-wiping and publish commands (strict), and the project's guardrails.destructiveCommands ---
  if (
    strict &&
    has(
      /(^|[^A-Za-z0-9_.-])((docker\s+compose|docker-compose)[^;&|]*\sdown[^;&|]*\s(-[a-zA-Z]*v[a-zA-Z]*|--volumes)([^A-Za-z0-9_-]|$)|docker[^;&|]*\svolume\s+(rm|remove|prune)([^A-Za-z0-9_-]|$)|kubectl[^;&|]*\sdelete([^A-Za-z0-9_-]|$)|(npm|pnpm|yarn)[^;&|]*\spublish([^A-Za-z0-9_-]|$))/,
    )
  )
    return ask(
      "[careful] This deletes data or publishes for everyone (`docker compose down -v`, `docker volume rm/prune`, `kubectl delete`, `npm publish`), and nothing here undoes it. Confirm the target and that the user wants it now.",
    );
  for (const prefix of list(cfg, "guardrails", "destructiveCommands")) {
    if (prefix && hasPrefix(prefix))
      return ask(`[careful] \`${prefix}\` is in this project's guardrails.destructiveCommands. Confirm the target and that the user wants it run now.`);
  }

  // --- Destructive SQL (SQL client one-liners, migration scripts run ad hoc) ---
  if (has(/(DROP\s+(TABLE|DATABASE|SCHEMA)|TRUNCATE\s)/i))
    return ask("[careful] Destructive SQL (DROP/TRUNCATE) detected. Confirm the target database — it may be production.");
}

// scopeRecs(src, start): "R\tpath" per rm -r target (git rm too), "G\tdir" per git command, "X" for an rm run through
// another command (xargs, find -exec, sudo), "B\tdir" for a leading `cd <dir> &&`.
function scopeRecs(src: string, start: string): string[] {
  const lead = /^\s*cd\s+[^\s;&|]+\s*&&/.test(src);
  // rel(dir, path): the path from that dir ("" = the session dir); U when either is unknown.
  const rel = (b: string, p: string): string => {
    if (/[$`]|@Q@|@CS@/.test(p) || p.includes(U)) return U;
    p = p.replaceAll(SP, " ");
    if (/^(\/|@TMP@)/.test(p)) return p;
    return b.includes(U) ? U : `${b === "" ? start : b}/${p}`;
  };
  const recs: string[] = [];
  let first = true;
  let genv = false;
  for (const line of bashLines(src)) {
    const tab = line.indexOf("\t");
    const ld = line.slice(0, tab);
    const D = ld === "" ? start : rel("", ld);
    const t = firstSplit(line).split(" ");
    let cmd = "";
    const as: string[] = [];
    const a: string[] = [];
    for (let i = 0; i < t.length; i++) {
      const w = t[i];
      if (w === "") continue;
      if (w === ">" || w === "<") {
        i++;
        continue;
      }
      if (cmd === "") {
        if (/^[A-Za-z_][A-Za-z0-9_]*=/.test(w)) as.push(w);
        else if (!/^(command|env|exec|time|nohup|then|do|else|if|while|until|export|local|readonly|declare|[{}!])$/.test(w)) cmd = base(w);
        continue;
      }
      a.push(w);
    }
    if (cmd === "" && !as.length) continue;
    if (as.some((x) => /^GIT_(DIR|WORK_TREE|COMMON_DIR)=/.test(x))) genv = true;
    if (cmd === "cd") {
      if (first && lead) recs.push(`B\t${D}`);
    } else if (cmd === "rm") {
      if (a.some((x) => /^-[a-zA-Z]*[rR]/.test(x) || x === "--recursive")) {
        let dd = false;
        for (const x of a) {
          if (!dd && x === "--") dd = true;
          else if (dd || !x.startsWith("-")) recs.push(`R\t${rel(D, x)}`);
        }
      }
    } else if (isGit(cmd)) {
      let d = genv ? U : D;
      let j = 0;
      for (; j < a.length; j++) {
        if (a[j] === "-c") {
          j++;
          continue;
        }
        if (a[j] === "-C" && j < a.length - 1) {
          d = rel(d, a[++j]);
          continue;
        }
        if (/^--(git-dir|work-tree)/.test(a[j])) d = U;
        if (!a[j].startsWith("-")) break;
      }
      recs.push(`G\t${d}`);
      if (a[j] === "rm") for (const x of a.slice(j + 1)) if (!x.startsWith("-")) recs.push(`R\t${rel(d, x)}`);
    } else if (a.some((x) => x === "rm" || x.endsWith("/rm"))) recs.push("X");
    first = false;
  }
  return recs;
}

// ownWorktree(dir): the real top of the linked worktree holding dir when its branch is not protected.
function ownWorktree(dir: string): string | undefined {
  const top = gitIn(dir, "rev-parse", "--show-toplevel");
  const gd = gitIn(dir, "rev-parse", "--absolute-git-dir");
  const cd = gitIn(dir, "rev-parse", "--git-common-dir");
  if (top === undefined || gd === undefined || cd === undefined) return;
  const common = readlinkF(path.resolve(fsPath(dir), cd));
  if (common === undefined || readlinkF(gd) === common) return;
  const br = gitIn(dir, "symbolic-ref", "--short", "-q", "HEAD") ?? "";
  const prot = list(akConfig(fsPath(dir)), "protectedBranches").filter(Boolean);
  if (branchMatch(br, prot.length ? prot : ["main", "master", "develop"])) return;
  return readlinkF(top);
}

// stopsForeign(src, wrapped, session): why the command stops a process this session did not start, "" when it does not.
function stopsForeign(src: string, wrapped: boolean, sid: string): string {
  // foreign(pids): the first PID this session did not start, if any.
  const foreign = (pids: string[]): string => pids.find((x) => !ownPid(x, sid)) ?? "";
  const plain = (args: string[]): boolean => args.every((x) => !/[$`]/.test(x) && !x.includes(Q) && !x.includes(CS));
  const pidsOf = (cmd: string, args: string[]): string[] => lines(run(cmd, args).stdout).filter(Boolean);
  if (wrapped && grepE(src, /['"]([^'"]*[^A-Za-z0-9_.-])?(kill|pkill|killall|fuser)\s/)) return "inside a shell -c or eval payload";
  for (const line of bashLines(src)) {
    const w = words(line);
    let k = 0;
    while (k < w.length && /^([A-Za-z_][A-Za-z0-9_]*=[\s\S]*|sudo|command|env|exec|time|nohup|then|do|else|[{}!])$/.test(w[k])) k++;
    const c = w[k] ?? "";
    const a = w.slice(k + 1).map((x) => x.replaceAll(SP, " "));
    switch (base(c)) {
      case "kill": {
        let t: string[] = [];
        let o = true;
        for (let i = 0; i < a.length; i++) {
          if (o) {
            if (/^(-0|-l|-L|--list[\s\S]*|--table)$/.test(a[i])) {
              t = [];
              break;
            }
            if (a[i] === "-s" || a[i] === "-n" || a[i] === "--signal") {
              i++;
              continue;
            }
            if (a[i] === "--") {
              o = false;
              continue;
            }
            if (a[i].startsWith("-")) continue;
          }
          o = false;
          t.push(a[i]);
        }
        for (const x of t) {
          if (x.startsWith("%") || x === "$!") continue;
          if (!/^[0-9]+$/.test(x)) return `\`${x}\` is not a PID this session started`;
          if (foreign([x])) return `PID ${x}`;
        }
        break;
      }
      case "pkill":
      case "killall": {
        if (!plain(a)) return `\`${c}\` with a computed pattern`;
        const q: string[] = [];
        let skip = false;
        for (const x of a) {
          if (skip) {
            skip = false;
            continue;
          }
          if (x === "--signal") skip = true;
          else if (!/^(--signal=|-[0-9]|-[A-Z])/.test(x)) q.push(x);
        }
        if (!onPath("pgrep")) return `\`${c}\` (no pgrep here to see its targets)`;
        let pids: string[];
        if (base(c) === "killall") {
          const opt = q.find((x) => x.startsWith("-"));
          if (opt !== undefined) return `\`killall ${opt}\``;
          pids = q.flatMap((x) => pidsOf("pgrep", ["-x", "--", x]));
        } else pids = pidsOf("pgrep", q);
        const f = foreign(pids);
        if (f) return `\`${c}\` matches PID ${f}`;
        break;
      }
      case "fuser": {
        if (!a.some((x) => /^-[a-zA-Z]*k/.test(x))) continue;
        if (!plain(a)) return "`fuser -k` on a computed target";
        const q: string[] = [];
        for (const x of a) {
          if (x === "-k" || /^-[0-9A-Z]/.test(x)) continue;
          q.push(x.startsWith("-") && x.includes("k") ? x.replaceAll("k", "") : x);
        }
        if (!onPath("fuser")) return "`fuser -k` (no fuser here to see its targets)";
        const f = foreign(run("fuser", q).stdout.split(/[^0-9]+/).filter(Boolean));
        if (f) return `\`fuser -k\` reaches PID ${f}`;
        break;
      }
      case "xargs": {
        const x = a.find((y) => ["kill", "pkill", "killall"].includes(base(y)));
        if (x !== undefined) return `\`xargs ${x}\` (its targets come from another command)`;
      }
    }
  }
  return "";
}
