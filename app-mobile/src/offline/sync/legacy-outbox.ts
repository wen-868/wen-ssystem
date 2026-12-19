/**
 * 旧版内容相关幂等键残留清理（MS-MOB-ZXFORM-FORM-SET-02 前置）
 *
 * 旧版 makeSaleIdempotencyKey 把 payload 算入哈希，导致同一 clientId 的内容变化产生新键；
 * 升级为稳定键（仅 tenantId + action + clientId）后，旧键行可能残留在 zx_outbox。
 *
 * 清理策略（幂等、可重复执行）：
 *  - 仅处理同租户、action='sale.create'、entity_type='sale_order' 且该 clientId 存在本地
 *    销售单（zx_local_document.doc_type='sale_order'）的旧键行——可确认属于旧内容相关键；
 *  - 仅处理 pending / failed / conflict 行；sending / done 行与其它 action 一律保留；
 *  - 跨租户不触碰；新库无旧键时为空操作；
 *  - 不删除稳定键行（row.idempotencyKey === makeSaleIdempotencyKey(tenant, clientId)）。
 */
import type { LocalDatabase } from '../db/types'
import { assertTenantId } from '../session-scope'
import { hashText, stableStringify } from '../../zxform/core/registry'
import { listOutboxRows, deleteOutboxRow } from '../repositories/outbox-repo'
import { makeSaleIdempotencyKey, SALE_DOC_TYPE } from '../repositories/sale-documents'

export interface LegacyOutboxCleanupResult {
    tenantId: string | null
    scanned: number
    removed: number
    keptOtherAction: number
    keptSendingOrDone: number
    keptStable: number
    keptUnconfirmed: number
}

/** 旧版 makeSaleIdempotencyKey 算法（含 payload），仅用于识别旧键行 */
export function makeLegacySaleIdempotencyKey(tenantId: string, clientId: string, payload: Record<string, unknown>): string {
    const material = stableStringify({
        tenantId: assertTenantId(tenantId),
        action: 'sale.create',
        entityType: SALE_DOC_TYPE,
        entityId: clientId,
        payload: payload ?? {},
    })
    return `zx-op-${hashText(material)}`
}

/** 读取某租户（或全部租户）本地销售单的 clientId 集合 */
async function loadLocalSaleClientIds(db: LocalDatabase, tenantId?: string): Promise<Map<string, Set<string>>> {
    const map = new Map<string, Set<string>>()
    const rows = tenantId
        ? await db.query<{ tenant_id: string; client_id: string }>(
              'SELECT tenant_id, client_id FROM zx_local_document WHERE tenant_id = ? AND doc_type = ?',
              [assertTenantId(tenantId), SALE_DOC_TYPE],
          )
        : await db.query<{ tenant_id: string; client_id: string }>(
              'SELECT tenant_id, client_id FROM zx_local_document WHERE doc_type = ?',
              [SALE_DOC_TYPE],
          )
    for (const row of rows || []) {
        if (!map.has(row.tenant_id)) map.set(row.tenant_id, new Set())
        map.get(row.tenant_id)!.add(String(row.client_id))
    }
    return map
}

/**
 * 幂等清理旧版内容相关幂等键行（可重复执行）。
 * tenantId 可选；不传时扫描全部租户，但每个租户内独立校验本地单据。
 */
export async function cleanupLegacySaleOutboxKeys(
    db: LocalDatabase,
    tenantId?: string,
): Promise<LegacyOutboxCleanupResult> {
    const tenant = tenantId ? assertTenantId(tenantId) : null
    const localDocs = await loadLocalSaleClientIds(db, tenant || undefined)
    const result: LegacyOutboxCleanupResult = {
        tenantId: tenant,
        scanned: 0,
        removed: 0,
        keptOtherAction: 0,
        keptSendingOrDone: 0,
        keptStable: 0,
        keptUnconfirmed: 0,
    }
    const tenants = tenant ? [tenant] : Array.from(new Set([...localDocs.keys(), ...(await listTenants(db))]))
    for (const t of tenants) {
        const rows = await listOutboxRows(db, t)
        const clientIds = localDocs.get(t) || new Set<string>()
        for (const row of rows) {
            result.scanned += 1
            if (row.action !== 'sale.create' || row.entityType !== SALE_DOC_TYPE) {
                result.keptOtherAction += 1
                continue
            }
            if (row.status === 'sending' || row.status === 'done') {
                result.keptSendingOrDone += 1
                continue
            }
            const stableKey = makeSaleIdempotencyKey(t, row.entityId)
            if (row.idempotencyKey === stableKey) {
                result.keptStable += 1
                continue
            }
            // 必须能确认：同租户存在本地销售单，且该键确为旧内容相关算法（对当前行 payload 复算命中）
            const confirmed = clientIds.has(String(row.entityId)) &&
                row.idempotencyKey === makeLegacySaleIdempotencyKey(t, String(row.entityId), row.payload)
            if (!confirmed) {
                result.keptUnconfirmed += 1
                continue
            }
            if (await deleteOutboxRow(db, t, row.idempotencyKey)) {
                result.removed += 1
            }
        }
    }
    return result
}

async function listTenants(db: LocalDatabase): Promise<string[]> {
    const rows = await db.query<{ tenant_id: string }>('SELECT DISTINCT tenant_id FROM zx_outbox')
    return (rows || []).map((r) => String(r.tenant_id)).filter(Boolean)
}
