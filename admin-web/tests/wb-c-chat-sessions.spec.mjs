/**
 * WORKBENCH-AI-SESSION-ARCHIVE-WIRING-01 · 归档链适配器契约（R2）
 *
 * 判据：本卡的目标是「归档/恢复/软删/撤销删除/重命名真实生效」，所以契约必须断言
 *       端点返回真实成功时适配器给出 ok:true + 真实 action/changed/session state，
 *       而不是上一张卡的「恒 ok:false」诚实失败口径。
 *
 * 手段：node module resolve 钩子把 ../../api/ai 替换成受控假模块（globalThis.__archiveMock），
 *       从而在无浏览器环境下精确驱动 7 条端点的成功/失败返回。
 *
 * 运行（admin-web 目录）：node e2e/prototype12-ai-archive-chain-spec.mjs
 */
import assert from "node:assert/strict";
import { existsSync } from "node:fs";
import { registerHooks } from "node:module";
import { fileURLToPath } from "node:url";
import path from "node:path";

const here = path.dirname(fileURLToPath(import.meta.url));
const SRC = path.join(here, "..", "src");

/** 受控假 API 模块：全部转发到 globalThis.__archiveMock，便于逐例断言入参 */
const FAKE_AI = `data:text/javascript,
const call = (kind, ...args) => globalThis.__archiveMock(kind, ...args);
export const fetchAiSessionArchive = (o) => call("list", o);
export const archiveAiSession = (id) => call("archive", id);
export const restoreAiSession = (id) => call("restore", id);
export const deleteAiSession = (id) => call("delete", id);
export const undeleteAiSession = (id) => call("undelete", id);
export const renameAiSession = (id, title) => call("rename", id, title);
`;

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier.endsWith("/api/ai")) return { url: FAKE_AI, shortCircuit: true, format: "module" };
    if (specifier.endsWith(".vue")) {
      return {
        url: "data:text/javascript,export default{render(){return null}}",
        shortCircuit: true,
        format: "module",
      };
    }
    if (specifier === "element-plus") {
      return {
        url: "data:text/javascript,export const ElMessage={warning(){},success(){},info(){},error(){}};",
        shortCircuit: true,
        format: "module",
      };
    }
    if (specifier.startsWith(".") && !path.extname(specifier)) {
      const candidate = new URL(specifier + ".ts", context.parentURL);
      if (existsSync(fileURLToPath(candidate))) return nextResolve(specifier + ".ts", context);
    }
    return nextResolve(specifier, context);
  },
});

const chat = await import("../src/shared/workbench/wb-chat-sessions.ts");

const calls = [];
function mock(result) {
  calls.length = 0;
  globalThis.__archiveMock = (kind, ...args) => {
    calls.push({ kind, args });
    if (result instanceof Error) return Promise.reject(result);
    return Promise.resolve(result);
  };
}

/** 统一成功响应（AI 底座 7 条端点冻结契约） */
function mutationBody(action, state, extra = {}) {
  return {
    success: true,
    action,
    changed: true,
    idempotent: false,
    session: { sessionId: "sess-1", state, archived: state === "archived", deleted: state === "deleted" },
    ...extra,
  };
}

const results = [];
async function run(name, fn) {
  try {
    const detail = await fn();
    results.push({ name, ok: true });
    console.log(`PASS  ${name}${detail ? `  ← ${detail}` : ""}`);
  } catch (err) {
    results.push({ name, ok: false });
    console.log(`FAIL  ${name}  ← ${err.message}`);
  }
}

// ═══ 一、真实成功路径：五个动作都必须 ok:true + 真实状态回写 ═══

await run("归档成功：POST 返回 success/changed/state=archived ⇒ ok:true + ready", async () => {
  mock(mutationBody("archive", "archived"));
  const res = await chat.archiveChatSession("sess-1");
  assert.equal(res.ok, true, "真实归档成功必须是 ok:true");
  assert.equal(res.state, "ready");
  assert.equal(res.action, "archive");
  assert.equal(res.changed, true);
  assert.equal(res.stateOfSession, "archived");
  assert.match(res.message, /已归档/);
  assert.deepEqual(calls[0], { kind: "archive", args: ["sess-1"] });
  return `${res.message} / changed=${res.changed} / state=${res.stateOfSession}`;
});

await run("恢复成功：POST restore ⇒ ok:true + state=active", async () => {
  mock(mutationBody("restore", "active"));
  const res = await chat.restoreChatSession("sess-1");
  assert.equal(res.ok, true);
  assert.equal(res.action, "restore");
  assert.equal(res.changed, true);
  assert.equal(res.stateOfSession, "active");
  return `${res.message} / state=${res.stateOfSession}`;
});

await run("软删成功：DELETE ⇒ ok:true + state=deleted", async () => {
  mock(mutationBody("delete", "deleted"));
  const res = await chat.deleteChatSession("sess-1");
  assert.equal(res.ok, true);
  assert.equal(res.action, "delete");
  assert.equal(res.changed, true);
  assert.equal(res.stateOfSession, "deleted");
  assert.deepEqual(calls[0], { kind: "delete", args: ["sess-1"] });
  return `${res.message} / state=${res.stateOfSession}`;
});

await run("撤销删除成功：POST undelete ⇒ ok:true + state=active", async () => {
  mock(mutationBody("undelete", "active"));
  const res = await chat.undeleteChatSession("sess-1");
  assert.equal(res.ok, true);
  assert.equal(res.action, "undelete");
  assert.equal(res.changed, true);
  assert.equal(res.stateOfSession, "active");
  return `${res.message} / state=${res.stateOfSession}`;
});

await run("重命名成功：PATCH 传 trim 后标题 ⇒ ok:true + changed", async () => {
  mock(mutationBody("rename", "active", { session: { sessionId: "sess-1", state: "active", title: "新标题" } }));
  const res = await chat.renameChatSession("sess-1", "  新标题  ");
  assert.equal(res.ok, true);
  assert.equal(res.action, "rename");
  assert.equal(res.changed, true);
  assert.deepEqual(calls[0], { kind: "rename", args: ["sess-1", "新标题"] }, "标题必须 trim 后传端点");
  return `${res.message} / 传入标题=新标题`;
});

// ═══ 二、失败必须诚实：不得把失败包装成成功 ═══

await run("HTTP/网络失败 ⇒ ok:false + error（绝不伪成功）", async () => {
  mock(new Error("HTTP 500 会话归档操作失败"));
  const res = await chat.archiveChatSession("sess-1");
  assert.equal(res.ok, false, "失败必须 ok:false");
  assert.equal(res.state, "error");
  assert.match(res.message, /失败/);
  return res.message.slice(0, 60);
});

await run("端点返回 success=false ⇒ ok:false（服务端拒绝不当成功）", async () => {
  mock({ success: false, action: "archive", changed: false, session: { state: "active" } });
  const res = await chat.archiveChatSession("sess-1");
  assert.equal(res.ok, false);
  assert.equal(res.state, "error");
  assert.match(res.message, /未成功/);
  return res.message;
});

await run("动作不符（期望 archive 实得 restore）⇒ ok:false", async () => {
  mock(mutationBody("restore", "active"));
  const res = await chat.archiveChatSession("sess-1");
  assert.equal(res.ok, false);
  assert.match(res.message, /动作不符|未成功/);
  return res.message;
});

await run("幂等重复归档：changed=false idempotent=true ⇒ ok:true 但明说未改变", async () => {
  mock({ success: true, action: "archive", changed: false, idempotent: true, session: { sessionId: "sess-1", state: "archived" } });
  const res = await chat.archiveChatSession("sess-1");
  assert.equal(res.ok, true);
  assert.equal(res.changed, false);
  assert.equal(res.idempotent, true);
  assert.match(res.message, /重复操作/);
  return res.message;
});

await run("入参缺失 fail-closed：空 ID / 空标题 ⇒ ok:false + error 且不调用端点", async () => {
  mock(mutationBody("archive", "archived"));
  const emptyId = await chat.archiveChatSession("");
  assert.equal(emptyId.ok, false);
  assert.equal(emptyId.state, "error");
  const emptyTitle = await chat.renameChatSession("sess-1", "   ");
  assert.equal(emptyTitle.ok, false);
  assert.equal(emptyTitle.state, "error");
  assert.equal(calls.length, 0, "fail-closed 不得发出网络请求");
  return "2 个 fail-closed 且零请求";
});

// ═══ 三、列表真源与过滤 ═══

await run("活跃列表：调 GET 且默认不带 includeDeleted/archived 过滤", async () => {
  mock({ total: 1, items: [{ sessionId: "sess-1", state: "active", messageCount: 2 }] });
  const res = await chat.loadChatSessions();
  assert.equal(res.state, "ready");
  assert.equal(res.sessions.length, 1);
  const opt = calls[0]?.args?.[0] || {};
  assert.equal(opt.includeDeleted, undefined, "默认不得带 includeDeleted");
  assert.equal(opt.archived, undefined, "默认不得带 archived");
  return `1 条 / includeDeleted=${opt.includeDeleted} archived=${opt.archived}`;
});

await run("归档区列表：archived=true", async () => {
  mock({ total: 1, items: [{ sessionId: "sess-1", state: "archived" }] });
  const res = await chat.loadArchivedChatSessions();
  assert.equal(res.state, "ready");
  assert.equal(calls[0].args[0].archived, true);
  assert.equal(res.sessions[0].state, "archived");
  return "archived=true";
});

await run("已删除区列表：includeDeleted=1 拉全量后只保留 state=deleted", async () => {
  mock({
    total: 3,
    items: [
      { sessionId: "a", state: "active" },
      { sessionId: "b", state: "archived" },
      { sessionId: "c", state: "deleted" },
    ],
  });
  const res = await chat.loadDeletedChatSessions();
  assert.equal(res.state, "ready");
  assert.equal(calls[0].args[0].includeDeleted, true);
  assert.equal(res.sessions.length, 1, "已删除区不得混入活跃/归档行");
  assert.equal(res.sessions[0].id, "c");
  assert.match(res.message, /已删除/);
  return `3 条输入 → 1 条已删除`;
});

await run("列表形状异常 ⇒ error（不知道 ≠ 没有）", async () => {
  mock({ total: 1 });
  const res = await chat.loadChatSessions();
  assert.equal(res.state, "error");
  assert.deepEqual(res.sessions, []);
  return res.message;
});

// ═══ 四、UI 结构锚点（动作入口必须真实存在） ═══

await run("UI：归档/恢复/删除/撤销删除/重命名入口齐备", async () => {
  const fs = await import("node:fs");
  const ui = fs.readFileSync(path.join(SRC, "components", "AiChat", "AiSessionList.vue"), "utf8");
  for (const a of ["archive", "restore", "delete", "undelete", "rename"]) {
    assert.ok(ui.includes(`data-a="${a}"`), `缺少 ${a} 动作入口`);
  }
  assert.ok(ui.includes('data-testid="chat-arch-bar"'), "缺少归档区入口");
  assert.ok(ui.includes('data-testid="chat-session-archive-row"'), "缺少归档区行");
  assert.ok(ui.includes('data-testid="chat-del-bar"'), "缺少已删除区入口");
  assert.ok(ui.includes('data-testid="chat-session-deleted-row"'), "缺少已删除区行");
  assert.ok(!ui.includes("ElMessage.success"), "不得弹成功 toast");
  return "5 动作 + 归档区 + 已删除区 + 零成功 toast";
});

const failed = results.filter((r) => !r.ok);
console.log(`\n小结：${results.length - failed.length} passed / ${failed.length} failed`);
if (failed.length) console.log("失败项：\n" + failed.map((r) => `  ✗ ${r.name}`).join("\n"));
process.exitCode = failed.length ? 1 : 0;
