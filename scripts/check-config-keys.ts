// Gate: CONFIGURATION.md §2 and docs/SPEC.md §4.1 list exactly the config keys the kit reads, the list in
// plugins/ak-discipline/data/config-keys.json (ak-doctor's). A doc key is the first cell of a table whose header starts
// "| Key"; a placeholder segment (`teams.<workflow>`) or a list `.*` is dropped. A doc key may name an object whose
// fields the list holds (`branchStrategy` for `branchStrategy.development`). A doc that is absent is skipped.
// Usage: node scripts/check-config-keys.ts [ROOT]
import { existsSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";

const ROOT = resolve(process.argv[2] || join(import.meta.dirname, ".."));
const norm = (k: string) => k.replace(/(\.<[^>]*>|\.\*)+$/, "");
const DATA = "plugins/ak-discipline/data/config-keys.json";
let keys: string[];
try { keys = (JSON.parse(readFileSync(join(ROOT, DATA), "utf8")).keys as string[]).map(norm); } catch { console.log(`FAIL ${DATA}: missing or not valid JSON`); process.exit(1); }

/** The first-cell keys of the "| Key" tables between the heading matching `from` and the next heading matching `to`. */
function docKeys(md: string, from: RegExp, to: RegExp): string[] {
  const out: string[] = [];
  let on = false, table = false;
  for (const l of md.split("\n")) {
    if (from.test(l)) on = true;
    else if (on && to.test(l)) break;
    if (!on) continue;
    if (!l.startsWith("|")) { table = false; continue; }
    if (/^\|\s*Key\s*\|/.test(l)) { table = true; continue; }
    const k = table ? /^\|\s*`([^`]+)`/.exec(l)?.[1] : undefined;
    if (k) out.push(norm(k));
  }
  return out;
}

const covers = (d: string, k: string) => k === d || k.startsWith(`${d}.`);
let bad = 0, docs = 0;
for (const [file, from, to] of [["CONFIGURATION.md", /^## 2\. /, /^## /], ["docs/SPEC.md", /^### 4\.1 /, /^##+ /]] as const) {
  if (!existsSync(join(ROOT, file))) { console.log(`config-keys: ${file} skipped, not in this tree`); continue; }
  docs++;
  const doc = docKeys(readFileSync(join(ROOT, file), "utf8"), from, to);
  if (!doc.length) { bad++; console.log(`FAIL ${file}: no "| Key" table found in its config keys section`); continue; }
  for (const k of keys) if (!doc.some((d) => covers(d, k))) { bad++; console.log(`FAIL ${file}: no row for ${k} (read by the kit, in ${DATA})`); }
  for (const d of new Set(doc)) if (!keys.some((k) => covers(d, k))) { bad++; console.log(`FAIL ${file}: row ${d} is no key the kit reads (not in ${DATA})`); }
}
console.log(`check-config-keys: ${keys.length} key(s), ${docs} doc(s), ${bad} failure(s)`);
process.exit(bad === 0 ? 0 : 1);
