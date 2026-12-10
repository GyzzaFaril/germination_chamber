import {
  Injectable,
  Logger,
  OnModuleDestroy,
  OnModuleInit,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import {
  createPool,
  type FieldPacket,
  type Pool,
  type QueryResult,
  type RowDataPacket,
} from 'mysql2/promise';

export type DatabaseErrorType =
  | 'CONFIG_ERROR'
  | 'AUTH_ERROR'
  | 'CONNECTION_ERROR'
  | 'UNKNOWN_ERROR';

export interface DatabaseHealthResult {
  status: 'ok' | 'error';
  connected: boolean;
  mysql_version?: string;
  active_database?: string;
  errorType?: DatabaseErrorType;
  error?: string;
}

@Injectable()
export class DatabaseService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(DatabaseService.name);
  private pool: Pool | null = null;
  private configError: string | null = null;

  constructor(private readonly configService: ConfigService) {}

  async onModuleInit(): Promise<void> {
    this.initPool();

    if (this.configError) {
      this.logger.warn(
        `Database configuration warning: ${this.configError}. Connection test skipped during startup.`,
      );
      return;
    }

    if (this.pool) {
      try {
        const connection = await this.pool.getConnection();
        connection.release();
        const host = this.configService.get<string>('DB_HOST') || '127.0.0.1';
        const port = Number(
          this.configService.get<number | string>('DB_PORT') || 3306,
        );
        const database =
          this.configService.get<string>('DB_DATABASE') ||
          'germination_chamber';
        this.logger.log(
          `MySQL connection pool initialized successfully (${host}:${port}/${database})`,
        );
      } catch (err: unknown) {
        const message = err instanceof Error ? err.message : String(err);
        this.logger.warn(`Initial MySQL connection check failed: ${message}`);
      }
    }
  }

  async onModuleDestroy(): Promise<void> {
    if (this.pool) {
      await this.pool.end();
      this.logger.log('MySQL connection pool closed.');
      this.pool = null;
    }
  }

  /**
   * Initializes or refreshes the connection pool.
   * Validates required environment variables without silent empty fallbacks.
   */
  private initPool(): void {
    if (this.pool) {
      return;
    }

    const host = this.configService.get<string>('DB_HOST') || '127.0.0.1';
    const port = Number(
      this.configService.get<number | string>('DB_PORT') || 3306,
    );
    const user = (
      this.configService.get<string>('DB_USERNAME') || 'gc_backend'
    ).trim();
    const database =
      this.configService.get<string>('DB_DATABASE') || 'germination_chamber';
    const password = this.configService.get<string>('DB_PASSWORD');

    const isTestEnv = process.env.NODE_ENV === 'test';
    if (!isTestEnv && user.toLowerCase() === 'root') {
      this.configError =
        "DB_USERNAME='root' is prohibited for operational NestJS runtime. Configure the least-privilege account 'gc_backend' in backend/.env.";
      return;
    }

    if (!isTestEnv && host !== '127.0.0.1' && host !== 'localhost') {
      this.configError = `DB_HOST='${host}' is prohibited in local deployment mode. MySQL access must remain loopback-only (127.0.0.1).`;
      return;
    }

    // Strict validation: do not fall back to empty string for missing password
    if (password === undefined || password === null || password === '') {
      this.configError =
        'DB_PASSWORD is not configured in .env or is empty. Please set DB_PASSWORD in backend/.env';
      return;
    }

    this.configError = null;
    this.pool = createPool({
      host,
      port,
      user,
      password,
      database,
      waitForConnections: true,
      connectionLimit: 10,
      queueLimit: 0,
      enableKeepAlive: true,
      keepAliveInitialDelay: 10000,
    });
  }

  getPool(): Pool {
    if (!this.pool) {
      this.initPool();
    }
    if (!this.pool) {
      throw new Error(
        this.configError || 'Database connection pool is not initialized',
      );
    }
    return this.pool;
  }

  async query<T extends QueryResult>(
    sql: string,
    values?: unknown[],
  ): Promise<[T, FieldPacket[]]> {
    const pool = this.getPool();
    return pool.query<T>(sql, values);
  }

  /**
   * Menjalankan operasi dalam transaksi MySQL (BEGIN -> COMMIT / ROLLBACK)
   * menggunakan satu connection dari pool.
   */
  async withTransaction<T>(
    operation: (conn: import('mysql2/promise').PoolConnection) => Promise<T>,
  ): Promise<T> {
    const pool = this.getPool();
    const connection = await pool.getConnection();
    try {
      await connection.beginTransaction();
      const result = await operation(connection);
      await connection.commit();
      return result;
    } catch (error) {
      await connection.rollback();
      throw error;
    } finally {
      connection.release();
    }
  }

  /**
   * Executes a lightweight test query (SELECT 1 AS result) to verify query execution.
   */
  async executeTestQuery(): Promise<{ status: 'ok'; result: number }> {
    const [rows] = await this.query<RowDataPacket[]>('SELECT 1 AS result');
    const firstRow = rows[0] as { result: number | string } | undefined;
    return {
      status: 'ok',
      result: Number(firstRow?.result ?? 1),
    };
  }


  async checkHealth(): Promise<DatabaseHealthResult> {
    this.initPool();

    if (this.configError || !this.pool) {
      return {
        status: 'error',
        connected: false,
        errorType: 'CONFIG_ERROR',
        error:
          this.configError ||
          'Database connection pool is not initialized due to missing configuration',
      };
    }

    try {
      const [rows] = await this.pool.query<RowDataPacket[]>(
        'SELECT VERSION() AS mysql_version, DATABASE() AS active_database',
      );
      const firstRow = rows[0] as
        | { mysql_version: string; active_database: string }
        | undefined;

      return {
        status: 'ok',
        connected: true,
        mysql_version: firstRow?.mysql_version ?? 'unknown',
        active_database: firstRow?.active_database ?? 'unknown',
      };
    } catch (error: unknown) {
      const err = error as { code?: string; message?: string; errno?: number };
      const rawMessage = err?.message || 'Database connection error';
      let errorType: DatabaseErrorType = 'UNKNOWN_ERROR';
      let safeErrorMessage = rawMessage;

      const host = this.configService.get<string>('DB_HOST') || '127.0.0.1';
      const port = Number(
        this.configService.get<number | string>('DB_PORT') || 3306,
      );
      const user = this.configService.get<string>('DB_USERNAME') || 'gc_backend';
      const database =
        this.configService.get<string>('DB_DATABASE') || 'germination_chamber';

      if (
        err?.code === 'ER_ACCESS_DENIED_ERROR' ||
        rawMessage.includes('Access denied')
      ) {
        errorType = 'AUTH_ERROR';
        safeErrorMessage = `MySQL authentication failed for user '${user}' (ER_ACCESS_DENIED_ERROR). Verify DB_PASSWORD in backend/.env`;
      } else if (
        err?.code === 'ECONNREFUSED' ||
        rawMessage.includes('ECONNREFUSED')
      ) {
        errorType = 'CONNECTION_ERROR';
        safeErrorMessage = `Could not connect to MySQL server at ${host}:${port}. Verify MySQL service is running.`;
      } else if (
        err?.code === 'ER_BAD_DB_ERROR' ||
        rawMessage.includes('Unknown database')
      ) {
        errorType = 'CONFIG_ERROR';
        safeErrorMessage = `Database '${database}' does not exist on MySQL server.`;
      }

      this.logger.error(
        `Database health check failed [${errorType}]: ${safeErrorMessage}`,
      );

      return {
        status: 'error',
        connected: false,
        errorType,
        error: safeErrorMessage,
      };
    }
  }
}
