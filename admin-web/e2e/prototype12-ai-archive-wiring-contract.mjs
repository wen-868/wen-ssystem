/**
 * WORKBENCH-PROTOTYPE-12-AI-SESSION-ARCHIVE-WIRING-01 · 卡面 §必做 1–4 的源码契约检查
 *
 * 五类点名契约，任一缺失即退出码 1：
 *   C1 工具时间线零渲染：AiSidePanel 消息流过滤 tool，onToolStart 静默，仅 preview 出卡；
 *   C2 新对话立即回显会话 ID：createAiConversationId + data-testid="chat-session-id"；
 *   C3 历史会话真源：loadChatSessions 调用 fetchAiSessionArchive，解析器 fail-closed；
 *   C4 写操作确认卡保留：onToolResult 在 payload.preview 时 push preview 卡；
 *   C5 管理动作 fail-closed：归档/删除/恢复/重命名恒 ok:false。
 *
 * 运行（admin-web 目录）：node e2e/prototype12-ai-archive-wiring-contract.mjs
 */
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const SRC = path.join(here, "..", "src");
const read = (rel) => readFileSync(path.join(SRC, rel), "utf8");

const side = read("components/AiChat/AiSidePanel.vue");
const sessions = read("shared/workbench/wb-chat-sessions.ts");
const list = read("components/AiChat/AiSessionList.vue");

const checks = [];
const check = (name, fn) => {
  try {
    fn();
    checks.push({ name, ok: true });
    console.log(`PASS  ${name}`);
  } catch (err) {
    checks.push({ name, ok: false });
    console.log(`FAIL  ${name}  ← ${err.message}`);
  }
};

// C1 工具时间线零渲染
check("C1 工具时间线零渲染", () => {
  assert.match(side, /const visibleMessages = computed\(\(\) => messages\.value\.filter\(\(m\) => m\.kind !== "tool"\)\)/, "消息流未过滤 tool");
  assert.match(side, /onToolStart: \(\) => \{[\s\S]{0,120}?静默/, "onToolStart 未静默（工具开始会渲染）");
  assert.match(side, /if \(payload\.preview\)/, "onToolResult 未按 preview 分流");
  assert.ok(!/kind: "tool"/.test(side), "AiSidePanel 仍在生成 tool 消息");
});

// C2 新对话立即回显会话 ID
check("C2 新对话立即回显会话 ID", () => {
  assert.match(side, /createAiConversationId\(\)/, "缺少客户端会话 ID 生成");
  assert.match(side, /data-testid="chat-session-id"/, "缺少会话 ID 回显锚点");
  assert.match(side, /会话 \$\{conversationId\}/, "回显文案缺失");
  const clear = side.slice(side.indexOf("function clearChat"), side.indexOf("async function loadConversation"));
  assert.match(clear, /createAiConversationId\(\)/, "clearChat 未生成新会话 ID");
  assert.match(clear, /emit\("conversation"/, "clearChat 未上报新会话 ID");
});

// C3 历史会话真源 session-archive
check("C3 历史会话真源 session-archive", () => {
  assert.match(sessions, /await import\("\.\.\/\.\.\/api\/ai"\)/, "未从真实 API 模块装载");
  assert.match(sessions, /fetchAiSessionArchive\(\{/, "loadChatSessions 未调用真实归档端点");
  assert.match(sessions, /\/api\/admin\/session-archive|fetchAiSessionArchive/, "缺少归档端点引用");
  assert.match(sessions, /export function parseChatSessionArchive/, "缺少归档载荷解析器");
  assert.match(sessions, /items 非数组/, "解析器未对形状异常 fail-closed");
  assert.match(sessions, /state: "error", sessions: \[\], message: "历史会话返回形状异常/, "形状异常未返回 error");
  assert.match(list, /data-testid="chat-session-history-row"/, "会话列表未渲染真实历史行");
  assert.match(list, /emit\(["']open-conversation["']/, "历史行不可点开");
});

// C4 写操作确认卡保留
check("C4 写操作确认卡保留", () => {
  assert.match(side, /if \(payload\.preview\) \{[\s\S]{0,400}?kind: "preview"/, "onToolResult 未把 preview 落成确认卡");
  assert.match(side, /confirmationId: payload\.confirmationId/, "确认卡缺少 confirmationId");
  assert.match(side, /async function handleConfirm/, "缺少确认处理函数");
  assert.match(side, /confirmAiOperation\(confirmationId\)/, "确认未走真实确认端点");
});

// C5 管理动作 fail-closed：归档/删除/恢复/重命名/恢复删除 调用真实 API，不直接返回 ok:true
check("C5 管理动作 fail-closed", () => {
  for (const fn of ["archiveChatSession", "deleteChatSession", "restoreChatSession", "renameChatSession", "undeleteChatSession"]) {
    assert.match(sessions, new RegExp(`export async function ${fn}`), `缺少 ${fn}`);
    // 每个动作函数必须调用真实 API，不能直接返回 ok: true
    const fnStart = sessions.indexOf(`export async function ${fn}`);
    assert.ok(fnStart >= 0, `找不到 ${fn}`);
    const nextFn = sessions.indexOf("export async function", fnStart + 1);
    const fnEnd = nextFn === -1 ? sessions.length : nextFn;
    const fnBody = sessions.slice(fnStart, fnEnd);
    assert.ok(fnBody.includes("await import(\"../../api/ai\""), `${fn} 未调用真实 API 模块`);
    assert.ok(!/return\s*\{\s*ok:\s*true/.test(fnBody), `${fn} 直接返回 ok:true（无端点却伪成功）`);
  }
});

const failed = checks.filter((c) => !c.ok);
console.log(`\n小结：${checks.length - failed.length} passed / ${failed.length} failed`);
process.exitCode = failed.length === 0 ? 0 : 1;
