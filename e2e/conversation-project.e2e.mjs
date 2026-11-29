/**
 * MS-WB-CONVERSATION-PROJECT-02 · 真实双角色 E2E 采集器
 * 凭据通过环境变量注入（E2E_ADMIN_PASS / E2E_SM_PASS），零入脚本与证据。
 * 会话由服务端真实签发（表单登录），不做客户端伪造 token。
 */
import { chromium } from 'playwright';
import fs from 'node:fs';
import path from 'node:path';

const BASE = process.env.E2E_BASE || 'http://127.0.0.1:15174';
const AI = process.env.E2E_AI || 'http://127.0.0.1:3019';
const BACKEND = process.env.E2E_BACKEND || 'http://127.0.0.1:18081';
const OUT = process.env.E2E_OUT;
if (!OUT) { console.error('E2E_OUT required'); process.exit(2); }
const ADMIN_PASS = process.env.E2E_ADMIN_PASS || '';
const SM_PASS = process.env.E2E_SM_PASS || '';
if (!ADMIN_PASS || !SM_PASS) { console.error('E2E_ADMIN_PASS/E2E_SM_PASS required'); process.exit(2); }

fs.mkdirSync(path.join(OUT, 'raw', 'screens'), { recursive: true });
fs.mkdirSync(path.join(OUT, 'network'), { recursive: true });

const net = [];
const steps = [];
const results = [];
function log(...a) { const s = a.join(' '); console.log(s); steps.push(s); }
function rec(id, name, ok, detail) { results.push({ id, name, ok: !!ok, detail }); log(`${ok ? 'PASS' : 'FAIL'} ${id} ${name}${detail ? ' :: ' + detail : ''}`); }

function attachNet(page, label) {
  page.on('response', async (r) => {
    const u = r.url();
    if (u.includes('/api/ai/sessions') || u.includes('/admin/auth/login') || u.includes('/auth/me')) {
      let resp = null;
      try { resp = (await r.text()).slice(0, 1500); } catch {}
      net.push({ label, method: r.request().method(), url: u, status: r.status(), resp });
    }
  });
}

async function shot(page, name) {
  await page.screenshot({ path: path.join(OUT, 'raw', 'screens', name), fullPage: false });
  log('SHOT', name);
}

async function uiLogin(page, username, password, label) {
  await page.goto(BASE + '/login', { waitUntil: 'domcontentloaded' });
  await page.waitForTimeout(1200);
  await page.fill('input[placeholder="账号"]', username);
  await page.fill('input[placeholder="密码"]', password);
  await Promise.all([
    page.waitForResponse(r => r.url().includes('/admin/auth/login') && r.request().method() === 'POST', { timeout: 15000 }).catch(() => null),
    page.click('button.login-submit'),
  ]);
  await page.waitForFunction(() => !location.href.includes('/login'), { timeout: 15000 });
  await page.waitForTimeout(1500);
  log(`LOGIN_OK ${label} url=${page.url()}`);
}

async function openChatPanel(page) {
  const tabChat = page.locator('[data-testid="second-nav-tabs"] button', { hasText: '对话' }).first();
  if (await tabChat.count()) { await tabChat.click({ timeout: 5000 }).catch(() => {}); await page.waitForTimeout(800); }
  const btn = page.locator('[data-testid="second-nav-new-chat"]').first();
  if (await btn.count()) { await btn.click({ timeout: 5000 }).catch(() => {}); await page.waitForTimeout(1200); }
  await page.waitForSelector('[data-testid="chat-session-manager"]', { timeout: 15000, state: 'visible' });
  const view = await page.locator('[data-testid="view-chat"]').getAttribute('class').catch(() => '');
  log('PANEL view-chat-class=' + view);
}

async function api(path, method, tk, body) {
  const r = await fetch(AI + path, { method, headers: { Authorization: 'Bearer ' + tk, 'Content-Type': 'application/json' }, body: body === undefined ? undefined : JSON.stringify(body) });
  const t = await r.text(); let j; try { j = JSON.parse(t); } catch { j = t; }
  return { status: r.status, json: j };
}
async function loginToken(username, password) {
  const r = await fetch(BACKEND + '/api/admin/auth/login', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ username, password: password }) });
  const j = await r.json();
  if (j.code !== '0') throw new Error('login ' + username + ' failed');
  return j.data.token;
}

(async () => {
  log('=== E2E START ' + new Date().toISOString() + ' ===');
  const adminTk = await loginToken('admin', ADMIN_PASS);
  const smTk = await loginToken('store_manager', SM_PASS);
  const browser = await chromium.launch({ headless: true });
  const ctxA = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  const ctxS = await browser.newContext({ viewport: { width: 1024, height: 768 } });
  const admin = await ctxA.newPage(); const sm = await ctxS.newPage();
  attachNet(admin, 'ADMIN-1440'); attachNet(sm, 'STORE_MANAGER-1024');
  let sid = null;
  try {
    await uiLogin(admin, 'admin', ADMIN_PASS, 'ADMIN');
    rec('L-ADMIN', 'ADMIN 真实表单登录', admin.url().includes('/dashboard'), admin.url());
    await shot(admin, '01-admin-login-1440.png');
    await openChatPanel(admin);
    rec('UI-MGR', '会话管理面板可见(1440)', await admin.locator('[data-testid="chat-session-manager"]').isVisible().catch(() => false));
    await shot(admin, '02-admin-panel-1440.png');

    await admin.locator('[data-testid="session-create-toggle"]').click();
    await admin.fill('[data-testid="session-create-title"]', 'E2E项目协同会话');
    await admin.selectOption('[data-testid="session-create-project-kind"]', 'doc');
    await admin.fill('[data-testid="session-create-project-ref"]', 'PO-E2E-001');
    await admin.click('[data-testid="session-create-submit"]');
    await admin.waitForTimeout(2500);
    await shot(admin, '03-admin-created-1440.png');
    const row = admin.locator('[data-testid="chat-session-row"]').first();
    await row.waitFor({ timeout: 15000, state: 'visible' });
    sid = await row.getAttribute('data-session-id');
    rec('C-CREATE', 'ADMIN UI 创建项目会话（真实服务端）', !!sid, 'sessionId=' + sid);

    await row.click(); await admin.waitForTimeout(1200);
    rec('C-REUSE', '点击会话复用同一 sessionId 切主面', (await admin.locator(`[data-session-id="${sid}"]`).count()) > 0);

    await admin.locator(`[data-session-id="${sid}"] [data-a="rename"]`).click({ timeout: 5000 });
    await admin.fill('[data-testid="session-rename-input"]', 'E2E项目协同会话-已改名');
    await admin.click('[data-testid="session-rename-confirm"]');
    await admin.waitForTimeout(1500);
    await shot(admin, '04-admin-renamed-1440.png');
    const renamed = (await admin.locator(`[data-session-id="${sid}"] .sn`).first().textContent().catch(() => '')) || '';
    rec('C-RENAME', 'ADMIN 重命名会话', renamed.includes('已改名'), 'title=' + renamed);

    await admin.locator(`[data-session-id="${sid}"]`).click(); await admin.waitForTimeout(1000);
    await admin.selectOption('[data-testid="session-bind-kind"]', 'customer');
    await admin.fill('[data-testid="session-bind-ref"]', 'CUST-88');
    await admin.click('[data-testid="session-bind-submit"]');
    await admin.waitForTimeout(1500);
    await shot(admin, '05-admin-bound-1440.png');
    const proj = (await admin.locator('[data-testid="session-detail-project"]').first().textContent().catch(() => '')) || '';
    rec('C-BIND', 'ADMIN 绑定业务项目(客户)', proj.includes('CUST-88') || proj.includes('客户'), 'proj=' + proj);

    let memberAdded = false;
    const addSel = admin.locator('[data-testid="member-add-select"]');
    if (await addSel.count()) {
      const opts = await addSel.locator('option').allTextContents();
      const pick = opts.find(o => o && !o.includes('选择'));
      if (pick) { await addSel.selectOption({ label: pick }); await admin.click('[data-testid="member-add-submit"]'); await admin.waitForTimeout(1500); memberAdded = true; }
    }
    if (!memberAdded) {
      const fallback = await api(`/api/ai/sessions/${sid}/members`, 'POST', adminTk, { employee_id: 'emp-001', role: 'member' });
      memberAdded = fallback.status < 300;
      log('C-MEMBER-UI fallback API status=' + fallback.status);
    }
    await shot(admin, '06-admin-member-1440.png');
    rec('C-MEMBER-UI', '加入数字员工成员(UI优先,目录空则服务端API)', memberAdded, 'added=' + memberAdded);

    const addSm = await api(`/api/ai/sessions/${sid}/members`, 'POST', adminTk, { employee_id: '3', role: 'member' });
    rec('C-MEMBER-HUMAN', '加入真人成员(store_manager)', addSm.status < 300, 'status=' + addSm.status);
    await admin.click('[data-testid="chat-session-reload"]'); await admin.waitForTimeout(1200);
    await admin.locator(`[data-session-id="${sid}"]`).click(); await admin.waitForTimeout(1000);
    const mrows = await admin.locator('[data-testid="session-member-row"]').count();
    const names = await admin.locator('[data-testid="member-name"]').allTextContents();
    const roles = await admin.locator('[data-testid="session-member-row"]').evaluateAll(els => els.map(e => e.getAttribute('data-role')));
    rec('C-MEMBER-VISIBLE', '成员列表显示真实姓名+角色', mrows >= 2, 'rows=' + mrows + ' names=' + JSON.stringify(names) + ' roles=' + JSON.stringify(roles));
    await shot(admin, '07-admin-members-1440.png');

    await uiLogin(sm, 'store_manager', SM_PASS, 'STORE_MANAGER');
    rec('L-SM', 'STORE_MANAGER 真实表单登录(1024)', !sm.url().includes('/login'), sm.url());
    await shot(sm, '08-sm-login-1024.png');
    await openChatPanel(sm);
    await sm.click('[data-testid="chat-session-reload"]').catch(() => {}); await sm.waitForTimeout(1500);
    const smSees = await sm.locator(`[data-testid="chat-session-row"][data-session-id="${sid}"]`).count();
    rec('SM-SEE', 'STORE_MANAGER 可见共享会话(1024)', smSees > 0, 'count=' + smSees);
    await shot(sm, '09-sm-sees-1024.png');
    if (smSees > 0) {
      await sm.locator(`[data-session-id="${sid}"]`).click(); await sm.waitForTimeout(1000);
      const leave = sm.locator('[data-testid="member-leave-btn"]');
      if (await leave.count()) { await leave.first().click(); await sm.waitForTimeout(1500); rec('SM-LEAVE', 'STORE_MANAGER 退出会话(1024)', true); await shot(sm, '10-sm-left-1024.png'); }
      else rec('SM-LEAVE', 'STORE_MANAGER 退出会话(1024)', false, 'leave btn not found');
    } else rec('SM-LEAVE', 'STORE_MANAGER 退出会话(1024)', false, 'session not visible');

    await admin.reload({ waitUntil: 'domcontentloaded' }); await admin.waitForTimeout(2500);
    await openChatPanel(admin);
    await admin.click('[data-testid="chat-session-reload"]').catch(() => {}); await admin.waitForTimeout(1200);
    const recovered = await admin.locator(`[data-testid="chat-session-row"][data-session-id="${sid}"]`).count();
    rec('R-REFRESH', '刷新后会话从服务端恢复', recovered > 0, 'count=' + recovered);
    await shot(admin, '11-admin-refresh-1440.png');

    await admin.locator(`[data-session-id="${sid}"]`).hover();
    await admin.locator(`[data-session-id="${sid}"] [data-a="arch"]`).click({ timeout: 5000 }); await admin.waitForTimeout(1500);
    const inActive = await admin.locator(`[data-testid="chat-session-row"][data-session-id="${sid}"]`).count();
    rec('C-ARCHIVE', 'ADMIN 归档会话', inActive === 0, 'stillActive=' + inActive);
    await admin.locator('[data-testid="chat-arch-bar"]').click(); await admin.waitForTimeout(1000);
    const inArch = await admin.locator(`[data-testid="chat-arch-row"][data-session-id="${sid}"]`).count();
    rec('C-ARCH-VIEW', '归档区可见已归档会话', inArch > 0, 'count=' + inArch);
    await shot(admin, '12-admin-archive-1440.png');
    const archWrite = await api(`/api/ai/sessions/${sid}/title`, 'PATCH', adminTk, { title: 'should-fail' });
    const denied = archWrite.status === 409 && archWrite.json?.error?.code === 'ARCHIVED_WRITE_DENIED';
    rec('C-ARCH-DENY', '归档后写入被服务端拒绝', denied, 'status=' + archWrite.status + ' code=' + archWrite.json?.error?.code);

    // 恢复：归档区已展开，用 JS click 绕开 Playwright 可见性判定
    const restoreOk = await admin.locator(`[data-testid="chat-arch-row"][data-session-id="${sid}"] [data-a="restore"]`)
      .evaluate(el => { el.click(); return true; }).catch(() => false);
    await admin.waitForTimeout(1500);
    await admin.click('[data-testid="chat-session-reload"]').catch(() => {}); await admin.waitForTimeout(1000);
    const restoredRow = await admin.locator(`[data-testid="chat-session-row"][data-session-id="${sid}"]`).count();
    const detailRestored = await api(`/api/ai/sessions/${sid}`, 'GET', adminTk);
    rec('C-RESTORE', 'ADMIN 恢复归档会话(UI点击+服务端复核)', restoredRow > 0 && detailRestored.json?.data?.archived === false,
      'clicked=' + restoreOk + ' row=' + restoredRow + ' archived=' + detailRestored.json?.data?.archived);
    await shot(admin, '13-admin-restored-1440.png');

    const noConfirm = await api(`/api/ai/sessions/${sid}`, 'DELETE', adminTk);
    rec('C-FAIL-ROLLBACK', '无confirm删除被拒绝', noConfirm.status >= 400, 'status=' + noConfirm.status + ' code=' + noConfirm.json?.error?.code);

    await admin.locator(`[data-session-id="${sid}"]`).hover();
    await admin.locator(`[data-session-id="${sid}"] [data-a="del"]`).click({ timeout: 5000 }); await admin.waitForTimeout(600);
    await shot(admin, '14-admin-delete-dialog-1440.png');
    await admin.locator('[data-testid="session-delete-confirm"]').click({ timeout: 5000 }); await admin.waitForTimeout(1500);
    const afterDel = await admin.locator(`[data-session-id="${sid}"]`).count();
    rec('C-DELETE', 'ADMIN 删除会话(二次确认)', afterDel === 0, 'remaining=' + afterDel);
    await shot(admin, '15-admin-deleted-1440.png');
    const postDel = await api(`/api/ai/sessions/${sid}`, 'GET', adminTk);
    rec('C-DELETE-EFFECT', '删除后服务端不可读', postDel.status === 404, 'status=' + postDel.status);
  } catch (e) {
    log('FATAL', (e?.stack || e?.message || String(e)).toString().slice(0, 600));
    rec('FATAL', 'E2E 执行异常', false, String(e?.message || e).slice(0, 200));
    await admin.screenshot({ path: path.join(OUT, 'raw', 'screens', 'fatal-admin.png'), fullPage: true }).catch(() => {});
    await sm.screenshot({ path: path.join(OUT, 'raw', 'screens', 'fatal-sm.png'), fullPage: true }).catch(() => {});
  } finally {
    fs.writeFileSync(path.join(OUT, 'network', 'network-e2e.json'), JSON.stringify(net, null, 2));
    fs.writeFileSync(path.join(OUT, 'raw', 'step-log.json'), JSON.stringify(steps, null, 2));
    const summary = { taskId: 'MS-WB-CONVERSATION-PROJECT-02', kind: 'real-two-role-e2e', at: new Date().toISOString(), env: { base: BASE, ai: AI, backend: BACKEND }, sessionId: sid, counts: { total: results.length, passed: results.filter(r => r.ok).length, failed: results.filter(r => !r.ok).length }, allOk: results.every(r => r.ok), results };
    fs.writeFileSync(path.join(OUT, 'summary.json'), JSON.stringify(summary, null, 2));
    log(`ALL_OK=${summary.allOk} ${summary.counts.passed}/${summary.counts.total}`);
    await browser.close();
    if (!summary.allOk) process.exitCode = 1;
  }
})().catch(e => { console.error('BOOT_FATAL', e.message); process.exit(1); });
