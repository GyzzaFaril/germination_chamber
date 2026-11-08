-- Migration 002 Rollback: Menghapus kolom last_seen_at dari tabel chambers
ALTER TABLE `chambers` DROP COLUMN `last_seen_at`;

DELETE FROM `_migrations` WHERE `migration_name` = '002_add_last_seen_at_to_chambers.sql';
