#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold`: a resolved two-seat review team (as ak-resolve-team writes it) and a file to review.
set -euo pipefail
git init -q -b feat/cart .
mkdir -p src .team
printf 'exports.cartTotal = (cart) => cart.items.reduce((a, i) => a + i.price * i.qty);\n' >src/cart.js
printf '# Reviewer\n\nReview the file you are given; reply with findings as path:line and one line each.\n' >.team/reviewer.md
seat() {
  printf '{"agent": "%s", "seat": "%s", "role": "reviewer", "roleFile": ".team/reviewer.md", "instructionsFile": null,' "$1" "$1"
  printf ' "readFirst": [], "phase": 0, "lead": false, "runtime": "claude", "model": "%s", "effort": null,' "$2"
  printf ' "spawn": "fresh", "tools": null, "scope": ["src/cart.js"], "authority": [], "requires": [],'
  printf ' "fallbackFrom": null, "shards": [], "outputs": [], "folded": []}'
}
{
  printf '{"workflow": "review", "teamFile": ".team/team.json", "project": ".", "iUseOrca": false, "developers": null,'
  printf ' "phases": [0], "assembly": null, "disabled": [], "agents": [%s, %s]}\n' "$(seat correctness haiku)" "$(seat security sonnet)"
} >.team/team.resolved.json
git add -A
git -c user.name=t -c user.email=t@t commit -q -m "cart"
