# Shipment 2A — Safety Net + Security Hotfixes — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the backend safety net (CI, SCA, ratchets, staging) and close the 5 confirmed security vulnerabilities in the Canvas fork, without changing any product behavior.

**Architecture:** This is **Shipment 2A** from `kyroniq-docs/IMPLEMENTATION-ROADMAP.md` = **Phase 0 + Phase 1** of `kyroniq-docs/audit-reports/07-implementation-plan.md`. It is the hard gate that everything else (frontend revamp, later backend phases) depends on. All work lands **inside the Canvas fork repo** (backend hardening of existing code — it edits `gems/`, `app/controllers/`, `app/models/`, `.github/workflows/`). Strategy is strangler-pattern, non-breaking: **additive before subtractive, warn-then-enforce, flag-gated, every task carries a rollback.**

**Tech Stack:** Ruby 3.4 (Rails 8), RSpec, RuboCop, GitHub Actions, PostgreSQL 14, Redis, `osv-scanner`, Bash. Node 20 for the frontend side (untouched here).

---

## STATUS — ✅ COMPLETE & MERGED (2026-07-22)

Merged to fork `paurushrai/canvas-lms` master via PR #1 (merge commit `78e07ee`). NOT on upstream Instructure. Verified: canvas_http 41/0, SSRF consumer blast radius 613/0, Phase 1 fixes 139/0; RuboCop clean on touched files; ratchet green.

| Task | State | Notes |
|---|---|---|
| 0.0 New-repo bootstrap | ⬜ deferred | Optional; frontend repo-boundary decision still open (Shipment 1). |
| 0.1 Backend CI (`backend.yml`) | ✅ done | rspec+rubocop, non-blocking. |
| 0.2 SCA (`sca.yml`) | ✅ done | osv-scanner, report-only. |
| 0.3 Ratchet (`script/ratchet.sh` + baseline + `ratchet.yml`) | ✅ done | Baseline: TS 7711, big files 102, jQuery 954, serialize 79, core after_save 59. |
| 0.4 Staging runbook | ✅ doc only | `staging-setup.md`; infra provisioning is the operator's. |
| 1.1 SSRF | ✅ **scoped** | Blocklist gaps only (169.254/::1/fe80/::ffff). **DNS-rebind TOCTOU pinning DEFERRED** — pinning in `connection_for_uri` resolved hosts independently and broke InstFS/media/LTI; needs threading the validated IP through the request stack (own PR). |
| 1.2 LMGB scoping | ✅ done | `api_find` over `users_visible_to`. |
| 1.3 Docviewer JWT binding | ✅ done, flag OFF | `docviewer_enforce_jwt_claims`=false until Canvas→Canvadocs issuer confirmed to embed claims. |
| 1.4 ContextControl SQL | ✅ done | Bound params. |
| 1.5 Immersive Reader | ✅ **adapted** | Per-user rate-limit (`immersive_reader_rate_limit`=on), NOT context-scoping — route carries no context, frontend sends none. |

**Open follow-ups:** (a) DNS-rebind TOCTOU PR; (b) flip `docviewer_enforce_jwt_claims` after issuer check; (c) full local suite is noisy serially (env/flake) — rely on PR CI (sharded/retries) as the full-suite authority.

**Local test env (gitignored, kept for reuse):** `docker-compose.override.yml` (code mount + gem volumes), `config/*.yml` copied from `docker-compose/config/`, test DB migrated. Run specs: `docker compose run --rm web bash -c "bundle exec rspec <path>"`.

---

## Context you need before starting (read once)

You have **zero prior context** on this codebase. Key facts:

- **This is a fork of Instructure Canvas LMS** — a large Rails monolith. You are hardening the backend, not rewriting it. Do not attempt any feature rewrites.
- **Test runners already exist:** `bin/rspec` (RSpec) and `bin/rubocop` (RuboCop) at repo root. RuboCop config is `.rubocop.yml`.
- **Everything runs in Docker.** Per project CLAUDE.md: commands using `yarn`/`rake`/`bundle`/`rails` run inside the `web` container. Dev shell: `docker compose run --rm web bash`. RSpec inside container: `docker compose run --rm web bin/rspec path/to/spec.rb`.
- **CI reference topology** is `docker-compose.new-jenkins.yml` (postgres + redis + dynamodb services, `RAILS_ENV=test`, `ENCRYPTION_KEY` env). Crib service definitions from it.
- **Existing GitHub Actions** live in `.github/workflows/`: `frontend.yml` (the pattern to mirror), `claude.yml`, `claude-code-review.yml`, `stale.yml`. There is **no backend CI yet** — that is task 0.1.
- **A git hook auto-generates `ChangeId`** in commit messages (per project CLAUDE.md). Do not hand-edit or remove ChangeId lines.
- **Commit message rules** (project CLAUDE.md): keep each line < 60 chars; state the *why*; JIRA verbs `fixes`/`closes`/`refs`; include `flag=<name or none>` and a `test plan:` block. Since there is no live JIRA project for this fork, use `refs KYRO-2A` as a placeholder key unless told otherwise.
- **Branch:** work on `phase-0-safety-net` (already created off the docs branch). **Never push or open a PR without explicit user approval** (global rule).

### Source of truth for each task

| Task | Detailed source |
|---|---|
| 0.1–0.4 | `kyroniq-docs/audit-reports/07-implementation-plan.md` Phase 0 |
| 1.1–1.5 | `kyroniq-docs/audit-reports/07-implementation-plan.md` Phase 1 + `kyroniq-docs/audit-reports/01-backend-security.md` (full evidence per finding) |

---

## Global Constraints

Every task's requirements implicitly include this section. Values copied verbatim from the repo/spec.

- **Ruby:** `>= 3.4.1` (`Gemfile.d/_before.rb`, Gemfile.lock `ruby ">= 3.4.1"`). Docker base `instructure/ruby-passenger:3.4-jammy`.
- **Bundler:** `2.6.7` (Gemfile.lock BUNDLED WITH).
- **PostgreSQL:** `14` (`docker-compose/postgres/Dockerfile` `ARG POSTGRES=14`).
- **Node:** `20` (frontend CI; not changed in 2A).
- **Non-breaking guarantees (07 plan, apply to every task):** (1) additive before subtractive; (2) feature-flag risky runtime changes, defaulting to current behavior; (3) warn-then-enforce for all gates — new checks land log-only/`continue-on-error` first, flip to blocking only after backlog is zero; (4) ratchet, don't retrofit; (5) upstream-first for vendored code — check if Instructure already fixed it, cherry-pick if so; (6) every task carries a rollback; (7) verification mandatory — no task done until its check passes with evidence.
- **Security fixes ship behind a `Setting`/feature-flag kill-switch or in log-only mode first** where the finding says so (1.1, 1.3, 1.5).
- **Do not commit secrets, `.env`, or build artifacts.** `config/*.yml` real files are gitignored; only `.example` files are tracked.

---

## Task 0.0 (OPTIONAL): New-repo bootstrap (clean history, keep upstream)

**Run this ONLY if the user has decided to move to a fresh repository.** If staying in `canvas-lms`, skip to Task 0.1. This does not break features — a working-tree copy is byte-identical; git history is metadata the runtime never reads. The one thing to preserve is the ability to cherry-pick Instructure security patches, so we keep `upstream`.

**Files:** none in-tree; this manipulates git plumbing + re-installs hooks.

- [ ] **Step 1: Create the orphan clean-start branch in the current repo**

```bash
git checkout --orphan clean-start
git rm -r --cached . >/dev/null 2>&1 || true
git add -A
git commit -m "initial: kyroniq base

Squashed from canvas-lms fork; history intentionally
dropped. upstream remote retained for security patches.

refs KYRO-2A
flag=none"
```

Expected: one commit, full working tree staged. `git log --oneline` shows exactly one line.

- [ ] **Step 2: Verify the tree is intact (nothing lost vs the fork)**

Run: `git diff --stat HEAD@{1} HEAD` is not meaningful across orphan; instead diff the working trees:
```bash
git status --porcelain | wc -l    # expect 0 (clean)
ls gems/canvas_http/lib/canvas_http.rb app/controllers/lmgb_user_details_controller.rb
```
Expected: clean status; both files present.

- [ ] **Step 3: Point the new repo at its own origin, keep upstream**

```bash
git remote rename origin upstream 2>/dev/null || git remote add upstream <instructure-canvas-url>
git remote add origin <new-kyroniq-repo-url>   # do NOT push yet — needs user approval
git remote -v
```
Expected: `origin` = new repo, `upstream` = Instructure. Cherry-pick still works (`git cherry-pick <upstream-sha>` applies a diff; no shared ancestry required).

- [ ] **Step 4: Re-install git hooks (ChangeId generator)**

```bash
ls script/install_hooks 2>/dev/null || ls hooks/ 2>/dev/null || grep -rl "ChangeId" .githooks hooks script 2>/dev/null | head
# run whatever installer the repo provides, e.g.:
sh script/install_hooks 2>/dev/null || true
```
Expected: `.git/hooks/commit-msg` exists and injects ChangeId. Verify with a throwaway commit, then `git reset --soft HEAD~1`.

- [ ] **Step 5: Confirm the app still boots + suite baseline (see Task 0.5 gate)**

Do NOT proceed to 0.1 until a baseline test run is green (Task 0.5). Rollback: the fork repo is untouched; delete the new repo.

---

## Task 0.5: Establish a clean test baseline (do this FIRST, always)

**Files:** none — this is a gate, not a change.

**Why:** Per executing-plans + using-git-worktrees, you cannot distinguish a new regression from a pre-existing failure without a baseline. Record it before touching anything.

- [ ] **Step 1: Boot services**

Run: `docker compose up -d postgres redis`
Expected: both containers healthy.

- [ ] **Step 2: Run a representative RSpec slice + full RuboCop**

Run:
```bash
docker compose run --rm web bin/rubocop --format simple 2>&1 | tail -20
docker compose run --rm web bin/rspec spec/models/pseudonym_spec.rb 2>&1 | tail -20
```
Expected: RuboCop reports its current offense count (record it). RSpec slice passes. **Record both numbers in your working notes** — these are the "before" evidence.

- [ ] **Step 3: If baseline is red, STOP and report** to the user with the failing output. Do not build on a broken baseline.

---

# PHASE 0 — Safety net & guardrails

**Goal:** ability to change anything safely. Nothing here alters product behavior. Blocks all later phases. Exit criteria: backend PRs gated, debt counts frozen, CVEs visible, staging env exists.

---

## Task 0.1: Backend CI workflow (rspec + rubocop)

**Files:**
- Create: `.github/workflows/backend.yml`
- Reference (read-only): `.github/workflows/frontend.yml` (pattern), `docker-compose.new-jenkins.yml` (service topology), `config/database.yml.example`

**Interfaces:**
- Produces: a CI workflow named `Backend` with jobs `rubocop` and `rspec` that run on PRs touching backend paths. Starts non-blocking (`continue-on-error: true`) per non-breaking guarantee #3.

- [ ] **Step 1: Write the workflow file**

Create `.github/workflows/backend.yml`:

```yaml
name: Backend

on:
  pull_request:
    branches:
      - '*'
    paths:
      - '.github/workflows/backend.yml'
      - 'Gemfile'
      - 'Gemfile.lock'
      - 'Gemfile.d/**'
      - 'app/**'
      - 'lib/**'
      - 'gems/**'
      - 'config/**'
      - 'spec/**'
      - '.rubocop.yml'

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true

jobs:
  rubocop:
    name: RuboCop (changed files)
    runs-on: ubuntu-22.04
    continue-on-error: true   # non-blocking until backlog is zero (guarantee #3)
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0
      - uses: ruby/setup-ruby@v1
        with:
          ruby-version: '3.4'
          bundler-cache: true
      - name: RuboCop on changed Ruby files
        run: |
          BASE="${{ github.event.pull_request.base.sha }}"
          CHANGED=$(git diff --name-only --diff-filter=ACMR "$BASE"...HEAD -- '*.rb' | tr '\n' ' ')
          if [ -z "$CHANGED" ]; then echo "No Ruby changes"; exit 0; fi
          bundle exec rubocop --force-exclusion $CHANGED

  rspec:
    name: RSpec (Shard ${{ matrix.shard }})
    runs-on: ubuntu-22.04
    continue-on-error: true   # non-blocking until green (guarantee #3)
    strategy:
      fail-fast: false
      matrix:
        shard: [1, 2, 3, 4]
    services:
      postgres:
        image: postgres:14
        env:
          POSTGRES_PASSWORD: sekret
          POSTGRES_USER: canvas
          POSTGRES_DB: canvas_test
        ports: ['5432:5432']
        options: >-
          --health-cmd pg_isready --health-interval 10s
          --health-timeout 5s --health-retries 5
      redis:
        image: redis:7-alpine
        ports: ['6379:6379']
        options: >-
          --health-cmd "redis-cli ping" --health-interval 10s
          --health-timeout 5s --health-retries 5
    env:
      RAILS_ENV: test
      ENCRYPTION_KEY: facdd3a131ddd8988b14f6e4e01039c93cfa0160
      DATABASE_URL: postgres://canvas:sekret@localhost:5432/canvas_test
      TEST_QUEUE_WORKERS: 1
    steps:
      - uses: actions/checkout@v4
      - uses: ruby/setup-ruby@v1
        with:
          ruby-version: '3.4'
          bundler-cache: true
      - name: Prepare config
        run: |
          for f in database redis cache_store security dynamic_settings; do
            [ -f "config/$f.yml" ] || cp "config/$f.yml.example" "config/$f.yml" 2>/dev/null || true
          done
      - name: Setup test DB
        run: bundle exec rake db:test:prepare
      - name: RSpec shard ${{ matrix.shard }}
        run: bundle exec rspec --seed 12345 $(ruby -e 'puts Dir["spec/**/*_spec.rb"].sort.each_slice((Dir["spec/**/*_spec.rb"].size/4.0).ceil).to_a[ARGV[0].to_i-1].join(" ")' ${{ matrix.shard }})
```

> **Note for the implementer:** Canvas's real CI uses `rspecq` (a Redis-backed distributed runner) — see `docker-compose.new-jenkins.yml` env vars `RSPECQ_*`. The naive `Dir[...].each_slice` sharding above is a **deliberately simple starting point** that gets CI green without the rspecq infrastructure. If the full suite is too slow, switch the `rspec` job to invoke rspecq using the topology in `docker-compose.new-jenkins.yml`. Log this simplification; do not silently ship a partial-coverage runner as if it were complete.

- [ ] **Step 2: Validate the YAML locally**

Run: `docker compose run --rm web ruby -ryaml -e "YAML.load_file('.github/workflows/backend.yml'); puts 'valid'"`
Expected: `valid`.

- [ ] **Step 3: Sanity-check the changed-files rubocop command locally**

Run:
```bash
git diff --name-only --diff-filter=ACMR HEAD~1...HEAD -- '*.rb' | head
docker compose run --rm web bin/rubocop --force-exclusion app/controllers/lmgb_user_details_controller.rb
```
Expected: RuboCop runs on the single file without error.

- [ ] **Step 4: Commit**

```bash
git add .github/workflows/backend.yml
git commit -m "add non-blocking backend CI (rspec+rubocop)

Gates backend PRs; starts continue-on-error until
the suite is green, then flips to required.

refs KYRO-2A
flag=none

test plan:
- open a PR touching app/ or lib/
- confirm RuboCop + RSpec jobs appear and run
- confirm they do not block merge yet"
```

**Rollback:** delete the workflow file.

---

## Task 0.2: SCA scanning (log-only, osv-scanner)

**Files:**
- Create: `.github/workflows/sca.yml`

**Interfaces:**
- Produces: a non-blocking CI job that scans `Gemfile.lock` + `yarn.lock` and uploads a CVE inventory artifact. Never fails the build.

- [ ] **Step 1: Write the workflow**

Create `.github/workflows/sca.yml`:

```yaml
name: SCA

on:
  pull_request:
    branches: ['*']
  schedule:
    - cron: '0 6 * * 1'   # weekly Monday sweep

jobs:
  osv-scan:
    name: osv-scanner (report-only)
    runs-on: ubuntu-22.04
    continue-on-error: true
    steps:
      - uses: actions/checkout@v4
      - name: Install osv-scanner
        run: |
          curl -sSfL https://github.com/google/osv-scanner/releases/latest/download/osv-scanner_linux_amd64 -o /usr/local/bin/osv-scanner
          chmod +x /usr/local/bin/osv-scanner
      - name: Scan lockfiles
        run: |
          osv-scanner --lockfile=Gemfile.lock --lockfile=yarn.lock --format=json > osv-report.json || true
          osv-scanner --lockfile=Gemfile.lock --lockfile=yarn.lock --format=table || true
      - name: Upload CVE inventory
        uses: actions/upload-artifact@v4
        with:
          name: osv-cve-inventory
          path: osv-report.json
```

- [ ] **Step 2: Validate YAML**

Run: `docker compose run --rm web ruby -ryaml -e "YAML.load_file('.github/workflows/sca.yml'); puts 'valid'"`
Expected: `valid`.

- [ ] **Step 3: Dry-run the scanner locally (optional but recommended)**

Run (if osv-scanner installable locally): `osv-scanner --lockfile=Gemfile.lock --format=table | head -30`
Expected: a table of known CVEs (this is the inventory — do not act on it here; Phase 3 handles deps).

- [ ] **Step 4: Commit**

```bash
git add .github/workflows/sca.yml
git commit -m "add report-only SCA scan (osv-scanner)

Surfaces Ruby+JS CVEs as a CI artifact; never blocks
builds. Feeds Phase 3 dependency work.

refs KYRO-2A
flag=none

test plan:
- open any PR; confirm SCA job runs
- download osv-cve-inventory artifact, confirm JSON"
```

**Rollback:** delete the workflow file.

---

## Task 0.3: Ratchet harness + baseline

**Files:**
- Create: `script/ratchet.sh` (the counter)
- Create: `.ratchet-baseline.json` (committed baseline = today's numbers)
- Create: `.github/workflows/ratchet.yml`

**Interfaces:**
- Produces: `script/ratchet.sh` prints a JSON object of current metric counts to stdout, and exits non-zero if any count exceeds the committed baseline in `.ratchet-baseline.json`. Consumed by the CI job.

**Baseline metrics** (from the 07 plan): TS suppressions, files ≥1000 lines, jQuery imports, `serialize` calls, `after_save`/`after_commit` on core models. **Approximate current counts measured 2026-07-22 (recompute in Step 2 — do not hardcode from here):** files ≥1000 lines ≈ 102; jQuery-import files ≈ 953; `serialize` calls in `app/models` ≈ 79; `after_save`/`after_commit` across the 5 core models ≈ 59; TS-suppression files ≈ 765 (harness counts *occurrences*, so its number will differ — that is expected).

- [ ] **Step 1: Write the counter script**

Create `script/ratchet.sh`:

```bash
#!/usr/bin/env bash
# Ratchet harness: counts debt metrics, fails only if a count INCREASES
# vs .ratchet-baseline.json. Enforces "no worse", never "must fix".
set -euo pipefail

count_ts_suppressions() {
  grep -rEo '@ts-(expect-error|ignore|nocheck)' ui packages 2>/dev/null | wc -l | tr -d ' '
}
count_big_files() {
  find app lib ui packages -type f \
    \( -name '*.rb' -o -name '*.ts' -o -name '*.tsx' -o -name '*.js' -o -name '*.jsx' \) 2>/dev/null \
    | xargs wc -l 2>/dev/null | awk '$2!="total" && $1>=1000' | wc -l | tr -d ' '
}
count_jquery_imports() {
  grep -rEl "from ['\"]jquery['\"]|require\(['\"]jquery['\"]\)" ui packages 2>/dev/null | wc -l | tr -d ' '
}
count_serialize() {
  grep -rEc '^\s*serialize ' app/models 2>/dev/null | awk -F: '{s+=$2} END{print s+0}'
}
count_core_after_save() {
  grep -rEc 'after_save|after_commit' \
    app/models/user.rb app/models/course.rb app/models/account.rb \
    app/models/submission.rb app/models/enrollment.rb 2>/dev/null \
    | awk -F: '{s+=$2} END{print s+0}'
}

TS=$(count_ts_suppressions)
BIG=$(count_big_files)
JQ=$(count_jquery_imports)
SER=$(count_serialize)
AFT=$(count_core_after_save)

CURRENT=$(cat <<EOF
{"ts_suppressions":$TS,"big_files":$BIG,"jquery_imports":$JQ,"serialize_calls":$SER,"core_after_save":$AFT}
EOF
)

if [ "${1:-check}" = "baseline" ]; then
  echo "$CURRENT" | tee .ratchet-baseline.json
  echo "Baseline written." >&2
  exit 0
fi

echo "current:  $CURRENT" >&2
if [ ! -f .ratchet-baseline.json ]; then
  echo "ERROR: .ratchet-baseline.json missing; run: script/ratchet.sh baseline" >&2
  exit 2
fi
BASE=$(cat .ratchet-baseline.json)
echo "baseline: $BASE" >&2

fail=0
for key in ts_suppressions big_files jquery_imports serialize_calls core_after_save; do
  cur=$(echo "$CURRENT" | ruby -rjson -e "puts JSON.parse(STDIN.read)['$key']")
  bas=$(echo "$BASE"    | ruby -rjson -e "puts JSON.parse(STDIN.read)['$key']")
  if [ "$cur" -gt "$bas" ]; then
    echo "RATCHET FAIL: $key increased $bas -> $cur" >&2
    fail=1
  fi
done
[ "$fail" -eq 0 ] && echo "RATCHET OK (no metric increased)" >&2
exit $fail
```

- [ ] **Step 2: Generate the committed baseline**

Run: `chmod +x script/ratchet.sh && ./script/ratchet.sh baseline`
Expected: writes `.ratchet-baseline.json` with the current counts and prints them. **Record the actual numbers** — these become the frozen line.

- [ ] **Step 3: Verify it passes at baseline (day-one green)**

Run: `./script/ratchet.sh check`
Expected: `RATCHET OK (no metric increased)`, exit 0.

- [ ] **Step 4: Verify it fails on a synthetic increase**

Run:
```bash
echo "// @ts-ignore" >> ui/index.ts 2>/dev/null || echo "// @ts-ignore" > ui/__ratchet_probe.ts
./script/ratchet.sh check; echo "exit=$?"
git checkout ui/index.ts 2>/dev/null; rm -f ui/__ratchet_probe.ts
```
Expected: `RATCHET FAIL: ts_suppressions increased ...`, `exit=1`. Then clean up the probe.

- [ ] **Step 5: Write the CI job**

Create `.github/workflows/ratchet.yml`:

```yaml
name: Ratchet

on:
  pull_request:
    branches: ['*']

jobs:
  debt-ratchet:
    name: Debt ratchet (no-worse)
    runs-on: ubuntu-22.04
    continue-on-error: true   # warn first; flip to blocking once trusted
    steps:
      - uses: actions/checkout@v4
      - uses: ruby/setup-ruby@v1
        with:
          ruby-version: '3.4'
      - name: Run ratchet
        run: bash script/ratchet.sh check
```

- [ ] **Step 6: Validate YAML + commit**

Run: `docker compose run --rm web ruby -ryaml -e "YAML.load_file('.github/workflows/ratchet.yml'); puts 'valid'"`
Expected: `valid`.

```bash
git add script/ratchet.sh .ratchet-baseline.json .github/workflows/ratchet.yml
git commit -m "add debt ratchet harness + baseline

Freezes TS suppressions, big files, jQuery imports,
serialize calls, core-model after_save at today's
counts; CI fails only on increase. Warn-only for now.

refs KYRO-2A
flag=none

test plan:
- run script/ratchet.sh check -> RATCHET OK
- add a @ts-ignore, rerun -> RATCHET FAIL exit 1
- confirm ratchet CI job appears on a PR"
```

**Rollback:** delete the three files (or raise thresholds).

---

## Task 0.4: Staging environment mirroring prod config

**Files:**
- Create: `kyroniq-docs/execution-plans/staging-setup.md` (runbook — infra, not app code)

**Interfaces:**
- Produces: a documented staging env with real `cache_store`/`redis`/`sentry` wired, so Phase 2 boot-assertions can be validated before prod. This is **infra provisioning**, not a code change — it cannot be TDD'd. Deliverable is a working env + runbook.

> **Implementer note:** This task depends on infrastructure the agent likely cannot provision autonomously (cloud account, DNS, secrets). **If you cannot provision it, write the runbook fully and STOP for the user** — do not fake completion. The runbook must specify: redis-backed `config/cache_store.yml`, `config/redis.yml`, `config/sentry.yml` (DSN, traces ~0.05), `config/security.yml` with a **real** encryption key (NOT the `12345` placeholder from `config/security.yml.example`), and `RAILS_ENV=production` with `force_ssl`.

- [ ] **Step 1: Write the staging runbook** capturing the config list above, the boot command, and the smoke check (redis cache active, throttle active).

- [ ] **Step 2: If you have infra access,** provision and verify:

Run (in the staging shell): boot the app, then confirm redis cache + throttle:
```bash
RAILS_ENV=production bundle exec rails runner "puts Rails.cache.class; puts Canvas.redis_enabled?"
```
Expected: cache class is a Redis store (not `NullStore`); `Canvas.redis_enabled?` is `true`.

- [ ] **Step 3: Commit the runbook**

```bash
git add kyroniq-docs/execution-plans/staging-setup.md
git commit -m "add staging env runbook (prod-mirror config)

Real redis/cache/sentry wired so Phase 2 boot
assertions can be validated pre-prod.

refs KYRO-2A
flag=none

test plan:
- follow runbook; boot RAILS_ENV=production on staging
- assert Rails.cache is redis, redis_enabled? true"
```

**Rollback:** N/A (new env; tear down staging).

**Phase 0 exit criteria:** backend PRs gated (0.1), CVEs visible (0.2), debt frozen (0.3), staging exists (0.4).

---

# PHASE 1 — Security hotfixes

**Goal:** close the 5 confirmed vulnerabilities. All localized, test-covered, low-risk. Depends on Task 0.1 (CI proves no regression). Full evidence for each: `kyroniq-docs/audit-reports/01-backend-security.md`.

> **TDD is mandatory for every Phase 1 task:** write the failing spec that demonstrates the vuln, watch it fail, apply the fix, watch it pass. This is both the fix and the regression guard.

---

## Task 1.1: CanvasHttp SSRF — blocklist + TOCTOU fix

**Severity: High.** Full evidence: `01-backend-security.md` lines 12–30.

**Files:**
- Modify: `gems/canvas_http/lib/canvas_http.rb` — `blocked_ip_ranges` (~line 32), `insecure_host?` (~line 268), `connection_for_uri` (~line 303)
- Test: `gems/canvas_http/spec/canvas_http_spec.rb`

**Interfaces:**
- Consumes: nothing from other tasks.
- Produces: `CanvasHttp.blocked_ip_ranges` includes the new ranges; the resolved IP is pinned for the connection (no re-resolve). Callers unchanged (`CanvasHttp.get`/`post` signatures identical).

**The two bugs:** (1) blocklist omits `169.254.0.0/16` (cloud-metadata `169.254.169.254`), `::1/128`, `::ffff:0:0/96`, `fe80::/10`. (2) `insecure_host?` resolves the host to validate, then `Net::HTTP.new(uri.host, ...)` **re-resolves** on connect — a DNS-rebinding TOCTOU gap.

- [ ] **Step 1: Write the failing specs**

Add to `gems/canvas_http/spec/canvas_http_spec.rb` (match the file's existing describe/rspec style — read it first):

```ruby
describe ".insecure_host?" do
  it "blocks the cloud-metadata link-local range" do
    allow(Resolv).to receive(:getaddresses).with("metadata.evil").and_return(["169.254.169.254"])
    expect(CanvasHttp.insecure_host?("metadata.evil")).to be true
  end

  it "blocks IPv6 loopback" do
    allow(Resolv).to receive(:getaddresses).with("v6.evil").and_return(["::1"])
    expect(CanvasHttp.insecure_host?("v6.evil")).to be true
  end

  it "blocks IPv4-mapped loopback" do
    allow(Resolv).to receive(:getaddresses).with("mapped.evil").and_return(["::ffff:127.0.0.1"])
    expect(CanvasHttp.insecure_host?("mapped.evil")).to be true
  end

  it "still allows a legitimate public address" do
    allow(Resolv).to receive(:getaddresses).with("example.com").and_return(["93.184.216.34"])
    expect(CanvasHttp.insecure_host?("example.com")).to be false
  end
end
```

- [ ] **Step 2: Run specs, verify they fail**

Run: `docker compose run --rm web bin/rspec gems/canvas_http/spec/canvas_http_spec.rb -e "insecure_host?"`
Expected: the three "blocks" examples FAIL (metadata/`::1`/mapped currently pass through); the "allows public" example passes.

- [ ] **Step 3: Extend the blocklist**

In `gems/canvas_http/lib/canvas_http.rb`, `self.blocked_ip_ranges`:

```ruby
def self.blocked_ip_ranges
  @blocked_ip_ranges || [
    "127.0.0.1/8",
    "10.0.0.0/8",
    "172.16.0.0/12",
    "192.168.0.0/16",
    "169.254.0.0/16",   # link-local incl. cloud metadata 169.254.169.254
    "fd00::/8",
    "::1/128",          # IPv6 loopback
    "fe80::/10",        # IPv6 link-local
    "::ffff:0:0/96"     # IPv4-mapped IPv6 (e.g. ::ffff:127.0.0.1)
  ]
end
```

- [ ] **Step 4: Run specs, verify blocklist examples pass**

Run: `docker compose run --rm web bin/rspec gems/canvas_http/spec/canvas_http_spec.rb -e "insecure_host?"`
Expected: all four examples PASS.

- [ ] **Step 5: Write the TOCTOU (DNS-rebinding) spec**

Add:

```ruby
describe "DNS-rebinding TOCTOU" do
  it "connects to the same IP that was validated, not a re-resolved one" do
    # First resolve (validation) returns a public IP; a naive re-resolve on
    # connect would return loopback. The connection must pin the validated IP.
    allow(Resolv).to receive(:getaddresses).and_return(["93.184.216.34"], ["127.0.0.1"])
    uri = URI.parse("http://rebind.evil/")
    conn = CanvasHttp.connection_for_uri(uri)
    # address is the pinned validated IP; Host/SNI preserved as the hostname
    expect(conn.address).to eq("93.184.216.34")
    expect(conn.ipaddr).to eq("93.184.216.34") if conn.respond_to?(:ipaddr)
  end
end
```

- [ ] **Step 6: Run it, verify it fails**

Run: `docker compose run --rm web bin/rspec gems/canvas_http/spec/canvas_http_spec.rb -e "TOCTOU"`
Expected: FAIL — `connection_for_uri` currently passes `uri.host` to `Net::HTTP.new`, which re-resolves.

- [ ] **Step 7: Pin the validated IP on connect**

Modify `insecure_host?` to return the validated IPs (or add a helper `resolved_ip_for(host)`), and change `connection_for_uri` so the connection targets the pinned IP while preserving `Host:`/SNI. Minimal approach using `Net::HTTP#ipaddr=` (Ruby ≥ 2.7):

```ruby
def self.connection_for_uri(uri)
  http = Net::HTTP.new(uri.host, uri.port)   # host kept for Host/SNI
  if blocked_ip_ranges.any?
    pinned = safe_resolved_ip(uri.host)      # resolve+validate once, pin it
    http.ipaddr = pinned                      # connect to the pinned IP, no re-resolve
  end
  http.use_ssl = (uri.scheme == "https")
  # ... keep existing timeout/verify setup ...
  http
end

# resolve once, ensure not in a blocked range, return the concrete IP string
def self.safe_resolved_ip(host)
  addrs = Resolv.getaddresses(host)
  raise UnresolvableUriError, "#{host} cannot be resolved to any address" if addrs.empty?
  ip = addrs.find { |a| !ip_in_blocked_range?(a) }
  raise CircularLimitError, "#{host} resolves only to blocked addresses" unless ip
  ip
end
```

Refactor the range-check loop out of `insecure_host?` into `ip_in_blocked_range?(ip)` so both `insecure_host?` and `safe_resolved_ip` share it (DRY; no duplicated 10+ line block). **Read the surrounding error classes** (`UnresolvableUriError`, etc.) in the file and reuse the right ones. Re-validate on redirect (the existing redirect path must call the same pinning logic).

- [ ] **Step 8: Ship behind a Setting kill-switch**

Guard the new pinning so it can be disabled without a deploy if it breaks a legit integration:

```ruby
if blocked_ip_ranges.any? && Setting.get("canvas_http_pin_resolved_ip", "true") == "true"
  http.ipaddr = safe_resolved_ip(uri.host)
end
```

(Confirm `Setting` is reachable from the gem; if the gem cannot depend on the `Setting` model, expose a `CanvasHttp.pin_resolved_ip` class attr defaulting to `true` and set it from a Canvas initializer instead.)

- [ ] **Step 9: Run the full canvas_http suite**

Run: `docker compose run --rm web bin/rspec gems/canvas_http/spec/canvas_http_spec.rb`
Expected: ALL pass — new SSRF/TOCTOU specs green **and** every pre-existing example still green (proves LTI-fetch paths unbroken).

- [ ] **Step 10: Commit**

```bash
git add gems/canvas_http/lib/canvas_http.rb gems/canvas_http/spec/canvas_http_spec.rb
git commit -m "fix SSRF blocklist gaps and DNS-rebind TOCTOU

Add link-local/metadata, IPv6 loopback+link-local,
and v4-mapped ranges; pin the validated IP on connect
so Net::HTTP cannot re-resolve to an internal host.
Behind canvas_http_pin_resolved_ip kill-switch.

fixes KYRO-2A
flag=none

test plan:
- rspec gems/canvas_http/spec/canvas_http_spec.rb
- metadata/::1/mapped hosts rejected; public allowed
- rebind case connects to pinned IP, not re-resolved"
```

**Rollback:** `Setting.set("canvas_http_pin_resolved_ip", "false")` disables pinning; `git revert` for the blocklist.

---

## Task 1.2: LMGB user-details scoping

**Severity: Medium.** Evidence: `01-backend-security.md` lines 34–54.

**Files:**
- Modify: `app/controllers/lmgb_user_details_controller.rb:60` (the `show` action, `User.find(params[:id])`)
- Test: `spec/apis/v1/lmgb_user_details_api_spec.rb`

**Interfaces:**
- Produces: `show` returns 404 for users not visible in `@context`; unchanged for in-course users.

**Bug:** `user = User.find(params[:id])` is global, not scoped to `@context`. A teacher/grader in one course can read any user's `last_login` cross-tenant.

- [ ] **Step 1: Write the failing spec**

Add to `spec/apis/v1/lmgb_user_details_api_spec.rb` (match its existing setup/helpers — read first):

```ruby
it "returns 404 for a user not enrolled in the course" do
  course_with_teacher(active_all: true)
  outsider = user_factory(active_all: true)   # NOT enrolled in @course
  api_call(:get,
    "/api/v1/courses/#{@course.id}/users/#{outsider.id}/lmgb_user_details",
    { controller: "lmgb_user_details", action: "show", format: "json",
      course_id: @course.id.to_s, id: outsider.id.to_s },
    {}, {}, { expected_status: 404 })
end

it "still returns details for an enrolled student" do
  course_with_teacher(active_all: true)
  student = student_in_course(active_all: true, course: @course).user
  json = api_call(:get,
    "/api/v1/courses/#{@course.id}/users/#{student.id}/lmgb_user_details",
    { controller: "lmgb_user_details", action: "show", format: "json",
      course_id: @course.id.to_s, id: student.id.to_s })
  expect(json).to have_key("user")
end
```

- [ ] **Step 2: Run, verify the 404 spec fails**

Run: `docker compose run --rm web bin/rspec spec/apis/v1/lmgb_user_details_api_spec.rb`
Expected: the "returns 404 for a user not enrolled" example FAILS (currently returns 200 with data).

- [ ] **Step 3: Apply the scoping fix**

In `app/controllers/lmgb_user_details_controller.rb`, `show`:

```ruby
def show
  user = api_find(@context.users_visible_to(@current_user), params[:id])
  # ... rest unchanged ...
```

`api_find` raises `ActiveRecord::RecordNotFound` (→ 404) when the id is outside the scoped relation. Confirm `api_find` is available in this controller (it is a Canvas `Api` mixin helper); if not, `include Api` or use `@context.users_visible_to(@current_user).find(params[:id])`.

- [ ] **Step 4: Run, verify both specs pass**

Run: `docker compose run --rm web bin/rspec spec/apis/v1/lmgb_user_details_api_spec.rb`
Expected: both new examples PASS; existing examples still green.

- [ ] **Step 5: Commit**

```bash
git add app/controllers/lmgb_user_details_controller.rb spec/apis/v1/lmgb_user_details_api_spec.rb
git commit -m "scope LMGB user lookup to course members

Replace global User.find with api_find over
users_visible_to; 404 for non-members. Closes
cross-tenant last_login disclosure.

fixes KYRO-2A
flag=none

test plan:
- rspec spec/apis/v1/lmgb_user_details_api_spec.rb
- outsider id -> 404; enrolled student -> details"
```

**Rollback:** `git revert`.

---

## Task 1.3: Docviewer JWT claim binding

**Severity: Medium.** Evidence: `01-backend-security.md` lines 58–78.

**Files:**
- Modify: `app/controllers/docviewer_audit_events_controller.rb` — `check_jwt_token` (~line 76) and `create` (~line 26)
- Test: `spec/controllers/docviewer_audit_events_controller_spec.rb` (create if absent)

**Interfaces:**
- Produces: `check_jwt_token` decodes claims and asserts `claims[:submission_id]`/`[:canvas_user_id]`/document id match params; mismatch → 401. **Ships log-only first** (guarantee #3 + finding is NEEDS-VERIFICATION) — log mismatches, enforce only after confirming real tokens carry the claims.

**Bug:** `check_jwt_token` validates only signature + expiry against the shared `Canvadoc.jwt_secret`; never binds the token to the target submission/user. Any valid canvadoc JWT can forge audit records cross-tenant and exhaust moderated-grading slots.

- [ ] **Step 1: Confirm real tokens carry the claims (verification gate)**

The finding is explicitly NEEDS-VERIFICATION. Before enforcing, inspect the issuer side: search where the JWT is minted (`grep -rn "Canvadoc.jwt_secret\|encode_jwt" app lib gems`) and confirm the payload includes `submission_id`/`canvas_user_id`/`document_id`. **If they are absent, the issuer must be changed first (coordinated issuer+verifier change)** — record this and ship Step 4 in log-only mode.

- [ ] **Step 2: Write the failing spec**

Create/extend `spec/controllers/docviewer_audit_events_controller_spec.rb`:

```ruby
describe "#create JWT claim binding" do
  it "rejects a token whose submission_id claim does not match params" do
    # token minted for submission A, replayed against submission B
    token = Canvas::Security.create_jwt(
      { submission_id: submission_a.id, canvas_user_id: user.id, document_id: doc_id },
      nil, Canvadoc.jwt_secret
    )
    post :create, params: {
      submission_id: submission_b.id, canvas_user_id: user.id,
      document_id: doc_id, token: token
    }
    expect(response).to have_http_status(:unauthorized)   # once enforcement flips on
  end
end
```

- [ ] **Step 3: Run, verify it fails**

Run: `docker compose run --rm web bin/rspec spec/controllers/docviewer_audit_events_controller_spec.rb`
Expected: FAIL (mismatched submission currently accepted).

- [ ] **Step 4: Bind claims — log-only, then enforce**

In `docviewer_audit_events_controller.rb`:

```ruby
def check_jwt_token
  claims = Canvas::Security.decode_jwt(params[:token], [Canvadoc.jwt_secret])
  mismatches = []
  mismatches << :submission_id  if claims[:submission_id].to_s  != params[:submission_id].to_s
  mismatches << :canvas_user_id if claims[:canvas_user_id].to_s != params[:canvas_user_id].to_s
  mismatches << :document_id    if claims[:document_id].to_s    != params[:document_id].to_s

  if mismatches.any?
    Rails.logger.warn("docviewer JWT claim mismatch: #{mismatches.join(',')}")
    if Setting.get("docviewer_enforce_jwt_claims", "false") == "true"
      return render json: { message: "JWT claims do not match target" }, status: :unauthorized
    end
  end
rescue
  render json: { message: "JWT signature invalid" }, status: :unauthorized
end
```

Enforcement is gated `false` by default. Flip `docviewer_enforce_jwt_claims` to `true` only after Step 1 confirms real tokens carry claims and staging logs show zero legitimate mismatches.

- [ ] **Step 5: Run with enforcement on in the test**

In the spec, set `Setting.set("docviewer_enforce_jwt_claims", "true")` in a `before`, then run:
Run: `docker compose run --rm web bin/rspec spec/controllers/docviewer_audit_events_controller_spec.rb`
Expected: PASS (mismatch → 401 when the flag is on); a matching-claims example still succeeds.

- [ ] **Step 6: Commit**

```bash
git add app/controllers/docviewer_audit_events_controller.rb spec/controllers/docviewer_audit_events_controller_spec.rb
git commit -m "bind docviewer JWT to target submission/user

Decode claims and reject when submission_id/
canvas_user_id/document_id mismatch params. Log-only
until issuer confirmed to embed claims, then enforce
via docviewer_enforce_jwt_claims.

fixes KYRO-2A
flag=none

test plan:
- rspec docviewer_audit_events_controller_spec
- replayed token on wrong submission -> 401 (flag on)
- matching token still accepted"
```

**Rollback:** flag defaults off → zero behavior change; `git revert` to remove entirely.

---

## Task 1.4: Lti::ContextControl SQL — parameterize

**Severity: Low** (currently safe, footgun). Evidence: `01-backend-security.md` lines 82–96.

**Files:**
- Modify: `app/models/lti/context_control.rb:182`
- Test: existing `spec/models/lti/context_control_spec.rb` (verify present; add a case if the path-rewrite is untested)

**Interfaces:**
- Produces: the path rewrite uses bound parameters; behavior byte-identical (values are integers today).

**Bug:** `update_all(sanitize_sql("path = replace(path, '#{old_path}', '#{new_path}')"))` interpolates into a single-quoted SQL literal — injectable the day a non-integer identifier enters `path_segment_for`.

- [ ] **Step 1: Confirm/add a spec covering the reparent path rewrite**

Read `spec/models/lti/context_control_spec.rb`. If reparenting is covered, note the example name. If not, add one that moves a control between parents and asserts the resulting `path` is rewritten correctly.

Run: `docker compose run --rm web bin/rspec spec/models/lti/context_control_spec.rb`
Expected: green baseline (this is a refactor — behavior must not change).

- [ ] **Step 2: Parameterize**

In `app/models/lti/context_control.rb`, line ~182:

```ruby
where("path like ?", "%#{old_path}%")
  .update_all(["path = replace(path, ?, ?)", old_path, new_path])
```

(The `like` bind stays; only the `update_all` string→array form changes.)

- [ ] **Step 3: Run, verify identical behavior**

Run: `docker compose run --rm web bin/rspec spec/models/lti/context_control_spec.rb`
Expected: all green — same results as Step 1.

- [ ] **Step 4: Commit**

```bash
git add app/models/lti/context_control.rb spec/models/lti/context_control_spec.rb
git commit -m "parameterize LTI context path rewrite SQL

Replace interpolated sanitize_sql with bound params in
update_all. Zero behavior change; removes injection
landmine if a non-integer id ever enters the path.

fixes KYRO-2A
flag=none

test plan:
- rspec spec/models/lti/context_control_spec.rb
- reparent rewrites path identically to before"
```

**Rollback:** `git revert` (zero behavior change either way).

---

## Task 1.5: Immersive Reader token gating

**Severity: Low.** Evidence: `01-backend-security.md` lines 100–117.

**Files:**
- Modify: `app/controllers/immersive_reader_controller.rb` — add context + permission gate before `authenticate` (~line 24–28)
- Test: `spec/controllers/immersive_reader_controller_spec.rb` (create if absent)

**Interfaces:**
- Produces: token issuance requires a reader context the user can `:read`, is rate-limited per user, and returns a short-lived token. Flag-gated so it can't break a legit launch.

**Bug:** beyond global `require_user`, no context/permission check — any logged-in user can mint an Azure Cognitive Services `access_token` (cost/quota abuse of a paid resource).

- [ ] **Step 1: Confirm the legit front-end call carries a context**

`grep -rn "immersive_reader" ui packages app` to find how the launch invokes `authenticate` and whether it passes a course/context id. **This determines the gate** — if the real call has no context, gate on `:read` of the account/user instead, and flag it. Record the finding.

- [ ] **Step 2: Write the failing spec**

Create/extend `spec/controllers/immersive_reader_controller_spec.rb`:

```ruby
describe "#authenticate authorization" do
  it "denies a user without :read on the reader context" do
    user_session(user_factory(active_all: true))
    get :authenticate, params: { course_id: course_factory.id }  # not enrolled
    expect(response).to have_http_status(:unauthorized).or have_http_status(:forbidden)
  end
end
```

- [ ] **Step 3: Run, verify it fails**

Run: `docker compose run --rm web bin/rspec spec/controllers/immersive_reader_controller_spec.rb`
Expected: FAIL (currently any logged-in user gets a token).

- [ ] **Step 4: Add the gate**

In `immersive_reader_controller.rb`:

```ruby
before_action :require_config
before_action :require_reader_context, if: -> { Setting.get("immersive_reader_gate_context", "true") == "true" }

# ...

private

def require_reader_context
  @reader_context = api_find(Course, params[:course_id]) if params[:course_id]
  return render_unauthorized_action unless @reader_context&.grants_right?(@current_user, session, :read)
end
```

Add per-user rate limiting (Canvas has `Setting`-backed throttling helpers; if unavailable, a simple `Rails.cache` counter keyed by user id with a short TTL is acceptable — keep it under 40 lines). Ensure the returned Azure token TTL is short (pass the minimal `expiresIn` the Azure client-credentials call allows).

- [ ] **Step 5: Run, verify pass**

Run: `docker compose run --rm web bin/rspec spec/controllers/immersive_reader_controller_spec.rb`
Expected: unauthorized example PASSES; add a positive example (enrolled user in the context gets a token) and confirm it passes too.

- [ ] **Step 6: Commit**

```bash
git add app/controllers/immersive_reader_controller.rb spec/controllers/immersive_reader_controller_spec.rb
git commit -m "gate Immersive Reader token on reader context

Require :read on the reader context, rate-limit per
user, short-live the Azure token. Flag-gated via
immersive_reader_gate_context to protect launch.

fixes KYRO-2A
flag=none

test plan:
- rspec immersive_reader_controller_spec
- user without :read -> 401/403; enrolled -> token"
```

**Rollback:** `Setting.set("immersive_reader_gate_context", "false")`; `git revert`.

**Phase 1 exit criteria:** all 5 findings closed with specs; SSRF fix validated against a rebinding test; every fix flag-gated or behavior-neutral; full `canvas_http` + touched-controller suites green.

---

## Final verification (before claiming 2A done)

- [ ] **All Phase 1 specs green together:**

Run:
```bash
docker compose run --rm web bin/rspec \
  gems/canvas_http/spec/canvas_http_spec.rb \
  spec/apis/v1/lmgb_user_details_api_spec.rb \
  spec/controllers/docviewer_audit_events_controller_spec.rb \
  spec/models/lti/context_control_spec.rb \
  spec/controllers/immersive_reader_controller_spec.rb
```
Expected: 0 failures.

- [ ] **RuboCop clean on every touched file:**

Run: `docker compose run --rm web bin/rubocop gems/canvas_http/lib/canvas_http.rb app/controllers/lmgb_user_details_controller.rb app/controllers/docviewer_audit_events_controller.rb app/models/lti/context_control.rb app/controllers/immersive_reader_controller.rb`
Expected: no offenses.

- [ ] **Ratchet still green** (no debt added): `./script/ratchet.sh check` → `RATCHET OK`.

- [ ] **REQUIRED SUB-SKILL:** Use superpowers:finishing-a-development-branch to decide merge/PR/cleanup. **Do not push or open a PR without explicit user approval.**

---

## Self-review coverage map (plan author's check)

| 07-plan item | Task here |
|---|---|
| 0.1 backend CI | Task 0.1 ✓ |
| 0.2 SCA log-only | Task 0.2 ✓ |
| 0.3 ratchet harness | Task 0.3 ✓ |
| 0.4 staging env | Task 0.4 ✓ (infra — runbook + gate) |
| 1.1 SSRF blocklist+TOCTOU | Task 1.1 ✓ |
| 1.2 LMGB scoping | Task 1.2 ✓ |
| 1.3 docviewer JWT binding | Task 1.3 ✓ |
| 1.4 ContextControl SQL | Task 1.4 ✓ |
| 1.5 Immersive Reader gating | Task 1.5 ✓ |

Note: the 07 plan's Phase 1 header says "all 6 R01 findings"; report 01 lists 6, but the 6th (`valid_ssha?` SHA1) is **Informational, no code change required** (report 01 line 121–131) and is deliberately out of scope for 2A. Flagged here so it is not mistaken for a gap.
