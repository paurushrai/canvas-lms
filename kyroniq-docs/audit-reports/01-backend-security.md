# 01 — Backend Security Audit

**Scope:** 25+ controllers (incl. `lti/`, API, login, quizzes, polling, feature flags), key models (User, Course, Account, Submission, Attachment, Pseudonym, Enrollment, Lti::ContextControl), `lib/`, `gems/canvas_http`, `gems/canvas_security`, session/secrets config.
**Method:** pattern grep → read to confirm.

## Baseline (positive)

Authentication is **default-on**: `app/controllers/application_controller.rb:87` applies `before_action :require_user` to all controllers except one exception action. This correctly neutralizes most apparent "missing auth" patterns. SQLi grep hits were overwhelmingly parameterized (`?`/named binds) with only table/column-name constant interpolation. Open-redirect hits are neutralized by Rails 8's `allow_other_host: false` default. `YAML.load` is `safe_load` under Psych 5 (Ruby 3.4). Path traversal is blocked by a canonicalizing `safe_send_file` whitelist. Session cookies are encrypted with secure/same-site flags gated on TLS. No hardcoded secrets found (only i18n strings).

---

### [SEVERITY: High] SSRF filter in CanvasHttp misses cloud-metadata range, IPv6 loopback, and is DNS-rebinding vulnerable (TOCTOU)

**Location:** `gems/canvas_http/lib/canvas_http.rb:32-40` (blocklist), `:268-300` (`insecure_host?`), `:134` + `:303-304` (validate-then-reconnect); primary user-facing sink `app/controllers/lti/registrations_controller.rb:1257`

**Evidence:**
```ruby
def self.blocked_ip_ranges
  @blocked_ip_ranges || ["127.0.0.1/8","10.0.0.0/8","172.16.0.0/12","192.168.0.0/16","fd00::/8"]
end
# request(): validate_url(..., check_host: true) resolves host → checks ranges,
# then connection_for_uri(uri) => Net::HTTP.new(uri.host, ...) RE-RESOLVES DNS
```

**Issue:** Blocklist omits `169.254.0.0/16` (link-local — includes the `169.254.169.254` cloud-metadata endpoint), IPv6 loopback `::1`, and IPv4-mapped `::ffff:127.0.0.1`. Worse, `insecure_host?` resolves the hostname to validate it, but `Net::HTTP` re-resolves the same hostname when it connects — a classic time-of-check/time-of-use gap defeated by DNS rebinding regardless of blocklist completeness. `CanvasHttp.get` fetches user/admin/tool-config-supplied URLs across the app (`registrations_controller#validate_lti_configuration`, `lti/tool_configuration.rb:84`, `deep_linking_services.rb:145`, `big_blue_button_conference.rb:108`, `media_objects_controller.rb:281`). Clearest reachable sink: `validate_lti_configuration` fetches `params.require(:url)` and returns the parsed body — an account admin (`manage_lti_registrations`) can pivot into internal networks/link-local services.

**Fix:** Add `169.254.0.0/16`, `::1/128`, `::ffff:0:0/96`, `fe80::/10` to `blocked_ip_ranges`. Eliminate the TOCTOU: resolve host once, verify the resolved IP, connect to that pinned IP with `Host:`/SNI preserved (or use a pinning resolver). Reject non-http(s) schemes explicitly on every fetch path.

**Pros:** Closes internal-network/metadata pivot and DNS-rebinding bypass across every outbound fetch in one library.
**Cons/risks:** IP-pinning changes TLS/SNI and redirect setup — needs care so cert verification and redirect re-validation still work. Low migration effort, moderate test surface. (Cloud IMDSv2/GCP/Azure metadata need special headers `CanvasHttp.get` won't send — partial mitigation of direct credential theft, but internal HTTP services remain exposed.)

---

### [SEVERITY: Medium] Cross-tenant `last_login` disclosure via unscoped `User.find` in LMGB user details

**Location:** `app/controllers/lmgb_user_details_controller.rb:60` (`show`), authz at `:88-100`

**Evidence:**
```ruby
def require_outcome_context
  return true if @context.grants_any_right?(@current_user, session, :manage_grades, :view_all_grades)
  # membership validation only in the student else-branch
end
def show
  user = User.find(params[:id])   # global, NOT scoped to @context
  last_login = user.pseudonyms.where.not(last_login_at: nil).order(last_login_at: :desc).first&.last_login_at
```

**Issue:** CONFIRMED. Any grader/teacher (`manage_grades`/`view_all_grades`) short-circuits authz with `return true` and never validates that `params[:id]` is enrolled in `@context`. `last_login` reads `user.pseudonyms` across all accounts. Route `GET /api/v1/courses/:course_id/users/:id/lmgb_user_details` lets a teacher in one course confirm existence of, and read most-recent-login timestamp of, arbitrary users on other accounts.

**Fix:** Constrain lookup to course members: `user = api_find(@context.users_visible_to(@current_user), params[:id])`; return 404 for non-members — for the grader branch too, not just students.

**Pros:** Removes cross-tenant enumeration/timestamp disclosure; one-line scoping change.
**Cons/risks:** Minimal — teachers only need in-course users.

---

### [SEVERITY: Medium] Docviewer audit-event JWT not bound to target submission/user

**Location:** `app/controllers/docviewer_audit_events_controller.rb:22-23,26,29,76-80`

**Evidence:**
```ruby
skip_before_action :verify_authenticity_token, :require_user
before_action :check_jwt_token
def create
  submission = Submission.find(params[:submission_id])   # attacker-controlled
  user = User.find(params[:canvas_user_id])              # attacker-controlled
def check_jwt_token
  Canvas::Security.decode_jwt(params[:token], [Canvadoc.jwt_secret])   # signature+expiry only
```

**Issue:** NEEDS-VERIFICATION. `check_jwt_token` validates only signature/expiry against shared `Canvadoc.jwt_secret`; never binds token claims to `params[:submission_id]`/`params[:canvas_user_id]`/`document_id`. Any holder of one valid canvadoc JWT can POST forged `AnonymousOrModerationEvent` audit records against arbitrary submissions cross-tenant, and trigger `assignment.ensure_grader_can_adjudicate(..., occupy_slot: true)` (`:37`) to consume moderated-grading grader slots on arbitrary assignments (integrity/DoS on moderation). Exploitability hinges on whether an end user viewing an annotated doc can capture the JWT — verify how/where the token reaches the browser and whether it carries a submission/user claim.

**Fix:** Decode JWT into claims and assert `claims[:submission_id] == params[:submission_id]` and `claims[:canvas_user_id] == params[:canvas_user_id]` (and document id); reject on mismatch. Scope token lifetime tightly.

**Pros:** Prevents cross-record forgery of the moderation/anonymity audit trail and grader-slot exhaustion.
**Cons/risks:** Requires the token issuer (Canvas→Canvadocs handshake) to embed those claims; coordinated change across issuer + verifier, moderate effort.

---

### [SEVERITY: Low] Fragile SQL construction via string interpolation in `sanitize_sql` (Lti::ContextControl path rewrite)

**Location:** `app/models/lti/context_control.rb:182`

**Evidence:**
```ruby
where("path like ?", "%#{old_path}%")
  .update_all(sanitize_sql("path = replace(path, '#{old_path}', '#{new_path}')"))
```

**Issue:** NEEDS-VERIFICATION (currently safe). `old_path`/`new_path` come from `calculate_path` → account/course IDs formatted as `"a#{id}."` (integers), so no user-controlled string reaches SQL today. But interpolating raw values inside a single-quoted literal via `sanitize_sql` is a footgun: if `path_segment_for` ever incorporates a non-integer identifier, it becomes injectable.

**Fix:** Bound parameters: `update_all(["path = replace(path, ?, ?)", old_path, new_path])`.
**Pros:** Removes an injection landmine, zero behavior change.
**Cons/risks:** None meaningful.

---

### [SEVERITY: Low] Immersive Reader token minting available to any authenticated user

**Location:** `app/controllers/immersive_reader_controller.rb:24,28-36`

**Evidence:**
```ruby
before_action :require_config     # only gate besides global require_user
def authenticate
  response = CanvasHttp.post(service_url, headers, form_data: form)  # Azure client_credentials
  render json: { token: parsed["access_token"], subdomain: ir_config[:subdomain] }
end
```

**Issue:** CONFIRMED (low). Beyond global `require_user`, no context/permission check. Any logged-in user (`GET immersive_reader/authenticate`) can mint an Azure Cognitive Services `access_token` for the org's Immersive Reader resource — quota/cost abuse and direct use of the paid Azure resource outside Canvas.

**Fix:** Gate issuance on an actual reader context (`require_context` + `grants_right?(:read)`), rate-limit per user, scope/short-live the returned token.
**Pros:** Prevents cost/quota abuse of a paid third-party resource.
**Cons/risks:** Confirm the legitimate front-end call carries a context; small risk of breaking reader launch if invoked outside a course context.

---

### [SEVERITY: Low] `valid_ssha?` uses SHA1 for password verification (legacy SIS/LDAP interop)

**Location:** `app/models/pseudonym.rb:668`

**Evidence:** `digested_password = Digest::SHA1.digest(plaintext_password + salt).unpack1("H*")`

**Issue:** Informational. Verifies externally-supplied `{SSHA}` hashes (OpenLDAP salted-SHA1 standard) imported via SIS — not Canvas's own password storage (Canvas uses bcrypt via `crypted_password`). SHA1 is mandated by the SSHA format, so acceptable interop, but SSHA-imported credentials are inherently weaker than bcrypt.

**Fix:** No code change required; optionally transparently re-hash to bcrypt on successful SSHA login and drop `sis_ssha`.
**Pros:** Upgrades weak imported credentials over time.
**Cons/risks:** Extra write on login; preserve LDAP/SIS compat — only worthwhile if SSHA usage is material.

---

## Overall security posture

Canvas's backend is **mature and defense-in-depth oriented**: authentication default-on, most record loads immediately followed by `authorized_action`/`grants_right?`, consistently parameterized SQL, path traversal blocked, encrypted session cookies, no hardcoded secrets. The most material weakness is infrastructure-level: the shared `CanvasHttp` SSRF filter has an incomplete blocklist and a DNS-rebinding TOCTOU that undermine every outbound fetch — priority remediation. Remaining findings are localized authorization/scoping oversights in newer/niche endpoints (LMGB user details, docviewer audit ingestion, Immersive Reader token issuance), not systemic flaws. **Highest-leverage low-risk changes: fix the CanvasHttp SSRF gap and add context-scoping to the LMGB lookup.**
