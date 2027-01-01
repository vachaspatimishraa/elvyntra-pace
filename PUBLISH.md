# Publish Elvyntra Pace (Neon + Render + Vercel + GitHub Releases + Brevo)

Everything is wired for **real Neon PostgreSQL persistence** (`PrismaPaceStore`), **cross-device cloud snapshot sync** (`GET/PUT /v1/sync/snapshot` with collision-free per-user ID scoping), **fail-fast production safety**, **DB-backed idempotency**, **security headers (HSTS, nosniff, DENY, Referrer-Policy, Permissions-Policy)**, **graceful shutdown**, **Brevo email OTP**, and **Google ID-token verification**.

---

## Step 1 — Repo on GitHub
Repository: `https://github.com/vachaspatimishraa/elvyntra-pace` (`main` branch).
```powershell
cd "c:\Users\Vachaspati Mishra\Projects\elvyntra_pace"
git status
git add .
git commit -m "feat: cloud snapshot sync, custom stages, CSV/JSON track CRUD"
git push origin main
```
*(Verified: `.gitignore` excludes `.env`, keystores, `build/`, and all internal `.md` docs.)*

---

## Step 2 — Neon PostgreSQL (Database)
1. Sign up at [neon.tech](https://neon.tech) → create project **`elvyntra-pace`** (region: **Singapore**).
2. Copy the **pooled** connection string (`postgresql://...pooler...neon.tech/neondb?sslmode=require`).
3. Render automatically runs **`npx prisma migrate deploy`** on startup using the included [`0001_init/migration.sql`](./backend/prisma/migrations/0001_init/migration.sql).
4. Seed your first admin account once (optional):
   ```powershell
   cd backend
   $env:DATABASE_URL="postgresql://...neon.tech/neondb?sslmode=require"
   $env:SEED_ADMIN_EMAIL="mrityunjay@elvyntra.com"
   $env:SEED_ADMIN_PASSWORD="<choose-a-strong-password>"
   npm run seed
   ```

---

## Step 3 — Brevo (Email OTP — Free 300 emails/day)
1. Create an account at [brevo.com](https://www.brevo.com).
2. Verify your sender email under **Senders & Domains → Senders**.
3. Copy your **API Key (`xkeysib-...`)** → set `BREVO_API_KEY` on Render *(recommended — HTTP API never gets blocked by SMTP firewalls)*, or use `SMTP_HOST=smtp-relay.brevo.com`, `SMTP_PORT=587`, `SMTP_USER`, `SMTP_PASS`.

---

## Step 4 — Render (Backend API)
1. Go to [render.com](https://render.com) → **New → Blueprint** → select your GitHub repo.
2. Render loads [`render.yaml`](./render.yaml) and auto-generates 256-bit `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET`, and `DATA_ENCRYPTION_KEY`.
3. Fill in:
   - `DATABASE_URL` → Neon pooled URL
   - `APP_ORIGIN` → your Vercel URL (e.g. `https://elvyntra-pace.vercel.app`)
   - `BREVO_API_KEY` *(or SMTP credentials)*
   - `EMAIL_FROM` → `Elvyntra Pace <verified-sender>`
   - `GOOGLE_WEB_CLIENT_ID` → *(public Web Client ID from Google Cloud Console)*
4. Verify live health:
   - `https://<your-api>.onrender.com/healthz` → `{"status":"ok","storage":"postgres"}`
   - `https://<your-api>.onrender.com/readyz` → `{"status":"ready","storage":"postgres","dbLatencyMs":...}` *(returns `503` if Neon is unreachable)*

---

## Step 5 — Vercel (Flutter Web / PWA)
Build Flutter Web pointing at your live **Render** URL, then deploy `build/web`:
```powershell
cd "c:\Users\Vachaspati Mishra\Projects\elvyntra_pace\frontend"
flutter build web --release `
  --dart-define=PACE_API_URL=https://<your-api>.onrender.com `
  --dart-define=GOOGLE_WEB_CLIENT_ID=<your-public-web-client-id>
npx vercel --prod
```
*(If you don't use Google Sign-In yet, omit the `GOOGLE_WEB_CLIENT_ID` line.)*
[`frontend/vercel.json`](./frontend/vercel.json) handles SPA rewrites, security headers, and immutable asset caching. Copy your live Vercel URL (e.g. `https://elvyntra-pace.vercel.app`) back into Render's **`APP_ORIGIN`** env var and click **Save & Deploy** on Render.

---

## Step 6 — Google Sign-In Setup (Optional but Recommended)
1. Go to [Google Cloud Console](https://console.cloud.google.com) → **APIs & Services → Credentials**.
2. Create an **OAuth 2.0 Web Client ID**:
   - **Authorized JavaScript origins:** `https://<your-app>.vercel.app` (and `http://localhost:8090` for local testing)
3. Copy the Web Client ID into:
   - Render env var `GOOGLE_WEB_CLIENT_ID`
   - Flutter build flag `--dart-define=GOOGLE_WEB_CLIENT_ID=...`
   - GitHub Actions variable `GOOGLE_WEB_CLIENT_ID` (for APK releases)
4. For Android APK native picker, also create an **Android OAuth Client ID** for package `com.elvyntra.elvyntra_pace` with your keystore's SHA-1 fingerprint.

---

## Step 7 — GitHub Releases (Android APK)
1. Add repo variables (**Settings → Secrets and variables → Actions → Variables**):
   - `PACE_API_URL` = `https://<your-api>.onrender.com`
   - `GOOGLE_WEB_CLIENT_ID` = `<your-public-web-client-id>` *(optional)*
2. Push a tag:
   ```powershell
   git tag v1.0.0
   git push origin v1.0.0
   ```
3. Download link: `https://github.com/vachaspatimishraa/elvyntra-pace/releases/latest/download/elvyntra-pace-latest.apk`

---

## Step 8 — Smoke Test After Going Live
1. `https://<your-api>.onrender.com/healthz` → `{"status":"ok","storage":"postgres"}`
2. `https://<your-api>.onrender.com/readyz` → `{"status":"ready","storage":"postgres",...}`
3. Open your Vercel URL → sign up with email (or Google) → create a track with **Custom stages** or **CSV/JSON** → open in an incognito tab or second device → sign in with the same account and verify your tracks, stages, and tasks **auto-sync** from Neon Postgres!

---

## Honest 100,000-User Scaling Plan (What Free Tier Handles vs. When to Upgrade)

| Users | Recommended Tier | Why |
|---|---|---|
| **0 – 5,000 users** | **₹0 Free Tier** (Render Free + Neon Free 0.5 GB + Vercel Hobby + Brevo Free) | Works out of the box. Add a free 14-min keep-alive ping on `/healthz` (`cron-job.org`). |
| **5,000 – 30,000 users** | **Render Starter** (always-on, no cold start) + **Neon Launch** (autoscaling compute, PITR backups) | Eliminates Render Free sleep & Neon Free storage/compute caps. |
| **30,000 – 100,000+ users** | **2+ Render Standard replicas** + **Neon Scale** (connection pooler + read replica) + **Upstash Redis** (distributed rate limits & cache) + **Cloudflare** in front | Our API is already stateless with DB-backed idempotency & sync ops, so scaling horizontally across replicas works cleanly. |

### Production Safety Built Into the Backend Today
- **Fail-fast boot (`assertProductionSafety`):** Refuses to start in production without `DATABASE_URL` or with weak/dev JWT & encryption secrets.
- **Zero SQL injection:** 100% parameterized Prisma queries (`PrismaPaceStore`) with eager nested includes (zero N+1 on track trees).
- **Argon2id** hashing for passwords & OTPs, attempt caps, expiry, and `HttpOnly; Secure; SameSite=None` cookies for cross-origin Vercel↔Render sessions.
- **DB-backed idempotency & offline sync** (`IdempotencyRecord` + `SyncOperation.clientOpId @unique`) safe across multiple replicas.
- **Rate limiting (HTTP `429`)**, Brotli compression, `trustProxy: true`, HSTS + strict security headers, Pino secret redaction, Prometheus `/metrics` (`p95`), and graceful `SIGTERM`/`SIGINT` shutdown.
- **Wait before 100K:** Replace single-instance rate limiter with Redis store (`REDIS_URL` + Upstash), add a **BullMQ** worker for bulk email/PDF jobs, run a **`k6` load test** (`p95 < 500ms`), and execute one **Neon PITR backup restore drill**.
