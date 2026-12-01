/**
 * AI 会话管理数据适配（WORKBENCH-AI-SESSION-ARCHIVE-WIRING-01）
 *
 * 真源：AI 底座 AI-SESSION-ARCHIVE-MANAGEMENT-01 交付并冻结的 7 条端点
 *   - GET  /api/admin/session-archive?includeDeleted=&archived=   列表（默认排除软删）
 *   - GET  /api/admin/session-archive/:sessionId                 详情
 *   - POST /api/admin/session-archive/:sessionId/archive         归档
 *   - POST /api/admin/session-archive/:sessionId/restore         恢复
 *   - DELETE /api/admin/session-archive/:sessionId               软删
 *   - POST /api/admin/session-archive/:sessionId/undelete        恢复删除
 *   - PATCH /api/admin/session-archive/:sessionId {title}        重命名
 *
 * 统一响应：{ success, action, changed, idempotent, session: { state: active|archived|deleted, ... } }
 * 诚实口径：形状异常/网络失败 ⇒ error（不知道 ≠ 没有）；动作失败 ⇒ ok:false + 原文原因，绝不本地伪成功。
 *
 * ⚠️ 纯度约定：模块顶层零依赖（node 原生测试可直载测解析函数）；
 *     网络装载器函数体内 dynamic import 真实 API 封装。
 */

export type ChatSessionState = "loading" | "ready" | "unavailable" | "error";
export type ChatSessionArchiveState = "active" | "archived" | "deleted";
export type ChatSessionAction = "archive" | "restore" | "delete" | "undelete" | "rename";

export interface ChatSessionEntry {
  id: string;
  title: string;
  conversationId: string | null;
  live: boolean;
  archived: boolean;
  deleted: boolean;
  state: ChatSessionArchiveState;
  messageCount: number | null;
  timeLabel: string;
}

export interface ChatSessionListResult {
  state: ChatSessionState;
  sessions: ChatSessionEntry[];
  message: string;
}

export interface ChatSessionMutationResult {
  /** 动作是否真实生效：仅当端点返回 success=true 才为 true */
  ok: boolean;
  state: ChatSessionState;
  message: string;
  /** 端点返回的 action/changed/idempotent/session（真实结果，不本地猜测） */
  action?: ChatSessionAction;
  changed?: boolean;
  idempotent?: boolean;
  stateOfSession?: ChatSessionArchiveState;
}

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

/** 从归档行恢复 state（fail-closed：deleted/archived/缺省推断；未知不猜） */
export function resolveArchiveState(row: Record<string, unknown>): ChatSessionArchiveState {
  if (row.state === "active" || row.state === "archived" || row.state === "deleted") {
    return row.state;
  }
  if (row.deleted === 1 || row.deleted === true || row.deletedAt || row.deleted_at) return "deleted";
  if (row.archived === 1 || row.archived === true || row.archivedAt || row.archived_at) return "archived";
  return "active";
}

/** 从归档行取标题：title 优先，否则首条用户消息，再否则时间兜底（不编造） */
export function resolveArchiveTitle(row: Record<string, unknown>, timeLabel: string): string {
  if (typeof row.title === "string" && row.title.trim()) return row.title.trim().slice(0, 200);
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
  const candidate =
    typeof firstUser?.content === "string"
      ? firstUser.content.trim().replace(/\s+/g, " ").slice(0, 42)
      : "";
  return candidate || (timeLabel ? `会话 ${timeLabel}` : "历史会话");
}

/**
 * 列表载荷解析（纯函数，供网络装载器与 node 原生测试共用）。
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

    const state = resolveArchiveState(row);
    const timeLabel = formatSessionTime(
      row.endedAt ?? row.ended_at ?? row.updatedAt ?? row.updated_at ?? row.createdAt ?? row.created_at,
    );
    const messageCountRaw = Number(row.messageCount ?? row.message_count ?? 0);
    const messageCount = Number.isFinite(messageCountRaw) ? Math.max(0, messageCountRaw) : null;

    sessions.push({
      id: conversationId,
      conversationId,
      title: resolveArchiveTitle(row, timeLabel),
      live: false,
      archived: state === "archived",
      deleted: state === "deleted",
      state,
      messageCount,
      timeLabel,
    });
  }
  return {
    state: "ready",
    sessions,
    message: sessions.length > 0 ? `${sessions.length} 个会话` : "暂无会话",
  };
}

/** 列表：GET /api/admin/session-archive（默认排除软删；可按归档态/含删除过滤） */
export async function loadChatSessions(options?: {
  archived?: boolean;
  includeDeleted?: boolean;
  limit?: number;
}): Promise<ChatSessionListResult> {
  try {
    const { fetchAiSessionArchive } = await import("../../api/ai");
    const payload = await fetchAiSessionArchive({
      limit: Math.max(1, Math.min(options?.limit ?? 50, 100)),
      archived: options?.archived,
      includeDeleted: options?.includeDeleted,
    });
    return parseChatSessionArchive(payload);
  } catch (err) {
    const message = err instanceof Error && err.message ? err.message : String(err ?? "请求失败");
    return { state: "error", sessions: [], message: `历史会话加载失败：${message}` };
  }
}

/** 归档区列表：同一真源，archived=true（AI 侧已冻结该过滤参数） */
export async function loadArchivedChatSessions(): Promise<ChatSessionListResult> {
  return loadChatSessions({ archived: true });
}

/** 已软删区列表：includeDeleted=1 拉全量后按 state=deleted 过滤（软删可 undelete，不物理删） */
export async function loadDeletedChatSessions(): Promise<ChatSessionListResult> {
  const result = await loadChatSessions({ includeDeleted: true });
  if (result.state !== "ready") return result;
  const sessions = result.sessions.filter((s) => s.state === "deleted");
  return {
    ...result,
    sessions,
    message: sessions.length > 0 ? `${sessions.length} 个已删除会话` : "暂无已删除会话",
  };
}

/** 动作结果映射（统一 success/action/changed/idempotent/session 契约） */
function mapMutationResult(
  payload: unknown,
  expected: ChatSessionAction,
): ChatSessionMutationResult {
  if (!payload || typeof payload !== "object") {
    return { ok: false, state: "error", message: "会话操作返回形状异常（非对象）" };
  }
  const r = payload as Record<string, unknown>;
  if (r.success !== true) {
    return { ok: false, state: "error", message: "会话操作未成功（success≠true）" };
  }
  const action = r.action as ChatSessionAction | undefined;
  if (action && action !== expected) {
    return { ok: false, state: "error", message: `会话操作动作不符：期望 ${expected}，实得 ${action}` };
  }
  const session = r.session && typeof r.session === "object" ? (r.session as Record<string, unknown>) : {};
  const idempotent = r.idempotent === true;
  const changed = r.changed === true;
  const stateOfSession = resolveArchiveState(session);
  const labelMap: Record<ChatSessionAction, string> = {
    archive: "已归档",
    restore: "已恢复",
    delete: "已软删（可恢复）",
    undelete: "已恢复删除",
    rename: "已重命名",
  };
  const suffix = idempotent ? "（重复操作，未改变状态）" : changed ? "" : "（端点未报告状态变更）";
  return {
    ok: true,
    state: "ready",
    message: `${labelMap[expected]}${suffix}`,
    action: expected,
    changed,
    idempotent,
    stateOfSession,
  };
}

async function runAction(
  expected: ChatSessionAction,
  call: () => Promise<unknown>,
): Promise<ChatSessionMutationResult> {
  try {
    return mapMutationResult(await call(), expected);
  } catch (err) {
    const message = err instanceof Error && err.message ? err.message : String(err ?? "请求失败");
    return { ok: false, state: "error", message: `会话操作失败：${message}` };
  }
}

export async function archiveChatSession(sessionId: string): Promise<ChatSessionMutationResult> {
  if (!sessionId) return { ok: false, state: "error", message: "归档失败：会话标识缺失" };
  return runAction("archive", async () => {
    const { archiveAiSession } = await import("../../api/ai");
    return archiveAiSession(sessionId);
  });
}

export async function restoreChatSession(sessionId: string): Promise<ChatSessionMutationResult> {
  if (!sessionId) return { ok: false, state: "error", message: "恢复失败：会话标识缺失" };
  return runAction("restore", async () => {
    const { restoreAiSession } = await import("../../api/ai");
    return restoreAiSession(sessionId);
  });
}

export async function deleteChatSession(sessionId: string): Promise<ChatSessionMutationResult> {
  if (!sessionId) return { ok: false, state: "error", message: "删除失败：会话标识缺失" };
  return runAction("delete", async () => {
    const { deleteAiSession } = await import("../../api/ai");
    return deleteAiSession(sessionId);
  });
}

export async function undeleteChatSession(sessionId: string): Promise<ChatSessionMutationResult> {
  if (!sessionId) return { ok: false, state: "error", message: "恢复删除失败：会话标识缺失" };
  return runAction("undelete", async () => {
    const { undeleteAiSession } = await import("../../api/ai");
    return undeleteAiSession(sessionId);
  });
}

export async function renameChatSession(
  sessionId: string,
  title: string,
): Promise<ChatSessionMutationResult> {
  if (!sessionId) return { ok: false, state: "error", message: "重命名失败：会话标识缺失" };
  if (!title || !title.trim()) return { ok: false, state: "error", message: "重命名失败：新标题为空" };
  return runAction("rename", async () => {
    const { renameAiSession } = await import("../../api/ai");
    return renameAiSession(sessionId, title.trim());
  });
}

/** 供 UI/测试引用的口径文案（单一事实源） */
export const CHAT_SESSION_LABELS = {
  archive: "归档",
  restore: "恢复",
  delete: "删除",
  undelete: "恢复删除",
  rename: "重命名",
} as const;
