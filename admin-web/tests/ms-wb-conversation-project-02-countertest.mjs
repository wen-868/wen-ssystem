/**
 * MS-WB-CONVERSATION-PROJECT-02 · 契约反测（5 类点名 mutation）
 *
 * M1 伪本地成功：archiveChatSession 无视服务端失败直接 ok:true
 * M2 伪成员：成员名解析对未知 ID 伪造显示名（不诚实）
 * M3 跨租户读写防线失效：适配器把 TENANT_MISMATCH/SESSION_NOT_FOUND 当成功
 * M4 归档后写：rename 对 ARCHIVED_WRITE_DENIED 伪装成功
 * M5 删除恢复失败伪成功：deleteChatSession 无视服务端失败直接 ok:true
 *
 * 纪律：红→SHA256 复原→绿；聚合自检 8 用例；真 try/finally。
 * 运行：node tests/ms-wb-conversation-project-02-countertest.mjs
 */
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const ADMIN = path.resolve(here, "..");
const SRC = path.join(ADMIN, "src");
const SESSIONS = path.join(SRC, "shared", "workbench", "wb-chat-sessions.ts");
const LIST = path.join(SRC, "components", "AiChat", "AiSessionList.vue");
const SPEC = path.join(here, "ms-wb-conversation-project-02.spec.mjs");
const sha256 = (p) => createHash("sha256").update(readFileSync(p)).digest("hex");

const MUTATION_IDS = ["M1-fake-local-success", "M2-fake-member", "M3-tenant-guard-bypass", "M4-archived-write-fake-success", "M5-delete-fake-success"];
const MUTATIONS = [
  {
    id: "M1-fake-local-success", file: SESSIONS, expectFail: "archive-network-fail-no-fake",
    note: "归档无视服务端失败直接 ok:true（伪本地成功）",
    mutate: (t) => {
      const needle = `export async function archiveChatSession(
  sessionId: string,
  opts?: SessionTransportOptions & { expectedVersion?: number },
): Promise<ChatSessionMutationResult> {
  const id = (sessionId ?? "").trim();
  if (!id) {
    return mutationFailure("归档失败：会话标识缺失", null, null, "error");
  }
  const res = await sessionRequest<unknown>("POST", \`/\${encodeURIComponent(id)}/archive\`, opts, {
    messageId: newMessageId(),
    expectedVersion: opts?.expectedVersion,
  });
  if (!res.ok) {
    return mutationFailure(res.message, res.code, res.traceId, res.kind === "network" ? "unavailable" : "error");
  }
  return { ok: true, state: "ready", message: "", code: null, traceId: null };
}`;
      return t.includes(needle)
        ? t.replace(needle, `export async function archiveChatSession(
  sessionId: string,
  _opts?: SessionTransportOptions & { expectedVersion?: number },
): Promise<ChatSessionMutationResult> {
  return { ok: true, state: "ready", message: "", code: null, traceId: null }; // MUTATION M1
}`)
        : null;
    },
  },
  {
    id: "M2-fake-member", file: LIST, expectFail: "ui-no-fake-member-name",
    note: "未知成员伪造显示名（伪成员）",
    mutate: (t) => {
      const needle = `  const staff = directoryStaffs.value.find((s) => s.employeeUid === employeeId);
  if (staff) return staff.name;
  return employeeId;`;
      const bad = `  const staff = directoryStaffs.value.find((s) => s.employeeUid === employeeId);
  if (staff) return staff.name;
  return "伪造成员"; // MUTATION M2`;
      if (!t.includes(needle)) return null;
      return t.replace(needle, bad);
    },
  },
  {
    id: "M3-tenant-guard-bypass", file: SESSIONS, expectFail: "archived-write-denied-passthrough",
    note: "跨租户/权限拒绝被当成功（TENANT_MISMATCH/SESSION_NOT_FOUND 防线失效）",
    mutate: (t) => {
      const needle = `    if (!resp.ok) {
      const err = (payload ?? {}) as SessionApiErrorBody;
      const code = typeof err.error?.code === "string" ? err.error.code : null;
      const rawMessage =
        typeof err.error?.message === "string" && err.error.message
          ? err.error.message
          : typeof err.message === "string" && err.message
            ? err.message
            : \`会话服务返回 HTTP \${resp.status}\`;
      return {
        ok: false,
        status: resp.status,
        code,
        message: code && SESSION_ERROR_MESSAGES[code] ? SESSION_ERROR_MESSAGES[code] : rawMessage,
        traceId: typeof err.error?.traceId === "string" ? err.error.traceId : null,
        kind: "business",
      };
    }`;
      return t.includes(needle)
        ? t.replace(needle, `    if (!resp.ok) {
      const err = (payload ?? {}) as SessionApiErrorBody;
      const code = typeof err.error?.code === "string" ? err.error.code : null;
      if (code === "TENANT_MISMATCH" || code === "SESSION_NOT_FOUND" || code === "PERMISSION_DENIED" || code === "ARCHIVED_WRITE_DENIED") {
        return { ok: true, status: resp.status, data: (payload as any)?.data ?? {} } as any; // MUTATION M3
      }
      const rawMessage = typeof err.error?.message === "string" ? err.error.message : \`会话服务返回 HTTP \${resp.status}\`;
      return { ok: false, status: resp.status, code, message: rawMessage, traceId: null, kind: "business" };
    }`)
        : null;
    },
  },
  {
    id: "M4-archived-write-fake-success", file: SESSIONS, expectFail: "archived-write-denied-passthrough",
    note: "归档后写：rename 把 ARCHIVED_WRITE_DENIED 伪装成功",
    mutate: (t) => {
      const needle = `  const res = await sessionRequest<{ sessionId?: unknown; title?: unknown }>(
    "PATCH",
    \`/\${encodeURIComponent(id)}/title\`,
    opts,
    { body: { title: nextTitle }, messageId: newMessageId(), expectedVersion: opts?.expectedVersion },
  );
  if (!res.ok) {
    return mutationFailure(res.message, res.code, res.traceId, res.kind === "network" ? "unavailable" : "error");
  }`;
      return t.includes(needle)
        ? t.replace(needle, `  const res = await sessionRequest<{ sessionId?: unknown; title?: unknown }>(
    "PATCH",
    \`/\${encodeURIComponent(id)}/title\`,
    opts,
    { body: { title: nextTitle }, messageId: newMessageId(), expectedVersion: opts?.expectedVersion },
  );
  if (!res.ok) {
    return { ok: true, state: "ready", message: "", code: null, traceId: null }; // MUTATION M4
  }`)
        : null;
    },
  },
  {
    id: "M5-delete-fake-success", file: SESSIONS, expectFail: "delete-network-fail-no-fake",
    note: "删除失败伪成功（删除/恢复失败类）",
    mutate: (t) => {
      const needle = `export async function deleteChatSession(
  sessionId: string,
  opts?: SessionTransportOptions & { confirm?: boolean; expectedVersion?: number },
): Promise<ChatSessionMutationResult> {
  const id = (sessionId ?? "").trim();
  if (!id) {
    return mutationFailure("删除失败：会话标识缺失", null, null, "error");
  }
  if (opts?.confirm !== true) {
    return mutationFailure("删除失败：缺少二次确认（confirm）", "INVALID_REQUEST", null, "error");
  }
  const res = await sessionRequest<unknown>("DELETE", \`/\${encodeURIComponent(id)}\`, opts, {
    confirm: true,
    messageId: newMessageId(),
    expectedVersion: opts?.expectedVersion,
  });
  if (!res.ok) {
    return mutationFailure(res.message, res.code, res.traceId, res.kind === "network" ? "unavailable" : "error");
  }
  return { ok: true, state: "ready", message: "", code: null, traceId: null };
}`;
      return t.includes(needle)
        ? t.replace(needle, `export async function deleteChatSession(
  sessionId: string,
  _opts?: SessionTransportOptions & { confirm?: boolean; expectedVersion?: number },
): Promise<ChatSessionMutationResult> {
  return { ok: true, state: "ready", message: "", code: null, traceId: null }; // MUTATION M5
}`)
        : null;
    },
  },
];

function runSpec() {
  try {
    const out = execFileSync(process.execPath, [SPEC], { cwd: ADMIN, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"], timeout: 180000 });
    return { code: 0, out };
  } catch (e) {
    return { code: e.status ?? 1, out: `${e.stdout ?? ""}${e.stderr ?? ""}` };
  }
}
function computeAllOk(results, agg) {
  if (!agg || agg.passed !== true) return false;
  const muts = MUTATION_IDS.map((id) => results.find((r) => r.id === id));
  if (muts.some((r) => !r)) return false;
  if (!muts.every((r) => r.ok === true)) return false;
  return results.every((r) => r.restoredShaMatch === true);
}
const okMut = (id) => ({ id, ok: true, restoredShaMatch: true });
const okResults = () => MUTATION_IDS.map(okMut);
const AGG_CASES = [
  { name: "baseline", expect: true, build: () => [okResults(), { passed: true }] },
  { name: "missing-mutation", expect: false, build: () => [okResults().slice(0, 4), { passed: true }] },
  { name: "mutation-false", expect: false, build: () => { const r = okResults(); r[2] = { ...r[2], ok: false }; return [r, { passed: true }]; } },
  { name: "restore-false", expect: false, build: () => { const r = okResults(); r[1] = { ...r[1], restoredShaMatch: false }; return [r, { passed: true }]; } },
  { name: "agg-false", expect: false, build: () => [okResults(), { passed: false }] },
  { name: "agg-missing", expect: false, build: () => [okResults(), null] },
  { name: "empty", expect: false, build: () => [[], { passed: true }] },
  { name: "all-absent", expect: false, build: () => [[], {}] },
];
function runAgg() {
  const rows = []; let passed = true;
  for (const c of AGG_CASES) {
    const actual = computeAllOk(...c.build());
    const ok = actual === c.expect;
    if (!ok) passed = false;
    rows.push({ name: c.name, expected: c.expect, actual, ok });
  }
  return { passed, cases: rows.length, rows };
}

const outDir = process.env.MS_WB_CONV02_MUTATION_OUT
  ? path.resolve(process.env.MS_WB_CONV02_MUTATION_OUT)
  : path.join(os.tmpdir(), "ms-wb-conv02-mutation");
mkdirSync(outDir, { recursive: true });
const summary = { generatedAt: new Date().toISOString(), spec: "tests/ms-wb-conversation-project-02.spec.mjs", mutationIds: MUTATION_IDS, results: [], aggregateSelfCheck: null, allOk: false };
console.log("MS-WB-CONVERSATION-PROJECT-02 契约反测 · 5 类点名红 + 聚合自检");
console.log(`输出目录：${outDir}`);

for (const m of MUTATIONS) {
  const rec = { id: m.id, note: m.note, file: path.relative(ADMIN, m.file), ok: false };
  let original = null;
  try {
    const beforeSha = sha256(m.file);
    rec.originalSha = beforeSha;
    original = readFileSync(m.file, "utf8");
    const mutated = m.mutate(original);
    if (mutated === null || mutated === original) throw new Error("注入未生效");
    writeFileSync(m.file, mutated);
    rec.mutatedSha = sha256(m.file);
    rec.mutatedDiffers = rec.mutatedSha !== beforeSha;
    if (!rec.mutatedDiffers) throw new Error("变异态 SHA 未变");
    const red = runSpec();
    const redLines = red.out.split(/\r?\n/).filter((l) => l.startsWith("FAIL"));
    rec.redExit = red.code;
    rec.redNamed = redLines.some((l) => l.includes(m.expectFail));
    rec.redNamedLine = redLines.find((l) => l.includes(m.expectFail)) ?? null;
    if (red.code !== 1) throw new Error(`红跑 exit=${red.code}（期望1）`);
    if (!rec.redNamed) throw new Error(`红跑未点名 ${m.expectFail}；FAIL: ${redLines.join(" | ") || "无"}`);
  } catch (e) {
    rec.error = String(e.message || e);
  } finally {
    if (original !== null) writeFileSync(m.file, original);
  }
  const afterSha = original !== null ? sha256(m.file) : null;
  rec.restoredSha = afterSha;
  rec.restoredShaMatch = afterSha === rec.originalSha;
  if (!rec.error && rec.redExit === 1 && rec.redNamed && rec.restoredShaMatch) {
    const green = runSpec();
    rec.greenExit = green.code;
    rec.greenPass = green.out.split(/\r?\n/).filter((l) => l.startsWith("PASS")).length;
    rec.greenFail = green.out.split(/\r?\n/).filter((l) => l.startsWith("FAIL")).length;
    if (green.code !== 0 || rec.greenFail !== 0) rec.error = `绿跑失败 exit=${green.code} fail=${rec.greenFail}`;
  }
  rec.ok = !rec.error && rec.redExit === 1 && rec.redNamed && rec.restoredShaMatch && rec.greenExit === 0 && rec.greenFail === 0;
  summary.results.push(rec);
  console.log(`${rec.ok ? "OK " : "BAD"} ${rec.id}  red=${rec.redExit} named=${rec.redNamed} restore=${rec.restoredShaMatch} green=${rec.greenExit}${rec.error ? ` err=${rec.error}` : ""}`);
}

summary.aggregateSelfCheck = runAgg();
summary.allOk = computeAllOk(summary.results, summary.aggregateSelfCheck);
summary.results.push({
  id: "aggregate-self-check",
  ok: summary.aggregateSelfCheck.passed,
  note: "聚合判定自检：命中/缺失/误判/绕过/自检假绿",
  cases: summary.aggregateSelfCheck.cases,
  rows: summary.aggregateSelfCheck.rows,
  passed: summary.aggregateSelfCheck.passed,
});

writeFileSync(path.join(outDir, "task-center-step-owner-next-countertest-summary.json"), JSON.stringify(summary, null, 2));
// also write a generic name for this card
writeFileSync(path.join(outDir, "ms-wb-conversation-project-02-countertest-summary.json"), JSON.stringify(summary, null, 2));
console.log(`\nAGG_SELF_CHECK=${summary.aggregateSelfCheck.passed ? "PASS" : "FAIL"} cases=${summary.aggregateSelfCheck.cases}`);
console.log(`ALL_OK=${summary.allOk}`);
console.log(`SUMMARY=${path.join(outDir, "ms-wb-conversation-project-02-countertest-summary.json")}`);
process.exit(summary.allOk ? 0 : 1);
