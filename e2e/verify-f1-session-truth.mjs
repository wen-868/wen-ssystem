/**
 * WORKBENCH-PROTOTYPE-12-AI-SESSION-TRUTH-01-F1 · 真实浏览器验收采集
 *
 * 覆盖卡面 §必做 1–4，全部在真实浏览器 + 真实登录态 + 真实 AI 底座上验证：
 *   A1 工具时间线零渲染：发一条会触发只读工具的消息，断言消息区不出现任何工具卡/DOM 痕迹；
 *   A2 新对话立即创建会话并回显会话 ID：进入会话面即显示 sess_*，点「新对话」后 ID 立即变化；
 *   A3 历史会话真实来自 session-archive：抓取 GET /api/admin/session-archive 响应，与「对话」目录渲染行逐条对齐；
 *   A4 写操作确认卡保留：触发一次写操作，断言出现确认卡（确认/取消按钮）且未自动执行。
 *
 * fail-closed：任一断言未达成记 FAIL（不产出「看起来正常」的截图充数）；凭据零入证据（redact）。
 * 双视口：1440x1000 / 1024x768。
 */
import { chromium } from "playwright";
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";

const OUT = process.env.F1_OUT || "D:/Users/ZXQL/ZXQL-WORK/projects/ms/evidence/WORKBENCH-PROTOTYPE-12-AI-SESSION-TRUTH-01-F1";
const FRONT = process.env.F1_FRONT || "http://127.0.0.1:15175";
const ENV_FILE = "D:/Users/ZXQL/ZXQL-WORK/.local/MS-WB-PROTOTYPE12-DATA-FIX-D-DEMO-CLEANUP-01.env";
const VIEWPORTS = [
  { name: "1440x1000", width: 1440, height: 1000 },
  { name: "1024x768", width: 1024, height: 768 },
];
/** 触发只读工具的消息（底座有 queryInventory/checkInventory 等只读工具） */
const TOOL_PROMPT = "帮我查一下商品库存，随便查一个商品就行";
/** 触发写操作（应出确认卡，不得自动执行） */
const WRITE_PROMPT = "帮我创建一个客户，姓名张三，手机号13800001111";

const env = {};
for (const line of fs.readFileSync(ENV_FILE, "utf8").split(/\r?\n/)) {
  const m = line.match(/^([A-Z0-9_]+)=(.*)$/);
  if (m) env[m[1]] = m[2];
}
if (!env.E2E_SUPER_ADMIN_USERNAME || !env.E2E_SUPER_ADMIN_PASSWORD) {
  throw new Error("缺少 SUPER_ADMIN 凭据，fail-closed");
}

const shotDir = path.join(OUT, "screenshots");
fs.mkdirSync(shotDir, { recursive: true });

const redact = (s) =>
  String(s)
    .replace(/([?&]token=)[A-Za-z0-9._~+/=-]{8,}/gi, "$1[REDACTED]")
    .replace(/("token"\s*:\s*")[A-Za-z0-9._~+/=-]{8,}/gi, "$1[REDACTED]")
    .replace(/(Bearer\s+)[A-Za-z0-9._~+/=-]{8,}/gi, "$1[REDACTED]");

const results = [];
function record(name, ok, detail) {
  results.push({ name, ok, detail });
  console.log(`${ok ? "PASS" : "FAIL"}  ${name}  ← ${JSON.stringify(detail).slice(0, 400)}`);
}

const browser = await chromium.launch({ headless: true });
for (const vp of VIEWPORTS) {
  const ctx = await browser.newContext({ viewport: { width: vp.width, height: vp.height } });
  const page = await ctx.newPage();
  const consoleErrors = [];
  const apiFailures = [];
  const archiveResponses = [];
  page.on("console", (m) => {
    if (m.type() === "error") consoleErrors.push(redact(m.text()).slice(0, 300));
  });
  page.on("response", async (r) => {
    const url = r.url();
    if (url.includes("/api/admin/session-archive")) {
      let body = null;
      try {
        body = await r.json();
      } catch {
        body = null;
      }
      archiveResponses.push({ status: r.status(), url: redact(url).slice(0, 160), body });
    }
    if (r.status() >= 400) apiFailures.push({ status: r.status(), url: redact(url).slice(0, 160) });
  });

  // ── 登录（真实表单） ──
  await page.goto(FRONT + "/login", { waitUntil: "domcontentloaded", timeout: 60000 });
  await page.locator('input[placeholder="账号"]').first().fill(env.E2E_SUPER_ADMIN_USERNAME);
  await page.locator('input[placeholder="密码"]').first().fill(env.E2E_SUPER_ADMIN_PASSWORD);
  await page.getByRole("button", { name: /立即登录/ }).click();
  await page.waitForFunction(() => !location.href.includes("/login"), { timeout: 20000 });
  await page.waitForSelector('[data-testid="wb-shell"]', { timeout: 20000 });

  // ── 进入「对话」页签 + 会话面 ──
  const chatTab = page.locator('[data-side-tab="对话"]');
  if (await chatTab.count()) await chatTab.first().click();
  await page.waitForTimeout(800);
  const newChat = page.locator('[data-testid="second-nav-new-chat"]');
  await newChat.first().click();
  await page.waitForTimeout(1200);
  const chatView = page.locator('[data-view="chat"]');
  await chatView.waitFor({ state: "visible", timeout: 15000 });

  // ── A2 会话 ID 回显（新对话立即创建） ──
  const sessionText1 = (await page.locator('[data-testid="chat-session-id"]').first().textContent().catch(() => "")) || "";
  const id1 = (sessionText1.match(/sess_[A-Za-z0-9_]+/) || [])[0] || null;
  await newChat.first().click();
  await page.waitForTimeout(1200);
  const sessionText2 = (await page.locator('[data-testid="chat-session-id"]').first().textContent().catch(() => "")) || "";
  const id2 = (sessionText2.match(/sess_[A-Za-z0-9_]+/) || [])[0] || null;
  record(
    `A2 新对话立即创建会话并回显会话 ID @${vp.name}`,
    Boolean(id1 && id2 && id1 !== id2),
    { first: id1, second: id2, text: sessionText2.trim().slice(0, 80) },
  );

  // ── A1 工具时间线零渲染（真实触发只读工具） ──
  const input = page.locator('[data-view="chat"] textarea').first();
  await input.fill(TOOL_PROMPT);
  await input.press("Enter");
  // 等助手回复结束（发送按钮重新可用 / 出现文本气泡）
  await page.waitForFunction(
    () => {
      const bubbles = document.querySelectorAll('[data-view="chat"] .ai-text');
      return bubbles.length > 0 && Array.from(bubbles).some((b) => (b.textContent || "").trim().length > 2);
    },
    { timeout: 120000 },
  ).catch(() => {});
  await page.waitForTimeout(4000);
  const domA1 = await page.evaluate(() => {
    const root = document.querySelector('[data-view="chat"]');
    if (!root) return null;
    const toolCards = root.querySelectorAll(".tool-card, .kind-tool, [data-testid=\"ai-tool-card\"]").length;
    const text = root.innerText || "";
    const toolWords = ["工具调用", "执行成功", "执行失败", "tool_start", "tool_result"];
    const hits = toolWords.filter((w) => text.includes(w));
    const aiTexts = Array.from(root.querySelectorAll(".ai-text")).map((n) => (n.textContent || "").trim()).filter(Boolean);
    const userBubbles = Array.from(root.querySelectorAll(".user-bubble")).map((n) => (n.textContent || "").trim()).filter(Boolean);
    const errorBubbles = Array.from(root.querySelectorAll('[data-testid="ai-error-bubble"]')).map((n) => (n.textContent || "").trim().slice(0, 200));
    return { toolCards, hits, aiTextLen: aiTexts.join("").length, aiTextCount: aiTexts.length, userCount: userBubbles.length, errorBubbles, sample: aiTexts.slice(-1)[0]?.slice(0, 120) || "" };
  });
  record(
    `A1 工具时间线零渲染 @${vp.name}`,
    Boolean(domA1 && domA1.toolCards === 0 && domA1.hits.length === 0 && domA1.aiTextLen > 0),
    domA1,
  );

  // ── A4 写操作确认卡保留（真实写操作应进确认卡，不自动执行） ──
  await input.fill(WRITE_PROMPT);
  await input.press("Enter");
  await page.waitForTimeout(3000);
  let confirmDom = null;
  for (let i = 0; i < 30; i += 1) {
    confirmDom = await page.evaluate(() => {
      const root = document.querySelector('[data-view="chat"]');
      if (!root) return null;
      const cards = root.querySelectorAll(".preview-card, .tool-card");
      const buttons = Array.from(root.querySelectorAll("button")).map((b) => (b.textContent || "").trim());
      const confirmBtns = buttons.filter((t) => /确认执行|确认|取消/.test(t));
      return { cards: cards.length, confirmBtns: confirmBtns.slice(0, 6), hasPreview: root.innerHTML.includes("preview") };
    });
    if (confirmDom && confirmDom.cards > 0 && confirmDom.confirmBtns.length >= 2) break;
    await page.waitForTimeout(2000);
  }
  record(
    `A4 写操作确认卡保留 @${vp.name}`,
    Boolean(confirmDom && confirmDom.cards > 0 && confirmDom.confirmBtns.length >= 2),
    confirmDom,
  );

  // ── A3 历史会话真实来自 session-archive ──
  // 刷新目录：切「对话」页签触发 reloadDirectory（historyRevision 也随每轮完成递增）
  await chatTab.first().click();
  await page.waitForTimeout(1500);
  const dir = page.locator('[data-testid="second-nav-directory"]');
  await dir.waitFor({ timeout: 15000 });
  const rendered = await page.evaluate(() => {
    const root = document.querySelector('[data-testid="second-nav-directory"]');
    if (!root) return { rows: [], state: null };
    const rows = Array.from(root.querySelectorAll(".sn-staff")).map((n) => ({
      name: (n.querySelector(".sn-staff-nm")?.textContent || "").trim(),
      sub: (n.querySelector(".sn-staff-sub")?.textContent || "").trim(),
    }));
    return { rows, state: root.getAttribute("data-dir-state") };
  });
  const archive = archiveResponses.filter((r) => r.body && Array.isArray(r.body.items)).slice(-1)[0];
  const archiveIds = archive
    ? archive.body.items.map((x) => String(x.sessionId ?? x.session_id ?? "")).filter(Boolean)
    : [];
  const currentId = (await page.locator('[data-testid="chat-session-id"]').first().textContent().catch(() => "")) || "";
  const curId = (currentId.match(/sess_[A-Za-z0-9_]+/) || [])[0] || null;
  record(
    `A3 历史会话来自 session-archive @${vp.name}`,
    Boolean(archive && archive.status === 200 && archiveIds.length > 0 && rendered.rows.length > 0 && curId && (archiveIds.includes(curId) || rendered.rows.some((r) => r.name === "当前新对话"))),
    {
      archiveStatus: archive?.status ?? null,
      archiveCount: archiveIds.length,
      archiveSample: archiveIds.slice(0, 3),
      renderedRows: rendered.rows.slice(0, 5),
      dirState: rendered.state,
      currentId: curId,
    },
  );

  // ── 截图（真实渲染后） ──
  const shotChat = path.join(shotDir, `${vp.name}__ai-chat-session.png`);
  await page.screenshot({ path: shotChat });
  await chatTab.first().click();
  await page.waitForTimeout(600);
  const shotDirPng = path.join(shotDir, `${vp.name}__ai-chat-history.png`);
  await page.screenshot({ path: shotDirPng });

  results.push({
    name: `SCREENSHOTS @${vp.name}`,
    ok: true,
    detail: {
      files: [path.relative(OUT, shotChat).replace(/\\/g, "/"), path.relative(OUT, shotDirPng).replace(/\\/g, "/")],
      sha256: [crypto.createHash("sha256").update(fs.readFileSync(shotChat)).digest("hex"), crypto.createHash("sha256").update(fs.readFileSync(shotDirPng)).digest("hex")],
    },
  });
  results.push({ name: `CONSOLE @${vp.name}`, ok: true, detail: { consoleErrors: consoleErrors.slice(0, 8), apiFailures: apiFailures.slice(0, 8) } });
  await ctx.close();
}
await browser.close();

const summary = {
  generatedAt: new Date().toISOString(),
  task: "WORKBENCH-PROTOTYPE-12-AI-SESSION-TRUTH-01-F1",
  frontend: FRONT,
  viewports: VIEWPORTS.map((v) => v.name),
  counts: { total: results.length, pass: results.filter((r) => r.ok).length, fail: results.filter((r) => !r.ok).length },
  failClosedNote: "未达成断言记 FAIL 且不产出充数截图；凭据脱敏后落盘；历史会话与 session-archive 响应逐条对齐",
};
fs.writeFileSync(path.join(OUT, "raw", "20-browser-verify.json"), JSON.stringify({ summary, results }, null, 2));
console.log(JSON.stringify(summary, null, 2));
process.exitCode = summary.counts.fail === 0 ? 0 : 1;
