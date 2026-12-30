import { createCipheriv, createDecipheriv, createHash, createHmac, randomBytes, randomInt, timingSafeEqual } from 'node:crypto';
import { hash as argonHash, verify as argonVerify } from '@node-rs/argon2';
import { config } from './config.js';

export type UserRole = 'USER' | 'EDITOR' | 'ADMIN' | 'SUPER_ADMIN';

export interface AccessTokenPayload {
  sub: string;
  email: string;
  role: UserRole;
  name: string;
  exp: number;
}

const encKey = createHash('sha256').update(config.DATA_ENCRYPTION_KEY).digest();

// Argon2id password & OTP hashing (Production-Readiness #14)
export async function hashSecret(plain: string): Promise<string> {
  return argonHash(plain, {
    memoryCost: 19456,
    timeCost: 2,
    parallelism: 1,
  });
}

export async function verifySecret(digest: string, plain: string): Promise<boolean> {
  try {
    return await argonVerify(digest, plain);
  } catch {
    return false;
  }
}

export function generateOtp6(): string {
  return randomInt(100000, 999999).toString();
}

export function encryptField(plain: string): string {
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', encKey, iv);
  const encrypted = Buffer.concat([cipher.update(plain, 'utf8'), cipher.final()]);
  const tag = cipher.getAuthTag();
  return `${iv.toString('base64url')}.${tag.toString('base64url')}.${encrypted.toString('base64url')}`;
}

export function decryptField(payload: string): string {
  const [ivB64, tagB64, dataB64] = payload.split('.');
  if (!ivB64 || !tagB64 || !dataB64) throw new Error('Invalid encrypted payload');
  const decipher = createDecipheriv('aes-256-gcm', encKey, Buffer.from(ivB64, 'base64url'));
  decipher.setAuthTag(Buffer.from(tagB64, 'base64url'));
  const plain = Buffer.concat([decipher.update(Buffer.from(dataB64, 'base64url')), decipher.final()]);
  return plain.toString('utf8');
}

function base64UrlJson(obj: unknown): string {
  return Buffer.from(JSON.stringify(obj), 'utf8').toString('base64url');
}

export function signJwt(payload: Omit<AccessTokenPayload, 'exp'>, ttlSeconds = 3600): string {
  const header = base64UrlJson({ alg: 'HS256', typ: 'JWT' });
  const body = base64UrlJson({ ...payload, exp: Math.floor(Date.now() / 1000) + ttlSeconds });
  const data = `${header}.${body}`;
  const sig = createHmac('sha256', config.JWT_ACCESS_SECRET).update(data).digest('base64url');
  return `${data}.${sig}`;
}

export function verifyJwt(token: string): AccessTokenPayload | null {
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  const [header, body, sig] = parts;
  const expected = createHmac('sha256', config.JWT_ACCESS_SECRET).update(`${header}.${body}`).digest();
  const actual = Buffer.from(sig, 'base64url');
  if (expected.length !== actual.length || !timingSafeEqual(expected, actual)) return null;
  try {
    const parsed = JSON.parse(Buffer.from(body, 'base64url').toString('utf8')) as AccessTokenPayload;
    if (!parsed.exp || parsed.exp < Math.floor(Date.now() / 1000)) return null;
    return parsed;
  } catch {
    return null;
  }
}

export function signRefreshToken(): string {
  return randomBytes(32).toString('base64url');
}

export function hashRefreshToken(token: string): string {
  return createHmac('sha256', config.JWT_REFRESH_SECRET).update(token).digest('hex');
}
