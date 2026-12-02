// Gate: plugin skills and executables (frontmatter, trigger phrase, paths, retired commands, exec bits, tests).
import { accessSync, constants, existsSync, readdirSync, readFileSync } from "node:fs";
import { basename, join, resolve } from "node:path";
import { byteCmp, glob, isDir, isFile, lines, readText } from "./gate-fs.ts";
import { run } from "./harness.ts";

const RETIRED = "align|baux\\.specify|board|tech\\.investigate"; // renamed commands; the list stays after the stubs go
const MAX_DESC = 1536; // Claude Code's skillListingMaxDescChars default

/** Frontmatter subset parser: [key, value] rows in order (a repeated key repeats), or "!reason" rows for what YAML rejects. */
export function frontmatter(text: string): string[] {
  const out: string[] = [];
  const val = new Map<string, string>();
  const order: string[] = [];
  let key = "", block = false, closed = false;
  const ls = lines(text);
  const bad = (n: number, why: string) => out.push(`!line ${n}: ${why}`);
  for (const [i, l] of ls.entries()) {
    const nr = i + 1;
    if (nr === 1) {
      if (l !== "---") { out.push("!no opening ---"); break; }
      continue;
    }
    if (/^---\s*$/.test(l)) { closed = true; break; }
    if (l.includes("\t")) { bad(nr, "tab"); continue; }
    if (/^\s*(#.*)?$/.test(l)) continue;
    if (/^\s/.test(l)) {
      if (key === "") { bad(nr, "indented line before any key"); continue; }
      const t = l.replace(/^\s+/, "");
      if (!block && (t.includes(": ") || t.includes(" #"))) bad(nr, '": " or " #" inside a plain value');
      const cur = val.get(key) ?? "";
      val.set(key, cur + (cur === "" ? "" : " ") + t);
      continue;
    }
    const m = /^([A-Za-z][A-Za-z0-9_-]*):(\s|$)/.exec(l);
    if (m) {
      key = m[1]!;
      let v = l.slice(key.length + 1).replace(/^\s+/, "").replace(/\s+$/, "");
      if (val.has(key)) bad(nr, `duplicate key ${key}`);
      const c = v[0] ?? "";
      block = /^[>|][-+]?$/.test(v);
      if (block) v = "";
      else if (c === '"' || c === "'") {
        if (v.length < 2 || v[v.length - 1] !== c) bad(nr, "unclosed quote"); else v = v.slice(1, -1);
      } else if ((c !== "" && "[]{}&*!%@`,>|".includes(c)) || v.includes(": ") || v.includes(" #")) bad(nr, "plain value YAML would reject");
      val.set(key, v);
      order.push(key);
      continue;
    }
    bad(nr, 'not "key: value"');
  }
  if (ls.length > 0 && !closed) out.push("!no closing ---");
  for (const k of order) out.push(`${k}\t${val.get(k)}`);
  return out;
}

/** Files under dir (symlinks not followed), sorted, minus CHANGELOG.md; text only unless includeBinary. */
function walkFiles(root: string, dir: string, accept: (name: string) => boolean): string[] {
  const acc: string[] = [];
  const rec = (rel: string) => {
    for (const e of readdirSync(join(root, rel), { withFileTypes: true }).sort((a, b) => byteCmp(a.name, b.name))) {
      const p = `${rel}/${e.name}`;
      if (e.isDirectory()) rec(p);
      else if (e.isFile() && accept(e.name)) acc.push(p);
    }
  };
  if (isDir(join(root, dir))) rec(dir);
  return acc;
}

const placeholder = (p: string) => /[<>*{}$…]/.test(p);

export function checkSkills(root: string): { out: string[]; bad: number } {
  const out: string[] = [];
  let bad = 0, nskills = 0, nbins = 0;
  const fail = (m: string) => { bad++; out.push(`FAIL ${m}`); };

  for (const p of glob(join(root, "plugins"))) {
    for (const s of glob(join(root, "plugins", p, "skills"))) {
      const dir = `plugins/${p}/skills/${s}`;
      if (!isDir(join(root, dir))) continue;
      const f = `${dir}/SKILL.md`;
      if (!isFile(join(root, f))) { fail(`${dir}: no SKILL.md`); continue; }
      nskills++;
      const body = readText(join(root, f));
      const fm = frontmatter(body);
      const errs = fm.filter((l) => l.startsWith("!"));
      if (errs.length) { for (const e of errs) fail(`${f}: frontmatter ${e.slice(1)}`); continue; }
      const get = (k: string) => fm.filter((l) => l.startsWith(`${k}\t`)).map((l) => l.slice(k.length + 1)).join("\n");
      const name = get("name"), desc = get("description");
      if (name !== s) fail(`${f}: name '${name}' is not the folder name '${s}'`);
      if (desc === "") fail(`${f}: empty description`);
      if (get("disable-model-invocation") !== "true") {
        if (!/\buse (when|if|whenever|before|after|during)\b/i.test(desc)) fail(`${f}: model-invoked description has no trigger phrase (Use when/if/whenever/before/after/during …)`);
        const len = [...desc].length + [...get("when_to_use")].length;
        if (len > MAX_DESC) out.push(`WARN ${f}: description + when_to_use is ${len} chars; the skill listing cuts it at ${MAX_DESC}`);
      }
      if (body.includes("$ARGUMENTS") && !fm.some((l) => l.startsWith("argument-hint"))) fail(`${f}: reads $ARGUMENTS but has no argument-hint`);
    }
  }

  // Paths. Placeholders (<…>, *, {…}, $VAR, …) are not paths; a trailing . , or \ is punctuation or a JSON escape.
  const plugFiles = walkFiles(root, "plugins", (n) => n !== "CHANGELOG.md");
  const texts = new Map<string, string>();
  const textOf = (f: string): string | undefined => {
    if (!texts.has(f)) {
      const b = readFileSync(join(root, f));
      texts.set(f, b.includes(0) ? "" : b.toString("utf8"));
    }
    return texts.get(f);
  };
  for (const file of plugFiles) {
    for (const l of lines(textOf(file)!)) {
      for (const m of l.matchAll(/\$\{CLAUDE_PLUGIN_ROOT\}\/[^\][ "'`(),;:]+/g)) {
        let p = m[0].slice("${CLAUDE_PLUGIN_ROOT}/".length).replace(/[.,\\]$/, "");
        const plugin = file.slice("plugins/".length).split("/")[0]!;
        if (placeholder(p)) continue;
        if (!existsSync(`${root}/plugins/${plugin}/${p}`)) fail(`${file}: \${CLAUDE_PLUGIN_ROOT}/${p} does not exist in plugins/${plugin}`);
      }
    }
  }
  for (const file of plugFiles.filter((f) => f.endsWith(".md"))) {
    for (const l of lines(textOf(file)!)) {
      for (const m of l.matchAll(/`plugins\/[^` ]*`/g)) {
        const p = m[0].slice(1, -1).replace(/:.*/, "");
        if (placeholder(p)) continue;
        if (!existsSync(`${root}/${p}`)) fail(`${file}: \`${p}\` does not exist`);
      }
    }
  }

  // Retired commands: only their own stub folders and lines that say "Deprecated" may name them.
  const retired = new RegExp(`(^|[^A-Za-z0-9._/-])/(${RETIRED})([^A-Za-z0-9._-]|$)`);
  const stub = new RegExp(`^(${RETIRED})$`);
  for (const file of plugFiles) {
    for (const [i, text] of lines(textOf(file)!).entries()) {
      if (!retired.test(text)) continue;
      if (/\/skills\/.*\/./.test(file) && stub.test(basename(join(file, ".."))) ) continue;
      if (!text.includes("Deprecated")) fail(`${file}:${i + 1} names a retired command: ${text}`);
    }
  }

  // Executables: exec bit (the git index mode when tracked, else the file mode) and a test naming them.
  let testBufs: Buffer[] | undefined;
  const tests = () => testBufs ??= [
    ...walkFiles(root, "tests", (n) => !n.endsWith(".md")),
    ...glob(join(root, "scripts"), "").filter((n) => /^test-/.test(n) && !n.endsWith(".md")).map((n) => `scripts/${n}`).filter((f) => isFile(join(root, f))),
  ].map((f) => readFileSync(join(root, f)));
  const bins: string[] = [];
  for (const p of glob(join(root, "plugins"))) {
    for (const f of glob(join(root, "plugins", p, "bin"))) bins.push(`plugins/${p}/bin/${f}`);
    for (const s of glob(join(root, "plugins", p, "skills"))) for (const f of glob(join(root, "plugins", p, "skills", s, "scripts"))) bins.push(`plugins/${p}/skills/${s}/scripts/${f}`);
  }
  // bash expands plugins/*/bin/* for all plugins first, then plugins/*/skills/*/scripts/*
  const binFirst = bins.filter((f) => /\/bin\/[^/]+$/.test(f)), scr = bins.filter((f) => !/\/bin\/[^/]+$/.test(f));
  for (const f of [...binFirst, ...scr]) {
    if (!isFile(join(root, f))) continue;
    const b = basename(f);
    if (f.includes("/bin/") && b.startsWith("_")) continue; // sourced-only helpers: tested through the bins that source them
    nbins++;
    if (f.includes("/bin/")) {
      const mode = run("git", ["ls-files", "-s", "--", f], { cwd: root }).out.slice(0, 6);
      if (mode !== "") {
        if (mode !== "100755") fail(`${f}: git mode ${mode}, need 100755 (git update-index --chmod=+x ${f})`);
      } else {
        try { accessSync(join(root, f), constants.X_OK); } catch { fail(`${f}: not executable (chmod +x ${f})`); }
      }
    }
    const needle = Buffer.from(b);
    if (!tests().some((buf) => buf.includes(needle))) fail(`${f}: no test under tests/ names ${b}`);
  }

  out.push(`check-skills: ${nskills} skill(s), ${nbins} executable(s), ${bad} failure(s)`);
  return { out, bad };
}

export function main(argv: string[], defaultRoot: string): number {
  const root = resolve(argv[0] ?? defaultRoot);
  if (!isDir(root)) { console.error(`check-skills: ${root}: not a directory`); return 1; }
  const { out, bad } = checkSkills(root);
  console.log(out.join("\n"));
  return bad === 0 ? 0 : 1;
}
