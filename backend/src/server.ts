import { randomUUID } from 'node:crypto';
import Fastify, { type FastifyReply, type FastifyRequest } from 'fastify';
import compress from '@fastify/compress';
import cookie from '@fastify/cookie';
import cors from '@fastify/cors';
import rateLimit from '@fastify/rate-limit';
import { Registry, Histogram, Counter, collectDefaultMetrics } from 'prom-client';
import { z } from 'zod';
import { config, googleClientId, isProd } from './config.js';
import { checkDatabaseHealth, getPrisma } from './db.js';
import { GoogleTokenVerifier } from './services/google-verifier.js';
import { sendOtpEmail } from './services/email-service.js';
import {
  generateOtp6,
  hashRefreshToken,
  hashSecret,
  signJwt,
  signRefreshToken,
  verifyJwt,
  verifySecret,
  type AccessTokenPayload,
  type UserRole,
} from './crypto.js';
import { logger } from './logger.js';
import { matchesWholeWord } from './store/data-store.js';
import { MemoryPaceStore } from './store/memory-store.js';
import { PrismaPaceStore } from './store/prisma-store.js';
import type { IPaceStore } from './store/repository.js';

declare module 'fastify' {
  interface FastifyRequest {
    authUser?: AccessTokenPayload;
    startTimeNs?: bigint;
    traceId?: string;
  }
}

const ADMIN_ROLES: UserRole[] = ['EDITOR', 'ADMIN', 'SUPER_ADMIN'];

function paginationParams(query: Record<string, unknown>) {
  const limitRaw = Number(query.limit ?? 20);
  const offsetRaw = Number(query.offset ?? 0);
  const limit = Number.isFinite(limitRaw) ? Math.min(Math.max(Math.trunc(limitRaw), 1), 50) : 20;
  const offset = Number.isFinite(offsetRaw) ? Math.max(Math.trunc(offsetRaw), 0) : 0;
  return { limit, offset };
}

function defaultNotifPref(userId: string, now: string) {
  return {
    userId,
    masterEnabled: true,
    ringTone: 'classic' as const,
    repeatUntilDismissed: true,
    vibrate: true,
    channels: {
      taskReminders: { enabled: true },
      dailyMorningPlan: { enabled: true, time: '07:30' },
      overdueAlerts: { enabled: true },
      syllabusNudge: { enabled: true, time: '18:00' },
      focusTimerDone: { enabled: true },
      eveningCheckIn: { enabled: true, time: '21:30' },
    },
    updatedAt: now,
  };
}

export async function buildServer(options?: { store?: IPaceStore }) {
  const store: IPaceStore =
    options?.store ??
    (config.DATABASE_URL ? new PrismaPaceStore(getPrisma()) : new MemoryPaceStore());
  await store.seed();

  const metrics = new Registry();
  collectDefaultMetrics({ register: metrics });
  const reqDuration = new Histogram({
    name: 'pace_http_request_duration_seconds',
    help: 'HTTP request latency histogram for p95 tracking',
    labelNames: ['method', 'route', 'status'],
    buckets: [0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2, 5],
    registers: [metrics],
  });
  const reqCounter = new Counter({
    name: 'pace_http_requests_total',
    help: 'Total HTTP requests',
    labelNames: ['method', 'route', 'status'],
    registers: [metrics],
  });

  const app = Fastify({
    loggerInstance: logger,
    trustProxy: true,
    bodyLimit: 5 * 1024 * 1024,
  });

  // Production-Readiness #7: Brotli / Gzip compression
  await app.register(compress, {
    encodings: ['br', 'gzip', 'deflate'],
    threshold: 512,
  });

  // Production-Readiness #19: Secure cookies
  await app.register(cookie);

  const allowedOrigins = config.APP_ORIGIN.split(',')
    .map((o) => o.trim())
    .filter(Boolean);

  await app.register(cors, {
    origin: isProd ? allowedOrigins : true,
    credentials: true,
    methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
    allowedHeaders: ['Content-Type', 'Authorization', 'Idempotency-Key', 'X-Trace-Id'],
  });

  // Production-Readiness #18: Rate limiting (HTTP 429)
  await app.register(rateLimit, {
    max: config.NODE_ENV === 'test' ? 500 : 120,
    timeWindow: '1 minute',
    errorResponseBuilder: () => ({
      error: 'Too many requests. Please slow down and try again in a minute.',
      code: 'RATE_LIMITED',
    }),
  });

  app.addHook('onRequest', async (req, reply) => {
    req.startTimeNs = process.hrtime.bigint();
    req.traceId = (req.headers['x-trace-id'] as string) || randomUUID();
    reply.header('x-trace-id', req.traceId);
    reply.header('x-content-type-options', 'nosniff');
    reply.header('x-frame-options', 'DENY');
    reply.header('referrer-policy', 'strict-origin-when-cross-origin');
    reply.header('permissions-policy', 'camera=(), microphone=(), geolocation=()');
    if (isProd) {
      reply.header('strict-transport-security', 'max-age=31536000; includeSubDomains; preload');
    }
  });

  app.addHook('onResponse', async (req, reply) => {
    const start = req.startTimeNs ?? process.hrtime.bigint();
    const seconds = Number(process.hrtime.bigint() - start) / 1e9;
    const route = req.routeOptions?.url || req.url.split('?')[0];
    const status = String(reply.statusCode);
    reqDuration.observe({ method: req.method, route, status }, seconds);
    reqCounter.inc({ method: req.method, route, status });
  });

  app.setErrorHandler((err, req, reply) => {
    const statusCode = (err as { statusCode?: number }).statusCode ?? 500;
    if (statusCode >= 500) {
      logger.error({ err, traceId: req.traceId }, 'Unhandled API error');
      return reply.code(statusCode).send({
        error: 'Something went wrong on our side. Please try again.',
        traceId: req.traceId,
      });
    }
    return reply.code(statusCode).send({ error: err instanceof Error ? err.message : 'Request failed.' });
  });

  function setSessionCookies(reply: FastifyReply, refreshToken: string) {
    reply.setCookie('pace_refresh', refreshToken, {
      httpOnly: true,
      secure: config.COOKIE_SECURE || isProd,
      sameSite: isProd ? 'none' : 'lax',
      path: '/v1/auth',
      maxAge: 60 * 60 * 24 * 30,
    });
  }

  async function requireAuth(req: FastifyRequest, reply: FastifyReply): Promise<boolean> {
    const authHeader = req.headers.authorization;
    const token = authHeader?.startsWith('Bearer ') ? authHeader.slice(7).trim() : null;
    if (!token) {
      await reply.code(401).send({ error: 'Authentication required. Please sign in.' });
      return false;
    }
    const payload = verifyJwt(token);
    if (!payload) {
      await reply.code(401).send({ error: 'Session expired. Please sign in again.' });
      return false;
    }
    req.authUser = payload;
    return true;
  }

  async function requireRoles(req: FastifyRequest, reply: FastifyReply, allowed: UserRole[]): Promise<boolean> {
    if (!(await requireAuth(req, reply))) return false;
    if (!allowed.includes(req.authUser!.role)) {
      await reply.code(403).send({ error: 'You do not have permission for this action.' });
      return false;
    }
    return true;
  }

  // Health & Metrics
  app.get('/healthz', async () => ({ status: 'ok', service: 'elvyntra-pace-api', storage: store.mode }));
  app.get('/v1/app/version', async () => {
    const dbRel = await store.getLatestRelease('android');
    if (dbRel && dbRel.platform === 'android') {
      return {
        platform: 'android',
        latestVersion: dbRel.latestVer,
        latestBuild: config.APP_LATEST_BUILD,
        minVersion: dbRel.minVer,
        minBuild: config.APP_MIN_BUILD,
        forceUpdate: dbRel.updateMode === 'FORCE' || config.APP_FORCE_UPDATE,
        downloadUrl: config.APP_DOWNLOAD_URL,
        apkUrl: dbRel.apkDirectUrl || config.APP_APK_URL,
        releaseNotes: dbRel.releaseNotes,
        source: 'database',
      };
    }
    return {
      platform: 'android',
      latestVersion: config.APP_LATEST_VERSION,
      latestBuild: config.APP_LATEST_BUILD,
      minVersion: '1.0.0',
      minBuild: config.APP_MIN_BUILD,
      forceUpdate: config.APP_FORCE_UPDATE,
      downloadUrl: config.APP_DOWNLOAD_URL,
      apkUrl: config.APP_APK_URL,
      releaseNotes: config.APP_RELEASE_NOTES,
      source: 'env',
    };
  });
  app.get('/readyz', async (_req, reply) => {
    const db = await checkDatabaseHealth();
    if (!db.ok) {
      return reply.code(503).send({ status: 'not-ready', storage: store.mode, dbLatencyMs: db.latencyMs });
    }
    return {
      status: 'ready',
      storage: store.mode,
      dbLatencyMs: db.latencyMs,
      cache: config.REDIS_URL ? 'configured' : 'single-instance',
    };
  });
  app.get('/metrics', async (_req, reply) => {
    reply.type(metrics.contentType);
    return metrics.metrics();
  });

  // Public Release, Templates & Broadcast Announcements
  app.get('/v1/app/release', async (req) => {
    const platform = String((req.query as Record<string, unknown>).platform ?? 'android');
    return { release: await store.getLatestRelease(platform) };
  });

  app.get('/v1/templates', async (req) => {
    const { limit, offset } = paginationParams(req.query as Record<string, unknown>);
    const { items, total } = await store.listPublishedTemplates(limit, offset);
    return { items, total, limit, offset };
  });

  app.get('/v1/announcements', async (req) => {
    const authHeader = req.headers.authorization;
    const payload = authHeader?.startsWith('Bearer ') ? verifyJwt(authHeader.slice(7).trim()) : null;
    const displayName = payload?.name ?? 'learner';
    const items = (await store.listActiveAnnouncements()).map((a) => ({
      ...a,
      title: a.title.replaceAll('{{name}}', displayName),
      body: a.body.replaceAll('{{name}}', displayName),
    }));
    return { items };
  });

  // Email-Only Authentication (ZERO Elvyntra ID concept anywhere)
  const registerSchema = z.object({
    name: z.string().trim().min(2).max(80),
    email: z.string().trim().email().max(120),
    phone: z.string().trim().min(7).max(20).optional().nullable(),
    password: z.string().min(8, 'Password must be at least 8 characters.').max(128),
    otp: z.string().regex(/^\d{6}$/, 'Enter the 6-digit email verification code.'),
    avatarUrl: z.string().url().optional().nullable(),
  });

  app.post('/v1/auth/register', { config: { rateLimit: { max: 15, timeWindow: '1 minute' } } }, async (req, reply) => {
    const parsed = registerSchema.safeParse(req.body);
    if (!parsed.success) {
      return reply.code(400).send({ error: parsed.error.issues[0]?.message ?? 'Invalid registration data.' });
    }
    const email = parsed.data.email.toLowerCase();
    if (await store.getUserByEmail(email)) {
      return reply.code(409).send({ error: 'An account with this email already exists. Please sign in.' });
    }
    const challenge = await store.findActiveOtp(email, 'SIGNUP');
    if (!challenge || challenge.expiresAt < Date.now()) {
      return reply.code(400).send({ error: 'Verification code expired or missing. Tap Send OTP first.' });
    }
    if (challenge.attempts >= 5) {
      return reply.code(429).send({ error: 'Too many invalid attempts. Request a new code.' });
    }
    await store.incrementOtpAttempts(challenge.id);
    if (!(await verifySecret(challenge.codeHash, parsed.data.otp))) {
      return reply.code(400).send({ error: 'Incorrect 6-digit verification code.' });
    }
    await store.consumeOtp(challenge.id);

    const now = new Date().toISOString();
    const user = await store.createUser({
      id: randomUUID(),
      email,
      passwordHash: await hashSecret(parsed.data.password),
      googleSub: null,
      name: parsed.data.name,
      phone: parsed.data.phone ?? null,
      avatarUrl: parsed.data.avatarUrl ?? null,
      role: 'USER',
      emailVerifiedAt: now,
      phoneVerifiedAt: null,
      createdAt: now,
    });
    await store.upsertNotificationPref(defaultNotifPref(user.id, now));
    const accessToken = signJwt({ sub: user.id, email: user.email, role: user.role, name: user.name });
    const refresh = signRefreshToken();
    await store.createSession(hashRefreshToken(refresh), user.id);
    setSessionCookies(reply, refresh);
    return reply.code(201).send({ accessToken, user: store.publicUser(user) });
  });

  const loginSchema = z.object({
    email: z.string().trim().email(),
    password: z.string().min(1),
  });

  app.post('/v1/auth/login', { config: { rateLimit: { max: 20, timeWindow: '1 minute' } } }, async (req, reply) => {
    const parsed = loginSchema.safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: 'Enter a valid email and password.' });
    const user = await store.getUserByEmail(parsed.data.email);
    if (!user || !user.passwordHash || !(await verifySecret(user.passwordHash, parsed.data.password))) {
      return reply.code(401).send({ error: 'Incorrect email or password.' });
    }
    const accessToken = signJwt({ sub: user.id, email: user.email, role: user.role, name: user.name });
    const refresh = signRefreshToken();
    await store.createSession(hashRefreshToken(refresh), user.id);
    setSessionCookies(reply, refresh);
    return { accessToken, user: store.publicUser(user) };
  });

  // Google Sign-In (verifies real Google ID token via google-auth-library)
  const googleVerifier = new GoogleTokenVerifier(googleClientId);
  const googleAuthSchema = z.object({
    email: z.string().trim().email().max(120).optional(),
    name: z.string().trim().min(1).max(80).optional(),
    googleSub: z.string().trim().min(2).max(120).optional(),
    avatarUrl: z.string().url().optional().nullable(),
    idToken: z.string().min(10).optional(),
  });

  app.post('/v1/auth/google', { config: { rateLimit: { max: 20, timeWindow: '1 minute' } } }, async (req, reply) => {
    const parsed = googleAuthSchema.safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: 'Invalid Google sign-in payload.' });

    let email = '';
    let name = '';
    let googleSub = '';
    let avatarUrl: string | null = null;

    if (parsed.data.idToken) {
      if (!googleClientId) {
        return reply.code(501).send({
          error: 'Configure GOOGLE_WEB_CLIENT_ID on the backend to verify Google ID tokens.',
        });
      }
      try {
        const verified = await googleVerifier.verifyIdToken(parsed.data.idToken);
        if (!verified.email) return reply.code(400).send({ error: 'Google account did not return an email address.' });
        email = verified.email;
        name = verified.name || email.split('@')[0] || 'Google User';
        googleSub = verified.sub;
        avatarUrl = verified.picture ?? null;
      } catch (err) {
        return reply.code(401).send({
          error: err instanceof Error ? `Google verification failed: ${err.message}` : 'Invalid Google token.',
        });
      }
    } else if (!isProd) {
      email = parsed.data.email?.toLowerCase() ?? '';
      if (!email) return reply.code(400).send({ error: 'Enter your Google email address to continue.' });
      name = parsed.data.name || email.split('@')[0] || 'Google User';
      googleSub = parsed.data.googleSub || `google-dev-${email}`;
      avatarUrl = parsed.data.avatarUrl ?? null;
    } else {
      return reply.code(400).send({ error: 'Google ID token is required in production.' });
    }

    let user = await store.getUserByEmail(email);
    const now = new Date().toISOString();
    if (!user) {
      user = await store.createUser({
        id: randomUUID(),
        email,
        passwordHash: null,
        googleSub,
        name,
        phone: null,
        avatarUrl,
        role: 'USER',
        emailVerifiedAt: now,
        phoneVerifiedAt: null,
        createdAt: now,
      });
      await store.upsertNotificationPref(defaultNotifPref(user.id, now));
    } else {
      user = await store.updateUser(user.id, {
        googleSub: user.googleSub ?? googleSub,
        emailVerifiedAt: user.emailVerifiedAt ?? now,
        ...(avatarUrl && !user.avatarUrl ? { avatarUrl } : {}),
      });
    }

    const accessToken = signJwt({ sub: user.id, email: user.email, role: user.role, name: user.name });
    const refresh = signRefreshToken();
    await store.createSession(hashRefreshToken(refresh), user.id);
    setSessionCookies(reply, refresh);
    return { accessToken, user: store.publicUser(user) };
  });

  app.post('/v1/auth/otp/request', { config: { rateLimit: { max: 10, timeWindow: '1 minute' } } }, async (req, reply) => {
    const parsed = z
      .object({
        target: z.string().trim().min(5).max(120),
        purpose: z.enum(['SIGNUP', 'RESET_PW', 'CHANGE_EMAIL', 'CHANGE_PHONE']),
      })
      .safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: 'Enter a valid email or phone number.' });

    const target = parsed.data.target.toLowerCase();
    const existing = await store.getUserByEmail(target);
    if (parsed.data.purpose === 'SIGNUP' && existing) {
      return reply.code(409).send({ error: 'An account with this email already exists. Please sign in.' });
    }
    const code = generateOtp6();
    await store.createOtp({
      id: randomUUID(),
      userId: existing?.id ?? null,
      target,
      purpose: parsed.data.purpose,
      codeHash: await hashSecret(code),
      attempts: 0,
      expiresAt: Date.now() + 10 * 60 * 1000,
      consumedAt: null,
    });
    if (!isProd) store.setDevOtp(`${parsed.data.purpose}:${target}`, code);

    let via = 'dev-log';
    if (parsed.data.purpose === 'SIGNUP' || parsed.data.purpose === 'RESET_PW' || parsed.data.purpose === 'CHANGE_EMAIL') {
      try {
        const result = await sendOtpEmail(target, code, parsed.data.purpose);
        via = result.via;
      } catch (err) {
        logger.error({ err, target }, 'Failed to send OTP email');
        return reply.code(502).send({ error: 'Could not send verification email. Please try again.' });
      }
    }
    return {
      sent: true,
      via,
      message: 'Verification code sent (expires in 10 minutes).',
      ...(!isProd ? { devOtp: code } : {}),
    };
  });

  app.post('/v1/auth/otp/verify-reset', { config: { rateLimit: { max: 15, timeWindow: '1 minute' } } }, async (req, reply) => {
    const parsed = z
      .object({
        email: z.string().trim().email(),
        otp: z.string().regex(/^\d{6}$/, 'Enter the 6-digit verification code.'),
        newPassword: z.string().min(8, 'Password must be at least 8 characters.').max(128),
      })
      .safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: parsed.error.issues[0]?.message ?? 'Invalid OTP request.' });

    const email = parsed.data.email.toLowerCase();
    const challenge = await store.findActiveOtp(email, 'RESET_PW');
    if (!challenge || challenge.expiresAt < Date.now()) {
      return reply.code(400).send({ error: 'Verification code expired. Tap Resend code.' });
    }
    if (challenge.attempts >= 5) {
      return reply.code(429).send({ error: 'Too many invalid attempts. Request a new code.' });
    }
    await store.incrementOtpAttempts(challenge.id);
    if (!(await verifySecret(challenge.codeHash, parsed.data.otp))) {
      return reply.code(400).send({ error: 'Incorrect 6-digit verification code.' });
    }
    const user = await store.getUserByEmail(email);
    if (!user) return reply.code(404).send({ error: 'No account found for this email.' });
    await store.consumeOtp(challenge.id);
    await store.updateUser(user.id, { passwordHash: await hashSecret(parsed.data.newPassword) });
    return { updated: true, message: 'Password updated. You can now sign in.' };
  });

  app.post('/v1/auth/logout', async (req, reply) => {
    const refresh = req.cookies.pace_refresh;
    if (refresh) await store.revokeSession(hashRefreshToken(refresh));
    reply.clearCookie('pace_refresh', { path: '/v1/auth' });
    return { loggedOut: true };
  });

  // Profile, Export & Universal Notifications
  app.get('/v1/me', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    const user = await store.getUserById(req.authUser!.sub);
    if (!user) return reply.code(404).send({ error: 'User not found.' });
    return { user: store.publicUser(user) };
  });

  app.patch('/v1/me', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    let user = await store.getUserById(req.authUser!.sub);
    if (!user) return reply.code(404).send({ error: 'User not found.' });
    const parsed = z
      .object({
        name: z.string().trim().min(2).max(80).optional(),
        avatarUrl: z.string().url().nullable().optional(),
        email: z.string().trim().email().optional(),
        phone: z.string().trim().min(7).max(20).nullable().optional(),
        otp: z.string().regex(/^\d{6}$/).optional(),
      })
      .safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: parsed.error.issues[0]?.message ?? 'Invalid profile update.' });

    const patch: Record<string, unknown> = {};
    if (parsed.data.email && parsed.data.email.toLowerCase() !== user.email) {
      const target = parsed.data.email.toLowerCase();
      if (await store.getUserByEmail(target)) {
        return reply.code(409).send({ error: 'That email is already linked to another account.' });
      }
      const ch = await store.findActiveOtp(target, 'CHANGE_EMAIL');
      if (!parsed.data.otp || !ch || ch.expiresAt < Date.now() || !(await verifySecret(ch.codeHash, parsed.data.otp))) {
        return reply.code(400).send({ error: 'Valid 6-digit OTP required to change email.' });
      }
      await store.consumeOtp(ch.id);
      patch.email = target;
      patch.emailVerifiedAt = new Date().toISOString();
    }

    if (parsed.data.phone !== undefined && parsed.data.phone !== user.phone) {
      if (parsed.data.phone) {
        const ch = await store.findActiveOtp(parsed.data.phone, 'CHANGE_PHONE');
        if (!parsed.data.otp || !ch || ch.expiresAt < Date.now() || !(await verifySecret(ch.codeHash, parsed.data.otp))) {
          return reply.code(400).send({ error: 'Valid 6-digit OTP required to update phone number.' });
        }
        await store.consumeOtp(ch.id);
        patch.phone = parsed.data.phone;
        patch.phoneVerifiedAt = new Date().toISOString();
      } else {
        patch.phone = null;
        patch.phoneVerifiedAt = null;
      }
    }

    if (parsed.data.name !== undefined) patch.name = parsed.data.name;
    if (parsed.data.avatarUrl !== undefined) patch.avatarUrl = parsed.data.avatarUrl;
    user = await store.updateUser(user.id, patch);
    return { user: store.publicUser(user) };
  });

  app.get('/v1/export/json', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    const uid = req.authUser!.sub;
    const [tracks, progress, todos, notifications] = await Promise.all([
      store.listTracks(uid),
      store.listStageProgress(uid),
      store.listAllUserTodos(uid),
      store.getNotificationPref(uid),
    ]);
    return {
      schemaVersion: 1,
      app: 'Elvyntra Pace',
      exportedAt: new Date().toISOString(),
      tracks,
      progress,
      todos,
      notifications,
    };
  });

  app.get('/v1/notifications/prefs', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    return { prefs: await store.getNotificationPref(req.authUser!.sub) };
  });

  app.put('/v1/notifications/prefs', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    const parsed = z
      .object({
        masterEnabled: z.boolean(),
        ringTone: z.enum(['classic', 'chime', 'pulse', 'silent']),
        repeatUntilDismissed: z.boolean(),
        vibrate: z.boolean(),
        channels: z.record(z.object({ enabled: z.boolean(), time: z.string().optional() })),
      })
      .safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: 'Invalid notification preferences.' });
    const updated = await store.upsertNotificationPref({
      userId: req.authUser!.sub,
      ...parsed.data,
      updatedAt: new Date().toISOString(),
    });
    return { prefs: updated };
  });

  // Tracks, UUID Syllabus & Whole-Word Systems
  app.get('/v1/tracks', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    const [tracks, progress] = await Promise.all([
      store.listTracks(req.authUser!.sub),
      store.listStageProgress(req.authUser!.sub),
    ]);
    return { tracks, progress };
  });

  app.get('/v1/systems/:trackId', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    const { trackId } = req.params as { trackId: string };
    const track = await store.getTrackById(trackId);
    if (!track || track.userId !== req.authUser!.sub) {
      return reply.code(404).send({ error: 'Track not found.' });
    }
    const rules = await store.listSystemRules(trackId);
    const flatTopics = track.subjects.flatMap((s) =>
      s.units.flatMap((u) => u.topics.map((t) => ({ ...t, subjectName: s.name, unitName: u.name }))),
    );
    const grouped = rules.map((rule) => ({
      ...rule,
      topics: flatTopics.filter(
        (t) =>
          t.tags.some((tag) => rule.matchTags.includes(tag)) ||
          rule.matchKeywords.some((kw) => matchesWholeWord(`${t.title} ${t.unitName}`, kw)),
      ),
    }));
    return { systems: grouped };
  });

  // To-Do CRUD (Paginated #5)
  app.get('/v1/todos', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    const query = req.query as Record<string, unknown>;
    const { limit, offset } = paginationParams(query);
    const q = String(query.q ?? '');
    const { items, total } = await store.listTodos(req.authUser!.sub, q, limit, offset);
    return { items, total, limit, offset };
  });

  app.post('/v1/todos', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    const parsed = z
      .object({
        id: z.string().min(1).max(80).optional(),
        topicId: z.string().optional().nullable(),
        stageKey: z.string().max(16).optional().nullable(),
        title: z.string().trim().min(1).max(200),
        dueDate: z.string().max(20).optional().nullable(),
        dueTime: z.string().max(10).optional().nullable(),
        reminderOffsetMins: z.number().int().min(0).max(10080).optional().nullable(),
        ringAlarm: z.boolean().default(false),
        priority: z.enum(['LOW', 'MEDIUM', 'HIGH']).default('MEDIUM'),
      })
      .safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: parsed.error.issues[0]?.message ?? 'Invalid task.' });
    const now = new Date().toISOString();
    const todo = await store.upsertTodo({
      id: parsed.data.id ?? randomUUID(),
      userId: req.authUser!.sub,
      topicId: parsed.data.topicId ?? null,
      stageKey: parsed.data.stageKey ?? null,
      title: parsed.data.title,
      dueDate: parsed.data.dueDate ?? null,
      dueTime: parsed.data.dueTime ?? null,
      reminderOffsetMins: parsed.data.reminderOffsetMins ?? null,
      ringAlarm: parsed.data.ringAlarm,
      priority: parsed.data.priority,
      completedAt: null,
      updatedAt: now,
      deletedAt: null,
    });
    return reply.code(201).send({ todo });
  });

  app.patch('/v1/todos/:id', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    const { id } = req.params as { id: string };
    const existing = await store.getTodoById(id);
    if (!existing || existing.userId !== req.authUser!.sub) {
      return reply.code(404).send({ error: 'Task not found.' });
    }
    const patch = z
      .object({
        title: z.string().trim().min(1).max(200).optional(),
        completed: z.boolean().optional(),
        ringAlarm: z.boolean().optional(),
        dueDate: z.string().nullable().optional(),
        dueTime: z.string().nullable().optional(),
        reminderOffsetMins: z.number().int().min(0).max(10080).nullable().optional(),
        priority: z.enum(['LOW', 'MEDIUM', 'HIGH']).optional(),
      })
      .safeParse(req.body);
    if (!patch.success) return reply.code(400).send({ error: 'Invalid task update.' });
    if (patch.data.title !== undefined) existing.title = patch.data.title;
    if (patch.data.completed !== undefined) existing.completedAt = patch.data.completed ? new Date().toISOString() : null;
    if (patch.data.ringAlarm !== undefined) existing.ringAlarm = patch.data.ringAlarm;
    if (patch.data.dueDate !== undefined) existing.dueDate = patch.data.dueDate;
    if (patch.data.dueTime !== undefined) existing.dueTime = patch.data.dueTime;
    if (patch.data.reminderOffsetMins !== undefined) existing.reminderOffsetMins = patch.data.reminderOffsetMins;
    if (patch.data.priority !== undefined) existing.priority = patch.data.priority;
    existing.updatedAt = new Date().toISOString();
    return { todo: await store.upsertTodo(existing) };
  });

  app.delete('/v1/todos/:id', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    const { id } = req.params as { id: string };
    const existing = await store.getTodoById(id);
    if (!existing || existing.userId !== req.authUser!.sub) {
      return reply.code(404).send({ error: 'Task not found.' });
    }
    await store.softDeleteTodo(id);
    return { deleted: true, id };
  });

  // Offline-First Idempotent Delta Sync (#25)
  app.post('/v1/sync/push', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    const idemKeyRaw = String(req.headers['idempotency-key'] ?? '').trim();
    const scopedIdem = idemKeyRaw ? `${req.authUser!.sub}:${idemKeyRaw}` : '';
    if (scopedIdem) {
      const cached = await store.getIdempotency(scopedIdem);
      if (cached) return reply.code(cached.statusCode).send(cached.response);
    }

    const parsed = z
      .object({
        ops: z
          .array(
            z.object({
              clientOpId: z.string().min(4).max(120),
              entityType: z.enum(['TODO', 'STAGE_PROGRESS', 'TRACK']),
              entityId: z.string().min(1).max(120),
              op: z.enum(['UPSERT', 'DELETE']),
              payload: z.record(z.unknown()),
            }),
          )
          .min(1)
          .max(100),
      })
      .safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: 'Invalid sync payload.' });

    let applied = 0;
    let skipped = 0;
    const now = new Date().toISOString();
    for (const op of parsed.data.ops) {
      if (await store.hasSyncOp(op.clientOpId)) {
        skipped += 1;
        continue;
      }
      await store.recordSyncOp({ userId: req.authUser!.sub, ...op });
      if (op.entityType === 'TODO' && op.op === 'UPSERT' && typeof op.payload.title === 'string') {
        await store.upsertTodo({
          id: op.entityId,
          userId: req.authUser!.sub,
          topicId: (op.payload.topicId as string | null) ?? null,
          stageKey: (op.payload.stageKey as string | null) ?? null,
          title: op.payload.title,
          dueDate: (op.payload.dueDate as string | null) ?? null,
          dueTime: (op.payload.dueTime as string | null) ?? null,
          reminderOffsetMins: (op.payload.reminderOffsetMins as number | null) ?? null,
          ringAlarm: Boolean(op.payload.ringAlarm),
          priority: (op.payload.priority as 'LOW' | 'MEDIUM' | 'HIGH') ?? 'MEDIUM',
          completedAt: (op.payload.completedAt as string | null) ?? null,
          updatedAt: now,
          deletedAt: null,
        });
      }
      applied += 1;
    }

    const response = { applied, skipped, serverTime: now };
    if (scopedIdem) await store.saveIdempotency(scopedIdem, req.authUser!.sub, '/v1/sync/push', 200, response);
    return response;
  });

  // Full per-user cloud snapshot sync (cross-device Web <-> Android <-> Desktop)
  const scopeId = (uid: string, raw: string) => (raw.startsWith(`u_${uid}_`) ? raw : `u_${uid}_${raw}`);
  const unscopeId = (uid: string, raw: string) =>
    raw.startsWith(`u_${uid}_`) ? raw.slice(`u_${uid}_`.length) : raw;

  const snapshotSchema = z.object({
    tracks: z
      .array(
        z.object({
          id: z.string().min(1).max(160),
          title: z.string().min(1).max(200),
          description: z.string().max(1000).default(''),
          weightByTime: z.boolean().default(true),
          stages: z
            .array(
              z.object({
                key: z.string().min(1).max(16),
                label: z.string().min(1).max(60),
                shortLabel: z.string().min(1).max(8),
              }),
            )
            .min(1)
            .max(12),
          subjects: z.array(
            z.object({
              id: z.string().min(1).max(160),
              name: z.string().min(1).max(240),
              units: z.array(
                z.object({
                  id: z.string().min(1).max(160),
                  name: z.string().min(1).max(240),
                  topics: z.array(
                    z.object({
                      id: z.string().min(1).max(160),
                      title: z.string().min(1).max(400),
                      estMinutes: z.number().int().min(1).max(1000).default(30),
                      phase: z.number().int().min(1).max(50).default(1),
                      tags: z.array(z.string().max(80)).max(30).default([]),
                    }),
                  ),
                }),
              ),
            }),
          ),
        }),
      )
      .max(100),
    systemRules: z
      .array(
        z.object({
          id: z.string().min(1).max(160),
          trackId: z.string().min(1).max(160),
          name: z.string().min(1).max(200),
          phase: z.number().int().min(1).max(50).default(1),
          tags: z.array(z.string().max(80)).max(30).default([]),
          keywords: z.array(z.string().max(80)).max(30).default([]),
        }),
      )
      .max(500)
      .default([]),
    completedStages: z.array(z.string().max(240)).max(25000).default([]),
    todos: z
      .array(
        z.object({
          id: z.string().min(1).max(160),
          title: z.string().min(1).max(300),
          topicId: z.string().max(160).nullable().optional(),
          stageKey: z.string().max(16).nullable().optional(),
          dueDate: z.string().max(20).nullable().optional(),
          dueTime: z.string().max(10).nullable().optional(),
          reminderOffsetMins: z.number().int().min(0).max(10080).nullable().optional(),
          ringAlarm: z.boolean().default(false),
          priority: z.string().default('medium'),
          completed: z.boolean().default(false),
        }),
      )
      .max(5000)
      .default([]),
  });

  app.get('/v1/sync/snapshot', async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    const uid = req.authUser!.sub;
    const [tracks, stageRows, todos] = await Promise.all([
      store.listTracks(uid),
      store.listStageProgress(uid),
      store.listAllUserTodos(uid),
    ]);
    const ruleLists = await Promise.all(tracks.map((tr) => store.listSystemRules(tr.id)));
    const rules = ruleLists.flat();

    return {
      tracks: tracks.map((tr) => ({
        id: unscopeId(uid, tr.id),
        title: tr.title,
        description: tr.description,
        weightByTime: tr.weightMode === 'TIME',
        stages: tr.stagePreset,
        subjects: tr.subjects.map((s) => ({
          id: unscopeId(uid, s.id),
          name: s.name,
          units: s.units.map((u) => ({
            id: unscopeId(uid, u.id),
            name: u.name,
            topics: u.topics.map((tp) => ({
              id: unscopeId(uid, tp.id),
              title: tp.title,
              estMinutes: tp.estMinutes,
              phase: tp.phase,
              tags: tp.tags,
            })),
          })),
        })),
      })),
      systemRules: rules.map((r) => ({
        id: unscopeId(uid, r.id),
        trackId: unscopeId(uid, r.trackId),
        name: r.name,
        phase: r.phase,
        tags: r.matchTags,
        keywords: r.matchKeywords,
      })),
      completedStages: stageRows
        .filter((st) => st.completedAt !== null)
        .map((st) => `${unscopeId(uid, st.topicId)}::${st.stageKey}`),
      todos: todos.map((td) => ({
        id: unscopeId(uid, td.id),
        title: td.title,
        topicId: td.topicId ? unscopeId(uid, td.topicId) : null,
        stageKey: td.stageKey,
        dueDate: td.dueDate,
        dueTime: td.dueTime,
        reminderOffsetMins: td.reminderOffsetMins,
        ringAlarm: td.ringAlarm,
        priority: td.priority.toLowerCase(),
        completed: td.completedAt !== null,
      })),
      serverTime: new Date().toISOString(),
    };
  });

  app.put('/v1/sync/snapshot', { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, async (req, reply) => {
    if (!(await requireAuth(req, reply))) return;
    const parsed = snapshotSchema.safeParse(req.body);
    if (!parsed.success) {
      return reply.code(400).send({ error: parsed.error.issues[0]?.message ?? 'Invalid sync snapshot.' });
    }
    const uid = req.authUser!.sub;
    const now = new Date().toISOString();

    const scopedTracks = parsed.data.tracks.map((tr) => ({
      id: scopeId(uid, tr.id),
      userId: uid,
      title: tr.title,
      description: tr.description,
      targetDate: null,
      weightMode: (tr.weightByTime ? 'TIME' : 'COUNT') as 'TIME' | 'COUNT',
      stagePreset: tr.stages,
      subjects: tr.subjects.map((s) => ({
        id: scopeId(uid, s.id),
        name: s.name,
        units: s.units.map((u) => ({
          id: scopeId(uid, u.id),
          name: u.name,
          topics: u.topics.map((tp) => ({
            id: scopeId(uid, tp.id),
            title: tp.title,
            estMinutes: tp.estMinutes,
            phase: tp.phase,
            tags: tp.tags,
          })),
        })),
      })),
      updatedAt: now,
    }));

    const scopedRules = parsed.data.systemRules.map((r) => ({
      id: scopeId(uid, r.id),
      trackId: scopeId(uid, r.trackId),
      name: r.name,
      phase: r.phase,
      colorHex: '#D97706',
      matchTags: r.tags,
      matchKeywords: r.keywords,
    }));

    const completedStages = parsed.data.completedStages
      .filter((k) => k.includes('::'))
      .map((k) => {
        const sep = k.lastIndexOf('::');
        return {
          topicId: scopeId(uid, k.slice(0, sep)),
          stageKey: k.slice(sep + 2),
        };
      });

    const scopedTodos = parsed.data.todos.map((td) => {
      const upperPrio = td.priority.toUpperCase();
      const priority: 'LOW' | 'MEDIUM' | 'HIGH' =
        upperPrio === 'LOW' || upperPrio === 'HIGH' ? upperPrio : 'MEDIUM';
      return {
        id: scopeId(uid, td.id),
        userId: uid,
        topicId: td.topicId ? scopeId(uid, td.topicId) : null,
        stageKey: td.stageKey ?? null,
        title: td.title,
        dueDate: td.dueDate ?? null,
        dueTime: td.dueTime ?? null,
        reminderOffsetMins: td.reminderOffsetMins ?? null,
        ringAlarm: td.ringAlarm,
        priority,
        completedAt: td.completed ? now : null,
        updatedAt: now,
        deletedAt: null,
      };
    });

    await store.replaceUserSnapshot(uid, {
      tracks: scopedTracks,
      systemRules: scopedRules,
      completedStages,
      todos: scopedTodos,
    });
    return { synced: true, serverTime: now };
  });

  // Support: Bug Report / Feedback
  app.post('/v1/support/bugs', { config: { rateLimit: { max: 20, timeWindow: '1 minute' } } }, async (req, reply) => {
    const authHeader = req.headers.authorization;
    const payload = authHeader?.startsWith('Bearer ') ? verifyJwt(authHeader.slice(7).trim()) : null;
    const parsed = z
      .object({
        type: z.enum(['BUG', 'FEEDBACK']).default('BUG'),
        summary: z.string().trim().min(3).max(160),
        details: z.string().trim().min(5).max(2000),
        deviceInfo: z.string().max(240).optional().nullable(),
      })
      .safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: parsed.error.issues[0]?.message ?? 'Invalid report.' });
    const report = await store.createBugReport({
      id: randomUUID(),
      userId: payload?.sub ?? null,
      type: parsed.data.type,
      summary: parsed.data.summary,
      details: parsed.data.details,
      deviceInfo: parsed.data.deviceInfo ?? null,
      status: 'OPEN',
      createdAt: new Date().toISOString(),
    });
    return reply.code(201).send({ report });
  });

  // Admin / Ops Portal Endpoints (Co-Working Admins, Strict RBAC #16)
  app.get('/v1/admin/overview', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['ADMIN', 'SUPER_ADMIN']))) return;
    const [usersCount, tracksCount, templatesCount, openBugsCount, recentAudit] = await Promise.all([
      store.countUsers(),
      store.countTracks(),
      store.countTemplates(),
      store.countOpenBugs(),
      store.listRecentAuditLogs(20),
    ]);
    return { usersCount, tracksCount, templatesCount, openBugsCount, recentAudit };
  });

  app.get('/v1/admin/users', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['ADMIN', 'SUPER_ADMIN']))) return;
    const query = req.query as Record<string, unknown>;
    const q = typeof query.q === 'string' ? query.q : '';
    const { limit, offset } = paginationParams(query);
    const { items, total } = await store.listUsers(q, limit, offset);
    return { items, total, limit, offset };
  });

  app.patch('/v1/admin/users/:id/role', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['SUPER_ADMIN']))) return;
    const { id } = req.params as { id: string };
    const parsed = z.object({ role: z.enum(['USER', 'EDITOR', 'ADMIN', 'SUPER_ADMIN']) }).safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: 'Invalid role.' });
    const target = await store.getUserById(id);
    if (!target) return reply.code(404).send({ error: 'User not found.' });
    if (id === req.authUser!.sub && parsed.data.role !== 'SUPER_ADMIN') {
      return reply.code(400).send({ error: 'You cannot demote your own Super Admin account.' });
    }
    const updated = await store.updateUser(id, { role: parsed.data.role });
    await store.addAuditLog({
      id: randomUUID(),
      actorId: req.authUser!.sub,
      action: 'USER_ROLE_UPDATE',
      targetType: 'User',
      targetId: id,
      createdAt: new Date().toISOString(),
    });
    return { user: store.publicUser(updated) };
  });

  app.delete('/v1/admin/users/:id', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['SUPER_ADMIN']))) return;
    const { id } = req.params as { id: string };
    if (id === req.authUser!.sub) {
      return reply.code(400).send({ error: 'You cannot delete your own account.' });
    }
    const result = await store.deleteUser(id);
    if (result === 'not_found') return reply.code(404).send({ error: 'User not found.' });
    if (result === 'has_dependencies') {
      return reply.code(409).send({
        error: 'Cannot delete this account because it owns audit logs or template packs.',
      });
    }
    await store.addAuditLog({
      id: randomUUID(),
      actorId: req.authUser!.sub,
      action: 'USER_DELETE',
      targetType: 'User',
      targetId: id,
      createdAt: new Date().toISOString(),
    });
    return { deleted: true, id };
  });

  app.get('/v1/admin/bugs', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['ADMIN', 'SUPER_ADMIN']))) return;
    const { limit, offset } = paginationParams(req.query as Record<string, unknown>);
    const { items, total } = await store.listBugReports(limit, offset);
    return { items, total, limit, offset };
  });

  app.patch('/v1/admin/bugs/:id', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['ADMIN', 'SUPER_ADMIN']))) return;
    const { id } = req.params as { id: string };
    if (!(await store.getBugReportById(id))) return reply.code(404).send({ error: 'Report not found.' });
    const parsed = z.object({ status: z.enum(['OPEN', 'IN_PROGRESS', 'RESOLVED']) }).safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: 'Invalid status.' });
    const report = await store.updateBugReportStatus(id, parsed.data.status);
    await store.addAuditLog({
      id: randomUUID(),
      actorId: req.authUser!.sub,
      action: 'BUG_STATUS_UPDATE',
      targetType: 'BugReport',
      targetId: report.id,
      createdAt: new Date().toISOString(),
    });
    return { report };
  });

  app.get('/v1/admin/templates', async (req, reply) => {
    if (!(await requireRoles(req, reply, ADMIN_ROLES))) return;
    return { items: await store.listAllTemplates() };
  });

  app.post('/v1/admin/templates', async (req, reply) => {
    if (!(await requireRoles(req, reply, ADMIN_ROLES))) return;
    const parsed = z
      .object({
        slug: z.string().trim().min(3).max(80),
        title: z.string().trim().min(3).max(120),
        category: z.string().trim().min(2).max(40),
        description: z.string().trim().max(400).default(''),
        status: z.enum(['DRAFT', 'PUBLISHED']).default('PUBLISHED'),
        topicCount: z.number().int().min(1).max(5000).default(10),
      })
      .safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: parsed.error.issues[0]?.message ?? 'Invalid template.' });
    const createdAt = new Date().toISOString();
    const pack = await store.createTemplate({
      id: randomUUID(),
      ...parsed.data,
      authorId: req.authUser!.sub,
      createdAt,
    });
    await store.addAuditLog({
      id: randomUUID(),
      actorId: req.authUser!.sub,
      action: 'TEMPLATE_CREATE',
      targetType: 'TemplatePack',
      targetId: pack.id,
      createdAt,
    });
    return reply.code(201).send({ template: pack });
  });

  app.patch('/v1/admin/templates/:id', async (req, reply) => {
    if (!(await requireRoles(req, reply, ADMIN_ROLES))) return;
    const { id } = req.params as { id: string };
    const parsed = z.object({ status: z.enum(['DRAFT', 'PUBLISHED']) }).safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: 'Invalid status.' });
    const updated = await store.updateTemplateStatus(id, parsed.data.status);
    if (!updated) return reply.code(404).send({ error: 'Template not found.' });
    await store.addAuditLog({
      id: randomUUID(),
      actorId: req.authUser!.sub,
      action: 'TEMPLATE_STATUS_UPDATE',
      targetType: 'TemplatePack',
      targetId: id,
      createdAt: new Date().toISOString(),
    });
    return { template: updated };
  });

  app.delete('/v1/admin/templates/:id', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['ADMIN', 'SUPER_ADMIN']))) return;
    const { id } = req.params as { id: string };
    if (!(await store.deleteTemplate(id))) return reply.code(404).send({ error: 'Template not found.' });
    await store.addAuditLog({
      id: randomUUID(),
      actorId: req.authUser!.sub,
      action: 'TEMPLATE_DELETE',
      targetType: 'TemplatePack',
      targetId: id,
      createdAt: new Date().toISOString(),
    });
    return { deleted: true, id };
  });

  app.get('/v1/admin/announcements', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['ADMIN', 'SUPER_ADMIN']))) return;
    return { items: await store.listAllAnnouncements() };
  });

  app.get('/v1/admin/releases', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['ADMIN', 'SUPER_ADMIN']))) return;
    return { items: await store.listReleases(25) };
  });

  app.get('/v1/admin/audit', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['ADMIN', 'SUPER_ADMIN']))) return;
    const limitRaw = Number((req.query as Record<string, unknown>).limit ?? 50);
    const limit = Number.isFinite(limitRaw) ? Math.min(Math.max(Math.trunc(limitRaw), 1), 100) : 50;
    return { items: await store.listRecentAuditLogs(limit) };
  });

  app.post('/v1/admin/announcements', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['SUPER_ADMIN']))) return;
    const parsed = z
      .object({
        title: z.string().trim().min(3).max(120),
        body: z.string().trim().min(5).max(600),
        active: z.boolean().default(true),
      })
      .safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: parsed.error.issues[0]?.message ?? 'Invalid announcement.' });
    const createdAt = new Date().toISOString();
    const ann = await store.createAnnouncement({
      id: randomUUID(),
      ...parsed.data,
      createdBy: req.authUser!.sub,
      createdAt,
    });
    await store.addAuditLog({
      id: randomUUID(),
      actorId: req.authUser!.sub,
      action: 'ANNOUNCEMENT_CREATE',
      targetType: 'BroadcastAnnouncement',
      targetId: ann.id,
      createdAt,
    });
    return reply.code(201).send({ announcement: ann });
  });

  app.delete('/v1/admin/announcements/:id', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['SUPER_ADMIN']))) return;
    const { id } = req.params as { id: string };
    if (!(await store.deactivateAnnouncement(id))) return reply.code(404).send({ error: 'Announcement not found.' });
    return { deactivated: true, id };
  });

  app.post('/v1/admin/releases', async (req, reply) => {
    if (!(await requireRoles(req, reply, ['SUPER_ADMIN']))) return;
    const parsed = z
      .object({
        platform: z.enum(['android', 'ios', 'web', 'windows']),
        latestVer: z.string().trim().min(3).max(20),
        minVer: z.string().trim().min(3).max(20),
        updateMode: z.enum(['OPTIONAL', 'FORCE']),
        releaseNotes: z.string().trim().min(3).max(1000),
        playStoreUrl: z.string().url().optional().nullable(),
        apkDirectUrl: z.string().url().optional().nullable(),
      })
      .safeParse(req.body);
    if (!parsed.success) return reply.code(400).send({ error: 'Invalid release payload.' });
    const createdAt = new Date().toISOString();
    const rel = await store.createRelease({
      id: randomUUID(),
      ...parsed.data,
      playStoreUrl: parsed.data.playStoreUrl ?? null,
      apkDirectUrl: parsed.data.apkDirectUrl ?? null,
      createdAt,
    });
    await store.addAuditLog({
      id: randomUUID(),
      actorId: req.authUser!.sub,
      action: 'RELEASE_PUBLISH',
      targetType: 'AppRelease',
      targetId: rel.id,
      createdAt,
    });
    return reply.code(201).send({ release: rel });
  });

  return { app, store };
}
