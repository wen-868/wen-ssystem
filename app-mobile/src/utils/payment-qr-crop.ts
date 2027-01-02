/**
 * 收款码自动截取（H5 / 混合容器上传前处理）。
 *
 * 商户上传的收款码经常是一整张支付海报或截图；这里只提取二维码本体，
 * 避免收银台把整张图片铺出来。算法与原生端 pay_qr_crop.dart 同口径：
 * 扫描二维码三个定位角（1:1:3:1:1）并计算外接框；识别不到时对长图做中心方形兜底。
 */
export interface PaymentQrCropRect {
  x: number
  y: number
  width: number
  height: number
}

interface Run {
  dark: boolean
  length: number
  start: number
}

interface FinderCluster {
  x: number
  y: number
  unit: number
  count: number
}

interface FinderTriple {
  a: FinderCluster
  b: FinderCluster
  c: FinderCluster
  score: number
}

export function detectPaymentQrRect(
  rgba: Uint8ClampedArray,
  width: number,
  height: number,
): PaymentQrCropRect | null {
  if (width < 21 || height < 21 || rgba.length < width * height * 4) return null
  const maxSide = 480
  const scale = Math.max(1, Math.max(width, height) / maxSide)
  const sw = Math.max(1, Math.floor(width / scale))
  const sh = Math.max(1, Math.floor(height / scale))
  const gray = new Uint8Array(sw * sh)
  for (let y = 0; y < sh; y++) {
    const sy = Math.min(height - 1, Math.floor(y * scale))
    const rowOffset = sy * width * 4
    for (let x = 0; x < sw; x++) {
      const sx = Math.min(width - 1, Math.floor(x * scale))
      const i = rowOffset + sx * 4
      const r = rgba[i]
      const g = rgba[i + 1]
      const b = rgba[i + 2]
      const a = rgba[i + 3] / 255
      const luminance = (r * 299 + g * 587 + b * 114) / 1000
      gray[y * sw + x] = Math.round(255 * (1 - a) + luminance * a)
    }
  }

  const threshold = otsuThreshold(gray)
  const isDark = new Uint8Array(sw * sh)
  let darkCount = 0
  for (let i = 0; i < gray.length; i++) {
    if (gray[i] <= threshold) {
      isDark[i] = 1
      darkCount++
    }
  }
  if (darkCount < 40) return fallbackRect(width, height)

  const clusters: FinderCluster[] = []
  for (let y = 0; y < sh; y++) {
    const runs: Run[] = []
    let x = 0
    while (x < sw) {
      const dark = isDark[y * sw + x] !== 0
      const start = x
      x++
      while (x < sw && (isDark[y * sw + x] !== 0) === dark) x++
      runs.push({ dark, length: x - start, start })
    }
    for (let i = 0; i + 4 < runs.length; i++) {
      const [r0, r1, r2, r3, r4] = [runs[i], runs[i + 1], runs[i + 2], runs[i + 3], runs[i + 4]]
      if (!r0.dark || r1.dark || !r2.dark || r3.dark || !r4.dark) continue
      const total = r0.length + r1.length + r2.length + r3.length + r4.length
      if (total < 7) continue
      const unit = total / 7
      if (
        !ratioOk(r0.length, unit) ||
        !ratioOk(r1.length, unit) ||
        !ratioOk(r2.length, unit, true) ||
        !ratioOk(r3.length, unit) ||
        !ratioOk(r4.length, unit)
      ) continue
      const cx = Math.round(r2.start + r2.length / 2)
      const vertical = verticalFinder(isDark, sw, sh, cx, y, unit)
      if (!vertical) continue
      addCandidate(clusters, cx, vertical.centerY, (unit + vertical.unit) / 2)
    }
  }

  const valid = clusters.filter((c) => c.count >= 3).sort((a, b) => b.count - a.count)
  if (valid.length < 3) return fallbackRect(width, height)
  const candidates = valid.slice(0, 8)
  let best: FinderTriple | null = null
  for (let i = 0; i < candidates.length - 2; i++) {
    for (let j = i + 1; j < candidates.length - 1; j++) {
      for (let k = j + 1; k < candidates.length; k++) {
        const triple = scoreTriple(candidates[i], candidates[j], candidates[k])
        if (triple && (!best || triple.score > best.score)) best = triple
      }
    }
  }
  if (!best) return fallbackRect(width, height)

  const unit = [best.a.unit, best.b.unit, best.c.unit].sort((a, b) => a - b)[1]
  const xs = [best.a.x, best.b.x, best.c.x]
  const ys = [best.a.y, best.b.y, best.c.y]
  const left = (Math.min(...xs) - 5.5 * unit) * scale
  const top = (Math.min(...ys) - 5.5 * unit) * scale
  const right = (Math.max(...xs) + 5.5 * unit) * scale
  const bottom = (Math.max(...ys) + 5.5 * unit) * scale
  const cropLeft = clamp(Math.floor(left), 0, width - 1)
  const cropTop = clamp(Math.floor(top), 0, height - 1)
  const cropRight = clamp(Math.ceil(right), cropLeft + 1, width)
  const cropBottom = clamp(Math.ceil(bottom), cropTop + 1, height)
  const rect = { x: cropLeft, y: cropTop, width: cropRight - cropLeft, height: cropBottom - cropTop }
  return rect.width < 21 || rect.height < 21 ? fallbackRect(width, height) : rect
}

function otsuThreshold(gray: Uint8Array): number {
  const histogram = new Array<number>(256).fill(0)
  let total = 0
  let sum = 0
  for (const value of gray) {
    histogram[value]++
    total++
    sum += value
  }
  let weightBackground = 0
  let sumBackground = 0
  let bestVariance = -1
  let threshold = 128
  for (let i = 0; i < 256; i++) {
    weightBackground += histogram[i]
    if (weightBackground === 0) continue
    const weightForeground = total - weightBackground
    if (weightForeground === 0) break
    sumBackground += i * histogram[i]
    const meanBackground = sumBackground / weightBackground
    const meanForeground = (sum - sumBackground) / weightForeground
    const diff = meanBackground - meanForeground
    const variance = weightBackground * weightForeground * diff * diff
    if (variance > bestVariance) {
      bestVariance = variance
      threshold = i
    }
  }
  return threshold
}

function ratioOk(length: number, unit: number, center = false): boolean {
  const expected = (center ? 3 : 1) * unit
  const tolerance = Math.max(center ? 2 : 1.2, unit * (center ? 0.72 : 0.55))
  return Math.abs(length - expected) <= tolerance
}

function verticalFinder(
  isDark: Uint8Array,
  width: number,
  height: number,
  x: number,
  yHint: number,
  expectedUnit: number,
): { centerY: number; unit: number } | null {
  const cx = clamp(x, 0, width - 1)
  const margin = Math.ceil(expectedUnit * 5.5)
  const startY = Math.max(0, yHint - margin)
  const endY = Math.min(height - 1, yHint + margin)
  const runs: Run[] = []
  let y = startY
  while (y <= endY) {
    const dark = isDark[y * width + cx] !== 0
    const start = y
    y++
    while (y <= endY && (isDark[y * width + cx] !== 0) === dark) y++
    runs.push({ dark, length: y - start, start })
  }
  for (let i = 0; i + 4 < runs.length; i++) {
    const [r0, r1, r2, r3, r4] = [runs[i], runs[i + 1], runs[i + 2], runs[i + 3], runs[i + 4]]
    if (!r0.dark || r1.dark || !r2.dark || r3.dark || !r4.dark) continue
    const total = r0.length + r1.length + r2.length + r3.length + r4.length
    if (total < 7) continue
    const unit = total / 7
    if (Math.abs(unit - expectedUnit) > Math.max(1.8, expectedUnit * 0.6)) continue
    if (
      !ratioOk(r0.length, unit) ||
      !ratioOk(r1.length, unit) ||
      !ratioOk(r2.length, unit, true) ||
      !ratioOk(r3.length, unit) ||
      !ratioOk(r4.length, unit)
    ) continue
    const centerY = r2.start + r2.length / 2
    if (Math.abs(centerY - yHint) > Math.max(4, expectedUnit * 3.5)) continue
    return { centerY, unit }
  }
  return null
}

function addCandidate(clusters: FinderCluster[], x: number, y: number, unit: number) {
  for (const cluster of clusters) {
    const dx = cluster.x - x
    const dy = cluster.y - y
    const maxDistance = Math.max(6, cluster.unit * 3)
    if (dx * dx + dy * dy > maxDistance * maxDistance) continue
    const ratio = unit / cluster.unit
    if (ratio < 0.6 || ratio > 1.6) continue
    const count = cluster.count + 1
    cluster.x = (cluster.x * cluster.count + x) / count
    cluster.y = (cluster.y * cluster.count + y) / count
    cluster.unit = (cluster.unit * cluster.count + unit) / count
    cluster.count = count
    return
  }
  clusters.push({ x, y, unit, count: 1 })
}

function scoreTriple(a: FinderCluster, b: FinderCluster, c: FinderCluster): FinderTriple | null {
  const sorted = [a, b, c].sort((p, q) => p.x + p.y - (q.x + q.y))
  const tl = sorted[0]
  const remaining = [sorted[1], sorted[2]].sort((p, q) => p.x - p.y - (q.x - q.y))
  const bl = remaining[0]
  const tr = remaining[1]
  const ux = tr.x - tl.x
  const uy = tr.y - tl.y
  const vx = bl.x - tl.x
  const vy = bl.y - tl.y
  const d1 = Math.sqrt(ux * ux + uy * uy)
  const d2 = Math.sqrt(vx * vx + vy * vy)
  if (d1 < 8 || d2 < 8) return null
  if (Math.abs(d1 - d2) / Math.max(d1, d2) > 0.28) return null
  if (Math.abs(ux * vx + uy * vy) / (d1 * d2) > 0.28) return null
  const units = [tl.unit, tr.unit, bl.unit].sort((p, q) => p - q)
  if (units[2] / units[0] > 1.8) return null
  return { a: tl, b: tr, c: bl, score: d1 + d2 }
}

function fallbackRect(width: number, height: number): PaymentQrCropRect | null {
  const minSide = Math.min(width, height)
  const maxSide = Math.max(width, height)
  if (maxSide / minSide <= 1.12) return null
  const side = clamp(Math.round(minSide * 0.82), 21, minSide)
  return {
    x: Math.round((width - side) / 2),
    y: Math.round((height - side) / 2),
    width: side,
    height: side,
  }
}

function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value))
}
