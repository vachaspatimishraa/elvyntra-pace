import 'dotenv/config';
import { PrismaClient } from '@prisma/client';
import { hashSecret } from '../src/crypto.js';

const prisma = new PrismaClient();

async function main() {
  const adminEmail = process.env.SEED_ADMIN_EMAIL?.trim();
  const adminPassword = process.env.SEED_ADMIN_PASSWORD;
  if (!adminEmail || !adminPassword || adminPassword.length < 8) {
    throw new Error('Set SEED_ADMIN_EMAIL and SEED_ADMIN_PASSWORD (min 8 chars) before running seed.');
  }

  const admin = await prisma.user.upsert({
    where: { email: adminEmail.toLowerCase() },
    update: {},
    create: {
      email: adminEmail.toLowerCase(),
      name: process.env.SEED_ADMIN_NAME?.trim() || 'Admin',
      passwordHash: await hashSecret(adminPassword),
      role: 'SUPER_ADMIN',
      emailVerifiedAt: new Date(),
    },
  });

  await prisma.notificationPref.upsert({
    where: { userId: admin.id },
    update: {},
    create: {
      userId: admin.id,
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
    },
  });

  await prisma.templatePack.upsert({
    where: { slug: 'flutter-nodejs-fullstack' },
    update: {},
    create: {
      slug: 'flutter-nodejs-fullstack',
      title: 'Flutter + Node.js Full-Stack',
      category: 'Skills',
      description: 'Learn, practice, and build a cross-platform offline-first app.',
      status: 'PUBLISHED',
      payloadJson: { topicCount: 24 },
      authorId: admin.id,
    },
  });

  const existingRelease = await prisma.appRelease.findFirst({ where: { platform: 'android' } });
  if (!existingRelease) {
    await prisma.appRelease.create({
      data: {
        platform: 'android',
        latestVer: '1.0.0',
        minVer: '1.0.0',
        updateMode: 'OPTIONAL',
        releaseNotes: 'Initial Elvyntra Pace release with offline-first sync, custom Focus Timer, and Google Sign-In.',
      },
    });
  }

  console.log('Seeded Neon PostgreSQL cleanly for:', admin.email);
}

main()
  .catch((err) => {
    console.error('Seed failed:', err);
    process.exit(1);
  })
  .finally(async () => {
    await prisma.$disconnect();
  });
