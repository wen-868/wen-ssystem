/**
 * 请求体规范化与摘要（MS-TOTAL-TRANSACTION-IDEMPOTENCY-01）
 *
 * 口径与 217 离线同步的 canonicalSyncJson / hashSyncPayload 一致：
 *  - 对象键排序，摘要与键顺序无关；
 *  - 对象中值为 undefined 的键忽略（顶层 undefined 归一为 null）；
 *  - 数组保持顺序，元素 undefined 归一为 null；
 *  - 仅对传入的请求体做摘要，不掺入时间、traceId、认证信息等请求外因素。
 */
import { createHash } from "node:crypto";

export function canonicalizeJson(value: unknown): string {
  if (value === null) return "null";
  if (value === undefined) return "null";
  if (typeof value === "number") return Number.isFinite(value) ? JSON.stringify(value) : "null";
  if (typeof value === "string" || typeof value === "boolean") return JSON.stringify(value);
  if (Array.isArray(value)) return "[" + value.map((v) => canonicalizeJson(v)).join(",") + "]";
  if (typeof value === "object") {
    const obj = value as Record<string, unknown>;
    const keys = Object.keys(obj)
      .filter((k) => obj[k] !== undefined)
      .sort();
    return "{" + keys.map((k) => JSON.stringify(k) + ":" + canonicalizeJson(obj[k])).join(",") + "}";
  }
  return "null";
}

export function sha256Hex(text: string): string {
  return createHash("sha256").update(text).digest("hex");
}

/** 规范化请求体 SHA-256（64 位小写十六进制） */
export function hashRequestPayload(payload: unknown): string {
  return sha256Hex(canonicalizeJson(payload));
}

/** 幂等键的不可逆短摘要，仅用于结构化日志（日志不落客户端原始键） */
export function hashIdempotencyKeyForLog(idempotencyKey: string): string {
  return sha256Hex(idempotencyKey).slice(0, 16);
}
