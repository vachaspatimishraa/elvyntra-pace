import type { Prisma, PrismaClient } from '@prisma/client';
import type { UserRole } from '../crypto.js';
import type {
  StageDef,
  StoredAnnouncement,
  StoredAppRelease,
  StoredAuditLog,
  StoredBugReport,
  StoredNotificationPref,
  StoredOtp,
  StoredSystemRule,
  StoredTemplatePack,
  StoredTodo,
  StoredTrack,
  StoredUser,
} from './data-store.js';
import type { IPaceStore, PublicUser, StageProgressRow } from './repository.js';

function mapUser(u: {
  id: string;
  email: string;
  passwordHash: string | null;
  googleSub: string | null;
  name: string;
  phone: string | null;
  avatarUrl: string | null;
  role: string;
  emailVerifiedAt: Date | null;
  phoneVerifiedAt: Date | null;
  createdAt: Date;
}): StoredUser {
  return {
    id: u.id,
    email: u.email,
    passwordHash: u.passwordHash,
    googleSub: u.googleSub,
    name: u.name,
    phone: u.phone,
    avatarUrl: u.avatarUrl,
    role: u.role as UserRole,
    emailVerifiedAt: u.emailVerifiedAt?.toISOString() ?? null,
    phoneVerifiedAt: u.phoneVerifiedAt?.toISOString() ?? null,
    createdAt: u.createdAt.toISOString(),
  };
}

function mapTodo(t: {
  id: string;
  userId: string;
  topicId: string | null;
  stageKey: string | null;
  title: string;
  dueDate: string | null;
  dueTime: string | null;
  reminderOffsetMins: number | null;
  ringAlarm: boolean;
  priority: string;
  completedAt: Date | null;
  updatedAt: Date;
  deletedAt: Date | null;
}): StoredTodo {
  return {
    id: t.id,
    userId: t.userId,
    topicId: t.topicId,
    stageKey: t.stageKey,
    title: t.title,
    dueDate: t.dueDate,
    dueTime: t.dueTime,
    reminderOffsetMins: t.reminderOffsetMins,
    ringAlarm: t.ringAlarm,
    priority: t.priority as StoredTodo['priority'],
    completedAt: t.completedAt?.toISOString() ?? null,
    updatedAt: t.updatedAt.toISOString(),
    deletedAt: t.deletedAt?.toISOString() ?? null,
  };
}

function mapTemplate(p: {
  id: string;
  slug: string;
  title: string;
  category: string;
  description: string | null;
  status: string;
  payloadJson: Prisma.JsonValue;
  authorId: string;
  createdAt: Date;
}): StoredTemplatePack {
  const meta = (p.payloadJson && typeof p.payloadJson === 'object' ? p.payloadJson : {}) as Record<string, unknown>;
  return {
    id: p.id,
    slug: p.slug,
    title: p.title,
    category: p.category,
    description: p.description ?? '',
    status: p.status as StoredTemplatePack['status'],
    authorId: p.authorId,
    topicCount: typeof meta.topicCount === 'number' ? meta.topicCount : 0,
    createdAt: p.createdAt.toISOString(),
  };
}

/**
 * Production Neon PostgreSQL repository using Prisma ORM.
 * - 100% parameterized queries (SQLi-safe)
 * - Eager nested `include` to eliminate N+1 queries
 * - DB-backed idempotency & sync operations for multi-replica horizontal scaling
 */
export class PrismaPaceStore implements IPaceStore {
  readonly mode = 'postgres' as const;

  constructor(private readonly prisma: PrismaClient) {}

  async seed(): Promise<void> {
    // Production DB is seeded explicitly via `prisma/seed.ts` — never mutate prod on boot.
  }

  publicUser(u: StoredUser): PublicUser {
    return {
      id: u.id,
      email: u.email,
      name: u.name,
      phone: u.phone,
      avatarUrl: u.avatarUrl,
      role: u.role,
      emailVerified: Boolean(u.emailVerifiedAt),
      phoneVerified: Boolean(u.phoneVerifiedAt),
      createdAt: u.createdAt,
    };
  }

  async getUserById(id: string): Promise<StoredUser | null> {
    const u = await this.prisma.user.findUnique({ where: { id } });
    return u ? mapUser(u) : null;
  }

  async getUserByEmail(email: string): Promise<StoredUser | null> {
    const u = await this.prisma.user.findUnique({ where: { email: email.toLowerCase() } });
    return u ? mapUser(u) : null;
  }

  async createUser(user: StoredUser): Promise<StoredUser> {
    const created = await this.prisma.user.create({
      data: {
        id: user.id,
        email: user.email.toLowerCase(),
        passwordHash: user.passwordHash,
        googleSub: user.googleSub,
        name: user.name,
        phone: user.phone,
        avatarUrl: user.avatarUrl,
        role: user.role,
        emailVerifiedAt: user.emailVerifiedAt ? new Date(user.emailVerifiedAt) : null,
        phoneVerifiedAt: user.phoneVerifiedAt ? new Date(user.phoneVerifiedAt) : null,
      },
    });
    return mapUser(created);
  }

  async updateUser(id: string, patch: Partial<StoredUser>): Promise<StoredUser> {
    const updated = await this.prisma.user.update({
      where: { id },
      data: {
        ...(patch.email !== undefined ? { email: patch.email.toLowerCase() } : {}),
        ...(patch.passwordHash !== undefined ? { passwordHash: patch.passwordHash } : {}),
        ...(patch.googleSub !== undefined ? { googleSub: patch.googleSub } : {}),
        ...(patch.name !== undefined ? { name: patch.name } : {}),
        ...(patch.phone !== undefined ? { phone: patch.phone } : {}),
        ...(patch.avatarUrl !== undefined ? { avatarUrl: patch.avatarUrl } : {}),
        ...(patch.role !== undefined ? { role: patch.role } : {}),
        ...(patch.emailVerifiedAt !== undefined
          ? { emailVerifiedAt: patch.emailVerifiedAt ? new Date(patch.emailVerifiedAt) : null }
          : {}),
        ...(patch.phoneVerifiedAt !== undefined
          ? { phoneVerifiedAt: patch.phoneVerifiedAt ? new Date(patch.phoneVerifiedAt) : null }
          : {}),
      },
    });
    return mapUser(updated);
  }

  countUsers(): Promise<number> {
    return this.prisma.user.count();
  }

  async listUsers(q: string, limit: number, offset: number): Promise<{ items: PublicUser[]; total: number }> {
    const needle = q.trim();
    const where: Prisma.UserWhereInput = needle
      ? {
          OR: [
            { email: { contains: needle, mode: 'insensitive' } },
            { name: { contains: needle, mode: 'insensitive' } },
          ],
        }
      : {};
    const [rows, total] = await this.prisma.$transaction([
      this.prisma.user.findMany({ where, orderBy: { createdAt: 'desc' }, take: limit, skip: offset }),
      this.prisma.user.count({ where }),
    ]);
    return { items: rows.map((u) => this.publicUser(mapUser(u))), total };
  }

  async deleteUser(id: string): Promise<'deleted' | 'not_found' | 'has_dependencies'> {
    const existing = await this.prisma.user.findUnique({ where: { id }, select: { id: true } });
    if (!existing) return 'not_found';
    const [auditCount, templateCount] = await Promise.all([
      this.prisma.auditLog.count({ where: { actorId: id } }),
      this.prisma.templatePack.count({ where: { authorId: id } }),
    ]);
    if (auditCount > 0 || templateCount > 0) return 'has_dependencies';
    await this.prisma.user.delete({ where: { id } });
    return 'deleted';
  }

  async createSession(refreshTokenHash: string, userId: string, deviceLabel = 'Elvyntra Pace'): Promise<void> {
    await this.prisma.session.create({
      data: {
        userId,
        refreshTokenHash,
        deviceLabel,
        expiresAt: new Date(Date.now() + 30 * 24 * 60 * 60 * 1000),
      },
    });
  }

  async revokeSession(refreshTokenHash: string): Promise<void> {
    await this.prisma.session.updateMany({
      where: { refreshTokenHash, revokedAt: null },
      data: { revokedAt: new Date() },
    });
  }

  async createOtp(otp: StoredOtp): Promise<void> {
    await this.prisma.otpChallenge.create({
      data: {
        id: otp.id,
        userId: otp.userId,
        target: otp.target.toLowerCase(),
        purpose: otp.purpose,
        codeHash: otp.codeHash,
        attempts: otp.attempts,
        expiresAt: new Date(otp.expiresAt),
      },
    });
  }

  async findActiveOtp(target: string, purpose: StoredOtp['purpose']): Promise<StoredOtp | null> {
    const o = await this.prisma.otpChallenge.findFirst({
      where: { target: target.toLowerCase(), purpose, consumedAt: null },
      orderBy: { createdAt: 'desc' },
    });
    if (!o) return null;
    return {
      id: o.id,
      userId: o.userId,
      target: o.target,
      purpose: o.purpose as StoredOtp['purpose'],
      codeHash: o.codeHash,
      attempts: o.attempts,
      expiresAt: o.expiresAt.getTime(),
      consumedAt: o.consumedAt?.getTime() ?? null,
    };
  }

  async incrementOtpAttempts(id: string): Promise<void> {
    await this.prisma.otpChallenge.update({
      where: { id },
      data: { attempts: { increment: 1 } },
    });
  }

  async consumeOtp(id: string): Promise<void> {
    await this.prisma.otpChallenge.update({
      where: { id },
      data: { consumedAt: new Date() },
    });
  }

  setDevOtp(): void {
    // No-op in production PostgreSQL mode.
  }

  async getNotificationPref(userId: string): Promise<StoredNotificationPref | null> {
    const p = await this.prisma.notificationPref.findUnique({ where: { userId } });
    if (!p) return null;
    return {
      userId: p.userId,
      masterEnabled: p.masterEnabled,
      ringTone: p.ringTone as StoredNotificationPref['ringTone'],
      repeatUntilDismissed: p.repeatUntilDismissed,
      vibrate: p.vibrate,
      channels: p.channels as StoredNotificationPref['channels'],
      updatedAt: p.updatedAt.toISOString(),
    };
  }

  async upsertNotificationPref(pref: StoredNotificationPref): Promise<StoredNotificationPref> {
    const saved = await this.prisma.notificationPref.upsert({
      where: { userId: pref.userId },
      create: {
        userId: pref.userId,
        masterEnabled: pref.masterEnabled,
        ringTone: pref.ringTone,
        repeatUntilDismissed: pref.repeatUntilDismissed,
        vibrate: pref.vibrate,
        channels: pref.channels as Prisma.InputJsonValue,
      },
      update: {
        masterEnabled: pref.masterEnabled,
        ringTone: pref.ringTone,
        repeatUntilDismissed: pref.repeatUntilDismissed,
        vibrate: pref.vibrate,
        channels: pref.channels as Prisma.InputJsonValue,
      },
    });
    return {
      userId: saved.userId,
      masterEnabled: saved.masterEnabled,
      ringTone: saved.ringTone as StoredNotificationPref['ringTone'],
      repeatUntilDismissed: saved.repeatUntilDismissed,
      vibrate: saved.vibrate,
      channels: saved.channels as StoredNotificationPref['channels'],
      updatedAt: saved.updatedAt.toISOString(),
    };
  }

  private mapTrackTree(t: {
    id: string;
    userId: string;
    title: string;
    description: string | null;
    targetDate: Date | null;
    weightMode: string;
    stagePreset: Prisma.JsonValue;
    updatedAt: Date;
    subjects: Array<{
      id: string;
      name: string;
      units: Array<{
        id: string;
        name: string;
        topics: Array<{ id: string; title: string; estMinutes: number; phase: number; tags: string[] }>;
      }>;
    }>;
  }): StoredTrack {
    return {
      id: t.id,
      userId: t.userId,
      title: t.title,
      description: t.description ?? '',
      targetDate: t.targetDate?.toISOString().slice(0, 10) ?? null,
      weightMode: t.weightMode as StoredTrack['weightMode'],
      stagePreset: (Array.isArray(t.stagePreset) ? t.stagePreset : []) as unknown as StageDef[],
      subjects: t.subjects.map((s) => ({
        id: s.id,
        name: s.name,
        units: s.units.map((u) => ({
          id: u.id,
          name: u.name,
          topics: u.topics.map((tp) => ({
            id: tp.id,
            title: tp.title,
            estMinutes: tp.estMinutes,
            phase: tp.phase,
            tags: tp.tags,
          })),
        })),
      })),
      updatedAt: t.updatedAt.toISOString(),
    };
  }

  async listTracks(userId: string): Promise<StoredTrack[]> {
    const rows = await this.prisma.track.findMany({
      where: { userId, deletedAt: null },
      orderBy: { sortOrder: 'asc' },
      include: {
        subjects: {
          where: { deletedAt: null },
          orderBy: { sortOrder: 'asc' },
          include: {
            units: {
              where: { deletedAt: null },
              orderBy: { sortOrder: 'asc' },
              include: { topics: { where: { deletedAt: null }, orderBy: { sortOrder: 'asc' } } },
            },
          },
        },
      },
    });
    return rows.map((r) => this.mapTrackTree(r));
  }

  async getTrackById(id: string): Promise<StoredTrack | null> {
    const row = await this.prisma.track.findFirst({
      where: { id, deletedAt: null },
      include: {
        subjects: {
          where: { deletedAt: null },
          orderBy: { sortOrder: 'asc' },
          include: {
            units: {
              where: { deletedAt: null },
              orderBy: { sortOrder: 'asc' },
              include: { topics: { where: { deletedAt: null }, orderBy: { sortOrder: 'asc' } } },
            },
          },
        },
      },
    });
    return row ? this.mapTrackTree(row) : null;
  }

  countTracks(): Promise<number> {
    return this.prisma.track.count({ where: { deletedAt: null } });
  }

  async listSystemRules(trackId: string): Promise<StoredSystemRule[]> {
    const rows = await this.prisma.systemRule.findMany({ where: { trackId } });
    return rows.map((r) => ({
      id: r.id,
      trackId: r.trackId,
      name: r.name,
      phase: r.phase,
      colorHex: r.colorHex,
      matchTags: r.matchTags,
      matchKeywords: r.matchKeywords,
    }));
  }

  async listStageProgress(userId: string): Promise<StageProgressRow[]> {
    const rows = await this.prisma.stageProgress.findMany({ where: { userId } });
    return rows.map((p) => ({
      userId: p.userId,
      topicId: p.topicId,
      stageKey: p.stageKey,
      completedAt: p.completedAt?.toISOString() ?? null,
      updatedAt: p.updatedAt.toISOString(),
    }));
  }

  async listTodos(userId: string, q: string, limit: number, offset: number): Promise<{ items: StoredTodo[]; total: number }> {
    const where: Prisma.TodoWhereInput = {
      userId,
      deletedAt: null,
      ...(q ? { title: { contains: q, mode: 'insensitive' } } : {}),
    };
    const [rows, total] = await this.prisma.$transaction([
      this.prisma.todo.findMany({ where, orderBy: { updatedAt: 'desc' }, take: limit, skip: offset }),
      this.prisma.todo.count({ where }),
    ]);
    return { items: rows.map(mapTodo), total };
  }

  async listAllUserTodos(userId: string): Promise<StoredTodo[]> {
    const rows = await this.prisma.todo.findMany({
      where: { userId, deletedAt: null },
      orderBy: { updatedAt: 'desc' },
    });
    return rows.map(mapTodo);
  }

  async getTodoById(id: string): Promise<StoredTodo | null> {
    const row = await this.prisma.todo.findUnique({ where: { id } });
    return row ? mapTodo(row) : null;
  }

  async upsertTodo(todo: StoredTodo): Promise<StoredTodo> {
    const saved = await this.prisma.todo.upsert({
      where: { id: todo.id },
      create: {
        id: todo.id,
        userId: todo.userId,
        topicId: todo.topicId,
        stageKey: todo.stageKey,
        title: todo.title,
        dueDate: todo.dueDate,
        dueTime: todo.dueTime,
        reminderOffsetMins: todo.reminderOffsetMins,
        ringAlarm: todo.ringAlarm,
        priority: todo.priority,
        completedAt: todo.completedAt ? new Date(todo.completedAt) : null,
      },
      update: {
        title: todo.title,
        topicId: todo.topicId,
        stageKey: todo.stageKey,
        dueDate: todo.dueDate,
        dueTime: todo.dueTime,
        reminderOffsetMins: todo.reminderOffsetMins,
        ringAlarm: todo.ringAlarm,
        priority: todo.priority,
        completedAt: todo.completedAt ? new Date(todo.completedAt) : null,
        deletedAt: todo.deletedAt ? new Date(todo.deletedAt) : null,
      },
    });
    return mapTodo(saved);
  }

  async softDeleteTodo(id: string): Promise<void> {
    await this.prisma.todo.update({ where: { id }, data: { deletedAt: new Date() } });
  }

  async getIdempotency(key: string): Promise<{ statusCode: number; response: unknown } | null> {
    const rec = await this.prisma.idempotencyRecord.findUnique({ where: { key } });
    if (!rec || rec.expiresAt.getTime() < Date.now()) return null;
    return { statusCode: rec.statusCode, response: rec.response };
  }

  async saveIdempotency(key: string, userId: string, endpoint: string, statusCode: number, response: unknown): Promise<void> {
    await this.prisma.idempotencyRecord.upsert({
      where: { key },
      create: {
        key,
        userId,
        endpoint,
        statusCode,
        response: response as Prisma.InputJsonValue,
        expiresAt: new Date(Date.now() + 24 * 60 * 60 * 1000),
      },
      update: { statusCode, response: response as Prisma.InputJsonValue },
    });
  }

  async hasSyncOp(clientOpId: string): Promise<boolean> {
    const found = await this.prisma.syncOperation.findUnique({ where: { clientOpId }, select: { id: true } });
    return Boolean(found);
  }

  async recordSyncOp(op: { userId: string; clientOpId: string; entityType: string; entityId: string; op: string; payload: unknown }): Promise<void> {
    await this.prisma.syncOperation.create({
      data: {
        userId: op.userId,
        clientOpId: op.clientOpId,
        entityType: op.entityType,
        entityId: op.entityId,
        op: op.op,
        payload: op.payload as Prisma.InputJsonValue,
      },
    });
  }

  async replaceUserSnapshot(
    userId: string,
    snapshot: {
      tracks: StoredTrack[];
      systemRules: StoredSystemRule[];
      completedStages: Array<{ topicId: string; stageKey: string }>;
      todos: StoredTodo[];
    },
  ): Promise<void> {
    const validTrackIds = new Set<string>();
    const validTopicIds = new Set<string>();

    const trackRows: Prisma.TrackCreateManyInput[] = [];
    const subjectRows: Prisma.SubjectCreateManyInput[] = [];
    const unitRows: Prisma.UnitCreateManyInput[] = [];
    const topicRows: Prisma.TopicCreateManyInput[] = [];

    for (let tIdx = 0; tIdx < snapshot.tracks.length; tIdx++) {
      const tr = snapshot.tracks[tIdx];
      validTrackIds.add(tr.id);
      trackRows.push({
        id: tr.id,
        userId,
        title: tr.title,
        description: tr.description,
        targetDate: tr.targetDate ? new Date(tr.targetDate) : null,
        weightMode: tr.weightMode,
        stagePreset: tr.stagePreset as unknown as Prisma.InputJsonValue,
        sortOrder: tIdx,
      });
      for (let sIdx = 0; sIdx < tr.subjects.length; sIdx++) {
        const s = tr.subjects[sIdx];
        subjectRows.push({ id: s.id, trackId: tr.id, name: s.name, sortOrder: sIdx });
        for (let uIdx = 0; uIdx < s.units.length; uIdx++) {
          const u = s.units[uIdx];
          unitRows.push({ id: u.id, subjectId: s.id, name: u.name, sortOrder: uIdx });
          for (let tpIdx = 0; tpIdx < u.topics.length; tpIdx++) {
            const tp = u.topics[tpIdx];
            validTopicIds.add(tp.id);
            topicRows.push({
              id: tp.id,
              unitId: u.id,
              title: tp.title,
              estMinutes: tp.estMinutes,
              phase: tp.phase,
              tags: tp.tags,
              sortOrder: tpIdx,
            });
          }
        }
      }
    }

    const ruleRows = snapshot.systemRules
      .filter((r) => validTrackIds.has(r.trackId))
      .map((r) => ({
        id: r.id,
        trackId: r.trackId,
        name: r.name,
        phase: r.phase,
        colorHex: r.colorHex || '#D97706',
        matchTags: r.matchTags,
        matchKeywords: r.matchKeywords,
      }));

    const now = new Date();
    const stageRows = snapshot.completedStages
      .filter((st) => validTopicIds.has(st.topicId))
      .map((st) => ({
        userId,
        topicId: st.topicId,
        stageKey: st.stageKey,
        completedAt: now,
      }));

    const todoRows = snapshot.todos.map((td) => ({
      id: td.id,
      userId,
      topicId: td.topicId && validTopicIds.has(td.topicId) ? td.topicId : null,
      stageKey: td.stageKey,
      title: td.title,
      dueDate: td.dueDate,
      dueTime: td.dueTime,
      reminderOffsetMins: td.reminderOffsetMins,
      ringAlarm: td.ringAlarm,
      priority: td.priority,
      completedAt: td.completedAt ? new Date(td.completedAt) : null,
    }));

    // Batched createMany (only ~7 queries instead of 200+ for huge 1,100-topic syllabi!)
    await this.prisma.$transaction(
      async (tx) => {
        await tx.stageProgress.deleteMany({ where: { userId } });
        await tx.todo.deleteMany({ where: { userId } });
        await tx.track.deleteMany({ where: { userId } });

        if (trackRows.length > 0) await tx.track.createMany({ data: trackRows, skipDuplicates: true });
        if (subjectRows.length > 0) await tx.subject.createMany({ data: subjectRows, skipDuplicates: true });
        if (unitRows.length > 0) await tx.unit.createMany({ data: unitRows, skipDuplicates: true });
        for (let i = 0; i < topicRows.length; i += 500) {
          await tx.topic.createMany({ data: topicRows.slice(i, i + 500), skipDuplicates: true });
        }
        if (ruleRows.length > 0) await tx.systemRule.createMany({ data: ruleRows, skipDuplicates: true });
        for (let i = 0; i < stageRows.length; i += 500) {
          await tx.stageProgress.createMany({ data: stageRows.slice(i, i + 500), skipDuplicates: true });
        }
        for (let i = 0; i < todoRows.length; i += 500) {
          await tx.todo.createMany({ data: todoRows.slice(i, i + 500), skipDuplicates: true });
        }
      },
      { timeout: 30000, maxWait: 10000 },
    );
  }

  async listPublishedTemplates(limit: number, offset: number): Promise<{ items: StoredTemplatePack[]; total: number }> {
    const where: Prisma.TemplatePackWhereInput = { status: 'PUBLISHED' };
    const [rows, total] = await this.prisma.$transaction([
      this.prisma.templatePack.findMany({ where, orderBy: { createdAt: 'desc' }, take: limit, skip: offset }),
      this.prisma.templatePack.count({ where }),
    ]);
    return { items: rows.map(mapTemplate), total };
  }

  async listAllTemplates(): Promise<StoredTemplatePack[]> {
    const rows = await this.prisma.templatePack.findMany({ orderBy: { createdAt: 'desc' } });
    return rows.map(mapTemplate);
  }

  async createTemplate(pack: StoredTemplatePack): Promise<StoredTemplatePack> {
    const created = await this.prisma.templatePack.create({
      data: {
        id: pack.id,
        slug: pack.slug,
        title: pack.title,
        category: pack.category,
        description: pack.description,
        status: pack.status,
        payloadJson: { topicCount: pack.topicCount },
        authorId: pack.authorId,
      },
    });
    return mapTemplate(created);
  }

  countTemplates(): Promise<number> {
    return this.prisma.templatePack.count();
  }

  async updateTemplateStatus(id: string, status: StoredTemplatePack['status']): Promise<StoredTemplatePack | null> {
    try {
      const updated = await this.prisma.templatePack.update({ where: { id }, data: { status } });
      return mapTemplate(updated);
    } catch {
      return null;
    }
  }

  async deleteTemplate(id: string): Promise<boolean> {
    const res = await this.prisma.templatePack.deleteMany({ where: { id } });
    return res.count > 0;
  }

  async createBugReport(report: StoredBugReport): Promise<StoredBugReport> {
    const created = await this.prisma.bugReport.create({
      data: {
        id: report.id,
        userId: report.userId,
        type: report.type,
        summary: report.summary,
        details: report.details,
        deviceInfo: report.deviceInfo,
        status: report.status,
      },
    });
    return {
      id: created.id,
      userId: created.userId,
      type: created.type as StoredBugReport['type'],
      summary: created.summary,
      details: created.details,
      deviceInfo: created.deviceInfo,
      status: created.status as StoredBugReport['status'],
      createdAt: created.createdAt.toISOString(),
    };
  }

  async listBugReports(limit: number, offset: number): Promise<{ items: StoredBugReport[]; total: number }> {
    const [rows, total] = await this.prisma.$transaction([
      this.prisma.bugReport.findMany({ orderBy: { createdAt: 'desc' }, take: limit, skip: offset }),
      this.prisma.bugReport.count(),
    ]);
    return {
      total,
      items: rows.map((r) => ({
        id: r.id,
        userId: r.userId,
        type: r.type as StoredBugReport['type'],
        summary: r.summary,
        details: r.details,
        deviceInfo: r.deviceInfo,
        status: r.status as StoredBugReport['status'],
        createdAt: r.createdAt.toISOString(),
      })),
    };
  }

  async getBugReportById(id: string): Promise<StoredBugReport | null> {
    const r = await this.prisma.bugReport.findUnique({ where: { id } });
    if (!r) return null;
    return {
      id: r.id,
      userId: r.userId,
      type: r.type as StoredBugReport['type'],
      summary: r.summary,
      details: r.details,
      deviceInfo: r.deviceInfo,
      status: r.status as StoredBugReport['status'],
      createdAt: r.createdAt.toISOString(),
    };
  }

  async updateBugReportStatus(id: string, status: StoredBugReport['status']): Promise<StoredBugReport> {
    const r = await this.prisma.bugReport.update({ where: { id }, data: { status } });
    return {
      id: r.id,
      userId: r.userId,
      type: r.type as StoredBugReport['type'],
      summary: r.summary,
      details: r.details,
      deviceInfo: r.deviceInfo,
      status: r.status as StoredBugReport['status'],
      createdAt: r.createdAt.toISOString(),
    };
  }

  countOpenBugs(): Promise<number> {
    return this.prisma.bugReport.count({ where: { status: 'OPEN' } });
  }

  async listActiveAnnouncements(): Promise<StoredAnnouncement[]> {
    const rows = await this.prisma.broadcastAnnouncement.findMany({
      where: { active: true },
      orderBy: { createdAt: 'desc' },
    });
    return rows.map((a) => ({
      id: a.id,
      title: a.title,
      body: a.body,
      active: a.active,
      createdBy: a.createdBy,
      createdAt: a.createdAt.toISOString(),
    }));
  }

  async listAllAnnouncements(): Promise<StoredAnnouncement[]> {
    const rows = await this.prisma.broadcastAnnouncement.findMany({
      orderBy: { createdAt: 'desc' },
    });
    return rows.map((a) => ({
      id: a.id,
      title: a.title,
      body: a.body,
      active: a.active,
      createdBy: a.createdBy,
      createdAt: a.createdAt.toISOString(),
    }));
  }

  async createAnnouncement(ann: StoredAnnouncement): Promise<StoredAnnouncement> {
    const created = await this.prisma.broadcastAnnouncement.create({
      data: {
        id: ann.id,
        title: ann.title,
        body: ann.body,
        active: ann.active,
        createdBy: ann.createdBy,
      },
    });
    return {
      id: created.id,
      title: created.title,
      body: created.body,
      active: created.active,
      createdBy: created.createdBy,
      createdAt: created.createdAt.toISOString(),
    };
  }

  async deactivateAnnouncement(id: string): Promise<boolean> {
    const res = await this.prisma.broadcastAnnouncement.updateMany({
      where: { id },
      data: { active: false },
    });
    return res.count > 0;
  }

  async getLatestRelease(platform: string): Promise<StoredAppRelease | null> {
    const r =
      (await this.prisma.appRelease.findFirst({ where: { platform }, orderBy: { createdAt: 'desc' } })) ??
      (await this.prisma.appRelease.findFirst({ orderBy: { createdAt: 'desc' } }));
    if (!r) return null;
    return {
      id: r.id,
      platform: r.platform as StoredAppRelease['platform'],
      latestVer: r.latestVer,
      minVer: r.minVer,
      updateMode: r.updateMode as StoredAppRelease['updateMode'],
      releaseNotes: r.releaseNotes,
      playStoreUrl: r.playStoreUrl,
      apkDirectUrl: r.apkDirectUrl,
      createdAt: r.createdAt.toISOString(),
    };
  }

  async listReleases(limit: number): Promise<StoredAppRelease[]> {
    const rows = await this.prisma.appRelease.findMany({ orderBy: { createdAt: 'desc' }, take: limit });
    return rows.map((r) => ({
      id: r.id,
      platform: r.platform as StoredAppRelease['platform'],
      latestVer: r.latestVer,
      minVer: r.minVer,
      updateMode: r.updateMode as StoredAppRelease['updateMode'],
      releaseNotes: r.releaseNotes,
      playStoreUrl: r.playStoreUrl,
      apkDirectUrl: r.apkDirectUrl,
      createdAt: r.createdAt.toISOString(),
    }));
  }

  async createRelease(rel: StoredAppRelease): Promise<StoredAppRelease> {
    const r = await this.prisma.appRelease.create({
      data: {
        id: rel.id,
        platform: rel.platform,
        latestVer: rel.latestVer,
        minVer: rel.minVer,
        updateMode: rel.updateMode,
        releaseNotes: rel.releaseNotes,
        playStoreUrl: rel.playStoreUrl,
        apkDirectUrl: rel.apkDirectUrl,
      },
    });
    return {
      id: r.id,
      platform: r.platform as StoredAppRelease['platform'],
      latestVer: r.latestVer,
      minVer: r.minVer,
      updateMode: r.updateMode as StoredAppRelease['updateMode'],
      releaseNotes: r.releaseNotes,
      playStoreUrl: r.playStoreUrl,
      apkDirectUrl: r.apkDirectUrl,
      createdAt: r.createdAt.toISOString(),
    };
  }

  async addAuditLog(log: StoredAuditLog): Promise<void> {
    await this.prisma.auditLog.create({
      data: {
        id: log.id,
        actorId: log.actorId,
        action: log.action,
        targetType: log.targetType,
        targetId: log.targetId,
      },
    });
  }

  async listRecentAuditLogs(limit: number): Promise<StoredAuditLog[]> {
    const rows = await this.prisma.auditLog.findMany({ orderBy: { createdAt: 'desc' }, take: limit });
    return rows.map((a) => ({
      id: a.id,
      actorId: a.actorId,
      action: a.action,
      targetType: a.targetType,
      targetId: a.targetId,
      createdAt: a.createdAt.toISOString(),
    }));
  }
}
