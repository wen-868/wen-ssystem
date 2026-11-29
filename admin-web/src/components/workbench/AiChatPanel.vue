<template>
  <div class="acp" :class="{ 'has-fault': Boolean(faultMessage) }">
    <!-- AI 故障隔离：会话失败 / SSE 断开时给明确状态与一键回人工，不阻塞人工路由 -->
    <div v-if="faultMessage" class="acp-fault" role="alert" data-testid="ai-fault-banner">
      <p class="acp-fault-title">AI 会话不可用</p>
      <p class="acp-fault-desc">{{ faultMessage }}</p>
      <button type="button" class="acp-fault-btn" @click="emit('fallback')">
        切换人工操作台（业务页面不受影响）
      </button>
    </div>

    <div class="acp-body">
      <!-- 项目会话管理列（MS-WB-CONVERSATION-PROJECT-02）：
           归档/恢复/删除/重命名/项目绑定/成员加入退出，全部走 wb-chat-sessions 真实契约；
           点会话行（复用）⇒ 同一 sessionId 切换会话主面，归档消息与项目协同共用一个 ID。 -->
      <aside class="acp-sessions" data-testid="chat-session-pane">
        <AiSessionList
          :conversation-id="currentConversationId"
          @open-session="openProjectSession"
        />
      </aside>

      <AiSidePanel
        ref="panelRef"
        class="acp-main"
        :employee="employee"
        :employee-groups="employeeGroups"
        @status="handleStatus"
        @conversation="onConversation"
        @employee-change="emit('employee-change', $event)"
        @open-form="emit('open-form', $event)"
      />
    </div>
  </div>
</template>

<script setup lang="ts">
import { defineAsyncComponent, ref, watch } from "vue";
import type { AiNativeFormAction } from "../../shared/workbench/ai-form-bridge";
import type { ActiveAiEmployee, DirectoryGroup } from "../../shared/workbench/agent-directory";

defineProps<{
  employee?: ActiveAiEmployee | null;
  employeeGroups?: readonly DirectoryGroup[];
}>();

const emit = defineEmits<{
  (event: "status", payload: { state: "idle" | "streaming" | "error"; message?: string }): void;
  (event: "conversation", conversationId: string): void;
  (event: "employee-change", employeeUid: string): void;
  (event: "fallback"): void;
  (event: "open-form", action: AiNativeFormAction): void;
}>();

// 复用现有真实 AI 对话面板（SSE + 确认/撤销端点），不新建对话实现。
const AiSidePanel = defineAsyncComponent(() => import("../AiChat/AiSidePanel.vue"));
const AiSessionList = defineAsyncComponent(() => import("../AiChat/AiSessionList.vue"));
type PanelExposed = {
  sendText?: (text: string) => void;
  clearChat?: () => void;
  loadConversation?: (conversationId: string, options?: { silentEmpty?: boolean }) => void;
  getConversationId?: () => string | null;
};

const panelRef = ref<PanelExposed | null>(null);
/** 面板为异步加载：未就绪时先入队，挂载后按原顺序交给同一会话（不丢上下文） */
const pendingCommands = ref<string[]>([]);
/** 故障文案：本地仅承载“会话失败/断开”的真实错误信息，不做自动重试 */
const faultMessage = ref("");
/** 会话主面当前真实会话 ID（POST /api/chat done / 项目会话复用切换，两个来源同一字段） */
const currentConversationId = ref<string | null>(null);

watch(panelRef, (panel) => {
  if (!panel) return;
  const queued = pendingCommands.value;
  pendingCommands.value = [];
  for (const text of queued) panel.sendText?.(text);
});

function handleStatus(payload: {
  state: "idle" | "streaming" | "error";
  message?: string;
}): void {
  if (payload.state === "error") {
    faultMessage.value = payload.message || "会话连接中断";
  } else {
    faultMessage.value = "";
  }
  emit("status", payload);
}

function onConversation(conversationId: string): void {
  if (conversationId) currentConversationId.value = conversationId;
  emit("conversation", conversationId);
}

/** 供 AI 信息流快捷指令 / 页面代办调用：走同一套真实发送逻辑（POST /api/chat） */
function sendQuickCommand(text: string): void {
  if (panelRef.value?.sendText) {
    panelRef.value.sendText(text);
    return;
  }
  pendingCommands.value = [...pendingCommands.value, text];
}

/** 新对话：清空本地会话上下文（底座无独立新建会话端点），下一条消息即重开服务端会话 */
function newConversation(): void {
  panelRef.value?.clearChat?.();
}

/** 复用项目会话：归档缺失（新会话）按空会话恢复，不弹「AI 会话不可用」红条 */
function openProjectSession(conversationId: string): void {
  currentConversationId.value = conversationId;
  panelRef.value?.loadConversation?.(conversationId, { silentEmpty: true });
}

/** 兼容旧调用方（WorkbenchShell.openAiConversation） */
function loadConversation(conversationId: string): void {
  openProjectSession(conversationId);
}

defineExpose({ sendQuickCommand, newConversation, loadConversation, openProjectSession });
</script>

<style scoped>
.acp {
  width: 360px;
  flex-shrink: 0;
  height: 100%;
  min-height: 0;
  display: flex;
  flex-direction: column;
}

.acp-fault {
  flex-shrink: 0;
  padding: 10px 14px;
  border-bottom: 1px solid #f0c2c2;
  background: #fdf2f2;
}

.acp-fault-title {
  margin: 0 0 4px;
  font-size: 13px;
  font-weight: 600;
  color: #b42318;
}

.acp-fault-desc {
  margin: 0 0 8px;
  font-size: 12px;
  line-height: 1.5;
  color: #7a271a;
  word-break: break-all;
}

.acp-fault-btn {
  padding: 4px 10px;
  border: 1px solid #b42318;
  border-radius: 6px;
  background: #fff;
  font-size: 12px;
  color: #b42318;
  cursor: pointer;
}

.acp-fault-btn:hover {
  background: #b42318;
  color: #fff;
}

/* 会话管理列 + 会话主面：左右两栏，窄容器降级为上下两段（见 390px 断言纪律） */
.acp-body {
  flex: 1;
  min-height: 0;
  display: flex;
  align-items: stretch;
  gap: 0;
}

.acp-sessions {
  width: 300px;
  flex-shrink: 0;
  min-height: 0;
  overflow-y: auto;
  padding: 8px;
  border-right: 1px solid var(--border-light, #e5e7eb);
  background: var(--gray-0, #fff);
  position: relative;
}

.acp-main {
  flex: 1;
  min-width: 0;
}

/* AiSidePanel 原为 MainLayout 的 grid 第 3 列整栏（min-height:100vh），
   嵌入 AI 模式的行内 flex 布局需覆盖定位与高度，不改其内部实现。 */
.acp :deep(.ai-side-panel) {
  grid-column: auto;
  grid-row: auto;
  width: 100%;
  min-width: 0;
  min-height: 0;
  height: 100%;
  flex: 1;
  border-left: 0;
}

@media (max-width: 900px) {
  .acp-body {
    flex-direction: column;
  }
  .acp-sessions {
    width: 100%;
    max-height: 40%;
    border-right: 0;
    border-bottom: 1px solid var(--border-light, #e5e7eb);
  }
}
</style>
