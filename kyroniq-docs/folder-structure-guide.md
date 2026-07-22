# Folder Structure Guide — Canvas LMS (Kyroniq fork)

**Date:** 2026-07-21
**Purpose:** Document the current structure, and define where new code goes so the fork stays maintainable, modular, and separation-of-concerns clean — **without breaking Rails conventions or the ability to rebase on upstream Instructure.**

---

## Verdict first (read this before anything else)

**Do NOT wholesale-restructure this repository. It would be actively harmful.** Three hard constraints make a "move everything into a cleaner tree" project a net negative:

1. **Rails + Zeitwerk bind directory paths to code identity.** `app/models/lti/tool_configuration.rb` *must* define `Lti::ToolConfiguration`. Moving or renaming a directory renames the constant and breaks autoloading, `require` paths, STI type strings stored in the DB, and polymorphic `*_type` columns. This isn't style — it's load-bearing wiring across 308k lines of Ruby.

2. **The fork's entire value depends on staying rebase-close to upstream** (see `audit-reports/00` + `05`). Every file you move creates a permanent merge conflict against `instructure/canvas-lms`. Restructure the tree and you convert cheap `git merge upstream/master` into a quarterly manual reconciliation of thousands of moved files. You would be trading a clean-looking tree for the loss of every upstream security patch.

3. **AGPL-3.0 means divergence buys nothing.** Your fork must be publishable anyway; reorganizing shared code doesn't create differentiation — it only creates maintenance debt.

**So this guide does two useful things instead:**
- **Documents** the current structure so it's legible (the real gap — it wasn't written down).
- **Defines the target structure for the code you own and add** — new services, new UI features, and proprietary extensions — where you have full freedom and where good structure actually compounds.

The rule: **inherited code keeps upstream's structure untouched; code you author follows the modular conventions below.**

---

## Current structure (annotated map)

```
canvas-lms/
├── app/                    # Rails MVC — DO NOT restructure (Zeitwerk + upstream)
│   ├── controllers/        # HTTP entry points (113k lines; some god controllers — see audit 02)
│   ├── graphql/            # GraphQL types + mutations (parallels REST — dual surface)
│   ├── models/             # ActiveRecord + domain; namespaced by subdir (lti/, quizzes/, …)
│   ├── services/           # ★ Service objects — WHERE YOUR NEW LOGIC GOES (24 domains today)
│   ├── serializers/        # JSON serializers (underused — most shaping is in lib/api/v1)
│   ├── presenters/         # View-model layer
│   ├── messages/           # Notification templates
│   ├── middleware/         # Rack middleware (RequestThrottle lives here)
│   ├── observers/          # ActiveRecord observers (legacy pattern)
│   ├── helpers/  views/  stylesheets/
├── lib/                    # Business logic not tied to a model (104k lines, 808 files)
│   ├── api/                # ★ REST serialization mixins (Api::V1::* — 121 files)
│   ├── canvas/             # Core framework extensions
│   ├── lti/  sis/  cc/     # Big domain libs (LTI, SIS imports, Common Cartridge)
│   ├── data_fixup/         # One-off data migrations (backfills)
│   └── …
├── ui/                     # Frontend — feature-modular (this part is already well-structured)
│   ├── features/           # 232 feature dirs — one per screen/product area
│   ├── shared/             # Cross-feature React/JS
│   ├── boot/  engine/  ext/
├── packages/               # 36 JS workspace packages (incl. vendored jQuery-plugin forks)
├── gems/                   # 53 vendored first-party Ruby gems
│   └── plugins/            # 6 Canvas plugins (account_reports, qti_exporter, …) — engine pattern
├── config/                 # Rails config + 35 *.yml.example files
├── db/migrate/             # 95 migrations (aggressively squashed — see audit 03)
├── spec/                   # RSpec (946k lines — 3:1 test-to-code ratio)
├── build/  ui-build/       # Docker + rspack build tooling
├── doc/                    # Upstream's own docs
├── Docs/                   # ★ YOUR docs (audit reports, this guide) — see layout below
├── bin/  script/  scripts/ # Executables (note: three overlapping dirs — minor smell)
└── patches/  hooks/  inst-cli/  vendor/
```

★ = areas you actively own or extend.

**Assessment:** the structure is *good for what it is* — a mature Rails monolith with disciplined domain namespacing in `app/models`, a real (if young) `app/services` layer, an already-modular `ui/features` frontend, and an engine-based plugin system in `gems/plugins`. It reads as sprawling only because the domain is enormous, not because it's disorganized.

---

## Where new code goes (the modular conventions)

These apply to **code you author**. They mirror the service-layer rule in `audit-reports/02` and `07`.

### 1. Backend domain logic → `app/services/<domain>/`

Every new multi-step write operation is a service object under a domain folder, not a fat controller method or a new god-model method.

```
app/services/
└── grading/                          # domain folder = bounded context
    ├── application_grading_service.rb # base class (mirror existing ApplicationService)
    ├── recompute_scores.rb            # one verb = one class, one responsibility
    ├── apply_late_policy.rb
    └── recompute_scores_spec-adjacent # tested 1:1 in spec/services/grading/
```

Rules:
- **One class = one operation** (`Grading::RecomputeScores`, not `GradingService.do_everything`).
- **Params in, result out.** No `@current_user`/`session` reach-throughs — pass them explicitly so jobs and GraphQL can call the same service.
- **Both REST and GraphQL call the service** — never reimplement logic in a mutation (kills the dual-API drift risk from audit 02).
- Mirrors the existing `app/services/courses/`, `app/services/submissions/` folders — you're extending an established pattern, not inventing one.

### 2. Frontend → `ui/features/<feature>/` (already the convention — keep it)

```
ui/features/gradebook/
├── react/          # components
├── graphql/        # feature-scoped queries
├── utils/
└── __tests__/      # colocated tests
```

Rules for new features:
- New code is **function components + hooks**, TypeScript, react-query for fetching, zustand for client state (the sanctioned stack from audit 04).
- **No new `jquery/` or `backbone/` subdirs** — the ratchet (audit 07, Phase 0.3) enforces this.
- Shared logic promoted to `ui/shared/` only when a second feature needs it (avoid premature sharing).

### 3. Proprietary / differentiating features → **separate engine or service, NOT commingled**

This is the most important structural decision and it's an **AGPL requirement**, not a preference (audit 05):

```
Option A — Rails engine plugin (in-process, still must be publishable):
gems/plugins/kyroniq_<feature>/
├── app/                # engine's own MVC
├── lib/
├── config/routes.rb
└── kyroniq_<feature>.gemspec

Option B — Separate service + LTI tool (TRUE isolation, keeps IP closed):
  a standalone repo/service that talks to Canvas over LTI 1.3 / REST / GraphQL.
```

- **Closed-source IP → Option B.** LTI is Canvas's own extension model — the paved road. Anything linked into the Canvas process is AGPL-exposed.
- **Open-but-modular add-ons → Option A.** The `gems/plugins/` engine pattern already isolates concerns cleanly and survives upstream rebases far better than editing `app/` directly.

### 4. Prefer plugins over `app/`/`lib/` edits for anything reversible

Every line you add to core `app/` or `lib/` is a future merge conflict. Every line in a `gems/plugins/kyroniq_*` engine is conflict-free. **Structure new work as a plugin whenever the extension points allow it.**

---

## `Docs/` folder — the one place to structure freely

This is yours, unconstrained by Rails. Proposed layout:

```
Docs/
├── README.md                     # index / table of contents for all docs
├── audit-reports/                # ← already here (00–07)
│   ├── 00-executive-summary.md
│   ├── 01..06 findings
│   └── 07-implementation-plan.md
├── architecture/                 # how the fork is structured & why
│   ├── folder-structure-guide.md # ← move this file here
│   ├── service-layer-conventions.md
│   └── upstream-rebase-strategy.md
├── runbooks/                     # ops: deploy, shard-split, config assertions
├── decisions/                    # ADRs — one file per architectural decision
│   └── 0001-stay-rebase-close-to-upstream.md
└── onboarding/                   # dev setup, "where does X live"
```

Rules:
- **ADRs (`decisions/`)** capture *why* — the highest-value doc type for a 2-year handoff. Number them, never delete, supersede with a new one.
- **`README.md` at Docs root** is the entry point; every subfolder gets one line.

---

## Minor structural cleanups that ARE safe (low risk, fork-local)

These don't fight Rails or upstream because they touch your-own or clearly-redundant areas:

| Cleanup | Why safe | Effort |
|---|---|---|
| Organize `Docs/` per the layout above | Your folder, no code impact | S |
| Consolidate `bin/` vs `script/` vs `scripts/` **only for scripts you added** | Leave upstream's; group yours under `scripts/kyroniq/` | S |
| Add a `CODEOWNERS` mapping your-owned paths (`app/services/*`, `gems/plugins/kyroniq_*`, `Docs/`) | Additive; clarifies responsibility | S |
| Add `.github/` PR template referencing the service-layer + no-god-file rules | Additive governance | S |
| `graphify-out/` → add to `.gitignore` (build artifact, currently untracked) | Prevents accidental commits | S |

---

## What "great folder structure" means *for this specific repo*

The factors you named, mapped to what actually delivers them here:

- **Easy maintenance** → *don't diverge from upstream.* The cheapest maintenance is inheriting Instructure's patches. A "cleaner" tree that blocks rebases is the opposite of maintainable.
- **Clarity** → *documentation, not relocation.* The structure was fine; it was undocumented. This guide + `Docs/` fixes clarity at zero risk.
- **Separation of concerns** → *the service layer + plugin engines.* Enforce "logic in services, HTTP in controllers, persistence in models" for new code (audit 07 Phase 5). That's real SoC; moving folders is cosmetic SoC.
- **Modularity** → *`ui/features/`, `app/services/<domain>/`, `gems/plugins/`.* Three genuine module systems already exist. Use them for new work instead of adding to god files.
- **Responsibility** → *`CODEOWNERS` + ADRs.* Ownership is a people/docs problem, not a directory problem.

**Bottom line:** the highest-leverage "restructuring" here is **not moving a single existing file.** It's (1) writing down the structure that exists, (2) enforcing a modular convention for new code, and (3) isolating everything you build into services/plugins/LTI so the fork stays patchable and your IP stays yours.
