# 06 — Build / Infra / Config / Performance

Read-only audit (fork of instructure/canvas-lms, Rails 8.0, Ruby 3.4).

---

### [IMPACT: High] Bootsnap explicitly disabled in production

**Location:** `config/boot.rb:39`
**Evidence:** `require "bootsnap/setup" unless ENV["RAILS_ENV"] == "production"` — yet `Gemfile.d/app.rb:22` ships `gem "bootsnap", "~> 1.16"` and `config/initializers/` has 100+ initializers incl. a 136KB `permissions_registry.rb` and 77KB `active_record.rb`.
**Issue:** Canvas has one of the largest Rails boot graphs in existence; disabling bootsnap in prod makes every deploy, rolling restart, autoscale event, and delayed-job worker spawn pay full cold-boot cost (often 60–120s+).
**Recommendation:** Enable bootsnap in prod with a pre-warmed cache baked into the Docker image (`bundle exec bootsnap precompile --gemfile app/ lib/` at build time).
**Pros:** 30–50% boot-time cut; faster autoscaling and deploys; near-zero code change.
**Cons/risks:** Cache-invalidation bugs if image cache doesn't match runtime paths; Instructure disabled it deliberately (likely read-only FS or cache-path issues) — validate on your infra first.

---

### [IMPACT: High] Single-stage production image ships the full build toolchain

**Location:** `Dockerfile.production`
**Evidence:** One `FROM instructure/ruby-passenger:$RUBY-jammy` stage; final image retains `build-essential`, `git`, `nodejs`, `libxmlsec1-dev`, `libicu-dev`, npm/yarn/corepack. `yarn install ... && bin/rails canvas:compile_assets --trace && rm -rf node_modules` runs in one layer (good), but toolchain layers remain. `COPY --chown=docker:docker . /usr/src/app` before `bundle install` means any source change busts the gem-install layer cache.
**Issue:** Multi-GB runtime image, slow pulls (slower autoscale/rollback), larger CVE surface.
**Recommendation:** Convert `build/Dockerfile.template` to multi-stage: builder stage (node + build-essential + asset compile) → slim runtime stage copying only app, vendored gems, `public/dist`. Copy `Gemfile*`/`package.json`/`yarn.lock` first for layer caching.
**Pros:** 40–60% image-size cut, faster deploys, smaller attack surface. Non-root `USER docker` already in place (good).
**Cons/risks:** Dockerfiles are generated (`build/dockerfile_writer.rb`) — template + dev variant must change together; native-gem runtime libs must be enumerated carefully.

---

### [IMPACT: High] No Ruby/RSpec CI in this fork — backend changes land untested

**Location:** `.github/workflows/` (`frontend.yml`, `claude.yml`, `claude-code-review.yml`, `stale.yml`); `Jenkinsfile*` (20 files, Gerrit-coupled)
**Evidence:** All Ruby testing (rspecq distributed queue, Crystalball predictive selection, migrations, linters) lives in Jenkinsfiles wired to Instructure's Gerrit + `canvas-builds-library` shared library — unusable outside their infra. GitHub Actions covers frontend only.
**Issue:** For this fork, the entire backend quality gate is dead weight: no rspec, no rubocop, no migration checks run on PRs.
**Recommendation:** Add a GH Actions workflow running `bin/rspec` (sharded, services: postgres+redis) and `bin/rubocop` on changed paths; keep Crystalball-style selection out of scope initially.
**Pros:** Restores the backend safety net; the Docker Compose test topology already exists (`docker-compose.new-jenkins.yml`) to crib from.
**Cons/risks:** Canvas's full rspec suite is enormous — expect to invest in sharding/test-selection or accept 1h+ runs; GH-hosted runner cost is real.

---

### [IMPACT: High] Passenger process model + Puma configured single-threaded — memory is the scaling ceiling

**Location:** `Dockerfile:7`; `config/puma.rb`
**Evidence:** `config/puma.rb`: `threads 0, 1` and `preload_app! false` in production (`worker_boot_timeout 240`). `app/middleware/request_throttle.rb:24-26` states the code "isn't thread-safe, and if canvas ever becomes multi-threaded, we'll have to just get rid of it".
**Issue:** Canvas is deliberately single-threaded-per-process; each Rails 8 worker is ~1–2GB RSS. `preload_app! false` forfeits copy-on-write memory sharing across workers (chosen to enable phased restarts) — that trade-off may be wrong for container deploys where you roll pods.
**Recommendation:** Don't attempt threading (not thread-safe by design). If containerized with rolling deploys, flip to `preload_app!` + worker count tuned to (RAM − headroom)/RSS; drop phased restart. Keep Passenger only if you use its pool management; a Puma path already exists (`Dockerfile.puma`, `docker-compose/puma.override.yml`).
**Pros:** CoW preload typically saves 30–50% RAM per node → direct infra cost cut.
**Cons/risks:** Loses phased restarts (irrelevant under K8s/ECS rolling updates); memory bloat still needs per-worker recycling.

---

### [IMPACT: Medium] Three coexisting config systems; 35 YAML example files vs 12-factor

**Location:** `config/*.yml.example` (35 files); `config/initializers/consul.rb`, `vault.yml.example`, `dynamic_settings.yml.example`; `lib/canvas/cdn.rb:36-38`
**Evidence:** Config resolution layers: on-disk YAML (`ConfigFile.load`) → Consul (`DynamicSettings.find`) → Vault (AWS IAM auth) → Rails encrypted credentials (found in exactly one place, `lib/canvas/cdn.rb`). Runtime settings additionally live in the DB (`Setting.get`).
**Issue:** Secrets (DB passwords, `security.yml` encryption keys, SAML keys) default to plaintext YAML on disk. Consul+Vault is the "supported" secure path but heavy ops overhead for a small team; half-adopted Rails credentials adds a fourth pattern.
**Recommendation:** For a fork: standardize on ENV injection (secrets manager → env) for the ~6 files holding real secrets (`database.yml` already does `ENV.fetch('POSTGRES_PASSWORD')`); skip running Consul/Vault. Document which yml files are actually required (most features degrade gracefully when absent).
**Pros:** 12-factor, secretless images, no Consul/Vault clusters to operate.
**Cons/risks:** ERB-in-YAML ENV interpolation added file-by-file; DynamicSettings-dependent features (RCE host config) need static `dynamic_settings.yml` fallback.

---

### [IMPACT: Medium] Hardcoded dev credentials: `POSTGRES_PASSWORD: sekret`, encryption keys in example files

**Location:** `docker-compose.yml:9,18`; `config/docker-compose.override.yml.example:29` (`ENCRYPTION_KEY: facdd3a1...`); `config/security.yml.example` (production block: `encryption_key: 12345`, `jwt_encryption_keys: - 12345`)
**Evidence:** `config/database.yml.example` correctly reads `ENV.fetch('POSTGRES_PASSWORD')`, so the compose value is the single source.
**Issue:** Dev-only compose, so direct risk is low — Postgres isn't port-mapped in the base file. The real trap is `security.yml.example`'s production block shipping `12345` placeholders: copy example → yml and miss that line → trivially forgeable JWTs and weak encryption of stored secrets install-wide.
**Recommendation:** Make `security.yml` fail hard on the known placeholder values at boot (or move to ENV); never expose the compose Postgres port. `sekret` is acceptable local-dev ergonomics.
**Pros:** Eliminates the worst-case "example key in prod" incident class.
**Cons/risks:** Boot-time validation must not break test/dev envs that legitimately use the sample keys.

---

### [IMPACT: Medium] Frontend CI: `yarn install` + `build:packages` repeated ~21× per PR

**Location:** `.github/workflows/frontend.yml`
**Evidence:** 5 job types; `ui-tests` runs a 16-way shard matrix; every job (incl. all 16 shards) independently runs `yarn install --frozen-lockfile` and `yarn build:packages` (each `NODE_OPTIONS: --max-old-space-size=4096`). `cache: 'yarn'` caches only the yarn download cache, not `node_modules` or built output.
**Issue:** ~21 redundant install+build executions per PR ≈ the dominant CI-minutes cost, +5–10 min latency per shard.
**Recommendation:** One setup job that installs, builds packages, uploads a workspace artifact (or `actions/cache` on `node_modules` + package `es/lib` outputs keyed on `yarn.lock` + package sources); shards download it.
**Pros:** ~60–80% CI minutes cut on the largest workflow; faster feedback. Concurrency-cancel already set (good).
**Cons/risks:** Artifact upload/download of node_modules can be slow — cache restore keyed correctly is the better path; stale-cache bugs need a manual bust key.

---

### [IMPACT: Medium] Background jobs: Postgres-backed inst-jobs is fine, but jobs hit the primary DB by default

**Location:** `Gemfile.d/app.rb:29,69-71`; `config/delayed_jobs.yml.example`; `config/initializers/delayed_job.rb`; `docker-compose.yml:12`
**Evidence:** `inst-jobs ~> 3.1`, `switchman-inst-jobs`, `inst-jobs-autoscaling`, `inst-jobs-statsd`. Worker recycling knobs exist but commented out in the example (`worker_max_job_count`, `worker_max_memory_usage: 1073741824`).
**Issue:** Not naive DB polling — inst-jobs uses advisory-pop with strands, proven at Instructure scale, so **do NOT migrate to Sidekiq/solid_queue** (strand semantics are load-bearing across the codebase). Real risks: (a) job churn shares I/O with the primary unless a separate jobs cluster (`delayed_jobs_shard`) is configured; (b) unbounded worker memory without the recycling knobs.
**Recommendation:** Keep inst-jobs. Set `worker_max_memory_usage` in production; when volume grows, split a dedicated jobs DB via switchman-inst-jobs; wire `inst-jobs-statsd` for queue metrics from day one.
**Pros:** Zero-migration path; transactional enqueue with app data stays intact.
**Cons/risks:** Second DB cluster is ops overhead — defer until queue latency shows contention.

---

### [IMPACT: Medium] Silent `null_store` cache fallback in production

**Location:** `config/initializers/cache_store.rb` (`cache_map[Rails.env] ||= ActiveSupport::Cache.lookup_store(:null_store)`)
**Evidence:** `config/cache_store.yml.example` is fully commented out; `docker-compose/config/cache_store.yml` (dev) sets `redis_cache_store`.
**Issue:** A production deploy missing `cache_store.yml`/Consul config boots successfully with **no cache** — every `Rails.cache.fetch` (65 call-sites in `app/` alone) hits the DB, and MultiCache/HA-cache paths degrade. Classic silent-perf-collapse footgun.
**Recommendation:** Production boot check: warn loudly (or fail) if the resolved store is `NullStore` in `RAILS_ENV=production`. Deploy with `cache_store: redis_cache_store` + `redis.yml` always.
**Pros:** Converts an invisible 10× DB-load incident into a deploy-time error.
**Cons/risks:** Must allow an explicit opt-out for intentionally cache-less environments (rare).

---

### [IMPACT: Medium] All authenticated HTML responses are force-no-cached; HTTP caching nearly unused

**Location:** `app/controllers/application_controller.rb:91,1866-1873`
**Evidence:** `after_action :cache_buster` sets no-cache/no-store on every non-XHR, non-API HTML response. Only ~18 `expires_in`/`Cache-Control` usages across all controllers.
**Issue:** No conditional GET (`stale?`/ETag) on hot read-mostly API endpoints (course listings, assignments, brand assets); the browser back-button rationale predates modern `no-cache` (revalidate) vs `no-store` semantics.
**Recommendation:** Leave the HTML behavior alone (personalized LMS pages, low upside, high regression risk). Add `stale?`-based conditional GETs on the top-N API endpoints identified by APM; rely on the existing CDN/revved-asset pipeline for statics.
**Pros:** Cheap latency + bandwidth wins where they measurably matter.
**Cons/risks:** ETag correctness across shards/permissions is subtle — per-endpoint, evidence-driven only.

---

### [IMPACT: Medium] Observability wiring exists but everything defaults OFF

**Location:** `config/initializers/sentry.rb` (traces `"0.0"`, profiles `"0.0"`); `config/initializers/inst_statsd.rb` (empty if no config); `config/initializers/datadog_apm.rb` (gated on config); `config/logging.yml.example` (default plain `rails` logger)
**Evidence:** PII filtering in Sentry `before_send` present (good); jobs emit structured JSON context (`delayed_job.rb`).
**Issue:** A fresh deploy has no error tracking, no metrics, no APM, no tracing, unstructured request logs. Even when enabled: no OpenTelemetry, request logs aren't JSON.
**Recommendation:** Minimum production baseline before launch: `sentry.yml` with DSN + traces ~0.05, `statsd.yml` → Datadog agent (inst_statsd instruments RequestThrottle cost, jobs, caches for free), syslog/JSON log shipping.
**Pros:** All instrumentation code is already written and battle-tested — pure config, days not weeks.
**Cons/risks:** Datadog APM cost at Canvas request volume; tune sample rates.

---

### [IMPACT: Medium] RequestThrottle is excellent but silently inert without Redis

**Location:** `app/middleware/request_throttle.rb:280-282,120`; wired at `config/application.rb:450`
**Evidence:** Cost-based leaky bucket (CPU-time + DB-time weighted via `Setting.get`), per-token/IP identifiers, up-front path costs, `X-Rate-Limit-Remaining` headers. Enabled by default. Requires `Canvas.redis_enabled?`.
**Issue:** No rack-attack needed — this is better than rack-attack (cost-based, not count-based). But if redis.yml is absent, throttling no-ops with zero warning → API DoS exposure. `Setting.get` means tuning lives in the DB, invisible to config review.
**Recommendation:** Same boot-check pattern as the cache finding: assert Redis is configured in production. Add an edge/WAF layer (Cloudflare/ALB) for pre-auth volumetric floods, since RequestThrottle runs the full Rack stack + an AccessToken DB lookup per request before deciding.
**Pros:** Defense in depth; app-layer throttle for cost fairness, edge for volume.
**Cons/risks:** Edge rate limits can false-positive on legitimate LTI/API integrations — allowlist by token.

---

### [IMPACT: Medium] Production asset compile builds JS twice (prod + dev fallback)

**Location:** `lib/tasks/canvas.rake:38`; `Dockerfile.production`
**Evidence:** `build_dev_js = ENV["JS_BUILD_NO_FALLBACK"] != "1" && (!build_prod_js || ENV["SKIP_SOURCEMAPS"] != "1")` — in a prod image build without those flags, both `js:webpack_development` and `js:webpack_production` run. Rspack file cache is opt-in (`USE_BUILD_CACHE === '1'`). i18n locale JS for all locales (`RAILS_LOAD_ALL_LOCALES=1`) adds more.
**Issue:** Docker image build likely spends 20–40 extra minutes producing a dev bundle used only for `?optimized_js=0` debugging.
**Recommendation:** Set `JS_BUILD_NO_FALLBACK=1` (or `SKIP_SOURCEMAPS=1` + Sentry sourcemap upload via `canvas:upload_sentry_sourcemaps`) and `USE_BUILD_CACHE=1`/`WRITE_BUILD_CACHE=1` with a persisted cache dir in CI.
**Pros:** Halves the largest single build step; toolchain (Rspack + SWC) already modern — no loader migration.
**Cons/risks:** Loses in-prod unminified debugging; sourcemaps + Sentry cover it.

---

### [IMPACT: Low] Dev compose: unpinned `redis:alpine`, no healthchecks, no Postgres data volume in base file

**Location:** `docker-compose.yml`; `docker-compose/postgres/Dockerfile`
**Evidence:** `image: redis:alpine` (floating tag); no `healthcheck:` blocks; base compose defines no named volume for Postgres data. Postgres image properly parameterized (`ARG POSTGRES=14`) with sensible tuning (`shared_buffers`, `random_page_cost = 1.0`) and pgvector.
**Issue:** Dev/CI flakiness (race on DB readiness) and irreproducible Redis versions; `down -v`-style data-loss surprises.
**Recommendation:** Pin `redis:7-alpine`, add `healthcheck` + `depends_on: condition: service_healthy`, add a named pgdata volume.
**Pros:** Kills a whole class of "works on my machine" and CI-race issues.
**Cons/risks:** None material.

---

### [IMPACT: Low] Dev Dockerfile `chown -R` of entire app tree on UID mismatch

**Location:** `Dockerfile:33-35`
**Evidence:** `RUN if [ -n "$USER_ID" ]; then usermod -u "${USER_ID}" docker && chown --from=9999 docker /usr/src/nginx /usr/src/app -R; fi`
**Issue:** On Linux hosts this duplicates every file into a new layer (multi-GB, slow rebuilds) whenever `USER_ID` is set. `.dockerignore` is present and well-curated (good).
**Recommendation:** BuildKit `--chown` on COPY plus user-namespace remapping, or restrict the chown to the small set of writable dirs.
**Pros:** Faster dev image rebuilds, less local disk churn.
**Cons/risks:** Linux bind-mount permission edge cases need retesting; macOS unaffected.

---

### [IMPACT: Low] Session cookie `secure` flag commented out in example production config

**Location:** `config/session_store.yml.example` (production: `# secure: true`)
**Evidence:** Partially mitigated by `config.force_ssl = true` in `production.rb` (Rails sets secure cookies under force_ssl), but `ssl_options = { redirect: false }` shows TLS is expected to terminate upstream.
**Issue:** If a deployer disables `force_ssl` because TLS terminates at the LB (common given the `redirect: false` comment), session cookies go plaintext-capable.
**Recommendation:** Uncomment `secure: true` in your real `session_store.yml`; keep `force_ssl`.
**Pros:** One-line hardening.
**Cons/risks:** Breaks plain-HTTP local testing of production mode — acceptable.

---

### [IMPACT: Low] Rails production env is well-tuned (positive)

**Location:** `config/environments/production.rb`
**Evidence:** `config.eager_load = true`, SQL schema format, `dump_schema_after_migration = false`, strict-loading violations logged, `force_ssl` with HSTS. Nits: `config.cache_classes = true` is legacy syntax (Rails 8 prefers `enable_reloading = false`); duplicate `action_on_strict_loading_violation` lines; `Dir[...].each { eval(...) }` local-file hook is an eval-based config extension.
**Recommendation:** No action needed; leave upstream-compatible.

---

### [IMPACT: Low] CDN support exists but is off by default

**Location:** `config/canvas_cdn.yml.example`; `lib/canvas/cdn.rb:33` (`config.enabled = false`); `config/initializers/revved_asset_urls.rb`
**Evidence:** S3-push + CloudFront host model with content-hashed (revved) asset URLs; credentials can come from Rails encrypted credentials.
**Issue:** Without it, Passenger/nginx serves all static assets from app nodes — wasted app capacity and slower global TTFB.
**Recommendation:** Configure the CDN before any real traffic; cheapest latency win available (`host:` + S3 bucket, assets pushed during `compile_assets`).
**Pros:** Offloads highest-volume requests from the most expensive tier.
**Cons/risks:** Asset-push step couples deploys to S3 availability; keep local fallback tested.

---

## Infrastructure assessment

**Biggest performance lever: the memory-and-boot economics of the app tier.** Enabling bootsnap in prod, preloading the app for copy-on-write, multi-staging the production image, and killing the double JS build all attack the same constraint — Canvas is a gigantic monolith image where every worker costs ~1.5GB and every deploy costs minutes, so these compound directly into node count and deploy velocity (with CDN config as the cheapest user-facing latency win on top). **Biggest ops risk: silent degradation by missing config.** This codebase fails *open* — no cache_store.yml → null cache, no redis.yml → no rate limiting, no sentry/statsd → flying blind, all while booting green. A fork team that doesn't know the Consul/Vault-shaped holes discovers them as a production incident. **Single highest-value ops task: a production boot-time config assertion** (cache store, Redis, Sentry, statsd) plus a real backend CI pipeline, since the fork currently has zero Ruby test gating outside Instructure's unreachable Jenkins.
