/**
 * AI 项目会话管理数据适配（MS-WB-CONVERSATION-PROJECT-02 · 对话即项目）
 *
 * **真源（阿洲 AI-SESSION-PROJECT-COLLAB-01，门2通过已记账）**：
 * AI 底座冻结契约 AGENT-SESSION-PROJECT-CONTRACT-01 §2 的 10 类端点，
 * 逻辑路径映射到 `${AI_BASE_URL}/api/ai/sessions/*`（底座全局前缀 /api）：
 *   - GET    /api/ai/sessions?archived=&limit=&cursor=   列表（租户隔离、按成员过滤）
 *   - GET    /api/ai/sessions/:sessionId                 详情（非成员 404 不泄露存在性）
 *   - POST   /api/ai/sessions                            新建（创建者自动 owner；幂等）
 *   - PATCH  /api/ai/sessions/:sessionId/title           重命名（owner/admin；归档禁写）
 *   - POST   /api/ai/sessions/:sessionId/archive         归档（重复归档幂等）
 *   - POST   /api/ai/sessions/:sessionId/restore         恢复（归档闸门例外）
 *   - DELETE /api/ai/sessions/:sessionId?confirm=true    删除（仅 owner；缺 confirm 400）
 *   - PATCH  /api/ai/sessions/:sessionId/project         项目绑定（owner/admin；归档禁写）
 *   - POST   /api/ai/sessions/:sessionId/members         成员加入（owner/admin；重复成员幂等）
 *   - DELETE /api/ai/sessions/:sessionId/members/:eid    成员退出（member 仅退自己）
 *
 * 响应统一 `{ success: true, data }` / `{ success: false, error: { code, message, traceId } }`。
 * 错误码闭集（8 类）+ INVALID_REQUEST，本文件维护 UI 可读文案映射（与底座 §4 同语义）。
 *
 * 诚实纪律（延续上一版适配器口径）：
 *   - ok 只反映**服务端真实结果**：网络不可达 ⇒ unavailable；业务错误码 ⇒ error + 底座 message；
 *   - 绝不本地伪成功（不假归档/删除/恢复/重命名/成员变更），失败保留原始错误并交 UI 重试；
 *   - 身份唯一来源是 JWT（Authorization: Bearer），请求体 tenantId 仅作一致性校验、
 *     前端**不发送**自报租户（不制造 TENANT_MISMATCH 面）；
 *   - 删除必须显式 confirm:true（对应底座「缺 confirm 400」的二次确认语义）；
 *   - 幂等键 x-message-id 每次写动作生成（UUID），并发指纹 x-expected-version 由调用方传入。
 *
 * 测试注入：所有函数第二参/末参可传 `{ baseUrl, token, fetch, now }`，
 * node 原生契约测试用桩服务注入；浏览器默认走 AI_BASE_URL + auth store JWT。
 */

export type ChatSessionState = "loading" | "ready" | "unavailable" | "error";

export type SessionRole = "owner" | "admin" | "member";

/** 契约 §1.2 成员项（字段名与冻结契约一致，跨端不做二次改名） */
export interface SessionMember {
  employee_id: string;
  role: SessionRole;
  joinedAt: string;
  joinedBy: string;
}

/** 契约 §2.1 列表项 */
export interface ChatSessionEntry {
  id: string;
  title: string;
  projectId: string;
  archived: boolean;
  membersCount: number;
  /** 当前 JWT 用户在该会话中的角色；非成员/不可辨 ⇒ null（不猜） */
  role: SessionRole | null;
  updatedAt: string;
}

export interface ChatSessionListResult {
  state: ChatSessionState;
  sessions: ChatSessionEntry[];
  message: string;
  /** 服务端游标分页；null ⇒ 无更多 */
  nextCursor: string | null;
}

export interface ChatSessionMutationResult {
  /** 动作是否真实生效（只信服务端响应，绝不本地猜） */
  ok: boolean;
  state: ChatSessionState;
  message: string;
  /** 业务错误码（契约 §4 闭集 + INVALID_REQUEST）；网络层失败为 null */
  code: string | null;
  /** 底座 traceId（失败时可用于审计对账） */
  traceId: string | null;
}

/** 契约 §1.1 详情视图 */
export interface ChatSessionDetail {
  sessionId: string;
  title: string;
  projectId: string;
  archived: boolean;
  members: SessionMember[];
  roles: Record<string, SessionRole>;
  tenantId: string;
  createdBy: string;
  updatedAt: string;
}

export interface ChatSessionCreateInput {
  title: string;
  /** 绑定的业务项目标识（单据/客户/任务），≤64 字符，服务端强校验 */
  projectId: string;
  /** 初始成员（不含创建者；创建者自动 owner） */
  members?: Array<{ employee_id: string; role?: SessionRole }>;
}

/** 测试/特殊环境注入的传输参数 */
export interface SessionTransportOptions {
  baseUrl?: string;
  token?: string;
  fetch?: typeof fetch;
  /** 超时毫秒数（默认 10000） */
  timeoutMs?: number;
}

const DEFAULT_TIMEOUT_MS = 10000;

/** 契约 §4 错误码 → UI 可读文案（与底座 SESSION_ERROR_MESSAGE 同语义；前端独立维护，不引服务端代码） */
export const SESSION_ERROR_MESSAGES: Record<string, string> = {
  SESSION_NOT_FOUND: "会话不存在或你无权查看",
  PERMISSION_DENIED: "没有执行此操作的权限",
  TENANT_MISMATCH: "租户不匹配，无法访问该会话",
  DUPLICATE_MEMBER: "该成员已在会话中",
  ARCHIVED_WRITE_DENIED: "会话已归档，暂不可修改",
  DELETED: "会话已删除",
  VERSION_CONFLICT: "会话已被他人修改，请刷新后重试",
  PERSISTENCE_FAILED: "保存失败，请稍后重试",
  INVALID_REQUEST: "请求参数不合法",
};

// ==================== 传输层（默认：AI_BASE_URL + auth JWT；测试注入覆盖） ====================

interface ResolvedTransport {
  baseUrl: string;
  token: string;
  fetchImpl: typeof fetch;
  timeoutMs: number;
}

async function resolveTransport(opts?: SessionTransportOptions): Promise<ResolvedTransport> {
  let baseUrl = opts?.baseUrl ?? "";
  if (!baseUrl) {
    try {
      const ai = await import("../../api/ai");
      baseUrl = ai.AI_BASE_URL;
    } catch {
      baseUrl = "http://localhost:3016";
    }
  }
  let token = opts?.token ?? "";
  if (!opts || opts.token === undefined) {
    try {
      const { useAuthStore } = await import("../../stores/auth");
      token = useAuthStore().token || "";
    } catch {
      token = "";
    }
  }
  return {
    baseUrl: baseUrl.replace(/\/+$/, ""),
    token,
    // 绑定全局 fetch，避免从对象取出后丢失 this 导致 "Illegal invocation"
    fetchImpl: opts?.fetch ?? fetch.bind(globalThis),
    timeoutMs: opts?.timeoutMs ?? DEFAULT_TIMEOUT_MS,
  };
}

interface SessionApiErrorBody {
  success?: false;
  error?: { code?: string; message?: string; traceId?: string; timestamp?: string };
  message?: string;
}

/** 统一请求 + 响应解析；非 2xx/网络失败都返回结构化失败（绝不抛裸异常给 UI） */
async function sessionRequest<T>(
  method: "GET" | "POST" | "PATCH" | "DELETE",
  path: string,
  opts: SessionTransportOptions | undefined,
  init?: {
    body?: unknown;
    /** 删除二次确认语义：true 才带 confirm=true */
    confirm?: boolean;
    /** 幂等键（写动作自动生成；读动作不带） */
    messageId?: string;
    expectedVersion?: number;
    query?: Record<string, string | number | boolean | undefined>;
  },
): Promise<
  | { ok: true; status: number; data: T }
  | { ok: false; status: number | null; code: string | null; message: string; traceId: string | null; kind: "network" | "business" }
> {
  const t = await resolveTransport(opts);
  if (!t.token) {
    return {
      ok: false,
      status: null,
      code: null,
      message: "会话服务未认证：请先登录（JWT 缺失）",
      traceId: null,
      kind: "business",
    };
  }
  const url = new URL(`${t.baseUrl}/api/ai/sessions${path}`);
  if (init?.confirm === true) url.searchParams.set("confirm", "true");
  for (const [k, v] of Object.entries(init?.query ?? {})) {
    if (v !== undefined && v !== null && v !== "") url.searchParams.set(k, String(v));
  }
  const headers: Record<string, string> = {
    Authorization: `Bearer ${t.token}`,
    "Content-Type": "application/json",
  };
  if (init?.messageId) headers["x-message-id"] = init.messageId;
  if (init?.expectedVersion !== undefined) {
    headers["x-expected-version"] = String(init.expectedVersion);
  }
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), t.timeoutMs);
  try {
    const resp = await t.fetchImpl(url.toString(), {
      method,
      headers,
      signal: controller.signal,
      body: init?.body === undefined ? undefined : JSON.stringify(init.body),
    });
    const text = await resp.text();
    let payload: unknown = null;
    if (text) {
      try {
        payload = JSON.parse(text);
      } catch {
        payload = null;
      }
    }
    if (!resp.ok) {
      const err = (payload ?? {}) as SessionApiErrorBody;
      const code = typeof err.error?.code === "string" ? err.error.code : null;
      const rawMessage =
        typeof err.error?.message === "string" && err.error.message
          ? err.error.message
          : typeof err.message === "string" && err.message
            ? err.message
            : `会话服务返回 HTTP ${resp.status}`;
      return {
        ok: false,
        status: resp.status,
        code,
        message: code && SESSION_ERROR_MESSAGES[code] ? SESSION_ERROR_MESSAGES[code] : rawMessage,
        traceId: typeof err.error?.traceId === "string" ? err.error.traceId : null,
        kind: "business",
      };
    }
    const body = (payload ?? {}) as { success?: boolean; data?: T };
    if (body.success !== true || body.data === undefined) {
      return {
        ok: false,
        status: resp.status,
        code: null,
        message: "会话服务响应形状异常（success/data 缺失）",
        traceId: null,
        kind: "business",
      };
    }
    return { ok: true, status: resp.status, data: body.data };
  } catch (err) {
    const aborted = err instanceof Error && err.name === "AbortError";
    console.error("[wb-sessions-debug] catch", err);
    return {
      ok: false,
      status: null,
      code: null,
      message: aborted
        ? `会话服务请求超时（${t.timeoutMs}ms），请重试`
        : `无法连接会话服务（AI 底座），请确认服务已启动后重试`,
      traceId: null,
      kind: "network",
    };
  } finally {
    clearTimeout(timer);
  }
}

/** 写动作幂等键：优先用调用方传入，否则生成 UUID（浏览器 crypto / node randomUUID 兜底） */
function newMessageId(): string {
  const c = typeof globalThis.crypto?.randomUUID === "function" ? globalThis.crypto : null;
  if (c) return c.randomUUID();
  return `msg-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
}

// ==================== 契约 §2.1/2.2 读：列表与详情 ====================

/** 列表载荷解析（纯函数，测试直测）：契约形态之外 ⇒ unavailable，不造条目 */
export function parseSessionListPayload(payload: unknown): {
  state: ChatSessionState;
  sessions: ChatSessionEntry[];
  message: string;
  nextCursor: string | null;
} {
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    return { state: "unavailable", sessions: [], message: "会话列表响应形状异常", nextCursor: null };
  }
  const body = payload as { sessions?: unknown; nextCursor?: unknown };
  if (!Array.isArray(body.sessions)) {
    return { state: "unavailable", sessions: [], message: "会话列表响应形状异常（sessions 非数组）", nextCursor: null };
  }
  const sessions: ChatSessionEntry[] = [];
  for (const row of body.sessions) {
    if (!row || typeof row !== "object" || Array.isArray(row)) continue;
    const r = row as Record<string, unknown>;
    const id = typeof r.sessionId === "string" ? r.sessionId : "";
    if (!id) continue; // 无 sessionId 的脏行跳过，不污染列表
    sessions.push({
      id,
      title: typeof r.title === "string" ? r.title : "",
      projectId: typeof r.projectId === "string" ? r.projectId : "",
      archived: r.archived === true,
      membersCount: typeof r.membersCount === "number" ? r.membersCount : 0,
      role:
        r.role === "owner" || r.role === "admin" || r.role === "member"
          ? (r.role as SessionRole)
          : null,
      updatedAt: typeof r.updatedAt === "string" ? r.updatedAt : "",
    });
  }
  return {
    state: "ready",
    sessions,
    message: "",
    nextCursor: typeof body.nextCursor === "string" && body.nextCursor ? body.nextCursor : null,
  };
}

/** 会话列表（archived=false 活跃区 / true 归档区）。空列表 ⇒ ready + []（真实空态，不是 unavailable） */
export async function listProjectSessions(
  query?: { archived?: boolean; limit?: number; cursor?: string },
  opts?: SessionTransportOptions,
): Promise<ChatSessionListResult> {
  const res = await sessionRequest<{ sessions: unknown; nextCursor?: unknown }>("GET", "", opts, {
    query: {
      // 活跃区省略 archived 参数：AI 底座 ListSessionsQueryDto 用 @Type(()=>Boolean)
      // 会把字符串 "false" 转成 true（Boolean("false")===true），导致活跃列表恒空。
      // 省略时服务端 input.archived===undefined ⇒ 按活跃(archived=0)查询，语义不变。
      archived: query?.archived === true ? true : undefined,
      limit: query?.limit,
      cursor: query?.cursor,
    },
  });
  if (!res.ok) {
    return {
      state: res.kind === "network" ? "unavailable" : "error",
      sessions: [],
      message: res.message,
      nextCursor: null,
    };
  }
  return parseSessionListPayload(res.data);
}

/** 兼容旧导出名：活跃会话列表 */
export async function loadChatSessions(opts?: SessionTransportOptions): Promise<ChatSessionListResult> {
  return listProjectSessions({ archived: false, limit: 50 }, opts);
}

/** 兼容旧导出名：归档区列表 */
export async function loadArchivedChatSessions(opts?: SessionTransportOptions): Promise<ChatSessionListResult> {
  return listProjectSessions({ archived: true, limit: 50 }, opts);
}

/** 详情解析（纯函数）：契约形态之外 ⇒ null，不造详情 */
export function parseSessionDetailPayload(payload: unknown): ChatSessionDetail | null {
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) return null;
  const d = payload as Record<string, unknown>;
  const sessionId = typeof d.sessionId === "string" ? d.sessionId : "";
  if (!sessionId) return null;
  if (!Array.isArray(d.members)) return null;
  const roles = d.roles;
  if (!roles || typeof roles !== "object" || Array.isArray(roles)) return null;
  const members: SessionMember[] = [];
  for (const m of d.members) {
    if (!m || typeof m !== "object" || Array.isArray(m)) continue;
    const mm = m as Record<string, unknown>;
    const eid = typeof mm.employee_id === "string" ? mm.employee_id : "";
    const role = mm.role;
    if (!eid || (role !== "owner" && role !== "admin" && role !== "member")) continue;
    members.push({
      employee_id: eid,
      role,
      joinedAt: typeof mm.joinedAt === "string" ? mm.joinedAt : "",
      joinedBy: typeof mm.joinedBy === "string" ? mm.joinedBy : "",
    });
  }
  return {
    sessionId,
    title: typeof d.title === "string" ? d.title : "",
    projectId: typeof d.projectId === "string" ? d.projectId : "",
    archived: d.archived === true,
    members,
    roles: roles as Record<string, SessionRole>,
    tenantId: typeof d.tenantId === "string" ? d.tenantId : "",
    createdBy: typeof d.createdBy === "string" ? d.createdBy : "",
    updatedAt: typeof d.updatedAt === "string" ? d.updatedAt : "",
  };
}

/** 会话详情（非成员 ⇒ SESSION_NOT_FOUND，UI 明示无权查看，不泄露存在性） */
export async function fetchChatSessionDetail(
  sessionId: string,
  opts?: SessionTransportOptions,
): Promise<
  | { ok: true; detail: ChatSessionDetail }
  | { ok: false; state: ChatSessionState; message: string; code: string | null; traceId: string | null }
> {
  if (!sessionId || !sessionId.trim()) {
    return { ok: false, state: "error", message: "会话标识缺失", code: null, traceId: null };
  }
  const res = await sessionRequest<unknown>("GET", `/${encodeURIComponent(sessionId.trim())}`, opts);
  if (!res.ok) {
    return {
      ok: false,
      state: res.kind === "network" ? "unavailable" : "error",
      message: res.message,
      code: res.code,
      traceId: res.traceId,
    };
  }
  const detail = parseSessionDetailPayload(res.data);
  if (!detail) {
    return {
      ok: false,
      state: "error",
      message: "会话详情响应形状异常",
      code: null,
      traceId: null,
    };
  }
  return { ok: true, detail };
}

// ==================== 契约 §2.3–2.10 写：全部只信服务端结果 ====================

function mutationFailure(
  message: string,
  code: string | null,
  traceId: string | null,
  state: ChatSessionState,
): ChatSessionMutationResult {
  return { ok: false, state, message, code, traceId };
}

/** 新建项目会话（创建者自动 owner；服务端幂等）。失败保留原始错误码/文案，绝不本地造 sessionId */
export async function createChatSession(
  input: ChatSessionCreateInput,
  opts?: SessionTransportOptions,
): Promise<ChatSessionMutationResult & { session: ChatSessionDetail | null }> {
  const title = (input?.title ?? "").trim();
  const projectId = (input?.projectId ?? "").trim();
  if (!title) {
    return { ...mutationFailure("会话标题不能为空", "INVALID_REQUEST", null, "error"), session: null };
  }
  if (title.length > 200) {
    return { ...mutationFailure("会话标题不能超过 200 字符", "INVALID_REQUEST", null, "error"), session: null };
  }
  if (!projectId) {
    return { ...mutationFailure("必须绑定业务项目（单据/客户/任务）", "INVALID_REQUEST", null, "error"), session: null };
  }
  if (projectId.length > 64) {
    return { ...mutationFailure("项目标识不能超过 64 字符", "INVALID_REQUEST", null, "error"), session: null };
  }
  const members = Array.isArray(input.members)
    ? input.members
        .map((m) => ({ employee_id: String(m?.employee_id ?? "").trim(), role: m?.role }))
        .filter((m) => m.employee_id.length > 0)
    : undefined;
  const res = await sessionRequest<unknown>("POST", "", opts, {
    body: { title, projectId, ...(members && members.length ? { members } : {}) },
    messageId: newMessageId(),
  });
  if (!res.ok) {
    return {
      ...mutationFailure(res.message, res.code, res.traceId, res.kind === "network" ? "unavailable" : "error"),
      session: null,
    };
  }
  const session = parseSessionDetailPayload(res.data);
  if (!session) {
    return {
      ...mutationFailure("会话创建响应形状异常", null, null, "error"),
      session: null,
    };
  }
  return { ok: true, state: "ready", message: "", code: null, traceId: null, session };
}

/** 重命名（owner/admin；归档禁写 ⇒ ARCHIVED_WRITE_DENIED 原样上抛） */
export async function renameChatSession(
  sessionId: string,
  title: string,
  opts?: SessionTransportOptions & { expectedVersion?: number },
): Promise<ChatSessionMutationResult> {
  const id = (sessionId ?? "").trim();
  if (!id) {
    return mutationFailure("重命名失败：会话标识缺失", null, null, "error");
  }
  const nextTitle = (title ?? "").trim();
  if (!nextTitle) {
    return mutationFailure("重命名失败：新标题为空", "INVALID_REQUEST", null, "error");
  }
  if (nextTitle.length > 200) {
    return mutationFailure("重命名失败：新标题不能超过 200 字符", "INVALID_REQUEST", null, "error");
  }
  const res = await sessionRequest<{ sessionId?: unknown; title?: unknown }>(
    "PATCH",
    `/${encodeURIComponent(id)}/title`,
    opts,
    { body: { title: nextTitle }, messageId: newMessageId(), expectedVersion: opts?.expectedVersion },
  );
  if (!res.ok) {
    return mutationFailure(res.message, res.code, res.traceId, res.kind === "network" ? "unavailable" : "error");
  }
  const data = res.data as Record<string, unknown>;
  if (data.sessionId !== id || data.title !== nextTitle) {
    return mutationFailure("重命名响应与会话不匹配", null, null, "error");
  }
  return { ok: true, state: "ready", message: "", code: null, traceId: null };
}

/** 归档（owner/admin；重复归档幂等） */
export async function archiveChatSession(
  sessionId: string,
  opts?: SessionTransportOptions & { expectedVersion?: number },
): Promise<ChatSessionMutationResult> {
  const id = (sessionId ?? "").trim();
  if (!id) {
    return mutationFailure("归档失败：会话标识缺失", null, null, "error");
  }
  const res = await sessionRequest<unknown>("POST", `/${encodeURIComponent(id)}/archive`, opts, {
    messageId: newMessageId(),
    expectedVersion: opts?.expectedVersion,
  });
  if (!res.ok) {
    return mutationFailure(res.message, res.code, res.traceId, res.kind === "network" ? "unavailable" : "error");
  }
  return { ok: true, state: "ready", message: "", code: null, traceId: null };
}

/** 恢复（归档闸门例外；重复恢复幂等） */
export async function restoreChatSession(
  sessionId: string,
  opts?: SessionTransportOptions & { expectedVersion?: number },
): Promise<ChatSessionMutationResult> {
  const id = (sessionId ?? "").trim();
  if (!id) {
    return mutationFailure("恢复失败：会话标识缺失", null, null, "error");
  }
  const res = await sessionRequest<unknown>("POST", `/${encodeURIComponent(id)}/restore`, opts, {
    messageId: newMessageId(),
    expectedVersion: opts?.expectedVersion,
  });
  if (!res.ok) {
    return mutationFailure(res.message, res.code, res.traceId, res.kind === "network" ? "unavailable" : "error");
  }
  return { ok: true, state: "ready", message: "", code: null, traceId: null };
}

/**
 * 删除（仅 owner；软删除）。confirm 必须**显式**为 true（UI 二次确认弹窗通过后才传），
 * 对应底座「缺 confirm 400」语义：fail-closed，不替用户确认。
 */
export async function deleteChatSession(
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
  const res = await sessionRequest<unknown>("DELETE", `/${encodeURIComponent(id)}`, opts, {
    confirm: true,
    messageId: newMessageId(),
    expectedVersion: opts?.expectedVersion,
  });
  if (!res.ok) {
    return mutationFailure(res.message, res.code, res.traceId, res.kind === "network" ? "unavailable" : "error");
  }
  return { ok: true, state: "ready", message: "", code: null, traceId: null };
}

/** 绑定/改绑业务项目（owner/admin；归档禁写；失败服务端保持原值） */
export async function bindChatSessionProject(
  sessionId: string,
  projectId: string,
  opts?: SessionTransportOptions & { expectedVersion?: number },
): Promise<ChatSessionMutationResult> {
  const id = (sessionId ?? "").trim();
  if (!id) {
    return mutationFailure("绑定失败：会话标识缺失", null, null, "error");
  }
  const project = (projectId ?? "").trim();
  if (!project) {
    return mutationFailure("绑定失败：项目标识为空", "INVALID_REQUEST", null, "error");
  }
  if (project.length > 64) {
    return mutationFailure("绑定失败：项目标识不能超过 64 字符", "INVALID_REQUEST", null, "error");
  }
  const res = await sessionRequest<unknown>("PATCH", `/${encodeURIComponent(id)}/project`, opts, {
    body: { projectId: project },
    messageId: newMessageId(),
    expectedVersion: opts?.expectedVersion,
  });
  if (!res.ok) {
    return mutationFailure(res.message, res.code, res.traceId, res.kind === "network" ? "unavailable" : "error");
  }
  const data = res.data as Record<string, unknown> | undefined;
  if (data && typeof data.projectId === "string" && data.projectId !== project) {
    return mutationFailure("绑定响应与会话不匹配", null, null, "error");
  }
  return { ok: true, state: "ready", message: "", code: null, traceId: null };
}

/** 成员加入（owner/admin；重复成员服务端幂等返回既有记录） */
export async function addChatSessionMember(
  sessionId: string,
  employeeId: string,
  role?: SessionRole,
  opts?: SessionTransportOptions & { expectedVersion?: number },
): Promise<ChatSessionMutationResult> {
  const id = (sessionId ?? "").trim();
  const eid = (employeeId ?? "").trim();
  if (!id) {
    return mutationFailure("成员加入失败：会话标识缺失", null, null, "error");
  }
  if (!eid) {
    return mutationFailure("成员加入失败：成员标识为空", "INVALID_REQUEST", null, "error");
  }
  if (eid.length > 64) {
    return mutationFailure("成员加入失败：成员标识不能超过 64 字符", "INVALID_REQUEST", null, "error");
  }
  const res = await sessionRequest<unknown>("POST", `/${encodeURIComponent(id)}/members`, opts, {
    body: { employee_id: eid, ...(role ? { role } : {}) },
    messageId: newMessageId(),
    expectedVersion: opts?.expectedVersion,
  });
  if (!res.ok) {
    return mutationFailure(res.message, res.code, res.traceId, res.kind === "network" ? "unavailable" : "error");
  }
  return { ok: true, state: "ready", message: "", code: null, traceId: null };
}

/** 成员退出（member 仅可退自己；owner/admin 可移除他人；最后一位 owner 服务端拒绝） */
export async function removeChatSessionMember(
  sessionId: string,
  employeeId: string,
  opts?: SessionTransportOptions & { expectedVersion?: number },
): Promise<ChatSessionMutationResult> {
  const id = (sessionId ?? "").trim();
  const eid = (employeeId ?? "").trim();
  if (!id) {
    return mutationFailure("成员退出失败：会话标识缺失", null, null, "error");
  }
  if (!eid) {
    return mutationFailure("成员退出失败：成员标识为空", null, null, "error");
  }
  const res = await sessionRequest<unknown>(
    "DELETE",
    `/${encodeURIComponent(id)}/members/${encodeURIComponent(eid)}`,
    opts,
    { messageId: newMessageId(), expectedVersion: opts?.expectedVersion },
  );
  if (!res.ok) {
    return mutationFailure(res.message, res.code, res.traceId, res.kind === "network" ? "unavailable" : "error");
  }
  return { ok: true, state: "ready", message: "", code: null, traceId: null };
}

// ==================== 业务项目标识（单据/客户/任务）====================

/** 支持的业务项目类型（与会话绑定 projectId 的编码约定；前缀+":"，服务端只存字符串） */
export const PROJECT_KINDS = [
  { value: "doc", label: "单据" },
  { value: "customer", label: "客户" },
  { value: "task", label: "任务" },
] as const;

export type ProjectKind = (typeof PROJECT_KINDS)[number]["value"];

/** 组装 projectId：`kind:ref`；ref 非法 ⇒ null（fail-closed，不造标识） */
export function buildProjectId(kind: ProjectKind, ref: string): string | null {
  const k = PROJECT_KINDS.find((p) => p.value === kind);
  const r = (ref ?? "").trim();
  if (!k || !r || r.length > 56) return null;
  return `${k.value}:${r}`;
}

/** 解析 projectId 展示文案；未知前缀 ⇒ 原样展示（诚实，不猜类型） */
export function describeProjectId(projectId: string): { kindLabel: string; ref: string } {
  const idx = projectId.indexOf(":");
  if (idx <= 0) return { kindLabel: "项目", ref: projectId };
  const kind = PROJECT_KINDS.find((p) => p.value === projectId.slice(0, idx));
  return {
    kindLabel: kind ? kind.label : projectId.slice(0, idx),
    ref: projectId.slice(idx + 1),
  };
}

// ==================== 兼容旧口径 ====================

/**
 * 「暂不可用」文案仅剩未登录/未认证一类真实不可用场景（端点已全部就绪）。
 * 保留导出供 UI/测试统一口径；语义从「缺端点」收窄为「服务未认证/不可达」。
 */
export const CHAT_SESSION_PENDING_LABELS = {
  unauthorized: "会话服务未认证：请先登录（JWT 缺失）",
  unreachable: "无法连接会话服务（AI 底座），请确认服务已启动后重试",
  timeout: (ms: number): string => `会话服务请求超时（${ms}ms），请重试`,
} as const;
