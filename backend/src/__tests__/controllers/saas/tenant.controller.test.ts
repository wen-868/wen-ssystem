import { vi, describe, it, beforeEach, expect } from "vitest";

vi.mock("../../../services/saas/tenant.service", () => ({
  listTenants: vi.fn(),
  getTenantDetail: vi.fn(),
  createTenant: vi.fn(),
  updateTenant: vi.fn(),
  auditTenant: vi.fn(),
  toggleTenantStatus: vi.fn(),
  getTenantStatistics: vi.fn(),
}));

vi.mock("../../../shared/response", () => ({
  ok: vi.fn((data) => ({ success: true, data })),
  fail: vi.fn((msg, code) => ({ success: false, message: msg, code })),
}));

vi.mock("../../../middleware/async-handler", () => ({
  asyncHandler: (fn: any) => fn,
}));

import * as tenantService from "../../../services/saas/tenant.service";
import { ok, fail } from "../../../shared/response";
import { listTenants, getTenantDetail, createTenant, updateTenant, auditTenant, toggleTenantStatus, getTenantStatistics } from "../../../controllers/saas/tenant.controller";

const mockReq = (overrides: any = {}) => ({
  tenantId: "t1",
  user: { id: 1 },
  query: {},
  params: {},
  body: {},
  ...overrides,
});

const mockRes = () => {
  const res: any = {};
  res.json = vi.fn();
  res.status = vi.fn().mockReturnValue(res);
  res.setHeader = vi.fn();
  res.send = vi.fn();
  return res;
};

describe("saas/tenant.controller", () => {
  beforeEach(() => vi.clearAllMocks());

  it("listTenants - 应返回租户列表", async () => {
    (tenantService.listTenants as any).mockResolvedValue({ total: 0, records: [] });
    const req = mockReq({ query: { keyword: "测试", status: "ACTIVE", page: "1", pageSize: "20" } });
    const res = mockRes();
    await listTenants(req as any, res as any, vi.fn());
    expect(tenantService.listTenants).toHaveBeenCalledWith({
      keyword: "测试",
      status: "ACTIVE",
      page: 1,
      pageSize: 20,
    });
    expect(ok).toHaveBeenCalled();
  });

  it("listTenants - 无参数时使用默认值", async () => {
    (tenantService.listTenants as any).mockResolvedValue({ total: 0, records: [] });
    const req = mockReq({ query: {} });
    const res = mockRes();
    await listTenants(req as any, res as any, vi.fn());
    expect(tenantService.listTenants).toHaveBeenCalledWith({
      keyword: undefined,
      status: undefined,
      page: 1,
      pageSize: 20,
    });
    expect(ok).toHaveBeenCalled();
  });

  it("getTenantDetail - 租户不存在应返回404", async () => {
    (tenantService.getTenantDetail as any).mockResolvedValue(null);
    const req = mockReq({ params: { id: "999" } });
    const res = mockRes();
    await getTenantDetail(req as any, res as any, vi.fn());
    expect(tenantService.getTenantDetail).toHaveBeenCalledWith("999");
    expect(res.status).toHaveBeenCalledWith(404);
    expect(fail).toHaveBeenCalledWith("租户不存在", "404");
  });

  it("getTenantDetail - 应返回租户详情", async () => {
    (tenantService.getTenantDetail as any).mockResolvedValue({ id: 1, companyName: "测试公司" });
    const req = mockReq({ params: { id: "1" } });
    const res = mockRes();
    await getTenantDetail(req as any, res as any, vi.fn());
    expect(ok).toHaveBeenCalled();
  });

  it("createTenant - 应创建租户", async () => {
    (tenantService.createTenant as any).mockResolvedValue({ id: 1 });
    const req = mockReq({ body: { companyName: "新公司", contactPerson: "张三", contactMobile: "13800138000" } });
    const res = mockRes();
    await createTenant(req as any, res as any, vi.fn());
    expect(tenantService.createTenant).toHaveBeenCalledWith(expect.objectContaining({
      companyName: "新公司",
      contactPerson: "张三",
      contactMobile: "13800138000",
    }));
    expect(ok).toHaveBeenCalled();
  });

  it("updateTenant - 租户不存在应返回404", async () => {
    (tenantService.updateTenant as any).mockResolvedValue(null);
    const req = mockReq({ params: { id: "999" }, body: { companyName: "更新公司" } });
    const res = mockRes();
    await updateTenant(req as any, res as any, vi.fn());
    expect(res.status).toHaveBeenCalledWith(404);
    expect(fail).toHaveBeenCalledWith("租户不存在", "404");
  });

  it("updateTenant - 应更新租户", async () => {
    (tenantService.updateTenant as any).mockResolvedValue({ id: 1 });
    const req = mockReq({ params: { id: "1" }, body: { companyName: "更新公司" } });
    const res = mockRes();
    await updateTenant(req as any, res as any, vi.fn());
    // MS-TOTAL-SAAS-TENANT-ID-TYPE-01：id 按字符串原样下传（t_tenant.id VARCHAR(36)），
    // 且控制器注入 auditCtx（operator/source/traceId/ip），与平台面真实链同口径。
    expect(tenantService.updateTenant).toHaveBeenCalledWith(
      "1",
      expect.objectContaining({ companyName: "更新公司" }),
      expect.objectContaining({
        operatorId: expect.any(Number),
        source: expect.stringMatching(/^(ui|api|system)$/),
        traceId: expect.any(String),
      })
    );
    expect(ok).toHaveBeenCalled();
  });

  it("auditTenant - 租户不存在应返回404", async () => {
    (tenantService.auditTenant as any).mockResolvedValue(null);
    const req = mockReq({ params: { id: "999" }, body: { status: "ACTIVE" } });
    const res = mockRes();
    await auditTenant(req as any, res as any, vi.fn());
    expect(res.status).toHaveBeenCalledWith(404);
    expect(fail).toHaveBeenCalledWith("租户不存在", "404");
  });

  it("auditTenant - 应审核租户", async () => {
    (tenantService.auditTenant as any).mockResolvedValue({ id: 1 });
    const req = mockReq({ params: { id: "1" }, body: { status: "ACTIVE", remark: "通过" } });
    const res = mockRes();
    await auditTenant(req as any, res as any, vi.fn());
    expect(tenantService.auditTenant).toHaveBeenCalledWith("1", { status: "ACTIVE", remark: "通过" });
    expect(ok).toHaveBeenCalled();
  });

  it("toggleTenantStatus - 租户不存在应返回404", async () => {
    (tenantService.toggleTenantStatus as any).mockResolvedValue(null);
    const req = mockReq({ params: { id: "999" }, body: { status: "DISABLED" } });
    const res = mockRes();
    await toggleTenantStatus(req as any, res as any, vi.fn());
    expect(res.status).toHaveBeenCalledWith(404);
    expect(fail).toHaveBeenCalledWith("租户不存在", "404");
  });

  it("toggleTenantStatus - 应切换租户状态", async () => {
    (tenantService.toggleTenantStatus as any).mockResolvedValue({ id: 1 });
    const req = mockReq({ params: { id: "1" }, body: { status: "DISABLED" } });
    const res = mockRes();
    await toggleTenantStatus(req as any, res as any, vi.fn());
    expect(tenantService.toggleTenantStatus).toHaveBeenCalledWith("1", "DISABLED");
    expect(ok).toHaveBeenCalled();
  });

  // S3-192：入参值域收敛到 ACTIVE / DISABLED —— 越界值在 controller 层（Zod）就被拦下，不进服务层
  it("toggleTenantStatus - 越界状态值被 Zod 拦下，不进服务层", async () => {
    const req = mockReq({ params: { id: "1" }, body: { status: "SUSPENDED" } });
    const res = mockRes();
    await expect(toggleTenantStatus(req as any, res as any, vi.fn())).rejects.toThrow();
    expect(tenantService.toggleTenantStatus).not.toHaveBeenCalled();
  });

  it("auditTenant - 越界状态值被 Zod 拦下，不进服务层", async () => {
    const req = mockReq({ params: { id: "1" }, body: { status: "EXPIRED" } });
    const res = mockRes();
    await expect(auditTenant(req as any, res as any, vi.fn())).rejects.toThrow();
    expect(tenantService.auditTenant).not.toHaveBeenCalled();
  });

  it("getTenantStatistics - 应返回租户统计", async () => {
    (tenantService.getTenantStatistics as any).mockResolvedValue({ total: 100 });
    const req = mockReq();
    const res = mockRes();
    await getTenantStatistics(req as any, res as any, vi.fn());
    expect(tenantService.getTenantStatistics).toHaveBeenCalled();
    expect(ok).toHaveBeenCalled();
  });

  // ── MS-TOTAL-SAAS-TENANT-ID-TYPE-01：非数字主键不得被 Number() 强转 ──
  // t_tenant.id 是 VARCHAR(36)，真实存量值含 `default` / `F1-TENANT-0001`。
  // 原实现 Number(req.params.id) 使它们变 NaN ⇒ 与 varchar 主键比较时
  // 严格模式抛 Truncated incorrect DOUBLE value ⇒ 500。
  describe("非数字主键（VARCHAR(36)）不得被数值强转", () => {
    const NON_NUMERIC_IDS = ["default", "F1-TENANT-0001", "0f8fad5b-d9cb-469f-a165-70867728950e"];

    it("getTenantDetail - 非数字 id 原样下传", async () => {
      for (const id of NON_NUMERIC_IDS) {
        (tenantService.getTenantDetail as any).mockResolvedValue({ id, companyName: "存量租户" });
        const req = mockReq({ params: { id } });
        const res = mockRes();
        await getTenantDetail(req as any, res as any, vi.fn());
        expect(tenantService.getTenantDetail).toHaveBeenCalledWith(id);
        // 关键反测：绝不能变成 NaN 或数字
        expect(tenantService.getTenantDetail).not.toHaveBeenCalledWith(NaN);
      }
    });

    it("updateTenant - 非数字 id 原样下传且带 auditCtx", async () => {
      for (const id of NON_NUMERIC_IDS) {
        vi.clearAllMocks();
        (tenantService.updateTenant as any).mockResolvedValue({ id });
        const req = mockReq({ params: { id }, body: { status: "DISABLED" } });
        const res = mockRes();
        await updateTenant(req as any, res as any, vi.fn());
        const [passedId, , passedCtx] = (tenantService.updateTenant as any).mock.calls[0];
        expect(passedId).toBe(id);
        expect(passedId).not.toBe(NaN);
        expect(passedCtx).toMatchObject({
          operatorId: 1,
          traceId: expect.any(String),
        });
        // traceId 必须同时出现在响应体（四方一致：响应 ↔ 审计行）
        const payload = (res.json as any).mock.calls[0][0];
        expect(payload.traceId).toBe(passedCtx.traceId);
      }
    });

    it("auditTenant / toggleTenantStatus - 非数字 id 原样下传", async () => {
      for (const id of NON_NUMERIC_IDS) {
        vi.clearAllMocks();
        (tenantService.auditTenant as any).mockResolvedValue({ id });
        const req1 = mockReq({ params: { id }, body: { status: "ACTIVE" } });
        await auditTenant(req1 as any, mockRes() as any, vi.fn());
        expect((tenantService.auditTenant as any).mock.calls[0][0]).toBe(id);

        (tenantService.toggleTenantStatus as any).mockResolvedValue({ id });
        const req2 = mockReq({ params: { id }, body: { status: "DISABLED" } });
        await toggleTenantStatus(req2 as any, mockRes() as any, vi.fn());
        expect((tenantService.toggleTenantStatus as any).mock.calls[0][0]).toBe(id);
      }
    });
  });
});
