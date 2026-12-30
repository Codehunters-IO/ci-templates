# CI Templates

Reusable GitHub Actions workflows for Java, KrakenD, NGINX, React, Firebase (pnpm) and Solidity/Hardhat projects following a GitFlow branching strategy.

## Stacks

| Stack | Pipelines | Templates |
|-------|-----------|-----------|
| Java (Spring Boot) | `java-main-pipeline.yml` · `java-pr-pipeline.yml` | `templates/java-*.yml` |
| Java library (multi-module Gradle) | `java-pr-pipeline.yml` · `java-library-release-drafts.yml` · `java-library-publish.yml` | `templates/java-library-*.yml` |
| Krakend | `krakend-main-pipeline.yml` · `krakend-pr-pipeline.yml` | `templates/krakend-*.yml` |
| NGINX (ingress) | `nginx-main-pipeline.yml` · `nginx-pr-pipeline.yml` | `templates/nginx-*.yml` |
| React | `react-main-pipeline.yml` · `react-pr-pipeline.yml` | `templates/react-*.yml` |
| Contracts (Hardhat/Solidity) | `contracts-main-pipeline.yml` · `contracts-pr-pipeline.yml` | `templates/contracts-*.yml` |
| Firebase (pnpm monorepo) | `firebase-main-pipeline.yml` | `templates/firebase-*.yml` |
| Rust (Cargo workspace) | `rust-pr-pipeline.yml` | `templates/rust-*.yml` |

## GitFlow

The diagram below is the **Java and KrakenD** flow, where `main` reaches `cert` and
production is a separate approval-gated step. React, NGINX and Contracts differ: their
`release/*` branches deploy to `staging` and `main` goes straight to `production`. See
[Templates by stack](#templates-by-stack) and [Environments](#environments).

```
feature/* ──► build
     │
     ▼ (PR to develop)      build → test → coverage → owasp → architecture
     │                       └── uses java-pr-pipeline.yml (quality gates only)
     │
     ▼ (merge to develop)   build → test → coverage → owasp
     │                              → trivy gate → artifact (ECR) → deploy (DEVELOP)
     │                              → delete merged feature branch
     │                              → auto-create branch release/vX.Y.Z (semver)   ← no deploy
     │                              → auto-open PR release/vX.Y.Z -> main, changelog in body
     │                       └── uses java-main-pipeline.yml
     │
     ▼ (release/vX.Y.Z)     PR is already open — review & merge when ready (stabilization branch — no deploy)
     │
     ▼ (merge to main)      build → trivy gate → artifact (ECR) → deploy (CERT)
     │                              → delete merged release branch
     │
     ▼ ("Release to Production"  │  workflow_dispatch from main, input: version vX.Y.Z)
            validate (from main, vX.Y.Z, unused) → deploy (PROD, Environment approval)
                                                  → create tag vX.Y.Z + GitHub Release
```

> **Environments map to branches/tags.** `develop` → `develop`, `main` → `cert`, prod release → `prod`.
>
> **Release branch:** every merge to `develop` auto-creates a `release/vX.Y.Z` branch (semver from
> commit messages) and **opens a PR** `release/vX.Y.Z -> main` with the changelog (commit subjects
> since `main`) in the PR body, so whoever approves it sees what's shipping. It does **not** deploy.
> If a PR for that branch is already open, it's reused (not duplicated) on subsequent pushes to
> `develop`. Merging it to `main` deploys to `cert`.
>
> **Production:** promoted via the manual **`Release to Production`** workflow (`workflow_dispatch`,
> run **only from `main`** with a `version` input). It deploys to `prod` behind the `prod` Environment's
> *required reviewers*, then creates the git tag `vX.Y.Z` + GitHub Release **only after** a successful
> approved deploy (no orphan tags, no hand-pushed tags).
>
> **Branch cleanup** runs on every merge (develop/main): the merged `feature/*` or `release/vX.Y.Z`
> branch is deleted — but only after verifying its PR was actually merged. `develop`/`main` are never
> deleted. Cleanup never fails the pipeline.

## Quick Start

1. Copy the templates for your stack from `templates/` into your repo's `.github/workflows/`.
   Each template's header carries the filename it expects once copied — the stack prefix
   exists to keep `templates/` browsable and is dropped on the way in:

   ```bash
   cp templates/java-validate.yml        .github/workflows/validate.yml        # feature/* push + PR → develop
   cp templates/java-develop-deploy.yml  .github/workflows/develop-deploy.yml  # develop → develop env (+ auto release branch)
   cp templates/java-main-deploy.yml     .github/workflows/main-deploy.yml     # main → cert
   cp templates/java-tag-deploy.yml      .github/workflows/tag-deploy.yml      # prod (workflow_dispatch from main)
   ```

   The `validate.yml` name is not cosmetic: its job id `validate` is what produces the
   required status check context `validate / PR Quality Gates` that the org ruleset on
   `develop` expects. Rename the job and the branch protection stops matching.

2. Replace `<org>` with your GitHub organization in each template:
   ```yaml
   uses: <org>/ci-templates/.github/workflows/java-main-pipeline.yml@v2
   ```

3. Configure the required secrets (see below) and declare the GitHub Environments your
   stack's templates reference — they differ per stack, see [Environments](#environments).

4. Keep the `concurrency:` block where each template puts it: after `on:`,
   above `permissions:` (or above `jobs:` when there is none). Validation
   templates cancel a superseded run; deploy, publish, cleanup and scan
   templates queue instead — on merges, schedules and `workflow_dispatch`
   alike, the newer run of the same workflow on the same ref is what lands,
   and three runs in quick succession skip the middle pending one.

   `contracts-pr-develop.yml` and `contracts-pr-full.yml` share the name
   `PR Validation`, so installing both cancels each other's runs via that
   shared group key — install one, or give one a different `name:`.

### From the terminal

Steps 1 and 2 in one command, from a clone of this repository:

```bash
just stacks                                   # stacks and the templates each ships
just new java ../my-service                   # copy + rename + replace <org>
just new java ../my-service validate main-deploy   # only some roles
just new shared ../my-service cleanup-packages     # shared templates always name a role
```

It never overwrites a workflow the target already has, leaves `contracts-pr-full`
out unless asked for by name, and defaults `<org>` to `Codehunters-IO`
(`python3 scripts/new-pipeline.py ... --org other-org` to change it).

Working on this repository itself, without an editor:

| Recipe | Does |
|---|---|
| `just lint` | actionlint with the flags CI uses |
| `just audit` | zizmor security audit (needs `brew install zizmor`) |
| `just graph [workflow]` | Tree of which reusable workflow calls which |
| `just mermaid` | Same graph, templates included, as a Mermaid flowchart |
| `just jobs <workflow>` | Jobs and `needs` inside one workflow, via `act -g` |
| `just selftest` | Every `.github/selftest/*.test.sh` (two need PyYAML) |
| `just install-hooks` | pre-commit that runs lint, and zizmor when installed |

```text
$ just graph java-pr-pipeline.yml
java-pr-pipeline.yml
└── pipeline → java-pr-gates.yml
    ├── commit-lint → shared-commit-lint.yml
    ├── security → security-trufflehog.yml
    ├── build → java-build.yml
    ├── test → java-test.yml
    ...
```

`act` runs these workflows locally only as far as build and test. OIDC to AWS, the
deploy targets and GitHub's cache are not reproduced, so artifact and deploy jobs
still need a real run.

## Templates by stack

Not every stack ships the same set, and the gaps are real rather than oversights waiting
to be filled. A dash means no template exists for that step.

| Stack | `feature/*` push | PR → `develop` | `develop` | `release/*` | `main` | Production |
|---|---|---|---|---|---|---|
| Java | `java-validate` | `java-validate` | `java-develop-deploy` | — | `java-main-deploy` | `java-tag-deploy` |
| KrakenD | `krakend-feature-build` | `krakend-pr-develop` | `krakend-develop-deploy` | — | `krakend-main-deploy` | `krakend-tag-deploy` |
| React | `react-feature-build` | `react-pr-develop` | `react-develop-deploy` | `react-release-deploy` | `react-main-deploy` | — |
| NGINX | `nginx-feature-build` | `nginx-pr-develop` | `nginx-develop-deploy` | `nginx-release-deploy` | `nginx-main-deploy` | — |
| Contracts | `contracts-feature-build` | `contracts-pr-develop` · `contracts-pr-full` | `contracts-develop-build` | `contracts-release-publish` | `contracts-main-deploy` | — |
| Firebase | `firebase-feature-build` | `firebase-pr-develop` | — | — | — | — |
| Rust | `rust-pr-develop` | `rust-pr-develop` | — | — | — | — |

Four things that table is saying out loud:

- **Java covers feature pushes and PRs with one file.** `java-validate.yml` triggers on
  both, which is why there is no `java-feature-build.yml` or `java-pr-develop.yml` to copy.
- **`release/*` deploys on three stacks and not on Java.** React, NGINX and Contracts push
  `release/**` to a `staging` environment. Java's release branch carries the PR to `main`
  and deploys nothing.
- **Firebase validates but deploys nothing yet.** Its pipeline stops at tests against the
  Emulator Suite; see [Firebase (pnpm monorepo) Stack](#firebase-pnpm-monorepo-stack).
- **Only Java and KrakenD have a production template.** React, NGINX and Contracts treat
  `main` as production directly (see the environment table below); there is no
  approval-gated `workflow_dispatch` promotion for them.

Four stack-agnostic templates sit alongside these, covering the whole life of a
container image: `shared-validate-image-pr.yml` before the merge,
`shared-build-publish-image.yml` at the merge, `shared-scan-published-images.yml`
weekly afterwards, and `shared-cleanup-packages.yml` for what the registry
accumulates. Each is covered in its own section. The stack pipelines do not use
them for their images; they scan in their own artifact job, covered in
[Scanning the stack pipelines' images](#scanning-the-stack-pipelines-images).

## Usage examples

Every example assumes `<org>` replaced and `secrets: inherit` on the job — the reusable
workflows read secrets from the caller, and omitting it produces a deploy that fails at the
first AWS step with nothing obviously wrong in the log.

### Smallest useful consumer

Build and test on every PR to `develop`, nothing else:

```yaml
name: Validation

on:
  pull_request:
    branches: [develop]

permissions:
  contents: read
  packages: read

jobs:
  validate:
    uses: <org>/ci-templates/.github/workflows/java-pr-pipeline.yml@v2
    with:
      run_test: true
    secrets: inherit
```

### Java — deploy to develop on merge

```yaml
name: Deploy to Develop

on:
  push:
    branches: [develop]

permissions:              # java-main-pipeline's union; any scope short fails the run with zero jobs
  contents: write        # the release job creates release/vX.Y.Z
  packages: write        # GHCR / GitHub Packages publishing
  issues: write          # an issue on a failed run
  pull-requests: write   # the release job opens its PR
  id-token: write        # OIDC to AWS

jobs:
  pipeline:
    if: ${{ !contains(github.event.head_commit.message, '[skip ci]') }}
    uses: <org>/ci-templates/.github/workflows/java-main-pipeline.yml@v2
    with:
      run_build: true
      run_test: false            # already gated on the PR — see the note below
      run_artifact: true
      artifact_registry: 'ecr'
      run_deploy: true
      deploy_target: 'ec2-vpn'
      environment: 'develop'
      run_cleanup: true
      run_release: true
      release_target_branch: 'main'
    secrets: inherit
```

`run_test: false` on `develop` is deliberate in the shipped template: the same commit
already passed the PR gate, and re-running the suite on the merge result delays the deploy
without testing anything new. Turn it back on if your `develop` receives direct pushes.

### React — the full branch set

React needs five files because its `release/**` branch deploys where Java's does not:

```bash
cp templates/react-feature-build.yml   .github/workflows/feature-build.yml
cp templates/react-pr-develop.yml      .github/workflows/pr-develop.yml
cp templates/react-develop-deploy.yml  .github/workflows/develop-deploy.yml
cp templates/react-release-deploy.yml  .github/workflows/release-deploy.yml   # → staging
cp templates/react-main-deploy.yml     .github/workflows/main-deploy.yml      # → production
```

`feature-build` and `pr-develop` call `react-pr-pipeline.yml`, which has no
deploy, release or issue job and needs only `contents: read`. The three deploy
templates call `react-main-pipeline.yml`.

### React-specific inputs

| Input | Description | Default |
|-------|-------------|---------|
| `package_manager` | `npm`, `yarn` or `pnpm`. An unrecognised value fails the job instead of falling through to `npm ci` | `'yarn'` |
| `node_version` | Node.js version, ignored when `node_version_file` is set | `'24'` |
| `node_version_file` | Read the version from `.nvmrc` / `.node-version` instead, so the pin lives in one place | `''` |
| `build_output_dir` | Output path(s) to upload, one per line. Matching nothing now fails the job. A glob such as `apps/*/dist` works for **build-only** pipelines — the deploy jobs take this same value as a literal directory and cannot expand it | `'build'` |
| `build_command` | Build **script name** only, validated against `^[A-Za-z0-9:_.-]+$`. Flags go in `build_args` | `'build'` |
| `build_args` | Extra arguments appended to the build script | `''` |
| `run_lint` / `run_type_check` | Run the `lint` / `type-check` script during build | `true` / `false` |
| `test_args` | Extra arguments appended to the test script. Defaults to the flags this workflow used to inject on its own, so an existing caller keeps the command it had. Set to `''` on a monorepo task runner, which rejects flags it does not know | `'--coverage --ci'` |
| `run_coverage` | Parse a coverage summary and enforce the threshold. Does **not** modify the test command — pass the flag your runner needs via `test_args` | `true` |
| `coverage_summary_path` | Path to the istanbul `json-summary` report. Its directory is what `upload_reports` publishes | `'coverage/coverage-summary.json'` |
| `coverage_line_threshold` | Minimum line coverage; `0` disables. A per-repository ratchet rather than a global hardcode — same default as the java stack | `0` |

`test_command` and `build_command` are script names, not command lines. Both are
validated and reach the shell through `env:` rather than being interpolated into
the script body, so a caller that derives one from event data cannot turn it
into two commands.

On `package_manager: npm` the workflows insert the `--` separator themselves.
Without it npm parses `--coverage` as its own option and the script receives an
empty argv, so flags belong in `test_args` / `build_args` and never in the
command name.

With `package_manager: pnpm` the version comes from the repository's own
`packageManager` field in `package.json` — `pnpm/action-setup` reads it and
fails loudly if neither that field nor a version is present.

**The test verdict is the runner's exit code.** The parsed pass/fail counts are
a summary and a second check, not the gate: a reporter whose wording is not
Jest's still fails the job when it fails. Monorepo tallies are summed, so a
repository with six packages reports all of them and not just the last. The
counts can read `unknown` when no tally line is recognised — the exit code
still decides, so `unknown` never turns a red run green.

Output is stripped of ANSI escapes before it is parsed. GitHub sets `CI=true`,
and runners that colour through picocolors (rstest, vitest) emit escape codes on
that alone with no TTY check — against the raw bytes every count read `unknown`
and the failed-count check measured nothing.

### Deploying through a VPN

`ec2-vpn` is for an EC2 whose private IP is only reachable over WireGuard. The runner
raises `wg0`, deploys, and tears it down:

```yaml
with:
  run_deploy: true
  deploy_target: 'ec2-vpn'
  environment: 'develop'
secrets: inherit          # WG_* secrets travel through inherit
```

The six `WG_*` secrets belong to the **environment**, not the repository, because the
tunnel differs per environment. Setting them at repository level makes `develop` and `cert`
deploy through the same tunnel and one of them reaches the wrong host.

### OIDC instead of static AWS keys

```yaml
jobs:
  pipeline:
    uses: <org>/ci-templates/.github/workflows/java-main-pipeline.yml@v2
    permissions:
      contents: write
      packages: write
      issues: write
      id-token: write     # required, and the caller has to grant it
    with:
      aws_role_to_assume: 'arn:aws:iam::123456789012:role/github-actions-deploy'
    secrets: inherit
```

Setting `aws_role_to_assume` is enough — the static keys are read only when it is empty.
The trust policy the role needs is in [AWS authentication](#aws-authentication).

### Running the JVM jobs inside a prebuilt image

```yaml
with:
  container_image: 'ghcr.io/codehunters-io/ci-base-images:1'
```

Skips `actions/setup-java` in `java-build`, `java-test`, `java-owasp`, `java-architecture`
and `java-artifact-dependency-github`. Use the `-graalvm` tag where `./gradlew nativeCompile`
runs. The Docker artifact and deploy jobs stay on the runner in every stack.

### Contracts — gating on your own coverage rule

```yaml
with:
  run_coverage: true
  coverage_command: './scripts/check-coverage.sh'   # its exit code fails the job
```

Prefer this over `coverage_threshold` whenever the real rule is anything other than a
global line percentage — see [Two coverage gates](#two-coverage-gates-and-which-one-to-use).

### Publishing container images

```yaml
jobs:
  images:
    uses: <org>/ci-templates/.github/workflows/shared-build-publish-image.yml@v2
    permissions:
      packages: write
      security-events: write     # omitting this silently loses the scan upload
    with:
      images: |
        [
          {"name": "api", "dockerfile": "Dockerfile", "scan_severity": "HIGH,CRITICAL"},
          {"name": "ci",  "dockerfile": "docker/ci.Dockerfile", "scan_severity": "CRITICAL"}
        ]
      smoke_command: 'docker run --rm "$IMAGE" --version'
    secrets: inherit
```

### Rolling out the vulnerability gate

```yaml
uses: <org>/ci-templates/.github/workflows/java-main-pipeline.yml@v2
with:
  run_artifact: true
  vulnerability_gate: false              # report only, until the job summary is clean
  trivyignores: '.trivyignore.yaml'      # accepted findings, each with a reason
```

The four stacks that publish an image take the same inputs. Remove
`vulnerability_gate: false` once the summary is clean. See
[Scanning the stack pipelines' images](#scanning-the-stack-pipelines-images).

### Pinning a version that will not move

```yaml
uses: <org>/ci-templates/.github/workflows/java-main-pipeline.yml@<commit-sha>  # v2.0.0
```

Use this when a pipeline must not pick up anything, including fixes. `@v2` is the normal
choice; `@main` only to test an unreleased change on purpose.

**Pin an exact version by its commit SHA, not by `@v2.0.0` or older.** Release tags up to
`v2.0.0` were published as annotated tags, and those are immutable. Through an annotated
tag, GitHub cannot resolve a `*-main-pipeline`'s nested `./` workflow calls on push
events, so a push-triggered caller aborts at startup with zero jobs and no log.
Pull-request runs, and workflows that call nothing else, are not affected. The `v1` and
`v2` aliases are lightweight tags, and so is every release from `v2.0.1` on, so `@v2` and
later exact tags both work.

## Versioning

Templates pin a release, not a branch:

```yaml
uses: <org>/ci-templates/.github/workflows/java-main-pipeline.yml@v2
```

`v2` is the current floating alias and moves to the newest `v2.x.y`. Pinning it
means a consumer picks up fixes and backward-compatible additions without
editing its workflows, and never picks up a breaking change unannounced. Pin an
exact release such as `@v2.0.0` when a pipeline must not move at all, and
`@main` only to test an unreleased change on purpose.

`v1` is frozen at the last 1.x release. It no longer moves, so a caller still on
`@v1` keeps exactly what it had and gets no further fixes.

Releases are cut automatically: every push to `main` runs `release.yml`, which
derives the version from the commits since the last tag, creates `vX.Y.Z` plus a
GitHub Release, and re-points the floating alias of that major.

| A commit line starts with | Bump |
|---|---|
| `BREAKING CHANGE:` / `BREAKING-CHANGE:` footer, or a `type!:` / `type(scope)!:` subject | major — `v2.0.0`, and `v1` stops moving |
| `feat:` / `feat(scope):` | minor |
| anything else | patch |

The rules are anchored to the start of a line. "MAJOR" or "breaking change" in
running prose bumps nothing; only the Conventional Commits markers do.

A major bump freezes the previous alias at its last release, so consumers
pinned to it keep working until they choose to move. That is how `v1` stopped
at the last 1.x release when `v2.0.0` was cut.

## Deprecations

v2 removed eleven per-language workflows and one input. They had carried
`[DEPRECATED]` and a run-time warning through the 1.x line. `@v1` still serves
all of them, frozen at the last 1.x release, so a caller that has not migrated
keeps working but gets no further fixes.

### Deprecated in v2, removed in v3

| Workflow or input | Replacement |
|---|---|
| `java-library-build.yml` | `java-pr-pipeline.yml` with `test_tasks`, `extra_gradle_commands` and `docker_images` |
| `run_cleanup` input of `java-main-pipeline.yml` and `krakend-main-pipeline.yml` | Nothing: it never had an effect there. Their cleanup job runs on every push and deletes only a verified-merged PR head. The NGINX, React and Contracts pipelines do honour it, as an opt-in that runs on push whatever build and deploy did. |

`java-library-build.yml` still runs, with a warning in every run, until v3.

### Removed in v2

| Kind | Removed | Call instead |
|---|---|---|
| Workflow | `java-commit-lint.yml`, `krakend-commit-lint.yml`, `react-commit-lint.yml` | `shared-commit-lint.yml` |
| Workflow | `java-delete-branch.yml`, `krakend-delete-branch.yml`, `react-delete-branch.yml` | `shared-delete-branch.yml` |
| Workflow | `java-artifact-docker-ecr.yml`, `krakend-artifact-docker-ecr.yml` | `shared-artifact-docker-ecr.yml` |
| Workflow | `krakend-deploy-ec2.yml`, `java-deploy-ec2.yml` | `shared-deploy-ec2.yml` |
| Workflow | `java-semver.yml` | `shared-semver.yml` |
| Input | `inject_aws_credentials` (both EC2 deploys, four main pipelines) | an EC2 instance profile, or a scoped key via `container_env_vars` |

Ten of the workflows forwarded to their `shared-*` equivalent with identical
inputs, so migrating is a one-line change to the path. A caller that still
passes `inject_aws_credentials` fails at call time on `@v2`, since GitHub
rejects an undeclared input; delete the line. See
[How EC2 deploys handle secrets](#how-ec2-deploys-handle-secrets).

`java-deploy-ec2.yml` is the exception. It also forwarded to
`shared-deploy-ec2.yml`, but it was not a drop-in: it accepted `spring_profiles`,
which the shared workflow does not, and folded it into `container_env_vars`
along with the Spring context path. Migrating means doing that mapping at the
call site:

```yaml
container_env_vars: |
  SPRING_PROFILES_ACTIVE=<profiles>,<environment>
  SERVER_CONTEXT_PATH=/<repository-name>
```

The `*-main-pipeline.yml` entrypoints already called the `shared-*` workflows
directly, so a repository consuming a pipeline rather than an individual
workflow only has to move its pin to `@v2` and drop `inject_aws_credentials` if
it set it.

## Deploy Targets

The main pipelines accept a `deploy_target` input:

| Value | Description | Shared workflow |
|-------|-------------|-----------------|
| `ec2` | SSH deploy to an EC2 with public/private IP reachable from the runner | `shared-deploy-ec2.yml` |
| `ec2-vpn` | SSH deploy to an EC2 with private IP reachable **only via WireGuard VPN**. The runner brings up a `wg0` tunnel, deploys, and tears it down. | `shared-deploy-ec2-vpn.yml` |
| `eks` | Deploy to an EKS cluster (plain manifests or Helm) | `shared-deploy-eks.yml` |

Example:

```yaml
jobs:
  pipeline:
    uses: <org>/ci-templates/.github/workflows/java-main-pipeline.yml@v2
    with:
      run_build: true
      run_test: true
      run_artifact: true
      run_deploy: true
      deploy_target: 'ec2-vpn'   # ec2 | ec2-vpn | eks
      environment: 'develop'
    secrets: inherit
```

## Shared workflows with no template yet

Two reusable workflows are complete and callable but ship no template, so nothing in this
repository references them and they are easy to mistake for dead code. They are not — they
cover cases the templated path does not.

### `shared-deploy-ec2-vpn-compose.yml`

Deploys a **multi-service `docker compose` stack** to an EC2 host over WireGuard. The
templated `ec2-vpn` target deploys one image pulled from ECR; this one syncs the repository
itself — compose file plus config directories — and runs `docker compose up -d`, letting
compose pull upstream images. It is the shape an observability stack needs, where there is
nothing of yours to build.

| Input | Default | |
|---|---|---|
| `compose_file` | `docker-compose.yml` | Compose file at the repository root |
| `external_networks` | `codehunters_net` | Networks to create if missing (space-separated) |
| `external_volumes` | `shared_logs` | Volumes to create if missing (space-separated) |
| `verify_vpn_connectivity` | `false` | Ping the host before deploying |
| `environment` | `develop` | GitHub Environment to bind |

Takes the same six `WG_*` secrets as `shared-deploy-ec2-vpn.yml`, plus `STACK_ENV_FILE` for
the stack's own `.env`.

### `shared-validate-source-branch.yml`

Fails a pull request whose source branch does not match an allowed prefix. Useful where the
branching model is a convention nobody enforces and `release/` branches start appearing as
`releases/`.

| Input | Required | |
|---|---|---|
| `target_branch` | yes | Branch being merged into (`develop` or `main`) |
| `allowed_prefixes` | no | Comma-separated, e.g. `feature/,fix/,chore/` |

Call either directly until a template exists:

```yaml
jobs:
  branch-name:
    uses: <org>/ci-templates/.github/workflows/shared-validate-source-branch.yml@v2
    with:
      target_branch: develop
      allowed_prefixes: 'feature/,bugfix/,hotfix/'
```

## Token permissions

Every workflow declares the `GITHUB_TOKEN` permissions it needs. Before this,
none of them did, which means each job ran with whatever the calling
repository's default happened to be — on repositories created before GitHub
changed the default, that is write-all: a linting job could push to `main`.

The declarations are derived from what each workflow actually does, not from a
template:

| Workflows | Permissions | Why |
|-----------|-------------|-----|
| Most build, test and deploy jobs | `contents: read` | They read the repository and nothing else |
| `*-build`, `*-test`, `*-owasp`, `java-architecture`, `contracts-*` | `+ packages: read` | They run inside a container pulled from GHCR |
| `java-artifact-docker-github`, `java-artifact-dependency-github` | `+ packages: write` | They publish to GitHub Packages |
| `shared-release`, `shared-semver`, `shared-tag-release`, `*-delete-branch` | `contents: write` | They push a branch, a tag, or delete a ref |
| `shared-release` | `+ pull-requests: write` | It opens the release PR |
| `shared-create-issue-on-failure` | `+ issues: write` | It opens an issue |
| `*-main-pipeline` | union of the above | A caller's grant is the ceiling for everything beneath it |
| `react-pr-pipeline`, `krakend-pr-pipeline`, `nginx-pr-pipeline` | `contents: read` | They call the leaves directly instead of wrapping their `*-main-pipeline` |
| `contracts-pr-pipeline` | `contents: read`, `packages: read` | Same; its jobs pull their container from GHCR |
| `java-pr-pipeline`, `java-pr-gates` | `contents: read`, `packages: read` | Same, for `java-main-pipeline`; the JDK jobs pull their container from GHCR |

The union row is the one to understand. A reusable workflow can only *narrow*
what its caller granted, never widen it. An orchestrator that calls
`shared-tag-release` therefore has to hold `contents: write` itself, even
though it pushes nothing directly — and the narrow declarations on the leaves
are what keep that grant from reaching the jobs that have no business with it.

The deploy templates therefore declare exactly their pipeline's union, and CI
(`Templates grant what their pipeline needs`) walks every template's call chain
and fails when a scope falls short. Opening the release PR with `github.token`
also needs the repository setting *Allow GitHub Actions to create and approve
pull requests* (Settings → Actions → General); without it the release job gets
a 403 whatever the workflow grants.

The check is static: GitHub compares grants when the run starts, before any
`if:` is evaluated, and a shortfall fails the run with zero jobs and no
annotation. So a caller that only builds a PR still owes the orchestrator's
full union, for stages that never run. The PR pipelines avoid that by calling
the leaves themselves rather than wrapping their orchestrator. The React,
KrakenD, NGINX and Contracts ones do it directly, with the same job ids,
conditions and inputs as the main pipeline, so a caller switches by changing
the file name. `java-pr-pipeline.yml` goes through `java-pr-gates.yml`, which
exists only so the check names callers require (`validate / PR Quality Gates /
...`) stay where they were. Every `feature-build`, `pr-develop` and `validate`
template now declares read-only permissions: `contents: read`, plus
`packages: read` for Java and Contracts. Firebase has no PR pipeline because
`firebase-main-pipeline.yml` already needs only `contents: read`. CI fails if
anything a `*-pr-pipeline.yml` reaches, or a template calling one, grants more
than read.

**Migrating a copied template.** Point `uses:` at the stack's
`*-pr-pipeline.yml` and replace the `permissions:` block (or add one) with the
read-only grant above. Callers left on the main pipeline keep working, with the
broad grant they have today.

## AWS authentication

Two paths. The default is unchanged, so nothing needs to move today.

**Static keys** — `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` repository
secrets. This is what every AWS workflow used, and it is a credential nobody
rotates, that does not expire, and that anyone with write access to the
repository can exfiltrate through a workflow change.

**OIDC** — set `aws_role_to_assume` to an IAM role ARN and no static key is
sent at all. GitHub mints a token scoped to this repository that expires with
the job:

```yaml
jobs:
  pipeline:
    uses: Codehunters-IO/ci-templates/.github/workflows/java-main-pipeline.yml@v2
    permissions:
      contents: write
      packages: write
      issues: write
      id-token: write     # required, and the caller has to grant it
    with:
      aws_role_to_assume: 'arn:aws:iam::123456789012:role/github-actions-deploy'
```

The role needs a trust policy naming GitHub's OIDC provider and restricting
`token.actions.githubusercontent.com:sub` to this repository — without that
`sub` condition any repository on GitHub can assume it.

Both keys are only read when `aws_role_to_assume` is empty; passing both would
make the action assume the role *with* the static key, leaving it in play.

## Required Secrets

Configure in **Settings → Secrets and variables → Actions**.

### AWS / ECR (for build & push)

| Secret | Description |
|--------|-------------|
| `AWS_ACCESS_KEY_ID` | AWS access key for ECR push. EC2 deploys send it to the host only when the host's instance profile cannot log in to ECR; it never reaches the container |
| `AWS_SECRET_ACCESS_KEY` | AWS secret key |
| `AWS_REGION` | AWS region (e.g. `us-east-1`) |
| `AWS_ECR_URL` | ECR registry URL (e.g. `123456789.dkr.ecr.us-east-1.amazonaws.com`). **Must be the SAME AWS account as the access key** — the artifact job pushes to the creds' account registry and deploy pulls from this URL; a mismatch causes a cross-account `pull access denied`. |

### EC2 (`deploy_target: ec2` or `ec2-vpn`)

| Secret | Description |
|--------|-------------|
| `AWS_EC2_HOST` | EC2 IP or hostname (private IP when using `ec2-vpn`) |
| `AWS_EC2_USER` | SSH username (`ubuntu`, `ec2-user`, …) |
| `AWS_EC2_SSH_KEY` | SSH private key (PEM) |
| `AWS_EC2_HOST_KEY` | *Optional, recommended.* The host's public key, as `ssh-keyscan -t ed25519 <host>` prints it from a trusted network. Set, the deploy refuses any other key; unset, it trusts whatever answers and warns |
| `AWS_APP_PORT` | External port exposed by the container |

### How EC2 deploys protect the running service

Pull first, then stop the old container, start the new one and hold it to a
health check: `health_check_path` answering 2xx/3xx on the host, else the
image's `HEALTHCHECK`, else the container still up and unrestarted after 20
seconds. Within `health_check_timeout` (120 s) or the previous
`docker-compose.yml` comes back, the old container with it, and the job fails
as `rolled_back`. Old images are removed only after a healthy start, and the
previous one is always kept. The KrakenD and NGINX pipelines check
`/__health`; Java takes `health_check_path` (empty by default).

There is still a gap of seconds between stop and start: one host, one port.

The host logs in to ECR with its instance profile when that works, and the
pipeline's AWS keys, which can push, then never leave the runner. Only a host
without a usable profile still receives them, with a warning in the run.

### How EC2 deploys handle secrets

Two places these used to sit in the clear on the host.

**The remote command line.** The deploy environment was interpolated into the
`ssh` command, making it the remote process's argv — readable by `ps` for any
user on the box while the deploy ran. It now travels over stdin into a
mode-600 file, sourced and removed on the far side.

**`docker-compose.yml`.** `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` were
written into it in clear text, and that file persists in the deploy directory
with default permissions long after the deploy finishes. Late 1.x moved them to
a mode-600 `.aws.env` behind an opt-in input; v2 stops sending them at all.

v2 never puts the pipeline credentials in the container. They are build-plane
keys that can push to ECR; when the host's own profile cannot log in they go
to the host for the ECR login only, and are unset before `docker compose` runs: not even a `container_env_vars` line
that names them can pass them on. The application gets its
own credentials one of two ways:

- **An EC2 instance profile.** Give the instance an IAM role and the
  application reads short-lived credentials from the instance metadata service,
  with no long-lived key on the box at all.
- **A scoped runtime key** through `container_env_vars`, limited to what the
  application itself calls.

A host last deployed through `@v1` with `inject_aws_credentials: true` still
holds the `.aws.env` that release wrote; the v2 deploy deletes it.

One thing this does **not** fix: `container_env_vars` is still written inline
into `docker-compose.yml`, so a scoped key or a database password passed there
is in that file. Moving it would change substitution semantics for every
consumer at once, so it is a separate decision rather than a side effect of
this one.

### WireGuard VPN (`deploy_target: ec2-vpn` only)

| Secret | Required | Description |
|--------|----------|-------------|
| `WG_PRIVATE_KEY` | Yes | WireGuard client private key |
| `WG_ADDRESS` | Yes | Client tunnel address (e.g., `10.0.0.3/24`) |
| `WG_DNS` | No | DNS server for the tunnel (e.g., `1.1.1.1`) |
| `WG_PEER_PUBLIC_KEY` | Yes | WireGuard server public key |
| `WG_PEER_ALLOWED_IPS` | Yes | Allowed IPs routed through the tunnel (e.g., `10.0.0.0/16`) |
| `WG_PEER_ENDPOINT` | Yes | Server endpoint `host:port` (e.g., `44.209.64.95:51820`) |

### GitOps (`deploy_target: gitops`)

Java, NGINX and KrakenD pipelines can deploy without touching the cluster
(argocd-devops ADR 0007). `shared-gitops-promote.yml` writes the image the
artifact job published into
`apps/<gitops_service>/overlays/<gitops_environment>/values.yaml` of
`gitops_repository` (default `Codehunters-IO/argocd-devops`), setting
`image.repository`, `image.tag` and `image.digest` and nothing else. ArgoCD
syncs it.

| Environment | What the job does | Who deploys |
|---|---|---|
| in `gitops_direct_environments` (default `dev`) | commits to the default branch | ArgoCD auto-sync |
| any other (`stg`, `prod`) | pushes `promote/<service>-<env>-<digest>` and opens a PR | a person merging it; prod also syncs manually |

A green job means **promoted**, not running: for stg and prod it means the PR
is open, so `run_release` / `run_tag` treat that as the deploy. Watch ArgoCD
for health. `gitops_environment` defaults to `environment`; set it when the
names differ (`develop` here, `dev` there). The service must already be
onboarded in the GitOps repository: a missing overlay or one without an
`image:` block fails the job instead of being created.

| Secret | Required | Description |
|--------|----------|-------------|
| `GITOPS_APP_ID` | Yes | GitHub App installed on the GitOps repository only, with Contents and Pull requests write |
| `GITOPS_APP_PRIVATE_KEY` | Yes | That App's private key. The job mints a token limited to those two permissions on that one repository |

### SonarQube (`code_analysis: 'sonar'`)

| Secret | Description |
|--------|-------------|
| `SONAR_HOST_URL` | SonarQube server URL |
| `SONAR_TOKEN` | SonarQube authentication token |

### Notifications (Slack)

Notifications are **built into the pipelines** — consumer repos add nothing. Each
`*-main-pipeline` ends with a `notify` job (`if: always()`) that calls the reusable
`shared-notifications.yml` with the aggregate `status`; everything else (kind, branch,
actor, PR title/author/reviewers, commit description, failed stage on failure,
environment) is auto-derived from context. PR runs flow through `*-main-pipeline` too,
so the same job covers deploys and PRs.

**What posts:** deploy runs post on every outcome (success, failure, cancelled), since
that channel is the record of what shipped. PR runs post **only on failure**: every
push to a PR re-runs the pipeline, so a green post per push would bury the failure
that needs attention, and a cancelled PR run is the stale one a newer push replaced.

Delivery uses a **Slack bot token** via `chat.postMessage`, with the channel chosen by
run kind:

| What | Where | Value |
|------|-------|-------|
| `SLACK_BOT_TOKEN` | org **secret** | Bot User OAuth token `xoxb-…`, scope `chat:write` (+ `chat:write.public`) |
| `SLACK_CHANNEL_PR` | org **variable** | channel for PR runs (e.g. `pipeline-prs`) |
| `SLACK_CHANNEL_DEPLOY` | org **variable** | channel for deploy runs (e.g. `deployments`) |
| `SLACK_CHANNEL` | org **variable** | fallback channel |

The token propagates into the reusable via `secrets: inherit` (already set on every
pipeline job). If the token or the matching channel is unset, the notifier warns and skips.

### Issue Tracking

Automatically creates a GitHub issue when the pipeline fails, assigned to the commit actor. Uses the built-in `GITHUB_TOKEN` — no additional secrets required.

| Input | Description | Default |
|-------|-------------|---------|
| `run_create_issue_on_failure` | Create GitHub issue on failure | `false` |
| `issue_labels` | Labels for the issue (comma-separated) | `bug,pipeline-failure` |

Example:
```yaml
with:
  run_create_issue_on_failure: true
  issue_labels: 'bug,pipeline-failure,urgent'
```

> **Tip:** Set notification secrets as organization-level secrets so all repos inherit them.

### Optional

| Secret | Used by |
|--------|---------|
| `NVD_API_KEY` | OWASP Dependency Check (`run_owasp: true`) |
| `QODANA_TOKEN` | Qodana (`code_analysis: 'qodana'`) |

> The release flow **creates the `release/vX.Y.Z` branch and opens its PR to `main`** via
> `GITHUB_TOKEN` — no PAT is needed. The prod release tag is created by GitHub Actions, which
> bypasses the tag ruleset (see Rulesets below).

## Directory Structure

```
ci-templates/
├── .github/workflows/            # Reusable workflows
│   ├── java-main-pipeline.yml
│   ├── java-pr-pipeline.yml
│   ├── java-pr-gates.yml
│   ├── contracts-main-pipeline.yml
│   ├── contracts-pr-pipeline.yml
│   ├── contracts-sdk-test.yml
│   ├── contracts-e2e.yml
│   ├── contracts-analysis.yml
│   ├── krakend-main-pipeline.yml
│   ├── krakend-pr-pipeline.yml
│   ├── nginx-main-pipeline.yml
│   ├── nginx-pr-pipeline.yml
│   ├── react-main-pipeline.yml
│   ├── react-pr-pipeline.yml
│   ├── firebase-main-pipeline.yml
│   ├── shared-deploy-ec2.yml
│   ├── shared-deploy-ec2-vpn.yml
│   ├── shared-deploy-eks.yml
│   ├── shared-notifications.yml    # in-pipeline Slack notifier (bot token, chat.postMessage)
│   └── ...
├── templates/                    # Copy these to your repo — see "Templates by stack"
│   ├── java-*.yml                #   validate · develop-deploy · main-deploy · tag-deploy
│   ├── krakend-*.yml
│   ├── nginx-*.yml
│   ├── react-*.yml
│   ├── contracts-*.yml
│   ├── firebase-*.yml            #   feature-build · pr-develop
│   ├── java-library-*.yml        #   validate · release-drafts · publish
│   └── shared-*.yml              #   build-publish-image · cleanup-packages
├── .github/ruleset/              # Rulesets as source files (import to GitHub) + their README
├── scripts/                      # clone-environments.sh · ssh-deploy-debug.sh
│                                 #   workflow-graph.py · new-pipeline.py (see "From the terminal")
├── justfile                      # Terminal entry points: lint, graph, new, selftest
├── commitlint.config.js          # This repository's own commit linting
└── README.md
```

A consumer does **not** need to copy `commitlint.config.js`. `shared-commit-lint.yml` looks
for eleven config filenames in the calling repository and, finding none, writes
`extends: ['@commitlint/config-conventional']` for the duration of the job. Add a config
only to depart from conventional commits.

## Contracts (Hardhat/Solidity) Stack

GitFlow flow — image is pushed to ECR only, no EC2/EKS deploy. Downstream consumers pull the image as needed (e.g., a long-lived `eth-dev-node` container started via docker-compose for integration tests).

```
feature/*              ──► compile + size check
     │
     ▼ (PR to develop)      commit-lint + compile + size + test + coverage + gas reporter
     │                       (+ SDK, e2e and static analysis where enabled)
     │
     ▼ (merge to develop)   compile + test
     │
     ▼ (merge to main)      compile + test + artifact (ECR) + deploy (EC2 via VPN) + tag
```

Jobs behind the pipeline:

| Reusable workflow | Runs |
|---|---|
| `contracts-build.yml` | `hardhat compile`, optional size check, uploads artifacts |
| `contracts-test.yml` | Contract tests, optional coverage and gas reporter |
| `contracts-sdk-test.yml` | Builds and tests a client SDK shipped from the same repo |
| `contracts-e2e.yml` | Starts a local chain, deploys, runs the end-to-end suite |
| `contracts-analysis.yml` | solhint + slither |

### Contracts-specific inputs

| Input | Description | Default |
|-------|-------------|---------|
| `container_image` | Run the Node jobs in this image instead of `actions/setup-node` (e.g. `ghcr.io/codehunters-io/ci-base-images:1-node`) | `''` |
| `node_version` | Node.js version (ignored when `container_image` is set) | `'20'` |
| `package_manager` | `npm`, `yarn`, or `pnpm` | `'pnpm'` |
| `pnpm_version` | pnpm version (when `package_manager: pnpm`) | `'10'` |
| `run_size_check` | Run `hardhat-contract-sizer` (24KB EIP-170 limit) | `true` |
| `test_command` | Command that runs the contract tests (empty = `hardhat test`) | `''` |
| `run_coverage` | Run `solidity-coverage` | `false` |
| `coverage_command` | Command that produces **and may gate** coverage; a non-zero exit fails the job | `''` |
| `coverage_threshold` | Minimum **line** coverage checked by the pipeline itself (0 = disabled) | `0` |
| `run_gas_reporter` | Enable `hardhat-gas-reporter` | `false` |
| `upload_reports` | Upload coverage + gas reports as artifacts | `false` |
| `run_sdk` | Run the SDK build + test job | `false` |
| `sdk_build_command` / `sdk_test_command` | Commands for that job | `''` |
| `run_e2e` | Run the end-to-end job against a local chain | `false` |
| `e2e_node_command` / `e2e_deploy_command` / `e2e_command` | Commands for that job | `npx hardhat node` / `''` / `''` |
| `run_analysis` | Run solhint + slither | `false` |
| `solhint_command` | Command that runs solhint (empty = `solhint 'contracts/**/*.sol'`) | `''` |
| `slither_fail_on` | Severity that fails the job: `none`, `low`, `medium`, `high` | `'high'` |
| `push_latest` | Also push `:latest` tag to ECR | `false` |

### Two coverage gates, and which one to use

`coverage_threshold` is checked by the pipeline against **line** coverage read
from `coverage/coverage-summary.json`. It is the quick option and it is often
the wrong one: a repository whose real rule is "branch coverage on
`contracts/core` stays above 95%" cannot express that here, and lines will
happily read 100% while the rule is broken.

Such a repository already owns a script that checks its rule. Pass it as
`coverage_command` — its exit code fails the job, and the same command runs on
a laptop before the push.

### Consuming the base image

Setting `container_image` replaces `actions/setup-node` in every Node job with
a prebuilt image, which pins the toolchain to a tag rather than to whatever the
runner defaults to. That covers `build`, `test`, `sdk` and `e2e` — `build`
included, because it is the job that produces the bytes the others verify. The
slither job ignores it: `crytic/slither-action` brings its own image with
python, solc and crytic-compile already matched.

All six contracts templates pass it. `node_version` only applies when it is
empty, and it defaults to `20` so both paths through the pipeline agree with
the `engines: ">=20 <21"` the consumers declare.

The Java stack takes the same input. `java-build`, `java-test`, `java-owasp`,
`java-architecture` and `java-artifact-dependency-github` skip
`actions/setup-java` when it is set and take the JDK from the image:

```yaml
uses: Codehunters-IO/ci-templates/.github/workflows/java-main-pipeline.yml@v2
with:
  container_image: 'ghcr.io/codehunters-io/ci-base-images:1'
```

Use the `-graalvm` tag for repositories that run `./gradlew nativeCompile`.

Two things to know before turning it on for Java. Gradle still comes from
`./gradlew`, not from the Gradle CLI baked into the image — the wrapper is the
contract, so the image saves the JDK download and nothing more. And
`gradle/actions/setup-gradle` still runs inside the container for its
dependency cache, but `GRADLE_USER_HOME` differs from the runner's, so measure
the first few runs before assuming the cache still helps.

The Docker artifact and deploy jobs stay on the runner in every stack. They
drive the Docker daemon rather than a language toolchain, and nesting that in
a container buys nothing.

The Java templates do not set `container_image`. The plumbing is here, the
switch is one line per template, and no pipeline has run through a container
yet — see the note in the base image repo about cutting `v1.0.0` and making the
GHCR package public first.

### ECR Repository

The ECR repository is created automatically by the pipeline if it does not exist. The repository name equals the GitHub repo name (e.g., `codehunters-blockchain-contracts`). Repos are created with `MUTABLE` tags and scan-on-push enabled. ECR's scan-on-push reports after the image is already in the registry; the pipeline's own Trivy gate is what keeps a vulnerable image out (see [Scanning the stack pipelines' images](#scanning-the-stack-pipelines-images)).

The AWS IAM principal must have `ecr:DescribeRepositories` and `ecr:CreateRepository` in addition to push permissions.

Tags stay `MUTABLE`, but the stack pipelines no longer depend on that: the
artifact job outputs the pushed digest, and the deploy pins `repo@sha256:…`.
What runs is what Trivy scanned, even if the tag moves before the deploy job
starts. That includes production promotions — `templates/java-tag-deploy.yml`
and `templates/krakend-tag-deploy.yml` call the main pipeline with
`run_artifact: true`, so they build, push and deploy by digest too. The tag
fallback applies to Helm deploys, and to any run where no ECR digest reaches
the deploy job: Java publishing to GHCR only, a direct caller of the deploy
workflow that passes no `image_digest`, or a runner without `jq`.

### Out of scope (deliberate)

- **On-chain deploy** (Sepolia / Polygon / mainnet) is NOT executed from CI. Real-network deploys must run out-of-band via a separate, gated, `workflow_dispatch` job with GitHub Environment approvals and isolated secrets.
- **EC2 / EKS deployment** of the dev-node container is NOT performed by this pipeline; image is published to ECR only.
- **ABI / TypeChain publishing** to downstream consumers is not yet wired (reserved for a future input).

## Firebase (pnpm monorepo) Stack

For pnpm workspaces that ship to Firebase (Hosting, Cloud Functions, Firestore) and test
against the Emulator Suite instead of a live project. Validation only:

```
feature/*              ──► static (lint, typecheck, unit — whatever static_scripts names)
     │
     ▼ (PR to develop)      commit-lint + trufflehog + dependency review
                             + static + emulator suites + Playwright E2E   (in parallel)
```

Jobs behind the pipeline:

| Reusable workflow | Runs |
|---|---|
| `firebase-static.yml` | `pnpm install --frozen-lockfile`, then each of `static_scripts` |
| `firebase-emulator-test.yml` | Same, plus a Temurin JDK, then each of `emulator_scripts` |
| `firebase-e2e.yml` | Same, plus `playwright install --with-deps`, then each of `e2e_scripts`; uploads the HTML report on failure |

### What the consumer owns

The jobs run root `package.json` scripts by name and nothing else, so the repository decides
what each suite is:

- **pnpm and Node versions** come from `packageManager` and `.nvmrc` (`node_version_file`).
- **The emulators are started by the scripts**, not by the workflow: wrap each runner in
  `firebase emulators:exec --project demo-<id> "..."`. Ports, project id and which emulators
  run stay in the consumer's `firebase.json`, and CI runs the exact command developers run.
  A `demo-` project id never reaches real resources, so none of these jobs need secrets.
- **Script names are validated** against `^[A-Za-z0-9:_.-]+$` before anything runs.

### pnpm's minimumReleaseAge

pnpm refuses packages published more recently than its release-age policy, and that applies
to `pnpm install --frozen-lockfile` in CI. A lockfile updated the day a dependency was
published fails here until the package ages in. The pipeline deliberately has no input to
turn the policy off. Exempt the specific packages with `minimumReleaseAgeExclude` in the
consumer's `pnpm-workspace.yaml`, where the exemption is reviewed with the code, and remove
it once they age in.

### Out of scope (deliberate)

- **Deploy.** A Firebase deploy needs Workload Identity Federation to a GCP project; it lands
  as an opt-in job once a consumer has wired one. Until then there is no `develop`, `main` or
  production template.
- **Emulator binary cache.** firebase-tools downloads the emulator JARs on each run.

## Java Library (multi-module Gradle) Stack

For a repository of Gradle libraries where every module carries its own version and is
released on its own tag (`<module>/vX.Y.Z`): an SDK monorepo, a set of starters, a BOM.
The Java service pipelines do not fit it. `java-build.yml` compiles with `-x test` and looks
for a bootable JAR under `bootstrap/`; `java-artifact-dependency-github.yml` publishes the
whole project at one version, which here uploads versions nobody released and fails with
409 on the ones already there.

| Template | Copy to | Trigger | Does |
|---|---|---|---|
| `java-library-validate.yml` | `validate.yml` | branch push, PR → `main` | `java-pr-pipeline` with `test_tasks: check`, secret scan, commit lint |
| `java-library-release-drafts.yml` | `release-drafts.yml` | push to `main` | builds the merge, drafts one release per untagged module version |
| `java-library-publish.yml` | `publish.yml` | release published | uploads the one module the tag names |

Nothing is published on merge. A person reviews a draft and publishes it; that creates the
tag and runs `publish.yml` for that module only, and only if the tagged commit is on the
release branch: the default branch, or `release_branch` when releases are cut from another one
(`main` in a repository whose default is `develop`, since `main` is never merged back).

### What the consumer owns

- **The build is the gate.** Tests, coverage thresholds, Spotless and convention checks live
  in the repository's build logic. Validation runs `java-pr-pipeline.yml` with
  `test_tasks: check`, so every verification task runs, not only `test`;
  `extra_gradle_commands` adds invocations such as `-p build-logic test`.
- **A candidates task.** `releaseCandidate` by default (`candidates_task`): writes
  `build/release-candidates/*.txt` with one `<tag> <gradle path> <project dir>` line per
  releasable module. Both release workflows read it, so a tag that no module declares at
  that commit fails instead of publishing something else.
- **A CHANGELOG per module.** The draft's notes are the `## <version>` section of
  `<project dir>/CHANGELOG.md`.
- **The publication.** The Gradle `publish` task must target GitHub Packages and read
  `GH_PACKAGES_USERNAME` / `GH_PACKAGES_TOKEN`. Without those secrets the workflow token
  (`packages: write`) is used.
- **Extra release checks**, through `verify_script`: a script run after the module is
  resolved, with `TAG` and `GRADLE_PATH`, e.g. refusing a BOM whose libraries are not
  uploaded yet. It is read from the release branch and run in the tagged tree, so a tag
  older than the script can still be published.

`docker_images` (`java-test` through the pipelines, and both release workflows) pre-pulls the images the integration tests start,
from Docker Hub and then from `mirror.gcr.io` and `public.ecr.aws/docker`. Testcontainers
otherwise pulls lazily, and a Docker Hub token timeout surfaces only as
`ContainerFetchException` five minutes into the test task.

### Publishing several releases

`publish.yml` queues in one concurrency group, and a group holds one pending run: publishing
three drafts at once runs the first and the last and cancels the middle one. Publish one,
wait for its run, then the next; a BOM goes last.

## Rust (Cargo workspace) Stack

Validation only, for now: `rust-pr-pipeline.yml` behind one template,
`rust-pr-develop.yml`, which like `java-validate` triggers on feature pushes and on
PRs to `develop`. No image, deploy or release workflow yet.

| Job | Workflow | Checks |
|---|---|---|
| Validate | `rust-validate.yml` | `cargo fmt --check`, `cargo clippy --all-targets -D warnings`, `cargo deny check`, `cargo machete` |
| Test | `rust-test.yml` | `cargo nextest` against a PostgreSQL service, `sqlx migrate run`, `cargo sqlx prepare --check`, doctests, optional `cargo llvm-cov` line gate |
| Architecture | `rust-architecture.yml` | `cargo public-api` snapshot per module crate, `cargo semver-checks` against the PR base, crate graph as Mermaid in the run summary |

### What the consumer owns

- `rust-toolchain.toml`. Without it, and without the `toolchain` input, the jobs use
  the runner's stable, which moves under you; the validate job warns.
- `deny.toml`. Its `[bans]` with `wrappers` is what says which crate may depend on
  which module. `run_deny` fails when the file is missing instead of skipping.
- `.config/nextest.toml` with a `ci` profile (or set `nextest_profile`).
- `.sqlx/` committed, when `run_sqlx_check` is on.
- `public-api/<crate>.txt` for each crate in `public_api_crates`, created with
  `cargo +nightly public-api -p <crate> --simplified > public-api/<crate>.txt`. A
  changed surface fails until the snapshot is updated in the same PR.

The database is a throwaway service container (`app`/`app`); `DATABASE_URL` is
exported only when `postgres_image` is set, and `run_migrations` or
`run_sqlx_check` without it fail with an explanation.

## Environments

Each consuming repo must declare the GitHub Environments its own stack references
(**Settings → Environments**). **The names are not the same across stacks** — copying the
Java list into a React repo produces a pipeline that binds to environments that do not
exist, and the secrets resolve to empty rather than failing loudly:

| Stack | `develop` push | `release/*` push | `main` push | Manual promotion |
|---|---|---|---|---|
| Java | `develop` | — | `cert` | `prod` |
| KrakenD | `develop` | — | `cert` | `prod` |
| React | `develop` | `staging` | `production` | — |
| NGINX | `develop` | `staging` | `production` | — |
| Contracts | — | `staging` | `production` | — |

| Environment | Protection |
|-------------|------------|
| `develop` | none |
| `staging` | optional |
| `cert` | optional |
| `production` | recommended: required reviewers — it is the last stop on those three stacks |
| `prod` | **required reviewers** (the gate) |

Two consequences worth stating plainly. On Java and KrakenD, `main` reaches `cert` and
production is a separate, approval-gated `workflow_dispatch` — so a merge to `main` is
safe by construction. On React, NGINX and Contracts there is no such step: **merging to
`main` deploys to `production`**, and the only thing standing between a merge and
production traffic is whatever protection you put on the `production` Environment. If that
list of required reviewers is empty, there is no gate.

> On Java and KrakenD, `release/vX.Y.Z` branches do not map to an environment — they only
> carry the (manual) PR to `main`. On the other three stacks they deploy to `staging`.

- The deploy jobs bind `environment: <name>` at job level, so GitHub Environment protection rules
  (required reviewers, wait timers) apply automatically — no workflow code change.
- **Production promotion is manual + approval-gated**: run the `Release to Production` workflow
  (Actions → *Run workflow*) **from `main`** with a `version` (`vX.Y.Z`). The `prod` Environment's
  required reviewers approve the deploy; the git tag + GitHub Release are created **only after** the
  approved deploy succeeds. The reviewer **is** the gate — configure it (an empty reviewer list = no gate).
- Each repo must declare `develop` / `cert` / `prod` Environments with their **own** `AWS_*` / `AWS_EC2_*`
  / `WG_*` secrets (values differ per environment). Use `scripts/clone-environments.sh` to provision
  `cert` / `prod` from `develop`.
- `spring_profiles` is for **additional** Spring profiles only; the pipeline concatenates them with the
  environment as `SPRING_PROFILES_ACTIVE=<spring_profiles>,<environment>`. Do not set it equal to the env.

## Rulesets

Org-level rulesets live in [`.github/ruleset/`](.github/ruleset/). They are **source files** — apply
them to the org via the GitHub UI (Settings → Rules → Rulesets → Import) or the API; editing the JSON
does not change live rules until imported.

| Ruleset | Target | Scope | Enforces |
|---------|--------|-------|----------|
| `ruleset-develop.json` | branch `develop` | `codehunters-ms-*`, `codehunters-sdk-*` | PR-only, 2 approvals, linear, squash, check `validate / PR Quality Gates` |
| `ruleset-main.json` | branch `main` | `codehunters-ms-*`, `codehunters-sdk-*` | PR-only, 2 approvals, merge commit, same check |
| `ruleset-krakend-develop.json` | branch `develop` | `codehunters-gw-*` | as `ruleset-develop.json`, but check `validate / Test & Audit` (KrakenD pipeline) |
| `ruleset-krakend-main.json` | branch `main` | `codehunters-gw-*` | as `ruleset-main.json`, but check `validate / Test & Audit` |
| `ruleset-tags.json` | tag `v*.*.*` | `codehunters-ms-*`, `codehunters-sdk-*`, `codehunters-gw-*` | immutable tags (creation/deletion/update/non-fast-forward) |
| `ruleset-ci-templates-develop.json` | branch `develop` | this repository | PR-only, squash |
| `ruleset-ci-templates-main.json` | branch `main` | this repository | PR-only, merge commit |

The last two protect `ci-templates` itself rather than the consuming repositories. Every
stack uses the same rule as this repository: `develop` squashes, `main` takes a merge
commit. That is why each stack has one ruleset per branch: the merge method is set on the
`pull_request` rule, and one ruleset applies it to every branch it covers. See
[`.github/ruleset/README.md`](.github/ruleset/README.md#why-main-takes-a-merge-commit-in-consumer-repositories-too). This repository has no back-merge — `main` accumulates merge commits that
`develop` never sees, which is expected and not drift.

- **Bypass:** repo admins (RepositoryRole 5) and **GitHub Actions** (Integration `15368`) bypass the tag
  rules — the latter lets the `Release to Production` workflow create the `vX.Y.Z` tag.
- KrakenD needs a **separate** ruleset because its PR check name differs from the Java pipeline.
- Roll out in `evaluate` first → run once to confirm the exact required-check context → switch to `active`
  (enabling an `active` ruleset whose check never reports = a merge deadlock).

## Scripts

| Script | Purpose |
|--------|---------|
| `scripts/clone-environments.sh` | Provision `cert`/`prod` Environments per repo: clones **variables** from `develop` and sets **secrets** from per-env `.env` files you fill (secret values are not readable, so they are never copied blindly). Run `--template` first to generate the secret-name files. |
| `scripts/ssh-deploy-debug.sh` | Reproduce the EC2 SSH deploy stages locally (connectivity, ECR login, image pull, network/volume) to isolate a deploy failure. The first failing stage is the cause. |

## Container images

`shared-build-publish-image.yml` builds a set of images, smoke-tests each one,
fails on fixable CVEs, and pushes multi-arch manifests carrying an SBOM and
provenance. Copy `templates/shared-build-publish-image.yml` and edit the
`images` array — one object per Dockerfile.

This used to live inline in `ci-base-images`. Publishing a container image is
not something one repository does; it is what every repository that ships a
service does. Leaving the scanning, the SBOM and the tagging rules in one repo
meant the next one started from `docker buildx build --push` and got none of it.

| Input | Description | Default |
|-------|-------------|---------|
| `images` | JSON array of image definitions | required |
| `registry` | Container registry | `ghcr.io` |
| `image_name` | Image repository | calling repo, lowercased |
| `platforms` | Platforms for the published manifest | `linux/amd64,linux/arm64` |
| `smoke_command` | Run against each built image; `IMAGE` is exported to it | none |
| `trivyignores` | Trivy ignore file | none |
| `ignore_policy` | Trivy Rego ignore policy | none |
| `scanners` | Trivy scanners: `vuln`, or `vuln,secret` | `vuln` |
| `push` | Push the manifest; `false` builds and scans only | `true` |
| `push_rolling` | Move rolling tags off the default branch | `false` |

Per image: `name`, `dockerfile`, and optionally `context`, `tag_suffix`,
`rolling_tag`, `scan_severity`, `smoke_env`.

**`scan_severity` is per image on purpose.** A runtime image faces traffic, so a
fixable HIGH in it is a defect. An image that is root with a full toolchain by
design and lives for the length of one ephemeral job is held to CRITICAL only —
gating it on HIGH blocks every pull request on `gcc` and `git` advisories nobody
can act on, and a gate that is always red is a gate everybody learns to click
past. Unfixed advisories are excluded either way: without an upstream patch
there is nothing the calling repository can do.

**`scanners: vuln,secret` also fails on credentials baked into a layer** — a
`.npmrc` with a token, a key copied in by a broad `COPY . .`, an `ENV` holding
a password. Every image inherits whatever its build context had in it, and a
pushed layer is public to anyone who can pull the tag. Off by default because
turning it on can fail an image that was green yesterday; set it in all three
image workflows together so the PR gate, the publish gate and the rescan agree.

The caller must declare `packages: write` and `security-events: write`. A
reusable workflow cannot grant itself more than its caller has, so omitting the
second one silently loses the code scanning upload rather than failing.

`selftest-build-publish-image.yml` builds a fixture through this workflow with
`push: false` on every pull request that touches it, so it is not YAML that
first runs in somebody else's repository.

## Signing images

`shared-sign-images.yml` signs what `shared-build-publish-image.yml` pushed,
with cosign keyless. The SBOM and provenance say what is in an image and how it
was built; a signature says *who* pushed that digest. Without one, anyone who
can write to the package can push an image under the same tags.

```yaml
permissions:
  contents: read
  packages: write
  security-events: write
  id-token: write          # signing only

jobs:
  build-publish:
    uses: Codehunters-IO/ci-templates/.github/workflows/shared-build-publish-image.yml@v2
    with:
      images: '[...]'
  sign:
    needs: build-publish
    uses: Codehunters-IO/ci-templates/.github/workflows/shared-sign-images.yml@v2
```

| Input | Description | Default |
|-------|-------------|---------|
| `registry` | Registry the images were pushed to | `ghcr.io` |
| `runner` | Runner type | `ubuntu-latest` |

**It is a separate workflow because of `id-token: write`.** A reusable workflow
cannot be granted more than its caller has, so asking for it in the publish
workflow would make every caller that does not grant it fail before the first
step. Only callers that want signatures add this job and the permission.

**It signs digests, never tags.** The publish job uploads one `image-digest-*`
artifact per pushed image; this job signs exactly those. A tag can move between
the push and the signature, and signing whatever it points at by then would
vouch for an image this run never built. Every reference is checked before any
is signed, so a bad one fails the run without leaving half the set signed.

The certificate names the workflow that signed, which is this one, called from
yours. Verify with:

```bash
cosign verify ghcr.io/<owner>/<image>@sha256:<digest> \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github.com/Codehunters-IO/ci-templates/\.github/workflows/shared-sign-images\.yml@' \
  --certificate-github-workflow-repository <owner>/<repo>
```

`--certificate-github-workflow-repository` is what ties the signature to your
repository rather than to anyone else who calls the same reusable workflow.

## Validating images before the merge

`shared-validate-image-pr.yml` is the pre-merge half of the workflow above. It
lints every Dockerfile, optionally lints the repository's shell scripts, runs
one repository-specific gate, then builds and smoke-tests each image on each
architecture and fails on fixable CVEs. It has no publishing path at all.

| Input | Description | Default |
|-------|-------------|---------|
| `images` | JSON array of image definitions | required |
| `platforms` | Architectures to build and smoke-test | `linux/amd64,linux/arm64` |
| `runner_amd64` | Runner for the amd64 jobs | `ubuntu-latest` |
| `runner_arm64` | Runner for the arm64 jobs | `ubuntu-latest` (QEMU) |
| `smoke_command` | Run against each built image; `IMAGE` and `PLATFORM` are exported | none |
| `gate_command` | Repository check, run once on a plain checkout | none |
| `gate_name` | Job name for `gate_command` | `Repository Gate` |
| `hadolint_failure_threshold` | hadolint level that fails the job | `warning` |
| `hadolint_ignore` | hadolint rules to ignore | none |
| `shellcheck_scandir` | Directory to lint; empty skips the job | none |
| `shellcheck_severity` | Lowest severity that fails | `warning` |
| `trivyignores` / `ignore_policy` | As above | none |
| `scanners` | As above | `vuln` |

Per image: `name`, `dockerfile`, and optionally `context`, `scan_severity`,
`smoke_env`, `max_size_mb`.

**`max_size_mb` is a size budget.** The job always reports the size of each
image per architecture; with a budget set it fails when the image goes over. It
catches what a diff does not show: a cleanup step that stopped running, a
package cache that landed in a layer, a dependency that dragged a toolchain in.

**Calibrate against the job summary, never a local pull.** The number is the
runner's `docker image inspect` size. GitHub's runners use the containerd image
store, which counts the compressed layers as well as the unpacked ones, so it
comes out 2-3x what Docker Desktop reports for the same image. Budgets taken
from a local pull fail every image on the first run. Take the larger of the
architectures from a green run, add ~15%, and raise it deliberately.

**Validate every architecture you publish.** A multi-arch manifest validated on
amd64 only is how an arm64-only break reaches a default branch behind a green
pull request — in `ci-base-images` an `ARG TARGETARCH=amd64` shadowed the value
BuildKit injects, and the arm64 build silently downloaded x86_64 artefacts.
Nothing but an arm64 build catches that.

**`runner_arm64` is why this workflow does not simply reuse the publish one.**
That workflow is a single job per image, and a job has one runner, so its arm64
build is always QEMU. Here the architecture is a matrix dimension, so a caller
with access to native arm64 runners — free on public repositories — can pass
`ubuntu-24.04-arm` and keep the check fast enough that people wait for it. The
default stays QEMU, which works everywhere.

**`gate_command` is deliberately opaque.** It runs on a plain checkout from the
repository root with no image in scope, and what it asserts is the caller's
business: a digest-pin auditor, a codegen drift check, a licence header sweep.
Pushing those into this workflow would mean growing an input per repository.

`selftest-validate-image-pr.yml` runs the whole thing against a fixture on every
pull request that touches it.

## Rescanning images after they are published

`shared-scan-published-images.yml` scans the tags consumers actually pull, on a
schedule, and uploads the findings to code scanning.

The pull request gate and the publish gate both check an image at the moment it
is built — the one moment it is least likely to be vulnerable. Advisories land
against packages that already shipped, so an image that passed every gate is
quietly wrong three weeks later and nothing in the pipeline says so.

| Input | Description | Default |
|-------|-------------|---------|
| `images` | JSON array of image definitions | required |
| `version` | Semver to scan; empty scans the rolling tags | none |
| `registry` | Container registry | `ghcr.io` |
| `image_name` | Image repository | calling repo, lowercased |
| `trivyignores` / `ignore_policy` | As above | none |
| `scanners` | As above | `vuln` |

Per image: `name`, plus `rolling_tag` and/or `tag_suffix`, and optionally
`scan_severity`.

**A `version` older than an image fails on that image**, because the tag was
never published — a repository that added a variant in 1.2.0 cannot scan it at
1.1.0. The scheduled run passes no version and scans the rolling tags, which is
the case that matters.

This one has no self-test: it scans a published tag, and the fixture the other
self-tests build is never published. It is exercised by its consumers instead.

## Scanning the stack pipelines' images

The Java, KrakenD, NGINX and Contracts main pipelines publish through
`shared-artifact-docker-ecr.yml` or `java-artifact-docker-github.yml`, not the
workflows above. Both build the image locally, scan it with Trivy, and only then
push it. A gate after the push would come too late: the tag is in the registry
and the deploy jobs pull it.

| Input | Description | Default |
|-------|-------------|---------|
| `vulnerability_gate` | Fail the artifact job, before the push, on a fixable finding | `true` |
| `scan_severity` | Severities the gate acts on | `CRITICAL,HIGH` |
| `trivyignores` / `ignore_policy` | As above | none |

The main pipelines take the same four inputs and forward them. The findings go
to the job summary. They do not go to code scanning: that needs
`security-events: write`, and asking every consumer's caller for it would break
the callers that do not grant it. The weekly rescan above is the code scanning
path.

The first entry of `docker_platform` is what gets scanned, because `--load`
takes one platform. The push reuses that build's layers, so the image pushed is
the image scanned.

The pushed image also carries an SBOM and SLSA provenance (`mode=max`) as
attestations, as `shared-build-publish-image` already does. That makes each tag
an OCI index instead of a bare manifest. `docker pull`, EKS and ECS resolve it
transparently, so callers need no change.

**Turning it on is a behaviour change for existing consumers.** A service that
already ships an image with a fixable HIGH starts failing at the artifact job.
To roll out without blocking a release, set `vulnerability_gate: false`: the
scan still runs and reports, and the gate can be enabled once the summary is
clean.

## Package cleanup

`shared-cleanup-packages.yml` prunes a GHCR container package. Copy
`templates/shared-cleanup-packages.yml` into the publishing repo; it defaults to
that repo's own name, so most need no edits.

Untagged versions are what a registry accumulates by itself. Every time a tag
moves to a new digest the old manifest stays behind — unreferenced, unreachable
through any tag, and invisible unless you count. Buildx attestations add more.
`ci-base-images` reached 150 versions in five days, 124 of them untagged: 83%
of the registry was garbage nothing could pull.

| Input | Description | Default |
|-------|-------------|---------|
| `package_name` | Container package name | repository name |
| `owner` | Org or user owning the package | repository owner |
| `min_versions_to_keep` | Unreferenced untagged versions retained, newest first, rounded up to whole images | `10` |
| `keep_releases` | Semver releases to keep; older releases and `sha-*` build tags are retired. `0` retires nothing tagged | `0` |
| `prune_signatures` | Delete cosign signatures and attestations whose image is gone or retiring | `true` |
| `dry_run` | Only report | `true` |

**Untagged is not unreachable.** A multi-arch image is a tagged index plus
untagged platform and attestation manifests, and the API lists every one of
those children as an untagged version. The plan reads every kept tag's manifest
out of the registry and protects whatever it reaches; only versions no kept tag
can reach are candidates. If any tagged manifest cannot be read, nothing is
deleted on that run.

**`keep_releases` is the only way a tagged version goes.** With it set to N,
the N newest `X.Y.Z` releases stay, with their variants (`X.Y.Z-graalvm`) and
the `X.Y` / `X` aliases they share. A tagged version is retired only when every
tag on it is retirable: a semver tag of an older release, an alias no kept
release shares, or a `sha-*` build tag. Anything else on it — `latest`, a
rolling variant tag, a branch tag, a tag this does not recognise — keeps it.
A retired image goes whole, index, platforms and attestations, and
`min_versions_to_keep` does not apply to it.

**Signatures go with their image.** On a registry without the OCI referrers
API, GHCR among them, cosign stores each signature as its own version tagged
after the digest it signs (`sha256-<hex>`, or `.sig` / `.att`). Those tags would
otherwise protect the signature forever, long after its image was deleted. With
`prune_signatures` (the default) a version whose every tag has that shape is
judged by its subject: kept while the image is kept or reachable from a kept
tag, deleted once it is not. A version that also carries any other tag is left
alone.

Retiring a release breaks every consumer still pinned to it, and a deleted
version cannot be restored. Move the consumers first, then read the plan.

**A transient API error does not strand the run.** Each delete retries with
backoff, a 404 counts as already gone, and an id that still fails is recorded
while the rest go ahead; the job fails at the end listing what is left. A
re-run recomputes the plan and picks up where the last one stopped.

The plan step runs first and always. It prints the counts, the releases kept
and the release tags retired to the step summary, so the deletion is reviewable
before it happens. The scheduled run only ever plans; deleting means
dispatching the workflow by hand with `dry_run` unchecked.

## Requirements on the EC2 host

- Docker + Docker Compose V2
- AWS CLI (for ECR login)
- External Docker network `codehunters_net` and volume `shared_logs` (auto-created if missing)
- SSH access for the configured `AWS_EC2_USER`

## License

MIT
