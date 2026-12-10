import { Logger } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { AppModule } from './app.module.js';
import { ApiKeyGuard } from './common/api-key.guard.js';
import { validateOperationalEnvironment } from './common/env.validation.js';

async function bootstrap() {
  const logger = new Logger('Bootstrap');
  const validatedEnv = validateOperationalEnvironment(process.env);

  const app = await NestFactory.create(AppModule);

  const corsOriginsRaw = process.env.CORS_ORIGINS?.trim();
  const allowedOrigins = corsOriginsRaw
    ? corsOriginsRaw.split(',').map((o) => o.trim()).filter(Boolean)
    : [/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/];

  app.enableCors({
    origin: allowedOrigins,
    methods: ['GET', 'POST', 'PATCH', 'PUT', 'DELETE', 'OPTIONS'],
    allowedHeaders: ['Content-Type', 'Authorization', 'x-api-key'],
  });

  app.useGlobalGuards(new ApiKeyGuard());
  app.enableShutdownHooks();

  await app.listen(validatedEnv.port, validatedEnv.host);
  logger.log(
    `NestJS local backend listening strictly on http://${validatedEnv.host}:${validatedEnv.port}/api`,
  );
}

await bootstrap();
