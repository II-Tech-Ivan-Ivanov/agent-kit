// ak-guard hook check confirm-prod-database (hooks/main.mjs PreToolUse confirm-prod-database)
// event: PreToolUse matcher: mcp__.* decisions: ask|pass fails: open
// writes: none network: none switch: none
// Asks when a tool matching guardrails.productionDatabases[].toolPattern targets a listed projectRef.

import { akConfig, ask, at, grepE, shellPwd, text, truthy, type Payload, type Result } from "../lib.ts";

// jq's `.[]?`: an array's items or an object's values; nothing for anything else.
const items = (v: unknown): unknown[] => (Array.isArray(v) ? v : v !== null && typeof v === "object" ? Object.values(v) : []);

const POSIX: Record<string, string> = {
  alnum: "A-Za-z0-9",
  alpha: "A-Za-z",
  digit: "0-9",
  space: "\\s",
  upper: "A-Z",
  lower: "a-z",
  punct: "!-\\/:-@\\[-`{-~",
  xdigit: "0-9A-Fa-f",
  word: "A-Za-z0-9_",
};
// ere(p): a grep -E pattern as a JS RegExp source: in a bracket expression its POSIX classes ([[:alnum:]_]) become
// ranges, and a leading ] and a backslash stay literal (as in ERE); an unknown class throws, as grep -E rejects it.
// shortcut: other ERE-only syntax (\< \>) is not translated; upgrade when a toolPattern needs it.
export const ere = (p: string): string =>
  p.replace(/\[(\^?\]?)((?:\[:[a-z]+:\]|\[(?!:)|[^\][])*)\]/g, (_, lead: string, body: string) => {
    const cls = body.replaceAll("\\", "\\\\").replace(/\[:([a-z]+):\]/g, (_c, n: string) => {
      if (!(n in POSIX)) throw new SyntaxError(`unknown class [:${n}:]`);
      return POSIX[n];
    });
    return `[${lead.replace("]", "\\]")}${cls}]`;
  });

export default function confirmProdDatabase(p: Payload): Result | undefined {
  const tool = text(p.tool_name);
  const cwd = text(p.cwd);
  if (!tool) return;

  const entries = items(at(akConfig(cwd || shellPwd()), "guardrails", "productionDatabases")).filter(
    (e) => e !== null && typeof e === "object" && !Array.isArray(e),
  );
  if (!entries.length) return;

  // Top-level string arguments of the call (project_id, ref, …) are compared to the listed refs, line by line.
  const ti = p.tool_input;
  const args = items(truthy(ti) ? ti : {})
    .filter((v): v is string => typeof v === "string")
    .flatMap((s) => s.split("\n"));

  let ref = "";
  outer: for (const entry of entries) {
    const pattern = text(at(entry, "toolPattern"));
    if (!pattern) continue;
    let re: RegExp;
    try {
      re = new RegExp(ere(pattern));
    } catch {
      continue; // grep -E rejects it: no match
    }
    if (!re.test(tool)) continue;
    for (const r of items(at(entry, "projectRefs"))) {
      if (typeof r === "string" && r && args.includes(r)) {
        ref = r;
        break outer;
      }
    }
  }
  if (!ref) return;

  const q = at(ti, "query");
  const sql = text(truthy(q) ? q : at(ti, "sql"));
  if (sql) {
    // The literal stripper below knows only '…' with '' doubling: E'\'' and $$…$$ could hide a write.
    if (grepE(sql, /\$[A-Za-z_]*\$|(^|[^A-Za-z0-9_])[Ee]'|\\/)) {
      return ask(
        `[prod-guard] SQL with dollar-quoting, E'' strings or backslashes (${tool}) against PRODUCTION database ${ref}. Confirm it is read-only and intended.`,
      );
    }
    // Read-only = one statement, read keyword first, no write verb or side-effect function outside
    // string literals and comments (both stripped first).
    const flat = sql
      .replace(/'(?:[^']|'')*'|--[^\n]*|\/\*[\s\S]*?\*\//g, " ")
      .replace(/[\r\n]/g, " ")
      .replace(/;[ \t\v\f]*$/, "");
    if (
      /^[ \t\v\f]*(select|with|explain|show)[ \t\v\f]/i.test(flat) &&
      !flat.includes(";") &&
      !/(^|[^A-Za-z0-9_])((insert|update|delete|merge|drop|alter|truncate|create|grant|revoke|copy|call|do|into|refresh|vacuum|comment|lock|set|reset|nextval|setval|set_config|pg_terminate_backend|pg_cancel_backend|pg_reload_conf|dblink[a-z_]*|lo_[a-z_]+)([^A-Za-z0-9_]|$)|cron\.)/i.test(
        flat,
      )
    ) {
      return;
    }
    return ask(`[prod-guard] Non-read-only SQL (${tool}) against PRODUCTION database ${ref}. Confirm this write is intended for production.`);
  }

  return ask(`[prod-guard] ${tool} targets PRODUCTION database ${ref}. Confirm it was verified on a non-production target first.`);
}
