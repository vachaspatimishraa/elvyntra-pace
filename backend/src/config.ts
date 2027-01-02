import 'dotenv/config';
import { z } from 'zod';

const envSchema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  PORT: z.coerce.number().int().positive().default(4000),
  HOST: z.string().default('0.0.0.0'),
  APP_ORIGIN: z.string().default('http://localhost:8080'),
  DATABASE_URL: z.string().optional(),
  REDIS_URL: z.string().optional(),
  JWT_ACCESS_SECRET: z
    .string()
    .min(16)
    .default('dev-only-elvyntra-pace-access-secret-change-in-prod'),
  JWT_REFRESH_SECRET: z
    .string()
    .min(16)
    .default('dev-only-elvyntra-pace-refresh-secret-change-in-prod'),
  DATA_ENCRYPTION_KEY: z
    .string()
    .min(16)
    .default('dev-only-elvyntra-pace-encryption-key-change'),
  COOKIE_SECURE: z
    .string()
    .optional()
    .transform((v) => v === 'true'),
  EXTERNAL_TIMEOUT_MS: z.coerce.number().int().positive().default(5000),
  GOOGLE_WEB_CLIENT_ID: z.string().optional().default(''),
  GOOGLE_CLIENT_ID: z.string().optional().default(''),
  SMTP_HOST: z.string().optional().default(''),
  SMTP_PORT: z.coerce.number().int().positive().default(587),
  SMTP_USER: z.string().optional().default(''),
  SMTP_PASS: z.string().optional().default(''),
  BREVO_API_KEY: z.string().optional().default(''),
  EMAIL_FROM: z.string().optional().default('Elvyntra Pace <no-reply@elvyntra.com>'),
  APP_LATEST_VERSION: z.string().optional().default('1.0.1'),
  APP_LATEST_BUILD: z.coerce.number().int().positive().default(2),
  APP_MIN_BUILD: z.coerce.number().int().positive().default(1),
  APP_FORCE_UPDATE: z
    .string()
    .optional()
    .transform((v) => v === 'true'),
  APP_DOWNLOAD_URL: z.string().optional().default('https://elvyntra-pace.vercel.app/download'),
  APP_APK_URL: z
    .string()
    .optional()
    .default('https://github.com/vachaspatimishraa/elvyntra-pace/releases/latest/download/app-release.apk'),
  APP_RELEASE_NOTES: z
    .string()
    .optional()
    .default('Added 3-dot track menu (Edit & Delete), allowed deleting the last track, and fixed a mobile Progress & Pace header overflow.'),
});

export const config = envSchema.parse(process.env);
export const isProd = config.NODE_ENV === 'production';
export const googleClientId = config.GOOGLE_WEB_CLIENT_ID || config.GOOGLE_CLIENT_ID;

/** Fail-fast production safety check (never boot prod with memory DB or dev secrets). */
export function assertProductionSafety(cfg = config): void {
  if (cfg.NODE_ENV !== 'production') return;
  const problems: string[] = [];
  if (!cfg.DATABASE_URL) {
    problems.push('DATABASE_URL is required in production (Neon PostgreSQL connection string).');
  }
  if (cfg.JWT_ACCESS_SECRET.startsWith('dev-only-') || cfg.JWT_ACCESS_SECRET.length < 32) {
    problems.push('JWT_ACCESS_SECRET must be a random string of at least 32 characters in production.');
  }
  if (cfg.JWT_REFRESH_SECRET.startsWith('dev-only-') || cfg.JWT_REFRESH_SECRET.length < 32) {
    problems.push('JWT_REFRESH_SECRET must be a random string of at least 32 characters in production.');
  }
  if (cfg.DATA_ENCRYPTION_KEY.startsWith('dev-only-') || cfg.DATA_ENCRYPTION_KEY.length < 32) {
    problems.push('DATA_ENCRYPTION_KEY must be a random string of at least 32 characters in production.');
  }
  if (problems.length > 0) {
    throw new Error(`Unsafe production configuration:\n- ${problems.join('\n- ')}`);
  }
}
