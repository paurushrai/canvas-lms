# Kyroniq — Implementation Roadmap (3 Shipments)

**Date:** 2026-07-21
**This is the master plan.** It sequences everything into three shipments plus two backlog tracks, and maps the detailed task catalog in `audit-reports/07-implementation-plan.md` (phases 0–7) into each shipment. Where a task is spelled out there, this doc references it rather than repeating it.

## Progress log

- **2026-07-22 — ✅ Shipment 2A (2A) DONE & MERGED** to fork `paurushrai/canvas-lms` master (PR #1, merge `78e07ee`; not on upstream). Backend CI + SCA + debt ratchet + staging runbook, and 5 security hotfixes. Full task-level status + deviations: `execution-plans/2026-07-22-shipment-2A-safety-net-security.md`. Two intentional deviations: SSRF shipped blocklist-only (DNS-rebind TOCTOU deferred to its own PR); Immersive Reader uses per-user rate-limit not context-scoping. This clears the only hard gate — **Shipment 1 and the rest of Shipment 2 are now unblocked.**
- **Next:** Shipment 1 (frontend revamp) — blocked only on the open frontend repo-boundary decision (separate repo vs monorepo folder). Optionally in parallel: Shipment 2B (observability).

## Guiding principles (apply to every shipment)

1. **Non-breaking, feature-preserving.** Every current feature keeps working. New paths run alongside old ones; old is deleted only after the new reaches parity. (Full non-breaking rules: `audit-reports/07-implementation-plan.md`.)
2. **Keep the LTI plugin platform intact.** Canvas *is* the LTI platform; we keep it. Existing Canvas plugins **and** any LTI-1.3-compliant tool must keep working throughout. The new frontend must render LTI launches (course-nav tools, assignment tools, Deep Linking placements) so plugins never break during the revamp. The **marketplace is not built yet** — that's Shipment 3.
3. **Transition-simplicity first, cost-optimization later.** For Shipments 1–2, choose whatever architecture makes the migration *easiest* (keep the Canvas backend + DB as-is; new frontend talks to the existing API). Deliberately **defer** cloud/hosting/DB cost-optimization to **Backlog A** — do not let cost tuning slow the revamp.
4. **Upstream-parity no longer required.** You may delete aggressively and diverge. **One exception:** keep the `upstream` remote and cherry-pick *security* patches for the Canvas core you retain.

## Priority order

```
Shipment 1  (Frontend revamp)          ── NOW, top priority
Shipment 2  (Backend/DB/security)       ── NOW, parallel/after 1
Backlog A   (Cost-optimized architecture) ── LATER, before marketplace
Shipment 3  (Marketplace)               ── LATER, backlog
```

---

# SHIPMENT 1 — Frontend Revamp (priority)

**Goal:** a new, blazing-fast, lightweight frontend with a better UX, built as a **new Next.js / React 19 app** against Canvas's existing REST + GraphQL API. All features preserved; LTI plugins keep launching. This is the strangler pattern — the legacy Canvas UI serves any screen not yet rebuilt.

**Why this delivers "blazing fast":** the perceived slowness is the legacy frontend (915 jQuery files, Backbone, TinyMCE 5, 5,000-line god components — see `audit-reports/04-frontend.md`), not the backend. Replacing the skin is where the speed comes from.

**Prerequisite:** Shipment 2 sub-phase **2A** (backend CI + ratchets) should land first or in parallel — it's the safety net that lets you delete legacy UI without regressions.

| Sub-phase | Scope | Non-breaking strategy | Verify |
|---|---|---|---|
| **1A — Foundation** | New Next.js app skeleton; auth against Canvas (session cookie / OAuth2 flow); strangler router (`/*` → legacy, opted-in routes → new app); design system + component library (React 19, Server Components, react-query, zustand); perf budgets + a11y lint from day one. | New app serves nothing user-facing until a route is opted in. Legacy UI fully intact. | New app boots, authenticates a real Canvas user, renders one trivial route; legacy unaffected. |
| **1B — Core teaching loop** | Dashboard, course home, assignments, submissions, grades/gradebook (read paths first). Rebuilt against REST/GraphQL. | Route-by-route flag; each screen dark-launched, parity-checked vs legacy, then flipped. | Each screen matches legacy data + actions; Lighthouse/Core-Web-Vitals meet budget. |
| **1C — Content & communication** | Discussions, announcements, inbox, files, pages, modules. | Same route-flag migration. | Parity + perf per screen. |
| **1D — Assessment & LTI surface** | Quizzes UI; **LTI launch rendering** — course-nav tools, assignment/external-tool launches, Deep Linking placements embedded in the new UI. | Render LTI iframes/launches through the new shell so **every existing + LTI-compliant plugin keeps working**. Old editor (TinyMCE 5) replaced by a modern RCE here — closes the audit's top XSS surface as a side effect. | Existing LTI tools launch and pass grades back from the new UI; content editing parity. |
| **1E — Admin, a11y, cutover** | Account/course settings, admin screens; WCAG 2.1/2.2 compliance pass (LMS legal requirement); perf hardening; **delete legacy UI screens** once each has a proven new replacement. | Deletion only after parity sign-off per screen. Legacy code removal is monotonic (ratchet-tracked). | axe-core 4.x clean on migrated screens; legacy bundle shrinks measurably. |

**Cross-cutting in Shipment 1:** frontend ratchets (freeze new jQuery/Backbone/TS-suppressions — `audit-reports/07` Phase 0.3 / Phase 4), sanctioned DOMPurify component (audit 04 Critical), react-query/zustand as the only sanctioned data/state stacks.

**Definition of done:** the core product runs on the new frontend, measurably faster and lighter, with every feature and every LTI plugin working, legacy UI screens deleted as replaced.

---

# SHIPMENT 2 — Backend / Database / Security Refactor (priority)

**Goal:** harden and optimize the backend, DB, and security **without changing behavior or breaking features**. Subdivided so pieces ship independently and can run parallel to Shipment 1. Each sub-phase maps to a phase in `audit-reports/07-implementation-plan.md`.

| Sub-phase | Scope | Maps to (07) | Notes |
|---|---|---|---|
| **2A — Safety net + security hotfixes** | Backend CI (rspec + rubocop), SCA scan, ratchet harness; then close the confirmed vulns (CanvasHttp SSRF, LMGB scoping, docviewer JWT binding, ContextControl SQL, Immersive Reader gating). | Phase 0 + Phase 1 | **Do first.** Also the safety net Shipment 1 depends on. |
| **2B — Fail-open config + observability** | Production boot-time assertions (null-cache / no-redis / placeholder-key guards), Sentry + statsd/Datadog + JSON logs, edge rate-limit, secure cookie. | Phase 2 | Biggest ops-risk reducer. Observability here also feeds Backlog A's cost decisions. |
| **2C — Dependencies + runtime upgrades** | Renovate + SCA gating, pin mutable git refs, Node 20→22 LTS, digest-pin base image, delete unused abandoned gems (CAS/WebEx/etc. after confirming unused). | Phase 3 | **TinyMCE 5→7 is handled inside Shipment 1** (new RCE), so it drops off this list — one less XL item. |
| **2D — Architecture governance** | Service-layer rule documented + enforced; rubocop cops freezing god-file growth and new `after_save` on core models; first reference extraction (`Courses::Update` shared by REST + GraphQL); N+1 static guard. | Phase 5 | Go-forward discipline; no big-bang rewrites. |
| **2E — Database hardening** | YAML `serialize` → jsonb on hot columns (Account/Course settings) via dual-write + per-shard backfill; NOT-VALID CHECK constraints on hottest `workflow_state` tables; explicit page_views storage decision. | Phase 7 (DB items, pulled forward) | Dual-write + soak; per-shard batched. |
| **2F — Perf / infra economics** | Enable bootsnap in prod (pre-warmed cache), multi-stage Docker image, kill the double JS build, frontend-CI dedup, cache/CDN correctness. | Phase 6 | Transition-simplicity versions now; deeper cost re-architecture is Backlog A. |

**Sequencing within Shipment 2:** 2A → (2B, 2C in parallel) → (2D, 2E, 2F as capacity allows). 2A gates everything.

**Definition of done:** security findings closed, config fails-fast instead of degrading, deps current + monitored, god files frozen, hot YAML columns queryable, deploys faster — all with zero feature regressions.

---

# STANDARDS TRACK — 1EdTech conformance (runs across Shipments 1–2 + backlog)

**Full analysis:** `standards/1edtech-knowledge-base.md` (every spec + requirements) and `standards/1edtech-compliance-audit.md` (what the fork does/doesn't do). The rule you set: **easy-to-follow standards ship side-by-side with Shipments 1–2; complex ones go to backlog.**

**The critical reframe:** Canvas is *already* **LTI Advantage Complete** (LTI 1.3 + Deep Linking + NRPS + AGS), plus Dynamic Registration, Common Cartridge, and QTI import/export. So the top standards priority is **not breaking conformance during the revamp** — not new build.

### Ship side-by-side (easy, high value)

| ID | Standards item | Folds into | Why easy |
|---|---|---|---|
| **S1** | **Preserve LTI Advantage + render LTI launches / Deep Linking / AGS grades in the new UI** | **Shipment 1 (1D)** | Preservation, not new code. Acceptance criterion: every existing + LTI-compliant plugin still launches from the new frontend. |
| **S2** | **WCAG 2.1/2.2 AA in the new frontend** | **Shipment 1 (1E)** | Cheapest while rebuilding; audit 04 already schedules axe-core 4.x + jsx-a11y. LMS legal requirement. |
| **S3** | **Data Privacy 1.0 rubric + TrustEd Apps alignment** | **Shipment 2 (2B)** | ~20-question disclosure + vetting process. Almost no code; procurement gate in US K-12/gov. |
| **S4** | **Security Framework 1.1 conformance statement** | **Shipment 2 (2B)** | Already satisfied implicitly (LTI OAuth2/OIDC/JWKS/TLS). Just document it and keep it true through the backend refactor. |

### Standards backlog (complex — sequence deliberately, before/with marketplace)

| ID | Standards item | Difficulty | Note |
|---|---|---|---|
| **S5** | **OneRoster 1.2** — CSV Consumer first, then REST | Hard | Highest K-12 market value; entirely absent today (SIS is Canvas-proprietary CSV). |
| **S6** | **Open Badges 3.0 (W3C Verifiable Credentials)** → **CLR 2.0** | Hard → cheap follow-on | New credentialing subsystem (VC proofs, key mgmt, Badge Connect). CLR 2.0 wraps OB 3.0. Strategic. |
| **S7** | **QTI 3.0** assessment engine + player | Hard | Host the player in the new frontend. Keep QTI 2.2 read-compat interim. |
| **S8** | **CASE 1.1** standards/competency exchange | Medium | Replaces proprietary AB Connect; do if standards-based grading/CBE becomes a pillar. |
| **S9** | **Caliper 1.2** full sensor + profiles | Medium | After Shipment 2B observability (shared instrumentation); weigh vs xAPI. |
| **S10** | **Edu-API** (higher-ed rostering) | Watch | Still Candidate Final; don't hard-commit. Use OneRoster for K-12 meanwhile. |
| **S11** | **Common Cartridge 1.4** (LTI 1.3 + QTI 3.0 in cartridge) | Medium | Forward target once QTI 3.0 (S7) lands. |

**Legacy (keep or sunset, don't invest):** LTI 1.1 / 2.0 Tool Proxy / Content-Item 1.0 (backward compat only); ignore LIS, APIP-standalone, AfA, IMS LOM, OB 2.x (read-only), CLR 1.0, ePortfolio.

**Sequencing note:** S5–S8 are strong candidates to precede or bundle with **Shipment 3 (marketplace)** — an LTI marketplace is far more credible when the host platform also leads on OneRoster, credentials, and QTI 3.0 conformance.

---

# BACKLOG A — Cost-Optimized Architecture (later, **before** Shipment 3)

**Goal:** re-architect for **least cost** across cloud compute, hosting, database, caching, and dependencies — *after* the revamp is stable. Shipments 1–2 deliberately optimize for transition simplicity, not cost; this track pays that back. **Gate:** start only once Shipment 2B observability is live, so decisions are metric-driven, not guessed.

Candidate levers (to be prioritized with real usage metrics):

| Area | Lever | Expected cost impact |
|---|---|---|
| **Compute** | Passenger → Puma with `preload_app!` (CoW memory), right-size worker count, containerized autoscale; evaluate scale-to-zero for low-traffic services. | 30–50% RAM/node (audit 06) → direct node-count reduction. |
| **Frontend hosting** | Next.js SSR/ISR/edge caching (self-host or managed) to cut origin compute; static + revved assets on CDN. | Offloads highest-volume requests from the app tier. |
| **Database** | Managed Postgres right-sizing, read replicas for read-heavy paths, split the jobs DB off the primary, storage tiering, offload/retire page_views. | Cuts the most expensive tier; isolates job churn. |
| **Caching** | Redis right-sizing + tiered cache; conditional-GET on hot API endpoints. | Fewer DB hits, smaller cache fleet. |
| **Dependencies** | Retire paid third-party services where a self-hosted/OSS equivalent fits; drop dead integrations. | Recurring SaaS spend removed. |
| **Managed vs self-host** | Explicit decision per component (DB, Redis, object store, FaaS) — managed for ops-cheapness vs self-host for dollar-cheapness. | The biggest single cost lever; decide with metrics. |

**Deliverable:** a costed target-architecture proposal with a migration path, ranked by $/effort — produced when this track is picked up. It comes **before** the marketplace so the platform is cheap to run before you scale an ecosystem on it.

---

# SHIPMENT 3 — Marketplace (later, backlog)

**Goal:** the LMS-agnostic LTI app marketplace with subscription billing. **Full design already written:** `architecture/modernization-and-marketplace-strategy.md` (Part B). Summary of what's parked here:

- **Not built during Shipments 1–2.** Meanwhile the **existing Canvas LTI platform stays fully functional** — existing Canvas plugins + any LTI-1.3-compliant tool work in the new product with no marketplace layer.
- **Staged when picked up:** Stage 1 Connect-style marketplace (catalog + Stripe billing + entitlement gating over the LTI stack Canvas already has) → Stage 2 platform-hosted storage (the data moat) → Stage 3 hosted runtime + multi-LMS.
- **Lives as a separate proprietary service** (AGPL-safe, LMS-agnostic, independently scalable), integrating via LTI Dynamic Registration + Canvas API + a thin `gems/plugins/kyroniq_marketplace` plugin. Marketplace UI is built in the new frontend stack from Shipment 1.
- **Open decision to confirm before starting:** staged Connect-first (recommended) vs platform-hosted from day one.

---

## How the pieces fit

```
        ┌─────────────────────────── NOW ───────────────────────────┐
        │                                                            │
Shipment 2A (CI + security)  ──►  gates ──►  Shipment 1 (frontend)   │
        │                                    1A→1B→1C→1D→1E          │
Shipment 2B/2C ──► 2D/2E/2F  (parallel, non-breaking)                │
        │                                                            │
Standards Track S1–S4 rides along (S1→1D, S2→1E, S3+S4→2B)           │
        └────────────────────────────────────────────────────────────┘
                                   │
                                   ▼
                    ┌───────────── LATER ─────────────┐
                    │  Backlog A: cost-optimized arch  │  (metric-driven, before marketplace)
                    │              │                   │
                    │              ▼                   │
                    │  Standards backlog S5–S11        │  (complex specs; precede/bundle with S3)
                    │              │                   │
                    │              ▼                   │
                    │  Shipment 3: marketplace (staged)│
                    └──────────────────────────────────┘
```

- **Shipments 1 and 2 run concurrently.** 2A is the only hard gate (safety net before deleting legacy UI).
- **Standards Track** costs no extra sequencing in the NOW box: S1–S4 ride the shipments they fold into (S1→1D, S2→1E, S3+S4→2B). Complex specs S5–S11 sit in the standards backlog — no hard gate on Backlog A, but sequenced to precede or bundle with Shipment 3 (marketplace credibility).
- **Backlog A** waits for stable revamp + live observability (2B).
- **Shipment 3** waits for a cheap-to-run platform (Backlog A) so you don't scale an ecosystem on an expensive base.

## Document map (`kyroniq-docs/`)

- `IMPLEMENTATION-ROADMAP.md` — this file (master plan).
- `audit-reports/00`–`06` — findings by domain.
- `audit-reports/07-implementation-plan.md` — detailed phase-level task catalog (referenced by the shipments above).
- `architecture/folder-structure-guide.md` — where new code goes.
- `architecture/modernization-and-marketplace-strategy.md` — strangler approach + full marketplace design (Shipment 3 source of truth).
- `standards/1edtech-knowledge-base.md` — every 1EdTech spec, version, conformance requirements.
- `standards/1edtech-compliance-audit.md` — what the fork implements vs the gaps, easy-vs-complex (Standards Track source of truth).
