# 04 — Frontend Audit (ui/, packages/, build config)

**Scale:** 232 feature dirs in `ui/features/`, ~750K LOC non-test source, 8,899 JS/TS source files.

---

### [IMPACT: Critical] Triple legacy DOM layer (jQuery + Backbone + Handlebars) interleaved with React

**Location:** `ui/features/*/jquery/`, `ui/features/*/backbone/`, `ui-build/webpack/i18nLinerHandlebars.js`
**Evidence:** 915 files import `'jquery'`; 248 import `@canvas/backbone`; 95 `Backbone.View.extend` sites; 230 `.handlebars` templates in `ui/`; 44 features have a `jquery/` dir, 29 a `backbone/` dir. `backbone@1.1.1` (2014) + `jquery-migrate@3.4.1` pinned. Rspack has a dedicated `provideJQuery` ProvidePlugin + handlebars loader. Zero CoffeeScript (fully eliminated — done well).
**Issue:** Three rendering paradigms coexist in the same pages; jQuery globals injected implicitly, so React components silently depend on jQuery plugin side effects (e.g. `ui/features/speed_grader/jquery/speed_grader.tsx` — a 5,129-line jQuery file with a `.tsx` extension).
**Recommendation:** Freeze the legacy layer (lint rule banning new `jquery`/`@canvas/backbone` imports), then retire feature-by-feature starting with the 29 Backbone features — smallest, most isolatable layer.
**Pros:** Kills the largest source of XSS vectors and untestable code; unblocks React 18 concurrent mode.
**Cons/risks:** XL, multi-year; speed_grader/gradebook rewrites are high-regression (Instructure is already doing this upstream — track before investing).

---

### [IMPACT: Critical] Large unsanitized-HTML surface with no DOMPurify anywhere

**Location:** repo-wide
**Evidence:** 162 `dangerouslySetInnerHTML`; 532 `.innerHTML =` assignments; ~153 non-test jQuery `.html()` calls. `dompurify` in 0 files; sanitization relies on `packages/sanitize-html-with-tinymce` (custom, ~42 files) + server-side sanitization + a custom `xsslint` CI tool. Samples: `inbox/.../MessageDetailItem.tsx:170` — sanitized; `assignments_show_student/.../TextEntry.jsx:259-261` — server-sanitized via `apiUserContent.convert`; but `outcome_management/react/Management/OutcomeDescription.jsx:116` injects `fullDescription` with no visible client-side sanitize, and `messages/react/Message.tsx:113` re-injects raw DOM `innerHTML`.
**Issue:** Defense is single-layered (server + grep-based xsslint). One missed server-sanitization path = stored XSS in an LMS handling minors' data.
**Recommendation:** One sanctioned `<UserContent html={...}>` component wrapping DOMPurify; ban raw `dangerouslySetInnerHTML` via oxlint except in that component. Effort M.
**Pros:** Converts 162 audit points into 1; cheap insurance against a critical CVE class.
**Cons/risks:** DOMPurify config must match TinyMCE-allowed markup or user content visually breaks; needs snapshot testing on RCE output.

---

### [IMPACT: High] 7,540 TypeScript suppression comments — strict mode is nominal, not real

**Location:** `tsconfig.json`, ui/ wide
**Evidence:** tsconfig has `strict: true`, `noImplicitAny: true` (good), but ui/ has 7,540 `@ts-expect-error`/`@ts-ignore`/`@ts-nocheck` — 3,178 tagged `(typescriptify)` from an automated rename migration. Plus 1,567 `: any` and 885 `as any`. File ratio: 5,203 TS/TSX vs 3,696 JS/JSX = 58% TypeScript. `oxlint.json:48` sets `typescript/no-explicit-any: "off"`, `ban-ts-comment: "warn"`.
**Issue:** Files mass-renamed to .tsx with errors suppressed inline; the type checker passes but guarantees little in those 3,178 spots.
**Recommendation:** Burn-down dashboard on suppression count; block PRs that increase it (ratchet script). Effort M to set up, L to drain.
**Pros:** Real type safety compounds — every removed suppression hardens neighbors.
**Cons/risks:** Some suppressions hide genuine legacy-interop impossibilities (jQuery types); a ratchet, not a big-bang fix.

---

### [IMPACT: High] Lint gate is effectively disabled

**Location:** `eslint.config.js`, `oxlint.json`, `biome.json`
**Evidence:** `eslint.config.js` is `module.exports = []` ("ESLint is no longer used"). `biome.json:38` — `"linter": {"enabled": false}` (formatter only). oxlint is the sole linter and nearly everything is `"warn"`/`"off"`: `no-explicit-any: off`, `exhaustive-deps: warn`, `jsx-key: warn`. Only `rules-of-hooks`, copyright notice, `jest/no-focused-tests`, `jest/valid-expect` are `error`. Only 2 jsx_a11y rules enabled, both warn.
**Issue:** Warnings don't fail CI by default — the quality gate was dropped in the ESLint→oxlint speed migration.
**Recommendation:** Promote top ~10 correctness rules (`exhaustive-deps`, `jsx-key`, `no-unsafe-optional-chaining`) to `error`, run with `--deny-warnings` on changed files. Effort S.
**Pros:** Immediate regression prevention at near-zero cost (oxlint is fast).
**Cons/risks:** Initial cleanup on touched files; use `--since` scoping (already the pattern in `check:biome`).

---

### [IMPACT: High] Data fetching fragmented across 4–5 stacks

**Location:** ui/ wide
**Evidence:** Files importing each: `@tanstack/react-query` 456, `@apollo/client` 381, `@canvas/do-fetch-api-effect` 330, raw `axios` 148 (+ deprecated `axios-cache-adapter`), plus `graphql-request` and `graphql-ws`. Two GraphQL clients (Apollo + graphql-request via react-query) against the same schema.
**Issue:** Duplicate caches (Apollo normalized + react-query + axios-cache-adapter + localforage) mean the same entity can be stale in one and fresh in another — real UX bugs; every engineer must know 4 idioms.
**Recommendation:** Declare react-query + `doFetchApi`/`graphql-request` the sanctioned path (already trending there — `@instructure/platform-query` exists); freeze new Apollo and raw-axios. Effort S to mandate, XL to fully converge.
**Pros:** One cache, one devtool, one mental model; Apollo bundle weight eventually drops.
**Cons/risks:** Apollo subscriptions/fragment-masking need equivalents before the last 381 files move.

---

### [IMPACT: High] State management: 5 concurrent paradigms, one on an unmaintained library

**Location:** ui/ wide, package.json
**Evidence:** redux/react-redux in 144 files (with `redux-saga@0.16.0` — 2018, abandoned pre-1.0 API — plus redux-thunk, redux-promise, redux-actions all together), zustand in 34 files, Apollo cache-as-state, 33 files with `createContext`, plus Backbone models and jQuery events on legacy pages.
**Issue:** `redux-saga@0.16` is a real liability (7+ years old, effectively unpatchable); three redux middleware styles in one store config = accretion without pruning.
**Recommendation:** Zustand (already adopted, 34 files) as the standard for new client state; schedule saga elimination in the features that use it. Effort M for the saga kill, L for redux convergence.
**Pros:** Removes an abandoned dependency; zustand is a fraction of redux boilerplate.
**Cons/risks:** Saga-driven flows (gradebook) encode subtle async ordering — needs characterization tests first.

---

### [IMPACT: High] God components: 20 source files ≥1,000 lines, two ≥5,000

**Location:** `gradebook/react/default_gradebook/Gradebook.tsx` (5,693 lines), `speed_grader/jquery/speed_grader.tsx` (5,129), `discussion_topic_edit_v2/.../DiscussionTopicForm.tsx` (1,844), `discussion_topics_index/.../DiscussionRow.tsx` (1,429), `shared/select-content-dialog/jquery/select_content_dialog.tsx` (1,307)
**Evidence:** 20 non-test files ≥1,000 lines. Gradebook.tsx is a single class component mixing SlickGrid (vendored `packages/slickgrid`), jQuery, and React. 458 `class ... extends Component` remain; 17 files still use `create-react-class` (React 15 idiom).
**Issue:** These files are where P1 bugs and slowest reviews live; they block any router/render-mode migration.
**Recommendation:** Don't rewrite; enforce a no-growth rule (file-size ratchet) and extract pure functions on touch. Effort S for the ratchet.
**Pros:** Stops the bleeding without a risky rewrite.
**Cons/risks:** Gradebook/SpeedGrader rewrites should follow Instructure upstream, not fork ahead.

---

### [IMPACT: Medium] React 18 running with legacy-mode escape hatches everywhere

**Evidence:** React ^18, but: 25 `ReactDOM.render(` sites vs 25 `createRoot(`; 123 files reference a `legacyRender` helper; 91 `UNSAFE_component*` lifecycle usages; `react-transition-group@^1` (2017); 51 files import `react-dom/client`.
**Issue:** Legacy-root rendering forces React 18 into React 17 compatibility for those trees — no concurrent features, removed in React 19, a hard upgrade blocker.
**Recommendation:** Codemod `legacyRender`/`ReactDOM.render` → `createRoot` per mount point; burn down UNSAFE_ list (91 is tractable). Effort M.
**Pros:** Unblocks React 19; each conversion small and mechanical.
**Cons/risks:** createRoot changes flush timing — jQuery reading the DOM synchronously after render will break; convert leaf features first.

---

### [IMPACT: Medium] Test stack mid-migration: vitest shell over jest idioms, plus version mismatch

**Evidence:** vitest 3 is the runner (3,054 test files, forks pool capped at 4, shuffle on), but config carries a `jestMockHoistPlugin` regex-rewriting `jest.mock()` → `vi.mock()` at transform time; jest 29 + babel-jest remain in devDeps; 2 packages still run jest; 20 ui test files still call `jest.mock/jest.fn` through a shim. `@testing-library/react@^12` (the React 17 version) used with React 18 (2,289 files), forcing legacy-mode rendering in tests.
**Issue:** The regex mock-hoister is fragile (string-matching source); RTL 12 + React 18 means tests don't exercise the act()/concurrent semantics production uses.
**Recommendation:** Upgrade to `@testing-library/react@^16`, codemod remaining `jest.*`, then delete the hoist plugin and jest deps. Effort M-L (expect a test-fix tail).
**Pros:** Tests validate real React 18 behavior; removes a compatibility layer.
**Cons/risks:** Thousands of tests may need `waitFor` adjustments — shard the upgrade by feature dir.

---

### [IMPACT: Medium] Abandoned/ancient runtime dependencies

**Evidence:** `d3@3.5.17` (2015), `immutable@^3.8.3` (2016), `uuid@3.4.0` (deprecated), `moment`+`moment-timezone` (maintenance mode; `momentBundles.js`/`excludeMomentLocales` exist just to contain it), `fullcalendar@3.10.5` (2019), `react-beautiful-dnd` (archived), `react-dnd@6.0` (current is 16), `tinymce@^5` (EOL), `swfobject` (Flash!), `i18n-js@^3` AND `i18next` (two i18n runtimes), `axios-cache-adapter` (abandoned). Dev: `axe-core@~2.1.7` (2017), `stylelint@10` (2019), `gulp@4`.
**Issue:** CVE exposure + duplicate-capability bundle weight (two i18n stacks, moment+timezone data, two DnD libs).
**Recommendation:** Priority: kill `swfobject` (dead, S), replace `axios-cache-adapter` (S), consolidate i18n to i18next (L), migrate moment → date-fns/Temporal on new code only (ratchet).
**Pros:** Measurable bundle reduction (`yarn webpack:analyze` exists); moment locale data is a known heavyweight.
**Cons/risks:** d3v3 → v7 is a rewrite of every chart; fullcalendar 3 → 6 is a licensing + API change.

---

### [IMPACT: Medium] packages/ is substantially a vendored jQuery-plugin museum

**Evidence:** Of 38 packages, at least 13 are legacy vendor forks: `jquery`, `jqueryui`, `jquery-fancy-placeholder`, `jquery-kyle-menu`, `jquery-popover`, `jquery-qtip`, `jquery-scroll-into-view`, `jquery-scroll-to-visible`, `jquery-selectmenu`, `jquery-tinypubsub`, `bootstrap-dropdown`, `bootstrap-select`, `slickgrid` — all excluded from biome and unlinted.
**Issue:** Forked, unlinted, untyped vendor code owned forever; SlickGrid underpins Gradebook so it can't be dropped casually.
**Recommendation:** Inventory usage per package; several (`jquery-fancy-placeholder`, `bootstrap-*`) likely have <5 call sites and can be deleted with their features' React rewrites. Effort S per small package.
**Pros:** Every deleted package is permanent maintenance reclaimed.
**Cons/risks:** slickgrid and jqueryui are load-bearing until Gradebook/legacy dialogs are replaced — don't touch.

---

### [IMPACT: Medium] splitChunks disables vendor chunking — duplication risk across 200+ async bundles

**Location:** `ui-build/webpack/index.js:92-111`
**Evidence:** Single entry `ui/index.ts` with per-feature dynamic bundles; splitChunks defines only one cacheGroup (`react`/`react-dom`) and sets `defaultVendors: false`. `maxAsyncRequests: 30` suggests heavy chunk fan-out.
**Issue:** With defaultVendors off, shared vendors (InstUI's ~60 packages, apollo, moment) can be duplicated into many feature chunks or all land in `main`, inflating first-load for every page.
**Recommendation:** Run `yarn webpack:analyze`, add cacheGroups for `@instructure/ui-*` and graphql/apollo; measure before/after on `main` entry size. Effort S.
**Pros:** Potentially the cheapest real performance win in this audit; build stack (rspack 1.6.4 + swc + module federation + tsgo) is already modern — tuning, not migration.
**Cons/risks:** More initial requests; validate against the HTTP/2 assumption in the code comment.

---

### [IMPACT: Medium] Accessibility tooling is thin for an LMS under legal a11y obligations

**Evidence:** InstUI adoption is strong (2,263 files import `@instructure/ui-*`, all pinned to 11.6.0 via ~60 resolutions — genuinely good), but automated enforcement is 2 jsx_a11y rules at `warn` and `axe-core@~2.1.7` from 2017 (current is 4.x). 532 raw `.innerHTML` sites bypass InstUI semantics.
**Issue:** LMS vendors face VPAT/Section 508 scrutiny; a 9-year-old axe means CI is blind to modern WCAG failures.
**Recommendation:** Upgrade axe-core to 4.x in the `a11y-report` path; enable the full jsx_a11y ruleset at warn, top 5 at error. Effort S.
**Pros:** Compliance risk reduction for near-zero code change.
**Cons/risks:** New axe surfaces a violation backlog — triage, don't gate initially.

---

### [IMPACT: Low] Handlebars 1.3.0 (2014) pinned as a build-time dependency

**Evidence:** `handlebars@1.3.0` compiles 230 `.handlebars` templates through a custom i18nliner loader; 1.x has known ReDoS/prototype-pollution advisory classes (4.x fixed many). Can't upgrade because the custom i18nliner-handlebars toolchain targets 1.x AST — vendor lock on a 12-year-old compiler.
**Recommendation:** Fold into the legacy-retirement ratchet; each deleted template shrinks the blast radius. No standalone fix worth it — piggyback.

---

### [IMPACT: Low] Config duplication between rspack, vitest, and tsconfig resolvers

**Evidence:** `@canvas/*`, backbone, translations, and jQuery aliasing re-declared in three places with subtly different shapes (vitest redirects `jquery` to a plugins-preloaded wrapper; rspack uses ProvidePlugin; tsconfig uses paths). vitest config also carries 8 hand-rolled module mocks as resolve aliases.
**Issue:** Alias drift = "passes in tests, breaks in build" bugs; the jQuery-with-plugins test wrapper means tests exercise a different jQuery than production.
**Recommendation:** Extract one shared alias map consumed by all three configs. Effort S.
**Pros:** One place to look; removes a known bug class.
**Cons/risks:** Minimal; pure refactor.

---

## Frontend modernization assessment

This codebase is **two codebases wearing one trenchcoat**. The modern half is genuinely state-of-the-art for 2026: rspack + SWC + module federation, tsgo (native TS preview) type-checking, vitest 3, react-query, zustand, a rigorously version-pinned InstUI design system across 2,263 files, oxlint for speed. The legacy half is 2013 frozen in amber: 915 jQuery files, 248 Backbone files, 230 Handlebars templates, a vendored jQuery-plugin museum in packages/, two 5,000-line god files anchoring the product's two most important screens. The connective tissue is the real problem — 7,540 TS suppressions, a regex-based jest→vitest shim, RTL 12 under React 18, legacy-root rendering in 123 files, and a lint gate where almost nothing is an error. **Migration order by ROI:** (1) S-effort gates first — suppression/file-size/legacy-import ratchets, promote ~10 oxlint rules to error, sanctioned DOMPurify component, splitChunks tuning — days of work, stops regression permanently; (2) M-effort correctness — RTL 16 upgrade, `legacyRender`→`createRoot` codemod, kill redux-saga 0.16 and axios-cache-adapter — unblocks React 19; (3) only then the XL jQuery/Backbone retirement, feature-by-feature, tracking Instructure upstream rather than forking ahead on Gradebook/SpeedGrader. **The single highest-leverage move is the ratchet suite:** this codebase's direction of travel is already correct — the risk is not the legacy that exists, it's that nothing currently prevents new code from joining it.
