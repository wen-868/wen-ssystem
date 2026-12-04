/**
 * MS-WB-AI-OFFICE-ENTRY-01 · mutation 反测
 * 5 个致命点，逐条：注入 → 本卡 spec 必须红 → SHA256 复原 → 绿。
 * 不使用 git checkout/reset/stash；复原用原始 Buffer + 校验哈希。
 */
import { execFileSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.join(here, "..");
const SPEC = path.join(here, "ms-wb-ai-office-entry.spec.mjs");
const SUBNAV = path.join(ROOT, "src", "layouts", "WorkbenchSubnav.vue");
const SHELL = path.join(ROOT, "src", "layouts", "WorkbenchShell.vue");
const MAIN = path.join(ROOT, "src", "layouts", "MainLayout.vue");

const sha = (b) => crypto.createHash("sha256").update(b).digest("hex");
function runSpec() {
  try {
    execFileSync(process.execPath, [SPEC], { cwd: ROOT, stdio: "pipe", timeout: 120000 });
    return 0;
  } catch (e) {
    return e.status === null ? 1 : e.status;
  }
}

const cases = [
  {
    id: "M1",
    name: "R1 回退：一级导航标签还原为工作台",
    file: MAIN,
    from: 'class="nav-label">工作流</span>',
    to: 'class="nav-label">工作台</span>',
  },
  {
    id: "M2",
    name: "R2 删除：AI 办公四入口之一（report）被移除",
    file: SUBNAV,
    from: '  { key: "report" as const,',
    to: '  { key: "report_disabled" as const,',
  },
  {
    id: "M3",
    name: "R2 fail-closed 破坏：缺能力改弹成功 toast",
    file: SHELL,
    from: 'ElMessage.warning(`${AI_OFFICE_CAPABILITY_LABEL[tool]}尚未接入后端能力，暂不可用（未生效）`);',
    to: 'ElMessage.success(AI_OFFICE_CAPABILITY_LABEL[tool]);',
  },
  {
    id: "M4",
    name: "R3 伪造：归档动作改成本地伪成功（不走真适配器）",
    file: SUBNAV,
    from: "const result = await archiveChatSession(staff.conversationId);",
    to: "const result = { ok: true, state: 'ready', message: '已归档（本地伪造）' };",
  },
  {
    id: "M5",
    name: "台账守恒破坏：契约台账 title 被改名凑数",
    file: path.join(ROOT, "src", "shared", "workbench", "manifest-manual-a.ts"),
    from: 'title: "工作台",',
    to: 'title: "工作流",',
  },
];

const base = runSpec();
console.log(`BASE spec exit=${base} ${base === 0 ? "OK" : "FAIL"}`);
const rows = [{ id: "BASE", ok: base === 0, detail: { exit: base } }];

for (const c of cases) {
  const original = fs.readFileSync(c.file);
  const hashBefore = sha(original);
  const text = original.toString("utf8");
  if (!text.includes(c.from)) {
    rows.push({ id: c.id, name: c.name, ok: false, detail: { error: "注入点不存在 fail-closed" } });
    console.log(`${c.id} 注入点不存在 ${c.name}`);
    continue;
  }
  fs.writeFileSync(c.file, text.replace(c.from, c.to), "utf8");
  const red = runSpec();
  fs.writeFileSync(c.file, original);
  const hashAfter = sha(fs.readFileSync(c.file));
  const green = runSpec();
  const ok = red !== 0 && hashAfter === hashBefore && green === 0;
  rows.push({
    id: c.id,
    name: c.name,
    ok,
    detail: { redExit: red, shaRestored: hashAfter === hashBefore, greenExit: green },
  });
  console.log(`${c.id} ${c.name} red=${red} sha=${hashAfter === hashBefore ? "OK" : "BAD"} green=${green} ${ok ? "OK" : "FAIL"}`);
}

const allOk = rows.every((r) => r.ok);
const out = {
  task: "MS-WB-AI-OFFICE-ENTRY-01",
  kind: "office-entry-mutation",
  allOk,
  cases: rows,
};
console.log(JSON.stringify(out, null, 2));
process.exitCode = allOk ? 0 : 1;
