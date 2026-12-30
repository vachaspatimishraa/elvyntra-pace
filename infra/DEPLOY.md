# Elvyntra Pace — Zero-Cost Production Deployment Guide

1. **Frontend (Web/PWA):** Build `frontend/` (`flutter build web --release`) and deploy `frontend/build/web` to **Cloudflare Pages** (Free, auto HTTPS, Brotli, global CDN).
2. **Backend (API + DB + Cache):** Provision an **Oracle Cloud Always Free ARM** VM (4 OCPUs, 24 GB RAM), copy `elvyntra_pace/` + real `.env`, and run:
   ```bash
   docker compose -f infra/docker-compose.prod.yml up -d --build
   ```
3. **Database Migrations:**
   ```bash
   docker compose -f infra/docker-compose.prod.yml exec api-1 npx prisma migrate deploy
   ```
4. **Object Storage & APKs:** Upload WebP avatars, template packs, and signed `app-release.apk` to **Cloudflare R2** (10 GB free, ₹0 egress).
5. **Backups & Monitoring:** Schedule `infra/backup-pg.sh` daily via cron and scrape `/metrics` with **Grafana Cloud Free** using `infra/prometheus-alerts.yml`.
6. **Health & Rollbacks:** CI checks `GET /readyz` after deploy; if unhealthy, automatically rolls back to the previous healthy image tag.
