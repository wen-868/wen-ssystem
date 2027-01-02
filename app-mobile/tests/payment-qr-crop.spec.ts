import { describe, expect, it } from 'vitest'
import { detectPaymentQrRect } from '../src/utils/payment-qr-crop'

function posterWithQr(width = 600, height = 800): Uint8ClampedArray {
  const rgba = new Uint8ClampedArray(width * height * 4)
  for (let i = 0; i < rgba.length; i += 4) {
    rgba[i] = 255
    rgba[i + 1] = 255
    rgba[i + 2] = 255
    rgba[i + 3] = 255
  }
  const fillRect = (left: number, top: number, w: number, h: number, r: number, g: number, b: number) => {
    for (let y = top; y < top + h && y < height; y++) {
      for (let x = left; x < left + w && x < width; x++) {
        const i = (y * width + x) * 4
        rgba[i] = r
        rgba[i + 1] = g
        rgba[i + 2] = b
        rgba[i + 3] = 255
      }
    }
  }
  fillRect(0, 0, width, 120, 7, 193, 96)
  fillRect(90, 660, 420, 16, 120, 120, 120)
  const modules = 25
  const moduleSize = 300 / modules
  const finderDark = (row: number, col: number) => {
    const origins = [[0, 0], [18, 0], [0, 18]]
    for (const [oy, ox] of origins) {
      const r = row - oy
      const c = col - ox
      if (r < 0 || r >= 7 || c < 0 || c >= 7) continue
      return r === 0 || r === 6 || c === 0 || c === 6 || (r >= 2 && r <= 4 && c >= 2 && c <= 4)
    }
    return (row * 7 + col * 11) % 3 === 0
  }
  for (let row = 0; row < modules; row++) {
    for (let col = 0; col < modules; col++) {
      if (!finderDark(row, col)) continue
      const left = Math.round(150 + col * moduleSize)
      const top = Math.round(250 + row * moduleSize)
      const right = Math.round(150 + (col + 1) * moduleSize)
      const bottom = Math.round(250 + (row + 1) * moduleSize)
      fillRect(left, top, right - left, bottom - top, 18, 18, 18)
    }
  }
  return rgba
}

describe('payment-qr-crop', () => {
  it('从整张支付海报中识别并截取二维码区域', () => {
    const rect = detectPaymentQrRect(posterWithQr(), 600, 800)
    expect(rect).not.toBeNull()
    expect(rect!.x).toBeGreaterThanOrEqual(90)
    expect(rect!.x).toBeLessThanOrEqual(160)
    expect(rect!.y).toBeGreaterThanOrEqual(180)
    expect(rect!.y).toBeLessThanOrEqual(280)
    expect(rect!.width).toBeGreaterThanOrEqual(280)
    expect(rect!.width).toBeLessThanOrEqual(410)
    expect(rect!.height).toBeGreaterThanOrEqual(280)
    expect(rect!.height).toBeLessThanOrEqual(410)
    expect(rect!.height).toBeLessThan(800 * 0.8)
  })

  it('无二维码长图回退为中心方形，方形图不强制裁剪', () => {
    const plain = new Uint8ClampedArray(400 * 800 * 4)
    for (let i = 0; i < plain.length; i += 4) {
      plain[i] = 245
      plain[i + 1] = 245
      plain[i + 2] = 245
      plain[i + 3] = 255
    }
    const rect = detectPaymentQrRect(plain, 400, 800)
    expect(rect).not.toBeNull()
    expect(rect!.width).toBe(rect!.height)
    expect(rect!.width).toBeLessThan(400)

    const square = new Uint8ClampedArray(400 * 400 * 4)
    for (let i = 0; i < square.length; i += 4) {
      square[i] = 245
      square[i + 1] = 245
      square[i + 2] = 245
      square[i + 3] = 255
    }
    expect(detectPaymentQrRect(square, 400, 400)).toBeNull()
  })
})
