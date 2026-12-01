<template>
  <!-- 会话列表（WORKBENCH-AI-SESSION-ARCHIVE-WIRING-01：接入 AI 底座真实归档端点）
       数据全部来自 wb-chat-sessions 适配器；端点就绪前显示「暂不可用」+ 重试，
       绝不本地伪成功。每行按归档/删除/恢复/重命名状态渲染相应操作入口，
       所有操作走真实端点，失败如实呈现，不伪造成功。 -->
  <section class="sess-list" data-testid="chat-session-list" aria-label="会话列表">
    <header class="sess-head">
      <span class="sess-head-title">会话</span>
      <div class="sess-head-actions">
        <button
          type="button"
          class="sess-new"
          data-testid="chat-session-new"
          title="新对话（重置当前会话上下文，真实动作）"
          @click="emit('new-conversation')"
        >
          新对话
        </button>
        <button
          type="button"
          class="sess-reload"
          data-testid="chat-session-reload"
          :disabled="listLoading"
          title="重新拉取会话列表"
          @click="reloadLists"
        >
          {{ listLoading ? "加载中" : "刷新" }}
        </button>
      </div>
    </header>

    <!-- 历史会话区：来自 /api/admin/session-archive（默认排除软删） -->
    <div v-if="listState !== 'ready'" class="sess-pending" role="status" data-testid="chat-session-pending">
      <p class="sess-pending-text">
        <span class="pending-tag">暂不可用</span>
        {{ listMessage }}
      </p>
      <button
        type="button"
        class="sess-pending-retry"
        data-testid="chat-session-pending-retry"
        :disabled="listLoading"
        @click="reloadLists"
      >
        重试
      </button>
    </div>
    <ul v-else class="sess-rows">
      <li
        v-for="s in historySessions"
        :key="s.id"
        class="sess-row hist"
        :class="{ active: s.conversationId === conversationId || s.id === conversationId }"
        :aria-current="s.conversationId === conversationId || s.id === conversationId ? 'true' : undefined"
        data-testid="chat-session-history-row"
        role="button"
        tabindex="0"
        :title="`${s.title} · ${stateLabel(s.state)}`"
        @click="emit('open-conversation', s.conversationId || s.id)"
        @keydown.enter.prevent="emit('open-conversation', s.conversationId || s.id)"
      >
        <span class="sn">{{ s.title }}</span>
        <span class="sess-meta">
          {{ s.messageCount !== null ? `${s.messageCount} 条` : "" }}
          {{ s.timeLabel ? ` · ${s.timeLabel}` : "" }}
          <span class="state-badge" :class="`state-${s.state}`">{{ stateLabel(s.state) }}</span>
        </span>
        <button
          type="button"
          class="more-btn"
          data-testid="chat-session-history-more"
          title="更多操作"
          aria-label="更多操作"
          @click.stop="historyMenuOpen = s.id"
          @keydown.enter.prevent="historyMenuOpen = s.id"
        >
          ⋯
        </button>
        <div
          v-if="historyMenuOpen === s.id"
          class="sess-menu"
          data-testid="chat-session-history-menu"
        >
          <button
            v-if="s.state !== 'deleted'"
            type="button"
            class="mi"
            data-a="archive"
            @click="runAction('archive', s.id)"
          >
            {{ s.state === 'archived' ? '取消归档' : '归档' }}
          </button>
          <button
            type="button"
            class="mi"
            data-a="rename"
            @click="promptRename(s.id, s.title)"
          >
            重命名
          </button>
          <button
            type="button"
            class="mi out"
            data-a="delete"
            @click="runAction('delete', s.id)"
          >
            {{ s.state === 'deleted' ? '彻底删除' : '删除（可恢复）' }}
          </button>
          <button
            v-if="s.state === 'deleted'"
            type="button"
            class="mi"
            data-a="undelete"
            @click="runAction('undelete', s.id)"
          >
            恢复删除
          </button>
        </div>
      </li>
    </ul>

    <!-- 当前存活会话（真实：conversationId 来自 POST /api/chat done 事件回传） -->
    <div class="sess-rows">
      <div class="sess-row on" aria-current="true" data-testid="chat-session-current">
        <span class="sn">当前对话</span>
        <span class="sess-cid">
          {{ conversationId ? `会话 ${conversationId}` : "尚未获得服务端会话 ID" }}
        </span>
        <button
          type="button"
          class="more-btn"
          data-testid="chat-session-more"
          title="更多操作"
          aria-label="更多操作"
          @click.stop="menuOpen = menuOpen === 'current' ? null : 'current'"
        >
          ⋯
        </button>
        <div v-if="menuOpen === 'current'" class="sess-menu" data-testid="chat-session-menu">
          <button
            type="button"
            class="mi"
            data-a="archive"
            @click="runAction('archive', conversationId)"
          >
            {{ currentArchived ? '取消归档' : '归档' }}
          </button>
          <button
            type="button"
            class="mi"
            data-a="rename"
            @click="promptRename(conversationId, '')"
          >
            重命名
          </button>
          <button
            type="button"
            class="mi out"
            data-a="delete"
            @click="runAction('delete', conversationId)"
          >
            删除会话（可恢复）
          </button>
        </div>
      </div>
    </div>

    <!-- 动作结果回执：ok:false ⇒ 明说「未生效」+ 重试；ok:true 明示真实结果，不伪造 -->
    <div
      v-if="feedback.text"
      class="sess-feedback"
      :class="feedback.pending ? 'is-pending' : (feedback.ok ? 'is-ok' : 'is-error')"
      role="status"
      data-testid="chat-session-feedback"
    >
      <span>{{ feedback.text }}</span>
      <button
        v-if="feedback.action && !feedback.ok"
        type="button"
        class="sess-feedback-retry"
        data-testid="chat-session-action-retry"
        @click="runAction(feedback.action, feedback.sessionId)"
      >
        重试
      </button>
    </div>

    <!-- 归档区：来自 /api/admin/session-archive?archived=true -->
    <div
      class="arch-bar"
      data-testid="chat-arch-bar"
      role="button"
      tabindex="0"
      @click="archOpen = !archOpen"
      @keydown.enter="archOpen = !archOpen"
    >
      <span class="arr" :class="{ open: archOpen }">›</span>
      归档 · {{ archState === "ready" ? String(archivedSessions.length) : "暂不可用" }}
    </div>
    <div v-if="archOpen" class="arch-body" data-testid="chat-arch-body">
      <div v-if="archState !== 'ready'" class="sess-pending" role="status" data-testid="chat-arch-pending">
        <p class="sess-pending-text">
          <span class="pending-tag">暂不可用</span>
          {{ archMessage }}
        </p>
        <button
          type="button"
          class="sess-pending-retry"
          data-testid="chat-arch-pending-retry"
          :disabled="listLoading"
          @click="reloadLists"
        >
          重试
        </button>
      </div>
      <ul v-else class="sess-rows">
        <li
          v-for="s in archivedSessions"
          :key="s.id"
          class="sess-row archd"
          :class="{ active: s.conversationId === conversationId || s.id === conversationId }"
          :aria-current="s.conversationId === conversationId || s.id === conversationId ? 'true' : undefined"
          data-testid="chat-session-archive-row"
          role="button"
          tabindex="0"
          :title="`${s.title} · ${stateLabel(s.state)}`"
          @click="emit('open-conversation', s.conversationId || s.id)"
          @keydown.enter.prevent="emit('open-conversation', s.conversationId || s.id)"
        >
          <span class="sn">{{ s.title }}</span>
          <span class="sess-meta">
            {{ s.messageCount !== null ? `${s.messageCount} 条` : "" }}
            {{ s.timeLabel ? ` · ${s.timeLabel}` : "" }}
            <span class="state-badge" :class="`state-${s.state}`">{{ stateLabel(s.state) }}</span>
          </span>
          <button
            type="button"
            class="mi"
            data-a="restore"
            @click="runAction('restore', s.id)"
          >
            恢复
          </button>
          <button
            type="button"
            class="mi out"
            data-a="delete"
            @click="runAction('delete', s.id)"
          >
            {{ s.state === 'deleted' ? '彻底删除' : '删除（可恢复）' }}
          </button>
          <button
            v-if="s.state === 'deleted'"
            type="button"
            class="mi"
            data-a="undelete"
            @click="runAction('undelete', s.id)"
          >
            恢复删除
          </button>
        </li>
      </ul>
    </div>

    <!-- 已删除区：来自 /api/admin/session-archive?includeDeleted=1（软删可撤销，不物理删） -->
    <div
      class="arch-bar"
      data-testid="chat-del-bar"
      role="button"
      tabindex="0"
      @click="delOpen = !delOpen"
      @keydown.enter="delOpen = !delOpen"
    >
      <span class="arr" :class="{ open: delOpen }">›</span>
      已删除 · {{ delState === "ready" ? String(deletedSessions.length) : "暂不可用" }}
    </div>
    <div v-if="delOpen" class="arch-body" data-testid="chat-del-body">
      <div v-if="delState !== 'ready'" class="sess-pending" role="status" data-testid="chat-del-pending">
        <p class="sess-pending-text">
          <span class="pending-tag">暂不可用</span>
          {{ delMessage }}
        </p>
        <button
          type="button"
          class="sess-pending-retry"
          data-testid="chat-del-pending-retry"
          :disabled="listLoading"
          @click="reloadLists"
        >
          重试
        </button>
      </div>
      <ul v-else class="sess-rows">
        <li
          v-for="s in deletedSessions"
          :key="`del-${s.id}`"
          class="sess-row archd"
          data-testid="chat-session-deleted-row"
          role="button"
          tabindex="0"
          :title="`${s.title} · ${stateLabel(s.state)}`"
        >
          <span class="sn">{{ s.title }}</span>
          <span class="sess-meta">
            {{ s.messageCount !== null ? `${s.messageCount} 条` : "" }}
            {{ s.timeLabel ? ` · ${s.timeLabel}` : "" }}
            <span class="state-badge" :class="`state-${s.state}`">{{ stateLabel(s.state) }}</span>
          </span>
          <button
            type="button"
            class="mi"
            data-a="undelete"
            @click="runAction('undelete', s.id)"
          >
            恢复删除
          </button>
        </li>
      </ul>
    </div>
  </section>
</template>

<script setup lang="ts">
/**
 * 会话列表面板（WORKBENCH-AI-SESSION-ARCHIVE-WIRING-01）
 *
 * 数据全部来自 wb-chat-sessions 适配器 → AI 底座真实端点：
 *   - 列表：GET /api/admin/session-archive（默认排除软删，支持 archived/includeDeleted）
 *   - 归档：POST /api/admin/session-archive/:sessionId/archive
 *   - 恢复：POST /api/admin/session-archive/:sessionId/restore
 *   - 软删：DELETE /api/admin/session-archive/:sessionId
 *   - 恢复删除：POST /api/admin/session-archive/:sessionId/undelete
 *   - 重命名：PATCH /api/admin/session-archive/:sessionId {title}
 *
 * 诚实约束：结果只信适配器 ok 字段；ok:false 时明说「未生效」+ 原因，绝不改动本地
 * 行状态；任何情况下不出现成功口径冒充（端点未就绪前也不显示「已归档」等假标记）。
 * 「新对话」是真实动作（clearChat 重置上下文），由父级接线，不走本适配器的伪链。
 */
import { onMounted, ref } from "vue";
import {
  archiveChatSession,
  ChatSessionArchiveState,
  deleteChatSession,
  loadArchivedChatSessions,
  loadChatSessions,
  loadDeletedChatSessions,
  renameChatSession,
  restoreChatSession,
  type ChatSessionAction,
  type ChatSessionEntry,
  type ChatSessionMutationResult,
  type ChatSessionState,
  undeleteChatSession,
} from "../../shared/workbench/wb-chat-sessions";

const props = defineProps<{
  /** 当前真实会话 ID（POST /api/chat done 回传；未回传为 null，UI 如实显示） */
  conversationId?: string | null;
}>();

const emit = defineEmits<{
  (event: "new-conversation"): void;
  (event: "open-conversation", conversationId: string): void;
}>();

/** 当前会话是否已归档（用于当前行菜单显示） */
const currentArchived = ref(false);

const listState = ref<ChatSessionState>("loading");
const listMessage = ref("");
const historySessions = ref<ChatSessionEntry[]>([]);
const archState = ref<ChatSessionState>("loading");
const archMessage = ref("");
const archivedSessions = ref<ChatSessionEntry[]>([]);
const delState = ref<ChatSessionState>("loading");
const delMessage = ref("");
const deletedSessions = ref<ChatSessionEntry[]>([]);
const listLoading = ref(false);
const archOpen = ref(false);
const delOpen = ref(false);
const menuOpen = ref<string | null>(null);
const historyMenuOpen = ref<string | null>(null);
const feedback = ref<{
  text: string;
  pending: boolean;
  ok: boolean;
  action: ChatSessionAction | null;
  sessionId: string | null;
}>({
  text: "",
  pending: false,
  ok: false,
  action: null,
  sessionId: null,
});

async function reloadLists(): Promise<void> {
  listLoading.value = true;
  listState.value = "loading";
  archState.value = "loading";
  delState.value = "loading";
  const [list, archived, deleted] = await Promise.all([
    loadChatSessions(),
    loadArchivedChatSessions(),
    loadDeletedChatSessions(),
  ]);
  listState.value = list.state;
  listMessage.value = list.message;
  historySessions.value = list.sessions;
  archState.value = archived.state;
  archMessage.value = archived.message;
  archivedSessions.value = archived.sessions;
  delState.value = deleted.state;
  delMessage.value = deleted.message;
  deletedSessions.value = deleted.sessions;
  listLoading.value = false;
}

/** 状态标签文案 */
function stateLabel(state: ChatSessionArchiveState): string {
  if (state === "archived") return "已归档";
  if (state === "deleted") return "已删除";
  return "活跃";
}

/** 动作统一入口：结果只信适配器 ok 字段；ok:false 时明说「未生效」，绝不改动本地行状态 */
async function runAction(
  kind: ChatSessionAction,
  sessionId?: string | null,
  renameTitle?: string,
): Promise<void> {
  const targetId = sessionId || props.conversationId || "current";
  const call =
    kind === "archive"
      ? archiveChatSession(targetId)
      : kind === "restore"
        ? restoreChatSession(targetId)
        : kind === "delete"
          ? deleteChatSession(targetId)
          : kind === "undelete"
            ? undeleteChatSession(targetId)
            : renameChatSession(targetId, renameTitle ?? "");
  menuOpen.value = null;
  historyMenuOpen.value = null;
  feedback.value = {
    text: `${label(kind)}处理中…`,
    pending: true,
    ok: false,
    action: kind,
    sessionId: targetId,
  };
  const res = await call;
  const actionText = label(kind);
  const baseText = res.ok
    ? `${actionText}${res.changed ? "" : "（重复操作，未改变状态）"}`
    : `${actionText}未生效：${res.message}`;
  feedback.value = {
    text: baseText,
    pending: false,
    ok: res.ok,
    action: (res.ok ? res.action : kind) ?? null,
    sessionId: targetId,
  };
  if (res.ok) {
    void reloadLists();
  }
}

/** 动作名 → 中文 */
function label(kind: ChatSessionAction): string {
  const m: Record<ChatSessionAction, string> = {
    archive: "归档",
    restore: "恢复",
    delete: "删除",
    undelete: "恢复删除",
    rename: "重命名",
  };
  return m[kind];
}

/** 提示输入新标题后执行重命名 */
async function promptRename(sessionId: string | null | undefined, currentTitle: string): Promise<void> {
  const title = prompt(`请输入新会话标题（当前：${currentTitle || "（未命名）"}）`, currentTitle || "");
  if (title === null) return; // 用户取消
  await runAction("rename", sessionId, title.trim());
}

/** 当前会话归档态（用于当前行菜单） */
function setCurrentArchived(archived: boolean): void {
  currentArchived.value = archived;
}

onMounted(() => {
  void reloadLists();
});
</script>

<style scoped>
.sess-list {
  border: 1px solid var(--border-light, #e5e7eb);
  border-radius: 10px;
  background: var(--gray-0, #fff);
  padding: 8px 10px;
  font-size: 12px;
  color: var(--text-secondary, #4b5563);
}

.sess-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-bottom: 6px;
}

.sess-head-title {
  font-weight: 600;
  color: var(--text-primary, #111827);
}

.sess-head-actions {
  display: flex;
  gap: 6px;
}

.sess-new,
.sess-reload {
  border: 1px solid var(--border-normal, #d1d5db);
  background: #fff;
  border-radius: 6px;
  padding: 2px 8px;
  font-size: 11px;
  cursor: pointer;
}

.sess-new:hover {
  border-color: var(--color-primary, #2563eb);
  color: var(--color-primary, #2563eb);
}

.sess-pending {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  border: 1px dashed var(--border-normal, #d1d5db);
  border-radius: 8px;
  padding: 6px 8px;
  margin: 4px 0;
  background: var(--bg-soft, #f9fafb);
}

.sess-pending-text {
  margin: 0;
  display: flex;
  align-items: center;
  gap: 6px;
  flex-wrap: wrap;
}

.pending-tag {
  color: #92400e;
  background: #fef3c7;
  border-radius: 4px;
  padding: 0 6px;
  font-size: 11px;
  flex-shrink: 0;
}

.sess-pending-retry,
.sess-feedback-retry {
  border: 1px solid var(--color-primary, #2563eb);
  color: var(--color-primary, #2563eb);
  background: #fff;
  border-radius: 6px;
  padding: 1px 8px;
  font-size: 11px;
  cursor: pointer;
  flex-shrink: 0;
}

.sess-rows {
  list-style: none;
  margin: 4px 0;
  padding: 0;
}

.sess-row {
  position: relative;
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 5px 6px;
  border-radius: 6px;
}

.sess-row.on {
  background: var(--color-primary-bg, #eff6ff);
  color: var(--color-primary, #2563eb);
  box-shadow: inset 3px 0 0 var(--color-primary, #2563eb);
}
.sess-row.active {
  background: var(--color-primary-bg, #eff6ff);
  color: var(--color-primary, #2563eb);
  box-shadow: inset 3px 0 0 var(--color-primary, #2563eb);
}

.sess-row.hist {
  cursor: pointer;
}

.sess-row.hist:hover {
  background: var(--bg-soft, #f9fafb);
}

.sess-row .sn {
  flex-shrink: 0;
}

.sess-meta {
  flex: 1;
  font-size: 11px;
  color: var(--text-muted, #6b7280);
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  display: flex;
  align-items: center;
  gap: 6px;
}

.state-badge {
  font-size: 10px;
  font-weight: 600;
  padding: 1px 5px;
  border-radius: 3px;
  text-transform: uppercase;
  letter-spacing: 0.05em;
  white-space: nowrap;
}

.state-badge.state-active {
  background: #e5f7e5;
  color: #2f855a;
}

.state-badge.state-archived {
  background: #fdf3e5;
  color: #c05621;
}

.state-badge.state-deleted {
  background: #fdeaea;
  color: #c53030;
}

.more-btn {
  border: 0;
  background: transparent;
  cursor: pointer;
  font-size: 14px;
  line-height: 1;
  color: inherit;
  padding: 2px 6px;
  border-radius: 4px;
}

.more-btn:hover {
  background: rgba(0, 0, 0, 0.06);
}

.sess-menu {
  position: absolute;
  right: 6px;
  top: calc(100% + 2px);
  z-index: 12;
  background: #fff;
  border: 1px solid var(--border-light, #e5e7eb);
  border-radius: 8px;
  box-shadow: 0 6px 18px rgba(0, 0, 0, 0.08);
  min-width: 108px;
  padding: 4px;
}

.mi {
  display: block;
  width: 100%;
  text-align: left;
  border: 0;
  background: transparent;
  padding: 4px 8px;
  font-size: 12px;
  border-radius: 6px;
  cursor: pointer;
}

.mi:hover {
  background: var(--bg-soft, #f3f4f6);
}

.mi.out {
  color: #b42318;
}

.sess-row.archd {
  color: var(--text-muted, #6b7280);
}

.sess-row.archd .mi {
  width: auto;
  padding: 1px 8px;
  border: 1px solid var(--border-normal, #d1d5db);
  border-radius: 6px;
  font-size: 11px;
}

.sess-feedback {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  border-radius: 8px;
  padding: 5px 8px;
  margin: 4px 0;
}

.sess-feedback.is-pending {
  background: #fffbeb;
  color: #92400e;
  border: 1px solid #fde68a;
}

.sess-feedback.is-ok {
  background: #f0fdf4;
  color: #2f855a;
  border: 1px solid #bbf7d0;
}

.sess-feedback.is-error {
  background: #fdf2f2;
  color: #b42318;
  border: 1px solid #fca5a5;
}

.arch-bar {
  display: flex;
  align-items: center;
  gap: 6px;
  margin-top: 6px;
  padding: 4px 6px;
  border-top: 1px dashed var(--border-normal, #d1d5db);
  color: var(--text-muted, #6b7280);
  cursor: pointer;
  user-select: none;
}

.arch-bar .arr {
  display: inline-block;
  transition: transform 0.15s ease;
}

.arch-bar .arr.open {
  transform: rotate(90deg);
}

.arch-body {
  padding: 2px 0 4px 10px;
}
</style>
