import { queryWithTenant, queryOneWithTenant } from "../../shared/db";
import { makeBizNo } from "../../shared/id";

// ── 数据库行接口定义 ──

/** 收款单列表/详情行 */
interface ReceiptRow {
  receiptNo: string;
  customerId: number;
  customerName: string | null;
  receiptType: string;
  amount: number | string;
  paymentMethod: string | null;
  bankAccountId: number | null;
  receivedDate: string | null;
  status: string;
  remark: string | null;
  operatorId: number;
  createdAt: string | Date;
}

/** 计数行 */
interface CountTotalRow {
  total: number;
}

/** 收款核销行 */
interface ReceiptWriteoffRow {
  id: number;
  receivableId: number;
  sourceNo: string | null;
  writeoffAmount: number | string;
  createdAt: string | Date;
}

/** 收款单简要行（id, amount, status） */
interface ReceiptBriefRow {
  id: number;
  amount: number | string;
  status: string;
}

/** 应收简要行（id, balance） */
interface ReceivableBriefRow {
  id: number;
  balance: number | string;
}

/** 收款单状态行（id, status） */
interface ReceiptStatusRow {
  id: number;
  status: string;
}

/** 核销金额行（snake_case，用于 UPDATE 回退） */
interface WriteoffBriefRow {
  receivable_id: number;
  writeoff_amount: number | string;
}

/** ID 行 */
interface IdRow {
  id: number;
}

export async function createReceipt(params: { customerId: number; customerName?: string; receiptType: string; amount: number; paymentMethod?: string; bankAccountId?: number; receivedDate?: string; remark?: string; operatorId: number; tenantId: string }) {
  const { customerId, customerName, receiptType, amount, paymentMethod, bankAccountId, receivedDate, remark, operatorId, tenantId } = params;
  const receiptNo = makeBizNo("SK");
  // 说明：被请求幂等中间件包裹时，shared/db 的环境事务会把这条 INSERT 路由到幂等事务连接，
  // 与 SUCCEEDED 快照同事务提交/回滚；不在幂等上下文内时仍是原先的连接池自动提交。
  await queryWithTenant(
    `INSERT INTO t_receipt (receipt_no, customer_id, customer_name, receipt_type, amount, payment_method, bank_account_id, received_date, remark, operator_id, status, tenant_id)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'CONFIRMED', ?)`,
    [receiptNo, customerId, customerName ?? null, receiptType ?? "SALE", amount, paymentMethod ?? null, bankAccountId ?? null, receivedDate ?? null, remark ?? null, operatorId, tenantId], tenantId
  );
  return { receiptNo, customerId, amount, status: "CONFIRMED" };
}

export async function listReceipts(params: { customerId?: number; status?: string; page: number; pageSize: number; tenantId: string }) {
  const { customerId, status, page, pageSize, tenantId } = params;
  const offset = (page - 1) * pageSize;
  const conditions = ["tenant_id = ?"]; const values: unknown[] = [tenantId];
  if (customerId !== undefined) { conditions.push("customer_id = ?"); values.push(customerId); }
  if (status) { conditions.push("status = ?"); values.push(status); }
  const where = `WHERE ${conditions.join(" AND ")}`;
  const records = await queryWithTenant<ReceiptRow>(
    `SELECT receipt_no AS receiptNo, customer_id AS customerId, customer_name AS customerName, receipt_type AS receiptType, amount, payment_method AS paymentMethod, bank_account_id AS bankAccountId, received_date AS receivedDate, status, remark, operator_id AS operatorId, created_at AS createdAt
     FROM t_receipt ${where} ORDER BY created_at DESC LIMIT ? OFFSET ?`,
    [...values, pageSize, offset], tenantId
  );
  const total = await queryOneWithTenant<CountTotalRow>(`SELECT COUNT(*) AS total FROM t_receipt ${where}`, values, tenantId);
  return { total: total?.total ?? 0, page, pageSize, records };
}

export async function getReceiptDetail(receiptNo: string, tenantId: string) {
  const receipt = await queryOneWithTenant<ReceiptRow>(
    "SELECT receipt_no AS receiptNo, customer_id AS customerId, customer_name AS customerName, receipt_type AS receiptType, amount, payment_method AS paymentMethod, bank_account_id AS bankAccountId, received_date AS receivedDate, status, remark, operator_id AS operatorId, created_at AS createdAt FROM t_receipt WHERE receipt_no = ? AND tenant_id = ?",
    [receiptNo, tenantId], tenantId
  );
  if (!receipt) throw new Error("收款单不存在");
  const writeoffs = await queryWithTenant<ReceiptWriteoffRow>(
    "SELECT rw.id, rw.receivable_id AS receivableId, r.source_no AS sourceNo, rw.writeoff_amount AS writeoffAmount, rw.created_at AS createdAt FROM t_receipt_writeoff rw LEFT JOIN t_receivable r ON r.id = rw.receivable_id WHERE rw.receipt_id = (SELECT id FROM t_receipt WHERE receipt_no = ? AND tenant_id = ?)",
    [receiptNo, tenantId], tenantId
  );
  return { ...receipt, writeoffs };
}

export async function writeoffReceipt(receiptNo: string, receivableId: number, writeoffAmount: number, tenantId: string) {
  const receipt = await queryOneWithTenant<ReceiptBriefRow>("SELECT id, amount, status FROM t_receipt WHERE receipt_no = ? AND tenant_id = ?", [receiptNo, tenantId], tenantId);
  if (!receipt) throw new Error("收款单不存在");
  if (receipt.status !== "CONFIRMED") throw new Error("只有已确认的收款单可以核销");
  const ar = await queryOneWithTenant<ReceivableBriefRow>("SELECT id, balance FROM t_receivable WHERE id = ? AND tenant_id = ?", [receivableId, tenantId], tenantId);
  if (!ar) throw new Error("应收记录不存在");
  if (Number(ar.balance) < writeoffAmount) throw new Error("核销金额不能超过应收余额");
  await queryWithTenant("INSERT INTO t_receipt_writeoff (receipt_id, receivable_id, writeoff_amount, tenant_id) VALUES (?, ?, ?, ?)", [receipt.id, receivableId, writeoffAmount, tenantId], tenantId);
  const newBalance = Number(ar.balance) - writeoffAmount;
  const newStatus = newBalance <= 0 ? "PAID" : "PARTIAL";
  await queryWithTenant("UPDATE t_receivable SET received_amount = received_amount + ?, balance = ?, status = ? WHERE id = ? AND tenant_id = ?", [writeoffAmount, newBalance, newStatus, receivableId, tenantId], tenantId);
  return { receiptNo, receivableId, writeoffAmount, balanceAfter: newBalance };
}

export async function voidReceipt(receiptNo: string, tenantId: string) {
  const receipt = await queryOneWithTenant<ReceiptStatusRow>("SELECT id, status FROM t_receipt WHERE receipt_no = ? AND tenant_id = ?", [receiptNo, tenantId], tenantId);
  if (!receipt) throw new Error("收款单不存在");
  if (receipt.status === "VOIDED") throw new Error("收款单已作废");
  // 回退核销
  const writeoffs = await queryWithTenant<WriteoffBriefRow>("SELECT receivable_id, writeoff_amount FROM t_receipt_writeoff WHERE receipt_id = ? AND tenant_id = ?", [receipt.id, tenantId], tenantId);
  for (const wo of writeoffs) {
    await queryWithTenant("UPDATE t_receivable SET received_amount = received_amount - ?, balance = balance + ?, status = CASE WHEN balance + ? >= receivable_amount THEN 'PAID' WHEN received_amount > 0 THEN 'PARTIAL' ELSE 'PENDING' END WHERE id = ? AND tenant_id = ?", [wo.writeoff_amount, wo.writeoff_amount, wo.writeoff_amount, wo.receivable_id, tenantId], tenantId);
  }
  await queryWithTenant("DELETE FROM t_receipt_writeoff WHERE receipt_id = ? AND tenant_id = ?", [receipt.id, tenantId], tenantId);
  await queryWithTenant("UPDATE t_receipt SET status = 'VOIDED' WHERE id = ? AND tenant_id = ?", [receipt.id, tenantId], tenantId);
  return { receiptNo, status: "VOIDED" };
}

// 自动生成应收（销售单创建时调用）
export async function generateReceivable(billNo: string, customerId: number, customerName: string, amount: number, tenantId: string) {
  const existing = await queryOneWithTenant<IdRow>("SELECT id FROM t_receivable WHERE source_no = ? AND tenant_id = ?", [billNo, tenantId], tenantId);
  if (existing) return null;
  await queryWithTenant(
    "INSERT INTO t_receivable (customer_id, customer_name, source_type, source_no, receivable_amount, received_amount, balance, status, tenant_id) VALUES (?, ?, 'SALE_BILL', ?, ?, 0, ?, 'PENDING', ?)",
    [customerId, customerName ?? null, billNo, amount, amount, tenantId], tenantId
  );
  return { billNo, customerId, amount };
}
