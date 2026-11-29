/**
 * MS-WB-CONVERSATION-PROJECT-02 契约测试
 *
 * 覆盖卡面 §三.1-4/6 核心契约（纯函数 + 适配器 fail-closed + UI 锚点）：
 *  - 会话列表真实契约解析、空态、非契约形态 fail-closed
 *  - 归档/恢复/删除/重命名/绑定/成员 全部失败路径 ok:false，不伪本地成功
 *  - 删除缺 confirm fail-closed；归档写入拒绝错误码透传
 *  - 项目绑定 projectId 编码/解码与 fail-closed
 *  - UI 关键锚点：成员/角色/项目绑定/删除二次确认/重试/未生效
 *
 * 运行：node tests/ms-wb-conversation-project-02.spec.mjs
 */
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { registerHooks } from "node:module";
import { fileURLToPath } from "node:url";
import path from "node:path";

const here = path.dirname(fileURLToPath(import.meta.url));
const SRC = path.join(here, "..", "src");
registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier.endsWith(".vue"))
      return { url: "data:text/javascript,export default{}", shortCircuit: true, format: "module" };
    if (specifier === "element-plus")
      return { url: "data:text/javascript,export const ElMessage={};", shortCircuit: true, format: "module" };
    if (specifier.startsWith(".") && !path.extname(specifier)) {
      const candidate = new URL(specifier + ".ts", context.parentURL);
      if (existsSync(fileURLToPath(candidate))) return nextResolve(specifier + ".ts", context);
    }
    return nextResolve(specifier, context);
  },
});

const s = await import("../src/shared/workbench/wb-chat-sessions.ts");
const read = (rel) => readFileSync(path.join(SRC, rel), "utf8");

let pass = 0;
let fail = 0;
function ok(cond, name) {
  if (cond) { pass++; console.log(`PASS  ${name}`); }
  else { fail++; console.log(`FAIL  ${name}`); }
}
async function aok(name, fn) {
  try { await fn(); pass++; console.log(`PASS  ${name}`); }
  catch (e) { fail++; console.log(`FAIL  ${name}  ← ${e.message}`); }
}

const dead = (status = 500, body = {}) => ({
  baseUrl: "http://fake", token: "t",
  fetch: async () => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } }),
});
const unreachable = { baseUrl: "http://127.0.0.1:1", token: "t", fetch: async () => { throw new Error("ECONNREFUSED"); } };

// §1 列表/详情解析契约
ok(s.parseSessionListPayload({ sessions: [{ sessionId: "s1", title: "A", projectId: "doc:1", archived: false, membersCount: 1, role: "owner", updatedAt: "2026-01-01T00:00:00Z" }], nextCursor: null }).state === "ready", "list-parse-ready");
ok(s.parseSessionListPayload(null).state !== "ready", "list-parse-null-failclosed");
ok(s.parseSessionListPayload({ sessions: "x" }).state !== "ready", "list-parse-shape-failclosed");
ok(s.parseSessionDetailPayload({ sessionId: "s1", title: "t", projectId: "doc:1", archived: false, members: [{ employee_id: "u1", role: "owner", joinedAt: "2026-01-01", joinedBy: "u1" }], roles: { u1: "owner" }, tenantId: "t1", createdBy: "u1", updatedAt: "2026-01-01" })?.sessionId === "s1", "detail-parse-ready");
ok(s.parseSessionDetailPayload({}) === null, "detail-parse-empty-failclosed");

// §1/5 失败保留错误+重试（不伪成功）
await aok("create-network-fail-no-fake", async () => {
  const r = await s.createChatSession({ title: "x", projectId: "doc:1" }, unreachable);
  assert.equal(r.ok, false); assert.equal(r.session, null);
});
await aok("rename-network-fail-no-fake", async () => { const r = await s.renameChatSession("s1", "n", unreachable); assert.equal(r.ok, false); });
await aok("archive-network-fail-no-fake", async () => { const r = await s.archiveChatSession("s1", unreachable); assert.equal(r.ok, false); });
await aok("restore-network-fail-no-fake", async () => { const r = await s.restoreChatSession("s1", unreachable); assert.equal(r.ok, false); });
await aok("delete-network-fail-no-fake", async () => { const r = await s.deleteChatSession("s1", { ...unreachable, confirm: true }); assert.equal(r.ok, false); });
await aok("bind-network-fail-no-fake", async () => { const r = await s.bindChatSessionProject("s1", "doc:1", unreachable); assert.equal(r.ok, false); });
await aok("add-member-network-fail-no-fake", async () => { const r = await s.addChatSessionMember("s1", "e1", "member", unreachable); assert.equal(r.ok, false); });
await aok("remove-member-network-fail-no-fake", async () => { const r = await s.removeChatSessionMember("s1", "e1", unreachable); assert.equal(r.ok, false); });

// §1/4 删除二次确认 fail-closed
await aok("delete-no-confirm-failclosed", async () => {
  let called = 0;
  const r = await s.deleteChatSession("s1", { baseUrl: "http://fake", token: "t", fetch: async () => { called++; return new Response("{}"); } });
  assert.equal(r.ok, false); assert.equal(r.code, "INVALID_REQUEST"); assert.equal(called, 0);
});

// §1 归档后写入拒绝透传（服务端 ARCHIVED_WRITE_DENIED）
await aok("archived-write-denied-passthrough", async () => {
  const r = await s.renameChatSession("s1", "n", dead(409, { success: false, error: { code: "ARCHIVED_WRITE_DENIED", message: "会话已归档，暂不可修改", traceId: "tr" } }));
  assert.equal(r.ok, false); assert.equal(r.code, "ARCHIVED_WRITE_DENIED");
});

// §2 项目绑定编码
ok(s.buildProjectId("doc", "PO-1") === "doc:PO-1", "project-build-doc");
ok(s.buildProjectId("customer", "C9") === "customer:C9", "project-build-customer");
ok(s.buildProjectId("task", "T9") === "task:T9", "project-build-task");
ok(s.buildProjectId("doc", "") === null, "project-build-empty-failclosed");
ok(s.describeProjectId("doc:PO-1").kindLabel === "单据", "project-describe-doc");
ok(s.describeProjectId("unknown:X").kindLabel === "unknown", "project-describe-unknown-honest");

// §3 成员角色显示/权限差异由服务端 roles 驱动（UI 锚点）
const ui = read("components/AiChat/AiSessionList.vue");
ok(ui.includes("session-member-row"), "ui-member-row");
ok(ui.includes("data-role"), "ui-role-badge");
ok(ui.includes("member-add"), "ui-member-add");
ok(ui.includes("session-project-bind"), "ui-project-bind");
ok(ui.includes("session-delete-dialog"), "ui-delete-confirm-dialog");
ok(ui.includes("未生效："), "ui-failure-feedback");
ok(!/ElMessage\.success/.test(ui.replace(/<!--[\s\S]*?-->/g, "").replace(/\/\*[\s\S]*?\*\//g, "")), "ui-no-fake-success-toast");
ok(!/归档成功|删除成功|恢复成功|重命名成功/.test(ui.replace(/<!--[\s\S]*?-->/g, "").replace(/\/\*[\s\S]*?\*\//g, "")), "ui-no-fake-success-text");
ok(!ui.includes("伪造成员"), "ui-no-fake-member-name");
ok(!ui.includes("getUserSessions"), "ui-no-login-session-misuse");

console.log(`\n小结：${pass} passed / ${fail} failed`);
if (fail) process.exitCode = 1;
