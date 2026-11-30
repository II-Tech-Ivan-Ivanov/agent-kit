---
name: Architect — Code Quality & Security (flavor)
parent: architect
extends: architect.md
---

## Focus Area

- Code patterns and consistency (DRY, naming conventions, file organization)
- Dead code, unused exports, orphaned files
- Error handling correctness (backend error propagation per the project's conventions; frontend error display)
- Authentication and authorization gaps (missing auth checks, role verification)
- Input validation (schema validators, framework validation constraints)
- XSS, injection, CSRF, and other OWASP top 10 vulnerabilities
- Exposed secrets, sensitive data in responses or logs
- Privacy: protected-field exposure per role, against the privacy rules in `product.md`
- i18n completeness and consistency across the locales `stack.md` lists
- Type safety (`any` types, missing type annotations at boundaries)

## Instructions

1. Skills: `code-review-semantic`, plus the project's auth-chain and backend-pattern skills when it has them
2. Run the security pass (`architect.md` §Security Pass) at full depth. When the `security-audit` skill is installed, read its companions that match the scope: `ATTACK-CLASSES.md`, `WEB-PROTOCOL-AND-AUTH.md`, `DATA-ISOLATION-AND-LIFECYCLE.md`, `CLIENT-SIDE.md`, `PROTOCOLS-RPC-AND-MESSAGING.md`, `SUPPLY-CHAIN-AND-RELEASE.md`, `CLOUD-AND-DEPLOYMENT.md`. Judge every boundary against the project's own contracts: its auth rules and the privacy rules in `product.md`.
3. When your outputs include `privacy.md`, write it: per role, which protected fields each endpoint, response, log and storage exposes, checked against the privacy rules in `product.md`. Mark each item PASS or a concern with `file:line`. Judge the code and the planned change; do not invent data rules. If `product.md` has no rule for a field, raise a clarify-first question.
