import { assertProductionSafety, config } from './config.js';
import { disconnectDatabase } from './db.js';
import { logger } from './logger.js';
import { buildServer } from './server.js';

assertProductionSafety();

const { app, store } = await buildServer();

async function shutdown(signal: string) {
  logger.info({ signal }, 'Graceful shutdown started');
  try {
    await app.close();
    await disconnectDatabase();
    logger.info('Shutdown complete');
    process.exit(0);
  } catch (err) {
    logger.error({ err }, 'Error during shutdown');
    process.exit(1);
  }
}

process.on('SIGTERM', () => void shutdown('SIGTERM'));
process.on('SIGINT', () => void shutdown('SIGINT'));

try {
  await app.listen({ port: config.PORT, host: config.HOST });
  logger.info({ port: config.PORT, storage: store.mode }, 'Elvyntra Pace API listening');
} catch (err) {
  logger.error({ err }, 'Failed to start server');
  process.exit(1);
}
