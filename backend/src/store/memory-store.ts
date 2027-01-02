import {
  PaceRepository,
  type StoredAnnouncement,
  type StoredAppRelease,
  type StoredAuditLog,
  type StoredBugReport,
  type StoredNotificationPref,
  type StoredOtp,
  type StoredSystemRule,
  type StoredTemplatePack,
  type StoredTodo,
  type StoredTrack,
  type StoredUser,
} from './data-store.js';
import type { IPaceStore, PublicUser, StageProgressRow } from './repository.js';

/** Zero-Docker in-memory adapter implementing `IPaceStore` for local dev & Vitest. */
export class MemoryPaceStore implements IPaceStore {
  readonly mode = 'dev-memory' as const;

  constructor(public readonly raw = new PaceRepository()) {}

  seed(): Promise<void> {
    return this.raw.seed();
  }

  publicUser(u: StoredUser): PublicUser {
    return this.raw.publicUser(u);
  }

  async getUserById(id: string): Promise<StoredUser | null> {
    return this.raw.users.get(id) ?? null;
  }

  async getUserByEmail(email: string): Promise<StoredUser | null> {
    return this.raw.usersByEmail.get(email.toLowerCase()) ?? null;
  }

  async createUser(user: StoredUser): Promise<StoredUser> {
    this.raw.users.set(user.id, user);
    this.raw.usersByEmail.set(user.email.toLowerCase(), user);
    return user;
  }

  async updateUser(id: string, patch: Partial<StoredUser>): Promise<StoredUser> {
    const u = this.raw.users.get(id);
    if (!u) throw new Error('User not found');
    if (patch.email && patch.email.toLowerCase() !== u.email) {
      this.raw.usersByEmail.delete(u.email);
      u.email = patch.email.toLowerCase();
      this.raw.usersByEmail.set(u.email, u);
    }
    Object.assign(u, { ...patch, email: u.email });
    return u;
  }

  async countUsers(): Promise<number> {
    return this.raw.users.size;
  }

  async listUsers(q: string, limit: number, offset: number): Promise<{ items: PublicUser[]; total: number }> {
    const needle = q.trim().toLowerCase();
    const all = [...this.raw.users.values()]
      .filter((u) => !needle || u.email.toLowerCase().includes(needle) || u.name.toLowerCase().includes(needle))
      .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
    return {
      items: all.slice(offset, offset + limit).map((u) => this.publicUser(u)),
      total: all.length,
    };
  }

  async deleteUser(id: string): Promise<'deleted' | 'not_found' | 'has_dependencies'> {
    const u = this.raw.users.get(id);
    if (!u) return 'not_found';
    const hasAudit = this.raw.auditLogs.some((a) => a.actorId === id);
    const hasTemplate = [...this.raw.templates.values()].some((t) => t.authorId === id);
    if (hasAudit || hasTemplate) return 'has_dependencies';
    this.raw.usersByEmail.delete(u.email.toLowerCase());
    this.raw.users.delete(id);
    for (const [k, v] of this.raw.tracks.entries()) if (v.userId === id) this.raw.tracks.delete(k);
    for (const [k, v] of this.raw.todos.entries()) if (v.userId === id) this.raw.todos.delete(k);
    for (const [k, v] of this.raw.stageProgress.entries()) if (v.userId === id) this.raw.stageProgress.delete(k);
    return 'deleted';
  }

  async createSession(refreshTokenHash: string, userId: string): Promise<void> {
    this.raw.sessions.set(refreshTokenHash, { userId, revoked: false });
  }

  async revokeSession(refreshTokenHash: string): Promise<void> {
    const s = this.raw.sessions.get(refreshTokenHash);
    if (s) s.revoked = true;
  }

  async createOtp(otp: StoredOtp): Promise<void> {
    this.raw.otps.set(otp.id, otp);
  }

  async findActiveOtp(target: string, purpose: StoredOtp['purpose']): Promise<StoredOtp | null> {
    const t = target.toLowerCase();
    return [...this.raw.otps.values()].reverse().find((o) => o.target === t && o.purpose === purpose && !o.consumedAt) ?? null;
  }

  async incrementOtpAttempts(id: string): Promise<void> {
    const o = this.raw.otps.get(id);
    if (o) o.attempts += 1;
  }

  async consumeOtp(id: string): Promise<void> {
    const o = this.raw.otps.get(id);
    if (o) o.consumedAt = Date.now();
  }

  setDevOtp(key: string, code: string): void {
    this.raw.lastDevOtp.set(key, code);
  }

  async getNotificationPref(userId: string): Promise<StoredNotificationPref | null> {
    return this.raw.notificationPrefs.get(userId) ?? null;
  }

  async upsertNotificationPref(pref: StoredNotificationPref): Promise<StoredNotificationPref> {
    this.raw.notificationPrefs.set(pref.userId, pref);
    return pref;
  }

  async listTracks(userId: string): Promise<StoredTrack[]> {
    return [...this.raw.tracks.values()].filter((t) => t.userId === userId);
  }

  async getTrackById(id: string): Promise<StoredTrack | null> {
    return this.raw.tracks.get(id) ?? null;
  }

  async countTracks(): Promise<number> {
    return this.raw.tracks.size;
  }

  async listSystemRules(trackId: string): Promise<StoredSystemRule[]> {
    return [...this.raw.systemRules.values()].filter((r) => r.trackId === trackId);
  }

  async listStageProgress(userId: string): Promise<StageProgressRow[]> {
    return [...this.raw.stageProgress.values()].filter((p) => p.userId === userId);
  }

  async listTodos(userId: string, q: string, limit: number, offset: number): Promise<{ items: StoredTodo[]; total: number }> {
    const needle = q.trim().toLowerCase();
    const list = [...this.raw.todos.values()].filter(
      (t) => t.userId === userId && !t.deletedAt && (!needle || t.title.toLowerCase().includes(needle)),
    );
    return { items: list.slice(offset, offset + limit), total: list.length };
  }

  async listAllUserTodos(userId: string): Promise<StoredTodo[]> {
    return [...this.raw.todos.values()].filter((t) => t.userId === userId && !t.deletedAt);
  }

  async getTodoById(id: string): Promise<StoredTodo | null> {
    return this.raw.todos.get(id) ?? null;
  }

  async upsertTodo(todo: StoredTodo): Promise<StoredTodo> {
    this.raw.todos.set(todo.id, todo);
    return todo;
  }

  async softDeleteTodo(id: string): Promise<void> {
    const t = this.raw.todos.get(id);
    if (t) {
      t.deletedAt = new Date().toISOString();
      t.updatedAt = t.deletedAt;
    }
  }

  async getIdempotency(key: string): Promise<{ statusCode: number; response: unknown } | null> {
    return this.raw.idempotency.get(key) ?? null;
  }

  async saveIdempotency(key: string, _userId: string, _endpoint: string, statusCode: number, response: unknown): Promise<void> {
    this.raw.idempotency.set(key, { statusCode, response });
  }

  async hasSyncOp(clientOpId: string): Promise<boolean> {
    return this.raw.syncOps.has(clientOpId);
  }

  async recordSyncOp(op: { userId: string; clientOpId: string; entityType: string; entityId: string; op: string; payload: unknown }): Promise<void> {
    this.raw.syncOps.set(op.clientOpId, {
      userId: op.userId,
      entityType: op.entityType,
      entityId: op.entityId,
      op: op.op,
      payload: op.payload,
      appliedAt: new Date().toISOString(),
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
    const oldTrackIds = new Set<string>();
    for (const [id, tr] of this.raw.tracks.entries()) {
      if (tr.userId === userId) {
        oldTrackIds.add(id);
        this.raw.tracks.delete(id);
      }
    }
    for (const [id, r] of this.raw.systemRules.entries()) {
      if (oldTrackIds.has(r.trackId)) this.raw.systemRules.delete(id);
    }
    for (const [k, p] of this.raw.stageProgress.entries()) {
      if (p.userId === userId) this.raw.stageProgress.delete(k);
    }
    for (const [id, t] of this.raw.todos.entries()) {
      if (t.userId === userId) this.raw.todos.delete(id);
    }

    const validTopicIds = new Set<string>();
    const validTrackIds = new Set<string>();
    for (const tr of snapshot.tracks) {
      validTrackIds.add(tr.id);
      this.raw.tracks.set(tr.id, { ...tr, userId });
      for (const s of tr.subjects) {
        for (const u of s.units) {
          for (const tp of u.topics) validTopicIds.add(tp.id);
        }
      }
    }
    for (const r of snapshot.systemRules) {
      if (validTrackIds.has(r.trackId)) this.raw.systemRules.set(r.id, r);
    }
    const now = new Date().toISOString();
    for (const st of snapshot.completedStages) {
      if (validTopicIds.has(st.topicId)) {
        this.raw.stageProgress.set(`${st.topicId}::${st.stageKey}`, {
          userId,
          topicId: st.topicId,
          stageKey: st.stageKey,
          completedAt: now,
          updatedAt: now,
        });
      }
    }
    for (const td of snapshot.todos) {
      this.raw.todos.set(td.id, {
        ...td,
        userId,
        topicId: td.topicId && validTopicIds.has(td.topicId) ? td.topicId : null,
      });
    }
  }

  async listPublishedTemplates(limit: number, offset: number): Promise<{ items: StoredTemplatePack[]; total: number }> {
    const items = [...this.raw.templates.values()].filter((t) => t.status === 'PUBLISHED');
    return { items: items.slice(offset, offset + limit), total: items.length };
  }

  async listAllTemplates(): Promise<StoredTemplatePack[]> {
    return [...this.raw.templates.values()].reverse();
  }

  async createTemplate(pack: StoredTemplatePack): Promise<StoredTemplatePack> {
    this.raw.templates.set(pack.id, pack);
    return pack;
  }

  async updateTemplateStatus(id: string, status: StoredTemplatePack['status']): Promise<StoredTemplatePack | null> {
    const p = this.raw.templates.get(id);
    if (!p) return null;
    p.status = status;
    return p;
  }

  async deleteTemplate(id: string): Promise<boolean> {
    return this.raw.templates.delete(id);
  }

  async countTemplates(): Promise<number> {
    return this.raw.templates.size;
  }

  async createBugReport(report: StoredBugReport): Promise<StoredBugReport> {
    this.raw.bugReports.set(report.id, report);
    return report;
  }

  async listBugReports(limit: number, offset: number): Promise<{ items: StoredBugReport[]; total: number }> {
    const items = [...this.raw.bugReports.values()].reverse();
    return { items: items.slice(offset, offset + limit), total: items.length };
  }

  async getBugReportById(id: string): Promise<StoredBugReport | null> {
    return this.raw.bugReports.get(id) ?? null;
  }

  async updateBugReportStatus(id: string, status: StoredBugReport['status']): Promise<StoredBugReport> {
    const r = this.raw.bugReports.get(id);
    if (!r) throw new Error('Report not found');
    r.status = status;
    return r;
  }

  async countOpenBugs(): Promise<number> {
    return [...this.raw.bugReports.values()].filter((b) => b.status === 'OPEN').length;
  }

  async listActiveAnnouncements(): Promise<StoredAnnouncement[]> {
    return [...this.raw.announcements.values()].filter((a) => a.active);
  }

  async listAllAnnouncements(): Promise<StoredAnnouncement[]> {
    return [...this.raw.announcements.values()].reverse();
  }

  async createAnnouncement(ann: StoredAnnouncement): Promise<StoredAnnouncement> {
    this.raw.announcements.set(ann.id, ann);
    return ann;
  }

  async deactivateAnnouncement(id: string): Promise<boolean> {
    const a = this.raw.announcements.get(id);
    if (!a) return false;
    a.active = false;
    return true;
  }

  async getLatestRelease(platform: string): Promise<StoredAppRelease | null> {
    return (
      [...this.raw.releases].reverse().find((r) => r.platform === platform) ??
      this.raw.releases[this.raw.releases.length - 1] ??
      null
    );
  }

  async listReleases(limit: number): Promise<StoredAppRelease[]> {
    return this.raw.releases.slice(-limit).reverse();
  }

  async createRelease(rel: StoredAppRelease): Promise<StoredAppRelease> {
    this.raw.releases.push(rel);
    return rel;
  }

  async addAuditLog(log: StoredAuditLog): Promise<void> {
    this.raw.auditLogs.push(log);
  }

  async listRecentAuditLogs(limit: number): Promise<StoredAuditLog[]> {
    return this.raw.auditLogs.slice(-limit).reverse();
  }
}
