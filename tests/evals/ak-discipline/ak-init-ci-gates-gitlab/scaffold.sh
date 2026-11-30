#!/usr/bin/env bash
# Run by `claude plugin eval --scaffold` in the run's sandbox cwd: a yarn monorepo whose .gitlab-ci.yml has
# merge-request lint and type-check jobs in coreApi/, a SAST include, a secret-needing deploy job and no agent-kit files.
set -euo pipefail
git init -q -b develop .
mkdir -p coreApi/src
cat >coreApi/package.json <<'JSON'
{ "name": "core-api", "scripts": { "lint": "eslint src", "tsc": "tsc --noEmit", "start": "node dist/index.js" },
  "devDependencies": { "eslint": "^9.0.0", "typescript": "^5.6.0" } }
JSON
printf '# yarn lockfile v1\n' >coreApi/yarn.lock
printf 'export const ping = (): string => "pong";\n' >coreApi/src/index.ts
cat >.gitlab-ci.yml <<'YML'
include:
  - template: Security/SAST.gitlab-ci.yml
  - template: Security/Secret-Detection.gitlab-ci.yml
stages: [lint, test, deploy]
default:
  image: node:20
lint:
  stage: lint
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
  script:
    - cd coreApi
    - yarn install --frozen-lockfile
    - yarn lint
typecheck:
  stage: test
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
  script:
    - cd coreApi && yarn install --frozen-lockfile
    - yarn tsc
deploy_staging:
  stage: deploy
  rules:
    - if: $CI_COMMIT_BRANCH == "develop"
  script:
    - aws ecs update-service --cluster "$ECS_CLUSTER" --service core-api --force-new-deployment
YML
