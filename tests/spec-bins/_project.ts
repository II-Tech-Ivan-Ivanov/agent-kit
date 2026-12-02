// Shared setup for the ak-spec bin suites: a scenario is an ordered list of steps (a bin run, a git or file change)
// and assertions (one test() each). A test first runs the steps defined before it, so the state of the old bash
// script (one project edited step by step) carries over while every assertion reports on its own.
import { spawnSync } from "node:child_process";
import { appendFileSync, closeSync, cpSync, existsSync, openSync, readFileSync, writeFileSync } from "node:fs";
import assert from "node:assert/strict";
import { test } from "node:test";
import { delimiter, join } from "node:path";
import { fixedDate } from "../../scripts/lib/fakes.ts";
import { git, gitEnv, gitPath, kitRoot, run, tempDir } from "../../scripts/lib/harness.ts";

export const KIT = kitRoot();
export const BIN = join(KIT, "plugins", "ak-spec", "bin");
export const TODAY = "2030-06-15";

type Str = string | (() => string);
const str = (s: Str): string => (typeof s === "function" ? s() : s);

/** git in dir; trimmed stdout. */
export const g = (dir: string, ...args: string[]): string => git(dir, ...args);
/** git with a commit message on stdin (commit-tree). */
export const gIn = (dir: string, input: string, ...args: string[]): string => {
  const r = run("git", args, { cwd: dir, env: gitEnv(), input });
  if (r.code !== 0) throw new Error(`git ${args.join(" ")}: ${r.err}`);
  return r.out.trim();
};
/** git add -A && git commit -qm. */
export const commit = (dir: string, msg: string): void => { g(dir, "add", "-A"); g(dir, "commit", "-qm", msg); };
export const w = (p: string, s: string): void => writeFileSync(p, s);
export const ap = (p: string, s: string): void => appendFileSync(p, s);
export const rd = (p: string): string => readFileSync(p, "utf8");
/** Whether the file has exactly this line (grep -qx). */
export const hasLine = (p: string, line: string): boolean => rd(p).split("\n").includes(line);
/** Lines of text, newline-terminated (a heredoc). */
export const L = (...lines: string[]): string => lines.join("\n") + "\n";

export class Scn {
  readonly tmp = tempDir("ak-spec-bins");
  P = "";
  out = "";
  rc = 0;
  readonly env: NodeJS.ProcessEnv;
  private readonly steps: Array<() => void> = [];
  private cursor = 0;

  constructor() {
    // a fixed clock: ak-archive's `date +%F` answers this day (a run across midnight once read two days)
    const clock = join(this.tmp, "clock");
    fixedDate(clock, "+%F", TODAY);
    this.env = { ...gitEnv(), PATH: `${clock}${delimiter}${gitPath()}` };
  }

  /** Path of a scratch name under the temp dir. */
  at(name: string): string { return join(this.tmp, name); }

  /** A step: runs, in order, before the next assertion that follows it. */
  do(fn: () => void): void { this.steps.push(fn); }

  use(p: string): void { this.do(() => { this.P = p; }); }

  /** project: fixture copy on main, pushed to a bare origin (origin/HEAD -> main); the scenario works in it afterwards. */
  newproj(name: string): string {
    const P = this.at(name);
    this.do(() => {
      this.P = P;
      g(this.tmp, "init", "-q", "--bare", "-b", "main", `${P}.git`);
      g(this.tmp, "init", "-q", "-b", "main", P);
      cpSync(join(KIT, "tests", "spec-bins", "project"), P, { recursive: true });
      g(P, "add", "-A");
      g(P, "commit", "-qm", "fixture");
      g(P, "remote", "add", "origin", `${P}.git`);
      g(P, "push", "-q", "origin", "main");
      g(P, "remote", "set-head", "origin", "main");
    });
    return P;
  }

  /** run <cmd...> in cwd (default the current project): output (stdout and stderr merged) in out, exit status in rc. */
  runIn(cwd: string | null, ...cmd: Str[]): void {
    this.do(() => {
      // one descriptor for both streams keeps the order of `2>&1`; the bin is a node script (what its shebang runs)
      const file = join(this.tmp, "run.out");
      const fd = openSync(file, "w");
      let r;
      try {
        r = spawnSync(process.execPath, cmd.map(str), { cwd: cwd ?? this.P, env: this.env, stdio: ["ignore", fd, fd] });
      } finally { closeSync(fd); }
      this.out = readFileSync(file, "utf8").replace(/\n+$/, "");
      this.rc = r.status ?? 128;
    });
  }
  run(...cmd: Str[]): void { this.runIn(null, ...cmd); }

  private t(label: string, check: () => void): void {
    const n = this.steps.length;
    test(label, () => {
      while (this.cursor < n) this.steps[this.cursor++]!();
      check();
    });
  }

  has(label: string, s: Str): void {
    this.t(label, () => assert.ok(this.out.includes(str(s)), `no ${str(s)} in:\n${this.out}`));
  }
  hasnt(label: string, s: Str): void {
    this.t(label, () => assert.ok(!this.out.includes(str(s)), `unexpected ${str(s)} in:\n${this.out}`));
  }
  exits(label: string, want: number): void {
    this.t(`${label} (exit ${want})`, () => assert.equal(this.rc, want, `exit ${this.rc}, wanted ${want}; output:\n${this.out}`));
  }
  /** A file-system check made in the project. */
  ok(label: string, fn: (P: string) => boolean): void {
    this.t(label, () => assert.ok(fn(this.P), label));
  }
  /** Any condition. */
  holds(label: string, fn: () => boolean): void {
    this.t(label, () => assert.ok(fn(), label));
  }
  /** Project-relative path exists. */
  e(rel: string): boolean { return existsSync(join(this.P, rel)); }
}

/** Whether `git status --porcelain` has only staged renames, adds and modifications (the old `grep -v '^[RAM] '`). */
export const fullyStaged = (P: string): boolean =>
  run("git", ["status", "--porcelain"], { cwd: P, env: gitEnv() }).out.split("\n").filter(Boolean).every((l) => /^[RAM] /.test(l));
/** sed 's/re/repl/' over a file: the first match on each line. */
export const sed = (file: string, re: RegExp, repl: string): void =>
  writeFileSync(file, rd(file).split("\n").map((l) => l.replace(re, repl)).join("\n"));
/** A bin of ak-spec. */
export const bin = (name: string): string => join(BIN, name);
/** A line of the phase's front matter: the `archived:` lines before its closing --- (awk, joined by newlines). */
export const fmArchived = (file: string): string => {
  const out: string[] = [];
  for (const l of rd(file).split("\n").slice(1)) { if (l === "---") break; if (l.startsWith("archived: ")) out.push(l); }
  return out.join("\n");
};
/** sed '/re/d' over a file. */
export const delLines = (file: string, ...res: RegExp[]): void =>
  writeFileSync(file, rd(file).split("\n").filter((l) => !res.some((r) => r.test(l))).join("\n"));
