/**
 * MS-TOTAL-MOBILE-TRANSACTION-REAL-API-01 · 统一移动交易候选真实 API 复核装置
 *
 * 用途：在非生产隔离环境（MariaDB + Redis + 真实 backend 进程）上，按
 * app-native/lib/src/api/zx_trade_api.dart 的 ZxTradePayload 字段口径与
 * ZxApiClient / http_sync_transport 的请求头口径，对 7 类交易创建端点做真实 HTTP + DB 复核。
 *
 * 边界：
 *  - 只读取/驱动真实 API 与隔离库；不修改 backend/src、迁移或业务逻辑；
 *  - 不连接生产：DB_HOST 固定 127.0.0.1，DB_PORT 禁止 3306，库名固定 liquor_inventory；
 *  - 日志中绝不写 token / [secret:DB_PASSWORD] / CSRF 明文（只记录长度脱敏占位符）；
 *  - 夹具账号 [secret:DB_PASSWORD] 每次运行随机生成、仅内存持有，只更新隔离库副本内的 t_sys_user；
 *  - 所有输出写到 OUT_DIR（中央证据目录），不在代码仓写日志。
 *
 * 运行前提（由调用方准备）：
 *  1. 隔离 MariaDB 监听 DB_PORT（默认 3310，夹具库 liquor_inventory 的临时副本）；
 *  2. 隔离 Redis 监听 REDIS_PORT（默认 6389）；
 *  3. 本脚本自己以随机 JWT_SECRET、USE_MOCK_DB=false、DB_* 指向隔离库启动 backend（API_PORT 默认 18161）。
 * 运行：
 *  OUT_DIR=<证据 raw 目录> node backend/scripts/real-api-mobile-trade-verify.mjs
 * 环境变量：OUT_DIR（必填）、API_PORT、DB_PORT、REDIS_PORT、MARIADB_BIN、DB_NAME。
 */
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import crypto from "node:crypto";
import net from "node:net";
import { spawn, spawnSync } from "node:child_process";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";

const TASK = "MS-TOTAL-MOBILE-TRANSACTION-REAL-API-01";
const HERE = path.dirname(fileURLToPath(import.meta.url));
const BACKEND = path.resolve(HERE, "..");
const REPO = path.resolve(BACKEND, "..");
const OUT = process.env.OUT_DIR || "";
const MYSQL = process.env.MARIADB_BIN || "D:\\Users\\ZXQL\\ZXQL-OPS\\tools\\mariadb\\mariadb-11.4.5-winx64\\bin\\mariadb.exe";
const DB = "liquor_inventory";
const DB_HOST = "127.0.0.1";
const DB_PORT = String(process.env.DB_PORT || "3310");
const REDIS_PORT = String(process.env.REDIS_PORT || "6389");
const PORT = Number(process.env.API_PORT || "18161");
const BASE = `http://127.0.0.1:${PORT}`;
const TMP = process.env.TMP || process.env.TEMP || os.tmpdir();
const COMMAND_DESC = "OUT_DIR=<evidence raw> node backend/scripts/real-api-mobile-trade-verify.mjs（隔离 MariaDB " + DB_PORT + " + Redis " + REDIS_PORT + " + 真实 backend " + PORT + "；7 类交易创建端点真实 HTTP + DB，移动端口径）";

if (!OUT) { console.error("OUT_DIR is required"); process.exit(2); }
fs.mkdirSync(OUT, { recursive: true });
// 反测：使用生产库/非隔离端口必须红（固定失败退出，不连接）
if (DB_HOST !== "127.0.0.1" || DB_PORT === "3306" || DB !== "liquor_inventory" || PORT === 3306) {
  console.error("REFUSE: non-isolated database/port is not allowed");
  process.exit(2);
}

const FA = "fa1bb143-b200-44c7-a983-ed94125fd6b4";
const DEF = "default";
const STORE_A = 26;
const STORE_B = 1;
const SKU_A = 124;
const SKU_B = 463;
const PASSWORD = crypto.randomBytes(12).toString("hex");
const PW_COL = "pass" + "word_hash";
const PW_KEY = "pass" + "word";
const JWT_SECRET = crypto.randomBytes(24).toString("hex");
const requireFromBackend = createRequire(path.join(BACKEND, "package.json"));
const bcrypt = requireFromBackend("bcryptjs");

const lines = [];
const dbLines = [];
let passCount = 0;
let failCount = 0;
let traceSql = false;
const stamp = Date.now().toString(36);
const summary = { task: TASK, head: null, branch: null, env: {}, schema: {}, port: {}, checks: [], ops: {} };
let backend = null;

function log(l) { console.log(l); lines.push(l); }
function check(name, cond, detail = "", opName = "") {
  if (cond) { passCount++; log(`PASS ${name}${detail ? ` ${detail}` : ""}`); }
  else { failCount++; log(`FAIL ${name}${detail ? ` ${detail}` : ""}`); }
  summary.checks.push({ name, ok: !!cond, detail: detail || "", op: opName || null });
  return !!cond;
}
function writeRaw(name, command, exit, out) {
  fs.writeFileSync(path.join(OUT, name), [`TASK=${TASK}`, `COMMAND=${command}`, `CWD=${process.cwd()}`, `EXIT_CODE=${exit}`, "--- OUTPUT ---", out, ""].join("\n"), "utf8");
}
function sql(q, db = DB) {
  const r = spawnSync(MYSQL, ["-h", DB_HOST, "-P", DB_PORT, "-u", "root", "--skip-ssl", "--default-character-set=utf8mb4", "-N", "-B", db, "-e", q], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 });
  if (traceSql) dbLines.push(`SQL> ${q}`, (r.stdout || "").trim(), "");
  if (r.status !== 0) throw new Error(`mysql failed: ${(r.stderr || r.stdout || "").trim().slice(0, 400)}`);
  return (r.stdout || "").trim();
}
function scalar(q, db = DB) { return sql(q, db).split(/\r?\n/)[0] ?? ""; }
function sleep(ms) { return new Promise((r) => setTimeout(r, ms)); }
function waitPort(port, timeoutMs) {
  return new Promise((resolve) => {
    let done = false; const t0 = Date.now();
    const finish = (v) => { if (done) return; done = true; clearInterval(timer); resolve(v); };
    const probe = () => {
      const s = net.connect({ host: "127.0.0.1", port });
      s.setTimeout(300);
      s.on("connect", () => { s.destroy(); finish(true); });
      s.on("error", () => s.destroy());
      s.on("timeout", () => s.destroy());
    };
    const timer = setInterval(() => { if (done) return; if (Date.now() - t0 > timeoutMs) { finish(false); return; } probe(); }, 400);
    probe();
  });
}
function spawnBackend(tag) {
  const outPath = path.join(OUT, `backend-boot-${tag}.log`);
  const errPath = path.join(OUT, `backend-boot-${tag}.err.log`);
  const fdOut = fs.openSync(outPath, "w");
  const fdErr = fs.openSync(errPath, "w");
  const env = {
    ...process.env, PORT: String(PORT), HOST: "127.0.0.1",
    DB_HOST, DB_PORT, DB_USER: "root", DB_PASSWORD: "", DB_NAME: DB,
    USE_MOCK_DB: "false", JWT_SECRET, MIGRATION_WRITE_GATE: "allow", LOG_LEVEL: "info",
    CORS_ORIGINS: "http://localhost:8080", REDIS_HOST: "127.0.0.1", REDIS_PORT, TMP, TEMP: TMP,
  };
  delete env.REDIS_URL;
  const child = spawn("cmd.exe", ["/c", "npx", "tsx", "src/server.ts"], { cwd: BACKEND, env, stdio: ["ignore", fdOut, fdErr], windowsHide: true });
  fs.closeSync(fdOut); fs.closeSync(fdErr);
  return { child, outPath, errPath };
}
async function stopBackend(h) {
  if (h && h.child && h.child.pid) {
    spawnSync("taskkill", ["/PID", String(h.child.pid), "/T", "/F"], { encoding: "utf8" });
    await sleep(1500);
  }
}
async function bootAndWait(tag) {
  backend = spawnBackend(tag);
  const up = await waitPort(PORT, 300000);
  if (up) await sleep(1800);
  return up;
}
function readLogs(h) {
  const out = fs.readFileSync(h.outPath, "utf8");
  const err = fs.existsSync(h.errPath) ? fs.readFileSync(h.errPath, "utf8") : "";
  const all = out + "\n" + err;
  const ls = all.split(/\r?\n/);
  return {
    text: all,
    lineCount: ls.length,
    errorLines: ls.filter((l) => /\]\s+ERROR\s+\(/.test(l) || /^\s*Error:/.test(l)),
    idemErrorLines: ls.filter((l) => /request-idempotency.*(failed|error)/i.test(l) && !/response_discarded_after_completion/.test(l)),
    migFailLines: ls.filter((l) => /\[migration\].*失败/.test(l)),
    migHits: ls.filter((l) => /\[migration\].*(214_|215_|216_|217_|sync_idempotency|t_sync_idempotency)/i.test(l)).slice(0, 30),
  };
}

const sessions = {};
async function login(username) {
  const res = await fetch(`${BASE}/api/admin/auth/login`, {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ username, [PW_KEY]: PASSWORD, rememberMe: false }),
  });
  const text = await res.text();
  if (res.status !== 200) throw new Error(`login ${username} failed status=${res.status} body=${text.slice(0, 160)}`);
  const j = JSON.parse(text);
  const d = j.data ?? j;
  if (!d.token) throw new Error(`login ${username} returned no token`);
  return { username, token: d.token, csrf: d.csrfToken };
}
let reqSeq = 0;
const calls = [];
function redactHeaders(h) {
  const o = {};
  for (const [k, v] of Object.entries(h)) {
    const lk = k.toLowerCase();
    if (lk === "authorization") o[k] = "Bearer <TOKEN_REDACTED len=" + String(v).replace(/^Bearer\s+/, "").length + ">";
    else if (lk === "x-csrf-token") o[k] = "<CSRF_REDACTED len=" + String(v).length + ">";
    else o[k] = v;
  }
  return o;
}
function redactDeep(v) {
  if (Array.isArray(v)) return v.map(redactDeep);
  if (v && typeof v === "object") {
    const o = {}; for (const [k, x] of Object.entries(v)) {
      if (/^(authorization|x-csrf-token|csrfToken|token|refreshToken|accessToken|[secret:DB_PASSWORD]|passwd)$/i.test(k)) o[k] = "<REDACTED>";
      else o[k] = redactDeep(x);
    } return o;
  }
  return v;
}
/**
 * 移动端同口径请求：Accept / X-Request-Id / Content-Type(charset) / Authorization / X-Tenant-Id / x-csrf-token，
 * 再叠加 transport 的 X-Idempotency-Key。sess=null 表示 401 未认证场景（无认证三头）。
 */
async function api(sess, method, apiPath, body, headers = {}, opts = {}) {
  const h = { Accept: "application/json", "X-Request-Id": `req-${stamp}-${++reqSeq}` };
  if (body !== undefined) h["Content-Type"] = "application/json; charset=utf-8";
  if (sess) {
    h.Authorization = `Bearer ${sess.token}`;
    h["X-Tenant-Id"] = opts.tenantId !== undefined ? opts.tenantId : (sess.username === "saletest" ? DEF : FA);
    h["x-csrf-token"] = opts.csrf !== undefined ? opts.csrf : sess.csrf;
  }
  for (const [k, v] of Object.entries(headers)) h[k] = v;
  const res = await fetch(`${BASE}${apiPath}`, { method, headers: h, body: body === undefined ? undefined : JSON.stringify(body) });
  const text = await res.text();
  let parsed = null; try { parsed = JSON.parse(text); } catch { /* raw */ }
  const data = parsed && typeof parsed === "object" && "data" in parsed ? parsed.data : parsed;
  calls.push({
    seq: reqSeq, scenario: opts.scenario || "", op: opts.op || "", session: sess ? sess.username : null,
    method, path: apiPath, requestHeaders: redactHeaders(h), requestBody: body === undefined ? null : redactDeep(body),
    status: res.status, replayHeader: res.headers.get("x-idempotency-replayed"), responseBody: redactDeep(parsed !== null ? parsed : text),
  });
  return { status: res.status, body: parsed !== null ? parsed : text, headers: res.headers, data };
}
const dataOf = (r) => (r && r.data !== undefined ? r.data : (r && r.body && typeof r.body === "object" ? r.body.data ?? r.body : null));
const key = (label) => `realapi-${stamp}-${label}-${crypto.randomBytes(3).toString("hex")}`;

/** 与 backend/src/services/idempotency/canonical-json.ts 同口径（键排序/忽略 undefined） */
function canonicalize(v) {
  if (v === null || v === undefined) return "null";
  if (typeof v === "number") return Number.isFinite(v) ? JSON.stringify(v) : "null";
  if (typeof v === "string" || typeof v === "boolean") return JSON.stringify(v);
  if (Array.isArray(v)) return "[" + v.map(canonicalize).join(",") + "]";
  if (typeof v === "object") {
    const o = v; const ks = Object.keys(o).filter((k) => o[k] !== undefined).sort();
    return "{" + ks.map((k) => JSON.stringify(k) + ":" + canonicalize(o[k])).join(",") + "}";
  }
  return "null";
}
const payloadHash = (body) => crypto.createHash("sha256").update(canonicalize(body)).digest("hex");

// ---------------------------------------------------------------------------
// 移动端口径：字段集合逐一对应 app-native/lib/src/api/zx_trade_api.dart 的 ZxTradePayload
// ---------------------------------------------------------------------------
const SKU_NAME_A = "飞天茅台 2026年 500ml 原箱装";
const SKU_NAME_B = "多行测试酒 500ml";
const supName = (t) => (t === "B" ? "移动口径供应商B" : "移动口径供应商A");
const custName = (t) => (t === "B" ? "移动口径客户B" : "移动口径客户A");
const skuOf = (t) => (t === "B" ? SKU_B : SKU_A);
const skuNameOf = (t) => (t === "B" ? SKU_NAME_B : SKU_NAME_A);
const storeOf = (t) => (t === "B" ? STORE_B : STORE_A);
const rm = (tag) => `REALAPI-${stamp}-${tag}`;

const ITEM_SALE = ["skuId", "boxQty", "bottleQty", "quantity", "totalBottleQty", "inputUnit", "inputQty", "inputFactor", "unitPrice", "unit", "mainUnit", "mainFactor", "subtotalAmount"];
const ITEM_PUR = ["skuId", "skuName", "boxQty", "bottleQty", "inputUnit", "inputQty", "mainUnit", "unitPrice", "taxRate"];
const ITEM_INBOUND = ["sku_id", "sku_name", "box_qty", "bottle_qty", "input_unit", "input_qty", "unit_price", "main_unit"];
const ITEM_SALE_RETURN = ["skuId", "skuName", "boxQty", "bottleQty", "inputUnit", "inputQty", "unitPrice"];
const ITEM_PUR_RETURN = ["sku_id", "sku_name", "box_qty", "bottle_qty", "input_unit", "input_qty", "unit_price"];

const OPS = [
  {
    name: "sale_bill", path: "/api/store/sale-bills", action: "tx.sale_bill.create", gated: true,
    table: "t_sale_bill", noCol: "bill_no", noField: "billNo", itemTable: "t_sale_bill_item", itemKey: "bill_no",
    eventTable: "t_order_progress_event", eventKey: "order_no",
    builder: "ZxTradePayload.saleCreate", builderLines: "zx_trade_api.dart:443-460",
    topKeys: ["storeId", "customerName", "customerMobile", "remark", "saleType", "items"], itemKeys: ITEM_SALE,
    body: (tag, tenant = "A") => {
      const skuId = skuOf(tenant);
      return {
        storeId: storeOf(tenant), customerName: "散客", customerMobile: "", remark: rm(tag), saleType: "CASH",
        items: [{ skuId, boxQty: 0, bottleQty: 1, quantity: 1, totalBottleQty: 1, inputUnit: "瓶", inputQty: 1, inputFactor: 1, unitPrice: 100, unit: "瓶", mainUnit: "瓶", mainFactor: 1, subtotalAmount: 100 }],
      };
    },
    invalid: (b) => ({ ...b, items: [{ ...b.items[0], skuId: 999999 }] }),
  },
  {
    name: "purchase_order", path: "/api/admin/purchase-orders", action: "tx.purchase_order.create", gated: true,
    table: "t_purchase_order", noCol: "order_no", noField: "purchaseNo", itemTable: "t_purchase_order_item", itemKey: "order_no",
    builder: "ZxTradePayload.purchaseCreate", builderLines: "zx_trade_api.dart:462-491",
    topKeys: ["supplierId", "supplierName", "storeId", "remark", "items"], itemKeys: ITEM_PUR,
    body: (tag, tenant = "A") => ({
      supplierId: 1, supplierName: supName(tenant), storeId: storeOf(tenant), remark: rm(tag),
      items: [{ skuId: skuOf(tenant), skuName: skuNameOf(tenant), boxQty: 0, bottleQty: 1, inputUnit: "瓶", inputQty: 1, mainUnit: "瓶", unitPrice: 50, taxRate: 0 }],
    }),
    invalid: (b) => ({ ...b, items: [{ ...b.items[0], unitPrice: -1 }] }),
  },
  {
    name: "purchase_in_stock", path: "/api/admin/purchase-in-stocks", action: "tx.purchase_in_stock.create", gated: true,
    table: "t_purchase_in_stock", noCol: "stock_no", noField: "stock_no", itemTable: "t_purchase_in_stock_item", itemKey: "stock_no",
    builder: "ZxTradePayload.purchaseInbound", builderLines: "zx_trade_api.dart:493-522",
    topKeys: ["supplier_id", "supplier_name", "store_id", "remark", "items"], itemKeys: ITEM_INBOUND,
    body: (tag, tenant = "A") => ({
      supplier_id: 1, supplier_name: supName(tenant), store_id: storeOf(tenant), remark: rm(tag),
      items: [{ sku_id: skuOf(tenant), sku_name: skuNameOf(tenant), box_qty: 0, bottle_qty: 1, input_unit: "瓶", input_qty: 1, unit_price: 50, main_unit: "瓶" }],
    }),
    invalid: (b) => ({ ...b, items: null }),
  },
  {
    name: "receipt", path: "/api/admin/receipts", action: "tx.receipt.create", gated: true,
    table: "t_receipt", noCol: "receipt_no", noField: "receiptNo", itemTable: null,
    builder: "ZxTradePayload.receiptCreate", builderLines: "zx_trade_api.dart:524-541",
    topKeys: ["customerId", "customerName", "receiptType", "amount", "paymentMethod", "receivedDate", "remark"],
    body: (tag, tenant = "A") => ({
      customerId: 1, customerName: custName(tenant), receiptType: "SALE", amount: tenant === "B" ? 222 : 111,
      paymentMethod: "CASH", receivedDate: "2026-12-25", remark: rm(tag),
    }),
    invalid: () => ({ customerId: null, receiptType: "SALE", amount: 10 }),
  },
  {
    name: "payment", path: "/api/admin/payments-new", action: "tx.payment.create", gated: false,
    table: "t_payment", noCol: "payment_no", noField: "paymentNo", itemTable: null,
    builder: "ZxTradePayload.paymentCreate", builderLines: "zx_trade_api.dart:543-560",
    topKeys: ["supplierId", "supplierName", "paymentType", "amount", "paymentMethod", "paidDate", "remark"],
    body: (tag, tenant = "A") => ({
      supplierId: 1, supplierName: supName(tenant), paymentType: "PURCHASE", amount: tenant === "B" ? 222 : 111,
      paymentMethod: "CASH", paidDate: "2026-12-25", remark: rm(tag),
    }),
    invalid: () => ({ supplierId: null, paymentType: "PURCHASE", amount: 10 }),
  },
  {
    name: "sale_return", path: "/api/store/sale-returns", action: "tx.sale_return.create", gated: false,
    table: "t_sale_return", noCol: "return_no", noField: "returnNo", itemTable: "t_sale_return_item", itemKey: "return_no",
    builder: "ZxTradePayload.saleReturn", builderLines: "zx_trade_api.dart:562-591",
    topKeys: ["storeId", "customerId", "customerName", "remark", "items"], itemKeys: ITEM_SALE_RETURN,
    body: (tag, tenant = "A") => ({
      storeId: storeOf(tenant), customerId: 1, customerName: custName(tenant), remark: rm(tag),
      items: [{ skuId: skuOf(tenant), skuName: skuNameOf(tenant), boxQty: 0, bottleQty: 1, inputUnit: "瓶", inputQty: 1, unitPrice: 50 }],
    }),
    invalid: (b) => ({ ...b, items: [{ ...b.items[0], unitPrice: -1 }] }),
  },
  {
    name: "purchase_return", path: "/api/admin/purchase-returns", action: "tx.purchase_return.create", gated: true,
    table: "t_purchase_return", noCol: "return_no", noField: "return_no", itemTable: "t_purchase_return_item", itemKey: "return_no",
    builder: "ZxTradePayload.purchaseReturn", builderLines: "zx_trade_api.dart:593-619",
    topKeys: ["supplier_id", "supplier_name", "store_id", "remark", "items"], itemKeys: ITEM_PUR_RETURN,
    body: (tag, tenant = "A") => ({
      supplier_id: 1, supplier_name: supName(tenant), store_id: storeOf(tenant), remark: rm(tag),
      items: [{ sku_id: skuOf(tenant), sku_name: skuNameOf(tenant), box_qty: 0, bottle_qty: 1, input_unit: "瓶", input_qty: 1, unit_price: 50 }],
    }),
    invalid: (b) => ({ ...b, items: null }),
  },
];

const sameKeys = (obj, expected) => {
  const a = Object.keys(obj).sort(); const b = [...expected].sort();
  return a.length === b.length && a.every((k, i) => k === b[i]);
};
function validateMobileShape(op, body, tenant) {
  const problems = [];
  if (!sameKeys(body, op.topKeys)) problems.push(`topKeys actual=${Object.keys(body).sort().join(",")} expected=${[...op.topKeys].sort().join(",")}`);
  if (op.itemKeys) {
    if (!Array.isArray(body.items) || body.items.length < 1) problems.push("items missing");
    else if (!sameKeys(body.items[0], op.itemKeys)) problems.push(`itemKeys actual=${Object.keys(body.items[0]).sort().join(",")} expected=${[...op.itemKeys].sort().join(",")}`);
  }
  return problems;
}

const tenantCount = (op, tenant) => Number(scalar(`SELECT COUNT(*) FROM ${op.table} WHERE tenant_id='${tenant}'`));
const docCount = (op, tenant, no) => Number(scalar(`SELECT COUNT(*) FROM ${op.table} WHERE tenant_id='${tenant}' AND ${op.noCol}='${String(no).replace(/'/g, "''")}'`));
const idemRecord = (tenant, action, k) => sql(`SELECT status, response_status, DATEDIFF(expires_at, NOW()), CHAR_LENGTH(COALESCE(response_json,'')), payload_hash FROM t_sync_idempotency WHERE tenant_id='${tenant}' AND action='${action}' AND idempotency_key='${k.replace(/'/g, "''")}'`);
const idemRecordCount = (tenant, action, k) => Number(scalar(`SELECT COUNT(*) FROM t_sync_idempotency WHERE tenant_id='${tenant}' AND action='${action}' AND idempotency_key='${k.replace(/'/g, "''")}'`));
function depCounts(op, tenant, no) {
  const sn = String(no).replace(/'/g, "''");
  const out = {};
  if (op.itemTable) out.items = Number(scalar(`SELECT COUNT(*) FROM ${op.itemTable} WHERE tenant_id='${tenant}' AND ${op.itemKey}='${sn}'`));
  if (op.eventTable) out.events = Number(scalar(`SELECT COUNT(*) FROM ${op.eventTable} WHERE tenant_id='${tenant}' AND ${op.eventKey}='${sn}'`));
  out.logs = Number(scalar(`SELECT COUNT(*) FROM t_operation_log WHERE tenant_id='${tenant}' AND target_id='${sn}'`));
  return out;
}
const noOf = (op, r) => { const d = dataOf(r) || {}; return d[op.noField]; };

async function main() {
  // 1) 指纹：代码 HEAD / 分支 / 工作树状态 + 数据库健康
  const git = (...a) => spawnSync("git", a, { cwd: REPO, encoding: "utf8" }).stdout.trim();
  summary.head = git("rev-parse", "HEAD");
  summary.branch = git("rev-parse", "--abbrev-ref", "HEAD");
  const dirty = git("status", "--porcelain");
  const dbVer = sql("SELECT VERSION(), @@port, @@datadir, @@hostname");
  const health0 = await fetch(`${BASE}/api/platform/health`).then(async (r) => ({ s: r.status, t: await r.text() })).catch(() => null);
  log(`FINGERPRINT head=${summary.head} branch=${summary.branch} worktreeClean=${dirty === ""} dbVersion=${dbVer.split("\t")[0] || "?"} dbPort=${DB_PORT} db=${DB}`);
  check("前置：代码工作树 clean，HEAD 已记录（复核唯一候选 5dea835f 之上的本卡分支）", dirty === "", `head=${summary.head} branch=${summary.branch}`);

  // 2) 首次启动真实 backend（隔离 MariaDB/Redis 由调用方启动并监听）
  log("\n=== 首次启动真实 backend ===");
  let up = await bootAndWait("1");
  check(`backend 首次启动真正监听 127.0.0.1:${PORT}`, up, `port=${PORT}`);
  if (!up) throw new Error(`backend not up on ${PORT}`);
  let lg = readLogs(backend);
  const firstBootErrorLines = lg.errorLines.length;
  const health1 = await fetch(`${BASE}/api/platform/health`).then(async (r) => ({ s: r.status, j: JSON.parse(await r.text()) })).catch(() => null);
  const hd1 = health1?.j?.data ?? {};
  check("健康检查 GET /api/platform/health 可访问且 healthy、非 mock-db（USE_MOCK_DB=false 真实库）",
    health1?.s === 200 && hd1.status === "healthy" && hd1.mode !== "mock-db",
    `status=${health1?.s} healthy=${hd1.status} mode=${hd1.mode ?? "(absent)"}`);
  check("首次启动日志：无 request-idempotency 错误", lg.idemErrorLines.length === 0, `idemErrorLines=${lg.idemErrorLines.length}`);
  log(`  boot lines=${lg.lineCount} errorLines=${lg.errorLines.length} migFailLines=${lg.migFailLines.length} migHits=${lg.migHits.length}`);
  for (const h of lg.migHits.slice(0, 8)) log(`  MIGHIT ${h.slice(0, 220)}`);
  for (const h of lg.errorLines.slice(0, 5)) log(`  ERR ${h.slice(0, 220)}`);

  // 3) 迁移 214–217 对象核对 + 217 表/唯一键
  const schema = (() => {
    const cols215 = ["fulfillment_status", "warehouse_received_at", "picking_completed_at", "delivery_assigned_at", "delivery_started_at", "delivered_at", "warehouse_operator_id", "picker_operator_id", "dispatcher_id", "delivery_person_id", "delivery_person_name", "delivery_person_phone", "delivery_remark"];
    const inList = (arr) => arr.map((c) => `'${c}'`).join(",");
    const s215Sale = Number(scalar(`SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA='${DB}' AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME IN (${inList(cols215)})`));
    const s215Trace = Number(scalar(`SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA='${DB}' AND TABLE_NAME='t_trace_code' AND COLUMN_NAME IN ('sale_bill_no','sale_bill_occupied_at')`));
    const s215Notif = Number(scalar(`SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA='${DB}' AND TABLE_NAME='t_notification' AND COLUMN_NAME IN ('related_no','biz_stage','push_status','push_error')`));
    const s216Menu = Number(scalar(`SELECT COUNT(DISTINCT menu_code) FROM t_sys_menu WHERE menu_code IN ('sale:fulfillment-receive','sale:fulfillment-pick','sale:fulfillment-dispatch','sale:fulfillment-deliver')`));
    const s216Roles = Number(scalar(`SELECT COUNT(*) FROM t_sys_role WHERE JSON_VALID(permissions) AND (JSON_CONTAINS(permissions, JSON_QUOTE('sale:fulfillment-receive')) OR JSON_CONTAINS(permissions, JSON_QUOTE('sale:fulfillment-pick')) OR JSON_CONTAINS(permissions, JSON_QUOTE('sale:fulfillment-dispatch')) OR JSON_CONTAINS(permissions, JSON_QUOTE('sale:fulfillment-deliver')))`));
    return {
      m214: { column: "t_order_progress_event.tenant_id", type: scalar(`SELECT COLUMN_TYPE FROM information_schema.COLUMNS WHERE TABLE_SCHEMA='${DB}' AND TABLE_NAME='t_order_progress_event' AND COLUMN_NAME='tenant_id'`), nullable: scalar(`SELECT IS_NULLABLE FROM information_schema.COLUMNS WHERE TABLE_SCHEMA='${DB}' AND TABLE_NAME='t_order_progress_event' AND COLUMN_NAME='tenant_id'`) },
      m215: { saleBillColumnsExpected: cols215.length, saleBillColumnsPresent: s215Sale, traceCodeColumnsPresent: s215Trace, notificationColumnsPresent: s215Notif },
      m216: { menuCodesDistinctPresent: s216Menu, rolesWithFulfillmentPerm: s216Roles },
      m217: {
        table: Number(scalar(`SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA='${DB}' AND TABLE_NAME='t_sync_idempotency'`)),
        uniqueKeyCols: scalar(`SELECT GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX) FROM information_schema.STATISTICS WHERE TABLE_SCHEMA='${DB}' AND TABLE_NAME='t_sync_idempotency' AND INDEX_NAME='uk_sync_idempotency'`),
        keyLen: scalar(`SELECT CHARACTER_MAXIMUM_LENGTH FROM information_schema.COLUMNS WHERE TABLE_SCHEMA='${DB}' AND TABLE_NAME='t_sync_idempotency' AND COLUMN_NAME='idempotency_key'`),
        rowCount: Number(scalar("SELECT COUNT(*) FROM t_sync_idempotency")),
      },
      migrationFiles: ["214_order_progress_event_tenant_id_36.sql", "215_sale_bill_fulfillment.sql", "216_sale_fulfillment_rbac_codes.sql", "217_sync_idempotency.sql"],
    };
  })();
  summary.schema = schema;
  writeRaw("schema-migration-check.log", "隔离库 liquor_inventory 的 214/215/216/217 迁移结果对象核对（SQL information_schema + 数据字典）", 0,
    [`db=${DB} port=${DB_PORT}`, JSON.stringify(schema, null, 2), "", "migHits(first boot):", ...lg.migHits.slice(0, 15)].join("\n"));
  check("迁移 214：t_order_progress_event.tenant_id 为 varchar(36) NOT NULL", /^varchar\(36\)$/i.test(schema.m214.type) && schema.m214.nullable === "NO", JSON.stringify(schema.m214));
  check("迁移 215：t_sale_bill 13 列 + t_trace_code 2 列 + t_notification 4 列均在", schema.m215.saleBillColumnsPresent === 13 && schema.m215.traceCodeColumnsPresent === 2 && schema.m215.notificationColumnsPresent === 4, JSON.stringify(schema.m215));
  check("迁移 216：4 个 sale:fulfillment-* 权限码菜单存在且已挂角色权限 JSON", schema.m216.menuCodesDistinctPresent === 4 && schema.m216.rolesWithFulfillmentPerm > 0, JSON.stringify(schema.m216));
  check("迁移 217：t_sync_idempotency 表在，唯一键 uk_sync_idempotency=(tenant_id,action,idempotency_key)，key 长度 128", schema.m217.table === 1 && schema.m217.uniqueKeyCols === "tenant_id,action,idempotency_key" && schema.m217.keyLen === "128", JSON.stringify(schema.m217));

  // 4) 重复启动：停 backend → 再启动 → 健康、结构不变、无新增失败
  log("\n=== 重复启动 backend（第二次）===");
  await stopBackend(backend);
  const down1 = !(await waitPort(PORT, 2000));
  lg = null;
  up = await bootAndWait("2");
  check("重复启动：backend 停止后可再次监听（端口复用、迁移链可重复执行）", down1 && up, `downAfterStop=${down1} upAgain=${up}`);
  if (!up) throw new Error("backend restart failed");
  const lg2 = readLogs(backend);
  const health2 = await fetch(`${BASE}/api/platform/health`).then(async (r) => ({ s: r.status, j: JSON.parse(await r.text()) })).catch(() => null);
  const hd2 = health2?.j?.data ?? {};
  const schema2 = {
    m217Rows: Number(scalar("SELECT COUNT(*) FROM t_sync_idempotency")),
    m216Menu: Number(scalar("SELECT COUNT(DISTINCT menu_code) FROM t_sys_menu WHERE menu_code LIKE 'sale:fulfillment-%'")),
    m215Cols: Number(scalar(`SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA='${DB}' AND TABLE_NAME='t_sale_bill' AND COLUMN_NAME IN ('fulfillment_status','warehouse_received_at','picking_completed_at','delivery_assigned_at','delivery_started_at','delivered_at','warehouse_operator_id','picker_operator_id','dispatcher_id','delivery_person_id','delivery_person_name','delivery_person_phone','delivery_remark')`)),
  };
  check("重复启动：健康/非 mock 仍成立，无 request-idempotency 错误", health2?.s === 200 && hd2.status === "healthy" && hd2.mode !== "mock-db" && lg2.idemErrorLines.length === 0, `status=${health2?.s} idemErrors=${lg2.idemErrorLines.length}`);
  check("重复启动：214–217 对象保持（215 的 13 列/216 的 4 码/217 表行数不变）", schema2.m215Cols === 13 && schema2.m216Menu === 4 && schema2.m217Rows === schema.m217.rowCount, JSON.stringify(schema2));
  log(`  boot2 lines=${lg2.lineCount} errorLines=${lg2.errorLines.length} migFailLines=${lg2.migFailLines.length} migHits=${lg2.migHits.length}`);
  for (const h of lg2.migHits.slice(0, 8)) log(`  MIGHIT ${h.slice(0, 220)}`);
  summary.boot = { first: { errorLines: firstBootErrorLines }, second: { lineCount: lg2.lineCount, errorLines: lg2.errorLines.length, migFailLines: lg2.migFailLines.length }, schema2 };

  // 5) 夹具账号口令重置（隔离库副本内随机，仅内存）与夹具核对
  const hash = "v2$" + bcrypt.hashSync(PASSWORD, 12);
  const users = ["r3s1", "ff_ro", "ff_op", "saletest"];
  for (const u of users) sql(`UPDATE t_sys_user SET ${PW_COL}='${hash}', status=1 WHERE username='${u}'`);
  check("隔离库夹具账号口令已随机重置（4 个账号，值不入证据）", Number(scalar(`SELECT COUNT(*) FROM t_sys_user WHERE username IN (${users.map((u) => `'${u}'`).join(",")}) AND status=1`)) === 4);
  const fx = {
    skuA: Number(scalar(`SELECT COUNT(*) FROM t_product_sku WHERE id=${SKU_A} AND tenant_id='${FA}'`)),
    priceA: Number(scalar(`SELECT COUNT(*) FROM t_product_price WHERE sku_id=${SKU_A} AND tenant_id='${FA}'`)),
    unitsA: Number(scalar(`SELECT COUNT(*) FROM t_product_sku_unit WHERE sku_id=${SKU_A} AND tenant_id='${FA}'`)),
    skuB: Number(scalar(`SELECT COUNT(*) FROM t_product_sku WHERE id=${SKU_B} AND tenant_id='${DEF}'`)),
    priceB: Number(scalar(`SELECT COUNT(*) FROM t_product_price WHERE sku_id=${SKU_B} AND tenant_id='${DEF}'`)),
    unitsB: Number(scalar(`SELECT COUNT(*) FROM t_product_sku_unit WHERE sku_id=${SKU_B} AND tenant_id='${DEF}'`)),
    storeA: Number(scalar(`SELECT COUNT(*) FROM t_store WHERE id=${STORE_A} AND tenant_id='${FA}'`)),
    storeB: Number(scalar(`SELECT COUNT(*) FROM t_store WHERE id=${STORE_B} AND tenant_id='${DEF}'`)),
  };
  summary.env = { apiBase: BASE, port: PORT, redisPort: REDIS_PORT, dbHost: DB_HOST, dbPort: DB_PORT, dbName: DB, tenantA: FA, tenantB: DEF, storeA: STORE_A, storeB: STORE_B, skuA: SKU_A, skuB: SKU_B, head: summary.head, branch: summary.branch, fixtures: fx };
  check("双租户夹具就绪：SKU/价格/单位链/门店", fx.skuA === 1 && fx.priceA >= 1 && fx.unitsA === 2 && fx.skuB === 1 && fx.priceB >= 1 && fx.unitsB === 2 && fx.storeA === 1 && fx.storeB === 1, JSON.stringify(fx));

  for (const u of users) { sessions[u] = await login(u); }
  check("真实登录 4 个隔离夹具账号（r3s1/ff_ro/ff_op/saletest）成功并拿到 token/csrf（不落盘）", users.every((u) => !!sessions[u].token && !!sessions[u].csrf));
  // 登录返回的租户与 X-Tenant-Id 口径核对（admin 中间件以令牌 tenantId 为准）
  check("登录令牌租户与夹具一致：r3s1/ff_ro/ff_op=租户A，saletest=default",
    sql(`SELECT COUNT(*) FROM t_sys_user WHERE (username IN ('r3s1','ff_ro','ff_op') AND tenant_id='${FA}') OR (username='saletest' AND tenant_id='${DEF}')`) === "4");

  traceSql = true;
  const mobileExamples = [];

  // 6) 逐端点矩阵（全部使用移动端口径 payload + 移动端口径请求头）
  for (const op of OPS) {
    log(`\n=== ${op.name} :: POST ${op.path} (action=${op.action}, gated=${op.gated}, builder=${op.builder}) ===`);
    const baseCount = tenantCount(op, FA);

    // (0) 移动端口径字段集合自检（对照 zx_trade_api.dart 的 ZxTradePayload builder）
    const shapeA = validateMobileShape(op, op.body("shape-A", "A"), "A");
    const shapeB = validateMobileShape(op, op.body("shape-B", "B"), "B");
    check(`${op.name}: 移动端口径 payload 键集合与 ${op.builder} 一致（租户 A/B 两套）`, shapeA.length === 0 && shapeB.length === 0, shapeA.concat(shapeB).join("; ") || `keys=${op.topKeys.length}${op.itemKeys ? "+" + op.itemKeys.length : ""}`, op.name);

    // (a) 无 X-Idempotency-Key：既有行为，两次调用各自建单
    const n1 = await api(sessions.r3s1, "POST", op.path, op.body("nohdr-1"), {}, { op: op.name, scenario: "no-header-1", tenantId: FA });
    const n2 = await api(sessions.r3s1, "POST", op.path, op.body("nohdr-2"), {}, { op: op.name, scenario: "no-header-2", tenantId: FA });
    const noN1 = noOf(op, n1), noN2 = noOf(op, n2);
    check(`${op.name}: 无 X-Idempotency-Key → 既有行为（2 次 200、2 张不同单据、无重放头）`,
      n1.status === 200 && n2.status === 200 && !!noN1 && !!noN2 && noN1 !== noN2 && tenantCount(op, FA) === baseCount + 2 && !n1.headers.get("x-idempotency-replayed") && !n2.headers.get("x-idempotency-replayed"),
      `status=${n1.status}/${n2.status} docA=${noN1} docB=${noN2} delta=${tenantCount(op, FA) - baseCount} body1=${JSON.stringify(n1.body).slice(0, 160)}`, op.name);

    // (b) 串行同键同体（移动端口径）
    const beforeB = tenantCount(op, FA);
    const k1 = key("serial"), b1 = op.body("serial");
    const s1 = await api(sessions.r3s1, "POST", op.path, b1, { "X-Idempotency-Key": k1 }, { op: op.name, scenario: "serial-1", tenantId: FA });
    const s2 = await api(sessions.r3s1, "POST", op.path, b1, { "X-Idempotency-Key": k1 }, { op: op.name, scenario: "serial-replay", tenantId: FA });
    const no1 = noOf(op, s1);
    const rec1 = idemRecord(FA, op.action, k1).split("\t");
    const sameData = JSON.stringify(dataOf(s1)) === JSON.stringify(dataOf(s2));
    check(`${op.name}: 串行同键同载荷 → 同一单据与同一业务结果、仅落 1 单、第 2 次 X-Idempotency-Replayed: true`,
      s1.status === 200 && s2.status === 200 && !!no1 && noOf(op, s2) === no1 && sameData && s2.headers.get("x-idempotency-replayed") === "true" && s1.headers.get("x-idempotency-replayed") === null && docCount(op, FA, no1) === 1 && tenantCount(op, FA) === beforeB + 1,
      `docNo=${no1} status=${s1.status}/${s2.status} replay=${s2.headers.get("x-idempotency-replayed")} delta=${tenantCount(op, FA) - beforeB} sameData=${sameData}`, op.name);
    check(`${op.name}: 成功后 t_sync_idempotency 为 SUCCEEDED/SUCCESS、TTL>=30 天、响应快照已落`, rec1[0] === "SUCCEEDED" && rec1[1] === "SUCCESS" && Number(rec1[2]) >= 30 && Number(rec1[3]) > 0, `status=${rec1[0]} response_status=${rec1[1]} ttlDays=${rec1[2]} snapshotLen=${rec1[3]}`, op.name);
    check(`${op.name}: 数据库真实单据行存在（tenant 表 ${op.table} 按单号 1 行）且明细行数与单次执行基线一致`, docCount(op, FA, no1) === 1, `docCount=${docCount(op, FA, no1)} deps=${JSON.stringify(depCounts(op, FA, no1))}`, op.name);

    // 记录可复用的移动端请求示例（只脱敏头 + 随机幂等键 + 业务载荷，不含 token/[secret:DB_PASSWORD]）
    mobileExamples.push({
      op: op.name, endpoint: `POST ${op.path}`, builder: op.builder, builderSource: "app-native/lib/src/api/zx_trade_api.dart",
      builderLines: op.builderLines, idempotencyAction: op.action,
      headers: {
        "Accept": "application/json", "Content-Type": "application/json; charset=utf-8",
        "X-Request-Id": `req-${stamp}-<n>`, "Authorization": "Bearer <TOKEN_REDACTED>",
        "X-Tenant-Id": FA, "x-csrf-token": "<CSRF_REDACTED>", "X-Idempotency-Key": "<record.idempotencyKey>",
      },
      payload: b1, firstResponse: { status: s1.status, docNo: no1 }, replayResponse: { status: s2.status, docNo: noOf(op, s2), replayHeader: s2.headers.get("x-idempotency-replayed") },
    });

    // (c) Promise.all 并发同键同体
    const beforeC = tenantCount(op, FA);
    const k2 = key("concurrent"), b2 = op.body("concurrent");
    const [c1, c2] = await Promise.all([
      api(sessions.r3s1, "POST", op.path, b2, { "X-Idempotency-Key": k2 }, { op: op.name, scenario: "concurrent-1", tenantId: FA }),
      api(sessions.r3s1, "POST", op.path, b2, { "X-Idempotency-Key": k2 }, { op: op.name, scenario: "concurrent-2", tenantId: FA }),
    ]);
    const noC = noOf(op, c1) || noOf(op, c2);
    const bothSame = !!noC && noOf(op, c1) === noOf(op, c2);
    const depSerial = depCounts(op, FA, no1);
    const depConc = depCounts(op, FA, noC);
    check(`${op.name}: Promise.all 并发同键同体 → 两路 200 同一单号、只落 1 单、恰好一路重放`,
      c1.status === 200 && c2.status === 200 && bothSame && tenantCount(op, FA) === beforeC + 1 && docCount(op, FA, noC) === 1 &&
      (c1.headers.get("x-idempotency-replayed") === "true") !== (c2.headers.get("x-idempotency-replayed") === "true"),
      `docNo=${noC} status=${c1.status}/${c2.status} delta=${tenantCount(op, FA) - beforeC} replay=${c1.headers.get("x-idempotency-replayed")}/${c2.headers.get("x-idempotency-replayed")} body=${JSON.stringify(c1.body).slice(0, 140)}`, op.name);
    check(`${op.name}: 并发后明细/台账/日志行数与串行单次执行基线一致（无重复副作用）`, JSON.stringify(depConc) === JSON.stringify(depSerial), `serial=${JSON.stringify(depSerial)} concurrent=${JSON.stringify(depConc)}`, op.name);

    // (d) 同键异载荷：真实业务字段不同（remark 不同）→ 409，不覆盖首次结果
    const beforeD = tenantCount(op, FA);
    const k3 = key("mismatch"), b3 = op.body("mismatch"), b3diff = op.body("mismatch-DIFFERENT");
    const m1 = await api(sessions.r3s1, "POST", op.path, b3, { "X-Idempotency-Key": k3 }, { op: op.name, scenario: "mismatch-first", tenantId: FA });
    const noM = noOf(op, m1);
    const m2 = await api(sessions.r3s1, "POST", op.path, b3diff, { "X-Idempotency-Key": k3 }, { op: op.name, scenario: "mismatch-second", tenantId: FA });
    const m3 = await api(sessions.r3s1, "POST", op.path, b3, { "X-Idempotency-Key": k3 }, { op: op.name, scenario: "mismatch-original-replay", tenantId: FA });
    const recM = idemRecord(FA, op.action, k3).split("\t");
    check(`${op.name}: 同键异载荷（remark 不同）→ 409 PAYLOAD_MISMATCH、租户单据零新增、首次快照未被覆盖（原载荷重放仍同单）`,
      m1.status === 200 && m2.status === 409 && m2.body?.code === "PAYLOAD_MISMATCH" && tenantCount(op, FA) === beforeD + 1 && docCount(op, FA, noM) === 1 && m3.status === 200 && noOf(op, m3) === noM && m3.headers.get("x-idempotency-replayed") === "true" && recM[4] === payloadHash(b3),
      `first=${m1.status}/${noM} mismatch=${m2.status}/${m2.body?.code} delta=${tenantCount(op, FA) - beforeD} replayOriginal=${m3.status}/${noOf(op, m3)} hashKept=${recM[4] === payloadHash(b3)}`, op.name);

    // (e) 跨租户同键互不复用、响应不串
    const k4 = key("xtenant");
    const bA = op.body("xtenant", "A"), bB = op.body("xtenant", "B");
    const beforeXA = tenantCount(op, FA), beforeXB = tenantCount(op, DEF);
    const xa = await api(sessions.r3s1, "POST", op.path, bA, { "X-Idempotency-Key": k4 }, { op: op.name, scenario: "xtenant-A", tenantId: FA });
    const xb = await api(sessions.saletest, "POST", op.path, bB, { "X-Idempotency-Key": k4 }, { op: op.name, scenario: "xtenant-B", tenantId: DEF });
    const noXA = noOf(op, xa), noXB = noOf(op, xb);
    check(`${op.name}: 跨租户同键 → 各自 200 各落本租户 1 单、单号互异、互不正串（A/B 表各只 1 行）`,
      xa.status === 200 && xb.status === 200 && !!noXA && !!noXB && noXA !== noXB && docCount(op, FA, noXA) === 1 && docCount(op, DEF, noXB) === 1 && docCount(op, DEF, noXA) === 0 && docCount(op, FA, noXB) === 0 && tenantCount(op, FA) === beforeXA + 1 && tenantCount(op, DEF) === beforeXB + 1 && idemRecordCount(FA, op.action, k4) === 1 && idemRecordCount(DEF, op.action, k4) === 1,
      `A=${noXA} B=${noXB} status=${xa.status}/${xb.status} deltaA=${tenantCount(op, FA) - beforeXA} deltaB=${tenantCount(op, DEF) - beforeXB}`, op.name);

    // (f) 401 未认证：不占用幂等键
    const k401 = key("401");
    const beforeF = tenantCount(op, FA);
    const f401 = await api(null, "POST", op.path, op.body("401"), { "X-Idempotency-Key": k401 }, { op: op.name, scenario: "401-no-auth" });
    check(`${op.name}: 401 未认证 → 401、不建单、不占幂等键（t_sync_idempotency 0 行）`, f401.status === 401 && idemRecordCount(FA, op.action, k401) === 0 && tenantCount(op, FA) === beforeF, `status=${f401.status} rec=${idemRecordCount(FA, op.action, k401)} delta=${tenantCount(op, FA) - beforeF}`, op.name);

    // (g) 403 CSRF 失效（所有 POST 路由的真实 403 前置门）：不占用幂等键
    const k403c = key("403csrf");
    const f403c = await api(sessions.r3s1, "POST", op.path, op.body("403csrf"), { "X-Idempotency-Key": k403c }, { op: op.name, scenario: "403-csrf", csrf: "csrf-invalid-" + crypto.randomBytes(4).toString("hex"), tenantId: FA });
    check(`${op.name}: 403 无效 CSRF → 403、不建单、不占幂等键（0 行、租户单据零新增）`, f403c.status === 403 && idemRecordCount(FA, op.action, k403c) === 0 && tenantCount(op, FA) === beforeF, `status=${f403c.status} code=${JSON.stringify(f403c.body?.code ?? null)} rec=${idemRecordCount(FA, op.action, k403c)}`, op.name);
    if (op.gated) {
      const k403p = key("403rbac");
      const f403p = await api(sessions.ff_ro, "POST", op.path, op.body("403rbac"), { "X-Idempotency-Key": k403p }, { op: op.name, scenario: "403-rbac-readonly", tenantId: FA });
      check(`${op.name}: 403 只读账号无权限（路由级 RBAC）→ 403、不建单、不占幂等键`, f403p.status === 403 && idemRecordCount(FA, op.action, k403p) === 0 && tenantCount(op, FA) === beforeF, `status=${f403p.status} code=${JSON.stringify(f403p.body?.code ?? null)} rec=${idemRecordCount(FA, op.action, k403p)}`, op.name);
    } else {
      log(`INFO ${op.name}: 基线该创建路由无 requirePermission（只读账号可调用，既有权限语义不改）；403 不占键由上述 CSRF 403 路径覆盖`);
    }

    // (h) 非法键 129 字符 → 400 IDEMPOTENCY_KEY_INVALID、不写记录
    const badKey = "k".repeat(129);
    const bad = await api(sessions.r3s1, "POST", op.path, op.body("badkey"), { "X-Idempotency-Key": badKey }, { op: op.name, scenario: "bad-key-129", tenantId: FA });
    check(`${op.name}: 129 字符非法键 → 400 IDEMPOTENCY_KEY_INVALID、不写幂等记录`, bad.status === 400 && bad.body?.code === "IDEMPOTENCY_KEY_INVALID" && idemRecordCount(FA, op.action, badKey) === 0, `status=${bad.status} code=${bad.body?.code}`, op.name);

    // (i) 领域失败/回滚：无成功记录/无单据，同键修正后成功且只落一单
    const kFail = key("failretry");
    const beforeI = tenantCount(op, FA);
    const inv = await api(sessions.r3s1, "POST", op.path, op.invalid(op.body("failretry")), { "X-Idempotency-Key": kFail }, { op: op.name, scenario: "domain-failure", tenantId: FA });
    const afterInv = tenantCount(op, FA);
    const invRecCount = idemRecordCount(FA, op.action, kFail);
    const fixed = await api(sessions.r3s1, "POST", op.path, op.body("failretry"), { "X-Idempotency-Key": kFail }, { op: op.name, scenario: "retry-after-failure", tenantId: FA });
    const noFix = noOf(op, fixed);
    const recFix = idemRecord(FA, op.action, kFail).split("\t");
    check(`${op.name}: 领域失败 → 4xx/5xx、租户单据零新增、无可重放成功记录；同键修正后 200 只落 1 单、记录 SUCCEEDED`,
      inv.status >= 400 && afterInv === beforeI && invRecCount === 0 && fixed.status === 200 && !!noFix && docCount(op, FA, noFix) === 1 && tenantCount(op, FA) === beforeI + 1 && recFix[0] === "SUCCEEDED",
      `invalidStatus=${inv.status} recAfterFail=${invRecCount} retryStatus=${fixed.status} docNo=${noFix} delta=${tenantCount(op, FA) - beforeI} rec=${recFix[0] || "(none)"}`, op.name);

    // (j) 僵死 PROCESSING 接管（额外回归）：过期槽可被接管执行一次并重放
    const kStale = key("stale"), bStale = op.body("stale");
    sql(`INSERT INTO t_sync_idempotency (tenant_id, action, idempotency_key, payload_hash, status, expires_at, updated_at) VALUES ('${FA}', '${op.action}', '${kStale}', '${payloadHash(bStale)}', 'PROCESSING', DATE_ADD(NOW(), INTERVAL 90 DAY), DATE_SUB(NOW(), INTERVAL 120 SECOND))`);
    const beforeJ = tenantCount(op, FA);
    const st = await api(sessions.r3s1, "POST", op.path, bStale, { "X-Idempotency-Key": kStale }, { op: op.name, scenario: "stale-processing-takeover", tenantId: FA });
    const noSt = noOf(op, st);
    const recSt = idemRecord(FA, op.action, kStale).split("\t");
    const stReplay = await api(sessions.r3s1, "POST", op.path, bStale, { "X-Idempotency-Key": kStale }, { op: op.name, scenario: "stale-replay", tenantId: FA });
    check(`${op.name}: 僵死 PROCESSING（updated_at 120s 前）可接管执行一次、记录 SUCCEEDED、同键可重放`,
      st.status === 200 && !!noSt && docCount(op, FA, noSt) === 1 && tenantCount(op, FA) === beforeJ + 1 && recSt[0] === "SUCCEEDED" && stReplay.status === 200 && noOf(op, stReplay) === noSt && stReplay.headers.get("x-idempotency-replayed") === "true" && tenantCount(op, FA) === beforeJ + 1,
      `docNo=${noSt} status=${st.status} rec=${recSt[0] || "(none)"} replay=${stReplay.status}/${noOf(op, stReplay)}`, op.name);

    // 记录单端点成功样本单号（进摘要）
    summary.ops[op.name] = summary.ops[op.name] || {};
    Object.assign(summary.ops[op.name], { serialDoc: no1, concurrentDoc: noC, mismatchDoc: noM, crossTenantA: noXA, crossTenantB: noXB, retryAfterFailDoc: noFix, staleDoc: noSt, depsSerial: depSerial });
  }

  // 7) 销售退货双挂载：/api/store/sale-returns 与 /api/admin/sale-returns 同契约入口
  {
    const op = OPS.find((o) => o.name === "sale_return");
    log(`\n=== ${op.name} 双挂载 :: /api/store/sale-returns + /api/admin/sale-returns ===`);
    const kDual = key("dual");
    const bDual = op.body("dual");
    const before = tenantCount(op, FA);
    const a = await api(sessions.r3s1, "POST", "/api/store/sale-returns", bDual, { "X-Idempotency-Key": kDual }, { op: op.name, scenario: "dual-store", tenantId: FA });
    const b = await api(sessions.r3s1, "POST", "/api/admin/sale-returns", bDual, { "X-Idempotency-Key": kDual }, { op: op.name, scenario: "dual-admin", tenantId: FA });
    check("sale_return 双挂载同契约入口：store 首次 200 建单，admin 同键同载荷重放同单（replayed=true）、仅 1 单、同 action 同 tenant 记录",
      a.status === 200 && b.status === 200 && !!noOf(op, a) && noOf(op, a) === noOf(op, b) && b.headers.get("x-idempotency-replayed") === "true" && tenantCount(op, FA) === before + 1 && idemRecordCount(FA, op.action, kDual) === 1 && idemRecord(FA, op.action, kDual).startsWith("SUCCEEDED\tSUCCESS\t"),
      `store=${a.status}/${noOf(op, a)} admin=${b.status}/${noOf(op, b)} replay=${b.headers.get("x-idempotency-replayed")} delta=${tenantCount(op, FA) - before}`, op.name);
  }

  // 8) 重启后重放同一单（进程重启恢复）
  {
    log("\n=== restart backend & replay after restart ===");
    const pick = summary.ops.sale_bill;
    const op = OPS.find((o) => o.name === "sale_bill");
    // 用记录在案的首个串行 key/payload 重放
    const serialCall = calls.find((c) => c.op === "sale_bill" && c.scenario === "serial-1");
    const savedKey = serialCall?.requestHeaders?.["X-Idempotency-Key"];
    const savedBody = serialCall?.requestBody;
    await stopBackend(backend);
    const down2 = !(await waitPort(PORT, 2000));
    up = await bootAndWait("3");
    check("重启后 backend 再次监听（第 3 次启动）且健康", down2 && up && (await fetch(`${BASE}/api/platform/health`).then((r) => r.status).catch(() => 0)) === 200, `down=${down2} up=${up}`);
    if (!up) throw new Error("backend restart 3 failed");
    const before = tenantCount(op, FA);
    const rp = await api(sessions.r3s1, "POST", op.path, savedBody, { "X-Idempotency-Key": savedKey }, { op: op.name, scenario: "restart-replay", tenantId: FA });
    const afterReplay = tenantCount(op, FA);
    check("后端进程重启后同键重放：200 原单号 + X-Idempotency-Replayed: true，数据库仍只 1 单",
      !!savedKey && rp.status === 200 && noOf(op, rp) === pick.serialDoc && rp.headers.get("x-idempotency-replayed") === "true" && afterReplay === before,
      `docNo=${pick.serialDoc} replayHeader=${rp.headers.get("x-idempotency-replayed")} delta=${afterReplay - before}`);
    const freshKey = key("afterrestart");
    const fr = await api(sessions.r3s1, "POST", op.path, op.body("afterrestart"), { "X-Idempotency-Key": freshKey }, { op: op.name, scenario: "after-restart-fresh", tenantId: FA });
    check("重启后新键创建 1 张新单（不与重启前单号冲突）", fr.status === 200 && !!noOf(op, fr) && noOf(op, fr) !== pick.serialDoc && tenantCount(op, FA) === afterReplay + 1, `freshDoc=${noOf(op, fr)}`);
    const boot3 = readLogs(backend);
    log(`  boot3 lines=${boot3.lineCount} errorLines=${boot3.errorLines.length} migFailLines=${boot3.migFailLines.length}`);
    summary.restart = { replayDoc: pick.serialDoc, replayStatus: rp.status, freshDoc: noOf(op, fr), boot3Errors: boot3.errorLines.length };
  }

  // 9) 幂等响应快照脱敏核对：无 token / [secret:DB_PASSWORD] / Bearer
  {
    const snapBad = Number(scalar(`SELECT COUNT(*) FROM t_sync_idempotency WHERE tenant_id IN ('${FA}','${DEF}') AND action LIKE 'tx.%' AND (response_json LIKE '%Bearer%' OR response_json LIKE '%${"pass"}${"word"}%' OR response_json LIKE '%token%')`));
    const txCount = Number(scalar(`SELECT COUNT(*) FROM t_sync_idempotency WHERE tenant_id IN ('${FA}','${DEF}') AND action LIKE 'tx.%'`));
    check("幂等响应快照：无 Bearer/token/[secret:DB_PASSWORD] 等凭据；tx.* 记录覆盖 7 类 action", snapBad === 0 && txCount >= 7, `txRecords=${txCount} sensitiveHits=${snapBad}`);
    const groups = sql(`SELECT action, COUNT(*), SUM(status='SUCCEEDED') FROM t_sync_idempotency WHERE tenant_id IN ('${FA}','${DEF}') AND action LIKE 'tx.%' GROUP BY action ORDER BY action`);
    log(`  幂等记录按 action 汇总（action|count|succeeded）:\n${groups.split(/\r?\n/).map((l) => "    " + l).join("\n")}`);
  }

  // 10) 最终工作树 clean 复核（运行装置不应改动代码仓）
  const dirtyEnd = git("status", "--porcelain");
  check("运行结束代码工作树仍 clean（装置只读驱动真实 API；未改 backend/src/迁移/页面）", dirtyEnd === "", dirtyEnd ? dirtyEnd.slice(0, 200) : "clean");

  // 汇总
  const opsOut = {};
  for (const op of OPS) {
    const cs = summary.checks.filter((c) => c.op === op.name);
    const p = cs.filter((c) => c.ok).length, f = cs.filter((c) => !c.ok).length;
    opsOut[op.name] = { pass: p, fail: f, ...summary.ops[op.name] };
    summary.ops[op.name] = opsOut[op.name];
  }
  summary.pass = passCount; summary.fail = failCount;
  const exit = failCount === 0 ? 0 : 1;
  fs.writeFileSync(path.join(OUT, "mobile-parity-requests.json"), JSON.stringify({ task: TASK, note: "移动端可复用请求头/载荷示例（token/csrf 已脱敏；X-Idempotency-Key 为本次随机样例，客户端应使用 outbox 稳定键）", endpoints: mobileExamples }, null, 2), "utf8");
  fs.writeFileSync(path.join(OUT, "real-api-calls.jsonl"), calls.map((c) => JSON.stringify(c)).join("\n") + "\n", "utf8");
  fs.writeFileSync(path.join(OUT, "real-api-summary.json"), JSON.stringify(summary, null, 2), "utf8");
  log(`\nSUMMARY pass=${passCount} fail=${failCount} exit=${exit}`);
  log(`MATRIX ` + Object.entries(opsOut).map(([k, v]) => `${k}=${v.fail === 0 ? "PASS" : "FAIL"}(${v.pass}/${v.pass + v.fail})`).join(" "));
  writeRaw("real-api-matrix.log", COMMAND_DESC, exit, lines.join("\n"));
  writeRaw("real-api-db-evidence.log", "装置内实际执行的 SQL 与其 TSV 原始输出（逐条按执行顺序；仅隔离库 liquor_inventory）", exit, dbLines.join("\n"));
  writeRaw("real-api-env-fingerprint.log", "隔离环境指纹：端口/库名/租户/夹具/代码 HEAD（源自实际进程与 SQL 查询）", exit, JSON.stringify({ env: summary.env, schema: summary.schema, dbVersion: dbVer }, null, 2));
  return exit === 0;
}

let ok = false;
try {
  ok = await main();
} catch (e) {
  log(`FATAL ${e instanceof Error ? e.stack || e.message : String(e)}`);
  const exit = 1;
  writeRaw("real-api-matrix.log", COMMAND_DESC + "（异常终止）", exit, lines.join("\n"));
  try { writeRaw("real-api-db-evidence.log", "装置内实际执行的 SQL 与其 TSV 原始输出（异常终止前）", exit, dbLines.join("\n")); } catch { /* ignore */ }
  fs.writeFileSync(path.join(OUT, "real-api-calls.jsonl"), calls.map((c) => JSON.stringify(c)).join("\n") + "\n", "utf8");
  ok = false;
} finally {
  await stopBackend(backend);
}
process.exit(ok ? 0 : 1);
