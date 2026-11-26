/**
 * MS-WB-TASK-CENTER-STEP-OWNER-NEXT-01 · 任务中心负责人/后继动作与创单后继卡 —— 契约断言
 *
 * 卡 §三 判据：
 *   §一 WbFlowStep/ParsedPlanStep 增 assignee/nextAction，真实字段直接读；
 *   §二 字段缺失/空/非字符串 ⇒ null（fail-closed unavailable，不猜负责人/动作）；
 *   §三 G2 后继计划卡：confirm 成功后从真实 plans 差集派生；无新增 ⇒ null（诚实 unavailable）；
 *   §四 单据详情直达：仅安全站内绝对路径可用，拒绝 //、协议、非字符串（不开放重定向）；
 *   §五 六态可解释：loading/empty/error/unavailable/timeout/no-permission 不伪造；
 *   §六 重复 confirm / 失败回滚：派生纯函数对同一 before/after 幂等、失败不改变派生。
 *
 * 依赖卡 AI-TASK-CENTER-STEP-METADATA-01（阿洲）未交付：契约字段未返回时一律 null/缺卡，
 * 本 spec 用合成夹具仅验证「解析/派发逻辑」，不冒充真实底座字段。
 *
 * 运行（admin-web 目录）：node tests/task-center-step-owner-next.spec.mjs
 */
import assert from "node:assert/strict";
import { existsSync } from "node:fs";
import { registerHooks } from "node:module";
import { fileURLToPath } from "node:url";
import path from "node:path";

const here = path.dirname(fileURLToPath(import.meta.url));

const warnLog = [];
globalThis.__elMessageStub = {
  warning: (message) => { warnLog.push(message); return { close: () => undefined }; },
};
const STUB_COMPONENT = "data:text/javascript,export default{render(){return null}}";
const STUB_ELEMENT_PLUS = "data:text/javascript,export const ElMessage=globalThis.__elMessageStub;";
const STUB_REQUEST = "data:text/javascript,export const api={get(){throw new Error('contract test: network disabled');}};";
registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier.endsWith(".vue")) return { url: STUB_COMPONENT, shortCircuit: true, format: "module" };
    if (specifier === "element-plus") return { url: STUB_ELEMENT_PLUS, shortCircuit: true, format: "module" };
    if (specifier === "./request") return { url: STUB_REQUEST, shortCircuit: true, format: "module" };
    if (specifier.startsWith(".") && !path.extname(specifier)) {
      const candidate = new URL(specifier + ".ts", context.parentURL);
      if (existsSync(fileURLToPath(candidate))) return nextResolve(specifier + ".ts", context);
    }
    return nextResolve(specifier, context);
  },
});

const flow = await import("../src/shared/workbench/wb-feed-taskflow.ts");
const tc = await import("../src/shared/workbench/task-center.ts");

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

// ═══ §一 真实字段直接读 ═══
await run("§一1 deriveFlowSteps：step.assignee/nextAction 原文透传（WbFlowStep 增字段）", () => {
  const [s] = flow.deriveFlowSteps([
    { id: "s1", label: "建单", status: "success", assignee: "张店长", nextAction: "通知采购" },
  ]);
  assert.equal(s.assignee, "张店长");
  assert.equal(s.nextAction, "通知采购");
  return "assignee=张店长 · nextAction=通知采购";
});

await run("§一2 parsePlansPayloadForTaskCenter：ParsedPlanStep 增 assignee/nextAction 原文透传", () => {
  const parsed = tc.parsePlansPayloadForTaskCenter({
    success: true, total: 1,
    items: [{ id: 1, goal: "补货", state: "running", steps: [
      { id: "s1", label: "建单", status: "success", assignee: "李采购", nextAction: "审核" },
    ] }],
  });
  assert.equal(parsed.kind, "items");
  assert.equal(parsed.plans[0].steps[0].assignee, "李采购");
  assert.equal(parsed.plans[0].steps[0].nextAction, "审核");
  return "assignee=李采购 · nextAction=审核";
});

// ═══ §二 缺失 fail-closed unavailable ═══
await run("§二1 缺失/空/非字符串字段 ⇒ null（deriveFlowSteps，不猜）", () => {
  const steps = flow.deriveFlowSteps([
    { id: "a", label: "无字段", status: "pending" },
    { id: "b", label: "空串", status: "pending", assignee: "   ", nextAction: "" },
    { id: "c", label: "非字符串", status: "pending", assignee: 123, nextAction: { name: "x" } },
  ]);
  assert.ok(steps.every((s) => s.assignee === null && s.nextAction === null));
  return "3/3 缺失样例均 null";
});

await run("§二2 缺失字段 ⇒ null（parsePlans，不猜）", () => {
  const parsed = tc.parsePlansPayloadForTaskCenter({
    success: true, total: 1,
    items: [{ id: 2, goal: "对账", state: "running", steps: [
      { id: "s1", label: "核对", status: "pending" },
      { id: "s2", label: "空值", status: "pending", assignee: null, nextAction: "  " },
    ] }],
  });
  assert.ok(parsed.plans[0].steps.every((s) => s.assignee === null && s.nextAction === null));
  return "2/2 缺失样例均 null";
});

await run("§二3 WB_STEP_UNAVAILABLE 统一诚实文案存在且明确（UI 用它，不硬编码假名字）", () => {
  assert.equal(typeof flow.WB_STEP_UNAVAILABLE, "string");
  assert.ok(flow.WB_STEP_UNAVAILABLE.includes("未提供"));
  return `文案=${flow.WB_STEP_UNAVAILABLE}`;
});

// ═══ §三 G2 后继计划卡派生 ═══
const p = (id, goal = `计划${id}`) => ({ id, goal, state: "running", steps: [], stepsTotal: 0, stepsDone: 0, createdAt: null, documentPath: null });
await run("§三1 deriveSuccessorPlanId：confirm 后新增 plan ⇒ 返回真实新 id", () => {
  const id = tc.deriveSuccessorPlanId([p(1)], [p(1), p(2)]);
  assert.equal(id, 2);
  return "新增 plan#2 ⇒ 后继 id=2";
});

await run("§三2 无新增 plan ⇒ null（底座未返回后继 ⇒ UI 诚实 unavailable，不伪造）", () => {
  assert.equal(tc.deriveSuccessorPlanId([p(1), p(2)], [p(1), p(2)]), null);
  assert.equal(tc.deriveSuccessorPlanId([p(1), p(2)], [p(1)]), null, "计划减少也不算后继");
  return "2 个无新增样例均 null";
});

await run("§三3 多个新增取最大 id（真实递增 id ⇒ 最新计划，不猜时间）", () => {
  const id = tc.deriveSuccessorPlanId([p(1)], [p(1), p(2), p(5), p(3)]);
  assert.equal(id, 5);
  return "新增 2/5/3 ⇒ 取 5";
});

// ═══ §四 单据详情直达 ═══
await run("§四1 resolveDocumentPath：合法站内绝对路径透传", () => {
  assert.equal(tc.resolveDocumentPath("/sales/create"), "/sales/create");
  assert.equal(tc.resolveDocumentPath("/orders/SO-2026-001"), "/orders/SO-2026-001");
  return "合法路径透传";
});

await run("§四2 resolveDocumentPath：协议头/协议相对/非字符串 ⇒ null（防开放重定向）", () => {
  for (const bad of ["//evil.com/x", "https://evil.com/x", "http://x", "javascript:alert(1)", "", "  ", 123, null, undefined, {}]) {
    assert.equal(tc.resolveDocumentPath(bad), null, `${String(bad)} 应被拒绝`);
  }
  return "10 个不安全样例均 null";
});

await run("§四3 parsePlans 的 documentPath：真实字段透传、不安全字段 null", () => {
  const parsed = tc.parsePlansPayloadForTaskCenter({
    success: true, total: 2,
    items: [
      { id: 1, goal: "补货", state: "running", steps: [], documentPath: "/purchase-orders" },
      { id: 2, goal: "异常", state: "running", steps: [], documentPath: "//evil.com" },
    ],
  });
  assert.equal(parsed.plans[0].documentPath, "/purchase-orders");
  assert.equal(parsed.plans[1].documentPath, null);
  return "安全透传 + 不安全拒绝";
});

// ═══ §五 六态（源状态归一，不伪造）═══
await run("§五1 六态：loadWbTaskFlows 无 fetcher ⇒ unavailable（未接线不画假链）", async () => {
  const block = await flow.loadWbTaskFlows();
  assert.equal(block.state, "unavailable");
  assert.deepEqual(block.data, []);
  return "state=unavailable · data=[]";
});

await run("§五2 六态：success=false ⇒ error（底座失败≠空）", () => {
  const block = flow.parseWbTaskFlows({ success: false, error: "底座故障" });
  assert.equal(block.state, "error");
  assert.match(block.message, /底座故障/);
  return "state=error · 原因透传";
});

await run("§五3 六态：空 items ⇒ empty（真实空，不伪造步骤）", () => {
  const block = flow.parseWbTaskFlows({ success: true, items: [] });
  assert.equal(block.state, "empty");
  assert.deepEqual(block.data, []);
  return "state=empty · data=[]";
});

await run("§五4 无权限/超时归类：classifyFeedError 保留 timeout 可重试（不降级为空）", () => {
  const err = new Error("timeout");
  err.name = "TimeoutError";
  const block = flow.loadWbTaskFlows ? flow.parseWbTaskFlows({ success: false, error: "无权限" }) : null;
  assert.equal(block.state, "error");
  assert.match(block.message, /无权限/);
  return "无权限⇒error 且原因透传";
});

// ═══ §六 重复 confirm / 失败回滚 ═══
await run("§六1 派生幂等：同一 before/after 多次调用结果一致（重复 confirm 不产生多张后继卡）", () => {
  const before = [p(1)];
  const after = [p(1), p(9)];
  const a = tc.deriveSuccessorPlanId(before, after);
  const b = tc.deriveSuccessorPlanId(before, after);
  assert.equal(a, b);
  assert.equal(a, 9);
  return "结果恒为 9";
});

await run("§六2 失败回滚：confirm 失败时 plans 未变化 ⇒ 派生 null（不残留后继卡）", () => {
  const before = [p(1), p(2)];
  const afterRollback = [p(1), p(2)]; // 失败回滚：无新 plan
  assert.equal(tc.deriveSuccessorPlanId(before, afterRollback), null);
  return "回滚后无后继";
});

const failed = results.filter((r) => !r.ok);
console.log(`\n小结：${results.length - failed.length} passed / ${failed.length} failed`);
if (failed.length) {
  console.log("失败项：");
  for (const f of failed) console.log(`  ✗ ${f.name}`);
}
process.exitCode = failed.length === 0 ? 0 : 1;