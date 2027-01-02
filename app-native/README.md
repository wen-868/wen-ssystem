# ZXForm Engine（移动端原生版）

> Schema 驱动的移动端原生表单引擎——一套渲染引擎 + 有限模板集，单据定义服务端下发，改字段不发版。
> 对应《智享全链 AI 协同与统一表单融合方案 v2.0》§2.5「手机端原生开发」的落地实现。

## 一、这是什么

把 v2.0 方案里"手机端只做 1 个 Schema 渲染器 + 模板集"从文档变成**可运行、可验证的 Flutter 工程**。
当前实现按 H5 真源（`MS-MOB-NATIVE-H5-PARITY-01`）完成表单层对齐：

| H5 真源 | 本工程落点 |
|---|---|
| `zxform/core/types.ts` / `model.ts` | `form/form_definition.dart` / `form/form_controller.dart` |
| `zxform/renderer/ZxFormField.vue` | `render/zx_form_field.dart` |
| `zxform/renderer/ZxFormLineItems.vue` | `render/zx_form_line_items.dart` |
| `zxform/templates/sale-create.ts` / `form-set.ts` | `form/form_templates.dart` |
| `components/ZxFormSetPage.vue` / `ZxSaleCreate.vue` | `render/zx_form_view.dart` |
| `pages/functions/functions.vue` 开单入口 | `render/zx_form_entry.dart` |

覆盖 9 类表单模板：销售开单、采购开单、采购入库、收款单、付款单、
销售退货、采购退货、库存调整/盘点、往来主档（客户/供应商）。

## 二、验证状态（已实际跑通）

```bash
flutter pub get
flutter analyze     # No issues found
flutter test        # All tests passed
# 正式 release 必须先按 §九 注入业主授权的签名环境变量；缺失会报 BLOCKED_RELEASE_SIGNING
flutter build apk --release
```

- 环境：Flutter 3.50.3 / Dart 3.14.3（本机 Android SDK 36/37）
- 测试覆盖：表单模板字段/分区顺序、规则表达式、单位换算、0 元赠送、客户重定价、
  显隐切换、校验、页面渲染结构、启动/登录页、转场 morph-flight 时序。
- 当前为纯原生 Flutter：不再混用 H5 页面；登录/注册/MFA/会话恢复、五主页面数据与商品/会员/供应商详情已接真实后端接口（见二·补二~四）；开单与选择商品等业务表单仍用样本数据，不伪造服务端写入。

## 二·补、启动页与登录页（原生）

App 启动导航链：**启动页 → 登录页 → 销售单工作台**。启动页 logo 通过 `Hero` 共享元素飞到登录页，**原生跨页过渡**（非 WebView、非 View Transition）。

| 文件 | 职责 |
|---|---|
| `splash/zx_logo_path.dart` | 「智」字 logo 矢量路径数据（来自你确认的 `智享全链logo_1024白底.svg`，M/Q/Z 命令，806 个二次贝塞尔） |
| `splash/zx_logo_painter.dart` | 原生 CustomPainter 解析路径，实现「描边生长 → 填充渐显」动画，零第三方依赖 |
| `splash/zx_auth_theme.dart` | 启动/登录页专用靛蓝紫配色令牌（从原 HTML 精确提取，与业务蓝色主题隔离） |
| `splash/splash_page.dart` | 启动页：背景多层渐变+光晕呼吸、logo 描边动画、标题拆字入场、加载提示、4.2s 后跳转 |
| `splash/login_page.dart` | 登录页：卡片逐行入场、logo Hero 承接、登录/注册切换、表单校验、密码显隐、进入工作台 |

**视觉对齐原《智享全链_启动登录页.html》**：靛蓝紫主色（#4f46e5/#6366f1/#3730a3）、168° 背景渐变、光晕呼吸、标题流光渐变、logo fill=#22289a + stroke=#6366f1。文案一致（欢迎回来 / 正在唤醒 AI 底座 / 进入工作台 / 创建账号 等）。

**导航接线**：启动页时间线结束后进入 `ZxFormApp._onSplashFinished`：读取持久会话并调用 `/api/admin/auth/me` 校验；有效会话直接进工作台，失效/401 清会话回登录页，其他失败保留会话回登录页提示。登录成功回调由 `ZxAuthService` 的真实登录结果触发，不再有占位会话。

## 二·补二、真实登录 / 注册 / MFA / 会话恢复接线

- **统一 API 客户端**：`lib/src/api/zx_api_client.dart`
  - base URL 只由 `--dart-define=ZX_API_BASE_URL=http://<host>:<port>` 或显式注入；未配置时请求失败关闭，不硬编码生产地址/凭据。
  - 统一解析 `{code, msg, data, traceId}`：仅 `code == "0"` 为成功；HTTP 2xx 但业务码非 0 按业务错误处理；401 映射为会话失效；支持超时、`ZxApiCancelToken` 取消、`X-Request-Id` 请求 ID 与安全诊断事件（只含方法/路径/请求 ID/状态码/耗时/错误码）。
  - 认证请求自动携带 `Authorization: Bearer`、`X-Tenant-Id`、`x-csrf-token`。
- **真实认证接口**（`lib/src/api/zx_auth_service.dart`）：
  - `POST /api/store/auth/login`（`username` + 凭据字段 + 可选 `rememberMe`）；后端返回 `mfaRequired/mfaToken` 时进入 MFA 挑战；
  - `POST /api/admin/auth/mfa/verify`（`mfaToken` + 6 位动态码）；
  - `GET /api/admin/auth/me` 启动会话校验；
  - `GET /api/tenant/register/config`（`smsVerifyEnabled`）、`POST /api/tenant/register/sms-code`、`POST /api/tenant/register`（注册为提交申请，以后端受理提示为准，不等于立即登录）。
  - 状态机：`idle → restoring → signedIn / signedOut / restoreUnavailable`；`idle → signingIn → signedIn / mfaRequired → verifyingMfa → signedIn`；`signedIn → signedOut`。网络/超时/5xx 不清有效会话；仅明确 401 清会话。退出登录清空会话与 `ZxTenantRuntime`（资料/缓存）；待处理队列记录带入队租户 `tenantId`，不会被其他租户发送。
- **登录页**（`lib/src/splash/login_page.dart`）：移除 700ms 本地延时伪登录与本地“注册成功”伪流程；注册表单按后端必填字段（商户名称/联系人/手机号/管理员账号/密码/确认密码）采集，`smsVerifyEnabled=true` 时显示并校验短信验证码；MFA 动态码步骤、业务拒绝/超时/网络失败均在页面显示真实结果；客户可见文案不含同步/网络实现状态词。
- **app-private 持久化**：`lib/src/foundation/app_private_storage.dart` + `file_session_store.dart`。Android 通过 `MethodChannel("com.zhixiang.zxform_engine/storage").invokeMethod("getFilesDir")` 获取应用私有目录，会话与 outbox 写入 `<filesDir>/zxapp/state/app_state.json`（`JsonFileKeyValueStore` 原子/串行写入语义），不再使用系统临时目录；桌面开发回退 `LOCALAPPDATA`/`HOME`，测试可用 `ZX_APP_DATA_DIR` 注入。Android 原生改动仅在 `android/app/src/main/kotlin/.../MainActivity.kt`。
- **持久诊断日志**：`lib/src/foundation/file_sync_logger.dart` 把队列/重试/HTTP 请求（含 requestId）按行写入 `<filesDir>/zxapp/diagnostics/sync.log`（512KB 轮转）；不写请求头/令牌/密码/验证码/手机号。
- **真实 HTTP 同步传输**：`lib/src/api/http_sync_transport.dart` 替换 `ZxSyncBootstrap` 默认的 `LocalAckSyncTransport`。`SyncEndpointResolver` 默认无业务映射（本卡不接业务页面数据），未映射时抛可重试 `SYNC_ENDPOINT_UNMAPPED`，记录保持待处理并记录诊断日志，不伪造服务端成功；后续接线卡注入真实映射后，以 `X-Idempotency-Key` + 认证头 POST 到映射端点，只有服务端 `code == "0"` 才确认成功。
- **真实后端联调说明**：本卡在本地回环 `HttpServer` 上验证了真实 HTTP 客户端链路（真实 socket、统一响应解析、401）；完整隔离后端登录/会话/401 链路在无可用隔离后端环境下如实记 `BLOCKED/UNVERIFIED`，详见中央回传卡与证据。

## 二·补三、五主页面真实数据与退出入口接线

- 新增 `lib/src/api/zx_shell_api.dart`：只经 `ZxApiClient`（真实 HTTP、当前会话、`ZX_API_BASE_URL`）访问后端：
  - 经营：`GET /api/store/dashboard`、`GET /api/admin/dashboard/todos`、`GET /api/admin/dashboard/sales-trend-daily?days=7`；
  - 商品：`GET /api/store/products`（真实支持 `keyword`/`categoryId` 服务端过滤；`records` → SKU 粒度 `ZxProduct`，缺 `skuId` 行跳过、重复去重；按返回集合做本地分页）、`GET /api/admin/products/by-barcode?barcode=`、`GET /api/admin/products/categories`；`/api/admin/products` 列表接口不消费 `categoryId`，不用于主壳分类筛选（已记 `BACKEND_HANDOFF_REQUIRED`）；
  - 我的：`GET /api/store/me` + `GET /api/store/info`（真实账号/门店/角色）。
- `ZxMainShell` 五页接线：经营真实看板/待办/趋势（加载、空、错误/403 业务提示、超时、重试；不回退示例数字）；商品主壳模式真实列表/搜索/父子分类树/本地分页触底加载/扫码命中进详情/详情入口传真实 `spuId`；我的真实账号/门店/角色与真实“退出登录”点击（调用 `ZxAuthService.logout()` → 清会话/租户运行态 → 回登录页；退出失败保留登录态并提示）。
- 主壳数据请求 401 统一收口：`ZxAuthService.expireSession()` 清会话 + 租户运行态 + 状态置 signedOut，主壳去重后回登录页（并发多个 401 只导航一次）；403/5xx/超时保留错误态 + 重试，不清会话；我的页加载失败态仍保留“退出登录”入口。
- 既有开单页“选择商品”模式（`selectionMode`）保持已验收行为与样本数据不变；业务表单页未改。
- 修复既有 `Expanded` 嵌套断言：`ZxHomePage._smallMetric` 不再自行包 `Expanded`（由调用方包裹），390×844 完整 `ZxMainShell` 可渲染。
- 测试新增 `test/zx_shell_api_test.dart`（13）与 `test/shell_data_wiring_test.dart`（20）；`page_level_test.dart` 常规商品页结构断言改用注入的脚本化 HTTP 数据；主壳哈希断言随卡面允许的变更更新为 `D5260E61…E8F6`。

## 二·补四、主数据详情真实接线（商品 / 会员 / 供应商）

- 新增 `lib/src/api/zx_master_api.dart`（DTO/响应映射 + 真实请求，全部经 `ZxApiClient`/当前会话）：
  - 商品：`GET /api/admin/products/:spuId`，`PUT /api/admin/products/:spuId`、`PUT /api/admin/products/:skuId/price`、`PUT /api/admin/products/skus/:skuId`、`PUT .../skus/:skuId/barcode`、`POST .../skus/:skuId/units`、`PUT .../units/:unitId`、`DELETE .../units/:unitId`；
  - 会员：`GET /api/store/members/:id` + `GET /api/store/members/:id/orders`、`POST /api/store/members/manage`、`PUT /api/store/members/:id`、`POST /api/admin/members/:id/points/adjust`、储值卡 `GET /api/admin/store-value-cards?customerId=`、`POST /api/admin/store-value-cards`、`POST /api/admin/store-value-cards/:cardNo/recharge`；
  - 供应商：`GET/PUT /api/admin/suppliers/:id`、`POST /api/admin/suppliers`。
- 三张详情页（`render/zx_product_detail_page.dart`、`zx_member_detail_page.dart`、`zx_supplier_detail_page.dart`）不再以内置示例数据作为业务数据源：按真实 ID 读取；读取 403/5xx/超时展示真实错误态 + 重试且不清会话，404 展示不存在空态，401 统一 `ZxAuthService.expireSession()` 清会话并回调登录页收口；写入（保存/新增/充值/积分调整/状态）以服务端响应为准，失败保留草稿并提示真实错误，成功后再按服务端回报刷新。401 真实入口收口已接到：主壳商品详情入口 / 主壳功能页商品入口（`onSessionExpired: _handleSessionExpired`）、`main.dart` 供应商/会员路由（`_handleSessionExpiredFromRoute` 清栈回登录页）；401 后商品详情同步退出加载态。
- 商品保存按后端接口分别提交：商品主档、SKU 单价、SKU 基础信息、单位链增/改/删、SKU 条码；单位链映射以商品 `unit` 为主单位，不把主单位误标为基础单位；主单位/换算因子修改后开单结算读取新的主单位价格。
- 商品主档保存字段对齐 H5/后端 `updateProduct` schema：`brand`/`category`（名称字符串）、`mainImage`、`isNew`、`isRecommend`、`enabled`、`shelfLifeOn`、`batchOn`、`unit`、`specs`、`origin`、`alcoholContent`、`saleChannels`、`status`；不再发送 `brandName`/`categoryId`/`marketingTags`；营销标签 dirty 时走独立 `PUT /api/admin/products/:spuId/marketing-tags`（`{tags: string[]}`）；`updateSku` 仅 dirty 时最小提交 `traceEnabled`/`warningThreshold`，不发 `skuName`/`boxUnit`/`boxRatio`，不清空既有 SKU 箱规格。
- 供应商历史单据/应付改读真实接口：`GET /api/admin/suppliers/:id/purchase-orders`（`order_no`/`payable_amount`/`order_status`/`created_at` 原始行映射）与 `GET /api/admin/suppliers/:id/stats`（`totalAmount` = 应付账款，`orderCount`）；`GET /api/admin/suppliers/:id` 仅取供应商字段 + contacts。
- 会员等级改读真实配置：`GET /api/admin/members/levels/config`（按 `minPoints` 排序、`status` 过滤启用）；等级名、进度、距下一级、升级规则均由真实配置计算，不再使用 `zxDemoMemberLevels`；配置不可得时以会员自身 `levelName` 兜底。
- 主壳商品入口不再回退 `20001` 示例 ID：缺 ID 时展示“商品不存在或已失效”；选择商品/开单页样本数据保持既有已验收行为，不在本卡范围。
- 测试：`test/zx_master_api_test.dart`（17：三页真实请求与映射、新增/更新/充值/积分/单位链增改删/条码，另加商品保存契约/zod strip/标签独立端点/SKU 最小提交、真实会员等级配置、供应商 purchase-orders/stats）、`test/master_data_wiring_test.dart`（12：三页 401/403/5xx/超时/404 空态/重试/保存失败保留草稿、13 个 golden 字节哈希零变更，另加真实入口 401→登录页（主壳商品入口、主壳功能页商品入口）、商品保存 H5 契约页级断言与标签 dirty 独立端点/箱规格保留、供应商历史单据/应付、会员真实等级配置）；既有会员/供应商/商品详情页面级测试经脚本化 HTTP 边界（`test/support/zx_master_fixture.dart`）运行（fixture 按后端 zod strip、updateSku 覆盖语义、purchase-orders/stats、levels/config 真实契约模拟），13 个既有 golden 零变更。
- `zx_main_shell.dart` 本卡仅注入详情页 `api/authService`/401 收口回调并移除示例 `20001` 回退（无视觉/布局改动），当前哈希 `D94D6286DFDBC84ADA0358CFD50F426649AD9FEFCB4FF8E76AA9D481135308C6`；`auth_service_test.dart` 的哈希断言随之更新。

### 订单管理 / 订单详情真实接线（MS-MOB-NATIVE-ORDER-WIRING-01）

- 新增 `lib/src/api/zx_order_api.dart`：
  - 订单管理列表按 H5 `orders.vue` 同源来源读取：`GET /api/admin/bills/history`（主单据聚合）、`GET /api/store/sale-bills`（销售单含 `customerType`/`businessStatus`/`collectionStatus`）、`GET /api/store/sale-returns`、`GET /api/admin/receipts`、`GET /api/admin/purchase-returns`（裸数组）、`GET /api/admin/payments-new`、`GET /api/admin/instant-retail/orders`；排序/分页/分类与子标签/平台筛选/状态属性筛选/日期分节与分节计数全部来自真实响应，不再以 `zxDemoOrderManageItems` 作为业务数据源；
  - 只读单据详情与 H5 `loadDocumentDetail` 同源：销售单 `/api/store/sale-bills/:billNo`、销售订单 `/api/admin/orders/:orderNo`、销售退货 `/api/store/sale-returns/:returnNo`、收款单 `/api/admin/receipts/:receiptNo`、采购单 `/api/admin/purchase-orders/:orderNo`、采购退货 `/api/admin/purchase-returns/:returnNo`、付款单 `/api/admin/payments-new/:paymentNo`（另兼容采购入库详情）；主表字段/单位链快照明细/金额/状态/往来单位/关联源单（`writeoffs`、`sourceBillNo`）按真实返回映射；
- `ZxOrdersPage`：`api`/`authService`/`onSessionExpired` 接入；首载、空态、错误（403 无权限/5xx/超时）、重试、加载更多失败重试、401 清会话回登录页；点击卡片进入真实单据详情（销售单 → `sale_ticket` 只读详情，其余 → 对应单据类型只读详情；即时零售仍按 H5 提示即将开放），返回后保留筛选并刷新；
- `ZxDocPage(detailMode)`：真实详情加载/错误/404/空单号状态与重试，401 统一 `expireSession()` 并回调一次；详情只读（不显示添加商品/扫码，底部「修改/完成开单」仅提示「当前为只读详情，不支持修改」，不写本地草稿、不调用任何写接口）；`ZxOrderDetailPage` 改为真实 `sale_order` 详情；`main.dart` 的 `/pages/orders/orders` 与 `/pages/orders/order-detail` 路由注入 `api`/`authService`/`onSessionExpired`；
- 本机单据阶段：新增 `lib/src/form/doc_flow_stage_store.dart`（对齐 H5 `getDocFlowStage`，只读）；订单管理与详情读取本机阶段，无本机记录时按服务端真实状态推导；本卡不接开单页写入，阶段写入随交易接线卡补齐；
- 删除 `lib/src/form/order_detail_data.dart`（旧示例订单详情）；`order_manage_data.dart` 的 `zxDemoOrderManageItems` 仅保留给四大开单页既有已验收样本数据（不在本卡范围）；
- 既有 13 个 golden 零变更：`test/form_golden_test.dart` 的订单详情视觉基线注入固定数据仅验证版式；订单管理视觉基线经真实契约 fixture + 本机阶段种子渲染；其余来源/状态/401 行为全部由 `test/orders_manage_test.dart`、`test/order_wiring_api_test.dart`、`test/order_detail_wiring_test.dart` 经 `ZxApiClient → ZxOrderApi → HTTP` 覆盖（`test/support/zx_order_fixture.dart` 按后端契约返回 JSON）。

### 四大交易开单与收付款/退货真实接线（MS-MOB-NATIVE-TRANSACTION-WIRING-01）

- 新增 `lib/src/api/zx_trade_api.dart`：
  - 选择源真实端点（经 `ZxApiClient`：Bearer / X-Tenant-Id / CSRF / 超时 / 401）：客户/会员 `GET /api/admin/members`、供应商 `GET /api/admin/suppliers`、门店 `GET /api/admin/system/stores`、销售单 `GET /api/admin/sale-bills`、采购订单 `GET /api/admin/purchase-orders`、应收 `GET /api/admin/receivables`、应付 `GET /api/admin/receivables/payables`；
  - 提交载荷与 H5 同源：销售 `POST /api/store/sale-bills`（同 SKU 多行不合并、0 元赠送保留、动态单位链 `inputUnit/inputQty/inputFactor/mainUnit/mainFactor`）、采购 `POST /api/admin/purchase-orders` + `/:orderNo/submit`、入库 `POST /api/admin/purchase-in-stocks`（snake_case + `order_no`）、收款 `POST /api/admin/receipts`、付款 `POST /api/admin/payments-new`、销售退货 `POST /api/store/sale-returns`、采购退货 `POST /api/admin/purchase-returns`、暂存 `POST /api/store/hold-orders`、核销 `POST /api/admin/receipts/:receiptNo/writeoff` 与 `POST /api/admin/payments-new/:paymentNo/writeoff`（入参为服务端 receivableId/payableId）；
  - `ZxTradeEndpointResolver` 把 outbox 的 (formKey, operation) 映射到真实端点；`HttpSyncTransport` 扩展服务端单号提取（billNo/orderNo/receiptNo/paymentNo/returnNo/return_no/stock_no/holdNo）；默认运行时已接入该解析器；
- `zx_doc_page.dart`：非详情态打开即经真实接口加载选择源（客户/供应商/门店/应收应付/原单），选择器不再使用 `kDocCustomers`/`kDocSuppliers`/`zxDemoStores`/`zxDemoOrderManageItems`/`zxDemoProducts`；401 统一 `expireSession()` 并回登录页（未注入回调时自建登录页路由）；403/409/422/5xx/超时不误清会话；
- 状态机写入：完成开单 → 真实创建销售单（服务端单号写入 `zxDocFlowStages` 并进入销售单/拣货/配送/收款阶段）；采购完成开单 → 创建并提交采购单进入验收，完成验收转采购入库，完成入库 → `POST /api/admin/purchase-in-stocks` 成功后按 `stock_no` 回读真实 `stock_status`，仅 `COMPLETED` 才提示已完成入库并跳转付款单；收款/付款/退货按单据类型提交真实接口；
- 静默提交：写入经 `SyncService.submit`（稳定幂等键 `zxLocalDocs.stableIdempotencyKey(formKey, clientId, operation)`，重复点击/超时重试/队列补传保持同一业务尝试；被业务拒绝后下一次主动重试换新尝试键，但 `PAYLOAD_MISMATCH` 冲突不换键重下）；`HttpSyncTransport` 解析服务端 `X-Idempotency-Replayed: true` 并重放原响应与同一正式单号，`IDEMPOTENCY_IN_PROGRESS` 409 保留同键退避重试；离线可靠入队、网络恢复/前台/登录自动补传；服务端单号与核销结果以响应为准，失败不伪造成功；无应收/应付记录时提示「未匹配到可核销的应收记录/应付记录」，不视为已结清；
- 测试：新增 `test/trade_wiring_test.dart`（58 项：载荷、真实端点契约、页面写入闭环、401/409/422/5xx、离线入队/恢复补传/幂等/应用重开、真实主数据来源、R1–R4 返工回归、G2-R1 入库状态回读与异常路径、G2-R2 服务端幂等协议）；新增 `test/support/zx_trade_fixture.dart`（测试侧按后端契约返回 JSON，不进入 lib）；`page_level_test.dart` / `purchase_create_test.dart` / `returns_test.dart` / `settlement_test.dart` 改为经 fixture 运行真实接线；`auth_service_test.dart` 的「未映射端点」改用仍未接线的 `inventory.adjust`；全量 **320** 个测试通过（另有 1 项真实隔离后端联调用例在无环境时跳过），13 个既有 golden 字节零变更，`zx_main_shell.dart` 哈希不变。
- 门1第1轮返工 R1–R3（2026-12-25）：
  - R1：`HttpSyncTransport` 服务端单号提取补 `purchaseNo`（真实 `POST /api/admin/purchase-orders` 返回 `{purchaseNo}`）；fixture 改回 `{purchaseNo}`，测试断言能取号并提交到 `/api/admin/purchase-orders/:purchaseNo/submit`；
  - R2：`fetchPurchaseOrders` 按真实列表字段 `status`/`createdDate` 解析（无 `supplierId`/`createdAt`）；`ZxOrderDocDetail` 承接详情真实 `supplierId`；`_pickSourceBill`/`_hydrateSourceBill` 优先用详情 id，其次按真实供应商列表名称匹配，`partyId<=0` 不覆盖已选值；
  - R3：`fetchSaleBills` 不依赖列表不存在的 `customerId`；`ZxOrderDocDetail` 承接详情真实 `customerId`；`_pickSourceBill`/`_hydrateSourceBill` 优先用详情 id / 按真实客户列表名称匹配，`customerId<=0` 不覆盖已选值；
  - fixture 改回真实字段形状（销售单列表无 `customerId`、采购订单列表无 `supplierId/createdAt/orderStatus`、采购创建响应 `{purchaseNo}`、两类详情补真实 id）；新增 6 条回归测试（purchaseNo 取号、采购订单/销售单列表映射、采购退货选原单后 supplierId 保留且可提交、付款单源单直达可提交、收款单源单直达可提交）。
  - R4（第2轮门1复核退回，`customerName` setter 把真实 customerId 清 0）：`applyCustomerByName` 找不到客户且未带 `customerType` 时保留已写入的非零 `customerId` 并跳过重定价（无法判定价格档不误判零售）；`_hydrateSourceBill` / `_pickSourceBill` 在命中真实客户列表时补写 `customerType`；`currentCustomer` / 重定价使用非空 customer。新增 4 条回归：模型层「非示例客户名 + 无 customerType 保留 customerId」「带 customerType 保留 id」、`sale_receipt?source=` 非示例真实客户名源单直达可提交（body customerId=4901）、`sale_return` 不先选客户直接选原单（非示例真实客户名）可提交（body customerId=4901）。
- 门2返工 G2-R1（采购入库状态失真，2026-12-25）：
  - `ZxTradeApi.fetchPurchaseInStock(stockNo)`：`GET /api/admin/purchase-in-stocks/:stockNo` 回读真实 `status`；`ZxInboundState` 映射 PENDING→待审核（未生效）、PARTIAL→部分入库、COMPLETED→全部入库、VOIDED→已作废、其余 unknown；
  - `_completePurchaseInbound`：`POST /api/admin/purchase-in-stocks` 成功后必须按服务端 `stock_no` 回读；非 `COMPLETED` 时如实提示并停留（不写 `zxDocFlowStages` 3、不跳付款单、不称「已完成入库」）；回读失败提示「入库单已创建，但状态回读失败，请稍后核对」；只有回读为 `COMPLETED` 才提示「已完成入库」并跳转付款单；
  - fixture `GET /api/admin/purchase-in-stocks/:stockNo` 返回状态（默认 PENDING，可按测试设置 PARTIAL/COMPLETED/VOIDED）；`GET /api/admin/purchase-in-stocks/:stockNo` 回读；
  - 测试：PENDING→待审核且不跳付款单（原「POST 成功即跳付款单」错误口径已改）、PARTIAL→部分入库不跳转、COMPLETED→提示已完成入库并跳付款单、回读 5xx→提示回读失败不跳转、VOIDED→提示已作废；状态映射单测；`purchase_create_test` 的采购入库直达用例改为 PENDING 待审核口径；M13 mutation：PENDING 强制当已完成必须点名红。
- 门2最终收口 G2-R1/G2-R2（`MS-MOB-NATIVE-TRANSACTION-WIRING-FINAL-01`，基于统一候选 `49c08113`）：
  - G2-R1 补足 401/403/404/409/5xx/超时/缺失状态字段与状态变化后再次回读，失败保留待重试不误跳转，本页无审核动作不调用 approve；
  - G2-R2：`ZxApiResponse.headers` 透传、`SyncPushResponse` / `SyncDispatchResult` / `OutboxRecord` 记录 `replayed` 与 `serverReplayed`，`SyncEngine` 修复 pending→succeeded 返回 `serverId`；`OutboxStore.findByIdempotencyKeyForTenant` 按 `(tenant, key)` 隔离本地幂等；409 `PAYLOAD_MISMATCH` 不换键、UI 显示冲突不称成功，409 `IDEMPOTENCY_IN_PROGRESS` 同键退避重试；
  - 联调证据：`test/real_backend_chain_test.dart`（无环境时跳过）+ 证据目录 `scripts/run-real-chain.mjs` 在真实隔离 MariaDB/Redis/backend 上按移动端真实请求头/载荷验证 7 类端点串行重放、并发同键只落一单、异载荷 409、跨租户同键、401/403 不占键与采购入库真实 `PENDING` 状态回读；口令/令牌不入证据，临时目录在 `ZXQL-WORK/tmp` 并已清理。

## 二·补五、主题中心统一管理（ZxThemeCenter）

- **唯一真源**：`lib/src/render/zx_theme.dart` 的 `ZxThemeCenter` 是所有原生页面视觉与动效的唯一真源；`ZxFormApp` 通过 `ValueListenableBuilder` 在运行时整体重建主题。可用 `ZxThemeCenter.apply(...)` 整套切换，或用 `ZxThemeCenter.update(...)` 单项调整后全站同步生效。
- **统一页头**：全部主要页面使用 `lib/src/render/zx_page_header.dart` 的 `ZxPageHeader` 通栏页头；背景、底边、安全区、返回热区、图标尺寸与标题样式均由 `pageChrome` / `typography` 控制。无右侧操作时标题保持整栏居中；有右侧状态/按钮时按真实槽位避让，标题在剩余空间居中，绝不与状态胶囊或右侧按钮重叠。
- **底布、卡片与表面**：`ZxPageChromeTheme` 控制页面底布、页头底布与底部导航；`ZxCardThemeTokens` 控制卡片背景、描边、语义圆角与阴影组；`ZxSurfaceThemeTokens` 控制弹层、底部操作栏、悬浮栏、输入/控件底、开关滑块、遮罩与浮层阴影。页面不得直接写死 `ZxColors.surface`、白色卡片底或中性表面灰。
- **字号与间距**：`ZxTypographyTokens` 提供 7 档字号、页头/卡片语义样式与全局 `textScale`；`ZxSpacingTokens` 提供间距档位、页面边距、卡片间距以及输入/面板/弹层/按钮/胶囊圆角；卡片语义圆角由 `ZxCardThemeTokens` 单独管理。H5 精确几何值集中定义在令牌中，页面只按语义引用。
- **动效与交互**：`ZxMotionTokens` 统一管理全部时长、缓动曲线、按压缩放比例、启动/登录转场、AI 环与图表脉冲、卡片/列表错峰、弹层/面板、搜索防抖、骨架与页面路由；页面不得再出现裸 `Duration(milliseconds: 数字)`、`Curves.*` 或 `Cubic(...)`。
- **治理守卫**：`test/theme_center_governance_test.dart` 扫描 `lib/src/render`、`lib/src/pages`、`lib/src/splash`，阻止重新引入硬编码表面色、动效时长/曲线或绕过统一页头的页面；`test/theme_center_test.dart` 验证运行时切换主题可同步改变底布、页头、卡片、弹层表面、输入底、字号、按压缩放与页面转场。

## 三、目录结构

```
lib/
├── main.dart                          # App 入口 + 启动→登录→表单入口导航
└── src/
    ├── form/                          # 纯 Dart 表单模板/模型/规则/主数据
    │   ├── form_definition.dart       # ZXForm 模板契约（字段/分区/规则/变体）
    │   ├── form_templates.dart        # 9 类表单模板注册（逐字对齐 H5）
    │   ├── form_expr.dart             # 规则表达式白名单求值
    │   └── form_controller.dart       # 运行时模型/校验/单位换算/草稿仓
    ├── render/                        # Flutter 原生渲染层
    │   ├── zx_form_view.dart          # 表单页壳（分区卡片/状态/底栏/保存提交）
    │   ├── zx_form_field.dart         # 字段模板集（含富字段）
    │   ├── zx_form_line_items.dart    # 商品明细销售变体
    │   ├── zx_form_sheets.dart        # 商品/往来/扫码弹层
    │   ├── zx_form_entry.dart         # 功能页开单入口
    │   ├── zx_doc_page.dart           # 四大开单页（create-sale.vue 真源）
    │   ├── zx_product_detail_page.dart# 商品详情页（product-detail.vue 真源）
    │   ├── zx_products_page.dart      # 商品主页面（products.vue 真源）
    │   ├── zx_profile_page.dart       # 我的主页面（profile.vue 真源）
    │   ├── zx_ai_page.dart            # AI 实时对话（ai-chat.vue 真源）
    │   ├── zx_form_primitives.dart    # 按压/开关/Toast
    │   ├── zx_page_header.dart        # 统一通栏页头/标准卡片/页面转场
    │   └── zx_theme.dart              # 主题中心（底布/表面/卡片/字号/间距/动效）
    ├── pages/
    │   └── zx_main_shell.dart         # 经营/商品/AI/功能/我的五页 + 胶囊底栏
    └── splash/                        # 启动页/登录页（原生 Hero morph）
```

## 四、端到端演示（五页 Tab → 开单/详情）

打开 App 后：启动页 → 登录页 → 五页 Tab（经营 / 商品 / AI / 功能 / 我的）→ 点击「销售开单 / 采购开单 / 收付款 / 退货单」等入口，或从商品页进入商品详情。
表单页结构、字段顺序、按钮文案与 H5 真源逐字对齐：

1. **销售开单**：客户、当前门店、单据日期、配送方式、交货日期、备注、是否含税、税率、商品明细、金额汇总；底部「保存 / 转销售单」。
2. **采购开单**：供应商、门店、单据日期、到货日期、是否含税、税率、备注、商品明细、金额汇总；底部「保存 / 转入库单」。
3. **收款单**：客户、收款方式 chips、收款日期、收款金额、备注、待核销/本次核销/预付款抵扣/实收金额；底部「保存 / 确认收款」。
4. **库存调整/盘点**：盘点模式隐藏明细，调整模式显示明细；单位换算、0 元赠送、手填价保护均按 H5 口径。

商品选择（H5 selectionMode 选择商品页）、往来选择、扫码录入均提供原生页面/弹层；保存写入内存草稿仓，不伪造服务端写入。

## 五、验证与证据

```bash
cd app-native
flutter analyze          # No issues found
flutter test             # 568 passed / 1 skipped（真实隔离后端联调需环境变量，默认跳过）
flutter build apk --release
```

- `test/form_layout_test.dart`：模板字段/分区顺序、11 类模板注册、变体隐藏、规则表达式、单位换算、0 元赠送、客户重定价、显隐切换、校验、页面渲染结构。
- `test/startup_transition_test.dart`：morph-flight 飞行中表单不可见、640ms 揭示、无整页 scale。
- `test/login_session_widget_test.dart`、`test/auth_service_test.dart`、`test/startup_restore_widget_test.dart`、`test/legal_document_test.dart`：注册页精简字段与协议勾选门禁、本地协议页加载、登录账号记忆、离线会话与用户缓存恢复。
- `test/form_golden_test.dart` + `test/goldens/`：销售/采购/采购入库/收款/付款/退货页 390×844 视觉基线。
- `test/purchase_create_test.dart`：采购开单四步流转/验收锁定/采购入库阶段切换/批次能力联动/共享壳层尺寸与按压反馈/校验与创建入库后 PENDING 待审核口径。
- `test/settlement_test.dart` + `goldens/form-receipt.png` / `form-payment.png`：收付款开单分组切换、客户/供应商联动待核销单据与不可核销状态过滤、核销金额联动、预付款抵扣、付款方式内联下拉、source 路由流转与空态纯立方体图标。
- `test/returns_test.dart` + `goldens/form-return.png` / `form-pur-return.png`：退货单分组切换、去掉顶部关联原单、客户/供应商在上与关联销售单/关联采购订单按类型筛选及不可退状态过滤、选中带出往来单位与商品明细、退货原因/仓库与应收应付汇总。
- `test/member_detail_test.dart` + `goldens/member-detail-view.png` / `member-detail-new.png`：会员表单查看/编辑/new=1 新增、概览/基本信息/会员等级/标签备注/状态/历史单据、系统拨号、充值/调整积分弹窗与单据明细浮层。
- `test/supplier_detail_test.dart` + `goldens/supplier-detail-view.png` / `supplier-detail-new.png`：供应商表单查看/编辑/id=new 新增、概览/基本信息/结算信息与银行卡/备注/状态/历史单据、系统拨号、单据明细浮层。
- `test/page_level_test.dart`：8 类开单页按钮/字段/门店卡/汇总与状态流转、商品列表/选择商品页、商品详情九段分区/单位链/价格矩阵/派生/底栏、无本地文案断言。
- `test/products_page_parity_test.dart` + `goldens/products-page.png`：商品主页面 390×844 几何/父子分类树/右侧操作行/商品卡规格与库存三态/加载延迟/空错重试/搜索清除/扫码命中与未命中/按压与错峰入场/选择商品模式回归。
- `test/ai_page_parity_test.dart` + `goldens/ai-page.png`：AI 页 390×844 顶部栏/欢迎气泡/快捷胶囊/底部输入栏（聚焦展开两行、1–6 行自适应、180ms 高度过渡、输入区无内层填充文本框、附件菜单锚点与点击外部收起、H5 SVG 图标）、模型与作用域请求、停止生成、错误重试、多会话持久化、图片附件、工具预览确认/取消、语音识别/播报、客服模式与抽屉/按压动效。
- `test/functions_page_parity_test.dart` + `goldens/functions-page.png`：功能页 390×844 分组/几何/权限门/搜索无内层填充/入场与按压动效，H5 SVG 紧凑弧线标志位逐项解析、全部功能图标不截断不越界。
- `test/orders_manage_test.dart` + `test/goldens/orders-manage.png`：订单管理真实读取（页头/三分类/子标签/搜索 300ms 防抖/筛选组内 OR 组间 AND/日期分节卡片/统一流转链/首载加载更多空态下拉刷新/详情返回保留筛选/入场动效与按压缩放/403/5xx/超时/401/真实命名路由 401 回登录页）。
- `test/profile_page_parity_test.dart` + `goldens/profile-page.png`：我的页 390×844 页头/账号卡/营业状态/快捷入口/门店管理与系统分区、配置读取失败非阻断提示与重试、权限门与路由接线、角色文案、按压缩放与状态点呼吸动效、两段确认退出。
- `test/order_wiring_api_test.dart`：订单列表多来源端点/映射契约与 7 类单据只读详情真实读取、404/空单号/未知类型。
- `test/order_detail_wiring_test.dart`：只读详情真实字段/商品行/单位链/只读动作不发写请求、404/空单号/401/403/5xx/超时重试。

## 六、边界（诚实标注）

- 当前是**纯原生 Flutter**，不再混用 H5 页面；登录/注册/MFA/会话恢复、经营/商品/我的三页与商品/会员/供应商三张详情页已接真实后端接口；开单业务表单页的样本数据与同步端点映射仍留待后续接线卡。
- 运行需注入 API 地址：`flutter run --dart-define=ZX_API_BASE_URL=http://<host>:<port>`（不注入则认证请求失败关闭并提示“服务暂不可用”）。
- 默认 HTTP 同步传输对未映射的业务单据保持待处理（`SYNC_ENDPOINT_UNMAPPED`），不视为服务端已落单。
- `zx_main_shell.dart` 仅保留五页顺序接线与 AI 页 serviceMode 入口，无底栏视觉/布局/文案/顺序/动效改动；LF 规范 SHA-256 为 `7D71B81AEFF87962EC4A8F229AD6096116FA957DE3C066C873ADB0B83B106785`；18 个 golden 基线由测试逐项校验。
- 完整隔离后端链路仍未实测（`BLOCKED/UNVERIFIED`）；页面数据在接口失败/未登录时不回退示例数据，展示真实错误/空态并可重试。
- 表单模板与校验以 H5 真源为目标，但真实服务端字段库、权限码、幂等提交、同步队列仍需后端对接。
- 相机扫码为 Android 原生 Camera 预览 + ZXing 实时连续解码（`ZxScannerActivity`，无需拍照确认）；图片上传、蓝牙打印等硬件能力已接真实平台通道（见 §八）；其他平台尚未实测。
- 发布候选版本已统一为 `1.0.8 / 108`、正式包名 `com.zhixiang.app`（沿 1.0.4–1.0.6 历史发布口径；APP 备案/网安备案尚未办理，不构成备案完成证明）；内部 namespace/源码包名/MethodChannel 前缀保留 `com.zhixiang.zxform_engine`。正式签名只接受业主授权 keystore（环境变量注入，缺失则 release 任务 fail-closed 报 `BLOCKED_RELEASE_SIGNING`），绝不回退 debug 签名。

## 七、技术约束

- Flutter 3.50.3 / Dart 3.14.3；Android SDK platform 36 / 37。
- 使用 `material_ui` 兼容包消除 Flutter 3.50 弃用告警；`flutter analyze` EXIT 0。
- 业务依赖尽量收敛在 `form/`（纯 Dart）与 `render/`（Flutter UI）。已验收原生核心页保持纯 Flutter 渲染；长尾 H5 页面统一走 §八 的混合 WebView 容器与 Bridge，不按页面复制 WebView、不在原生业务层直接依赖 WebView 插件。

## 八、通用混合 WebView 容器与平台能力桥（MS-MOB-HYBRID-WEBVIEW-SHELL-01）

- **唯一容器**：`lib/src/hybrid/zx_hybrid_container.dart`（`ZxHybridWebViewContainer`），提供 loading / ready / empty / error / retry、URL 白名单与危险协议拦截、外链拦截、返回键与 WebView 历史、安全区/键盘避让、受控上下文注入。受控入口路由：`/hybrid/webview?url=...`（`lib/main.dart`）。
- **平台适配层**：业务层只依赖 `lib/src/hybrid/hybrid_ports.dart` 的 `ZxWebViewAdapter` / `ZxHybridSessionProvider` / `ZxPlatformCapabilityPort`；仅 `android_webview_adapter.dart` import 官方 `webview_flutter`（4.14.1，minSdk 21），后续 HarmonyOS 可替换同一接口。真机 WebView 运行时已在真实 Android 设备（含最终 APK）验证：列表/加载失败→重试、Bridge 断开与混合启动失败安全态（见中央工作区任务证据）；自动化用 `FakeWebViewAdapter` 覆盖逻辑。
- **URL 策略**：`webview_policy.dart` 拒绝 `javascript:`/`data:`/`file:`/`intent:` 等危险协议、未登记 host、含凭据 URL、控制字符；仅 HTTPS 白名单（`--dart-define=ZX_HYBRID_ALLOWED_HOSTS=...`，默认空 fail-closed）或受控资源包 `zx-bundle://assets/`。
- **版本化 Bridge（v1）**：`bridge_protocol.dart` 协议 `zx://native/<service>/<method>?requestId=...&...`；白名单 15 个方法（handshake/getContext/refreshTicket/phone.dial/scanner.scan/printer.print/share.share/filePicker.pick/filePicker.download/camera.capture/push.register/storage.secureGet/securePut/cache.get/put）；握手后才可调用；入参 schema 严格校验；未知方法/版本错配/越权租户门店/能力不可用/超时均返回结构化错误码（`UNKNOWN_METHOD`/`VERSION_MISMATCH`/`INVALID_ARGUMENT`/`CONTEXT_FORBIDDEN`/`UNAVAILABLE`/`TIMEOUT`/`UNAUTHORIZED`），不返回假成功。禁止 eval/反射/任意脚本，仅固定模板注入与投递。
- **会话与短票据**：原生壳持有长期会话；H5 仅经 Bridge 取白名单上下文（theme/priceDecimals/qtyDecimals/tenantId/storeId/locale）+ 短时票据（默认 5 分钟，内存态）；长期 accessToken/refreshToken/csrfToken 经白名单严格丢弃、不写 URL/日志；401 经 Bridge 通知原生清会话并回登录页（1.5s 去抖去重）。
- **统一平台能力**：`zx_platform_capability_hub.dart` + `platform_capabilities.dart` 是唯一共享入口，Android 侧集中实现于 `MainActivity.kt` / `ZxBluetoothPrinter.kt` 的 `com.zhixiang.zxform_engine/platform` 通道（页面不直接持有 MethodChannel）：
  - **真实可用**：`phone.dial`（ACTION_DIAL）、`scanner.scan`（`ZxScannerActivity` 连续录码：申请 CAMERA 后打开后置 Camera 预览（优先 1920x1080、双回调缓冲），逐帧旋转 Y 平面交 ZXing `MultiFormatReader` 自动识别，无需快门/确认；同一条码在 1.5s 内命中至少 2 次才收录，过滤单帧误读；识别后不关闭页面，继续累计最多 200 个条码，点「完成（N）」由销售开单逐个查 `by-barcode` 自动加入商品；同一码在本次连续扫码会话内只计一次（防止镜头失焦/抖动重复累加；数量在明细行内 +/- 调整，或退出后重新发起扫码），不同条码可直接连续录入；取消/权限拒绝/相机失败如实返回并回退手动录入；`scanner.scan` 结果 `{available,code,codes,formats,source:"preview"}`；手动兜底为独立底部弹层，带拖动条/图标/键盘避让/可滚动，不再溢出）、`printer.print`（`action=status/search/connect/disconnect/preview/print` 走真实蓝牙 SPP/RFCOMM + ESC/POS 58mm 热敏 / ESC-P 80mm 针式指令；无 action 时保留 Android 系统打印设置/A4 对话框作为附加能力）、`share.share`（ACTION_SEND chooser）、`filePicker.pick`（ACTION_OPEN_DOCUMENT）、`filePicker.download`（http/https 保存到应用私有目录）、`camera.capture`（MediaStore.ACTION_IMAGE_CAPTURE + 商品主图 multipart 上传；声明 CAMERA 后先申请相机权限再启动系统相机）。`camera.capture`/`filePicker.pick` 的 `available` 以真实回调结果为准：取消返回 CANCELLED，不伪报成功。
  - **业务扫码分流（`lib/src/render/zx_camera_scan.dart` 统一调用相机预览，按场景处理）**：商品 Tab 顶部扫码查询 → 单次识别，直接 `by-barcode` 查询展示，不提供手动输入框；销售/采购等开单商品明细「扫码」→ 连续录码，点「完成（N）」后逐个 `by-barcode` 自动加入明细；追溯码 → 连续录码后批量追加（手动兜底仅相机不可用/失败时出现）；物流单号、商品详情主条码与单位条码、通用表单单位条码 → 单次识别自动回填；库存调整/盘点等通用表单扫码 → 连续录码并优先真实 `by-barcode` 商品。商品 Tab 不弹手动输入；其他入口用户主动取消不强行弹手动框，相机不可用/失败才回退底部手动录入（可滚动、键盘避让）。单次/连续由 `scanner.scan` 的 `continuous` 参数传给原生。
  - **明确不可用**：`push.register` 未接入真实推送服务商（JPush/HMS/FCM）与后端 token 注册，能力矩阵为 `unavailable`，调用返回 `消息推送服务未配置（未接入推送服务商），暂不可用`，不再发送本地演示通知、不显示「消息通知已开启」；`storage.secure`、`cache` 仍 `unavailable`。
  - **外部边界**：实体打印机纸张出票、外部推送到达等外部结果以真机证据为准；无实体设备时标 `BLOCKED/UNVERIFIED`，不以系统 A4 对话框、本地通知或拍照取图冒充。
- **H5 客户端**：`app-mobile/src/native-bridge/{contract,index}.ts`；测试 `app-mobile/tests/native-bridge/bridge-contract.spec.ts`（vitest，12 项）。
- **测试**：`test/hybrid/`（策略 / 会话 / 能力 / Bridge / 容器 Widget / 源码边界 / 返工接线与请求体归一）；既有 13 个 golden 零 diff；`zx_main_shell.dart` 仅保留业主授权的最小既有入口 onTap/导航/能力回调接线（无视觉/布局/文案/顺序/动效改动）。真实设备验收证据、最终 HEAD/APK 绑定与未验证边界以中央任务卡和证据目录为准。

## 九、发布候选与正式签名（MS-MOB-HYBRID-RELEASE-01）

- 目标版本：Flutter/H5 统一 `1.0.8 / 108`；`pubspec.yaml` 的 `version: 1.0.8+108` 是 Android versionName/versionCode 的来源，H5 四处版本见 `app-mobile/package.json`、`manifest.json`、`src/manifest.json`、`src/config/version.ts`。正式 `applicationId`/APK manifest packageName 固定为 `com.zhixiang.app`（沿 1.0.4–1.0.6 历史产品发布口径）；内部 `namespace`、Kotlin 源码包与 MethodChannel 前缀仍为 `com.zhixiang.zxform_engine`，不得随正式包名改动。
- 正式签名证书目标：使用的正式 keystore 证书 SHA-256 必须与 1.0.6 既有 `com.zhixiang.app` 生产证书 `9cc5b46ea41685d008e66d300485dac6110826b0ee3136cda6ea487bf6742d2c` 一致（`9C:C5:B4:…:2D:2C`）；不一致必须停止并回报，不得同包名不同签名覆盖升级或伪造一致性。
- 正式签名仅从本机环境变量读取，keystore/别名/口令均不进入代码仓、日志或证据：
  - `ZX_ANDROID_RELEASE_STORE_FILE`：业主授权 keystore 的受控本机路径（必须存在）
  - `ZX_ANDROID_RELEASE_STORE_PASSWORD`
  - `ZX_ANDROID_RELEASE_KEY_ALIAS`
  - `ZX_ANDROID_RELEASE_KEY_PASSWORD`
- 缺少上述任一正式签名输入时，任何含 `Release` 的 Gradle 任务在配置期抛 `BLOCKED_RELEASE_SIGNING`，不会回退 debug 签名，也不会产出可冒充正式包的 APK。
- release APK 必须使用受控生产编译参数（不含 debug loopback）：`ZX_API_BASE_URL=https://api.onepan.cn`、`ZX_H5_BASE_URL=https://m.onepan.cn`、`ZX_AI_BASE_URL=https://m.onepan.cn/ai-api`；原生端点自带 `/api` 前缀，API 根不能再带 `/api`，否则会拼成 `/api/api/...`。H5 生产构建使用同源 `VITE_API_BASE=/api`，不得包含 localhost/loopback/开发端口/source map。
- 发布候选工具（`app-mobile/scripts/release-candidate.mjs`）：
  - `node scripts/release-candidate.mjs check`：版本单一来源、正式签名 fail-closed、明文/debug 配置、生产地址与原生权限静态检查；
  - `node scripts/release-candidate.mjs generate --release-dir <dir> --h5-build-exit <n> --apk-attempt-exit <n>`：仅从真实最终提交/真实产物生成 `release-manifest.json`；无正式签名时如实写 `BLOCKED_RELEASE_SIGNING`；
  - `node scripts/release-candidate.mjs verify --release-dir <dir>`：独立核对 H5 逐文件哈希/tree SHA、版本、包名、回滚清单、生产授权门与（存在时）APK/签名证书。
- 未获业主九项书面生产授权前不 push/merge/deploy/对外分发；不把 debug APK 或旧候选当 release 证据。消费者结论只能是「可发布候选（待业主生产授权）」或更严格的 `BLOCKED_RELEASE_SIGNING`。
