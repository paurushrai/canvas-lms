# Modernization + LTI Marketplace — Product & Architecture Strategy

**Date:** 2026-07-21
**Decisions locked (from you):**
- **Scope:** keep Canvas's full feature breadth, modernized — nothing gets dropped, everything keeps working.
- **Reuse:** Phase-1 keep backend + DB, rebuild the frontend against the existing API; refactor/optimize the backend later; UI revamp later. **Non-breaking throughout.**
- **The product bet:** an inclusive, **LMS-agnostic LTI app marketplace** with a **subscription billing model**, modeled on the Atlassian/Jira marketplace (app hosting, platform-owned plugin data, developer ecosystem).

This doc has three parts: **(A)** how the modernization runs without breaking anything, **(B)** the marketplace architecture — including the one decision that changes everything, and **(C)** how both fold into the phased plan in `../audit-reports/07-implementation-plan.md`.

---

## Part A — Modernization (non-breaking, feature-preserving)

You keep every feature and you don't break the running product. That means the **strangler pattern**, not a rewrite:

1. **Frontend-first, against the existing API.** Canvas already exposes a large REST + GraphQL API. Stand up a **new Next.js / React 19 app** (edge-rendered, react-query, server components) and rebuild screens against that API — screen by screen, behind a routing flag. The old Canvas UI keeps serving every screen you haven't rebuilt yet. Blazing-fast comes from here: killing the 915-jQuery-file / Backbone / TinyMCE-5 / god-component layer (audit report 04) is 80% of the perceived slowness.
2. **Backend stays as the API engine** — untouched in Phase 1. The proven grading, sharding (Switchman), and LTI cores (graded A-/B+) keep running. You refactor them later (audit 07 Phase 5), still non-breaking.
3. **Strangler routing.** A thin edge router (or Canvas-side flag) sends `/courses/:id/new-ui/*` to the new app and everything else to legacy. Migrate routes as they're rebuilt; delete legacy screens only after parity is proven.

This is exactly the sequencing already written in `07-implementation-plan.md` — the new-frontend work slots into **Phase 4** (frontend) and **Phase 6** (perf), and the ratchets in **Phase 0** stop the old UI from growing while you replace it.

**Since you no longer require upstream compatibility**, one thing changes vs the audit's default advice: you can now **delete aggressively** and **diverge deliberately**. But keep `upstream` as a remote and cherry-pick *security* patches for the core you retain — losing Instructure's grading/LTI/security fixes entirely is a cost even a hard fork shouldn't pay. Diverge on structure and UI; stay current on security.

---

## Part B — The LTI Marketplace (the real product)

### B0. The reality check that shapes everything

**LTI is already the cross-LMS interoperability standard.** A spec-compliant **LTI 1.3 / LTI Advantage** tool built for Moodle, Blackboard, or D2L runs on Canvas unchanged — that's the entire point of the standard, and Canvas already implements the full stack (Deep Linking, AGS grade passback, NRPS roster, Dynamic Registration, Platform Notifications). You are **not** building the interop layer. It exists.

Two consequences, one of them a myth to kill early:

- ✅ **The wedge is real:** an LMS-agnostic marketplace of LTI apps is genuinely defensible, because LTI apps are portable across LMSs by design. "Works on any LTI-compliant LMS" is a true, sellable promise.
- ❌ **The myth to avoid:** *native* Moodle plugins (PHP modules), Blackboard building blocks, etc. are **not** LTI and do **not** port. Your marketplace lists **LTI tools**, not other LMSs' native plugins. Say this clearly to developers and buyers or you'll set false expectations. (A "bring your Moodle plugin" story only works if that plugin is re-exposed as an LTI tool — which is a developer effort, not a marketplace feature.)

**What you're actually building is the layer Atlassian built on top of the app runtime:** a catalog, a developer ecosystem, install/lifecycle management, **subscription billing + entitlement**, and (the big one) **platform-hosted app data**. Canvas ships a thin precursor already — `lib/app_center/app_api.rb` talks to Instructure's EduAppCenter. You are **superseding EduAppCenter with your own marketplace.**

### B1. THE decision that changes everything: Connect-model vs Forge-model

Atlassian has two app models. Which one you pick determines whether this is a 1-quarter build or a multi-year platform:

| | **Connect model** (vendor-hosted) | **Forge model** (platform-hosted) |
|---|---|---|
| Where app runs | Vendor's own servers | **Your** cloud (FaaS/containers you run) |
| Where app data lives | Vendor's DB | **Your** hosted storage — you own the data |
| What you provide | Catalog, auth (JWT/OAuth), iframe embed, billing | All of Connect **+ a serverless runtime + a storage API + egress controls + secret mgmt + per-app sandboxing** |
| Maps to | **Standard LTI 1.3** (already built) | A bespoke app-hosting platform (mostly greenfield) |
| Effort | Weeks–months | Many quarters, a dedicated platform team |
| Your quote | — | "hosting their databases inside Canvas and owning the plugin data" |

Your stated goal ("host their databases, own the plugin data") is the **Forge model**. Be clear-eyed: **Forge is a platform-engineering company inside your company.** You'd be running untrusted third-party code, providing hosted per-tenant storage, metering it, and sandboxing it. That's the right *destination* if the vision is "own the ecosystem's data," but it's the wrong *starting point* — you'd spend a year on runtime plumbing before listing a single paid app.

**Recommended staged path (ship value early, evolve toward the vision):**

- **Stage 1 — Marketplace over LTI (Connect-style).** Catalog + developer portal + install/lifecycle + **subscription billing + entitlement gating on LTI launch**, over the LTI stack Canvas already has. Apps stay vendor-hosted. **This is a shippable, monetizable marketplace in one quarter.**
- **Stage 2 — Platform-hosted storage (Forge-lite).** Offer vendors an *optional* hosted storage/KV + data-residency API (you host the DB, you own the data) so simple apps need no backend of their own. Adoption-driven — build it once demand is proven.
- **Stage 3 — Platform-hosted runtime (full Forge).** Run vendor code on your FaaS with sandboxing/egress control. Only if the ecosystem justifies it.

You get to the "own the data" vision — but you earn revenue at Stage 1 instead of burning a year first.

### B2. Where it lives (architecture)

**The marketplace is a separate service/product, not code baked into the Canvas monolith.** This is non-negotiable for four reasons:

1. **AGPL:** anything linked into the Canvas process must be published (audit 05). Your marketplace + billing is proprietary IP and your monetization engine — it lives outside the AGPL boundary.
2. **LMS-agnostic:** if the marketplace is a standalone service, it can serve *other* LMSs too (its whole value prop). Baked into Canvas, it can't.
3. **Scaling & blast radius:** billing/catalog scale independently from the LMS; a marketplace outage shouldn't take down courses.
4. **Rebase-safety** for the Canvas core you retain.

```
┌──────────────────────────────────────────────────────────────┐
│  MARKETPLACE SERVICE  (new, proprietary, LMS-agnostic)         │
│  - Catalog & discovery API                                     │
│  - Developer portal (submit app, manage listing, revenue)      │
│  - Install/lifecycle manager (per-tenant)                      │
│  - Billing & subscriptions (Stripe Billing)                    │
│  - Entitlement service (is this tenant's sub active?)          │
│  - [Stage 2+] Hosted storage API   [Stage 3] app runtime       │
│  - App vetting/review pipeline + security scanning             │
└───────────┬───────────────────────────────┬──────────────────┘
            │ LTI 1.3 Dynamic Registration    │ Canvas REST/GraphQL API
            │ + entitlement check on launch    │ + a thin Canvas-side plugin
            ▼                                   ▼
┌──────────────────────────┐        ┌──────────────────────────┐
│  CANVAS (your fork)       │        │  ANY OTHER LTI-compliant  │
│  - existing LTI stack     │        │  LMS (Moodle, D2L, …)     │
│  - thin marketplace plugin│        │  same marketplace, later  │
│    (gems/plugins/kyroniq_ │        └──────────────────────────┘
│     marketplace) — install │
│     UI + launch gating     │
└──────────────────────────┘
```

**Integration points:**
- **Install:** marketplace drives **LTI Dynamic Registration** (Canvas already has `lti/registrations_controller`) to provision a tool into a Canvas account/course.
- **Launch gating:** on every LTI launch, Canvas asks the entitlement service "is this tenant's subscription active for this app?" — a lightweight signed check (cache-friendly, fail-safe). Denied launch → upsell screen.
- **Canvas-side footprint:** a **thin plugin** at `gems/plugins/kyroniq_marketplace/` — install/browse UI + launch-gating hook only. No business logic; keeps the monolith rebaseable and the marketplace portable.
- **Tenancy mapping:** marketplace tenants ↔ Canvas account hierarchy (audit 03). Per-tenant subscription, per-tenant app data isolation.

### B3. Subsystems (Stage 1 scope)

| Subsystem | Responsibility | Notes |
|---|---|---|
| **Catalog & discovery** | List/search/categorize apps, versioning, screenshots, reviews | LMS-agnostic metadata; supersedes EduAppCenter |
| **Developer portal** | App submission, listing mgmt, LTI config, pricing, payout/revenue dashboard | Self-serve onboarding is the ecosystem flywheel |
| **Install & lifecycle** | Provision/deprovision via Dynamic Registration; per-tenant install state | Idempotent; handles uninstall + data cleanup |
| **Billing & subscriptions** | Plans (per-seat / per-institution / tiered), trials, invoicing, **revenue share** to devs | Stripe Billing; Atlassian takes ~15–25% — model your take-rate |
| **Entitlement** | Fast, cacheable "is this launch allowed?" check | Gates every LTI launch; fail-safe defaults |
| **App vetting / security** | Review pipeline, OAuth scope minimization, CSP/iframe sandboxing, secret mgmt | Untrusted third-party tools — this is where trust is won or lost |

### B4. Commercial framing (the reason this is the bet)

- **Recurring revenue** from plugin subscriptions + take-rate on third-party apps — compounding, not one-time.
- **LMS-agnostic = TAM beyond your own LMS.** The marketplace can eventually sell into Moodle/D2L installs, decoupling marketplace revenue from LMS adoption. Asymmetric upside.
- **Data ownership (Stage 2+)** is the moat: once vendors store data on your platform, switching cost is high — the Atlassian Forge lock-in dynamic.
- **Win-win:** developers get distribution + billing + (later) zero-infra hosting; institutions get a vetted, subscription-managed app store; you own the rails.

---

## Part C — How it folds into the phased plan

The existing `07-implementation-plan.md` phases still hold. This strategy adds a parallel track and adjusts one default:

- **Changed default:** "stay rebase-close / don't restructure" (audit 00/05) is **relaxed** — you may diverge and delete aggressively. **Exception that stays:** keep `upstream` remote and cherry-pick *security* patches for the retained core.
- **New Track M (Marketplace)** — runs parallel to Phases 3–7:
  - **M0** — Marketplace service skeleton (catalog + dev-portal API), separate repo. *Depends on nothing.*
  - **M1** — Stripe billing + entitlement service; gate a test LTI launch. *MVP monetization.*
  - **M2** — `kyroniq_marketplace` thin Canvas plugin (browse/install/launch-gate). *Uses existing Dynamic Registration.*
  - **M3** — Developer portal self-serve onboarding + app vetting pipeline. *Ecosystem flywheel.*
  - **M4** — Stage-2 hosted storage API (Forge-lite). *Demand-gated.*
  - **M5** — Stage-3 hosted runtime + multi-LMS adapters. *Only if ecosystem justifies.*
- **New-frontend work** = Phase 4 (rebuild against API) + Phase 6 (perf). The marketplace browse/install UI is built in the *new* frontend stack from day one — no legacy jQuery.

---

## The one decision I need from you next

**Confirm the staged path (Stage 1 Connect-style marketplace first, evolve toward Forge-style hosted data) — or tell me you want to build platform-hosted storage/runtime from the start.** That single choice decides whether Track M's first deliverable is a monetizable marketplace in ~a quarter, or a year of platform plumbing before any revenue. My strong recommendation: **stage it — ship the money-making marketplace first, earn your way to the data-ownership moat.**

Everything else (frontend modernization, backend refactor, UI revamp) proceeds exactly as `07-implementation-plan.md` lays out, now freed to delete and diverge since upstream-parity is no longer required.
