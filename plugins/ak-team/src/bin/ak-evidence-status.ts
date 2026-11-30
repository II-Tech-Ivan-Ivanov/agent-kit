// /tech.audit's follow-through: is each earlier finding's Evidence still in its files? Reads one `<files>\t<evidence>`
// row per line (`<files>`: one or more paths relative to the root, comma-separated) and prints, in the same order,
// `<files>\tpresent` when the whitespace-normalized evidence is in one of the files with all whitespace, newlines
// included, squeezed (so evidence may join several lines), else `<files>\tgone\t<sha> "<subject>"` (the newest commit
// that changed how often it occurs, `git log -S`, spacing ignored) or `<files>\tgone\tcommit not found`. A missing
// file is gone. The evidence reaches git as an argument, never as shell text, so a quote in repository code breaks
// nothing. No model tokens. Exit 0; 2: usage error or empty evidence.
import * as fs from "node:fs";
import * as path from "node:path";
import { git } from "../lib.ts";

const usage = (): never => {
  fs.writeSync(2, "Usage: ak-evidence-status [--root <repo root>] <rows.tsv>\n");
  process.exit(2);
};
const args = process.argv.slice(2);
let root = ".";
if (args[0] === "--root") {
  if (args.length < 2) usage();
  root = args[1];
  args.splice(0, 2);
}
if (args.length !== 1) usage();
const isFile = (p: string): boolean => fs.statSync(p, { throwIfNoEntry: false })?.isFile() ?? false;
if (!isFile(args[0])) usage();
if (!fs.statSync(root, { throwIfNoEntry: false })?.isDirectory()) {
  fs.writeSync(2, `ak-evidence-status: no folder ${root}\n`);
  process.exit(2);
}

const norm = (s: string): string => s.replace(/\s+/g, " ").trim();
const lines = fs.readFileSync(args[0], "utf8").split("\n");
if (lines[lines.length - 1] === "") lines.pop();
let out = "";
lines.forEach((line, i) => {
  const tab = line.indexOf("\t");
  const file = tab < 0 ? line : line.slice(0, tab);
  if (!file) return;
  const ev = norm(tab < 0 ? "" : line.slice(tab + 1));
  if (!ev) {
    fs.writeSync(1, out);
    fs.writeSync(2, `ak-evidence-status: ${args[0]}:${i + 1}: no evidence for ${file}\n`);
    process.exit(2);
  }
  const files = file.split(","); // paths never hold a comma: ak-check-citations' path class excludes it
  if (files.some((f) => isFile(path.join(root, f)) && fs.readFileSync(path.join(root, f), "utf8").replace(/\s+/g, " ").includes(ev))) {
    out += `${file}\tpresent\n`;
    return;
  }
  // ERE of the evidence with every space matching any run of whitespace (newlines too), as the compare above does.
  const re = ev.replace(/[\][\\.*^$+?(){}|]/g, "\\$&").replace(/ /g, "[[:space:]]+");
  const hit = git(["-C", root, "log", "--pickaxe-regex", `-S${re}`, "-n1", "--format=%h \"%s\"", "--", ...files]).stdout.replace(/\n+$/, "");
  out += `${file}\tgone\t${hit || "commit not found"}\n`;
});
fs.writeSync(1, out);
