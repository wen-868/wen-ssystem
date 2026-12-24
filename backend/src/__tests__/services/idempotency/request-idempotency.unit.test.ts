/**
 * MS-TOTAL-TRANSACTION-IDEMPOTENCY-01 · 纯函数单测
 * 覆盖：规范化摘要（键序无关/忽略 undefined/数组顺序敏感）、幂等键解析、成功响应判定、action 固定映射。
 */
import { describe, it, expect } from "vitest";
import {
  canonicalizeJson,
  hashRequestPayload,
  hashIdempotencyKeyForLog,
} from "../../../services/idempotency/canonical-json";
import {
  REQUEST_IDEMPOTENCY_ACTIONS,
  REQUEST_IDEMPOTENCY_TTL_DAYS,
  REQUEST_IDEMPOTENCY_STALE_SECONDS,
  IDEMPOTENCY_KEY_MAX_LENGTH,
  parseIdempotencyKey,
  isIdempotentSuccess,
} from "../../../services/idempotency/request-idempotency.service";
import {
  getAmbientTransaction,
  registerAfterAmbientCommit,
  runInAmbientTransaction,
} from "../../../shared/tx-context";

describe("规范化请求体摘要", () => {
  it("对象键顺序无关：摘要一致", () => {
    const a = { b: 1, a: { y: 2, x: 1 } };
    const b = { a: { x: 1, y: 2 }, b: 1 };
    expect(canonicalizeJson(a)).toBe(canonicalizeJson(b));
    expect(hashRequestPayload(a)).toBe(hashRequestPayload(b));
  });

  it("忽略值为 undefined 的对象键；顶层 undefined 与 null 等价为 null", () => {
    expect(hashRequestPayload({ a: 1, b: undefined })).toBe(hashRequestPayload({ a: 1 }));
    expect(canonicalizeJson(undefined)).toBe("null");
    expect(canonicalizeJson(null)).toBe("null");
  });

  it("数组顺序敏感，数组内 undefined 归一为 null", () => {
    expect(hashRequestPayload({ items: [1, 2] })).not.toBe(hashRequestPayload({ items: [2, 1] }));
    expect(canonicalizeJson([1, undefined, 2])).toBe("[1,null,2]");
  });

  it("非有限数字归一为 null；摘要为 64 位小写十六进制", () => {
    expect(canonicalizeJson(Number.NaN)).toBe("null");
    expect(canonicalizeJson(Infinity)).toBe("null");
    const h = hashRequestPayload({ amount: 100 });
    expect(h).toMatch(/^[0-9a-f]{64}$/);
  });

  it("日志用的键摘要是不可逆短摘要，不等于原始键", () => {
    const digest = hashIdempotencyKeyForLog("client-key-123");
    expect(digest).toMatch(/^[0-9a-f]{16}$/);
    expect(digest).not.toContain("client-key-123");
  });
});

describe("X-Idempotency-Key 解析", () => {
  it("未携带（undefined / null）=> absent，保持既有行为", () => {
    expect(parseIdempotencyKey(undefined)).toEqual({ kind: "absent" });
    expect(parseIdempotencyKey(null)).toEqual({ kind: "absent" });
  });

  it("去除首尾空白后合法；128 字符边界合法", () => {
    expect(parseIdempotencyKey("  key-1  ")).toEqual({ kind: "valid", key: "key-1" });
    expect(parseIdempotencyKey("k".repeat(128))).toEqual({ kind: "valid", key: "k".repeat(128) });
  });

  it("全空白 / 超过 128 / 含控制字符 => invalid，不截断不忽略", () => {
    expect(parseIdempotencyKey("   ")).toEqual({ kind: "invalid", reason: "empty" });
    expect(parseIdempotencyKey("")).toEqual({ kind: "invalid", reason: "empty" });
    expect(parseIdempotencyKey("k".repeat(129))).toEqual({ kind: "invalid", reason: "too_long" });
    expect(parseIdempotencyKey("abc\ndef")).toEqual({ kind: "invalid", reason: "control_chars" });
    expect(parseIdempotencyKey("abc\treq")).toEqual({ kind: "invalid", reason: "control_chars" });
    // 逐码点边界：0x00 / 0x1F / 0x7F 拒绝；0x20(空格，trim 后仍合法) 与 0x7E 允许
    expect(parseIdempotencyKey("abc\u0000")).toEqual({ kind: "invalid", reason: "control_chars" });
    expect(parseIdempotencyKey("abc\u001f")).toEqual({ kind: "invalid", reason: "control_chars" });
    expect(parseIdempotencyKey("abc\u007f")).toEqual({ kind: "invalid", reason: "control_chars" });
    expect(parseIdempotencyKey("ab\u007ec")).toEqual({ kind: "valid", key: "ab~c" });
    expect(parseIdempotencyKey("  ab c  ")).toEqual({ kind: "valid", key: "ab c" });
  });
});

describe("环境事务提交后副作用（tx-context）", () => {
  it("事务外注册返回 false；事务内注册收集到 afterCommit；事务结束即失活、回调由提交方在 commit 后执行", async () => {
    expect(registerAfterAmbientCommit(() => undefined)).toBe(false);
    const calls: string[] = [];
    let registered = false;
    const result = await runInAmbientTransaction({} as never, async () => {
      registered = registerAfterAmbientCommit(() => calls.push("after-commit"));
      expect(getAmbientTransaction()).toBeDefined();
      return 42;
    });
    expect(registered).toBe(true);
    expect(result.value).toBe(42);
    expect(result.afterCommit).toHaveLength(1);
    expect(calls).toHaveLength(0); // 事务执行期间不运行
    expect(getAmbientTransaction()).toBeUndefined(); // 结束后已失活
    for (const hook of result.afterCommit) hook();
    expect(calls).toEqual(["after-commit"]);
  });
});

describe("成功响应判定", () => {
  it("HTTP 2xx 且业务包装 code 为 '0' 才算成功", () => {
    expect(isIdempotentSuccess(200, { code: "0", msg: "成功", data: {} })).toBe(true);
    expect(isIdempotentSuccess(200, { ok: true })).toBe(true);
    expect(isIdempotentSuccess(200, { code: "400", msg: "失败" })).toBe(false);
    expect(isIdempotentSuccess(400, { code: "0", msg: "成功" })).toBe(false);
    expect(isIdempotentSuccess(500, null)).toBe(false);
    expect(isIdempotentSuccess(201, { code: "0" })).toBe(true);
  });
});

describe("服务端固定映射与保留期", () => {
  it("7 类操作 action 固定且互不相同", () => {
    const values = Object.values(REQUEST_IDEMPOTENCY_ACTIONS);
    expect(values.length).toBe(7);
    expect(new Set(values).size).toBe(7);
    expect(values.every((v) => v.startsWith("tx."))).toBe(true);
  });

  it("保留期不少于 30 天；键上限 128；僵死阈值 60 秒", () => {
    expect(REQUEST_IDEMPOTENCY_TTL_DAYS).toBeGreaterThanOrEqual(30);
    expect(IDEMPOTENCY_KEY_MAX_LENGTH).toBe(128);
    expect(REQUEST_IDEMPOTENCY_STALE_SECONDS).toBe(60);
  });
});
