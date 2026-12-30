# Elvyntra Pace

Minimalist, **offline-first, cross-platform learning OS** under the **Elvyntra** banner — built for students, book readers, and working professionals.

**Stack (₹0 Fixed Monthly Open-Source):** **Flutter** (Android · iOS · Web/PWA · Windows) + **Node.js (Fastify + TypeScript)** + **PostgreSQL 16 (Prisma)** + **Valkey / Redis 7** + **BullMQ**.

## Project Layout
- `backend/` — Stateless Fastify API, Prisma UUID schema, email-only Argon2id auth, OTP reset, RBAC (`USER` / `EDITOR` / `ADMIN` / `SUPER_ADMIN`), idempotent `/v1/sync/push`, whole-word Systems engine, Brotli, Pino logs, Prometheus `p95` metrics, and Vitest integration tests.
- `frontend/` — Offline-first Flutter app (Android, iOS, Web/PWA, Windows) featuring finalized dual-tone `pace.` / two-color `elvyntra | pace.` / `EP` monogram assets, Instagram-style floating capsule bottom nav, `System | Light | Dark` theme in Settings only, To-Do with Date/Time/Reminder/Ring toggle, UUID-keyed multi-track Syllabus, whole-word Systems, App Lock PIN, and responsive desktop sidebar.
- `infra/` — `Caddyfile` (auto-HTTPS, Brotli/Zstd, LB), `docker-compose.prod.yml`, `prometheus-alerts.yml`, `backup-pg.sh`, and `DEPLOY.md`.
- `.github/workflows/ci-deploy.yml` — CI verification for backend & Flutter.

## Quick Start (Local)
```powershell
# 1. Backend API (runs immediately in dev-memory mode; auto-switches to Postgres when DATABASE_URL is configured)
cd backend
npm install
npm test
npm run dev

# 2. Optional: PostgreSQL + Valkey via Docker
docker compose up -d

# 3. Flutter App (Web / Android / Windows)
cd ../frontend
flutter pub get
flutter analyze
flutter test
flutter run -d chrome
# Build production web bundle:
# flutter build web --release
```

## Demo Credentials
- **Admin / Demo:** `mrityunjay@elvyntra.com` / `Pace@123`
- **Student:** `student@elvyntra.com` / `Student@123`
- **Offline-First:** Tap **`Continue offline without signing up`** on the Login screen.

## Prototype & Brand References
- Finalized HTML Prototype: [`../elvyntra-pace-app-prototype.html`](../elvyntra-pace-app-prototype.html)
- Brand Kit: [`../elvyntra_pace_brand/`](../elvyntra_pace_brand/)
*(Planning & agent co-working docs are intentionally gitignored via `.gitignore`.)*
