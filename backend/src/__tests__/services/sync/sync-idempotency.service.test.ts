/**
 * 同步幂等记录服务单元测试（模拟 t_sync_idempotency 的内存表）
 * 覆盖：首次执行 / 同体重放 / 同键不同体冲突 / 并发只执行一路 / 失败释放可重试 / 僵死 PROCESSING 接管 / 规范化摘要
 */
import { describe, it, expect, vi, beforeEach } from "vitest";

const mocks = vi.hoisted(() => ({
  queryWithTenant: vi.fn(),
  queryOneWithTenant: vi.fn(),
}));

vi.mock("../../../shared/db", () => ({
  query: vi.fn(),
  queryOne: vi.fn(),
  queryWithTenant: mocks.queryWithTenant,
  queryOneWithTenant: mocks.queryOneWithTenant,
  transaction: vi.fn(),
}));

import {
  canonicalSyncJson,
  executeSyncIdempotent,
  hashSyncPayload,
  SyncIdempotencyError,
} from "../../../services/sync/sync-idempotency.service";

interface IdemRow {
  id: number;
  tenant: string;
  action: string;
  key: string;
  hash: string;
  status: "PROCESSING" | "SUCCEEDED" | "FAILED";
  response: string | null;
  updatedAt: number;
}

let rows: Map<string, IdemRow>;
let seq: number;

function k(tenant: string, action: string, key: string): string {
  return `${tenant}|${action}|${key}`;
}

function installFake() {
  rows = new Map();
  seq = 1;
  mocks.queryWithTenant.mockImplementation(async (sql: string, params: any[]) => {
    const s = String(sql);
    if (s.includes("INSERT INTO t_sync_idempotency")) {
      const [tenant, action, key, hash] = params;
      const id = k(tenant, action, key);
      if (rows.has(id)) {
        throw Object.assign(new Error(`Duplicate entry '${key}' for key 'uk_sync_idempotency'`), {
          code: "ER_DUP_ENTRY",
          errno: 1062,
        });
      }
      rows.set(id, { id: seq++, tenant, action, key, hash, status: "PROCESSING", response: null, updatedAt: Date.now() });
      return [{ insertId: seq - 1, affectedRows: 1 }];
    }
    if (s.includes("UPDATE t_sync_idempotency")) {
      const [responseJson, tenant, action, key] = params;
      const row = rows.get(k(tenant, action, key));
      if (row && row.status === "PROCESSING") {
        row.status = "SUCCEEDED";
        row.response = responseJson;
        row.updatedAt = Date.now();
        return [{ affectedRows: 1 }];
      }
      return [{ affectedRows: 0 }];
    }
    if (s.includes("DELETE FROM t_sync_idempotency")) {
      if (s.includes("status = 'PROCESSING' AND payload_hash = ?")) {
        const [tenant, action, key, hash] = params;
        const id = k(tenant, action, key);
        const row = rows.get(id);
        if (row && row.status === "PROCESSING" && row.hash === hash) {
          rows.delete(id);
          return [{ affectedRows: 1 }];
        }
        return [{ affectedRows: 0 }];
      }
      if (s.includes("status = 'FAILED'")) {
        const [tenant, action, key] = params;
        const id = k(tenant, action, key);
        const row = rows.get(id);
        if (row && row.status === "FAILED") {
          rows.delete(id);
          return [{ affectedRows: 1 }];
        }
        return [{ affectedRows: 0 }];
      }
      if (s.includes("updated_at < DATE_SUB")) {
        const [tenant, action, key, staleSeconds] = params;
        const id = k(tenant, action, key);
        const row = rows.get(id);
        if (row && row.status === "PROCESSING" && Date.now() - row.updatedAt > Number(staleSeconds) * 1000) {
          rows.delete(id);
          return [{ affectedRows: 1 }];
        }
        return [{ affectedRows: 0 }];
      }
      return [{ affectedRows: 0 }];
    }
    return [];
  });
  mocks.queryOneWithTenant.mockImplementation(async (sql: string, params: any[]) => {
    const s = String(sql);
    if (s.includes("FROM t_sync_idempotency")) {
      const [tenant, action, key] = params;
      const row = rows.get(k(tenant, action, key));
      if (!row) return null;
      return {
        id: row.id,
        payloadHash: row.hash,
        status: row.status,
        responseJson: row.response,
        updatedAt: new Date(row.updatedAt),
      };
    }
    return null;
  });
}

beforeEach(() => {
  vi.clearAllMocks();
  installFake();
});

const BASE = {
  tenantId: "tenant-a",
  action: "sale.offline_order",
  idempotencyKey: "KEY-1",
  payloadHash: hashSyncPayload({ a: 1, b: 2 }),
};

describe("同步幂等记录服务", () => {
  it("首次执行成功写入 SUCCEEDED 响应；同键同摘要重放返回首次结果且不再执行", async () => {
    let calls = 0;
    const execute = async () => {
      calls++;
      return { billNo: "XS0001", receivableAmount: 100 };
    };
    const first = await executeSyncIdempotent({ ...BASE, execute });
    expect(first.replayed).toBe(false);
    expect(first.result).toEqual({ billNo: "XS0001", receivableAmount: 100 });
    expect(rows.get(k("tenant-a", "sale.offline_order", "KEY-1"))?.status).toBe("SUCCEEDED");

    const second = await executeSyncIdempotent({ ...BASE, execute });
    expect(second.replayed).toBe(true);
    expect(second.result).toEqual({ billNo: "XS0001", receivableAmount: 100 });
    expect(calls).toBe(1);
  });

  it("同键不同请求摘要 → PAYLOAD_MISMATCH，不覆盖首次结果", async () => {
    await executeSyncIdempotent({ ...BASE, execute: async () => ({ billNo: "XS0001" }) });
    const before = rows.get(k("tenant-a", "sale.offline_order", "KEY-1"))?.response;
    await expect(
      executeSyncIdempotent({
        ...BASE,
        payloadHash: hashSyncPayload({ a: 1, b: 999 }),
        execute: async () => ({ billNo: "XS0002" }),
      })
    ).rejects.toMatchObject({ code: "PAYLOAD_MISMATCH", statusCode: 409 });
    expect(rows.get(k("tenant-a", "sale.offline_order", "KEY-1"))?.response).toBe(before);
  });

  it("执行失败释放 PROCESSING 记录（不存半成品成功），同键可重试成功", async () => {
    await expect(
      executeSyncIdempotent({
        ...BASE,
        execute: async () => {
          throw new Error("库存不足，无法开单");
        },
      })
    ).rejects.toThrow("库存不足");
    expect(rows.has(k("tenant-a", "sale.offline_order", "KEY-1"))).toBe(false);

    const retry = await executeSyncIdempotent({
      ...BASE,
      execute: async () => ({ billNo: "XS0003" }),
    });
    expect(retry.replayed).toBe(false);
    expect(retry.result).toEqual({ billNo: "XS0003" });
  });

  it("并发重复请求：仅一路执行，另一路等待并重放同一结果", async () => {
    let calls = 0;
    let release!: () => void;
    const gate = new Promise<void>((resolve) => {
      release = resolve;
    });
    const execute = async () => {
      calls++;
      await gate;
      return { billNo: "XS0004", receivableAmount: 200 };
    };
    const p1 = executeSyncIdempotent({ ...BASE, execute, waitMs: 2, waitAttempts: 200 });
    // 等到第一路已插入 PROCESSING 记录
    for (let i = 0; i < 50; i++) {
      if (rows.has(k("tenant-a", "sale.offline_order", "KEY-1"))) break;
      await new Promise((r) => setTimeout(r, 1));
    }
    expect(rows.get(k("tenant-a", "sale.offline_order", "KEY-1"))?.status).toBe("PROCESSING");
    const p2 = executeSyncIdempotent({ ...BASE, execute, waitMs: 2, waitAttempts: 200 });
    await new Promise((r) => setTimeout(r, 10));
    release();
    const [r1, r2] = await Promise.all([p1, p2]);
    expect(calls).toBe(1);
    expect([r1.replayed, r2.replayed].sort()).toEqual([false, true]);
    expect(r1.result).toEqual(r2.result);
  });

  it("僵死 PROCESSING 超过 staleSeconds 可被接管并重新执行", async () => {
    // 预置一条陈旧 PROCESSING 记录（模拟上一执行进程崩溃）
    const id = k("tenant-a", "sale.offline_order", "KEY-STALE");
    rows.set(id, {
      id: 99,
      tenant: "tenant-a",
      action: "sale.offline_order",
      key: "KEY-STALE",
      hash: BASE.payloadHash,
      status: "PROCESSING",
      response: null,
      updatedAt: Date.now() - 10_000,
    });
    let calls = 0;
    const res = await executeSyncIdempotent({
      ...BASE,
      idempotencyKey: "KEY-STALE",
      execute: async () => {
        calls++;
        return { billNo: "XS0005" };
      },
      waitAttempts: 2,
      waitMs: 1,
      staleSeconds: 1,
    });
    expect(calls).toBe(1);
    expect(res.replayed).toBe(false);
    expect(rows.get(id)?.status).toBe("SUCCEEDED");
  });

  it("等待超时且记录未僵死 → SYNC_IN_PROGRESS（409），不执行第二路", async () => {
    const id = k("tenant-a", "sale.offline_order", "KEY-WAIT");
    rows.set(id, {
      id: 100,
      tenant: "tenant-a",
      action: "sale.offline_order",
      key: "KEY-WAIT",
      hash: BASE.payloadHash,
      status: "PROCESSING",
      response: null,
      updatedAt: Date.now(),
    });
    let calls = 0;
    await expect(
      executeSyncIdempotent({
        ...BASE,
        idempotencyKey: "KEY-WAIT",
        execute: async () => {
          calls++;
          return { billNo: "XS0006" };
        },
        waitAttempts: 2,
        waitMs: 1,
        staleSeconds: 60,
      })
    ).rejects.toMatchObject({ code: "SYNC_IN_PROGRESS", statusCode: 409 });
    expect(calls).toBe(0);
    // 原记录保持 PROCESSING，不被覆盖
    expect(rows.get(id)?.status).toBe("PROCESSING");
  });

  it("canonicalSyncJson 与 hashSyncPayload 对键顺序不敏感、对值敏感", () => {
    expect(canonicalSyncJson({ b: 2, a: 1, u: undefined })).toBe(canonicalSyncJson({ a: 1, b: 2 }));
    expect(hashSyncPayload({ a: 1, b: 2 })).toBe(hashSyncPayload({ b: 2, a: 1 }));
    expect(hashSyncPayload({ a: 1, b: 2 })).not.toBe(hashSyncPayload({ a: 1, b: 3 }));
    expect(hashSyncPayload({ a: 1 })).toMatch(/^[0-9a-f]{64}$/);
    expect(new SyncIdempotencyError("X", "msg", 409).code).toBe("X");
  });
});
