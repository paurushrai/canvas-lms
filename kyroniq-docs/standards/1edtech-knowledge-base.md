# 1EdTech (IMS Global) Standards — Knowledge Base

**Date:** 2026-07-21
**Purpose:** Single reference for every 1EdTech learning-technology standard relevant to this LMS — current version, what it requires, whether it's certifiable, and its priority for the modernized product. Source: the 1EdTech specification catalog + each spec's own document (`1edtech.org` / `imsglobal.org`).

> **How to read priority:** **Must-have** = table-stakes for a modern LMS / already conformant, keep it. **Strategic** = high commercial value, plan it. **Nice-to-have** = adopt if a product pillar needs it. **Legacy** = read/import only, don't build new. **Deprecated** = ignore except one-off migration.

---

## 1. LTI family (tool integration) — the core of the plugin platform

| Spec | Version (2026) | Priority | One-line |
|---|---|---|---|
| **LTI 1.3 core** | 1.3 Final (2019) | Must-have | Secure tool launch via OIDC + OAuth2 + RS256-signed JWTs over TLS. |
| **LTI Advantage** (bundle) | Final (2019) | Must-have | LTI 1.3 + Deep Linking + NRPS + AGS. **Platforms can only certify "Advantage Complete" — no partial tier.** |
| **Deep Linking 2.0** | 2.0 Final (2019, upd. 2023) | Must-have | Instructor browses/selects tool content; tool returns launchable items. |
| **Names & Role Provisioning (NRPS) 2.0** | 2.0 Final (2019) | Must-have | OAuth2-scoped roster/roles REST endpoint for tools. |
| **Assignment & Grade Services (AGS) 2.0** | 2.0 Final (2019) | Must-have | Tools create gradebook line items, post scores, read results. |
| **Dynamic Registration** | 1.0 Candidate Final (2020) | Strategic | Automated tool↔platform registration (OIDC DCR). Huge onboarding-friction reducer. |
| **LTI Resource Search** | 1.0 Final (2018) | Nice-to-have | REST search of content repositories → launchable links. Niche. |
| **Content-Item Message 1.0** | Final (2016) | Legacy | LTI 1.1-era content selection. Superseded by Deep Linking 2.0. |
| **LTI Membership Service 1.0** | Final (2016) | Legacy | LTI 1.1-era roster. Superseded by NRPS 2.0. |
| **LTI 1.1 / LTI 2.0 Tool Proxy** | — | Deprecated | OAuth1-era launch. Keep only for old-tool backward compat. |

**LTI 1.3 platform MUSTs (conformance):** OIDC third-party-initiated login (verify `redirect_uri`); RS256-signed JWT launches (symmetric crypto forbidden); TLS on all endpoints; a JWKS well-known URL; per-integration `deployment_id` + issued `client_id` (one `client_id` across many deployments for multi-tenant); required `LtiResourceLinkRequest` claims (`message_type`, `version`, `deployment_id`, `target_link_uri`, `resource_link.id`, `sub`, `roles`).

**Deep Linking MUSTs:** signed `LtiDeepLinkingRequest` with `deep_linking_settings` (`deep_link_return_url`, `accept_types`, `accept_presentation_document_targets`); accept/persist `ltiResourceLink|link|file|html|image`; process the `LtiDeepLinkingResponse` and echo the `data` claim.

**NRPS MUSTs:** Memberships GET endpoint, OAuth2 scope `contextmembership.readonly`, media type `application/vnd.ims.lti-nrps.v2.membershipcontainer+json`, RFC 8288 pagination, `namesroleservice` claim in launches, per-context access control.

**AGS MUSTs:** `lti-ags/claim/endpoint` claim; Line Item service (GET/POST `/lineitems`, GET/PUT/DELETE `/lineitem/{id}`); Score service (POST `/lineitem/{id}/scores`); Result service (GET `/lineitem/{id}/results`); four scopes: `lineitem`, `lineitem.readonly`, `result.readonly`, `score`.

**"LTI Advantage Complete" certification** (only platform tier): pass LTI 1.3 core (4 Student/Instructor payload tests, with + without PII) **plus all three** services. No partial credit.

---

## 2. Rostering / SIS / analytics / API

| Spec | Version (2026) | Priority | One-line |
|---|---|---|---|
| **OneRoster** | 1.2 Final (2022); CSV 1.2.1 (2023) | Must-have (K-12) | SIS↔LMS exchange of roster, gradebook, resources. REST + CSV bindings, each certifiable. |
| **Edu-API** | 1.0 Candidate Final (2025) | Nice-to-have (higher-ed); watch | Higher-ed analog to OneRoster. REST+JSON, OAuth2. API surface may still shift. |
| **Caliper Analytics** | 1.2 Final (2020) | Strategic | Learning-activity telemetry (actor–action–object events, JSON-LD, Sensor API). 15 metric profiles, certified per profile. |
| **Learning Information Services (LIS)** | 2.0.1 Final (2013) | Deprecated | SOAP-era rostering. Superseded by OneRoster. |
| **Data Privacy** | 1.0 Final (2020) | Must-have (market) | ~20-question privacy-disclosure rubric (Data Collected / Security / Sharing / Advertising). Underpins TrustEd Apps seal. **Disclosure + process, not code.** |
| **Security Framework** | 1.1 Final (2021) | Must-have (foundational) | Normative OAuth2/OIDC/JWT patterns all other specs reference. Satisfied implicitly by doing LTI 1.3 + OneRoster auth correctly. Not independently certifiable. |
| **TrustEd Apps** | Active program | Strategic (commercial) | Privacy/security/accessibility vetting + certification seal. Procurement gate in US K-12/gov. Orthogonal to LTI technical conformance. |
| **Access For All (AfA)** | 2.0 Final (ISO/IEC 24751) | Nice-to-have / niche | Accessibility-needs + resource-accessibility metadata (DRD + PNP). For accessibility, WCAG 2.2 delivers more practical value. |

**OneRoster structure:** three independently-certifiable subsets — **Rostering** (orgs, sessions, courses, classes, users, enrollments), **Gradebook/Grade Exchange** (categories, lineItems, results, scoreScales), **Resources**. **REST binding** = 81 endpoints, HTTPS, JSON, OAuth2 client-credentials. **CSV binding** = up to 22 files, only `manifest.csv` required, bulk/delta modes. REST and CSV certify separately, as Provider and/or Consumer.

**Caliper metric profiles (15):** Annotation, Assessment, Assignable, Feedback, Forum, Grading, Media, Reading, Resource Management, Search, Session, Survey, Tool Launch, Tool Use, General. Conformance claimed per profile. (xAPI is the common alternative.)

---

## 3. Content & assessment packaging

| Spec | Version (2026) | Priority | One-line |
|---|---|---|---|
| **Common Cartridge (CC)** | 1.3 Final (deployed); 1.4 Candidate Final (forward) | Must-have | Portable course/content zip (`imsmanifest.xml` + resources). 1.4 adds LTI 1.3 + QTI 3.0. |
| **Thin Common Cartridge** | 1.3 Final | Must-have (K-12/publisher) | CC profile shipping only LTI links + metadata + CASE alignments; no bundled content. |
| **QTI** | **3.0 Final (2022) — current cert target**; 2.2 legacy; 2.1 retired | Must-have (3.0 target) | Assessment item/test/results interchange. 3.0 = HTML5, native accessibility (absorbs APIP), PCI, CAT. |
| **CASE** | **1.1 Final (2025)**; 1.0 superseded | Must-have (if standards-driven) | Machine-readable academic standards/competencies. JSON + REST (`/ims/case/v1p1`); CFDocument/CFItem/CFAssociation. |
| **APIP** | 1.0 Final (2014) | Deprecated (as standalone) | Accessible assessment items. Absorbed into QTI 3.0's native accessibility. |
| **Content Packaging (CP)** | 1.1.4 Final; 1.2 profile used by QTI 3.0 | Must-have (implicit) | The `imsmanifest.xml`+zip foundation CC/QTI build on. You get it by implementing CC/QTI. |
| **Metadata / LOM** | IEEE LOM (1.3 legacy) | Legacy (read-only) | Learning-resource metadata in packages. Modern discovery moved to LRMI/schema.org. |

**CC MUSTs:** root `imsmanifest.xml`, ZIP delivery, schema-valid XML; assessments profile QTI 1.2.1 (6 item types); resource types incl. Basic LTI links; importers MUST degrade gracefully, never hard-fail. **QTI 3.0** is the 2026 certification target (2.1 retired end-2023, certs expired end-2024); keep QTI 2.2 read-compat as a legacy on-ramp.

---

## 4. Digital credentials / learner records (Verifiable-Credentials era)

| Spec | Version (2026) | Priority | One-line |
|---|---|---|---|
| **Open Badges (OB) 3.0** | **Final (2024)** | Strategic must-have | Achievement badge re-based as a **W3C Verifiable Credential** — cryptographically signed, learner-owned. |
| **Comprehensive Learner Record (CLR) 2.0** | **Final (2025)** | Strategic (higher-ed/workforce) | Verifiable "digital transcript" wrapping many OB 3.0 achievements. Cheap once OB 3.0 exists. |
| **W3C Verifiable Credentials 2.0** | W3C Recommendation | Must-have (foundational) | The signed/holder-controlled credential envelope OB 3.0 + CLR 2.0 profile. |
| **Open Badges 2.1** | Final | Legacy (read/import) | JSON-LD hosted/baked badges + Badge Connect API. Don't build new issuance on it. |
| **CLR 1.0** | Final | Deprecated | Pre-VC. Go straight to 2.0. |
| **ePortfolio / LIP** | 1.0 Final | Deprecated | XML-era learner portfolio. Migration-only. |

**OB 3.0 issuer MUSTs:** emit `OpenBadgeCredential` as a VerifiableCredential (`issuer`, `credentialSubject`, `Achievement` with skill/CASE alignment, ≥1 cryptographic `proof`); support Data Integrity cryptosuites (`eddsa-rdfc-2022`, `ecdsa-sd-2023`) and/or VC-JOSE-COSE (JWT) proofs; image baking; OAuth2 Badge Connect endpoints. Certifiable as Issuer/Displayer/Host. **CLR 2.0** is a VC wrapper over OB 3.0 — an OB-3.0-capable platform is most of the way there.

---

## The certification landscape (summary)

- **LTI Advantage Complete** — the flagship platform cert; all-or-nothing (LTI 1.3 + DL + NRPS + AGS).
- **OneRoster** — per subset × binding × role.
- **QTI 3.0**, **Common Cartridge**, **Caliper** (per profile), **CASE 1.1**, **Open Badges 3.0** (Issuer/Displayer/Host), **CLR 2.0** — each has its own conformance suite.
- **TrustEd Apps / Data Privacy** — a procurement-trust seal, not a technical conformance test.
- All require **paid 1EdTech membership**; certified products list on imscert.org.

**The 2026 north star for this LMS:** keep **LTI Advantage Complete** conformance through the migration (non-negotiable — it's the plugin platform), add **OneRoster** for rostering interop, move assessments toward **QTI 3.0**, adopt the **Data Privacy** rubric for market trust, and build new credentialing on **Open Badges 3.0 as W3C Verifiable Credentials**. See the compliance-gap audit (`1edtech-compliance-audit.md`) for what the fork does/doesn't do today and the sequenced plan.
