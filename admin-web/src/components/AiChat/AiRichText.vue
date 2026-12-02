<template>
  <div class="ai-rich" data-testid="ai-rich-text">
    <template v-for="(block, i) in blocks" :key="i">
      <p v-if="block.type === 'paragraph'" class="rich-p">
        <template v-for="(span, j) in block.spans" :key="j">
          <code v-if="span.code" class="rich-code-inline">{{ span.text }}</code>
          <strong v-else-if="span.strong">{{ span.text }}</strong>
          <template v-else>{{ span.text }}</template>
        </template>
      </p>

      <div v-else-if="block.type === 'list'" class="rich-list-wrap">
        <component :is="block.ordered ? 'ol' : 'ul'" class="rich-list">
          <li v-for="(item, j) in block.items" :key="j">
            <template v-for="(span, k) in item" :key="k">
              <code v-if="span.code" class="rich-code-inline">{{ span.text }}</code>
              <strong v-else-if="span.strong">{{ span.text }}</strong>
              <template v-else>{{ span.text }}</template>
            </template>
          </li>
        </component>
      </div>

      <pre v-else-if="block.type === 'code'" class="rich-pre"><code>{{ block.lines.join("\n") }}</code></pre>

      <div v-else-if="block.type === 'table'" class="rich-table-wrap" data-testid="ai-answer-table">
        <table class="rich-table">
          <thead>
            <tr>
              <th
                v-for="(cell, j) in block.head"
                :key="j"
                :style="{ textAlign: alignOf(block, j) }"
              >
                <code v-if="cell.code" class="rich-code-inline">{{ cell.text }}</code>
                <strong v-else-if="cell.strong">{{ cell.text }}</strong>
                <template v-else>{{ cell.text }}</template>
              </th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="(row, r) in block.rows" :key="r">
              <td
                v-for="(cell, c) in row"
                :key="c"
                :style="{ textAlign: alignOf(block, c) }"
              >
                <template v-for="(span, k) in cell" :key="k">
                  <code v-if="span.code" class="rich-code-inline">{{ span.text }}</code>
                  <strong v-else-if="span.strong">{{ span.text }}</strong>
                  <template v-else>{{ span.text }}</template>
                </template>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </template>
  </div>
</template>

<script setup lang="ts">
/**
 * AiRichText — AI 回答富文本渲染（表格/列表/代码/行内强调）
 *
 * 只渲染 `parseRichText` 产出的元素树（不产出 HTML 字符串，天然免 XSS）；
 * 表格沿用工作台令牌（hairline 边框 + 表头浅底），窄栏内横向滚动不撑破对话面。
 */
import { computed } from "vue";
import { parseRichText, type RichBlock } from "../../shared/workbench/ai-rich-text";

const props = defineProps<{ content: string }>();

const blocks = computed<RichBlock[]>(() => parseRichText(props.content ?? ""));

function alignOf(block: RichBlock, index: number): "left" | "center" | "right" {
  if (block.type !== "table") return "left";
  return block.align[index] ?? "left";
}
</script>

<style scoped>
.ai-rich {
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.rich-p {
  margin: 0;
  white-space: pre-wrap;
  word-break: break-word;
}

.rich-list-wrap {
  margin: 0;
}

.rich-list {
  margin: 0;
  padding-left: 20px;
  display: flex;
  flex-direction: column;
  gap: 4px;
}

.rich-code-inline {
  padding: 1px 5px;
  border-radius: 4px;
  background: #f3f4f6;
  font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
  font-size: 12px;
}

.rich-pre {
  margin: 0;
  padding: 10px 12px;
  border: 1px solid #e5e7eb;
  border-radius: 8px;
  background: #f9fafb;
  overflow-x: auto;
  font-size: 12px;
  line-height: 1.6;
}

.rich-table-wrap {
  overflow-x: auto;
  border: 1px solid #e5e7eb;
  border-radius: 8px;
  background: #fff;
}

.rich-table {
  width: 100%;
  border-collapse: collapse;
  font-size: 13px;
  line-height: 1.5;
}

.rich-table th,
.rich-table td {
  padding: 6px 10px;
  border-bottom: 1px solid #eef0f3;
  text-align: left;
  white-space: nowrap;
}

.rich-table th {
  background: #f8fafc;
  font-weight: 600;
  color: #111827;
}

.rich-table tbody tr:last-child td {
  border-bottom: 0;
}
</style>
