# Staging Environment Runbook (Phase 0.4)

**Purpose:** a staging env that mirrors production config so Phase 2 boot-time assertions (null-cache / no-redis / placeholder-key guards) can be validated **before** they ship to prod. Without this, Phase 2's fail-fast changes would first be exercised in production — unacceptable.

**Status:** runbook only. Provisioning requires a cloud account, DNS, and real secrets that cannot be created autonomously. Follow the steps below in your infra; the deliverable is a booted staging env passing the smoke check at the end.

## Required config (real values, NOT the `.example` placeholders)

Staging runs `RAILS_ENV=production`. Create these real config files (they are gitignored; never commit them):

| File | Must contain | Placeholder to AVOID |
|---|---|---|
| `config/security.yml` | a **real** `encryption_key` (≥ 20 random chars) and real `jwt_encryption_keys` (64 chars) | `12345` from `config/security.yml.example` |
| `config/cache_store.yml` | `production:` → `cache_store: redis_cache_store` pointing at the staging Redis | a null/memory store |
| `config/redis.yml` | `production:` → the staging Redis URL | unset (fail-open) |
| `config/database.yml` | `production:` → the staging Postgres 14 instance | localhost placeholder |
| `config/sentry.yml` | `production:` → real DSN, `traces_sample_rate: 0.05` | unset |
| `config/dynamic_settings.yml` | copy from `.example`, point at staging consul or the file fallback | — |

Generate a real encryption key:
```bash
head -c 32 /dev/urandom | base64
```

## Boot

```bash
RAILS_ENV=production bundle exec rake db:create db:migrate
RAILS_ENV=production bundle exec rails server
```

(Or the container equivalent — build the production image, inject the config above via mounted secrets / env, run behind TLS with `force_ssl` on.)

## Smoke check (the 0.4 verify gate)

```bash
RAILS_ENV=production bundle exec rails runner "puts Rails.cache.class; puts Canvas.redis_enabled?"
```

**Expected:**
- `Rails.cache.class` is a Redis-backed store (e.g. `ActiveSupport::Cache::RedisCacheStore`), **not** `ActiveSupport::Cache::NullStore` or `MemoryStore`.
- `Canvas.redis_enabled?` prints `true`.

Also confirm the app throttle is active (RequestThrottle reads Redis) by hitting an endpoint repeatedly and observing throttle headers, or:
```bash
RAILS_ENV=production bundle exec rails runner "puts RequestThrottle.enabled?"
```
Expected: `true`.

## Why these exact checks

Phase 2.1 will add a boot assertion that **fails** production boot when the resolved cache is `NullStore`, Redis is unconfigured, or `security.yml` holds `12345`. Staging must first prove the *happy path* (real redis + real key → clean boot) so the assertion can be trusted before it gates prod. Ship the assertion in **warn** mode against this staging env first, confirm zero false positives, then flip to **fail**.

## Rollback

N/A — new environment. Tear down the staging stack; nothing in prod or the repo is affected.
