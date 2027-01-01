-- Add SIGNUP email verification purpose (idempotent, zero downtime)
ALTER TYPE "OtpPurpose" ADD VALUE IF NOT EXISTS 'SIGNUP';
