-- ============================================
-- 迁移编号：217
-- 单号：MS-TOTAL-OFFLINE-SYNC-CONTRACT-01（移动端 ZXForm 离线同步后端契约）
-- 描述：新建同步幂等记录表 t_sync_idempotency —— 唯一键 (tenant_id, action, idempotency_key)
--      存储请求摘要 payload_hash、处理状态 status、响应摘要 response_json、错误码 error_code
--      以及过期清理所需的 expires_at。幂等：CREATE TABLE IF NOT EXISTS，本迁移不触碰既有表
-- 创建人：阿坚（后端 / 总台端）｜日期：2026-12-19
-- 依据：ACTIVE-MS-TOTAL-OFFLINE-SYNC-CONTRACT-01 §一.2
-- ============================================

CREATE TABLE IF NOT EXISTS t_sync_idempotency (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '幂等记录ID',
  tenant_id VARCHAR(36) NOT NULL COMMENT '租户ID',
  action VARCHAR(64) NOT NULL COMMENT '同步动作标识（如 sale.offline_order）',
  idempotency_key VARCHAR(128) NOT NULL COMMENT '客户端稳定幂等键（同租户同动作唯一）',
  payload_hash CHAR(64) NOT NULL COMMENT '规范化请求体 SHA-256 摘要',
  status VARCHAR(16) NOT NULL DEFAULT 'PROCESSING' COMMENT '处理状态 PROCESSING/SUCCEEDED/FAILED',
  response_json LONGTEXT DEFAULT NULL COMMENT '首次成功响应 JSON 快照（重放直接返回）',
  response_status VARCHAR(16) DEFAULT NULL COMMENT '响应状态摘要（SUCCESS/FAILED）',
  error_code VARCHAR(64) DEFAULT NULL COMMENT '失败错误码',
  error_message VARCHAR(500) DEFAULT NULL COMMENT '失败中文消息',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  expires_at DATETIME DEFAULT NULL COMMENT '过期清理时间',
  PRIMARY KEY (id),
  UNIQUE KEY uk_sync_idempotency (tenant_id, action, idempotency_key),
  KEY idx_sync_idem_status (status),
  KEY idx_sync_idem_expires (expires_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='同步幂等记录表';

SELECT 't_sync_idempotency 已就绪' AS result;
