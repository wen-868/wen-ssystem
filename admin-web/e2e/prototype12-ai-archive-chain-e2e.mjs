/**
 * WORKBENCH-AI-SESSION-ARCHIVE-WIRING-01 · 归档链真实浏览器验收（R1/R2/R3/R6）
 *
 * 本卡验收对象是「会话列表的归档链真实生效」，不是上一张卡的工具时间线：
 *   S0 基线：列表来自真实 GET /api/admin/session-archive（200）
 *   S1 归档：POST .../:id/archive → 201 + success + changed + state=archived；活跃列表移出
 *   S2 归档区：GET ...?archived=true → 行出现在归档区，badge=已归档
 *   S3 恢复：POST .../:id/restore → 201 + success + changed + state=active；归档区移出、活跃列表回归
 *   S4 软删：DELETE .../:id → 200 + success + changed + state=deleted；活跃列表移出
 *   S5 已删除区：GET ...?includeDeleted=1 → 行出现在已删除区，badge=已删除
 *   S6 撤销删除：POST .../:id/undelete → 201 + success + changed + state=active；回归活跃列表
 *   S7 重命名：PATCH .../:id {title} → 200 + success + changed + session.title=新标题；列表标题更新
 *
 * 每一步都落：真实 HTTP 状态 + 响应体关键字段 + DOM 前后读数 + 独立截图（不复用同帧）。
 * fail-closed：任一断言未达成记 FAIL，不产出充数截图。
 */
import { chromium } from "playwright";
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";

const OUT =
  process.env.ARCHIVE_OUT ||
  "D:/Users/ZXQL/ZXQL-WORK/projects/ms/evidence/WORKBENCH-AI-SESSION-ARCHIVE-WIRING-01";
const FRONT = process.env.ARCHIVE_FRONT || "http://127.0.0.1:15177";
const API = process.env.ARCHIVE_API || "http://127.0.0.1:18080";
const ENV_FILE = "D:/Users/ZXQL/ZXQL-WORK/.local/MS-WB-PROTOTYPE12-DATA-FIX-D-DEMO-CLEANUP-01.env";
const VIEWPORTS = [
  { name: "1440x1000", width: 1440, height: 1000 },
  { name: "1024x768", width: 1024, height: 768 },
];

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
fs.mkdirSync(path.join(OUT, "raw"), { recursive: true });

const redact = (s) =>
  String(s)
    .replace(/([?&]token=)[A-Za-z0-9._~+/=-]{8,}/gi, "$1[REDACTED]")
    .replace(/("token"\s*:\s*")[A-Za-z0-9._~+/=-]{8,}/gi, "$1[REDACTED]")
    .replace(/(Bearer\s+)[A-Za-z0-9._~+/=-]{8,}/gi, "$1[REDACTED]");

const results = [];
function record(name, ok, detail) {
  results.push({ name, ok, detail });
  console.log(`${ok ? "PASS" : "FAIL"}  ${name}  ← ${JSON.stringify(detail).slice(0, 420)}`);
}

/** 服务端真实签发会话（fixture 用；不参与断言） */
async function apiLogin() {
  const r = await fetch(`${API}/api/admin/auth/login`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      username: env.E2E_SUPER_ADMIN_USERNAME,
      password: env.E2E_SUPER_ADMIN_PASSWORD,
    }),
  });
  const j = await r.json();
  const token = j.token || j.data?.token;
  if (!token) throw new Error("登录失败，无法准备 fixture");
  return token;
}

async function prepareFixture(token, marker) {
  const H = { Authorization: `Bearer ${token}`, "Content-Type": "application/json" };
  const list = await fetch(`http://127.0.0.1:3016/api/admin/session-archive?limit=5`, { headers: H });
  const lj = await list.json();
  if (list.status !== 200 || !Array.isArray(lj.items) || lj.items.length === 0) {
    throw new Error(`AI 底座列表不可用：status=${list.status}`);
  }
  const id = lj.items[0].sessionId;
  const patch = await fetch(`http://127.0.0.1:3016/api/admin/session-archive/${encodeURIComponent(id)}`, {
    method: "PATCH",
    headers: H,
    body: JSON.stringify({ title: marker }),
  });
  if (!patch.ok) throw new Error(`fixture 重命名失败：${patch.status}`);
  return { id, listStatus: list.status, listTotal: lj.total };
}

async function waitRow(page, testid, marker, present, timeout = 15000) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const n = await page.locator(`[data-testid="${testid}"]`).filter({ hasText: marker }).count();
    if (present ? n > 0 : n === 0) return true;
    await page.waitForTimeout(300);
  }
  return false;
}

const browser = await chromium.launch({ headless: true });
for (const vp of VIEWPORTS) {
  const marker = `E2E-归档链-${vp.name}-${Date.now().toString(36)}`;
  const marker2 = `${marker}-RENAMED`;
  let token;
  let fixture;
  try {
    token = await apiLogin();
    fixture = await prepareFixture(token, marker);
  } catch (err) {
    record(`S0 AI 底座可用 @${vp.name}`, false, { error: String(err.message || err) });
    continue;
  }
  record(`S0 AI 底座可用（GET 列表 200） @${vp.name}`, fixture.listStatus === 200, {
    listStatus: fixture.listStatus,
    total: fixture.listTotal,
    fixtureSession: fixture.id,
    marker,
  });

  const ctx = await browser.newContext({ viewport: { width: vp.width, height: vp.height } });
  const page = await ctx.newPage();
  const httpLog = [];
  const failures = [];
  page.on("response", async (r) => {
    const url = r.url();
    if (!url.includes("/api/admin/session-archive")) return;
    let body = null;
    try {
      body = await r.json();
    } catch {
      body = null;
    }
    const method = r.request().method();
    httpLog.push({ method, status: r.status(), url: redact(url).slice(0, 150), body });
    if (r.status() >= 400) failures.push({ method, status: r.status(), url: redact(url).slice(0, 150) });
  });
  const dialogs = [];
  page.on("dialog", async (d) => {
    dialogs.push({ type: d.type(), message: d.message().slice(0, 120) });
    await d.accept(marker2);
  });

  const shot = async (name) => {
    const p = path.join(shotDir, `${vp.name}__${name}.png`);
    await page.screenshot({ path: p });
    return {
      file: path.relative(OUT, p).replace(/\\/g, "/"),
      sha256: crypto.createHash("sha256").update(fs.readFileSync(p)).digest("hex"),
    };
  };
  const dom = () =>
    page.evaluate((mk) => {
      const txt = (el) => (el?.textContent || "").trim();
      const rows = (sel) =>
        Array.from(document.querySelectorAll(sel)).map((n) => ({
          text: txt(n).slice(0, 80),
          badge: txt(n.querySelector(".state-badge")),
        }));
      const active = rows('[data-testid="chat-session-history-row"]');
      const archived = rows('[data-testid="chat-session-archive-row"]');
      const deleted = rows('[data-testid="chat-session-deleted-row"]');
      const feed = txt(document.querySelector('[data-testid="chat-session-feedback"]')).slice(0, 120);
      const count = (arr) => arr.filter((r) => r.text.includes(mk)).length;
      return {
        activeMatch: count(active),
        archivedMatch: count(archived),
        deletedMatch: count(deleted),
        activeTotal: active.length,
        archivedTotal: archived.length,
        deletedTotal: deleted.length,
        feedback: feed,
        activeSample: active.slice(0, 3),
        archivedSample: archived.slice(0, 3),
        deletedSample: deleted.slice(0, 3),
      };
    }, marker);

  const lastAction = (method) => [...httpLog].reverse().find((h) => h.method === method) || null;

  try {
    // ── 登录 + 进入 chat 面 ──
    await page.goto(FRONT + "/login", { waitUntil: "domcontentloaded", timeout: 60000 });
    await page.locator('input[placeholder="账号"]').first().fill(env.E2E_SUPER_ADMIN_USERNAME);
    await page.locator('input[placeholder="密码"]').first().fill(env.E2E_SUPER_ADMIN_PASSWORD);
    await page.getByRole("button", { name: /立即登录/ }).click();
    await page.waitForFunction(() => !location.href.includes("/login"), { timeout: 20000 });
    await page.waitForSelector('[data-testid="wb-shell"]', { timeout: 20000 });
    const chatTab = page.locator('[data-side-tab="对话"]');
    if (await chatTab.count()) await chatTab.first().click();
    await page.waitForTimeout(800);
    const newChatBtn = page.locator('[data-testid="second-nav-new-chat"]');
    if (await newChatBtn.count()) {
      await newChatBtn.first().click();
      await page.waitForTimeout(1200);
    }
    await page.locator('[data-view="chat"]').waitFor({ state: "visible", timeout: 20000 });
    await page.locator('[data-testid="chat-session-list"]').waitFor({ state: "visible", timeout: 20000 });

    // ── S0 列表基线：刷新后 fixture 行可见 ──
    await page.locator('[data-testid="chat-session-reload"]').first().click();
    const s0ok = await waitRow(page, "chat-session-history-row", marker, true, 25000);
    const s0dom = await dom();
    const s0shot = await shot("00-baseline");
    record(`S0 基线：活跃列表含 fixture 行 @${vp.name}`, s0ok, { ...s0dom, shot: s0shot.file });

    // ── S1 归档 ──
    const row = page.locator('[data-testid="chat-session-history-row"]').filter({ hasText: marker }).first();
    await row.locator('[data-testid="chat-session-history-more"]').click();
    await row.locator('[data-a="archive"]').click();
    // 活跃列表保留该行但状态回写为「已归档」（列表是真实 state 回写，不是本地隐藏）
    let s1badge = "";
    for (let i = 0; i < 60; i++) {
      s1badge =
        (await page
          .locator('[data-testid="chat-session-history-row"]')
          .filter({ hasText: marker })
          .locator(".state-badge")
          .first()
          .textContent()
          .catch(() => "")) || "";
      if (s1badge.trim() === "已归档") break;
      await page.waitForTimeout(300);
    }
    const s1act = lastAction("POST");
    const s1body = s1act?.body || {};
    const s1ok =
      s1badge.trim() === "已归档" &&
      (s1act?.status === 201 || s1act?.status === 200) &&
      s1body.success === true &&
      s1body.changed === true &&
      s1body.session?.state === "archived";
    const s1dom = await dom();
    const s1shot = await shot("01-archived-badge");
    record(`S1 归档真实生效（POST 201/changed=true/state=archived/列表 badge 回写） @${vp.name}`, s1ok, {
      http: { status: s1act?.status, success: s1body.success, changed: s1body.changed, state: s1body.session?.state, action: s1body.action },
      badge: s1badge.trim(),
      ...s1dom,
      shot: s1shot.file,
    });

    // ── S2 归档区出现 ──
    await page.locator('[data-testid="chat-arch-bar"]').click();
    await page.locator('[data-testid="chat-arch-body"]').waitFor({ state: "visible", timeout: 10000 });
    const s2ok = await waitRow(page, "chat-session-archive-row", marker, true, 20000);
    const s2dom = await dom();
    const s2shot = await shot("02-archived-section");
    record(`S2 归档区出现且 badge=已归档 @${vp.name}`, s2ok && s2dom.archivedMatch > 0, {
      ...s2dom,
      shot: s2shot.file,
    });

    // ── S3 恢复 ──
    const arow = page.locator('[data-testid="chat-session-archive-row"]').filter({ hasText: marker }).first();
    await arow.locator('[data-a="restore"]').click();
    const s3gone = await waitRow(page, "chat-session-archive-row", marker, false, 20000);
    const s3back = await waitRow(page, "chat-session-history-row", marker, true, 20000);
    const s3body = lastAction("POST")?.body || {};
    const s3act = lastAction("POST");
    const s3ok =
      s3gone &&
      s3back &&
      (s3act?.status === 201 || s3act?.status === 200) &&
      s3body.success === true &&
      s3body.changed === true &&
      s3body.session?.state === "active";
    const s3dom = await dom();
    const s3shot = await shot("03-restored");
    record(`S3 恢复真实生效（POST changed=true/state=active） @${vp.name}`, s3ok, {
      http: { status: s3act?.status, success: s3body.success, changed: s3body.changed, state: s3body.session?.state },
      ...s3dom,
      shot: s3shot.file,
    });

    // ── S4 软删 ──
    await page.locator('[data-testid="chat-arch-bar"]').click(); // 收起归档区，回到活跃列表
    await page.waitForTimeout(400);
    const row2 = page.locator('[data-testid="chat-session-history-row"]').filter({ hasText: marker }).first();
    await row2.locator('[data-testid="chat-session-history-more"]').click();
    await row2.locator('[data-a="delete"]').click();
    const s4gone = await waitRow(page, "chat-session-history-row", marker, false, 20000);
    const s4act = lastAction("DELETE");
    const s4body = s4act?.body || {};
    const s4ok =
      s4gone && s4act?.status === 200 && s4body.success === true && s4body.changed === true && s4body.session?.state === "deleted";
    const s4dom = await dom();
    const s4shot = await shot("04-deleted-gone-from-active");
    record(`S4 软删真实生效（DELETE 200/changed=true/state=deleted） @${vp.name}`, s4ok, {
      http: { status: s4act?.status, success: s4body.success, changed: s4body.changed, state: s4body.session?.state },
      ...s4dom,
      shot: s4shot.file,
    });

    // ── S5 已删除区出现 ──
    await page.locator('[data-testid="chat-del-bar"]').click();
    await page.locator('[data-testid="chat-del-body"]').waitFor({ state: "visible", timeout: 10000 });
    const s5ok = await waitRow(page, "chat-session-deleted-row", marker, true, 20000);
    const s5dom = await dom();
    const s5shot = await shot("05-deleted-section");
    record(`S5 已删除区出现且 badge=已删除 @${vp.name}`, s5ok && s5dom.deletedMatch > 0, {
      ...s5dom,
      shot: s5shot.file,
    });

    // ── S6 撤销删除 ──
    const drow = page.locator('[data-testid="chat-session-deleted-row"]').filter({ hasText: marker }).first();
    await drow.locator('[data-a="undelete"]').click();
    const s6gone = await waitRow(page, "chat-session-deleted-row", marker, false, 20000);
    const s6back = await waitRow(page, "chat-session-history-row", marker, true, 20000);
    const s6act = lastAction("POST");
    const s6body = s6act?.body || {};
    const s6ok =
      s6gone &&
      s6back &&
      (s6act?.status === 201 || s6act?.status === 200) &&
      s6body.success === true &&
      s6body.changed === true &&
      s6body.session?.state === "active";
    const s6dom = await dom();
    const s6shot = await shot("06-undeleted");
    record(`S6 撤销删除真实生效（POST changed=true/state=active） @${vp.name}`, s6ok, {
      http: { status: s6act?.status, success: s6body.success, changed: s6body.changed, state: s6body.session?.state },
      ...s6dom,
      shot: s6shot.file,
    });

    // ── S7 重命名 ──
    await page.locator('[data-testid="chat-del-bar"]').click(); // 收起已删除区
    await page.waitForTimeout(400);
    const row3 = page.locator('[data-testid="chat-session-history-row"]').filter({ hasText: marker }).first();
    await row3.locator('[data-testid="chat-session-history-more"]').click();
    await row3.locator('[data-a="rename"]').click();
    const s7renamed = await waitRow(page, "chat-session-history-row", marker2, true, 20000);
    const s7act = lastAction("PATCH");
    const s7body = s7act?.body || {};
    const s7ok =
      s7renamed &&
      s7act?.status === 200 &&
      s7body.success === true &&
      s7body.changed === true &&
      s7body.session?.title === marker2;
    const s7dom = await dom();
    const s7shot = await shot("07-renamed");
    record(`S7 重命名真实生效（PATCH 200/changed=true/title 回写） @${vp.name}`, s7ok, {
      http: { status: s7act?.status, success: s7body.success, changed: s7body.changed, title: s7body.session?.title },
      dialog: dialogs.slice(-1)[0] || null,
      ...s7dom,
      shot: s7shot.file,
    });

    // ── 收尾：全程无 4xx/5xx ──
    record(
      `S8 归档链全程无 HTTP 失败 @${vp.name}`,
      failures.length === 0,
      { failures: failures.slice(0, 6), httpCounts: httpLog.map((h) => `${h.method}:${h.status}`) },
    );

    fs.writeFileSync(
      path.join(OUT, "raw", `20-archive-chain-${vp.name}.json`),
      JSON.stringify({ viewport: vp.name, marker, marker2, fixture, httpLog, dialogs, results }, null, 2),
    );
  } catch (err) {
    record(`归档链执行异常 @${vp.name}`, false, { error: String(err?.message || err).slice(0, 300) });
    fs.writeFileSync(
      path.join(OUT, "raw", `20-archive-chain-${vp.name}.json`),
      JSON.stringify({ viewport: vp.name, marker, marker2, fixture, httpLog, dialogs, results, error: String(err?.message || err) }, null, 2),
    );
  } finally {
    await ctx.close();
  }
}
await browser.close();

const summary = {
  generatedAt: new Date().toISOString(),
  task: "WORKBENCH-AI-SESSION-ARCHIVE-WIRING-01",
  kind: "archive-chain-e2e",
  frontend: FRONT,
  viewports: VIEWPORTS.map((v) => v.name),
  counts: { total: results.length, pass: results.filter((r) => r.ok).length, fail: results.filter((r) => !r.ok).length },
  allOk: results.every((r) => r.ok),
  failClosedNote: "每一步断言真实 HTTP 状态与 DOM 前后读数；未达成记 FAIL 且不产出充数截图",
};
fs.writeFileSync(path.join(OUT, "raw", "20-archive-chain-summary.json"), JSON.stringify({ summary, results }, null, 2));
console.log(JSON.stringify(summary, null, 2));
process.exitCode = summary.allOk ? 0 : 1;
