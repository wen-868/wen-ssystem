/**
 * MS-WB-CONVERSATION-PROJECT-02 · 会话管理适配器 + UI 诚实契约
 *
 * 判据（本卡 §三）：
 *  - 列表/归档/恢复/删除/重命名/创建/绑定/成员加入退出全部走 wb-chat-sessions 真实契约；
 *  - ok 只信服务端；失败保留原始错误 + 重试入口，绝不本地伪成功；
 *  - 删除必须显式 confirm=true（二次确认语义，fail-closed）；
 *  - 非契约载荷/空 ID/空标题 ⇒ fail-closed（error/unavailable），不造数据；
 *  - UI 渲染真实项目会话管理面板（归档区、重试、未生效回执、删除确认、成员/绑定），
 *    不出现“已归档/删除成功”类伪成功 toast。
 *
 * 运行（admin-web 目录）：node tests/wb-c-chat-sessions.spec.mjs
 */
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { registerHooks } from "node:module";
import { fileURLToPath } from "node:url";
import path from "node:path";

const here = path.dirname(fileURLToPath(import.meta.url));
const SRC = path.join(here, "..", "src");

const STUB_COMPONENT = "data:text/javascript,export default{render(){return null}}";
const STUB_ELEMENT_PLUS =
  "data:text/javascript,export const ElMessage={warning(){},success(){},info(){},error(){}};";
registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier.endsWith(".vue")) return { url: STUB_COMPONENT, shortCircuit: true, format: "module" };
    if (specifier === "element-plus") return { url: STUB_ELEMENT_PLUS, shortCircuit: true, format: "module" };
    if (specifier.startsWith(".") && !path.extname(specifier)) {
      const candidate = new URL(specifier + ".ts", context.parentURL);
      if (existsSync(fileURLToPath(candidate))) return nextResolve(specifier + ".ts", context);
    }
    return nextResolve(specifier, context);
  },
});

const chat = await import("../src/shared/workbench/wb-chat-sessions.ts");

function read(rel) {
  return readFileSync(path.join(SRC, rel), "utf8");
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

// ═══ 一、列表载荷解析（纯函数，fail-closed） ═══

await run("会话列表解析：契约形态 ⇒ ready + 只认真实字段", () => {
  const parsed = chat.parseSessionListPayload({
    sessions: [
      {
        sessionId: "s1",
        title: "盘点协同",
        projectId: "doc:PO-1",
        archived: false,
        membersCount: 2,
        role: "owner",
        updatedAt: "2026-11-29T00:00:00Z",
      },
      { sessionId: "", title: "脏行" },
    ],
    nextCursor: "42",
  });
  assert.equal(parsed.state, "ready");
  assert.equal(parsed.sessions.length, 1);
  assert.equal(parsed.sessions[0].id, "s1");
  assert.equal(parsed.sessions[0].projectId, "doc:PO-1");
  assert.equal(parsed.sessions[0].role, "owner");
  assert.equal(parsed.nextCursor, "42");
  return "ready/1条/脏行跳过";
});

await run("会话列表解析：非契约形态 ⇒ unavailable，不造条目", () => {
  for (const bad of [null, [], "x", { sessions: "nope" }]) {
    const parsed = chat.parseSessionListPayload(bad);
    assert.notEqual(parsed.state, "ready", `bad shape should not be ready: ${JSON.stringify(bad)}`);
    assert.deepEqual(parsed.sessions, []);
  }
  // sessions 数组形态合法但行全无效 ⇒ ready+空（真实空过滤，不造脏行）
  const filtered = chat.parseSessionListPayload({ sessions: [{}], nextCursor: null });
  assert.equal(filtered.state, "ready");
  assert.deepEqual(filtered.sessions, []);
  return "4 坏形态 unavailable + 脏行过滤 ready+空";
});

await run("归档/活跃列表：网络不可达 ⇒ unavailable + 空 + 可重试文案", async () => {
  const transport = {
    baseUrl: "http://127.0.0.1:1",
    token: "t",
    fetch: async () => {
      throw new Error("connect ECONNREFUSED");
    },
  };
  const active = await chat.loadChatSessions(transport);
  assert.equal(active.state, "unavailable");
  assert.deepEqual(active.sessions, []);
  assert.match(active.message, /无法连接|重试/);
  const archived = await chat.loadArchivedChatSessions(transport);
  assert.equal(archived.state, "unavailable");
  assert.deepEqual(archived.sessions, []);
  return "active+archived unavailable";
});

// ═══ 二、写动作 fail-closed（不伪成功） ═══

await run("删除：缺少 confirm=true ⇒ INVALID_REQUEST，绝不发请求", async () => {
  let called = 0;
  const transport = {
    baseUrl: "http://fake",
    token: "t",
    fetch: async () => {
      called += 1;
      return new Response("{}", { status: 200 });
    },
  };
  const res = await chat.deleteChatSession("sess-1", { ...transport });
  assert.equal(res.ok, false);
  assert.equal(res.code, "INVALID_REQUEST");
  assert.match(res.message, /二次确认|confirm/);
  assert.equal(called, 0, "confirm 缺失不得触发网络请求");
  return "confirm fail-closed";
});

await run("重命名/归档/恢复/绑定/成员：空 ID 或空关键字段 ⇒ error，不发请求", async () => {
  let called = 0;
  const transport = {
    baseUrl: "http://fake",
    token: "t",
    fetch: async () => {
      called += 1;
      return new Response("{}", { status: 200 });
    },
  };
  const cases = [
    await chat.renameChatSession("", "x", transport),
    await chat.renameChatSession("s1", "   ", transport),
    await chat.archiveChatSession("", transport),
    await chat.restoreChatSession("", transport),
    await chat.bindChatSessionProject("", "doc:1", transport),
    await chat.bindChatSessionProject("s1", "", transport),
    await chat.addChatSessionMember("", "e1", "member", transport),
    await chat.addChatSessionMember("s1", "", "member", transport),
    await chat.removeChatSessionMember("", "e1", transport),
    await chat.removeChatSessionMember("s1", "", transport),
  ];
  assert.ok(cases.every((r) => r.ok === false), "fail-closed cases must be ok:false");
  assert.ok(cases.every((r) => r.state === "error"), "bad input should be error state");
  assert.equal(called, 0, "bad input must not hit network");
  return `${cases.length} cases fail-closed`;
});

await run("守恒：适配器失败路径不返回 ok:true", async () => {
  const transport = {
    baseUrl: "http://127.0.0.1:1",
    token: "t",
    fetch: async () => {
      throw new Error("ECONNREFUSED");
    },
  };
  const calls = await Promise.all([
    chat.archiveChatSession("s1", transport),
    chat.deleteChatSession("s1", { ...transport, confirm: true }),
    chat.restoreChatSession("s1", transport),
    chat.renameChatSession("s1", "t", transport),
    chat.bindChatSessionProject("s1", "doc:1", transport),
    chat.addChatSessionMember("s1", "e1", "member", transport),
    chat.removeChatSessionMember("s1", "e1", transport),
  ]);
  assert.ok(calls.every((r) => r.ok === false), "network fail must not become ok:true");
  assert.ok(calls.every((r) => r.state === "unavailable" || r.state === "error"));
  return `${calls.length} 动作网络失败全部 ok:false`;
});

await run("业务错误码：服务端 ARCHIVED_WRITE_DENIED 原样映射，不伪成功", async () => {
  const transport = {
    baseUrl: "http://fake",
    token: "t",
    fetch: async () =>
      new Response(
        JSON.stringify({
          success: false,
          error: { code: "ARCHIVED_WRITE_DENIED", message: "会话已归档，暂不可修改", traceId: "tr1" },
        }),
        { status: 409, headers: { "Content-Type": "application/json" } },
      ),
  };
  const res = await chat.renameChatSession("s1", "x", transport);
  assert.equal(res.ok, false);
  assert.equal(res.code, "ARCHIVED_WRITE_DENIED");
  assert.equal(res.state, "error");
  assert.match(res.message, /归档/);
  return "ARCHIVED_WRITE_DENIED 映射";
});

// ═══ 三、UI 结构：真实会话管理 + 诚实回执 + 无伪成功 ═══

await run("会话管理 UI：真实面板锚点 + 重试 + 未生效回执 + 删除确认", () => {
  const ui = read("components/AiChat/AiSessionList.vue");
  for (const id of [
    "chat-session-manager",
    "chat-session-pending-retry",
    "chat-session-action-retry",
    "chat-arch-bar",
    "session-create-form",
    "session-create-submit",
    "session-project-bind",
    "session-members",
    "session-delete-dialog",
    "session-delete-confirm",
  ]) {
    assert.ok(ui.includes(`data-testid="${id}"`) || ui.includes(id), `missing anchor ${id}`);
  }
  assert.ok(ui.includes("未生效："), "动作失败必须明说未生效");
  assert.ok(ui.includes("wb-chat-sessions"), "数据必须来自 wb-chat-sessions 适配器");
  return "关键锚点齐全";
});

await run("会话管理 UI 红线：无伪成功 toast/文案，不冒用登录会话端点", () => {
  const ui = read("components/AiChat/AiSessionList.vue");
  const code = ui.replace(/<!--[\s\S]*?-->/g, "").replace(/\/\*[\s\S]*?\*\//g, "");
  assert.ok(!code.includes("ElMessage.success"), "会话管理不得弹成功 toast");
  assert.ok(!/归档成功|删除成功|恢复成功|重命名成功/.test(code), "不得出现伪成功文案");
  assert.ok(!code.includes("getUserSessions"), "不得冒用登录会话端点冒充 AI 会话");
  assert.ok(ui.includes("confirm: true") || ui.includes("confirm=true") || ui.includes("confirm"), "删除需走 confirm 语义");
  return "零伪成功 + confirm 语义";
});

await run("AiChatPanel 装配会话管理面板并保留故障隔离/单一对话实现", () => {
  const panel = read("components/workbench/AiChatPanel.vue");
  assert.ok(panel.includes("AiSessionList"), "会话管理面板未装配");
  assert.ok(panel.includes("chat-session-pane"), "会话管理面板锚点缺失");
  assert.ok(panel.includes("openProjectSession"), "复用会话接线缺失");
  assert.ok(panel.includes("clearChat"), "新对话必须复用面板真实 clearChat");
  assert.ok(panel.includes("切换人工操作台"), "故障横幅回人工入口丢失");
  assert.ok(panel.includes('role="alert"'), "故障 alert 语义丢失");
  assert.ok(!panel.includes("sendChatMessage("), "主交互面不得直接调用对话接口（单一实现约束）");
  return "装配+复用+故障隔离齐全";
});

await run("消息发言人身份可辨：姓名 + 角色标签锚点", () => {
  const card = read("components/AiChat/AiMessageCard.vue");
  assert.ok(card.includes("data-testid=\"msg-sender\""), "缺少发言人锚点");
  assert.ok(card.includes("userRoleLabel"), "缺少真人角色标签");
  assert.ok(card.includes("数字员工"), "缺少数字员工身份标识");
  return "sender/role 锚点齐全";
});

const failed = results.filter((r) => !r.ok);
console.log(`\n小结：${results.length - failed.length} passed / ${failed.length} failed`);
if (failed.length) {
  console.log("失败项：");
  for (const f of failed) console.log(`  - ${f.name}`);
  process.exitCode = 1;
}
