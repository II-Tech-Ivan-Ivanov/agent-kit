// Usage: ak-startup-numbers runway|unit|market|date --<input> <number> ... (run with no args for the list).
// Business arithmetic for /startup.numbers: one JSON object on stdout, exit 0; bad input exits 2 with
// one "ak-startup-numbers: <reason>" line on stderr. Never cap tables, SAFEs or valuations.
import * as fs from "node:fs";
import { pretty } from "../lib.ts";

const usage = (): never => {
  fs.writeSync(
    2,
    `usage: ak-startup-numbers runway --cash N --costs N [--revenue N] [--growth PCT] [--start YYYY-MM]
       ak-startup-numbers unit   --price N --margin PCT --churn PCT --cac N [--runway MONTHS]
       ak-startup-numbers market --customers N --price N --period month|year [--reach PCT]
       ak-startup-numbers date   --from YYYY-MM-DD --add Nd|Nw
Money is per month (market: per --period); PCT is a percentage (12.5 = 12.5%).
`,
  );
  process.exit(64);
};
const bad = (m: string): never => {
  fs.writeSync(2, `ak-startup-numbers: ${m}\n`);
  process.exit(2);
};

const args = process.argv.slice(2);
if (args.length < 1) usage();
const cmd = args.shift() as string;
const v = new Map<string, string>();
while (args.length) {
  const f = args[0];
  if (!f.startsWith("--")) bad(`unexpected argument '${f}'`);
  if (f === "--") bad(`empty flag '${f}'`);
  if (args.length < 2 || args[1] === "") bad(`${f} needs a value`);
  if (v.has(f.slice(2))) bad(`${f} given twice`);
  v.set(f.slice(2), args[1]);
  args.splice(0, 2);
}
// allowed(flags): every given flag is one of these
const allowed = (...flags: string[]): void => {
  for (const k of v.keys()) if (!flags.includes(k)) bad(`unknown flag --${k} for ${cmd}`);
};
// num(flag, default): a non-negative decimal, else exit 2
const num = (flag: string, dflt?: string): number => {
  const x = v.get(flag) ?? dflt ?? "";
  if (!x) bad(`--${flag} is required`);
  if (!/^[0-9]+(\.[0-9]+)?$/.test(x)) bad(`--${flag} must be a non-negative number, got '${x}'`);
  return Number(x);
};
// r2: jq's (. * 100 | round) / 100; round is half away from zero.
const r2 = (x: number): number => (Math.sign(x) * Math.round(Math.abs(x * 100))) / 100;
const print = (o: unknown): void => void fs.writeSync(1, pretty(o));

switch (cmd) {
  case "runway": {
    allowed("cash", "costs", "revenue", "growth", "start");
    const now = new Date();
    const start = v.get("start") ?? `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}`;
    if (!/^[0-9]{4}-(0[1-9]|1[0-2])$/.test(start)) bad(`--start must be YYYY-MM, got '${start}'`);
    const cash = num("cash");
    const costs = num("costs");
    const rev = num("revenue", "0");
    const g = num("growth", "0");
    if (costs === 0) bad("--costs must be above 0");
    const [y, m] = start.split("-").map(Number);
    const month = (k: number): string => {
      const t = y * 12 + m - 1 + k;
      return `${Math.floor(t / 12)}-${String((t % 12) + 1).padStart(2, "0")}`;
    };
    // shortcut: simulates at most 120 months, month by month; enough for a startup's planning horizon
    let k = 0;
    let c = cash;
    let be: number | null = null;
    let out: number | null = null;
    while (be === null && out === null && k < 120) {
      const r = rev * Math.pow(1 + g / 100, k);
      if (r >= costs) be = k;
      else if (c - (costs - r) < -0.005) out = k; // a shortfall under half a cent is float noise
      else {
        c -= costs - r;
        k++;
      }
    }
    print({
      status: be !== null ? "breakeven" : out !== null ? "out_of_cash" : "beyond_horizon",
      net_burn_first_month: r2(costs - rev),
      runway_months: out,
      zero_cash_month: out !== null ? month(out) : null,
      breakeven_month: be !== null ? month(be) : null,
      horizon_months: 120,
    });
    break;
  }
  case "unit": {
    allowed("price", "margin", "churn", "cac", "runway");
    const p = num("price");
    const m = num("margin");
    const c = num("churn");
    const cac = num("cac");
    const rw = v.has("runway") ? num("runway") : -1; // no --runway: payback_exceeds_runway is unknown (null), never false
    if (m > 100) bad("--margin must be at most 100");
    if (c <= 0 || c > 100) bad("--churn must be above 0 and at most 100");
    if (p <= 0 || m === 0) bad("--price and --margin must be above 0");
    if (cac <= 0) bad("--cac must be above 0");
    const gp = (p * m) / 100;
    const ltv = (gp * 100) / c;
    const pb = cac / gp;
    print({
      gross_profit_per_month: r2(gp),
      lifetime_months: r2(100 / c),
      ltv: r2(ltv),
      ltv_to_cac: r2(ltv / cac),
      cac_payback_months: r2(pb),
      payback_exceeds_lifetime: pb > 100 / c,
      payback_exceeds_runway: rw >= 0 ? pb > rw : null,
    });
    break;
  }
  case "market": {
    allowed("customers", "price", "period", "reach");
    const period = v.get("period") ?? "";
    if (!period) bad("--period is required (month or year)");
    if (!/^(month|year)$/.test(period)) bad(`--period must be month or year, got '${period}'`);
    const n = num("customers");
    const p = num("price");
    const reach = v.has("reach") ? num("reach") : -1;
    if (reach > 100) bad("--reach must be at most 100");
    const yp = period === "month" ? p * 12 : p;
    print({
      customers: n,
      price_per_year: r2(yp),
      market_per_year: r2(n * yp),
      reachable_per_year: reach >= 0 ? r2((n * yp * reach) / 100) : null,
    });
    break;
  }
  case "date": {
    allowed("from", "add");
    const from = v.get("from") ?? "";
    if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(from)) bad(`--from must be YYYY-MM-DD, got '${from}'`);
    const add = /^([0-9]+)(d|w)$/.exec(v.get("add") ?? "") ?? bad(`--add must be <N>d or <N>w, got '${v.get("add") ?? ""}'`);
    const days = Number(add[1]) * (add[2] === "w" ? 7 : 1);
    // calendar days in UTC: no DST shift
    const [y, m, d] = from.split("-").map(Number);
    const t = new Date(0).setUTCFullYear(y, m - 1, d); // Date.UTC would read years 0-99 as 19xx
    const ymd = (ms: number): string => new Date(ms).toISOString().slice(0, 10);
    if (ymd(t) !== from) bad(`--from is not a real date: ${from}`);
    print({ date: ymd(t + days * 86400000) });
    break;
  }
  default:
    usage();
}
