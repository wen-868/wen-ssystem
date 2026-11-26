/**
 * MS-WB-TASK-CENTER-STEP-OWNER-NEXT-01 · 契约反测（mutation countertest）
 *
 * 5 类点名红（卡 §四.7）：
 *   M1 删 assignee 读取     deriveFlowSteps 恒 null              ⇒ §一1 红
 *   M2 删 nextAction 读取   parsePlans 恒 null                   ⇒ §一2 红
 *   M3 伪造后继 plan id     deriveSuccessorPlanId 恒返回固定 id  ⇒ §三2 红（无新增也返回 id）
 *   M4 放开单据路径校验     resolveDocumentPath 恒返回原文       ⇒ §四2 红（协议头被放行）
 *   M5 删 fail-closed 文案   WB_STEP_UNAVAILABLE 改假名字         ⇒ §二3 红
 *
 * 装置纪律（门2 终审口径）：computeAllOk 纯函数聚合 + 聚合自检 8 用例 + 反探针
 *   + 真 try/finally + SHA 全等复原 + 输出缺省 %TEMP%（写 evidence 须 opt-in）。
 *
 * 运行（admin-web 目录）：node tests/task-center-step-owner-next-countertest.mjs
 */
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const ADMIN = path.resolve(here, "..");
const SRC = path.join(ADMIN, "src", "shared", "workbench");
const FLOW = path.join(SRC, "wb-feed-taskflow.ts");
const TC = path.join(SRC, "task-center.ts");
const SPEC = path.join(here, "task-center-step-owner-next.spec.mjs");
const sha256 = (p) => createHash("sha256").update(readFileSync(p)).digest("hex");

const MUTATION_IDS = ["M1-assignee-drop", "M2-nextaction-drop", "M3-successor-fabricate", "M4-docpath-open-redirect", "M5-unavailable-fake"];
const MUTATIONS = [
  { id: "M1-assignee-drop", file: FLOW, expectFail: "§一1", note: "删 assignee 读取 ⇒ 真实字段丢失，§一1 红",
    mutate: (t) => {
      const needle = "assignee: readStepMeta(step.assignee),";
      return t.includes(needle) ? t.replace(needle, "assignee: null, // MUTATION M1") : null;
    } },
  { id: "M2-nextaction-drop", file: TC, expectFail: "§一2", note: "删 nextAction 解析 ⇒ 真实字段丢失，§一2 红",
    mutate: (t) => {
      const needle = "nextAction: readMetaField(step.nextAction),";
      return t.includes(needle) ? t.replace(needle, "nextAction: null, // MUTATION M2") : null;
    } },
  { id: "M3-successor-fabricate", file: TC, expectFail: "§三2", note: "后继派生恒返回伪造 id ⇒ 无新增也返回 id，§三2 红",
    mutate: (t) => {
      const needle = "  const before = new Set(beforePlans.map((p) => p.id));";
      return t.includes(needle) ? t.replace(needle, "  return 999; // MUTATION M3: 伪造后继\n  const before = new Set(beforePlans.map((p) => p.id));") : null;
    } },
  { id: "M4-docpath-open-redirect", file: TC, expectFail: "§四2", note: "单据路径校验放开 ⇒ 协议头被放行，§四2 红",
    mutate: (t) => {
      const needle = "  if (!p.startsWith(\"/\") || p.startsWith(\"//\")) return null;";
      return t.includes(needle) ? t.replace(needle, "  // MUTATION M4: 放开校验") : null;
    } },
  { id: "M5-unavailable-fake", file: FLOW, expectFail: "§二3", note: "unavailable 文案改假负责人 ⇒ §二3 红",
    mutate: (t) => {
      const needle = 'export const WB_STEP_UNAVAILABLE = "未提供（底座未下发该字段）";';
      return t.includes(needle) ? t.replace(needle, 'export const WB_STEP_UNAVAILABLE = "张店长"; // MUTATION M5: 假负责人') : null;
    } },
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
  { name: "mutation-false", expect: false, build: () => { const r = okResults(); r[2] = { id: MUTATION_IDS[2], ok: false, restoredShaMatch: true }; return [r, { passed: true }]; } },
  { name: "restore-false", expect: false, build: () => { const r = okResults(); r[1] = { id: MUTATION_IDS[1], ok: true, restoredShaMatch: false }; return [r, { passed: true }]; } },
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

const outDir = process.env.WB15T_MUTATION_OUT ? path.resolve(process.env.WB15T_MUTATION_OUT) : path.join(os.tmpdir(), "wb15t-mutation");
mkdirSync(outDir, { recursive: true });
const summary = { generatedAt: new Date().toISOString(), spec: "tests/task-center-step-owner-next.spec.mjs", results: [], aggregateSelfCheck: null, allOk: false };
console.log(`MS-WB-TASK-CENTER-STEP-OWNER-NEXT-01 契约反测 · 5 类点名红 + 聚合自检`);
console.log(`输出目录：${outDir}`);

for (const m of MUTATIONS) {
  const rec = { id: m.id, note: m.note, ok: false, file: path.relative(ADMIN, m.file) };
  let original = null, beforeSha = null;
  try {
    beforeSha = sha256(m.file); rec.originalSha = beforeSha;
    original = readFileSync(m.file, "utf8");
    const mutated = m.mutate(original);
    if (mutated === null || mutated === original) throw new Error("注入未生效");
    writeFileSync(m.file, mutated);
    rec.mutatedSha = sha256(m.file); rec.mutatedDiffers = rec.mutatedSha !== beforeSha;
    if (!rec.mutatedDiffers) throw new Error("变异态 SHA 未变");
    const red = runSpec();
    const redLines = red.out.split(/\r?\n/).filter((l) => l.startsWith("FAIL"));
    rec.redExit = red.code;
    rec.redNamed = redLines.some((l) => l.includes(m.expectFail));
    rec.redNamedLine = redLines.find((l) => l.includes(m.expectFail)) ?? null;
    if (red.code !== 1) throw new Error(`红跑 exit=${red.code}（期望1）；FAIL: ${redLines.join(" | ") || "无"}`);
    if (!rec.redNamed) throw new Error(`红跑未点名「${m.expectFail}」；实际: ${redLines.join(" | ")}`);
    writeFileSync(path.join(outDir, `${m.id}-red.log`), `SPEC: ${path.relative(ADMIN, SPEC)}\n${red.out}`);
    writeFileSync(m.file, original);
    const green = runSpec();
    rec.greenExit = green.code;
    rec.greenSummary = (green.out.match(/小结：.+/) ?? [""])[0].trim();
    if (green.code !== 0) throw new Error(`绿跑 exit=${green.code}（期望0）`);
    writeFileSync(path.join(outDir, `${m.id}-green.log`), `SPEC: ${path.relative(ADMIN, SPEC)}\n${green.out}`);
    rec.ok = true;
    console.log(`OK      ${m.id} ← 红(点名${m.expectFail}, exit1) → 复原SHA全等 → 绿(${rec.greenSummary})`);
  } catch (err) {
    rec.error = String(err.message ?? err).slice(0, 300);
    console.log(`FAIL    ${m.id} ← ${rec.error}`);
  } finally {
    if (original !== null) {
      try {
        let now = sha256(m.file);
        if (now !== beforeSha) { writeFileSync(m.file, original); now = sha256(m.file); rec.failOpenRecovered = true; }
        rec.restoredSha = now; rec.restoredShaMatch = now === beforeSha;
        if (!rec.restoredShaMatch) throw new Error("finally 复核 SHA 不符");
      } catch (e) {
        rec.restoreError = String(e.message ?? e).slice(0, 300);
        rec.restoredShaMatch = false;
        console.log(`RESTORE_FAIL ${m.id} ← ${rec.restoreError}`);
      }
    }
  }
  summary.results.push(rec);
}
const agg = runAgg();
if (process.env.WB15T_AGG_FAIL_PROBE === "1") { agg.passed = false; console.log("AGGREGATE_FAIL ← 反探针（期望 allOk=false / exit=1）"); }
summary.aggregateSelfCheck = agg;
console.log(`聚合自检：${agg.cases} 用例 · ${agg.rows.filter((r) => r.ok).length}/${agg.cases} · passed=${agg.passed}`);
for (const r of agg.rows) console.log(`  ${r.ok ? "OK  " : "FAIL"} ${r.name} expected=${r.expected} actual=${r.actual}`);
summary.allOk = computeAllOk(summary.results, summary.aggregateSelfCheck);
process.exitCode = summary.allOk ? 0 : 1;
const rf = path.join(outDir, "task-center-step-owner-next-countertest-summary.json");
writeFileSync(rf, `${JSON.stringify(summary, null, 2)}\n`);
console.log(`\n小结：5 类点名红${summary.results.filter((r) => r.ok).length}/5 · 聚合 ${agg.cases}/${agg.cases} · allOk=${summary.allOk}`);
console.log(`结果：${rf}`);
console.log(`EXIT_CODE ${process.exitCode}`);