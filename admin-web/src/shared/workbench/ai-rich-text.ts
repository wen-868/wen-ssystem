/**
 * AI 回答富文本解析（对话内表格直出）
 *
 * 口径：
 * - 只解析 GFM 管道表格、围栏代码块、无序/有序列表与普通段落；
 * - 不引入第三方 Markdown 依赖，不产出 HTML 字符串（渲染侧用元素树，天然免 XSS）；
 * - 解析失败一律回落为段落原文，绝不吞内容。
 */

export type InlineSpan = { text: string; strong?: boolean; code?: boolean };

export type RichBlock =
  | { type: "paragraph"; spans: InlineSpan[] }
  | { type: "list"; ordered: boolean; items: InlineSpan[][] }
  | { type: "code"; lang: string; lines: string[] }
  | { type: "table"; head: InlineSpan[]; rows: InlineSpan[][][]; align: Array<"left" | "center" | "right"> };

const TABLE_ROW_RE = /^\s*\|.*\|\s*$/;
const TABLE_SEP_RE = /^\s*\|?\s*:?-{1,}:?\s*(\|\s*:?-{1,}:?\s*)*\|?\s*$/;
const LIST_UL_RE = /^\s*[-*+]\s+(.+)$/;
const LIST_OL_RE = /^\s*\d+[.)]\s+(.+)$/;
const FENCE_RE = /^\s*```(\S*)\s*$/;

function splitRow(line: string): string[] {
  return line
    .trim()
    .replace(/^\|/, "")
    .replace(/\|$/, "")
    .split("|")
    .map((cell) => cell.trim());
}

function parseAlign(sep: string): Array<"left" | "center" | "right"> {
  return splitRow(sep).map((cell) => {
    if (cell.startsWith(":") && cell.endsWith(":")) return "center";
    if (cell.endsWith(":")) return "right";
    return "left";
  });
}

export function parseInline(text: string): InlineSpan[] {
  const spans: InlineSpan[] = [];
  const re = /(`[^`]+`)|(\*\*[^*]+\*\*)/;
  let rest = text;
  while (rest.length > 0) {
    const match = rest.match(re);
    if (!match || match.index === undefined) {
      spans.push({ text: rest });
      break;
    }
    if (match.index > 0) spans.push({ text: rest.slice(0, match.index) });
    const token = match[0];
    if (token.startsWith("`")) spans.push({ text: token.slice(1, -1), code: true });
    else spans.push({ text: token.slice(2, -2), strong: true });
    rest = rest.slice(match.index + token.length);
  }
  return spans.length > 0 ? spans : [{ text: "" }];
}

export function parseRichText(content: string): RichBlock[] {
  const lines = (content ?? "").split(/\r?\n/);
  const blocks: RichBlock[] = [];
  let i = 0;

  while (i < lines.length) {
    const line = lines[i];

    if (FENCE_RE.test(line)) {
      const lang = (line.match(FENCE_RE) as RegExpMatchArray)[1] ?? "";
      const body: string[] = [];
      i += 1;
      while (i < lines.length && !FENCE_RE.test(lines[i])) {
        body.push(lines[i]);
        i += 1;
      }
      i += 1;
      blocks.push({ type: "code", lang, lines: body });
      continue;
    }

    if (TABLE_ROW_RE.test(line) && i + 1 < lines.length && TABLE_SEP_RE.test(lines[i + 1]) && lines[i + 1].includes("-")) {
      const headInlines: InlineSpan[][] = splitRow(line).map((cell) => parseInline(cell));

      const align = parseAlign(lines[i + 1]);
      i += 2;
      const rows: InlineSpan[][][] = [];
      while (i < lines.length && TABLE_ROW_RE.test(lines[i])) {
        rows.push(splitRow(lines[i]).map((cell) => parseInline(cell)));
        i += 1;
      }
      blocks.push({ type: "table", head: headInlines[0] ?? [], rows: rows as unknown as InlineSpan[][][], align });
      continue;
    }

    const ul = line.match(LIST_UL_RE);
    const ol = line.match(LIST_OL_RE);
    if (ul || ol) {
      const ordered = Boolean(ol);
      const items: InlineSpan[][] = [];
      while (i < lines.length) {
        const m = ordered ? lines[i].match(LIST_OL_RE) : lines[i].match(LIST_UL_RE);
        if (!m) break;
        items.push(parseInline(m[1]));
        i += 1;
      }
      blocks.push({ type: "list", ordered, items });
      continue;
    }

    if (line.trim() === "") {
      i += 1;
      continue;
    }

    const para: string[] = [];
    while (
      i < lines.length &&
      lines[i].trim() !== "" &&
      !FENCE_RE.test(lines[i]) &&
      !TABLE_ROW_RE.test(lines[i]) &&
      !LIST_UL_RE.test(lines[i]) &&
      !LIST_OL_RE.test(lines[i])
    ) {
      para.push(lines[i]);
      i += 1;
    }
    blocks.push({ type: "paragraph", spans: parseInline(para.join(" ")) });
  }

  return blocks;
}
