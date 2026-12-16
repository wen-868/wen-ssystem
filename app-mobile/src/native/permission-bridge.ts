/**
 * 原生底座 · 权限与按钮门统一入口（MS-MOB-NATIVE-FOUNDATION-01）
 *
 * 现状：`config/button-gates.ts`（按钮门）、`config/permission-gates.ts`（入口/权限码）、
 * `config/permission-view-state.ts`（三态）已实现 fail-closed 语义。
 * 本文件不改判定规则，只给原生底座/非组件代码一个统一调用口径：
 *  - 写动作必须经 `guardNativeWrite`，只认 `buttonGateAllowsWrite` 结果；
 *  - 权限码为空/未取到/请求失败/无登录态一律拒绝（不沿用旧 `can()` 对 null 的放行）；
 *  - 文案只用 `ButtonGateResult.hint`（不泄漏内部权限码）。
 */
import {
    resolveButtonGate,
    buttonGateAllowsWrite,
    type ButtonGateResult
} from '@/config/button-gates'
import { hasPermissionCodes, isEntryVisible } from '@/config/permission-gates'
import {
    resolvePermissionViewState,
    type PermissionRequestState,
    type PermissionViewStateResult
} from '@/config/permission-view-state'

export interface NativePermissionSnapshot {
    hasSession: boolean
    permissions: readonly string[] | null | undefined
    requestState: PermissionRequestState
    cachedPermissions?: readonly string[] | null
}

export interface NativeWriteGuardResult {
    allowed: boolean
    gate: ButtonGateResult
}

/** 从登录用户态构造快照：未持有数组时按 initialized 推导 pending/failed（与 usePermissionGate 同口径） */
export function buildNativePermissionSnapshot(input: {
    hasSession: boolean
    permissions: readonly string[] | null | undefined
    initialized?: boolean
    cachedPermissions?: readonly string[] | null
}): NativePermissionSnapshot {
    let requestState: PermissionRequestState
    if (Array.isArray(input.permissions)) requestState = 'ok'
    else requestState = input.initialized ? 'failed' : 'pending'
    return {
        hasSession: input.hasSession,
        permissions: input.permissions,
        requestState,
        cachedPermissions: input.cachedPermissions
    }
}

export function evaluateNativeButtonGate(
    snapshot: NativePermissionSnapshot,
    codes: readonly string[] | null | undefined
): ButtonGateResult {
    return resolveButtonGate({
        codes,
        permissions: snapshot.permissions,
        hasSession: snapshot.hasSession,
        requestState: snapshot.requestState,
        cachedPermissions: snapshot.cachedPermissions
    })
}

/** 写动作门禁：唯一判据 = buttonGateAllowsWrite */
export function guardNativeWrite(
    snapshot: NativePermissionSnapshot,
    codes: readonly string[] | null | undefined
): NativeWriteGuardResult {
    const gate = evaluateNativeButtonGate(snapshot, codes)
    return { allowed: buttonGateAllowsWrite(gate), gate }
}

/** 非按钮类动作的码判定（fail-closed：无会话/无码数组/空码集合/未全部持有 ⇒ false） */
export function hasNativePermission(
    snapshot: NativePermissionSnapshot,
    codes: readonly string[] | null | undefined
): boolean {
    if (!snapshot.hasSession) return false
    if (!codes || codes.length === 0) return false
    if (!Array.isArray(snapshot.permissions)) return false
    return hasPermissionCodes(snapshot.permissions, codes)
}

/** 入口显隐（与页面 usePermissionGate.canEntry 共用注册表与三态源） */
export function evaluateNativeEntry(entryId: string, snapshot: NativePermissionSnapshot): boolean {
    return isEntryVisible(entryId, {
        hasSession: snapshot.hasSession,
        requestState: snapshot.requestState,
        permissions: snapshot.permissions
    })
}

export function evaluateNativeViewState(snapshot: NativePermissionSnapshot): PermissionViewStateResult {
    return resolvePermissionViewState({
        hasSession: snapshot.hasSession,
        requestState: snapshot.requestState,
        permissions: snapshot.permissions
    })
}