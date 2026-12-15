/**
 * 系统分享（H5 / 微信小程序 / App）统一入口
 *
 * 只负责调起系统分享或复制兜底；不生成分享链接、不调用后端。
 * 分享链接 / 卡片 OG 信息由分享服务接入后提供。
 */

export interface ShareTextPayload {
  title: string
  text: string
  /** 分享链接（可选；系统分享面板会带上，复制兜底也会拼进正文） */
  url?: string
}

export function shareText(payload: ShareTextPayload): void {
  let handled = false
  const { title, text, url } = payload
  const shareBody = url ? `${text}
${url}` : text

  const fallbackCopy = (tip: string) => {
    uni.setClipboardData({
      data: shareBody,
      success: () => uni.showToast({ title: tip, icon: 'none' }),
      fail: () => uni.showToast({ title: '分享失败，请重试', icon: 'none' }),
    })
  }

  // #ifdef H5
  const nav = navigator as any
  if (typeof nav.share === 'function') {
    nav.share({ title, text, ...(url ? { url } : {}) }).catch((err: any) => {
      if (err?.name === 'AbortError') return
      fallbackCopy('链接已复制，请粘贴到微信发送')
    })
    return
  }
  fallbackCopy('链接已复制，请粘贴到微信发送')
  handled = true
  // #endif

  // #ifdef MP-WEIXIN
  if (handled) return
  fallbackCopy('内容已复制，点右上角「···」发送给朋友')
  handled = true
  // #endif

  // #ifdef APP-PLUS
  if (handled) return
  const invokeShare = () => {
    if (typeof (uni as any)?.shareWithSystem === 'function') {
      (uni as any).shareWithSystem({
        type: 'text',
        summary: shareBody,
        href: url || '',
        success: () => {},
        fail: (err: any) => {
          console.warn('[share] uni.shareWithSystem 失败', err?.errMsg || err?.message || err)
          fallbackCopy('调起分享失败，链接已复制')
        },
      })
      return
    }
    const plus = (globalThis as any).plus || (typeof window !== 'undefined' ? (window as any).plus : null)
    if (!plus?.share?.sendWithSystem) {
      console.warn('[share] plus.share 不可用，请确认 manifest.json 的 app-plus.modules 已声明 Share 模块')
      fallbackCopy('链接已复制，请粘贴到微信发送')
      return
    }
    plus.share.sendWithSystem(
      { type: 'text', content: shareBody, href: url || '' },
      () => {},
      (err: any) => {
        console.warn('[share] sendWithSystem 失败', err?.code, err?.message)
        fallbackCopy('调起分享失败，链接已复制')
      }
    )
  }
  const plus = (globalThis as any).plus || (typeof window !== 'undefined' ? (window as any).plus : null)
  if (plus) {
    invokeShare()
  } else {
    try {
      document.addEventListener('plusready', invokeShare, { once: true })
      setTimeout(() => { if (!handled) invokeShare() }, 600)
    } catch {
      fallbackCopy('链接已复制，请粘贴到微信发送')
    }
  }
  return
  // #endif
}
