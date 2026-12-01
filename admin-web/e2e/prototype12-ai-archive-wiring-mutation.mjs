/**
 * WORKBENCH-PROTOTYPE-12-AI-SESSION-ARCHIVE-WIRING-01 · 5 类点名 mutation 反测
 *
 * 流程（每类）：基线绿 → 注入点名缺陷 → 断言红（退出码 1）→ 字节还原 → 断言绿 + SHA256 与基线一致。
 * 不使用 git checkout/reset/stash：只用字节备份 + 写回。
 *
 * M1 工具时间线零渲染：把 visibleMessages 过滤去掉 ⇒ 工具消息进入消费者流
 * M2 新对话回显会话 ID：删掉 data-testid="chat-session-id" 回显节点
 * M3 历史会话来自 session-archive：loadChatSessions 改为返回本地伪造会话（不走 session-archive）
 * M4 写操作确认卡：onToolResult 不再生成 preview 卡
 * M5 管理动作 fail-closed：归档动作改为 ok:true 伪成功
 *
 * 运行（admin-web 目录）：node e2e/prototype12-ai-archive-wiring-mutation.mjs
 */
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const SRC = path.join(here, "..", "src");
const CONTRACT = path.join(here, "prototype12-ai-archive-wiring-contract.mjs");
const SPEC = path.join(here, "prototype12-ai-archive-wiring-spec.mjs");
const SHA256 = path.join(here, "..", "..", "..", "..", "..", "ZXQL-WORK", "projects", "ms", "evidence", "WORKBENCH-PROTOTYPE-12-AI-SESSION-ARCHIVE-WIRING-01", "raw", "mutation-baseline.sha256");

const sha256 = (file) => createHash("sha256").update(readFileSync(file)).digest("hex");
function runNode(script) {
  try {
    execFileSync(process.execPath, [script], { stdio: "pipe", encoding: "utf8" });
    return { code: 0 };
  } catch (err) {
    return { code: err.status ?? 1, out: `${err.stdout ?? ""}${err.stderr ?? ""}` };
  }
}
const runContract = () => runNode(CONTRACT);
const runSpec = () => runNode(SPEC);

function mutate(file, from, to, label) {
  const original = readFileSync(file);
  const before = sha256(file);
  const text = original.toString("utf8");
  if (!text.includes(from)) throw new Error(`${label}: 注入点不存在，fail-closed`);
  writeFileSync(file, text.replace(from, to));
  return { file, original, before, label };
}
function restore(m) {
  writeFileSync(m.file, m.original);
  const after = sha256(m.file);
  if (after !== m.before) throw new Error(`${m.label}: 还原后 SHA256 不一致`);
}

const cases = [
  {
    id: "M1",
    name: "工具时间线零渲染",
    apply: () =>
      mutate(
        path.join(SRC, "components", "AiChat", "AiSidePanel.vue"),
        'const visibleMessages = computed(() => messages.value.filter((m) => m.kind !== "tool"));',
        "const visibleMessages = computed(() => messages.value);",
        "M1",
      ),
    detect: runContract,
  },
  {
    id: "M2",
    name: "新对话回显会话 ID",
    apply: () =>
      mutate(
        path.join(SRC, "components", "AiChat", "AiSidePanel.vue"),
        '<span class="ai-agent-session" data-testid="chat-session-id">',
        '<span class="ai-agent-session">',
        "M2",
      ),
    detect: runContract,
  },
  {
    id: "M3",
    name: "历史会话来自 session-archive",
    apply: () =>
      mutate(
        path.join(SRC, "shared", "workbench", "wb-chat-sessions.ts"),
        "const payload = await fetchAiSessionArchive({",
        "const payload = await fakeFetchAiSessionArchive({",
        "M3",
      ),
    detect: runContract,
  },
  {
    id: "M4",
    name: "写操作确认卡保留",
    apply: () =>
      mutate(
        path.join(SRC, "components", "AiChat", "AiSidePanel.vue"),
        "if (payload.preview) {",
        "if (false && payload.preview) {",
        "M4",
      ),
    detect: runContract,
  },
  {
    id: "M5",
    name: "管理动作 fail-closed",
    apply: () =>
      mutate(
        path.join(SRC, "shared", "workbench", "wb-chat-sessions.ts"),
        "export async function archiveChatSession(sessionId: string): Promise<ChatSessionMutationResult> {\n  if (!sessionId) return { ok: false, state: \"error\", message: \"归档失败：会话标识缺失\" };\n  return runAction(\"archive\", async () => {",
        "export async function archiveChatSession(sessionId: string): Promise<ChatSessionMutationResult> {\n  return { ok: true, state: \"ready\", message: \"已归档\" };\n}",
        "M5",
      ),
    detect: runSpec,
  },
];

const results = [];
// 基线：契约 + 用例双绿
const baseContract = runContract();
const baseSpec = runSpec();
results.push({ id: "BASE", name: "基线绿（contract + spec）", ok: baseContract.code === 0 && baseSpec.code === 0, detail: { contract: baseContract.code, spec: baseSpec.code } });
console.log(`BASE  contract=${baseContract.code} spec=${baseSpec.code}`);

for (const c of cases) {
  const m = c.apply();
  let red;
  try {
    red = c.detect();
  } finally {
    restore(m);
  }
  const green = c.detect();
  const ok = red.code !== 0 && green.code === 0;
  results.push({ id: c.id, name: c.name, ok, detail: { redExit: red.code, greenExit: green.code } });
  console.log(`${c.id} ${c.name}  red=${red.code} green=${green.code}  ${ok ? "OK" : "FAIL"}`);
}

const allOk = results.every((r) => r.ok);
const summary = { task: "WORKBENCH-PROTOTYPE-12-AI-SESSION-ARCHIVE-WIRING-01", kind: "mutation-countertest", allOk, cases: results };
console.log(`\n${JSON.stringify(summary, null, 2)}`);
process.exitCode = allOk ? 0 : 1;
