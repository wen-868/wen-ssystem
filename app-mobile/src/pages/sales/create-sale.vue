<template>
    <view class="create-sale-page">
        <!-- 顶部栏（原稿 pg-hd：返回 + 动态单据标题 + 草稿/已保存徽标 + 三点） -->
        <view class="page-hd">
            <back-button @click="goBack" />
            <text class="hd-title">{{ docTitle }}</text>
            <view class="hd-status" :class="formLocked ? 'hd-status--saved' : 'hd-status--draft'">
                <text class="hd-status-text">{{ headerStatusText }}</text>
            </view>
            <view class="qo-menu-trigger" @tap="onMoreMenu">
                <view class="qo-menu-dot"></view>
                <view class="qo-menu-dot"></view>
                <view class="qo-menu-dot"></view>
            </view>
        </view>

        <!-- 单据类型分段导航（主段 销售/采购 + 子段 订单/销售单/退货/收款单） -->
        <view class="doc-nav doc-nav--group" v-if="!detailMode && groupDocs && groupDocs.length">
            <view v-if="groupFlow" class="doc-flow">
                <template v-for="(step, index) in groupFlow.steps" :key="step.label">
                    <view
                        class="doc-flow-card"
                        :class="{
                            'doc-flow-card--done': index < groupFlow.stage,
                            'doc-flow-card--current': index === groupFlow.stage
                        }"
                        @tap="onFlowStepTap(index)"
                    >
                        <view class="doc-flow-card-body">
                            <view class="doc-flow-card-top">
                                <view
                                    class="doc-flow-index"
                                    :class="{
                                        'doc-flow-index--done': index < groupFlow.stage,
                                        'doc-flow-index--current': index === groupFlow.stage
                                    }"
                                >
                                    <check-icon v-if="index < groupFlow.stage" class="doc-flow-check" />
                                    <text v-else class="doc-flow-index-text">{{ index + 1 }}</text>
                                </view>
                                <text class="doc-flow-state" :class="{ 'doc-flow-state--done': index < groupFlow.stage }">{{ step.role }}</text>
                            </view>
                            <text class="doc-flow-card-label">{{ step.label }}</text>
                        </view>
                    </view>
                    <view
                        v-if="index < groupFlow.steps.length - 1"
                        class="doc-flow-arrow"
                        :class="{ 'doc-flow-arrow--done': index < groupFlow.stage }"
                    ></view>
                </template>
            </view>
            <view v-else class="doc-nav-sub doc-nav-sub--group">
                <view
                    class="doc-seg doc-seg--sub"
                    v-for="tab in groupTabs"
                    :key="tab.key"
                    :class="{ 'doc-seg--sub-active': docKey === tab.key }"
                    @tap="selectGroupDoc(tab.key)"
                >
                    {{ tab.label }}
                </view>
            </view>
        </view>
        <view class="doc-nav" v-else-if="!standalone && !detailMode">
            <view class="doc-nav-main">
                <view class="doc-seg" :class="{ 'doc-seg--active': docMain === 'sale' }" @tap="switchDocMain('sale')">销售</view>
                <!--
          S3-230 入口权限门：采购主段承载 4 个采购写端点（下单/入库/退货/付款），
          只有在该账号**至少持有一个采购子段的门码**时才显示（子段本身再各自按码过滤）。
        -->
                <view
                    v-if="canAnyEntry(['purchase-sub-order', 'purchase-sub-inbound', 'purchase-sub-return', 'purchase-sub-payment'])"
                    class="doc-seg"
                    :class="{ 'doc-seg--active': docMain === 'purchase' }"
                    @tap="switchDocMain('purchase')"
                >
                    采购
                </view>
            </view>
            <view class="doc-nav-sub">
                <view
                    class="doc-seg doc-seg--sub"
                    v-for="s in docSubs"
                    :key="s"
                    :class="{ 'doc-seg--sub-active': docSub === s }"
                    @tap="selectDocSub(s)"
                >
                    {{ s }}
                </view>
            </view>
        </view>

        <!-- 真实流程状态（全部来自真实接口读回；非本地推断） -->
        <view class="flow-status" v-if="groupFlow && groupFlow.kind === 'sale' && flowBillNo">
            <text class="flow-status-text">{{ saleFlowStatusText }}</text>
            <text class="flow-status-hint" v-if="flowIdempotencyHint">{{ flowIdempotencyHint }}</text>
        </view>
        <view class="flow-status" v-if="groupFlow && groupFlow.kind === 'purchase' && purchaseOrderNo">
            <text class="flow-status-text">{{ purchaseFlowStatusText }}</text>
        </view>
        <view class="flow-error" v-if="flowError">
            <text class="flow-error-text">{{ flowError }}</text>
            <view class="flow-retry" @tap="retrySaleFlow">重试</view>
        </view>
        <view class="flow-error" v-if="purchaseError">
            <text class="flow-error-text">{{ purchaseError }}</text>
            <view class="flow-retry" @tap="retryPurchaseFlow">重试</view>
        </view>

        <!-- 当前门店（原稿 store-card：蓝渐变卡） -->
        <picker class="store-card" mode="selector" :range="storeNames" @change="onStoreCardChange">
            <view class="sc-main">
                <view class="sc-ico">
                    <image class="sc-ico-img" src="/static/icons/store-white.svg" mode="aspectFit" />
                </view>
                <view class="sc-body">
                    <text class="sc-label">当前门店</text>
                    <text class="sc-name">{{ storeCardName }}</text>
                </view>
                <text class="sc-arrow">›</text>
            </view>
        </picker>

        <!-- 单据表单容器：整页滚动，触屏任意位置均可上下滑动 -->
        <view class="sale-form-scroll">
            <view class="sale-form" :class="{ 'sale-form--locked': formLocked, 'sale-form--picking': isSalePickingStage }">
                <!-- 配送派单：配送员来自真实员工列表（不伪造人员） -->
                <view class="form-section" v-if="groupFlow?.kind === 'sale' && nextSaleAction === 'assignDelivery'">
                    <view class="form-row">
                        <view class="fr-body">
                            <text class="fr-label">配送员</text>
                        </view>
                        <text class="fr-value" :class="{ 'fr-value--placeholder': !flowDeliveryPersonName }">{{ deliveryStaffLoading ? '加载配送员...' : (flowDeliveryPersonName || '请选择配送员') }}</text>
                        <picker class="form-row-picker" mode="selector" :range="deliveryStaffNames" @change="onDeliveryPersonChange">
                            <view class="form-row-cover"></view>
                        </picker>
                    </view>
                </view>
                <!-- 退货：关联原单（原稿 link-box）+ 退货原因 + 退货仓库 -->
                <view class="form-section" v-if="isReturnDoc">
                    <view class="link-box">
                        <image class="lb-ico" src="/static/icons/ic/file-blue.svg" mode="aspectFit" />
                        <text class="lb-text">关联原单：{{ selectedSourceBill || '请选择' }}</text>
                        <text class="lb-arrow">›</text>
                        <picker
                            class="form-row-picker"
                            mode="selector"
                            :range="sourceBills"
                            range-key="label"
                            @change="onSourceBillChange"
                        >
                            <view class="form-row-cover"></view>
                        </picker>
                    </view>
                    <view class="form-row">
                        <view class="fr-body">
                            <text class="fr-label">退货原因</text>
                            <text class="fr-value" :class="{ 'fr-value--placeholder': !returnReason }">{{ returnReason || '请选择' }}</text>
                        </view>
                        <text class="fr-arrow">›</text>
                        <picker
                            class="form-row-picker"
                            mode="selector"
                            :range="returnReasonOptions"
                            @change="onReturnReasonChange"
                        >
                            <view class="form-row-cover"></view>
                        </picker>
                    </view>
                    <view class="form-row">
                        <view class="fr-body">
                            <text class="fr-label">退货仓库</text>
                            <text class="fr-value">{{ storeCardName }}</text>
                        </view>
                        <text class="fr-arrow">›</text>
                        <picker class="form-row-picker" mode="selector" :range="storeNames" @change="onStoreCardChange">
                            <view class="form-row-cover"></view>
                        </picker>
                    </view>
                </view>

                <!-- 关联销售单（收款单：前端反查客户与金额，按 Receipt 契约提交） -->
                <view class="form-section" v-if="docConfig.showSourceBill">
                    <view class="section-title">关联销售单</view>
                    <picker
                        class="qc-cell"
                        mode="selector"
                        :range="sourceBills"
                        range-key="label"
                        @change="onSourceBillChange"
                    >
                        <view class="qc-val">{{ sourceBillLabel }} <text class="qc-chev">▾</text></view>
                    </picker>
                </view>

                <!-- 客户（收款单：后端 createReceipt 必填 customerId，须从客户选择器获取，不能仅用源单反查名字） -->
                <view class="form-section" v-if="docConfig.showReceiptCustomer">
                    <view class="section-title">{{ docKey === 'sale_return' ? '客户' : '收款客户' }}</view>
                    <view class="qc-cell" @tap="openCustomerPicker">
                        <view class="qc-val">{{ receiptCustomerName || '请选择客户' }} <text class="qc-chev">▾</text></view>
                    </view>
                </view>

                <!-- 门店统一由顶部蓝渐变「当前门店」卡承担（原稿 store-card），不再单列表单块 -->

                <!-- 收款方式（收款单）：对齐 HTML .chip 胶囊选择 -->
                <view class="form-section" v-if="docConfig.showPayment">
                    <view class="section-title">{{ docKey === 'pur_payment' ? '付款方式' : '收款方式' }}</view>
                    <view class="chip-row">
                        <view
                            v-for="m in paymentOptions"
                            :key="m.value"
                            class="chip"
                            :class="{ 'chip--active': paymentMethod === m.value }"
                            @tap="selectPayment(m.value)"
                        >
                            {{ m.label }}
                        </view>
                    </view>
                </view>
                <!-- 客户 / 供应商 / 配送方式 / 日期（原稿 form-row 图标行列表，统一表单样式） -->
                <view class="form-section" v-if="docConfig.showCustomer || docConfig.showSupplier || docConfig.showDelivery || docConfig.showOrderDate">
                    <view class="form-row" v-if="docConfig.showSupplier">
                        <view class="fr-ico">
                            <image class="fr-ico-img" src="/static/icons/ic/users-blue.svg" mode="aspectFit" />
                        </view>
                        <view class="fr-body">
                            <text class="fr-label">供应商</text>
                            <text class="fr-value" :class="{ 'fr-value--placeholder': selectedSupplierId == null }">{{ supplierLabel }}</text>
                        </view>
                        <text class="fr-arrow">›</text>
                        <picker
                            class="form-row-picker"
                            mode="selector"
                            :range="supplierOptions"
                            range-key="name"
                            @change="onSupplierChange"
                        >
                            <view class="form-row-cover"></view>
                        </picker>
                    </view>
                    <view class="form-row" v-if="docConfig.showCustomer" @tap="openCustomerPicker">
                        <view class="fr-ico">
                            <image class="fr-ico-img" src="/static/icons/ic/users-blue.svg" mode="aspectFit" />
                        </view>
                        <view class="fr-body">
                            <text class="fr-label">客户</text>
                            <text class="fr-value" :class="{ 'fr-value--placeholder': !selectedCustomer }">{{ selectedCustomer?.name || '散客' }}</text>
                        </view>
                        <text class="fr-arrow">›</text>
                    </view>
                    <view class="form-row form-row--dropdown" v-if="docConfig.showDelivery" @tap="toggleDeliveryDropdown">
                        <view class="fr-ico">
                            <image class="fr-ico-img" src="/static/icons/ic/truck-blue.svg" mode="aspectFit" />
                        </view>
                        <view class="fr-body">
                            <text class="fr-label">配送方式</text>
                            <text class="fr-value">{{ deliveryMethod }}</text>
                        </view>
                        <text class="fr-arrow dropdown-arrow" :class="{ 'dropdown-arrow--open': deliveryDropdownOpen }">›</text>
                        <view class="inline-select-menu" v-if="deliveryDropdownOpen" @tap.stop>
                            <view
                                class="inline-select-option"
                                v-for="option in deliveryOptions"
                                :key="option"
                                :class="{ 'inline-select-option--active': deliveryMethod === option }"
                                @tap="selectDeliveryMethod(option)"
                            >
                                <text>{{ option }}</text>
                                <check-icon class="inline-select-check" v-if="deliveryMethod === option" />
                            </view>
                        </view>
                    </view>
                    <view class="form-row" v-if="docConfig.showOrderDate">
                        <view class="fr-ico">
                            <image class="fr-ico-img" src="/static/icons/ic/calendar-blue.svg" mode="aspectFit" />
                        </view>
                        <view class="fr-body">
                            <text class="fr-label">{{ docKey === 'sale_receipt' ? '收款日期' : docKey === 'pur_payment' ? '付款日期' : '单据日期' }}</text>
                        </view>
                        <text class="fr-value fr-value--date">{{ orderDate }}</text>
                        <picker class="form-row-picker" mode="date" :value="orderDate" @change="onDateChange">
                            <view class="form-row-cover"></view>
                        </picker>
                    </view>
                    <view
                        class="form-row"
                        v-if="docKey === 'sale_order' || docKey === 'pur_order'"
                    >
                        <view class="fr-ico">
                            <image class="fr-ico-img" src="/static/icons/ic/calendar-check-blue.svg" mode="aspectFit" />
                        </view>
                        <view class="fr-body">
                            <text class="fr-label">{{ docKey === 'sale_order' ? '交货日期' : '到货日期' }}</text>
                        </view>
                        <text class="fr-value fr-value--date">{{ deliveryDate || '请选择' }}</text>
                        <picker class="form-row-picker" mode="date" :value="deliveryDate" @change="onDeliveryDateChange">
                            <view class="form-row-cover"></view>
                        </picker>
                    </view>
                </view>

                <!-- 入库批次（采购入库：批次号 / 有效期 / 到票状态，均为真实录入） -->
                <view class="form-section" v-if="docConfig.showBatch">
                    <view class="special-field" v-if="showBatchNoField">
                        <text class="sf-label">批次号</text>
                        <input class="sf-input sf-input--mono" :value="batchNo" type="text" placeholder="录入批次号" placeholder-class="sf-placeholder" @input="onBatchChange" />
                    </view>
                    <view class="special-field" v-if="showExpiryField">
                        <text class="sf-label">有效期至</text>
                        <text class="sf-value" :class="{ 'sf-value--placeholder': !expiryDate }">{{ expiryDate || '请选择' }}</text>
                        <picker class="form-row-picker" mode="date" :value="expiryDate" @change="onExpiryChange">
                            <view class="form-row-cover"></view>
                        </picker>
                    </view>
                    <view class="special-field">
                        <text class="sf-label">到票状态</text>
                        <text class="sf-badge" :class="invoiceStatus === 'received' ? 'sf-badge--green' : 'sf-badge--orange'" @tap="toggleInvoiceStatus">{{ invoiceStatusLabel }}</text>
                    </view>
                </view>

                <!-- 商品明细（原稿 card：card-title + prod-list + add-prod-row） -->
                <view class="form-section" v-if="docConfig.showProducts">
                    <view class="card-title">
                        <text>商品明细</text>
                        <text class="ct-badge">{{ saleItems.length }} 种</text>
                    </view>

                    <!-- 空态（原稿 empty-prod：盒子图标 + 引导文案） -->
                    <view class="empty-prod" v-if="saleItems.length === 0">
                        <image class="empty-prod-img" src="/static/icons/es-box.svg" mode="aspectFit" />
                        <text class="ep-title">暂无商品</text>
                        <text class="ep-sub">点击下方「添加商品」或「扫码」快速录入</text>
                    </view>

                    <view
                        class="prod-item"
                        v-for="(item, index) in saleItems"
                        :key="index"
                        :class="{ 'prod-item--swiped': swipeOpenIndex === index }"
                        @touchstart="onSwipeStart(index)"
                        @touchmove.prevent="onSwipeMove(index, $event)"
                        @touchend="onSwipeEnd(index)"
                    >
                        <view class="swipe-hint" @tap="removeItem(index)">删除</view>
                        <view class="prod-item-content" data-zx-own-motion>
                            <view class="prod-main">
                                <view class="prod-thumb-col">
                                    <view class="prod-thumb" :style="{ background: itemTint(item.productName) }">
                                        <text class="pt-letter" :style="{ color: itemColor(item.productName) }">{{ firstChar(item.productName) }}</text>
                                    </view>
                                </view>
                                <view class="prod-body">
                                    <view class="prod-top">
                                        <view class="prod-info">
                                            <text class="prod-name">{{ item.productName }}</text>
                                            <text class="prod-gift" v-if="isGiftLine(item)">赠送</text>
                                            <text class="prod-spec" v-if="item.specs">{{ item.specs }}</text>
                                        </view>
                                        <text class="prod-sum" :class="{ 'prod-sum--red': docMain === 'purchase' }">{{ fmt(item.total ?? ((item.price ?? 0) * (item.quantity ?? 0))) }}</text>
                                    </view>
                                    <view class="prod-bottom">
                                        <view class="prod-unit">
                                            <text class="pu-label">单价</text>
                                            <input
                                                class="price-input"
                                                :value="item.price"
                                                type="digit"
                                                @input="onPriceChange(index, $event)"
                                                @blur="onPriceConfirm(index)"
                                            />
                                            <text class="pu-unit">/{{ item.baseUnit || item.unit || '' }}</text>
                                        </view>
                                        <view class="prod-qty-group">
                                            <view class="qty-ctrl" v-if="!formLocked">
                                                <view class="qty-btn" :class="{ 'qty-btn--disabled': (item.quantity ?? 0) <= 1 }" @tap.stop="decreaseQty(index)">−</view>
                                                <input
                                                    class="qty-input"
                                                    :value="item.quantity"
                                                    type="digit"
                                                    @input="onQtyChange(index, $event)"
                                                />
                                                <view class="qty-btn" @tap.stop="increaseQty(index)">+</view>
                                            </view>
                                            <text class="qty-read" v-else>{{ formatQuantity(item.quantity) }}</text>
                                            <view
                                                class="unit-capsule"
                                                v-if="item.unit"
                                                :class="{
                                                    'unit-capsule--box': isBoxUnitActive(item),
                                                    'unit-capsule--disabled': formLocked || !hasUnitToggle(item),
                                                    'unit-capsule--static': !hasUnitToggle(item)
                                                }"
                                                @tap.stop="toggleItemUnit(index)"
                                            >
                                                <view class="unit-orbit unit-orbit--a" v-if="hasUnitToggle(item)"></view>
                                                <view class="unit-orbit unit-orbit--b" v-if="hasUnitToggle(item)"></view>
                                                <text class="unit-capsule-text" :key="item.unit">{{ item.unit || '' }}</text>
                                            </view>
                                        </view>
                                    </view>
                                </view>
                            </view>
                            <!-- 追溯码（原稿 prod-trace：仅商品启用追溯码时显示；开单阶段不录入，拣货阶段录入） -->
                            <view class="prod-trace" v-if="item.traceEnabled && showTraceEntry" @tap="onTraceRowTap(item, index)">
                                <view class="prod-trace-head">
                                    <image class="pt-ico" src="/static/icons/trace-gray.svg" mode="aspectFit" />
                                    <text class="pt-label">追溯码</text>
                                    <view class="trace-codes-wrap" v-if="(item.traceCodes || []).length">
                                        <view class="trace-codes zx-collapse" :class="{ 'trace-codes--collapsed': !isTraceExpanded(item, index), 'is-collapsed': !isTraceExpanded(item, index) }">
                                            <view class="trace-chip" v-for="(tc, tcIdx) in item.traceCodes" :key="tc">
                                                <text class="trace-chip-text">{{ tc }}</text>
                                                <text class="trace-x" @tap.stop="removeTrace(index, tcIdx)">×</text>
                                            </view>
                                        </view>
                                        <view
                                            v-if="(item.traceCodes || []).length > 1"
                                            class="trace-toggle"
                                            @tap.stop="toggleTraceCodes(item, index)"
                                        >
                                            <text class="trace-toggle-arrow" :class="{ 'trace-toggle-arrow--open': isTraceExpanded(item, index) }">⌄</text>
                                        </view>
                                    </view>
                                </view>
                                <view class="prod-trace-entry">
                                    <input
                                        class="trace-input"
                                        :value="item.draftTrace || ''"
                                        type="text"
                                        placeholder="录入 / 扫描追溯码，回车确认"
                                        placeholder-class="trace-placeholder"
                                        @input="onTraceInput(index, $event)"
                                        @confirm="commitTrace(index)"
                                        @blur="commitTrace(index)"
                                    />
                                    <view class="trace-scan" @tap.stop="handleScanTrace(index)">
                                        <image class="trace-scan-img" src="/static/icons/ic/scan.svg" mode="aspectFit" />
                                        <text>扫码</text>
                                    </view>
                                    <view class="trace-scan trace-scan--continuous" @tap.stop="handleContinuousScanTrace(index)">
                                        <text>连续</text>
                                    </view>
                                </view>
                            </view>
                        </view>
                    </view>

                    <view class="add-prod-row">
                        <view class="add-btn add-btn--primary" @tap="openProductPicker">
                            <image class="add-btn-img" src="/static/icons/ic/plus.svg" mode="aspectFit" />
                            <text>添加商品</text>
                        </view>
                        <view class="add-btn add-btn--secondary" @tap="handleScanAdd">
                            <image class="add-btn-img" src="/static/icons/ic/scan.svg" mode="aspectFit" />
                            <text>扫码</text>
                        </view>
                    </view>
                </view>

                <!-- 待核销单据（收款单/付款单：真实单据列表勾选核销，原稿 verify-item） -->
                <view class="form-section" v-if="docConfig.showVerify">
                    <view class="card-title">
                        <text>待核销单据</text>
                        <text class="ct-badge">{{ verifiedCheckedCount }}/{{ verifiedDocs.length }}</text>
                    </view>
                    <view class="empty-prod" v-if="!verifiedLoading && verifiedDocs.length === 0">
                        <image class="empty-prod-img" src="/static/icons/es-box.svg" mode="aspectFit" />
                        <text class="ep-title">暂无可核销单据</text>
                    </view>
                    <view class="verify-item" v-for="(d, i) in verifiedDocs" :key="d.no">
                        <view class="verify-check" :class="{ 'verify-check--checked': d.checked }" @tap="toggleVerify(i)">
                            <check-icon v-if="d.checked" class="verify-check-mark" />
                        </view>
                        <view class="verify-info">
                            <text class="verify-no">{{ docKey === 'sale_receipt' ? '销售单' : '采购订单' }} {{ d.no }}</text>
                            <text class="verify-amount">{{ fmt(d.amount) }}</text>
                        </view>
                        <input
                            class="verify-input"
                            :value="d.verifyAmount || ''"
                            type="digit"
                            placeholder="核销额"
                            placeholder-class="sf-placeholder"
                            @input="onVerifyAmountChange(i, $event)"
                        />
                    </view>
                    <view class="special-field" v-if="docKey === 'pur_payment'">
                        <text class="sf-label">预付款抵扣</text>
                        <input class="sf-input sf-input--money" :value="prepaymentDeduct" type="digit" @input="onPrepayChange" />
                    </view>
                </view>

                <!-- 收款金额（收款单：随核销勾选自动带出，可手动微调，提交按后端 amount 契约） -->
                <view class="form-section" v-if="docConfig.showAmount">
                    <view class="section-title">收款金额</view>
                    <view class="amount-input-row">
                        <text class="price-unit">¥</text>
                        <input
                            class="discount-input"
                            :value="receiptAmount"
                            type="digit"
                            @input="onReceiptAmountChange"
                            placeholder="请输入收款金额"
                        />
                    </view>
                </view>

                <!-- 备注（原稿顺序：商品明细 → 备注 → 金额汇总） -->
                <view class="form-section" v-if="docConfig.showRemark">
                    <view class="section-title">备注</view>
                    <textarea
                        class="remark-input"
                        v-model="remark"
                        placeholder="请输入备注信息（选填）"
                        placeholder-class="remark-placeholder"
                    />
                </view>

                <!-- 含税卡（销售/采购：是否含税 toggle + 税率输入） -->
                <view class="form-section" v-if="docConfig.showTax">
                    <view class="special-field">
                        <text class="sf-label">是否含税</text>
                        <view class="tax-toggle" @tap="toggleTaxIncluded">
                            <text class="tax-toggle-text" :class="{ 'tax-toggle-text--on': taxIncluded }">{{ taxIncluded ? '含税' : '不含税' }}</text>
                            <view class="toggle-switch" :class="{ 'toggle-switch--on': taxIncluded }">
                                <view class="toggle-knob"></view>
                            </view>
                        </view>
                    </view>
                    <view class="special-field" v-if="taxIncluded">
                        <text class="sf-label">税率</text>
                        <view class="tax-rate-wrap">
                            <input
                                class="tax-rate-input"
                                :value="taxRate"
                                type="number"
                                maxlength="3"
                                @input="onTaxRateInput"
                            />
                            <text class="tax-rate-unit">%</text>
                        </view>
                    </view>
                </view>

                <!-- 金额汇总（原稿 summary-card：按单据类型分列） -->
                <view class="form-section" v-if="!docConfig.placeholder">
                    <view class="card-title">金额汇总</view>

                    <!-- 收款单 / 付款单 -->
                    <template v-if="isMoneyDoc">
                        <view class="amount-row">
                            <text class="amount-label">待核销总额</text>
                            <text class="amount-value amount-value--mono">{{ fmt(pendingTotal) }}</text>
                        </view>
                        <view class="amount-row">
                            <text class="amount-label">本次核销</text>
                            <text class="amount-value amount-value--mono">{{ fmt(verifiedTotal) }}</text>
                        </view>
                        <view class="amount-row" v-if="docKey === 'pur_payment'">
                            <text class="amount-label amount-label--red">预付款抵扣</text>
                            <text class="amount-value amount-value--red">-{{ fmt(prepaymentDeduct) }}</text>
                        </view>
                        <view class="sum-divider"></view>
                        <view class="amount-row amount-row--total">
                            <text class="amount-label amount-label--strong">{{ docKey === 'sale_receipt' ? '实收金额' : '实付金额' }}</text>
                            <text class="amount-value amount-value--total">{{ fmt(docTotal) }}</text>
                        </view>
                    </template>

                    <!-- 销售订单 -->
                    <template v-else-if="docKey === 'sale_order'">
                        <view class="amount-row">
                            <text class="amount-label">商品总额</text>
                            <text class="amount-value amount-value--mono">{{ fmt(totalAmount) }}</text>
                        </view>
                        <view class="amount-row" v-if="taxIncluded">
                            <text class="amount-label">税额</text>
                            <text class="amount-value amount-value--mono">{{ fmt(taxAmount) }}</text>
                        </view>
                        <view class="sum-divider"></view>
                        <view class="amount-row">
                            <text class="amount-label">定金金额</text>
                            <input class="sf-input sf-input--money" :value="deposit" type="digit" @input="onDepositChange" />
                        </view>
                        <view class="amount-row" v-if="isLogistics">
                            <text class="amount-label amount-label--orange">配送费</text>
                            <input class="sf-input sf-input--money sf-input--inline" :value="shipping" type="digit" @input="onShippingChange" />
                        </view>
                        <view class="amount-row" v-if="isLogistics">
                            <text class="amount-label">物流单号</text>
                            <view class="logi-wrap">
                                <input class="logi-input" :value="logisticsNo" type="text" placeholder="录入/扫描物流单号" placeholder-class="sf-placeholder" @input="onLogisticsChange" />
                                <view class="logi-scan" @tap="scanLogistics">
                                    <image class="logi-scan-img" src="/static/icons/ic/scan.svg" mode="aspectFit" />
                                    <text>扫码</text>
                                </view>
                            </view>
                        </view>
                        <view class="amount-row amount-row--total">
                            <text class="amount-label amount-label--strong">剩余尾款</text>
                            <text class="amount-value amount-value--total">{{ fmt(Math.max(0, docTotal - deposit)) }}</text>
                        </view>
                    </template>

                    <!-- 采购订单 -->
                    <template v-else-if="docKey === 'pur_order'">
                        <view class="amount-row">
                            <text class="amount-label">商品总额</text>
                            <text class="amount-value amount-value--mono">{{ fmt(totalAmount) }}</text>
                        </view>
                        <view class="amount-row" v-if="taxIncluded">
                            <text class="amount-label">税额</text>
                            <text class="amount-value amount-value--mono">{{ fmt(taxAmount) }}</text>
                        </view>
                        <view class="sum-divider"></view>
                        <view class="amount-row">
                            <text class="amount-label">定金金额</text>
                            <input class="sf-input sf-input--money" :value="deposit" type="digit" @input="onDepositChange" />
                        </view>
                        <view class="amount-row" v-if="isLogistics">
                            <text class="amount-label">物流单号</text>
                            <view class="logi-wrap">
                                <input class="logi-input" :value="logisticsNo" type="text" placeholder="录入/扫描物流单号" placeholder-class="sf-placeholder" @input="onLogisticsChange" />
                                <view class="logi-scan" @tap="scanLogistics">
                                    <image class="logi-scan-img" src="/static/icons/ic/scan.svg" mode="aspectFit" />
                                    <text>扫码</text>
                                </view>
                            </view>
                        </view>
                        <view class="amount-row amount-row--total">
                            <text class="amount-label amount-label--strong">剩余尾款</text>
                            <text class="amount-value amount-value--total">{{ fmt(Math.max(0, docTotal - deposit)) }}</text>
                        </view>
                    </template>

                    <!-- 销售单（仓库拣货/配送）：只展示商品、税额、配送费 -->
                    <template v-else-if="docKey === 'sale_ticket'">
                        <view class="amount-row">
                            <text class="amount-label">商品总额</text>
                            <text class="amount-value amount-value--mono">{{ fmt(totalAmount) }}</text>
                        </view>
                        <view class="amount-row" v-if="taxIncluded">
                            <text class="amount-label">税额</text>
                            <text class="amount-value amount-value--mono">{{ fmt(taxAmount) }}</text>
                        </view>
                        <view class="amount-row" v-if="isLogistics">
                            <text class="amount-label amount-label--orange">配送费</text>
                            <input class="sf-input sf-input--money sf-input--inline" :value="shipping" type="digit" @input="onShippingChange" />
                        </view>
                        <view class="sum-divider"></view>
                        <view class="amount-row" v-if="isLogistics">
                            <text class="amount-label">物流单号</text>
                            <view class="logi-wrap">
                                <input class="logi-input" :value="logisticsNo" type="text" placeholder="录入/扫描物流单号" placeholder-class="sf-placeholder" @input="onLogisticsChange" />
                                <view class="logi-scan" @tap="scanLogistics">
                                    <image class="logi-scan-img" src="/static/icons/ic/scan.svg" mode="aspectFit" />
                                    <text>扫码</text>
                                </view>
                            </view>
                        </view>
                        <view class="amount-row amount-row--total">
                            <text class="amount-label amount-label--strong">应收金额</text>
                            <text class="amount-value amount-value--total">{{ fmt(docTotal) }}</text>
                        </view>
                    </template>

                    <!-- 采购入库：税额 + 运费分摊 -->
                    <template v-else-if="docKey === 'pur_inbound'">
                        <view class="amount-row">
                            <text class="amount-label">商品总额</text>
                            <text class="amount-value amount-value--mono">{{ fmt(totalAmount) }}</text>
                        </view>
                        <view class="amount-row" v-if="taxIncluded">
                            <text class="amount-label">税额</text>
                            <text class="amount-value amount-value--mono">{{ fmt(taxAmount) }}</text>
                        </view>
                        <view class="amount-row">
                            <text class="amount-label amount-label--orange">运费分摊</text>
                            <input class="sf-input sf-input--money sf-input--inline" :value="shipping" type="digit" @input="onShippingChange" />
                        </view>
                        <view class="sum-divider"></view>
                        <view class="amount-row amount-row--total">
                            <text class="amount-label amount-label--strong">应付金额</text>
                            <text class="amount-value amount-value--total amount-value--red">{{ fmt(docTotal) }}</text>
                        </view>
                    </template>

                    <!-- 退货 -->
                    <template v-else-if="isReturnDoc">
                        <view class="amount-row">
                            <text class="amount-label">商品总额</text>
                            <text class="amount-value amount-value--mono">{{ fmt(totalAmount) }}</text>
                        </view>
                        <view class="sum-divider"></view>
                        <view class="amount-row amount-row--total">
                            <text class="amount-label amount-label--strong">{{ docMain === 'sale' ? '应收金额' : '应付金额' }}</text>
                            <text class="amount-value amount-value--total" :class="{ 'amount-value--red': docMain === 'purchase' }">{{ fmt(docTotal) }}</text>
                        </view>
                    </template>
                </view>

                <!-- 出货占位（后端接口待开放） -->
                <view class="form-section doc-placeholder" v-if="docConfig.placeholder">
                    <image class="placeholder-img" src="/static/icons/es-box.svg" mode="aspectFit" />
                    <text class="placeholder-text">{{ docConfig.placeholder }}</text>
                </view>

                <view class="safe-bottom"></view>
            </view>
        </view>

        <!-- 底部提交（原稿 action-bar 悬浮按钮组：保存 secondary / 转单 primary 带箭头 / 分享 tertiary；输入聚焦时隐藏） -->
        <view class="bottom-bar" :class="{ 'bottom-bar--hidden': keyboardHideBar, 'bottom-bar--detail': detailMode }">
            <button
                v-for="act in visibleActions"
                :key="act.label"
                :class="['submit-btn', act.label === '分享' ? 'share-btn' : (act.variant === 'ghost' ? 'draft-btn' : ''), { 'submit-btn--disabled': submitting }]"
                :disabled="submitting"
                @tap="onActionTap(act)"
            >
                {{ submitting && act.loadingText ? act.loadingText : bottomLabel(act) }}
                <image v-if="act.needsSaved" class="ab-arrow" src="/static/icons/ic/arrow-right-white.svg" mode="aspectFit" />
            </button>
        </view>

        <!-- 客户选择弹窗 -->
        <view class="picker-mask" v-if="showCustomerPicker" @tap="closeCustomerPicker">
            <view class="picker-popup picker-popup--large" @tap.stop>
                <view class="picker-header">
                    <text class="picker-title">选择客户</text>
                    <text class="picker-close" @tap="closeCustomerPicker">×</text>
                </view>
                <view class="picker-search">
                    <view class="search-input-wrap">
                        <image class="search-icon ic" src="/static/icons/ic/search.svg" mode="aspectFit" />
                        <input
                            class="search-input"
                            v-model="customerSearchKeyword"
                            type="text"
                            placeholder="搜索客户名称/手机号"
                            placeholder-class="search-placeholder"
                            confirm-type="search"
                            @confirm="searchCustomers"
                        />
                    </view>
                </view>
                <scroll-view class="picker-content picker-content--with-search" scroll-y @scrolltolower="loadMoreCustomers">
                    <view class="customer-loading" v-if="customerLoading && customerList.length === 0">
                        <view class="loading-spinner"></view>
                        <text class="loading-text">加载中...</text>
                    </view>
                    <view
                        class="picker-item picker-item--customer"
                        v-for="customer in customerList"
                        :key="customer.id"
                        :class="{ 'picker-item--active': selectedCustomer?.id === customer.id }"
                        @tap="selectCustomer(customer)"
                    >
                        <view class="customer-item-info">
                            <text class="customer-item-name">{{ customer.name }}</text>
                            <text class="customer-item-phone" v-if="customer.phone">{{ customer.phone }}</text>
                        </view>
                        <view class="customer-item-type" v-if="customer.typeLabel">{{ customer.typeLabel }}</view>
                        <view class="picker-check" v-if="selectedCustomer?.id === customer.id"><check-icon /></view>
                    </view>
                    <view class="load-more" v-if="customerList.length > 0">
                        <view class="loading-more-spinner" v-if="customerLoadingMore"></view>
                        <text class="load-more-text" v-if="customerLoadingMore">加载中...</text>
                        <text class="load-more-text" v-else-if="customerNoMore">没有更多了</text>
                    </view>
                    <view class="empty-state" v-if="!customerLoading && customerList.length === 0">
                        <text class="empty-text">暂无客户</text>
                    </view>
                </scroll-view>
            </view>
        </view>

        <!-- 分享单据（按原型：链接 → 二维码 → 有效期/提取码/在线确认 → 微信卡片 → 系统分享 → 取消/预览） -->
        <view class="picker-mask" v-if="shareSheetVisible" @tap="closeShareSheet">
            <view class="picker-popup share-sheet" @tap.stop>
                <view class="picker-header share-header">
                    <text class="picker-title">分享单据</text>
                    <text class="share-header-sub">{{ docTitle }} · {{ shareDocNoLabel }}</text>
                </view>

                <scroll-view class="share-body" scroll-y>
                    <view class="share-link-row" @tap="copyShareLink">
                        <image class="share-link-icon" src="/static/icons/ic/link.svg" mode="aspectFit" />
                        <text class="share-link-text">{{ sharePreviewLink || '添加商品后生成分享链接' }}</text>
                        <text class="share-copy">复制</text>
                    </view>

                    <view class="share-qr-card">
                        <image v-if="shareQrDataUrl" class="share-qr-img" :src="shareQrDataUrl" mode="aspectFit" />
                        <view v-else class="share-qr-img share-qr-img--empty">
                            <text>链接较长</text>
                            <text>请复制链接分享</text>
                        </view>
                        <view class="share-qr-info">
                            <text class="share-qr-title">单据二维码</text>
                            <text class="share-qr-desc">客户扫码或打开链接即可查看单据，也可发送到微信。</text>
                        </view>
                    </view>

                    <view class="share-option">
                        <view class="share-option-info">
                            <text class="share-option-label">链接有效期</text>
                            <text class="share-option-desc">到期后客户打开将提示已失效</text>
                        </view>
                        <view class="share-chips">
                            <text
                                v-for="opt in shareDayOptions"
                                :key="opt.value"
                                class="share-chip"
                                :class="{ 'share-chip--active': shareDays === opt.value }"
                                @tap="selectShareDays(opt.value)"
                            >
                                {{ opt.label }}
                            </text>
                        </view>
                    </view>

                    <view class="share-option">
                        <view class="share-option-info">
                            <text class="share-option-label">需要提取码</text>
                            <text class="share-option-desc">客户需输入 4 位提取码后查看</text>
                        </view>
                        <view class="share-switch" :class="{ 'share-switch--on': shareNeedCode }" @tap="toggleShareNeedCode">
                            <view class="share-switch-knob"></view>
                        </view>
                    </view>

                    <view class="share-option">
                        <view class="share-option-info">
                            <text class="share-option-label">允许客户在线确认</text>
                            <text class="share-option-desc">客户确认后单据更新为「客户已确认」</text>
                        </view>
                        <view class="share-switch" :class="{ 'share-switch--on': shareAllowConfirm }" @tap="toggleShareAllowConfirm">
                            <view class="share-switch-knob"></view>
                        </view>
                    </view>

                    <view class="share-wechat-entry" @tap="openShareCard">
                        <view class="share-wechat-icon">智</view>
                        <view class="share-wechat-body">
                            <text class="share-wechat-title">微信分享卡片</text>
                            <text class="share-wechat-desc">设置客户在微信里看到的卡片标题、描述与图标</text>
                        </view>
                        <text class="share-wechat-arrow">›</text>
                    </view>

                    <view class="share-system-row" @tap="systemShareDoc">
                        <view class="share-system-icon">
                            <image class="share-system-img" src="/static/icons/ic/upload.svg" mode="aspectFit" />
                        </view>
                        <view class="share-system-body">
                            <text class="share-system-title">分享到微信 / 系统</text>
                            <text class="share-system-desc">调起微信或系统分享面板，发送客户可直接打开的在线单据</text>
                        </view>
                        <text class="share-system-arrow">›</text>
                    </view>
                </scroll-view>

                <view class="share-actions">
                    <view class="share-btn share-btn--ghost" @tap="closeShareSheet">取消</view>
                    <view class="share-btn share-btn--primary" @tap="openSharePreview">预览客户页面 ›</view>
                </view>
            </view>
        </view>

        <!-- 快速打印（从右上角三点向下展开的下拉菜单） -->
        <view v-if="quickPrintVisible" class="quick-print-mask" @tap="closeQuickPrint">
            <view class="quick-print-menu" @tap.stop>
                <view class="quick-print-item" data-zx-own-motion v-for="item in quickPrintItems" :key="item.key" @tap="onQuickPrintItem(item.key)">
                    <text class="quick-print-label">{{ item.label }}</text>
                </view>
            </view>
        </view>
    </view>
</template>

<script setup lang="ts">
import { printSaleBill } from '@/native/print'
import { PRINT_SETTINGS_STORAGE_KEY, normalizePrintSettings } from '@/utils/print-settings'
import { scanCode } from '@/native/scan'
import {
  SALE_UI_STEPS,
  PURCHASE_UI_STEPS,
  aggregateProductBaseQty,
  buildPickingTraceGroups,
  canAddLineWithinStock,
  confirmMessageForAction,
  flowActions,
  flowIdempotencyContract,
  flowStageLabel,
  isGiftLine,
  makeFlowIdempotencyKey,
  nextPurchaseFlowAction,
  nextSaleFlowAction,
  purchaseInStockRemainingFromRealDetail,
  resolveFlowStage,
  restoreFlowState,
  riskForAction,
  saveFlowSnapshot,
  loadFlowSnapshot,
  shouldRepriceOnCustomerChange,
  shouldWarnBelowCost,
  validateTraceCode,
  type PurchaseFlowActionKey,
  type SaleFlowActionKey,
} from '@/native/order-flow'
import { startContinuousScanSession, stopContinuousScanSession } from '@/native/continuous-scan'
import { enqueue as enqueueOffline, flush as flushOffline, pendingCount as offlinePendingCount } from '@/native/offline-queue'
import { findProductByBarcode } from '@/utils/barcode-lookup'
import { ref, computed, reactive, onMounted, onUnmounted, watch, nextTick, type ComputedRef } from 'vue'
// R96-02: 小程序端转发钩子。小程序没有 plus.share，转发只能走右上角菜单，
// 必须注册 onShareAppMessage 后右上角「··· → 转发」才可用（此前全项目未注册，导致小程序端分享完全不可用）。
import { onShareAppMessage } from '@dcloudio/uni-app'
import { salesApi, type SaleItem } from '@/api/modules/sales'
import { ordersApi } from '@/api/modules/orders'
import { customersApi, type CustomerInfo } from '@/api/modules/customers'
import { productsApi, type ProductInfo } from '@/api/modules/products'
import { storeApi } from '@/api/modules/store'
import { purchaseApi } from '@/api/modules/purchase'
import { employeeApi } from '@/api/modules/employees'
import { receiptApi } from '@/api/modules/receipts'
import { paymentNewApi } from '@/api/modules/finance'
import BackButton from '@/components/back-button.vue'
import { supplierApi, type Supplier } from '@/api/modules/suppliers'
import { storesApi } from '@/api/modules/stores'
import { saleReturnApi, purchaseReturnApi } from '@/api/modules/returns'
import { PRODUCT_THUMB_COLORS } from '@/constants/colors'
// S3-230 入口权限门：单据类型分段导航 / 底部动作按"该端点将使用的码"显隐
// （注册表见 config/permission-gates.ts；写调用面见各 gate 的 endpoints）
import { usePermissionGate } from '@/composables/usePermissionGate'
import { buildSharePreviewLink, saveSharePreview, type SharePreviewItem } from '@/utils/share-preview'
import { buildQrSvg } from '@/utils/qr-code'
import { shareText } from '@/utils/share-action'
import type { ButtonGateResult } from '@/config/button-gates'
import { salesDocPath, type SalesDocKey } from '@/utils/sales-doc-pages'
import {
  calcLineAmount,
  calcMaxSellableQuantity,
  calcSalesTotals,
  convertQuantityToBase,
  isQuantityWithinStock,
  normalizeBaseFactor,
  normalizeUnitChain,
  resolveMainUnit,
  roundMoney,
  roundQuantity,
  toBaseQuantity,
  unitFactorOf,
  type UnitDefinition,
} from '@zhixiang/calc'
import {
  BUSINESS_SETTING_KEYS,
  businessSettingsState,
  formatMoneyNumber,
  formatPriceNumber,
  formatQuantityNumber,
  isSettingOn,
  loadBusinessSettings,
} from '@/utils/business-settings'

const { can, canEntry, canAnyEntry, buttonGate } = usePermissionGate()
// MOBILE-32F2：逐按钮码 = **后端路由实证**（逐条行号见下），不取注册表标题、不猜、不自造：
//   POST /store/hold-orders        store-order.routes.ts:31        sale:create
//   POST /store/sale-bills         store-sale-bill.routes.ts:11    sale:create
//   POST /admin/receipts           receipt.routes.ts:13            sale:create
//       （finance:receipt:create 属 receipt.routes.ts:23 的 /void，不得错绑到「创建」）
//   POST /admin/purchase-orders    purchase.routes.ts:16           purchase:create
//   POST /admin/purchase-in-stocks purchase-in-stock.routes.ts:15  inventory:inbound
//   POST /admin/purchase-returns   purchase-return.routes.ts:14    sale:return（非 purchase:create）
//   POST /admin/payments-new       payment-new.routes.ts:14        **无 requirePermission**
//       （S3-223 明确「本行不接」：该路由属 rbac G0/G1/G2 锁定的 C 类待裁 ⇒ 不自绑 finance:payment，
//        那会把现网可成功的付款动作误禁用；注册表 purchase-sub-payment 的 finance:payment 属
//        /admin/purchase-payments 这条**不同**端点，不得移用）
// ⚠️ POST /store/sale-returns（销售退货提交）后端**无 requirePermission**（sale-return.routes.ts:12），
//    同文件 :23-26 记录「POST / 本批不接」理由 = 接了会把 STORE_OPERATOR 打成 403。前端自绑 sale:return
//    同样会禁用现网可用流程 ⇒ 与 payments-new 一并登记为 NO_BACKEND_CODE，不自绑、不伪造。
const gateSaleHold = buttonGate(['sale:create'])
const gateSaleCreate = buttonGate(['sale:create'])
const gateReceiptCreate = buttonGate(['sale:create'])
const gateOfflinePayment = buttonGate(['sale:create'])
const gatePaymentCreate = null
const gatePaymentWriteoff = null
const gateSaleReturn = null
const gatePurchaseReturn = buttonGate(['sale:return'])
const gatePurchaseIn = buttonGate(['inventory:inbound'])
const gatePurchaseOrder = buttonGate(['purchase:create'])
const gatePurchaseOrderUpdate = buttonGate(['purchase:create'])
const gatePurchaseOrderInStock = buttonGate(['purchase:create'])
// 销售单统一履约写动作（MS-TOTAL-SALE-FULFILLMENT-RBAC-WIRING-01 路由级权限门）
const gateFulfillReceive = buttonGate(['sale:fulfillment-receive'])
const gateFulfillPick = buttonGate(['sale:fulfillment-pick'])
const gateFulfillDispatch = buttonGate(['sale:fulfillment-dispatch'])
const gateFulfillDeliver = buttonGate(['sale:fulfillment-deliver'])
const gatePurchaseApprove = buttonGate(['purchase:approve'])
/// 验收会立即由同一操作人执行入库：两个真实权限必须同时具备，避免验收后卡在半程。
const gatePurchaseAcceptAndStock = computed<ButtonGateResult>(() => {
  const approve = gatePurchaseApprove.value
  const stock = gatePurchaseOrder.value
  if (approve.enabled && stock.enabled) {
    return { ...approve, status: 'allowed', enabled: true, showHint: false, hint: '' }
  }
  return !approve.enabled ? approve : stock
})

// ===================================================================
// 单据框架：四种单据各自独立字段 / 底部动作 / 提交接口
// 公共能力（商品选择 / 客户搜索 / 扫码 / 数量编辑 / 分享 / 暂存 / 校验）只实现一次，按单据差异复用
// ===================================================================

const submitting = ref(false)
const isSaved = ref(false)
const todayStr = (): string => {
  const d = new Date()
  const m = String(d.getMonth() + 1).padStart(2, '0')
  const day = String(d.getDate()).padStart(2, '0')
  return `${d.getFullYear()}-${m}-${day}`
}

// ---------- 单据类型分段导航（独立页 standalone 时隐藏，固定单一单据） ----------
const props = defineProps<{
  /** 独立单据页：隐藏销售/采购分段导航 */
  standalone?: boolean
  /** 独立页固定单据类型 */
  doc?: SalesDocKey
  /** 分组页：只展示组内两种单据标签 */
  groupDocs?: SalesDocKey[]
  /** 跨组转单后带入的关联原单号 */
  sourceBill?: string
  /** 销售单详情页复用：已有单据号 */
  billNo?: string
  /** 详情复用模式：隐藏单据切换，底部改为 修改/保存 + 确认收款 */
  detailMode?: boolean
}>()
const DOC_TITLES: Record<SalesDocKey, string> = {
  sale_order: '销售开单',
  sale_ticket: '销售单',
  sale_return: '销售退货',
  sale_receipt: '收款单',
  pur_order: '采购开单',
  pur_inbound: '采购入库',
  pur_return: '采购退货',
  pur_payment: '付款单',
}
const DOC_MAP: Record<SalesDocKey, ['sale' | 'purchase', string]> = {
  sale_order: ['sale', '订单'],
  sale_ticket: ['sale', '销售单'],
  sale_return: ['sale', '退货'],
  sale_receipt: ['sale', '收款单'],
  pur_order: ['purchase', '采购订单'],
  pur_inbound: ['purchase', '采购入库'],
  pur_return: ['purchase', '采购退货'],
  pur_payment: ['purchase', '付款单'],
}
const startDoc = props.doc || props.groupDocs?.[0]
const initialDoc: ['sale' | 'purchase', string] = startDoc ? DOC_MAP[startDoc] : ['sale', '订单']
const docMain = ref<'sale' | 'purchase'>(initialDoc[0])
/**
 * 子段 → 入口权限门 id（S3-230，注册表 config/permission-gates.ts）
 * 未登记的子段（如「销售单」）今天没有 B 类写调用面，不门。
 */
const DOC_SUB_GATE: Record<string, string> = {
  收款单: 'sale-receipt-sub',
  采购订单: 'purchase-sub-order',
  采购入库: 'purchase-sub-inbound',
  采购退货: 'purchase-sub-return',
  付款单: 'purchase-sub-payment'
}
const docSubs = computed(() =>
  (docMain.value === 'sale'
    ? ['订单', '销售单', '退货', '收款单']
    : ['采购订单', '采购入库', '采购退货', '付款单']
  ).filter((s) => {
    const gate = DOC_SUB_GATE[s]
    return !gate || canEntry(gate)
  })
)
const docSub = ref(initialDoc[1])
function switchDocMain(v: 'sale' | 'purchase') {
  docMain.value = v
  docSub.value = v === 'sale' ? '订单' : '采购订单'
  resetDoc()
}
/**
 * 门后兜底：直链/参数把 docSub 设为"该账号看不到的子段"时（如 `?docKey=pur_order`），
 * 回落到当前可见的第一个子段，避免停在一个没有权限的子单据上。
 */
watch(docSubs, (subs) => {
  if (subs.length > 0 && !subs.includes(docSub.value)) {
    docSub.value = subs[0]
  }
})
// 子段切换：对齐 HTML 各单据独立状态（切换即重置当前单据数据）
function selectDocSub(s: string) {
  if (docSub.value === s) return
  docSub.value = s
  resetDoc()
}

// 当前单据业务类型：对齐 HTML 8 单据 id（销售订单/销售单/销售退货/收款单 + 采购订单/采购入库/采购退货/付款单）
const docKey = computed<'sale_order' | 'sale_ticket' | 'sale_return' | 'sale_receipt' | 'pur_order' | 'pur_inbound' | 'pur_return' | 'pur_payment'>(() => {
  if (docMain.value === 'sale') {
    if (docSub.value === '订单') return 'sale_order'
    if (docSub.value === '销售单') return 'sale_ticket'
    if (docSub.value === '退货') return 'sale_return'
    return 'sale_receipt' // 收款单
  } else {
    if (docSub.value === '采购订单') return 'pur_order'
    if (docSub.value === '采购入库') return 'pur_inbound'
    if (docSub.value === '采购退货') return 'pur_return'
    return 'pur_payment' // 付款单
  }
})

const DOC_ENTRY_GATE: Partial<Record<SalesDocKey, string>> = {
  sale_receipt: 'sale-receipt-sub',
  pur_order: 'purchase-sub-order',
  pur_inbound: 'purchase-sub-inbound',
  pur_return: 'purchase-sub-return',
  pur_payment: 'purchase-sub-payment',
}
const groupTabs = computed(() =>
  (props.groupDocs || [])
    .map((key) => ({ key, label: DOC_TITLES[key] }))
    .filter((tab) => {
      const gate = DOC_ENTRY_GATE[tab.key]
      return !gate || canEntry(gate)
    })
)
function selectGroupDoc(key: SalesDocKey) {
  if (docKey.value === key) return
  const target = DOC_MAP[key]
  docMain.value = target[0]
  docSub.value = target[1]
  flowStageManual.value = null
  resetDoc()
}
watch(groupTabs, (tabs) => {
  if (tabs.length === 0) return
  if (!tabs.some((tab) => tab.key === docKey.value)) selectGroupDoc(tabs[0].key)
})

/** 四步流转步骤（统一由 native/order-flow 容器提供；页面不再自行散落阶段定义） */
interface FlowStep { label: string; role: string }
const SALES_FLOW_STEPS: FlowStep[] = SALE_UI_STEPS.map((s) => ({ label: s.label, role: s.role }))
const PURCHASE_FLOW_STEPS: FlowStep[] = PURCHASE_UI_STEPS.map((s) => ({ label: s.label, role: s.role }))
/** 四步动态流转标签：销售 / 采购分组页用流转进度替代单据切换标签 */
const flowStageManual = ref<number | null>(null)
// ---- 真实单据状态（全部由真实接口读回；页面刷新/重进以真实状态为准） ----
const flowBillNo = ref('')
const flowFulfillmentStatus = ref('')
const flowBusinessStatus = ref('')
const flowCollectionStatus = ref('')
const flowDeliveredAt = ref('')
const flowReceivableAmount = ref(0)
const flowUnreceivedAmount = ref(0)
const flowDeliveryPersonName = ref('')
const flowError = ref('')
const flowLastAction = ref<SaleFlowActionKey | null>(null)
const purchaseOrderNo = ref('')
const purchaseOrderStatus = ref('')
const purchaseWarehouseStatus = ref('')
const purchasePayableAmount = ref(0)
const purchasePaidAmount = ref(0)
const purchaseUnpaidAmount = ref(0)
const purchasePaymentNo = ref('')
const purchasePaymentStatus = ref('')
const purchaseError = ref('')
const purchaseLastAction = ref<PurchaseFlowActionKey | null>(null)
const deliveryStaff = ref<Array<{ id: number; name: string; storeId?: number | null }>>([])
const deliveryStaffNames = computed(() => deliveryStaff.value.map((s) => s.name))
const deliveryStaffLoading = ref(false)
const selectedDeliveryPersonId = ref<number | null>(null)
const flowIdempotencyHint = computed(() => (flowIdempotencyContract().serverVerified ? '' : '服务端通用幂等未验证（X-Idempotency-Key）'))

const groupFlow = computed<{ kind: 'sale' | 'purchase'; steps: FlowStep[]; stage: number } | null>(() => {
  const docs = props.groupDocs || []
  if (docs.includes('sale_order') || docs.includes('sale_ticket')) {
    // 流程阶段统一由 native/order-flow 解析；没有真实单据状态时只能是开单阶段，不允许按单据 tab 伪造
    const hasSaleReal = !!(flowFulfillmentStatus.value || flowBusinessStatus.value || flowCollectionStatus.value)
    const flowState = resolveFlowStage({
      kind: 'sale',
      docKey: hasSaleReal ? docKey.value : 'sale_order',
      flowManual: flowStageManual.value,
      status: flowBusinessStatus.value || undefined,
      collectionStatus: flowCollectionStatus.value || undefined,
      fulfillmentStatus: flowFulfillmentStatus.value || undefined,
    })
    return { kind: 'sale', steps: SALES_FLOW_STEPS, stage: flowState.uiStage }
  }
  if (docs.includes('pur_order') || docs.includes('pur_inbound')) {
    const hasPurchaseReal = !!(purchaseOrderStatus.value || purchaseWarehouseStatus.value)
    const flowState = resolveFlowStage({
      kind: 'purchase',
      docKey: hasPurchaseReal ? docKey.value : 'pur_order',
      flowManual: flowStageManual.value,
      status: purchaseOrderStatus.value || undefined,
      warehouseStatus: purchaseWarehouseStatus.value || undefined,
    })
    return { kind: 'purchase', steps: PURCHASE_FLOW_STEPS, stage: flowState.uiStage }
  }
  // 收付款页由销售单/入库单转入时，展示由真实单据状态解析出的四步阶段
  if (props.sourceBill && (docs.includes('sale_receipt') || docs.includes('pur_payment'))) {
    if (docKey.value === 'sale_receipt') {
      const flowState = resolveFlowStage({
        kind: 'sale',
        docKey: 'sale_receipt',
        status: flowBusinessStatus.value || undefined,
        collectionStatus: flowCollectionStatus.value || undefined,
        fulfillmentStatus: flowFulfillmentStatus.value || undefined,
      })
      return { kind: 'sale', steps: SALES_FLOW_STEPS, stage: flowBillNo.value ? flowState.uiStage : 3 }
    }
    if (docKey.value === 'pur_payment') {
      const flowState = resolveFlowStage({
        kind: 'purchase',
        docKey: 'pur_payment',
        status: purchaseOrderStatus.value || undefined,
        warehouseStatus: purchaseWarehouseStatus.value || undefined,
      })
      return { kind: 'purchase', steps: PURCHASE_FLOW_STEPS, stage: purchaseOrderNo.value ? flowState.uiStage : 3 }
    }
  }
  return null
})
const isSalePickingStage = computed(() => groupFlow.value?.kind === 'sale' && groupFlow.value.stage === 1)
const isSaleFlowLocked = computed(() => groupFlow.value?.kind === 'sale' && (groupFlow.value.stage === 1 || groupFlow.value.stage === 2))
const isPurchaseReviewStage = computed(() => groupFlow.value?.kind === 'purchase' && groupFlow.value.stage === 1)
const formLocked = computed(() =>
  isSaved.value || isSaleFlowLocked.value || isPurchaseReviewStage.value || !!flowBillNo.value || !!purchaseOrderNo.value
)

const saleFlowStatusText = computed(() => {
  if (!flowBillNo.value) return ''
  const state = resolveFlowStage({
    kind: 'sale',
    docKey: docKey.value,
    status: flowBusinessStatus.value || undefined,
    collectionStatus: flowCollectionStatus.value || undefined,
    fulfillmentStatus: flowFulfillmentStatus.value || undefined,
  })
  const parts = [`单据 ${flowBillNo.value}`, flowStageLabel('sale', state.stage)]
  if (flowFulfillmentStatus.value) parts.push(`履约 ${flowFulfillmentStatus.value}`)
  if (flowBusinessStatus.value) parts.push(`业务 ${flowBusinessStatus.value}`)
  if (flowCollectionStatus.value) parts.push(`收款 ${flowCollectionStatus.value}`)
  return parts.join(' · ')
})
const purchaseFlowStatusText = computed(() => {
  if (!purchaseOrderNo.value) return ''
  const parts = [`采购单 ${purchaseOrderNo.value}`]
  if (purchaseOrderStatus.value) parts.push(`订单 ${purchaseOrderStatus.value}`)
  if (purchaseWarehouseStatus.value) parts.push(`入库 ${purchaseWarehouseStatus.value}`)
  else if (purchaseOrderNo.value) parts.push('入库 未入库')
  if (purchasePaymentStatus.value) parts.push(`付款 ${purchasePaymentStatus.value}`)
  if (purchaseUnpaidAmount.value > 0) parts.push(`未付 ¥${fmt(purchaseUnpaidAmount.value)}`)
  else if (purchasePayableAmount.value > 0) parts.push('已结清')
  return parts.join(' · ')
})

const nextSaleAction = computed<SaleFlowActionKey | null>(() =>
  nextSaleFlowAction({
    hasBill: !!flowBillNo.value,
    fulfillmentStatus: flowFulfillmentStatus.value || undefined,
    businessStatus: flowBusinessStatus.value || undefined,
    collectionStatus: flowCollectionStatus.value || undefined,
  })
)
const nextPurchaseAction = computed<PurchaseFlowActionKey | null>(() =>
  nextPurchaseFlowAction({
    hasOrder: !!purchaseOrderNo.value,
    orderStatus: purchaseOrderStatus.value || undefined,
    warehouseStatus: purchaseWarehouseStatus.value || undefined,
    payableAmount: purchasePayableAmount.value || undefined,
    paidAmount: purchasePaidAmount.value || undefined,
    unpaidAmount: purchaseUnpaidAmount.value || undefined,
  })
)

function onFlowStepTap(index: number) {
  const flow = groupFlow.value
  if (!flow) return
  if (flow.stage === index) return
  // 阶段只由真实单据/履约状态驱动；禁止点击流转卡片伪造已推进阶段（门2 R1/R2）
  uni.showToast({ title: '当前阶段由真实单据状态驱动，请使用底部操作推进', icon: 'none' })
}

// 顶栏标题（原稿 pageTitle：随单据类型切换）
const docTitle = computed(() => {
  if (props.detailMode) return `${DOC_TITLES[docKey.value]}详情`
  return ({
  sale_order: '销售开单',
  sale_ticket: '销售单',
  sale_return: '销售退货',
  sale_receipt: '收款单',
  pur_order: '采购开单',
  pur_inbound: '采购入库',
  pur_return: '采购退货',
  pur_payment: '付款单',
}[docKey.value] || '销售开单')
})

// ---------- 快速打印（右上角三点下拉） + 打印设置整页入口 ----------
const quickPrintVisible = ref(false)
type QuickPrintKey = 'bluetooth' | 'computer' | 'cloud' | 'cloudBox' | 'preview'
const quickPrintItems: Array<{ key: QuickPrintKey; label: string }> = [
  { key: 'bluetooth', label: '蓝牙打印' },
  { key: 'computer', label: '电脑打印' },
  { key: 'cloud', label: '云打印' },
  { key: 'cloudBox', label: '云盒打印' },
  { key: 'preview', label: '打印预览' },
]

function closeQuickPrint() {
  quickPrintVisible.value = false
}

function buildPrintData(): any {
  return {
    storeName: selectedStoreId.value ? (storeOptions.value.find(s => s.id === selectedStoreId.value)?.name || '智享全链') : '智享全链',
    billNo: String(Date.now()).slice(-8),
    createdAt: new Date().toISOString(),
    cashierName: '当前操作员',
    items: saleItems.map((it: any) => ({
      name: it.productName || it.skuName || '商品',
      quantity: Number(it.quantity || 0),
      unitPrice: Number(it.price || 0),
      subtotal: Number(it.total || (it.price || 0) * (it.quantity || 0)),
    })),
    totalAmount: Number(totalAmount.value || 0),
    discount: Number(discount.value || 0),
    payableAmount: Number(docTotal.value || totalAmount.value || 0),
    paymentMethod: '未指定',
    paidAmount: Number(docTotal.value || totalAmount.value || 0),
  }
}

async function onQuickPrintItem(key: QuickPrintKey) {
  quickPrintVisible.value = false
  if (!saleItems.length) {
    uni.showToast({ title: '请先添加商品', icon: 'none' })
    return
  }
  if (key === 'bluetooth') {
    // #ifdef APP-PLUS
    try {
      const result = await printSaleBill(buildPrintData())
      uni.showToast({ title: result?.success ? '打印成功' : '打印失败', icon: result?.success ? 'success' : 'none' })
    } catch (err: any) {
      uni.showToast({ title: err?.message || '蓝牙打印失败', icon: 'none' })
    }
    // #endif
    // #ifndef APP-PLUS
    uni.showToast({ title: '蓝牙打印需在 App 端使用', icon: 'none' })
    // #endif
    return
  }
  const labels: Record<'computer' | 'cloud' | 'cloudBox' | 'preview', string> = {
    computer: '电脑打印',
    cloud: '云打印',
    cloudBox: '云盒打印',
    preview: '打印预览',
  }
  uni.showToast({ title: `${labels[key]}功能暂未开放，敬请期待`, icon: 'none' })
}

/**
 * 开单完成后的自动打印（autoPrint + 蓝牙打印同时开启时触发）。
 * 真实调用 printSaleBill（原生打印 + 成功/失败记录回写）；失败时给出可见错误，不伪报成功。
 */
async function maybeAutoPrintSale(billNo: string): Promise<void> {
  let enabled = false
  try {
    const s = normalizePrintSettings(uni.getStorageSync(PRINT_SETTINGS_STORAGE_KEY))
    enabled = s.autoPrint === true && s.bluetooth === true
  } catch {
    enabled = false
  }
  if (!enabled) return
  try {
    const data = buildPrintData()
    data.billNo = billNo || data.billNo
    await printSaleBill(data)
    uni.showToast({ title: '打印成功', icon: 'success' })
  } catch (err: any) {
    flowError.value = err?.message || '自动打印失败'
    uni.showToast({ title: flowError.value, icon: 'none' })
  }
}

// 右侧三点：打开快速打印下拉菜单
function onMoreMenu() {
  quickPrintVisible.value = true
}

// ---------- 每种单据配置：字段显隐 + 底部动作 ----------
interface DocAction {
  label: string
  variant: 'primary' | 'ghost'
  handler: () => void
  loadingText?: string
  /** 转单类主按钮：转单内部自动保存（先创建当前单据再切换），草稿态不再置灰 */
  needsSaved?: boolean
  /** 入口权限门 id（S3-230）：该动作会打的写端点所用码不满足时，按钮**不渲染** */
  gate?: string
  /** 按钮级写门控（MOBILE-32F2）：无权限 / 权限未取到时按钮**禁用 + 说明**，点击不发起写请求。
   *  null = 该动作的后端写路由**尚未挂权限码**（NO_BACKEND_CODE），不自绑、不伪造。 */
  writeGate?: ComputedRef<ButtonGateResult> | null
}
const docConfig = computed<{
  showCustomer: boolean
  showSupplier: boolean
  showProducts: boolean
  showDelivery: boolean
  showOrderDate: boolean
  showStore: boolean
  showSourceBill: boolean
  showReceiptCustomer: boolean
  showAmount: boolean
  showPayment: boolean
  showRemark: boolean
  showDeposit: boolean
  showRound: boolean
  showLogistics: boolean
  showTax: boolean
  showBatch: boolean
  showReason: boolean
  showVerify: boolean
  showOrderStatus: boolean
  showShipSummary: boolean
  actions: DocAction[]
  placeholder?: string
}>(() => {
  switch (docKey.value) {
    case 'sale_ticket':
      return {
        showCustomer: true, showSupplier: false, showProducts: true,
        showDelivery: true, showOrderDate: true, showStore: true, showSourceBill: false,
        showReceiptCustomer: false, showAmount: false, showPayment: false, showRemark: true,
        showDeposit: false, showRound: true, showLogistics: true, showTax: true,
        showBatch: false, showReason: false, showVerify: false, showOrderStatus: false,
        showShipSummary: false,
        actions: [
          { label: '保存', variant: 'ghost', handler: handleDraft },
          { label: '转收款单', variant: 'primary', handler: () => convertDoc('sale_receipt'), loadingText: '转收款单中...', needsSaved: true, writeGate: gateSaleCreate },
          { label: '分享', variant: 'ghost', handler: handleShare },
        ],
      }
    case 'sale_return':
      return {
        showCustomer: false, showSupplier: false, showProducts: true,
        showDelivery: false, showOrderDate: false, showStore: true, showSourceBill: true,
        showReceiptCustomer: true, showAmount: false, showPayment: false, showRemark: true,
        showDeposit: false, showRound: false, showLogistics: false, showTax: false,
        showBatch: false, showReason: true, showVerify: false, showOrderStatus: false,
        showShipSummary: false,
        actions: [
          { label: '保存', variant: 'ghost', handler: submitSaleReturn, writeGate: gateSaleReturn },
          { label: '分享', variant: 'ghost', handler: handleShare },
        ],
      }
    case 'sale_receipt':
      return {
        showCustomer: false, showSupplier: false, showProducts: false,
        showDelivery: false, showOrderDate: true, showStore: false, showSourceBill: true,
        showReceiptCustomer: true, showAmount: true, showPayment: true, showRemark: true,
        showDeposit: false, showRound: false, showLogistics: false, showTax: false,
        showBatch: false, showReason: false, showVerify: true, showOrderStatus: false,
        showShipSummary: false,
        actions: [
          // 收款单「确认收款」→ POST /api/admin/receipts/（码 sale:create，见注册表 sale-receipt-sub）
          { label: '保存', variant: 'ghost', handler: handleDraft },
          { label: '确认收款', variant: 'primary', handler: submitReceipt, loadingText: '收款中...', gate: 'sale-receipt-sub', writeGate: gateReceiptCreate },
          { label: '分享', variant: 'ghost', handler: handleShare },
        ],
      }
    case 'pur_order':
      return {
        showCustomer: false, showSupplier: true, showProducts: true,
        showDelivery: false, showOrderDate: true, showStore: true, showSourceBill: false,
        showReceiptCustomer: false, showAmount: false, showPayment: false, showRemark: true,
        showDeposit: true, showRound: false, showLogistics: false, showTax: true,
        showBatch: false, showReason: false, showVerify: false, showOrderStatus: true,
        showShipSummary: false,
        actions: [
          { label: '保存', variant: 'ghost', handler: handleDraft },
          { label: '转入库单', variant: 'primary', handler: () => convertDoc('pur_inbound'), loadingText: '转入库单中...', needsSaved: true, gate: 'purchase-sub-order', writeGate: gatePurchaseOrder },
          { label: '分享', variant: 'ghost', handler: handleShare },
        ],
      }
    case 'pur_inbound':
      return {
        showCustomer: false, showSupplier: true, showProducts: true,
        showDelivery: false, showOrderDate: true, showStore: true, showSourceBill: false,
        showReceiptCustomer: false, showAmount: false, showPayment: false, showRemark: true,
        showDeposit: false, showRound: false, showLogistics: false, showTax: true,
        showBatch: true, showReason: false, showVerify: false, showOrderStatus: false,
        showShipSummary: false,
        actions: [
          // 保存＝暂存/挂单 → POST /api/store/hold-orders/（码 sale:create，见注册表 sale-create-hold）
          { label: '保存', variant: 'ghost', handler: handleDraft, gate: 'sale-create-hold', writeGate: gateSaleHold },
          // 转付款单＝提交本张入库单 → POST /api/admin/purchase-in-stocks/（码 inventory:inbound）
          { label: '转付款单', variant: 'primary', handler: () => convertDoc('pur_payment'), loadingText: '转付款单中...', needsSaved: true, gate: 'purchase-sub-inbound', writeGate: gatePurchaseIn },
          { label: '分享', variant: 'ghost', handler: handleShare },
        ],
      }
    case 'pur_return':
      return {
        showCustomer: false, showSupplier: true, showProducts: true,
        showDelivery: false, showOrderDate: false, showStore: true, showSourceBill: false,
        showReceiptCustomer: false, showAmount: false, showPayment: false, showRemark: true,
        showDeposit: false, showRound: false, showLogistics: false, showTax: false,
        showBatch: false, showReason: true, showVerify: false, showOrderStatus: false,
        showShipSummary: false,
        actions: [
          // 保存＝提交采购退货 → POST /api/admin/purchase-returns/（码 sale:return）
          { label: '保存', variant: 'ghost', handler: submitPurchaseReturn, gate: 'purchase-sub-return', writeGate: gatePurchaseReturn },
          { label: '分享', variant: 'ghost', handler: handleShare },
        ],
      }
    case 'pur_payment':
      return {
        showCustomer: false, showSupplier: true, showProducts: false,
        showDelivery: false, showOrderDate: true, showStore: false, showSourceBill: true,
        showReceiptCustomer: false, showAmount: true, showPayment: true, showRemark: true,
        showDeposit: false, showRound: false, showLogistics: false, showTax: false,
        showBatch: false, showReason: false, showVerify: true, showOrderStatus: false,
        showShipSummary: false,
        actions: [
          { label: '保存', variant: 'ghost', handler: handleDraft },
          // 确认付款 → POST /api/admin/purchase-payments/（码 finance:payment）
          { label: '确认付款', variant: 'primary', handler: submitPayment, loadingText: '付款中...', gate: 'purchase-sub-payment', writeGate: gatePaymentCreate },
          { label: '分享', variant: 'ghost', handler: handleShare },
        ],
      }
    default: // sale_order
      return {
        showCustomer: true, showSupplier: false, showProducts: true,
        showDelivery: true, showOrderDate: true, showStore: true, showSourceBill: false,
        showReceiptCustomer: false, showAmount: false, showPayment: false, showRemark: true,
        showDeposit: true, showRound: false, showLogistics: false, showTax: true,
        showBatch: false, showReason: false, showVerify: false, showOrderStatus: true,
        showShipSummary: false,
        actions: [
          // 保存＝暂存/挂单 → POST /api/store/hold-orders/（码 sale:create，见注册表 sale-create-hold）
          { label: '保存', variant: 'ghost', handler: handleDraft, gate: 'sale-create-hold', writeGate: gateSaleHold },
          { label: '转销售单', variant: 'primary', handler: submitOrder, loadingText: '转销售单中...', needsSaved: true, writeGate: gateSaleCreate },
          { label: '分享', variant: 'ghost', handler: handleShare },
        ],
      }
  }
})

/**
 * 底部动作：按入口权限门过滤（S3-230）
 * 动作自身带 `gate`（注册表入口 id）时，码不满足 ⇒ 按钮不渲染 —— 保证"看得到的按钮，
 * 打出去的写端点必然是这个账号有权过的码"（授权模型不变量 I1）。
 */
const detailFlowLabel = computed(() => {
  switch (docKey.value) {
    case 'sale_order': return '转销售单'
    case 'sale_ticket': return '转收款单'
    case 'sale_receipt': return '收款'
    case 'pur_order': return '转入库单'
    case 'pur_inbound': return '转付款单'
    case 'pur_payment': return '付款'
    case 'sale_return':
    case 'pur_return': return '退款'
    default: return '下一步'
  }
})

const detailFlowWriteGate = computed(() => {
  if (docKey.value === 'sale_order') return gateSaleCreate
  if (docKey.value === 'pur_order') return gatePurchaseOrderInStock
  return null
})

function handleDetailPrimary() {
  if (!isSaved.value) {
    if (docKey.value === 'pur_order') {
      void savePurchaseOrderDetail()
    }
    return
  }
  if (docKey.value === 'pur_order') {
    startEdit()
    return
  }
  uni.showToast({ title: '该单据暂不支持修改', icon: 'none' })
}

async function handlePurchaseOrderInStock() {
  if (!props.billNo) return
  if (!gatePurchaseOrderInStock.value.enabled) {
    uni.showToast({ title: gatePurchaseOrderInStock.value.hint || '当前账号没有采购入库权限', icon: 'none' })
    return
  }
  if (saleItems.length === 0) {
    uni.showToast({ title: '单据无明细，无法入库', icon: 'none' })
    return
  }
  try {
    const orderResp: any = await purchaseApi.getOrderByNo(props.billNo)
    const order: any = orderResp?.result ?? orderResp?.order ?? orderResp ?? {}
    const status = String(order.status ?? order.orderStatus ?? order.order_status ?? '').toUpperCase()
    let approvedNow = false
    if (status === 'PENDING') {
      if (!gatePurchaseApprove.value.enabled) {
        uni.showToast({ title: gatePurchaseApprove.value.hint || '当前账号没有采购验收权限', icon: 'none' })
        return
      }
      await purchaseApi.approveOrder(props.billNo)
      approvedNow = true
    } else if (status !== 'APPROVED') {
      uni.showToast({ title: status === 'DRAFT' ? '请先提交验收' : '当前订单状态不可入库', icon: 'none' })
      return
    }
    const stockItems = await remainingPurchaseInStockItems(props.billNo)
    if (stockItems.length === 0) {
      uni.showToast({ title: '该采购单无可入库明细（全部已入库）', icon: 'none' })
      return
    }
    // 验收与入库使用同一登录操作人，不在中间切换角色。
    await purchaseApi.inStockOrder(props.billNo, {
      remark: remark.value || undefined,
      items: stockItems,
    })
    uni.showToast({ title: approvedNow ? '验收并入库成功' : '已入库', icon: 'success' })
    await loadPurchaseFlowState(props.billNo, { silent: true }).catch(() => {})
    await loadDocumentDetail(props.billNo)
  } catch (err: any) {
    await loadPurchaseFlowState(props.billNo, { silent: true }).catch(() => {})
    uni.showToast({ title: err?.message || '验收入库失败', icon: 'none' })
  }
}

function handleDetailFlow() {
  if (!props.billNo) return
  switch (docKey.value) {
    case 'sale_order':
      void submitOrder()
      return
    case 'sale_ticket':
      uni.navigateTo({
        url: `/pages/sales/settlement?doc=sale_receipt&source=${encodeURIComponent(props.billNo)}`,
      })
      return
    case 'sale_receipt':
      uni.showToast({ title: '该收款单已完成收款', icon: 'none' })
      return
    case 'pur_order':
      void handlePurchaseOrderInStock()
      return
    case 'pur_inbound':
      uni.navigateTo({
        url: `/pages/sales/settlement?doc=pur_payment&source=${encodeURIComponent(props.billNo)}`,
      })
      return
    case 'pur_payment':
      uni.showToast({ title: '该付款单已完成付款', icon: 'none' })
      return
    case 'sale_return':
      uni.showToast({ title: '销售退货退款功能暂未开放', icon: 'none' })
      return
    case 'pur_return':
      uni.showToast({ title: '采购退货退款功能暂未开放', icon: 'none' })
      return
  }
}

const detailActions = computed<DocAction[]>(() => {
  if (!props.detailMode) return []
  return [
    {
      label: isSaved.value ? '修改' : '保存',
      variant: 'ghost',
      handler: handleDetailPrimary,
      writeGate: docKey.value === 'pur_order' ? gatePurchaseOrderUpdate : null,
    },
    {
      label: detailFlowLabel.value,
      variant: 'primary',
      handler: handleDetailFlow,
      writeGate: detailFlowWriteGate.value,
    },
    { label: '分享', variant: 'ghost', handler: handleShare },
  ]
})
function flowActionLabel(kind: 'sale' | 'purchase', action: string): string {
  return flowActions(kind).find((a) => a.action === action)?.label || action
}

function saleActionGate(key: SaleFlowActionKey) {
  if (key === 'createSale') return gateSaleCreate
  if (key === 'receiveOrder') return gateFulfillReceive
  if (key === 'completePicking') return gateFulfillPick
  if (key === 'assignDelivery') return gateFulfillDispatch
  if (key === 'startDelivery' || key === 'completeDelivery') return gateFulfillDeliver
  return gateOfflinePayment
}

function purchaseActionGate(key: PurchaseFlowActionKey) {
  if (key === 'approveOrder') return gatePurchaseAcceptAndStock
  if (key === 'inStock' || key === 'submitOrder' || key === 'createOrder') return gatePurchaseOrder
  return null
}

/** handler 层写门预检（与 onActionTap 的 writeGate 双层 fail-closed） */
function saleFlowGateAllowed(key: SaleFlowActionKey): boolean {
  if (key === 'createSale') return gateSaleCreate.value.enabled
  if (key === 'receiveOrder') return gateFulfillReceive.value.enabled
  if (key === 'completePicking') return gateFulfillPick.value.enabled
  if (key === 'assignDelivery') return gateFulfillDispatch.value.enabled
  if (key === 'startDelivery' || key === 'completeDelivery') return gateFulfillDeliver.value.enabled
  if (key === 'confirmReceipt') return gateOfflinePayment.value.enabled
  return true
}

/** 销售真实流程动作条：只显示当前真实状态对应的下一动作（无单据时只允许开单） */
function saleFlowActionBar(): DocAction[] {
  if (!flowBillNo.value) {
    const actions = docConfig.value.actions.filter((act) => !act.gate || canEntry(act.gate))
    const save = actions.find((act) => act.label === '保存')
    return [
      ...(save ? [save] : []),
      {
        label: '转给仓库',
        variant: 'primary',
        handler: handoffToWarehouse,
        loadingText: '开单中...',
        needsSaved: false,
        writeGate: gateSaleCreate,
      },
      { label: '分享', variant: 'ghost', handler: handleShare },
    ]
  }
  const bar: DocAction[] = []
  const next = nextSaleAction.value
  if (next) {
    const label = flowActionLabel('sale', next)
    bar.push({
      label,
      variant: 'primary',
      handler: () => { void runSaleFlowAction(next) },
      loadingText: `${label}中...`,
      needsSaved: false,
      writeGate: saleActionGate(next),
    })
  }
  bar.push({ label: '分享', variant: 'ghost', handler: handleShare })
  return bar
}

/** 采购真实流程动作条：只显示当前真实订单状态对应的下一动作（无订单时只允许开单） */
function purchaseFlowActionBar(): DocAction[] {
  const actions = docConfig.value.actions.filter((act) => !act.gate || canEntry(act.gate))
  if (!purchaseOrderNo.value) {
    const save = actions.find((act) => act.label === '保存')
    return [
      ...(save ? [save] : []),
      {
        label: '转验收',
        variant: 'primary',
        handler: handoffPurchaseToReview,
        loadingText: '提交采购单中...',
        needsSaved: false,
        writeGate: gatePurchaseOrder,
      },
      { label: '分享', variant: 'ghost', handler: handleShare },
    ]
  }
  const bar: DocAction[] = []
  const next = nextPurchaseAction.value
  if (next) {
    const label = next === 'goPayment' ? '去付款' : flowActionLabel('purchase', next)
    bar.push({
      label,
      variant: 'primary',
      handler: () => { void runPurchaseFlowAction(next) },
      loadingText: `${label}中...`,
      needsSaved: false,
      writeGate: purchaseActionGate(next),
    })
  }
  bar.push({ label: '分享', variant: 'ghost', handler: handleShare })
  return bar
}

const visibleActions = computed(() => {
  if (props.detailMode) return detailActions.value
  const flow = groupFlow.value
  // 销售/采购开单分组页：阶段与下一步动作完全由真实单据状态驱动
  if (flow?.kind === 'sale' && (docKey.value === 'sale_order' || docKey.value === 'sale_ticket')) {
    return saleFlowActionBar()
  }
  if (flow?.kind === 'purchase' && (docKey.value === 'pur_order' || docKey.value === 'pur_inbound')) {
    return purchaseFlowActionBar()
  }
  const actions = docConfig.value.actions.filter((act) => !act.gate || canEntry(act.gate))
  if (flow?.kind === 'sale') {
    if (docKey.value === 'sale_receipt') {
      return actions.map((act) => act.label === '确认收款'
        ? { ...act, handler: submitReceipt, writeGate: gateOfflinePayment }
        : act)
    }
  }
  if (flow?.kind === 'purchase') {
    if (docKey.value === 'pur_payment') {
      // 已结清（未付<=0）：不再展示“确认付款”，避免重复进入付款（门2 R7）
      const payable = purchasePayableAmount.value || 0
      const paid = purchasePaidAmount.value || 0
      const unpaid = purchaseUnpaidAmount.value > 0 ? purchaseUnpaidAmount.value : Math.max(0, payable - paid)
      const cleared = payable > 0 && paid >= payable
      const actions2 = actions.filter((act) => !(cleared && act.label === '确认付款'))
      return actions2.map((act) => act.label === '确认付款'
        ? { ...act, handler: submitPayment }
        : act)
    }
  }
  return actions
})

// ---------- 公共：商品明细状态（订单 / 进货 共用） ----------
const saleItems = reactive<SaleItem[]>([])
// 入库批次/有效期字段按所选商品的「批次 / 保质期」开关显示
const showBatchNoField = computed(() => saleItems.some((item) => !!item.batchOn))
const showExpiryField = computed(() => saleItems.some((item) => !!item.shelfLifeOn))
// 开单阶段不录追溯码：仅在真实销售单已创建（拣货录入/后续阶段）展示追溯码入口
const showTraceEntry = computed(() => {
  if (docKey.value === 'sale_ticket') return !!flowBillNo.value
  return docKey.value !== 'sale_order' && docKey.value !== 'pur_order'
})
const businessSettings = businessSettingsState
const allowNegativeStock = computed(() => isSettingOn(businessSettings, BUSINESS_SETTING_KEYS.allowNegativeStockSale, false))
const priceBelowCostWarning = computed(() => isSettingOn(businessSettings, BUSINESS_SETTING_KEYS.priceBelowCostWarning, true))

function formatQuantity(value: number | string | null | undefined): string {
  return formatQuantityNumber(value, businessSettings)
}

function formatStock(value: number | string | null | undefined): string {
  return formatQuantityNumber(value, businessSettings)
}

function belowCostMessage(item: SaleItem): string {
  if (docMain.value !== 'sale' || !priceBelowCostWarning.value) return ''
  // 0 元赠送行不触发低于成本价提示；手填价格不受客户性质切换覆盖（见 repriceSaleItemsForCustomer）
  if (!shouldWarnBelowCost(item, true)) return ''
  const cost = Number(item.costPrice ?? 0)
  return `售价低于进货价 ¥${formatPriceNumber(cost, businessSettings)}`
}
const expandedTraceRows = reactive<Record<string, boolean>>({})
function traceRowKey(item: SaleItem, index: number): string {
  return `${item.productId || item.skuId || 'row'}-${index}`
}
function isTraceExpanded(item: SaleItem, index: number): boolean {
  return !!expandedTraceRows[traceRowKey(item, index)]
}
function toggleTraceCodes(item: SaleItem, index: number) {
  const key = traceRowKey(item, index)
  expandedTraceRows[key] = !expandedTraceRows[key]
}
function onTraceRowTap(item: SaleItem, index: number) {
  // 保存态整行可点：移动端不需要精确点箭头
  if (isSaved.value && (item.traceCodes || []).length > 1) toggleTraceCodes(item, index)
}
const remark = ref('')
const selectedCustomer = ref<CustomerInfo | null>(null)

/** 客户性质对应价格档：批发客户带批发价，零售客户/散客带零售价 */
const customerPriceLevel = computed<'WHOLESALE' | 'RETAIL'>(() => {
  if (docMain.value === 'purchase') return 'RETAIL'
  const type = String(selectedCustomer.value?.type || '').trim().toUpperCase()
  return type.includes('WHOLESALE') || type.includes('批发') ? 'WHOLESALE' : 'RETAIL'
})
function productPricePair(product: ProductInfo): { retail: number; wholesale: number } {
  const fallback = Number(product.price || 0)
  const retailRaw = product.retailPrice
  const wholesaleRaw = product.wholesalePrice
  const retail = retailRaw != null && Number.isFinite(Number(retailRaw)) ? Number(retailRaw) : fallback
  const wholesale = wholesaleRaw != null && Number.isFinite(Number(wholesaleRaw)) ? Number(wholesaleRaw) : retail
  return { retail, wholesale }
}
function productPriceForCustomer(product: ProductInfo, level: 'WHOLESALE' | 'RETAIL' = customerPriceLevel.value): number {
  if (docMain.value === 'purchase') return Number(product.price || 0)
  const pair = productPricePair(product)
  return level === 'WHOLESALE' ? pair.wholesale : pair.retail
}

// 配送方式 / 日期（订单）
const deliveryOptions = ['送货上门', '到店自提', '物流配送']
const deliveryMethod = ref('送货上门')
const deliveryDropdownOpen = ref(false)
function toggleDeliveryDropdown() {
  if (isSaved.value) return
  deliveryDropdownOpen.value = !deliveryDropdownOpen.value
}
function selectDeliveryMethod(value: string) {
  deliveryMethod.value = value
  deliveryDropdownOpen.value = false
  if (value !== '物流配送') {
    logisticsNo.value = ''
    shipping.value = 0
  }
}
const orderDate = ref(todayStr())
function onDateChange(e: any) {
  orderDate.value = e.detail.value
}
// 交货/到货日期（订单类：销售订单=交货，采购订单=到货）
const deliveryDate = ref('')

// ===== 扩展字段（对齐 HTML 8 单据：定金/物流/税率/批次/退货/核销/预付款） =====
// 抹零仅财务整单结算处理，开单计算不参与

const taxRate = ref(0) // 百分比数值（如 13 表示 13%）
function onTaxRateInput(e: any) {
  const digits = String(e?.detail?.value ?? '').replace(/\D/g, '')
  const value = Number.parseInt(digits, 10)
  taxRate.value = Number.isFinite(value) ? Math.min(100, Math.max(0, value)) : 0
}
const taxIncluded = ref(false)
function toggleTaxIncluded() {
  taxIncluded.value = !taxIncluded.value
  if (!taxIncluded.value) taxRate.value = 0
}

const batchNo = ref('')
function onBatchChange(e: any) { batchNo.value = e.detail.value || '' }
const expiryDate = ref('')
function onExpiryChange(e: any) { expiryDate.value = e.detail.value || '' }
const invoiceStatus = ref<'pending' | 'received'>('pending')
function toggleInvoiceStatus() { invoiceStatus.value = invoiceStatus.value === 'received' ? 'pending' : 'received' }

const returnReason = ref('')
const returnReasonOptions = ['质量问题', '规格不符', '临期商品', '客户取消', '运输损坏', '其他原因']
function selectReturnReason(r: string) { returnReason.value = r }
const originalDoc = ref('') // 关联原单号
function onOriginalDocChange(e: any) { originalDoc.value = e.detail.value || '' }
const returnWarehouseId = ref<number | null>(null)
const returnWarehouseLabel = computed(() => storeOptions.value.find(s => s.id === returnWarehouseId.value)?.name || '请选择退货仓库')
function onReturnWarehouseChange(e: any) {
  returnWarehouseId.value = storeOptions.value[Number(e.detail.value)]?.id ?? null
}

const orderStatus = ref<string | null>(null)
const refundStatus = ref('')

// 待核销单据（收款单 / 付款单）：真实拉取可核销单据列表
interface VerifiedDoc {
  no: string
  amount: number
  checked: boolean
  verifyAmount: number
  /** 核销目标：采购付款时为真实采购订单/应付单 id，用于调用 writeoff 核销接口 */
  payableId?: number
  /** 未付金额（供付款后读回结清判断参考） */
  unpaidAmount?: number
}
const verifiedDocs = reactive<VerifiedDoc[]>([])
const verifiedLoading = ref(false)
async function loadVerifiedDocs() {
  verifiedDocs.splice(0, verifiedDocs.length)
  verifiedLoading.value = true
  try {
    if (docKey.value === 'sale_receipt') {
      const result = await salesApi.list({ page: 1, pageSize: 20 })
      verifiedDocs.push(...(result.list || []).map((b: any) => ({
        no: b.billNo, amount: Number(b.totalAmount ?? 0), checked: false, verifyAmount: 0,
      })))
    } else if (docKey.value === 'pur_payment') {
      const res = await purchaseApi.getOrderList({ page: 1, pageSize: 20 })
      verifiedDocs.push(...(res.list || []).map((o) => ({
        no: o.orderNo,
        amount: Number(o.totalAmount ?? 0),
        checked: false,
        verifyAmount: 0,
        payableId: Number(o.id ?? 0) || undefined,
        unpaidAmount: Number(o.unpaidAmount ?? 0),
      })))
    }
  } catch { /* 真实失败态：列表为空 */ }
  verifiedLoading.value = false
}
// 核销勾选/改额后同步收款金额（后端 createReceipt 必填 amount）
function syncReceiptAmountFromVerified() {
  if (docKey.value !== 'sale_receipt') return
  receiptAmount.value = verifiedDocs.filter(d => d.checked).reduce((s, d) => s + (d.verifyAmount || 0), 0)
}
function toggleVerify(i: number) {
  const d = verifiedDocs[i]
  if (!d) return
  d.checked = !d.checked
  if (d.checked && !d.verifyAmount) d.verifyAmount = d.amount
  syncReceiptAmountFromVerified()
}
function onVerifyAmountChange(i: number, e: any) {
  const d = verifiedDocs[i]
  if (d) d.verifyAmount = Math.max(0, Number(e.detail.value) || 0)
  syncReceiptAmountFromVerified()
}
const prepaymentDeduct = ref(0)
function onPrepayChange(e: any) { prepaymentDeduct.value = Math.max(0, Number(e.detail.value) || 0) }

// 物流单号（销售单：配送方式=物流配送 时录入/扫码）
const logisticsNo = ref('')
function onLogisticsChange(e: any) { logisticsNo.value = e.detail.value || '' }
async function scanLogistics() {
  try {
    const result = await scanCode()
    const code = result?.code
    if (code) { logisticsNo.value = code; uni.showToast({ title: '已扫描物流单号', icon: 'none' }) }
  } catch (err) {
    uni.showToast({ title: (err as Error)?.message || '扫码失败', icon: 'none' })
  }
}

// 定金（订单类：销售订单/采购订单）/ 配送费·运费分摊（销售单/采购入库）
const deposit = ref(0)
function onDepositChange(e: any) { deposit.value = Math.max(0, Number(e.detail.value) || 0) }
const shipping = ref(0)
function onShippingChange(e: any) { shipping.value = Math.max(0, Number(e.detail.value) || 0) }

// 各单据初始默认值（对齐 HTML initDocState）
function applyDocDefaults(k: string) {
  const isOrder = k === 'sale_order' || k === 'pur_order'
  const isInbound = k === 'pur_inbound'
  const isReturn = k.includes('return')
  // 真实默认：金额类字段一律 0/空，由用户录入；不预填任何演示数值
  deposit.value = 0
  taxRate.value = (isInbound || k === 'pur_order') ? 13 : 0
  taxIncluded.value = !!(isInbound || k === 'pur_order')
  batchNo.value = ''
  expiryDate.value = ''
  invoiceStatus.value = 'pending'
  returnReason.value = ''
  originalDoc.value = ''
  refundStatus.value = isReturn ? 'pending' : ''
  orderStatus.value = isOrder ? 'pending' : null
  prepaymentDeduct.value = 0
  logisticsNo.value = ''
  shipping.value = 0
  deliveryDate.value = ''
  verifiedDocs.splice(0, verifiedDocs.length)
}

// ---------- 供应商（进货单） ----------
const supplierOptions = ref<Supplier[]>([])
const selectedSupplierId = ref<number | null>(null)
const supplierLabel = computed(() => supplierOptions.value.find(s => s.id === selectedSupplierId.value)?.name || '请选择供应商')
async function loadSuppliers() {
  try {
    const res = await supplierApi.getList({ page: 1, pageSize: 100 })
    supplierOptions.value = res.records || []
  } catch { supplierOptions.value = [] }
}
function onSupplierChange(e: any) {
  selectedSupplierId.value = supplierOptions.value[Number(e.detail.value)]?.id ?? null
}

// ---------- 入库门店（进货单）：后端入库场所为 store_id（门店），无 warehouse 维度 ----------
// 直接复用 storesApi.list 真实门店列表，提交 store_id，杜绝"以门店冒充仓库"的维度错误。
const storeOptions = ref<{ id: number; name: string }[]>([])
const selectedStoreId = ref<number | null>(null)
const storeSectionTitle = computed(() =>
  docKey.value === 'pur_inbound' ? '入库门店'
    : (docKey.value === 'sale_return' || docKey.value === 'pur_return') ? '退货门店'
    : '门店'
)
const storeLabel = computed(() => storeOptions.value.find(s => s.id === selectedStoreId.value)?.name
  || (docKey.value === 'pur_inbound' ? '请选择入库门店' : '请选择门店'))
async function loadStores() {
  try {
    const res = await storesApi.list({ page: 1, pageSize: 100 })
    storeOptions.value = (res.list || []).map(s => ({ id: s.id, name: s.name }))
  } catch { storeOptions.value = [] }
}
function onStoreChange(e: any) {
  selectedStoreId.value = storeOptions.value[Number(e.detail.value)]?.id ?? null
}

// ---------- 当前门店卡（原稿 store-card：蓝渐变，全局选择门店） ----------
const storeNames = computed(() => storeOptions.value.map(s => s.name))
const storeCardName = computed(() =>
  storeOptions.value.find(s => s.id === selectedStoreId.value)?.name
  || storeOptions.value[0]?.name
  || '总仓')
function onStoreCardChange(e: any) {
  selectedStoreId.value = storeOptions.value[Number(e.detail.value)]?.id ?? null
}

// ---------- 关联销售单（收款单：仅前端反查客户与金额，按 Receipt 契约提交，不臆造源单字段） ----------
const sourceBills = ref<{ label: string; billNo: string; customerName: string; totalAmount: number; partyId?: number }[]>([])
const selectedSourceBill = ref('')
const receiptCustomerId = ref<number | null>(null)
const receiptCustomerName = ref('')
const sourceBillLabel = computed(() => selectedSourceBill.value || '请选择销售单')
async function loadSourceBills() {
  try {
    if (docKey.value === 'pur_return' || docKey.value === 'pur_payment') {
      // 采购退货/付款：关联原单为真实采购订单
      const res = await purchaseApi.getOrderList({ page: 1, pageSize: 20 })
      sourceBills.value = (res.list || []).map((o) => ({
        label: `${o.orderNo} ¥${formatPriceNumber(o.totalAmount ?? 0, businessSettings)}`,
        billNo: o.orderNo,
        customerName: o.supplierName || '',
        totalAmount: Number(o.totalAmount ?? 0),
        partyId: o.supplierId,
      }))
    } else {
      // 销售退货 / 收款单：关联原单为真实销售单
      const result = await salesApi.list({ page: 1, pageSize: 20 })
      const list = result.list || []
      sourceBills.value = list.map((b: any) => ({
        label: `${b.billNo} ¥${formatPriceNumber(b.totalAmount ?? 0, businessSettings)}`,
        billNo: b.billNo,
        customerName: b.customerName || '',
        totalAmount: Number(b.totalAmount ?? 0),
        partyId: b.customerId,
      }))
    }
  } catch { sourceBills.value = [] }
}
function onSourceBillChange(e: any) {
  const bill = sourceBills.value[Number(e.detail.value)]
  if (bill) void hydrateSourceBill(bill.billNo)
}
async function hydrateSourceBill(billNo: string) {
  const hit = sourceBills.value.find((b) => b.billNo === billNo)
  if (!hit) return
  selectedSourceBill.value = hit.billNo
  receiptCustomerName.value = hit.customerName
  if (!receiptAmount.value) receiptAmount.value = hit.totalAmount
  if (docKey.value === 'pur_payment') {
    if (hit.partyId) selectedSupplierId.value = hit.partyId
    // 真实读回采购订单状态（订单/入库进度/应付金额）与真实供应商（列表 VO 不含 supplierId）
    try { await loadPurchaseFlowState(hit.billNo, { silent: true }) } catch { /* 保留真实错误态 */ }
    try {
      const order: any = await purchaseApi.getOrderByNo(hit.billNo)
      const o = order?.result ?? order ?? {}
      const sid = o.supplierId ?? o.supplier_id
      if (selectedSupplierId.value == null && sid != null) selectedSupplierId.value = Number(sid)
      purchasePayableAmount.value = Number(o.payableAmount ?? o.payable_amount ?? o.totalAmount ?? o.total_amount ?? 0)
      purchasePaidAmount.value = Number(o.paidAmount ?? o.paid_amount ?? 0)
      purchaseUnpaidAmount.value = Number(o.unpaidAmount ?? o.unpaid_amount ?? 0)
      const unpaid = purchaseUnpaidAmount.value
      if (unpaid > 0) receiptAmount.value = unpaid
    } catch { /* 真实订单读回失败时保留手动选择入口 */ }
    return
  }
  if (docKey.value === 'sale_receipt') {
    // 真实读回销售单状态（履约/收款），阶段与是否已完成以真实接口为准
    try { await loadSaleFlowState(hit.billNo, { silent: true }) } catch { /* 保留真实错误态 */ }
    if (hit.partyId) {
      receiptCustomerId.value = hit.partyId
      return
    }
    try {
      const detail: any = await salesApi.detail(hit.billNo)
      const customerId = Number(detail?.customerId ?? detail?.customer_id ?? 0)
      if (Number.isFinite(customerId) && customerId > 0) receiptCustomerId.value = customerId
    } catch { /* 源单详情不可得时保留手动选客入口 */ }
  }
}

// 收款单：金额 + 收款方式
const receiptAmount = ref(0)
function onReceiptAmountChange(e: any) { receiptAmount.value = Math.max(0, Number(e.detail.value) || 0) }
// 收付款方式枚举：与工作台 ReceiptsView/PaymentsNewView 完全一致（显示中文、提交英文枚举）
const paymentOptions = [
  { label: '现金', value: 'CASH' },
  { label: '银行转账', value: 'BANK_TRANSFER' },
  { label: '微信支付', value: 'WECHAT' },
  { label: '支付宝', value: 'ALIPAY' },
]
const paymentMethod = ref('CASH')
// 收款方式胶囊点击（对齐 HTML .chip 选择）
function selectPayment(m: string) { paymentMethod.value = m }

// ---------- 切换单据时重置状态 ----------
function resetDoc() {
  flowStageManual.value = null
  flowBillNo.value = ''
  flowFulfillmentStatus.value = ''
  flowBusinessStatus.value = ''
  flowCollectionStatus.value = ''
  flowDeliveredAt.value = ''
  flowReceivableAmount.value = 0
  flowUnreceivedAmount.value = 0
  flowDeliveryPersonName.value = ''
  flowError.value = ''
  flowLastAction.value = null
  purchaseOrderNo.value = ''
  purchaseOrderStatus.value = ''
  purchaseWarehouseStatus.value = ''
  purchasePayableAmount.value = 0
  purchasePaidAmount.value = 0
  purchaseUnpaidAmount.value = 0
  purchasePaymentNo.value = ''
  purchasePaymentStatus.value = ''
  purchaseError.value = ''
  purchaseLastAction.value = null
  saleItems.splice(0, saleItems.length)
  remark.value = ''
  selectedCustomer.value = null
  selectedSupplierId.value = null
  selectedStoreId.value = null
  selectedSourceBill.value = ''
  receiptCustomerName.value = ''
  receiptAmount.value = 0
  receiptCustomerId.value = null
  paymentMethod.value = 'CASH'
  deliveryMethod.value = '送货上门'
  deliveryDropdownOpen.value = false
  orderDate.value = todayStr()
  discount.value = 0
  isSaved.value = false
  swipeOpenIndex.value = -1
  // 扩展字段复位
  deliveryDate.value = ''
  taxRate.value = 0
  taxIncluded.value = false
  batchNo.value = ''
  expiryDate.value = ''
  invoiceStatus.value = 'pending'
  returnReason.value = ''
  originalDoc.value = ''
  returnWarehouseId.value = null
  orderStatus.value = null
  refundStatus.value = ''
  prepaymentDeduct.value = 0
  logisticsNo.value = ''
  deposit.value = 0
  shipping.value = 0
  verifiedDocs.splice(0, verifiedDocs.length)
  const k = docKey.value
  applyDocDefaults(k)
  // 门店卡全局可用：统一加载真实门店
  loadStores()
  if (k === 'pur_inbound' || k === 'pur_return' || k === 'pur_payment') loadSuppliers()
  if (k === 'sale_return' || k === 'sale_receipt' || k === 'pur_return' || k === 'pur_payment') loadSourceBills()
  if (k === 'sale_receipt' || k === 'pur_payment') loadVerifiedDocs()
}

// ---------- 进入页面时懒加载公共数据 ----------
function ensurePurchaseData() {
  const k = docKey.value
  if (k === 'pur_order' || k === 'pur_inbound' || k === 'pur_return' || k === 'pur_payment') {
    if (supplierOptions.value.length === 0) loadSuppliers()
  }
  if (storeOptions.value.length === 0) loadStores()
  if (k === 'sale_return' || k === 'sale_receipt' || k === 'pur_return' || k === 'pur_payment') loadSourceBills()
  if (k === 'sale_receipt' || k === 'pur_payment') loadVerifiedDocs()
}

// 已选商品：支持修改单价（订单）
function onPriceChange(index: number, e: any) {
  const item = saleItems[index]
  if (!item) return
  item.priceEdited = true
  item.price = Math.max(0, Number(e.detail.value) || 0)
  syncItemUnit(item)
}
function onPriceConfirm(index: number) {
  const item = saleItems[index]
  if (!item) return
  syncItemUnit(item)
  const warning = belowCostMessage(item)
  if (warning) uni.showToast({ title: warning, icon: 'none' })
}

// 左滑显示删除
const swipeOpenIndex = ref(-1)
let swipeStartX = 0
function onSwipeStart(index: number) {
  swipeStartX = 0
}
function onSwipeMove(index: number, e: any) {
  const touch = e.touches?.[0] || e.changedTouches?.[0]
  if (!touch) return
  const dx = touch.clientX - swipeStartX
  if (swipeStartX === 0) { swipeStartX = touch.clientX; return }
  if (dx < -40) swipeOpenIndex.value = index
  else if (dx > 40) swipeOpenIndex.value = -1
}
function onSwipeEnd(index: number) {
  swipeStartX = 0
}

// 商品首字缩略图（原稿 prod-thumb）
function firstChar(name?: string): string {
  return (name || '').trim().charAt(0) || '商'
}

// 商品彩色首字（原稿：按商品名取 8 色板 + 14% tint 背景）
function itemColor(name?: string): string {
  const s = name || ''
  let h = 0
  for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) >>> 0
  return PRODUCT_THUMB_COLORS[h % PRODUCT_THUMB_COLORS.length]
}
function itemTint(name?: string): string {
  const n = itemColor(name)
  const r = parseInt(n.slice(1, 3), 16)
  const g = parseInt(n.slice(3, 5), 16)
  const b = parseInt(n.slice(5, 7), 16)
  return `rgba(${r},${g},${b},0.14)`
}

// 追溯码胶囊 × 删除（原稿 removeTrace：按索引删多码之一）
function removeTrace(index: number, tcIdx: number) {
  const item = saleItems[index]
  if (item && Array.isArray(item.traceCodes)) item.traceCodes.splice(tcIdx, 1)
}

// 交货/到货日期（原稿 deliveryDate 行）
function onDeliveryDateChange(e: any) {
  deliveryDate.value = e.detail.value || ''
}

// ========== 计算属性 ==========
const totalAmount = computed(() => roundMoney(saleItems.reduce((sum, item) => sum + (item.total ?? 0), 0)))
const totalQty = computed(() => saleItems.reduce((sum, item) => sum + (item.quantity ?? 0), 0))
// 提交前置：订单 / 进货需有商品；收款单需金额>0（在各 submit 内单独校验）
const canSubmit = computed(() => !submitting.value)

// 优惠（仅订单汇总使用）
const discount = ref(0)
function onDiscountChange(e: any) {
  discount.value = Math.max(0, Number(e.detail.value) || 0)
}
const receivable = computed(() => Math.max(0, totalAmount.value - discount.value))

// 金额展示：统一按全局价格小数位设置（固定位数 / 自适应去尾零）
function fmt(n: number | string | null | undefined): string {
  return '¥' + formatMoneyNumber(n, businessSettings)
}

// ========== 金额汇总计算（对齐原稿 calcTotals，按单据类型分列） ==========
const isMoneyDoc = computed(() => docKey.value === 'sale_receipt' || docKey.value === 'pur_payment')
const isReturnDoc = computed(() => docKey.value.includes('return'))
const goodsDocKind = computed<'sale_order' | 'sale_ticket' | 'pur_order' | 'pur_inbound' | 'other'>(() => {
  const k = docKey.value
  if (k === 'sale_order' || k === 'sale_ticket' || k === 'pur_order' || k === 'pur_inbound') return k
  return 'other'
})
// 标准汇总：商品总额 → 税额 → 应收/应付总额（抹零仅在财务整单结算时处理）
const salesTotals = computed(() => calcSalesTotals({
  goodsAmount: totalAmount.value,
  taxEnabled: taxIncluded.value,
  taxRatePercent: taxRate.value,
  shipping: shipping.value,
  kind: goodsDocKind.value,
}))
const taxAmount = computed(() => salesTotals.value.taxAmount)
// 核销合计 / 待核销总额（收款单/付款单）
const verifiedTotal = computed(() => verifiedDocs.filter(d => d.checked).reduce((s, d) => s + (d.verifyAmount || 0), 0))
const pendingTotal = computed(() => verifiedDocs.reduce((s, d) => s + d.amount, 0))
// 应收/应付合计（各单据口径）
const docTotal = computed(() => {
  // 收付款单：本次收/付 = 已确认金额 - 定金抵扣
  if (isMoneyDoc.value) return Math.max(0, verifiedTotal.value - prepaymentDeduct.value)
  if (goodsDocKind.value !== 'other') return salesTotals.value.totalAmount
  return totalAmount.value // 退货：按商品原额
})
// 状态文案（新建单据真实初始态）
const orderStatusLabel = computed(() => orderStatus.value === 'confirmed' ? '已确认' : '待确认')
const refundStatusLabel = computed(() => ({ pending: '待退款', partial: '部分退款', refunded: '已退款' }[refundStatus.value || 'pending'] || '待退款'))
/** 顶部栏唯一状态胶囊：单据状态与编辑/保存态合并为一个标签 */
const headerStatusText = computed(() => {
  const editLabel = formLocked.value ? '已保存' : '编辑中'
  let docLabel = ''
  if (docConfig.value.showOrderStatus) docLabel = orderStatusLabel.value
  else if (isReturnDoc.value) docLabel = refundStatusLabel.value
  return docLabel ? `${docLabel} · ${editLabel}` : editLabel
})
const invoiceStatusLabel = computed(() => invoiceStatus.value === 'received' ? '已到票' : '待到票')
// 物流单号行：销售类单据 + 物流配送
const isLogistics = computed(() =>
  (docKey.value === 'sale_order' || docKey.value === 'sale_ticket') && deliveryMethod.value === '物流配送')

// 核销勾选数（待核销卡徽标）
const verifiedCheckedCount = computed(() => verifiedDocs.filter(d => d.checked).length)

// 退货原因 picker
function onReturnReasonChange(e: any) {
  returnReason.value = returnReasonOptions[Number(e.detail.value)] ?? ''
}

// ========== 客户选择弹窗 ==========
const showCustomerPicker = ref(false)
const customerSearchKeyword = ref('')
const customerList = ref<CustomerInfo[]>([])
const customerLoading = ref(false)
const customerLoadingMore = ref(false)
const customerPage = ref(1)
const customerPageSize = 20
const customerNoMore = ref(false)

function openCustomerPicker() {
  showCustomerPicker.value = true
  customerPage.value = 1
  customerNoMore.value = false
  customerList.value = []
  loadCustomers()
}

function closeCustomerPicker() {
  showCustomerPicker.value = false
}

function searchCustomers() {
  customerPage.value = 1
  customerNoMore.value = false
  customerList.value = []
  loadCustomers()
}

async function loadCustomers() {
  if (customerLoading.value) return
  customerLoading.value = true
  try {
    const result = await customersApi.list({
      keyword: customerSearchKeyword.value || undefined,
      page: customerPage.value,
      pageSize: customerPageSize,
    })
    const list = result.list || []
    if (customerPage.value === 1) {
      customerList.value = list
    } else {
      customerList.value = [...customerList.value, ...list]
    }
    customerNoMore.value = list.length < customerPageSize
  } catch (err) {
    console.error('加载客户列表失败:', err)
    uni.showToast({ title: '加载失败', icon: 'none' })
  } finally {
    customerLoading.value = false
    customerLoadingMore.value = false
  }
}

async function loadMoreCustomers() {
  if (customerLoadingMore.value || customerNoMore.value) return
  customerLoadingMore.value = true
  customerPage.value++
  await loadCustomers()
}

/** 客户性质变化后，已添加商品按新价格档（批发价/零售价）重新带出 */
function repriceSaleItemsForCustomer() {
  if (docMain.value === 'purchase') return
  const level = customerPriceLevel.value
  for (const item of saleItems) {
    // 手填改价 / 0 元赠送行不得因切换客户性质被覆盖
    if (!shouldRepriceOnCustomerChange(item)) continue
    const hasPair = item.retailPrice != null || item.wholesalePrice != null || (item.units || []).some((u) => u.retailPrice != null || u.wholesalePrice != null)
    if (!hasPair) continue
    const mainName = itemMainUnit(item)
    const options = itemUnitOptions(item).map((u) => {
      const activeRaw = level === 'WHOLESALE' ? (u.wholesalePrice ?? u.retailPrice) : (u.retailPrice ?? u.wholesalePrice)
      return activeRaw != null && Number.isFinite(Number(activeRaw)) ? { ...u, price: Number(activeRaw) } : { ...u }
    })
    const pairPrice = level === 'WHOLESALE' ? item.wholesalePrice : item.retailPrice
    const mainDef = options.find((u) => u.name === mainName)
    let nextMainPrice = mainDef?.price ?? pairPrice ?? item.price ?? 0
    if (mainDef && pairPrice != null && Number.isFinite(Number(pairPrice))) {
      nextMainPrice = Number(pairPrice)
      mainDef.price = nextMainPrice
    }
    item.units = options
    item.price = nextMainPrice
    item.unitPrice = nextMainPrice
    syncItemUnit(item)
  }
}

function selectCustomer(customer: CustomerInfo) {
  selectedCustomer.value = customer
  // 收款单需要 customerId 提交给后端（createReceipt 必填）
  if (docKey.value === 'sale_receipt') {
    receiptCustomerId.value = customer.id ?? null
    receiptCustomerName.value = customer.name || ''
  }
  repriceSaleItemsForCustomer()
  showCustomerPicker.value = false
}

// ========== 商品选择：复用商品页（选择模式） ==========
let productPickHandler: ((items: Array<{ product: ProductInfo; qty: number }>) => void) | null = null

function openProductPicker() {
  if (productPickHandler) {
    uni.$off('zx-products-picked', productPickHandler)
    productPickHandler = null
  }
  productPickHandler = async (items) => {
    if (productPickHandler) uni.$off('zx-products-picked', productPickHandler)
    productPickHandler = null
    for (const { product, qty } of items) {
      const chain = await resolveProductUnitChain(product)
      addProduct(product, qty, '', chain)
    }
  }
  uni.$on('zx-products-picked', productPickHandler)
  uni.navigateTo({
    url: `/pages/products/product-select?customerType=${encodeURIComponent(customerPriceLevel.value)}`,
    fail: (e: any) => {
      uni.$off('zx-products-picked', productPickHandler!)
      productPickHandler = null
      uni.showToast({ title: '无法打开商品选择，请重试', icon: 'none' })
    },
  })
}

onUnmounted(() => {
  if (productPickHandler) uni.$off('zx-products-picked', productPickHandler)
  productPickHandler = null
})

/** 当前商品可用库存快照 */
function stockAvailable(fallback?: number | null): number | null {
  return fallback == null ? null : Number(fallback)
}

/** 该行可用于校验的剩余库存 = 商品库存 − 同一商品其它行已占基准数量（拆行不可绕过） */
function rowStockLimit(index: number, fallback?: number | null): number | null {
  const limit = stockAvailable(fallback)
  const item = saleItems[index]
  if (limit == null || !item) return limit
  const otherBase = aggregateProductBaseQty(saleItems.filter((_, i) => i !== index), item.productId)
  return Math.max(0, limit - otherBase)
}

/** 负库存开关关闭时，阻止销售数量超过可用库存（ratio = 1 当前单位等于多少基础单位） */
function canSellQty(nextQty: number, unit?: string, fallbackStock?: number | null, factor = 1): boolean {
  if (docMain.value !== 'sale' || allowNegativeStock.value) return true
  const limit = stockAvailable(fallbackStock)
  if (isQuantityWithinStock(nextQty, limit, factor)) return true
  const maxQty = calcMaxSellableQuantity(limit, factor)
  uni.showToast({ title: `库存不足，最多可售 ${formatStock(maxQty)}${unit || ''}`, icon: 'none' })
  return false
}

interface ProductUnitOption {
  name: string
  /** baseFactor：1 当前单位 = baseFactor 个基准单位（如 1箱=6瓶 → 6） */
  baseFactor: number
  /** 当前单位单价（仅展示/兼容，开单价格固定使用主单位价） */
  price: number
  /** 当前单位的零售/批发价快照，切换客户性质时重算 */
  retailPrice?: number
  wholesalePrice?: number
  /** 是否基准单位（最小计算单位） */
  isBase: boolean
}
interface ProductUnitChain { mainUnit: string; units: ProductUnitOption[] }

function toUnitOptions(
  units: UnitDefinition[],
  basePrice: number,
  mainName: string,
  mainPrice: number,
  priceByUnit?: Map<string, { retailPrice?: number; wholesalePrice?: number }>,
): ProductUnitOption[] {
  const level = customerPriceLevel.value
  const mainFactor = units.find((u) => u.name === mainName)?.baseFactor || 1
  return units.map((u) => {
    const isMain = u.name === mainName
    const pair = priceByUnit?.get(u.name)
    const fallbackUnitPrice = roundMoney(Number(mainPrice || 0) * (u.baseFactor || 1) / mainFactor)
    const activeRawPrice = level === 'WHOLESALE' ? pair?.wholesalePrice ?? pair?.retailPrice : pair?.retailPrice ?? pair?.wholesalePrice
    return {
      name: u.name,
      baseFactor: u.baseFactor,
      price: isMain
        ? mainPrice
        : (activeRawPrice != null && activeRawPrice > 0 ? Number(activeRawPrice) : (u.price != null && u.price > 0 ? Number(u.price) : fallbackUnitPrice)),
      retailPrice: pair?.retailPrice,
      wholesalePrice: pair?.wholesalePrice,
      isBase: !!u.isBase,
    }
  })
}

/** 读取商品真实单位换算链：基准单位是最小计算单位，主单位是默认展示/价格单位 */
async function resolveProductUnitChain(product: ProductInfo): Promise<ProductUnitChain> {
  const fallbackMain = product.baseUnit || product.unit || ''
  const rawUnits: any[] = []
  const level = customerPriceLevel.value
  try {
    const detail: any = await productsApi.detail(product.spuId)
    const skuList: any[] = Array.isArray(detail?.skus) ? detail.skus : []
    const sku = skuList.find((s: any) => Number(s.id ?? s.skuId) === Number(product.skuId)) || skuList[0]
    const detailUnits: any[] = Array.isArray(sku?.units) ? sku.units : []
    for (const u of detailUnits) {
      const retailPrice = u.retailPrice != null && u.retailPrice !== '' && Number.isFinite(Number(u.retailPrice)) ? Number(u.retailPrice) : undefined
      const wholesalePrice = u.wholesalePrice != null && u.wholesalePrice !== '' && Number.isFinite(Number(u.wholesalePrice)) ? Number(u.wholesalePrice) : undefined
      rawUnits.push({
        name: String(u.unitName || u.unit_name || '').trim(),
        ratio: Number(u.ratio),
        isBase: Number(u.isBase ?? u.is_base ?? 0) === 1,
        isMain: Number(u.isMain ?? u.isDefaultInput ?? u.is_default_input ?? 0) === 1,
        price: level === 'WHOLESALE' ? (wholesalePrice ?? retailPrice) : (retailPrice ?? wholesalePrice),
        retailPrice,
        wholesalePrice,
      })
    }
  } catch {
    // 商品详情不可用时按列表字段兜底
  }
  // 列表箱规仅用于详情缺失时的兜底；全部以商品单位表动态读取为准
  const boxFactor = normalizeBaseFactor(product.boxRatio)
  const mainNameFromRows = rawUnits.find((u) => u.isBase)?.name || fallbackMain
  if (rawUnits.length === 0) {
    if (mainNameFromRows) rawUnits.push({ name: mainNameFromRows, ratio: 1, isBase: true, price: productPriceForCustomer(product) })
  } else if (!rawUnits.some((u) => u.isBase)) {
    const idx = rawUnits.findIndex((u) => u.name === mainNameFromRows)
    if (idx >= 0) rawUnits[idx].isBase = true
    else rawUnits[0].isBase = true
  }
  // 只有详情没有返回完整单位链时才补遗留箱单位，不覆盖商品自定义单位
  if (rawUnits.length <= 1 && product.boxUnit && !rawUnits.some((u) => u.name === product.boxUnit)) {
    rawUnits.push({ name: product.boxUnit, ratio: boxFactor, isBase: false })
  }
  const priceByUnit = new Map<string, { retailPrice?: number; wholesalePrice?: number }>()
  rawUnits.forEach((u) => {
    priceByUnit.set(u.name, { retailPrice: u.retailPrice, wholesalePrice: u.wholesalePrice })
  })
  const normalized = normalizeUnitChain(rawUnits)
  const mainCandidate = (product as any).mainUnit || (product as any).defaultUnit || (product as any).defaultInputUnit || product.unit || product.baseUnit || normalized.find((u) => u.isBase)?.name
  const main = resolveMainUnit(normalized, mainCandidate) || normalized[0]
  const mainName = main?.name || mainNameFromRows || ''
  const mainRawPrice = normalized.find((u) => u.name === mainName)?.price
  const basePrice = productPriceForCustomer(product)
  // 商品 SKU 价格即主单位价（主单位可为任意单位）；单位表有主单位价时优先使用
  const mainPrice = mainRawPrice != null && mainRawPrice > 0 ? Number(mainRawPrice) : basePrice
  const units = toUnitOptions(normalized, basePrice, mainName, mainPrice, priceByUnit)
  return { mainUnit: mainName, units }
}
function itemUnitOptions(item: SaleItem): ProductUnitOption[] {
  if (item.units && item.units.length) return item.units as unknown as ProductUnitOption[]
  return [{ name: item.baseUnit || item.unit || '', baseFactor: 1, price: Number(item.price || 0), isBase: true }]
}
function itemMainUnit(item: SaleItem): string {
  return item.mainUnit || item.baseUnit || itemUnitOptions(item)[0]?.name || item.unit || ''
}
/**
 * 还原单据详情行的完整单位链：
 *  - 优先解析后端随详情返回的 units（完整单位链快照）；
 *  - 旧数据没有 units 时，用主单位/录入单位与快照因子重建，避免可编辑单据退回 1:1 换算。
 */
function parseDetailUnits(
  item: any,
  opts: {
    inputUnit: string
    inputQty: number
    factorSnapshot?: number
    mainUnit: string
    mainFactor?: number
    unitPrice: number
    baseQty: number
  }
): ProductUnitOption[] {
  let rawUnits = item?.units ?? item?.unitChain ?? item?.unit_chain
  if (typeof rawUnits === 'string') {
    try {
      rawUnits = JSON.parse(rawUnits)
    } catch {
      rawUnits = []
    }
  }
  const rawList = Array.isArray(rawUnits) ? rawUnits : []
  let normalized: UnitDefinition[] = rawList.length
    ? normalizeUnitChain(
        rawList.map((u: any) => ({
          name: String(u?.name ?? u?.unitName ?? u?.unit_name ?? '').trim(),
          baseFactor: u?.baseFactor ?? u?.base_factor ?? u?.factor ?? u?.ratio,
          isBase: u?.isBase ?? u?.is_base,
          isMain: u?.isMain ?? u?.is_main,
        }))
      )
    : []
  const targetMain = opts.mainUnit || normalized.find((u) => u.isMain)?.name || normalized.find((u) => u.isBase)?.name || normalized[0]?.name || opts.inputUnit
  const targetInput = opts.inputUnit || targetMain
  const derivedInputFactor = opts.factorSnapshot && opts.factorSnapshot > 0
    ? opts.factorSnapshot
    : (opts.inputQty > 0 && opts.baseQty > 0 ? opts.baseQty / opts.inputQty : 1)
  if (normalized.length === 0) {
    const rebuilt: any[] = []
    if (targetMain) {
      rebuilt.push({
        name: targetMain,
        baseFactor: opts.mainFactor && opts.mainFactor > 0 ? opts.mainFactor : (targetMain === targetInput ? derivedInputFactor : 1),
        isBase: targetMain === targetInput && !(opts.mainFactor && opts.mainFactor > 1),
      })
    }
    if (targetInput && targetInput !== targetMain) {
      rebuilt.push({ name: targetInput, baseFactor: derivedInputFactor, isBase: false })
    }
    normalized = normalizeUnitChain(rebuilt)
  } else {
    if (targetMain && !normalized.some((u) => u.name === targetMain)) {
      normalized = normalizeUnitChain([
        ...normalized,
        { name: targetMain, baseFactor: opts.mainFactor && opts.mainFactor > 0 ? opts.mainFactor : 1, isBase: false },
      ])
    }
    if (targetInput && !normalized.some((u) => u.name === targetInput)) {
      normalized = normalizeUnitChain([
        ...normalized,
        { name: targetInput, baseFactor: derivedInputFactor > 0 ? derivedInputFactor : 1, isBase: false },
      ])
    }
  }
  const mainName = normalized.find((u) => u.name === targetMain)?.name || normalized[0]?.name || targetMain
  const mainFactor = normalized.find((u) => u.name === mainName)?.baseFactor || 1
  const unitPrice = Number(opts.unitPrice || 0)
  return normalized.map((u) => ({
    name: u.name,
    baseFactor: u.baseFactor,
    price: u.name === mainName ? unitPrice : roundMoney(unitPrice * (u.baseFactor || 1) / mainFactor),
    isBase: !!u.isBase,
  }))
}
function itemMainFactor(item: SaleItem): number {
  return unitFactorOf(itemUnitOptions(item), itemMainUnit(item))
}
function itemCurrentUnitRatio(item: SaleItem): number {
  return unitFactorOf(itemUnitOptions(item), item.unit)
}
function hasUnitToggle(item: SaleItem): boolean {
  return itemUnitOptions(item).length > 1
}
function isBoxUnitActive(item: SaleItem): boolean {
  return hasUnitToggle(item) && item.unit !== itemMainUnit(item)
}
/** 按当前单位同步三层数量与行金额：录入数量 → 基准数量 → 按主单位价计算金额 */
function syncItemUnit(item: SaleItem) {
  const qty = Number(item.quantity || 0)
  const inputFactor = itemCurrentUnitRatio(item)
  const mainFactor = itemMainFactor(item)
  const unitPrice = Number(item.price || 0)
  const baseQty = toBaseQuantity(qty, inputFactor)
  item.totalBottleQty = baseQty
  item.boxQty = 0
  item.bottleQty = baseQty
  item.total = calcLineAmount(unitPrice, baseQty, mainFactor)
  item.subtotalAmount = item.total
  item.unitPrice = unitPrice
}
/** 点击切换单位：沿换算链循环（主单位→辅单位1→辅单位2→主单位…） */
function toggleItemUnit(index: number) {
  const item = saleItems[index]
  if (!item || isSaved.value || !hasUnitToggle(item)) return
  const opts = itemUnitOptions(item)
  const cur = opts.findIndex((u) => u.name === item.unit)
  const next = opts[(cur + 1) % opts.length]
  item.unit = next.name
  syncItemUnit(item)
  const warning = belowCostMessage(item)
  if (warning) uni.showToast({ title: warning, icon: 'none' })
}
/** 提交销售单时的行载荷：数量按录入单位折算为基准单位，单价固定主单位价 */
function saleSubmitItem(item: SaleItem): SaleItem {
  const qty = Number(item.quantity || 0)
  const inputFactor = itemCurrentUnitRatio(item)
  const mainFactor = itemMainFactor(item)
  const baseQty = toBaseQuantity(qty, inputFactor)
  return {
    ...item,
    boxQty: 0,
    bottleQty: baseQty,
    totalBottleQty: baseQty,
    unitPrice: Number(item.price || 0),
    unit: item.unit,
    inputUnit: item.unit,
    inputQty: qty,
    mainUnit: itemMainUnit(item),
    mainFactor,
    inputFactor,
    subtotalAmount: calcLineAmount(Number(item.price || 0), baseQty, mainFactor),
  }
}

/** 开单可选商品校验：停用或下架商品不可进入单据 */
function canUseProductInOrder(product: ProductInfo): boolean {
  if (Number(product.enabled ?? 1) === 0) {
    uni.showToast({ title: '该商品已停用，无法开单', icon: 'none' })
    return false
  }
  if (product.status === 'OFF') {
    uni.showToast({ title: '该商品已下架，无法开单', icon: 'none' })
    return false
  }
  return true
}

function addProduct(product: ProductInfo, qty = 1, traceCode = '', chain?: ProductUnitChain): boolean {
  if (!canUseProductInOrder(product)) return false
  // 追溯码防错单/错行占用：扫码带码添加时先在全部已录入行校验重复
  if (traceCode) {
    const traceCheck = validateTraceCode(traceCode, saleItems, -1)
    if (!traceCheck.ok) {
      uni.showToast({ title: traceCheck.message, icon: 'none' })
      return false
    }
  }
  const traceEnabled = Number(product.traceEnabled ?? 0) === 1
  const safeQty = Math.max(1, Number(qty) || 1)
  const fallbackMain = product.baseUnit || product.unit || ''
  const pricePair = productPricePair(product)
  const customerPrice = productPriceForCustomer(product)
  const fallbackUnits: ProductUnitOption[] = [{ name: fallbackMain, baseFactor: 1, price: customerPrice, retailPrice: pricePair.retail, wholesalePrice: pricePair.wholesale, isBase: true }]
  if (product.boxUnit && product.boxUnit !== fallbackMain) {
    const boxFactor = normalizeBaseFactor(product.boxRatio)
    fallbackUnits.push({
      name: product.boxUnit,
      baseFactor: boxFactor,
      price: roundMoney(customerPrice * boxFactor),
      retailPrice: roundMoney(pricePair.retail * boxFactor),
      wholesalePrice: roundMoney(pricePair.wholesale * boxFactor),
      isBase: false,
    })
  }
  const unitChain = chain || { mainUnit: fallbackMain, units: fallbackUnits }
  const mainUnit = unitChain.mainUnit || fallbackMain
  const mainUnitDef = unitChain.units.find((u) => u.name === mainUnit)
  const mainFactor = mainUnitDef?.baseFactor || 1
  const unitOptions = unitChain.units.length ? unitChain.units : fallbackUnits
  // 主单位价按客户性质取批发价/零售价（主单位可为任意自定义单位）
  const mainPrice = mainUnitDef?.price && mainUnitDef.price > 0 ? mainUnitDef.price : customerPrice
  // 同一商品允许分多行独立录入（不合并行）；库存校验按同商品所有行合计基准数量（拆行不可绕过）
  // 默认按主单位添加；仅在「销售单 + 未允许负库存」时按库存拦截/降级到最小单位。
  // 采购类单据入库会增加库存，永不校验库存；允许负库存销售时销售开单也不拦截。
  let initialUnit = mainUnit
  let initialQty = safeQty
  if (docMain.value === 'sale' && !allowNegativeStock.value) {
    const stockLimit = stockAvailable(product.stock)
    const existingBase = aggregateProductBaseQty(saleItems, product.id)
    const remainingLimit = stockLimit == null ? null : Math.max(0, stockLimit - existingBase)
    const aggCheck = canAddLineWithinStock({
      kind: 'sale',
      items: saleItems,
      productId: product.id,
      stockLimit,
      allowNegativeStock: allowNegativeStock.value,
      addBaseQty: toBaseQuantity(initialQty, mainFactor),
    })
    if (!aggCheck.ok) {
      const smallestUnit = unitOptions
        .slice()
        .sort((a, b) => (a.baseFactor || 1) - (b.baseFactor || 1))[0]
      if (smallestUnit && smallestUnit.name !== mainUnit && isQuantityWithinStock(1, remainingLimit, smallestUnit.baseFactor)) {
        initialUnit = smallestUnit.name
        const maxSmall = calcMaxSellableQuantity(remainingLimit, smallestUnit.baseFactor)
        initialQty = Math.max(1, Math.min(safeQty, maxSmall))
      } else {
        canSellQty(safeQty, mainUnit, remainingLimit, mainFactor)
        return false
      }
    }
  }
  // 新增：默认单位为主单位（价格单位），库存不足时使用最小单位
  const newItem: SaleItem = {
    productId: product.id,
    skuId: product.skuId ? Number(product.skuId) : undefined,
    productName: product.name,
    price: mainPrice,
    retailPrice: pricePair.retail,
    wholesalePrice: pricePair.wholesale,
    costPrice: product.costPrice ?? null,
    stock: product.stock,
    quantity: initialQty,
    total: 0,
    boxQty: 0,
    bottleQty: 0,
    unitPrice: mainPrice,
    subtotalAmount: 0,
    unit: initialUnit,
    baseUnit: mainUnit,
    units: unitOptions,
    specs: product.specs,
    traceEnabled,
    shelfLifeOn: Number(product.shelfLifeOn ?? 1) === 1,
    batchOn: Number(product.batchOn ?? 0) === 1,
    traceCodes: traceEnabled && traceCode ? [traceCode] : [],
  }
  syncItemUnit(newItem)
  saleItems.push(newItem)
  const warning = belowCostMessage(newItem)
  uni.showToast({ title: warning || '已添加', icon: 'none' })
  return true
}

/** 扫码添加商品（设计稿 UI v1.2：扫码添加/扫描商品条码） */
async function handleScanAdd() {
  try {
    const result = await scanCode()
    const code = result?.code
    if (!code) return
    uni.showLoading({ title: '查询商品...' })
    const matched = await findProductByBarcode(code)
    uni.hideLoading()
    if (matched) {
      // 条码已关联：数量恒 1；仅拣货阶段把扫码结果写入追溯码
      const chain = await resolveProductUnitChain(matched)
      const added = addProduct(matched, 1, showTraceEntry.value ? code : '', chain)
      if (added) uni.showToast({ title: '条码已关联', icon: 'none' })
    } else {
      uni.showToast({ title: '未找到该条码商品', icon: 'none' })
    }
  } catch (err) {
    uni.hideLoading()
    uni.showToast({ title: (err as Error)?.message || '扫码失败', icon: 'none' })
  }
}

// ========== 商品明细操作 ==========
function decreaseQty(index: number) {
  const item = saleItems[index]!
  if ((item.quantity ?? 0) > 1) {
    item.quantity = (item.quantity ?? 0) - 1
    syncItemUnit(item)
  }
}

function increaseQty(index: number) {
  const item = saleItems[index]!
  const nextQty = (item.quantity ?? 0) + 1
  if (!canSellQty(nextQty, item.unit, rowStockLimit(index, item.stock), itemCurrentUnitRatio(item))) return
  item.quantity = nextQty
  syncItemUnit(item)
}

function onQtyChange(index: number, e: any) {
  const item = saleItems[index]!
  let qty = Math.max(1, Number(e.detail.value) || 1)
  const inputFactor = itemCurrentUnitRatio(item)
  const converted = convertQuantityToBase(qty, itemUnitOptions(item), item.unit)
  if (!converted.ok) {
    uni.showToast({ title: converted.error || '数量不符合整数基准单位', icon: 'none' })
    qty = Math.max(1, Math.floor(qty))
  }
  if (docMain.value === 'sale' && !allowNegativeStock.value) {
    const limit = rowStockLimit(index, item.stock)
    if (!isQuantityWithinStock(qty, limit, inputFactor)) {
      qty = Math.max(1, calcMaxSellableQuantity(limit, inputFactor))
      uni.showToast({ title: `库存不足，最多可售 ${formatStock(qty)}${item.unit || ''}`, icon: 'none' })
    }
  }
  item.quantity = qty
  syncItemUnit(item)
}

function removeItem(index: number) {
  saleItems.splice(index, 1)
  uni.showToast({ title: '已删除', icon: 'none' })
}

// 追溯码录入草稿（输入框中间态，回车/失焦提交为胶囊）
function onTraceInput(index: number, e: any) {
  const item = saleItems[index]!
  item.draftTrace = e.detail.value || ''
}

// 提交追溯码（去重后入数组，原稿 traces.push）
function commitTrace(index: number) {
  const item = saleItems[index]!
  const code = (item.draftTrace || '').trim()
  if (!code) { item.draftTrace = ''; return }
  // 同码防重 + 跨行防错单占用（不再只查当前行）
  const check = validateTraceCode(code, saleItems, index)
  if (!check.ok) {
    uni.showToast({ title: check.message, icon: 'none' })
    return
  }
  if (!Array.isArray(item.traceCodes)) item.traceCodes = []
  if (!item.traceCodes.includes(code)) item.traceCodes.push(code)
  item.draftTrace = ''
}

// 扫码关联追溯码（原稿：条码已关联，追加多码）
async function handleScanTrace(index: number) {
  try {
    const result = await scanCode()
    const code = result?.code
    if (!code) return
    const item = saleItems[index]!
    const check = validateTraceCode(code, saleItems, index)
    if (!check.ok) {
      uni.showToast({ title: check.message, icon: 'none' })
      return
    }
    if (!Array.isArray(item.traceCodes)) item.traceCodes = []
    if (!item.traceCodes.includes(code)) item.traceCodes.push(code)
    item.draftTrace = ''
    uni.showToast({ title: '条码已关联', icon: 'none' })
  } catch (err) {
    uni.showToast({ title: (err as Error)?.message || '扫码失败', icon: 'none' })
  }
}

/**
 * 连续扫码录码（原生底座 continuous-scan）：常驻取景 + 防重时间窗 + 跨行防重占用；
 * 采集与业务写入分离，writeSink 只在通过 validateTraceCode 后把追溯码写入当前行。
 * H5 / 无扫码插件时如实返回 unsupported/unavailable，页面提示不可用，不伪造成功。
 */
async function handleContinuousScanTrace(index: number) {
  try {
    const session = await startContinuousScanSession({
      title: '连续扫码追溯码',
      dedupeWindowMs: 2000,
      writeSink: (record) => {
        const item = saleItems[index]
        if (!item) {
          const failure = { kind: 'unavailable' as const, message: '目标商品行不存在', retryable: false, code: 'row-missing' }
          return { ok: false as const, failure }
        }
        const check = validateTraceCode(record.code, saleItems, index)
        if (!check.ok) {
          uni.showToast({ title: check.message, icon: 'none' })
          const failure = { kind: 'validation' as const, message: check.message, retryable: false, code: 'trace-duplicate' }
          return { ok: false as const, failure }
        }
        if (!Array.isArray(item.traceCodes)) item.traceCodes = []
        item.traceCodes.push(record.code)
        return { ok: true as const, data: { traceCode: record.code } }
      },
      onError: (err) => {
        uni.showToast({ title: (err as Error)?.message || '连续扫码不可用', icon: 'none' })
      },
    })
    if (session.status !== 'active') {
      uni.showToast({ title: session.status === 'unsupported' ? '当前设备不支持连续扫码（需 App 端扫码插件）' : '连续扫码不可用', icon: 'none' })
    }
  } catch (err) {
    uni.showToast({ title: (err as Error)?.message || '连续扫码启动失败', icon: 'none' })
  }
}

/** 离线队列：暂存/提交写操作在离线时入队（幂等键稳定、payload 脱敏），联网后串行 flush */
function queueOfflineFlowWrite(action: 'createSale' | 'createInStock' | 'createOrder', url: string, payload: Record<string, unknown>): boolean {
  const key = makeFlowIdempotencyKey({ kind: docMain.value as 'sale' | 'purchase', action, billNo: props.billNo || '', payload })
  const res = enqueueOffline({
    idempotencyKey: key,
    url,
    method: 'POST',
    payload,
    enqueuedAt: Date.now(),
    maxAttempts: 5,
  })
  if (!res.ok) {
    uni.showToast({ title: res.failure?.message || '离线入队失败', icon: 'none' })
    return false
  }
  uni.showToast({ title: '网络不可用，已离线入队，联网后自动提交', icon: 'none' })
  return true
}

async function flushOfflineFlowQueue(): Promise<void> {
  if (offlinePendingCount() === 0) return
  const results = await flushOffline()
  if (results.length === 0) return
  const okCount = results.filter((r) => r.outcome.status === 'ok').length
  const failCount = results.length - okCount
  uni.showToast({ title: failCount > 0 ? `离线队列提交 ${okCount} 成功 / ${failCount} 待处理` : `离线队列已提交 ${okCount} 条`, icon: 'none' })
}

/** 高风险动作统一确认卡（金额/库存/作废/退款/收款/签收等写动作）；双人复核后端未支持记缺口 */
function confirmFlowRisk(kind: 'sale' | 'purchase', action: string): Promise<boolean> {
  const message = confirmMessageForAction(kind, action)
  if (!message) return Promise.resolve(true)
  return new Promise((resolve) => {
    uni.showModal({
      title: '风险确认',
      content: message,
      confirmText: '确认继续',
      cancelText: '取消',
      success: (res) => resolve(!!res.confirm),
      fail: () => resolve(false),
    })
  })
}

function onFlowOnline() {
  void flushOfflineFlowQueue()
}

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) {
    uni.navigateBack()
  } else {
    uni.reLaunch({ url: '/pages/home/home' })
  }
}

// ---------- 分享面板（原型：分享单据；分享/验真服务未接入时明确标注） ----------
const shareSheetVisible = ref(false)
const shareDays = ref(182)
const shareNeedCode = ref(false)
const shareAllowConfirm = ref(true)
const shareDayOptions = [
  { value: 182, label: '半年' },
  { value: 365, label: '1年' },
  { value: 0, label: '永久' },
]

const sharePieces = computed(() => saleItems.reduce((sum, it) => sum + Number(it.quantity || 0), 0))
const sharePartnerLabel = computed(() => {
  const isPurchase = docKey.value.startsWith('pur_')
  if (isPurchase) {
    return supplierOptions.value.find(s => s.id === selectedSupplierId.value)?.name || '未选择供应商'
  }
  return selectedCustomer.value?.name || '未选择客户'
})
const shareIsPurchase = computed(() => docKey.value.startsWith('pur_'))
const shareSupplier = computed(() => supplierOptions.value.find(s => s.id === selectedSupplierId.value) || null)
const sharePartnerPhone = computed(() =>
  shareIsPurchase.value ? (shareSupplier.value?.contactMobile || '') : (selectedCustomer.value?.phone || '')
)
const sharePartnerAddr = computed(() => {
  if (shareIsPurchase.value) {
    const s = shareSupplier.value
    return [s?.province, s?.city, s?.district].filter(Boolean).join('')
  }
  return selectedCustomer.value?.address || ''
})
const shareContact = computed(() =>
  shareIsPurchase.value ? (shareSupplier.value?.contactPerson || '') : (selectedCustomer.value?.contact || '')
)
const shareStore = computed(() => storeOptions.value.find(s => s.id === selectedStoreId.value) || null)
const shareStoreName = computed(() => shareStore.value?.name || '默认门店')
const shareDocNoLabel = computed(() => selectedSourceBill.value || '保存后生成')
const shareDateLabel = computed(() => orderDate.value || todayStr())
/** 真实客户分享链接：单据快照随链接携带，客户无需登录即可打开预览 */
const sharePreviewLink = computed(() => {
  const payload = buildSharePreviewPayload()
  return payload.items.length ? buildSharePreviewLink(payload) : ''
})
const shareQrDataUrl = computed(() => {
  const link = sharePreviewLink.value
  if (!link) return ''
  try {
    const svg = buildQrSvg(link, 192)
    return `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`
  } catch {
    return ''
  }
})

function copyShareLink() {
  if (!sharePreviewLink.value) {
    uni.showToast({ title: '请先添加商品再生成分享链接', icon: 'none' })
    return
  }
  uni.setClipboardData({
    data: sharePreviewLink.value,
    success: () => uni.showToast({ title: '分享链接已复制，可粘贴到微信发送', icon: 'none' }),
    fail: () => uni.showToast({ title: '复制失败，请手动选择链接', icon: 'none' }),
  })
}

function handleShare() {
  shareSheetVisible.value = true
}

function closeShareSheet() {
  shareSheetVisible.value = false
}

function selectShareDays(value: number) {
  shareDays.value = value
}

function toggleShareNeedCode() {
  shareNeedCode.value = !shareNeedCode.value
}

function toggleShareAllowConfirm() {
  shareAllowConfirm.value = !shareAllowConfirm.value
}

function buildSharePreviewPayload() {
  const items: SharePreviewItem[] = saleItems.map((it) => {
    const price = Number(it.price || 0)
    const quantity = Number(it.quantity || 0)
    return {
      name: it.productName || it.skuName || '商品',
      spec: it.skuSpec || '',
      quantity,
      unit: it.unit || '件',
      price,
      amount: Number(it.total ?? price * quantity),
      traceCodes: Array.isArray(it.traceCodes) ? it.traceCodes.filter(Boolean) : [],
    }
  })
  return {
    title: docTitle.value,
    docNo: selectedSourceBill.value || '',
    partner: sharePartnerLabel.value,
    partnerPhone: sharePartnerPhone.value,
    partnerAddr: sharePartnerAddr.value,
    contact: shareContact.value,
    storeName: shareStoreName.value,
    date: shareDateLabel.value,
    total: Number(totalAmount.value || 0),
    discount: Number(discount.value || 0),
    payable: Number(docTotal.value || 0),
    taxAmount: taxIncluded.value ? Number(taxAmount.value || 0) : 0,
    shipping: Number(shipping.value || 0),
    shippingLabel: docKey.value === 'pur_inbound' ? '运费分摊' : (docKey.value === 'sale_order' || docKey.value === 'sale_ticket' ? '配送费' : '运费 / 配送费'),
    logisticsNo: logisticsNo.value || '',
    isLogistics: isLogistics.value,
    shareDays: shareDays.value,
    pieces: sharePieces.value,
    items,
    isPurchase: docKey.value.startsWith('pur_'),
    createdAt: Date.now(),
  }
}

function openSharePreview() {
  const payload = buildSharePreviewPayload()
  if (!payload.items.length) {
    uni.showToast({ title: '请先添加商品', icon: 'none' })
    return
  }
  saveSharePreview(payload)
  shareSheetVisible.value = false
  uni.navigateTo({ url: '/pages/sales/share-preview' })
}

function openShareCard() {
  const payload = buildSharePreviewPayload()
  saveSharePreview(payload)
  shareSheetVisible.value = false
  uni.navigateTo({ url: '/pages/sales/share-card' })
}

/** 分享文案：单据标题 + 商品明细 + 合计 */
function buildShareText(): string {
  const lines = [`【智享全链】${docTitle.value}`]
  if (saleItems.length) {
    lines.push('商品明细：')
    saleItems.forEach((it, i) => {
      lines.push(`${i + 1}. ${it.productName || '商品'} × ${it.quantity ?? 0}\u3000${fmt((it.price ?? 0) * (it.quantity ?? 0))}`)
    })
  }
  lines.push(`合计：${fmt(docTotal.value)}`)
  return lines.join('\n')
}

/** 系统分享（统一走 share-action，H5/小程序/App 各自分支；链接为可被客户直接打开的真实链接） */
function systemShareDoc() {
  if (!sharePreviewLink.value) {
    uni.showToast({ title: '请先添加商品再分享', icon: 'none' })
    return
  }
  shareText({ title: `智享全链 · ${docTitle.value}`, text: buildShareText(), url: sharePreviewLink.value })
}

// #ifdef MP-WEIXIN
// 注册转发：不注册则小程序右上角「···」里没有「转发」项，分享功能完全不可用。
onShareAppMessage(() => ({
  title: `智享全链 · ${docTitle.value}`,
  path: salesDocPath(docKey.value),
}))
// #endif

/** 校验开启追溯码的商品是否都已录入追溯码 */
function missingTraceCount(): number {
  return saleItems.filter((item) => item.traceEnabled && !(item.traceCodes && item.traceCodes.length)).length
}

function ensureTraceComplete(): boolean {
  const missing = missingTraceCount()
  if (missing > 0) {
    uni.showToast({ title: `还有 ${missing} 种商品未录入追溯码，不能流转`, icon: 'none' })
    return false
  }
  return true
}

/** 真实状态回填：动作返回/详情返回都兼容 camelCase 与 snake_case，不臆造缺省值 */
function applySaleStatusPayload(data: any): void {
  if (!data || typeof data !== 'object') return
  const f = data.fulfillmentStatus ?? data.fulfillment_status
  const b = data.businessStatus ?? data.business_status
  const c = data.collectionStatus ?? data.collection_status
  const d = data.deliveredAt ?? data.delivered_at
  if (f != null) flowFulfillmentStatus.value = String(f)
  if (b != null) flowBusinessStatus.value = String(b)
  if (c != null) flowCollectionStatus.value = String(c)
  if (d != null) flowDeliveredAt.value = String(d)
  const recv = data.receivableAmount ?? data.receivable_amount
  const unrecv = data.unreceivedAmount ?? data.unreceived_amount
  if (recv != null) flowReceivableAmount.value = Number(recv) || 0
  if (unrecv != null) flowUnreceivedAmount.value = Number(unrecv) || 0
  const pn = data.deliveryPersonName ?? data.delivery_person_name
  if (pn != null) flowDeliveryPersonName.value = String(pn)
}

/** 依据真实阶段同步单据子段（仅影响标题/追溯入口，不触发 resetDoc） */
function syncSaleDocForStage(uiStage: number): void {
  if (docMain.value !== 'sale' || props.detailMode || props.standalone) return
  const docs = props.groupDocs || []
  if (!docs.includes('sale_order') && !docs.includes('sale_ticket')) return
  docSub.value = uiStage === 0 ? '订单' : '销售单'
}

/** 真实销售单状态读回：优先统一履约详情；后端未部署该接口（404）时回退旧详情，不伪造阶段 */
async function loadSaleFlowState(billNo: string, opts?: { silent?: boolean }): Promise<void> {
  if (!billNo) return
  try {
    let bill: any = null
    let items: any[] | null = null
    try {
      const detail = await salesApi.getFulfillment(billNo)
      bill = detail?.bill || null
      items = Array.isArray(detail?.items) ? detail.items : null
    } catch (err: any) {
      if (Number(err?.statusCode) === 404) {
        const legacy: any = await salesApi.detail(billNo)
        bill = legacy
        items = Array.isArray(legacy?.items) ? legacy.items : null
      } else {
        throw err
      }
    }
    if (!bill) throw new Error('未读取到销售单真实状态')
    flowBillNo.value = billNo
    flowFulfillmentStatus.value = String(bill.fulfillmentStatus ?? bill.fulfillment_status ?? '')
    flowBusinessStatus.value = String(bill.businessStatus ?? bill.business_status ?? '')
    flowCollectionStatus.value = String(bill.collectionStatus ?? bill.collection_status ?? '')
    flowDeliveredAt.value = String(bill.deliveredAt ?? bill.delivered_at ?? '')
    // 真实金额（收款动作使用真实未收金额，不用本地估算）
    const recv = bill.receivableAmount ?? bill.receivable_amount
    const unrecv = bill.unreceivedAmount ?? bill.unreceived_amount
    if (recv != null) flowReceivableAmount.value = Number(recv) || 0
    if (unrecv != null) flowUnreceivedAmount.value = Number(unrecv) || 0
    const pn = bill.deliveryPersonName ?? bill.delivery_person_name
    if (pn != null) flowDeliveryPersonName.value = String(pn)
    if (items) hydrateOrderItems(items)
    const ui = restoreFlowState({
      kind: 'sale',
      docKey: docKey.value,
      billNo,
      status: flowBusinessStatus.value || undefined,
      collectionStatus: flowCollectionStatus.value || undefined,
      fulfillmentStatus: flowFulfillmentStatus.value || undefined,
    }).uiStage
    syncSaleDocForStage(ui)
    if (flowFulfillmentStatus.value === 'DELIVERY_PENDING' && deliveryStaff.value.length === 0) {
      void loadDeliveryStaff()
    }
    flowError.value = ''
  } catch (err: any) {
    if (!opts?.silent) {
      flowError.value = err?.message || '读取真实单据状态失败'
      uni.showToast({ title: flowError.value, icon: 'none' })
    }
    throw err
  }
}

/** 详情明细 → 本地行（刷新/重进恢复；已存在本地录入行时不覆盖） */
function hydrateOrderItems(items: any[]): void {
  if (!Array.isArray(items) || items.length === 0 || saleItems.length > 0) return
  for (const item of items) {
    const total = Number(item.total_bottle_qty ?? item.totalBottleQty ?? item.bottle_qty ?? item.bottleQty ?? item.quantity ?? 0)
    const inputQty = Number(item.input_qty ?? item.inputQty ?? 0)
    const qty = inputQty > 0 ? inputQty : Number(item.quantity ?? total ?? item.bottle_qty ?? item.bottleQty ?? 0)
    const codes = parseTraceCodes(item.trace_codes ?? item.traceCodes)
    saleItems.push({
      productId: Number(item.sku_id ?? item.skuId ?? 0),
      skuId: Number(item.sku_id ?? item.skuId ?? 0),
      productName: String(item.sku_name ?? item.skuName ?? '商品'),
      price: Number(item.unit_price ?? item.unitPrice ?? 0),
      unitPrice: Number(item.unit_price ?? item.unitPrice ?? 0),
      quantity: qty,
      total: Number(item.subtotal_amount ?? item.subtotalAmount ?? 0),
      subtotalAmount: Number(item.subtotal_amount ?? item.subtotalAmount ?? 0),
      boxQty: Number(item.box_qty ?? item.boxQty ?? 0),
      bottleQty: Number(item.bottle_qty ?? item.bottleQty ?? total),
      totalBottleQty: total,
      baseQty: total,
      inputQty: inputQty > 0 ? inputQty : undefined,
      inputUnit: String(item.input_unit ?? item.inputUnit ?? item.unit ?? ''),
      unit: String(item.unit ?? item.main_unit ?? ''),
      baseUnit: String(item.main_unit ?? item.unit ?? ''),
      mainUnit: String(item.main_unit ?? item.unit ?? ''),
      mainFactor: Number(item.main_factor ?? item.mainFactor ?? 1) || 1,
      traceCodes: codes,
      traceEnabled: Number(item.trace_required ?? item.traceRequired ?? 0) === 1 || codes.length > 0,
    })
  }
}

/** 真实采购订单状态读回（详情接口不返回 warehouse_status，按真实明细 inStockedQty 计算入库进度） */
async function loadPurchaseFlowState(orderNo: string, opts?: { silent?: boolean }): Promise<void> {
  if (!orderNo) return
  try {
    const resp: any = await purchaseApi.getOrderByNo(orderNo)
    const order = resp?.result ?? resp?.order ?? resp ?? {}
    purchaseOrderNo.value = orderNo
    purchaseOrderStatus.value = String(order.status ?? order.orderStatus ?? order.order_status ?? '')
    let warehouse = String(order.warehouseStatus ?? order.warehouse_status ?? '')
    const items = Array.isArray(order.items) ? order.items : []
    if (!warehouse && items.length > 0) {
      let stockedCount = 0
      for (const it of items) {
        const total = Number(it.totalBottleQty ?? it.total_bottle_qty ?? 0)
        const stocked = Number(it.inStockedQty ?? it.in_stocked_qty ?? 0)
        if (total > 0 && stocked >= total) stockedCount += 1
      }
      if (stockedCount === 0) warehouse = '' // 0 入库：不展示入库进度，不误报 PARTIAL
      else if (stockedCount === items.length) warehouse = 'FULL' // 全部入库
      else warehouse = 'PARTIAL' // 部分入库：0 < stocked < total
    }
    purchaseWarehouseStatus.value = warehouse
    // 付款结清判断依据：真实订单返回的应付/已付/未付金额
    purchasePayableAmount.value = Number(order.payableAmount ?? order.payable_amount ?? order.totalAmount ?? order.total_amount ?? 0)
    purchasePaidAmount.value = Number(order.paidAmount ?? order.paid_amount ?? 0)
    purchaseUnpaidAmount.value = Number(order.unpaidAmount ?? order.unpaid_amount ?? 0)
    if (items.length > 0) hydrateOrderItems(items)
    purchaseError.value = ''
  } catch (err: any) {
    if (!opts?.silent) {
      purchaseError.value = err?.message || '读取采购单真实状态失败'
      uni.showToast({ title: purchaseError.value, icon: 'none' })
    }
    throw err
  }
}

/** 真实员工列表（配送派单只能指派真实有效员工；加载失败时不伪造人员） */
async function loadDeliveryStaff(): Promise<void> {
  if (deliveryStaffLoading.value) return
  deliveryStaffLoading.value = true
  try {
    const res = await employeeApi.getEmployees({ page: 1, pageSize: 50, status: 'active' })
    const storeId = selectedStoreId.value
    const rows = (res.records || [])
      .map((e) => ({ id: Number(e.id), name: e.name || e.username || `员工${e.id}`, storeId: e.storeId ?? null }))
      .filter((e) => e.id > 0 && (storeId == null || e.storeId == null || Number(e.storeId) === Number(storeId)))
    deliveryStaff.value = rows
    if (selectedDeliveryPersonId.value == null && rows.length > 0) {
      selectedDeliveryPersonId.value = rows[0].id
      flowDeliveryPersonName.value = rows[0].name
    }
  } catch {
    deliveryStaff.value = []
  } finally {
    deliveryStaffLoading.value = false
  }
}

function onDeliveryPersonChange(e: any): void {
  const hit = deliveryStaff.value[Number(e?.detail?.value)]
  if (hit) {
    selectedDeliveryPersonId.value = hit.id
    flowDeliveryPersonName.value = hit.name
  }
}

/** 销售开单（真实创建销售单）：成功后立即从真实履约详情读回状态，阶段由真实状态驱动 */
async function handoffToWarehouse(): Promise<void> {
  if (submitting.value) return
  if (!gateSaleCreate.value.enabled) {
    uni.showToast({ title: '当前账号没有开单权限', icon: 'none' })
    return
  }
  if (saleItems.length === 0) {
    uni.showToast({ title: '请先添加商品', icon: 'none' })
    return
  }
  if (!(await confirmFlowRisk('sale', 'createSale'))) return
  const customer = selectedCustomer.value
  const payload = {
    customerId: customer?.id,
    customerName: customer?.name || '散客',
    customerMobile: customer?.phone || '',
    items: saleItems.map(saleSubmitItem),
    remark: remark.value || undefined,
  }
  submitting.value = true
  flowError.value = ''
  flowLastAction.value = 'createSale'
  try {
    if (typeof navigator !== 'undefined' && navigator.onLine === false) {
      if (queueOfflineFlowWrite('createSale', '/api/store/sale-bills', payload as unknown as Record<string, unknown>)) return
      throw new Error('离线入队失败')
    }
    const res: any = await salesApi.createSale(payload)
    const billNo = String(res?.billNo ?? res?.result?.billNo ?? res?.data?.billNo ?? '')
    if (!billNo) throw new Error('开单成功但未返回单据编号')
    flowBillNo.value = billNo
    applySaleStatusPayload(res)
    await loadSaleFlowState(billNo)
    isSaved.value = true
    swipeOpenIndex.value = -1
    uni.showToast({ title: '开单成功，等待仓库接单', icon: 'success' })
    await maybeAutoPrintSale(billNo)
  } catch (err: any) {
    flowError.value = err?.message || '开单失败，请重试'
    uni.showToast({ title: flowError.value, icon: 'none' })
  } finally {
    submitting.value = false
  }
}

/** 单个真实销售履约动作（加载/权限门/失败提示/重试由同一入口处理，重复点击被 submitting 拦截） */
async function runSaleFlowAction(key: SaleFlowActionKey): Promise<void> {
  if (submitting.value) return
  if (key === 'createSale') {
    await handoffToWarehouse()
    return
  }
  const billNo = flowBillNo.value
  if (!billNo) {
    uni.showToast({ title: '请先提交开单', icon: 'none' })
    return
  }
  const def = riskForAction('sale', key)
  if (!def) return
  if (!saleFlowGateAllowed(key)) {
    uni.showToast({ title: '当前账号没有该操作权限', icon: 'none' })
    return
  }
  if (key === 'completePicking' && !ensureTraceComplete()) return
  if (key === 'assignDelivery' && selectedDeliveryPersonId.value == null) {
    if (deliveryStaff.value.length === 0) void loadDeliveryStaff()
    uni.showToast({ title: '请选择配送员后再派单', icon: 'none' })
    return
  }
  if (def.requiresConfirm) {
    const ok = await confirmFlowRisk('sale', key)
    if (!ok) return
  }
  submitting.value = true
  flowError.value = ''
  flowLastAction.value = key
  try {
    let res: any = null
    if (key === 'receiveOrder') {
      res = await salesApi.receiveFulfillment(billNo)
    } else if (key === 'completePicking') {
      const groups = buildPickingTraceGroups(saleItems.map((it) => ({
        skuId: Number(it.skuId ?? it.productId),
        productId: it.productId,
        traceCodes: it.traceCodes || [],
      })))
      res = await salesApi.completePicking(billNo, groups.length ? groups : undefined)
    } else if (key === 'assignDelivery') {
      res = await salesApi.assignDelivery(billNo, selectedDeliveryPersonId.value as number)
    } else if (key === 'startDelivery') {
      res = await salesApi.startFulfillmentDelivery(billNo)
    } else if (key === 'completeDelivery') {
      res = await salesApi.completeFulfillmentDelivery(billNo)
    } else if (key === 'confirmReceipt') {
      const amount = flowUnreceivedAmount.value > 0 ? flowUnreceivedAmount.value : Number(docTotal.value || 0)
      if (amount <= 0) throw new Error('当前单据无可收金额')
      res = await salesApi.offlinePayment(billNo, amount, paymentMethod.value)
    }
    applySaleStatusPayload(res)
    await loadSaleFlowState(billNo)
    const idem = res && res.idempotent === true
    uni.showToast({ title: idem ? `${def.label}：已确认（幂等响应）` : `${def.label}成功`, icon: 'success' })
  } catch (err: any) {
    flowError.value = err?.message || `${def.label}失败，请重试`
    uni.showToast({ title: flowError.value, icon: 'none' })
  } finally {
    submitting.value = false
  }
}

function retrySaleFlow(): void {
  const key = flowLastAction.value
  if (!key) return
  if (key === 'createSale') {
    handoffToWarehouse()
  } else if (key === 'confirmReceipt' && flowLastAction.value === 'confirmReceipt') {
    void runSaleFlowAction(key)
  } else {
    void runSaleFlowAction(key)
  }
}

/** 采购开单（真实创建采购订单）：成功后读回真实订单状态 */
async function handoffPurchaseToReview(): Promise<void> {
  if (submitting.value) return
  if (!gatePurchaseOrder.value.enabled) {
    uni.showToast({ title: '当前账号没有采购开单权限', icon: 'none' })
    return
  }
  if (saleItems.length === 0) {
    uni.showToast({ title: '请先添加商品', icon: 'none' })
    return
  }
  if (selectedSupplierId.value == null) {
    uni.showToast({ title: '请选择供应商', icon: 'none' })
    return
  }
  if (!(await confirmFlowRisk('purchase', 'createOrder'))) return
  const supplier = supplierOptions.value.find((s) => s.id === selectedSupplierId.value)
  const storeId = selectedStoreId.value ?? storeOptions.value[0]?.id ?? 1
  submitting.value = true
  purchaseError.value = ''
  purchaseLastAction.value = 'createOrder'
  try {
    const res: any = await purchaseApi.createOrder({
      supplierId: selectedSupplierId.value,
      supplierName: supplier?.name || '',
      storeId,
      items: saleItems.map((item) => ({
        skuId: item.skuId ?? Number(item.productId),
        skuName: item.productName || '',
        boxQty: Number(item.boxQty || 0),
        bottleQty: Number(item.bottleQty || item.quantity || 0),
        inputUnit: item.unit,
        inputQty: Number(item.quantity || 0),
        unitPrice: Number(item.unitPrice ?? item.price ?? 0),
        taxRate: taxIncluded.value ? Number(taxRate.value || 0) / 100 : 0,
      })),
      remark: remark.value || '',
    } as any)
    const orderNo = String(res?.purchaseNo ?? res?.orderNo ?? res?.result?.purchaseNo ?? '')
    if (!orderNo) throw new Error('采购单创建成功但未返回单号')
    purchaseOrderNo.value = orderNo
    await loadPurchaseFlowState(orderNo)
    isSaved.value = true
    swipeOpenIndex.value = -1
    uni.showToast({ title: '采购单已创建，等待提交验收', icon: 'success' })
  } catch (err: any) {
    purchaseError.value = err?.message || '采购单创建失败，请重试'
    uni.showToast({ title: purchaseError.value, icon: 'none' })
  } finally {
    submitting.value = false
  }
}

/** 读取真实采购单并按剩余量生成入库明细；验收与入库共用同一口径。 */
async function remainingPurchaseInStockItems(orderNo: string) {
  const orderResp: any = await purchaseApi.getOrderByNo(orderNo)
  const realOrder: any = orderResp?.result ?? orderResp?.order ?? orderResp ?? {}
  const realItems = Array.isArray(realOrder?.items) ? realOrder.items : []
  const remainingRows = purchaseInStockRemainingFromRealDetail(realItems, 1)
  const map = new Map<number, { skuId: number; boxQty: number; bottleQty: number; inputQty: number; inputUnit?: string }>()
  for (const row of remainingRows) {
    const cur = map.get(row.skuId) || { skuId: row.skuId, boxQty: 0, bottleQty: 0, inputQty: 0, inputUnit: undefined }
    cur.boxQty += row.boxQty
    cur.bottleQty += row.bottleQty
    cur.inputQty += row.inputQty
    if (row.remainingBottleQty > 0) map.set(row.skuId, cur)
  }
  return Array.from(map.values())
}

function purchaseFlowGateAllowed(key: PurchaseFlowActionKey): boolean {
  if (key === 'approveOrder') {
    return gatePurchaseAcceptAndStock.value.enabled
  }
  if (key === 'inStock' || key === 'submitOrder' || key === 'createOrder') return gatePurchaseOrder.value.enabled
  return true
}

/** 采购真实动作：提交验收/确认验收（直接入库）；付款跳转到真实收付款页（关联原采购订单） */
async function runPurchaseFlowAction(key: PurchaseFlowActionKey): Promise<void> {
  if (submitting.value) return
  if (key === 'createOrder') {
    await handoffPurchaseToReview()
    return
  }
  const orderNo = purchaseOrderNo.value
  if (!orderNo) {
    uni.showToast({ title: '请先提交采购单', icon: 'none' })
    return
  }
  if (key === 'goPayment') {
    isSaved.value = true
    uni.navigateTo({ url: `${salesDocPath('pur_payment')}&source=${encodeURIComponent(orderNo)}` })
    return
  }
  const def = riskForAction('purchase', key)
  if (!def) return
  if (!purchaseFlowGateAllowed(key)) {
    uni.showToast({ title: '当前账号没有该操作权限', icon: 'none' })
    return
  }
  if (def.requiresConfirm) {
    const ok = await confirmFlowRisk('purchase', key)
    if (!ok) return
  }
  submitting.value = true
  purchaseError.value = ''
  purchaseLastAction.value = key
  try {
    if (key === 'submitOrder') {
      await purchaseApi.submitOrder(orderNo)
    } else if (key === 'approveOrder') {
      await purchaseApi.approveOrder(orderNo)
      // 验收和入库为同一操作人的连续动作：验收通过后立即按真实剩余量入库。
      // 若入库失败，回读真实 APPROVED 状态，后续只重试入库，不重复验收。
      try {
        const stockItems = await remainingPurchaseInStockItems(orderNo)
        if (stockItems.length === 0) {
          await loadPurchaseFlowState(orderNo, { silent: true }).catch(() => {})
          purchaseError.value = '该采购单无可入库明细（全部已入库），无需再次提交'
          uni.showToast({ title: purchaseError.value, icon: 'none' })
          return
        }
        await purchaseApi.inStockOrder(orderNo, { remark: remark.value || '', items: stockItems })
      } catch (stockErr: any) {
        await loadPurchaseFlowState(orderNo, { silent: true }).catch(() => {})
        purchaseError.value = `验收已完成，但入库失败：${stockErr?.message || '请稍后重试'}`
        uni.showToast({ title: purchaseError.value, icon: 'none' })
        return
      }
    } else if (key === 'inStock') {
      // R9：采购入库按真实明细计算 remaining = totalBottleQty - inStockedQty，仅提交 remaining；
      // remaining<=0 的 SKU 不提交，避免 PARTIAL 后再次入库造成重复入库/超收（门2复审新增硬阻断）。
      const stockItems = await remainingPurchaseInStockItems(orderNo)
      if (stockItems.length === 0) {
        purchaseError.value = '该采购单无可入库明细（全部已入库），无需再次提交'
        uni.showToast({ title: purchaseError.value, icon: 'none' })
        submitting.value = false
        return
      }
      await purchaseApi.inStockOrder(orderNo, { remark: remark.value || '', items: stockItems })
    }
    await loadPurchaseFlowState(orderNo)
    uni.showToast({ title: key === 'approveOrder' ? '验收并入库成功' : `${def.label}成功`, icon: 'success' })
  } catch (err: any) {
    purchaseError.value = err?.message || `${def.label}失败，请重试`
    uni.showToast({ title: purchaseError.value, icon: 'none' })
  } finally {
    submitting.value = false
  }
}

function retryPurchaseFlow(): void {
  const key = purchaseLastAction.value || nextPurchaseAction.value
  if (key) void runPurchaseFlowAction(key)
}

/** 保存（暂存草稿）：订单/进货走真实暂存接口，收款单仅前端标记 */
async function handleDraft() {
  // S3-230 入口权限门（兜底）：订单/进货的「保存」实际写 POST /api/store/hold-orders/（码 sale:create）。
  // 按钮已按门隐藏，这里再挡一层，覆盖直链/异常态（按钮被隐藏时不可达，但函数仍可被其它路径调用）。
  if ((docKey.value === 'sale_order' || docKey.value === 'pur_inbound') && !can('sale:create')) {
    uni.showToast({ title: '无权限暂存单据', icon: 'none' })
    return
  }
  if ((docKey.value === 'sale_order' || docKey.value === 'pur_inbound') && saleItems.length === 0) {
    uni.showToast({ title: '请先添加商品', icon: 'none' })
    return
  }
  try {
    if (docKey.value === 'sale_order' || docKey.value === 'pur_inbound') {
      const result = await storeApi.createHoldOrder({
        customerName: selectedCustomer.value?.name || '散户',
        customerMobile: selectedCustomer.value?.phone || '',
        amount: totalAmount.value,
        remark: remark.value || '移动端开单暂存',
        items: saleItems.map((item) => ({
          skuId: item.skuId ?? Number(item.productId || 0),
          skuName: item.productName || '',
          quantity: Number(item.quantity || 1),
          unitPrice: Number(item.price ?? item.unitPrice ?? 0),
          subtotalAmount: Number(item.total ?? item.subtotalAmount ?? 0),
        })),
      })
      uni.showToast({ title: `已暂存（${result.holdNo}）`, icon: 'success' })
    } else {
      uni.showToast({ title: '已暂存草稿', icon: 'success' })
    }
    isSaved.value = true
  } catch (err: any) {
    uni.showToast({ title: err?.message || '暂存失败，请重试', icon: 'none' })
  }
}

// ========== 提交载荷类型（严格对齐后端契约，杜绝 as any 掩盖字段错配） ==========
// 进货单：purchase-in-stock.service.ts#create 入参（snake_case）
interface CreatePurchaseInStockPayload {
  supplier_id: number
  supplier_name: string
  store_id: number
  remark?: string
  items: Array<{
    sku_id: number
    sku_name: string
    box_qty?: number
    bottle_qty?: number
    input_unit?: string
    input_qty?: number
    unit_price: number
    tax_rate?: number
  }>
}
// 收款单：receipt.controller.ts#createReceipt 入参
interface CreateReceiptPayload {
  customerId: number
  customerName?: string
  receiptType: string
  amount: number
  paymentMethod?: string
  receivedDate?: string
  remark?: string
}

// ========== 各单据提交 ==========
async function submitOrder() {
  if (saleItems.length === 0) { uni.showToast({ title: '请至少添加一个商品', icon: 'none' }); return }
  if (!(await confirmFlowRisk('sale', 'createSale'))) return
  const customer = selectedCustomer.value
  const payload = {
    customerId: customer?.id,
    customerName: customer?.name || '散客',
    customerMobile: customer?.phone || '',
    items: saleItems.map(saleSubmitItem),
    remark: remark.value || undefined,
  }
  // 断网时按原生底座离线队列入队（幂等键稳定、payload 脱敏），联网后串行 flush；不假成功
  if (typeof navigator !== 'undefined' && navigator.onLine === false) {
    if (queueOfflineFlowWrite('createSale', '/api/store/sale-bills', payload as unknown as Record<string, unknown>)) return
    return
  }
  submitting.value = true
  flowError.value = ''
  flowLastAction.value = 'createSale'
  try {
    const res: any = await salesApi.createSale(payload)
    const billNo = String(res?.billNo ?? res?.result?.billNo ?? res?.data?.billNo ?? '')
    if (billNo) {
      // 开单后立即读回真实单据状态，不用本地 ref 充当后端事实
      flowBillNo.value = billNo
      applySaleStatusPayload(res)
      try { await loadSaleFlowState(billNo, { silent: true }) } catch { /* 读回失败不掩盖开单成功，但状态保持未验证 */ }
    }
    uni.showToast({ title: '已转销售单', icon: 'success' })
    if (billNo) await maybeAutoPrintSale(billNo)
    setTimeout(() => uni.navigateBack(), 1500)
  } catch (err: any) {
    flowError.value = err?.message || '提交失败'
    uni.showToast({ title: flowError.value, icon: 'none' })
  } finally { submitting.value = false }
}

async function submitPurchaseIn(): Promise<void> {
  if (saleItems.length === 0) { uni.showToast({ title: '请至少添加一个商品', icon: 'none' }); throw new Error('empty') }
  if (selectedSupplierId.value == null) { uni.showToast({ title: '请选择供应商', icon: 'none' }); throw new Error('empty') }
  // 后端入库场所为 store_id（门店），无 warehouse 维度 —— 见 purchase-in-stock.service.ts#create
  if (selectedStoreId.value == null) { uni.showToast({ title: '请选择入库门店', icon: 'none' }); throw new Error('empty') }
  if (!(await confirmFlowRisk('purchase', 'createInStock'))) throw new Error('empty')
  const supplier = supplierOptions.value.find(s => s.id === selectedSupplierId.value)
  const store = storeOptions.value.find(s => s.id === selectedStoreId.value)
  // 严格按后端契约（snake_case）：supplier_id / store_id / items[].sku_id / box_qty / bottle_qty / unit_price
  const payload: CreatePurchaseInStockPayload = {
    supplier_id: selectedSupplierId.value,
    supplier_name: supplier?.name || '',
    store_id: selectedStoreId.value,
    remark: remark.value || '',
    items: saleItems.map(item => ({
      sku_id: item.skuId ?? Number(item.productId),
      sku_name: item.productName || '',
      box_qty: item.boxQty ?? 0,
      bottle_qty: item.bottleQty ?? item.quantity ?? 0,
      input_unit: item.unit,
      input_qty: Number(item.quantity || 0),
      unit_price: Number(item.unitPrice ?? item.price ?? 0),
    })),
  }
  await purchaseApi.createInStock(payload)
}

// ---------- 转单（原稿 convertDoc）：先真实创建当前单据，成功后切换到目标单据 ----------
function switchToDoc(main: 'sale' | 'purchase', sub: string, preserveBusinessData = false) {
  const snapshot = preserveBusinessData
    ? {
        items: JSON.parse(JSON.stringify(saleItems)) as SaleItem[],
        supplierId: selectedSupplierId.value,
        storeId: selectedStoreId.value,
        remark: remark.value,
        taxIncluded: taxIncluded.value,
        taxRate: taxRate.value,
        orderDate: orderDate.value,
        deliveryMethod: deliveryMethod.value,
      }
    : null
  docMain.value = main
  docSub.value = sub
  resetDoc()
  if (snapshot) {
    selectedSupplierId.value = snapshot.supplierId
    selectedStoreId.value = snapshot.storeId
    remark.value = snapshot.remark
    taxIncluded.value = snapshot.taxIncluded
    taxRate.value = snapshot.taxRate
    orderDate.value = snapshot.orderDate
    deliveryMethod.value = snapshot.deliveryMethod
    saleItems.splice(0, saleItems.length, ...snapshot.items)
  }
}
async function convertDoc(target: 'sale_receipt' | 'pur_inbound' | 'pur_payment') {
  const from = docKey.value
  if (saleItems.length === 0) { uni.showToast({ title: '请至少添加一个商品', icon: 'none' }); return }
  submitting.value = true
  try {
    if (from === 'sale_ticket' && target === 'sale_receipt') {
      // 销售单 → 收款单：真实创建销售单，成功后切到收款单并预选关联原单
      const customer = selectedCustomer.value
      const bill: any = await salesApi.createSale({
        customerId: customer?.id,
        customerName: customer?.name || '散客',
        customerMobile: customer?.phone || '',
        items: saleItems.map(saleSubmitItem),
        remark: remark.value || undefined,
      })
      const billNo = bill?.billNo ?? bill?.result?.billNo ?? ''
      if (billNo) await maybeAutoPrintSale(billNo)
      const staysInGroup = !props.groupDocs || props.groupDocs.includes('sale_receipt')
      if (staysInGroup) {
        switchToDoc('sale', '收款单')
        if (billNo) {
          await loadSourceBills()
          const hit = sourceBills.value.find(b => b.billNo === billNo)
          if (hit) {
            selectedSourceBill.value = hit.billNo
            receiptCustomerName.value = hit.customerName
            if (!receiptAmount.value) receiptAmount.value = hit.totalAmount
          }
        }
        uni.showToast({ title: '销售单已创建，已转收款单', icon: 'none' })
      } else {
        const source = billNo ? `&source=${encodeURIComponent(billNo)}` : ''
        uni.redirectTo({ url: `${salesDocPath('sale_receipt')}${source}` })
      }
    } else if (from === 'pur_order' && target === 'pur_inbound') {
      // 采购订单 → 入库单：真实创建采购订单，成功后切到采购入库
      const supplier = supplierOptions.value.find(s => s.id === selectedSupplierId.value)
      if (selectedSupplierId.value == null) { uni.showToast({ title: '请选择供应商', icon: 'none' }); return }
      await purchaseApi.createOrder({
        supplierId: selectedSupplierId.value,
        supplierName: supplier?.name || '',
        storeId: selectedStoreId.value ?? storeOptions.value[0]?.id ?? 1,
        items: saleItems.map(item => ({
          skuId: item.skuId ?? Number(item.productId),
          skuName: item.productName || '',
          boxQty: Number(item.boxQty || 0),
          bottleQty: Number(item.bottleQty || item.quantity || 0),
          inputUnit: item.unit,
          inputQty: Number(item.quantity || 0),
          unitPrice: Number(item.unitPrice ?? item.price ?? 0),
          taxRate: taxIncluded.value ? Number(taxRate.value || 0) / 100 : 0,
        })),
        remark: remark.value || '',
      } as any)
      switchToDoc('purchase', '采购入库', true)
      uni.showToast({ title: '采购订单已创建，已转入库单', icon: 'none' })
    } else if (from === 'pur_inbound' && target === 'pur_payment') {
      // 入库单 → 付款单：真实提交入库；跨分组时跳到收付款独立页
      await submitPurchaseIn()
      if (props.groupDocs && !props.groupDocs.includes('pur_payment')) {
        uni.redirectTo({ url: salesDocPath('pur_payment') })
      } else {
        switchToDoc('purchase', '付款单')
        uni.showToast({ title: '已确认入库，已转付款单', icon: 'none' })
      }
    }
  } catch (err: any) {
    if (err?.message !== 'empty') uni.showToast({ title: err?.message || '转单失败', icon: 'none' })
  } finally { submitting.value = false }
}

async function submitReceipt() {
  if (receiptCustomerId.value == null) { uni.showToast({ title: '请选择收款客户', icon: 'none' }); return }
  if (receiptAmount.value <= 0) { uni.showToast({ title: '请输入收款金额', icon: 'none' }); return }
  if (!(await confirmFlowRisk('sale', 'confirmReceipt'))) return
  submitting.value = true
  try {
    // 关联了真实销售单的收款：走同一张销售单的 offline-payment，收款状态真实读回（不另建第二张单）
    const sourceNo = selectedSourceBill.value || props.sourceBill || ''
    if (docKey.value === 'sale_receipt' && sourceNo) {
      const res: any = await salesApi.offlinePayment(
        sourceNo,
        receiptAmount.value,
        paymentMethod.value,
      )
      flowBillNo.value = sourceNo
      applySaleStatusPayload(res)
      try { await loadSaleFlowState(sourceNo, { silent: true }) } catch { /* 状态读回失败不掩盖已入账 */ }
      uni.showToast({ title: res?.idempotent ? '收款已确认（幂等响应）' : '已确认收款', icon: 'success' })
      setTimeout(() => uni.navigateBack(), 1500)
      return
    }
    // 严格按后端契约（receipt.controller.ts#createReceipt）：customerId / customerName / receiptType / amount / paymentMethod / receivedDate / remark
    const payload: CreateReceiptPayload = {
      customerId: receiptCustomerId.value,
      customerName: receiptCustomerName.value || '散客',
      receiptType: 'SALE', // 移动端开单收款默认 SALE，后端默认亦为 SALE
      amount: receiptAmount.value,
      paymentMethod: paymentMethod.value,
      receivedDate: orderDate.value,
      remark: remark.value || '',
    }
    await receiptApi.create(payload)
    uni.showToast({ title: '已确认收款', icon: 'success' })
    setTimeout(() => uni.navigateBack(), 1500)
  } catch (err: any) {
    uni.showToast({ title: err?.message || '收款失败', icon: 'none' })
  } finally { submitting.value = false }
}

// ---------- 付款单（POST /admin/payments-new，camelCase 契约） ----------
async function submitPayment() {
  if (selectedSupplierId.value == null) { uni.showToast({ title: '请选择供应商', icon: 'none' }); return }
  if (receiptAmount.value <= 0) { uni.showToast({ title: '请输入付款金额', icon: 'none' }); return }
  if (!(await confirmFlowRisk('purchase', 'createPayment'))) return
  submitting.value = true
  try {
    // 严格按后端契约（payment-new.controller.ts#createPayment）：supplierId / supplierName / paymentType / amount / paymentMethod / paidDate / remark
    const supplier = supplierOptions.value.find(s => s.id === selectedSupplierId.value)
    const res: any = await paymentNewApi.create({
      supplierId: selectedSupplierId.value,
      supplierName: supplier?.name || '',
      paymentType: 'PURCHASE', // 移动端开单付款默认 PURCHASE，后端默认亦为 PURCHASE
      amount: receiptAmount.value,
      paymentMethod: paymentMethod.value,
      paidDate: orderDate.value,
      remark: remark.value || '',
    })
    // 读回真实付款单（不把本地 Toast 当成付款成功事实）
    const payNo = String(res?.paymentNo ?? res?.result?.paymentNo ?? '')
    if (payNo) {
      purchasePaymentNo.value = payNo
      try {
        const detail: any = await paymentNewApi.getDetail(payNo)
        purchasePaymentStatus.value = String(detail?.status ?? detail?.data?.status ?? '')
      } catch { /* 付款单读回失败不推翻已生成的付款单 */ }
    }
    // R7：付款后对已核销采购订单做真实核销/结清（POST /api/admin/payments-new/:paymentNo/writeoff）。
    // 未核销前不得将付款标为已完成；后端无可核销应付记录时如实阻塞，不伪造已结清。
    try {
      const writeoffDocs = verifiedDocs.filter(d => d.checked && d.payableId != null && (d.unpaidAmount ?? 0) > 0)
      for (const d of writeoffDocs) {
        await paymentNewApi.writeoff({
          paymentNo: payNo,
          payableId: Number(d.payableId),
          writeoffAmount: Number(d.verifyAmount || d.amount || receiptAmount.value || 0),
        })
      }
      // 采购付款（pur_payment）场景：付款单已创建，但后端无 t_payable 记录/无 payableId 发现接口，前端无法真实核销。
      const isPurchasePayment = docKey.value === 'pur_payment' && !!String(purchaseOrderNo.value || '').trim()
      if (isPurchasePayment && writeoffDocs.length === 0) {
        purchaseError.value = '付款已创建，但采购应付单未生成（无 payableId），无法自动核销结清；需后端补齐采购订单→应付单链路'
        uni.showToast({ title: purchaseError.value, icon: 'none' })
        if (purchaseOrderNo.value) {
          try { await loadPurchaseFlowState(purchaseOrderNo.value, { silent: true }) } catch { /* 保留真实错误态 */ }
        }
        submitting.value = false
        return
      }
      // 核销后重读真实采购订单状态（付款后是否已结清、可否再次付款由真实状态决定）
      if (purchaseOrderNo.value) {
        try { await loadPurchaseFlowState(purchaseOrderNo.value, { silent: true }) } catch { /* 保留真实错误态 */ }
        try {
          const order: any = await purchaseApi.getOrderByNo(purchaseOrderNo.value)
          const o = order?.detail || order?.result || order || {}
          purchaseOrderStatus.value = String(o.status ?? o.orderStatus ?? o.order_status ?? '')
          purchaseWarehouseStatus.value = String(o.warehouseStatus ?? o.warehouse_status ?? '')
          const unpaid = Number(o.unpaidAmount ?? o.unpaid_amount ?? 0)
          if (unpaid <= 0) purchasePaymentStatus.value = 'PAID'
        } catch { /* 采购订单读回失败不掩盖已核销；保留原状态 */ }
      }
    } catch (writeoffErr: any) {
      // 核销接口缺失或失败：不伪造已结清，以真实未结清态继续（门2 R7 精确阻塞）
      purchaseError.value = `付款已生成但核销失败：${writeoffErr?.message || '核销接口不可用'}`
      uni.showToast({ title: purchaseError.value, icon: 'none' })
      submitting.value = false
      return
    }
    uni.showToast({ title: '已确认付款', icon: 'success' })
    setTimeout(() => uni.navigateBack(), 1500)
  } catch (err: any) {
    uni.showToast({ title: err?.message || '付款失败', icon: 'none' })
  } finally { submitting.value = false }
}

// ---------- 销售退货（POST /store/sale-returns，camelCase 契约） ----------
async function submitSaleReturn() {
  if (saleItems.length === 0) { uni.showToast({ title: '请至少添加一个商品', icon: 'none' }); return }
  if (selectedStoreId.value == null) { uni.showToast({ title: '请选择门店', icon: 'none' }); return }
  submitting.value = true
  try {
    const store = storeOptions.value.find(s => s.id === selectedStoreId.value)
    await saleReturnApi.create({
      sourceBillNo: selectedSourceBill.value || undefined,
      storeId: selectedStoreId.value,
      customerId: receiptCustomerId.value ?? undefined,
      customerName: receiptCustomerName.value || '散客',
      remark: remark.value || '',
      items: saleItems.map(item => ({
        skuId: item.skuId ?? Number(item.productId),
        skuName: item.productName || '',
        boxQty: item.boxQty ?? 0,
        bottleQty: item.bottleQty ?? item.quantity ?? 0,
        inputUnit: item.unit,
        inputQty: Number(item.quantity || 0),
        unitPrice: Number(item.unitPrice ?? item.price ?? 0),
      })),
    } as any)
    uni.showToast({ title: '已提交退货', icon: 'success' })
    setTimeout(() => uni.navigateBack(), 1500)
  } catch (err: any) {
    uni.showToast({ title: err?.message || '提交失败', icon: 'none' })
  } finally { submitting.value = false }
}

// ---------- 采购退货（POST /admin/purchase-returns，snake_case 契约） ----------
async function submitPurchaseReturn() {
  if (saleItems.length === 0) { uni.showToast({ title: '请至少添加一个商品', icon: 'none' }); return }
  if (selectedSupplierId.value == null) { uni.showToast({ title: '请选择供应商', icon: 'none' }); return }
  if (selectedStoreId.value == null) { uni.showToast({ title: '请选择门店', icon: 'none' }); return }
  submitting.value = true
  try {
    const supplier = supplierOptions.value.find(s => s.id === selectedSupplierId.value)
    await purchaseReturnApi.create({
      supplier_id: selectedSupplierId.value,
      supplier_name: supplier?.name || '',
      store_id: selectedStoreId.value,
      remark: remark.value || '',
      items: saleItems.map(item => ({
        sku_id: item.skuId ?? Number(item.productId),
        sku_name: item.productName || '',
        box_qty: item.boxQty ?? 0,
        bottle_qty: item.bottleQty ?? item.quantity ?? 0,
        input_unit: item.unit,
        input_qty: Number(item.quantity || 0),
        unit_price: Number(item.unitPrice ?? item.price ?? 0),
      })),
    } as any)
    uni.showToast({ title: '已提交退货', icon: 'success' })
    setTimeout(() => uni.navigateBack(), 1500)
  } catch (err: any) {
    uni.showToast({ title: err?.message || '提交失败', icon: 'none' })
  } finally { submitting.value = false }
}

// 底部按钮双状态机（原稿 renderActionBar）：已保存→「修改」入口，草稿→「保存」；转单需先保存
function bottomLabel(act: { label: string; variant: string }): string {
  if (act.variant === 'ghost' && act.label === '保存') return isSaved.value ? '修改' : '保存'
  return act.label
}

function onActionTap(act: DocAction) {
  // MOBILE-32F2：写按钮点击前门控——无权限 / 权限未取到一律不执行写请求（卡 §三.3「写请求为 0」）
  const wg = act.writeGate
  if (wg && !wg.value.enabled) {
    uni.showToast({ title: wg.value.hint, icon: 'none' })
    return
  }
  // 双状态机：已保存→「修改」入口 / 草稿→「保存」（原稿 editBtn：saved?startEdit():saveDoc）
  if (act.variant === 'ghost' && act.label === '保存') {
    if (isSaved.value) { startEdit(); return }
    flowStageManual.value = null
    act.handler()
    return
  }
  // 转单/提交即真实创建单据：转销售单(submitOrder)、转收款单/转入库单/转付款单(convertDoc)
  // 内部都会先创建当前单据再切换 —— 自动保存语义，不再拦截"请先保存再转单"
  act.handler()
}

// 修改（原稿 startEdit）：解除锁定，回到编辑态
function startEdit() {
  isSaved.value = false
  uni.showToast({ title: '已进入编辑', icon: 'none' })
}

// 编辑任何字段后回到草稿态（原稿 updateField → saved=false）
// 注意：必须放在所有被监听变量声明之后（否则 setup TDZ 报错导致整页渲染中断）
watch(
  [
    remark, selectedCustomer, deliveryMethod, orderDate, deliveryDate,
    discount, deposit, shipping, taxRate, taxIncluded,
    batchNo, expiryDate, invoiceStatus, returnReason, originalDoc,
    logisticsNo, prepaymentDeduct, paymentMethod, receiptAmount,
    selectedSupplierId, selectedStoreId, selectedSourceBill,
    saleItems,
  ],
  () => { isSaved.value = false },
  { deep: true },
)

function parseTraceCodes(raw: any): string[] {
  if (Array.isArray(raw)) return raw.map(String).filter(Boolean)
  if (typeof raw === 'string' && raw.trim()) {
    try {
      const parsed = JSON.parse(raw)
      return Array.isArray(parsed) ? parsed.map(String).filter(Boolean) : []
    } catch {
      return raw.split(',').map((v) => v.trim()).filter(Boolean)
    }
  }
  return []
}

async function loadSaleBillDetail(no: string) {
  try {
    const data: any = await salesApi.detail(no)
    selectedCustomer.value = data.customerName
      ? ({
          id: Number(data.customerId || 0),
          name: data.customerName,
          phone: data.customerMobile || '',
          type: data.customerType || data.saleType || 'RETAIL',
          typeLabel: '',
          debtAmount: 0,
          totalOrders: 0,
          totalAmount: 0,
        } as any)
      : null
    remark.value = data.remark || ''
    discount.value = Number(data.discountAmount || 0)
    shipping.value = 0
    saleItems.splice(0)
    for (const item of data.items || []) {
      const snapBaseQty = Number(item.baseQty ?? item.base_qty ?? item.totalBottleQty ?? item.total_bottle_qty ?? 0)
      const snapInputQty = item.inputQty ?? item.input_qty
      const snapInputUnit = String(item.inputUnit ?? item.input_unit ?? item.unit ?? '')
      const snapMainUnit = String(item.mainUnit ?? item.main_unit ?? item.unit ?? '')
      const qty = snapInputQty != null && Number.isFinite(Number(snapInputQty))
        ? Number(snapInputQty)
        : Number(item.quantity ?? snapBaseQty ?? item.bottleQty ?? 0)
      const unitPrice = Number(item.unitPrice || 0)
      const factorSnapshot = item.factorSnapshot != null || item.factor_snapshot != null ? Number(item.factorSnapshot ?? item.factor_snapshot) : undefined
      const mainFactor = item.mainFactor != null || item.main_factor != null ? Number(item.mainFactor ?? item.main_factor) : undefined
      saleItems.push({
        productId: Number(item.skuId || 0),
        skuId: Number(item.skuId || 0),
        productName: item.skuName || item.productName || '商品',
        price: Number(item.unitPrice || 0),
        quantity: qty,
        total: Number(item.subtotalAmount || 0),
        boxQty: Number(item.boxQty || 0),
        bottleQty: Number(item.bottleQty || 0),
        totalBottleQty: snapBaseQty || Number(item.bottleQty || 0),
        baseQty: snapBaseQty || Number(item.bottleQty || 0),
        inputUnit: snapInputUnit || undefined,
        inputQty: snapInputQty != null ? Number(snapInputQty) : undefined,
        factorSnapshot,
        mainUnit: snapMainUnit || undefined,
        mainFactor,
        units: parseDetailUnits(item, {
          inputUnit: snapInputUnit,
          inputQty: qty,
          factorSnapshot,
          mainUnit: snapMainUnit,
          mainFactor,
          unitPrice,
          baseQty: snapBaseQty,
        }),
        unitPrice,
        subtotalAmount: Number(item.subtotalAmount || 0),
        unit: snapInputUnit,
        baseUnit: snapMainUnit,
        specs: item.skuSpec || '',
        traceCodes: parseTraceCodes(item.traceCodes ?? item.trace_codes),
      })
    }
    // 后端暂未提供销售单修改接口：详情只读，不再读取/写入本机编辑快照
    await nextTick()
    isSaved.value = true
  } catch (err: any) {
    uni.showToast({ title: err?.message || '加载销售单失败', icon: 'none' })
  }
}

function detailNumber(...values: any[]): number {
  for (const value of values) {
    if (value !== null && value !== undefined && value !== '') return Number(value) || 0
  }
  return 0
}

function detailDate(...values: any[]): string {
  const raw = values.find((value) => value !== null && value !== undefined && value !== '')
  return raw ? String(raw).replace('T', ' ').slice(0, 10) : ''
}

function normalizeDetailItem(item: any): SaleItem {
  const snapshotBaseRaw = item.baseQty ?? item.base_qty
  const baseQty = snapshotBaseRaw != null && snapshotBaseRaw !== ''
    ? Number(snapshotBaseRaw) || 0
    : detailNumber(
        item.quantity,
        item.totalBottleQty,
        item.total_bottle_qty,
        item.bottleQty,
        item.bottle_qty,
      )
  const unitPrice = detailNumber(item.unitPrice, item.unit_price, item.price)
  const subtotal = detailNumber(
    item.subtotalAmount,
    item.subtotal_amount,
    item.subtotal,
    item.totalAmount,
    item.total_amount,
    unitPrice * baseQty,
  )
  const snapshotInputQty = item.inputQty ?? item.input_qty
  const snapshotInputUnit = String(item.inputUnit ?? item.input_unit ?? item.unit ?? '')
  const snapshotMainUnit = String(item.mainUnit ?? item.main_unit ?? item.unit ?? '')
  // 优先还原保存时的录入单位/录入数量；旧数据没有快照时才按金额÷主单位价兜底
  const mainQty = snapshotInputQty != null && snapshotInputQty !== ''
    ? Number(snapshotInputQty) || 0
    : (unitPrice > 0 && subtotal > 0 ? roundQuantity(subtotal / unitPrice) : baseQty)
  const traceCodes = parseTraceCodes(item.traceCodes ?? item.trace_codes)
  const factorSnapshot = item.factorSnapshot != null || item.factor_snapshot != null
    ? Number(item.factorSnapshot ?? item.factor_snapshot)
    : undefined
  const mainFactor = item.mainFactor != null || item.main_factor != null
    ? Number(item.mainFactor ?? item.main_factor)
    : undefined
  return {
    productId: detailNumber(item.skuId, item.sku_id, item.productId, item.product_id),
    skuId: detailNumber(item.skuId, item.sku_id, item.productId, item.product_id),
    productName: String(item.skuName ?? item.sku_name ?? item.productName ?? item.product_name ?? '商品'),
    price: unitPrice,
    quantity: mainQty,
    total: subtotal,
    boxQty: detailNumber(item.boxQty, item.box_qty),
    bottleQty: detailNumber(item.bottleQty, item.bottle_qty, baseQty),
    totalBottleQty: baseQty,
    baseQty,
    inputUnit: snapshotInputUnit || undefined,
    inputQty: snapshotInputQty != null && snapshotInputQty !== '' ? Number(snapshotInputQty) : undefined,
    factorSnapshot,
    mainUnit: snapshotMainUnit || undefined,
    mainFactor,
    units: parseDetailUnits(item, {
      inputUnit: snapshotInputUnit,
      inputQty: mainQty,
      factorSnapshot,
      mainUnit: snapshotMainUnit,
      mainFactor,
      unitPrice,
      baseQty,
    }),
    unitPrice,
    subtotalAmount: subtotal,
    unit: snapshotInputUnit,
    baseUnit: snapshotMainUnit,
    specs: String(item.skuSpec ?? item.sku_spec ?? ''),
    traceEnabled: item.traceEnabled !== undefined ? Number(item.traceEnabled) === 1 : traceCodes.length > 0,
    shelfLifeOn: item.shelfLifeOn !== undefined ? Number(item.shelfLifeOn) === 1 : false,
    batchOn: item.batchOn !== undefined ? Number(item.batchOn) === 1 : false,
    traceCodes,
  }
}

function applyDocumentDetail(data: any) {
  const customerName = String(data.customerName ?? data.customer_name ?? '')
  selectedCustomer.value = customerName
    ? ({
        id: detailNumber(data.customerId, data.customer_id),
        name: customerName,
        phone: String(data.customerMobile ?? data.customer_mobile ?? ''),
        type: String(data.customerType ?? data.customer_type ?? 'RETAIL'),
        typeLabel: '',
        debtAmount: 0,
        totalOrders: 0,
        totalAmount: 0,
      } as any)
    : null
  receiptCustomerName.value = customerName
  selectedSupplierId.value = detailNumber(data.supplierId, data.supplier_id) || null
  selectedStoreId.value = detailNumber(data.storeId, data.store_id) || null
  selectedSourceBill.value = String(
    data.sourceBillNo ?? data.source_bill_no ?? data.orderNo ?? data.order_no ??
    data.relatedOrderNo ?? data.related_order_no ??
    (Array.isArray(data.writeoffs) ? data.writeoffs[0]?.sourceNo : '') ?? ''
  )
  orderDate.value = detailDate(
    data.receivedDate, data.received_date,
    data.paidDate, data.paid_date,
    data.orderDate, data.order_date,
    data.createdDate, data.created_date,
    data.createTime, data.create_time,
    data.createdAt, data.created_at,
  ) || todayStr()
  deliveryDate.value = detailDate(data.expectedDate, data.expected_date)
  discount.value = detailNumber(data.discountAmount, data.discount_amount)
  deposit.value = detailNumber(data.depositAmount, data.deposit_amount)
  shipping.value = 0
  remark.value = String(data.remark ?? data.reason ?? data.return_reason ?? '')
  returnReason.value = String(data.reason ?? data.return_reason ?? '')
  const firstItem = Array.isArray(data.items) ? data.items[0] : null
  batchNo.value = String(firstItem?.batchNo ?? firstItem?.batch_no ?? data.batchNo ?? data.batch_no ?? '')
  expiryDate.value = detailDate(firstItem?.expiryDate, firstItem?.expiry_date, data.expiryDate, data.expiry_date)
  const rawStatus = String(data.status ?? data.orderStatus ?? data.order_status ?? '').toUpperCase()
  if (docKey.value === 'pur_order' || docKey.value === 'sale_order') {
    orderStatus.value = rawStatus === 'APPROVED' || rawStatus === 'COMPLETED' || rawStatus === 'CONFIRMED'
      ? 'confirmed'
      : 'pending'
  }
  taxIncluded.value = detailNumber(data.taxAmount, data.tax_amount) > 0
  receiptAmount.value = detailNumber(
    data.amount,
    data.receiptAmount,
    data.receipt_amount,
    data.refundAmount,
    data.refund_amount,
    data.payableAmount,
    data.payable_amount,
    data.totalAmount,
    data.total_amount,
  )
  paymentMethod.value = String(data.paymentMethod ?? data.payment_method ?? 'CASH')
  saleItems.splice(0)
  for (const item of data.items || []) saleItems.push(normalizeDetailItem(item))
  void nextTick(() => { isSaved.value = true })
}

async function loadDocumentDetail(no: string) {
  const type = docKey.value
  try {
    let data: any
    if (type === 'sale_ticket') {
      await loadSaleBillDetail(no)
      return
    }
    if (type === 'sale_order') data = await ordersApi.detail(no)
    else if (type === 'sale_return') data = await saleReturnApi.detail(no)
    else if (type === 'sale_receipt') data = await receiptApi.getByNo(no)
    else if (type === 'pur_order') data = await purchaseApi.getOrderByNo(no)
    else if (type === 'pur_inbound') data = await purchaseApi.getInStockByNo(no)
    else if (type === 'pur_return') data = await purchaseReturnApi.detail(no)
    else if (type === 'pur_payment') data = await paymentNewApi.getDetail(no)
    if (!data) throw new Error('单据不存在')
    applyDocumentDetail(data)
  } catch (err: any) {
    uni.showToast({ title: err?.message || '加载单据详情失败', icon: 'none' })
  }
}

async function savePurchaseOrderDetail() {
  if (!props.billNo) return
  if (!gatePurchaseOrderUpdate.value.enabled) {
    uni.showToast({ title: gatePurchaseOrderUpdate.value.hint || '当前账号没有修改采购订单权限', icon: 'none' })
    return
  }
  if (selectedSupplierId.value == null) {
    uni.showToast({ title: '请选择供应商', icon: 'none' })
    return
  }
  if (saleItems.length === 0) {
    uni.showToast({ title: '请至少保留一个商品', icon: 'none' })
    return
  }
  try {
    await purchaseApi.updateOrder(props.billNo, {
      supplierId: selectedSupplierId.value,
      supplierName: supplierLabel.value,
      expectedDate: deliveryDate.value || undefined,
      discountAmount: Number(discount.value || 0),
      remark: remark.value || undefined,
      items: saleItems.map(item => ({
        skuId: Number(item.skuId ?? item.productId),
        skuName: item.productName,
        boxQty: Number(item.boxQty || 0),
        bottleQty: Number(item.bottleQty || item.quantity || 0),
        inputUnit: item.unit,
        inputQty: Number(item.quantity || 0),
        unitPrice: Number(item.unitPrice ?? item.price ?? 0),
        taxRate: taxIncluded.value ? Number(taxRate.value || 0) / 100 : 0,
      })),
    })
    isSaved.value = true
    uni.showToast({ title: '已保存', icon: 'success' })
    await loadDocumentDetail(props.billNo)
  } catch (err: any) {
    uni.showToast({ title: err?.message || '保存失败', icon: 'none' })
  }
}

function confirmSaleOrder() {
  if (!gateOfflinePayment.value.enabled) {
    uni.showToast({ title: gateOfflinePayment.value.hint || '当前账号没有收款权限', icon: 'none' })
    return
  }
  if (!props.billNo) return
  const amount = Number(docTotal.value || 0)
  if (amount <= 0) {
    uni.showToast({ title: '无需收款', icon: 'none' })
    return
  }
  void (async () => {
    try {
      await salesApi.offlinePayment(props.billNo!, amount, 'CASH')
      uni.showToast({ title: '收款成功', icon: 'success' })
      setTimeout(() => uni.navigateBack(), 700)
    } catch (err: any) {
      uni.showToast({ title: err?.message || '收款失败', icon: 'none' })
    }
  })()
}

// 流程快照：只保存真实单据号指针与最近真实状态；恢复时必须重新读真实接口，快照不充当后端事实
watch([groupFlow, docKey, flowBillNo, purchaseOrderNo], () => {
  const g = groupFlow.value
  if (!g) return
  const state = resolveFlowStage({
    kind: g.kind,
    docKey: docKey.value,
    status: g.kind === 'sale' ? (flowBusinessStatus.value || undefined) : (purchaseOrderStatus.value || undefined),
    collectionStatus: g.kind === 'sale' ? (flowCollectionStatus.value || undefined) : undefined,
    fulfillmentStatus: g.kind === 'sale' ? (flowFulfillmentStatus.value || undefined) : undefined,
    warehouseStatus: g.kind === 'purchase' ? (purchaseWarehouseStatus.value || undefined) : undefined,
  })
  saveFlowSnapshot({
    kind: g.kind,
    docKey: docKey.value,
    billNo: g.kind === 'sale' ? (flowBillNo.value || props.billNo || '') : (purchaseOrderNo.value || props.billNo || ''),
    stage: state.stage,
    uiStage: g.stage,
  })
})

onMounted(() => {
  void loadBusinessSettings()
  // 刷新/重新进入恢复：只从真实接口读回单据状态；本地快照仅提供单据号指针，绝不提供阶段事实
  try {
    const snap = loadFlowSnapshot()
    const docs = props.groupDocs || []
    const snapBillNo = snap && snap.kind === docMain.value ? String(snap.billNo || '') : ''
    if (!props.sourceBill) {
      if (docs.includes('sale_order') || docs.includes('sale_ticket')) {
        const candidate = props.billNo || snapBillNo
        if (candidate) void loadSaleFlowState(candidate, { silent: true }).catch(() => { /* 读不到真实状态则按未开单处理 */ })
      } else if (docs.includes('pur_order') || docs.includes('pur_inbound')) {
        const candidate = props.billNo || snapBillNo
        if (candidate) void loadPurchaseFlowState(candidate, { silent: true }).catch(() => { /* 读不到真实状态则按未开单处理 */ })
      }
    }
  } catch { /* 快照异常按无真实状态处理 */ }
  // 断网恢复后串行 flush 离线队列（H5/App 均可用）
  if (typeof window !== 'undefined') window.addEventListener('online', onFlowOnline)
  // 独立单据页由 doc 属性固定类型，不再读取 URL 参数或允许切换
  if (!props.standalone) {
    // URL 直达单据类型（?doc=pur_inbound 等）：兼容旧入口
    try {
      const pages = getCurrentPages()
      const cur: any = pages[pages.length - 1]
      const opts = cur?.options || cur?.$page?.options || {}
      const target = DOC_MAP[String(opts.doc || '') as SalesDocKey]
      if (target) {
        docMain.value = target[0]
        docSub.value = target[1]
      }
    } catch {
      // ?doc= 直达参数解析失败原先完全静默，页面会停在默认单据而用户不知情；
      // 这里保留「回落默认单据」的行为，但把后果告诉用户。
      uni.showToast({ title: '未识别到单据类型，已为你打开默认单据', icon: 'none' })
    }
  }
  loadSourceBills().then(() => {
    if (!props.sourceBill) return
    return hydrateSourceBill(props.sourceBill)
  })
  loadStores()
  ensurePurchaseData()
  // #ifdef H5
  // 键盘聚焦时隐藏底部操作栏，避免被输入法顶起遮挡（原稿 focusin/focusout）
  document.addEventListener('focusin', onDocFocus)
  document.addEventListener('focusout', onDocFocus)
  // #endif
  if (props.detailMode && props.billNo) loadDocumentDetail(props.billNo)
})

// #ifdef H5
// 修复内存泄漏：页面卸载时解绑全局监听，否则监听与闭包持有的组件实例无法回收，
// 且离开本页后任意输入框聚焦仍会误触发底部操作栏隐藏逻辑
onUnmounted(() => {
  document.removeEventListener('focusin', onDocFocus)
  document.removeEventListener('focusout', onDocFocus)
})
// #endif

// 退出保护：停止连续扫码会话（不把未结束的扫码残留到其他页面）
onUnmounted(() => {
  try { stopContinuousScanSession() } catch { /* ignore */ }
  if (typeof window !== 'undefined') window.removeEventListener('online', onFlowOnline)
})

// 输入框聚焦态（H5 键盘遮挡处理）
const keyboardHideBar = ref(false)
function onDocFocus(e: FocusEvent) {
  if (e.type === 'focusout') {
    keyboardHideBar.value = false
    return
  }
  const t = e.target as HTMLElement | null
  keyboardHideBar.value = !!(t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA'))
}
</script>

<style lang="scss" scoped>
/* ===== 动效体系（原稿：统一曲线与时长；转场只动 transform/opacity，走 GPU 合成） ===== */
.create-sale-page {
  --ease-out: cubic-bezier(0.22, 0.61, 0.36, 1);
  --ease-in: cubic-bezier(0.55, 0.06, 0.68, 0.19);
  --ease-io: cubic-bezier(0.4, 0, 0.2, 1);
  --ease-page: cubic-bezier(0.32, 0.72, 0, 1);
  --dur-1: 140ms;
  --dur-2: 220ms;
  --dur-3: 320ms;
  --dur-4: 380ms;

  min-height: 100vh;
  background: transparent;
  display: flex;
  flex-direction: column;
}

/* 单据切换入场（原稿 switch-anim / fadeUp） */
.sale-form {
  animation: zxFadeUp var(--dur-3) var(--ease-out) both;
}


/* 顶部栏（原稿 pg-hd：与全局 page-header 组件同高——bar 88rpx、左右 32rpx、白底带阴影）
   sticky：H5 页面为整文档滚动，sticky 保证标题栏不随表单内容滚出视口（与 page-header 组件一致） */
.page-hd {
  display: flex;
  align-items: center;
  gap: 24rpx;
  height: calc(88rpx + var(--safe-top));
  padding: var(--safe-top) 32rpx 0;
  background: $uni-bg-color;
  box-shadow: 0 2rpx 8rpx $zx-black-40;
  position: sticky;
  top: 0;
  z-index: 5;
  flex-shrink: 0;
}

.hd-title {
  font-size: $zx-font-title;
  font-weight: 700;
  color: $uni-text-color;
  flex: 1;
  letter-spacing: -0.6rpx;
}

/* 草稿/已保存徽标（原稿 hd-status：前置圆点胶囊，draft 橙 / saved 绿） */
.hd-status {
  display: inline-flex;
  align-items: center;
  gap: 10rpx;
  padding: 6rpx 20rpx;
  border-radius: 999rpx;
  flex-shrink: 0;
}

.hd-status::before {
  content: '';
  width: 12rpx;
  height: 12rpx;
  border-radius: 50%;
  background: currentColor;
}

.hd-status-text {
  font-size: $zx-font-caption;
  font-weight: 600;
}

.hd-status--draft {
  background: $zx-badge-draft-bg;
  color: $zx-badge-draft-strong;
}

.hd-status--saved {
  background: $zx-badge-success-bg;
  color: $zx-badge-success-strong;
}

/* 原稿 hd-ico：右侧竖向三点 */
.qo-menu-trigger {
  width: 68rpx;
  height: 68rpx;
  border-radius: 50%;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 6rpx;
  flex-shrink: 0;
}

.qo-menu-trigger:active {
  background: $zx-black-50;
}

.qo-menu-dot {
  width: 8rpx;
  height: 8rpx;
  border-radius: 50%;
  background: $uni-gray-600;
}

/* 真实流程状态条 / 失败重试（状态来自真实接口读回） */
.flow-status {
  margin: 12rpx 24rpx 0;
  padding: 14rpx 18rpx;
  background: $zx-badge-success-bg;
  border-radius: 16rpx;
  display: flex;
  flex-direction: column;
  gap: 6rpx;
}
.flow-status-text {
  font-size: 22rpx;
  line-height: 1.35;
  color: $zx-badge-success-strong;
  word-break: break-all;
}
.flow-status-hint {
  font-size: 20rpx;
  line-height: 1.3;
  color: $uni-gray-500;
}
.flow-error {
  margin: 12rpx 24rpx 0;
  padding: 14rpx 18rpx;
  background: $zx-badge-danger-bg;
  border-radius: 16rpx;
  display: flex;
  align-items: center;
  gap: 16rpx;
}
.flow-error-text {
  flex: 1;
  min-width: 0;
  font-size: 22rpx;
  line-height: 1.35;
  color: $zx-badge-danger-strong;
  word-break: break-all;
}
.flow-retry {
  flex-shrink: 0;
  padding: 8rpx 20rpx;
  border-radius: 999rpx;
  background: $zx-badge-danger-strong;
  color: $uni-text-color-inverse;
  font-size: 22rpx;
  line-height: 1.2;
}

/* 单据类型分段导航（原稿 qo-nav：无外层容器，白色段落直接描边） */
/* 单据类型双层 tab（原稿 top-tabs/sub-tabs：两条白底分隔条，紧贴顶栏） */
.doc-nav {
  margin: 0;
  display: flex;
  flex-direction: column;
}

.doc-nav-main,
.doc-nav-sub {
  display: flex;
  justify-content: center;
  gap: 16rpx;
  padding: 12rpx 24rpx;
  background: $uni-bg-color;
}

.doc-nav-main {
  border-bottom: 1rpx solid $zx-black-40;
}

.doc-nav-sub {
  border-bottom: 1rpx solid $zx-black-50;
}

/* 四步合成一张卡片：当前步骤放大，步骤之间用箭头串联 */
.doc-flow {
  display: flex;
  align-items: center;
  margin: 16rpx 28rpx 0;
  padding: 10rpx;
  background: $uni-bg-color;
  border: 1rpx solid $zx-black-40;
  border-radius: 26rpx;
  box-shadow: 0 4rpx 16rpx $zx-black-70, 0 2rpx 8rpx $zx-black-50;
}
.doc-flow-card {
  position: relative;
  flex: 1;
  min-width: 0;
  height: 74rpx;
  padding: 0 4rpx;
  border-radius: 20rpx;
  background: transparent;
  display: flex;
  align-items: center;
  justify-content: center;
  box-sizing: border-box;
  transition: flex 280ms cubic-bezier(.22, 1, .36, 1), height 280ms cubic-bezier(.22, 1, .36, 1), background 240ms ease, box-shadow 240ms ease, transform 240ms ease;
}
.doc-flow-card:active {
  transform: scale(0.97);
}
.doc-flow-card--done {
  background: $zx-badge-success-bg;
}
.doc-flow-card--current {
  flex: 1.65;
  height: 96rpx;
  background: $uni-gradient-blue;
  box-shadow: 0 10rpx 24rpx $zx-primary-250;
  z-index: 1;
}
.doc-flow-card--current:active {
  transform: scale(0.98);
}
.doc-flow-card-body {
  min-width: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 6rpx;
}
.doc-flow-card-top {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 6rpx;
  line-height: 1;
}
.doc-flow-index {
  width: 24rpx;
  height: 24rpx;
  border-radius: 50%;
  border: 2rpx solid $uni-gray-300;
  color: $uni-gray-500;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  box-sizing: border-box;
}
.doc-flow-index--done {
  border-color: $zx-badge-success-strong;
  background: $zx-badge-success-strong;
  color: #fff;
}
.doc-flow-index--current {
  width: 28rpx;
  height: 28rpx;
  border-color: rgba(255, 255, 255, 0.75);
  background: rgba(255, 255, 255, 0.18);
  color: #fff;
}
.doc-flow-index-text {
  font-size: 20rpx;
  line-height: 1;
  font-weight: 600;
}
.doc-flow-state {
  font-size: 20rpx;
  line-height: 1;
  font-weight: 500;
  color: $uni-gray-400;
}
.doc-flow-card--current .doc-flow-state {
  color: rgba(255, 255, 255, 0.88);
  font-weight: 600;
}
.doc-flow-state--done {
  color: $zx-badge-success-strong;
}
.doc-flow-card-label {
  max-width: 100%;
  font-size: 22rpx;
  line-height: 1.2;
  color: $uni-gray-500;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.doc-flow-card--done .doc-flow-card-label {
  color: $zx-badge-success-strong;
}
.doc-flow-card--current .doc-flow-card-label {
  font-size: 26rpx;
  font-weight: 600;
  color: #fff;
}
.doc-flow-check {
  --zx-check-x: 0em;
  --zx-check-y: -0.177em;
  font-size: $zx-font-micro;
  line-height: 1;
  color: #fff;
  font-weight: $zx-info-weight;
}
.doc-flow-arrow {
  width: 28rpx;
  height: 24rpx;
  flex-shrink: 0;
  position: relative;
  color: $uni-gray-300;
}
.doc-flow-arrow::before {
  content: '';
  position: absolute;
  left: 2rpx;
  top: 50%;
  width: 15rpx;
  height: 3rpx;
  border-radius: 2rpx;
  background: currentColor;
  transform: translateY(-50%);
}
.doc-flow-arrow::after {
  content: '';
  position: absolute;
  right: 4rpx;
  top: 50%;
  width: 9rpx;
  height: 9rpx;
  border-top: 3rpx solid currentColor;
  border-right: 3rpx solid currentColor;
  border-radius: 1rpx;
  transform: translateY(-50%) rotate(45deg);
}
.doc-flow-arrow--done {
  color: $zx-badge-success-strong;
}

/* 主段 tab（原稿 top-tab：12rpx 上下内距，矮款，居中限宽） */
.doc-seg {
  flex: 1;
  max-width: 360rpx;
  text-align: center;
  padding: 12rpx 0;
  font-size: $zx-font-body;
  font-weight: 500;
  color: $uni-gray-400;
  background: $uni-gray-50;
  border: 1rpx solid transparent;
  border-radius: 24rpx;
  transition: all 0.2s ease;
}

.doc-seg--active {
  background: $uni-color-primary;
  border-color: $uni-color-primary;
  color: $uni-text-color-inverse;
  font-weight: 700;
  box-shadow: 0 8rpx 24rpx $zx-primary-250;
}

/* 子段（原稿 sub-tab：12rpx 上下内距，不限宽） */
.doc-nav-sub .doc-seg {
  max-width: none;
}

.doc-seg--sub {
  padding: 12rpx 8rpx;
  font-size: $zx-font-caption;
  font-weight: 400;
  color: $uni-gray-500;
}

.doc-seg--sub-active {
  background: $uni-color-primary-soft;
  border-color: $zx-primary-150;
  color: $uni-color-primary;
  font-weight: 600;
}

.sale-form-scroll {
  flex: 1;
}

.sale-form {
  padding-bottom: 160rpx;
}

/* 已保存/流转只读锁定态：滚动容器保持可滚动，仅表单项不可交互 */
.sale-form--locked {
  opacity: 1;
}
.sale-form--locked .form-section {
  pointer-events: none;
}

/* 保存态隐藏一切输入态控件，只保留业务数据 */
.sale-form--locked .qty-btn,
.sale-form--locked .add-prod-row,
.sale-form--locked .logi-scan,
.sale-form--locked .fr-arrow,
.sale-form--locked .qc-chev {
  display: none;
}

/* 仓库拣货阶段：单据字段锁定，但保留追溯码录入/扫码/删除入口 */
.sale-form--locked .trace-input,
.sale-form--locked .trace-scan,
.sale-form--locked .trace-x {
  display: none;
}
.sale-form--picking .prod-trace {
  pointer-events: auto;
}
.sale-form--picking .trace-input {
  display: block;
}
.sale-form--picking .trace-scan {
  display: flex;
}
.sale-form--picking .trace-x {
  display: inline;
}

.sale-form--locked .toggle-switch {
  display: none;
}

.sale-form--locked .tax-toggle {
  background: transparent;
  padding: 0;
}
/* 保存态不显示输入外框；修改态恢复 */
.sale-form--locked .sf-input,
.sale-form--locked .price-input,
.sale-form--locked .qty-ctrl,
.sale-form--locked .qty-input,
.sale-form--locked .remark-input,
.sale-form--locked .verify-input,
.sale-form--locked .tax-rate-input,
.sale-form--locked .discount-input {
  border: none;
  background: transparent;
  box-shadow: none;
}

/* 金额符号（收款金额行 ¥） */
.price-unit {
  font-size: $zx-font-body;
  color: $uni-color-primary;
  font-weight: 700;
}

/* 表单卡（原稿 card：白底 r3 32rpx margin 0 28 24 sh2） */
.form-section {
  background: $uni-bg-color;
  border-radius: 32rpx;
  padding: 32rpx;
  margin: 0 28rpx 24rpx;
  box-shadow: 0 4rpx 16rpx $zx-black-70, 0 2rpx 8rpx $zx-black-50;
  border: 1rpx solid $zx-black-30;
}

/* 卡片标题（原稿 card-title：28rpx 600 + 右侧徽标） */
.card-title {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
  margin-bottom: 24rpx;
  display: flex;
  align-items: center;
  justify-content: space-between;
  letter-spacing: -0.4rpx;
}

.ct-badge {
  font-size: $zx-font-caption;
  color: $uni-color-primary;
  background: $uni-color-primary-soft;
  padding: 4rpx 16rpx;
  border-radius: 999rpx;
  font-weight: 500;
}

.section-title {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-700;
  margin-bottom: $uni-spacing-sm;
  display: flex;
  justify-content: space-between;
  align-items: center;
}

/* ---------- 当前门店（原稿 store-card：蓝渐变卡） ---------- */
.store-card {
  background: $uni-gradient-blue;
  border-radius: 32rpx;
  padding: 32rpx;
  margin: 24rpx 28rpx 24rpx;
  display: block;
  position: relative;
  overflow: hidden;
  box-shadow: 0 12rpx 36rpx $zx-primary-220;
}

.store-card::before {
  content: '';
  position: absolute;
  right: -68rpx;
  top: -68rpx;
  width: 260rpx;
  height: 260rpx;
  background: radial-gradient(circle, $zx-white-200, transparent 70%);
  border-radius: 50%;
}

.sc-main {
  display: flex;
  align-items: center;
  gap: 24rpx;
  position: relative;
  z-index: 1;
}

.sc-ico {
  width: $zx-icon-box;
  height: $zx-icon-box;
  border-radius: $zx-icon-radius;
  background: $zx-white-200;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.sc-ico-img {
  width: $zx-icon-inner;
  height: $zx-icon-inner;
}

.sc-body {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: row;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
}

.sc-label {
  flex-shrink: 0;
  font-size: $zx-info-label-font;
  font-weight: $zx-info-weight;
  opacity: 0.8;
  color: $uni-gray-0;
}

.sc-name {
  flex: 1;
  min-width: 0;
  font-size: $zx-info-name-font;
  font-weight: $zx-info-weight;
  color: $uni-gray-0;
  text-align: right;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.sc-arrow {
  font-size: $zx-font-subtitle;
  color: $zx-white-700;
  line-height: 1;
}

/* ---------- 客户/配送/日期（原稿 form-row 图标行） ---------- */
.form-row {
  position: relative;
  display: flex;
  align-items: center;
  padding: 22rpx 0;
  gap: 24rpx;
  border-bottom: 1rpx solid $uni-gray-100;
}

/* 透明 picker 覆盖层：触发系统选择器且不影响行内布局 */
.form-row-picker {
  position: absolute;
  inset: 0;
  z-index: 2;
}

.form-row-cover {
  width: 100%;
  height: 100%;
}

.form-row:last-child {
  border-bottom: none;
}

.fr-ico {
  width: $zx-icon-box;
  height: $zx-icon-box;
  border-radius: $zx-icon-radius;
  background: $uni-color-primary-soft;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.fr-ico-img {
  width: $zx-icon-inner;
  height: $zx-icon-inner;
}

.fr-body {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: row;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
}

.fr-label {
  flex-shrink: 0;
  font-size: $zx-info-label-font;
  font-weight: $zx-info-weight;
  color: $uni-gray-400;
}

.fr-value {
  flex: 1;
  min-width: 0;
  text-align: right;
  font-size: $zx-info-name-font;
  font-weight: $zx-info-weight;
  color: $uni-text-color;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.fr-value--placeholder {
  color: $uni-gray-300;
  font-weight: $zx-info-weight;
}

.fr-value--date {
  font-weight: $zx-info-weight;
}

.fr-arrow {
  color: $uni-gray-300;
  font-size: $zx-font-subtitle;
  line-height: 1;
  flex-shrink: 0;
}
.dropdown-arrow {
  transition: transform 0.2s;
}
.dropdown-arrow--open {
  transform: rotate(90deg);
}
.inline-select-menu {
  position: absolute;
  top: calc(100% - 1rpx);
  left: 0;
  right: 0;
  z-index: 20;
  overflow: hidden;
  background: $uni-bg-color;
  border: 1rpx solid $uni-border-color;
  border-radius: 16rpx;
  box-shadow: 0 12rpx 32rpx $zx-black-150;
}
.inline-select-option {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 22rpx 24rpx;
  border-bottom: 1rpx solid $uni-gray-100;
  color: $uni-gray-700;
  font-size: $zx-font-body;
}
.inline-select-option:last-child {
  border-bottom: none;
}
.inline-select-option--active {
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
  font-weight: 600;
}
.inline-select-check {
  color: $uni-color-primary;
}

/* 收款单等表单 picker 行（保留灰底格子样式） */
.qc-cell {
  display: flex;
  flex-direction: column;
  gap: 8rpx;
  background: $uni-bg-color-page;
  border-radius: 16rpx;
  padding: 16rpx 24rpx;
}

.qc-val {
  text-align: right;
  font-size: $zx-info-name-font;
  font-weight: $zx-info-weight;
  color: $uni-text-color;
}

.qc-chev {
  display: inline-block;
  margin-left: 8rpx;
  font-size: $zx-info-label-font;
  line-height: 1;
  vertical-align: middle;
  color: $uni-gray-400;
}

/* ---------- 商品明细（原稿 prod-item：彩色首字 + 单价行 + 胶囊数量） ---------- */
.prod-item {
  display: flex;
  align-items: center;
  gap: 20rpx;
  padding: 28rpx 0;
  border-bottom: 1rpx solid $uni-gray-100;
  position: relative;
  overflow: hidden;
}

.prod-item:last-of-type {
  border-bottom: none;
}

.swipe-hint {
  position: absolute;
  right: -4rpx;
  top: 0;
  bottom: 0;
  width: 140rpx;
  background: $uni-color-error;
  display: flex;
  align-items: center;
  justify-content: center;
  color: $uni-gray-0;
  font-size: $zx-font-caption;
  font-weight: 600;
  transform: translateX(calc(100% + 4rpx));
  opacity: 0;
  visibility: hidden;
  transition: transform 0.25s ease, opacity 0.2s ease, visibility 0.2s ease;
  z-index: 0;
}

.prod-item--swiped .swipe-hint {
  transform: translateX(0);
  opacity: 1;
  visibility: visible;
}

.prod-item-content {
  display: flex;
  flex-direction: column;
  flex: 1;
  min-width: 0;
  width: 100%;
  overflow: hidden;
  position: relative;
  z-index: 1;
  background: $uni-bg-color;
  transition: transform 0.25s ease;
}

.prod-item--swiped .prod-item-content {
  transform: translateX(-140rpx);
}

.prod-main {
  display: flex;
  align-items: center;
  gap: 20rpx;
  width: 100%;
}

.prod-thumb-col {
  width: 104rpx;
  flex-shrink: 0;
  display: flex;
  align-items: center;
  justify-content: center;
}

.prod-thumb {
  width: 88rpx;
  height: 88rpx;
  border-radius: 16rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.pt-letter {
  font-size: $zx-font-subtitle;
  font-weight: $zx-info-weight;
}

.prod-body {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 18rpx;
}

.prod-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  width: 100%;
}

.prod-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 4rpx;
}

.prod-name {
  font-size: $zx-info-name-font;
  font-weight: $zx-info-weight;
  color: $uni-text-color;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.prod-spec {
  font-size: $zx-info-label-font;
  font-weight: $zx-info-weight;
  color: $uni-gray-400;
}

/* 行小计只强调金额，不把商品信息整块加粗 */
.prod-sum {
  font-size: $zx-card-value-font;
  font-weight: $zx-info-weight;
  font-family: 'SF Mono', 'Fira Code', monospace;
  color: $uni-color-primary;
  letter-spacing: -0.6rpx;
  flex-shrink: 0;
  line-height: 1.1;
  white-space: nowrap;
}

.prod-sum--red {
  color: $uni-color-error;
}

.prod-bottom {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8rpx;
  width: 100%;
}

/* 数量胶囊 + 单位胶囊成组靠右，间距收紧 */
.prod-qty-group {
  display: flex;
  align-items: center;
  gap: 14rpx;
  margin-left: auto;
  flex-shrink: 0;
}

.qty-read {
  font-size: $zx-info-name-font;
  font-weight: $zx-info-weight;
  color: $uni-text-color;
  flex-shrink: 0;
  white-space: nowrap;
}


.sale-form--locked .prod-bottom {
  border: none;
}
.sale-form--locked .prod-bottom .price-input,
.sale-form--locked .prod-bottom .qty-btn,
.sale-form--locked .prod-bottom .qty-input {
  pointer-events: none;
}
.prod-unit {
  display: flex;
  align-items: center;
  gap: 6rpx;
  flex-shrink: 0;
}

.pu-label {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  flex-shrink: 0;
}

.pu-unit {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  flex-shrink: 0;
  white-space: nowrap;
}

/* 单价输入（原稿 price-input：70px 右对齐 mono） */
.price-input {
  width: 112rpx;
  height: 60rpx;
  border: 1rpx solid $uni-border-color;
  border-radius: 16rpx;
  text-align: right;
  padding: 0 10rpx;
  font-size: $zx-font-body;
  font-family: 'SF Mono', 'Fira Code', monospace;
  font-weight: 600;
  color: $uni-text-color;
  box-sizing: border-box;
}

/* 单位胶囊（只展示当前单位，点击在瓶/箱间切换并带胶囊弹跳过渡） */
.unit-capsule {
  --unit-accent: #6366f1;
  position: relative;
  width: 54rpx;
  height: 54rpx;
  padding: 0;
  border-radius: 50%;
  background: linear-gradient(135deg, #eef2ff 0%, #e0e7ff 100%);
  border: 1rpx solid rgba(79, 70, 229, 0.22);
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  overflow: visible;
  box-shadow: inset 0 1rpx 0 rgba(255, 255, 255, 0.8), 0 2rpx 6rpx rgba(79, 70, 229, 0.1);
  transition: background 0.24s ease, border-color 0.24s ease, transform 0.16s ease, box-shadow 0.24s ease;
}
.unit-capsule--box {
  --unit-accent: #2563eb;
  background: linear-gradient(135deg, #e0f2fe 0%, #ede9fe 100%);
  border-color: rgba(37, 99, 235, 0.28);
  box-shadow: inset 0 1rpx 0 rgba(255, 255, 255, 0.8), 0 3rpx 8rpx rgba(37, 99, 235, 0.14);
}
/* 淡淡一圈 + 两个带尾巴的小箭头沿圆周互相追逐旋转 */
.unit-orbit {
  position: absolute;
  inset: -6rpx;
  border-radius: 50%;
  border: 1rpx solid rgba(99, 102, 241, 0.16);
  pointer-events: none;
  opacity: 0.7;
  animation: unitOrbitSpin 3s linear infinite;
}
.unit-capsule--box .unit-orbit {
  border-color: rgba(37, 99, 235, 0.18);
}
.unit-orbit--b {
  animation-delay: -1.5s;
}
/* 箭头尾巴 */
.unit-orbit::before {
  content: '';
  position: absolute;
  top: -1rpx;
  right: 50%;
  width: 7rpx;
  height: 1.5rpx;
  border-radius: 2rpx;
  background: var(--unit-accent);
  opacity: 0.65;
}
/* 小箭头（实心三角，带尾巴） */
.unit-orbit::after {
  content: '';
  position: absolute;
  top: -2rpx;
  left: 50%;
  width: 0;
  height: 0;
  border-top: 2rpx solid transparent;
  border-bottom: 2rpx solid transparent;
  border-left: 4rpx solid var(--unit-accent);
  opacity: 0.75;
}
@keyframes unitOrbitSpin {
  from {
    transform: rotate(0deg);
  }
  to {
    transform: rotate(360deg);
  }
}
.unit-capsule:active {
  transform: scale(0.9);
  box-shadow: none;
}
.unit-capsule--disabled {
  opacity: 0.45;
  pointer-events: none;
}
.unit-capsule--static {
  opacity: 1;
  pointer-events: none;
}
.unit-capsule-text {
  position: relative;
  z-index: 1;
  font-size: 22rpx;
  font-weight: 600;
  color: $uni-color-primary;
  line-height: 1;
  animation: unitCapsulePop 260ms cubic-bezier(0.34, 1.56, 0.64, 1) both;
}
@keyframes unitCapsulePop {
  0% {
    opacity: 0;
    transform: translateY(70%) scale(0.7);
  }
  60% {
    opacity: 1;
  }
  100% {
    opacity: 1;
    transform: translateY(0) scale(1);
  }
}

/* 数量胶囊（原稿 qty-ctrl：一体边框圆角 −/数量/+） */
.qty-ctrl {
  display: flex;
  align-items: center;
  border: 1rpx solid $uni-border-color;
  border-radius: 999rpx;
  overflow: hidden;
  flex-shrink: 0;
}

.qty-btn {
  width: 52rpx;
  height: 52rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-subtitle;
  color: $uni-gray-600;
  line-height: 1;
}

.qty-btn:active {
  background: $zx-black-50;
}

.qty-btn--disabled {
  opacity: 0.35;
}

.qty-input {
  width: 64rpx;
  height: 52rpx;
  text-align: center;
  font-size: $zx-font-body;
  font-weight: 700;
  font-family: 'SF Mono', 'Fira Code', monospace;
  color: $uni-text-color;
  border-left: 1rpx solid $uni-border-color;
  border-right: 1rpx solid $uni-border-color;
  background: transparent;
  box-sizing: border-box;
}

/* ---------- 追溯码（原稿 prod-trace：灰底行 + 蓝色胶囊 chips + 扫码） ---------- */
.prod-trace {
  width: 100%;
  box-sizing: border-box;
  overflow: hidden;
  display: flex;
  flex-direction: column;
  align-items: stretch;
  gap: 12rpx;
  margin-top: 18rpx;
  padding: 16rpx 20rpx;
  background: $uni-gray-50;
  border-top: 1rpx solid $uni-gray-100;
  border-bottom: 1rpx solid $uni-gray-100;
  border-left: 1rpx solid $uni-gray-100;
  border-right: 0;
  border-radius: 16rpx 0 0 16rpx;
}

.prod-trace-head {
  display: flex;
  align-items: flex-start;
  gap: 12rpx;
  min-width: 0;
}

.prod-trace-head .pt-ico {
  margin-top: 4rpx;
}

.prod-trace-entry {
  display: flex;
  align-items: center;
  gap: 16rpx;
  min-width: 0;
}


.sale-form--locked .prod-trace {
  background: transparent;
  border: none;
  pointer-events: auto;
}
.sale-form--picking .prod-trace .trace-input,
.sale-form--picking .prod-trace .trace-scan,
.sale-form--picking .prod-trace .trace-x {
  pointer-events: auto;
}
.pt-ico {
  width: 30rpx;
  height: 30rpx;
  flex-shrink: 0;
}

.pt-label {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  flex-shrink: 0;
}

.trace-codes-wrap {
  display: flex;
  align-items: center;
  gap: 6rpx;
  flex: 1;
  min-width: 0;
  overflow: hidden;
}

.trace-codes {
  display: flex;
  flex-wrap: wrap;
  gap: 10rpx;
  align-items: center;
  flex: 1;
  min-width: 0;
}

.trace-codes--collapsed {
  flex-wrap: nowrap;
}

.trace-toggle {
  flex-shrink: 0;
  width: 52rpx;
  height: 52rpx;
  display: flex;
  align-items: center;
  justify-content: center;
}

.trace-toggle-arrow {
  font-size: $zx-font-headline;
  line-height: 1;
  color: $uni-gray-500;
  transition: transform 0.2s ease;
}

.trace-toggle-arrow--open {
  transform: rotate(180deg);
}

.trace-chip {
  display: inline-flex;
  align-items: center;
  gap: 8rpx;
  max-width: 100%;
  min-width: 0;
  box-sizing: border-box;
  padding: 6rpx 16rpx;
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
  border-radius: 999rpx;
}

.trace-chip-text {
  display: block;
  min-width: 0;
  font-size: $zx-font-caption;
  font-weight: 600;
  font-family: 'SF Mono', 'Fira Code', monospace;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.trace-x {
  font-size: $zx-font-body;
  line-height: 1;
  opacity: 0.65;
}

.trace-input {
  flex: 1;
  width: auto;
  min-width: 0;
  height: 56rpx;
  padding: 0 16rpx;
  box-sizing: border-box;
  border-radius: 12rpx;
  border: 1rpx solid $uni-border-color;
  background: $uni-bg-color;
  font-size: $zx-font-caption;
  font-family: 'SF Mono', 'Fira Code', monospace;
  color: $uni-gray-700;
  font-weight: 600;
}

.trace-placeholder {
  color: $uni-gray-300;
  font-weight: 400;
}

.trace-scan {
  font-size: $zx-font-caption;
  color: $uni-color-primary;
  font-weight: 600;
  flex-shrink: 0;
  display: flex;
  align-items: center;
  gap: 6rpx;
}

.trace-scan-img {
  width: 26rpx;
  height: 26rpx;
}

.trace-scan:active {
  opacity: 0.6;
}

/* ---------- 添加商品（原稿 add-prod-row：添加商品 primary + 扫码 secondary） ---------- */
.add-prod-row {
  display: flex;
  gap: 20rpx;
  margin-top: 24rpx;
}

.add-btn {
  flex: 1;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 12rpx;
  padding: 22rpx 0;
  border-radius: 24rpx;
  font-size: $zx-font-body;
  font-weight: 600;
}

.add-btn:active {
  transform: scale(0.97);
}

.add-btn--primary {
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
  border: 1rpx solid $zx-primary-150;
}

.add-btn--secondary {
  background: $uni-gray-50;
  color: $uni-gray-600;
  border: 1rpx solid $uni-border-color;
}

.add-btn-img {
  width: 36rpx;
  height: 36rpx;
}

/* ---------- 空态（原稿 empty-prod：盒子图标 + 引导文案） ---------- */
.empty-prod {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  padding: 68rpx 32rpx;
}

.empty-prod-img {
  width: 92rpx;
  height: 92rpx;
  margin-bottom: 24rpx;
}

.ep-title {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-500;
}

.ep-sub {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
  margin-top: 10rpx;
  text-align: center;
}
/* 金额汇总 */
.amount-row {
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding: $uni-spacing-sm 0;
}

.amount-row--total {
  padding-top: $uni-spacing-sm;
  border-top: 1rpx solid $uni-bg-color-grey;
  margin-top: 4rpx;
}

.amount-label {
  font-size: $zx-font-body;
  color: $uni-gray-500;
}

.amount-value {
  font-size: $zx-font-body;
  color: $uni-gray-700;
  font-weight: 500;
}

.amount-value--total {
  font-size: $zx-font-display;
  font-weight: 800;
  color: $uni-color-primary;
  font-family: 'SF Mono', 'Fira Code', monospace;
  letter-spacing: -1rpx;
}

/* 优惠（原稿：汇总含「优惠」行，可编辑） */
.discount-edit {
  display: flex;
  align-items: center;
}

.discount-prefix {
  font-size: $zx-font-body;
  color: $uni-gray-700;
  font-weight: 500;
  margin-right: 4rpx;
}

.discount-input {
  width: 160rpx;
  text-align: right;
  font-size: $zx-font-body;
  color: $uni-gray-700;
  font-weight: 500;
}

/* 备注 */
.remark-input {
  width: 100%;
  height: 160rpx;
  background: $uni-bg-color-page;
  border-radius: $uni-border-radius-xs;
  padding: $uni-spacing-md $uni-spacing-base;
  font-size: $zx-font-body;
  color: $uni-gray-700;
  box-sizing: border-box;
}

.remark-placeholder {
  color: $uni-gray-300;
  font-size: $zx-font-body;
}

/* 底部提交栏（原稿 action-bar：悬浮透明圆角按钮组，距底 24rpx） */
.bottom-bar--detail {
  gap: 16rpx;
}

.bottom-bar--detail .submit-btn {
  flex: 1;
  height: 76rpx;
  border-radius: 30rpx;
  font-size: $zx-font-body;
}

.bottom-bar {
  position: fixed;
  bottom: calc(24rpx + env(safe-area-inset-bottom));
  left: 24rpx;
  right: 24rpx;
  display: flex;
  align-items: center;
  background: transparent;
  box-shadow: none;
  gap: 20rpx;
  z-index: 50;
}

.share-btn {
  flex: 1;
  height: 84rpx;
  border-radius: 32rpx;
  font-size: $zx-font-body;
  font-weight: 600;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 12rpx;
  line-height: 1;
}

.share-btn::after {
  border: none;
}

.share-btn:active {
  opacity: 0.85;
  transform: scale(0.96);
}

.draft-btn {
  flex: 1;
  height: 84rpx;
  background: $uni-bg-color;
  border: 1rpx solid $uni-border-color;
  border-radius: 32rpx;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color;
  display: flex;
  align-items: center;
  justify-content: center;
  line-height: 1;
}

.draft-btn::after {
  border: none;
}

.draft-btn:active {
  opacity: 0.85;
  transform: scale(0.96);
}

/* 主按钮（原稿 ab-btn.primary：flex:2 蓝底白字阴影 + 箭头） */
.submit-btn {
  flex: 2;
  height: 84rpx;
  background: $uni-color-primary;
  border-radius: 32rpx;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-text-color-inverse;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 12rpx;
  border: none;
  box-shadow: 0 8rpx 24rpx $zx-primary-250;
}

.ab-arrow {
  width: 28rpx;
  height: 28rpx;
}

.submit-btn::after {
  border: none;
}

/* 次要按钮：保存白底、分享浅蓝实色，均不透明 */
.submit-btn.draft-btn {
  background: $uni-bg-color;
  border: 1rpx solid $uni-border-color;
  color: $uni-text-color;
  font-weight: 600;
  box-shadow: none;
}

.submit-btn.share-btn {
  background: mix($uni-color-primary, $uni-bg-color, 12%);
  border: 1rpx solid mix($uni-color-primary, $uni-bg-color, 24%);
  color: $uni-color-primary;
  font-weight: 600;
  box-shadow: none;
}

.submit-btn--disabled {
  opacity: 0.5;
}

.safe-bottom {
  height: 40rpx;
}

.field-error {
  margin-top: $uni-spacing-xs;
  padding: 6rpx 0;
}

.error-text {
  font-size: $zx-font-caption;
  color: $uni-color-error;
}

/* 出货占位（后端接口待开放） */
.doc-placeholder {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: $uni-spacing-sm;
  padding: 80rpx $uni-spacing-lg;
}
.placeholder-icon {
  font-size: $zx-icon-lg;
  line-height: 1;
}
.placeholder-text {
  font-size: $zx-font-body;
  color: $uni-gray-500;
  text-align: center;
}

/* 收款金额输入行 */
.amount-input-row {
  display: flex;
  align-items: center;
  gap: $uni-spacing-xs;
}
.amount-input-row .discount-input {
  flex: 1;
  font-size: $zx-font-headline;
  font-weight: 700;
  color: $uni-text-color;
}

/* ========== 弹窗样式 ========== */
.picker-mask {
  position: fixed;
  top: 0;
  left: 0;
  right: 0;
  bottom: 0;
  background: $zx-black-500;
  z-index: 1000;
  display: flex;
  align-items: flex-end;
}


.picker-popup {
  width: 100%;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-sm $uni-border-radius-sm 0 0;
  max-height: 80vh;
  display: flex;
  flex-direction: column;
}

.picker-popup--large {
  max-height: 85vh;
}

/* 打印设置已改为独立整页 pages-sub/admin/print/print-settings。 */

/* 分享单据弹层（原型：分享面板） */
.share-sheet {
  max-height: 88vh;
}

.share-header {
  justify-content: space-between;
}

.share-header-sub {
  font-size: $zx-font-caption;
  font-weight: 400;
  color: $uni-gray-400;
  max-width: 60%;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.share-body {
  flex: 1;
  min-height: 0;
  padding: 20rpx 32rpx 8rpx;
}

.share-link-row {
  display: flex;
  align-items: center;
  gap: 12rpx;
  margin-top: 16rpx;
  padding: 18rpx 20rpx;
  border-radius: 16rpx;
  background: $uni-bg-color-page;
}

.share-link-icon {
  width: 30rpx;
  height: 30rpx;
  flex-shrink: 0;
}

.share-link-text {
  flex: 1;
  min-width: 0;
  font-size: $zx-font-caption;
  color: $uni-color-primary;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.share-copy {
  flex-shrink: 0;
  font-size: $zx-font-caption;
  font-weight: 700;
  color: $uni-color-primary;
}

.share-qr-card {
  display: flex;
  align-items: center;
  gap: 22rpx;
  margin-top: 20rpx;
  padding: 24rpx;
  border-radius: 16rpx;
  background: $uni-bg-color-page;
}

.share-qr-img {
  width: 192rpx;
  height: 192rpx;
  border-radius: 12rpx;
  background: $uni-bg-color;
  flex-shrink: 0;
}

.share-qr-img--empty { display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 6rpx; font-size: 18rpx; color: $uni-gray-400; text-align: center; padding: 10rpx; box-sizing: border-box; }

.share-qr-info {
  flex: 1;
  min-width: 0;
}

.share-qr-title {
  display: block;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-700;
}

.share-qr-desc {
  display: block;
  margin-top: 6rpx;
  font-size: $zx-font-caption;
  line-height: 1.5;
  color: $uni-gray-400;
}

.share-wechat-entry {
  display: flex;
  align-items: center;
  gap: 16rpx;
  margin-top: 20rpx;
  padding: 20rpx 24rpx;
  border-radius: 16rpx;
  background: $uni-color-primary-soft;
  border: 1rpx solid $zx-primary-200;
}

.share-wechat-icon {
  width: 64rpx;
  height: 64rpx;
  border-radius: 16rpx;
  background: linear-gradient(135deg, $uni-color-primary, $uni-color-primary-active);
  color: $uni-text-color-inverse;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-body;
  font-weight: 800;
  flex-shrink: 0;
}

.share-wechat-body {
  flex: 1;
  min-width: 0;
}

.share-wechat-title {
  display: block;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-900;
}

.share-wechat-desc {
  display: block;
  margin-top: 4rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.share-wechat-arrow {
  font-size: $zx-font-subtitle;
  color: $uni-color-primary;
  flex-shrink: 0;
}

.share-system-row {
  display: flex;
  align-items: center;
  gap: 16rpx;
  margin-top: 16rpx;
  padding: 20rpx 24rpx;
  border-radius: 16rpx;
  background: $uni-color-primary-soft;
  border: 1rpx solid $zx-primary-200;
}

.share-system-icon {
  width: 64rpx;
  height: 64rpx;
  border-radius: 16rpx;
  background: $uni-color-primary;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}

.share-system-img {
  width: 34rpx;
  height: 34rpx;
}

.share-system-body {
  flex: 1;
  min-width: 0;
}

.share-system-title {
  display: block;
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-900;
}

.share-system-desc {
  display: block;
  margin-top: 4rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.share-system-arrow {
  font-size: $zx-font-subtitle;
  color: $uni-color-primary;
  flex-shrink: 0;
}

.share-option {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20rpx;
  padding: 22rpx 0;
  border-bottom: 1rpx solid $uni-gray-50;
}

.share-option-info {
  flex: 1;
  min-width: 0;
}

.share-option-label {
  display: block;
  font-size: $zx-font-body;
  color: $uni-gray-700;
}

.share-option-desc {
  display: block;
  margin-top: 4rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.share-chips {
  display: flex;
  gap: 10rpx;
  flex-shrink: 0;
}

.share-chip {
  padding: 8rpx 18rpx;
  border-radius: 999rpx;
  border: 1rpx solid $zx-black-60;
  font-size: $zx-font-caption;
  color: $uni-gray-500;
}

.share-chip--active {
  border-color: $zx-primary-200;
  background: $uni-color-primary-soft;
  color: $uni-color-primary;
  font-weight: 600;
}

.share-switch {
  position: relative;
  width: 88rpx;
  height: 48rpx;
  border-radius: 999rpx;
  background: $uni-gray-200;
  flex-shrink: 0;
  transition: background 0.2s;
}

.share-switch--on {
  background: $uni-color-primary;
}

.share-switch-knob {
  position: absolute;
  top: 4rpx;
  left: 4rpx;
  width: 40rpx;
  height: 40rpx;
  border-radius: 50%;
  background: $uni-bg-color;
  box-shadow: 0 2rpx 6rpx rgba(0, 0, 0, 0.15);
  transition: transform 0.2s;
}

.share-switch--on .share-switch-knob {
  transform: translateX(40rpx);
}

.share-actions {
  display: flex;
  gap: 16rpx;
  padding: 16rpx 32rpx calc(16rpx + env(safe-area-inset-bottom));
  border-top: 1rpx solid $uni-bg-color-grey;
}

.share-btn {
  flex: 1;
  height: 84rpx;
  border-radius: 16rpx;
  display: flex;
  align-items: center;
  justify-content: center;
  font-size: $zx-font-body;
  font-weight: 600;
}

.share-btn--ghost {
  background: $uni-bg-color-page;
  color: $uni-gray-700;
}

.share-btn--primary {
  background: $uni-color-primary;
  color: $uni-text-color-inverse;
}

/* 快速打印：从右上角三点向下展开（不占用底部弹层） */
.quick-print-mask {
  position: fixed;
  inset: 0;
  z-index: 30;
  background: transparent;
}

.quick-print-menu {
  position: absolute;
  top: calc(88rpx + var(--safe-top) + 4rpx);
  right: 20rpx;
  min-width: 300rpx;
  padding: 8rpx 0;
  border-radius: 20rpx;
  background: $uni-bg-color;
  box-shadow: 0 12rpx 40rpx $zx-black-140;
  border: 1rpx solid $zx-black-60;
  overflow: hidden;
  transform-origin: top right;
  animation: zxQuickPrintDrop 0.22s cubic-bezier(0.22, 1, 0.36, 1) both;
}

.quick-print-item {
  display: flex;
  align-items: center;
  gap: 24rpx;
  padding: 22rpx 28rpx;
  animation: zxQuickPrintItemIn 0.18s ease both;
}

.quick-print-item + .quick-print-item {
  border-top: 1rpx solid $uni-gray-50;
}

.quick-print-item:active {
  background: $uni-color-primary-soft;
}

.quick-print-item:nth-child(1) { animation-delay: 0.02s; }
.quick-print-item:nth-child(2) { animation-delay: 0.05s; }
.quick-print-item:nth-child(3) { animation-delay: 0.08s; }
.quick-print-item:nth-child(4) { animation-delay: 0.11s; }
.quick-print-item:nth-child(5) { animation-delay: 0.14s; }

.quick-print-label {
  font-size: $zx-font-body;
  color: $uni-gray-700;
}

.picker-popup--product {
  max-height: 90vh;
  border-radius: $uni-border-radius-sm $uni-border-radius-sm 0 0;
}

.picker-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding: 24rpx 32rpx;
  border-bottom: 1rpx solid $uni-bg-color-grey;
  flex-shrink: 0;
}

.picker-title {
  font-size: $zx-font-subtitle;
  font-weight: 600;
  color: $uni-gray-700;
}

.picker-close {
  font-size: $zx-font-display;
  color: $uni-gray-400;
  line-height: 1;
}

.picker-search {
  padding: 16rpx 24rpx;
  border-bottom: 1rpx solid $uni-bg-color-grey;
  flex-shrink: 0;
}


.picker-content {
  flex: 1;
  overflow-y: auto;
}

.picker-content--with-search {
  max-height: 60vh;
}


/* 客户列表项 */
.picker-item {
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding: $uni-spacing-base $uni-spacing-lg;
  border-bottom: 1rpx solid $uni-gray-50;
}

.picker-item--customer {
  flex-wrap: wrap;
}

.customer-item-info {
  flex: 1;
  display: flex;
  flex-direction: column;
  gap: 4rpx;
}

.customer-item-name {
  font-size: $zx-font-body;
  color: $uni-gray-700;
  font-weight: 500;
}

.customer-item-phone {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.customer-item-type {
  font-size: $zx-font-caption;
  color: $uni-color-primary;
  background: $uni-color-primary-soft;
  padding: 4rpx $uni-spacing-sm;
  border-radius: 8rpx;
  margin-right: $uni-spacing-sm;
}

.picker-item--active .customer-item-name {
  color: $uni-color-primary;
  font-weight: 600;
}

.picker-check {
  font-size: $zx-font-subtitle;
  color: $uni-color-primary;
  font-weight: 600;
}


/* 加载更多 */
.load-more {
  display: flex;
  align-items: center;
  justify-content: center;
  padding: $uni-spacing-base 0;
  gap: $uni-spacing-sm;
}

.loading-more-spinner {
  width: 28rpx;
  height: 28rpx;
  border: 3rpx solid $uni-gray-200;
  border-top-color: $uni-color-primary;
  border-radius: 50%;
  animation: zxSpin 0.8s linear infinite;
}

.load-more-text {
  font-size: $zx-font-caption;
  color: $uni-gray-300;
}

/* 加载中 */
.customer-loading,
.product-loading {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  padding: 80rpx 0;
}

.loading-spinner {
  width: 48rpx;
  height: 48rpx;
  border: 4rpx solid $uni-gray-200;
  border-top-color: $uni-color-primary;
  border-radius: 50%;
  animation: zxSpin 0.8s linear infinite;
}

.loading-text {
  font-size: $zx-font-body;
  color: $uni-gray-400;
  margin-top: $uni-spacing-md;
}

/* 空状态 */
.empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 80rpx 0;
}

.empty-text {
  font-size: $zx-font-body;
  color: $uni-gray-300;
}

/* 出货：对接销售单只读摘要 */
.ship-summary {
  display: flex;
  flex-direction: column;
  gap: $uni-spacing-sm;
  padding: $uni-spacing-sm 0;
}
.ship-row {
  display: flex;
  justify-content: space-between;
  align-items: center;
}
.ship-lab {
  color: $uni-gray-600;
  font-size: $zx-font-body;
}
.ship-val {
  color: $uni-text-color;
  font-size: $zx-font-body;
  font-weight: 500;
}
.ship-tip {
  margin-top: $uni-spacing-sm;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

/* ---------- 退货关联原单（原稿 link-box） ---------- */
.link-box {
  display: flex;
  align-items: center;
  gap: 16rpx;
  padding: 20rpx 24rpx;
  background: $uni-color-primary-soft;
  border-radius: 24rpx;
  margin-bottom: 16rpx;
  position: relative;
}
.lb-ico {
  width: 28rpx;
  height: 28rpx;
  flex-shrink: 0;
}
.lb-text {
  flex: 1;
  font-size: 24rpx;
  color: $uni-color-primary;
}
.lb-arrow {
  color: $uni-color-primary;
  opacity: 0.6;
  font-size: 28rpx;
  line-height: 1;
}

/* 待核销单据（原稿 verify-item） */
.verify-item {
  display: flex;
  align-items: center;
  gap: 20rpx;
  padding: 20rpx 0;
  border-bottom: 1rpx solid $uni-gray-100;
}
.verify-item:last-of-type {
  border-bottom: none;
}
.verify-check {
  width: 40rpx;
  height: 40rpx;
  border-radius: 50%;
  border: 4rpx solid $uni-gray-300;
  display: flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}
.verify-check--checked {
  background: $uni-color-primary;
  border-color: $uni-color-primary;
}
.verify-check-mark {
  font-size: 22rpx;
  color: $uni-gray-0;
  font-weight: 700;
  line-height: 1;
}
.verify-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 4rpx;
}
.verify-no {
  font-size: 24rpx;
  color: $uni-gray-400;
}
.verify-amount {
  font-size: 28rpx;
  font-weight: 700;
  font-family: 'SF Mono', 'Fira Code', monospace;
  color: $uni-text-color;
}
.verify-input {
  width: 160rpx;
  height: 64rpx;
  border: 1rpx solid $uni-border-color;
  border-radius: 16rpx;
  text-align: right;
  padding: 0 16rpx;
  font-size: 26rpx;
  font-family: 'SF Mono', 'Fira Code', monospace;
  box-sizing: border-box;
}

/* ---------- 特殊字段行（原稿 special-field） ---------- */
.special-field {
  position: relative; /* 容纳行内 absolute 铺满的 form-row-picker（有效期至日期），防止响应层越界盖住其他按钮 */
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 20rpx 0;
  border-bottom: 1rpx solid $uni-gray-100;
  gap: 20rpx;
}
.special-field:last-child {
  border-bottom: none;
}
.sf-label {
  font-size: 26rpx;
  color: $uni-gray-500;
  flex-shrink: 0;
}
.sf-value {
  font-size: 26rpx;
  font-weight: 500;
  color: $uni-text-color;
}
.sf-value--blue {
  color: $uni-color-primary;
  font-weight: 600;
}
.sf-value--placeholder {
  color: $uni-gray-300;
  font-weight: 400;
}
.sf-input {
  flex: 1;
  min-width: 0;
  text-align: right;
  font-size: 26rpx;
  color: $uni-text-color;
}
.sf-input--mono {
  font-family: 'SF Mono', 'Fira Code', monospace;
  color: $uni-color-primary;
  font-weight: 600;
}
.sf-input--money {
  width: 200rpx;
  flex: none;
  height: 64rpx;
  border: 1rpx solid $uni-border-color;
  border-radius: 16rpx;
  padding: 0 16rpx;
  font-family: 'SF Mono', 'Fira Code', monospace;
  font-weight: 600;
  box-sizing: border-box;
}
.sf-input--inline {
  width: 140rpx;
  height: 56rpx;
}
.sf-placeholder {
  color: $uni-gray-300;
}
.sf-badge {
  font-size: 22rpx;
  font-weight: 600;
  padding: 4rpx 16rpx;
  border-radius: 999rpx;
}
.sf-badge--green {
  background: $zx-badge-success-bg;
  color: $zx-badge-success-strong;
}
.sf-badge--orange {
  background: $zx-badge-warning-bg;
  color: $zx-badge-warning-strong;
}

/* ---------- 含税 toggle（原稿 tax-toggle / toggle-switch） ---------- */
.tax-toggle {
  display: flex;
  align-items: center;
  gap: 16rpx;
}
.tax-toggle-text {
  font-size: 24rpx;
  color: $uni-gray-400;
}
.tax-toggle-text--on {
  color: $uni-color-primary;
}
.toggle-switch {
  width: 80rpx;
  height: 44rpx;
  background: $uni-gray-300;
  border-radius: 999rpx;
  position: relative;
  transition: background 0.2s;
}
.toggle-switch--on {
  background: $uni-color-primary;
}
.toggle-knob {
  position: absolute;
  top: 4rpx;
  left: 4rpx;
  width: 36rpx;
  height: 36rpx;
  background: $uni-gray-0;
  border-radius: 50%;
  transition: transform 0.2s;
  box-shadow: 0 2rpx 6rpx $zx-black-150;
}
.toggle-switch--on .toggle-knob {
  transform: translateX(36rpx);
}
.tax-rate-wrap {
  display: flex;
  align-items: center;
  gap: 8rpx;
}
.tax-rate-input {
  width: 120rpx;
  height: 56rpx;
  border: 1rpx solid $uni-border-color;
  border-radius: 14rpx;
  padding: 0 12rpx;
  text-align: center;
  font-size: 26rpx;
  font-family: 'SF Mono', 'Fira Code', monospace;
  font-weight: 600;
  color: $uni-text-color;
  background: $uni-bg-color-page;
  box-sizing: border-box;
}
.tax-rate-unit {
  font-size: 26rpx;
  color: $uni-gray-500;
}

/* ---------- 金额汇总补充（原稿 summary-card） ---------- */
.sum-divider {
  height: 1rpx;
  background: $uni-gray-100;
  margin: 16rpx 0;
}
.amount-value--mono {
  font-family: 'SF Mono', 'Fira Code', monospace;
  font-weight: 500;
}
.amount-value--red {
  color: $uni-color-error;
}
.amount-value--green {
  color: $uni-color-success;
}
.amount-label--red {
  color: $uni-color-error;
}
.amount-label--green {
  color: $uni-color-success;
}
.amount-label--orange {
  color: $uni-color-error;
}
.amount-label--strong {
  font-size: 28rpx;
  font-weight: 600;
  color: $uni-text-color;
}
.deposit-input-row {
  display: flex;
  align-items: center;
  gap: 20rpx;
  margin-top: 24rpx;
  padding-top: 24rpx;
  border-top: 1rpx solid $uni-gray-100;
}

/* 物流单号行 */
.logi-wrap {
  flex: 1;
  display: flex;
  align-items: center;
  gap: 12rpx;
  justify-content: flex-end;
  min-width: 0;
}
.logi-input {
  flex: 1;
  min-width: 0;
  font-size: 24rpx;
  color: $uni-text-color;
  text-align: right;
  font-family: 'SF Mono', 'Fira Code', monospace;
}
.logi-scan {
  font-size: 22rpx;
  color: $uni-color-primary;
  font-weight: 600;
  flex-shrink: 0;
  display: flex;
  align-items: center;
  gap: 6rpx;
}
.logi-scan-img {
  width: 26rpx;
  height: 26rpx;
}
.logi-scan:active {
  opacity: 0.6;
}

/* 出货占位图标 */
.placeholder-img {
  width: 92rpx;
  height: 92rpx;
}

/* ========== 对齐 HTML 打磨版新增的视觉元素 ========== */
/* 收款方式胶囊（HTML .chip / .chip-row：active 蓝字浅蓝底） */
.chip-row {
  display: flex;
  flex-wrap: wrap;
  gap: 16rpx;
}
.chip {
  padding: 14rpx 28rpx;
  background: $uni-gray-50;
  border: 1rpx solid $uni-border-color;
  border-radius: 999rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-600;
  transition: all 0.15s ease;
}
.chip:active {
  transform: scale(0.95);
}
.chip--active {
  background: $uni-color-primary-soft;
  border-color: $zx-primary-200;
  color: $uni-color-primary;
  font-weight: 600;
}

/* 键盘聚焦隐藏底部操作栏（原稿 .action-bar.hidden） */
.bottom-bar--hidden {
  display: none;
}

/* 0 元赠送标签 / 连续扫码入口（原生开单流程；只消费既有主题变量） */
.prod-gift {
  margin-left: 8rpx;
  padding: 0 8rpx;
  border: 1rpx solid $uni-color-primary;
  border-radius: 8rpx;
  color: $uni-color-primary;
  font-size: $zx-font-caption;
  line-height: 1.4;
}

.trace-scan--continuous {
  width: auto;
  padding: 0 12rpx;
  border: 1rpx solid $zx-black-30;
  border-radius: 8rpx;
}
</style>

