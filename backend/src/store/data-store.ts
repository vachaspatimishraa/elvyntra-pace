import { randomUUID } from 'node:crypto';
import { hashSecret, type UserRole } from '../crypto.js';

export interface StoredUser {
  id: string;
  email: string;
  passwordHash: string | null;
  googleSub: string | null;
  name: string;
  phone: string | null;
  avatarUrl: string | null;
  role: UserRole;
  emailVerifiedAt: string | null;
  phoneVerifiedAt: string | null;
  createdAt: string;
}

export interface StoredOtp {
  id: string;
  userId: string | null;
  target: string;
  purpose: 'SIGNUP' | 'RESET_PW' | 'CHANGE_EMAIL' | 'CHANGE_PHONE';
  codeHash: string;
  attempts: number;
  expiresAt: number;
  consumedAt: number | null;
}

export interface StageDef {
  key: string;
  label: string;
  shortLabel: string;
}

export interface StoredTrack {
  id: string;
  userId: string;
  title: string;
  description: string;
  targetDate: string | null;
  weightMode: 'COUNT' | 'TIME';
  stagePreset: StageDef[];
  subjects: Array<{
    id: string;
    name: string;
    units: Array<{
      id: string;
      name: string;
      topics: Array<{
        id: string;
        title: string;
        estMinutes: number;
        phase: number;
        tags: string[];
      }>;
    }>;
  }>;
  updatedAt: string;
}

export interface StoredSystemRule {
  id: string;
  trackId: string;
  name: string;
  phase: number;
  colorHex: string;
  matchTags: string[];
  matchKeywords: string[];
}

export interface StoredTodo {
  id: string;
  userId: string;
  topicId: string | null;
  stageKey: string | null;
  title: string;
  dueDate: string | null;
  dueTime: string | null;
  reminderOffsetMins: number | null;
  ringAlarm: boolean;
  priority: 'LOW' | 'MEDIUM' | 'HIGH';
  completedAt: string | null;
  updatedAt: string;
  deletedAt: string | null;
}

export interface StoredNotificationPref {
  userId: string;
  masterEnabled: boolean;
  ringTone: 'classic' | 'chime' | 'pulse' | 'silent';
  repeatUntilDismissed: boolean;
  vibrate: boolean;
  channels: Record<string, { enabled: boolean; time?: string }>;
  updatedAt: string;
}

export interface StoredTemplatePack {
  id: string;
  slug: string;
  title: string;
  category: string;
  description: string;
  status: 'DRAFT' | 'PUBLISHED';
  authorId: string;
  topicCount: number;
  createdAt: string;
}

export interface StoredBugReport {
  id: string;
  userId: string | null;
  type: 'BUG' | 'FEEDBACK';
  summary: string;
  details: string;
  deviceInfo: string | null;
  status: 'OPEN' | 'IN_PROGRESS' | 'RESOLVED';
  createdAt: string;
}

export interface StoredAnnouncement {
  id: string;
  title: string;
  body: string;
  active: boolean;
  createdBy: string;
  createdAt: string;
}

export interface StoredAppRelease {
  id: string;
  platform: 'android' | 'ios' | 'web' | 'windows';
  latestVer: string;
  minVer: string;
  updateMode: 'OPTIONAL' | 'FORCE';
  releaseNotes: string;
  playStoreUrl: string | null;
  apkDirectUrl: string | null;
  createdAt: string;
}

export interface StoredAuditLog {
  id: string;
  actorId: string;
  action: string;
  targetType: string;
  targetId: string;
  createdAt: string;
}

export class PaceRepository {
  users = new Map<string, StoredUser>();
  usersByEmail = new Map<string, StoredUser>();
  sessions = new Map<string, { userId: string; revoked: boolean }>();
  otps = new Map<string, StoredOtp>();
  tracks = new Map<string, StoredTrack>();
  systemRules = new Map<string, StoredSystemRule>();
  stageProgress = new Map<string, { userId: string; topicId: string; stageKey: string; completedAt: string | null; updatedAt: string }>();
  todos = new Map<string, StoredTodo>();
  notificationPrefs = new Map<string, StoredNotificationPref>();
  syncOps = new Map<string, { userId: string; entityType: string; entityId: string; op: string; payload: unknown; appliedAt: string }>();
  idempotency = new Map<string, { statusCode: number; response: unknown }>();
  templates = new Map<string, StoredTemplatePack>();
  bugReports = new Map<string, StoredBugReport>();
  announcements = new Map<string, StoredAnnouncement>();
  releases: StoredAppRelease[] = [];
  auditLogs: StoredAuditLog[] = [];

  // Dev-only cache for testing OTP flows deterministically
  lastDevOtp = new Map<string, string>();

  async seed(): Promise<void> {
    if (this.users.size > 0) return;
    const now = new Date().toISOString();

    const demoUser: StoredUser = {
      id: 'u-demo-mrityunjay',
      email: 'mrityunjay@elvyntra.com',
      passwordHash: await hashSecret('Pace@123'),
      googleSub: null,
      name: 'Mrityunjay',
      phone: null,
      avatarUrl: null,
      role: 'SUPER_ADMIN',
      emailVerifiedAt: now,
      phoneVerifiedAt: null,
      createdAt: now,
    };
    const regularUser: StoredUser = {
      id: 'u-demo-student',
      email: 'student@elvyntra.com',
      passwordHash: await hashSecret('Student@123'),
      googleSub: null,
      name: 'Aarav Sharma',
      phone: null,
      avatarUrl: null,
      role: 'USER',
      emailVerifiedAt: now,
      phoneVerifiedAt: null,
      createdAt: now,
    };

    for (const u of [demoUser, regularUser]) {
      this.users.set(u.id, u);
      this.usersByEmail.set(u.email.toLowerCase(), u);
      this.notificationPrefs.set(u.id, {
        userId: u.id,
        masterEnabled: true,
        ringTone: 'classic',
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
      });
    }

    const examTrackId = 'trk-exam-prep';
    const readingTrackId = 'trk-reading-list';
    const examTrack: StoredTrack = {
      id: examTrackId,
      userId: demoUser.id,
      title: 'Exam Prep',
      description: 'Core university & competitive syllabus with Video / Revision / Practice stages.',
      targetDate: '2027-06-30',
      weightMode: 'TIME',
      stagePreset: [
        { key: 'V', label: 'Video / Lecture', shortLabel: 'V' },
        { key: 'R', label: 'Revision', shortLabel: 'R' },
        { key: 'Q', label: 'Questions', shortLabel: 'Q' },
      ],
      subjects: [
        {
          id: 'sub-cardio',
          name: 'Physiology',
          units: [
            {
              id: 'unit-heart',
              name: 'Cardiovascular',
              topics: [
                { id: 'top-ecg-1', title: 'Introduction', estMinutes: 25, phase: 1, tags: ['cardio', 'core'] },
                { id: 'top-ecg-2', title: 'ECG Fundamentals', estMinutes: 45, phase: 1, tags: ['cardio', 'high-yield'] },
              ],
            },
          ],
        },
        {
          id: 'sub-neuro',
          name: 'Anatomy',
          units: [
            {
              id: 'unit-brain',
              name: 'Neuroanatomy',
              topics: [
                // Deliberately shares name "Introduction" to prove UUID collision-freedom!
                { id: 'top-neuro-1', title: 'Introduction', estMinutes: 30, phase: 2, tags: ['neuro', 'core'] },
                { id: 'top-neuro-2', title: 'Cranial Nerves', estMinutes: 50, phase: 2, tags: ['neuro', 'high-yield'] },
              ],
            },
          ],
        },
      ],
      updatedAt: now,
    };

    const readingTrack: StoredTrack = {
      id: readingTrackId,
      userId: demoUser.id,
      title: 'Reading List',
      description: 'Non-fiction books & deep notes.',
      targetDate: '2027-03-31',
      weightMode: 'COUNT',
      stagePreset: [
        { key: 'R', label: 'Read', shortLabel: 'R' },
        { key: 'N', label: 'Notes', shortLabel: 'N' },
        { key: 'S', label: 'Summary', shortLabel: 'S' },
      ],
      subjects: [
        {
          id: 'sub-habits',
          name: 'Productivity & Focus',
          units: [
            {
              id: 'unit-atomic',
              name: 'Atomic Habits',
              topics: [
                { id: 'top-book-1', title: 'Four Laws of Behavior Change', estMinutes: 40, phase: 1, tags: ['habits'] },
              ],
            },
          ],
        },
      ],
      updatedAt: now,
    };

    this.tracks.set(examTrack.id, examTrack);
    this.tracks.set(readingTrack.id, readingTrack);

    this.systemRules.set('sys-cardio', {
      id: 'sys-cardio',
      trackId: examTrackId,
      name: 'Cardiovascular System',
      phase: 1,
      colorHex: '#D97706',
      matchTags: ['cardio'],
      matchKeywords: ['ecg', 'heart'],
    });
    this.systemRules.set('sys-neuro', {
      id: 'sys-neuro',
      trackId: examTrackId,
      name: 'Nervous System',
      phase: 2,
      colorHex: '#0EA5E9',
      matchTags: ['neuro'],
      matchKeywords: ['cranial', 'nerve'],
    });

    this.todos.set('todo-seed-1', {
      id: 'todo-seed-1',
      userId: demoUser.id,
      topicId: 'top-ecg-2',
      stageKey: 'V',
      title: 'Watch ECG Fundamentals lecture',
      dueDate: new Date().toISOString().slice(0, 10),
      dueTime: '18:30',
      reminderOffsetMins: 15,
      ringAlarm: true,
      priority: 'HIGH',
      completedAt: null,
      updatedAt: now,
      deletedAt: null,
    });

    this.templates.set('tpl-flutter-node', {
      id: 'tpl-flutter-node',
      slug: 'flutter-nodejs-fullstack',
      title: 'Flutter + Node.js Full-Stack',
      category: 'Skills',
      description: 'Learn, practice, and build a cross-platform offline-first app.',
      status: 'PUBLISHED',
      authorId: demoUser.id,
      topicCount: 24,
      createdAt: now,
    });

    this.announcements.set('ann-welcome', {
      id: 'ann-welcome',
      title: 'Welcome to Elvyntra Pace, {{name}}',
      body: 'Offline-first study tracking with exact phone reminders is live across devices.',
      active: true,
      createdBy: demoUser.id,
      createdAt: now,
    });

    this.releases.push({
      id: randomUUID(),
      platform: 'android',
      latestVer: '1.0.0',
      minVer: '1.0.0',
      updateMode: 'OPTIONAL',
      releaseNotes: 'Initial offline-first release with dual-tone pace. UI and exact alarms.',
      playStoreUrl: null,
      apkDirectUrl: null,
      createdAt: now,
    });
  }

  publicUser(u: StoredUser) {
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
}

// Whole-word regex helper (eliminates legacy substring `includes()` bug!)
export function matchesWholeWord(haystack: string, keyword: string): boolean {
  const escaped = keyword.trim().replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  if (!escaped) return false;
  return new RegExp(`\\b${escaped}\\b`, 'i').test(haystack);
}

// CSV formula-injection guard on export
export function sanitizeCsvCell(value: string): string {
  const trimmed = String(value ?? '');
  const safe = /^[=+\-@\t\r]/.test(trimmed) ? `'${trimmed}` : trimmed;
  return `"${safe.replace(/"/g, '""')}"`;
}
