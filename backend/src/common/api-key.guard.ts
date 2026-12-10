import {
    type CanActivate,
    type ExecutionContext,
    Injectable,
    Logger,
    UnauthorizedException,
} from '@nestjs/common';

/**
 * Guard keamanan REST API berbasis API Key (`x-api-key`) untuk endpoint mutasi (POST/PATCH/PUT/DELETE).
 * - Seluruh endpoint pembacaan (`GET`/`HEAD`/`OPTIONS`) tetap diizinkan sesuai desain API saat ini.
 * - Setiap request mutasi WAJIB menyertakan header `x-api-key` yang cocok dengan `process.env.API_KEY`.
 * - Fail-closed: jika `API_KEY` belum dikonfigurasi atau kosong, seluruh request mutasi ditolak dengan aman
 *   (tidak pernah fallback ke mode tanpa autentikasi).
 */
@Injectable()
export class ApiKeyGuard implements CanActivate {
    private readonly logger = new Logger(ApiKeyGuard.name);
    private warnedUnconfigured = false;

    canActivate(context: ExecutionContext): boolean {
        const req = context.switchToHttp().getRequest<{
            method?: string;
            headers?: Record<string, string | string[] | undefined>;
        }>();

        const method = (req.method ?? 'GET').toUpperCase();
        if (method === 'GET' || method === 'HEAD' || method === 'OPTIONS') {
            return true;
        }

    const configuredKey = process.env.API_KEY?.trim();
    if (!configuredKey) {
      if (!this.warnedUnconfigured) {
        this.warnedUnconfigured = true;
        this.logger.error(
          '[SECURITY] API_KEY tidak diset di environment. Endpoint mutasi ditolak secara fail-closed.',
        );
      }
      throw new UnauthorizedException(
        'Konfigurasi keamanan server belum lengkap: API_KEY wajib disetel untuk endpoint mutasi',
      );
    }

        const incomingRaw = req.headers?.['x-api-key'];
        const incomingKey = Array.isArray(incomingRaw) ? incomingRaw[0] : incomingRaw;
        if (!incomingKey || incomingKey !== configuredKey) {
            throw new UnauthorizedException(
                'API key tidak valid atau tidak disertakan pada header x-api-key',
            );
        }

        return true;
    }
}

