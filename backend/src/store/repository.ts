import type { UserRole } from '../crypto.js';
import type {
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

export interface PublicUser {
  id: string;
  email: string;
  name: string;
  phone: string | null;
  avatarUrl: string | null;
  role: UserRole;
  emailVerified: boolean;
  phoneVerified: boolean;
  createdAt: string;
}

export interface StageProgressRow {
  userId: string;
  topicId: string;
  stageKey: string;
  completedAt: string | null;
  updatedAt: string;
}

/**
 * Unified async repository interface implemented by:
 * - `PrismaPaceStore` (Neon PostgreSQL — mandatory in production)
 * - `MemoryPaceStore` (zero-Docker local dev & unit tests)
 */
export interface IPaceStore {
  readonly mode: 'postgres' | 'dev-memory';
  seed(): Promise<void>;
  publicUser(u: StoredUser): PublicUser;

  // Users & Sessions
  getUserById(id: string): Promise<StoredUser | null>;
  getUserByEmail(email: string): Promise<StoredUser | null>;
  createUser(user: StoredUser): Promise<StoredUser>;
  updateUser(id: string, patch: Partial<StoredUser>): Promise<StoredUser>;
  listUsers(q: string, limit: number, offset: number): Promise<{ items: PublicUser[]; total: number }>;
  deleteUser(id: string): Promise<'deleted' | 'not_found' | 'has_dependencies'>;
  countUsers(): Promise<number>;

  createSession(refreshTokenHash: string, userId: string, deviceLabel?: string): Promise<void>;
  revokeSession(refreshTokenHash: string): Promise<void>;

  // OTP Challenges
  createOtp(otp: StoredOtp): Promise<void>;
  findActiveOtp(target: string, purpose: StoredOtp['purpose']): Promise<StoredOtp | null>;
  incrementOtpAttempts(id: string): Promise<void>;
  consumeOtp(id: string): Promise<void>;
  setDevOtp(key: string, code: string): void;

  // Notification Preferences
  getNotificationPref(userId: string): Promise<StoredNotificationPref | null>;
  upsertNotificationPref(pref: StoredNotificationPref): Promise<StoredNotificationPref>;

  // Tracks, Syllabus, Systems & Stage Progress
  listTracks(userId: string): Promise<StoredTrack[]>;
  getTrackById(id: string): Promise<StoredTrack | null>;
  countTracks(): Promise<number>;
  listSystemRules(trackId: string): Promise<StoredSystemRule[]>;
  listStageProgress(userId: string): Promise<StageProgressRow[]>;

  // To-Do
  listTodos(userId: string, q: string, limit: number, offset: number): Promise<{ items: StoredTodo[]; total: number }>;
  listAllUserTodos(userId: string): Promise<StoredTodo[]>;
  getTodoById(id: string): Promise<StoredTodo | null>;
  upsertTodo(todo: StoredTodo): Promise<StoredTodo>;
  softDeleteTodo(id: string): Promise<void>;

  // Offline Sync & Idempotency
  getIdempotency(key: string): Promise<{ statusCode: number; response: unknown } | null>;
  saveIdempotency(key: string, userId: string, endpoint: string, statusCode: number, response: unknown): Promise<void>;
  hasSyncOp(clientOpId: string): Promise<boolean>;
  recordSyncOp(op: { userId: string; clientOpId: string; entityType: string; entityId: string; op: string; payload: unknown }): Promise<void>;
  replaceUserSnapshot(
    userId: string,
    snapshot: {
      tracks: StoredTrack[];
      systemRules: StoredSystemRule[];
      completedStages: Array<{ topicId: string; stageKey: string }>;
      todos: StoredTodo[];
    },
  ): Promise<void>;

  // Templates, Bugs, Announcements, Releases, Audit Logs
  listPublishedTemplates(limit: number, offset: number): Promise<{ items: StoredTemplatePack[]; total: number }>;
  listAllTemplates(): Promise<StoredTemplatePack[]>;
  createTemplate(pack: StoredTemplatePack): Promise<StoredTemplatePack>;
  updateTemplateStatus(id: string, status: StoredTemplatePack['status']): Promise<StoredTemplatePack | null>;
  deleteTemplate(id: string): Promise<boolean>;
  countTemplates(): Promise<number>;

  createBugReport(report: StoredBugReport): Promise<StoredBugReport>;
  listBugReports(limit: number, offset: number): Promise<{ items: StoredBugReport[]; total: number }>;
  getBugReportById(id: string): Promise<StoredBugReport | null>;
  updateBugReportStatus(id: string, status: StoredBugReport['status']): Promise<StoredBugReport>;
  countOpenBugs(): Promise<number>;

  listActiveAnnouncements(): Promise<StoredAnnouncement[]>;
  listAllAnnouncements(): Promise<StoredAnnouncement[]>;
  createAnnouncement(ann: StoredAnnouncement): Promise<StoredAnnouncement>;
  deactivateAnnouncement(id: string): Promise<boolean>;

  getLatestRelease(platform: string): Promise<StoredAppRelease | null>;
  listReleases(limit: number): Promise<StoredAppRelease[]>;
  createRelease(rel: StoredAppRelease): Promise<StoredAppRelease>;

  addAuditLog(log: StoredAuditLog): Promise<void>;
  listRecentAuditLogs(limit: number): Promise<StoredAuditLog[]>;
}
