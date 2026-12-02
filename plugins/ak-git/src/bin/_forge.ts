// Shared by ak-forge and its two backends (_forge-github.ts, _forge-gitlab.ts): the resolved forge, output, the CLI call
// with its error line, the attribution refusal and jq's alternative operator. Every exit here ends the process.
import * as fs from "node:fs";
import { compact, onPath, run } from "../lib.ts";

// forge: host and path (`-` when unknown) of the project, set by ak-forge before any backend call.
export const forge = { host: "", path: "-" };

// out/err: synchronous writes, so a process.exit right after loses nothing (an async pipe on macOS would).
export const out = (s: string): void => {
  fs.writeSync(1, s);
};
export const err = (s: string): void => {
  fs.writeSync(2, s);
};
export const json = (v: unknown): void => out(compact(v));
export const die = (msg: string, code: number): never => {
  err(`${msg}\n`);
  process.exit(code);
};

// cut(s): `$(…)`'s trailing-newline cut.
export const cut = (s: string): string => s.replace(/\n+$/, "");

// fail(cli, stderr): exit 1 with the CLI's error line: the message under glab's boxed "ERROR" banner, else its first
// non-blank line.
export function fail(cli: string, stderr: string): never {
  const lines = stderr.split("\n");
  const box = lines.findIndex((l) => /^[ \t]*ERROR[ \t]*$/.test(l));
  let l = box < 0 ? undefined : lines.slice(box + 1).find((x) => /\S/.test(x))?.trim();
  if (!l) l = lines.find((x) => /\S/.test(x));
  return die(`ak-forge: ${l || `${cli} failed`}`, 1);
}

// call(cli, args, input): the CLI with an argument array; its stdout, or exit 1 (fail) when it fails. ok lists the
// other exit codes that count as success.
export function call(cli: string, args: string[], opts: { input?: string; ok?: number[] } = {}): { stdout: string; stderr: string } {
  const r = run(cli, args, { input: opts.input });
  if (r.status !== 0 && !(r.status !== null && opts.ok?.includes(r.status))) fail(cli, r.stderr);
  return r;
}

// attribution(text): its first line opening with a Co-authored-by: trailer or a "Generated with" line (the commit gate's
// rule, scripts/check-commit-attribution.ts), else undefined.
export const attribution = (s: string): string | undefined =>
  s.split("\n").find((l) => /^[^A-Za-z0-9]*(co-authored-by:|generated\s+with\s)/i.test(l));

// clean(text): exit 2 on an attribution line.
export function clean(s: string): void {
  const l = attribution(s);
  if (l !== undefined) die(`ak-forge: refused, attribution line: ${l}`, 2);
}

// alt(a, b): jq's `a // b` (null, false and absent take b); nul(v): absent as null (a jq object field).
export const alt = <T>(a: unknown, b: T): unknown => (a === undefined || a === null || a === false ? b : a);
export const nul = (v: unknown): unknown => (v === undefined ? null : v);
// raw(v): `jq -r` of one value (tostring): a string as is, anything else as JSON.
export const raw = (v: unknown): string => (typeof v === "string" ? v : JSON.stringify(nul(v)));

// tail150(s): `tail -n 150 <<<"$(…)"`.
export const tail150 = (s: string): string => `${cut(s).split("\n").slice(-150).join("\n")}\n`;

// stream(s): every array or object of a concatenated JSON stream (glab api --paginate prints one array per page), as
// `jq -s` reads them. shortcut: a top-level scalar is skipped; the forge APIs paged here return arrays.
export function stream(s: string): unknown[] {
  const vals: unknown[] = [];
  let depth = 0;
  let str = false;
  let start = 0;
  for (let i = 0; i < s.length; i++) {
    const c = s[i];
    if (str) {
      if (c === "\\") i++;
      else if (c === '"') str = false;
    } else if (c === '"') str = true;
    else if (c === "[" || c === "{") {
      if (depth++ === 0) start = i;
    } else if ((c === "]" || c === "}") && --depth === 0) vals.push(JSON.parse(s.slice(start, i + 1)));
  }
  return vals;
}

// sleep2(): a 2 s wait; sleep(1) where there is one (tests stub it), else in process.
export function sleep2(): void {
  if (onPath("sleep") && run("sleep", ["2"]).status === 0) return;
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 2000);
}

// list(s): stream(s) added up as `jq -s 'add // []'` does for pages of arrays.
export const list = (s: string): Record<string, unknown>[] => stream(s).flat() as Record<string, unknown>[];
