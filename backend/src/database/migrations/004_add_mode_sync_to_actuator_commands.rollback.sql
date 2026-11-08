-- Rollback Migration 004: Menghapus kolom sinkronisasi mode operasi dari tabel chamber_actuator_commands

ALTER TABLE `chamber_actuator_commands`
  DROP COLUMN `mode_version`,
  DROP COLUMN `mode_ack_version`,
  DROP COLUMN `mode_sync_status`,
  DROP COLUMN `mode_sync_error`,
  DROP COLUMN `mode_sync_requested_at`;

DELETE FROM `_migrations` WHERE `migration_name` = '004_add_mode_sync_to_actuator_commands.sql';
