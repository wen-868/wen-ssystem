/**
 * MS-TOTAL-SALE-FULFILLMENT-RBAC-WIRING-01：被指派配送员身份绑定 / 调度权限双通道路由授权门
 *
 * 用于 start-delivery / complete-delivery 两个动作：
 *   ① 具备调度权限者（permCode 命中；SUPER_ADMIN 由 requirePermission 同口径直通）→ next；
 *   ② 否则按认证上下文做失败关闭的身份绑定校验：
 *        - billNo 必须存在，且单据按 **调用者租户** 查询（跨租户 ⇒ 查不到 ⇒ 404）；
 *        - 门店级用户（user.storeId 非空）必须与单据 store_id 一致（跨门店 ⇒ 403）；
 *        - delivery_person_id 必须等于调用者 userId（未指派/非本人 ⇒ 403）；
 *   ③ 认证缺失 401、租户上下文缺失 403、权限查询或身份查询异常 500（失败关闭，不放行）。
 *
 * 该中间件形态由 backend/scripts/guard-rbac-wiring.mjs 显式建模为 `requireAssignedDeliveryOrPermission(...)`
 * （authForm="identity-binding"），守卫可机械识别，不允许登记进 gaps 冒充已完成。
 * 服务层（sale-bill-fulfillment.service）仍保留角色矩阵、门店/租户隔离与配送员本人校验作为纵深防御。
 */
import type { RequestHandler } from "express";
import type { AuthUser } from "./auth";
import { checkUserPermission as checkUserPermissionService } from "../services/admin/rbac.service";
import { queryOneWithTenant } from "../shared/db";
import { fail } from "../shared/response";

interface DeliveryBillRow {
  id: number;
  store_id: number;
  delivery_person_id: number | null;
}

export function requireAssignedDeliveryOrPermission(permCode: string): RequestHandler {
  return (req: any, res: any, next: any) => {
    const user = req.user as AuthUser | undefined;
    if (!user) {
      res.status(401).json(fail("未登录", "401"));
      return;
    }
    const rawTenant = req.tenantId ?? user.tenantId;
    const tenantId = rawTenant == null ? "" : String(rawTenant);
    if (!tenantId) {
      res.status(403).json(fail("缺少租户上下文", "403"));
      return;
    }
    if (Array.isArray(user.roles) && user.roles.includes("SUPER_ADMIN")) {
      next();
      return;
    }
    const checkPermission = async (): Promise<boolean> => {
      if (!permCode) return false;
      return checkUserPermissionService(Number(user.id), tenantId as unknown as number, permCode);
    };
    const checkIdentity = async (): Promise<{ blocked: boolean; status?: number; msg?: string }> => {
      const billNo = req.params?.billNo;
      if (!billNo) return { blocked: true, status: 403, msg: "缺少销售单号，拒绝访问" };
      const bill = await queryOneWithTenant<DeliveryBillRow>(
        `SELECT id, store_id, delivery_person_id FROM t_sale_bill WHERE bill_no = ? AND tenant_id = ?`,
        [String(billNo), tenantId],
        tenantId,
      );
      if (!bill) return { blocked: true, status: 404, msg: "销售单不存在" };
      const userStoreId = user.storeId == null ? null : Number(user.storeId);
      if (userStoreId != null && userStoreId !== Number(bill.store_id)) {
        return { blocked: true, status: 403, msg: "无权访问该门店销售单" };
      }
      if (bill.delivery_person_id == null || Number(bill.delivery_person_id) !== Number(user.id)) {
        return { blocked: true, status: 403, msg: "仅被指派配送员本人或门店调度可执行该配送动作" };
      }
      return { blocked: false };
    };
    (async () => {
      let hasPermission = false;
      try {
        hasPermission = await checkPermission();
      } catch {
        res.status(500).json(fail("权限检查失败", "500"));
        return;
      }
      if (hasPermission) {
        next();
        return;
      }
      try {
        const identity = await checkIdentity();
        if (identity.blocked) {
          res.status(identity.status ?? 403).json(fail(identity.msg ?? "无权限访问", String(identity.status ?? 403)));
          return;
        }
        next();
      } catch {
        res.status(500).json(fail("配送员身份校验失败", "500"));
      }
    })();
  };
}
