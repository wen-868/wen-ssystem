import { describe, it, expect, afterEach } from 'vitest'
import { mkdtempSync, mkdirSync, writeFileSync, cpSync, rmSync, readFileSync } from 'node:fs'
import { join } from 'node:path'
import { tmpdir } from 'node:os'
import { fileURLToPath } from 'node:url'
import {
  PROFILE,
  RELEASE_SIGNING_ENV,
  releaseBuildCommands,
  validateProductionProfile,
  checkVersionSingleSource,
  checkReleaseSourceConfig,
  releaseSigningStatus,
  validateH5Artifact,
  validateRollbackPlan,
  validateProductionAuthorization,
  verifyReleaseManifest,
  buildReleaseManifest,
  defaultRollbackPlan,
} from '../scripts/release-candidate.mjs'

const repoRoot = fileURLToPath(new URL('../..', import.meta.url))
const tempDirs: string[] = []
afterEach(() => {
  for (const d of tempDirs.splice(0)) rmSync(d, { recursive: true, force: true })
})

function makeH5(root: string) {
  const h5 = join(root, 'h5')
  mkdirSync(join(h5, 'assets'), { recursive: true })
  writeFileSync(join(h5, 'index.html'), '<!doctype html><html><head><title>智享全链</title></head><body><script src="/assets/app.js"></script></body></html>\n')
  writeFileSync(join(h5, 'assets/app.js'), 'console.log("production build")\n')
  writeFileSync(join(h5, 'assets/app.css'), 'body{color:#222}\n')
  return h5
}

function fixture() {
  const dir = mkdtempSync(join(tmpdir(), 'zx-release-test-'))
  tempDirs.push(dir)
  const h5Source = makeH5(dir)
  const releaseDir = join(dir, 'release')
  mkdirSync(releaseDir)
  cpSync(h5Source, join(releaseDir, 'h5'), { recursive: true })
  const h5Res = validateH5Artifact(join(releaseDir, 'h5'))
  expect(h5Res.ok).toBe(true)
  const head = 'b'.repeat(40)
  const manifest = buildReleaseManifest({ head, branch: PROFILE.branch, generatedAt: '2026-12-27T00:00:00.000Z', h5Artifact: h5Res.artifact, host: 'test-host' })
  const mainManifest = buildReleaseManifest({ head, branch: 'main', generatedAt: '2026-12-27T00:00:00.000Z', h5Artifact: h5Res.artifact, host: 'test-host' })
  return { releaseDir, manifest, mainManifest, head }
}

describe('MS-MOB-HYBRID-RELEASE-01 发布候选门禁', () => {
  it('版本单一来源：真实仓 1.0.7 / 107 一致', () => {
    const r = checkVersionSingleSource(repoRoot, PROFILE)
    expect(r.problems).toEqual([])
    expect(r.ok).toBe(true)
    expect(r.found.pubspec).toBe('1.0.7+107')
  })

  it('发布清单必须记录实际来源分支（合并后 main，不得写死候选分支）', () => {
    const { mainManifest } = fixture()
    expect(mainManifest.branch).toBe('main')
  })

  it('正式包名锁定 com.zhixiang.app（历史发布口径），内部 namespace 保留', () => {
    expect(PROFILE.packageName).toBe('com.zhixiang.app')
    expect(PROFILE.namespace).toBe('com.zhixiang.zxform_engine')
    expect(PROFILE.releaseCertSha256).toBe('9cc5b46ea41685d008e66d300485dac6110826b0ee3136cda6ea487bf6742d2c')
    const gradle = readFileSync(join(repoRoot, 'app-native/android/app/build.gradle.kts'), 'utf8')
    expect(gradle).toMatch(/applicationId\s*=\s*"com\.zhixiang\.app"/)
    expect(gradle).not.toMatch(/applicationId\s*=\s*"com\.zhixiang\.zxform_engine"/)
    expect(gradle).toMatch(/namespace\s*=\s*"com\.zhixiang\.zxform_engine"/)
    expect(validateProductionProfile(PROFILE)).toEqual([])
    expect(checkReleaseSourceConfig(repoRoot, PROFILE).problems).toEqual([])
  })

  it('正式应用名与启动图标必须使用“智享全链”品牌资源，不得回退 Flutter 默认', () => {
    const manifest = readFileSync(
      join(repoRoot, 'app-native/android/app/src/main/AndroidManifest.xml'),
      'utf8',
    )
    expect(manifest).toContain('android:label="智享全链"')
    expect(manifest).not.toContain('android:label="zxform_engine"')
    for (const density of ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      const icon = readFileSync(
        join(repoRoot, `app-native/android/app/src/main/res/mipmap-${density}/ic_launcher.png`),
      )
      expect(icon.length).toBeGreaterThan(1000)
    }
    expect(checkReleaseSourceConfig(repoRoot, PROFILE).problems).toEqual([])
  })

  it('H5/API 生产地址必须受控 HTTPS，禁止 loopback/开发端口', () => {
    expect(validateProductionProfile(PROFILE)).toEqual([])
    expect(PROFILE.h5Url).toBe('https://m.onepan.cn')
    expect(PROFILE.apiUrl).toBe('https://api.onepan.cn/api')
    expect(PROFILE.flutterApiBaseUrl).toBe('https://api.onepan.cn')
    expect(PROFILE.flutterAiBaseUrl).toBe('https://m.onepan.cn/ai-api')
    const cmds = releaseBuildCommands(PROFILE)
    expect(cmds.apk.command).toContain('ZX_API_BASE_URL=https://api.onepan.cn ')
    expect(cmds.apk.command).toContain('ZX_H5_BASE_URL=https://m.onepan.cn')
    expect(cmds.apk.command).toContain('ZX_AI_BASE_URL=https://m.onepan.cn/ai-api')
    expect(cmds.apk.command).toContain(
      '--target-platform android-arm,android-arm64,android-x64',
    )
    expect(cmds.apk.command).not.toContain('ZX_HYBRID_DEBUG_LOOPBACK')
    expect(cmds.h5.env.VITE_API_BASE).toBe('/api')
  })

  it('Flutter API 根地址不能重复携带 /api（原生端点自带 /api 前缀）', () => {
    const cmds = releaseBuildCommands(PROFILE)
    expect(cmds.apk.command).not.toContain('ZX_API_BASE_URL=https://api.onepan.cn/api')
    expect(validateProductionProfile({ ...PROFILE, flutterApiBaseUrl: 'https://api.onepan.cn/api' })).toContain('Flutter API 根地址 path 必须为 /，原生端点自带 /api 前缀')
  })

  it('正式 release 签名配置 fail-closed 且不得回退 debug', () => {
    const gradle = readFileSync(join(repoRoot, 'app-native/android/app/build.gradle.kts'), 'utf8')
    expect(gradle).not.toMatch(/signingConfig\s*=\s*signingConfigs\.getByName\(\s*["']debug["']\s*\)/)
    expect(gradle).toContain('BLOCKED_RELEASE_SIGNING')
    for (const name of RELEASE_SIGNING_ENV) expect(gradle).toContain(name)
    const r = checkReleaseSourceConfig(repoRoot, PROFILE)
    expect(r.problems).toEqual([])
    expect(r.ok).toBe(true)
  })

  it('缺少正式签名材料时明确 BLOCKED_RELEASE_SIGNING', () => {
    const s = releaseSigningStatus({})
    expect(s.ready).toBe(false)
    expect(s.code).toBe('BLOCKED_RELEASE_SIGNING')
    expect(s.missing).toEqual([...RELEASE_SIGNING_ENV])
    expect(s.missing.join(',')).not.toContain('secret')
  })

  it('release 不得启用明文流量或 debug 网络配置', () => {
    const r = checkReleaseSourceConfig(repoRoot, PROFILE)
    expect(r.ok).toBe(true)
    expect(r.problems.join('\n')).not.toMatch(/usesCleartextTraffic|networkSecurityConfig|BLOCKED_RELEASE_SIGNING/)
  })

  it('H5 产物校验通过且不得含 localhost/loopback/开发端口/source map', () => {
    const dir = mkdtempSync(join(tmpdir(), 'zx-h5-test-'))
    tempDirs.push(dir)
    const h5 = makeH5(dir)
    const good = validateH5Artifact(h5)
    expect(good.ok).toBe(true)
    expect(good.artifact.fileCount).toBe(3)
    expect(good.artifact.artifactTreeSha256).toMatch(/^[0-9a-f]{64}$/)

    const badDir = join(dir, 'bad')
    mkdirSync(badDir, { recursive: true })
    writeFileSync(join(badDir, 'index.html'), '<script src="/assets/app.js"></script>\n')
    writeFileSync(join(badDir, 'assets.js'), 'fetch("http://localhost:8080/api") //# sourceMappingURL=app.js.map\n')
    writeFileSync(join(badDir, 'app.js.map'), '{}')
    const bad = validateH5Artifact(badDir)
    expect(bad.ok).toBe(false)
    expect(bad.problems.join('\n')).toMatch(/localhost|loopback|source map|sourceMappingURL/)
  })

  it('未获生产授权（false）且未发布时授权门禁通过', () => {
    const r = validateProductionAuthorization({ status: 'NOT_GRANTED', authorized: false, published: false })
    expect(r).toEqual([])
  })

  it('回滚清单缺失时必须被拒绝', () => {
    expect(validateRollbackPlan(defaultRollbackPlan())).toEqual([])
    const broken = structuredClone(defaultRollbackPlan())
    delete broken.steps
    expect(validateRollbackPlan(broken).join('\n')).toMatch(/rollback\.steps/)
    const broken2 = structuredClone(defaultRollbackPlan())
    broken2.previousRelease = ''
    expect(validateRollbackPlan(broken2).join('\n')).toMatch(/previousRelease/)
  })

  it('未获九项授权的生产发布配置必须被拒绝（越权配置）', () => {
    const auth: any = { status: 'NOT_GRANTED', authorized: true, published: true }
    const problems = validateProductionAuthorization(auth)
    expect(problems.length).toBeGreaterThan(0)
    expect(problems.join('\n')).toContain('authorized=true 但缺少九项')
    expect(problems.join('\n')).toContain('published=true')
  })

  it('release manifest 结构/产物哈希一致时通过（未签名状态明确 BLOCKED）', () => {
    const { releaseDir, manifest, head } = fixture()
    const r = verifyReleaseManifest(manifest, { releaseDir, repoRoot, expectedHead: head })
    expect(r.problems).toEqual([])
    expect(r.ok).toBe(true)
    expect(r.blocked).toBe(true)
    expect(r.ready).toBe(false)
    expect(manifest.releaseStatus).toBe('BLOCKED_RELEASE_SIGNING')
    expect(manifest.productionAuthorization.authorized).toBe(false)
    expect(manifest.notPublished).toBe(true)
    expect(manifest.installUpgrade.steps.length).toBeGreaterThanOrEqual(3)
    expect(manifest.healthCheck.steps.length).toBeGreaterThanOrEqual(3)
  })

  it('合并后从 main 构建的清单可被 verify 接受，且不会误写回候选分支', () => {
    const { releaseDir, mainManifest, head } = fixture()
    const r = verifyReleaseManifest(mainManifest, { releaseDir, repoRoot, expectedHead: head, expectedBranch: 'main' })
    expect(r.problems).toEqual([])
    expect(r.ok).toBe(true)
    expect(mainManifest.branch).toBe('main')
  })

  it('release manifest 安装/升级与健康检查步骤缺失必须被拒绝', () => {
    const { releaseDir, manifest, head } = fixture()
    const bad = structuredClone(manifest)
    bad.installUpgrade.steps = []
    bad.healthCheck.steps = []
    const r = verifyReleaseManifest(bad, { releaseDir, repoRoot, expectedHead: head })
    expect(r.ok).toBe(false)
    expect(r.problems.join('\n')).toContain('installUpgrade.steps')
    expect(r.problems.join('\n')).toContain('healthCheck.steps')
  })

  it('release manifest 哈希失配必须被拒绝', () => {
    const { releaseDir, manifest, head } = fixture()
    const bad = structuredClone(manifest)
    bad.artifacts.h5.artifactTreeSha256 = '0'.repeat(64)
    const r = verifyReleaseManifest(bad, { releaseDir, repoRoot, expectedHead: head })
    expect(r.ok).toBe(false)
    expect(r.problems.join('\n')).toContain('manifest.artifacts.h5.artifactTreeSha256')
    const bad2 = structuredClone(manifest)
    bad2.artifacts.h5.files[0].sha256 = 'f'.repeat(64)
    const r2 = verifyReleaseManifest(bad2, { releaseDir, repoRoot, expectedHead: head })
    expect(r2.ok).toBe(false)
    expect(r2.problems.join('\n')).toMatch(/manifest\.artifacts\.h5\.files\[0\]/)
  })

  it('release manifest 版本/包名/提交失配必须被拒绝', () => {
    const { releaseDir, manifest, head } = fixture()
    const bad = structuredClone(manifest)
    bad.versionName = '1.0.6'
    bad.versionCode = 106
    bad.packageName = 'com.zhixiang.zxform_engine'
    bad.codeCommit = PROFILE.baseline
    const r = verifyReleaseManifest(bad, { releaseDir, repoRoot, expectedHead: head })
    expect(r.ok).toBe(false)
    const p = r.problems.join('\n')
    expect(p).toContain('versionName')
    expect(p).toContain('versionCode')
    expect(p).toContain('packageName')
    expect(p).toContain('codeCommit 必须为本卡后继提交')
  })

  it('release manifest 回滚缺失或越权发布必须被拒绝', () => {
    const { releaseDir, manifest, head } = fixture()
    const bad = structuredClone(manifest)
    bad.rollback.steps = []
    const r = verifyReleaseManifest(bad, { releaseDir, repoRoot, expectedHead: head })
    expect(r.ok).toBe(false)
    expect(r.problems.join('\n')).toMatch(/rollback\.steps/)
    const bad2 = structuredClone(manifest)
    bad2.productionAuthorization.authorized = true
    bad2.productionAuthorization.published = true
    const r2 = verifyReleaseManifest(bad2, { releaseDir, repoRoot, expectedHead: head })
    expect(r2.ok).toBe(false)
    expect(r2.problems.join('\n')).toContain('authorized=true 但缺少九项')
  })
})
