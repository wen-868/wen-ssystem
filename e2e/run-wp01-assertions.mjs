import { chromium } from 'playwright';
import fs from 'node:fs';

/**
 * MS-WB-PROTOTYPE12-PARITY-IMPLEMENT-01 · WP-01 23 工单断言实跑（墨实施卡）
 * fail-closed：异常/缺证据一律 FAIL 或 UNVERIFIED，不吞错、不 catch(()=>true)
 * 凭据仅从 gitignored env 读取到内存，不写入任何证据文件
 * 与 ACCEPTANCE-01 断言完全一致，不放宽；OUT 指向本卡证据目录。
 */

const OUT = 'D:/Users/ZXQL/ZXQL-WORK/projects/ms/evidence/MS-WB-PROTOTYPE12-PARITY-IMPLEMENT-01';
const FRONT = 'http://127.0.0.1:15173';
const ENV_FILE = 'D:/Users/ZXQL/ZXQL-WORK/.local/MS-WB-PROTOTYPE12-DATA-FIX-D-DEMO-CLEANUP-01.env';
const VIEWPORTS = [
  { name: '1440x1000', width: 1440, height: 1000 },
  { name: '1024x768', width: 1024, height: 768 }
];

const spec = JSON.parse(fs.readFileSync(OUT + '/tickets/wp01-red-spec.json', 'utf8'));
const env = {};
for (const line of fs.readFileSync(ENV_FILE, 'utf8').split(/\r?\n/)) {
  const m = line.match(/^([A-Z0-9_]+)=(.*)$/);
  if (m) env[m[1]] = m[2];
}
const user = env.E2E_SUPER_ADMIN_USERNAME;
const pass = env.E2E_SUPER_ADMIN_PASSWORD;
if (!user || !pass) throw new Error('缺少 SUPER_ADMIN 凭据，fail-closed');

// 真实业务 ID 解析（动态参数路由）：从 DB 读真实记录，不构造假 ID
import mysql from 'mysql2/promise';
const REAL_IDS = {};
async function resolveRealIds() {
  const conn = await mysql.createConnection({ host: '127.0.0.1', port: 3307, user: 'root', password: '', database: 'ms_demo_cleanup_e2e' });
  const [bills] = await conn.query('SELECT bill_no FROM t_sale_bill ORDER BY id LIMIT 1');
  REAL_IDS.billNo = bills[0]?.bill_no || null;
  const [transfers] = await conn.query('SELECT id FROM t_transfer_order ORDER BY id DESC LIMIT 1');
  REAL_IDS.transferId = transfers[0]?.id || null;
  const [shifts] = await conn.query('SELECT shift_no FROM t_shift ORDER BY id DESC LIMIT 1');
  REAL_IDS.shiftId = shifts[0]?.shift_no || null;
  await conn.end();
}
await resolveRealIds();

function resolveRoute(prodRoute) {
  let route = '/' + (prodRoute || '').replace(/^\//, '');
  if (route.includes(':billNo')) {
    if (!REAL_IDS.billNo) return { route, unverified: 'no-real-billNo' };
    return { route: route.replace(':billNo', REAL_IDS.billNo) };
  }
  if (route.includes(':id')) {
    // inventory-transfer/edit|detail → transferId; pos/shift → shiftId
    const id = route.includes('shift') ? REAL_IDS.shiftId : REAL_IDS.transferId;
    if (!id) return { route, unverified: 'no-real-id' };
    return { route: route.replace(':id', String(id)) };
  }
  return { route };
}

const browser = await chromium.launch({ headless: true });
const results = [];
// 凭据零入证据：控制台/网络文本中的 token 一律脱敏后再落盘
const redact = (s) => String(s).replace(/([?&]token=)[A-Za-z0-9._~+/=-]{8,}/gi, '$1[REDACTED]').replace(/("token"\s*:\s*")[A-Za-z0-9._~+/=-]{8,}/gi, '$1[REDACTED]');

for (const vp of VIEWPORTS) {
  const ctx = await browser.newContext({ viewport: { width: vp.width, height: vp.height } });
  const page = await ctx.newPage();
  const consoleErrors = [];
  const apiFailures = [];
  page.on('console', m => { if (m.type() === 'error') consoleErrors.push(m.text().slice(0, 200)); });
  page.on('response', r => { if (r.status() >= 400) apiFailures.push({ status: r.status(), url: r.url().slice(0, 200) }); });

  await page.goto(FRONT + '/login', { waitUntil: 'domcontentloaded', timeout: 60000 });
  await page.locator('input[placeholder="账号"]').first().fill(user);
  await page.locator('input[placeholder="密码"]').first().fill(pass);
  await page.getByRole('button', { name: /立即登录/ }).click();
  await page.waitForTimeout(4000);
  if (page.url().includes('/login')) throw new Error(`login-failed @${vp.name}`);

  for (const t of spec.specs) {
    const resolved = resolveRoute(t.prodRoute);
    const route = resolved.route;
    if (resolved.unverified) {
      results.push({ viewport: vp.name, ticket_id: t.ticket_id, route, status: 'UNVERIFIED', reason: 'dynamic-param-route-needs-real-business-id:' + resolved.unverified, assertions: [] });
      continue;
    }
    let row;
    try {
      consoleErrors.length = 0;
      apiFailures.length = 0;
      await page.goto(FRONT + route, { waitUntil: 'domcontentloaded', timeout: 30000 });
      // 等待路由 chunk 冷加载完成后再断言（1440 首屏 chunk 加载 >1200ms 导致 DOM-shell 假阴性；
      // 断言判据不变，仅让页面就绪后再取 DOM）
      await page.waitForSelector('.wb-shell', { timeout: 15000 }).catch(() => {});
      await page.waitForTimeout(1200);
      const dom = await page.evaluate(() => {
        const shell = document.querySelector('.wb-shell');
        const main = document.querySelector('.wb-main');
        const titleEl = document.querySelector('.top .name, .topbar .name, .page-title, .wb-top .name');
        const mr = main ? main.getBoundingClientRect() : null;
        const blocks = document.querySelectorAll('.el-table, .el-form, .el-card, .stat-card, .data-card, .panel').length;
        const hasDetail = !!document.querySelector('.el-descriptions, .detail-panel, .el-drawer, .el-dialog');
        const bodyLen = (document.body.innerText || '').trim().length;
        return { url: location.pathname, shellExists: !!shell, mainWidth: mr ? Math.round(mr.width) : 0, title: titleEl ? (titleEl.textContent || '').trim() : null, blocks, hasDetail, bodyLen };
      });
      const assertions = [];
      assertions.push({ id: 'DOM-shell', ok: dom.shellExists, actual: dom.shellExists });
      assertions.push({ id: 'DOM-main', ok: dom.mainWidth > 100, actual: dom.mainWidth });
      assertions.push({ id: 'DOM-no-login-redirect', ok: dom.url !== '/login', actual: dom.url });
      if (t.reason && t.reason.includes('prototype-fuse-layout')) {
        assertions.push({ id: 'DOM-fuse-sections', ok: dom.blocks >= 2, actual: dom.blocks });
      }
      if (t.reason && t.reason.includes('prototype-list-detail-fused')) {
        assertions.push({ id: 'DOM-list-detail-fused', ok: dom.hasDetail, actual: dom.hasDetail });
      }
      assertions.push({ id: 'NET-api-clean', ok: apiFailures.length === 0, actual: apiFailures.length, evidence: apiFailures.slice(0, 5).map((x) => ({ ...x, url: redact(x.url) })) });
      assertions.push({ id: 'JS-no-errors', ok: consoleErrors.length === 0, actual: consoleErrors.length, evidence: consoleErrors.slice(0, 5).map(redact) });
      assertions.push({ id: 'VIS-rendered', ok: dom.bodyLen > 30 && !!dom.title, actual: { bodyLen: dom.bodyLen, title: dom.title } });
      const failed = assertions.filter(a => !a.ok);
      row = { viewport: vp.name, ticket_id: t.ticket_id, route, prodName: t.prodName, reason: t.reason, status: failed.length === 0 ? 'PASS' : 'FAIL', failedAssertions: failed.map(a => a.id), assertions, dom };
    } catch (e) {
      row = { viewport: vp.name, ticket_id: t.ticket_id, route, status: 'FAIL', error: String(e).slice(0, 300), assertions: [] };
    }
    results.push(row);
  }
  await ctx.close();
}
await browser.close();

const summary = {
  generatedAt: new Date().toISOString(),
  task: 'MS-WB-PROTOTYPE12-PARITY-IMPLEMENT-01',
  frontend: FRONT,
  viewports: VIEWPORTS.map(v => v.name),
  ticketCount: spec.specs.length,
  realIds: REAL_IDS,
  byStatus: results.reduce((o, r) => { o[r.status] = (o[r.status] || 0) + 1; return o; }, {}),
  failOpenForbidden: true,
  failClosedNote: '异常/缺证据一律 FAIL 或 UNVERIFIED；无 catch(()=>true)；断言与 ACCEPTANCE-01 一致不放宽'
};
fs.writeFileSync(OUT + '/raw/32-wp01-assertions.json', JSON.stringify({ summary, results }, null, 2));
console.log(JSON.stringify(summary, null, 2));
