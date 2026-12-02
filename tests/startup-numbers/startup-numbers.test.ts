// Proves ak-startup-numbers (ak-startup): runway, unit economics, bottom-up market size and review dates against
// hand-computed figures, and that bad input exits 2 with one reason line and nothing on stdout.
import assert from "node:assert/strict";
import { join } from "node:path";
import { test } from "node:test";
import { kitRoot, run } from "../../scripts/lib/harness.ts";
import { refuse as refuseWith } from "../lib/refuse.ts";

const BIN = join(kitRoot(), "plugins/ak-startup/bin/ak-startup-numbers");

// same: exit 0 and exactly that object (key order does not matter, as with jq -S)
function same(label: string, want: object, ...args: string[]): void {
  test(label, () => {
    const r = run(BIN, args);
    assert.equal(r.code, 0, `rc=${r.code} out=${r.out} err=${r.err}`);
    assert.deepStrictEqual(JSON.parse(r.out), want);
  });
}
const refuse = (label: string, want: string, ...args: string[]): void => {
  test(label, () => refuseWith(BIN, args, want));
};

// 420000 / 30000 = 14 funded months from 2026-12; the 15th (2028-02) cannot be paid.
same("runway: flat burn",
  { status: "out_of_cash", net_burn_first_month: 30000, runway_months: 14, zero_cash_month: "2028-02", breakeven_month: null, horizon_months: 120 },
  "runway", "--cash", "420000", "--costs", "30000", "--start", "2026-12");
// Revenue 5000 growing 20%/month reaches 20000 costs in month index 8 (21499.08) with 22495.42 cash left.
same("runway: growth reaches break-even first",
  { status: "breakeven", net_burn_first_month: 15000, runway_months: null, zero_cash_month: null, breakeven_month: "2027-08", horizon_months: 120 },
  "runway", "--cash", "100000", "--costs", "20000", "--revenue", "5000", "--growth", "20", "--start", "2026-12");
same("runway: year rollover",
  { status: "out_of_cash", net_burn_first_month: 1000, runway_months: 2, zero_cash_month: "2027-01", breakeven_month: null, horizon_months: 120 },
  "runway", "--cash", "2500", "--costs", "1000", "--start", "2026-11");
same("runway: beyond the horizon",
  { status: "beyond_horizon", net_burn_first_month: 1, runway_months: null, zero_cash_month: null, breakeven_month: null, horizon_months: 120 },
  "runway", "--cash", "1000", "--costs", "1", "--start", "2026-12");
// 30000.30 / 10000.10 is exactly 3 months; float noise below half a cent must not cut one.
same("runway: decimal burn, exact multiple",
  { status: "out_of_cash", net_burn_first_month: 10000.1, runway_months: 3, zero_cash_month: "2027-03", breakeven_month: null, horizon_months: 120 },
  "runway", "--cash", "30000.30", "--costs", "10000.10", "--start", "2026-12");
same("runway: no cash",
  { status: "out_of_cash", net_burn_first_month: 20, runway_months: 0, zero_cash_month: "2026-12", breakeven_month: null, horizon_months: 120 },
  "runway", "--cash", "0", "--costs", "20", "--start", "2026-12");
same("runway: already break-even",
  { status: "breakeven", net_burn_first_month: -10, runway_months: null, zero_cash_month: null, breakeven_month: "2026-12", horizon_months: 120 },
  "runway", "--cash", "0", "--revenue", "30", "--costs", "20", "--start", "2026-12");
// Step changes (--change): from that month on the new costs and/or revenue; revenue growth restarts from a new level.
// A hire in month 3: 3 * 10000 leaves 70000; 20000 a month pays months 3, 4, 5 (10000 left); month 6 (2027-07) cannot.
same("runway: a later cost step",
  { status: "out_of_cash", net_burn_first_month: 10000, runway_months: 6, zero_cash_month: "2027-07", breakeven_month: null, horizon_months: 120 },
  "runway", "--cash", "100000", "--costs", "10000", "--start", "2027-01", "--change", "2027-04:costs=20000");
// Profitable at first (+2000 twice: 34000), then revenue drops to 4000: 6000 a month pays months 2-6 (4000 left).
same("runway: a revenue drop ends break-even",
  { status: "out_of_cash", net_burn_first_month: -2000, runway_months: 7, zero_cash_month: "2027-08", breakeven_month: null, horizon_months: 120 },
  "runway", "--cash", "30000", "--costs", "10000", "--revenue", "12000", "--start", "2027-01", "--change", "2027-03:revenue=4000");
// Revenue covers costs from 2027-03 (15000 vs 10000) and still does after the 2027-06 step to 12000: break-even 2027-03.
same("runway: break-even that holds through a later step",
  { status: "breakeven", net_burn_first_month: 5000, runway_months: null, zero_cash_month: null, breakeven_month: "2027-03", horizon_months: 120 },
  "runway", "--cash", "50000", "--costs", "10000", "--revenue", "5000", "--start", "2027-01", "--change", "2027-06:costs=12000", "--change", "2027-03:revenue=15000");
// Even until 2027-04 (20000 kept), then 5000 a month pays months 3-6 (0 left); month 7 (2027-08) cannot.
same("runway: break-even lost to a later cost step",
  { status: "out_of_cash", net_burn_first_month: 0, runway_months: 7, zero_cash_month: "2027-08", breakeven_month: null, horizon_months: 120 },
  "runway", "--cash", "20000", "--costs", "10000", "--revenue", "10000", "--start", "2027-01", "--change", "2027-04:costs=15000");
// Revenue reset to 1000 in 2027-02 doubles from there: 1000, 2000, 4000, 8000 >= 5000 in 2027-05 (without it: 2027-04).
same("runway: growth restarts from a new revenue level",
  { status: "breakeven", net_burn_first_month: 4000, runway_months: null, zero_cash_month: null, breakeven_month: "2027-05", horizon_months: 120 },
  "runway", "--cash", "100000", "--costs", "5000", "--revenue", "1000", "--growth", "100", "--start", "2027-01", "--change", "2027-02:revenue=1000");
// Both in one change: 5000 burnt in 2027-01, then revenue 9000 covers costs 8000 from 2027-02.
same("runway: costs and revenue in one change",
  { status: "breakeven", net_burn_first_month: 5000, runway_months: null, zero_cash_month: null, breakeven_month: "2027-02", horizon_months: 120 },
  "runway", "--cash", "10000", "--costs", "5000", "--start", "2027-01", "--change", "2027-02:costs=8000,revenue=9000");
// 50 * 80% = 40/month; 1/4% = 25 months; LTV 1000; 1000/300 = 3.33; 300/40 = 7.5 months.
// No --runway: whether payback beats the runway is unknown (null), never false.
same("unit economics",
  { gross_profit_per_month: 40, lifetime_months: 25, ltv: 1000, ltv_to_cac: 3.33, cac_payback_months: 7.5, payback_exceeds_lifetime: false, payback_exceeds_runway: null },
  "unit", "--price", "50", "--margin", "80", "--churn", "4", "--cac", "300");
same("unit: payback inside the runway",
  { gross_profit_per_month: 40, lifetime_months: 25, ltv: 1000, ltv_to_cac: 3.33, cac_payback_months: 7.5, payback_exceeds_lifetime: false, payback_exceeds_runway: false },
  "unit", "--price", "50", "--margin", "80", "--churn", "4", "--cac", "300", "--runway", "12");
// Cash trap: 100 * 80% = 80/month; LTV 8000 is 4x the CAC, but 2000/80 = 25 months payback > 14 months runway.
same("unit: cash trap, payback beyond the runway",
  { gross_profit_per_month: 80, lifetime_months: 100, ltv: 8000, ltv_to_cac: 4, cac_payback_months: 25, payback_exceeds_lifetime: false, payback_exceeds_runway: true },
  "unit", "--price", "100", "--margin", "80", "--churn", "1", "--cac", "2000", "--runway", "14");
// 1/10% = 10 months lifetime; 600/40 = 15 months payback: the customer leaves before paying back.
same("unit: payback beyond the lifetime",
  { gross_profit_per_month: 40, lifetime_months: 10, ltv: 400, ltv_to_cac: 0.67, cac_payback_months: 15, payback_exceeds_lifetime: true, payback_exceeds_runway: null },
  "unit", "--price", "50", "--margin", "80", "--churn", "10", "--cac", "600");
same("unit: --period month is the default",
  { gross_profit_per_month: 40, lifetime_months: 25, ltv: 1000, ltv_to_cac: 3.33, cac_payback_months: 7.5, payback_exceeds_lifetime: false, payback_exceeds_runway: null },
  "unit", "--price", "50", "--margin", "80", "--churn", "4", "--cac", "300", "--period", "month");
// Annual contract: 1200/year = 100/month, * 80% = 80/month. Annual churn 20% keeps 0.8 of customers a year, so
// 0.8^(1/12) = e^(ln 0.8 / 12) = e^-0.0185953 = 0.9815765 a month: monthly churn 1.84235% (not 20/12 = 1.67%);
// lifetime 100/1.84235 = 54.28 months; LTV 80 * 54.2786 = 4342.29; 4342.29/2000 = 2.17; payback 2000/80 = 25 > 14.
same("unit: yearly price and annual churn",
  { gross_profit_per_month: 80, lifetime_months: 54.28, ltv: 4342.29, ltv_to_cac: 2.17, cac_payback_months: 25, payback_exceeds_lifetime: false, payback_exceeds_runway: true },
  "unit", "--price", "1200", "--margin", "80", "--churn", "20", "--cac", "2000", "--runway", "14", "--period", "year");
// Annual churn 100%: 1 - 0^(1/12) = 100% a month, lifetime 1; 120/year = 10/month * 50% = 5; payback 10/5 = 2 > 1.
same("unit: annual churn 100%",
  { gross_profit_per_month: 5, lifetime_months: 1, ltv: 5, ltv_to_cac: 0.5, cac_payback_months: 2, payback_exceeds_lifetime: true, payback_exceeds_runway: null },
  "unit", "--price", "120", "--margin", "50", "--churn", "100", "--cac", "10", "--period", "year");
// 12000 * 99 * 12 = 14256000; 5% = 712800.
same("market: monthly price, reach",
  { customers: 12000, price_per_year: 1188, market_per_year: 14256000, reachable_per_year: 712800 },
  "market", "--customers", "12000", "--price", "99", "--period", "month", "--reach", "5");
same("market: yearly price, no reach",
  { customers: 300, price_per_year: 1200, market_per_year: 360000, reachable_per_year: null },
  "market", "--customers", "300", "--price", "1200", "--period", "year");
// Review dates: calendar days in UTC, across month, year and leap-day boundaries.
same("date: month rollover", { date: "2026-12-27" }, "date", "--from", "2026-11-27", "--add", "30d");
same("date: year rollover", { date: "2027-02-25" }, "date", "--from", "2026-11-27", "--add", "90d");
same("date: leap day", { date: "2028-03-02" }, "date", "--from", "2028-02-01", "--add", "30d");
same("date: weeks", { date: "2026-12-25" }, "date", "--from", "2026-11-27", "--add", "4w");

refuse("bad: non-number", "--cash must be a non-negative number", "runway", "--cash", "1e5", "--costs", "10");
refuse("bad: negative", "--costs must be a non-negative number", "runway", "--cash", "10", "--costs", "-5");
refuse("bad: zero costs", "--costs must be above 0", "runway", "--cash", "10", "--costs", "0");
refuse("bad: start month", "--start must be YYYY-MM", "runway", "--cash", "10", "--costs", "5", "--start", "2026-13");
refuse("bad: change month", "--change must be YYYY-MM:costs=N[,revenue=N]", "runway", "--cash", "10", "--costs", "5", "--start", "2027-01", "--change", "2027-4:costs=1");
refuse("bad: change key", "--change must be YYYY-MM:costs=N[,revenue=N]", "runway", "--cash", "10", "--costs", "5", "--start", "2027-01", "--change", "2027-04:staff=3");
refuse("bad: change key twice", "--change must be YYYY-MM:costs=N[,revenue=N]", "runway", "--cash", "10", "--costs", "5", "--start", "2027-01", "--change", "2027-04:costs=1,costs=2");
refuse("bad: change negative", "--change must be YYYY-MM:costs=N[,revenue=N]", "runway", "--cash", "10", "--costs", "5", "--start", "2027-01", "--change", "2027-04:revenue=-5");
refuse("bad: change not after start", "--change 2027-01 must be after --start", "runway", "--cash", "10", "--costs", "5", "--start", "2027-01", "--change", "2027-01:costs=6");
refuse("bad: change month twice", "--change 2027-04 given twice", "runway", "--cash", "10", "--costs", "5", "--start", "2027-01", "--change", "2027-04:costs=6", "--change", "2027-04:revenue=1");
refuse("bad: change zero costs", "--change costs must be above 0", "runway", "--cash", "10", "--costs", "5", "--start", "2027-01", "--change", "2027-04:costs=0");
refuse("bad: change for unit", "unknown flag --change for unit", "unit", "--price", "50", "--margin", "80", "--churn", "4", "--cac", "300", "--change", "2027-04:costs=1");
refuse("bad: missing flag", "--cac is required", "unit", "--price", "50", "--margin", "80", "--churn", "4");
refuse("bad: zero churn", "--churn must be above 0", "unit", "--price", "50", "--margin", "80", "--churn", "0", "--cac", "300");
refuse("bad: runway text", "--runway must be a non-negative number", "unit", "--price", "50", "--margin", "80", "--churn", "4", "--cac", "300", "--runway", "soon");
refuse("bad: margin over 100", "--margin must be at most 100", "unit", "--price", "50", "--margin", "120", "--churn", "4", "--cac", "300");
refuse("bad: reach text", "--reach must be a non-negative number", "market", "--customers", "1", "--price", "1", "--period", "year", "--reach", "abc");
refuse("bad: unknown flag", "unknown flag --valuation", "market", "--customers", "1", "--price", "1", "--valuation", "9");
refuse("bad: flag without value", "--price needs a value", "market", "--customers", "1", "--price");
refuse("bad: market without period", "--period is required", "market", "--customers", "1", "--price", "1");
refuse("bad: period", "--period must be month or year", "market", "--customers", "1", "--price", "1", "--period", "week");
refuse("bad: unit period", "--period must be month or year", "unit", "--price", "50", "--margin", "80", "--churn", "4", "--cac", "300", "--period", "week");
refuse("bad: reach over 100", "--reach must be at most 100", "market", "--customers", "1", "--price", "1", "--period", "year", "--reach", "101");
refuse("bad: zero cac", "--cac must be above 0", "unit", "--price", "50", "--margin", "80", "--churn", "4", "--cac", "0");
refuse("bad: zero price", "--price and --margin must be above 0", "unit", "--price", "0", "--margin", "80", "--churn", "4", "--cac", "300");
refuse("bad: flag twice", "--cac given twice", "unit", "--price", "100", "--margin", "80", "--churn", "1", "--cac", "2000", "--cac", "400");
refuse("bad: empty value", "--runway needs a value", "unit", "--price", "50", "--margin", "80", "--churn", "4", "--cac", "300", "--runway", "");
refuse("bad: bare --", "empty flag", "runway", "--cash", "10", "--costs", "5", "--", "3");
refuse("bad: date", "--from is not a real date", "date", "--from", "2026-02-30", "--add", "1d");
refuse("bad: date unit", "--add must be", "date", "--from", "2026-11-27", "--add", "3m");

test("unknown subcommand: usage, exit 64", () => {
  const r = run(BIN, ["safes"]);
  assert.equal(r.code, 64, `rc=${r.code}`);
  assert.match(r.out + r.err, /^usage:/m);
});
