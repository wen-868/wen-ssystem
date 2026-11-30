/**
 * AI 会话管理数据适配（WORKBENCH-PROTOTYPE-12-AI-SESSION-TRUTH-01-F1）
 *
 * **真实端点（AI 底座源码直读，非猜测）**：
 *   - `GET {AI_BASE}/api/admin/session-archive?limit=N` → `{ total, items }`
 *     （ai-base `dist/gateway/admin.controller.d.ts`：sessionArchive(req, tenantId?, sessionId?, limit?)；
 *      行字段：sessionId / messagesJson / messageCount / startedAt / endedAt / createdAt）
 *     ⇒ **历史会话列表的唯一真源**，按 sessionId 去重，标题取该会话首条用户消息。
 *   - 底座**没有**会话归档 / 删除 / 恢复 / 重命名端点，也没有 `archived` 字段
 *     （`AiSessionArchiveEntity` 字段清单可证）⇒ 这四类动作必须 fail-closed（ok:false + 原因），
 *     不得本地伪成功、不得删行、不得打「已归档」标记。
 *
 * 状态口径（与 agent-directory.ts 同源）：
 *   - 真实列表 ⇒ ready（空列表是 ready + 空数组，由 UI 渲染业务空态）；
 *   - 形状异常 / 请求失败 / 超时 ⇒ error（不知道 ≠ 没有，绝不返回空数组冒充）；
 *   - 无端点能力 ⇒ unavailable（只用于归档区等确实没有端点的能力）。
 *
 * ⚠️ 纯度约定：模块顶层零依赖（node 原生测试可直载测解析函数）；
 *     网络装载器函数体内 dynamic import 真实 API 封装。
 */

export type ChatSessionState = "loading" | "ready" | "unavailable" | "error";

export interface ChatSessionEntry {
  id: string;
  title: string;
  /** 后端会话 ID（session-archive 的 sessionId；新对话由 createAiConversationId 预先生成） */
  conversationId: string | null;
  /** true＝本次页面里真实存活中的对话；false＝服务端历史会话 */
  live: boolean;
  archived: boolean;
  /** 归档行消息数（真实字段；缺省为 null，不编造） */
  messageCount: number | null;
  /** 归档行时间标签（endedAt/createdAt 派生；缺省空串） */
  timeLabel: string;
}

export interface ChatSessionListResult {
  state: ChatSessionState;
  sessions: ChatSessionEntry[];
  message: string;
}

export interface ChatSessionMutationResult {
  /** 动作是否真实生效。无端点 ⇒ 恒 false（绝不返回 ok:true 冒充成功） */
  ok: boolean;
  state: ChatSessionState;
  message: string;
}

/** 底座没有的能力：如实说明缺的是哪一个端点/字段，不笼统说「暂不可用」 */
const ARCHIVE_LIST_MESSAGE = "归档会话区暂不可用：底座会话归档无 archived 字段/归档列表端点";
const ARCHIVE_PENDING_MESSAGE = "归档会话暂不可用：底座无会话归档端点";
const DELETE_PENDING_MESSAGE = "删除会话暂不可用：底座无会话删除端点";
const RESTORE_PENDING_MESSAGE = "恢复会话暂不可用：底座无会话恢复端点";
const RENAME_PENDING_MESSAGE = "重命名会话暂不可用：底座无会话重命名端点";

/** 时间标签：YYYY-MM-DD HH:mm（本地时区）；无效值返回空串 */
export function formatSessionTime(value: unknown): string {
  if (typeof value !== "string" || !value) return "";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "";
  const pad = (n: number): string => String(n).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ${pad(
    date.getHours(),
  )}:${pad(date.getMinutes())}`;
}

/**
 * session-archive 载荷解析（纯函数，供网络装载器与 node 原生测试共用）。
 * 形状异常 ⇒ error；items 为空 ⇒ ready + 空数组（真实空态）。
 */
export function parseChatSessionArchive(payload: unknown): ChatSessionListResult {
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    return { state: "error", sessions: [], message: "历史会话返回形状异常（非对象）" };
  }
  const items = (payload as { items?: unknown }).items;
  if (!Array.isArray(items)) {
    return { state: "error", sessions: [], message: "历史会话返回形状异常（items 非数组）" };
  }
  const seen = new Set<string>();
  const sessions: ChatSessionEntry[] = [];
  for (const raw of items) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) continue;
    const row = raw as Record<string, unknown>;
    const conversationId = String(row.sessionId ?? row.session_id ?? "").trim();
    if (!conversationId || seen.has(conversationId)) continue;
    seen.add(conversationId);

    const rawMessages = row.messagesJson ?? row.messages_json;
    const messages = Array.isArray(rawMessages)
      ? rawMessages.filter(
          (m): m is Record<string, unknown> =>
            Boolean(m) && typeof m === "object" && !Array.isArray(m),
        )
      : [];
    const firstUser = messages.find(
      (m) =>
        (m.role === "user" || m.role === "human") &&
        typeof m.content === "string" &&
        m.content.trim().length > 0,
    );
    const candidateTitle =
      typeof firstUser?.content === "string"
        ? firstUser.content.trim().replace(/\s+/g, " ").slice(0, 42)
        : "";
    const timeLabel = formatSessionTime(
      row.endedAt ?? row.ended_at ?? row.createdAt ?? row.created_at,
    );
    const messageCountRaw = Number(row.messageCount ?? row.message_count ?? messages.length);
    const messageCount = Number.isFinite(messageCountRaw)
      ? Math.max(0, messageCountRaw)
      : messages.length;

    sessions.push({
      id: conversationId,
      conversationId,
      title: candidateTitle || (timeLabel ? `会话 ${timeLabel}` : "历史会话"),
      live: false,
      archived: false,
      messageCount,
      timeLabel,
    });
  }
  return {
    state: "ready",
    sessions,
    message: sessions.length > 0 ? `${sessions.length} 个历史会话` : "暂无历史会话",
  };
}

/**
 * 历史会话列表：读底座 session-archive（真实端点）。
 * 失败/超时/形状异常 ⇒ error + 原因；真实空列表 ⇒ ready + 空数组。
 */
export async function loadChatSessions(options?: {
  limit?: number;
}): Promise<ChatSessionListResult> {
  try {
    const { fetchAiSessionArchive } = await import("../../api/ai");
    const payload = await fetchAiSessionArchive({
      limit: Math.max(1, Math.min(options?.limit ?? 40, 100)),
    });
    return parseChatSessionArchive(payload);
  } catch (err) {
    const message = err instanceof Error && err.message ? err.message : String(err ?? "请求失败");
    return { state: "error", sessions: [], message: `历史会话加载失败：${message}` };
  }
}

/** 归档区列表：底座无归档态字段/端点 ⇒ unavailable（不伪造条目） */
export async function loadArchivedChatSessions(): Promise<ChatSessionListResult> {
  return { state: "unavailable", sessions: [], message: ARCHIVE_LIST_MESSAGE };
}

/**
 * 管理动作统一降级：先校验入参（fail-closed），再返回真实原因。
 * 不改动服务端、不改动本地列表状态——调用方拿到 ok:false 后必须原样展示原因。
 */
function mutationFailure(message: string, sessionId: string): ChatSessionMutationResult {
  if (!sessionId) {
    return { ok: false, state: "error", message: `${message}；且会话标识缺失` };
  }
  return { ok: false, state: "unavailable", message };
}

export async function archiveChatSession(sessionId: string): Promise<ChatSessionMutationResult> {
  return mutationFailure(ARCHIVE_PENDING_MESSAGE, sessionId);
}

export async function deleteChatSession(sessionId: string): Promise<ChatSessionMutationResult> {
  return mutationFailure(DELETE_PENDING_MESSAGE, sessionId);
}

export async function restoreChatSession(sessionId: string): Promise<ChatSessionMutationResult> {
  return mutationFailure(RESTORE_PENDING_MESSAGE, sessionId);
}

export async function renameChatSession(
  sessionId: string,
  title: string,
): Promise<ChatSessionMutationResult> {
  if (!title || !title.trim()) {
    return { ok: false, state: "error", message: `${RENAME_PENDING_MESSAGE}；且新标题为空` };
  }
  return mutationFailure(RENAME_PENDING_MESSAGE, sessionId);
}

/** 供 UI 直接引用的口径文案（单一事实源，测试也读这里） */
export const CHAT_SESSION_PENDING_LABELS = {
  archiveList: ARCHIVE_LIST_MESSAGE,
  archive: ARCHIVE_PENDING_MESSAGE,
  delete: DELETE_PENDING_MESSAGE,
  restore: RESTORE_PENDING_MESSAGE,
  rename: RENAME_PENDING_MESSAGE,
} as const;
