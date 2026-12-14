-- ============================================
-- 迁移编号：210
-- 描述：t_app_version 增加下载包完整性元数据 package_sha256 / package_size
--       - package_sha256：发布包原始字节的 SHA-256（64 位十六进制）
--       - package_size：发布包原始字节数
--       供 /api/app/version/app_mobile 下发并在客户端下载后失败关闭校验。
-- 幂等性：逐列 ALTER；已存在列由 run-migration Duplicate column 跳过规则容忍。
-- 回滚：人工执行 ALTER TABLE t_app_version DROP COLUMN package_size, DROP COLUMN package_sha256;
-- ============================================

ALTER TABLE t_app_version
  ADD COLUMN package_sha256 CHAR(64) DEFAULT NULL COMMENT '发布包原始字节 SHA-256（64 位 hex，NULL=未登记）',
  ALGORITHM=INSTANT;

ALTER TABLE t_app_version
  ADD COLUMN package_size BIGINT UNSIGNED DEFAULT NULL COMMENT '发布包原始字节数（NULL=未登记）',
  ALGORITHM=INSTANT;

SELECT COUNT(*) AS app_version_integrity_columns
FROM information_schema.COLUMNS
WHERE TABLE_SCHEMA = DATABASE()
  AND TABLE_NAME = 't_app_version'
  AND COLUMN_NAME IN ('package_sha256', 'package_size');

SELECT 't_app_version package integrity columns ready' AS result;
