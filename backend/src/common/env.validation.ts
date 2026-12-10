export interface OperationalEnvValidationResult {
  host: string;
  port: number;
  apiKey: string;
  dbHost: string;
  dbPort: number;
  dbUsername: string;
  dbDatabase: string;
  mqttEnabled: boolean;
  mqttBrokerProtocol: string;
  mqttBrokerHost?: string;
  mqttBrokerPort?: number;
  mqttUsername?: string;
}

const PLACEHOLDER_PATTERNS = [
  /^change_me/i,
  /^your_/i,
  /^replace_me/i,
  /^example/i,
];

function isPlaceholder(value: string): boolean {
  const trimmed = value.trim();
  return PLACEHOLDER_PATTERNS.some((re) => re.test(trimmed));
}

function isLoopbackHost(host: string): boolean {
  const normalized = host.trim().toLowerCase();
  return normalized === '127.0.0.1' || normalized === 'localhost' || normalized === '::1';
}

/**
 * Validates required operational environment variables for local Windows deployment.
 * Prevents silent fallback to public MQTT brokers, unauthenticated REST mutations,
 * non-loopback REST/MySQL bindings, or root MySQL runtime usage.
 */
export function validateOperationalEnvironment(
  env: Record<string, string | undefined> = process.env,
): OperationalEnvValidationResult {
  const errors: string[] = [];

  const host = (env.HOST ?? '127.0.0.1').trim();
  if (!isLoopbackHost(host)) {
    errors.push(
      `HOST='${host}' is invalid for Windows local desktop deployment. NestJS REST API must bind exclusively to loopback (127.0.0.1).`,
    );
  }

  const port = Number(env.PORT ?? 3000);
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    errors.push(`PORT='${env.PORT ?? ''}' must be an integer between 1 and 65535.`);
  }

  const apiKey = (env.API_KEY ?? '').trim();
  if (!apiKey || isPlaceholder(apiKey)) {
    errors.push(
      'API_KEY must be set to a strong non-empty secret in backend/.env (development unauthenticated fallback is disabled).',
    );
  }

  const dbHost = (env.DB_HOST ?? '127.0.0.1').trim();
  if (!isLoopbackHost(dbHost)) {
    errors.push(
      `DB_HOST='${dbHost}' must be loopback-only (127.0.0.1 or localhost). MySQL must never be accessed over LAN.`,
    );
  }

  const dbPort = Number(env.DB_PORT ?? 3306);
  if (!Number.isInteger(dbPort) || dbPort < 1 || dbPort > 65535) {
    errors.push(`DB_PORT='${env.DB_PORT ?? ''}' must be an integer between 1 and 65535.`);
  }

  const dbUsername = (env.DB_USERNAME ?? '').trim();
  if (!dbUsername) {
    errors.push("DB_USERNAME must be configured (expected least-privilege account 'gc_backend').");
  } else if (dbUsername.toLowerCase() === 'root') {
    errors.push(
      "DB_USERNAME='root' is prohibited for operational NestJS runtime. Use the least-privilege 'gc_backend' account.",
    );
  }

  const dbPassword = (env.DB_PASSWORD ?? '').trim();
  if (!dbPassword || isPlaceholder(dbPassword)) {
    errors.push('DB_PASSWORD must be configured with a non-empty local secret in backend/.env.');
  }

  const dbDatabase = (env.DB_DATABASE ?? 'germination_chamber').trim();
  if (!dbDatabase) {
    errors.push('DB_DATABASE must not be empty.');
  }

  const mqttEnabled = (env.MQTT_ENABLED ?? 'true').trim().toLowerCase() !== 'false';
  const mqttBrokerProtocol = (env.MQTT_BROKER_PROTOCOL ?? 'mqtt').trim().toLowerCase();

  let mqttBrokerHost: string | undefined;
  let mqttBrokerPort: number | undefined;
  let mqttUsername: string | undefined;

  if (mqttEnabled) {
    if (!['mqtt', 'tcp', 'mqtts', 'ws', 'wss'].includes(mqttBrokerProtocol)) {
      errors.push(`MQTT_BROKER_PROTOCOL='${mqttBrokerProtocol}' is not supported.`);
    }

    mqttBrokerHost = (env.MQTT_BROKER_HOST ?? '').trim();
    if (!mqttBrokerHost) {
      errors.push(
        'MQTT_BROKER_HOST is required when MQTT_ENABLED=true (set to 127.0.0.1 for local Mosquitto; public broker fallback is disabled).',
      );
    } else if (/hivemq\.com|mosquitto\.org|emqx\.io/i.test(mqttBrokerHost)) {
      errors.push(
        `MQTT_BROKER_HOST='${mqttBrokerHost}' references a public MQTT broker, which is prohibited in local deployment.`,
      );
    } else if (!isLoopbackHost(mqttBrokerHost)) {
      errors.push(
        `MQTT_BROKER_HOST='${mqttBrokerHost}' must be loopback (127.0.0.1) for co-located Windows Mosquitto deployment.`,
      );
    }

    mqttBrokerPort = Number(env.MQTT_BROKER_PORT ?? 1883);
    if (!Number.isInteger(mqttBrokerPort) || mqttBrokerPort < 1 || mqttBrokerPort > 65535) {
      errors.push(
        `MQTT_BROKER_PORT='${env.MQTT_BROKER_PORT ?? ''}' must be an integer between 1 and 65535.`,
      );
    }

    mqttUsername = (env.MQTT_USERNAME ?? '').trim();
    const mqttPassword = (env.MQTT_PASSWORD ?? '').trim();
    if (!mqttUsername) {
      errors.push(
        "MQTT_USERNAME is required when MQTT_ENABLED=true (expected 'gc_nestjs_backend'; anonymous MQTT is disabled).",
      );
    }
    if (!mqttPassword || isPlaceholder(mqttPassword)) {
      errors.push('MQTT_PASSWORD must be configured with a non-empty local secret in backend/.env.');
    }
  }

  if (errors.length > 0) {
    throw new Error(
      `[STARTUP VALIDATION FAILED] Invalid operational environment configuration:\n - ${errors.join('\n - ')}`,
    );
  }

  return {
    host,
    port,
    apiKey,
    dbHost,
    dbPort,
    dbUsername,
    dbDatabase,
    mqttEnabled,
    mqttBrokerProtocol,
    mqttBrokerHost,
    mqttBrokerPort,
    mqttUsername,
  };
}
