/**
 * MS-MOB-HYBRID-RELEASE-01 · 移动端 1.0.8 发布候选检查、清单生成与独立校验。
 *
 * 边界：
 *  - 不 push / merge / deploy / 对外分发；只处理本地产物与发布元数据；
 *  - release 正式签名只接受业主授权的 keystore（app-native Gradle 通过环境变量读取），
 *    没有可用签名时清单如实标 BLOCKED_RELEASE_SIGNING，绝不把 debug 签名当正式包；
 *  - 清单只引用非秘密配置；keystore、口令、token 不进入日志/清单/证据。
 */
import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import crypto from 'node:crypto'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'

export const PROFILE = Object.freeze({
  taskId: 'MS-MOB-HYBRID-RELEASE-01',
  product: '智享全链移动端',
  candidate: '第一版移动端混合架构发布候选（1.0.8）',
  versionName: '1.0.8',
  versionCode: 108,
  // 正式发布包名（沿 1.0.4–1.0.6 历史发布口径；APP 备案/网安备案尚未办理，不构成备案完成证明）；内部 namespace / 源码包名 / MethodChannel 前缀仍为 com.zhixiang.zxform_engine。
  packageName: 'com.zhixiang.app',
  namespace: 'com.zhixiang.zxform_engine',
  releaseCertSha256: '9cc5b46ea41685d008e66d300485dac6110826b0ee3136cda6ea487bf6742d2c',
  baseline: '3618143d31cb3ef2f9b6b8fd4c0e3ebd92ce2cfc',
  branch: 'mobile/MS-MOB-HYBRID-RELEASE-01',
  parentTask: 'MS-MOB-HYBRID-TRUE-DEVICE-01',
  h5Url: 'https://m.onepan.cn',
  h5ApiBase: '/api',
  apiUrl: 'https://api.onepan.cn/api',
  // Flutter 原生 API 根：所有原生端点已自带 /api 前缀（如 /api/store/auth/login），
  // 因此 dart-define 必须使用 host 根而非 /api，避免拼出 /api/api/...
  flutterApiBaseUrl: 'https://api.onepan.cn',
  // 原生 AI 助手复用商户登录态访问既有 AI 底座，和 H5 AI 使用同一生产前缀。
  flutterAiBaseUrl: 'https://m.onepan.cn/ai-api',
})

export const RELEASE_SIGNING_ENV = Object.freeze([
  'ZX_ANDROID_RELEASE_STORE_FILE',
  'ZX_ANDROID_RELEASE_STORE_PASSWORD',
  'ZX_ANDROID_RELEASE_KEY_ALIAS',
  'ZX_ANDROID_RELEASE_KEY_PASSWORD',
])

export const AUTHORIZATION_FIELDS = Object.freeze([
  'codeRepoAndSource',
  'releaseBranch',
  'candidateSha',
  'targetEnvironment',
  'authorizedAt',
  'authorizedBy',
  'maintenanceWindow',
  'releaseOwner',
  'rollbackOwner',
])

export const KNOWN_BOUNDARIES = Object.freeze([
  '实体打印机纸张出票 BLOCKED/UNVERIFIED（无实体打印机）；App 侧蓝牙错误路径/ESC-POS 预览/真实 RFCOMM 失败已由 MS-MOB-HYBRID-TRUE-DEVICE-01 覆盖。',
  '外部推送到达 BLOCKED/UNVERIFIED（无真实推送服务商）；推送权限拒绝分支未在最终 debug APK 复现，仅代码/单测覆盖。',
  'MS-MOB-HYBRID-TRUE-DEVICE-01 最终 APK 仅逐一真机实测销售开单连续扫码；商品 Tab 查询、物流单号、追溯码、商品详情条码字段、库存调整表单等扫码入口为源码断言/widget/mock 覆盖。',
  'D1–D6 旧 mutation 未在该卡最终 HEAD 重跑；沿用未改文件的既有反测证据。',
  '本卡未获业主生产授权与正式签名材料时不形成正式 release APK、不做 release 真机冒烟、不发布。',
])

export const ROLLBACK_STEPS = Object.freeze([
  '发布前：在生产目标环境登记当前 H5 产物 tree SHA、Android 包名/版本/证书指纹与上一版可回滚备份路径；备份未成功不得发布。',
  'Android：若 1.0.8 健康检查或冒烟失败，立即停止新版本分发并回收 1.0.8 APK；降级前核对目标包签名证书与已安装版本兼容，否则须业主授权卸载重装并告知本机数据清空风险。',
  'H5：用发布前备份的上一版静态包原子切回原目录/备份链，确认旧 index.html、登录与关键路由可用；不得留下半套资源。',
  '健康检查：核对首页、登录/会话恢复、五大主页面、对账与库存预警 H5、核心 API 与写入链路；任一失败继续回滚并停止切换。',
  '审计与报告：记录时间（含时区）、操作者、旧/新版本指纹、健康检查与结果，按授权维护窗口向业主/凌舟报告；未获授权不得执行任何生产动作。',
])

export const INSTALL_UPGRADE_STEPS = Object.freeze([
  '正式签名可用后，重新构建带正式签名的 release APK 并核对 release-manifest.json：正式包名 com.zhixiang.app（内部 namespace/MethodChannel 前缀仍为 com.zhixiang.zxform_engine）、versionName 1.0.8、versionCode 108、签名证书 SHA-256 与 1.0.6 既有证书一致。',
  'Android 升级：确认目标设备已安装包的签名证书与 1.0.8 一致且 versionCode 不高于 108；通过受控分发渠道升级安装，禁止用 debug 包、旧候选或未核对签名的包冒充正式包。',
  '若签名不一致或需降级：停止安装，按业主九项授权由发布负责人/回滚负责人评估；卸载会清本机数据，必须经授权并告知操作者后才能执行。',
  'H5：按发布清单把 projects/ms/releases/mobile/1.0.8/h5 原子部署到受控生产目录并登记 tree SHA；未获业主九项书面授权不执行任何生产部署。',
  '安装后核对系统应用信息/版本显示 1.0.8(108)，启动、登录/会话恢复与核心链路可用；未获授权不进行生产安装。',
])

export const HEALTH_CHECK_STEPS = Object.freeze([
  'H5：生产受控首页及对账/库存预警受控路由返回 200，静态资源无 404；产物 tree SHA 与发布清单一致。',
  'App：启动、登录/会话恢复、五大主页面、核心原生页与 WebView/H5 对账页可达；release 签名包不是 debug 构建。',
  '核心业务：至少一条真实写入/回读链路（销售开单）与非敏感日志；静默同步、返回、错误/无权限/超时恢复保持门2通过候选 3618143d 的验收口径。',
  '平台能力：除既有 push 未配置/storage unavailable 外，其余已验收能力路由不因 release 构建退化为 unavailable/demo；实体打印、外部推送到达等外部边界继续如实披露。',
  '任一健康检查失败：立即停止切换并按 rollback 步骤回滚到发布前备份，记录旧/新版本指纹与结果。',
])

export const H5_BUILD_CMD = 'node node_modules/@dcloudio/vite-plugin-uni/bin/uni.js build -p h5'

const here = path.dirname(fileURLToPath(import.meta.url))
const defaultRepoRoot = path.resolve(here, '..', '..')

const sha256Buf = (buf) => crypto.createHash('sha256').update(buf).digest('hex')
export const sha256File = (p) => sha256Buf(fs.readFileSync(p))

export function walkFiles(root, base = root) {
  const out = []
  const stack = [root]
  while (stack.length) {
    const dir = stack.pop()
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      const p = path.join(dir, e.name)
      if (e.isDirectory()) stack.push(p)
      else if (e.isFile()) out.push(path.relative(base, p).split(path.sep).join('/'))
    }
  }
  return out.sort()
}

/** 与 app-mobile/scripts/h5-production-release.mjs 的 artifact tree SHA 口径一致。 */
export function treeSha256(files, root) {
  const h = crypto.createHash('sha256')
  for (const rel of [...files].sort()) {
    h.update(rel)
    h.update('\0')
    h.update(sha256File(path.join(root, rel)))
    h.update('\n')
  }
  return h.digest('hex')
}

export function releaseBuildCommands(profile = PROFILE) {
  return {
    h5: {
      cwd: 'app-mobile',
      command: H5_BUILD_CMD,
      env: { VITE_API_BASE: profile.h5ApiBase },
    },
    apk: {
      cwd: 'app-native',
      command: `flutter build apk --release --target-platform android-arm,android-arm64,android-x64 --dart-define=ZX_API_BASE_URL=${profile.flutterApiBaseUrl} --dart-define=ZX_H5_BASE_URL=${profile.h5Url} --dart-define=ZX_AI_BASE_URL=${profile.flutterAiBaseUrl}`,
    },
  }
}

/** 生产地址必须精确为受控 HTTPS 来源；不得放宽为任意/HTTP/loopback/带凭据地址。 */
export function validateProductionProfile(profile = PROFILE) {
  const problems = []
  if (profile.taskId !== 'MS-MOB-HYBRID-RELEASE-01') problems.push('taskId 必须为 MS-MOB-HYBRID-RELEASE-01')
  if (!/^\d+\.\d+\.\d+$/.test(String(profile.versionName))) problems.push('versionName 必须是 x.y.z')
  if (Number(profile.versionCode) !== Number(`${profile.versionCode}`) || !Number.isInteger(Number(profile.versionCode)) || Number(profile.versionCode) <= 0) problems.push('versionCode 必须为正整数')
  if (profile.packageName !== 'com.zhixiang.app') problems.push('packageName 必须为正式包名 com.zhixiang.app（沿 1.0.4–1.0.6 历史发布口径）')
  if (profile.namespace !== 'com.zhixiang.zxform_engine') problems.push('内部 namespace 必须保留 com.zhixiang.zxform_engine（不得因改包名破坏能力通道）')
  if (String(profile.releaseCertSha256).toLowerCase() !== '9cc5b46ea41685d008e66d300485dac6110826b0ee3136cda6ea487bf6742d2c') problems.push('正式 release 证书 SHA-256 目标必须为 1.0.6 既有 com.zhixiang.app 证书 9cc5…2d2c')
  if (profile.baseline !== '3618143d31cb3ef2f9b6b8fd4c0e3ebd92ce2cfc') problems.push('baseline 必须固定为门2通过候选 3618143d')
  if (profile.branch !== 'mobile/MS-MOB-HYBRID-RELEASE-01') problems.push('branch 必须为 mobile/MS-MOB-HYBRID-RELEASE-01')
  const checkUrl = (name, raw, wantHost, wantPath) => {
    let uri
    try { uri = new URL(raw) } catch { problems.push(`${name} 不是合法 URL`); return }
    if (uri.protocol !== 'https:') problems.push(`${name} 必须为 https`)
    if (uri.username || uri.password) problems.push(`${name} 不得包含凭据`)
    if (uri.hostname !== wantHost) problems.push(`${name} host 必须为 ${wantHost}`)
    if (uri.port) problems.push(`${name} 不得带非默认端口`)
    if (uri.search || uri.hash) problems.push(`${name} 不得带查询/片段`)
    if (wantPath !== undefined && uri.pathname.replace(/\/$/, '') !== wantPath) problems.push(`${name} path 必须为 ${wantPath}`)
  }
  checkUrl('H5 生产地址', profile.h5Url, 'm.onepan.cn')
  checkUrl('API 生产地址', profile.apiUrl, 'api.onepan.cn', '/api')
  checkUrl('Flutter API 根地址', profile.flutterApiBaseUrl, 'api.onepan.cn')
  checkUrl('Flutter AI 底座地址', profile.flutterAiBaseUrl, 'm.onepan.cn', '/ai-api')
  if (profile.h5ApiBase !== '/api') problems.push('H5 构建 API 基址必须为同源 /api，不得为 localhost/任意 URL')
  if (new URL(profile.flutterApiBaseUrl).pathname !== '/') problems.push('Flutter API 根地址 path 必须为 /，原生端点自带 /api 前缀')
  const all = [profile.h5Url, profile.apiUrl, profile.flutterApiBaseUrl, profile.flutterAiBaseUrl, profile.h5ApiBase].join(' ')
  if (/localhost|127\.0\.0\.1|\[::1\]|0\.0\.0\.0/i.test(all) || /http:\/\//i.test(all)) problems.push('生产配置不得包含 localhost/loopback/明文 HTTP')
  const cmds = releaseBuildCommands(profile)
  if (cmds.apk.command.includes('ZX_HYBRID_DEBUG_LOOPBACK')) problems.push('release 构建命令不得带 ZX_HYBRID_DEBUG_LOOPBACK')
  if (
    !cmds.apk.command.includes('ZX_API_BASE_URL=') ||
    !cmds.apk.command.includes('ZX_H5_BASE_URL=') ||
    !cmds.apk.command.includes('ZX_AI_BASE_URL=')
  ) {
    problems.push('release APK 必须显式注入生产 API/H5/AI 地址')
  }
  for (const abi of ['android-arm', 'android-arm64', 'android-x64']) {
    if (!cmds.apk.command.includes(abi)) {
      problems.push(`release APK 必须包含完整 ABI：缺少 ${abi}`)
    }
  }
  return problems
}

function readJsonFile(p, problems, label) {
  try { return JSON.parse(fs.readFileSync(p, 'utf8')) } catch (e) { problems.push(`${label} 读取/解析失败: ${e.message}`); return null }
}

/** 五处版本 + 旧版本残留；供 H5 与 Flutter 版本门禁共用。 */
export function checkVersionSingleSource(repoRoot = defaultRepoRoot, profile = PROFILE) {
  const problems = []
  const found = {}
  const read = (rel) => {
    try { return fs.readFileSync(path.join(repoRoot, rel), 'utf8') } catch (e) { problems.push(`${rel} 读取失败: ${e.message}`); return '' }
  }
  const expected = `${profile.versionName}+${profile.versionCode}`
  const pub = read('app-native/pubspec.yaml')
  const m = pub.match(/^version:\s*([^\s#]+)/m)
  found.pubspec = m ? m[1] : null
  if (found.pubspec !== expected) problems.push(`app-native/pubspec.yaml version 必须为 ${expected}，实际 ${found.pubspec}`)
  const pkg = readJsonFile(path.join(repoRoot, 'app-mobile/package.json'), problems, 'app-mobile/package.json')
  found.packageJson = pkg?.version ?? null
  if (found.packageJson !== profile.versionName) problems.push(`app-mobile/package.json version 必须为 ${profile.versionName}，实际 ${found.packageJson}`)
  for (const rel of ['app-mobile/manifest.json', 'app-mobile/src/manifest.json']) {
    const j = readJsonFile(path.join(repoRoot, rel), problems, rel)
    found[rel] = j ? { versionName: j.versionName, versionCode: j.versionCode } : null
    if (!j || j.versionName !== profile.versionName || String(j.versionCode) !== String(profile.versionCode)) {
      problems.push(`${rel} 必须为 ${profile.versionName} / ${profile.versionCode}`)
    }
  }
  const vt = read('app-mobile/src/config/version.ts')
  found.versionTs = vt
  if (!vt.includes(`export const APP_VERSION = '${profile.versionName}'`)) problems.push(`app-mobile/src/config/version.ts APP_VERSION 必须为 ${profile.versionName}`)
  if (!vt.includes(`export const APP_VERSION_CODE = ${profile.versionCode}`)) problems.push(`app-mobile/src/config/version.ts APP_VERSION_CODE 必须为 ${profile.versionCode}`)
  // 仅检查发布相关源/配置；历史文档不在此范围。
  const residueFiles = [
    'app-native/pubspec.yaml', 'app-native/android/app/build.gradle.kts', 'app-native/android/app/src/main/AndroidManifest.xml',
    'app-mobile/package.json', 'app-mobile/manifest.json', 'app-mobile/src/manifest.json', 'app-mobile/src/config/version.ts',
  ]
  const oldRe = /(?:1\.0\.(?:4|6)\b|\b1\.0\.0\+1\b|\bversionCode\s*[=:]\s*["']?10[46]\b|APP_VERSION\s*=\s*['"]?1\.0\.(?:4|6)['"]?|APP_VERSION_CODE\s*=\s*10[46]\b)/
  for (const rel of residueFiles) {
    const text = read(rel)
    const hit = text.match(oldRe)
    if (hit) problems.push(`${rel} 残留旧版本字样: ${hit[0]}`)
  }
  return { ok: problems.length === 0, problems, found }
}

export function releaseSigningStatus(env = process.env) {
  const missing = RELEASE_SIGNING_ENV.filter((name) => !env[name] || String(env[name]).trim() === '')
  let storeFileOk = false
  if (!missing.includes('ZX_ANDROID_RELEASE_STORE_FILE')) {
    try { storeFileOk = fs.statSync(String(env.ZX_ANDROID_RELEASE_STORE_FILE)).isFile() } catch { storeFileOk = false }
  }
  return {
    ready: missing.length === 0 && storeFileOk,
    code: missing.length === 0 && storeFileOk ? 'READY' : 'BLOCKED_RELEASE_SIGNING',
    missing,
    storeFileOk,
    note: '只返回缺失的变量名，不返回任何密钥/口令值；release 构建缺少签名时 Gradle 抛 BLOCKED_RELEASE_SIGNING。',
  }
}

function readTextForCheck(p, problems, label) {
  try { return fs.readFileSync(p, 'utf8') } catch (e) { problems.push(`${label} 读取失败: ${e.message}`); return '' }
}

/** 静态核对正式签名不回退 debug、release 不带 debug 明文配置、权限/原生类存在、受控 H5 入口仍 debug-gated。 */
export function checkReleaseSourceConfig(repoRoot = defaultRepoRoot, profile = PROFILE) {
  const problems = []
  const gradlePath = path.join(repoRoot, 'app-native/android/app/build.gradle.kts')
  const gradle = readTextForCheck(gradlePath, problems, 'build.gradle.kts')
  for (const name of RELEASE_SIGNING_ENV) if (!gradle.includes(name)) problems.push(`build.gradle.kts 缺少正式签名环境变量 ${name}`)
  if (/signingConfig\s*=\s*signingConfigs\.getByName\(\s*["']debug["']\s*\)/.test(gradle)) problems.push('release 签名不得回退 signingConfigs.getByName("debug")')
  if (!gradle.includes('BLOCKED_RELEASE_SIGNING')) problems.push('build.gradle.kts 缺少 BLOCKED_RELEASE_SIGNING fail-closed')
  if (!/signingConfig\s*=\s*signingConfigs\.getByName\(\s*["']release["']\s*\)/.test(gradle)) problems.push('build.gradle.kts 未把 release 指到正式签名配置')
  if (!new RegExp(`applicationId\\s*=\\s*["']${profile.packageName.replace(/\./g, '\\.')}["']`).test(gradle)) problems.push(`applicationId 必须为 ${profile.packageName}`)
  if (!new RegExp(`namespace\\s*=\\s*["']${profile.namespace.replace(/\./g, '\\.')}["']`).test(gradle)) problems.push(`namespace 必须保留 ${profile.namespace}`)
  if (/applicationId\s*=\s*["']com\.zhixiang\.zxform_engine["']/.test(gradle)) problems.push('applicationId 不得残留旧正式包名 com.zhixiang.zxform_engine')

  const mainManifestPath = path.join(repoRoot, 'app-native/android/app/src/main/AndroidManifest.xml')
  const mainManifest = readTextForCheck(mainManifestPath, problems, 'main AndroidManifest.xml')
  if (!/android:label="智享全链"/.test(mainManifest)) problems.push('main manifest 应用名必须为 智享全链')
  if (!/android:usesCleartextTraffic="false"/.test(mainManifest)) problems.push('main manifest 必须 usesCleartextTraffic="false"')
  if (/android:networkSecurityConfig/.test(mainManifest)) problems.push('main manifest 不得携带 debug networkSecurityConfig')
  for (const perm of ['INTERNET', 'POST_NOTIFICATIONS', 'BLUETOOTH', 'BLUETOOTH_ADMIN', 'BLUETOOTH_SCAN', 'BLUETOOTH_CONNECT', 'ACCESS_FINE_LOCATION', 'CAMERA']) {
    if (!mainManifest.includes(`android.permission.${perm}`)) problems.push(`main manifest 缺少权限 android.permission.${perm}`)
  }
  for (const activity of ['.MainActivity', '.ZxScannerActivity']) {
    if (!mainManifest.includes(`android:name="${activity}"`)) problems.push(`main manifest 缺少 Activity ${activity}`)
  }
  if (fs.existsSync(path.join(repoRoot, 'app-native/android/app/src/main/res/xml/network_security_config.xml'))) problems.push('main source set 不得包含 network_security_config.xml')
  const brandIconSources = {
    mdpi: '60x60.png',
    hdpi: '72x72.png',
    xhdpi: '96x96.png',
    xxhdpi: '144x144.png',
    xxxhdpi: '192x192.png',
  }
  for (const [density, sourceName] of Object.entries(brandIconSources)) {
    const actual = path.join(repoRoot, `app-native/android/app/src/main/res/mipmap-${density}/ic_launcher.png`)
    const source = path.join(repoRoot, 'app-mobile/static/icons/app', sourceName)
    if (!fs.existsSync(actual) || !fs.existsSync(source) || sha256File(actual) !== sha256File(source)) {
      problems.push(`mipmap-${density} 启动图标必须与已登记 H5 品牌图标 ${sourceName} 一致`)
    }
  }
  const debugManifestPath = path.join(repoRoot, 'app-native/android/app/src/debug/AndroidManifest.xml')
  const debugManifest = readTextForCheck(debugManifestPath, problems, 'debug AndroidManifest.xml')
  if (!debugManifest.includes('android:networkSecurityConfig')) problems.push('debug manifest 应保留仅 debug 的 networkSecurityConfig（供隔离调试）')

  for (const cls of ['MainActivity.kt', 'ZxBluetoothPrinter.kt', 'ZxScannerActivity.kt']) {
    const p = path.join(repoRoot, 'app-native/android/app/src/main/kotlin/com/zhixiang/zxform_engine', cls)
    if (!fs.existsSync(p)) problems.push(`缺少原生类 ${cls}`)
  }
  const hybrid = readTextForCheck(path.join(repoRoot, 'app-native/lib/src/hybrid/hybrid_pages.dart'), problems, 'hybrid_pages.dart')
  if (!hybrid.includes("bool.fromEnvironment('ZX_HYBRID_DEBUG_LOOPBACK'")) problems.push('hybrid_pages.dart 必须以编译期 flag 控制 debug loopback')
  if (!/bool\s+zxHybridDebugLoopbackAllowed\s*\([\s\S]{0,500}?debugBuild\s*&&\s*flag/.test(hybrid)) problems.push('debug loopback 必须同时要求 debugBuild && flag')
  if (!hybrid.includes("uri.scheme != 'https'")) problems.push('H5 基址必须默认要求 https（仅受控 loopback debug 例外）')
  return { ok: problems.length === 0, problems }
}

const H5_FORBIDDEN = [
  ['localhost', /localhost/i],
  ['loopback', /127\.0\.0\.1|\[::1\]|0\.0\.0\.0/],
  ['dev-port', /:(?:8080|18080|18262|5173|3016)\b/],
  ['sourceMappingURL', /sourceMappingURL/],
  ['vite-client', /@vite\/client/],
]
const H5_TEXT_EXT = new Set(['.html', '.htm', '.js', '.mjs', '.css', '.json', '.svg', '.xml', '.txt', '.webmanifest'])
const H5_PATH_FORBIDDEN = [/(^|\/)\.env($|\.)/i, /(^|\/)key\.properties$/i, /(^|\/).*\.(?:jks|keystore|p12|pfx)$/i]

/** 只扫描生产 H5 静态目录；发现 localhost/loopback/开发端口/source map/调试路径或秘密文件即 fail-closed。 */
export function validateH5Artifact(artifactDir) {
  const problems = []
  if (!artifactDir || !fs.existsSync(artifactDir) || !fs.statSync(artifactDir).isDirectory()) {
    return { ok: false, problems: ['H5 产物目录不存在'], artifact: null }
  }
  const files = walkFiles(artifactDir)
  if (files.length === 0) return { ok: false, problems: ['H5 产物目录为空'], artifact: null }
  const index = path.join(artifactDir, 'index.html')
  if (!fs.existsSync(index) || !fs.statSync(index).isFile()) problems.push('H5 产物缺少 index.html')
  const list = []
  let totalBytes = 0
  for (const rel of files) {
    const abs = path.join(artifactDir, rel)
    const buf = fs.readFileSync(abs)
    totalBytes += buf.length
    list.push({ path: rel, bytes: buf.length, sha256: sha256Buf(buf) })
    for (const re of H5_PATH_FORBIDDEN) if (re.test(rel)) problems.push(`H5 产物含禁用路径: ${rel}`)
    if (rel.toLowerCase().endsWith('.map')) problems.push(`H5 产物含 source map: ${rel}`)
    const ext = path.extname(rel).toLowerCase()
    if (H5_TEXT_EXT.has(ext)) {
      const text = buf.toString('utf8')
      for (const [name, re] of H5_FORBIDDEN) if (re.test(text)) problems.push(`H5 产物含禁用内容[${name}]: ${rel}`)
    }
  }
  const artifact = {
    dir: 'h5',
    fileCount: files.length,
    totalBytes,
    indexHtmlSha256: fs.existsSync(index) ? sha256File(index) : null,
    artifactTreeSha256: treeSha256(files, artifactDir),
    files: list,
  }
  return { ok: problems.length === 0, problems, artifact }
}

export function validateRollbackPlan(rollback) {
  const problems = []
  if (!rollback || typeof rollback !== 'object') return ['缺少 rollback 回滚计划']
  if (typeof rollback.summary !== 'string' || rollback.summary.trim().length < 20) problems.push('rollback.summary 不足')
  if (typeof rollback.previousRelease !== 'string' || rollback.previousRelease.trim().length < 10) problems.push('rollback.previousRelease 缺失（发布前必须登记上一正式版本/备份点）')
  if (!Array.isArray(rollback.steps) || rollback.steps.length < 3 || rollback.steps.some((s) => typeof s !== 'string' || s.trim().length < 8)) problems.push('rollback.steps 至少 3 步非空操作')
  if (rollback.productionActionsExecuted !== false) problems.push('本卡不得执行生产动作；rollback.productionActionsExecuted 必须为 false')
  if (typeof rollback.owner !== 'string' || rollback.owner.trim().length < 4) problems.push('rollback.owner 缺失')
  return problems
}

export function validateStepList(label, steps) {
  const problems = []
  if (!Array.isArray(steps) || steps.length < 3 || steps.some((s) => typeof s !== 'string' || s.trim().length < 8)) {
    problems.push(`${label} 至少 3 步非空操作`)
  }
  return problems
}

export function validateProductionAuthorization(auth) {
  const problems = []
  if (!auth || typeof auth !== 'object') return ['缺少 productionAuthorization']
  if (auth.authorized === true) {
    for (const f of AUTHORIZATION_FIELDS) {
      const v = auth[f]
      if (v === undefined || v === null || (typeof v === 'string' && v.trim() === '')) problems.push(`生产授权 authorized=true 但缺少九项中的 ${f}`)
    }
    if (auth.published === true && problems.length > 0) problems.push('生产未获完整授权时不得标记 published=true')
  } else {
    if (auth.published === true) problems.push('未获生产授权却标记 published=true')
    if (auth.status !== 'NOT_GRANTED') problems.push('未获生产授权时 productionAuthorization.status 必须为 NOT_GRANTED')
  }
  return problems
}

function findAndroidTool(name) {
  const sdk = process.env.ANDROID_HOME || process.env.ANDROID_SDK_ROOT || path.join(os.homedir(), 'AppData', 'Local', 'Android', 'Sdk')
  const dirs = [sdk, path.join(sdk, 'build-tools')]
  const candidates = []
  if (fs.existsSync(path.join(sdk, 'build-tools'))) {
    const versions = fs.readdirSync(path.join(sdk, 'build-tools')).sort().reverse()
    for (const v of versions) candidates.push(path.join(sdk, 'build-tools', v, name), path.join(sdk, 'build-tools', v, name + '.bat'), path.join(sdk, 'build-tools', v, name + '.exe'))
  }
  for (const d of dirs) if (fs.existsSync(d)) candidates.push(path.join(d, name), path.join(d, name + '.bat'), path.join(d, name + '.exe'))
  return candidates.find((p) => fs.existsSync(p)) || null
}

function runTool(tool, args) {
  const r = spawnSync(tool, args, { encoding: 'utf8', shell: process.platform === 'win32', timeout: 120000 })
  if (r.error) throw r.error
  if (r.status !== 0) throw new Error(`${path.basename(tool)} exit ${r.status}: ${(r.stderr || r.stdout || '').slice(0, 300)}`)
  return r.stdout || ''
}

/** 仅用于正式 signed release APK：读取包名/版本/权限，并验证签名证书（非 debug）。 */
export function inspectSignedApk(apkPath) {
  const apksigner = findAndroidTool('apksigner')
  const aapt = findAndroidTool('aapt')
  if (!apksigner || !aapt) throw new Error('Android build-tools apksigner/aapt 不可用，无法核验正式签名 APK')
  const signOut = runTool(apksigner, ['verify', '--print-certs', apkPath])
  const certDigest = (signOut.match(/certificate SHA-256 digest:\s*([0-9a-fA-F]{64})/) || [])[1]
  if (!certDigest) throw new Error('apksigner 未输出 SHA-256 证书指纹')
  const badging = runTool(aapt, ['dump', 'badging', apkPath])
  const pkg = badging.match(/package:\s+name='([^']+)'\s+versionCode='([^']+)'\s+versionName='([^']+)'/)
  if (!pkg) throw new Error('aapt 未解析到 package/version')
  const permissions = [...badging.matchAll(/uses-permission:\s+name='([^']+)'/g)].map((m) => m[1])
  return {
    packageName: pkg[1], versionCode: pkg[2], versionName: pkg[3], certSha256: certDigest.toLowerCase(),
    permissions, signatureVerified: true,
  }
}

/**
 * 独立校验 release-manifest.json 与真实磁盘产物。
 * 返回 ok=false 表示清单/产物不一致；ok=true 且 blocked=true 表示清单语义一致但缺正式签名（非可发布）。
 */
export function verifyReleaseManifest(manifest, opts = {}) {
  const releaseDir = opts.releaseDir
  const repoRoot = opts.repoRoot || defaultRepoRoot
  const problems = []
  if (!releaseDir) return { ok: false, blocked: false, ready: false, problems: ['verifyReleaseManifest 需要 releaseDir'] }
  if (!manifest || typeof manifest !== 'object') return { ok: false, blocked: false, ready: false, problems: ['manifest 不是对象'] }
  problems.push(...validateProductionProfile(PROFILE).map((x) => `release profile: ${x}`))
  const v = checkVersionSingleSource(repoRoot, PROFILE)
  problems.push(...v.problems)
  const cfg = checkReleaseSourceConfig(repoRoot, PROFILE)
  problems.push(...cfg.problems)
  if (manifest.taskId !== PROFILE.taskId) problems.push('manifest.taskId 不符')
  if (manifest.versionName !== PROFILE.versionName) problems.push('manifest.versionName 与版本单一来源不符')
  if (Number(manifest.versionCode) !== PROFILE.versionCode) problems.push('manifest.versionCode 与版本单一来源不符')
  if (manifest.packageName !== PROFILE.packageName) problems.push('manifest.packageName 不符')
  if (manifest.baseline !== PROFILE.baseline) problems.push('manifest.baseline 不符')
  const expectedBranch = opts.expectedBranch || null
  if (expectedBranch) {
    if (manifest.branch !== expectedBranch) problems.push('manifest.branch 不符')
  } else if (manifest.branch !== PROFILE.branch && manifest.branch !== 'main') {
    problems.push('manifest.branch 不符')
  }
  if (!manifest.codeCommit || manifest.codeCommit === PROFILE.baseline) problems.push('manifest.codeCommit 必须为本卡后继提交，不能等于 baseline')
  if (opts.expectedHead && manifest.codeCommit !== opts.expectedHead) problems.push('manifest.codeCommit 与最终 HEAD 不一致')
  if (manifest.endpoints?.h5BaseUrl !== PROFILE.h5Url || manifest.endpoints?.apiBaseUrl !== PROFILE.apiUrl || manifest.endpoints?.h5BuildApiBase !== PROFILE.h5ApiBase) problems.push('manifest endpoints 与生产配置不符')

  const h5DirRel = manifest.artifacts?.h5?.dir
  if (h5DirRel !== 'h5') problems.push('manifest.artifacts.h5.dir 必须为 h5（受控发布目录内）')
  const h5Res = validateH5Artifact(path.join(releaseDir, 'h5'))
  problems.push(...h5Res.problems.map((x) => `h5 artifact: ${x}`))
  if (h5Res.artifact) {
    const h = manifest.artifacts?.h5 || {}
    for (const [k, mk] of [['fileCount', 'fileCount'], ['totalBytes', 'totalBytes'], ['artifactTreeSha256', 'artifactTreeSha256'], ['indexHtmlSha256', 'indexHtmlSha256']]) {
      if (h[k] !== h5Res.artifact[mk]) problems.push(`manifest.artifacts.h5.${k} 与真实 H5 产物不一致`)
    }
    if (!Array.isArray(h.files) || h.files.length !== h5Res.artifact.files.length) problems.push('manifest.artifacts.h5.files 未提供或文件数不一致')
    else {
      for (let i = 0; i < h5Res.artifact.files.length; i++) {
        const a = h5Res.artifact.files[i]; const b = h.files[i]
        if (!b || b.path !== a.path || b.bytes !== a.bytes || String(b.sha256).toLowerCase() !== a.sha256) { problems.push(`manifest.artifacts.h5.files[${i}] 与真实文件不一致 (${a.path})`); break }
      }
    }
  }

  const apk = manifest.artifacts?.apk
  let blocked = false
  const okText = (s) => typeof s === 'string' && s.trim().length > 0
  if (!apk) problems.push('manifest 缺少 artifacts.apk 状态')
  else if (apk.status === 'BLOCKED_RELEASE_SIGNING') {
    blocked = true
    if (manifest.releaseStatus !== 'BLOCKED_RELEASE_SIGNING') problems.push('BLOCKED_RELEASE_SIGNING 时 releaseStatus 必须一致')
    if (apk.available !== false) problems.push('BLOCKED_RELEASE_SIGNING 时 apk.available 必须为 false')
    if (manifest.signing?.status !== 'BLOCKED_RELEASE_SIGNING') problems.push('manifest.signing.status 必须为 BLOCKED_RELEASE_SIGNING')
    const apks = walkFiles(releaseDir).filter((f) => f.toLowerCase().endsWith('.apk'))
    if (apks.length) problems.push('BLOCKED_RELEASE_SIGNING 的发布目录不得夹带 APK')
    if (!okText(apk.reason)) problems.push('BLOCKED_RELEASE_SIGNING 必须写明原因')
  } else if (apk.status === 'SIGNED_RELEASE') {
    if (manifest.releaseStatus !== 'candidate-not-published') problems.push('SIGNED_RELEASE 时 releaseStatus 必须为 candidate-not-published')
    if (manifest.signing?.status !== 'SIGNED_RELEASE') problems.push('SIGNED_RELEASE 时 manifest.signing.status 必须一致')
    if (!apk.file || path.basename(apk.file) !== apk.file) problems.push('APK 文件名为空或含目录')
    const apkAbs = path.join(releaseDir, apk.file || '')
    if (!fs.existsSync(apkAbs)) problems.push('manifest 指向的 APK 不存在')
    else {
      const buf = fs.readFileSync(apkAbs)
      if (buf.length !== apk.size) problems.push('APK size 与清单不一致')
      if (sha256Buf(buf) !== String(apk.sha256).toLowerCase()) problems.push('APK SHA-256 与清单不一致')
      try {
        const info = inspectSignedApk(apkAbs)
        for (const [k, expected] of [['packageName', PROFILE.packageName], ['versionName', PROFILE.versionName], ['versionCode', String(PROFILE.versionCode)], ['certSha256', String(manifest.signing?.authorizedCertSha256 || '').toLowerCase()]]) {
          if (info[k] !== expected) problems.push(`apksigner/aapt 核验 ${k} 不一致 (${info[k]} != ${expected})`)
        }
        if (!/^(?!0{64}$)[0-9a-f]{64}$/.test(info.certSha256)) problems.push('APK 证书 SHA-256 非法')
        if (manifest.signing?.nonDebug !== true) problems.push('manifest.signing.nonDebug 必须为 true')
        if (info.certSha256 !== String(PROFILE.releaseCertSha256).toLowerCase()) problems.push('release APK 证书 SHA-256 与 1.0.6 目标证书不一致（同包名不同签名不可覆盖升级）')
        for (const perm of ['android.permission.INTERNET', 'android.permission.POST_NOTIFICATIONS', 'android.permission.BLUETOOTH_SCAN', 'android.permission.BLUETOOTH_CONNECT', 'android.permission.CAMERA']) {
          if (!info.permissions.includes(perm)) problems.push(`release APK 缺少权限 ${perm}`)
        }
      } catch (e) { problems.push(`正式签名 APK 无法核验: ${e.message}`) }
    }
    if (manifest.signing?.nonDebug !== true) problems.push('manifest.signing.nonDebug 必须为 true')
  } else problems.push('manifest.artifacts.apk.status 非法（应为 SIGNED_RELEASE 或 BLOCKED_RELEASE_SIGNING）')

  problems.push(...validateRollbackPlan(manifest.rollback).map((x) => `rollback: ${x}`))
  problems.push(...validateStepList('installUpgrade.steps', manifest.installUpgrade?.steps))
  problems.push(...validateStepList('healthCheck.steps', manifest.healthCheck?.steps))
  problems.push(...validateProductionAuthorization(manifest.productionAuthorization).map((x) => `authorization: ${x}`))
  if (manifest.productionAuthorization?.authorized !== false) problems.push('本卡未获生产授权，manifest.productionAuthorization.authorized 必须为 false')
  if (manifest.notPublished !== true || manifest.productionAuthorization?.published !== false) problems.push('本卡未发布：notPublished 必须 true 且 published 必须 false')

  const ok = problems.length === 0
  return { ok, blocked, ready: ok && !blocked, problems }
}

export function defaultRollbackPlan() {
  return {
    summary: '本卡只准备回滚材料，未执行任何生产切换；发布前必须由发布负责人/业主按九项授权登记当前正式版本与备份点，健康检查失败立即停止并回滚。',
    previousRelease: '发布前登记生产实际在版版本与备份点；同包名历史候选 projects/ms/releases/mobile/1.0.6/zhixiang-app-1.0.6.apk（com.zhixiang.app，SHA-256 B75B3D1D0A7A7BEE27EA0A468E85A9AF228C5B0A0EB49B4320ECA0242E4B4450）仅在 1.0.8 与其签名证书一致（9cc5…2d2c）且生产在用/备份成功时可作回滚包；1.0.4/1.0.5 同理，未确认前不得自称可回滚',
    steps: [...ROLLBACK_STEPS],
    productionActionsExecuted: false,
    owner: '待生产授权时指定（发布负责人=凌舟；回滚负责人按九项授权登记）',
  }
}

export function buildReleaseManifest({ head, branch, generatedAt = new Date().toISOString(), h5Artifact, apk, h5BuildExitCode = null, apkAttemptExitCode = null, host = os.hostname() }) {
  const commands = releaseBuildCommands(PROFILE)
  const blocked = !apk || apk.status === 'BLOCKED_RELEASE_SIGNING'
  const m = {
    manifestVersion: 1,
    kind: 'mobile-hybrid-release-candidate',
    taskId: PROFILE.taskId,
    product: PROFILE.product,
    candidate: PROFILE.candidate,
    versionName: PROFILE.versionName,
    versionCode: PROFILE.versionCode,
    packageName: PROFILE.packageName,
    codeCommit: head,
    baseline: PROFILE.baseline,
    branch: branch || PROFILE.branch,
    generatedAt,
    buildHost: { hostname: host, platform: os.platform(), release: os.release(), node: process.version },
    releaseStatus: blocked ? 'BLOCKED_RELEASE_SIGNING' : 'candidate-not-published',
    notPublished: true,
    artifacts: { h5: h5Artifact, apk: apk || { status: 'BLOCKED_RELEASE_SIGNING', available: false, reason: '未提供业主正式签名材料（keystore/环境变量）；未构建正式 release APK，未做 release 真机冒烟。' } },
    endpoints: { h5BaseUrl: PROFILE.h5Url, apiBaseUrl: PROFILE.apiUrl, h5BuildApiBase: PROFILE.h5ApiBase, webViewHost: new URL(PROFILE.h5Url).hostname },
    lineage: {
      parentTask: PROFILE.parentTask,
      baseline: PROFILE.baseline,
      note: '唯一代码基线为门2通过候选 3618143d（最终 debug 真机验收 APK A617CC50…D3C）；本卡只允许版本/签名/发布脚本/发布元数据与必要配置差异，不改功能/视觉/交互/业务行为。',
    },
    build: {
      h5: { ...commands.h5, exitCode: h5BuildExitCode },
      apk: { ...commands.apk, attempted: true, exitCode: apkAttemptExitCode, result: blocked ? 'BLOCKED_RELEASE_SIGNING' : 'BUILT_SIGNED_RELEASE' },
    },
    signing: blocked ? {
      status: 'BLOCKED_RELEASE_SIGNING', requiredEnv: [...RELEASE_SIGNING_ENV], authorizedCertSha256: null, nonDebug: null,
      note: '正式签名材料未提供；release 任务 fail-closed；不把 debug 签名包称为正式发布包。',
    } : {
      status: 'SIGNED_RELEASE', requiredEnv: [...RELEASE_SIGNING_ENV], authorizedCertSha256: apk.certSha256, nonDebug: true,
      note: '由业主授权 keystore 签名，经 apksigner/aapt 独立核验。',
    },
    knownBoundaries: [...KNOWN_BOUNDARIES],
    rollback: defaultRollbackPlan(),
    installUpgrade: {
      status: blocked ? 'BLOCKED_RELEASE_SIGNING' : 'READY_FOR_AUTHORIZED_INSTALL',
      steps: [...INSTALL_UPGRADE_STEPS],
      note: blocked ? '无正式签名 APK：Android 安装/升级与 release 真机冒烟 BLOCKED_RELEASE_SIGNING；H5 产物与发布步骤仅作候选准备，未发布。' : '正式签名 APK 就绪；安装/升级与真机冒烟须在业主授权范围内执行。',
    },
    healthCheck: {
      status: 'NOT_EXECUTED',
      steps: [...HEALTH_CHECK_STEPS],
      note: '本卡未连接生产、未执行生产健康检查；仅准备检查步骤，须在业主九项授权维护窗口内由发布负责人执行。',
    },
    productionAuthorization: {
      status: 'NOT_GRANTED', authorized: false, published: false, requiredFields: [...AUTHORIZATION_FIELDS],
      note: '未获业主九项书面生产授权：未 push/merge/deploy/对外分发；生产动作由凌舟按授权执行。',
    },
    generatedBy: 'app-mobile/scripts/release-candidate.mjs',
    note: '本卡只形成可发布候选/工程候选与回滚材料；未执行生产发布。',
  }
  return m
}

export function generateReleaseManifest({ repoRoot = defaultRepoRoot, releaseDir, h5Source, head, branch, generatedAt, h5BuildExitCode = null, apkAttemptExitCode = null, apkPath = null }) {
  const version = checkVersionSingleSource(repoRoot, PROFILE)
  const cfg = checkReleaseSourceConfig(repoRoot, PROFILE)
  const prof = validateProductionProfile(PROFILE)
  const problems = [...version.problems, ...cfg.problems, ...prof]
  if (!head) {
    const r = spawnSync('git', ['-C', repoRoot, 'rev-parse', 'HEAD'], { encoding: 'utf8' })
    if (r.status !== 0) problems.push('无法读取 git HEAD')
    head = (r.stdout || '').trim()
  }
  if (!branch) branch = PROFILE.branch
  if (head === PROFILE.baseline) problems.push('最终 codeCommit 不能仍等于 baseline（需有本卡改动提交）')
  if (!fs.existsSync(h5Source)) problems.push(`H5 构建目录不存在: ${h5Source}`)
  if (problems.length) throw new Error(problems.join('; '))
  fs.mkdirSync(releaseDir, { recursive: true })
  const h5Dest = path.join(releaseDir, 'h5')
  fs.rmSync(h5Dest, { recursive: true, force: true })
  fs.cpSync(h5Source, h5Dest, { recursive: true })
  const h5Res = validateH5Artifact(h5Dest)
  if (!h5Res.ok) throw new Error('H5 产物校验失败: ' + h5Res.problems.join('; '))
  let apk = null
  if (apkPath && fs.existsSync(apkPath)) {
    const info = inspectSignedApk(apkPath)
    if (info.packageName !== PROFILE.packageName || info.versionName !== PROFILE.versionName || String(info.versionCode) !== String(PROFILE.versionCode)) throw new Error('release APK 包名/版本与 PROFILE 不符')
    if (info.certSha256 !== String(PROFILE.releaseCertSha256).toLowerCase()) throw new Error('release APK 证书 SHA-256 与 1.0.6 目标证书不一致；停止签名/发布并回报，不得同包名不同签名覆盖')
    const base = 'zhixiang-zxform-engine-1.0.8.apk'
    const dest = path.join(releaseDir, base)
    fs.copyFileSync(apkPath, dest)
    apk = { status: 'SIGNED_RELEASE', available: true, file: base, size: fs.statSync(dest).size, sha256: sha256File(dest), packageName: info.packageName, versionName: info.versionName, versionCode: info.versionCode, certSha256: info.certSha256, signatureVerified: true, permissions: info.permissions }
  }
  const manifest = buildReleaseManifest({ head, branch, generatedAt, h5Artifact: h5Res.artifact, apk, h5BuildExitCode, apkAttemptExitCode })
  const manifestPath = path.join(releaseDir, 'release-manifest.json')
  fs.writeFileSync(manifestPath, JSON.stringify(manifest, null, 2) + '\n', 'utf8')
  const verification = verifyReleaseManifest(manifest, { releaseDir, repoRoot, expectedHead: head, expectedBranch: branch })
  return { manifestPath, manifest, verification }
}

function parseArgs(argv) {
  const args = {}
  for (let i = 0; i < argv.length; i++) {
    if (!argv[i].startsWith('--')) continue
    const k = argv[i].slice(2)
    const v = argv[i + 1] && !argv[i + 1].startsWith('--') ? argv[++i] : 'true'
    args[k] = v
  }
  return args
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url))
if (isMain) {
  const argv = process.argv.slice(2)
  const cmd = argv.shift() || 'check'
  const args = parseArgs(argv)
  const repoRoot = args['repo-root'] ? path.resolve(args['repo-root']) : defaultRepoRoot
  const log = (o) => console.log(JSON.stringify(o, null, 2))
  if (cmd === 'check') {
    const profileProblems = validateProductionProfile(PROFILE)
    const version = checkVersionSingleSource(repoRoot, PROFILE)
    const cfg = checkReleaseSourceConfig(repoRoot, PROFILE)
    const signing = releaseSigningStatus(process.env)
    const ok = profileProblems.length === 0 && version.ok && cfg.ok
    log({ command: 'release-candidate check', ok, profileProblems, version, sourceConfig: cfg, buildCommands: releaseBuildCommands(PROFILE), signing })
    process.exitCode = ok ? 0 : 1
  } else if (cmd === 'generate') {
    try {
      const releaseDir = args['release-dir'] ? path.resolve(args['release-dir']) : ''
      if (!releaseDir) throw new Error('需要 --release-dir')
      const h5Source = args['h5-source'] ? path.resolve(args['h5-source']) : path.join(repoRoot, 'app-mobile/dist/build/h5')
      const r = generateReleaseManifest({
        repoRoot, releaseDir, h5Source, head: args.head, branch: args.branch, generatedAt: args['generated-at'],
        h5BuildExitCode: args['h5-build-exit'] !== undefined ? Number(args['h5-build-exit']) : null,
        apkAttemptExitCode: args['apk-attempt-exit'] !== undefined ? Number(args['apk-attempt-exit']) : null,
        apkPath: args.apk ? path.resolve(args.apk) : null,
      })
      log({ command: 'release-candidate generate', manifestPath: r.manifestPath, releaseStatus: r.manifest.releaseStatus, verification: r.verification })
      process.exitCode = r.verification.ok ? 0 : 1
    } catch (e) { console.error('RELEASE_MANIFEST_GENERATE_FAILED ' + e.message); process.exitCode = 1 }
  } else if (cmd === 'verify') {
    const releaseDir = args['release-dir'] ? path.resolve(args['release-dir']) : ''
    const manifestPath = args.manifest ? path.resolve(args.manifest) : path.join(releaseDir, 'release-manifest.json')
    if (!releaseDir || !fs.existsSync(manifestPath)) { console.error('需要 --release-dir 且 release-manifest.json 存在'); process.exitCode = 1 }
    else {
      let manifest
      try { manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8')) } catch (e) { console.error('manifest 解析失败: ' + e.message); process.exitCode = 1; manifest = null }
      if (manifest) {
        const headArg = args.head
        const v = verifyReleaseManifest(manifest, { releaseDir, repoRoot, expectedHead: headArg, expectedBranch: args.branch || null })
        const result = v.ok && v.blocked ? 'BLOCKED_RELEASE_SIGNING' : v.ok && v.ready ? 'RELEASE_CANDIDATE_VERIFY_PASS' : 'RELEASE_MANIFEST_VERIFY_FAIL'
        log({ command: 'release-manifest-verify', result, releaseDir, codeCommit: manifest.codeCommit, h5FileCount: manifest.artifacts?.h5?.fileCount, verification: v })
        process.exitCode = v.ok ? (v.blocked ? 2 : 0) : 1
      }
    }
  } else if (cmd === 'inspect-apk') {
    try { log(inspectSignedApk(path.resolve(args.apk))); process.exitCode = 0 } catch (e) { console.error('INSPECT_APK_FAILED ' + e.message); process.exitCode = 1 }
  } else {
    console.error('用法: node scripts/release-candidate.mjs check|generate|verify|inspect-apk [--...]')
    process.exitCode = 1
  }
}
