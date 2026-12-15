/**
 * AI 助手 API 封装
 *
 * 对接后端 AI 底座（独立端口，全局前缀 /api，默认 http://localhost:3016）。
 * JWT 复用现有商户端登录态（merchant_token）。
 *
 * 接口契约（AI 底座，详见 docs/ai-base/）：
 *  - POST {AI_BASE_URL}/api/chat — SSE 流式对话（请求体 {message, conversationId?}）
 *  - POST {AI_BASE_URL}/api/chat/confirmations/:confirmationId/confirm — 确认执行
 *  - POST {AI_BASE_URL}/api/chat/confirmations/:confirmationId/cancel — 取消
 *
 * SSE 事件格式（每行 data: {JSON}\n\n）：
 *  - {"type":"text","content":"增量文本"}
 *  - {"type":"tool_start","tool":"工具名"}
 *  - {"type":"tool_result","tool":"工具名","success":true,"data":{...},"preview":{...},"confirmationId":"xxx"}
 *  - {"type":"done","conversationId":"xxx"}
 *  - {"type":"error","message":"错误描述"}
 *
 * 实现说明：
 *  - H5 端使用 fetch + ReadableStream 解析 SSE 流（POST 不能使用 EventSource）
 *  - 小程序/App 端 fetch 不可用，降级为 uni.request 一次性获取完整响应后本地解析 SSE
 *    （TODO：后续可接入 uni.connectSocket / 云函数中转实现真流式）
 *  - 中止模型按端分两套（QODER-25）：H5 用 fetch 的 AbortSignal；小程序/App 用
 *    uni.request 返回的 RequestTask.abort()。详见 AiChatControls。
 *
 * @author 阿澈
 */

// H5 使用 Vite 环境变量（VITE_AI_BASE_URL=/ai-api），其他平台（App）使用生产 AI 代理地址
// 使用 IIFE 包裹避免 vue-tsc 误报重复声明（uni-app 编译器会按平台去除无用分支）
const AI_BASE_URL: string = (() => {
  // #ifdef H5
  return (
    import.meta.env.VITE_AI_BASE_URL ||
    (import.meta.env.DEV ? '/ai-api' : 'https://m.onepan.cn/ai-api')
  )
  // #endif
  // #ifndef H5
  return 'https://m.onepan.cn/ai-api'
  // #endif
})()

// 直接调用（SSE 流式降级 / 模型列表 / 写操作确认 / TTS）确需绕过 Promise 型统一入口，
// 但请求头必须复用统一 JSON 构建器，保证 Content-Type + 鉴权 / 租户头 / CSRF 与 request.ts 同源（★ QODER-29 MO-29）。
import { buildJsonHeaders } from '../request'

/** 构造带鉴权的 JSON 请求头（★ MOBILE-29F1：AI 底座全是 JSON 请求体，走 JSON 构建器；与 uploadFile/downloadFile 的安全头构建器分流） */
function buildHeaders(): Record<string, string> {
  return buildJsonHeaders()
}

// ====================== SSE 事件类型定义 ======================

/** 文本增量事件 */
export interface AiChatTextEvent {
  type: 'text'
  content: string
}

/** 工具开始调用事件 */
export interface AiChatToolStartEvent {
  type: 'tool_start'
  tool: string
}

/** 写操作预览结构（tool_result 事件携带，前端渲染确认卡片） */
export interface AiToolPreview {
  operation: string
  summary: string
  details: Record<string, unknown>
}

/** 工具执行结果事件（含写操作预览卡片数据） */
export interface AiChatToolResultEvent {
  type: 'tool_result'
  tool: string
  success: boolean
  data?: unknown
  preview?: AiToolPreview
  confirmationId?: string
}

/** 对话结束事件 */
export interface AiChatDoneEvent {
  type: 'done'
  conversationId: string
}

/** 错误事件 */
export interface AiChatErrorEvent {
  type: 'error'
  message: string
}

/** SSE 事件联合类型 */
export type AiChatEvent =
  | AiChatTextEvent
  | AiChatToolStartEvent
  | AiChatToolResultEvent
  | AiChatDoneEvent
  | AiChatErrorEvent

/** 对话请求参数 */
export interface AiChatParams {
  message: string
  conversationId?: string
  /** 对话级模型标识（可选；内置/外部模型名，覆盖租户默认） */
  model?: string
  /** 执行模式（可选）：react=单Agent循环（默认）/ graph=有状态图 */
  mode?: 'react' | 'graph'
  /** graph 模式下的图 ID（如 sale_create_graph） */
  graphId?: string
  /** 工具作用域（可选）：mgmt=管理系统租户域（默认）/ platform=总台域 */
  scope?: 'mgmt' | 'platform'
  /** 图片（可选）：base64 或 data URL，后端视觉模型生成描述并入上下文 */
  image?: string
}

/** SSE 事件回调集合 */
export interface AiChatHandlers {
  /** 文本增量 */
  onText: (content: string) => void
  /** 工具开始调用 */
  onToolStart: (tool: string) => void
  /** 工具执行结果（含写操作预览） */
  onToolResult: (event: AiChatToolResultEvent) => void
  /** 对话结束 */
  onDone: (conversationId: string) => void
  /** 错误 */
  onError: (message: string) => void
}

// ====================== SSE 解析工具 ======================

/**
 * 解析单个 SSE 数据行（data: {JSON}），解析失败返回 null
 */
export function parseSseData(line: string): AiChatEvent | null {
  const trimmed = line.trim()
  if (!trimmed.startsWith('data:')) return null
  const payload = trimmed.slice(5).trim()
  if (!payload) return null
  try {
    return JSON.parse(payload) as AiChatEvent
  } catch {
    return null
  }
}

/** HTTP 2xx 均视为成功（AI 对话接口正常返回 201 Created + SSE） */
export function isAiHttpSuccess(statusCode: number): boolean {
  return Number.isFinite(statusCode) && statusCode >= 200 && statusCode < 300
}

/**
 * 兼容不同平台 uni.request 对响应体的处理：
 * - 正常 SSE 为原始字符串；
 * - 个别代理/基础库可能把单条事件解析成对象；
 * - 空响应保持为空串。
 */
export function normalizeAiResponseText(data: unknown): string {
  if (typeof data === 'string') return data
  if (data == null) return ''
  if (typeof data === 'object' && !Array.isArray(data)) {
    const obj = data as Record<string, unknown>
    if (typeof obj.data === 'string') return obj.data
    if (typeof obj.type === 'string') return `data: ${JSON.stringify(obj)}`
  }
  try {
    return JSON.stringify(data)
  } catch {
    return String(data)
  }
}

/**
 * 解析一段 SSE 文本（可能含多个 data 行），逐事件分发到回调
 * @param text 一段 SSE 原始文本（不含事件分隔空行）
 * @param handlers 事件回调集合
 * @returns 成功解析并分发的事件数量
 */
export function dispatchSseText(text: string, handlers: AiChatHandlers): number {
  const lines = text.replace(/\r\n?/g, '\n').split('\n')
  let count = 0
  for (const line of lines) {
    const event = parseSseData(line)
    if (!event) continue
    count += 1
    switch (event.type) {
      case 'text':
        handlers.onText(event.content)
        break
      case 'tool_start':
        handlers.onToolStart(event.tool)
        break
      case 'tool_result':
        handlers.onToolResult(event)
        break
      case 'done':
        handlers.onDone(event.conversationId)
        break
      case 'error':
        handlers.onError(event.message)
        break
    }
  }
  return count
}

function buildSseHeaders(): Record<string, string> {
  return buildJsonHeaders({ Accept: 'text/event-stream' })
}

// ====================== H5 端：fetch + ReadableStream 流式实现 ======================

/**
 * H5 端：fetch + ReadableStream 解析 SSE 流
 * POST 请求无法使用 EventSource，只能通过 fetch 手动读取响应流并按行解析
 */
async function streamChatH5(
  params: AiChatParams,
  handlers: AiChatHandlers,
  signal?: AbortSignal
): Promise<void> {
  const res = await fetch(`${AI_BASE_URL}/api/chat`, {
    method: 'POST',
    headers: buildSseHeaders(),
    body: JSON.stringify(params),
    signal
  })

  if (!res.ok) {
    const errorText = await res.text().catch(() => '')
    const message = errorText || `对话请求失败（HTTP ${res.status}）`
    handlers.onError(message)
    throw new Error(message)
  }
  if (!res.body) {
    const message = '服务器未返回流式响应'
    handlers.onError(message)
    throw new Error(message)
  }

  const reader = res.body.getReader()
  const decoder = new TextDecoder('utf-8')
  let buffer = ''

  try {
    for (;;) {
      const { done, value } = await reader.read()
      if (done) break
      buffer += decoder.decode(value, { stream: true })
      // SSE 事件以空行（\n\n）分隔，逐个切分解析
      let sepIndex = buffer.indexOf('\n\n')
      while (sepIndex !== -1) {
        const chunk = buffer.slice(0, sepIndex)
        buffer = buffer.slice(sepIndex + 2)
        dispatchSseText(chunk, handlers)
        sepIndex = buffer.indexOf('\n\n')
      }
    }
    // 处理末尾残留（响应无 \n\n 结尾的情况）
    if (buffer.trim()) {
      dispatchSseText(buffer, handlers)
    }
  } catch (err) {
    // 主动 abort 中断流不视为错误
    if (!(signal && signal.aborted)) {
      throw err
    }
  }
}

// ====================== 非 H5 端：uni.request 降级实现 ======================

/**
 * 非 H5 端：uni.request 一次性获取完整响应后本地解析 SSE（降级方案）
 *
 * QODER-25 中止收口：本路径原先直接丢弃调用方的中止意图（uni.request 返回的 RequestTask
 * 从未被持有），页面点「停止生成」只改 UI、请求仍在跑。现把 RequestTask 的 abort() 入口
 * 通过 registerCancel 交回调用方，取消即真实中止底层请求。
 * RequestTask 无 abort 能力时（极老基础库）registerCancel 回传 null，由调用方明确告知
 * 「本端无法中止」，不得静默假装已停止。
 *
 * TODO: 小程序/App 端如需真流式体验，可接入 uni.connectSocket(WebSocket 代理)
 *       或云函数中转 SSE，当前先保证功能可用
 */
function streamChatLegacy(
  params: AiChatParams,
  handlers: AiChatHandlers,
  registerCancel?: (cancel: (() => void) | null) => void
): Promise<void> {
  return new Promise<void>((resolve, reject) => {
    // 主动取消标记：abort() 后 uni.request 走 fail 回调，那不是网络错误
    let cancelledByUser = false
    const headers = buildSseHeaders()
    const task = uni.request({
      url: `${AI_BASE_URL}/api/chat`,
      method: 'POST',
      data: {
        message: params.message,
        ...(params.conversationId ? { conversationId: params.conversationId } : {}),
        ...(params.model ? { model: params.model } : {}),
        ...(params.mode ? { mode: params.mode } : {}),
        ...(params.graphId ? { graphId: params.graphId } : {}),
        ...(params.scope ? { scope: params.scope } : {}),
        ...(params.image ? { image: params.image } : {})
      },
      header: headers,
      responseType: 'text',
      // 真机模型/工具链可能多次调用，30s 内未结束不应直接判死
      timeout: 300000,
      success: (res) => {
        if (!isAiHttpSuccess(res.statusCode)) {
          const raw = normalizeAiResponseText(res.data)
          let message = raw || `对话请求失败（HTTP ${res.statusCode}）`
          try {
            const parsed = JSON.parse(raw) as { message?: string; msg?: string; error?: string }
            message = parsed.message || parsed.msg || parsed.error || message
          } catch {
            // 非 JSON 错误体保留原文
          }
          handlers.onError(message)
          reject(new Error(message))
          return
        }
        const text = normalizeAiResponseText(res.data)
        const eventCount = dispatchSseText(text, handlers)
        if (eventCount === 0) {
          const message = 'AI 服务返回了无法解析的响应'
          handlers.onError(message)
          reject(new Error(message))
          return
        }
        resolve()
      },
      fail: () => {
        // 用户主动取消：与 H5 端 fetch abort 同语义 —— 不报错、不算网络失败
        if (cancelledByUser) {
          resolve()
          return
        }
        const message = '网络连接失败，请检查网络'
        handlers.onError(message)
        reject(new Error(message))
      }
    })
    if (registerCancel) {
      if (task) {
        // RequestTask.abort() 是 uni.request 返回值的既定能力，取消即真实中止底层请求
        registerCancel(() => {
          cancelledByUser = true
          task.abort()
        })
      } else {
        // 拿不到 RequestTask ⇒ 明确回传 null，调用方须显式告知用户本端无法中止，
        // 不得把 UI 标成「已停止」而请求继续跑
        registerCancel(null)
      }
    }
  })
}

// ====================== 对外统一入口 ======================

/**
 * 发起 SSE 流式对话的平台中止通道（QODER-25 按端收口）
 *
 * - `signal`：**仅 H5** 有意义。H5 用 fetch + ReadableStream，fetch 原生支持 AbortSignal。
 * - `registerCancel`：**仅非 H5**（小程序 / App）有意义。这两端走 uni.request，
 *   其返回值 RequestTask 才有 abort()；`signal` 在本路径根本不被消费，
 *   因此必须用这条独立通道把真实取消入口交回调用方（小程序/App 的 uni.request 不认 AbortSignal）。
 *
 * 两个字段各归各端，由调用方用条件编译只填本端那一个；不得在小程序/App 里
 * 靠 AbortController 假装能中止。
 */
export interface AiChatControls {
  signal?: AbortSignal
  registerCancel?: (cancel: (() => void) | null) => void
}

/**
 * 发起 SSE 流式对话（平台自适应）
 *
 * @param params 对话参数（message / conversationId）
 * @param handlers 事件回调集合
 * @param controls 按端的中止通道（H5 走 signal，小程序/App 走 registerCancel）
 * @returns 对话结束或出错时 resolve/reject
 */
export function streamChat(
  params: AiChatParams,
  handlers: AiChatHandlers,
  controls: AiChatControls = {}
): Promise<void> {
  return (() => {
    // #ifdef H5
    return streamChatH5(params, handlers, controls.signal)
    // #endif
    // #ifndef H5
    return streamChatLegacy(params, handlers, controls.registerCancel)
    // #endif
  })()
}

// ====================== 模型列表（对话级模型切换） ======================

/** 可用模型选项 */
export interface AiModelOption {
  value: string
  label: string
  type: 'builtin' | 'external'
}

/** 模型列表响应 */
export interface AiModelsResponse {
  default: string
  models: AiModelOption[]
}

/** 归一模型选择：只选择服务端真实返回的模型，失败时留空交由服务端使用默认模型 */
export function resolveAiModelSelection(response: AiModelsResponse | null | undefined): {
  models: AiModelOption[]
  selected: string
} {
  const models = Array.isArray(response?.models)
    ? response.models.filter(
        (item): item is AiModelOption =>
          !!item && typeof item.value === 'string' && item.value.trim().length > 0
      )
    : []
  const preferred = String(response?.default || '').trim()
  const selected = models.some((item) => item.value === preferred)
    ? preferred
    : models[0]?.value || ''
  return { models, selected }
}

/**
 * 获取当前租户可用模型列表（内置 + 启用外部模型）与默认模型
 * 平台自适应：H5 用 fetch，其他端用 uni.request
 */
export function fetchAiModels(): Promise<AiModelsResponse> {
  return (() => {
    // #ifdef H5
    return fetch(`${AI_BASE_URL}/api/chat/models`, {
      headers: buildJsonHeaders({ Accept: 'application/json' })
    }).then(
      async (r) => {
        if (!r.ok) {
          const text = await r.text().catch(() => '')
          let message = text
          try {
            const parsed = JSON.parse(text) as { message?: string; msg?: string; error?: string }
            message = parsed.message || parsed.msg || parsed.error || text
          } catch {
            // 非 JSON 错误体保留原始文本
          }
          throw new Error(message || `获取模型列表失败（HTTP ${r.status}）`)
        }
        const data = (await r.json()) as AiModelsResponse
        if (!data || !Array.isArray(data.models)) {
          throw new Error('模型列表响应格式异常')
        }
        return data
      }
    )
    // #endif
    // #ifndef H5
    return new Promise<AiModelsResponse>((resolve, reject) => {
      uni.request({
        url: `${AI_BASE_URL}/api/chat/models`,
        method: 'GET',
        header: buildJsonHeaders({ Accept: 'application/json' }),
        success: (res) => {
          if (!isAiHttpSuccess(res.statusCode)) {
            const d = res.data as { message?: string; msg?: string; error?: string } | undefined
            reject(new Error(d?.message || d?.msg || d?.error || `获取模型列表失败（HTTP ${res.statusCode}）`))
            return
          }
          const data = res.data as AiModelsResponse
          if (!data || !Array.isArray(data.models)) {
            reject(new Error('模型列表响应格式异常'))
            return
          }
          resolve(data)
        },
        fail: () => reject(new Error('模型列表请求失败')),
      })
    })
    // #endif
  })()
}

// ====================== 写操作确认 / 取消 ======================

/** 确认/取消操作结果 */
export interface AiConfirmResult {
  success: boolean
  data?: unknown
  operationId?: string
  message?: string
  error?: string
  suggestion?: string
}

/**
 * 对写操作预览发起确认/取消请求（非流式，uni.request 即可，全平台可用）
 * @param confirmationId 待确认记录 ID（tool_result 事件下发）
 * @param action confirm（确认执行）/ cancel（取消）
 */
function requestConfirmation(
  confirmationId: string,
  action: 'confirm' | 'cancel'
): Promise<AiConfirmResult> {
  return new Promise<AiConfirmResult>((resolve, reject) => {
    uni.request({
      url: `${AI_BASE_URL}/api/chat/confirmations/${confirmationId}/${action}`,
      method: 'POST',
      header: buildHeaders(),
      success: (res) => {
        if (res.statusCode >= 200 && res.statusCode < 300) {
          resolve((res.data ?? {}) as AiConfirmResult)
          return
        }
        const data = res.data as AiConfirmResult | undefined
        const message = data?.error || data?.message || `请求失败（HTTP ${res.statusCode}）`
        reject(new Error(message))
      },
      fail: () => {
        reject(new Error('网络连接失败，请检查网络'))
      }
    })
  })
}

/** 确认执行写操作 */
export function confirmAiOperation(confirmationId: string): Promise<AiConfirmResult> {
  return requestConfirmation(confirmationId, 'confirm')
}

/** 取消写操作 */
export function cancelAiOperation(confirmationId: string): Promise<AiConfirmResult> {
  return requestConfirmation(confirmationId, 'cancel')
}

/**
 * 文本转语音（TTS）：调 AI 底座 /api/voice/tts（微软 Edge TTS，返回 mp3 base64）
 * 手机端语音对话「语音输入 → AI 回复 → 语音播报」闭环的输出环节。
 */
export function voiceTts(text: string): Promise<{
  code: string
  msg: string
  data?: { audio: string; format: string }
} | null> {
  if (!text.trim()) return Promise.resolve(null)
  return new Promise((resolve) => {
    uni.request({
      url: `${AI_BASE_URL}/api/voice/tts`,
      method: 'POST',
      header: buildHeaders(),
      data: { text },
      timeout: 20000,
      success: (res) => {
        if (res.statusCode < 200 || res.statusCode >= 300) {
          resolve(null)
          return
        }
        resolve((res.data as { code: string; msg: string; data?: { audio: string; format: string } }) || null)
      },
      fail: () => resolve(null),
    })
  })
}

/** AI 助手 API 集合 */
export const aiApi = {
  streamChat,
  fetchModels: fetchAiModels,
  confirm: confirmAiOperation,
  cancel: cancelAiOperation,
  voiceTts
}
