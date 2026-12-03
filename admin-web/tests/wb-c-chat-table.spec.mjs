import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";

import { parseRichText } from "../src/shared/workbench/ai-rich-text.ts";

const results = [];
async function run(name, fn) {
  try {
    const detail = await fn();
    results.push({ name, ok: true, detail });
    console.log(`PASS  ${name}  ← ${detail}`);
  } catch (err) {
    results.push({ name, ok: false, detail: String(err?.message ?? err) });
    console.error(`FAIL  ${name}  ← ${String(err?.message ?? err)}`);
  }
}

const root = path.resolve(import.meta.dirname, "..");
const card = fs.readFileSync(path.join(root, "src/components/AiChat/AiMessageCard.vue"), "utf-8");
const rich = fs.readFileSync(path.join(root, "src/components/AiChat/AiRichText.vue"), "utf-8");

await run("GFM 表格解析：表头/分隔/行/对齐全命中", async () => {
  const blocks = parseRichText("| 名称|数量|\n|---|--:|\n| 可乐|3 |\n");
  assert.equal(blocks.length, 1);
  const table = blocks[0];
  assert.equal(table.type, "table");
  assert.deepEqual(table.align, ["left", "right"]);
  assert.equal(table.rows[0][1][0].text, "3");
  return "align right + 单行数据";
});

await run("非表格不误判：普通竖线文本仍为段落", async () => {
  const blocks = parseRichText("价格区间 a|b 之间\n第二行");
  assert.equal(blocks[0].type, "paragraph");
  return "段落回落";
});

await run("表格渲染接线：AiMessageCard 文本段与主动推送均走 AiRichText", () => {
  assert.ok(card.includes('<AiRichText v-if="seg.type === \'text\'" :content="seg.value"'), "文本段应交给 AiRichText");
  assert.ok(card.includes('AiRichText'), "主动推送应交给 AiRichText");
  assert.ok(rich.includes('data-testid="ai-answer-table"'), "表格锚点存在");
  return "两张卡片接线 + 表格锚点";
});

await run("安全护栏：富文本渲染不出现 v-html", () => {
  assert.ok(!rich.includes("v-html"), "不得使用 v-html（元素树渲染免 XSS）");
  return "零 v-html";
});

const failed = results.filter((r) => !r.ok);
console.log(`\n小结：${results.length - failed.length} passed / ${failed.length} failed`);
process.exitCode = failed.length === 0 ? 0 : 1;
