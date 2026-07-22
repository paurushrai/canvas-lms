# 1EdTech Standards — Compliance & Gap Audit

**Date:** 2026-07-21
**Question answered:** for each 1EdTech standard, what does the Canvas fork implement today, what's missing, and — for the modernized/migrated product — is closing the gap **easy (ship side-by-side with the roadmap)** or **complex (backlog)**?
**Basis:** repo scan of `/Users/paurushrai/Developer/startup/kyroniq/canvas-lms` cross-referenced against the spec requirements in `1edtech-knowledge-base.md`.

---

## The headline

**Canvas is already one of the most standards-conformant LMSs in existence on the integration axis** — it ships the full **LTI Advantage Complete** stack (1.3 + Deep Linking + NRPS + AGS), Dynamic Registration, Common Cartridge, and QTI import/export. **So the #1 standards priority is not building new conformance — it's not *breaking* the conformance you have during the frontend revamp.** LTI launches, Deep Linking content selection, and AGS grade passback must keep working when the UI is rebuilt (Shipment 1). That's an acceptance criterion, not a feature.

The genuine gaps cluster in three areas the codebase never covered: **standards-based rostering (OneRoster), standards-based standards/competencies (CASE), and digital credentials (Open Badges 3.0 / CLR 2.0)** — plus assessment modernization (**QTI 3.0**) and analytics (**Caliper 1.2**).

---

## Current-state matrix

| Standard | Status in fork | Version | Gap → modernized product | Difficulty |
|---|---|---|---|---|
| LTI 1.3 core | ✅ Implemented | 1.3 | **Maintain through revamp** (don't break) | Easy (keep) |
| Deep Linking 2.0 | ✅ Implemented | 2.0 JWT | Maintain; render in new UI | Easy (keep) |
| NRPS 2.0 | ✅ Implemented | 2.0 | Maintain | Easy (keep) |
| AGS 2.0 | ✅ Implemented | 2.0 | Maintain grade passback in new UI | Easy (keep) |
| Dynamic Registration | ✅ Implemented | IMS DR | Maintain | Easy (keep) |
| Common Cartridge | ✅ Implemented | 1.1 / 1.3 | Maintain; CC 1.4 later | Easy (keep) / Medium (1.4) |
| QTI | ✅ Import 1.2/2.0/2.1, Export 1.2 | mixed | **QTI 3.0** for current cert | Hard (backlog) |
| Security Framework 1.1 | ✅ Implicit (LTI OAuth/OIDC) | 1.1 | Document conformance | Easy |
| Accessibility (WCAG) | ⚠️ Partial (content linter) | WCAG subset | **WCAG 2.1/2.2 AA** in new UI | Easy–Medium (in Shipment 1) |
| Caliper Analytics | ⚠️ Partial (ingest shim) | v1 | Full 1.2 sensor + profiles | Medium (backlog) |
| Data Privacy 1.0 / TrustEd Apps | ❌ Not adopted | — | Rubric disclosure + vetting | **Easy (side-by-side)** |
| OneRoster | ❌ Absent | — | REST + CSV rostering/gradebook | Hard (backlog) |
| CASE 1.1 | ❌ Absent (proprietary AB Connect instead) | — | CASE REST consumer/provider | Medium–Hard (backlog) |
| Open Badges 3.0 | ❌ Absent | — | VC-based badge issuance | Hard (backlog) |
| CLR 2.0 | ❌ Absent | — | VC transcript (wraps OB 3.0) | Medium after OB 3.0 (backlog) |
| Edu-API | ❌ Absent | — | Higher-ed SIS API (Candidate Final) | Watch (backlog) |
| xAPI | ❌ Absent | — | Optional analytics alt to Caliper | Nice-to-have (backlog) |
| LTI 1.1 / 2.0 / Content-Item (legacy) | ✅ Present | legacy | Keep for old-tool compat; plan sunset | N/A |
| LIS / APIP / AfA / LOM / OB 2.x (legacy) | mostly absent/legacy | — | Read/import only; don't build | N/A |

Evidence for the ✅ items (selected): `gems/lti-advantage/`, `app/models/lti/lti_advantage_adapter.rb`, `lib/lti/oidc.rb`, `app/controllers/lti/ims/{authentication,deep_linking,names_and_roles,dynamic_registration}_controller.rb`, `app/models/lti/line_item.rb` + `scores_controller.rb`, `lib/cc/` (CC importer/exporter, `imsccv1p1`/`imsccv1p3`), `gems/plugins/qti_exporter/`, `app/models/accessibility/rules/`.

---

## Gap detail + classification

### Ship SIDE-BY-SIDE with the roadmap (easy, high value)

**A. Maintain LTI Advantage Complete through the revamp — Shipment 1 acceptance criterion.**
The new frontend must render LTI tool launches, Deep Linking content selection, and reflect AGS grades. This is the single most important standards item and it's *preservation*, not new build. **Cost:** built into Shipment 1's LTI-surface sub-phase (1D). **Risk if ignored:** the revamp silently breaks every plugin — the exact opposite of "keep supporting existing features."

**B. Data Privacy 1.0 + TrustEd Apps alignment.**
Absent today. It's a ~20-question disclosure rubric + a vetting process — **almost no engineering**, high commercial value (procurement gate in US K-12/gov). **Cost:** policy/docs + a privacy-disclosure page. Ship alongside Shipment 2's security work.

**C. Security Framework 1.1 conformance documentation.**
Already satisfied implicitly (LTI 1.3 OAuth2/OIDC, JWKS, TLS). Just needs to be *documented* as a conformance statement and kept true as the backend is refactored. **Cost:** doc + a couple of assertions. Folds into Shipment 2B.

**D. WCAG 2.1/2.2 AA in the new UI.**
Partial today (content linter, ~15 rules). The frontend revamp is the natural, cheapest moment to hit real AA conformance (audit report 04 already schedules axe-core 4.x + jsx-a11y). **Cost:** inside Shipment 1's a11y sub-phase (1E). LMS legal requirement — do it while rebuilding, not after.

### BACKLOG (complex, sequence deliberately)

**E. OneRoster 1.2 (REST + CSV).**
Absent — SIS is Canvas's proprietary CSV (`lib/sis/csv/`). Adding OneRoster means a real rostering/gradebook API (81 REST endpoints or the 22-file CSV profile, OAuth2, Provider/Consumer roles). **High K-12 market value but a substantial build.** Backlog; prioritize the **CSV Consumer** subset first (cheapest path to "ingests OneRoster") before the full REST Provider.

**F. QTI 3.0.**
Fork does QTI 1.2 export + 2.x import; 3.0 is the current cert target (HTML5, native accessibility, PCI, CAT) and a large assessment-engine effort. Backlog. Interim: keep 2.2 read-compat. Note — the new frontend's modern editor/renderer (Shipment 1) is the right host for a QTI 3.0 player when built.

**G. CASE 1.1.**
Standards alignment currently uses the proprietary Certica/AB Connect API, not CASE. Adding a CASE REST consumer (ingest `CFDocument`/`CFItem`/`CFAssociation`) is medium; becoming a CASE provider is more. Backlog unless standards-based grading/CBE is a near-term product pillar. Also the backbone of Thin CC standards tagging.

**H. Open Badges 3.0 (Verifiable Credentials) → CLR 2.0.**
Absent (Canvas historically used the external `canvabadges` LTI tool). This is a new credentialing subsystem: VC issuance, Data Integrity/JWT proofs, key management, OAuth2 Badge Connect endpoints, image baking. **Strategically valuable** (skills-based hiring, learner-owned credentials) but a genuine platform build. Backlog. CLR 2.0 is a cheap follow-on once OB 3.0 exists (it's a VC wrapper over OB 3.0).

**I. Caliper 1.2 (full).**
Today a 30-line ingest shim (one `ViewEvent`). Full conformance = a Sensor emitting the metric profiles you care about (Assessment, Grading, Session, Tool Use…) to an event store. Medium. Backlog; weigh against xAPI. Sequence after Shipment 2B observability (shared instrumentation).

**J. Edu-API (higher-ed).**
Absent; Candidate Final (API may shift). Watch, don't hard-commit. Backlog — use OneRoster for K-12 in the meantime.

### Legacy — keep or sunset, don't invest

Keep for backward compatibility, plan eventual sunset: **LTI 1.1, LTI 2.0 Tool Proxy, Content-Item 1.0** (`gems/lti_outbound/`, `lib/basic_lti/`, `lib/lti/content_item_*`). Ignore for new build: **LIS 2.0.1, APIP standalone (folded into QTI 3.0), AfA metadata (use WCAG instead), IMS LOM (read-only), Open Badges 2.x (read/import only), CLR 1.0, ePortfolio/LIP.**

---

## Priority-ordered gap list (the actionable summary)

1. **[Shipment 1] Preserve LTI Advantage + render LTI/Deep-Linking/AGS in the new UI** — don't break conformance. *Preservation.*
2. **[Shipment 1] WCAG 2.1/2.2 AA in the new frontend** — cheapest while rebuilding. *Easy.*
3. **[Shipment 2] Data Privacy 1.0 rubric + TrustEd Apps + Security Framework conformance doc** — low code, high market value. *Easy.*
4. **[Backlog, K-12] OneRoster 1.2** — CSV Consumer first, then REST. *Hard.*
5. **[Backlog, credentials] Open Badges 3.0 (VC) → CLR 2.0** — new subsystem, strategic. *Hard → cheap follow-on.*
6. **[Backlog, assessment] QTI 3.0** — host the player in the new frontend. *Hard.*
7. **[Backlog] CASE 1.1** — replace proprietary AB Connect if standards-driven. *Medium.*
8. **[Backlog] Caliper 1.2 full** — after observability; weigh vs xAPI. *Medium.*
9. **[Watch] Edu-API** — higher-ed, still Candidate Final. *Defer.*

The roadmap update (`../IMPLEMENTATION-ROADMAP.md`, "Standards Track") folds items 1–3 into Shipments 1–2 and parks 4–9 in an ordered standards backlog.
