/**
 * MS-WB-PROTOTYPE12-PARITY-IMPLEMENT-01 · WP-01 双视口逐工单截图采集
 *
 * 目的（卡面 §三.6 / §四）：每工单双视口 PASS/UNVERIFIED→PASS 的真实截图证据。
 * - 只用服务端真实签发的会话（真实表单登录），不伪造 token。
 * - 截图前断言：页面已渲染（.wb-shell 可见 + .wb-main 宽度>100 + 标题非空），
 *   否则记 ok:false + reason，不产出"看起来正常"的空截图充数。
 * - 动态参数路由用隔离库真实业务 ID（billNo/transferId/shiftId），不构造假 ID。
 * - 凭据仅从 gitignored env 读入内存，不写入任何证据文件。
 */
import { chromium } from 'playwright';
import fs from 'node:fs';
import path from 'node:path';
import mysql from 'mysql2/promise';

const OUT = process.env.E2E_OUT || 'D:/Users/ZXQL/ZXQL-WORK/projects/ms/evidence/MS-WB-PROTOTYPE12-PARITY-IMPLEMENT-01';
const FRONT = process.env.E2E_FRONT || 'http://127.0.0.1:15174';
const ENV_FILE = 'D:/Users/ZXQL/ZXQL-WORK/.local/MS-WB-PROTOTYPE12-DATA-FIX-D-DEMO-CLEANUP-01.env';
const VIEWPORTS = [
  { name: '1440x1000', width: 1440, height: 1000 },
  { name: '1024x768', width: 1024, height: 768 }
];

const spec = JSON.parse(fs.readFileSync(OUT + '/tickets/wp01-red-spec.json', 'utf8'));
const env = {};
for (const line of fs.readFileSync(ENV_FILE, 'utf8').split(/\r?\n/)) {
  const m = line.match(/^([A-Z0-9_]+)=(.*)$/); if (m) env[m[1]] = m[2];
}
const user = env.E2E_SUPER_ADMIN_USERNAME;
const pass = env.E2E_SUPER_ADMIN_PASSWORD;
if (!user || !pass) throw new Error('缺少 SUPER_ADMIN 凭据，fail-closed');

// 真实业务 ID（隔离库）
const REAL_IDS = {};
{
  const conn = await mysql.createConnection({ host: '127.0.0.1', port: 3307, user: 'root', password: '', database: 'ms_demo_cleanup_e2e' });
  const [bills] = await conn.query('SELECT bill_no FROM t_sale_bill ORDER BY id LIMIT 1');
  REAL_IDS.billNo = bills[0]?.bill_no || null;
  const [tr] = await conn.query('SELECT id FROM t_transfer_order ORDER BY id DESC LIMIT 1');
  REAL_IDS.transferId = tr[0]?.id || null;
  const [sh] = await conn.query('SELECT shift_no FROM t_shift ORDER BY id DESC LIMIT 1');
  REAL_IDS.shiftId = sh[0]?.shift_no || null;
  await conn.end();
}
function resolveRoute(prodRoute) {
  let route = '/' + (prodRoute || '').replace(/^\//, '');
  if (route.includes(':billNo')) {
    if (!REAL_IDS.billNo) return { route, unverified: 'no-real-billNo' };
    return { route: route.replace(':billNo', REAL_IDS.billNo) };
  }
  if (route.includes(':id')) {
    const id = route.includes('shift') ? REAL_IDS.shiftId : REAL_IDS.transferId;
    if (!id) return { route, unverified: 'no-real-id' };
    return { route: route.replace(':id', String(id)) };
  }
  return { route };
}

const shotDir = path.join(OUT, 'screenshots');
fs.mkdirSync(path.join(shotDir, 'production'), { recursive: true });

const results = [];
const browser = await chromium.launch({ headless: true });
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
  await page.waitForFunction(() => !location.href.includes('/login'), { timeout: 15000 });
  await page.waitForTimeout(2000);

  for (const t of spec.specs) {
    const resolved = resolveRoute(t.prodRoute);
    const route = resolved.route;
    const row = { viewport: vp.name, ticket_id: t.ticket_id, route, prodName: t.prodName };
    if (resolved.unverified) {
      row.ok = false; row.status = 'UNVERIFIED'; row.reason = 'dynamic-param-route-needs-real-business-id:' + resolved.unverified;
      results.push(row); continue;
    }
    try {
      consoleErrors.length = 0; apiFailures.length = 0;
      await page.goto(FRONT + route, { waitUntil: 'domcontentloaded', timeout: 30000 });
      await page.waitForSelector('.wb-shell', { timeout: 15000 }).catch(() => {});
      await page.waitForTimeout(1500);
      const dom = await page.evaluate(() => {
        const shell = document.querySelector('.wb-shell');
        const main = document.querySelector('.wb-main');
        const titleEl = document.querySelector('.page-title, .top .name, .topbar .name, .wb-top .name');
        const mr = main ? main.getBoundingClientRect() : null;
        const blocks = document.querySelectorAll('.el-table, .el-form, .el-card, .stat-card, .data-card, .panel').length;
        const hasDetail = !!document.querySelector('.el-descriptions, .detail-panel, .el-drawer, .el-dialog');
        const bodyLen = (document.body.innerText || '').trim().length;
        return { url: location.pathname, shellExists: !!shell, mainWidth: mr ? Math.round(mr.width) : 0, title: titleEl ? (titleEl.textContent || '').trim() : null, blocks, hasDetail, bodyLen };
      });
      const rendered = dom.shellExists && dom.mainWidth > 100 && dom.bodyLen > 30 && !!dom.title;
      row.dom = dom;
      row.consoleErrors = consoleErrors.slice(0, 5).map(redact);
      row.apiFailures = apiFailures.slice(0, 5).map((x) => ({ ...x, url: redact(x.url) }));
      if (!rendered) {
        // 不渲染 ⇒ 不产出"看起来正常"的截图充数
        row.ok = false; row.status = 'FAIL'; row.reason = 'not-rendered';
        results.push(row); continue;
      }
      const file = path.join(shotDir, 'production', `${vp.name}__${t.prodName}.png`);
      await page.screenshot({ path: file, fullPage: false });
      row.ok = true; row.status = 'RENDER_PASS';
      row.file = path.relative(OUT, file).replace(/\\/g, '/');
      row.sha256 = (await import('node:crypto')).createHash('sha256').update(fs.readFileSync(file)).digest('hex');
      results.push(row);
    } catch (e) {
      row.ok = false; row.status = 'FAIL'; row.reason = String(e?.message || e).slice(0, 200);
      results.push(row);
    }
  }
  await ctx.close();
}
await browser.close();

const summary = {
  generatedAt: new Date().toISOString(),
  task: 'MS-WB-PROTOTYPE12-PARITY-IMPLEMENT-01',
  kind: 'dual-viewport-screenshots',
  frontend: FRONT,
  viewports: VIEWPORTS.map(v => v.name),
  ticketCount: spec.specs.length,
  realIds: REAL_IDS,
  counts: {
    total: results.length,
    renderPass: results.filter(r => r.ok).length,
    fail: results.filter(r => r.status === 'FAIL').length,
    unverified: results.filter(r => r.status === 'UNVERIFIED').length
  },
  failClosedNote: '未渲染不截图充数；动态参数路由不构造假 ID；凭据零入证据'
};
fs.writeFileSync(OUT + '/raw/43-screenshots-index.json', JSON.stringify({ summary, results }, null, 2));
console.log(JSON.stringify(summary, null, 2));
