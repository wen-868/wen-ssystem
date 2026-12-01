/**
 * WORKBENCH-PROTOTYPE-12-AI-SESSION-ARCHIVE-WIRING-01 · AI 会话管理适配器 + 会话列表 UI 断言用例
 *
 * 判据（AI-SESSION-ARCHIVE-WIRING-01 卡面）：
 *   ① 历史会话列表必须来自底座真实端点 `GET /api/admin/session-archive`（解析器可单测），
 *      形状异常 ⇒ error（不知道 ≠ 没有），真实空列表 ⇒ ready + 空数组；
 *   ② 底座没有归档/删除/恢复/重命名/ undelete 端点 ⇒ 这五类动作恒 ok:false（绝不伪成功）；
 *   ③ UI（AiSessionList.vue）历史行来自适配器，可点开（emit open-conversation）；
 *   ④ UI 不得出现成功 toast / 假「已归档」；数据必须经 wb-chat-sessions 适配器；
 *   ⑤ 新对话立即有会话 ID（createAiConversationId + emit conversation），会话 ID 在面板回显。
 *
 * 运行（admin-web 目录）：node e2e/prototype12-ai-archive-wiring-spec.mjs
 * 说明：沿用 Node 原生 TS 剥离 + 模块钩子方案，不依赖 vitest/esbuild。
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

// ═══ 一、session-archive 解析（真实端点载荷形状）═══

await run("解析器：真实归档载荷 ⇒ ready + 逐条会话（标题取首条用户消息、按 sessionId 去重）", () => {
  const payload = {
    total: 3,
    items: [
      {
        sessionId: "sess_a",
        messageCount: 2,
        endedAt: "2026-12-01T03:00:00.000Z",
        messagesJson: [
          { role: "user", content: "帮我查一下库存" },
          { role: "assistant", content: "查询到 2 条结果" },
        ],
      },
      { sessionId: "sess_a", messageCount: 2, messagesJson: [] }, // 重复 sessionId ⇒ 去重
      { sessionId: "sess_b", messageCount: 1, createdAt: "2026-11-30T10:00:00.000Z", messagesJson: null },
    ],
  };
  const res = chat.parseChatSessionArchive(payload);
  assert.equal(res.state, "ready");
  assert.equal(res.sessions.length, 2, "重复 sessionId 未去重");
  assert.equal(res.sessions[0].title, "帮我查一下库存");
  assert.equal(res.sessions[0].conversationId, "sess_a");
  assert.equal(res.sessions[0].live, false);
  assert.equal(res.sessions[1].conversationId, "sess_b");
  assert.match(res.message, /2 个会话/);
  return `${res.sessions.length} 条 / ${res.sessions[0].title}`;
});

await run("解析器：形状异常 ⇒ error（不知道 ≠ 没有，绝不返回空数组冒充）", () => {
  for (const bad of [null, [], "x", { items: "no" }, { items: null }]) {
    const res = chat.parseChatSessionArchive(bad);
    assert.equal(res.state, "error", `形状 ${JSON.stringify(bad)} 必须 error`);
    assert.equal(res.sessions.length, 0);
  }
  return "5 种异常形状全部 error";
});

await run("解析器：真实空列表 ⇒ ready + 空数组（业务空态，不是错误）", () => {
  const res = chat.parseChatSessionArchive({ total: 0, items: [] });
  assert.equal(res.state, "ready");
  assert.deepEqual(res.sessions, []);
  assert.match(res.message, /暂无会话/);
  return res.message;
});

// ═══ 二、适配器：历史列表走真实端点（无服务端时如实 error，不静默）═══

await run("loadChatSessions：真实端点不可达 ⇒ error + 原因（绝不静默返回空列表）", async () => {
  const res = await chat.loadChatSessions({ limit: 5 });
  assert.equal(res.state, "error", `无服务端时必须 error，实际 ${res.state}`);
  assert.match(res.message, /历史会话加载失败/);
  return res.message.slice(0, 80);
});

await run("归档区列表：archived=true 调用真实归档端点", async () => {
  const res = await chat.loadArchivedChatSessions();
  assert.ok(res.state === "ready" || res.state === "error", `归档区必须 ready 或 error，实际 ${res.state}`);
  assert.ok(Array.isArray(res.sessions));
  return res.message;
});

// ═══ 三、适配器：管理动作（恒 ok:false，不做本地伪成功）═══

await run("归档动作：ok:false + 非 ready（绝不返回 ok:true 冒充归档成功）", async () => {
  const res = await chat.archiveChatSession("sess-1");
  assert.equal(res.ok, false, "无端点时 ok 必须为 false");
  assert.equal(res.state, "error", "归档动作必须 error 而非 ready");
  return res.message;
});

await run("删除 / 恢复 / 恢复删除 / 重命名动作：全部诚实失败（含入参缺失的 fail-closed）", async () => {
  const del = await chat.deleteChatSession("sess-1");
  assert.equal(del.ok, false);
  const restore = await chat.restoreChatSession("sess-1");
  assert.equal(restore.ok, false);
  const undelete = await chat.undeleteChatSession("sess-1");
  assert.equal(undelete.ok, false);
  const rename = await chat.renameChatSession("sess-1", "新标题");
  assert.equal(rename.ok, false);
  // fail-closed：空 ID / 空标题 ⇒ error 且 ok:false（不是抛错、更不是成功）
  const emptyId = await chat.archiveChatSession("");
  assert.equal(emptyId.ok, false);
  assert.equal(emptyId.state, "error");
  const emptyTitle = await chat.renameChatSession("sess-1", "   ");
  assert.equal(emptyTitle.ok, false);
  assert.equal(emptyTitle.state, "error");
  return "5 动作 ok=false + 2 fail-closed";
});

await run("守恒：适配器当前不存在任何可达的成功分支（全部 mutation 恒 ok:false）", async () => {
  const calls = await Promise.all([
    chat.archiveChatSession("s1"),
    chat.deleteChatSession("s1"),
    chat.restoreChatSession("s1"),
    chat.undeleteChatSession("s1"),
    chat.renameChatSession("s1", "t"),
  ]);
  assert.ok(calls.every((res) => res.ok === false), "任一 ok:true 即为伪成功（红线）");
  assert.ok(calls.every((res) => res.state !== "ready"), "管理动作不得宣称 ready");
  return `${calls.length} 个动作全部 ok:false`;
});

// ═══ 四、UI 结构：真实历史行 + 归档区可点开 + 双重重试入口 ═══

await run("会话列表 UI：历史行来自适配器（可点开）+ 归档区未生效回执 + 双重重试入口", () => {
  const ui = read("components/AiChat/AiSessionList.vue");
  assert.ok(ui.includes('data-testid="chat-session-history-row"'), "缺少真实历史会话行锚点");
  assert.ok(/emit\(["']open-conversation["']/.test(ui), "历史行未派发打开会话事件（点不开=假列表）");
  assert.ok(ui.includes("chat-session-pending-retry"), "缺少列表级重试入口");
  assert.ok(ui.includes("chat-session-action-retry"), "缺少动作级重试入口（归档/删除未生效后可重试）");
  assert.ok(ui.includes("未生效："), "动作失败回执必须明说「未生效」，不得静默");
  assert.ok(ui.includes('data-testid="chat-arch-bar"'), "缺少归档区 bar（原型 L2213 结构锚点）");
  return "历史行 + 打开事件 + 2 处重试 + 未生效回执 + 归档区 bar";
});

await run("会话列表 UI 红线：无成功 toast / 无假「已归档成功」/ 不冒用登录会话端点", () => {
  const ui = read("components/AiChat/AiSessionList.vue");
  const code = ui.replace(/<!--[\s\S]*?-->/g, "").replace(/\/\*[\s\S]*?\*\//g, "");
  assert.ok(!code.includes("ElMessage.success"), "会话管理不得弹成功 toast（端点不存在）");
  assert.ok(!/已归档成功/.test(code), "不得出现假「已归档成功」成功文案（伪成功红线）");
  assert.ok(!code.includes("getUserSessions"), "不得冒用登录会话端点冒充 AI 会话");
  assert.ok(ui.includes("wb-chat-sessions"), "数据必须来自 wb-chat-sessions 适配器");
  assert.ok(ui.includes('data-a="archive"') && ui.includes('data-a="delete"'), "更多菜单应保留原型 data-a 锚点（archive/delete）");
  return "零成功 toast / 零伪「已归档成功」/ 零冒用 + 适配器数据源 + arch/del 锚点";
});

await run("重复会话条已移除；新对话仍复用 clearChat，故障锚点未回退", () => {
  const panel = read("components/workbench/AiChatPanel.vue");
  assert.ok(!panel.includes("AiSessionList"), "重复会话列表仍装配进 AiChatPanel");
  assert.ok(!panel.includes("acp-sess-bar"), "重复会话管理条仍存在");
  assert.ok(!panel.includes("chat-sessions-toggle"), "重复会话列表开关仍存在");
  assert.ok(panel.includes("clearChat"), "新对话必须复用面板真实 clearChat（不另起会话实现）");
  assert.ok(panel.includes("切换人工操作台"), "故障横幅回人工入口丢失");
  assert.ok(panel.includes('role="alert"'), "故障 alert 语义丢失");
  assert.ok(!panel.includes("sendChatMessage("), "主交互面不得直接调用对话接口（单一实现约束）");
  assert.ok(!panel.includes("confirmAiOperation("), "面板不得新增写动作确认链调用");
  return "重复条清零 + 真实新对话 + 故障/单一实现锚点齐全";
});

await run("新对话立即有会话 ID 且在面板回显；联系人 + 号按页签真实新增员工或新会话", () => {
  const side = read("components/AiChat/AiSidePanel.vue");
  const subnav = read("layouts/WorkbenchSubnav.vue");
  const api = read("api/ai.ts");
  assert.ok(side.includes("createAiConversationId") && side.includes('emit("conversation"'), "侧栏新对话未生成/上报会话 ID");
  const clearBlock = side.slice(side.indexOf("function clearChat"), side.indexOf("async function loadConversation"));
  assert.ok(clearBlock.includes("createAiConversationId"), "clearChat 未生成新会话 ID");
  assert.ok(side.includes('data-testid="chat-session-id"'), "会话 ID 未在面板回显（卡面要求：新对话立即回显会话 ID）");
  assert.ok(side.includes("会话 ${conversationId}"), "会话 ID 回显文案缺失");
  assert.ok(subnav.includes("handlePlusAction"), "联系人栏 + 号缺少动作分发");
  assert.ok(subnav.includes('sideTab.value === "员工"'), "员工页签 + 号未进入新增员工分支");
  assert.ok(subnav.includes("createAiEmployee"), "新增员工未调用真实 API");
  const employeeApi = api.slice(
    api.indexOf("export async function createAiEmployee"),
    api.indexOf("export interface AiToolInfo"),
  );
  assert.ok(employeeApi.includes("/api/ai/employees") && employeeApi.includes('method: "POST"'), "缺少 POST /api/ai/employees 真源");
  return "新对话 ID + 回显 + 员工创建真实端点 + 对话新会话分支";
});

const failed = results.filter((r) => !r.ok);
console.log(`\n小结：${results.length - failed.length} passed / ${failed.length} failed`);
if (failed.length) {
  console.log("失败项：");
  for (const f of failed) console.log(`  ✗ ${f.name}`);
}
process.exitCode = failed.length === 0 ? 0 : 1;
