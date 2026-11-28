import { describe, expect, it } from 'vitest'
import { readFileSync } from 'node:fs'

const source = (relative: string) => readFileSync(new URL(relative, import.meta.url), 'utf8')
const dashboard = () => source('./Dashboard.vue')
const tickets = () => source('./ops/TicketSystem.vue')
const monitor = () => source('./monitor/MonitorView.vue')
const feedback = () => source('./../components/LoadFeedback.vue')

describe('TO-01 · 运营大盘超时/刷新失败反馈', () => {
  it('TO-01-1 大盘接入 LoadFeedback 并绑定页面内重试', () => {
    const text = dashboard()
    expect(text).toContain('<LoadFeedback :state="fb"')
    expect(text).toContain('@retry="onRetryLoad"')
  })

  it('TO-01-2 大盘 load 调用 begin / success / fail 三态状态机', () => {
    const text = dashboard()
    expect(text).toContain("fbDispatch({ type: 'begin' })")
    expect(text).toContain("fbDispatch({ type: 'success', hasData: true })")
    expect(text).toContain("fbDispatch({ type: 'fail', err: e, hasStaleData: hasOld })")
  })

  it('TO-01-3 catch 分支保留旧数据时明确进入 stale，不静默吞错', () => {
    const text = dashboard()
    expect(text).toMatch(/const hasOld = raw\.value[\s\S]{0,200}Object\.keys\(raw\.value\)\.length > 0/)
    expect(text).toMatch(/catch \(e\)[\s\S]{0,500}hasStaleData: hasOld/)
  })

  it('TO-01-4 retry 仅在状态机进入 loading 后重新加载', () => {
    const text = dashboard()
    expect(text).toMatch(/function onRetryLoad\(\)[\s\S]{0,200}type: 'retry'[\s\S]{0,200}phase === 'loading'[\s\S]{0,100}load\(\)/)
  })
})

describe('TO-02 · 工单系统超时/刷新失败反馈', () => {
  it('TO-02-1 工单接入 LoadFeedback 并绑定页面内重试', () => {
    const text = tickets()
    expect(text).toContain('<LoadFeedback :state="fb"')
    expect(text).toContain('@retry="onRetry"')
  })

  it('TO-02-2 工单 load 调用 begin / success / fail 三态状态机', () => {
    const text = tickets()
    expect(text).toContain("fbDispatch({ type: 'begin' })")
    expect(text).toContain("fbDispatch({ type: 'success', hasData })")
    expect(text).toContain("fbDispatch({ type: 'fail', err: e, hasStaleData: hasOld })")
  })

  it('TO-02-3 工单 catch 不依赖瞬时 toast，而进入可重试错误态', () => {
    const text = tickets()
    const catchBlock = text.match(/catch \(e\)[\s\S]{0,350}/)?.[0] || ''
    expect(catchBlock).toContain("type: 'fail'")
    expect(catchBlock).not.toContain('ElMessage.error')
  })

  it('TO-02-4 retry 仅在状态机进入 loading 后重新加载', () => {
    const text = tickets()
    expect(text).toMatch(/function onRetry\(\)[\s\S]{0,200}type: 'retry'[\s\S]{0,200}phase === 'loading'[\s\S]{0,100}load\(\)/)
  })
})

describe('TO-03 · 持久错误与重试入口可访问', () => {
  it('TO-03-1 LoadFeedback 的 error 态使用 role=alert 并持久渲染', () => {
    const text = feedback()
    expect(text).toContain('role="alert"')
    expect(text).toContain('fb-error')
  })

  it('TO-03-2 重试是原生 button 并触发 retry 事件', () => {
    const text = feedback()
    expect(text).toContain('<button type="button" class="fb-btn fb-btn--retry" @click="$emit(\'retry\')">重试</button>')
  })

  it('TO-03-3 stale 模式明确提示刷新失败且数据可能过期', () => {
    const text = feedback()
    expect(text).toContain('刷新失败')
    expect(text).toContain('数据可能已过期')
    expect(text).toContain('重试刷新')
  })
})

describe('TO-04 · 监控部分失败重试', () => {
  it('TO-04-1 具名超时横幅存在时必须真正重新加载，不允许 ready 态 no-op', () => {
    const text = monitor()
    expect(text).toMatch(
      /function onRetryAll\(\)[\s\S]{0,240}partialFailure[\s\S]{0,160}fbDispatch\(\{ type: 'retry' \}\)[\s\S]{0,180}if \(fb\.phase === 'loading' \|\| partialFailure\) load\(\)/
    )
  })
})
