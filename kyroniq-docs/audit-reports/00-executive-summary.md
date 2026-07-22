# Canvas LMS (Kyroniq fork) — Code Audit: Executive Summary

**Date:** 2026-07-21
**Scope:** Full-stack — backend security, backend architecture/quality, frontend, database schema, dependencies/supply-chain, build/infra/performance.
**Method:** 6 parallel specialist audits over the live codebase. Every finding carries real `file:line` evidence and measured numbers, not generic advice. Each recommendation lists pros and cons/effort.

---

## TL;DR

This is a **healthy, well-operated 20-year monolith wearing two skins**: a genuinely modern core (Rails 8.0, Ruby 3.4, Zeitwerk, Switchman sharding, rspack + SWC, React 18, InstUI, react-query, 3:1 test-to-code ratio) wrapped around a 2013-era legacy layer (jQuery/Backbone/Handlebars, TinyMCE 5, vendored jQuery-plugin forks, YAML-serialized DB columns). The database and Ruby dependency tree are in **excellent** shape. The real risk is **not the legacy that exists — it's that nothing prevents new code from joining it**, plus a handful of concrete security and ops-config landmines.

**Grade by domain:**

| Domain | Grade | Headline |
|---|---|---|
| Database schema | A- | Exemplary. bigint IDs, squashed migrations, concurrent-index discipline, dense FKs. Risk is operational (you inherit shard-splitting duties). |
| Backend security | B+ | Defense-in-depth, auth default-on, parameterized SQL. One priority bug: SSRF in `CanvasHttp`. |
| Backend architecture | B | 5 god models (~21k lines / ~1,600 methods), fat controllers, dual REST+GraphQL surface. Freeze growth, don't rewrite. |
| Dependencies | B- | Ruby side current & healthy. JS side has EOL TinyMCE 5, Node 20 (EOL), Yarn 1.19 (2019), zero CVE automation. |
| Build / Infra / Perf | B- | bootsnap disabled in prod, single-stage image, no backend CI in fork, fails-open config (null cache / no throttle when config missing). |
| Frontend | C+ | Modern build stack, but 915 jQuery + 248 Backbone files, 7,540 TS suppressions, lint gate effectively off, no DOMPurify. |

---

## Top 10 actions, ranked by leverage (impact ÷ effort)

1. **[SECURITY — do first] Fix `CanvasHttp` SSRF** — incomplete IP blocklist (missing `169.254.169.254` cloud-metadata + IPv6 loopback) and DNS-rebinding TOCTOU. Affects every outbound fetch. Low effort, high impact. → *Report 01.*
2. **[SECURITY] Scope the LMGB user-details lookup** — one-line fix, closes cross-tenant login-timestamp enumeration. → *Report 01.*
3. **[INFRA] Add production boot-time config assertions** — the app boots green with a null cache, no rate-limiting, no error tracking when config is missing. Convert silent 10× DB-load incidents into deploy-time errors. Days of work. → *Report 06.*
4. **[INFRA] Stand up backend CI (rspec + rubocop) in the fork** — all Ruby test gating lives in unreachable Instructure Jenkins. Backend PRs currently land untested. → *Report 06.*
5. **[FRONTEND] Ship the "ratchet suite"** — lint rules blocking net-new jQuery/Backbone imports, TS-suppression count, and god-file growth; promote ~10 oxlint rules to `error`. Days of work, stops regression permanently. → *Report 04.*
6. **[DEPENDENCIES] Add SCA to CI** (osv-scanner / bundler-audit / renovate `config:recommended`) — 450 gems + 3,159 JS packages with zero automated CVE detection today. → *Report 05.*
7. **[SECURITY/FRONTEND] Single sanctioned `<UserContent>` DOMPurify component** — collapses 162 `dangerouslySetInnerHTML` + 532 `.innerHTML` audit points into one. → *Reports 01 & 04.*
8. **[ARCHITECTURE] Write down the service-layer rule + freeze god files** — all new multi-step writes go through `app/services/<domain>/`; both REST and GraphQL call the same service. Cheap governance, compounds. → *Report 02.*
9. **[INFRA] Enable bootsnap in prod + multi-stage Docker image** — 30-50% boot cut, 40-60% image-size cut. → *Report 06.*
10. **[DEPENDENCIES] TinyMCE 5 → 7, Node 20 → 22 LTS** — the RCE is the LMS's primary stored-XSS surface and its patch stream ended in 2023; Node 20 EOL'd 2026-04. → *Report 05.*

---

## The governing strategic principle

**This fork's value is decided by one architectural rule: stay rebase-close to upstream Instructure Canvas.**

- The Ruby tree, database schema, and vendored gems/plugins (~90 in-repo components) are maintained by Instructure. Your risk there is **drift, not decay** — every quarter you diverge, more of those 90 components become solely yours to patch.
- **AGPL-3.0 forces your fork open anyway** (Section 13: network users get your source), so divergence buys nothing and costs everything. Proprietary IP must live in **separate services / LTI tools**, never commingled into the Canvas fork. Get counsel sign-off before the first closed feature ships. → *Report 05.*
- Legacy UI (jQuery, Backbone, moment, Gradebook/SpeedGrader god files) should be managed as a **deletion roadmap tracking upstream**, not a rewrite you own.

---

## Report index

| # | Report | Findings |
|---|---|---|
| 01 | `01-backend-security.md` | 6 (1 High SSRF, 2 Medium, 3 Low) |
| 02 | `02-backend-architecture.md` | 18 (2 Critical, 4 High, 6 Medium, incl. positives) |
| 03 | `03-database-schema.md` | 14 (0 Critical, 3 High, 5 Medium, 6 Low — mostly healthy) |
| 04 | `04-frontend.md` | 16 (2 Critical, 5 High, 6 Medium, 3 Low) |
| 05 | `05-dependencies-supply-chain.md` | 18 (1 Critical, 6 High, 6 Medium, 5 Low) |
| 06 | `06-build-infra-performance.md` | 18 (0 Critical, 4 High, 9 Medium, 5 Low) |
| 07 | `07-implementation-plan.md` | Phased, non-breaking remediation plan (8 phases, modular sub-tasks) |

Each report is self-contained: severity-ranked findings with location, evidence, issue, recommendation, and pros/cons. **Report 07** turns all findings into a sequenced, flag-gated, non-breaking execution plan.

> **Start here for execution:** `../IMPLEMENTATION-ROADMAP.md` is the master plan — it organizes everything into 3 shipments (frontend revamp → backend/DB/security → marketplace) plus a cost-optimized-architecture backlog track, and maps report 07's phases into each shipment.
