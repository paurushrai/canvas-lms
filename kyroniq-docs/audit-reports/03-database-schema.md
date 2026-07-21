# 03 — Database Schema & Data Layer

PostgreSQL. Evidence from grep/read of migrations, models, config. Multi-tenant, sharded via Switchman.

---

### [IMPACT: High] 82 YAML-serialized text columns — opaque to SQL, deserialization surface

**Location:** `app/models/*.rb`, e.g. `account.rb:202` (`serialize :settings, type: Hash`), `content_migration.rb:40`, `plugin_setting.rb:24`, `context_module.rb:42-43`
**Evidence:** 82 `serialize` declarations; only 4 use a JSON coder; 2 explicitly widen YAML `permitted_classes: [Symbol, Class]` (plugin_setting, content_migration). Schema already has 45 `json/jsonb` columns in the init migration — jsonb adoption exists but is partial.
**Issue:** YAML-in-text columns (`Account#settings`, `ContextModule#completion_requirements`, `Submission#turnitin_data`) can't be queried, indexed, or validated in Postgres; every read pays Ruby deserialization; `permitted_classes: [Class]` re-opens a known Psych deserialization hazard class if any write path is attacker-influenced.
**Recommendation:** Freeze the pattern (lint rule: no new `serialize`); migrate hot columns (Account.settings, Course.settings) to jsonb with dual-write + backfill via the existing DataFixup machinery.
**Pros:** SQL-queryable settings (kills "load whole row to read one flag"), GIN indexability, removes Psych risk, smaller rows.
**Cons/risks:** Accounts/courses tables are huge across shards — backfill must be batched per-shard; Symbol-keyed YAML → JSON string keys is a silent behavior change; weeks of dual-write soak.

---

### [IMPACT: High] `workflow_state` string soft-delete on ~137 tables, no Postgres enums

**Location:** init migration (137 × `t.string :workflow_state`, most `limit: 255`); 1,786 `workflow_state` references in `app/models`
**Evidence:** Zero `create_enum` in `db/migrate`. Rows never die: `'deleted'` rows stay forever. Mitigation exists — 53 workflow_state index lines in init, heavy partial indexes (`where: "workflow_state<>'deleted'"`).
**Issue:** varchar state on every hot table costs 8–16 bytes/row vs 4 for enum/smallint at billions of rows; every index containing it inflates; typo states are representable (only 26 CHECK constraints across 286 tables).
**Recommendation:** Don't convert to PG enums (ALTER TYPE pain across thousands of shard DBs); add CHECK constraints (`NOT VALID` + `VALIDATE CONSTRAINT`) on the top-10 hottest tables; keep expanding partial-index discipline.
**Pros:** Catches invalid-state bugs at the DB, near-zero write overhead, no downtime with NOT VALID.
**Cons/risks:** Every new state requires a constraint migration across all shards; validation scan on multi-TB tables runs off-peak.

---

### [IMPACT: High] Unbounded hot tables have no partitioning — sharding is the only backstop

**Location:** init migration (submissions, enrollments, asset_user_accesses, content_tags, attachments); `20141109202906_create_initial_partitions.rb`
**Evidence:** `CanvasPartman` (in-repo gem, no pg_partman) partitions only: `Message`, `SimplyVersioned::Version`, `Quizzes::QuizSubmissionEvent`, 6+ `Auditors::ActiveRecord::*Record`. Submissions/enrollments/AUA are monolithic per shard. AUA writes cheapened via `aua_logs_0..6` day-partition tables with compaction.
**Issue:** A single large tenant shard's `submissions`/`versions`-adjacent tables grow monotonically; vacuum, reindex, backfill windows stretch; `graded_at` already needed a BRIN index — a symptom of append-heavy scale.
**Recommendation:** Accept for now (shard-splitting is Instructure's real lever), but define a per-shard row-count SLO and a shard-split runbook; extend canvas_partman to `versions` retention pruning if not already dropping old partitions.
**Pros:** Predictable maintenance windows, bounded vacuum cost.
**Cons/risks:** Native partitioning retrofit on submissions is effectively a table rewrite — not worth it while shard-splitting works; canvas_partman is date-based only.

---

### [IMPACT: Medium] page_views has a dual storage path; the DB path is a growth bomb

**Location:** `app/models/page_view.rb:119-136, 199-213`
**Evidence:** `PageView.pv4?` gates reads to an external "pv4" service (`Setting.get("read_from_pv4")`, `pv4_client`); fallback `db?` path writes rows to an unpartitioned `page_views` table.
**Issue:** Any deployment (like this fork) not running Instructure's proprietary pv4 service silently accumulates page_views in Postgres: highest-velocity table in the app, no partitioning, no TTL.
**Recommendation:** Decide the storage backend explicitly. If DB: add canvas_partman monthly partitions + retention drop. If not needed: disable page view logging.
**Pros:** Prevents the common "self-host DB is 80% page_views" failure mode.
**Cons/risks:** Retrofitting partitioning onto a populated page_views requires copy-swap; losing history if retention is aggressive.

---

### [IMPACT: Medium] delayed_jobs queue lives in Postgres (inst-jobs) — hot-row contention by design

**Location:** `20101216224513_create_delayed_jobs.rb`
**Evidence:** Queue-in-DB with strand/singleton semantics; `switchman-inst-jobs 4.3.2` shards the queue; `database.yml.example` comment "do not create a queue: section for your test environment" implies a dedicated queue DB in prod.
**Issue:** High-churn insert/lock/delete causes table+index bloat; vacuum pressure competes with OLTP if co-located.
**Recommendation:** Run the queue on its own database/cluster (supported via `queue:` config); monitor dead-tuple ratio; aggressive per-table autovacuum.
**Pros:** Isolates queue churn from tenant queries; transactional enqueue preserved.
**Cons/risks:** One more cluster to operate; cross-DB enqueue loses same-transaction guarantees for some paths.

---

### [IMPACT: Medium] 105 polymorphic associations — no referential integrity possible on those edges

**Location:** `app/models` (105 `polymorphic:` across ~60 files), e.g. `announcement.rb:22`
**Evidence:** Typed-list polymorphism (better than open `polymorphic: true` — zero open form). Init migration has 71 `context_id/context_type` composite index references. Init carries `rubocop:disable Migration/PolymorphicAssociations` — a cop prevents new ones.
**Issue:** No FK can cover `(context_type, context_id)`; orphaned context rows prevented only app-side; every polymorphic query needs the composite index and can't use FK-driven join elimination.
**Recommendation:** Keep the cop enforced; consider generated-column + partial FK only if orphan bugs actually surface (they mostly don't, given soft delete).
**Pros:** Orphan prevention at DB level for critical edges.
**Cons/risks:** Partial-FK-via-generated-columns adds columns to giant tables; likely not worth it.

---

### [IMPACT: Medium] Hand-rolled counter caches with drift-by-design

**Location:** `conversation.rb:203`, `conversation_participant.rb:643` (`GREATEST(unread_conversations_count + ?, 0)`), `abstract_assignment.rb:3933` (`needs_grading_count`)
**Evidence:** 0 uses of Rails `counter_cache:`; 93 model files reference `_count` columns; recovery paths exist (`reset_unread_conversations_counter`).
**Issue:** Raw SQL increments outside model callbacks drift under races/partial failures; `GREATEST(...,0)` proves drift is expected.
**Recommendation:** Keep the pattern (shard-safe, lock-cheap) but ensure every counter has a scheduled reconciliation fixup; don't add new counters without one.
**Pros:** Self-healing counters, fewer "unread badge wrong" tickets.
**Cons/risks:** Reconciliation jobs across shards are expensive; run in maintenance windows (Switchman `next_maintenance_window`).

---

### [IMPACT: Medium] Cross-shard query fan-out — 47 `with_each_shard` call sites

**Location:** `app/` + `lib/` (47); `config/initializers/switchman.rb:185-224`, `Canvas::CrossRegionQueryMetrics.attach_to(:active_record)`
**Evidence:** Switchman 4.2.4; global IDs = `shard_id * IDS_PER_SHARD + local_id`; cross-region work pushed to delayed jobs per region rather than synchronous queries — correct design. Cross-region query metrics instrumentation exists (accidental cross-region reads were a real enough problem to instrument).
**Issue:** Each `with_each_shard` site is O(number-of-shards) latency and a partial-failure surface (shard 40/200 down → incomplete results with no marker unless the caller handles it).
**Recommendation:** Audit the 47 sites for user-facing request paths (vs jobs); anything synchronous should be jobbed or cached.
**Pros:** Removes tail-latency cliffs as shard count grows.
**Cons/risks:** Moving to async changes UX semantics (eventually-consistent lists).

---

### [IMPACT: Medium] `database.yml.example` gives no production replica/queue/shard template

**Location:** `config/database.yml.example:23-30`
**Evidence:** Production block is a bare single-host config. Replica (`secondary: replica: true`) shown only under development; test shows shard DBs; no `queue:` example, no `region:` example despite region-aware code.
**Issue:** The example steers production toward no read replica, queue co-located with OLTP, and no shard topology — the opposite of how the codebase is designed to run.
**Recommendation:** Maintain an internal `database.yml` reference documenting `secondary:`, `queue:`, DatabaseServer/region config before any production deployment.
**Pros:** Prevents day-one architectural misconfiguration painful to change later.
**Cons/risks:** None material — documentation-level effort.

---

### [IMPACT: Low] Migration volume is a non-issue — aggressively squashed

**Evidence:** `db/migrate/` = **95 files**. Everything pre-Sept-2023 squashed into `20101210192618_init_canvas_db.rb` (235 KB, **286 create_table**, 649 `foreign_key` mentions, deferrable FKs). Remaining: dated 2023→2026 (84 from 2024-26) + sentinel migrations. A `squash-migrations` skill exists in-repo. Fresh setup runs ~95 migrations, dominated by one big init — minutes, not hours. **Continue periodic squashing.**

---

### [IMPACT: Low] Primary keys and FKs are uniformly bigint — no ID overflow risk

**Evidence:** `ActiveRecord::Migration[7.0]`+ → bigserial PKs; **0** matches for `id: :integer`; `t.references` (bigint) throughout; only `t.integer *_id` is `crocodoc_id` (external vendor ID). Global-ID scheme requires bigint everywhere and gets it; 160 remaining `t.integer` are counts/durations/positions (correct sizing). **Exemplary for a 15-year-old schema. No action** — watch dead `crocodoc_id` as a column-removal candidate.

---

### [IMPACT: Low] Online index discipline is strong and enforced

**Evidence:** 25 migration files use `disable_ddl_transaction!`, 35 `algorithm: :concurrently`. Of 29 recent index-touching migrations, only 2 lack `disable_ddl_transaction` — both on a brand-new tiny table where transactional DDL is correct. Backed by RuboCop cops (`Migration/Predeploy`, `Migration/RootAccountId`), not convention. **No action; replicate this cop suite in any sibling services.**

---

### [IMPACT: Low] DB-level integrity is deliberately strong; app validations supplementary

**Evidence:** 649 `foreign_key` mentions (incl. `deferrable: :immediate` on hot FKs), 26 CHECK constraints, widespread `null: false`. App side: 284 presence, 66 uniqueness validations.
**Issue:** Minor: Rails uniqueness validation is race-prone unless each is backed by a unique index; not all verifiable in this pass.
**Recommendation:** One-time audit mapping each uniqueness validation to a backing unique index; add missing ones concurrently.
**Pros:** Eliminates duplicate-row races under concurrent requests (real at Canvas traffic).
**Cons/risks:** Creating a unique index over existing dupes fails — needs a dedup fixup first.

---

### [IMPACT: Low] root_account_id denormalization — intentional and correctly policed

**Evidence:** New tables forced by cop to carry `root_account_id`; data fixups repair it. Replica identities set for logical replication on ~every table (incl. 2026-era tables — actively maintained). **No change; keep the cop.**

---

## Database health assessment

One of the **healthiest large-scale Rails/Postgres schemas in open source** — the interesting risks are operational, not structural. Instructure has paid down the classic debts: migrations squashed to 95 files with a 286-table init, every PK/FK bigint-sized for the shard-global ID scheme, dense FK coverage with deferrable constraints, uniformly concurrent cop-enforced index changes, maintained replica identities, Switchman 4.x horizontal sharding with region-aware job fan-out. **Real exposure for a fork operator is threefold:** (1) 82 YAML-serialized columns are a query-opacity + deserialization liability jsonb should absorb over time; (2) unbounded hot tables (submissions, enrollments, especially page_views without the proprietary pv4 service) rely entirely on shard-splitting discipline you must actually possess; (3) string-based workflow_state soft-delete across ~137 tables trades storage + constraint safety for migration flexibility — acceptable, but worth hardening with NOT VALID check constraints on hot tables. **Net: schema grade A-**, with the caveat that this database is designed to be operated by a team that runs shard splits, partman rotation, and counter reconciliation as routine — inherit the schema and you inherit those operational obligations.
