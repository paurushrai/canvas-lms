# 07 — Implementation Plan (Phased, Non-Breaking)

**Companion to reports 00–06.** This plan sequences every remediation into phases and modular sub-tasks, ordered by leverage and dependency. The overriding constraint: **no phase may break a current workflow, feature, or API contract.**

## Non-breaking guarantees (apply to every task)

1. **Additive before subtractive.** Add the new path, dual-run, verify parity, *then* remove the old. Never delete before the replacement is proven.
2. **Feature-flag risky runtime changes.** Canvas already has a feature-flag system (`config/feature_flags/`, `lib/feature.rb`) and DB-backed `Setting.get`. Every behavior change ships behind a flag defaulting to current behavior.
3. **Warn-then-enforce for all gates.** New lint rules, CI checks, and boot assertions land in `warn`/log-only mode first; flip to `error`/fail only after the existing backlog is at zero.
4. **Ratchet, don't retrofit.** For debt at scale (TS suppressions, god files, jQuery), freeze the count going forward; burn down opportunistically. No big-bang rewrites.
5. **Upstream-first for vendored code.** Before touching `gems/`, `packages/`, or vendored forks, check if upstream Instructure already fixed it and cherry-pick. Preserves rebase-ability (see report 05 governing principle).
6. **Every task carries a rollback.** Config flag off, revert commit, or `git revert` — stated per task.
7. **Verification is mandatory.** No task is "done" until its stated check passes with evidence.

---

## Phase 0 — Safety net & guardrails (foundation)

**Goal:** Build the ability to change anything safely. Nothing here alters product behavior. **Blocks all later phases.**

| # | Sub-task | Non-breaking strategy | Verify | Effort | Rollback |
|---|---|---|---|---|---|
| 0.1 | **Backend CI in the fork** — GH Actions running `bin/rspec` (sharded) + `bin/rubocop` on changed paths, services postgres+redis. Crib topology from `docker-compose.new-jenkins.yml`. | Pure addition; runs alongside existing frontend.yml. Start `continue-on-error: true`, flip to required once green. | PR shows rspec + rubocop jobs passing on a no-op change. | M | Delete workflow file. |
| 0.2 | **SCA scanning (log-only)** — add `osv-scanner` (covers Ruby+JS lockfiles) as a non-blocking CI job. | Report-only; does not fail builds. | Job produces a CVE inventory artifact. | S | Delete job. |
| 0.3 | **Ratchet harness** — a script + CI job that counts baseline metrics (TS suppressions, files ≥1000 lines, `jquery`/`@canvas/backbone` imports, `serialize` calls, `after_save` on core models) and fails only if a count *increases* vs the committed baseline. | Baseline = today's numbers, so it passes on day one. Enforces "no worse," never "must fix." | CI green at baseline; a test PR adding a suppression fails. | M | Set threshold to infinity / remove job. |
| 0.4 | **Staging environment mirroring prod config** — real cache_store/redis/sentry wired, so Phase 2 assertions can be validated before prod. | New env; no existing env touched. | Staging boots with redis cache + throttle active. | M | N/A (new env). |

**Exit criteria:** backend PRs are gated, debt counts are frozen, CVEs are visible, a staging env exists to validate infra changes.

---

## Phase 1 — Security hotfixes (highest leverage, low effort)

**Goal:** Close confirmed vulnerabilities. All are localized, test-covered, low-risk. Depends on **0.1** (CI to prove no regression).

| # | Sub-task | Source | Non-breaking strategy | Verify | Effort |
|---|---|---|---|---|---|
| 1.1 | **CanvasHttp SSRF — blocklist + TOCTOU fix.** Add `169.254.0.0/16`, `::1/128`, `::ffff:0:0/96`, `fe80::/10`; resolve host once, pin the checked IP for the connection, preserve Host/SNI, re-validate on redirect. | R01 High | Pure hardening — legitimate external URLs still resolve. Add specs for each blocked range + a rebinding case. Ship behind `Setting` kill-switch initially. | New rspec asserts metadata IP + rebind are rejected; existing LTI-fetch specs still pass. | M |
| 1.2 | **LMGB user-details scoping.** Replace `User.find(params[:id])` with `api_find(@context.users_visible_to(@current_user), params[:id])`; 404 non-members in the grader branch too. | R01 Med | Teachers only ever needed in-course users — no legitimate flow breaks. | Cross-course lookup returns 404; in-course lookup unchanged (spec). | S |
| 1.3 | **Docviewer JWT claim binding.** Assert `claims[:submission_id]`/`[:canvas_user_id]`/doc id match params; reject mismatch. Requires issuer to embed claims. | R01 Med | Coordinated issuer+verifier change; ship verifier in permissive log-only mode first, confirm real tokens carry claims, then enforce. | Log shows 100% of real tokens carry matching claims before enforcement flips on. | M |
| 1.4 | **Lti::ContextControl SQL — parameterize.** `update_all(["path = replace(path, ?, ?)", old_path, new_path])`. | R01 Low | Zero behavior change (values are integers today). | Existing context-control specs pass. | S |
| 1.5 | **Immersive Reader token gating.** Require reader context + `grants_right?(:read)`, rate-limit per user, short-live token. | R01 Low | Confirm the front-end launch carries a context before enforcing; flag-gated. | Token issuance requires context; reader still launches in-course. | S |

**Exit criteria:** all 6 R01 findings closed with specs; SSRF fix validated against a rebinding test.

---

## Phase 2 — Fail-open config hardening + observability

**Goal:** Stop the app from silently degrading. This is the **biggest ops-risk reducer** (report 06). Depends on **0.4** (staging to validate).

| # | Sub-task | Source | Non-breaking strategy | Verify | Effort |
|---|---|---|---|---|---|
| 2.1 | **Production boot-time config assertions.** On `RAILS_ENV=production`, fail (or loud-warn) if resolved cache store is `NullStore`, Redis is unconfigured, or `security.yml` holds the `12345`/placeholder keys. | R06 Med ×3 | Assertion runs only in production; dev/test unaffected. Ship as **warn** first (one deploy), then flip to **fail** once staging + prod logs are clean. Explicit `ALLOW_NULL_CACHE=1` escape hatch. | Staging with missing redis.yml fails boot with a clear message; with config present, boots clean. | M |
| 2.2 | **Observability baseline.** Wire `sentry.yml` (DSN + traces ~0.05), `statsd.yml` → Datadog agent, JSON/syslog log shipping. | R06 Med | All instrumentation code already exists — pure config. Sample rates low to control cost. | Errors appear in Sentry; RequestThrottle/job/cache metrics flow to Datadog from staging. | S–M |
| 2.3 | **Edge rate-limit layer.** Cloudflare/ALB volumetric throttle in front of RequestThrottle, allowlisting known LTI/API tokens. | R06 Med | Additive edge layer; app-layer throttle unchanged. Start in monitor mode. | Synthetic flood is shed at the edge; legit LTI traffic unaffected. | M |
| 2.4 | **Session cookie `secure: true`** in the real `session_store.yml`; keep `force_ssl`. | R06 Low | One-line; only affects plain-HTTP prod-mode testing (acceptable). | Cookie carries Secure flag in staging. | S |

**Exit criteria:** a misconfigured prod deploy fails fast instead of degrading; errors/metrics/logs are flowing.

---

## Phase 3 — Dependency security & critical upgrades

**Goal:** Restore the patch stream on the runtime and the highest-risk packages. Depends on **0.2** (SCA visibility) and **0.1** (CI).

| # | Sub-task | Source | Non-breaking strategy | Verify | Effort |
|---|---|---|---|---|---|
| 3.1 | **Renovate `config:recommended`** — grouped, rate-limited PRs. | R05 High | PRs only; nothing auto-merges. | Renovate opens grouped update PRs. | S |
| 3.2 | **Pin mutable git refs** in Gemfile to explicit SHAs (stackprof, soap4r-ng, rspecq, graphael). | R05 High | Pins current resolved SHA — zero version change. | `bundle install` resolves identically; Gemfile.lock unchanged. | S |
| 3.3 | **Node 20 → 22 LTS** in Dockerfile + `engines`. | R05 High | Rebuild + full CI (rspack, vitest) on 22 in a branch before merge. Staging soak. | Build + all tests green on Node 22 in staging. | M |
| 3.4 | **Digest-pin the Docker base image** in `build/Dockerfile.template`; Renovate refreshes. | R05 Low | Pins current image — no runtime change. | Build uses `@sha256`; image identical. | S |
| 3.5 | **Delete unused abandoned gems** (CAS, WebEx, Adobe Connect, VeriCite, soap4r) — *only after* confirming your integration matrix doesn't use them. | R05 Med | Subtractive — gated on a written "we don't use X" confirmation per gem. Remove gem + plugin together, run full suite. | Suite green with gems removed; features confirmed unused. | M |
| 3.6 | **TinyMCE 5 → 7 (canvas-rce rework).** | R05 Critical | **Largest Phase-3 item — treat as its own mini-project.** Dual-path behind a feature flag: new editor for opt-in accounts, old editor default. DOMPurify parity testing (ties to 4.2) on RCE output. Migrate account-by-account. Note GPLv2+/commercial license change — legal check. | Flagged accounts edit/save content with no markup regression; snapshot tests on RCE output. | XL |

**Exit criteria:** Node on LTS, supply chain reproducible + monitored, TinyMCE migration underway behind a flag.

---

## Phase 4 — Frontend regression control (ratchets active)

**Goal:** Make the modern frontend the only path new code can take. Mostly S-effort gates; **0.3** harness already froze the counts.

| # | Sub-task | Source | Non-breaking strategy | Verify | Effort |
|---|---|---|---|---|---|
| 4.1 | **Promote ~10 oxlint correctness rules to `error`** (`exhaustive-deps`, `jsx-key`, `no-unsafe-optional-chaining`), run `--deny-warnings` on changed files only (`--since`). | R04 High | Changed-files scope means existing violations don't block unrelated PRs. | A PR introducing a violation fails; unrelated PRs pass. | S |
| 4.2 | **Sanctioned `<UserContent>` DOMPurify component.** Single wrapper; oxlint bans raw `dangerouslySetInnerHTML` outside it. | R04 Critical / R01 | Add the component + migrate the riskiest ~5 sinks first; ban rule in warn mode until existing 162 sites are migrated or allowlisted. DOMPurify config matched to TinyMCE-allowed markup (coordinate with 3.6). | New injection sites must use the component; RCE content renders unchanged (snapshot). | M |
| 4.3 | **Data-fetching + state standard declared.** react-query + `doFetchApi`/`graphql-request` sanctioned; zustand for client state. Lint-freeze new Apollo / raw-axios / redux-saga imports. | R04 High ×2 | Freeze only — 381 Apollo + 144 redux files keep working untouched. | New PRs can't add banned imports; existing code runs. | S |
| 4.4 | **`legacyRender`/`ReactDOM.render` → `createRoot` codemod**, leaf features first. | R04 Med | Per-mount-point; convert leaves where no jQuery reads the DOM synchronously after render. Flag/soak each batch. | Converted features render identically; no timing regressions. | M |
| 4.5 | **RTL 12 → 16 upgrade + `jest.*` codemod**, then delete the mock-hoist shim + jest deps. | R04 Med | Shard by feature dir; fix the `waitFor` tail incrementally. Old shim stays until last `jest.*` is gone. | Test suites pass on RTL 16 per migrated dir. | M–L |
| 4.6 | **splitChunks tuning** — add cacheGroups for `@instructure/ui-*` + graphql; measure with `webpack:analyze`. | R04 Med | Build-config only; validate bundle size before/after, no source change. | `main` entry size drops; no chunk-load failures. | S |
| 4.7 | **Kill dead deps** — `swfobject`, `axios-cache-adapter`; dedupe lodash. | R04 Med / R05 | Subtractive after confirming zero call sites. | `yarn why` shows removed; suite green. | S |
| 4.8 | **axe-core 2.x → 4.x** in the a11y-report path; full jsx_a11y ruleset at warn. | R04 Med | Report-only; surfaces a backlog without gating. | New axe runs; violation report generated. | S |

**Exit criteria:** new frontend code cannot regress; React 19 blockers shrinking; XSS surface funneled through one component.

---

## Phase 5 — Backend architecture governance

**Goal:** Stop the god files growing; make services the default. Cheap governance + go-forward discipline. **No rewrites.**

| # | Sub-task | Source | Non-breaking strategy | Verify | Effort |
|---|---|---|---|---|---|
| 5.1 | **Write the service-layer rule** into CLAUDE.md/AGENTS.md: all new multi-step writes go through `app/services/<domain>/`; both REST and GraphQL call the same service; models keep persistence + invariants only. | R02 High | Documentation + review culture; zero code change. | Rule documented; referenced in PR template. | S |
| 5.2 | **Custom rubocop cops (warn→error):** no net-new lines on the 5 god models; no new `after_save`/`after_commit` on core models; new enqueue-from-callback must use `after_commit`. | R02 Critical/High/Med | Ratchet via 0.3 harness; warn first. | Cop flags a violating PR; existing code unaffected. | M |
| 5.3 | **First service extraction: `Courses::Update`.** Extract the 349-line `CoursesController#update` into a service consumed by REST + the GraphQL mutation. | R02 Critical | The extensive request specs are the safety net. Extract, dual-call, assert byte-identical responses, then switch. Behind a flag. | REST + GraphQL course-update responses identical pre/post (spec diff). | L |
| 5.4 | **N+1 static guard** — enable `prosopite`/`bullet` in dev/test log-only; batch the hot users/grades permission-check loops. | R02 Med | Log-only; fix the top offenders, don't gate initially. | Detector runs; top dashboard/grades N+1s eliminated. | S–M |
| 5.5 | **ApplicationController carve-up** — mechanical `include` extraction into concerns (`ContextResolution`, `JsEnvironment`, `Masquerade`), same method names/visibility. | R02 High | Pure refactor, no behavior change; controller specs prove parity. | Full controller suite green post-extraction. | M |
| 5.6 | **`send_later` name cleanup** — rename with one-release alias shim, then delete. | R02 Med | Keep alias one release for in-flight serialized jobs. | Jobs enqueue/run across the rename; alias removed next release. | S |

**Exit criteria:** god files frozen, one reference service extraction proven, service rule enforced for new work.

---

## Phase 6 — Performance & infra economics

**Goal:** Cut boot time, image size, and CI cost — the memory/boot lever from report 06. Depends on **0.4** + **2.1** (validated staging).

| # | Sub-task | Source | Non-breaking strategy | Verify | Effort |
|---|---|---|---|---|---|
| 6.1 | **Enable bootsnap in production** with a pre-warmed cache baked at image build. | R06 High | Flag via env; validate no read-only-FS / cache-path issue (why Instructure disabled it) on staging first. | Staging boot time drops 30–50%; no cache-mismatch errors. | S–M |
| 6.2 | **Multi-stage production Docker image** — builder stage compiles assets, slim runtime stage. Copy manifests first for layer caching. | R06 High | Change `build/Dockerfile.template` + dev variant together; enumerate runtime native libs carefully. Parallel-build and diff behavior before cutover. | Image size −40–60%; app boots + serves identically in staging. | M |
| 6.3 | **Kill the double JS build** — set `JS_BUILD_NO_FALLBACK=1` (+ Sentry sourcemap upload) and `USE_BUILD_CACHE=1` with a persisted CI cache dir. | R06 Med | Sourcemaps to Sentry replace in-prod unminified debugging. | Image build time −20–40 min; prod JS unaffected. | S |
| 6.4 | **Frontend CI dedup** — one setup job installs + builds packages, uploads artifact/cache; 16 shards consume it. | R06 Med | Restructure only; keyed cache with a manual bust key. | CI minutes −60–80%; shards still pass. | M |
| 6.5 | **Puma preload_app! + tuned worker count** *(only if containerized with rolling deploys)*. | R06 High | Flag-gated; drop phased restart only under K8s/ECS. Do NOT attempt threading (not thread-safe). | RAM/node −30–50% in staging; no request errors. | M |
| 6.6 | **Enable CDN** (S3 + CloudFront revved assets) before real traffic; keep local fallback tested. | R06 Low | Additive; assets pushed during compile_assets, app-node serving as fallback. | Assets served from CDN; fallback path tested. | M |
| 6.7 | **Dev compose hygiene** — pin `redis:7-alpine`, add healthchecks + `depends_on: service_healthy`, named pgdata volume. | R06 Low | Dev/CI only; kills readiness races. | Compose up is race-free; data persists across restart. | S |

**Exit criteria:** deploys faster + cheaper, images smaller, CI cost down — all validated on staging before prod.

---

## Phase 7 — Long-haul migrations (track upstream)

**Goal:** Retire the fossil layer. **Multi-quarter, deletion-oriented, upstream-tracking.** Only start once Phases 0–6 hold the line. Never fork ahead of Instructure on Gradebook/SpeedGrader.

| # | Sub-task | Source | Non-breaking strategy | Effort |
|---|---|---|---|---|
| 7.1 | **Backbone retirement** (248 files, 29 features) — smallest legacy layer, most isolatable. Feature-by-feature React rewrites; each deletion shrinks jQuery/underscore too. | R04 Critical | One feature at a time behind flags; old view stays until new is proven. | XL |
| 7.2 | **jQuery + Handlebars retirement** (915 + 230 files) — follows Backbone; delete templates as features convert. | R04 Critical / R05 High | Deletion-only as coverage moves to React; ratchet ensures monotonic decrease. | XL |
| 7.3 | **Vendored jQuery-plugin museum** (`packages/`) — inventory usage; delete small ones (<5 sites) with their features. jqueryui/slickgrid last (Gradebook-bound). | R05 Med / R04 Med | Upstream-first; delete only after call sites gone. | L (spread) |
| 7.4 | **YAML `serialize` → jsonb** on hot columns (Account/Course settings) via dual-write + per-shard backfill using DataFixup. | R03 High | Dual-write + soak weeks; Symbol→string-key change validated per column. Freeze new `serialize` (5.2-style cop). | L–XL |
| 7.5 | **CHECK constraints (NOT VALID → VALIDATE)** on top-10 hottest `workflow_state` tables. | R03 High | `NOT VALID` add is instant; validate scan off-peak per shard. | M |
| 7.6 | **page_views storage decision** — pv4 service, or canvas_partman monthly partitions + retention, or disable logging. | R03 Med | Explicit backend choice; partition retrofit via copy-swap if DB path kept. | M |
| 7.7 | **Dedicated jobs DB cluster** (switchman-inst-jobs) + `worker_max_memory_usage` — *when* queue latency shows primary-DB contention. | R03 Med / R06 Med | Deferred until metrics (2.2) justify; keep inst-jobs (do NOT migrate to Sidekiq). | M |
| 7.8 | **TS suppression burn-down** (7,540) + god-component extraction on touch. | R04 High | Ratchet-driven; opportunistic, never big-bang. | L (spread) |
| 7.9 | **Dual REST/GraphQL convergence** — as services are extracted (Phase 5), both surfaces become thin adapters. Go-forward per feature. | R02 High | Incremental; each converged feature reduces drift risk. | XL (spread) |

**Exit criteria:** legacy counts trending to zero, hot YAML columns queryable, no unbounded-table surprises.

---

## Cross-cutting: the AGPL guardrail (from day one)

Runs parallel to all phases (report 05):
- **Architectural rule now:** proprietary IP lives in **separate services / LTI tools**, never linked into the Canvas fork. The fork stays publishable at all times.
- **Legal sign-off** before the first closed feature ships.
- **Stay rebase-close to upstream** — every phase prefers cherry-picking Instructure's fixes over divergent in-repo changes.

---

## Sequencing summary

```
Phase 0 (safety net) ──┬─→ Phase 1 (security hotfixes)
                       ├─→ Phase 2 (fail-open config) ──→ Phase 6 (perf/infra)
                       ├─→ Phase 3 (deps + TinyMCE) ─────→ Phase 7 (long-haul)
                       ├─→ Phase 4 (frontend ratchets) ──→ Phase 7
                       └─→ Phase 5 (arch governance) ────→ Phase 7
```

- **Phases 1–5 can run largely in parallel** once Phase 0 lands (different teams/surfaces).
- **Phase 6** needs Phase 2's staging validation.
- **Phase 7** is continuous background work gated by the Phase 0 ratchets and Phase 5 services.

## What makes this non-breaking

Every high-risk change is **flag-gated + dual-run + staging-validated**; every gate is **warn-then-enforce**; every deletion is **preceded by a proven replacement**; every debt item is a **ratchet, not a retrofit**. The current workflow keeps running on the existing path until the new path is demonstrably at parity — then and only then does the old path get removed.
