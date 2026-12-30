import { PrismaClient } from '@prisma/client';
import { config } from './config.js';
import { logger } from './logger.js';

let prismaInstance: PrismaClient | null = null;

/** Singleton PrismaClient for Neon PostgreSQL (serverless-safe, pooled URL ready). */
export function getPrisma(): PrismaClient {
  if (!config.DATABASE_URL) {
    throw new Error('DATABASE_URL is not configured.');
  }
  if (!prismaInstance) {
    prismaInstance = new PrismaClient({
      datasources: { db: { url: config.DATABASE_URL } },
      log: config.NODE_ENV === 'development' ? ['warn', 'error'] : ['error'],
    });
  }
  return prismaInstance;
}

export async function checkDatabaseHealth(): Promise<{ ok: boolean; latencyMs: number }> {
  if (!config.DATABASE_URL) return { ok: true, latencyMs: 0 };
  const start = Date.now();
  try {
    await getPrisma().$queryRaw`SELECT 1`;
    return { ok: true, latencyMs: Date.now() - start };
  } catch (err) {
    logger.error({ err }, 'Database readiness check failed');
    return { ok: false, latencyMs: Date.now() - start };
  }
}

export async function disconnectDatabase(): Promise<void> {
  if (prismaInstance) {
    await prismaInstance.$disconnect();
    prismaInstance = null;
  }
}
