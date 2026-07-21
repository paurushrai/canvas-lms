# 02 — Backend Code Quality & Architecture

Rails 8.0 / Ruby 3.4 monolith. **Measured:** `app/` = 308,979 lines Ruby (688 model files = 130,216 lines; controllers = 113,999 lines), `lib/` = 808 files / 104,238 lines, `spec/` = 946,504 lines, 54 internal gems, 6 plugins.

---

### [IMPACT: Critical] God models: five core models total ~21,000 lines and ~1,600 methods

**Location:** `app/models/course.rb`, `abstract_assignment.rb`, `user.rb`, `submission.rb`, `account.rb`

| File | Lines | `def` count | Save-lifecycle callbacks | `include`s |
|---|---|---|---|---|
| course.rb | 5,153 | 356 | 33 | 23 |
| abstract_assignment.rb | 4,834 | 354 | 14 | 17 |
| user.rb | 4,149 | 341 | 6 | 12 |
| submission.rb | 3,944 | 280 | 43 | 6 |
| account.rb | 3,106 | 285 | 13 | 14 |

`app/models/concerns/` is empty (0 files) — concerns scattered across `lib/` and model namespaces instead of a canonical location. `assignment.rb` (400 lines) is a thin STI shell over `AbstractAssignment` (introduced for checkpoints/SubAssignment) — the god class was renamed, not decomposed.

**Issue:** Every domain concern (grading, licensing, SIS stickiness, LTI, pacing, career/horizon, syllabus versioning) accretes onto 5 files. Any change touches a 4–5k-line blast radius; merge conflicts and reviewer blindness are structural.

**Recommendation:** Freeze growth — lint rule blocking net-new lines on these 5 files; new behavior goes into `app/services/<domain>/` or extracted POROs. Do not attempt a big-bang split.
**Pros:** Stops compounding; new code independently testable; reviewability recovers.
**Cons/risks:** Effort M (governance) to XL (actual extraction); extraction risks callback-ordering drift. Freeze-first is near-zero breakage risk.

---

### [IMPACT: Critical] Fat controllers: 114k lines of controller code, business logic inline

**Location:** `app/controllers/courses_controller.rb`, `users_controller.rb`, `accounts_controller.rb`

**Evidence:** Top sizes: courses_controller.rb 4,779; application_controller.rb 3,764; users_controller.rb 3,688; accounts_controller.rb 2,589; lti/registrations_controller.rb 2,386; 14 controllers over 1,400 lines. `CoursesController#update` (line 3330) is **349 lines** of inline domain logic: per-field permission stripping, SIS stickiness (`:3382-3390`), account/term reassignment, grading-standard swapping, post-policy application — interleaved with `params.delete` mutation.

**Issue:** Update semantics for a Course exist only as an imperative 349-line action — unreachable from GraphQL mutations, jobs, or SIS imports without duplication (and it is duplicated — see dual-API finding).

**Recommendation:** Extract a `Courses::Update` service object (params-in, result-out) consumed by both REST and GraphQL. Target the top 5 controllers' write actions only.
**Pros:** Single source of truth for authz-sensitive update logic; unit-testable without request specs.
**Cons/risks:** Effort L per controller; medium breakage risk (subtle param-mutation order dependencies) — needs the existing extensive request specs as safety net.

---

### [IMPACT: High] `ApplicationController` is itself a god object

**Location:** `app/controllers/application_controller.rb`

**Evidence:** 3,764 lines, 233 methods, inherited by every request path. Only 9 files in `app/controllers/concerns/`.
**Issue:** Cross-cutting concerns (context resolution, JS env, masquerading, K5 mode, permissions helpers) live in one namespace every controller shares — private helper names collide globally; cold-start comprehension cost is extreme.
**Recommendation:** Carve into concerns by area (`ContextResolution`, `JsEnvironment`, `Masquerade`) with no behavior change — pure `include` extraction.
**Pros:** Navigability, ownership boundaries, safer overrides.
**Cons/risks:** Effort M; low breakage risk if mechanical (same method names/visibility).

---

### [IMPACT: High] Callback web on `Submission`: 43 save-lifecycle hooks with cross-object writes

**Location:** `app/models/submission.rb:477-570`

**Evidence:** 12 `before_save` + 23 `after_save` + create/update hooks in one contiguous block: `touch_user`, `touch_graders`, `update_assignment`, `update_final_score`, `update_quiz_submission`, `create_alert`, `grade_change_audit`, `create_audit_event!` (`:491-508`). `Course` has 33 (`course.rb:342-397`).
**Issue:** A single `submission.save` fans out to Users, Assignments, Enrollments, Scores, audit stores, and job queues — hidden coupling, non-obvious write amplification on grading hot paths, untestable in isolation. Callback *order* is load-bearing (`user.rb:72` documents "include after other callbacks are defined").
**Recommendation:** No new callbacks (custom rubocop cop); route new side effects through explicit domain events or the `delay` job layer at the service boundary.
**Pros:** Halts coupling growth; grading-path performance becomes auditable.
**Cons/risks:** Effort S (cop) / XL (unwinding existing — don't). Removing existing callbacks is high breakage risk; freeze only.

---

### [IMPACT: High] Dual API surface: GraphQL fully parallels REST — double maintenance

**Location:** `app/graphql/` vs `app/controllers/*api*` + `lib/api/`

**Evidence:** GraphQL: 390 files / 30,668 lines, 111 mutations, 185 types. REST: 67 `*api*` controllers + `lib/api/` 121 files / 15,040 lines. Overlapping write paths for the same domains (`mutations/create_assignment.rb`, `create_submission.rb`, `post_assignment_grades.rb` vs `assignments_api_controller.rb` 1,910 lines, `submissions_api_controller.rb` 1,798 lines).
**Issue:** Authorization, validation, side effects implemented twice per feature. Drift between surfaces is a correctness and security risk (a permission check fixed in REST but not GraphQL).
**Recommendation:** Mandate shared service objects as the only place authz+mutation logic lives; both surfaces become thin adapters. PR-review checklist item: "does the other API surface need this change?"
**Pros:** Eliminates the classic dual-API CVE pattern; halves feature cost long-term.
**Cons/risks:** Effort XL to retrofit; apply go-forward only (S per feature). Low breakage for new code.

---

### [IMPACT: High] Service layer exists but is inconsistent and marginal

**Location:** `app/services/`

**Evidence:** 40 entries with an `ApplicationService` base class (785B), mostly new features (ai_experiences, checkpoints, course_pacing, visibility, peer_review). Core domains (enrollment, grading, course lifecycle) live in 130k lines of models + 114k lines of controllers. No interactor/dry-rb gem (0 matches).
**Issue:** Two architectures coexist with no rule for which wins; new engineers copy whichever file they open first — the god files win by gravity.
**Recommendation:** Write the rule in CLAUDE.md/AGENTS.md: all new multi-step writes go through `app/services/<domain>/`; models keep only persistence + invariants. Enforce in review.
**Pros:** Cheap (docs + review culture); compounds correctly.
**Cons/risks:** Effort S; zero breakage; risk is only non-adoption without enforcement.

---

### [IMPACT: Medium] Old quiz engine fully alive alongside New Quizzes

**Location:** `app/models/quizzes/`, `app/controllers/quizzes/`

**Evidence:** 94 model files (10,583 lines), 18 controllers, 132+ quiz-related Ruby files, `quiz_serializer.rb` (460 lines — largest serializer) + `quizzes_next/quiz_serializer.rb` shim. 23 model files reference `new_quizzes`/`quiz_lti` interop.
**Issue:** New Quizzes is an external LTI tool, so classic quizzes can never be deleted while any tenant has data — permanent double maintenance + interop shim code.
**Recommendation:** Ring-fence: classic quizzes read-mostly, no new features; route migration-tooling investment toward content migration so a sunset date becomes possible.
**Pros:** Caps ongoing cost; clarifies where quiz bugs get fixed.
**Cons/risks:** Effort S (policy) / XL (actual sunset — multi-year, tenant-data dependent). Product decision.

---

### [IMPACT: Medium] N+1 risk pattern in controllers; no static guard (bullet absent)

**Location:** `app/controllers/users_controller.rb:3185-3196`

**Evidence:** `grades_from_enrollments` calls `enrollment.course.grants_any_right?` and `computed_current_score` per enrollment in a loop; 18 `.each/.map do` loops in users_controller alone; `bullet` gem: 0 matches. Mitigations exist: 63 GraphQL batch loaders (`app/graphql/loaders/` with a README mandating them), 222 `preload/includes/eager_load` calls in controllers, homegrown `app/services/n_plus_one_detection/` wired into `application_controller.rb`.
**Issue:** GraphQL is systematically protected; REST relies on per-author discipline with only after-the-fact sampling. Loops calling permission checks per row are avoidable.
**Recommendation:** Enable `prosopite`/`bullet` in dev/test (log-only); batch permission checks in hot dashboard/grades paths first.
**Pros:** Catches regressions at write time, not production APM.
**Cons/risks:** Effort S to enable, M to burn down; noisy at first on a codebase this size.

---

### [IMPACT: Medium] Serialization as controller mixins instead of serializers

**Location:** `lib/api/v1/` (121 files, 15,040 lines)

**Evidence:** `include Api::V1::*` appears 253 times across controllers; only 34 actual serializer classes exist in `app/serializers/` (2,511 lines).
**Issue:** JSON shaping lives in modules mixed into controller instances, implicitly depending on `@current_user`, `session`, controller helpers — impossible to test or reuse (jobs, GraphQL) without a controller. Largest hidden coupling surface after the models.
**Recommendation:** Go-forward rule: new JSON endpoints use standalone serializer objects taking explicit `(object, user, session)` args. Don't rewrite the 121 existing.
**Pros:** Testability; makes REST/GraphQL convergence possible.
**Cons/risks:** Effort S per new endpoint; retrofit XL, not worth it wholesale.

---

### [IMPACT: Medium] Jobs enqueued from `after_save`, not `after_commit`

**Location:** `app/models/submission.rb:489-511, 3692-3697, 1516-1523`

**Evidence:** `after_save :update_body_word_count_later` / `:submit_to_plagiarism_later` call `delay(...)` inside the save transaction; `submission.rb` has **0** `after_commit`, `course.rb` 1, `user.rb` 0.
**Issue:** Safe only while the jobs table lives in the same DB transaction as the model write. Under Switchman multi-DB topologies or a future queue move (SQS/ActiveJob), every one becomes a commit-race bug.
**Recommendation:** New enqueue-from-callback code must use `after_commit`; document the transactional-enqueue assumption where load-bearing.
**Pros:** Removes a whole bug class before any queue migration.
**Cons/risks:** Effort S go-forward; migrating existing is M with ordering risk (after_commit skips on rollback — the point, but changes test behavior with transactional fixtures).

---

### [IMPACT: Medium] `send_later` legacy remnants baked into method names

**Location:** `app/models/course.rb:1741,1758,1766`, `sis_batch.rb:201-278`, `content_migration.rb:688`

**Evidence:** 16 references to `send_later` survive as `*_without_send_later` method names and alias chains (`recompute_student_scores_without_send_later`), years after `delay()` replaced it. `sis_batch.rb:201` comment admits the rename is pending "once no jobs are being created anymore."
**Issue:** Not a bug — but names encode a dead API, and alias indirection exists purely for serialized-job compatibility long since drained.
**Recommendation:** Rename with a one-deploy shim, then delete.
**Pros:** Removes cognitive noise on the grading hot path.
**Cons/risks:** Effort S; only risk is in-flight serialized jobs referencing old names — keep alias one release.

---

### [IMPACT: Medium] Config: 35 `.yml.example` files + Vault, not Rails encrypted credentials

**Location:** `config/`, `lib/canvas/` (DynamicSettings)

**Evidence:** 35 `*.yml.example` vs 7 committed ymls; only `config/credentials.test.yml`; 21 `Rails.application.credentials` sites; secrets flow through Consul/Vault `DynamicSettings`.
**Issue:** Three config mechanisms coexist (ConfigFile ymls, Rails credentials, Vault). Right for Instructure-scale SaaS; for a fork/self-host, the 35-file dance is operational drag and split-brain makes "where does this setting live" a research task.
**Recommendation:** Don't fight it; document precedence order once. If forking hard, consolidate new settings into `Rails.application.credentials` + env.
**Pros:** Onboarding speed; fewer prod misconfigs.
**Cons/risks:** Effort S (docs) / L (consolidation touches deploy tooling). Low breakage if additive.

---

### [IMPACT: Low] Custom `Attachment` + InstFS instead of ActiveStorage — accepted legacy

**Location:** `app/models/attachment.rb`

**Evidence:** 2,826 lines; 46 InstFS references; **0** ActiveStorage references anywhere in `app/`+`config/`.
**Issue:** Predates ActiveStorage by a decade; carries its own dedup, quota, security-token, CDN logic. A god object, but migration touches every file-bearing feature and tenant data.
**Recommendation:** Explicit non-goal. Do not migrate; stop it growing (same freeze discipline).
**Pros of not migrating:** Avoids an XL high-breakage data migration for near-zero user value.
**Cons/risks:** Every hire must learn a bespoke file stack; ongoing but small.

---

### [IMPACT: Low] No Hotwire — deliberate React SPA, not a gap

**Evidence:** React/InstUI SPA with a `js_env` bridge in `application_controller.rb`; no turbo-rails/stimulus.
**Issue:** None per se — but the `js_env` bridge concentrates more weight into ApplicationController and couples every page to server-rendered ENV blobs.
**Recommendation:** No action; treat js_env extraction as part of the ApplicationController carve-up. Adopting Hotwire would be an XL rewrite with negative ROI.

---

### [IMPACT: Low] TODO/FIXME density low; commented-out code minimal

**Evidence:** 258 TODO + 8 FIXME + misc = 267 markers over ~413k lines (≈0.65/kloc — healthy). Tight-pattern commented-out code: 42 hits total.
**Issue:** Not a problem. The debt is architectural, not littered. **No action.**

---

### [IMPACT: Low — POSITIVE] Modern Rails plumbing is in good shape

**Evidence:** `config.autoloader = :zeitwerk` with deliberate inflections; Rails `~> 8.0.0`; `switchman-inst-jobs ~> 4.0`. Job hygiene strong: 277 `delay(`/`delay_if_production` sites, 83 `singleton:` (idempotent dedupe), 114 `n_strand` (per-tenant concurrency limits), 76 `max_attempts` — e.g. `submission.rb:3695-3697` uses `n_strand` keyed on `global_root_account_id` + a `singleton` key.
**Recommendation:** Codify the `n_strand`+`singleton` combo as the required default for new jobs.

---

### [IMPACT: Low — POSITIVE] Test signal is excellent, one caveat

**Evidence:** 946,504 spec lines vs 308,979 app lines — **3.06:1** across 3,165 spec files. Skips rare: 101 `skip "` + 17 `pending(` (~3.7% of files, trivial). Caveat: 516 Selenium spec files — a heavy, flaky-prone E2E tier dominating CI wall-time.
**Recommendation:** Lean on request/model specs for the service extractions; don't add new Selenium coverage for backend changes.

---

## Architecture assessment

A healthy-for-its-age, well-operated 20-year monolith: Zeitwerk on Rails 8, disciplined Switchman sharding, strong job idempotency, 3:1 test-to-code ratio that makes change survivable. **Single biggest structural risk: the five god models plus fat controllers acting as the de-facto service layer** — ~21k lines and ~1,600 methods where every domain's write path, 76+ save-lifecycle callbacks, and cross-object side effects converge, bottlenecking grading-path performance, correctness, and team velocity on files nobody can hold in their head. Second-order: the dual GraphQL/REST surface doubles every feature's cost and turns authz drift into a latent security risk precisely because there's no shared service layer. The right move is **not decomposition theater** (no microservices, no big-bang splits) but a hard growth freeze on the god files plus a mandatory service-object rule for new writes, letting the excellent test suite absorb incremental extraction of the top 5 controller actions. For this fork: build new capability exclusively in `app/services/` + GraphQL loaders, ring-fence `Attachment`/classic quizzes/yml config sprawl as legacy, and never add a callback to `Submission`.
