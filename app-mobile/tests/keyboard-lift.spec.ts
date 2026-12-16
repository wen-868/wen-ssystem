/**
 * MS-MOB-NATIVE-THEME-CENTER-01 · 键盘顶起参数与控制器
 *
 * 守护：clamp 0–92px、2px 量化、lerp 0.22、进入 40px / 退出 20px 迟滞、
 * 位移组整体移动（单组元素 transform）、非 H5 / 无 DOM 失败关闭且不抛错、不阻断输入。
 */
import { describe, it, expect } from 'vitest'
import {
  DEFAULT_KEYBOARD_LIFT_PARAMS,
  applyKeyboardShift,
  clampKeyboardShift,
  createKeyboardLift,
  quantizeKeyboardShift,
  resolveKeyboardLift,
  stepKeyboardLift,
} from '../src/theme/keyboard-lift'
import { THEME_KEYBOARD_LIFT } from '../src/theme/tokens'

describe('键盘顶起 · 参数来自主题中心', () => {
  it('默认参数与 THEME_KEYBOARD_LIFT 一致（0–92px / 2px / 0.22 / 40–20px）', () => {
    expect(DEFAULT_KEYBOARD_LIFT_PARAMS).toEqual(THEME_KEYBOARD_LIFT)
    expect(DEFAULT_KEYBOARD_LIFT_PARAMS).toEqual({
      clampMin: 0,
      clampMax: 92,
      quantize: 2,
      lerp: 0.22,
      enterThreshold: 40,
      exitThreshold: 20,
    })
  })
})

describe('键盘顶起 · clamp 与量化', () => {
  it('clamp 0–92px：负值归 0、超出封顶 92', () => {
    expect(clampKeyboardShift(-8)).toBe(0)
    expect(clampKeyboardShift(0)).toBe(0)
    expect(clampKeyboardShift(60)).toBe(60)
    expect(clampKeyboardShift(140)).toBe(92)
    expect(clampKeyboardShift(Number.NaN)).toBe(0)
  })

  it('2px 量化：round 到最近 2px 并再次 clamp', () => {
    expect(quantizeKeyboardShift(41)).toBe(42)
    expect(quantizeKeyboardShift(43)).toBe(44)
    expect(quantizeKeyboardShift(92)).toBe(92)
    expect(quantizeKeyboardShift(120)).toBe(92)
    expect(quantizeKeyboardShift(-3)).toBe(0)
    expect(quantizeKeyboardShift(0)).toBe(0)
  })
})

describe('键盘顶起 · 40/20px 迟滞', () => {
  it('未打开：<40px 不进入；>=40px 进入', () => {
    expect(resolveKeyboardLift(39, false)).toEqual({ open: false, target: 0 })
    expect(resolveKeyboardLift(40, false)).toEqual({ open: true, target: 40 })
    expect(resolveKeyboardLift(44, false)).toEqual({ open: true, target: 44 })
  })

  it('已打开：>20px 保持（含 40 以下），<=20px 退出', () => {
    expect(resolveKeyboardLift(21, true).open).toBe(true)
    expect(resolveKeyboardLift(21, true).target).toBe(22)
    expect(resolveKeyboardLift(20, true)).toEqual({ open: false, target: 0 })
    expect(resolveKeyboardLift(0, true)).toEqual({ open: false, target: 0 })
  })

  it('目标位移受 clamp 与 2px 量化约束', () => {
    expect(resolveKeyboardLift(200, false)).toEqual({ open: true, target: 92 })
    expect(resolveKeyboardLift(95, false)).toEqual({ open: true, target: 92 })
    expect(resolveKeyboardLift(45, false)).toEqual({ open: true, target: 46 })
  })
})

describe('键盘顶起 · lerp 0.22 缓动', () => {
  it('首帧从 0 逼近目标 92：current=20.24，2px 量化渲染 20', () => {
    const r = stepKeyboardLift(0, 92)
    expect(r.current).toBeCloseTo(92 * 0.22, 6)
    expect(r.shift).toBe(20)
  })

  it('逐帧收敛到目标（连续 lerp，最终吸附并 2px 量化）', () => {
    let current = 0
    let shift = 0
    for (let i = 0; i < 120; i++) {
      const r = stepKeyboardLift(current, 44)
      current = r.current
      shift = r.shift
    }
    expect(shift).toBe(44)
    expect(current).toBeCloseTo(44, 0)
  })

  it('目标为 0 时回落并停在 0', () => {
    let current = 44
    let shift = 44
    for (let i = 0; i < 120; i++) {
      const r = stepKeyboardLift(current, 0)
      current = r.current
      shift = r.shift
    }
    expect(shift).toBe(0)
  })
})

describe('键盘顶起 · 位移组与失败关闭', () => {
  it('同一位移组整体移动：组元素 transition 禁用 + translateY(-shift)，shift=0 复位', () => {
    const group = { style: { transition: 'transform 280ms', transform: 'none', willChange: '' } } as unknown as HTMLElement
    applyKeyboardShift(group, 42)
    expect(group.style.transition).toBe('none')
    expect(group.style.transform).toBe('translateY(-42px)')
    expect(group.style.willChange).toBe('transform')

    applyKeyboardShift(group, 0)
    expect(group.style.transform).toBe('')
    expect(group.style.transition).toBe('none')
    // null/undefined 不抛错
    expect(() => applyKeyboardShift(null, 20)).not.toThrow()
  })

  it('非 H5 / 无 DOM：isSupported=false，start() 返回 false，不注册监听、不抛错', () => {
    expect(typeof window).toBe('undefined')
    const kb = createKeyboardLift()
    expect(kb.isSupported()).toBe(false)
    expect(kb.start()).toBe(false)
    expect(() => kb.stop()).not.toThrow()
  })

  it('控制器可被视口差驱动：迟滞、量化与单帧应用一致（不涉及 DOM 事件）', () => {
    const group = { style: {} } as unknown as HTMLElement
    const kb = createKeyboardLift({ element: group })
    // 未达 40px 不进入
    expect(kb.update(30)).toEqual({ open: false, target: 0 })
    expect(kb.stepFrame()).toBe(0)
    // 超过 40px 进入并量化
    expect(kb.update(45)).toEqual({ open: true, target: 46 })
    const s1 = kb.stepFrame()
    expect(s1).toBe(10) // 46 * 0.22 = 10.12 → 10
    expect(group.style.transform).toBe('translateY(-10px)')
    expect(group.style.transition).toBe('none')
    // 20px 以上保持打开
    expect(kb.update(22)).toEqual({ open: true, target: 22 })
    // 退到 20px 以下退出
    expect(kb.update(20)).toEqual({ open: false, target: 0 })
    // 收起后继续缓动回到 0
    for (let i = 0; i < 200; i++) kb.stepFrame()
    expect(kb.getShift()).toBe(0)
    expect(group.style.transform).toBe('')
  })
})
