import { UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { describe, expect, it, vi } from 'vitest';
import { DatabaseService } from '../database/database.service.js';
import { MqttService } from '../mqtt/mqtt.service.js';
import { ApiKeyGuard } from './api-key.guard.js';
import { validateOperationalEnvironment } from './env.validation.js';

describe('Local Network Deployment Security & Environment Validation', () => {
  const validOperationalEnv: Record<string, string> = {
    HOST: '127.0.0.1',
    PORT: '3000',
    API_KEY: 'local-op-strong-secret-key-2026',
    DB_HOST: '127.0.0.1',
    DB_PORT: '3306',
    DB_USERNAME: 'gc_backend',
    DB_PASSWORD: 'local-db-strong-password',
    DB_DATABASE: 'germination_chamber',
    MQTT_ENABLED: 'true',
    MQTT_BROKER_PROTOCOL: 'mqtt',
    MQTT_BROKER_HOST: '127.0.0.1',
    MQTT_BROKER_PORT: '1883',
    MQTT_USERNAME: 'gc_nestjs_backend',
    MQTT_PASSWORD: 'local-mqtt-strong-password',
  };

  it('1. accepts a valid loopback-only local deployment configuration', () => {
    const res = validateOperationalEnvironment(validOperationalEnv);
    expect(res.host).toBe('127.0.0.1');
    expect(res.port).toBe(3000);
    expect(res.dbUsername).toBe('gc_backend');
    expect(res.mqttBrokerHost).toBe('127.0.0.1');
    expect(res.mqttUsername).toBe('gc_nestjs_backend');
  });

  it('2. rejects LAN/wildcard REST binding (0.0.0.0) and non-loopback DB_HOST', () => {
    expect(() =>
      validateOperationalEnvironment({ ...validOperationalEnv, HOST: '0.0.0.0' }),
    ).toThrow(/loopback/i);

    expect(() =>
      validateOperationalEnvironment({ ...validOperationalEnv, DB_HOST: '192.168.2.192' }),
    ).toThrow(/loopback/i);
  });

  it('3. rejects DB_USERNAME=root and missing/placeholder API_KEY or passwords', () => {
    expect(() =>
      validateOperationalEnvironment({ ...validOperationalEnv, DB_USERNAME: 'root' }),
    ).toThrow(/root.*prohibited/i);

    expect(() =>
      validateOperationalEnvironment({ ...validOperationalEnv, API_KEY: '' }),
    ).toThrow(/API_KEY/i);

    expect(() =>
      validateOperationalEnvironment({
        ...validOperationalEnv,
        API_KEY: 'CHANGE_ME_GENERATE_STRONG_LOCAL_API_KEY',
      }),
    ).toThrow(/API_KEY/i);
  });

  it('4. rejects missing MQTT_BROKER_HOST, public HiveMQ broker, or anonymous MQTT credentials', () => {
    expect(() =>
      validateOperationalEnvironment({ ...validOperationalEnv, MQTT_BROKER_HOST: '' }),
    ).toThrow(/MQTT_BROKER_HOST is required/i);

    expect(() =>
      validateOperationalEnvironment({
        ...validOperationalEnv,
        MQTT_BROKER_HOST: 'broker.hivemq.com',
      }),
    ).toThrow(/public MQTT broker/i);

    expect(() =>
      validateOperationalEnvironment({ ...validOperationalEnv, MQTT_USERNAME: '' }),
    ).toThrow(/MQTT_USERNAME is required/i);

    expect(() =>
      validateOperationalEnvironment({ ...validOperationalEnv, MQTT_PASSWORD: '' }),
    ).toThrow(/MQTT_PASSWORD/i);
  });

  it('5. ApiKeyGuard fails closed on POST/PATCH/PUT/DELETE when API_KEY is missing while allowing GET', () => {
    const guard = new ApiKeyGuard();
    const prevKey = process.env.API_KEY;
    delete process.env.API_KEY;

    const makeCtx = (method: string, headerKey?: string) =>
      ({
        switchToHttp: () => ({
          getRequest: () => ({
            method,
            headers: headerKey ? { 'x-api-key': headerKey } : {},
          }),
        }),
      }) as any;

    try {
      expect(guard.canActivate(makeCtx('GET'))).toBe(true);
      expect(guard.canActivate(makeCtx('HEAD'))).toBe(true);
      expect(guard.canActivate(makeCtx('OPTIONS'))).toBe(true);

      // Fail-closed when API_KEY is missing!
      expect(() => guard.canActivate(makeCtx('POST'))).toThrow(UnauthorizedException);
      expect(() => guard.canActivate(makeCtx('PATCH'))).toThrow(UnauthorizedException);
      expect(() => guard.canActivate(makeCtx('PUT'))).toThrow(UnauthorizedException);
      expect(() => guard.canActivate(makeCtx('DELETE'))).toThrow(UnauthorizedException);

      // Enforce exact x-api-key match when API_KEY is configured
      process.env.API_KEY = 'strict-local-key';
      expect(() => guard.canActivate(makeCtx('POST'))).toThrow(UnauthorizedException);
      expect(() => guard.canActivate(makeCtx('PATCH', 'wrong-key'))).toThrow(
        UnauthorizedException,
      );
      expect(guard.canActivate(makeCtx('POST', 'strict-local-key'))).toBe(true);
      expect(guard.canActivate(makeCtx('PATCH', 'strict-local-key'))).toBe(true);
    } finally {
      if (prevKey === undefined) delete process.env.API_KEY;
      else process.env.API_KEY = prevKey;
    }
  });

  it('6. MqttService never falls back to broker.hivemq.com when MQTT_BROKER_HOST is missing or public', () => {
    const mockDb = { query: vi.fn(), withTransaction: vi.fn() } as unknown as DatabaseService;

    const missingHostCfg = new ConfigService({ MQTT_ENABLED: 'true' });
    const svcMissing = new MqttService(mockDb, missingHostCfg);
    svcMissing.connectBroker();
    expect(svcMissing.isConnected()).toBe(false);

    const publicHostCfg = new ConfigService({
      MQTT_ENABLED: 'true',
      MQTT_BROKER_HOST: 'broker.hivemq.com',
      MQTT_USERNAME: 'gc_nestjs_backend',
      MQTT_PASSWORD: 'secret',
    });
    const svcPublic = new MqttService(mockDb, publicHostCfg);
    svcPublic.connectBroker();
    expect(svcPublic.isConnected()).toBe(false);
  });

  it('7. DatabaseService blocks DB_USERNAME=root and non-loopback DB_HOST outside test mode', () => {
    const prevNodeEnv = process.env.NODE_ENV;
    process.env.NODE_ENV = 'production';
    try {
      const rootDbSvc = new DatabaseService(
        new ConfigService({
          DB_HOST: '127.0.0.1',
          DB_USERNAME: 'root',
          DB_PASSWORD: 'secret',
          DB_DATABASE: 'germination_chamber',
        }),
      );
      expect(() => rootDbSvc.getPool()).toThrow(/root.*prohibited/i);

      const lanDbSvc = new DatabaseService(
        new ConfigService({
          DB_HOST: '192.168.2.50',
          DB_USERNAME: 'gc_backend',
          DB_PASSWORD: 'secret',
          DB_DATABASE: 'germination_chamber',
        }),
      );
      expect(() => lanDbSvc.getPool()).toThrow(/loopback/i);
    } finally {
      process.env.NODE_ENV = prevNodeEnv;
    }
  });
});
