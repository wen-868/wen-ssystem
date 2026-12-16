<template>
    <view
        class="ai-chat-page"
        @tap="onPageTap"
        @touchstart="onTouchStart"
        @touchend="onTouchEnd"
    >
        <!-- 顶部：沉浸式悬浮操作栏（隐藏导航栏） -->
        <view class="ai-top-bar">
            <view class="ai-top-icon" @tap="openConversationPanel">
                <text class="ai-top-icon-text">☰</text>
            </view>
            <view class="ai-top-info">
                <text class="ai-top-title">AI<text class="ai-top-dot">·</text>{{ serviceMode ? '客服助手' : '实时对话' }}</text>
            </view>
            <view class="ai-close-btn" @tap="closeAi">
                <text class="ai-close-icon">✕</text>
            </view>
        </view>

        <!-- 消息列表 -->
        <scroll-view
            class="chat-body"
            scroll-y
            :scroll-into-view="scrollIntoView"
            :scroll-with-animation="true"
        >
            <view class="chat-list" :style="chatListStyle">
                <!-- 欢迎语 + 快捷示例 -->
                <view v-if="messages.length === 0" class="msg-row msg-row--ai">
                    <view class="avatar avatar--ai">AI</view>
                    <view class="bubble-wrap">
                        <view class="bubble bubble--ai">
                            <text class="bubble-text">{{ welcomeText }}</text>
                        </view>
                        <view class="welcome-tips">
                            <view class="tip-chip" v-for="tip in welcomeTips" :key="tip" @tap="quickSend(tip)">
                                <text class="tip-chip-text">{{ tip }}</text>
                            </view>
                        </view>
                    </view>
                </view>

                <!-- 对话消息 -->
                <view v-for="msg in messages" :key="msg.id" :id="'msg-' + msg.id">
                    <!-- 用户消息 -->
                    <view v-if="msg.role === 'user'" class="msg-row msg-row--user">
                        <view class="bubble bubble--user">
                            <text class="bubble-text bubble-text--user">{{ msg.content }}</text>
                        </view>
                    </view>

                    <!-- AI 消息 -->
                    <view v-else class="msg-row msg-row--ai">
                        <view class="avatar avatar--ai">AI</view>
                        <view class="bubble-wrap">
                            <view class="bubble bubble--ai">
                                <text class="bubble-text">{{ msg.content }}</text>
                                <view v-if="msg.streaming && !msg.content" class="typing">
                                    <view class="typing-dot" v-for="n in 3" :key="n"></view>
                                </view>
                                <view v-if="msg.streaming" class="ai-stop-btn" @tap="stopGeneration"><text class="ai-stop-btn-text">■ 停止生成</text></view>
                                <view
                                    v-if="!msg.streaming && msg.content && !msg.preview"
                                    class="ai-speak-btn"
                                    @tap="speakText(msg.content)"
                                >
                                    <text class="ai-speak-btn-text">🔊 播报</text>
                                </view>
                            </view>

                            <view
                                v-if="!msg.streaming && msg.toolSuccess === false && msg.toolMessage"
                                class="ai-retry-btn"
                                @tap="retryAiMessage(msg)"
                            >
                                <text class="ai-retry-btn-text">重试</text>
                            </view>

                            <!-- 工具调用状态 -->
                            <view v-if="msg.currentTool" class="tool-tag">
                                <view class="tool-tag-spin"></view>
                                <text class="tool-tag-text">正在调用工具：{{ msg.currentTool }}</text>
                            </view>

                            <!-- 工具执行结果摘要（只读工具或执行完成反馈） -->
                            <view
                                v-if="msg.toolMessage"
                                class="tool-result"
                                :class="msg.toolSuccess ? 'tool-result--ok' : 'tool-result--fail'"
                            >
                                <text class="tool-result-text">{{ msg.toolMessage }}</text>
                            </view>

                            <!-- 写操作预览卡片（确认/取消） -->
                            <view v-if="msg.preview" class="preview-card">
                                <view class="preview-header">
                                    <view class="preview-operation-tag">待确认</view>
                                    <text class="preview-operation">{{ msg.preview.operation }}</text>
                                </view>
                                <view class="preview-summary">
                                    <text class="preview-summary-text">{{ msg.preview.summary }}</text>
                                </view>
                                <view v-if="msg.preview.details" class="preview-details">
                                    <template v-for="(value, key) in msg.preview.details" :key="key">
                                        <view v-if="!Array.isArray(value)" class="detail-row">
                                            <text class="detail-key">{{ formatDetailKey(key) }}</text>
                                            <text class="detail-value">{{ formatDetailValue(value) }}</text>
                                        </view>
                                        <view v-else-if="value.length > 0" class="detail-list">
                                            <view class="detail-list-title">{{ formatDetailKey(key) }}</view>
                                            <view
                                                class="detail-list-item"
                                                v-for="(item, idx) in value"
                                                :key="idx"
                                            >
                                                <text class="detail-list-item-text">{{ formatDetailItem(item) }}</text>
                                            </view>
                                        </view>
                                    </template>
                                </view>
                                <view class="preview-actions">
                                    <button
                                        class="preview-btn preview-btn--cancel"
                                        :disabled="msg.pending"
                                        @tap="handleCancel(msg)"
                                    >
                                        取消
                                    </button>
                                    <button
                                        class="preview-btn preview-btn--confirm"
                                        :disabled="msg.pending"
                                        @tap="handleConfirm(msg)"
                                    >
                                        {{ msg.pending ? '处理中…' : '确认执行' }}
                                    </button>
                                </view>
                            </view>
                        </view>
                    </view>
                </view>
            </view>
        </scroll-view>

        <!-- 底部输入栏（PC 端结构：两行输入在上，操作行在下） -->
        <view class="chat-footer" :style="footerBottomStyle">
            <view v-if="attachmentImage" class="attach-preview">
                <image class="attach-preview-img" :src="attachmentImage" mode="aspectFill" />
                <view class="attach-preview-remove" @tap="removeAttachmentImage">
                    <text class="attach-preview-remove-text">✕</text>
                </view>
            </view>
            <view
                class="chat-input-box"
                :class="{ 'chat-input-box--expanded': isInputExpanded }"
                @longpress="onInputBoxLongPress"
            >
                <view class="camera-btn" @tap.stop="toggleAttachMenu">
                    <image class="camera-plus-icon" src="/static/icons/ic/plus.svg" mode="aspectFit" />
                </view>
                <textarea
                    class="chat-input"
                    :style="{ height: inputHeightPx + 'px' }"
                    v-model="inputText"
                    :placeholder="inputPlaceholder"
                    placeholder-class="chat-input-placeholder"
                    :auto-height="false"
                    :adjust-position="false"
                    :maxlength="1000"
                    :disabled="sending"
                    confirm-type="send"
                    @focus="inputFocused = true"
                    @blur="inputFocused = false"
                    @linechange="onLineChange"
                    @confirm="sendMessage"
                    @keyboardheightchange="onKeyboardHeightChange"
                ></textarea>
                <view v-if="showAttachMenu" class="attach-menu" @tap.stop>
                    <view class="attach-menu-item" @tap="pickCamera">
                        <image class="attach-menu-icon" src="/static/icons/ic/camera.svg" mode="aspectFit" />
                        <text class="attach-menu-text">拍照</text>
                    </view>
                    <view class="attach-menu-item" @tap="pickAlbum">
                        <image class="attach-menu-icon" src="/static/icons/ic/image-blue.svg" mode="aspectFit" />
                        <text class="attach-menu-text">照片</text>
                    </view>
                    <view class="attach-menu-item" @tap="pickFile">
                        <image class="attach-menu-icon" src="/static/icons/ic/file.svg" mode="aspectFit" />
                        <text class="attach-menu-text">文件</text>
                    </view>
                </view>
                <view
                    class="voice-send-btn"
                    :class="{
                        'voice-send-btn--voice': !inputText.trim(),
                        'voice-send-btn--recording': recording,
                        'voice-send-btn--disabled': sending && !inputText.trim()
                    }"
                    @tap="onVoiceOrSend"
                >
                    <image
                        v-if="!inputText.trim()"
                        class="voice-send-btn-img"
                        src="/static/icons/ic/mic.svg"
                        mode="aspectFit"
                    />
                    <image v-else class="voice-send-btn-img" src="/static/icons/ic/send.svg" mode="aspectFit" />
                </view>
            </view>
            <view v-if="recording" class="recording-hint">
                <view class="recording-dot"></view>
                <text class="recording-hint-text">录音中 {{ recordingTime }}s，再点一次结束</text>
            </view>
        </view>

        <!-- 多对话选择弹窗（左侧抽屉：会话管理） -->
        <view v-if="showConversationPanel" class="conv-mask" @tap="showConversationPanel = false">
            <view class="conv-panel">
                <view class="conv-panel-head">
                    <view class="conv-head-text">
                        <text class="conv-panel-title">AI 对话</text>
                        <text class="conv-panel-sub">{{ conversations.length }} 个会话</text>
                    </view>
                </view>

                <view class="conv-new-btn" @tap="newConversation">
                    <text class="conv-new-icon">＋</text>
                    <text class="conv-new-text">新建对话</text>
                </view>

                <scroll-view class="conv-list" scroll-y>
                    <view v-if="conversations.length" class="conv-list-label">最近对话</view>
                    <view
                        v-for="c in conversations"
                        :key="c.id"
                        class="conv-item"
                        :class="{ 'conv-item--active': c.id === activeConvoId }"
                        @tap="switchConversation(c.id)"
                    >
                        <view class="conv-item-mark"></view>
                        <view class="conv-item-body">
                            <view class="conv-item-top">
                                <text class="conv-item-title">{{ c.title }}</text>
                                <text class="conv-item-time">{{ formatTime(c.updatedAt) }}</text>
                            </view>
                            <text class="conv-item-preview">{{ conversationPreview(c) }}</text>
                        </view>
                    </view>
                </scroll-view>

                <view class="conv-panel-foot">
                    <view class="conv-foot-dot"></view>
                    <text class="conv-foot-text">会话记录仅保存在当前设备</text>
                </view>
            </view>
        </view>
        <app-tab-bar v-show="keyboardHeight === 0" :current="'ai'" />
    </view>
</template>

<script setup lang="ts">
import { ref, reactive, computed, onUnmounted } from 'vue'
import { onLoad, onShow } from '@dcloudio/uni-app'
import {
  aiApi,
  resolveAiModelSelection,
  type AiModelOption,
  type AiToolPreview,
  type AiChatToolResultEvent,
  type AiChatParams,
  type AiChatControls
} from '@/api/modules/ai'
import { voiceTts } from '@/api/modules/ai'
import AppTabBar from '@/components/app-tab-bar.vue'

/** 对话消息 */
interface ChatMessage {
  id: number
  role: 'user' | 'ai'
  content: string
  /** 是否正在流式接收 */
  streaming?: boolean
  /** 当前正在调用的工具名 */
  currentTool?: string
  /** 工具执行结果摘要（只读工具/执行完成反馈） */
  toolMessage?: string
  toolSuccess?: boolean
  /** 写操作预览卡片数据 */
  preview?: AiToolPreview | null
  /** 待确认记录 ID */
  confirmationId?: string
  /** 确认/取消请求进行中 */
  pending?: boolean
}

const messages = ref<ChatMessage[]>([])
/** 客服场景（从「我的 → 客服帮助」进入时使用客服欢迎语与问题示例） */
const serviceMode = ref(false)
const welcomeText = computed(() =>
  serviceMode.value
    ? '你好！我是智享全链 AI 客服，可以帮你处理开单、打印、库存、账号和功能使用问题。请直接描述遇到的情况。'
    : '你好！我是你的 AI 经营助手 ✨ 你可以问我任何经营相关的问题，比如库存分析、销售预测、利润优化等。'
)
const inputPlaceholder = computed(() => (serviceMode.value ? '描述你遇到的问题...' : '输入你的问题...'))
const inputText = ref('')
/** 附件菜单（拍照 / 照片 / 文件）展开态 */
const showAttachMenu = ref(false)
/** 输入框聚焦态：点击输入即展开为两行，失焦且无内容时收回单行 */
const inputFocused = ref(false)
/** 输入区行高（与 .chat-input 的 line-height: 40rpx 一致） */
const INPUT_LINE_HEIGHT_PX = uni.upx2px(40)
/** 文本域当前行数：由 textarea 的 linechange 事件实时上报 */
const inputLineCount = ref(1)
const INPUT_MAX_LINES = 6
/** 展开态：聚焦或已有文字时，输入区占整栏、图标行落到底部；否则收成单行 */
const isInputExpanded = computed(() => inputFocused.value || !!inputText.value.trim())
/** 文字区行数：无文字 1 行；展开时为「1 行文字 + 1 行图标」；文字越多行数越多，最多 6 行 */
const inputHeightPx = computed(() => {
  // 无文字时不沿用上一次的行数，保证失焦后能收回一行
  const contentLines = inputText.value.trim() ? inputLineCount.value : 1
  const lines = Math.min(INPUT_MAX_LINES, Math.max(1, contentLines))
  return Math.round(lines * INPUT_LINE_HEIGHT_PX)
})
function onLineChange(e: any) {
  const count = Number(e?.detail?.lineCount)
  if (Number.isFinite(count) && count > 0) inputLineCount.value = count
}
const sending = ref(false)
const conversationId = ref('')
/** 待发送图片（base64/dataURL，后端视觉模型识别） */
const attachmentImage = ref('')
/** 语音模式：开启后 AI 回复自动语音播报 */
const voiceMode = ref(false)
const models = ref<AiModelOption[]>([])
const selectedModel = ref('')
let messageSeq = 0
// ====================== 按端的中止状态（QODER-25） ======================
// AbortController 是 Web 平台 API，本项目里只有 H5 的 fetch 流真正消费它的 signal；
// 小程序 / App 走 uni.request，可中止的是它返回的 RequestTask。原先无条件
// `new AbortController()` 会让这两端持有一个永不生效的控制器 —— UI 显示「已停止」
// 而请求仍在跑。现按端各存各的，条件编译即真实平台边界。
// #ifdef H5
/** H5：fetch 流式请求的中止控制器（仅本端 fetch 支持 signal） */
let abortController: AbortController | null = null
// #endif
// #ifndef H5
/** 小程序 / App：uni.request 的 RequestTask 取消入口；null 表示本端确实无法中止 */
let cancelLegacyRequest: (() => void) | null | undefined = undefined
// #endif
/** 本次流是否由用户点「停止生成」中止（用于给出确定的收尾文案） */
let stoppedByUser = false

// ====================== 多会话（本地会话管理，跨端仅本机） ======================
interface LocalConversation {
  id: number
  title: string
  messages: ChatMessage[]
  serverConversationId: string
  updatedAt: number
}
const conversations = ref<LocalConversation[]>([])
const activeConvoId = ref<number | null>(null)
const showConversationPanel = ref(false)
let convoSeq = 0

function snapshotActiveConversation() {
  const idx = conversations.value.findIndex((c) => c.id === activeConvoId.value)
  if (idx >= 0) {
    const c = conversations.value[idx]
    c.messages = [...messages.value]
    c.serverConversationId = conversationId.value
    const firstUser = messages.value.find((m) => m.role === 'user')
    if (firstUser) c.title = firstUser.content.slice(0, 20)
    c.updatedAt = Date.now()
  }
}

/** 本地会话持久化上限：防止无限增长撑爆 Storage（uni 各端 Storage 上限不一，H5 约 5MB） */
const MAX_PERSIST_CONVERSATIONS = 50
const MAX_PERSIST_MESSAGES = 100

// 本地会话写入失败只提示一次：persistConversations 在每次消息更新都会被调用，
// 若不去重会在存储写满时刷屏（QODER-21 no-empty 处置）。
let persistWarned = false

function persistConversations() {
  try {
    const trimmed = [...conversations.value]
      .sort((a, b) => b.updatedAt - a.updatedAt)
      .slice(0, MAX_PERSIST_CONVERSATIONS)
      .map((c) => ({ ...c, messages: c.messages.slice(-MAX_PERSIST_MESSAGES) }))
    uni.setStorageSync('ai_conversations', trimmed)
  } catch {
    // 吞异常 = 用户以为历史已保存但实际在丢数据；改为回写状态并显式提示（每次进页面最多一次）。
    if (!persistWarned) {
      persistWarned = true
      uni.showToast({ title: '本地会话保存失败，历史记录可能无法保留', icon: 'none' })
    }
  }
}

function loadConversations() {
  let saved: LocalConversation[] = []
  try {
    const s = uni.getStorageSync('ai_conversations')
    if (Array.isArray(s) && s.length) saved = s
  } catch {
    // 读取失败原先静默回落成空列表，用户会以为会话被清空；改为显式提示本次按新会话开始。
    uni.showToast({ title: '本地会话读取失败，本次按新会话开始', icon: 'none' })
  }
  if (saved.length) {
    conversations.value = saved
    convoSeq = saved.reduce((m, c) => Math.max(m, c.id), 0)
    const active = saved[0]
    activeConvoId.value = active.id
    messages.value = (active.messages || []) as ChatMessage[]
    conversationId.value = active.serverConversationId || ''
  } else {
    convoSeq += 1
    const fresh: LocalConversation = {
      id: convoSeq,
      title: '新对话',
      messages: [],
      serverConversationId: '',
      updatedAt: Date.now()
    }
    conversations.value = [fresh]
    activeConvoId.value = fresh.id
  }
}

function openConversationPanel() {
  snapshotActiveConversation()
  persistConversations()
  showConversationPanel.value = true
}

function switchConversation(id: number) {
  if (id === activeConvoId.value) {
    showConversationPanel.value = false
    return
  }
  snapshotActiveConversation()
  persistConversations()
  const target = conversations.value.find((c) => c.id === id)
  if (target) {
    activeConvoId.value = target.id
    messages.value = [...(target.messages || [])]
    conversationId.value = target.serverConversationId || ''
  }
  showConversationPanel.value = false
}

function newConversation() {
  snapshotActiveConversation()
  persistConversations()
  convoSeq += 1
  const fresh: LocalConversation = {
    id: convoSeq,
    title: '新对话',
    messages: [],
    serverConversationId: '',
    updatedAt: Date.now()
  }
  conversations.value = [fresh, ...conversations.value]
  activeConvoId.value = fresh.id
  messages.value = []
  conversationId.value = ''
  inputText.value = ''
  showConversationPanel.value = false
}

function formatTime(ts: number) {
  if (!ts) return ''
  const d = new Date(ts)
  const p = (n: number) => String(n).padStart(2, '0')
  return `${d.getMonth() + 1}-${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}`
}

/** 会话列表摘要：取最后一条有内容的消息，压缩空白后截断 */
function conversationPreview(c: LocalConversation) {
  const list = c.messages || []
  for (let i = list.length - 1; i >= 0; i -= 1) {
    const text = String(list[i]?.content || '').replace(/\s+/g, ' ').trim()
    if (text) return text.length > 42 ? `${text.slice(0, 42)}…` : text
  }
  return '暂无消息，点击开始对话'
}

function closeAi() {
  snapshotActiveConversation()
  persistConversations()
  const pages = getCurrentPages()
  if (pages.length > 1) {
    uni.navigateBack()
  } else {
    uni.switchTab({ url: '/pages/home/home' })
  }
}

/** 输入区：文本非空 → 发送；为空 → 语音识别 */
function onVoiceOrSend() {
  if (inputText.value.trim()) {
    sendMessage()
  } else {
    toggleRecording()
  }
}

/** 拍照/相册：选择图片 → 转 base64 dataURL → 随消息发送给后端视觉模型 */
function fileToDataUrl(filePath: string): Promise<string> {
  return new Promise((resolve, reject) => {
    // 三端各走各的读取 API（QODER-25：原实现用 #ifndef H5 把 App 一并归进小程序分支，
    // 但 uni.getFileSystemManager 是小程序专属，App 端 undefined → 附件读取直接抛 TypeError）。
    const onFail = () => reject(new Error('读取图片失败'))
    // #ifdef H5
    fetch(filePath)
      .then((r) => r.blob())
      .then((blob) => {
        const fr = new FileReader()
        fr.onload = () => resolve(String(fr.result || ''))
        fr.onerror = onFail
        fr.readAsDataURL(blob)
      })
      .catch(onFail)
    // #endif
    // #ifdef MP-WEIXIN
    // 小程序：FileSystemManager 读临时文件为 base64
    const fs = uni.getFileSystemManager()
    fs.readFile({
      filePath,
      encoding: 'base64',
      success: (res: any) => resolve(`data:image/jpeg;base64,${res.data}`),
      fail: onFail
    })
    // #endif
    // #ifdef APP-PLUS
    // App：plus.io 把 uni.chooseImage 的临时路径解析为文件对象再读成 dataURL；
    // 本分支不得出现 uni.getFileSystemManager / wx.env（那两者是小程序专属 API）
    ;(() => {
      // plus.io.FileReader 的事件对象上 result 挂在 target 上，官方类型未覆盖该形状 ⇒ 取 any
      const readAsDataUrl = (source: any) => {
        const reader: any = new plus.io.FileReader()
        reader.onloadend = (e: any) => {
          const url = String(e?.target?.result || '')
          if (url) resolve(url)
          else onFail()
        }
        reader.onerror = onFail
        reader.readAsDataURL(source)
      }
      // resolveLocalFileSystemURL 失败时兜底：部分机型 tempFilePath 已是可直读路径
      const failToNative = () => readAsDataUrl(filePath)
      plus.io.resolveLocalFileSystemURL(
        filePath,
        (entry: any) => {
          entry.file(
            (file: any) => readAsDataUrl(file),
            failToNative
          )
        },
        failToNative
      )
    })()
    // #endif
  })
}

/** 页面空白点击：收起附件菜单（菜单与 + 按钮自身已阻止冒泡） */
function onPageTap() {
  if (showAttachMenu.value) showAttachMenu.value = false
}

/**
 * 单行态下长按整个输入工作区：激活语音输入（微信式长按转语音；结束由下方录音按钮控制）。
 * 展开态不拦截长按，保留文本选中/复制等原生行为；图标自身有点击处理，也不误触发。
 */
function onInputBoxLongPress() {
  if (isInputExpanded.value) return
  if (recording.value || sending.value) return
  uni.showToast({ title: '松开后点下方按钮结束录音', icon: 'none' })
  startRecording()
}

function toggleAttachMenu() {
  if (sending.value) return
  showAttachMenu.value = !showAttachMenu.value
}

function pickCamera() {
  chooseImageBySource('camera')
  showAttachMenu.value = false
}

function pickAlbum() {
  chooseImageBySource('album')
  showAttachMenu.value = false
}

function pickFile() {
  chooseFileForAi()
  showAttachMenu.value = false
}

/** H5 直接触发原生文件选择：避免异步 API 包装导致移动端/应用内浏览器丢失用户手势而不弹选择器 */
function readH5FileAsDataUrl(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader()
    reader.onload = () => resolve(String(reader.result || ''))
    reader.onerror = () => reject(new Error('读取失败'))
    reader.readAsDataURL(file)
  })
}

function openH5FilePicker(options: { accept?: string; capture?: boolean; onFile: (file: File) => void }) {
  if (typeof document === 'undefined') return
  const input = document.createElement('input')
  input.type = 'file'
  input.style.position = 'fixed'
  input.style.left = '-9999px'
  input.style.opacity = '0'
  if (options.accept) input.accept = options.accept
  if (options.capture && /Android|iPhone|iPad|iPod|Mobile/i.test(navigator.userAgent || '')) {
    input.setAttribute('capture', 'environment')
  }
  const cleanup = () => {
    try { input.remove() } catch { /* 已移除 */ }
  }
  input.addEventListener('change', () => {
    const file = input.files && input.files[0]
    cleanup()
    if (file) options.onFile(file)
  }, { once: true })
  input.addEventListener('cancel', cleanup, { once: true })
  document.body.appendChild(input)
  input.click()
}

/** 拍照 / 相册：选择图片 → 转 base64 dataURL → 随消息发送给后端视觉模型 */
function chooseImageBySource(source: 'camera' | 'album') {
  // #ifdef H5
  openH5FilePicker({
    accept: 'image/*',
    capture: source === 'camera',
    onFile: (file) => {
      readH5FileAsDataUrl(file)
        .then((durl) => {
          attachmentImage.value = durl
          uni.showToast({ title: '已添加图片', icon: 'none' })
        })
        .catch(() => uni.showToast({ title: '图片读取失败', icon: 'none' }))
    },
  })
  // #endif
  // #ifndef H5
  uni.chooseImage({
    count: 1,
    sourceType: [source],
    sizeType: ['compressed'],
    success: (res: any) => {
      const p = res.tempFilePaths && res.tempFilePaths[0]
      if (!p) return
      fileToDataUrl(p)
        .then((durl) => {
          attachmentImage.value = durl
          uni.showToast({ title: '已添加图片', icon: 'none' })
        })
        .catch(() => uni.showToast({ title: '图片读取失败', icon: 'none' }))
    },
    fail: () => {}
  })
  // #endif
}

/**
 * 文件选择：AI 对话接口目前只接受 image 字段（图片附件），
 * 因此这里只接收图片文件；其它类型明确提示，不伪造发送。
 */
function chooseFileForAi() {
  const onPicked = (path: string, name: string, mime: string) => {
    const isImage = /^image\//.test(mime) || /\.(png|jpe?g|gif|webp|bmp)$/i.test(name)
    if (!isImage) {
      uni.showToast({ title: 'AI 对话暂仅支持图片附件', icon: 'none' })
      return
    }
    fileToDataUrl(path)
      .then((durl) => {
        attachmentImage.value = durl
        uni.showToast({ title: '已添加图片', icon: 'none' })
      })
      .catch(() => uni.showToast({ title: '文件读取失败', icon: 'none' }))
  }

  // #ifdef H5
  openH5FilePicker({
    accept: '',
    onFile: (file) => {
      const isImage = /^image\//.test(file.type || '') || /\.(png|jpe?g|gif|webp|bmp)$/i.test(file.name || '')
      if (!isImage) {
        uni.showToast({ title: 'AI 对话暂仅支持图片附件', icon: 'none' })
        return
      }
      readH5FileAsDataUrl(file)
        .then((durl) => {
          attachmentImage.value = durl
          uni.showToast({ title: '已添加图片', icon: 'none' })
        })
        .catch(() => uni.showToast({ title: '文件读取失败', icon: 'none' }))
    },
  })
  // #endif
  // #ifdef MP-WEIXIN
  wx.chooseMessageFile({
    count: 1,
    type: 'all',
    success: (res: any) => {
      const f = res.tempFiles?.[0]
      if (f?.path) onPicked(String(f.path), String(f.name || ''), String(f.type || ''))
    },
    fail: () => {}
  })
  // #endif
  // #ifdef APP-PLUS
  // App 端后端仅支持图片附件：调用系统相册选图，不再只弹提示
  uni.showToast({ title: '请选择图片附件', icon: 'none' })
  chooseImageBySource('album')
  // #endif
}

function removeAttachmentImage() {
  attachmentImage.value = ''
}

// ====================== 全屏右滑打开 / 左滑关闭多对话抽屉 ======================
interface TouchPoint { x: number; y: number; t: number }
let touchStartPoint: TouchPoint | null = null

function onTouchStart(e: any) {
  const t = e.touches?.[0] || e.changedTouches?.[0]
  if (!t) return
  touchStartPoint = { x: t.clientX, y: t.clientY, t: Date.now() }
}

function onTouchEnd(e: any) {
  if (!touchStartPoint) return
  const t = e.changedTouches?.[0]
  const start = touchStartPoint
  touchStartPoint = null
  if (!t) return
  const dx = t.clientX - start.x
  const dy = t.clientY - start.y
  const dt = Date.now() - start.t
  // 横向手势：横向位移明显大于纵向、速度不拖沓
  const isHorizontal = Math.abs(dx) > Math.abs(dy) * 1.4 && dt < 1200
  // 抽屉已开：左滑关闭（不再提供右上角关闭按钮）
  if (showConversationPanel.value) {
    if (isHorizontal && dx < -70) showConversationPanel.value = false
    return
  }
  // 抽屉未开：右滑打开
  if (isHorizontal && dx > 70) openConversationPanel()
}

// 初始化会话
loadConversations()

// 手机键盘高度（输入栏 fixed 定位时动态上移，避免被键盘遮挡）
const keyboardHeight = ref(0)
// 键盘抬起时输入栏底部与键盘顶之间留一点空隙，避免“顶死”导致视觉跳动
const keyboardGapPx = uni.upx2px(12)
// 输入栏基准下移量：本页挂了自绘 tabBar（胶囊底栏 bottom 20rpx + 高 128rpx），
// 输入栏须抬到它上方，否则两者叠在一起看不出有几层（QODER-25）
const footerBaseBottomPx = uni.upx2px(160)
const footerBottomStyle = computed(() => {
  if (keyboardHeight.value > 0) {
    // 键盘弹出：直接贴合键盘顶部，不再叠加 tabBar 占位和底部安全区（避免双重抬高乱跳）
    return { bottom: `${keyboardHeight.value + keyboardGapPx}px` }
  }
  return { bottom: `calc(${footerBaseBottomPx}px + env(safe-area-inset-bottom))` }
})
// 键盘弹出时消息列表底部预留键盘 + 输入栏高度，避免最后一条消息被输入栏/键盘遮住
// 注意：底部留白必须放在滚动内容 .chat-list 上，不能放在 scroll-view 自身，否则会压缩对话可视区
const chatListStyle = computed(() => {
  if (keyboardHeight.value > 0) {
    return { paddingBottom: `${keyboardHeight.value + uni.upx2px(220)}px` }
  }
  return {}
})
// #ifdef H5
let h5VisualViewport: Window['visualViewport'] | null = null
let h5KeyboardTimer: ReturnType<typeof setTimeout> | null = null
const getH5ViewportHeight = () => window.visualViewport?.height ?? window.innerHeight
const getH5ViewportOffsetTop = () => window.visualViewport?.offsetTop ?? 0
let h5BaselineViewportHeight = 0
function clearH5KeyboardTimer() {
  if (h5KeyboardTimer) {
    clearTimeout(h5KeyboardTimer)
    h5KeyboardTimer = null
  }
}
function scheduleKeyboardHeight(next: number) {
  // 过滤键盘动画过程中的中间值，只采纳稳定后的高度，避免输入栏上下乱跳
  clearH5KeyboardTimer()
  h5KeyboardTimer = setTimeout(() => {
    keyboardHeight.value = Math.max(0, next)
  }, 60)
}
function syncH5KeyboardHeight() {
  if (typeof window === 'undefined') return
  const currentHeight = getH5ViewportHeight()
  const offsetTop = getH5ViewportOffsetTop()
  if (h5BaselineViewportHeight === 0) h5BaselineViewportHeight = currentHeight
  // 键盘未弹出时刷新基准（地址栏收缩/横竖屏等）
  if (h5BaselineViewportHeight < currentHeight) h5BaselineViewportHeight = currentHeight
  const delta = h5BaselineViewportHeight - currentHeight - offsetTop
  // 小幅变化视为浏览器地址栏伸缩，不当键盘处理
  const next = delta > 80 ? delta : 0
  if (next === 0) {
    clearH5KeyboardTimer()
    keyboardHeight.value = 0
  } else {
    scheduleKeyboardHeight(next)
  }
}
function bindH5KeyboardListener() {
  if (typeof window === 'undefined') return
  h5BaselineViewportHeight = getH5ViewportHeight()
  h5VisualViewport = window.visualViewport ?? null
  h5VisualViewport?.addEventListener('resize', syncH5KeyboardHeight)
  h5VisualViewport?.addEventListener('scroll', syncH5KeyboardHeight)
  window.addEventListener('resize', syncH5KeyboardHeight)
}
function unbindH5KeyboardListener() {
  clearH5KeyboardTimer()
  h5VisualViewport?.removeEventListener('resize', syncH5KeyboardHeight)
  h5VisualViewport?.removeEventListener('scroll', syncH5KeyboardHeight)
  window.removeEventListener('resize', syncH5KeyboardHeight)
  h5VisualViewport = null
}
// #endif
function onKeyboardHeightChange(_e: any) {
  // #ifdef H5
  // H5 以 visualViewport 为准，避免与 textarea keyboardheightchange 重复叠加
  syncH5KeyboardHeight()
  // #endif
  // #ifndef H5
  keyboardHeight.value = Math.max(0, Number(_e?.detail?.height || 0))
  // #endif
}

// 加载可用模型（内置 + 外部模型），默认选中租户/平台默认
aiApi
  .fetchModels()
  .then((data) => {
    const selection = resolveAiModelSelection(data)
    models.value = selection.models
    selectedModel.value = selection.selected
  })
  .catch(() => {
    // 模型列表不可用时留空，发送时不带 model 字段，由服务端使用真实默认模型
    models.value = []
    selectedModel.value = ''
  })

/** 欢迎页快捷示例 */
const welcomeTips = computed(() =>
  serviceMode.value
    ? ['如何快速开单？', '打印设置在哪里？', '库存怎么盘点？', '怎么联系人工客服？']
    : ['今日经营分析', '库存异常诊断', '利润优化建议', '快速开单']
)

/** 自动滚动到最后一条消息 */
const scrollIntoView = computed(() => {
  if (messages.value.length === 0) return ''
  const last = messages.value[messages.value.length - 1]
  return `msg-${last.id}`
})

function nextId(): number {
  messageSeq += 1
  return messageSeq
}

onLoad((options: any) => {
  serviceMode.value = String(options?.scene || '') === 'service'
})

onShow(() => {
  // AI 是 tabBar 页，客服入口通过本机标记传递场景；普通进入时恢复经营助手模式
  let scene = ''
  try {
    scene = String(uni.getStorageSync('ai_chat_scene') || '')
    if (scene) uni.removeStorageSync('ai_chat_scene')
  } catch { /* 读取失败按普通模式 */ }
  serviceMode.value = scene === 'service'
})

/** 失败消息重试：取该条 AI 消息之前最近一条用户输入，重新走真实发送链路（不 mock 回复） */
function retryAiMessage(msg: { id: number | string }) {
  if (sending.value) return
  const idx = messages.value.findIndex((m) => m.id === msg.id)
  let prev = ''
  for (let i = idx - 1; i >= 0; i -= 1) {
    if (messages.value[i].role === 'user') { prev = messages.value[i].content || ''; break }
  }
  if (!prev) {
    uni.showToast({ title: '请重新输入问题后重试', icon: 'none' })
    return
  }
  inputText.value = prev
  void sendMessage()
}

/** 快捷示例一键发送 */
function quickSend(text: string) {
  inputText.value = text
  sendMessage()
}

/**
 * 停止当前进行中的流式请求：按端调用本端真实可用的中止入口。
 * 返回 false 表示本端此刻拿不到可中止的句柄（调用方必须显式告知用户，不得只改 UI）。
 */
function abortActiveRequest(): boolean {
  // 默认未中止，再由条件编译用本端实现覆盖（并列 if，不用双 return，避免不可达分支）
  let aborted = false
  // #ifdef H5
  if (abortController) {
    abortController.abort()
    abortController = null
    aborted = true
  }
  // #endif
  // #ifndef H5
  if (cancelLegacyRequest) {
    cancelLegacyRequest()
    cancelLegacyRequest = undefined
    aborted = true
  }
  // #endif
  return aborted
}

/** 「停止生成」入口：真实中止底层请求；本端无法中止时明确提示而不是假装已停 */
function stopGeneration() {
  if (abortActiveRequest()) {
    stoppedByUser = true
  } else {
    uni.showToast({ title: '本端暂无法中止该请求，请稍候', icon: 'none' })
  }
}

/** 发送消息：追加用户消息 → 创建 AI 流式消息 → 发起 SSE 对话 */
async function sendMessage() {
  const text = inputText.value.trim()
  if (!text || sending.value) return

  // 停止上一次未完成的流式请求（按端走本端中止入口）
  abortActiveRequest()
  stoppedByUser = false

  inputText.value = ''
  messages.value.push({ id: nextId(), role: 'user', content: text })
  const imagePayload = attachmentImage.value || undefined
  attachmentImage.value = ''

  // ★ 响应式收口（QODER-25F1）：流式消息必须**先**进入 Vue 响应式代理，再进 ref 数组。
  //   旧写法是带类型标注的裸对象字面量（aiMsg 声明为 ChatMessage 的普通对象），它被 push
  //   进 messages.value 后数组里存的仍是原始对象：
  //   ref 数组内部存的是原始对象，onText/onDone/finally 继续写的又是这个**没进过代理的
  //   原始对象**，不触发任何依赖 ⇒ 数据对、DOM 不动，只有重新挂载才显示（本卡点名缺陷）。
  //   reactive() 与数组下标读取共用同一份 proxy 缓存（Vue 的 reactiveMap），
  //   所以 aiMsg 与 messages.value[idx] 是同一个代理身份 ⇒ 下面所有回调写入都是代理写入，
  //   模板 v-for（:key="msg.id" 全程不变，不靠强制重挂载）当场重渲染。
  const aiMsg = reactive<ChatMessage>({
    id: nextId(),
    role: 'ai',
    content: '',
    streaming: true
  })
  messages.value.push(aiMsg)
  sending.value = true
  // #ifdef H5
  abortController = new AbortController()
  // #endif
  // #ifndef H5
  cancelLegacyRequest = undefined
  // #endif

  // 显式标注 AiChatParams：三元两个分支的对象字面量在联合推导时会把 scope: 'mgmt'
  // 拓宽为 string，与 AiChatParams.scope（'mgmt'|'platform'）不兼容（TS2345）
  const params: AiChatParams = conversationId.value
    ? {
        message: text,
        conversationId: conversationId.value,
        scope: 'mgmt',
        ...(selectedModel.value ? { model: selectedModel.value } : {}),
        ...(imagePayload ? { image: imagePayload } : {})
      }
    : {
        message: text,
        scope: 'mgmt',
        ...(selectedModel.value ? { model: selectedModel.value } : {}),
        ...(imagePayload ? { image: imagePayload } : {})
      }

  // 按端装配中止通道：H5 才创建 AbortController 并把 signal 交给 fetch；
  // 小程序 / App 的 uni.request 不认 AbortSignal，改用 RequestTask.abort() 的注册回调，
  // 保证「停止生成」真的能把底层请求掐掉（QODER-25）。
  const controls: AiChatControls = {}
  // #ifdef H5
  controls.signal = abortController.signal
  // #endif
  // #ifndef H5
  controls.registerCancel = (cancel) => {
    cancelLegacyRequest = cancel
  }
  // #endif

  try {
    await aiApi.streamChat(
      params,
      {
        onText: (content) => {
          aiMsg.content += content
        },
        onToolStart: (tool) => {
          aiMsg.currentTool = tool
        },
        onToolResult: (event) => {
          handleToolResult(aiMsg, event)
        },
        onDone: (id) => {
          conversationId.value = id
          // 语音模式：AI 回复自动语音播报（文字对话输出文字，语音对话输出语音）
          if (voiceMode.value && aiMsg.content && aiMsg.content.trim()) {
            speakText(aiMsg.content)
          }
        },
        onError: (message) => {
          aiMsg.content = aiMsg.content || '抱歉，请求出错了'
          aiMsg.toolMessage = message
          aiMsg.toolSuccess = false
        }
      },
      controls
    )
  } catch (err) {
    // 主动中止流不视为错误
    const isAbort = (err as { name?: string } | null)?.name === 'AbortError'
    if (!isAbort) {
      const message = err instanceof Error ? err.message : '请求失败，请稍后重试'
      aiMsg.content = aiMsg.content || '抱歉，请求出错了'
      aiMsg.toolMessage = message
      aiMsg.toolSuccess = false
    }
  } finally {
    // 用户点「停止生成」后本端拿不到任何增量文本（小程序 / App 走一次性 uni.request，
    // 取消即整段丢失），必须留下确定文案，不能停在一个空气泡上
    if (stoppedByUser && !aiMsg.content) {
      aiMsg.content = '已停止生成'
    }
    stoppedByUser = false
    aiMsg.streaming = false
    aiMsg.currentTool = ''
    sending.value = false
    // #ifdef H5
    abortController = null
    // #endif
    // #ifndef H5
    cancelLegacyRequest = undefined
    // #endif
    snapshotActiveConversation()
    persistConversations()
  }
}

/** 处理工具执行结果事件 */
function handleToolResult(msg: ChatMessage, event: AiChatToolResultEvent) {
  msg.currentTool = ''

  // 写操作预览 → 渲染确认卡片
  if (event.preview && event.confirmationId) {
    msg.preview = event.preview
    msg.confirmationId = event.confirmationId
    return
  }

  // 只读工具结果 → 展示简短反馈（详细内容由 LLM 总结为文本流）
  if (event.success) {
    msg.toolMessage = summarizeToolData(event.data)
    msg.toolSuccess = true
  } else {
    msg.toolMessage = '工具执行失败，请重新描述需求'
    msg.toolSuccess = false
  }
}

/** 只读工具成功结果的简短摘要 */
function summarizeToolData(data: unknown): string {
  if (!data) return '查询完成'
  if (typeof data === 'object') {
    const obj = data as Record<string, unknown>
    if (obj.message) return String(obj.message)
    if (obj.summary) return String(obj.summary)
  }
  return '查询完成'
}

/** 确认执行写操作 */
async function handleConfirm(msg: ChatMessage) {
  if (!msg.confirmationId || msg.pending) return
  msg.pending = true
  try {
    const result = await aiApi.confirm(msg.confirmationId)
    msg.preview = null
    msg.confirmationId = ''
    let messageText = '操作执行成功'
    if (result.message) {
      messageText = result.message
    } else if (result.data && typeof result.data === 'object' && 'message' in result.data) {
      messageText = String((result.data as { message: unknown }).message)
    }
    msg.toolMessage = messageText
    msg.toolSuccess = true
    uni.showToast({ title: '操作已执行', icon: 'success' })
  } catch (err) {
    const message = err instanceof Error ? err.message : '操作执行失败'
    msg.toolMessage = message
    msg.toolSuccess = false
    uni.showToast({ title: message, icon: 'none' })
  } finally {
    msg.pending = false
  }
}

/** 取消写操作 */
async function handleCancel(msg: ChatMessage) {
  if (!msg.confirmationId || msg.pending) return
  msg.pending = true
  try {
    await aiApi.cancel(msg.confirmationId)
    msg.preview = null
    msg.confirmationId = ''
    msg.toolMessage = '已取消该操作'
    msg.toolSuccess = false
  } catch (err) {
    const message = err instanceof Error ? err.message : '取消失败'
    msg.toolMessage = message
    msg.toolSuccess = false
    uni.showToast({ title: message, icon: 'none' })
  } finally {
    msg.pending = false
  }
}

// ====================== 预览卡片字段格式化 ======================

/** 常见字段中文名映射（未收录的字段原样显示） */
const DETAIL_KEY_MAP: Record<string, string> = {
  customerId: '客户编号',
  customerName: '客户',
  customerType: '客户类型',
  saleType: '销售类型',
  items: '商品明细',
  totalAmount: '合计金额',
  warnings: '警告',
  skuId: '商品编号',
  skuName: '商品',
  boxQty: '箱数',
  bottleQty: '瓶数',
  totalBottleQty: '总瓶数',
  unitPrice: '单价(元)',
  priceSource: '价格来源',
  totalPrice: '小计(元)',
  supplierName: '供应商',
  storeName: '仓库',
  fromStoreName: '调出仓库',
  toStoreName: '调入仓库',
  remark: '备注'
}

function formatDetailKey(key: string): string {
  return DETAIL_KEY_MAP[key] ?? key
}

function formatDetailValue(value: unknown): string {
  if (value === null || value === undefined) return '暂无'
  if (typeof value === 'boolean') return value ? '是' : '否'
  if (typeof value === 'number') return String(value)
  if (typeof value === 'object') {
    if (Array.isArray(value)) return `${value.length} 项`
    return Object.entries(value as Record<string, unknown>).map(([k, v]) => `${formatDetailKey(k)}：${formatDetailValue(v)}`).join('；')
  }
  return String(value)
}

/** 数组明细项的缩略展示（优先提取常用可读字段） */
function formatDetailItem(item: unknown): string {
  if (item === null || item === undefined) return '暂无'
  if (typeof item !== 'object') return String(item)
  const obj = item as Record<string, unknown>
  const name = obj.skuName ?? obj.productName ?? obj.name ?? obj.customerName ?? ''
  const qty = obj.totalBottleQty ?? obj.bottleQty ?? obj.boxQty ?? obj.quantity
  const price = obj.unitPrice ?? obj.price ?? obj.totalPrice
  const parts: string[] = []
  if (name) parts.push(String(name))
  if (qty !== undefined && qty !== null) parts.push(`数量 ${qty}`)
  if (price !== undefined && price !== null) parts.push(`¥${price}`)
  if (parts.length > 0) return parts.join(' · ')
  return '商品明细'
}

// ====================== 语音输入（H5 Web Speech / APP 原生识别，真实对接） ======================

/**
 * 语音播报（输出·说）：
 * 1) 后端 TTS（微软 Edge TTS，统一音质，mp3 base64）→ H5 data URL 播放 / 小程序写临时文件播放 / App 用 plus.io 写临时文件播放
 * 2) 失败降级：H5 speechSynthesis ／ APP plus.speech.startSpeak（系统 TTS）；
 *    小程序两端能力都没有 ⇒ 兜底改为明确提示，不再调用无本端分支的空函数（QODER-25）
 */
let speakingAudio: any = null

async function speakText(text: string) {
  if (!text || !text.trim()) return
  stopSpeak()
  const clean = text.replace(/\[CHART\][\s\S]*?\[\/CHART\]/g, '').trim()
  if (!clean) return

  // 1. 后端 TTS（统一音色）
  try {
    const res = await voiceTts(clean.slice(0, 500))
    if (res && res.code === '0' && res.data?.audio) {
      const base64 = res.data.audio
      // #ifdef H5
      const audio = new Audio(`data:audio/mp3;base64,${base64}`)
      speakingAudio = audio
      audio.play().catch(() => { /* 自动播放受限时静默 */ })
      // #endif
      // #ifdef MP-WEIXIN
      // 小程序：FileSystemManager 写临时文件后播放（wx.env.USER_DATA_PATH 为小程序专属）
      const fs = uni.getFileSystemManager()
      const tmpPath = `${wx.env.USER_DATA_PATH || ''}/ai_speak_${Date.now()}.mp3`
      fs.writeFile({
        filePath: tmpPath,
        data: base64,
        encoding: 'base64',
        success: () => {
          const inner = uni.createInnerAudioContext()
          speakingAudio = inner
          inner.src = tmpPath
          inner.play()
          inner.onEnded(() => inner.destroy())
          inner.onError(() => {
            inner.destroy()
            notifyMpSpeakUnsupported()
          })
        },
        fail: () => notifyMpSpeakUnsupported()
      })
      // #endif
      // #ifdef APP-PLUS
      // R96-04：原实现用 #ifndef H5 把 App 端也归到小程序分支，但 uni.getFileSystemManager
      // 与 wx.env 均为小程序专属 API，App 端 undefined → TypeError 被外层 catch 吞掉，
      // 后端 TTS 在 App 端从未生效过（永远静默降级到系统 TTS）。
      // App 端 InnerAudioContext 不支持 base64 data URI，须用 plus.io 写临时文件再播放。
      ;(() => {
        const plus = (globalThis as any).plus
        if (!plus?.io) { speakSystem(clean); return }
        const bytes = uni.base64ToArrayBuffer(base64)
        const failToFile = () => speakSystem(clean)
        plus.io.resolveLocalFileSystemURL('_doc/', (dir: any) => {
          dir.getFile(`ai_speak_${Date.now()}.mp3`, { create: true }, (entry: any) => {
            entry.createWriter((writer: any) => {
              writer.onwrite = () => {
                const inner = uni.createInnerAudioContext()
                speakingAudio = inner
                // 原生播放器需要绝对路径：convertLocalFileSystemURL 把 _doc/xxx 转为设备绝对路径
                inner.src = plus.io.convertLocalFileSystemURL(entry.fullPath)
                inner.play()
                inner.onEnded(() => inner.destroy())
                inner.onError(() => { inner.destroy(); speakSystem(clean) })
              }
              writer.onerror = failToFile
              writer.write(new Blob([bytes]))
            }, failToFile)
          }, failToFile)
        }, failToFile)
      })()
      // #endif
      return
    }
  } catch { /* 后端 TTS 不可用 ⇒ 转本端兜底 */ }

  // 2. 后端 TTS 不可用时的兜底：逐端显式列出该端真实可用的能力。
  //    小程序既没有 window.speechSynthesis 也没有 plus.speech，原先落到这里等于
  //    调用一个对本端零分支的空函数（静默无反应）。现改为该端的确定行为：明确告知不支持。
  // #ifdef H5
  speakSystem(clean)
  // #endif
  // #ifdef APP-PLUS
  speakSystem(clean)
  // #endif
  // #ifdef MP-WEIXIN
  notifyMpSpeakUnsupported()
  // #endif
}

/** 系统级 TTS 兜底。★ 仅 H5（speechSynthesis）与 APP-PLUS（plus.speech）有实现；小程序无此能力，不得在 MP 分支调用 */
function speakSystem(text: string) {
  // #ifdef H5
  if (typeof window !== 'undefined' && 'speechSynthesis' in window) {
    window.speechSynthesis.cancel()
    const u = new SpeechSynthesisUtterance(text)
    u.lang = 'zh-CN'
    window.speechSynthesis.speak(u)
    return
  }
  // #endif
  // #ifdef APP-PLUS
  try {
    (plus as any).speech.startSpeak(
      { text, lang: 'zh-CN' },
      () => {},
      () => {}
    )
  } catch { /* 忽略 */ }
  // #endif
}

// #ifdef MP-WEIXIN
/**
 * 小程序端播报不可用的确定行为（QODER-25）。
 * wx 没有系统语音合成 API（getFileSystemManager / createInnerAudioContext 只能播已有音频文件，
 * 不能把任意文本读出来），所以后端 TTS 失败/写文件失败/播放失败时，
 * 必须显式告知用户"这一端此刻播不出来"，而不是落到 speakSystem 那种对本端零分支的空函数。
 */
function notifyMpSpeakUnsupported() {
  uni.showToast({ title: '当前设备暂不支持语音播报', icon: 'none' })
}
// #endif

function stopSpeak() {
  if (speakingAudio) {
    try {
      speakingAudio.stop?.()
      speakingAudio.destroy?.()
      speakingAudio.pause?.()
    } catch { /* 忽略 */ }
    speakingAudio = null
  }
  // #ifdef H5
  if (typeof window !== 'undefined' && 'speechSynthesis' in window) {
    window.speechSynthesis.cancel()
  }
  // #endif
  // #ifdef APP-PLUS
  try {
    (plus as any).speech.stopSpeak?.()
  } catch { /* 忽略 */ }
  // #endif
}

const recording = ref(false)
const recordingTime = ref(0)
let recordingTimer: ReturnType<typeof setInterval> | null = null
/** 非 H5 端 RecorderManager 实例 */
let recorderManager: ReturnType<typeof uni.getRecorderManager> | null = null
/** H5 端 MediaRecorder 实例与分片 */
let h5Recorder: MediaRecorder | null = null
let h5Chunks: Blob[] = []
/** H5 端语音识别实例（Web SpeechRecognition） */
let h5Recognition: any = null

function toggleRecording() {
  if (recording.value) {
    stopRecording()
  } else {
    startRecording()
  }
}

function startRecording() {
  if (recording.value) return
  // 按端取录音启动结果：默认 false，再由条件编译用本端实现覆盖。
  // （原 IIFE 双 return 形态下非本端的 return 在源码里不可达 ⇒ no-unreachable；行为逐端不变）
  let started = false
  // #ifdef H5
  started = startH5Recording()
  // #endif
  // #ifndef H5
  started = startNativeRecording()
  // #endif
  if (!started) return
  recording.value = true
  recordingTime.value = 0
  recordingTimer = setInterval(() => {
    recordingTime.value += 1
  }, 1000)
}

function stopRecording() {
  if (recordingTimer) {
    clearInterval(recordingTimer)
    recordingTimer = null
  }
  recording.value = false
  ;(() => {
    // #ifdef H5
    stopH5Recording()
    // #endif
    // #ifndef H5
    stopNativeRecording()
    // #endif
  })()
}

/** H5 端：浏览器 MediaRecorder 录音（输出 base64 DataURL） */
function startH5Recording(): boolean {
  if (
    typeof window === 'undefined' ||
    !navigator.mediaDevices?.getUserMedia
  ) {
    uni.showToast({ title: '当前浏览器不支持录音', icon: 'none' })
    return false
  }
  h5Chunks = []
  // 语音转文字：Web SpeechRecognition（Chrome/Edge 支持中文）
  const SR = (window as any).SpeechRecognition || (window as any).webkitSpeechRecognition
  if (SR) {
    h5Recognition = new SR()
    h5Recognition.lang = 'zh-CN'
    h5Recognition.interimResults = false
    h5Recognition.continuous = false
    h5Recognition.onresult = (e: any) => {
      const text = Array.from(e.results)
        .map((r: any) => r[0]?.transcript || '')
        .join('')
        .trim()
      if (text) {
        inputText.value = text
        uni.showToast({ title: '已识别语音', icon: 'success' })
      }
    }
    h5Recognition.onerror = () => { /* 识别失败静默，不影响录音 */ }
    try {
      h5Recognition.start()
    } catch {
      h5Recognition = null
    }
  }
  navigator.mediaDevices
    .getUserMedia({ audio: true })
    .then((stream) => {
      h5Recorder = new MediaRecorder(stream)
      h5Recorder.ondataavailable = (e) => {
        if (e.data && e.data.size > 0) h5Chunks.push(e.data)
      }
      h5Recorder.onstop = () => {
        const blob = new Blob(h5Chunks, {
          type: h5Recorder?.mimeType || 'audio/webm'
        })
        const reader = new FileReader()
        reader.onloadend = () => {
          handleRecordComplete(String(reader.result || ''))
        }
        reader.readAsDataURL(blob)
      }
      h5Recorder.start()
    })
    .catch(() => {
      uni.showToast({ title: '无法访问麦克风，请检查权限', icon: 'none' })
    })
  return true
}

/** H5 端：停止 MediaRecorder 并释放麦克风 */
function stopH5Recording(): void {
  if (h5Recorder && h5Recorder.state !== 'inactive') {
    h5Recorder.stop()
    h5Recorder.stream.getTracks().forEach((track) => track.stop())
  }
  h5Recorder = null
  if (h5Recognition) {
    try { h5Recognition.stop() } catch { /* 忽略 */ }
    h5Recognition = null
  }
}

/** 非 H5 端：uni.getRecorderManager 录音（输出临时文件路径） */
let recorderBound = false
function startNativeRecording(): boolean {
  recorderManager = recorderManager || uni.getRecorderManager()
  // recorderManager 是全局单例，回调只需注册一次；
  // 每次录音都重复注册在不同实现下可能叠加监听，导致一次停止触发多次 handleRecordComplete
  if (!recorderBound) {
    recorderBound = true
    recorderManager.onStart(() => {})
    recorderManager.onStop((res: any) => {
      handleRecordComplete(String(res?.tempFilePath || ''))
    })
    recorderManager.onError(() => {
      uni.showToast({ title: '录音失败', icon: 'none' })
    })
  }
  recorderManager.start({ duration: 60000, format: 'mp3' })
  // #ifdef APP-PLUS
  // 原生语音识别（Android 需系统语音引擎；识别失败/无引擎时静默，不影响录音）
  try {
    (plus as any).speech.startRecognize(
      { lang: 'zh-CN', continuous: false },
      (text: string) => {
        const t = String(text || '').trim()
        if (t) {
          inputText.value = t
          uni.showToast({ title: '已识别语音', icon: 'success' })
        }
      },
      () => { /* 识别失败静默 */ }
    )
  } catch {
    /* 无语音引擎时忽略 */
  }
  // #endif
  return true
}

/** 非 H5 端：停止录音 */
function stopNativeRecording(): void {
  if (recorderManager) {
    recorderManager.stop()
  }
}

/**
 * 录音完成回调
 *   - H5：data 为 base64 DataURL（audio/webm），语音识别由 Web SpeechRecognition 实时完成
 *   - 小程序/App：data 为录音文件临时路径 tempFilePath，语音识别由 plus.speech 完成
 *   识别文本已实时填入 inputText，此处仅兜底提示未识别情况
 */
function handleRecordComplete(data: string) {
  // 录音数据回调：语音识别已在录音过程中进行（H5 Web Speech / APP 原生识别），
  // 识别结果已填入 inputText；此处仅兜底提示
  console.log('[ai-chat] 录音完成:', data ? data.slice(0, 80) : '空')
  if (!inputText.value.trim()) {
    uni.showToast({ title: '未识别到语音，请重试', icon: 'none' })
  }
}

// ====================== 页面卸载清理 ======================

// #ifdef H5
bindH5KeyboardListener()
// #endif

onUnmounted(() => {
  // #ifdef H5
  unbindH5KeyboardListener()
  // #endif
  stopSpeak()
  if (recordingTimer) {
    clearInterval(recordingTimer)
    recordingTimer = null
  }
  // 录音释放（放在中止之前：紧随其后的裸调用会被 ASI 接成 `abortActiveRequest()(...)`）
  (() => {
    // #ifdef H5
    if (h5Recorder && h5Recorder.state !== 'inactive') {
      h5Recorder.stop()
      h5Recorder.stream.getTracks().forEach((track) => track.stop())
    }
    h5Recorder = null
    // #endif
    // #ifndef H5
    if (recorderManager) {
      recorderManager.stop()
    }
    // #endif
  })()
  // 离开页面即掐掉进行中的请求：按端走本端中止入口（H5 AbortController ／ 小程序与 App RequestTask）
  abortActiveRequest()
})
</script>

<style scoped lang="scss">
.ai-retry-btn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  padding: 8rpx 24rpx;
  margin-top: 7rpx;
  border-radius: $uni-border-radius-pill;
  border: 1rpx solid $zx-black-30;
  background: $uni-bg-color;
}

.ai-retry-btn-text {
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-color-primary;
}
.ai-chat-page {
  display: flex;
  flex-direction: column;
  height: 100vh;
  background: transparent;}

/* ====================== 顶部 AI 助手 ====================== */
.ai-top-bar {
  display: flex;
  align-items: center;
  gap: 20rpx;
  padding: 22rpx 28rpx;
  padding-top: calc(22rpx + var(--safe-top));
  background: $zx-grayf7-550;
  backdrop-filter: blur(24rpx) saturate(1.4);
  -webkit-backdrop-filter: blur(24rpx) saturate(1.4);
  border-bottom: 1rpx solid $zx-black-20;
  position: fixed;
  top: 0;
  left: 0;
  right: 0;
  z-index: 20;
}

.ai-top-icon {
  width: 64rpx;
  height: 64rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.ai-top-icon-text {
  font-size: $zx-font-title;
  color: $uni-text-color;
  font-weight: 700;
}

.ai-top-info {
  flex: 1;
}

.ai-top-title {
  display: block;
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color;
  letter-spacing: -0.6rpx;
}

.ai-top-sub {
  display: block;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  margin-top: 4rpx;
}

.ai-top-dot {
  display: inline-block;
  margin: 0 8rpx;
  color: $uni-color-primary;
  font-weight: 800;
}

/* 顶部关闭按钮 */
.ai-close-btn {
  width: 64rpx;
  height: 64rpx;
  border-radius: 50%;
  background: $zx-black-60;
  margin-left: 12rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  transition: transform 0.2s ease;
}
.ai-close-btn:active {
  transform: scale(0.88);
  background: $zx-black-120;
}
.ai-close-icon {
  font-size: $zx-font-subtitle;
  line-height: 1;
  color: $uni-gray-700;
}

/* AI 回复播报按钮 */
.ai-speak-btn {
  display: inline-flex;
  align-items: center;
  margin-top: 12rpx;
  padding: 6rpx 16rpx;
  border-radius: 999rpx;
  background: $zx-primary-80;
}
.ai-speak-btn-text {
  font-size: $zx-font-caption;
  color: $uni-color-primary;
}

/* 停止生成（QODER-25：按端真实中止的入口，流式期间才出现） */
.ai-stop-btn {
  display: inline-flex;
  align-items: center;
  align-self: flex-start;
  margin-top: 12rpx;
  padding: 6rpx 16rpx;
  border-radius: 999rpx;
  background: $zx-black-60;
}
.ai-stop-btn-text {
  font-size: $zx-font-caption;
  color: $uni-gray-600;
}

/* ====================== 快捷指令 ====================== */
.ai-quick-tags {
  white-space: nowrap;
  padding: 0 24rpx;
  margin-bottom: 12rpx;
}

.ai-tag {
  display: inline-flex;
  align-items: center;
  padding: 12rpx 28rpx;
  border-radius: 999rpx;
  background: transparent;
  border: 1rpx solid $zx-black-80;
  margin-right: 16rpx;
  transition: all 0.2s ease;
}

.ai-tag:active {
  background: $zx-violet-100;
  border-color: $zx-violet4-100;
}

.ai-tag:active .ai-tag-text {
  color: $zx-violet-800;
}

.ai-tag-text {
  font-size: $zx-font-caption;
  color: $uni-gray-600;
}

/* ====================== 消息列表 ====================== */
.chat-body {
  flex: 1;
  height: 0;
  overflow: hidden;
  padding-top: calc(120rpx + var(--safe-top));
  padding-bottom: 0;
}

.chat-list {
  padding: 24rpx 24rpx calc(530rpx + env(safe-area-inset-bottom));
}

.msg-row {
  display: flex;
  margin-bottom: 28rpx;
}

.msg-row--user {
  justify-content: flex-end;
}

.msg-row--ai {
  align-items: flex-start;
}

.avatar {
  width: 72rpx;
  height: 72rpx;
  border-radius: 24rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  font-size: $zx-font-body;
  font-weight: 700;
}

.avatar--ai {
  background: linear-gradient(135deg, $ai-tab-active, $ai-primary);
  color: $uni-text-color-inverse;
  margin-right: 16rpx;
}

.bubble-wrap {
  max-width: calc(100% - 96rpx);
  display: flex;
  flex-direction: column;
}

.bubble {
  padding: 24rpx 32rpx;
  border-radius: 36rpx;
  font-size: $zx-font-body;
  line-height: 1.75;
  letter-spacing: -0.2rpx;
  word-break: break-all;
}

/* 原稿：AI 气泡白底描边小阴影，用户气泡蓝底白字 */
.bubble--ai {
  background: $uni-bg-color;
  color: $ai-text-body;
  border-bottom-left-radius: 12rpx;
  border: 1rpx solid $zx-black-50;
  box-shadow: 0 2rpx 8rpx $zx-black-30;
}

.bubble--user {
  background: $uni-color-primary;
  color: $ai-bg-page;
  border-bottom-right-radius: 12rpx;
  border: none;
  box-shadow: 0 4rpx 16rpx $zx-primary-180;
}

.bubble-text {
  white-space: pre-wrap;
}

.bubble-text--user {
  color: $ai-bg-page;
}

/* 打字动画 */
.typing {
  display: inline-flex;
  align-items: center;
  gap: 8rpx;
  padding: 8rpx 0 4rpx;
}

.typing-dot {
  width: 12rpx;
  height: 12rpx;
  border-radius: 50%;
  background: $uni-gray-300;
  animation: zxTypingBounce 1.2s infinite ease-in-out;
}

.typing-dot:nth-child(2) {
  animation-delay: 0.2s;
}

.typing-dot:nth-child(3) {
  animation-delay: 0.4s;
}

/* 工具调用状态 */
.tool-tag {
  display: flex;
  align-items: center;
  gap: 10rpx;
  margin-top: 14rpx;
  background: $uni-bg-color-page;
  border-radius: 12rpx;
  padding: 12rpx 20rpx;
  align-self: flex-start;
}

.tool-tag-spin {
  width: 20rpx;
  height: 20rpx;
  border: 4rpx solid $uni-gray-300;
  border-top-color: $uni-color-primary;
  border-radius: 50%;
  animation: zxSpin 0.8s linear infinite;
}

.tool-tag-text {
  font-size: $zx-font-caption;
  color: $ai-text-mid;
}

/* 工具执行结果 */
.tool-result {
  margin-top: 14rpx;
  border-radius: 12rpx;
  padding: 12rpx 20rpx;
  align-self: flex-start;
}

.tool-result--ok {
  background: $ai-success-bg;
}

.tool-result--fail {
  background: $ai-danger-bg;
}

.tool-result-text {
  font-size: $zx-font-caption;
}

.tool-result--ok .tool-result-text {
  color: $uni-color-success;
}

.tool-result--fail .tool-result-text {
  color: $uni-color-error;
}

/* ====================== 欢迎语 ====================== */
.welcome-tips {
  display: flex;
  flex-wrap: wrap;
  gap: 16rpx;
  margin-top: 16rpx;
}

.tip-chip {
  background: $uni-bg-color;
  border: 2rpx solid $uni-gray-200;
  border-radius: 32rpx;
  padding: 12rpx 24rpx;
}

.tip-chip-text {
  font-size: $zx-font-caption;
  color: $uni-color-primary;
}

/* ====================== 写操作预览卡片 ====================== */
.preview-card {
  margin-top: 16rpx;
  background: $uni-bg-color;
  border: 2rpx solid $uni-gray-200;
  border-radius: 20rpx;
  padding: 24rpx;
}

.preview-header {
  display: flex;
  align-items: center;
  gap: 12rpx;
  margin-bottom: 16rpx;
}

.preview-operation-tag {
  background: $uni-color-warning-soft;
  color: $uni-color-warning;
  font-size: $zx-font-micro;
  border-radius: 8rpx;
  padding: 4rpx 12rpx;
  flex-shrink: 0;
}

.preview-operation {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $ai-text-body;
}

.preview-summary {
  background: $uni-bg-color-page;
  border-radius: 12rpx;
  padding: 16rpx 20rpx;
  margin-bottom: 16rpx;
}

.preview-summary-text {
  font-size: $zx-font-caption;
  color: $uni-gray-600;
  line-height: 1.5;
}

.preview-details {
  margin-bottom: 20rpx;
}

.detail-row {
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding: 10rpx 0;
}

.detail-key {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  flex-shrink: 0;
  margin-right: 24rpx;
}

.detail-value {
  font-size: $zx-font-caption;
  color: $uni-gray-900;
  text-align: right;
  word-break: break-all;
}

.detail-list {
  margin-top: 12rpx;
}

.detail-list-title {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  margin-bottom: 8rpx;
}

.detail-list-item {
  background: $uni-gray-50;
  border-radius: 10rpx;
  padding: 10rpx 16rpx;
  margin-bottom: 8rpx;
}

.detail-list-item-text {
  font-size: $zx-font-caption;
  color: $uni-gray-600;
  line-height: 1.5;
}

.preview-actions {
  display: flex;
  gap: 16rpx;
}

.preview-btn {
  flex: 1;
  height: 72rpx;
  line-height: 72rpx;
  border-radius: 16rpx;
  font-size: $zx-font-body;
  padding: 0;
  margin: 0;
}

.preview-btn::after {
  border: none;
}

.preview-btn--cancel {
  background: $uni-bg-color-page;
  color: $uni-gray-600;
}

.preview-btn--confirm {
  background: linear-gradient(135deg, $uni-color-primary, $uni-color-primary);
  color: $uni-text-color-inverse;
}

.preview-btn[disabled] {
  opacity: 0.6;
}

/* ====================== 底部输入栏 ====================== */
.chat-footer {
  background: $zx-white-920;
  margin: 0 16rpx;
  border-radius: 40rpx;
  padding: 16rpx 18rpx;
  box-shadow: 0 4rpx 20rpx $zx-black-80;
  backdrop-filter: blur(48rpx) saturate(1.5);
  -webkit-backdrop-filter: blur(48rpx) saturate(1.5);
  position: fixed;
  left: 16rpx;
  right: 16rpx;
  z-index: 20;
}

/* 自定义 tabBar 占位：由 script 侧 footerBaseBottomPx（= 胶囊底栏 20rpx + 128rpx + 12rpx 间隙）
   把输入栏整体抬到自绘栏上方；本页不再叠放第二条原生栏（components/app-tab-bar.vue 与
   App.vue 在「非 MP-WEIXIN」端统一 uni.hideTabBar 隐藏原生栏）。
   ★ 模板里新增的 app-tab-bar 与 ai-stop-btn 两行按 vue/html-indent 的**配置值 4** 缩进：
   本文件存量全是 2 空格/级，属 QODER-1 冻结在 gates-baseline.json 的 12299 条 warning；
   按 2 空格写会让 lint 门 warning 计数超冻结基线而红，按协议「lint 劣化必须改代码」取规则口径。 */

/* 待发送图片预览 */
.attach-preview {
  position: relative;
  width: 168rpx;
  height: 168rpx;
  margin-bottom: 14rpx;
  border-radius: 20rpx;
  overflow: hidden;
  border: 1rpx solid $zx-black-60;
}
.attach-preview-img {
  width: 100%;
  height: 100%;
}
.attach-preview-remove {
  position: absolute;
  top: 6rpx;
  right: 6rpx;
  width: 40rpx;
  height: 40rpx;
  border-radius: 50%;
  background: $zx-black-550;
  display: flex;
  align-items: center;
  justify-content: center;
}
.attach-preview-remove-text {
  color: $ai-bg-page;
  font-size: $zx-font-caption;
  line-height: 1;
}

.camera-btn {
  width: 56rpx;
  height: 56rpx;
  border-radius: 50%;
  background: transparent;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  transition: transform 0.2s ease;
}

.camera-btn:active {
  transform: scale(0.88);
}

.camera-plus-icon {
  width: 30rpx;
  height: 30rpx;
}

/* 收起态：图标 + 单行输入 + 图标 同处一行 */
.chat-input-box {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 8rpx 16rpx;
  background: transparent;
  border: none;
  padding: 8rpx 0 6rpx;
}

/* 展开态：输入区整栏占第一行，图标落到下方第二行 */
.chat-input-box--expanded {
  justify-content: space-between;
}

.camera-btn {
  order: 0;
}

.chat-input {
  order: 1;
  flex: 1;
  min-width: 0;
  overflow: hidden;
  box-sizing: border-box;
  line-height: 40rpx;
  background: transparent;
  border: none;
  border-radius: 0;
  padding: 0;
  font-size: $zx-font-body;
  color: $uni-gray-900;
  transition: height 0.18s ease;
}

.chat-input-box--expanded .chat-input {
  order: 0;
  flex: 0 0 100%;
  width: 100%;
}

.chat-input-box--expanded .camera-btn {
  order: 1;
}

.voice-send-btn {
  order: 2;
}

.attach-menu {
  position: absolute;
  left: 0;
  bottom: calc(100% + 12rpx);
  display: flex;
  align-items: center;
  gap: 6rpx;
  padding: 8rpx;
  background: $uni-bg-color;
  border: 1rpx solid $ai-border;
  border-radius: 20rpx;
  box-shadow: 0 12rpx 32rpx $zx-black-120;
  z-index: 40;
}

.attach-menu-item {
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6rpx;
  padding: 12rpx 22rpx;
  border-radius: 14rpx;
}

.attach-menu-item:active {
  background: $ai-bg-soft;
}

.attach-menu-icon {
  width: 40rpx;
  height: 40rpx;
}

.attach-menu-text {
  font-size: $zx-font-caption;
  color: $ai-text-body;
}

.chat-input-placeholder {
  color: $uni-gray-500;
}

.voice-send-btn {
  width: 56rpx;
  height: 56rpx;
  border-radius: 50%;
  background: $uni-color-primary;
  box-shadow: 0 6rpx 24rpx $zx-primary-200;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  transition: transform 0.2s cubic-bezier(0.4, 0, 0.2, 1);
}

.voice-send-btn:active {
  transform: scale(0.9);
}

.voice-send-btn-img {
  width: 30rpx;
  height: 30rpx;
}

.voice-send-btn--voice {
  background: $zx-black-60;
  box-shadow: none;
}

.voice-send-btn--recording {
  background: $uni-color-error;
  box-shadow: 0 6rpx 24rpx $zx-red2-300;
  animation: zxRecordingPulse 1.2s infinite ease-in-out;
}

.voice-send-btn--disabled {
  opacity: 0.5;
}

.recording-hint {
  display: flex;
  align-items: center;
  gap: 10rpx;
  margin-top: 14rpx;
  padding-left: 8rpx;
}

.recording-dot {
  width: 16rpx;
  height: 16rpx;
  border-radius: 50%;
  background: $uni-color-error;
  animation: zxRecordingBlink 1s infinite;
}

.recording-hint-text {
  font-size: $zx-font-caption;
  color: $uni-color-error;
}

/* ====================== 多对话选择弹窗（左侧抽屉） ====================== */
.conv-mask {
  position: fixed;
  top: 0;
  left: 0;
  right: 0;
  bottom: 0;
  /* 高于悬浮 TabBar（999），抽屉打开时整层压住底栏，避免两套导航叠在一起 */
  z-index: 1000;
  background: $zx-black-400;
  display: flex;
  align-items: stretch;
  justify-content: flex-start;
}

.conv-panel {
  width: 78vw;
  max-width: 620rpx;
  height: 100%;
  background: linear-gradient(180deg, $ai-bg-soft 0%, $ai-bg-page 26%);
  border-radius: 0 40rpx 40rpx 0;
  padding: calc(88rpx + var(--safe-top)) 24rpx calc(24rpx + env(safe-area-inset-bottom));
  display: flex;
  flex-direction: column;
  box-shadow: 16rpx 0 56rpx $zx-black-120;
  animation: zxConversationIn 0.26s cubic-bezier(0.22, 1, 0.36, 1);
}

.conv-panel-head {
  display: flex;
  align-items: flex-start;
  margin-bottom: 24rpx;
  padding: 0 4rpx;
}

.conv-head-text {
  flex: 1;
  min-width: 0;
}

.conv-panel-title {
  display: block;
  font-size: $zx-font-headline;
  font-weight: 800;
  color: $ai-text-main;
  letter-spacing: -0.8rpx;
}

.conv-panel-sub {
  display: block;
  margin-top: 8rpx;
  font-size: $zx-font-caption;
  color: $ai-text-sub;
}

/* 新建对话：整行主按钮，替代原小胶囊 */
.conv-new-btn {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 8rpx;
  height: 88rpx;
  border-radius: 24rpx;
  background: linear-gradient(135deg, $uni-color-primary, $ai-gradient-end);
  box-shadow: 0 10rpx 28rpx $zx-primary-200;
  margin-bottom: 28rpx;
  transition: transform 0.18s ease, box-shadow 0.18s ease;
}

.conv-new-btn:active {
  transform: scale(0.98);
  box-shadow: 0 4rpx 16rpx $zx-primary-200;
}

.conv-new-icon {
  font-size: $zx-font-subtitle;
  font-weight: 700;
  color: $uni-text-color-inverse;
  line-height: 1;
}

.conv-new-text {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color-inverse;
}

.conv-list {
  flex: 1;
  min-height: 0;
}

.conv-list-label {
  padding: 0 8rpx 12rpx;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $ai-text-sub;
  letter-spacing: 0.4rpx;
}

.conv-item {
  display: flex;
  align-items: center;
  gap: 16rpx;
  padding: 20rpx 20rpx 20rpx 16rpx;
  border-radius: 24rpx;
  margin-bottom: 12rpx;
  background: $ai-bg-page;
  border: 1rpx solid $ai-border;
  box-shadow: 0 2rpx 10rpx $zx-black-30;
  transition: background 0.18s ease, border-color 0.18s ease, transform 0.18s ease;
}

.conv-item:active {
  transform: scale(0.985);
}

.conv-item--active {
  background: $ai-bg-soft;
  border-color: $zx-primary-200;
  box-shadow: none;
}

.conv-item-mark {
  width: 8rpx;
  height: 56rpx;
  border-radius: 8rpx;
  background: $zx-black-60;
  flex-shrink: 0;
}

.conv-item--active .conv-item-mark {
  background: $uni-color-primary;
}

.conv-item-body {
  flex: 1;
  min-width: 0;
}

.conv-item-top {
  display: flex;
  align-items: center;
  gap: 12rpx;
}

.conv-item-title {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $ai-text-body;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.conv-item--active .conv-item-title {
  color: $uni-color-primary;
}

.conv-item-time {
  flex-shrink: 0;
  font-size: $zx-font-micro;
  color: $ai-text-sub;
}

.conv-item-preview {
  display: block;
  margin-top: 6rpx;
  font-size: $zx-font-caption;
  color: $ai-text-sub;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.conv-panel-foot {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 10rpx;
  padding-top: 20rpx;
  border-top: 1rpx solid $zx-black-40;
  margin-top: 16rpx;
}

.conv-foot-dot {
  width: 8rpx;
  height: 8rpx;
  border-radius: 50%;
  background: $uni-color-success;
}

.conv-foot-text {
  font-size: $zx-font-micro;
  color: $ai-text-sub;
}
</style>
