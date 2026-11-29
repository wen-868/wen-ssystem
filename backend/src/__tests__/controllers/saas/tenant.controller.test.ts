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
    expect(tenantService.getTenantDetail).toHaveBeenCalledWith(999);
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
    expect(tenantService.updateTenant).toHaveBeenCalledWith(
      1,
      expect.objectContaining({
        companyName: "更新公司",
      }),
      // TOTAL-TENANT-TOGGLE-AUDIT-TRAIL-01-F1：真实链控制器追加注入 auditCtx
      expect.objectContaining({
        operatorId: expect.any(Number),
        operatorName: expect.any(String),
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
    expect(tenantService.auditTenant).toHaveBeenCalledWith(1, { status: "ACTIVE", remark: "通过" });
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
    expect(tenantService.toggleTenantStatus).toHaveBeenCalledWith(1, "DISABLED");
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
});
