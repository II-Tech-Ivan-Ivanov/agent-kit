#!/usr/bin/env bash
# Proves ak-startup-numbers (ak-startup): runway, unit economics, bottom-up market size and review dates against
# hand-computed figures, and that bad input exits 2 with one reason line and nothing on stdout.
set -u
KIT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$KIT/plugins/ak-startup/bin/ak-startup-numbers"
pass=0
failn=0
ok() { pass=$((pass + 1)); echo "PASS $1"; }
no() { failn=$((failn + 1)); echo "FAIL $1"; }

# same <label> <expected compact JSON> <args...>: exit 0 and exactly that object
same() {
  local label="$1" want="$2" got
  shift 2
  got="$("$BIN" "$@" 2>&1 | jq -cS . 2>&1)"
  if [ "$got" = "$(jq -cS . <<<"$want")" ]; then ok "$label"; else no "$label: got $got"; fi
}
# refuse <label> <stderr text> <args...>: exit 2, empty stdout, the reason on stderr
refuse() {
  local label="$1" want="$2" out err rc
  shift 2
  err="$(mktemp)"
  out="$("$BIN" "$@" 2>"$err")"
  rc=$?
  if [ "$rc" = 2 ] && [ -z "$out" ] && grep -qF -- "$want" "$err"; then ok "$label"; else no "$label: rc=$rc out=$out err=$(cat "$err")"; fi
  rm -f "$err"
}

# 420000 / 30000 = 14 funded months from 2026-12; the 15th (2028-02) cannot be paid.
same "runway: flat burn" \
  '{"status":"out_of_cash","net_burn_first_month":30000,"runway_months":14,"zero_cash_month":"2028-02","breakeven_month":null,"horizon_months":120}' \
  runway --cash 420000 --costs 30000 --start 2026-12
# Revenue 5000 growing 20%/month reaches 20000 costs in month index 8 (21499.08) with 22495.42 cash left.
same "runway: growth reaches break-even first" \
  '{"status":"breakeven","net_burn_first_month":15000,"runway_months":null,"zero_cash_month":null,"breakeven_month":"2027-08","horizon_months":120}' \
  runway --cash 100000 --costs 20000 --revenue 5000 --growth 20 --start 2026-12
same "runway: year rollover" \
  '{"status":"out_of_cash","net_burn_first_month":1000,"runway_months":2,"zero_cash_month":"2027-01","breakeven_month":null,"horizon_months":120}' \
  runway --cash 2500 --costs 1000 --start 2026-11
same "runway: beyond the horizon" \
  '{"status":"beyond_horizon","net_burn_first_month":1,"runway_months":null,"zero_cash_month":null,"breakeven_month":null,"horizon_months":120}' \
  runway --cash 1000 --costs 1 --start 2026-12
# 30000.30 / 10000.10 is exactly 3 months; float noise below half a cent must not cut one.
same "runway: decimal burn, exact multiple" \
  '{"status":"out_of_cash","net_burn_first_month":10000.1,"runway_months":3,"zero_cash_month":"2027-03","breakeven_month":null,"horizon_months":120}' \
  runway --cash 30000.30 --costs 10000.10 --start 2026-12
same "runway: no cash" \
  '{"status":"out_of_cash","net_burn_first_month":20,"runway_months":0,"zero_cash_month":"2026-12","breakeven_month":null,"horizon_months":120}' \
  runway --cash 0 --costs 20 --start 2026-12
same "runway: already break-even" \
  '{"status":"breakeven","net_burn_first_month":-10,"runway_months":null,"zero_cash_month":null,"breakeven_month":"2026-12","horizon_months":120}' \
  runway --cash 0 --revenue 30 --costs 20 --start 2026-12
# 50 * 80% = 40/month; 1/4% = 25 months; LTV 1000; 1000/300 = 3.33; 300/40 = 7.5 months.
# No --runway: whether payback beats the runway is unknown (null), never false.
same "unit economics" \
  '{"gross_profit_per_month":40,"lifetime_months":25,"ltv":1000,"ltv_to_cac":3.33,"cac_payback_months":7.5,"payback_exceeds_lifetime":false,"payback_exceeds_runway":null}' \
  unit --price 50 --margin 80 --churn 4 --cac 300
same "unit: payback inside the runway" \
  '{"gross_profit_per_month":40,"lifetime_months":25,"ltv":1000,"ltv_to_cac":3.33,"cac_payback_months":7.5,"payback_exceeds_lifetime":false,"payback_exceeds_runway":false}' \
  unit --price 50 --margin 80 --churn 4 --cac 300 --runway 12
# Cash trap: 100 * 80% = 80/month; LTV 8000 is 4x the CAC, but 2000/80 = 25 months payback > 14 months runway.
same "unit: cash trap, payback beyond the runway" \
  '{"gross_profit_per_month":80,"lifetime_months":100,"ltv":8000,"ltv_to_cac":4,"cac_payback_months":25,"payback_exceeds_lifetime":false,"payback_exceeds_runway":true}' \
  unit --price 100 --margin 80 --churn 1 --cac 2000 --runway 14
# 1/10% = 10 months lifetime; 600/40 = 15 months payback: the customer leaves before paying back.
same "unit: payback beyond the lifetime" \
  '{"gross_profit_per_month":40,"lifetime_months":10,"ltv":400,"ltv_to_cac":0.67,"cac_payback_months":15,"payback_exceeds_lifetime":true,"payback_exceeds_runway":null}' \
  unit --price 50 --margin 80 --churn 10 --cac 600
# 12000 * 99 * 12 = 14256000; 5% = 712800.
same "market: monthly price, reach" \
  '{"customers":12000,"price_per_year":1188,"market_per_year":14256000,"reachable_per_year":712800}' \
  market --customers 12000 --price 99 --period month --reach 5
same "market: yearly price, no reach" \
  '{"customers":300,"price_per_year":1200,"market_per_year":360000,"reachable_per_year":null}' \
  market --customers 300 --price 1200 --period year
# Review dates: calendar days in UTC, across month, year and leap-day boundaries.
same "date: month rollover" '{"date":"2026-12-27"}' date --from 2026-11-27 --add 30d
same "date: year rollover" '{"date":"2027-02-25"}' date --from 2026-11-27 --add 90d
same "date: leap day" '{"date":"2028-03-02"}' date --from 2028-02-01 --add 30d
same "date: weeks" '{"date":"2026-12-25"}' date --from 2026-11-27 --add 4w

refuse "bad: non-number" "--cash must be a non-negative number" runway --cash 1e5 --costs 10
refuse "bad: negative" "--costs must be a non-negative number" runway --cash 10 --costs -5
refuse "bad: zero costs" "--costs must be above 0" runway --cash 10 --costs 0
refuse "bad: start month" "--start must be YYYY-MM" runway --cash 10 --costs 5 --start 2026-13
refuse "bad: missing flag" "--cac is required" unit --price 50 --margin 80 --churn 4
refuse "bad: zero churn" "--churn must be above 0" unit --price 50 --margin 80 --churn 0 --cac 300
refuse "bad: runway text" "--runway must be a non-negative number" unit --price 50 --margin 80 --churn 4 --cac 300 --runway soon
refuse "bad: margin over 100" "--margin must be at most 100" unit --price 50 --margin 120 --churn 4 --cac 300
refuse "bad: reach text" "--reach must be a non-negative number" market --customers 1 --price 1 --period year --reach abc
refuse "bad: unknown flag" "unknown flag --valuation" market --customers 1 --price 1 --valuation 9
refuse "bad: flag without value" "--price needs a value" market --customers 1 --price
refuse "bad: market without period" "--period is required" market --customers 1 --price 1
refuse "bad: period" "--period must be month or year" market --customers 1 --price 1 --period week
refuse "bad: reach over 100" "--reach must be at most 100" market --customers 1 --price 1 --period year --reach 101
refuse "bad: zero cac" "--cac must be above 0" unit --price 50 --margin 80 --churn 4 --cac 0
refuse "bad: zero price" "--price and --margin must be above 0" unit --price 0 --margin 80 --churn 4 --cac 300
refuse "bad: flag twice" "--cac given twice" unit --price 100 --margin 80 --churn 1 --cac 2000 --cac 400
refuse "bad: empty value" "--runway needs a value" unit --price 50 --margin 80 --churn 4 --cac 300 --runway ""
refuse "bad: bare --" "empty flag" runway --cash 10 --costs 5 -- 3
refuse "bad: date" "--from is not a real date" date --from 2026-02-30 --add 1d
refuse "bad: date unit" "--add must be" date --from 2026-11-27 --add 3m

out="$("$BIN" safes 2>&1)"
rc=$?
if [ "$rc" = 64 ] && grep -q '^usage:' <<<"$out"; then ok "unknown subcommand: usage, exit 64"; else no "unknown subcommand: rc=$rc"; fi

echo "startup-numbers: $pass passed, $failn failed"
[ "$failn" = 0 ]
