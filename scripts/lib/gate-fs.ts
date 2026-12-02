// Small file helpers shared by the check-hook-headers, check-sha-pins and check-skills gates.
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";

/** Lines of a text as awk and grep see them: split on \n, no empty last line after a final newline. */
export function lines(text: string): string[] {
  const l = text.split("\n");
  if (l[l.length - 1] === "") l.pop();
  return l;
}

export function isFile(p: string): boolean {
  try { return statSync(p).isFile(); } catch { return false; }
}

export function isDir(p: string): boolean {
  try { return statSync(p).isDirectory(); } catch { return false; }
}

export function readText(p: string): string {
  return readFileSync(p, "utf8");
}

/** Bash `dir/*suffix`: entries not starting with a dot, ending in suffix, sorted bytewise; [] for a missing dir. */
export function glob(dir: string, suffix = ""): string[] {
  if (!existsSync(dir)) return [];
  return readdirSync(dir)
    .filter((n) => !n.startsWith(".") && n.endsWith(suffix))
    .sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
}

/** Bytewise (LC_ALL=C) comparison. */
export function byteCmp(a: string, b: string): number {
  return a < b ? -1 : a > b ? 1 : 0;
}
