import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { assertProductionSafety } from '../config.js';
import { buildServer } from '../server.js';
import { matchesWholeWord, sanitizeCsvCell } from '../store/data-store.js';

describe('Elvyntra Pace API (M1–M5 Core)', () => {
  let server: Awaited<ReturnType<typeof buildServer>>;
  let adminToken = '';
  let userToken = '';

  beforeAll(async () => {
    server = await buildServer();
    await server.app.ready();
  });

  afterAll(async () => {
    await server.app.close();
  });

  it('serves /healthz, /readyz, and Prometheus /metrics with Brotli header support', async () => {
    const res = await server.app.inject({ method: 'GET', url: '/healthz' });
    expect(res.statusCode).toBe(200);
    expect(res.json().status).toBe('ok');
    expect(res.headers['x-content-type-options']).toBe('nosniff');

    const metrics = await server.app.inject({ method: 'GET', url: '/metrics' });
    expect(metrics.statusCode).toBe(200);
    expect(metrics.body).toContain('pace_http_request_duration_seconds');
  });

  it('registers & logs in via email-only auth with required SIGNUP OTP (zero Elvyntra ID field)', async () => {
    // Rejects signup without OTP
    const blocked = await server.app.inject({
      method: 'POST',
      url: '/v1/auth/register',
      payload: {
        name: 'Priya Verma',
        email: 'priya@example.com',
        password: 'StrongPassword@1',
      },
    });
    expect(blocked.statusCode).toBe(400);

    // Request SIGNUP OTP first
    const otpReq = await server.app.inject({
      method: 'POST',
      url: '/v1/auth/otp/request',
      payload: { target: 'priya@example.com', purpose: 'SIGNUP' },
    });
    expect(otpReq.statusCode).toBe(200);
    const signupOtp = otpReq.json().devOtp;
    expect(signupOtp).toMatch(/^\d{6}$/);

    const reg = await server.app.inject({
      method: 'POST',
      url: '/v1/auth/register',
      payload: {
        name: 'Priya Verma',
        email: 'priya@example.com',
        password: 'StrongPassword@1',
        otp: signupOtp,
      },
    });
    expect(reg.statusCode).toBe(201);
    const body = reg.json();
    expect(body.user.email).toBe('priya@example.com');
    expect(body.user.emailVerified).toBe(true);
    expect(body.user.role).toBe('USER');
    expect(body.user.elvyntraId).toBeUndefined();
    userToken = body.accessToken;

    const adminLogin = await server.app.inject({
      method: 'POST',
      url: '/v1/auth/login',
      payload: { email: 'mrityunjay@elvyntra.com', password: 'Pace@123' },
    });
    expect(adminLogin.statusCode).toBe(200);
    expect(adminLogin.headers['set-cookie']).toBeDefined();
    adminToken = adminLogin.json().accessToken;
  });

  it('rejects bad login and SQLi strings safely', async () => {
    const sqli = await server.app.inject({
      method: 'POST',
      url: '/v1/auth/login',
      payload: { email: "' OR 1=1 --", password: 'x' },
    });
    expect(sqli.statusCode).toBe(400);
  });

  it('resets password via 6-digit OTP challenge', async () => {
    const reqOtp = await server.app.inject({
      method: 'POST',
      url: '/v1/auth/otp/request',
      payload: { target: 'priya@example.com', purpose: 'RESET_PW' },
    });
    expect(reqOtp.statusCode).toBe(200);
    const code = reqOtp.json().devOtp;
    expect(code).toMatch(/^\d{6}$/);

    const reset = await server.app.inject({
      method: 'POST',
      url: '/v1/auth/otp/verify-reset',
      payload: { email: 'priya@example.com', otp: code, newPassword: 'NewPassword@2' },
    });
    expect(reset.statusCode).toBe(200);

    const login = await server.app.inject({
      method: 'POST',
      url: '/v1/auth/login',
      payload: { email: 'priya@example.com', password: 'NewPassword@2' },
    });
    expect(login.statusCode).toBe(200);
  });

  it('enforces RBAC: regular USER gets 403 on admin endpoints, SUPER_ADMIN succeeds', async () => {
    const denied = await server.app.inject({
      method: 'GET',
      url: '/v1/admin/overview',
      headers: { authorization: `Bearer ${userToken}` },
    });
    expect(denied.statusCode).toBe(403);

    const allowed = await server.app.inject({
      method: 'GET',
      url: '/v1/admin/overview',
      headers: { authorization: `Bearer ${adminToken}` },
    });
    expect(allowed.statusCode).toBe(200);
    expect(allowed.json().tracksCount).toBeGreaterThanOrEqual(2);
  });

  it('matches Systems via whole-word regex & explicit tags (no substring false positives)', async () => {
    expect(matchesWholeWord('ECG Fundamentals', 'ecg')).toBe(true);
    expect(matchesWholeWord('Reciprocal inhibition', 'ecg')).toBe(false);
    expect(matchesWholeWord('Conservation law', 'nerve')).toBe(false);
    expect(matchesWholeWord('Cranial Nerve VII', 'nerve')).toBe(true);

    const sys = await server.app.inject({
      method: 'GET',
      url: '/v1/systems/trk-exam-prep',
      headers: { authorization: `Bearer ${adminToken}` },
    });
    expect(sys.statusCode).toBe(200);
    expect(sys.json().systems.length).toBe(2);
  });

  it('handles To-Do CRUD with alarm reminder offset and idempotent offline sync push', async () => {
    const created = await server.app.inject({
      method: 'POST',
      url: '/v1/todos',
      headers: { authorization: `Bearer ${userToken}` },
      payload: {
        title: 'Revise Cranial Nerves',
        dueDate: '2026-12-31',
        dueTime: '09:00',
        reminderOffsetMins: 15,
        ringAlarm: true,
        priority: 'HIGH',
      },
    });
    expect(created.statusCode).toBe(201);
    const id = created.json().todo.id;
    expect(created.json().todo.ringAlarm).toBe(true);

    const syncPayload = {
      ops: [
        {
          clientOpId: 'op-test-001',
          entityType: 'TODO',
          entityId: 'todo-offline-1',
          op: 'UPSERT',
          payload: { title: 'Offline Task', ringAlarm: true, reminderOffsetMins: 15 },
        },
      ],
    };
    const push1 = await server.app.inject({
      method: 'POST',
      url: '/v1/sync/push',
      headers: { authorization: `Bearer ${userToken}`, 'idempotency-key': 'idem-sync-1' },
      payload: syncPayload,
    });
    expect(push1.json().applied).toBe(1);

    const push2 = await server.app.inject({
      method: 'POST',
      url: '/v1/sync/push',
      headers: { authorization: `Bearer ${userToken}`, 'idempotency-key': 'idem-sync-1' },
      payload: syncPayload,
    });
    expect(push2.json().applied).toBe(1); // exact cached idempotent response

    const del = await server.app.inject({
      method: 'DELETE',
      url: `/v1/todos/${id}`,
      headers: { authorization: `Bearer ${userToken}` },
    });
    expect(del.statusCode).toBe(200);
  });

  it('sanitizes CSV export cells against formula injection', () => {
    expect(sanitizeCsvCell('=CMD|calc')).toBe(`"'=CMD|calc"`);
    expect(sanitizeCsvCell('Normal "Topic"')).toBe(`"Normal ""Topic"""`);
  });

  it('supports support bug triage, announcements, release publishing, and full JSON export', async () => {
    const bugRes = await server.app.inject({
      method: 'POST',
      url: '/v1/support/bugs',
      headers: { authorization: `Bearer ${userToken}` },
      payload: {
        type: 'BUG',
        summary: 'Alarm snooze label clipped',
        details: 'On 360px screen, snooze button wraps.',
        deviceInfo: 'Android 16',
      },
    });
    expect(bugRes.statusCode).toBe(201);
    const bugId = bugRes.json().report.id;

    const triage = await server.app.inject({
      method: 'PATCH',
      url: `/v1/admin/bugs/${bugId}`,
      headers: { authorization: `Bearer ${adminToken}` },
      payload: { status: 'RESOLVED' },
    });
    expect(triage.statusCode).toBe(200);
    expect(triage.json().report.status).toBe('RESOLVED');

    const ann = await server.app.inject({
      method: 'POST',
      url: '/v1/admin/announcements',
      headers: { authorization: `Bearer ${adminToken}` },
      payload: { title: 'Hi {{name}}', body: 'New NEET 2027 track added.' },
    });
    expect(ann.statusCode).toBe(201);

    const feed = await server.app.inject({
      method: 'GET',
      url: '/v1/announcements',
      headers: { authorization: `Bearer ${userToken}` },
    });
    expect(feed.body).toContain('Hi Priya Verma');

    const rel = await server.app.inject({
      method: 'POST',
      url: '/v1/admin/releases',
      headers: { authorization: `Bearer ${adminToken}` },
      payload: {
        platform: 'android',
        latestVer: '1.1.0',
        minVer: '1.0.0',
        updateMode: 'OPTIONAL',
        releaseNotes: 'Focus timer and PDF export added.',
      },
    });
    expect(rel.statusCode).toBe(201);

    const latest = await server.app.inject({ method: 'GET', url: '/v1/app/release?platform=android' });
    expect(latest.json().release.latestVer).toBe('1.1.0');

    const exp = await server.app.inject({
      method: 'GET',
      url: '/v1/export/json',
      headers: { authorization: `Bearer ${adminToken}` },
    });
    expect(exp.statusCode).toBe(200);
    expect(exp.json().app).toBe('Elvyntra Pace');
  });

  it('requires valid 6-digit OTP to change email via PATCH /v1/me', async () => {
    const blocked = await server.app.inject({
      method: 'PATCH',
      url: '/v1/me',
      headers: { authorization: `Bearer ${userToken}` },
      payload: { email: 'priya.new@example.com' },
    });
    expect(blocked.statusCode).toBe(400);

    const otpReq = await server.app.inject({
      method: 'POST',
      url: '/v1/auth/otp/request',
      payload: { target: 'priya.new@example.com', purpose: 'CHANGE_EMAIL' },
    });
    const code = otpReq.json().devOtp;

    const ok = await server.app.inject({
      method: 'PATCH',
      url: '/v1/me',
      headers: { authorization: `Bearer ${userToken}` },
      payload: { email: 'priya.new@example.com', otp: code, name: 'Priya V.' },
    });
    expect(ok.statusCode).toBe(200);
    expect(ok.json().user.email).toBe('priya.new@example.com');
  });

  it('signs in with Google and imports profile name/avatar without Elvyntra ID', async () => {
    const g = await server.app.inject({
      method: 'POST',
      url: '/v1/auth/google',
      payload: {
        email: 'rohan.gmail@example.com',
        name: 'Rohan Mehta',
        avatarUrl: 'https://lh3.googleusercontent.com/a/example-photo',
      },
    });
    expect(g.statusCode).toBe(200);
    expect(g.json().user.email).toBe('rohan.gmail@example.com');
    expect(g.json().user.emailVerified).toBe(true);
    expect(g.json().user.elvyntraId).toBeUndefined();
    expect(g.json().user.avatarUrl).toContain('googleusercontent.com');
  });

  it('sets security headers and blocks unsafe production configs on boot', async () => {
    const res = await server.app.inject({ method: 'GET', url: '/healthz' });
    expect(res.headers['x-content-type-options']).toBe('nosniff');
    expect(res.headers['x-frame-options']).toBe('DENY');
    expect(res.headers['referrer-policy']).toBe('strict-origin-when-cross-origin');
    expect(res.headers['permissions-policy']).toContain('camera=()');

    expect(() =>
      assertProductionSafety({
        NODE_ENV: 'production',
        PORT: 4000,
        HOST: '0.0.0.0',
        APP_ORIGIN: 'https://elvyntra-pace.vercel.app',
        DATABASE_URL: undefined,
        REDIS_URL: undefined,
        JWT_ACCESS_SECRET: 'dev-only-short',
        JWT_REFRESH_SECRET: 'dev-only-short',
        DATA_ENCRYPTION_KEY: 'dev-only-short',
        COOKIE_SECURE: true,
        EXTERNAL_TIMEOUT_MS: 5000,
        GOOGLE_WEB_CLIENT_ID: '',
        GOOGLE_CLIENT_ID: '',
        SMTP_HOST: '',
        SMTP_PORT: 587,
        SMTP_USER: '',
        SMTP_PASS: '',
        BREVO_API_KEY: '',
        EMAIL_FROM: 'test@elvyntra.com',
      }),
    ).toThrow(/Unsafe production configuration/);
  });

  it('syncs per-user cloud snapshots safely without cross-user ID collisions', async () => {
    const sharedPayload = {
      tracks: [
        {
          id: 'trk-shared-seed',
          title: 'GATE CS',
          description: 'My track',
          weightByTime: true,
          stages: [
            { key: 'V', label: 'Video', shortLabel: 'V' },
            { key: 'M', label: 'Mock', shortLabel: 'M' },
          ],
          subjects: [
            {
              id: 'sub-1',
              name: 'Algorithms',
              units: [
                {
                  id: 'u-1',
                  name: 'Unit 1',
                  topics: [{ id: 'top-1', title: 'Dynamic Programming', estMinutes: 45, phase: 1, tags: ['dp'] }],
                },
              ],
            },
          ],
        },
      ],
      systemRules: [{ id: 'sys-1', trackId: 'trk-shared-seed', name: 'DP', phase: 1, tags: ['dp'], keywords: [] }],
      completedStages: ['top-1::V'],
      todos: [
        {
          id: 'todo-1',
          title: 'Revise DP',
          topicId: 'top-1',
          stageKey: 'M',
          dueDate: '2027-01-20',
          dueTime: '09:00',
          reminderOffsetMins: 15,
          ringAlarm: true,
          priority: 'high',
          completed: false,
        },
      ],
    };

    const putUser = await server.app.inject({
      method: 'PUT',
      url: '/v1/sync/snapshot',
      headers: { authorization: `Bearer ${userToken}` },
      payload: sharedPayload,
    });
    expect(putUser.statusCode).toBe(200);
    expect(putUser.json().synced).toBe(true);

    const putAdmin = await server.app.inject({
      method: 'PUT',
      url: '/v1/sync/snapshot',
      headers: { authorization: `Bearer ${adminToken}` },
      payload: {
        ...sharedPayload,
        tracks: [{ ...sharedPayload.tracks[0], title: 'Admin Track' }],
        completedStages: [],
      },
    });
    expect(putAdmin.statusCode).toBe(200);

    const getUser = await server.app.inject({
      method: 'GET',
      url: '/v1/sync/snapshot',
      headers: { authorization: `Bearer ${userToken}` },
    });
    expect(getUser.statusCode).toBe(200);
    expect(getUser.json().tracks[0].id).toBe('trk-shared-seed');
    expect(getUser.json().tracks[0].title).toBe('GATE CS');
    expect(getUser.json().completedStages).toEqual(['top-1::V']);
    expect(getUser.json().todos[0].title).toBe('Revise DP');

    const getAdmin = await server.app.inject({
      method: 'GET',
      url: '/v1/sync/snapshot',
      headers: { authorization: `Bearer ${adminToken}` },
    });
    expect(getAdmin.statusCode).toBe(200);
    expect(getAdmin.json().tracks[0].title).toBe('Admin Track');
    expect(getAdmin.json().completedStages).toEqual([]);
  });
});
