# 05 — Dependencies & Supply Chain

Audited 2026-07-21, read-only, from lockfiles and manifests.

**Footprint:** package.json: 212 deps + 136 devDeps + 70 resolutions; yarn.lock: 3,159 resolved packages. Gemfile.d: ~193 gem directives; Gemfile.lock: 451 locked gems. 53 vendored Ruby gems in `gems/`, 6 plugins in `gems/plugins/`, 36 JS workspace packages in `packages/`.

---

### [RISK: Critical] TinyMCE 5.10.9 — EOL editor line with post-EOL XSS CVEs

**Evidence:** `package.json:360` `"tinymce": "^5"` → yarn.lock `5.10.9`. TinyMCE 5 reached end-of-support April 2023; 5.10.9 (Nov 2023) was the final community release.
**Issue:** The rich content editor — the single largest user-supplied-HTML surface in an LMS — is on a dead major. mXSS fixes from 2024+ landed only in 6.8+/7.x. Stored XSS in course content is a full account-takeover vector.
**Recommendation:** Upgrade to TinyMCE 7 (or track upstream Canvas's editor migration). Requires `packages/canvas-rce` rework.
**Pros:** Closes the highest-value XSS surface; restores patch stream.
**Cons/risks:** TinyMCE 7 is GPLv2+/commercial dual-licensed; plugin API breaks; large regression surface in canvas-rce.

---

### [RISK: High] Node 20 is past EOL; engine floor and Docker image both pin it

**Evidence:** `package.json` engines `"node": ">=20.0.0"`; `Dockerfile` `ENV NODE_MAJOR 20`. Node 20 EOL was 2026-04-30 — 3 months past.
**Issue:** No further security patches for the runtime executing the entire build chain.
**Recommendation:** Move Dockerfile + engines to Node 22 LTS (EOL 2027); test build (rspack, vitest) on 22.
**Pros:** Cheap, mostly mechanical; restores runtime patching.
**Cons/risks:** Native-module rebuilds; upstream Canvas parity drift if they lag.

---

### [RISK: High] No dependency-security automation actually configured

**Evidence:** No `.github/dependabot.yml`. `renovate.json` is a one-line stub (`$schema` only — no rules). No `yarn audit`/`bundler-audit`/Snyk step in any workflow (only lint/test/stale/claude-review).
**Issue:** For a fork of a 450-gem / 3,159-package tree, zero automated CVE detection. Upstream relies on Instructure's internal Gerrit/Jenkins — your fork inherits none.
**Recommendation:** Add `bundler-audit` + `yarn audit --groups dependencies` (or osv-scanner, which handles both lockfiles) as a CI gate; populate renovate.json with `config:recommended` + grouped, rate-limited PRs.
**Pros:** Converts silent risk into a queue; osv-scanner covers Ruby+JS in one step.
**Cons/risks:** Initial audit produces a large backlog; needs a triage policy to avoid alert fatigue.

---

### [RISK: High] Mutable git refs in Gemfile — non-reproducible supply chain

**Evidence:** `Gemfile.d/app.rb`: `stackprof, github: "instructure/stackprof", branch: "switch-d3-data-to-iterative"`; `soap4r-ng, github: "instructure/soap4r"` (no ref); `rspecq, github: "instructure/rspecq"` (no ref); authlogic pinned to SHA (good). `resolutions`: `graphael` from a bare GitHub URL.
**Issue:** Branch/HEAD refs are mutable: a compromised or force-pushed upstream repo changes your dependency silently. Gemfile.lock pins the SHA until someone runs `bundle update`, then you get whatever the branch points to.
**Recommendation:** Convert every `github:`/git-URL dependency to an explicit `ref:` SHA (and a commit-pinned URL for graphael).
**Pros:** One-line changes; full reproducibility.
**Cons/risks:** Must remember to bump SHAs deliberately — that's the point.

---

### [RISK: High] Vendored jQuery UI fork frozen at 1.9.0-beta.1 (circa 2012)

**Evidence:** `packages/jqueryui/package.json`: `"version": "1.9.0-beta.1"`. jQuery UI < 1.13.2 carries CVE-2021-41182/41183/41184 (XSS via widget options) and CVE-2022-31160.
**Issue:** A 14-year-old beta of a library with known XSS CVEs, maintained only by whatever patches Instructure hand-applied. Impossible to diff against upstream advisories.
**Recommendation:** Audit which widgets are used; migrate remaining ones to InstUI equivalents and delete the package. Interim: verify the 2021 CVE patches were backported into the fork.
**Pros:** Removes an unauditable XSS surface.
**Cons/risks:** jQuery UI usage is woven through legacy views; migration is a multi-quarter grind.

---

### [RISK: High] Yarn 1.19.1 (Oct 2019) — frozen package manager

**Evidence:** `"packageManager": "yarn@1.19.1+sha512..."`, engines `"yarn": "^1.19.1"`.
**Issue:** Yarn 1.x has been in maintenance-only mode since 2020 and this pin is 7 years old — predating even late 1.22.x fixes. No integrity/audit improvements, weaker resolution semantics.
**Recommendation:** Migrate to Yarn 4 (node_modules linker for compatibility) or pnpm — dedicated change with lockfile regeneration and resolution verification.
**Pros:** Modern audit/constraints features, faster installs, maintained security fixes.
**Cons/risks:** 70 resolutions must be re-expressed; workspace edge cases in 36 local packages; high one-time cost — but it compounds if deferred.

---

### [RISK: High] Backbone pinned at 1.1.1 (Feb 2014)

**Evidence:** `package.json` `"backbone": "1.1.1"` (exact pin), resolved 1.1.1; paired with `underscore` 1.13.8.
**Issue:** A 12-year-old MVC layer still rendering production views. 1.1.1 predates years of fixes (current 1.6.x); the exact pin signals "afraid to touch it."
**Recommendation:** Don't upgrade — accelerate deletion. Inventory remaining Backbone views and fold into the React 18 migration backlog with a kill date.
**Pros:** Every deleted view shrinks the legacy jQuery/underscore surface too.
**Cons/risks:** Backbone views cluster in old, poorly-tested screens; needs QA budget.

---

### [RISK: Medium] 70 yarn `resolutions` — several are hand-applied CVE band-aids

**Evidence:** `resolutions` includes `form-data >=4.0.4` (CVE-2025-7783), `decode-uri-component 0.2.2` (CVE-2022-38900), `webpack-dev-server/webpack-dev-middleware 5.3.4` (CVE-2024-29180), `punycode npm:punycode2@1.0.1`, `zod 3.22.4` (CVE-2023-4316), `@microsoft/immersive-reader-sdk/minimatch 3.1.5`, plus ~57 InstUI version locks.
**Issue:** Security is maintained by manual overrides. Each masks an unmaintained parent dep and silently breaks when the tree shifts; nothing verifies they're still needed or effective.
**Recommendation:** After adding SCA, re-derive which overrides are still required; upstream or remove the rest. Document each surviving override with its CVE.
**Pros:** Shrinks invisible maintenance debt.
**Cons/risks:** Removing overrides can resurface vulnerable transitives — do it with audit tooling in place.

---

### [RISK: Medium] Three date libraries + two date-fns majors in one bundle

**Evidence:** `moment 2.29.4` (maintenance mode since 2020, deprecated by its own authors) + `moment-timezone 0.5.48` + `date-fns 1.30.1` **and** `2.30.0` (dual majors) + local `packages/date-js` / `date-js-alias` (a Datejs fork — abandoned ~2008).
**Issue:** Four overlapping date stacks: bundle weight, inconsistent TZ behavior, two of four unmaintained.
**Recommendation:** Standardize on date-fns v3+ (or Temporal polyfill) for new code; freeze moment usage with a lint rule; delete date-js.
**Pros:** Real bundle savings; one TZ mental model.
**Cons/risks:** moment-timezone is load-bearing for an LMS (course TZs); migrate feature-by-feature.

---

### [RISK: Medium] Dual React runtimes in the dependency tree

**Evidence:** yarn.lock resolves both `react-dom 18.3.1` (app) and `react-dom 16.14.0` (pulled by a transitive `react-dom@^16.12.0`). React 18.3.1 is one major behind (19 shipped Dec 2024) but still supported.
**Issue:** React 16 stopped receiving fixes years ago; whatever package pins it is itself abandoned. Duplicate-runtime bundle cost + hook-context hazards if they share a tree.
**Recommendation:** `yarn why react-dom` (in the web container) to find the ^16 consumer; replace or resolution-force it. Treat React 19 as a later, separate track.
**Pros:** One runtime, smaller bundle.
**Cons/risks:** The ^16 consumer may be a dead visualization/editor lib needing replacement, not a version bump.

---

### [RISK: Medium] webpack 4.46.0 AND 5.74.0 still in the tree post-rspack migration

**Evidence:** Build runs on `@rspack/core 1.6.4` (current), but yarn.lock still resolves `webpack 5.74.0` (Aug 2022) and `webpack 4.46.0` (2021, EOL major) as tooling deps.
**Issue:** Dead build-chain majors; webpack 4's transitive graph is a known CVE nest. Dev-time exposure, but dev machines hold Canvas credentials.
**Recommendation:** `yarn why webpack` both versions; excise the tools that drag them in now that rspack is canonical.
**Pros:** Large transitive-graph pruning for near-zero product risk.
**Cons/risks:** Some legacy test tooling may still shell out to webpack; verify before deleting.

---

### [RISK: Medium] Abandoned Ruby gems (>2 years dormant) in production path

**Evidence:** From Gemfile.lock: `rubycas-client 2.3.9` (~2017), `rails-observers 0.1.5`, `ims-lti 2.3.7`, `link_header 0.0.8` (2011), `ritex 1.0.1`, `ruby-duration 3.2.3` (2015), `business_time 0.13.0`, `wcag_color_contrast 0.1.0` (2015), `vericite_api 1.5.3`, `canvas_connect 0.3.16` / `canvas_webex 0.18.2`, `soap4r-ng` (unreleased fork of a SOAP lib that died in the 2000s).
**Issue:** Auth-adjacent gems (rubycas-client — CAS SSO; ims-lti — LTI signing) with no maintainer are the worst category: crypto/protocol bugs won't get fixed.
**Recommendation:** Decide per gem: still needed for your deployment? Most forks don't need CAS, Adobe Connect, WebEx, VeriCite, or Respondus SOAP — delete the gems and their plugins rather than carry them.
**Pros:** Each deletion removes an entire unpatched protocol surface.
**Cons/risks:** Requires knowing your actual customer integration matrix first.

---

### [RISK: Medium] 53 vendored gems + 36 vendored JS packages + 5 GitHub-forked gems — fork-everything burden

**Evidence:** `gems/` has 53 first-party gem dirs (canvas_cache, attachment_fu fork, acts_as_list fork, workflow, etc.); `packages/` has 36 workspace packages including forks of jquery (3.7.1), jqueryui (1.9-beta), slickgrid (1.0.0), bootstrap-dropdown/select; plus vendored `bundler-multilock` in `vendor/gems`.
**Issue:** ~90 in-repo components receive no upstream advisories and no SCA coverage (scanners see local paths, not versions). `attachment_fu`, `slickgrid`, Bootstrap-2-era forks are frozen snapshots of dead upstreams. Instructure's burden inherited wholesale by forking.
**Recommendation:** Accept it (Canvas's architecture) but stay rebase-close to upstream Canvas so you inherit their patches — do not diverge inside `gems/` or `packages/`.
**Pros:** Upstream Instructure actively maintains these; tracking is far cheaper than owning.
**Cons/risks:** The further your fork drifts, the more of those 90 components become solely yours.

---

### [RISK: Medium] AGPL-3.0 — fork obligations for a commercial deployment

**Evidence:** `LICENSE` (GNU AGPL v3), `package.json` `"license": "AGPL-3.0"`.
**Issue:** AGPL Section 13: anyone interacting with your hosted Canvas over a network is entitled to the complete corresponding source of your modified version. Every proprietary feature built into this fork must be published; keeping differentiation closed requires strict process isolation (separate services over APIs, not code linked into Canvas). TinyMCE 7 (GPLv2+) and the mixed licenses across 3,159 JS packages are compatible; your additions are the exposure.
**Recommendation:** Establish the rule now: proprietary IP lives in separate services/LTI tools; the Canvas fork stays publishable at all times. Get counsel sign-off before the first closed feature ships.
**Pros:** LTI-based separation is Canvas's own extension model — the paved road.
**Cons/risks:** Retroactively extracting proprietary code from an AGPL fork after commingling is expensive and legally messy.

---

### [RISK: Low] Docker base image not digest-pinned; third-party base

**Evidence:** `FROM instructure/ruby-passenger:$RUBY-jammy` (tag, no `@sha256`), single-stage; Ubuntu 22.04 jammy base (support to Apr 2027). Dockerfile is generated (`build/dockerfile_writer.rb`).
**Issue:** Mutable tag = whatever Instructure last pushed; your build trusts their Docker Hub account.
**Recommendation:** Pin by digest in `build/Dockerfile.template` for production; refresh via Renovate (handles Docker digests once configured).
**Pros:** Reproducible builds; tamper detection.
**Cons/risks:** Stale digests if refresh automation isn't in place.

---

### [RISK: Low] Ruby 3.4 + Rails 8.0.5 — healthy, keep it that way

**Evidence:** `Dockerfile` `ARG RUBY=3.4`; `config/canvas_rails_switcher.rb` `SUPPORTED_RAILS_VERSIONS = %w[8.0]`; Gemfile.lock: rails 8.0.5, rack 3.2.6, nokogiri 1.19.2, switchman 4.2.4, inst-jobs 3.3.2, puma 7.2.0, sanitize 7.0.0. `rack ~> 3.2` and current nokogiri are notable positives — the two historically CVE-heaviest gems, both current.
**Issue:** Only watch-item: Ruby 3.4 EOLs ~March 2028, Rails 8.0 drops to security-only as 8.1/8.2 ship.
**Recommendation:** No action now; add Rails 8.1 to the 12-month roadmap and let the switcher handle the transition.

---

### [RISK: Low] lodash + underscore duplication

**Evidence:** yarn.lock: `lodash 4.18.1` (plus a `~4.17.0` pin at 4.17.21 — two copies) and `underscore 1.13.8` (serves Backbone only).
**Recommendation:** Lint-ban new underscore imports; it dies when Backbone dies. Dedupe the two lodash copies. Free bundle trim, no material risk.

---

### [RISK: Low] Duplicate local packages: `html-escape` + `html-escape-old`, etc.

**Evidence:** `packages/` contains `html-escape` and `html-escape-old`, ten `jquery-*` micro-plugins, `date-js` + `date-js-alias`.
**Issue:** "-old" suffixed packages are deprecation debt that never completed — unowned code with escaping/XSS relevance.
**Recommendation:** Finish the deprecations upstream-first: check if upstream Canvas already deleted them, take those commits. Deletion-only diffs; easy rebase wins.

---

## Supply chain assessment

The **Ruby side is in genuinely good shape** — Rails 8.0.5, Rack 3.2, current nokogiri, Ruby 3.4 — because Instructure actively maintains it; your risk is drift, not decay, so the single most important structural decision is to **stay rebase-close to upstream Canvas** rather than diverging (AGPL forces your fork open anyway, so divergence buys nothing). The **JS side is a tale of two stacks**: a modern React 18 + rspack + InstUI core wrapped around a 2012-era fossil layer (TinyMCE 5, jQuery UI 1.9-beta, Backbone 1.1.1, Datejs) whose security is maintained by hand-applied yarn resolutions and hope, installed by a package manager frozen in 2019 on a runtime that EOL'd three months ago. **Top 3 upgrade priorities:** (1) **TinyMCE 5 → 7** — the RCE is the LMS's primary stored-XSS surface, patch stream ended 2023; (2) **Node 20 → 22 LTS + stand up real SCA** (osv-scanner/bundler-audit/renovate `config:recommended` in CI) — runtime past EOL, nothing today would even tell you about the next form-data-style CVE; (3) **Yarn 1.19.1 → Yarn 4 or pnpm** — every other JS remediation (dedupe, resolution cleanup, React 16 eviction) is handicapped until the package manager can actually audit and constrain the tree. Everything legacy-UI (jQuery UI, Backbone, moment) should be a **deletion roadmap, not an upgrade roadmap**.
