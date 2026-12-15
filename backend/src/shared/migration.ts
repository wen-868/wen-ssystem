/**
 * 启动时自动数据库迁移
 *
 * 不依赖外部 SQL 文件，全部程序化执行
 * 容错：InnoDB 错误、表不存在、列已存在等全部静默跳过
 */
import { readFileSync, readdirSync, existsSync } from "fs";
import { resolve, join } from "path";
import { randomBytes } from "crypto";
import mysql from "mysql2/promise";
import { env } from "./env";
import logger from "./logger";
import { seedData } from "./seed-data";
// S3-205（总清单第 26 项）：本文件写入口令哈希一律走 `./password` 的唯一封装
// （`v2$` 版本前缀 + SALT_ROUNDS=12）。原先是裸 `bcrypt.hashSync(pw, 10)`（无前缀、cost 10），
// 与 seed-data / 登录校验的 `verifyPassword` 口径不一致——两种口径并存时，任何按裸 bcrypt
// 校验这些哈希的代码或测试都会恒 false（S3-172 原型事故），故统一。
import { hashPasswordSync } from "./password";

/** 在多个候选路径中查找 SQL 文件 */
function findSqlFile(fileName: string) {
  const candidates = [
    resolve(process.cwd(), "docs/migrations", fileName),
    resolve(process.cwd(), "docs", fileName),
    resolve(process.cwd(), "../docs/migrations", fileName),
    resolve(process.cwd(), "../docs", fileName),
    resolve(process.cwd(), "../../docs/migrations", fileName),
    resolve(process.cwd(), "../../docs", fileName),
  ];
  const found = candidates.find((candidate) => existsSync(candidate));
  if (!found) {
    throw new Error(`找不到数据库脚本 ${fileName}，已尝试：${candidates.join(", ")}`);
  }
  return found;
}

/** 跳过错误码集合 */
export const SKIP_ERRORS = new Set([
  "ER_DUP_FIELDNAME", "ER_DUP_KEYNAME", "ER_DUP_ENTRY",
  "ER_NO_SUCH_TABLE", "ER_TABLE_EXISTS_ERROR",
  "ER_BAD_TABLE_ERROR", "ER_BAD_FIELD_ERROR",
  "ER_CANT_CREATE_TABLE", "ER_ERROR_ON_RENAME",
  "ER_GET_ERRNO", "ER_IO_WRITE_ERROR",
  "ER_SP_DOES_NOT_EXIST", "ER_PARSE_ERROR",
  "ER_TRUNCATED_WRONG_VALUE_FOR_FIELD",
]);

/** 需要添加 tenant_id 列的表（全部 t_ 前缀） */
export const TENANT_TABLES = [
  "t_sys_config", "t_sys_user", "t_sys_role", "t_sys_permission", "t_sys_user_role", "t_sys_role_permission",
  "t_store",
  "t_product_category", "t_product_spu", "t_product_sku", "t_product_price", "t_sku_price",
  "t_brand", // 070_品牌表.sql 迁移，商品JOIN依赖
  "t_supplier", "t_supplier_contact",
  "t_member", "t_customer_type", "t_customer_price_binding", "t_customer_credit",
  "t_inventory_balance", "t_inventory_batch", "t_inventory_ledger",
  "t_price_level", "t_price_change_log",
  "t_alert_rule", "t_alert_record", "t_expiry_alert_config", "t_expiry_alert_record",
  "t_trace_config", "t_trace_code", "t_trace_event_log", "t_trace_scan_log", "t_recall_record",
  "t_store_control_config", "t_store_status_log",
  "t_sale_bill", "t_sale_bill_item", "t_sale_return", "t_sale_return_item", "t_sale_payment",
  "t_purchase_order", "t_purchase_order_item", "t_purchase_in_stock", "t_purchase_in_stock_item",
  "t_purchase_return", "t_purchase_return_item", "t_purchase_payment",
  "t_supplier_statement", "t_supplier_statement_item", "t_customer_statement",
  "t_customer_payment", "t_receivable_account",
  "t_payment_order", "t_refund_order", "t_hold_order",
  "t_miniapp_order", "t_miniapp_order_item",
  "t_collection_link", "t_collection_view_log", "t_collection_record",
  "t_credit_operation_log",
  "t_notification",
  "t_operation_log", "t_product_price_log",
  "t_approval_rule", "t_approval_instance", "t_approval_task", "t_approval_log",
  "t_approval_approver", "t_approval_notification",
  "t_daily_settlement",
  "t_stock_warning", // 5.5.1 新建看板预警表
];

/** 跳过错误消息模式集合 */
export const SKIP_PATTERNS = [
  "duplicate column", "duplicate key", "already exists", "doesn't exist",
  "innodb", "storage engine", "can't create/write", "permission denied",
  "incorrect integer", "unknown column", "sql syntax", "if not exists",
  "procedure",
];

/**
 * 给 SQL 语句中的表名加 t_ 前缀
 *
 * 表名支持两种形态：裸名（`x`）与反引号包裹（`` `x` ``）。
 * MIG-2 修复：此前只认裸名，遇到 `` CREATE TABLE IF NOT EXISTS `x` `` 时可选组
 * `IF NOT EXISTS` 回溯为空、名字组抓到关键字 `IF`，把语句改成 `CREATE TABLE t_IF NOT EXISTS ...`
 * 造成 ER_PARSE_ERROR（174/175 三张新表因此从未建成）。
 * 反引号形态加前缀后仍保持反引号（`` `x` `` → `` `t_x` ``）；不配对的反引号不匹配、原样保留，
 * 避免新引入改写。对不带反引号的输入，输出与修复前逐字节相同。
 */
export function addTablePrefix(sql: string): string {
  let result = sql;
  const patterns = [
    /(CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?)(`[a-z_][a-z0-9_]*`|[a-z_][a-z0-9_]*)/gi,
    /(ALTER\s+TABLE\s+)(`[a-z_][a-z0-9_]*`|[a-z_][a-z0-9_]*)/gi,
    // S3-197（原收口第 60 项①）：补 `CREATE INDEX … ON <表名>` 模式。
    // 093_库存增加租户ID.sql:8/9/10 的 `CREATE INDEX idx_tenant_ib ON inventory_balance(tenant_id)`
    // 表名裸写，而原模式表里没有这一种 ⇒ addTablePrefix 看不到表名 ⇒ 恒
    // `ER_NO_SUCH_TABLE`（该索引从未建出；同根因残留 3 处，见 S3-190 回执 §五.4）。
    // 索引名本身不加前缀（不是表），只对 `ON` 后面的表名加——与 CREATE TABLE/ALTER TABLE 同口径。
    /(CREATE\s+(?:UNIQUE\s+|FULLTEXT\s+|SPATIAL\s+)?INDEX\s+`?[a-z_][a-z0-9_]*`?\s+ON\s+)(`[a-z_][a-z0-9_]*`|[a-z_][a-z0-9_]*)/gi,
    // MIG-5：补 IGNORE，使 `INSERT IGNORE INTO x` 不再依赖下面那条过宽的通用 INTO
    /(INSERT\s+(?:IGNORE\s+)?INTO\s+)(`[a-z_][a-z0-9_]*`|[a-z_][a-z0-9_]*)/gi,
    // 仅匹配语句开头的 UPDATE（防止误伤 ON UPDATE CURRENT_TIMESTAMP / ON DUPLICATE KEY UPDATE col）
    /((?:^|\n)\s*UPDATE\s+)(`[a-z_][a-z0-9_]*`|[a-z_][a-z0-9_]*)/gim,
    /(DELETE\s+FROM\s+)(`[a-z_][a-z0-9_]*`|[a-z_][a-z0-9_]*)/gi,
    /(FROM\s+)(`[a-z_][a-z0-9_]*`|[a-z_][a-z0-9_]*)/gi,
    /(JOIN\s+)(`[a-z_][a-z0-9_]*`|[a-z_][a-z0-9_]*)/gi,
    // MIG-5（原 #17/S3-55B）：原为过宽的通用 `/(INTO\s+)(...)/`——`SELECT COUNT(*) INTO col_count`
    // 这类"赋值给过程变量"的 INTO 会被误当表名加前缀成 t_col_count（092 实际案例，MySQL 报
    // Undeclared variable）。收窄为仅匹配 REPLACE INTO：真实表名的 INTO 场景由上方 INSERT_INTO
    // 与这里的 REPLACE_INTO 互补覆盖，SELECT/SET ... INTO 变量赋值不再被改写。
    /(REPLACE\s+INTO\s+)(`[a-z_][a-z0-9_]*`|[a-z_][a-z0-9_]*)/gi,
    // MIG-5（原 #14/S3-52）：外键引用。原漏此模式 ⇒ 全新/灾备库
    // `FOREIGN KEY (x) REFERENCES tenant(id)` 里的 tenant 未加 t_ 前缀，MySQL 报
    // Failed to open the referenced table 'tenant'（CI 全新 MySQL 8 下 27 条外键迁移失败）。
    /(REFERENCES\s+)(`[a-z_][a-z0-9_]*`|[a-z_][a-z0-9_]*)/gi,
    /(RENAME\s+TABLE\s+)(`[a-z_][a-z0-9_]*`|[a-z_][a-z0-9_]*)/gi,
    /(DROP\s+TABLE\s+(?:IF\s+EXISTS\s+)?)(`[a-z_][a-z0-9_]*`|[a-z_][a-z0-9_]*)/gi,
  ];
  for (const pattern of patterns) {
    result = result.replace(pattern, (match, prefix, rawName: string) => {
      const quoted = rawName.startsWith("`");
      const tableName = quoted ? rawName.slice(1, -1) : rawName;
      if (tableName.startsWith("t_") || tableName.startsWith("information_schema") || tableName.startsWith("mysql")) {
        return match;
      }
      return quoted ? prefix + "`t_" + tableName + "`" : prefix + "t_" + tableName;
    });
  }
  return result;
}

/**
 * MIG-5 + 踩坑[63] + S3-57：把整段 SQL 拆成可逐条执行的语句数组。
 *
 * 为什么：外部迁移段此前在按 `;` 切块后用
 *   .filter(s => s.length > 0 && !s.startsWith("--"))
 * 过滤，会把"以注释开头的整块语句"连同其后的真实语句一起丢弃——
 * 例如 006_phase4_schema.sql 里 `USE` 行被预处理剔除后，`-- 编号: 006 ...` 等注释与
 * 紧随其后的 `SET FOREIGN_KEY_CHECKS = 0` 落在同一块 ⇒ 该块被当注释整块丢弃；
 * 同文件 `-- 追溯配置表` 后的 `CREATE TABLE IF NOT EXISTS t_trace_config` 亦然
 * （量级见 docs/evidence/MIG-1/**：128 文件 / 457 条）。
 *
 * 修复：先剥离 chunk 开头的整行注释（只剥开头，语句中间/末尾的 `--` 一律不动，
 * 保守起见不做行内 `--` 解析），再按 length>0 判断；剥离后为空的纯注释块仍然丢弃。
 *
 * S3-57（过程体不再被 `;` 拆散）——本函数在原有"按 `;` 切块"之上补齐两条边界规则：
 *   ① `DELIMITER <符号>` 指令（行首）切换分隔符：`DELIMITER $$` 之后的边界是 `$$`，
 *      `DELIMITER ;` 切回默认；指令行本身不进语句流。**调用方因此必须保留 DELIMITER 行**
 *      （只移除 USE 行，见各调用点的 cleaned 步骤）——此前调用方把 DELIMITER 行整行删掉，
 *      过程体内的 `;` 就暴露成了边界，过程体被拆成残片、过程从未建成（MIG-1 演练 29 条
 *      ER_SP_DOES_NOT_EXIST 即此类）。
 *   ② 默认分隔符 `;` 下的 BEGIN…END 块边界：`CREATE PROCEDURE/FUNCTION/TRIGGER/EVENT`
 *      定义体内（未读到块尾 `END`）的 `;` 不作为语句边界，整块作为**一条**语句下发。
 * 另外，字符串/标识符字面量与注释（横线横线行注释、井号行注释、块注释）里的分隔符一律不切分。
 */
export function splitSqlStatements(sql: string): string[] {
  const statements: string[] = [];
  let delimiter = ";";
  let buffer = "";
  let index = 0;

  /** 收尾当前语句：先剥离块开头的整行注释，再判断是否为空，避免把真实语句一起丢 */
  const flush = () => {
    // 尾随的注释行可能无换行结尾，故用 (\n|$) 同时吃掉收尾注释行
    const cleaned = buffer.replace(/^(\s*--[^\n]*(\n|$))+/, "").trim();
    if (cleaned.length > 0) statements.push(cleaned);
    buffer = "";
  };

  while (index < sql.length) {
    // ① 行首 `DELIMITER <符号>` 指令：切换分隔符，指令本身不进语句流。
    //    只在语句边界（缓冲区里除空白/注释外没有未收尾的代码）上生效，
    //    避免把正文里出现的同名文本误当指令。
    const directive = matchDelimiterDirective(sql, index);
    if (directive && stripLeadingComments(buffer).length === 0) {
      delimiter = directive.delimiter;
      index += directive.length;
      continue;
    }

    // ② 字符串/标识符字面量与注释整体搬运：其中的分隔符不是语句边界
    const tokenEnd = unsplittableTokenEnd(sql, index);
    if (tokenEnd > index) {
      buffer += sql.slice(index, tokenEnd);
      index = tokenEnd;
      continue;
    }

    // ③ 命中当前分隔符 ⇒ 一条完整语句
    if (sql.startsWith(delimiter, index)) {
      // S3-57②：默认分隔符下，例程定义体（BEGIN…END）内的 `;` 只是体内语句的分号，
      // 不是本条语句的边界；只有读到块尾 `END`（允许 `END <label>`）才收尾。
      const insideRoutineBody =
        delimiter === ";" && routineStatementHead(buffer) && !routineBodyClosed(buffer);
      if (!insideRoutineBody) {
        flush();
        index += delimiter.length;
        continue;
      }
    }

    buffer += sql[index];
    index += 1;
  }

  flush();
  return statements;
}

/**
 * 位置 index 处若是"不可切分的 token"（字符串/标识符字面量、行注释、块注释），返回其结束位置；
 * 否则返回 -1（调用方按分隔符 / 普通字符处理）。
 */
function unsplittableTokenEnd(sql: string, index: number): number {
  const char = sql[index];
  if (char === "'" || char === '"' || char === "`") return findQuotedEnd(sql, index, char);
  if ((char === "-" && sql[index + 1] === "-") || char === "#") return lineCommentEnd(sql, index);
  if (char === "/" && sql[index + 1] === "*") return blockCommentEnd(sql, index);
  return -1;
}

/**
 * S3-57①：识别行首的 `DELIMITER <符号>` 指令，返回其长度与设定的分隔符；非行首 / 不匹配返回 null。
 */
function matchDelimiterDirective(sql: string, index: number): { delimiter: string; length: number } | null {
  if (index > 0 && sql[index - 1] !== "\n") return null;
  const matched = /^[ \t]*DELIMITER[ \t]+(\S+)[ \t]*\r?\n?/i.exec(sql.slice(index));
  if (!matched) return null;
  return { delimiter: matched[1], length: matched[0].length };
}

/**
 * 从引号位置找到字面量结束位置（含结束引号）；支持 `\` 转义与 `''` 双写转义。
 * 未闭合时返回文本末尾（保守：不切分，交给 MySQL 报语法错误）。
 */
function findQuotedEnd(sql: string, quoteIndex: number, quote: string): number {
  let index = quoteIndex + 1;
  while (index < sql.length) {
    const char = sql[index];
    if (char === "\\") {
      index += 2;
      continue;
    }
    if (char === quote) {
      if (sql[index + 1] === quote) {
        index += 2;
        continue;
      }
      return index + 1;
    }
    index += 1;
  }
  return sql.length;
}

/** 行注释（`--` / `#`）结束位置；无换行结尾时返回文本末尾 */
function lineCommentEnd(sql: string, index: number): number {
  const lineEnd = sql.indexOf("\n", index);
  return lineEnd < 0 ? sql.length : lineEnd + 1;
}

/** 块注释（斜杠星号 到 星号斜杠）结束位置；未闭合时返回文本末尾 */
function blockCommentEnd(sql: string, index: number): number {
  const close = sql.indexOf("*/", index + 2);
  return close < 0 ? sql.length : close + 2;
}

/**
 * S3-57②：当前缓冲区是否是"例程定义"（CREATE PROCEDURE / FUNCTION / TRIGGER / EVENT …）。
 *
 * 判据：剥离前导注释后以 CREATE 开头，且在第一个 `(`（触发器无括号，则取前缀窗口）之前出现例程关键字。
 * 这样 `CREATE TABLE t_x (…)`（含名为 procedure_log 的列等）不会被误判成例程。
 */
function routineStatementHead(buffer: string): boolean {
  const code = stripLeadingComments(buffer);
  if (!/^CREATE\b/i.test(code)) return false;
  const window = code.slice(0, 256);
  const parenIndex = window.indexOf("(");
  const head = parenIndex >= 0 ? window.slice(0, parenIndex) : window;
  return /\b(PROCEDURE|FUNCTION|TRIGGER|EVENT)\b/i.test(head);
}

/**
 * S3-57②：例程定义体是否已读到块尾 `END`（允许 `END <label>`），可忽略结尾的空白与注释。
 *
 * 注意排除体内块的收尾词：`END IF` / `END WHILE` / `END CASE` / `END LOOP` / `END REPEAT`
 * 都是 BEGIN…END 体**内部**语句的结束符，读到它们时整块尚未收尾（否则过程体会被拦腰截断）。
 */
function routineBodyClosed(buffer: string): boolean {
  return /\bEND(\s+(?!(?:IF|WHILE|CASE|LOOP|REPEAT)\b)[A-Za-z_][A-Za-z0-9_]*)?$/i.test(
    stripTrailingComments(buffer)
  );
}

/** 去掉文本尾部的空白与注释（行注释 / 块注释），便于判断"最后一个有效 token" */
function stripTrailingComments(text: string): string {
  let rest = text;
  for (;;) {
    const before = rest;
    rest = rest.replace(/\s+$/, "");
    if (rest.endsWith("*/")) {
      const blockStart = rest.lastIndexOf("/*");
      if (blockStart >= 0) rest = rest.slice(0, blockStart);
    } else {
      const lineStart = rest.lastIndexOf("\n") + 1;
      const lastLine = rest.slice(lineStart).trim();
      if (lastLine.startsWith("--") || lastLine.startsWith("#")) rest = rest.slice(0, lineStart);
    }
    if (rest === before) break;
  }
  return rest;
}

export async function safeExec(conn: mysql.Connection, sql: string, label: string): Promise<boolean> {
  try {
    await conn.query(sql);
    return true;
  } catch (e: unknown) {
    const err = (e ?? {}) as { code?: string; message?: string };
    const code = err.code || "";
    const msg = (err.message || "").toLowerCase();
    // 静默跳过所有已知可忽略的错误（"already exists" 等已在 SKIP_PATTERNS 中覆盖）
    const shouldSkip = SKIP_ERRORS.has(code)
      || SKIP_PATTERNS.some((p) => msg.includes(p));
    if (shouldSkip) {
      logger.info(`[migration] ${label}: 跳过 (${code || 'OK'})`);
      return false;
    }
    logger.error(`[migration] ${label} 失败: ${err.message || String(e)}`);
    return false;
  }
}

// ============================================================
// 迁移写闸门（MIG-4：迁移放量前置，默认"挡"）
// ============================================================
// 背景：外部迁移段的"丢块缺陷"修复（PR #13）后，历史上被整块丢弃的数据写语句会在下一次部署
// 首次真正执行；而 runMigrations() 由 server.ts 每次启动调用、全仓没有执行账本表
// ⇒ 任何无保护的数据写语句都会随每次重启复利叠加（含把管理员口令重置为默认值的语句）。
// 因此外部迁移段引入 fail-safe 写闸门：默认只放行结构/非写语句（CREATE / ALTER / CREATE INDEX / SELECT 等），
// 数据写语句（INSERT / UPDATE / DELETE / REPLACE）与 CALL 一律跳过并逐条留日志；
// 只有显式设置 MIGRATION_WRITE_GATE=allow 才放行。

/** 写闸门取值：block=挡（默认）/ allow=放行 */
export type MigrationWriteGate = "block" | "allow";

/** 数据写语句首关键字（含过程调用 CALL） */
export const DATA_WRITE_KEYWORDS = ["INSERT", "UPDATE", "DELETE", "REPLACE", "CALL"] as const;

/**
 * 解析写闸门取值（fail-safe）。
 * 只有显式配置为 allow（忽略大小写与首尾空白）才放行；
 * 未设置 / 空串 / 其它任何取值（含拼写错误）一律回落 block。
 */
export function resolveWriteGate(raw: string | null | undefined = process.env.MIGRATION_WRITE_GATE): MigrationWriteGate {
  return String(raw ?? "").trim().toLowerCase() === "allow" ? "allow" : "block";
}

/**
 * 剥离语句前导空白与注释（横线横线行注释、井号行注释、斜杠星号块注释），返回"代码起点"文本。
 * 前导注释全部剥掉后无剩余内容时返回空串（整块只有注释）。
 */
export function stripLeadingComments(statement: string): string {
  let rest = statement;
  for (;;) {
    const before = rest;
    rest = rest.replace(/^\s+/, "");
    if (rest.startsWith("--") || rest.startsWith("#")) {
      const lineEnd = rest.indexOf("\n");
      if (lineEnd < 0) return "";
      rest = rest.slice(lineEnd + 1);
    } else if (rest.startsWith("/*")) {
      const blockEnd = rest.indexOf("*/");
      if (blockEnd < 0) return "";
      rest = rest.slice(blockEnd + 2);
    }
    if (rest === before) break;
  }
  return rest;
}

/**
 * 语句首个关键字（大写）；无法判定时返回空串。
 * 只取"剥离前导注释后的首个词"，因此 `INSERT ... SELECT` 判为 INSERT（不会被误判成 SELECT）。
 */
export function firstKeyword(statement: string): string {
  const matched = /^([A-Za-z_][A-Za-z0-9_]*)/.exec(stripLeadingComments(statement));
  return matched ? matched[1].toUpperCase() : "";
}

/**
 * 是否"数据写语句"（INSERT / UPDATE / DELETE / REPLACE）或 CALL。
 * 判定依据是剥离前导空白与注释后的首关键字（不做 startsWith 粗匹配）。
 */
export function isDataWriteStatement(statement: string): boolean {
  return (DATA_WRITE_KEYWORDS as readonly string[]).includes(firstKeyword(statement));
}

/**
 * 语句的目标对象（写语句的表名 / CALL 的过程名），仅用于写闸门日志；无法判定时返回空串。
 */
export function statementTarget(statement: string): string {
  const name = "(?:`([A-Za-z0-9_$]+)`|([A-Za-z0-9_$]+))";
  const patterns: Record<string, RegExp> = {
    INSERT: new RegExp("^INSERT\\s+(?:IGNORE\\s+)?INTO\\s+" + name, "i"),
    REPLACE: new RegExp("^REPLACE\\s+(?:INTO\\s+)?" + name, "i"),
    UPDATE: new RegExp("^UPDATE\\s+(?:LOW_PRIORITY\\s+)?(?:IGNORE\\s+)?" + name, "i"),
    DELETE: new RegExp("^DELETE\\s+FROM\\s+" + name, "i"),
    CALL: new RegExp("^CALL\\s+" + name, "i"),
  };
  const pattern = patterns[firstKeyword(statement)];
  if (!pattern) return "";
  const matched = pattern.exec(stripLeadingComments(statement));
  return matched ? matched[1] ?? matched[2] ?? "" : "";
}

/**
 * S3-106：是否是"本条语句就是要删表"的语句（剥离前导空白与注释后以 `DROP TABLE …` 开头）。
 *
 * **为什么不能用"语句文本里出现 DROP TABLE 字样"的包含判定**（原实现是
 * `if (/DROP\s+TABLE/i.test(stmt)) continue;`）：外部迁移里的过程定义
 * （`CREATE PROCEDURE … BEGIN … END`）经 splitSqlStatements 后会作为**一条完整语句**下发，
 * 其体内只要出现 `DROP TABLE` 字样（例如拼动态 SQL 用的字符串 `SET @sql = 'DROP TABLE …'`），
 * 包含判定就会把**整条过程定义**静默跳过——无日志、无报错，过程永远建不成；
 * 本项目已因"静默跳过/静默失效"付出过代价（踩坑[63] 的丢块、MIG 系列），故收窄判据。
 *
 * 判据为何天然满足"不属于过程体内部"：过程定义整条下发时首关键字是 `CREATE`，
 * 因此过程体内的 `DROP TABLE` 不可能成为本条语句的首关键字；只有本条语句本身就是
 * `DROP TABLE …`（含被前导整行注释包裹的情形，如 `-- 说明` 换行后 `DROP TABLE IF EXISTS x`、
 * 以及 `DELIMITER $$` 下的 `DROP TABLE x$$`）才会命中拦截。
 */
export function isDropTableStatement(statement: string): boolean {
  return /^DROP\s+TABLE\b/i.test(stripLeadingComments(statement));
}

/**
 * 写闸门（block）判定 + 跳过日志：命中"数据写语句 / CALL"时返回 true（调用方据此跳过执行）。
 * 单独成函数的原因：`runMigrations` 已在该仓库 eslint `complexity` 告警线上（HEAD 44 / 上限 15），
 * 把闸门分支收进这里，可让本次改动不额外抬高 `runMigrations` 的复杂度数值。
 */
function blockedByWriteGate(statement: string, file: string, gate: MigrationWriteGate): boolean {
  if (gate !== "block" || !isDataWriteStatement(statement)) return false;
  const stmtType = firstKeyword(statement);
  const target = statementTarget(statement);
  logger.warn(
    `[migration] ${file}: 写闸门 block 跳过 ${stmtType} 语句` +
      (target ? `（目标 ${target}）` : "") +
      "；如确需放行请显式设置 MIGRATION_WRITE_GATE=allow"
  );
  return true;
}

export async function runMigrations(): Promise<void> {
  if (env.USE_MOCK_DB) return;

  let conn;
  try {
    conn = await mysql.createConnection({
      host: env.DB_HOST,
      port: env.DB_PORT,
      user: env.DB_USER,
      password: env.DB_PASSWORD,
      database: env.DB_NAME,
      multipleStatements: true,
      connectTimeout: 10000,
    });
  } catch (e: unknown) {
    logger.error("[migration] 数据库连接失败:", (e as any).message);
    return;
  }

  try {
    // ============================================================
    // 第0步：创建核心系统表（如果不存在）
    // ============================================================
    logger.info("[migration] 检查/创建核心系统表...");

    await safeExec(conn, `
      CREATE TABLE IF NOT EXISTS t_sys_user (
        id INT UNSIGNED NOT NULL AUTO_INCREMENT,
        username VARCHAR(50) NOT NULL COMMENT '用户名',
        password_hash VARCHAR(255) NOT NULL COMMENT '密码hash',
        real_name VARCHAR(50) DEFAULT NULL COMMENT '真实姓名',
        email VARCHAR(128) DEFAULT NULL COMMENT '邮箱',
        phone VARCHAR(20) DEFAULT NULL COMMENT '手机号',
        store_id INT UNSIGNED DEFAULT NULL COMMENT '所属门店ID',
        status TINYINT NOT NULL DEFAULT 1 COMMENT '状态 1=正常 0=禁用',
        tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
        login_fail_count INT DEFAULT 0 COMMENT '登录失败次数',
        locked_until DATETIME DEFAULT NULL COMMENT '锁定截止时间',
        last_login_at DATETIME DEFAULT NULL COMMENT '最后登录时间',
        default_homepage VARCHAR(50) DEFAULT NULL COMMENT '默认首页',
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        PRIMARY KEY (id),
        UNIQUE KEY uk_username_tenant (username, tenant_id),
        KEY idx_tenant (tenant_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='系统用户表'
    `, "创建 t_sys_user 表");

    await safeExec(conn, `
      CREATE TABLE IF NOT EXISTS t_sys_role (
        id INT UNSIGNED NOT NULL AUTO_INCREMENT,
        role_code VARCHAR(50) NOT NULL COMMENT '角色编码',
        role_name VARCHAR(50) NOT NULL COMMENT '角色名称',
        description VARCHAR(255) DEFAULT NULL COMMENT '角色描述',
        status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE' COMMENT '状态',
        tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        PRIMARY KEY (id),
        UNIQUE KEY uk_role_code_tenant (role_code, tenant_id),
        KEY idx_tenant (tenant_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='系统角色表'
    `, "创建 t_sys_role 表");

    await safeExec(conn, `
      CREATE TABLE IF NOT EXISTS t_sys_user_role (
        id INT UNSIGNED NOT NULL AUTO_INCREMENT,
        user_id INT UNSIGNED NOT NULL COMMENT '用户ID',
        role_id INT UNSIGNED NOT NULL COMMENT '角色ID',
        tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        PRIMARY KEY (id),
        UNIQUE KEY uk_user_role_tenant (user_id, role_id, tenant_id),
        KEY idx_tenant (tenant_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='用户角色关联表'
    `, "创建 t_sys_user_role 表");

    // ============================================================
    // 第1步：创建/修复 t_tenant 表
    // ============================================================
    logger.info("[migration] 创建/修复 t_tenant 表...");

    // 先创建表（如果不存在）
    await safeExec(conn, `
      CREATE TABLE IF NOT EXISTS t_tenant (
        id VARCHAR(36) PRIMARY KEY COMMENT '租户ID',
        name VARCHAR(100) NOT NULL COMMENT '租户名称',
        contact_name VARCHAR(50) COMMENT '联系人',
        contact_phone VARCHAR(20) COMMENT '联系电话',
        plan VARCHAR(20) DEFAULT 'basic' COMMENT '套餐',
        status TINYINT DEFAULT 1 COMMENT '1=正常 0=停用',
        expire_at DATETIME COMMENT '到期时间',
        created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
        updated_at DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        INDEX idx_tenant_status (status),
        INDEX idx_tenant_expire (expire_at)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='租户表'
    `, "创建 t_tenant 表");

    // 修复 t_tenant 表可能缺少的列（旧表可能只有部分列）
    const tenantColumns = [
      { name: "name", def: "VARCHAR(100) NOT NULL COMMENT '租户名称'" },
      { name: "contact_name", def: "VARCHAR(50) COMMENT '联系人'" },
      { name: "contact_phone", def: "VARCHAR(20) COMMENT '联系电话'" },
      { name: "plan", def: "VARCHAR(20) DEFAULT 'basic' COMMENT '套餐'" },
      { name: "status", def: "TINYINT DEFAULT 1 COMMENT '1=正常 0=停用'" },
      { name: "expire_at", def: "DATETIME COMMENT '到期时间'" },
      { name: "created_at", def: "DATETIME DEFAULT CURRENT_TIMESTAMP" },
      { name: "updated_at", def: "DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP" },
    ];
    for (const col of tenantColumns) {
      await safeExec(conn,
        `ALTER TABLE t_tenant ADD COLUMN \`${col.name}\` ${col.def}`,
        `t_tenant.${col.name}`
      );
    }

    // 插入默认租户
    try {
      // 先检查 name 列是否存在
      const [colCheck] = await conn.query(
        `SELECT COUNT(*) AS cnt FROM information_schema.COLUMNS
         WHERE TABLE_SCHEMA = ? AND TABLE_NAME = 't_tenant' AND COLUMN_NAME = 'name'`,
        [env.DB_NAME]
      ) as unknown as Record<string, unknown>[];
      const hasName = ((colCheck[0] as any)?.cnt ?? 0) > 0;

      const [tRows] = await conn.query("SELECT id FROM t_tenant WHERE id = 'default'") as unknown as Record<string, unknown>[];
      if ((tRows as unknown as any[]).length === 0 && hasName) {
        await safeExec(conn, `
          INSERT INTO t_tenant (id, name, contact_name, contact_phone, plan, status)
          VALUES ('default', '默认租户', '系统管理员', '13800138000', 'basic', 1)
        `, "插入默认租户");
      } else if ((tRows as unknown as any[]).length > 0 && hasName) {
        await safeExec(conn,
          `UPDATE t_tenant SET name = '默认租户' WHERE id = 'default' AND (name IS NULL OR name = '')`,
          "更新默认租户名称"
        );
      } else {
        logger.info("[migration] t_tenant 表缺少 name 列，跳过租户数据操作");
      }
    } catch (e: unknown) {
      logger.error("[migration] 租户数据操作失败:", (e as any).message);
    }

    // ============================================================
    // 第1.5步：从 init_database.sql 创建所有业务表（62张，全部 t_ 前缀）
    // ============================================================
    logger.info("[migration] 检查/创建业务表（init_database.sql）...");
    try {
      const initDbPath = findSqlFile("init_database.sql");
      if (existsSync(initDbPath)) {
        let initSql = readFileSync(initDbPath, "utf8");
        // 去掉 CREATE DATABASE / USE 语句（已在外部选择数据库）
        initSql = initSql.replace(/CREATE\s+DATABASE[^;]+;/gi, "");
        initSql = initSql.replace(/USE\s+\w+;/gi, "");
        initSql = initSql.replace(/SET\s+FOREIGN_KEY_CHECKS[^;]+;/gi, "");
        initSql = initSql.replace(/SET\s+NAMES[^;]+;/gi, "");

        // 拆分语句，只执行 CREATE TABLE 语句
        //
        // S3-149：改用与外部迁移段同源的 splitSqlStatements 切分。
        // 旧写法 `initSql.split(";").map(trim).filter(s => s.toUpperCase().startsWith("CREATE TABLE"))`
        // 会把"以 `--` 注释行开头的整块语句"连同紧随其后的 CREATE TABLE 一起丢弃——而
        // docs/init_database.sql 每块建表都以注释行开头 ⇒ 实际命中 **0 条**，却仍打印
        // "业务表完成（总0张）"这种假成功：空库缺 t_sys_config（注册链路 ER_NO_SUCH_TABLE），
        // 且 t_store 被 001_phase1_schema.sql 的旧定义抢先建成（缺 tenant_id / status 为 tinyint）。
        // 拆块语义（剥块首整行注释后再判空、过程体不拆、字面量内分隔符不切）见 splitSqlStatements 注释。
        const statements = splitSqlStatements(initSql)
          .filter(s => /^CREATE\s+TABLE\b/i.test(s));

        // S3-149 防再退化：文件存在且非空却解析出 0 条 CREATE TABLE（切分逻辑退回旧写法即命中）
        // ⇒ 显式判红，不允许再打印"业务表完成（总0张）"的假成功。
        if (statements.length === 0 && initSql.trim().length > 0) {
          throw new Error(
            "init_database.sql 存在且非空，但解析出 0 条 CREATE TABLE 语句（语句切分疑似退化，拒绝假成功）"
          );
        }

        let created = 0;
        let skipped = 0;
        for (const stmt of statements) {
          try {
            await conn.query(stmt);
            created++;
          } catch (e: any) {
            // ER_TABLE_EXISTS_ERROR = 已存在，正常跳过
            if (SKIP_ERRORS.has(e.code)) {
              skipped++;
            } else {
              logger.warn(`[migration] init_database 建表失败(${e.code}): ${String(e.message || "").slice(0, 120)}`);
            }
          }
        }
        logger.info(`[migration] init_database.sql 业务表完成（总${statements.length}张，实际建${created}，已存在跳过${skipped}）`);
      } else {
        logger.warn("[migration] init_database.sql 未找到，将仅依赖 Step5.5 兜底建表");
      }
    } catch (e: unknown) {
      // 错误不中止，后续 Step5.5 仍有兜底建表逻辑（6 张高频依赖表）
      logger.error("[migration] init_database.sql 解析失败（已启动 Step5.5 兜底建表）:", (e as any).message);
    }

    // ============================================================
    // 第2步：添加 tenant_id 列到所有表
    // ============================================================
    logger.info(`[migration] 为 ${TENANT_TABLES.length} 张表添加 tenant_id...`);
    for (const table of TENANT_TABLES) {
      await safeExec(conn,
        `ALTER TABLE \`${table}\` ADD COLUMN \`tenant_id\` VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID'`,
        `${table}.tenant_id`
      );
      await safeExec(conn,
        `ALTER TABLE \`${table}\` ADD INDEX \`idx_${table}_tenant\` (\`tenant_id\`)`,
        `${table}.idx_tenant`
      );
    }

    // ============================================================
    // 第2.5步：t_sys_config 唯一键改为按租户隔离 (config_key, tenant_id)
    // 原 uk_config_key 仅对 config_key 全局唯一，多租户同配置键会冲突；
    // 后端读写均为 config_key + tenant_id（batchUpdateConfigs/platform-msg-config）。
    // S3-190（原收口第 56 项）：原写法 `DROP INDEX uk_config_key, ADD UNIQUE KEY …` **无守卫**——
    // 该表由 init_database.sql:42（本文件第1步执行）与 005_phase3_sys_config.sql:22 直接建出
    // `uk_config_key_tenant`，**从来不建 uk_config_key** ⇒ 空库上 DROP 恒报
    // `Can't DROP INDEX 'uk_config_key'; check that it exists`（ER_CANT_DROP_FIELD_OR_KEY 不在
    // SKIP_ERRORS ⇒ 恒红日志），且同一条 ALTER 里的 ADD 一并回滚（非幂等）。
    // 改为"存在才 DROP、不存在才 ADD"两步守卫，判据取 information_schema.STATISTICS（与 173 条同款口径）。
    // ============================================================
    logger.info("[migration] 修复 t_sys_config 唯一键为 (config_key, tenant_id)...");
    try {
      const [ukRows] = await conn.query(
        `SELECT
           (SELECT COUNT(*) FROM information_schema.STATISTICS
             WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sys_config'
               AND INDEX_NAME = 'uk_config_key') AS legacy_uk,
           (SELECT COUNT(*) FROM information_schema.STATISTICS
             WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 't_sys_config'
               AND INDEX_NAME = 'uk_config_key_tenant') AS tenant_uk`
      ) as unknown as Record<string, unknown>[];
      const legacyUk = Number((ukRows[0] as any)?.legacy_uk ?? 0);
      const tenantUk = Number((ukRows[0] as any)?.tenant_uk ?? 0);
      if (legacyUk > 0) {
        await safeExec(conn,
          "ALTER TABLE t_sys_config DROP INDEX uk_config_key",
          "t_sys_config.uk_config_key（存在才 DROP）"
        );
      }
      if (tenantUk === 0) {
        await safeExec(conn,
          "ALTER TABLE t_sys_config ADD UNIQUE KEY uk_config_key_tenant (config_key, tenant_id)",
          "t_sys_config.uk_config_key_tenant"
        );
      } else {
        logger.info("[migration] t_sys_config.uk_config_key_tenant 已存在，跳过 ADD（守卫生效）");
      }
    } catch (e: unknown) {
      logger.error("[migration] t_sys_config 唯一键修复失败:", (e as any).message);
    }

    // ============================================================
    // 第3步：更新已有数据的 tenant_id
    // ============================================================
    await safeExec(conn,
      "UPDATE t_sys_user SET tenant_id = 'default' WHERE tenant_id IS NULL OR tenant_id = ''",
      "更新 sys_user tenant_id"
    );
    await safeExec(conn,
      "UPDATE t_store SET tenant_id = 'default' WHERE tenant_id IS NULL OR tenant_id = ''",
      "更新 t_store tenant_id"
    );

    // ============================================================
    // 第4步：修复 SHA256 密码为 bcrypt
    // ============================================================
    try {
      const [shaUsers] = await conn.query(
        "SELECT id, password_hash FROM t_sys_user WHERE password_hash NOT LIKE '$2b$%' AND LENGTH(password_hash) = 64"
      );
      const users = shaUsers as Record<string, unknown>[];
      if (users.length > 0) {
        logger.info(`[migration] 修复 ${users.length} 个 SHA256 密码为 bcrypt...`);
        // S3-175（P0 安全）：旧 SHA256 口令**禁止**静默重置为**公开的固定弱口令**（迁移原先即如此），
        // 改为每个账号**各自随机**；明文口令不落日志，需人工设定。
        for (const user of users) {
          const hash = hashPasswordSync(randomBytes(24).toString("hex"));
          await conn.query("UPDATE t_sys_user SET password_hash = ? WHERE id = ?", [hash, user.id]);
        }
        logger.info(`[migration] 已将 ${users.length} 个账号口令重置为随机值，需人工设定（明文不入日志）`);
      }
    } catch (e: unknown) {
      logger.error("[migration] 密码修复失败:", (e as any).message);
    }

    // ============================================================
    // 第5步：修复 sys_role 表 status 字段值为整数
    // ============================================================
    await safeExec(conn,
      "UPDATE t_sys_role SET status = 1 WHERE status = 'ACTIVE'",
      "修复 sys_role.status"
    );

    // ============================================================
    // 第5.5步：创建缺失的表 + 添加缺失的字段
    // ============================================================
    logger.info("[migration] 创建缺失的表和字段...");

    // 5.5.1 创建 t_stock_warning 表（看板需要）
    await safeExec(conn, `
      CREATE TABLE IF NOT EXISTS t_stock_warning (
        id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '预警ID',
        tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
        sku_id BIGINT UNSIGNED DEFAULT NULL COMMENT 'SKU ID',
        sku_name VARCHAR(128) DEFAULT NULL COMMENT 'SKU名称',
        current_stock INT NOT NULL DEFAULT 0 COMMENT '当前库存',
        warning_threshold INT NOT NULL DEFAULT 0 COMMENT '预警阈值',
        warning_level VARCHAR(32) NOT NULL DEFAULT 'WARNING' COMMENT '预警级别: URGENT/WARNING/INFO',
        store_name VARCHAR(100) DEFAULT NULL COMMENT '门店名称',
        status VARCHAR(32) NOT NULL DEFAULT 'ACTIVE' COMMENT '状态: ACTIVE/RESOLVED',
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
        updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
        PRIMARY KEY (id),
        KEY idx_stock_warning_sku (sku_id),
        KEY idx_stock_warning_level (warning_level),
        KEY idx_stock_warning_status (status),
        KEY idx_stock_warning_tenant (tenant_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='库存预警表'
    `, "创建 t_stock_warning 表");

    // 5.5.1b 创建 t_store_control_config 表（门店管控需要）
    await safeExec(conn, `
      CREATE TABLE IF NOT EXISTS t_store_control_config (
        id INT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '配置ID',
        store_id INT NOT NULL COMMENT '门店ID',
        auto_open_time VARCHAR(10) DEFAULT NULL COMMENT '自动开门时间 HH:mm',
        auto_close_time VARCHAR(10) DEFAULT NULL COMMENT '自动关门时间 HH:mm',
        max_daily_orders INT DEFAULT NULL COMMENT '每日最大订单数',
        max_order_amount DECIMAL(10,2) DEFAULT NULL COMMENT '单笔最大金额',
        suspended_reason VARCHAR(500) DEFAULT NULL COMMENT '停用原因',
        tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
        updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
        PRIMARY KEY (id),
        UNIQUE KEY uk_store_tenant (store_id, tenant_id),
        KEY idx_tenant (tenant_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='门店管控配置表'
    `, "创建 t_store_control_config 表");

    // 5.5.2 为 t_store 表添加缺失字段（门店列表需要）
    const storeColumns = [
      { name: "miniapp_appid", def: "VARCHAR(128) DEFAULT NULL COMMENT '小程序appid'" },
      { name: "wx_merchant_name", def: "VARCHAR(128) DEFAULT NULL COMMENT '微信商户名称'" },
      { name: "wx_service_phone", def: "VARCHAR(32) DEFAULT NULL COMMENT '微信客服电话'" },
      { name: "wx_head_img", def: "VARCHAR(512) DEFAULT NULL COMMENT '微信头像URL'" },
      { name: "wx_qrcode_url", def: "VARCHAR(512) DEFAULT NULL COMMENT '微信二维码URL'" },
    ];
    for (const col of storeColumns) {
      await safeExec(conn,
        `ALTER TABLE t_store ADD COLUMN \`${col.name}\` ${col.def}`,
        `t_store.${col.name}`
      );
    }

    // 5.5.3 为 sys_user 表添加 email 字段（用户列表需要）
    await safeExec(conn,
      "ALTER TABLE t_sys_user ADD COLUMN `email` VARCHAR(128) DEFAULT NULL COMMENT '邮箱'",
      "sys_user.email"
    );

    // 5.5.3c 创建 t_brand 表（商品品牌），init_database.sql 中缺失，仅在 070_品牌表.sql 有建表
    await safeExec(conn, `
      CREATE TABLE IF NOT EXISTS t_brand (
        id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '品牌ID',
        name VARCHAR(64) NOT NULL COMMENT '品牌名称',
        logo VARCHAR(512) DEFAULT NULL COMMENT '品牌Logo',
        description VARCHAR(255) DEFAULT NULL COMMENT '品牌描述',
        sort_no INT NOT NULL DEFAULT 0 COMMENT '排序号',
        status TINYINT NOT NULL DEFAULT 1 COMMENT '状态 1=启用 0=停用',
        tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
        updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
        PRIMARY KEY (id),
        KEY idx_brand_tenant (tenant_id),
        KEY idx_brand_sort (sort_no)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='品牌表'
    `, "创建 t_brand 表");

    // 5.5.3d 兜底创建 6 张核心API高频依赖表（与 init_database.sql 重复但不冲突）
    //     原因：R66-14 排查发现若 init_database.sql 解析失败或路径异常，Step1.5 会静默跳过，
    //     导致 dashboard/sales/products 等 12 个高频 API 因缺表抛 500
    const coreTablesSql: Array<[string, string]> = [
      // 商品三表（/api/admin/products 依赖）
      ["t_product_category", `
        CREATE TABLE IF NOT EXISTS t_product_category (
          id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '分类ID',
          tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
          parent_id BIGINT UNSIGNED DEFAULT NULL COMMENT '父分类ID',
          name VARCHAR(64) NOT NULL COMMENT '分类名称',
          icon VARCHAR(256) DEFAULT NULL COMMENT '分类图标',
          code VARCHAR(64) DEFAULT NULL COMMENT '分类编码',
          sort_no INT NOT NULL DEFAULT 0 COMMENT '排序号',
          status TINYINT NOT NULL DEFAULT 1 COMMENT '状态 1=启用 0=停用',
          allow_online_sale TINYINT NOT NULL DEFAULT 1 COMMENT '是否允许线上销售 1=允许 0=禁止',
          created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
          updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
          PRIMARY KEY (id),
          KEY idx_product_category_parent (parent_id),
          KEY idx_product_category_status (status, sort_no),
          KEY idx_product_category_tenant (tenant_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='商品分类表'
      `],
      ["t_product_spu", `
        CREATE TABLE IF NOT EXISTS t_product_spu (
          id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '商品ID',
          tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
          spu_code VARCHAR(64) NOT NULL COMMENT '商品编码',
          name VARCHAR(128) NOT NULL COMMENT '商品名称',
          category_id BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '分类ID',
          brand_id BIGINT UNSIGNED DEFAULT NULL COMMENT '品牌ID',
          brand VARCHAR(128) DEFAULT NULL COMMENT '品牌（冗余名称，迁移兼容）',
          unit VARCHAR(32) DEFAULT NULL COMMENT '单位',
          specs VARCHAR(256) DEFAULT NULL COMMENT '规格',
          alcohol_content VARCHAR(32) DEFAULT NULL COMMENT '酒精度数',
          origin VARCHAR(128) DEFAULT NULL COMMENT '产地',
          main_image VARCHAR(512) DEFAULT NULL COMMENT '主图URL',
          image_urls JSON DEFAULT NULL COMMENT '轮播图URL(JSON)',
          detail TEXT DEFAULT NULL COMMENT '商品详情HTML',
          sale_channels JSON DEFAULT NULL COMMENT '可售渠道(MINIAPP/STORE等JSON)',
          sort_no INT NOT NULL DEFAULT 0 COMMENT '排序号',
          is_new TINYINT NOT NULL DEFAULT 0 COMMENT '新品标记 1=是 0=否',
          is_recommend TINYINT NOT NULL DEFAULT 0 COMMENT '推荐标记 1=是 0=否',
          enabled TINYINT NOT NULL DEFAULT 1 COMMENT '商品启用 1=启用 0=停用（停用后开单/采购不可选）',
          shelf_life_on TINYINT NOT NULL DEFAULT 1 COMMENT '保质期开关 1=开单需录入生产日期与保质期',
          batch_on TINYINT NOT NULL DEFAULT 0 COMMENT '批次开关 1=开单需选择商品批次',
          description VARCHAR(512) DEFAULT NULL COMMENT '商品简介',
          marketing_tags JSON DEFAULT NULL COMMENT '营销标签(JSON)',
          status VARCHAR(32) NOT NULL DEFAULT 'DRAFT' COMMENT '状态 DRAFT/ON_SALE/OFF_SALE/DELETED',
          created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
          updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
          PRIMARY KEY (id),
          UNIQUE KEY uk_product_spu_code (spu_code),
          KEY idx_product_spu_category_status (category_id, status),
          KEY idx_product_spu_brand (brand_id),
          KEY idx_product_spu_tenant (tenant_id),
          FULLTEXT KEY ft_product_spu_name (name)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='商品SPU表'
      `],
      ["t_product_sku", `
        CREATE TABLE IF NOT EXISTS t_product_sku (
          id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT 'SKU ID',
          tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
          spu_id BIGINT UNSIGNED NOT NULL COMMENT '关联SPU ID',
          sku_code VARCHAR(64) NOT NULL COMMENT 'SKU编码',
          barcode VARCHAR(128) DEFAULT NULL COMMENT '商品条码',
          sku_name VARCHAR(128) NOT NULL COMMENT 'SKU名称',
          volume VARCHAR(32) DEFAULT NULL COMMENT '净含量(500ml/1L)',
          packaging VARCHAR(32) DEFAULT NULL COMMENT '包装类型(瓶装/罐装/桶装)',
          base_unit VARCHAR(16) NOT NULL DEFAULT '瓶' COMMENT '基础单位',
          box_unit VARCHAR(16) NOT NULL DEFAULT '箱' COMMENT '组合单位',
          box_ratio DECIMAL(18,6) NOT NULL DEFAULT 1.000000 COMMENT '箱瓶比例（1组合单位=N主单位，允许小数）',
          temperature VARCHAR(32) NOT NULL DEFAULT 'NORMAL' COMMENT '温度属性 NORMAL/CHILLED',
          trace_enabled TINYINT NOT NULL DEFAULT 0 COMMENT '是否启用追溯 1=是 0=否',
          warning_threshold INT NOT NULL DEFAULT 0 COMMENT '库存预警阈值(瓶)',
          status TINYINT NOT NULL DEFAULT 1 COMMENT '状态 1=启用 0=停用',
          created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
          updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
          PRIMARY KEY (id),
          UNIQUE KEY uk_product_sku_code (sku_code),
          -- S3-151：条码唯一键由 (barcode) 全库唯一改为 (tenant_id, barcode) 租户内唯一；与 docs/migrations/194 同口径
          UNIQUE KEY uk_product_sku_tenant_barcode (tenant_id, barcode),
          KEY idx_product_sku_spu (spu_id),
          KEY idx_product_sku_trace (trace_enabled),
          KEY idx_product_sku_tenant (tenant_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='商品SKU表'
      `],
      ["t_product_price", `
        CREATE TABLE IF NOT EXISTS t_product_price (
          id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '价格ID',
          tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
          sku_id BIGINT UNSIGNED NOT NULL COMMENT 'SKU ID',
          cost_price DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '成本价',
          retail_price DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '统一零售价',
          wholesale_price DECIMAL(12,2) DEFAULT NULL COMMENT '批发价',
          miniapp_price DECIMAL(12,2) DEFAULT NULL COMMENT '小程序渠道价',
          store_price DECIMAL(12,2) DEFAULT NULL COMMENT '线下门店售价',
          created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
          updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
          PRIMARY KEY (id),
          UNIQUE KEY uk_product_price_sku (sku_id),
          KEY idx_product_price_tenant (tenant_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='商品价格表'
      `],
      // 销售单（Dashboard 12 个接口依赖 bill_no/business_status）
      ["t_sale_bill", `
        CREATE TABLE IF NOT EXISTS t_sale_bill (
          id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '销售单ID',
          tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
          bill_no VARCHAR(64) NOT NULL COMMENT '销售单号',
          store_id BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '门店ID',
          customer_id BIGINT UNSIGNED DEFAULT NULL COMMENT '客户ID',
          customer_name VARCHAR(64) DEFAULT NULL COMMENT '客户名称快照',
          customer_mobile VARCHAR(20) DEFAULT NULL COMMENT '客户手机号快照',
          customer_type VARCHAR(32) NOT NULL DEFAULT 'RETAIL' COMMENT '客户类型 RETAIL/WHOLESALE',
          sale_type VARCHAR(32) NOT NULL DEFAULT 'CASH' COMMENT '销售类型 CASH/CREDIT',
          business_status VARCHAR(32) NOT NULL DEFAULT 'CREATED' COMMENT '业务状态 DRAFT/CREATED/COMPLETED/VOIDED/RETURNED',
          collection_status VARCHAR(32) NOT NULL DEFAULT 'UNPAID' COMMENT '收款状态 UNPAID/PARTIAL/PAID/OVERDUE',
          due_date DATE DEFAULT NULL COMMENT '应收截止日期',
          statement_id BIGINT UNSIGNED DEFAULT NULL COMMENT '对账单ID',
          goods_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '商品金额',
          discount_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '优惠金额',
          rounding_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '抹零金额',
          receivable_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '应收金额',
          received_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '已收金额',
          unreceived_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '未收金额',
          operator_id BIGINT UNSIGNED DEFAULT NULL COMMENT '开单人ID',
          remark VARCHAR(255) DEFAULT NULL COMMENT '客户可见备注',
          internal_remark VARCHAR(255) DEFAULT NULL COMMENT '内部备注',
          void_reason VARCHAR(255) DEFAULT NULL COMMENT '作废原因',
          created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
          updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
          PRIMARY KEY (id),
          UNIQUE KEY uk_sale_bill_no (bill_no),
          KEY idx_sale_bill_store (store_id),
          KEY idx_sale_bill_status (business_status),
          KEY idx_sale_bill_created (created_at),
          KEY idx_sale_bill_tenant (tenant_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='销售单表'
      `],
      // 采购单（采购看板依赖）
      ["t_purchase_order", `
        CREATE TABLE IF NOT EXISTS t_purchase_order (
          id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '采购单ID',
          tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
          order_no VARCHAR(64) NOT NULL COMMENT '采购单号',
          supplier_id BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '供应商ID',
          supplier_name VARCHAR(128) DEFAULT NULL COMMENT '供应商名称快照',
          store_id BIGINT UNSIGNED NOT NULL DEFAULT 0 COMMENT '入库门店ID',
          order_status VARCHAR(32) NOT NULL DEFAULT 'DRAFT' COMMENT '订单状态 DRAFT/PENDING/APPROVED/PARTIAL/COMPLETED/CANCELLED',
          goods_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '商品金额',
          tax_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '税额',
          discount_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '优惠金额',
          payable_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '应付金额',
          paid_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '已付金额',
          unpaid_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00 COMMENT '未付金额',
          expected_date DATE DEFAULT NULL COMMENT '预计到货日期',
          actual_date DATE DEFAULT NULL COMMENT '实际到货日期',
          operator_id BIGINT UNSIGNED DEFAULT NULL COMMENT '制单人ID',
          auditor_id BIGINT UNSIGNED DEFAULT NULL COMMENT '审核人ID',
          audited_at DATETIME DEFAULT NULL COMMENT '审核时间',
          remark VARCHAR(255) DEFAULT NULL COMMENT '备注',
          created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
          updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
          PRIMARY KEY (id),
          UNIQUE KEY uk_purchase_order_no (order_no),
          KEY idx_purchase_order_supplier (supplier_id),
          KEY idx_purchase_order_status (order_status),
          KEY idx_purchase_order_created (created_at),
          KEY idx_purchase_order_tenant (tenant_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='采购订单表'
      `],
    ];
    for (const [tbl, sql] of coreTablesSql) {
      await safeExec(conn, sql, `兜底创建 ${tbl}`);
    }

    // 5.5.4 为 product_spu 表添加缺失字段（商品列表需要，含 brand_id 外键列）
    const spuColumns = [
      { name: "brand_id", def: "BIGINT UNSIGNED DEFAULT NULL COMMENT '品牌ID（商品JOIN t_brand）'" },
      { name: "brand", def: "VARCHAR(128) DEFAULT NULL COMMENT '品牌（冗余名称）'" },
      { name: "unit", def: "VARCHAR(32) DEFAULT NULL COMMENT '单位'" },
      { name: "specs", def: "VARCHAR(256) DEFAULT NULL COMMENT '规格'" },
      { name: "alcohol_content", def: "VARCHAR(32) DEFAULT NULL COMMENT '酒精度数'" },
      { name: "origin", def: "VARCHAR(128) DEFAULT NULL COMMENT '产地'" },
      { name: "sale_channels", def: "JSON DEFAULT NULL COMMENT '销售渠道(JSON)'" },
      { name: "description", def: "VARCHAR(512) DEFAULT NULL COMMENT '商品简介'" },
      { name: "marketing_tags", def: "JSON DEFAULT NULL COMMENT '营销标签(JSON)'" },
      { name: "enabled", def: "TINYINT NOT NULL DEFAULT 1 COMMENT '商品启用 1=启用 0=停用（停用后开单/采购不可选）'" },
      { name: "shelf_life_on", def: "TINYINT NOT NULL DEFAULT 1 COMMENT '保质期开关 1=开单需录入生产日期与保质期'" },
      { name: "batch_on", def: "TINYINT NOT NULL DEFAULT 0 COMMENT '批次开关 1=开单需选择商品批次'" },
    ];
    for (const col of spuColumns) {
      await safeExec(conn,
        `ALTER TABLE t_product_spu ADD COLUMN \`${col.name}\` ${col.def}`,
        `product_spu.${col.name}`
      );
    }

    // 5.5.5 创建 t_system_feedback 表（建议反馈功能）
    await safeExec(conn, `
      CREATE TABLE IF NOT EXISTS t_system_feedback (
        id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '反馈ID',
        type VARCHAR(16) NOT NULL COMMENT '类型: BUG/FEATURE/IMPROVEMENT/OTHER',
        title VARCHAR(200) NOT NULL COMMENT '标题',
        content TEXT NOT NULL COMMENT '内容',
        contact VARCHAR(100) DEFAULT NULL COMMENT '联系方式',
        screenshot_urls TEXT DEFAULT NULL COMMENT '截图URL列表(JSON)',
        page_url VARCHAR(500) DEFAULT NULL COMMENT '提交页面URL',
        browser_info VARCHAR(500) DEFAULT NULL COMMENT '浏览器信息',
        status VARCHAR(16) NOT NULL DEFAULT 'PENDING' COMMENT '状态: PENDING/PROCESSING/RESOLVED/REJECTED',
        reply TEXT DEFAULT NULL COMMENT '管理员回复',
        user_id BIGINT UNSIGNED DEFAULT NULL COMMENT '提交用户ID',
        tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        PRIMARY KEY (id),
        KEY idx_feedback_type (type),
        KEY idx_feedback_status (status),
        KEY idx_feedback_tenant (tenant_id),
        KEY idx_feedback_user (user_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='用户建议反馈表'
    `, "创建 t_system_feedback 表");

    // 5.5.6 创建 t_error_logs 表（错误收集系统）
    await safeExec(conn, `
      CREATE TABLE IF NOT EXISTS t_error_logs (
        id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '错误日志ID',
        error_type VARCHAR(64) NOT NULL COMMENT '错误类型',
        severity VARCHAR(16) NOT NULL DEFAULT 'ERROR' COMMENT '严重级别: WARN/ERROR/FATAL',
        message TEXT NOT NULL COMMENT '错误消息',
        stack TEXT DEFAULT NULL COMMENT '堆栈信息',
        request_url VARCHAR(500) DEFAULT NULL COMMENT '请求URL',
        request_method VARCHAR(10) DEFAULT NULL COMMENT '请求方法',
        status_code INT DEFAULT NULL COMMENT 'HTTP状态码',
        user_id BIGINT UNSIGNED DEFAULT NULL COMMENT '用户ID',
        tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
        source VARCHAR(16) NOT NULL DEFAULT 'backend' COMMENT '来源: backend/frontend',
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        PRIMARY KEY (id),
        KEY idx_error_logs_type (error_type),
        KEY idx_error_logs_severity (severity),
        KEY idx_error_logs_source (source),
        KEY idx_error_logs_tenant (tenant_id),
        KEY idx_error_logs_created (created_at)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='错误日志表'
    `, "创建 t_error_logs 表");

    // 5.5.7 创建 t_customer_type 表（客户类型自定义配置）
    await safeExec(conn, `
      CREATE TABLE IF NOT EXISTS t_customer_type (
        id INT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '类型ID',
        tenant_id VARCHAR(36) NOT NULL DEFAULT 'default' COMMENT '租户ID',
        name VARCHAR(50) NOT NULL COMMENT '类型名称',
        code VARCHAR(32) NOT NULL COMMENT '类型编码',
        sort INT NOT NULL DEFAULT 0 COMMENT '排序号',
        status TINYINT NOT NULL DEFAULT 1 COMMENT '状态 1=启用 0=禁用',
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        PRIMARY KEY (id),
        UNIQUE KEY uk_code_tenant (code, tenant_id),
        KEY idx_tenant (tenant_id),
        KEY idx_status (status)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='客户类型配置表'
    `, "创建 t_customer_type 表");

    // 5.5.7b 初始化默认客户类型（零售客户/批发客户）
    try {
      const [typeRows] = await conn.query(
        "SELECT id FROM t_customer_type WHERE tenant_id = 'default'"
      ) as unknown as [Record<string, unknown>[]];
      if ((typeRows as unknown as any[]).length === 0) {
        await safeExec(conn, `
          INSERT INTO t_customer_type (name, code, sort, status, tenant_id) VALUES
          ('零售客户', 'RETAIL', 1, 1, 'default'),
          ('批发客户', 'WHOLESALE', 2, 1, 'default')
        `, "初始化默认客户类型");
      }
    } catch (e: unknown) {
      logger.error("[migration] 默认客户类型初始化失败:", (e as any).message);
    }

    // ============================================================
    // 5.5.8 创建AI底座5张表（兜底，防止部署时遗漏 121_ai_base_tables.sql）
    //       5张表: t_platform_ai_config / t_tenant_ai_config / t_ai_audit_log
    //              t_ai_usage_daily / t_tenant_ai_billing
    //       第8步外部迁移也会执行本文件，此处提前兜底确保种子数据阶段表已就位
    //       SQL 使用 CREATE TABLE IF NOT EXISTS + INSERT IGNORE，重复执行无副作用
    //       依据: R70-02 任务 + 《智享AI底座-架构设计文档》v3.2 第7.1节
    // ============================================================
    try {
      const aiSqlPath = findSqlFile("121_ai_base_tables.sql");
      const aiSqlRaw = readFileSync(aiSqlPath, "utf8");
      // 预处理：只移除 USE 语句（与第8步外部迁移保持一致）
      // S3-57：DELIMITER 行**必须保留**——它是切换语句分隔符的指令，由 splitSqlStatements 解析；
      // 此前整行删掉 ⇒ `DELIMITER $$` 过程体会被按 `;` 拆散
      const aiCleaned = aiSqlRaw
        .split("\n")
        .filter((line: string) => {
          const t = line.trim().toUpperCase();
          return !t.startsWith("USE ");
        })
        .join("\n");
      // 拆分语句块并逐条执行（addTablePrefix 对已带 t_ 前缀的表名跳过，安全）
      // MIG-5 + 踩坑[63]：改用 splitSqlStatements，剥离 chunk 开头的整行注释后再判空，
      // 避免"以注释开头的整块语句"把其后的真实语句一起丢弃（121_ai_base_tables.sql 首行即注释，
      // 首张表 t_platform_ai_config 此前会被静默跳过）
      const aiStatements = splitSqlStatements(aiCleaned);
      for (const stmt of aiStatements) {
        await safeExec(conn, addTablePrefix(stmt), "5.5.8 AI底座建表");
      }
      logger.info("[migration] 5.5.8 AI底座5张表兜底建表完成");
    } catch (e: unknown) {
      // 文件未找到或执行异常不中止迁移，第8步外部迁移仍有兜底
      logger.warn("[migration] 5.5.8 AI底座兜底建表跳过:", (e as any).message);
    }

    // ============================================================
    // 第7步：确保默认管理员账号存在
    // ============================================================
    logger.info("[migration] 检查/创建默认管理员账号...");
    try {
      // S3-175（P0 安全）：默认管理员口令**不再写死公开值**。
      // 口径：优先读 env `SEED_ADMIN_PASSWORD`；未配置则**逐账号随机**生成。
      // 明文口令一律不写进日志、不写进代码默认值。
      const seedAdminPassword = process.env.SEED_ADMIN_PASSWORD || "";

      // 7.1 平台管理员 admin（口令：SEED_ADMIN_PASSWORD 优先，未配置则随机；写入 t_sys_user）
      const [adminRows] = await conn.query(
        "SELECT id FROM t_sys_user WHERE username = 'admin' AND tenant_id = 'default'"
      ) as unknown as [Record<string, unknown>[]];
      if ((adminRows as unknown as any[]).length === 0) {
        const adminHash = hashPasswordSync(seedAdminPassword || randomBytes(24).toString("hex"));
        await conn.query(`
          INSERT INTO t_sys_user (username, password_hash, real_name, status, tenant_id, created_at, updated_at)
          VALUES ('admin', ?, '系统管理员', 1, 'default', NOW(), NOW())
        `, [adminHash]);
        logger.info(seedAdminPassword
          ? "[migration] 已创建平台管理员 admin（口令取自 SEED_ADMIN_PASSWORD）"
          : "[migration] 已创建平台管理员 admin：未配置 SEED_ADMIN_PASSWORD ⇒ 已生成随机口令，请立即人工设定（明文不入日志）");

        // 给 admin 分配超级管理员角色
        const [adminUser] = await conn.query(
          "SELECT id FROM t_sys_user WHERE username = 'admin' AND tenant_id = 'default'"
        ) as unknown as [Record<string, unknown>[]];
        const adminId = (adminUser as unknown as any[])[0]?.id;
        if (adminId) {
          // 确保超级管理员角色存在
          await safeExec(conn, `
            INSERT INTO t_sys_role (role_code, role_name, status, tenant_id, created_at, updated_at)
            VALUES ('SUPER_ADMIN', '超级管理员', 'ACTIVE', 'default', NOW(), NOW())
          `, "创建 SUPER_ADMIN 角色");
          const [roleRows] = await conn.query(
            "SELECT id FROM t_sys_role WHERE role_code = 'SUPER_ADMIN' AND tenant_id = 'default'"
          ) as unknown as [Record<string, unknown>[]];
          const roleId = (roleRows as unknown as any[])[0]?.id;
          if (roleId) {
            await conn.query(`
              INSERT IGNORE INTO t_sys_user_role (user_id, role_id, tenant_id, created_at)
              VALUES (?, ?, 'default', NOW())
            `, [adminId, roleId]);
            logger.info("[migration] 已为 admin 分配 SUPER_ADMIN 角色");
          }
        }
      }

      // 7.2 租户管理员 tenant_admin（口令：SEED_ADMIN_PASSWORD 优先，未配置则随机）
      const [tenantRows] = await conn.query(
        "SELECT id FROM t_sys_user WHERE username = 'tenant_admin' AND tenant_id = 'default'"
      ) as unknown as [Record<string, unknown>[]];
      if ((tenantRows as unknown as any[]).length === 0) {
        const tenantHash = hashPasswordSync(seedAdminPassword || randomBytes(24).toString("hex"));
        await conn.query(`
          INSERT INTO t_sys_user (username, password_hash, real_name, status, tenant_id, created_at, updated_at)
          VALUES ('tenant_admin', ?, '租户管理员', 1, 'default', NOW(), NOW())
        `, [tenantHash]);
        logger.info(seedAdminPassword
          ? "[migration] 已创建租户管理员 tenant_admin（口令取自 SEED_ADMIN_PASSWORD）"
          : "[migration] 已创建租户管理员 tenant_admin：未配置 SEED_ADMIN_PASSWORD ⇒ 已生成随机口令，请立即人工设定（明文不入日志）");

        // 给 tenant_admin 分配管理员角色
        const [tenantUser] = await conn.query(
          "SELECT id FROM t_sys_user WHERE username = 'tenant_admin' AND tenant_id = 'default'"
        ) as unknown as [Record<string, unknown>[]];
        const tenantUserId = (tenantUser as unknown as any[])[0]?.id;
        if (tenantUserId) {
          await safeExec(conn, `
            INSERT INTO t_sys_role (role_code, role_name, status, tenant_id, created_at, updated_at)
            VALUES ('ADMIN', '管理员', 'ACTIVE', 'default', NOW(), NOW())
          `, "创建 ADMIN 角色");
          const [aRoleRows] = await conn.query(
            "SELECT id FROM t_sys_role WHERE role_code = 'ADMIN' AND tenant_id = 'default'"
          ) as unknown as [Record<string, unknown>[]];
          const aRoleId = (aRoleRows as unknown as any[])[0]?.id;
          if (aRoleId) {
            await conn.query(`
              INSERT IGNORE INTO t_sys_user_role (user_id, role_id, tenant_id, created_at)
              VALUES (?, ?, 'default', NOW())
            `, [tenantUserId, aRoleId]);
            logger.info("[migration] 已为 tenant_admin 分配 ADMIN 角色");
          }
        }
      }
    } catch (e: unknown) {
      logger.error("[migration] 默认管理员账号创建失败:", (e as any).message);
    }

    // ============================================================
    // 第8步：执行其他 SQL 迁移文件
    // ============================================================
    // 兼容 pm2 --cwd backend 启动（auto-deploy.sh）：docs/migrations 在项目根，
    // cwd 为 backend 时需回退到上级目录查找，避免外部迁移被整体跳过（R95-03 修复：
    // 此前仅查 cwd/docs/migrations，导致 086 之后的建表 SQL（t_receipt/t_print_record 等）在生产未执行）
    const migrationsDir = [
      resolve(process.cwd(), "docs/migrations"),
      resolve(process.cwd(), "../docs/migrations"),
      resolve(process.cwd(), "../../docs/migrations"),
    ].find((candidate) => existsSync(candidate));
    if (migrationsDir) {
      const files = readdirSync(migrationsDir)
        .filter((f) => f.endsWith(".sql") && f !== "add_tenant_id.sql")
        .sort();

      // MIG-4 写闸门：只读一次环境变量（fail-safe 默认 block），并在日志里声明本次运行生效的取值
      const writeGate = resolveWriteGate();
      logger.info(
        writeGate === "block"
          ? "[migration] 外部迁移写闸门=block（默认）：数据写语句 INSERT/UPDATE/DELETE/REPLACE 与 CALL 一律跳过，放行需显式设置 MIGRATION_WRITE_GATE=allow"
          : "[migration] 外部迁移写闸门=allow（显式配置）：数据写语句与 CALL 全部放行"
      );

      for (const file of files) {
        const sql = readFileSync(join(migrationsDir, file), "utf-8");
        logger.info(`[migration] 执行外部迁移: ${file}`);

        // 预处理：只移除 USE 语句
        // S3-57：DELIMITER 行**必须保留**——它是切换语句分隔符的指令，由 splitSqlStatements 解析；
        // 此前整行删掉 ⇒ `DELIMITER $$` 过程体会被按 `;` 拆散（过程残片当独立语句执行、过程从未建成）
        const cleaned = sql
          .split("\n")
          .filter((line) => {
            const t = line.trim().toUpperCase();
            return !t.startsWith("USE ");
          })
          .join("\n");

        // 拆分语句块 — 先按分号分，再处理 $$ 块
        // MIG-5 + 踩坑[63]：改用 splitSqlStatements，剥离 chunk 开头的整行注释后再判空，
        // 避免"以注释开头的整块语句"把其后的真实语句一起丢弃（见 splitSqlStatements 注释）
        const statements = splitSqlStatements(cleaned);

        for (const stmt of statements) {
          // 紧急保护（R95-03）：外部迁移含 DROP TABLE IF EXISTS（001/003 等），
          // 在已上线库上执行会删除重建核心表导致数据丢失（已在生产触发一次）。
          // 后续只允许补建缺失表，禁止任何 DROP。
          // S3-106：判据由"文本包含 DROP TABLE"收窄为"首关键字是 DROP TABLE"——过程定义
          // （CREATE PROCEDURE … BEGIN … END）作为一条完整语句下发，体内含 `DROP TABLE`
          // 字样（如拼动态 SQL 的字符串）时，包含判定会把整条过程定义静默跳过（无日志无报错），
          // 收窄后只拦"本条语句就是要删表"的情形；为什么不能用包含判定的完整理由见
          // isDropTableStatement 的注释。
          if (isDropTableStatement(stmt)) {
            logger.warn(`[migration] ${file}: 跳过 DROP TABLE 语句（保护生产数据）`);
            continue;
          }
          // MIG-4 写闸门：默认挡。只跳过"数据写语句（INSERT/UPDATE/DELETE/REPLACE）与 CALL"，
          // 结构语句（CREATE TABLE / ALTER TABLE / CREATE INDEX）与 SELECT 等非写语句照常执行；
          // 每条被跳过的语句打一行含"文件 + 语句类型 + 目标表"的日志，便于事后核对。
          if (blockedByWriteGate(stmt, file, writeGate)) continue;
          // 自动给所有表名加 t_ 前缀
          const prefixedStmt = addTablePrefix(stmt);
          await safeExec(conn, prefixedStmt, `${file}`);
        }
      }
    }

    // ============================================================
    // 第8.5步：初始化种子数据（仅在表为空时插入，不覆盖已有数据）
    // S3-190（原收口第 55 项）：本步**原先在第6步执行、位于外部迁移（第8步）之前**，而种子写到的
    // 列有相当一部分是外部迁移才补的（典型：t_sys_user.mobile，由
    // 192_租户建租户与归因落点补列.sql:23 补出）⇒ 空库上种子必然
    // `Unknown column 'mobile' in 'INSERT INTO'` 中断，且 try 块内"插入默认门店"之后的全部种子
    // （演示账号 store_manager/store_operator、分类、SPU/SKU、价格、库存、会员、供应商、示例销售单、
    // 采购单）一并未执行 ⇒ 新环境/灾备重建得到的是"静默半成品"。
    // 实测（修复前空库）：t_store=1、t_member=0、t_sale_bill=0、演示账号 0 行，全库只剩 admin/tenant_admin。
    // 顺序修正为"语料先、种子后"——种子依赖的列与表由外部迁移建齐后再插种子。
    // ============================================================
    logger.info("[migration] 检查/初始化种子数据...");
    try {
      await seedData(conn);
    } catch (e: unknown) {
      logger.error("[migration] 种子数据初始化失败:", (e as any).message);
    }

    logger.info("[migration] 所有迁移完成");
  } catch (e: unknown) {
    logger.error("[migration] 迁移过程出错:", (e as any).message);
  } finally {
    await conn.end().catch(() => { });
  }
}
