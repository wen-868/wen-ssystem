/**
 * MS-WB-AI-OFFICE-ENTRY-01 · 本卡验收契约
 *   R1 一级标签「工作台」→「工作流」展示文案（不改 route path/name/group code）
 *   R2 工作流下 AI 办公二级菜单入口（对话/文档/表格/汇报），缺能力 fail-closed
 *   R3 对话融合接线（员工点击→会话、标题切换、历史恢复、...菜单重命名/归档/删除）
 *   R4 体验（选中态、输入框悬浮不遮挡、空态文案）
 * 运行：node tests/ms-wb-ai-office-entry.spec.mjs
 */
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const SRC = path.join(here, "..", "src");
const read = (rel) => readFileSync(path.join(SRC, rel), "utf8");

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

// ── R1：一级标签展示文案（只看 UI 展示位，不碰契约台账） ──
await run("R1 MainLayout 一级导航 + 模式切换展示为「工作流」", () => {
  const s = read("layouts/MainLayout.vue");
  assert.ok(s.includes('class="nav-label">工作流</span>'), "一级导航标签未改为工作流");
  assert.ok(s.includes(">工作流</span>"), "模式切换工作台位未改为工作流");
  assert.ok(!s.includes('class="nav-label">工作台</span>'), "一级导航仍显示工作台");
  return "nav-label + 模式切换";
});

await run("R1 router meta.title 与 LoginView 文案同步为工作流（不改 path/name）", () => {
  const r = read("router/index.ts");
  const login = read("views/LoginView.vue");
  assert.ok(r.includes('title: "工作流"'), "dashboard meta.title 未改");
  assert.ok(login.includes("登录工作流"), "登录标题未同步");
  // 红线：path/name 不变
  assert.ok(r.includes('path: "dashboard", name: "dashboard"'), "route path/name 被改动");
  return "meta.title+登录文案，path/name 守恒";
});

await run("R1 WorkbenchSubnav/WorkbenchShell 一级位展示工作流", () => {
  const sub = read("layouts/WorkbenchSubnav.vue");
  const shell = read("layouts/WorkbenchShell.vue");
  assert.ok(sub.includes('aria-label="工作流/收银台切换"'), "subnav 模式段 aria 未改");
  assert.ok(/data-mode-seg="desk"[\s\S]{0,80}>\s*工作流\s*</.test(sub), "subnav desk 按钮文案未改");
  assert.ok(shell.includes("<span>工作流</span>"), "shell rail 一级位未改");
  return "subnav+shell 一级位";
});

// ── R2：AI 办公二级菜单入口 ──
await run("R2 AI 办公四入口齐备且融入 Subnav 布局", () => {
  const sub = read("layouts/WorkbenchSubnav.vue");
  for (const k of ["chat", "doc", "sheet", "report"]) {
    assert.ok(sub.includes(`key: "${k}" as const`), `缺少 AI 办公入口 ${k}`);
  }
  assert.ok(sub.includes(':data-ai-office="tool.key"'), "AI 办公入口未绑定 data-ai-office 锚点");
  assert.ok(sub.includes('data-testid="ai-office-zone"'), "缺少 AI 办公区锚点");
  assert.ok(sub.includes("AI 办公"), "缺少 AI 办公标题");
  return "chat/doc/sheet/report + ai-office-zone";
});

await run("R2 缺能力 fail-closed：doc/sheet/report 明确标注未生效，不静默成功", () => {
  const shell = read("layouts/WorkbenchShell.vue");
  assert.ok(shell.includes("@open-ai-office=\"handleOpenAiOffice\""), "Shell 未接 open-ai-office");
  assert.ok(shell.includes("function handleOpenAiOffice"), "缺 handleOpenAiOffice");
  assert.ok(shell.includes("ElMessage.warning"), "缺能力未用 warning 提示");
  assert.ok(shell.includes("尚未接入后端能力"), "缺能力未明确标注");
  assert.ok(shell.includes("未生效"), "缺能力未标注未生效");
  // 红线：handleOpenAiOffice 函数体内不得弹成功 toast 冒充
  const start = shell.indexOf("function handleOpenAiOffice");
  const block = shell.slice(start, shell.indexOf("\n}", start) + 2);
  assert.ok(!block.includes("ElMessage.success"), "fail-closed 分支不得弹成功 toast");
  return "warning + 未生效 + 零成功 toast";
});

await run("R2 AI 对话入口复用真实新对话能力，不另造会话", () => {
  const sub = read("layouts/WorkbenchSubnav.vue");
  const fn = sub.slice(sub.indexOf("function handleAiOffice"), sub.indexOf("function handleAiOffice") + 400);
  assert.ok(fn.includes('selectSideTab("对话")'), "chat 入口未切到对话页签");
  assert.ok(fn.includes('emit("new-chat")'), "chat 入口未复用真实新对话");
  return "selectSideTab + emit(new-chat)";
});

// ── R3：对话融合接线守恒 ──
await run("R3 会话管理三动作接 wb-chat-sessions 真适配器，无伪造", () => {
  const sub = read("layouts/WorkbenchSubnav.vue");
  const code = sub
    .split(/\r?\n/)
    .filter((l) => !/^\s*\/\//.test(l)) // 排除被注释掉的 import（mutation 反测点）
    .join("\n");
  for (const fn of ["archiveChatSession", "deleteChatSession", "renameChatSession"]) {
    assert.ok(code.includes(fn), `未接 ${fn}`);
  }
  assert.ok(code.includes("wb-chat-sessions"), "数据源不是 wb-chat-sessions");
  // 红线：归档/删除/重命名不得本地伪造成功对象（mutation M4 点名）
  assert.ok(code.includes("await archiveChatSession("), "归档未走真适配器 await");
  assert.ok(!/message:\s*['"][^'"]*本地伪造/.test(code), "发现本地伪成功对象");
  return "archive/delete/rename + wb-chat-sessions + 零本地伪成功";
});

await run("R3 清单...菜单含重命名/归档/删除且删除标注可恢复", () => {
  const sub = read("layouts/WorkbenchSubnav.vue");
  assert.ok(sub.includes(">重命名<"), "缺重命名");
  assert.ok(sub.includes(">归档<"), "缺归档");
  assert.ok(sub.includes("删除（可恢复）"), "删除未标注可恢复");
  return "重命名/归档/删除(可恢复)";
});

// ── R4：体验 ──
await run("R4 对话列表选中态 + 空态文案（非成功口径）", () => {
  const sub = read("layouts/WorkbenchSubnav.vue");
  assert.ok(sub.includes("active: sideTab === '对话'"), "缺对话选中态");
  assert.ok(sub.includes("当前角色暂无已接入入口"), "空态文案缺失");
  assert.ok(sub.includes("sn-retry"), "缺重试入口");
  return "选中态 + 空态文案 + 重试";
});

// ── F01：常用功能固定 6 项 + 二级导航结构（模板包裹 bug 回归） ──
await run("F01 常用功能固定 6 项：菜单桥为空时回落角色可见入口，不再空态", () => {
  const sub = read("layouts/WorkbenchSubnav.vue");
  assert.ok(
    sub.includes("const source = bridged.length > 0 ? bridged : manifestEntries;"),
    "常用功能未在空菜单桥时回落角色可见入口（会复现「暂无常用功能」空态）",
  );
  assert.ok(sub.includes("slice(0, 6)"), "常用功能未固定 6 项上限");
  assert.ok(!sub.includes('"暂无常用功能"'), "仍残留「暂无常用功能」空态字符串");
  // quick 态不再渲染空态段落：sn-empty 只在 module 且无真实入口时出现
  assert.ok(
    /v-if="productionCards\.length === 0 && mode === 'module' && realEntries\.length === 0"/.test(sub),
    "sn-empty 条件未收窄到 module 真空态",
  );
  return "bridged→manifestEntries 回落 + slice(0,6) + quick 无空态";
});

await run("F01 二级导航结构：AI 办公区未被多余 <template> 包裹（display:none 回归）", () => {
  const sub = read("layouts/WorkbenchSubnav.vue");
  const zoneIdx = sub.indexOf('data-testid="ai-office-zone"');
  assert.ok(zoneIdx > 0, "缺少 AI 办公区");
  const before = sub.slice(0, zoneIdx);
  const brandEnd = before.lastIndexOf('class="sn-brand"');
  assert.ok(brandEnd > 0, "缺少 sn-brand 定位锚点");
  const between = sub.slice(brandEnd, zoneIdx);
  assert.ok(!/<template>\s*$/m.test(between), "AI 办公区前存在裸 <template> 包裹（会导致整块 display:none）");
  // 全文件只允许根 <template> 与具名插槽模板
  const bareTemplates = (sub.match(/^\s*<template>\s*$/gm) || []).length;
  assert.equal(bareTemplates, 1, `裸 <template> 数量应为 1（根），实际 ${bareTemplates}`);
  return "无嵌套裸 template，AI 办公区可渲染";
});

await run("F01 刷新恢复会话：挂载先读回持久化 conversationId，不重复新建", () => {
  const s = read("components/AiChat/AiSidePanel.vue");
  const start = s.indexOf("onMounted(() => {");
  assert.ok(start > 0, "缺少 onMounted");
  const block = s.slice(start, s.indexOf("enterChatSurface();", start));
  assert.ok(block.includes("localStorage.getItem(RESTORE_CONVERSATION_KEY)"), "挂载未读取持久化会话 ID");
  assert.ok(block.includes("stored || createAiConversationId()"), "仍无条件新建会话（刷新会覆盖历史）");
  return "restore-before-create";
});

// ── 契约台账守恒（R1 越界防护） ──
// F01 裁定：用户文案统一“工作流”覆盖三份台账的 dashboard 展示标题；routeName/groupCode 不得漂移。
await run("台账守恒：dashboard 展示标题统一工作流，routeName/groupCode 不漂移", () => {
  const m = read("shared/workbench/manifest-manual-a.ts");
  const p = read("shared/workbench/parity-manual-gen.ts");
  const n = read("shared/workbench/prototype-nav.ts");
  assert.ok(m.includes('title: "工作流"'), "manifest-manual dashboard 标题未统一");
  assert.ok(m.includes('item("web.dashboard", "dashboard", "/dashboard", "工作流"'), "manifest-manual dashboard 条目文案未统一");
  assert.ok(m.includes('groupCode: "wb.dashboard"'), "manifest-manual group code 漂移");
  assert.ok(p.includes('menuCode: "web.dashboard", title: "工作流"'), "parity-manual dashboard 标题未统一");
  assert.ok(n.includes('label: "工作流"'), "prototype-nav desk 标签未统一");
  assert.ok(n.includes('groupCode: "wb.dashboard"'), "prototype-nav group code 漂移");
  return "3 份台账文案=工作流，code/path 守恒";
});

const failed = results.filter((r) => !r.ok);
console.log(`\n小结：${results.length - failed.length} passed / ${failed.length} failed`);
if (failed.length) console.log("失败项：\n" + failed.map((r) => `  ✗ ${r.name}`).join("\n"));
process.exitCode = failed.length ? 1 : 0;
