# ZXForm Engine（移动端原生版）

> Schema 驱动的移动端原生表单引擎——一套渲染引擎 + 有限模板集，单据定义服务端下发，改字段不发版。
> 对应《智享全链 AI 协同与统一表单融合方案 v2.0》§2.5「手机端原生开发」的落地实现。

## 一、这是什么

把 v2.0 方案里"手机端只做 1 个 Schema 渲染器 + 模板集"从文档变成**可运行、可验证的 Flutter 工程**。

| 方案 v2.0 的设计 | 本工程的落点 |
|---|---|
| §2.2 六产物同源 | `schema.dart` — Schema DSL（JSON 可序列化，`toJson`/`fromJson` round-trip 不丢信息） |
| §2.4 骨架注册表 = 标准 API | `engine.dart` — 单一门面，AI 只走这里的受控通道 |
| §2.5 原生渲染器 + 模板集 | `zx_form_view.dart` — 一个递归渲染器 + 11 类字段模板 |
| §3 状态机五要素 | `state_machine.dart` — 迁移 = {前置, 目标, 触发者, 守卫, 门禁} |
| §3.3 AI 动作 = 受控迁移 | `StateMachine.canTransition` — 未声明 ai 的迁移通道不存在 |
| §4.3 fill-if-empty | `form_model.dart` — AI 只填空字段，不覆盖人填 |
| §6.1 确认卡完整交互 | `zx_confirm_card.dart` — 摘要投影 / 可编辑字段集 / 依据 / 批注 / 四动作 |
| §6.2 门禁 L 分级 | `ZxGateLevel` — L1 自动 / L2 确认卡 / L3 强确认 |
| 取价链四级 + 效期三档 | `validator.dart` — `PriceChain` / `ExpiryRules` |

## 二、验证状态（已实际跑通）

```bash
flutter pub get
flutter analyze     # No issues found
flutter test        # All tests passed（44 个测试）
```

- 环境：Flutter 3.0.0 / Dart 2.17.0（沙箱 Linux）
- 44 个测试覆盖：DSL 解析、表达式白名单、联动、fill-if-empty、状态机、门禁、取价链、效期、校验、快照审计、logo 矢量路径解析、启动/登录页结构与交互
- **未做**：APK 打包（沙箱无 Android SDK）——在你本地 Android Studio 执行 `flutter build apk`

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

**导航接线**：`main.dart` 里 `_AppRouter` 按 stage 切换（0 启动 / 1 登录 / 2 工作台），登录成功进销售单 Demo。真机接入时把 `onLoginSuccess` 换成真实鉴权回调即可。

## 三、目录结构

```
lib/
├── main.dart                          # App 入口 + 启动→登录→工作台导航
└── src/
    ├── splash/                        # 启动页 / 登录页（原生）
    │   ├── zx_logo_path.dart          # 「智」字 logo 矢量路径数据
    │   ├── zx_logo_painter.dart       # logo 描边渲染器（CustomPainter）
    │   ├── zx_auth_theme.dart         # 启动登录页配色令牌（靛蓝紫）
    │   ├── splash_page.dart           # 启动页（描边动画 + 自动跳转）
    │   └── login_page.dart            # 登录页（登录/注册 + 校验）
    ├── core/                          # 引擎内核（纯 Dart，UI 无关）
    │   ├── schema.dart                # Schema DSL v1：骨架/字段/联动/迁移/打印映射
    │   ├── form_model.dart            # FormModel/FieldModel，fill-if-empty，来源追踪
    │   ├── expression.dart            # AST 白名单表达式求值（防注入）
    │   ├── linkage.dart               # 联动引擎：依赖图 + 拓扑执行
    │   ├── validator.dart             # 校验引擎 + 取价链 + 效期规则
    │   ├── state_machine.dart         # 状态机五要素 + 审计留痕
    │   └── engine.dart                # 引擎门面（唯一对外入口）
    ├── render/                        # Flutter 原生渲染层
    │   ├── zx_theme.dart              # 主题令牌（视觉零回归）
    │   ├── zx_form_view.dart          # 递归渲染器 + 模板集
    │   └── zx_confirm_card.dart       # 确认卡（人机协同）
    ├── data/sales_order_schema.dart   # 销售单 DSL 样例（服务端下发模拟）
    └── demo/sales_order_page.dart     # 端到端演示页
test/
├── core_test.dart                     # 34 个引擎内核测试
├── splash_test.dart                   # 4 个 logo 矢量路径/渲染测试
└── pages_test.dart                    # 6 个启动/登录页结构与交互测试
```

## 四、端到端演示（销售开单）

打开 App 后点顶部按钮，依次体验 v2.0 §9.1 正常链路：

1. **AI一句话开单** — "给兴盛超市发 20 箱可乐"：AI 填表头（fill-if-empty）→ 扫码插件写明细 → 取价链命中价格方案B → 联动算金额
2. **提交待审** — `draft → pending`，L1 自动，直接留痕
3. **审核（L2确认卡）** — 弹出确认卡：单据摘要 + 来源徽标 + AI依据 + 可改字段 + 批注 + 四动作（放行/修改后放行/驳回/升级）
4. **AI流转拣货** — 展示 AI 可用通道清单，拣货是 L2 AI 动作，同样出确认卡

页面底部有**操作日志**（汇报留痕）和**状态机审计**（谁/何时/从哪到哪/依据/门禁级别），可回查每一步。

## 五、Schema DSL 样例（核心结构）

服务端下发的 JSON 契约（`sales_order_schema.dart` 有完整可运行版本）：

```json
{
  "schemaId": "sales_order_v1",
  "formType": "sales_order",
  "skeleton": "order",
  "statusField": "status",
  "blocks": [ /* 骨架五区块：header/items/summary/confirm/status */ ],
  "fields": [{
    "key": "customer", "type": "select", "required": true,
    "semantic": {
      "aliases": ["客户", "买家", "发给谁"],
      "hint": "从客户库直查，不猜",
      "source": "api:customers"
    }
  }],
  "linkages": [{
    "id": "r_total_amount", "type": "compute", "target": "totalAmount",
    "expr": "sum($items, 'subtotal')", "explain": "明细金额汇总"
  }],
  "transitions": [{
    "id": "t_approve", "from": "pending", "to": "approved",
    "actors": ["human"], "guard": "stockOk && validateAll",
    "gate": "L2", "editableFields": ["discount", "freight", "remark"]
  }],
  "printMappings": [ /* 小票/价签/A4 字段映射 */ ]
}
```

**关键**：`semantic` 是 AI 填入的依据（替代 v1 意图映射翻译层）；`transitions.actors` 决定 AI 有没有这条路；`gate` 决定是否需要停下来问人。

## 六、本工程未覆盖的部分（诚实标注）

对照 v2.0 完整方案，本工程是**移动端引擎内核 + 销售单闭环**，以下需后续接入：

| 未覆盖 | 说明 | 归属 |
|---|---|---|
| 服务端字段库 + 生成管线 | 本工程用 `sales_order_schema.dart` 模拟下发；真实需接 v2.0 §2.1/2.2 的六产物生成 | 后端 |
| 受控 API 直查 | `semantic.source` 已声明（api:customers 等），但求值器未接真实 API；`stockOk` 由 guardCtx 注入 | 后端对接 |
| 打印插件 | `printMappings` 已定义，未接 HiPrint/receiptline | P2 |
| 离线队列 | v2.0 §7 的本地缓存 + 守卫重放未实现 | P2 |
| 知识层 RAG | 属 AI 编排层，不在表单引擎范围 | 另模块 |
| 扫码/签名/金额盘真插件 | Demo 用模拟数据与点击签名，未接硬件 | P1 |
| 新增模板类型 | 需发版（方案已明确）；模板集当前 11 类 | 按需 |

## 七、技术约束

- Flutter 3.0.0 / Dart 2.17.0——代码严格用 2.17 语法，未用 Dart 3 特性
- 零第三方业务依赖，仅 Flutter SDK
- 沙箱为绕过 Flutter 联网版本检查，把版本检查 remote 指向本地；你本地环境无需此操作
