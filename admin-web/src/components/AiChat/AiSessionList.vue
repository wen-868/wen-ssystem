<template>
  <!--
    项目会话管理面板（MS-WB-CONVERSATION-PROJECT-02 · 对话即项目）
    数据全部来自 wb-chat-sessions 适配器（AI 底座 /api/ai/sessions 真实契约）：
      - ok 只信服务端；失败保留原始错误 + 重试入口，绝不本地伪成功；
      - 权限差异按服务端 roles 渲染（owner/admin 可写、member 仅退自己），
        服务端拒绝（PERMISSION_DENIED 等）原样展示；
      - 归档会话的写入口禁用并说明原因（服务端 ARCHIVED_WRITE_DENIED 闸门的 UI 对齐）；
      - 删除必须过二次确认弹窗（对应底座 confirm=true 语义）。
  -->
  <section class="sess-mgr" data-testid="chat-session-manager" aria-label="项目会话管理">
    <!-- 新建项目会话 -->
    <div class="new-box">
      <button
        type="button"
        class="new-toggle"
        data-testid="session-create-toggle"
        :aria-expanded="createOpen"
        @click="createOpen = !createOpen"
      >
        <span class="arr" :class="{ open: createOpen }">›</span>
        新建项目会话
      </button>
      <form v-if="createOpen" class="new-form" data-testid="session-create-form" @submit.prevent="submitCreate">
        <label class="nf-row">
          <span>标题</span>
          <input
            v-model.trim="createForm.title"
            type="text"
            maxlength="200"
            placeholder="例如：门店月度盘点协同"
            data-testid="session-create-title"
          />
        </label>
        <label class="nf-row">
          <span>业务项目</span>
          <select v-model="createForm.kind" data-testid="session-create-project-kind" class="nf-kind">
            <option v-for="p in PROJECT_KINDS" :key="p.value" :value="p.value">{{ p.label }}</option>
          </select>
          <input
            v-model.trim="createForm.ref"
            type="text"
            maxlength="56"
            placeholder="单据号 / 客户编号 / 任务 ID"
            data-testid="session-create-project-ref"
          />
        </label>
        <p v-if="createForm.error" class="nf-error" role="alert" data-testid="session-create-error">
          {{ createForm.error }}
        </p>
        <button
          type="submit"
          class="nf-submit"
          data-testid="session-create-submit"
          :disabled="createForm.pending"
        >
          {{ createForm.pending ? "创建中…" : "创建会话" }}
        </button>
      </form>
    </div>

    <!-- 活跃会话列表 -->
    <header class="sess-head">
      <span class="sess-head-title">会话 · {{ listState === "ready" ? String(sessions.length) : "—" }}</span>
      <button
        type="button"
        class="sess-reload"
        data-testid="chat-session-reload"
        :disabled="listLoading"
        @click="reloadAll"
      >
        {{ listLoading ? "加载中" : "刷新" }}
      </button>
    </header>
    <div v-if="listState !== 'ready'" class="sess-pending" role="status" data-testid="chat-session-pending">
      <p class="sess-pending-text"><span class="pending-tag">暂不可用</span>{{ listMessage }}</p>
      <button type="button" class="sess-pending-retry" data-testid="chat-session-pending-retry" :disabled="listLoading" @click="reloadAll">
        重试
      </button>
    </div>
    <p v-else-if="sessions.length === 0" class="sess-empty" data-testid="chat-session-empty">
      暂无进行中的项目会话；点击「新建项目会话」创建
    </p>
    <ul v-else class="sess-rows" data-testid="chat-session-list">
      <li
        v-for="s in sessions"
        :key="s.id"
        class="sess-row"
        :class="{ on: s.id === selectedId, live: s.id === conversationId }"
        data-testid="chat-session-row"
        :data-session-id="s.id"
        role="button"
        tabindex="0"
        @click="selectSession(s.id)"
        @keydown.enter.prevent="selectSession(s.id)"
      >
        <span class="sr-main">
          <span class="sn">{{ s.title || "（未命名会话）" }}</span>
          <span v-if="s.projectId" class="proj-chip" :title="s.projectId">{{ projectLabel(s.projectId) }}</span>
        </span>
        <span class="sr-meta">
          <em class="mcnt">{{ s.membersCount }}人</em>
          <i v-if="s.role" class="role-badge" :data-role="s.role">{{ roleLabel(s.role) }}</i>
        </span>
        <span class="sr-actions">
          <button type="button" class="mini" data-a="rename" title="重命名" @click.stop="openRename(s.id)">改名</button>
          <button type="button" class="mini" data-a="arch" title="归档" @click.stop="runAction('arch', s.id)">归档</button>
          <button type="button" class="mini out" data-a="del" title="删除" @click.stop="askDelete(s.id)">删除</button>
        </span>
      </li>
    </ul>

    <!-- 归档区 -->
    <div
      class="arch-bar"
      data-testid="chat-arch-bar"
      role="button"
      tabindex="0"
      @click="archOpen = !archOpen"
      @keydown.enter.prevent="archOpen = !archOpen"
    >
      <span class="arr" :class="{ open: archOpen }">›</span>
      归档 · {{ archState === "ready" ? String(archivedSessions.length) : "暂不可用" }}
    </div>
    <div v-if="archOpen" class="arch-body" data-testid="chat-arch-body">
      <div v-if="archState !== 'ready'" class="sess-pending" role="status" data-testid="chat-arch-pending">
        <p class="sess-pending-text"><span class="pending-tag">暂不可用</span>{{ archMessage }}</p>
        <button type="button" class="sess-pending-retry" data-testid="chat-arch-pending-retry" :disabled="listLoading" @click="reloadAll">
          重试
        </button>
      </div>
      <p v-else-if="archivedSessions.length === 0" class="sess-empty" data-testid="chat-arch-empty">归档区为空</p>
      <ul v-else class="sess-rows" data-testid="chat-arch-list">
        <li v-for="s in archivedSessions" :key="s.id" class="sess-row archd" data-testid="chat-arch-row" :data-session-id="s.id">
          <span class="sr-main">
            <span class="sn">{{ s.title || "（未命名会话）" }}</span>
            <span v-if="s.projectId" class="proj-chip" :title="s.projectId">{{ projectLabel(s.projectId) }}</span>
          </span>
          <span class="sr-actions">
            <button type="button" class="mini" data-a="restore" @click="runAction('restore', s.id)">恢复</button>
            <button type="button" class="mini out" data-a="del" @click="askDelete(s.id)">删除</button>
          </span>
        </li>
      </ul>
    </div>

    <!-- 动作结果回执：ok:false ⇒ 明说「未生效」+ 重试；绝不出现成功口径 -->
    <div
      v-if="feedback.text"
      class="sess-feedback"
      :class="feedback.pending ? 'is-pending' : 'is-error'"
      role="status"
      data-testid="chat-session-feedback"
    >
      <span>{{ feedback.text }}</span>
      <button v-if="feedback.action" type="button" class="sess-feedback-retry" data-testid="chat-session-action-retry" @click="retryFeedback">
        重试
      </button>
    </div>

    <!-- 会话详情：项目绑定 + 成员（姓名/角色/加入时间）+ 加入/退出 -->
    <div v-if="selectedId" class="detail" data-testid="session-detail" :data-detail-state="detailState">
      <p v-if="detailState === 'loading'" class="d-state" data-testid="session-detail-loading">正在加载会话详情…</p>
      <div v-else-if="detailState !== 'ready'" class="sess-pending" role="status" data-testid="session-detail-pending">
        <p class="sess-pending-text"><span class="pending-tag">暂不可用</span>{{ detailMessage }}</p>
        <button type="button" class="sess-pending-retry" data-testid="session-detail-retry" :disabled="detailLoading" @click="loadDetail(selectedId)">
          重试
        </button>
      </div>
      <template v-else-if="detail">
        <div class="d-head">
          <strong class="d-title" data-testid="session-detail-title">{{ detail.title }}</strong>
          <span class="proj-chip" data-testid="session-detail-project" :title="detail.projectId">
            {{ detail.projectId ? projectLabel(detail.projectId) : "未绑定项目" }}
          </span>
        </div>

        <!-- 改绑项目（owner/admin；归档中禁用） -->
        <div class="d-bind" data-testid="session-project-bind">
          <span class="d-label">绑定业务项目</span>
          <template v-if="canWrite">
            <select v-model="bindForm.kind" class="nf-kind" data-testid="session-bind-kind" :disabled="bindForm.pending || detail.archived">
              <option v-for="p in PROJECT_KINDS" :key="p.value" :value="p.value">{{ p.label }}</option>
            </select>
            <input
              v-model.trim="bindForm.ref"
              type="text"
              maxlength="56"
              placeholder="单据号 / 客户编号 / 任务 ID"
              data-testid="session-bind-ref"
              :disabled="bindForm.pending || detail.archived"
            />
            <button type="button" class="mini" data-testid="session-bind-submit" :disabled="bindForm.pending || detail.archived || !bindForm.ref" @click="submitBind">
              {{ bindForm.pending ? "绑定中…" : "绑定" }}
            </button>
            <span v-if="detail.archived" class="d-muted" data-testid="session-archived-hint">归档中的会话不可修改，先恢复再操作</span>
          </template>
          <span v-else class="d-muted" data-testid="session-bind-denied">成员角色仅可查看与退出，绑定需 owner/管理员</span>
        </div>

        <!-- 成员列表 -->
        <div class="d-members" data-testid="session-members">
          <span class="d-label">成员（{{ detail.members.length }}）</span>
          <ul class="m-rows">
            <li
              v-for="m in detail.members"
              :key="m.employee_id"
              class="m-row"
              data-testid="session-member-row"
              :data-employee-id="m.employee_id"
              :data-role="m.role"
            >
              <span class="m-name" data-testid="member-name">{{ memberName(m.employee_id) }}</span>
              <i class="role-badge" :data-role="m.role">{{ roleLabel(m.role) }}</i>
              <span class="m-joined" :title="m.joinedAt">{{ joinedLabel(m.joinedAt) }}</span>
              <button v-if="m.employee_id !== myOperatorId && canWrite" type="button" class="mini out" data-testid="member-remove-btn" @click="runMemberAction('remove', m.employee_id)">
                移除
              </button>
              <button v-else-if="m.employee_id === myOperatorId" type="button" class="mini out" data-testid="member-leave-btn" @click="runMemberAction('leave', m.employee_id)">
                退出
              </button>
            </li>
          </ul>
          <!-- 加入成员（owner/admin；数字员工来自真实目录） -->
          <div v-if="canWrite" class="m-add" data-testid="member-add">
            <select v-model="addForm.employeeId" data-testid="member-add-select" :disabled="addForm.pending || detail.archived">
              <option value="" disabled>选择要加入的数字员工</option>
              <option v-for="e in joinableEmployees" :key="e.uid" :value="e.uid">{{ e.label }}</option>
            </select>
            <select v-model="addForm.role" data-testid="member-add-role" :disabled="addForm.pending || detail.archived">
              <option value="member">成员</option>
              <option value="admin">管理员</option>
            </select>
            <button type="button" class="mini" data-testid="member-add-submit" :disabled="addForm.pending || detail.archived || !addForm.employeeId" @click="submitAddMember">
              {{ addForm.pending ? "加入中…" : "加入" }}
            </button>
            <span v-if="directoryState === 'unavailable'" class="d-muted" data-testid="member-directory-unavailable">
              数字员工目录暂不可用，{{ directoryMessage }}
            </span>
          </div>
        </div>
      </template>
    </div>

    <!-- 重命名（行内弹层） -->
    <div v-if="renameTarget" class="rename-pop" data-testid="session-rename-pop">
      <input
        ref="renameInputEl"
        v-model.trim="renameValue"
        type="text"
        maxlength="200"
        placeholder="新标题"
        data-testid="session-rename-input"
        @keydown.enter.prevent="submitRename"
      />
      <button type="button" class="mini" data-testid="session-rename-confirm" :disabled="renamePending || !renameValue" @click="submitRename">
        {{ renamePending ? "保存中…" : "确认" }}
      </button>
      <button type="button" class="mini" data-testid="session-rename-cancel" @click="renameTarget = null">取消</button>
    </div>

    <!-- 删除二次确认弹窗（底座 confirm=true 语义；不确认不发请求） -->
    <div v-if="deleteTarget" class="del-mask" data-testid="session-delete-dialog" @click.self="deleteTarget = null">
      <div class="del-pop" role="alertdialog" aria-label="删除会话确认">
        <p class="del-title">删除会话</p>
        <p class="del-desc">
          确认删除「{{ deleteTarget.title }}」？删除后该会话从列表移除（服务端软删除），此操作需要 owner 权限。
        </p>
        <p v-if="deleteTarget.error" class="nf-error" role="alert" data-testid="session-delete-error">{{ deleteTarget.error }}</p>
        <div class="del-actions">
          <button type="button" class="mini" data-testid="session-delete-cancel" @click="deleteTarget = null">取消</button>
          <button type="button" class="mini out" data-testid="session-delete-confirm" :disabled="deleteTarget.pending" @click="submitDelete">
            {{ deleteTarget.pending ? "删除中…" : "确认删除" }}
          </button>
        </div>
      </div>
    </div>
  </section>
</template>

<script setup lang="ts">
/**
 * 项目会话管理面板（MS-WB-CONVERSATION-PROJECT-02）
 *
 * 诚实纪律：
 *  - 全部数据/动作走 wb-chat-sessions 适配器（AI 底座真实契约），不本地伪成功；
 *  - 失败保留原始 message/code 并给重试；权限与归档闸门由服务端判定，UI 只做对齐渲染；
 *  - 成员名解析失败 ⇒ 显示原始标识（不猜姓名）；数字员工目录不可用 ⇒ 如实标注；
 *  - 刷新/重登恢复：列表与详情全部来自服务端（本组件不持久化任何会话数据）。
 */
import { computed, nextTick, onMounted, ref } from "vue";
import { useAuthStore } from "../../stores/auth";
import {
  PROJECT_KINDS,
  addChatSessionMember,
  archiveChatSession,
  bindChatSessionProject,
  buildProjectId,
  createChatSession,
  deleteChatSession,
  describeProjectId,
  fetchChatSessionDetail,
  listProjectSessions,
  removeChatSessionMember,
  renameChatSession,
  restoreChatSession,
  type ChatSessionDetail,
  type ChatSessionEntry,
  type ChatSessionState,
  type ProjectKind,
  type SessionRole,
} from "../../shared/workbench/wb-chat-sessions";
import type { DirectoryStaff } from "../../shared/workbench/agent-directory";

defineProps<{
  /** 当前会话主面正在使用的会话 ID（未获得为 null，UI 如实显示） */
  conversationId?: string | null;
}>();

const emit = defineEmits<{
  /** 复用/新建项目会话：父级把会话主面切到该会话（同一 ID 读写归档与消息） */
  (event: "open-session", sessionId: string): void;
}>();

const auth = useAuthStore();

// ── 当前用户身份（真人成员的 employee_id = MS 登录用户 id，绝不自造） ──
const myOperatorId = computed(() => {
  const id = auth.user?.id;
  return id === undefined || id === null ? "" : String(id);
});

// ── 列表状态 ──
const listState = ref<ChatSessionState>("loading");
const listMessage = ref("");
const sessions = ref<ChatSessionEntry[]>([]);
const archState = ref<ChatSessionState>("loading");
const archMessage = ref("");
const archivedSessions = ref<ChatSessionEntry[]>([]);
const listLoading = ref(false);
const archOpen = ref(false);

// ── 详情状态 ──
const selectedId = ref<string | null>(null);
const detailState = ref<ChatSessionState>("loading");
const detailMessage = ref("");
const detailLoading = ref(false);
const detail = ref<ChatSessionDetail | null>(null);

// ── 数字员工目录（成员名解析 + 加入选择器） ──
const directoryStaffs = ref<DirectoryStaff[]>([]);
const directoryState = ref<ChatSessionState>("loading");
const directoryMessage = ref("");

// ── 动作回执 ──
type FeedbackAction = { kind: "arch" | "del" | "restore" | "rename" | "bind" | "add" | "leave" | "remove"; sessionId: string; arg?: string; role?: SessionRole };
const feedback = ref<{ text: string; pending: boolean; action: FeedbackAction | null }>({
  text: "",
  pending: false,
  action: null,
});

// ── 表单 ──
const createOpen = ref(false);
const createForm = ref({ title: "", kind: "doc" as ProjectKind, ref: "", pending: false, error: "" });
const bindForm = ref({ kind: "doc" as ProjectKind, ref: "", pending: false });
const addForm = ref({ employeeId: "", role: "member" as SessionRole, pending: false });
const renameTarget = ref<string | null>(null);
const renameValue = ref("");
const renamePending = ref(false);
const renameInputEl = ref<HTMLInputElement | null>(null);
const deleteTarget = ref<{ id: string; title: string; pending: boolean; error: string } | null>(null);

const ROLE_LABELS: Record<SessionRole, string> = { owner: "负责人", admin: "管理员", member: "成员" };
function roleLabel(role: SessionRole): string {
  return ROLE_LABELS[role] ?? role;
}

function projectLabel(projectId: string): string {
  const d = describeProjectId(projectId);
  return d.ref ? `${d.kindLabel}·${d.ref}` : d.kindLabel;
}

function joinedLabel(joinedAt: string): string {
  if (!joinedAt) return "";
  const day = joinedAt.slice(0, 10);
  return day ? `加入于 ${day}` : "";
}

const myRole = computed<SessionRole | null>(() => {
  if (detail.value && myOperatorId.value) {
    return detail.value.roles[myOperatorId.value] ?? null;
  }
  const entry = sessions.value.find((s) => s.id === selectedId.value);
  return entry?.role ?? null;
});

const canWrite = computed(() => myRole.value === "owner" || myRole.value === "admin");

const joinableEmployees = computed(() => {
  const existing = new Set(detail.value?.members.map((m) => m.employee_id) ?? []);
  return directoryStaffs.value
    .filter((s) => s.employeeUid && !existing.has(s.employeeUid))
    .map((s) => ({ uid: s.employeeUid as string, label: `${s.name} · ${s.post}` }));
});

function memberName(employeeId: string): string {
  if (employeeId === myOperatorId.value) {
    return `${auth.userName}（我）`;
  }
  const staff = directoryStaffs.value.find((s) => s.employeeUid === employeeId);
  if (staff) return staff.name;
  return employeeId;
}

async function loadLists(): Promise<void> {
  listLoading.value = true;
  listState.value = "loading";
  archState.value = "loading";
  const [active, archived] = await Promise.all([
    listProjectSessions({ archived: false, limit: 50 }),
    listProjectSessions({ archived: true, limit: 50 }),
  ]);
  listState.value = active.state;
  listMessage.value = active.message;
  sessions.value = active.sessions;
  archState.value = archived.state;
  archMessage.value = archived.message;
  archivedSessions.value = archived.sessions;
  listLoading.value = false;
}

async function loadDirectory(): Promise<void> {
  directoryState.value = "loading";
  try {
    const { loadAgentDirectory } = await import("../../shared/workbench/agent-directory");
    const dir = await loadAgentDirectory();
    directoryStaffs.value = dir.groups.flatMap((g) => g.staffs);
    directoryState.value = dir.state === "ready" || dir.state === "error" ? (dir.state === "ready" ? "ready" : "error") : dir.state;
    directoryMessage.value = dir.state === "ready" ? "" : dir.message;
  } catch (err) {
    directoryState.value = "unavailable";
    directoryMessage.value = err instanceof Error ? err.message : "员工目录加载失败";
  }
}

async function loadDetail(sessionId: string): Promise<void> {
  detailLoading.value = true;
  detailState.value = "loading";
  detailMessage.value = "";
  const res = await fetchChatSessionDetail(sessionId);
  if (res.ok) {
    detail.value = res.detail;
    detailState.value = "ready";
  } else {
    detail.value = null;
    detailState.value = res.state;
    detailMessage.value = res.message;
  }
  detailLoading.value = false;
}

function selectSession(sessionId: string): void {
  selectedId.value = sessionId;
  void loadDetail(sessionId);
  emit("open-session", sessionId);
}

async function reloadAll(): Promise<void> {
  await Promise.all([loadLists(), loadDirectory()]);
  if (selectedId.value) {
    const stillVisible =
      sessions.value.some((s) => s.id === selectedId.value) || archivedSessions.value.some((s) => s.id === selectedId.value);
    if (stillVisible) await loadDetail(selectedId.value);
    else {
      selectedId.value = null;
      detail.value = null;
      detailState.value = "loading";
    }
  }
}

function setFeedback(text: string, pending: boolean, action: FeedbackAction | null): void {
  feedback.value = { text, pending, action };
}

async function runAction(kind: "arch" | "del" | "restore", sessionId: string): Promise<void> {
  const verb = kind === "arch" ? "归档" : kind === "del" ? "删除" : "恢复";
  setFeedback(`${verb}处理中…`, true, { kind, sessionId });
  if (kind === "del") {
    const entry = [...sessions.value, ...archivedSessions.value].find((s) => s.id === sessionId);
    deleteTarget.value = { id: sessionId, title: entry?.title ?? sessionId, pending: false, error: "" };
    setFeedback("", false, null);
    return;
  }
  const res = kind === "arch" ? await archiveChatSession(sessionId) : await restoreChatSession(sessionId);
  if (res.ok) {
    setFeedback("", false, null);
    await reloadAll();
    return;
  }
  setFeedback(`${verb}未生效：${res.message}`, true, { kind, sessionId });
}

async function retryFeedback(): Promise<void> {
  const action = feedback.value.action;
  if (!action) return;
  if (action.kind === "del") {
    feedback.value = { text: "", pending: false, action: null };
    deleteTarget.value = { id: action.sessionId, title: action.sessionId, pending: false, error: "" };
    return;
  }
  await runMemberOrSessionAction(action);
}

async function runMemberOrSessionAction(action: FeedbackAction): Promise<void> {
  const verbMap: Record<FeedbackAction["kind"], string> = {
    arch: "归档", del: "删除", restore: "恢复", rename: "重命名",
    bind: "绑定", add: "成员加入", leave: "退出", remove: "移除成员",
  };
  const verb = verbMap[action.kind];
  setFeedback(`${verb}处理中…`, true, action);
  let res;
  if (action.kind === "arch") res = await archiveChatSession(action.sessionId);
  else if (action.kind === "restore") res = await restoreChatSession(action.sessionId);
  else if (action.kind === "rename") res = await renameChatSession(action.sessionId, action.arg ?? "");
  else if (action.kind === "bind") res = await bindChatSessionProject(action.sessionId, action.arg ?? "");
  else if (action.kind === "add") res = await addChatSessionMember(action.sessionId, action.arg ?? "", action.role);
  else res = await removeChatSessionMember(action.sessionId, action.arg ?? "");
  if (res.ok) {
    setFeedback("", false, null);
    await reloadAll();
    if (action.kind === "rename") renameTarget.value = null;
    return;
  }
  setFeedback(`${verb}未生效：${res.message}`, true, action);
}

async function submitCreate(): Promise<void> {
  createForm.value.error = "";
  const projectId = buildProjectId(createForm.value.kind, createForm.value.ref);
  if (!projectId) {
    createForm.value.error = "请填写有效的业务项目编号（单据号 / 客户编号 / 任务 ID）";
    return;
  }
  createForm.value.pending = true;
  setFeedback("会话创建中…", true, null);
  const res = await createChatSession({ title: createForm.value.title, projectId });
  createForm.value.pending = false;
  if (!res.ok) {
    createForm.value.error = `创建未生效：${res.message}`;
    setFeedback("", false, null);
    return;
  }
  setFeedback("", false, null);
  createForm.value = { title: "", kind: createForm.value.kind, ref: "", pending: false, error: "" };
  await reloadAll();
  if (res.session) {
    selectedId.value = res.session.sessionId;
    detail.value = res.session;
    detailState.value = "ready";
    emit("open-session", res.session.sessionId);
  }
}

async function submitBind(): Promise<void> {
  if (!selectedId.value || !detail.value) return;
  const projectId = buildProjectId(bindForm.value.kind, bindForm.value.ref);
  if (!projectId) {
    setFeedback("绑定未生效：请填写有效的业务项目编号", true, { kind: "bind", sessionId: selectedId.value, arg: "" });
    return;
  }
  await runMemberOrSessionAction({ kind: "bind", sessionId: selectedId.value, arg: projectId });
}

async function submitAddMember(): Promise<void> {
  if (!selectedId.value || !addForm.value.employeeId) return;
  await runMemberOrSessionAction({
    kind: "add",
    sessionId: selectedId.value,
    arg: addForm.value.employeeId,
    role: addForm.value.role,
  });
  addForm.value = { employeeId: "", role: "member", pending: false };
}

async function runMemberAction(kind: "leave" | "remove", employeeId: string): Promise<void> {
  if (!selectedId.value) return;
  await runMemberOrSessionAction({ kind, sessionId: selectedId.value, arg: employeeId });
}

async function openRename(sessionId: string): Promise<void> {
  const entry = [...sessions.value, ...archivedSessions.value].find((s) => s.id === sessionId);
  renameTarget.value = sessionId;
  renameValue.value = entry?.title ?? "";
  await nextTick();
  renameInputEl.value?.focus();
}

async function submitRename(): Promise<void> {
  if (!renameTarget.value) return;
  await runMemberOrSessionAction({ kind: "rename", sessionId: renameTarget.value, arg: renameValue.value });
}

async function submitDelete(): Promise<void> {
  if (!deleteTarget.value) return;
  const target = deleteTarget.value;
  target.pending = true;
  target.error = "";
  const res = await deleteChatSession(target.id, { confirm: true });
  if (res.ok) {
    deleteTarget.value = null;
    await reloadAll();
    if (selectedId.value === target.id) {
      selectedId.value = null;
      detail.value = null;
      detailState.value = "loading";
    }
    return;
  }
  target.pending = false;
  target.error = `删除未生效：${res.message}`;
}

function askDelete(sessionId: string): void {
  const entry = [...sessions.value, ...archivedSessions.value].find((s) => s.id === sessionId);
  deleteTarget.value = { id: sessionId, title: entry?.title ?? sessionId, pending: false, error: "" };
}

onMounted(() => {
  void reloadAll();
});
</script>

<style scoped>
.sess-mgr { display: flex; flex-direction: column; gap: 4px; font-size: 12px; color: var(--text-secondary, #4b5563); }
.new-box { border: 1px solid var(--border-light, #e5e7eb); border-radius: 8px; background: var(--gray-0, #fff); padding: 4px 6px; }
.new-toggle, .arch-bar { display: flex; align-items: center; gap: 6px; border: 0; background: transparent; color: var(--text-primary, #111827); font-weight: 600; font-size: 12px; cursor: pointer; user-select: none; padding: 4px 2px; }
.new-toggle .arr, .arch-bar .arr { display: inline-block; transition: transform 0.15s ease; }
.new-toggle .arr.open, .arch-bar .arr.open { transform: rotate(90deg); }
.new-form { display: flex; flex-direction: column; gap: 6px; padding: 4px 2px 6px; }
.nf-row { display: flex; align-items: center; gap: 6px; }
.nf-row > span { flex-shrink: 0; color: var(--text-muted, #6b7280); }
.nf-row input[type="text"] { flex: 1; min-width: 0; border: 1px solid var(--border-normal, #d1d5db); border-radius: 6px; padding: 3px 6px; font-size: 12px; }
.nf-kind { flex-shrink: 0; border: 1px solid var(--border-normal, #d1d5db); border-radius: 6px; padding: 2px 4px; font-size: 12px; background: #fff; }
.nf-error { margin: 0; color: #b42318; background: #fdf2f2; border: 1px solid #fca5a5; border-radius: 6px; padding: 3px 6px; }
.nf-submit { align-self: flex-start; border: 1px solid var(--color-primary, #2563eb); color: var(--color-primary, #2563eb); background: #fff; border-radius: 6px; padding: 2px 10px; font-size: 12px; cursor: pointer; }
.nf-submit:disabled { opacity: 0.6; cursor: not-allowed; }
.sess-head { display: flex; align-items: center; justify-content: space-between; margin-top: 2px; }
.sess-head-title { font-weight: 600; color: var(--text-primary, #111827); }
.sess-reload { border: 1px solid var(--border-normal, #d1d5db); background: #fff; border-radius: 6px; padding: 2px 8px; font-size: 11px; cursor: pointer; }
.sess-pending { display: flex; align-items: center; justify-content: space-between; gap: 8px; border: 1px dashed var(--border-normal, #d1d5db); border-radius: 8px; padding: 6px 8px; margin: 4px 0; background: var(--bg-soft, #f9fafb); }
.sess-pending-text { margin: 0; display: flex; align-items: center; gap: 6px; flex-wrap: wrap; }
.pending-tag { color: #92400e; background: #fef3c7; border-radius: 4px; padding: 0 6px; font-size: 11px; flex-shrink: 0; }
.sess-pending-retry, .sess-feedback-retry { border: 1px solid var(--color-primary, #2563eb); color: var(--color-primary, #2563eb); background: #fff; border-radius: 6px; padding: 1px 8px; font-size: 11px; cursor: pointer; flex-shrink: 0; }
.sess-empty { margin: 4px 0; color: var(--text-muted, #6b7280); padding: 6px 8px; border: 1px dashed var(--border-normal, #d1d5db); border-radius: 8px; }
.sess-rows { list-style: none; margin: 4px 0; padding: 0; display: flex; flex-direction: column; gap: 2px; }
.sess-row { display: flex; align-items: center; gap: 6px; padding: 5px 6px; border-radius: 6px; cursor: pointer; }
.sess-row:hover { background: var(--bg-soft, #f3f4f6); }
.sess-row.on { background: var(--color-primary-bg, #eff6ff); }
.sess-row.live .sn::after { content: "· 当前"; color: var(--color-primary, #2563eb); font-size: 10px; margin-left: 4px; }
.sr-main { flex: 1; min-width: 0; display: flex; align-items: center; gap: 6px; }
.sr-main .sn { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--text-primary, #111827); }
.proj-chip { flex-shrink: 0; max-width: 120px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-size: 10px; color: #4338ca; background: #eef2ff; border-radius: 999px; padding: 1px 6px; }
.sr-meta { flex-shrink: 0; display: flex; align-items: center; gap: 4px; }
.mcnt { font-style: normal; color: var(--text-muted, #6b7280); font-size: 10px; }
.role-badge { font-style: normal; font-size: 10px; border-radius: 4px; padding: 0 4px; background: var(--bg-soft, #f3f4f6); color: var(--text-secondary, #4b5563); }
.role-badge[data-role="owner"] { color: #92400e; background: #fef3c7; }
.role-badge[data-role="admin"] { color: #4338ca; background: #eef2ff; }
.sr-actions { flex-shrink: 0; display: none; gap: 4px; }
.sess-row:hover .sr-actions, .sess-row.on .sr-actions { display: inline-flex; }
.sess-row.archd { color: var(--text-muted, #6b7280); cursor: default; }
.mini { border: 1px solid var(--border-normal, #d1d5db); background: #fff; border-radius: 6px; padding: 1px 6px; font-size: 11px; cursor: pointer; flex-shrink: 0; }
.mini:disabled { opacity: 0.5; cursor: not-allowed; }
.mini.out { color: #b42318; border-color: #fca5a5; }
.sess-feedback { display: flex; align-items: center; justify-content: space-between; gap: 8px; border-radius: 8px; padding: 5px 8px; margin: 4px 0; }
.sess-feedback.is-pending { background: #fffbeb; color: #92400e; border: 1px solid #fde68a; }
.sess-feedback.is-error { background: #fdf2f2; color: #b42318; border: 1px solid #fca5a5; }
.arch-body { padding: 2px 0 4px 10px; }
.detail { border: 1px solid var(--border-light, #e5e7eb); border-radius: 8px; padding: 6px 8px; margin-top: 4px; background: var(--gray-0, #fff); display: flex; flex-direction: column; gap: 6px; }
.d-state { margin: 4px 0; color: var(--text-muted, #6b7280); }
.d-head { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; }
.d-title { color: var(--text-primary, #111827); }
.d-label { display: block; color: var(--text-muted, #6b7280); font-size: 11px; margin-bottom: 2px; }
.d-bind, .m-add { display: flex; gap: 6px; flex-wrap: wrap; flex-direction: column; align-items: flex-start; }
.d-bind .nf-kind, .d-bind input[type="text"], .m-add select { border: 1px solid var(--border-normal, #d1d5db); border-radius: 6px; padding: 2px 4px; font-size: 12px; background: #fff; }
.d-bind input[type="text"] { flex: 1; min-width: 120px; }
.d-muted { color: #92400e; font-size: 11px; }
.m-rows { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; gap: 2px; width: 100%; }
.m-row { display: flex; align-items: center; gap: 6px; }
.m-name { flex: 1; min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; color: var(--text-primary, #111827); }
.m-joined { color: var(--text-muted, #6b7280); font-size: 10px; flex-shrink: 0; }
.rename-pop { position: absolute; z-index: 30; display: flex; gap: 4px; background: #fff; border: 1px solid var(--border-light, #e5e7eb); border-radius: 8px; box-shadow: 0 6px 18px rgba(0, 0, 0, 0.08); padding: 6px; margin-top: 4px; }
.rename-pop input[type="text"] { border: 1px solid var(--border-normal, #d1d5db); border-radius: 6px; padding: 3px 6px; font-size: 12px; width: 180px; }
.del-mask { position: fixed; inset: 0; z-index: 100; background: rgba(17, 24, 39, 0.4); display: flex; align-items: center; justify-content: center; }
.del-pop { width: 320px; background: #fff; border-radius: 10px; padding: 14px; box-shadow: 0 12px 40px rgba(0, 0, 0, 0.18); }
.del-title { margin: 0 0 6px; font-size: 14px; font-weight: 600; color: var(--text-primary, #111827); }
.del-desc { margin: 0 0 10px; font-size: 12px; color: var(--text-secondary, #4b5563); line-height: 1.6; }
.del-actions { display: flex; justify-content: flex-end; gap: 6px; }
</style>
