import pino from 'pino';
import { config } from './config.js';

export const logger = pino({
  level: config.NODE_ENV === 'test' ? 'silent' : 'info',
  timestamp: pino.stdTimeFunctions.isoTime,
  base: { service: 'elvyntra-pace-api' },
  redact: {
    paths: [
      'req.headers.authorization',
      'req.headers.cookie',
      'body.password',
      'body.newPassword',
      'body.otp',
      'body.code',
      'passwordHash',
      'codeHash',
    ],
    censor: '[REDACTED]',
  },
});
