-- Rollback Migration 001: Skema Database Inti Germination Chamber
-- PERINGATAN: Menjalankan file ini akan menghapus tabel-tabel di bawah beserta seluruh datanya.
-- Gunakan hanya jika ingin membatalkan migration 001_initial_schema.sql.

SET FOREIGN_KEY_CHECKS = 0;

DROP TABLE IF EXISTS `chamber_spectral_logs`;
DROP TABLE IF EXISTS `chamber_alarm_logs`;
DROP TABLE IF EXISTS `chamber_sensor_logs`;
DROP TABLE IF EXISTS `chamber_actuator_feedback`;
DROP TABLE IF EXISTS `chamber_actuator_commands`;
DROP TABLE IF EXISTS `chamber_setpoints`;
DROP TABLE IF EXISTS `chambers`;

DELETE FROM `_migrations` WHERE `migration_name` = '001_initial_schema.sql';

SET FOREIGN_KEY_CHECKS = 1;
