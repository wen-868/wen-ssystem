/**
 * 移动端 APP 更新检查（总台「版本发布」）
 *
 * - APP 端：发布 .wgt 热更新包 → 下载并**实算 SHA-256 校验通过**后重启；无 wgt 包 → 提示去下载新安装包
 * - H5 端：提示刷新页面
 *
 * ★ QODER-24（MO-14）热更新安全卡改造要点（判据全部集中在 `src/config/update-security.ts`，本文件只接线）：
 *  1. 版本提示改为**纯函数 semver 判据**：远端必须是合法 semver 且严格高于本地才提示；
 *     等值、降级、非法（含 `v` 前缀）一律不提示（旧实现只做 `versionName === currentVersion` 等值比较）。
 *  2. `packageUrl` 只接受 `https:` + 无 userinfo + 非 IP + 标准端口 + **主机与运行时 API 基址同源** +
 *     路径以 `.wgt` 结尾；其余拒装。
 *  3. `packageSha256` **缺失 / 非 64 位 hex / 下载后实算不一致 ⇒ 删除临时文件并拒绝安装**（失败关闭）。
 *     版本接口下发 `packageSha256` 与 `packageSize`；任一校验不通过均不得安装。
 *  4. 摘要**实算下载文件的原始字节**（`plus.io.resolveLocalFileSystemURL` + `plus.io.FileReader.readAsDataURL`
 *     ⇒ `dataUrlToBytes` ⇒ 复用 `utils/crypto.ts` 的纯 JS `sha256`），不校验长度、不校验首尾片段；
 *     读不到字节的端（H5 / 小程序 / 任何 plus.io 失败分支）**一律不安装**，不用 toast"提示不支持"冒充校验完成。
 *  5. `updateUrl` 必须 `https:` 且主机命中集中白名单（`update-security.ts` 的 OFFICIAL_UPDATE_HOSTS ∪ 运行时 API 主机）
 *     才允许 `plus.runtime.openURL`。
 *  6. 安装不再使用 force 直装：`plus.runtime.install` 的 options 改为 `{ force: false }`，
 *     且只有实算摘要与下发摘要一致后才会走到安装（semver 闸已保证只装严格更高的版本）。
 */
import { API_BASE_H5, API_BASE_NATIVE } from '../config/env'
import { APP_VERSION } from '../config/version'
import { request, buildSecureHeaders } from '../api/request'
import {
  dataUrlToBytes,
  decideUpdateAction,
  verifyPackageBytes,
  type UpdateDecision,
} from '../config/update-security'

// 版本唯一来源：config/version.ts（发版时与 manifest/package 一并通过漂移测试校验；APP 端实际以 plus.runtime.version 为准）
const H5_LOCAL_VERSION = APP_VERSION

/**
 * 后端 `/app/version/app_mobile` 下发的最新版本对象。
 * 字段缺失时仍按既有安全策略失败关闭（不安装、不误导）。
 */
interface LatestAppVersion {
  versionName: string
  versionCode?: number
  minVersionCode?: number
  isForce?: boolean
  updateUrl: string
  packageUrl: string
  updateNote?: string
  packageSha256?: string | null
  packageSize?: number | null
}

export interface UpdateCheckResult {
  state: 'latest' | 'update' | 'error'
  versionName?: string
  kind?: UpdateDecision['kind']
  force?: boolean
  message?: string
}

/** 当前运行版本：APP 取原生版本，H5 取与安装包同步的本地版本 */
export function getCurrentVersion(): string {
  return currentVersion()
}

function formatPackageSize(bytes?: number | null): string {
  const n = Number(bytes)
  if (!Number.isFinite(n) || n <= 0) return ''
  if (n >= 1024 * 1024) return `${(n / 1024 / 1024).toFixed(2)} MB`
  if (n >= 1024) return `${(n / 1024).toFixed(0)} KB`
  return `${n} B`
}

function resolveBase(): string {
  let base = API_BASE_NATIVE
  // #ifdef H5
  base = API_BASE_H5
  // #endif
  return base
}

function currentVersion(): string {
  let version = H5_LOCAL_VERSION
  // #ifdef APP-PLUS
  try {
    version = (plus.runtime.version || H5_LOCAL_VERSION) as string
  } catch {
    version = H5_LOCAL_VERSION
  }
  // #endif
  return version
}

/** H5 端同源判定所需的运行时来源；App / 小程序端由绝对 API 基址解析主机，返回空串即可 */
function runtimeOrigin(): string {
  let origin = ''
  // #ifdef H5
  try {
    origin = window.location.origin
  } catch {
    origin = ''
  }
  // #endif
  return origin
}

/**
 * 删除下载下来的临时包（任何校验失败分支都必须调用，失败也不阻断拒装结论）。
 */
function removeTempPackage(filePath: string, done: () => void): void {
  let handled = false
  // #ifdef APP-PLUS
  handled = true
  try {
    plus.io.resolveLocalFileSystemURL(
      filePath,
      (entry: any) => {
        entry.remove(
          () => done(),
          () => done()
        )
      },
      () => done()
    )
  } catch {
    done()
  }
  // #endif
  if (!handled) done()
}

/**
 * 读下载文件的**原始字节**（非首尾片段、非长度）。
 * 任何一步失败 ⇒ 回调 `null`，调用方据此**失败关闭不安装**；
 * 非 APP 端（H5 / 小程序）没有该原生能力，同样返回 `null` ⇒ 不安装。
 */
function readPackageBytes(tempFilePath: string, onBytes: (bytes: Uint8Array | null) => void): void {
  let handled = false
  // #ifdef APP-PLUS
  handled = true
  try {
    plus.io.resolveLocalFileSystemURL(
      tempFilePath,
      (entry: any) => {
        entry.file(
          (file: any) => {
            const reader = new plus.io.FileReader()
            reader.onload = () => {
              onBytes(dataUrlToBytes(String(reader.result ?? '')))
            }
            reader.onerror = () => onBytes(null)
            reader.readAsDataURL(file)
          },
          () => onBytes(null)
        )
      },
      () => onBytes(null)
    )
  } catch {
    onBytes(null)
  }
  // #endif
  if (!handled) onBytes(null)
}

/**
 * 确保交给 plus.runtime.install 的文件带 `.wgt` 扩展名。
 * uni.downloadFile 在 App 端的临时文件名可能不带原始后缀，而 HTML5+ 只按扩展名识别 wgt 安装包；
 * 因此无 `.wgt` 后缀时复制到 `_doc/` 下重新命名为 `.wgt` 再安装。
 */
function prepareWgtInstallPath(tempFilePath: string, onReady: (path: string | null) => void): void {
  let handled = false
  // #ifdef APP-PLUS
  handled = true
  try {
    plus.io.resolveLocalFileSystemURL(
      tempFilePath,
      (entry: any) => {
        plus.io.resolveLocalFileSystemURL(
          '_doc/',
          (docDir: any) => {
            const fileName = `zhixiang-update-${Date.now()}.wgt`
            entry.copyTo(
              docDir,
              fileName,
              (copied: any) => {
                try {
                  const localUrl = typeof copied.toLocalURL === 'function' ? copied.toLocalURL() : copied.toURL()
                  onReady(localUrl || `_doc/${fileName}`)
                } catch {
                  onReady(`_doc/${fileName}`)
                }
              },
              () => onReady(null)
            )
          },
          () => onReady(null)
        )
      },
      () => onReady(null)
    )
  } catch {
    onReady(null)
  }
  // #endif
  if (!handled) onReady(null)
}

/** 只有通过 `verifyPackageBytes`（实算摘要与下发摘要一致）后才会走到这里 */
function installVerifiedWgt(tempFilePath: string): void {
  let handled = false
  // #ifdef APP-PLUS
  handled = true
  prepareWgtInstallPath(tempFilePath, (installPath) => {
    if (!installPath) {
      uni.hideLoading()
      uni.showToast({ title: '更新文件准备失败，请稍后重试', icon: 'none' })
      return
    }
    let finalPath = installPath
    try {
      const absolutePath = plus.io.convertLocalFileSystemURL(installPath)
      if (absolutePath) finalPath = absolutePath
    } catch { /* 保留原始本地 URL */ }
    plus.runtime.install(
      finalPath,
      // 未验包不再直装：本函数只在校验通过后被调用；force 关闭，同版本/降级包由运行时直接拒装
      { force: false },
      () => {
        uni.hideLoading()
        uni.showToast({ title: '新版本已安装，正在重启', icon: 'none' })
        setTimeout(() => {
          try {
            plus.runtime.restart()
          } catch { /* 忽略重启失败 */ }
        }, 800)
      },
      (err: any) => {
        uni.hideLoading()
        const code = err?.code != null ? String(err.code) : ''
        uni.showToast({ title: code ? `安装未完成（${code}），请稍后重试` : '安装未完成，请稍后重试', icon: 'none' })
      }
    )
  })
  // #endif
  if (!handled) {
    uni.hideLoading()
    uni.showToast({ title: '当前版本暂不支持自动安装，请手动更新', icon: 'none' })
  }
}

function downloadAndVerify(url: string, expectedSha256: string): void {
  uni.showLoading({ title: '正在下载更新 0%', mask: true })
  const task = uni.downloadFile({
    url,
    // ★ QODER-29 MO-29：更新包下载确需直接调用 uni.downloadFile（二进制流，非 Promise 型统一入口）。
    // ★ MOBILE-29F1：只用安全头构建器——绝不下发 Content-Type（响应类型由服务端决定；
    // 与上传同族，JSON 构建器误用到下载场景同样属于驳回根因）
    header: buildSecureHeaders(),
    success: (res) => {
      const tempFilePath = res.tempFilePath
      if (res.statusCode !== 200 || !tempFilePath) {
        uni.hideLoading()
        uni.showToast({ title: '下载失败，请稍后重试', icon: 'none' })
        return
      }
      uni.showLoading({ title: '正在准备更新…', mask: true })
      readPackageBytes(tempFilePath, (bytes) => {
        const verdict = verifyPackageBytes(bytes, expectedSha256)
        if (verdict.ok) {
          installVerifiedWgt(tempFilePath)
          return
        }
        // 失败关闭：删临时文件 + 拒绝安装（verdict.reason 已点名是"缺摘要/读不到字节/实算不一致"哪一种）
        removeTempPackage(tempFilePath, () => {
          uni.hideLoading()
          uni.showToast({ title: '更新文件校验失败，已取消更新', icon: 'none' })
        })
      })
    },
    fail: () => {
      uni.hideLoading()
      uni.showToast({ title: '下载失败，请稍后重试', icon: 'none' })
    },
  })
  if (task && typeof (task as any).onProgressUpdate === 'function') {
    let lastPct = -1
    ;(task as any).onProgressUpdate((res: any) => {
      const pct = Math.max(0, Math.min(100, Math.round(Number(res?.progress) || 0)))
      if (pct === lastPct) return
      lastPct = pct
      uni.showLoading({ title: `正在下载更新 ${pct}%`, mask: true })
    })
  }
}

/** 提示并（在校验通过后）安装 .wgt；仅使用 decideUpdateAction 产出的已校验包地址与摘要 */
function promptInstallWgt(data: LatestAppVersion, decision: UpdateDecision): void {
  // #ifdef APP-PLUS
  void data
  downloadAndVerify(decision.packageUrl, decision.expectedSha256)
  // #endif
}

/** 无可信 .wgt 通道时：只允许打开**白名单内**的下载页 */
function promptOpenUrl(data: LatestAppVersion, decision: UpdateDecision): void {
  let handled = false
  // #ifdef APP-PLUS
  handled = true
  uni.showToast({ title: `发现新版本 v${data.versionName}，正在打开下载页`, icon: 'none' })
  plus.runtime.openURL(decision.openUrl)
  // #endif
  if (!handled) promptRefresh(data)
}

/** 有新版本但没有任何可信更新通道：只告知，不做任何自动动作（不 openURL、不 install） */
function promptBlocked(data: LatestAppVersion): void {
  // #ifdef APP-PLUS
  uni.showToast({ title: `发现新版本 v${data.versionName}，请到「设置-系统更新」查看详情`, icon: 'none' })
  // #endif
}

function promptRefresh(data: LatestAppVersion): void {
  // #ifdef H5
  uni.showToast({ title: `发现新版本 v${data.versionName}，请手动刷新页面`, icon: 'none' })
  // #endif
  // 小程序端没有 .wgt 热更新与原生安装能力、读不到下载文件原始字节 ⇒ 不提示不安装（失败关闭）
  void data
}

function promptUpdateDialog(row: LatestAppVersion, decision: UpdateDecision): UpdateCheckResult {
  const force = !!row.isForce
  const lines: string[] = [`当前版本 v${currentVersion()} → 最新版本 v${row.versionName}`]
  const sizeText = formatPackageSize(row.packageSize)
  if (sizeText) lines.push(`安装包大小：${sizeText}`)
  const note = String(row.updateNote || '').trim()
  if (note) lines.push(`更新说明：\n${note}`)
  const confirmText = decision.kind === 'wgt' ? '立即更新' : decision.kind === 'open-url' ? '去下载' : '知道了'
  uni.showModal({
    title: force ? '版本更新' : '发现新版本',
    content: lines.join('\n'),
    showCancel: !force,
    cancelText: '稍后再说',
    confirmText,
    success: (res) => {
      if (!res.confirm) return
      if (decision.kind === 'wgt') promptInstallWgt(row, decision)
      else if (decision.kind === 'open-url') promptOpenUrl(row, decision)
      else promptBlocked(row)
    }
  })
  return {
    state: 'update',
    versionName: row.versionName,
    kind: decision.kind,
    force
  }
}

function handleAppUpdate(data: unknown): UpdateCheckResult {
  const decision = decideUpdateAction(data, {
    currentVersion: currentVersion(),
    apiBase: resolveBase(),
    runtimeOrigin: runtimeOrigin(),
  })
  // ① semver 判据：等值 / 降级 / 非法 ⇒ 不提示（旧实现在这里是"名字不等就提示"）
  if (!decision.prompt) return { state: 'latest', message: decision.reason }
  const row = data as LatestAppVersion
  return promptUpdateDialog(row, decision)
}

/** 启动/回前台时调用：检查是否有新版本；manual=true 用于「关于 / 系统更新」手动检查 */
export function checkAppUpdate(options: { manual?: boolean } = {}): Promise<UpdateCheckResult> {
  // 按操作系统平台请求对应安装包地址（android / ios / harmony）
  let arch = ''
  // #ifdef APP-PLUS
  try {
    const osName: string = (plus.os as any)?.name || ''
    if (osName.indexOf('Android') >= 0) arch = 'android'
    else if (osName.indexOf('iOS') >= 0 || osName.indexOf('iPhone') >= 0) arch = 'ios'
    else if (osName.indexOf('Harmony') >= 0 || osName.indexOf('鸿蒙') >= 0) arch = 'harmony'
  } catch { /* 忽略 */ }
  // #endif
  // ★ QODER-29 MO-29：版本检查是普通 GET，收口到统一请求入口（自动带鉴权 / 租户头 / CSRF，
  // 且经 HTTP 2xx 业务码判定）。属非关键后台请求 ⇒ silent：出错不打扰用户；
  // 网络错误 / 超时 / 非成功业务码 ⇒ reject 被 catch 静默吞掉，与旧实现"取不到 data 就不提示"结果等价。
  // 统一入口内部把成功信封的 data 解出后透传给 then，等价于旧代码的 `res.data.data`。
  const query = arch ? `?arch=${arch}` : ''
  return request<LatestAppVersion | null>({
    url: `/app/version/app_mobile${query}`,
    method: 'GET',
    timeout: 8000,
    silent: true
  })
    .then((data) => {
      // 判据全部交给纯函数 decideUpdateAction（含版本、包地址同源、摘要、白名单四组闸）
      const result = handleAppUpdate(data)
      if (options.manual && result.state === 'latest') {
        uni.showToast({ title: '已是最新版本', icon: 'none' })
      }
      return result
    })
    .catch((err) => {
      // 手动检查需要反馈；启动自动检查保持静默，不影响正常使用，也不清除登录态
      if (options.manual) {
        uni.showToast({ title: (err as Error)?.message || '检查更新失败，请稍后重试', icon: 'none' })
      }
      return { state: 'error', message: (err as Error)?.message || '检查更新失败' } as UpdateCheckResult
    })
}
