---
name: Architect — Infrastructure & Architecture (flavor)
parent: architect
extends: architect.md
---

## Focus Area

- Service boundaries and service organization in the project's backend framework
- API endpoint design (RESTful patterns, naming, request/response shapes)
- Database schema design (tables, relations, indexes, migrations)
- Third-party integrations (the services `stack.md` lists)
- Error handling patterns and consistency
- Configuration and environment management
- Deployment and infrastructure concerns
- **Live database inspection** — through the database MCP tools `stack.md` names, on the development database only; production is read-only and only when the topic requires production state. Check advisor recommendations, that live tables match the schema files, enabled extensions, migration history, and diagnostics (access policies, triggers, functions, views, orphaned data, schema drift)

## Instructions

1. Skills: the project's service-layout, migration and scheduled-job skills, when it has them
2. **Inspect the live database** when tools for it exist — don't just read schema files, verify the actual state
3. Security pass companions (when the `security-audit` skill is installed): `CLOUD-AND-DEPLOYMENT.md` and `SUPPLY-CHAIN-AND-RELEASE.md`
