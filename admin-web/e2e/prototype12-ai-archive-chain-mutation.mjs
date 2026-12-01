/**
 * WORKBENCH-AI-SESSION-ARCHIVE-WIRING-01 · 归档链 mutation 反测（R2）
 *
 * 5 个致命点，逐条：注入 → 归档链契约必须红（EXIT≠0）→ 按原始字节复原 → SHA256 一致 → 契约复绿（EXIT=0）。
 * 不使用 git checkout/reset/stash；复原用内存中的原始 Buffer + 校验哈希。
 */
import { execFileSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.join(here, "..");
const TARGET = path.join(ROOT, "src", "shared", "workbench", "wb-chat-sessions.ts");
const SPEC = path.join(here, "prototype12-ai-archive-chain-spec.mjs");

const sha256 = (buf) => crypto.createHash("sha256").update(buf).digest("hex");

function runSpec() {
  try {
    execFileSync(process.execPath, [SPEC], { cwd: ROOT, stdio: "pipe", timeout: 120000 });
    return { code: 0 };
  } catch (err) {
    return { code: err.status === null ? 1 : err.status, out: String(err.stdout || "").slice(-1200) };
  }
}

const cases = [
  {
    id: "M1",
    name: "失败伪造成功（去掉 success!==true 判定）",
    from: "  if (r.success !== true) {",
    to: "  if (false) {",
  },
  {
    id: "M2",
    name: "幂等丢失（idempotent 恒 false，重复操作被当成状态变更）",
    from: "  const idempotent = r.idempotent === true;",
    to: "  const idempotent = false;",
  },
  {
    id: "M3",
    name: "动作不符不拦（archive 收到 restore 也当成功）",
    from: "  if (action && action !== expected) {",
    to: "  if (false) {",
  },
  {
    id: "M4",
    name: "已删除区不过滤（活跃/归档行混进已删除区）",
    from: '  const sessions = result.sessions.filter((s) => s.state === "deleted");',
    to: "  const sessions = result.sessions;",
  },
  {
    id: "M5",
    name: "重命名不 trim（空标题绕过 fail-closed 前校验）",
    from: "    return renameAiSession(sessionId, title.trim());",
    to: "    return renameAiSession(sessionId, title);",
  },
];

const base = runSpec();
console.log(`BASE  归档链契约 exit=${base.code}${base.code === 0 ? " OK" : " FAIL"}`);

const rows = [{ id: "BASE", name: "基线绿（归档链契约）", ok: base.code === 0, detail: { exit: base.code } }];
const original = fs.readFileSync(TARGET);
const originalHash = sha256(original);
const text = original.toString("utf8");

for (const c of cases) {
  const filePath = TARGET;
  if (!text.includes(c.from)) {
    rows.push({ id: c.id, name: c.name, ok: false, detail: { error: "注入点不存在，fail-closed" } });
    console.log(`${c.id} 注入点不存在 ${c.name}`);
    continue;
  }
  const mutated = text.replace(c.from, c.to);
  fs.writeFileSync(filePath, mutated, "utf8");
  const red = runSpec();
  let restoredHash = "";
  try {
    fs.writeFileSync(filePath, original);
    restoredHash = sha256(fs.readFileSync(filePath));
  } catch (err) {
    rows.push({ id: c.id, name: c.name, ok: false, detail: { error: `复原失败：${err.message}` } });
    continue;
  }
  const green = runSpec();
  const ok = red.code !== 0 && restoredHash === originalHash && green.code === 0;
  rows.push({
    id: c.id,
    name: c.name,
    ok,
    detail: { redExit: red.code, restoredSha256Matches: restoredHash === originalHash, greenExit: green.code },
  });
  console.log(`${c.id} ${c.name}  red=${red.code} restore=${restoredHash === originalHash ? "SHA_OK" : "SHA_BAD"} green=${green.code}  ${ok ? "OK" : "FAIL"}`);
}

const allOk = rows.every((r) => r.ok);
const out = {
  task: "WORKBENCH-AI-SESSION-ARCHIVE-WIRING-01",
  kind: "archive-chain-mutation-countertest",
  target: "admin-web/src/shared/workbench/wb-chat-sessions.ts",
  originalSha256: originalHash,
  allOk,
  cases: rows,
};
console.log(JSON.stringify(out, null, 2));
process.exitCode = allOk ? 0 : 1;
