/**
 * 跨端 UTF-8 / Base64 编解码。
 *
 * App 的 Weex/JS 运行时并不保证提供浏览器全局 TextEncoder / TextDecoder / btoa / atob，
 * 直接调用会在真机上报 ReferenceError 并导致页面白屏。这里提供纯 JS 兜底实现，H5 与 App 行为一致。
 */

const BASE64_CHARS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
const BASE64_LOOKUP: Record<string, number> = (() => {
  const table: Record<string, number> = {}
  for (let i = 0; i < BASE64_CHARS.length; i += 1) table[BASE64_CHARS.charAt(i)] = i
  return table
})()

export function utf8Encode(input: string): Uint8Array {
  if (typeof TextEncoder !== 'undefined') return new TextEncoder().encode(input)
  const out: number[] = []
  for (let i = 0; i < input.length; i += 1) {
    let cp = input.charCodeAt(i)
    if (cp >= 0xd800 && cp <= 0xdbff) {
      const next = input.charCodeAt(i + 1)
      if (next >= 0xdc00 && next <= 0xdfff) {
        cp = 0x10000 + ((cp - 0xd800) << 10) + (next - 0xdc00)
        i += 1
      } else {
        cp = 0xfffd
      }
    } else if (cp >= 0xdc00 && cp <= 0xdfff) {
      cp = 0xfffd
    }
    if (cp < 0x80) {
      out.push(cp)
    } else if (cp < 0x800) {
      out.push(0xc0 | (cp >> 6), 0x80 | (cp & 0x3f))
    } else if (cp < 0x10000) {
      out.push(0xe0 | (cp >> 12), 0x80 | ((cp >> 6) & 0x3f), 0x80 | (cp & 0x3f))
    } else {
      out.push(
        0xf0 | (cp >> 18),
        0x80 | ((cp >> 12) & 0x3f),
        0x80 | ((cp >> 6) & 0x3f),
        0x80 | (cp & 0x3f)
      )
    }
  }
  return new Uint8Array(out)
}

export function utf8Decode(input: Uint8Array | ArrayBuffer | ArrayLike<number>): string {
  if (typeof TextDecoder !== 'undefined') {
    const bytes = input instanceof Uint8Array
      ? input
      : input instanceof ArrayBuffer
        ? new Uint8Array(input)
        : new Uint8Array(Array.prototype.slice.call(input))
    return new TextDecoder('utf-8').decode(bytes)
  }
  const bytes = input instanceof Uint8Array
    ? input
    : input instanceof ArrayBuffer
      ? new Uint8Array(input)
      : new Uint8Array(Array.prototype.slice.call(input))
  let out = ''
  let i = 0
  while (i < bytes.length) {
    const b0 = bytes[i++]
    let cp = 0xfffd
    if (b0 < 0x80) {
      cp = b0
    } else if (b0 >= 0xc2 && b0 <= 0xdf && i < bytes.length) {
      const b1 = bytes[i++]
      if ((b1 & 0xc0) === 0x80) cp = ((b0 & 0x1f) << 6) | (b1 & 0x3f)
    } else if (b0 >= 0xe0 && b0 <= 0xef && i + 1 < bytes.length) {
      const b1 = bytes[i++]
      const b2 = bytes[i++]
      if ((b1 & 0xc0) === 0x80 && (b2 & 0xc0) === 0x80) {
        const value = ((b0 & 0x0f) << 12) | ((b1 & 0x3f) << 6) | (b2 & 0x3f)
        if (value >= 0x800 && !(value >= 0xd800 && value <= 0xdfff)) cp = value
      }
    } else if (b0 >= 0xf0 && b0 <= 0xf4 && i + 2 < bytes.length) {
      const b1 = bytes[i++]
      const b2 = bytes[i++]
      const b3 = bytes[i++]
      if ((b1 & 0xc0) === 0x80 && (b2 & 0xc0) === 0x80 && (b3 & 0xc0) === 0x80) {
        const value =
          ((b0 & 0x07) << 18) | ((b1 & 0x3f) << 12) | ((b2 & 0x3f) << 6) | (b3 & 0x3f)
        if (value >= 0x10000 && value <= 0x10ffff) cp = value
      }
    }
    if (cp <= 0xffff) {
      out += String.fromCharCode(cp)
    } else {
      cp -= 0x10000
      out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 0x3ff))
    }
  }
  return out
}

export function bytesToBase64(input: Uint8Array | ArrayLike<number>): string {
  const bytes = input instanceof Uint8Array ? input : new Uint8Array(Array.prototype.slice.call(input))
  let out = ''
  for (let i = 0; i < bytes.length; i += 3) {
    const b0 = bytes[i]
    const b1 = i + 1 < bytes.length ? bytes[i + 1] : 0
    const b2 = i + 2 < bytes.length ? bytes[i + 2] : 0
    out += BASE64_CHARS.charAt(b0 >> 2)
    out += BASE64_CHARS.charAt(((b0 & 0x03) << 4) | (b1 >> 4))
    out += i + 1 < bytes.length ? BASE64_CHARS.charAt(((b1 & 0x0f) << 2) | (b2 >> 6)) : '='
    out += i + 2 < bytes.length ? BASE64_CHARS.charAt(b2 & 0x3f) : '='
  }
  return out
}

export function base64ToBytes(input: string): Uint8Array {
  const clean = String(input || '').replace(/[\r\n\s]/g, '').replace(/-/g, '+').replace(/_/g, '/')
  const out: number[] = []
  let buffer = 0
  let bits = 0
  for (let i = 0; i < clean.length; i += 1) {
    const ch = clean.charAt(i)
    if (ch === '=') break
    const value = BASE64_LOOKUP[ch]
    if (value === undefined) continue
    buffer = (buffer << 6) | value
    bits += 6
    if (bits >= 8) {
      bits -= 8
      out.push((buffer >> bits) & 0xff)
    }
  }
  return new Uint8Array(out)
}

export function utf8ToBase64(text: string): string {
  return bytesToBase64(utf8Encode(text))
}

export function base64ToUtf8(value: string): string {
  return utf8Decode(base64ToBytes(value))
}
