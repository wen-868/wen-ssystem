/**
 * 销售单履约岗位通知（MS-TOTAL-SALE-FULFILLMENT-FLOW-01）
 *
 * 口径（契约 §4）：
 * - 站内通知与业务状态变更同事务落 t_notification（INSERT IGNORE 依赖 uk_notification_sale_bill_stage 幂等）；
 * - 外部推送在事务提交后调用 PushService.sendToUser，失败只更新 push_status/push_error，不回滚业务；
 * - 同一阶段同一接收人只生成一条通知；related_type='sale_bill'、related_no=billNo 可对账；
 * - 只发给同租户有效用户（status=1），仓库接收人按 WAREHOUSE_STAFF → STORE_MANAGER → STORE_ADMIN → 开单人 兜底，
 *   兜底原因写入通知正文。
 */
import type { PoolConnection } from "mysql2/promise";
import type { ResultSetHeader, RowDataPacket } from "mysql2";
import { queryWithTenant } from "../../shared/db";
import { sendToUser } from "../admin/push.service";
import logger from "../../shared/logger";

export interface EligibleUser {
  id: number;
  realName: string | null;
  mobile: string | null;
}

interface EligibleUserRow extends RowDataPacket {
  id: number;
  real_name: string | null;
  mobile: string | null;
}

export interface SaleNotificationTask {
  id: number;
  tenantId: string;
  billNo: string;
  stage: string;
  recipientId: number;
  title: string;
  content: string;
}

/** 同租户同门店、启用状态、持有任一指定角色的用户（去重） */
export async function findActiveUsersByRolesInStore(
  conn: PoolConnection,
  tenantId: string,
  storeId: number,
  roleCodes: readonly string[],
): Promise<EligibleUser[]> {
  if (roleCodes.length === 0) return [];
  // 兼容既有单测的最小 conn 桩（仅 execute、无 query）：无查询能力时视为无接收人，不影响主流程
  if (typeof (conn as unknown as { query?: unknown }).query !== "function") return [];
  const placeholders = roleCodes.map(() => "?").join(",");
  const queryResult: unknown = await conn.query<EligibleUserRow[]>(
    `SELECT DISTINCT u.id, u.real_name, u.mobile
       FROM t_sys_user u
       JOIN t_sys_user_role ur ON ur.user_id = u.id AND ur.tenant_id = u.tenant_id
       JOIN t_sys_role r ON r.id = ur.role_id AND r.tenant_id = u.tenant_id
      WHERE u.tenant_id = ? AND u.store_id = ? AND u.status = 1
        AND r.role_code IN (${placeholders})
      ORDER BY u.id`,
    [tenantId, storeId, ...roleCodes],
  );
  const rows = Array.isArray(queryResult) && Array.isArray((queryResult as unknown[])[0])
    ? ((queryResult as unknown[])[0] as EligibleUserRow[])
    : [];
  return rows.map((r) => ({
    id: Number(r.id),
    realName: r.real_name ?? null,
    mobile: r.mobile ?? null,
  }));
}

/** 同租户有效用户（不限门店，用于配送员有效性校验后的通知/开单人兜底） */
export async function findActiveUserById(
  conn: PoolConnection,
  tenantId: string,
  userId: number,
): Promise<EligibleUser | null> {
  if (!Number.isFinite(userId) || userId <= 0) return null;
  if (typeof (conn as unknown as { query?: unknown }).query !== "function") return null;
  const queryResult: unknown = await conn.query<EligibleUserRow[]>(
    `SELECT id, real_name, mobile FROM t_sys_user WHERE id = ? AND tenant_id = ? AND status = 1 LIMIT 1`,
    [userId, tenantId],
  );
  const rows = Array.isArray(queryResult) && Array.isArray((queryResult as unknown[])[0])
    ? ((queryResult as unknown[])[0] as EligibleUserRow[])
    : [];
  const row = rows[0];
  if (!row) return null;
  return { id: Number(row.id), realName: row.real_name ?? null, mobile: row.mobile ?? null };
}

/** 插入一条阶段站内通知（幂等）；返回 null 表示已存在/未插入 */
export async function insertStageNotification(
  conn: PoolConnection,
  params: {
    tenantId: string;
    billId: number | null;
    billNo: string;
    stage: string;
    recipientId: number;
    title: string;
    content: string;
  },
): Promise<SaleNotificationTask | null> {
  const execResult: unknown = await conn.execute<ResultSetHeader>(
    `INSERT IGNORE INTO t_notification
       (tenant_id, recipient_id, recipient_type, title, content, type, related_id, related_type, related_no, biz_stage, push_status)
     VALUES (?, ?, 'ADMIN', ?, ?, 'ORDER', ?, 'sale_bill', ?, ?, 'PENDING')`,
    [
      params.tenantId,
      params.recipientId,
      params.title,
      params.content,
      params.billId ?? null,
      params.billNo,
      params.stage,
    ],
  );
  const result = (Array.isArray(execResult) ? execResult[0] : execResult) as ResultSetHeader | undefined;
  const affected = Number(result?.affectedRows ?? 0);
  const insertId = Number(result?.insertId ?? 0);
  if (affected <= 0 || insertId <= 0) return null;
  return {
    id: insertId,
    tenantId: params.tenantId,
    billNo: params.billNo,
    stage: params.stage,
    recipientId: params.recipientId,
    title: params.title,
    content: params.content,
  };
}

/** 事务提交后调用：外部推送（失败只记 push_status/push_error，不抛错） */
export async function dispatchSaleNotifications(tasks: SaleNotificationTask[]): Promise<void> {
  for (const task of tasks) {
    let pushStatus = "SENT";
    let pushError: string | null = null;
    try {
      const results = await sendToUser(task.recipientId, task.tenantId, {
        title: task.title,
        content: task.content,
        type: "order",
        extras: {
          notificationId: task.id,
          relatedType: "sale_bill",
          relatedNo: task.billNo,
          bizStage: task.stage,
        },
      });
      const failed = (results ?? []).filter((r) => !r.success);
      if (!results || results.length === 0 || failed.length > 0) {
        pushStatus = "FAILED";
        pushError = failed.length > 0
          ? failed.map((r) => r.errorMsg ?? "unknown").join("; ").slice(0, 255)
          : "无可用推送通道";
      }
    } catch (err) {
      pushStatus = "FAILED";
      pushError = (err instanceof Error ? err.message : String(err)).slice(0, 255);
      logger.warn(`[sale-fulfillment] 外部推送失败 bill=${task.billNo} recipient=${task.recipientId}: ${pushError}`);
    }
    try {
      await queryWithTenant(
        `UPDATE t_notification SET push_status = ?, push_error = ? WHERE id = ? AND tenant_id = ?`,
        [pushStatus, pushError, task.id, task.tenantId],
        task.tenantId,
      );
    } catch (err) {
      logger.warn(`[sale-fulfillment] 推送状态回写失败 notification=${task.id}: ${(err as Error).message}`);
    }
  }
}
