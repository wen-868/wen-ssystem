import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../lib/src/api/zx_master_api.dart';

String _src(String path) => File(path).readAsStringSync();

void main() {
  group('R1 主壳最小接线：既有入口可达订单/打印/推送/会员供应商详情', () {
    test('主壳既有入口全部可达：订单管理、工作记录、打印设置、消息推送与 H5 长尾兜底', () {
      final shell = _src('lib/src/pages/zx_main_shell.dart');
      final profile = _src('lib/src/render/zx_profile_page.dart');
      expect(shell.contains('onRightTap:'), isTrue);
      expect(
          RegExp(r"onRightTap:\s*\(\)\s*=>\s*widget\.onNavigate\('/pages/orders/orders'\)")
              .hasMatch(shell),
          isTrue,
          reason: '首页订单进度「查看全部」必须保留最小 onTap 导航');
      expect(
          RegExp(r"onNavigate\('/pages/orders/orders'\)")
              .allMatches(shell)
              .length,
          greaterThanOrEqualTo(3),
          reason: '首页订单进度、最新订单、待办与订单入口均应进入订单管理');
      expect(profile.contains("'工作记录'"), isTrue);
      expect(profile.contains('/pages/todos/todos'), isTrue);
      expect(profile.contains("'打印设置'"), isTrue);
      expect(profile.contains('/pages-sub/admin/print/print-settings'), isTrue);
      expect(profile.contains("'消息推送': '/pages/notifications/notifications'"),
          isTrue);
      expect(profile.contains('_menuRoutes[label]'), isTrue,
          reason: '权限过滤后的可见菜单必须继续按同一路由表导航');
      expect(
          shell.contains(
              r"'/hybrid/route?route=${Uri.encodeQueryComponent(route)}'"),
          isTrue,
          reason: '未由原生承接的功能必须进入统一受控 H5 容器');
    });

    test('功能入口按 H5 注册表进入供应商/会员列表，不直达详情；详情页仍可拨号', () {
      final entry = _src('lib/src/render/zx_form_entry.dart');
      expect(entry.contains('/pages-sub/product/suppliers/suppliers'), isTrue);
      expect(entry.contains("'/pages-sub/product/suppliers/detail'"), isFalse);
      expect(entry.contains('/pages-sub/marketing/member/member-list'), isTrue);
      expect(entry.contains("'/pages-sub/marketing/member/member-detail'"),
          isFalse);
      expect(entry.contains('ZxSupplierDetailPage('), isFalse);
      expect(entry.contains('ZxMemberDetailPage('), isFalse);
      expect(entry.contains('_nativeEntries'), isFalse);
      for (final page in <String>[
        'lib/src/render/zx_member_detail_page.dart',
        'lib/src/render/zx_supplier_detail_page.dart',
      ]) {
        final src = _src(page);
        expect(src.contains("'phone.dial'"), isTrue);
        expect(src.contains('zxPlatformCapabilities'), isTrue);
      }
      final main = _src('lib/main.dart');
      final shell = _src('lib/src/pages/zx_main_shell.dart');
      expect(main.contains("case '/pages-sub/marketing/member/member-list':"),
          isTrue);
      expect(main.contains('ZxMemberListPage('), isTrue);
      expect(
        shell
            .contains("cleanPath == '/pages-sub/marketing/member/member-list'"),
        isTrue,
        reason: '功能页会员管理入口必须进入原生会员列表，不再回退旧 H5 列表',
      );
      final hybridPages = _src('lib/src/hybrid/hybrid_pages.dart');
      expect(
        hybridPages.contains("'/pages-sub/marketing/member/member-list'"),
        isTrue,
      );
    });
  });

  group('R2 平台能力真实接入与可见入口接线', () {
    test('销售单据：分享/打印/扫码接真实能力，移除旧占位；微信卡片明确发版后提供', () {
      final doc = _src('lib/src/render/zx_doc_page.dart');
      expect(doc.contains("'share.share'"), isTrue);
      expect(doc.contains("'printer.print'"), isTrue);
      expect(doc.contains('zxCameraScan('), isTrue);
      expect(doc.contains('系统分享能力待接入'), isFalse);
      expect(doc.contains('能力待接入设备打印服务'), isFalse);
      expect(doc.contains('微信分享卡片设置待接入'), isFalse);
      expect(doc.contains('发版后提供（不接入 OpenSDK）'), isTrue);
      expect(doc.contains('微信分享卡片'), isTrue);
    });

    test('商品详情：拍照/相册真实调用 camera.capture/filePicker.pick 并真实上传', () {
      final page = _src('lib/src/render/zx_product_detail_page.dart');
      expect(page.contains("'camera.capture'"), isTrue);
      expect(page.contains("'filePicker.pick'"), isTrue);
      expect(page.contains('uploadProductImage('), isTrue);
      expect(page.contains('拍照能力待接入设备相机'), isFalse);
      expect(page.contains('相册能力待接入设备相册'), isFalse);
      final api = _src('lib/src/api/zx_master_api.dart');
      expect(api.contains('/api/admin/products/upload-image'), isTrue);
      expect(api.contains('multipart/form-data; boundary='), isTrue);
      expect(api.contains('x-csrf-token'), isTrue);
    });

    test('Android 原生侧真实实现：相机/扫码/系统打印/分享/文件/下载；推送未配置不伪成功', () {
      final k = _src(
          'android/app/src/main/kotlin/com/zhixiang/zxform_engine/MainActivity.kt');
      for (final s in <String>[
        'com.zhixiang.zxform_engine/platform',
        '"scan"',
        '"capture"',
        '"pickFile"',
        '"downloadFile"',
        '"share"',
        '"print"',
        '"pushRegister"',
        '"speak"',
        '"recognizeSpeech"',
        '"scan" -> beginScanner(',
        'call.argument<Boolean>("continuous") ?: true',
        'call.argument<Boolean>("dedupe") ?: true',
        'ZxScannerActivity::class.java',
        'EXTRA_CONTINUOUS',
        'finishScanResult',
        'MediaStore.ACTION_IMAGE_CAPTURE',
        'Intent.ACTION_OPEN_DOCUMENT',
        'Intent.ACTION_SEND',
        'PrintManager',
        'TextToSpeech',
        'RecognizerIntent',
        'ACTION_PRINT_SETTINGS',
        'PUSH_NOT_CONFIGURED',
        'PERMISSION_DENIED',
        'CANCELLED',
      ]) {
        expect(k.contains(s), isTrue, reason: 'MainActivity 缺少真实实现：$s');
      }
      final manifest = _src('android/app/src/main/AndroidManifest.xml');
      expect(
          manifest.contains('android.permission.POST_NOTIFICATIONS'), isTrue);
      expect(manifest.contains('android.permission.BLUETOOTH_SCAN'), isTrue);
      expect(manifest.contains('android.permission.BLUETOOTH_CONNECT'), isTrue);
      expect(manifest.contains('android.permission.CAMERA'), isTrue);
      expect(manifest.contains('android.intent.action.TTS_SERVICE'), isTrue);
      expect(manifest.contains('android.speech.RecognitionService'), isTrue);
      expect(manifest.contains('.ZxScannerActivity'), isTrue);
      expect(manifest.contains('android:usesCleartextTraffic="false"'), isTrue);
      final gradle = _src('android/app/build.gradle.kts');
      expect(gradle.contains('com.google.zxing:core:3.5.3'), isTrue);
      // 禁止再用本地通知/“已开启”文案冒充真实推送服务商注册。
      expect(k.contains('消息推送已开启'), isFalse);
      expect(k.contains('本地通知通道已就绪'), isFalse);
      expect(k.contains('NotificationManager.notify('), isFalse);
      expect(_src('lib/src/pages/zx_main_shell.dart').contains('消息通知已开启'),
          isFalse);
      // 第一版蓝牙打印：统一 platform 通道调用真实 SPP/ESC-POS 实现。
      expect(k.contains('ZxBluetoothPrinter'), isTrue);
      final bt = _src(
          'android/app/src/main/kotlin/com/zhixiang/zxform_engine/ZxBluetoothPrinter.kt');
      for (final s in <String>[
        'createRfcommSocketToServiceRecord',
        '00001101-0000-1000-8000-00805F9B34FB',
        'startDiscovery',
        'bondedDevices',
        'BluetoothSocket',
        'ESC/POS',
        'ESC/P',
        'PRINTER_NOT_CONNECTED',
        'sha256Hex',
      ]) {
        expect(bt.contains(s), isTrue, reason: 'ZxBluetoothPrinter 缺少真实实现：$s');
      }
      // R6：扫码为真实相机预览逐帧解码 + 连续录码；不再走“拍照后解码”。
      expect(k.contains('decodeBarcode'), isFalse, reason: '扫码不得再走拍照后解码旧路径');
      expect(k.contains('beginCameraCapture("scan"'), isFalse,
          reason: 'scan 不得再启动系统拍照采集');
      final scanner = _src(
          'android/app/src/main/kotlin/com/zhixiang/zxform_engine/ZxScannerActivity.kt');
      for (final s in <String>[
        'setPreviewCallbackWithBuffer',
        'onPreviewFrame',
        'startPreview()',
        'MultiFormatReader',
        'PlanarYUVLuminanceSource',
        'HybridBinarizer',
        'rotateYPlane',
        'CONFIRM_WINDOW_MS',
        'recentHits',
        'DECODE_BUFFER_COUNT',
        'EXTRA_CONTINUOUS',
        'EXTRA_DEDUPE',
        'EXTRA_CODES',
        'finishWithCodes',
        'acceptedCodes',
        'REPEAT_SCAN_REARM_MS',
        'if (acceptedCodes.contains(text))',
        'ERROR_PERMISSION_DENIED',
        'ERROR_CAMERA_FAILED',
        'onBackPressed',
      ]) {
        expect(scanner.contains(s), isTrue,
            reason: 'ZxScannerActivity 缺少连续扫码实现：$s');
      }
      expect(scanner.contains('ACTION_IMAGE_CAPTURE'), isFalse,
          reason: '连续扫码预览 Activity 不得依赖系统拍照确认');
    });

    test('销售开单扫码：消费连续录码 codes 列表、逐个查条码加商品；取消/失败仍回退手动录入', () {
      final doc = _src('lib/src/render/zx_doc_page.dart');
      final helper = _src('lib/src/render/zx_camera_scan.dart');
      expect(helper.contains("'scanner.scan'"), isTrue);
      expect(helper.contains("scan['available'] == true"), isTrue);
      expect(helper.contains("final raw = scan['codes'];"), isTrue,
          reason: '必须读取原生连续扫码返回的 codes 列表');
      expect(helper.contains("scan['code']"), isTrue, reason: '保留真实错误码与单码兼容');
      expect(doc.contains("hint: '开单连续录码'"), isTrue);
      expect(doc.contains('continuous: true'), isTrue);
      expect(doc.contains('dedupe: false'), isTrue,
          reason: '商品条码允许重复扫描累加数量，不能沿用追溯码的严格去重');
      expect(doc.contains('addScannedProduct'), isTrue);
      expect(doc.contains('扫码核对'), isTrue);
      expect(doc.contains('扫码录入'), isTrue);
      expect(doc.contains('for (final code in codes)'), isTrue,
          reason: '必须逐个处理连续录入的条码');
      expect(doc.contains('fetchProductByBarcode(code)'), isTrue);
      expect(doc.contains('连续扫码添加'), isTrue);
      expect(doc.contains('未找到条码'), isTrue);
      expect(doc.contains('showZxScanSheet(context)'), isTrue,
          reason: '取消/失败/无可用结果时必须保留手动录入兜底');
      final sheets = _src('lib/src/render/zx_form_sheets.dart');
      expect(sheets.contains('showModalBottomSheet<String>'), isTrue,
          reason: '手动录入兜底改为底部弹层，不再锚在点击位置的窄下拉');
      expect(sheets.contains('viewInsets.bottom'), isTrue,
          reason: '键盘弹起时底部弹层需上移避让');
      expect(sheets.contains('手动录入条码'), isTrue);
      expect(sheets.contains('扫码未识别或相机不可用时'), isTrue);
    });

    test('商品 Tab 扫码查询：直接打开相机扫描（单次）并查询商品，不弹手动输入框', () {
      final products = _src('lib/src/render/zx_products_page.dart');
      expect(
          products.contains("zxCameraScan(hint: '商品条码查询', continuous: false)"),
          isTrue,
          reason: '商品页扫码必须直接经统一 Hub 打开相机预览，单次识别后自动回传');
      expect(products.contains('_barcodeCtrl'), isFalse,
          reason: '商品页扫码查询不再保留手动输入控制器');
      expect(products.contains('请输入商品条码'), isFalse, reason: '商品页扫码查询不弹手动输入框');
      expect(products.contains("find.text('条码查询')"), isFalse);
      // 商品页扫码查询拿到条码后走真实 by-barcode 接口；命中直接进详情，未命中如实提示。
      expect(products.contains('fetchProductByBarcode(code)'), isTrue);
      expect(products.contains('未找到该条码商品'), isTrue);
      expect(products.contains('product-detail?id='), isTrue);
    });

    test('全局扫码入口：按业务场景统一相机预览；单次/连续分流，失败按场景保留手动兜底', () {
      final helper = _src('lib/src/render/zx_camera_scan.dart');
      expect(helper.contains("'hint': hint"), isTrue);
      expect(helper.contains("'continuous': continuous"), isTrue);
      expect(helper.contains("'dedupe': dedupe"), isTrue);
      expect(helper.contains("'scanner.scan'"), isTrue);
      final doc = _src('lib/src/render/zx_doc_page.dart');
      // 物流单号：单次识别，失败/不可用时回退手动录入。
      expect(doc.contains("zxCameraScan(hint: '物流单号扫码', continuous: false)"),
          isTrue);
      // 追溯码：一单多件，连续录码后统一写入；入口由商品能力联动，
      // 扫码调用按 continuous 参数区分单次/连续，不再写死固定调用字面量。
      expect(doc.contains("hint: continuous ? '追溯码连续扫码' : '扫码追溯码'"), isTrue);
      expect(doc.contains('continuous: continuous'), isTrue);
      expect(doc.contains('dedupe: true'), isTrue, reason: '追溯码录入必须保持严格去重');
      // 商品详情基础条码/单位条码：扫码图标直接开相机自动回填，不再只是聚焦输入框。
      final product = _src('lib/src/render/zx_product_detail_page.dart');
      expect(
          product.contains("zxCameraScan(hint: '商品基础条码扫码', continuous: false)"),
          isTrue);
      expect(
          product.contains(
              "zxCameraScan(hint: '「\${unit.name}」条码扫码', continuous: false)"),
          isTrue);
      expect(product.contains('_focusBaseBarcode'), isFalse);
      expect(product.contains('_focusUnitBarcode'), isFalse);
      expect(
          product.contains("_setValue('barcode', scan.codes.first)"), isTrue);
      expect(product.contains('unit.barcode = scan.codes.first'), isTrue);
      // 通用表单字段条码：单次扫码 + 手动兜底。
      final field = _src('lib/src/render/zx_form_field.dart');
      expect(
          field.contains(
              "zxCameraScan(hint: '录入「\${unit.name}」条码', continuous: false)"),
          isTrue);
      // 库存调整/盘点等通用表单：连续录码并优先查真实 by-barcode；字段扫码单次。
      final form = _src('lib/src/render/zx_form_view.dart');
      expect(form.contains("hint: '连续扫码添加商品'"), isTrue);
      expect(form.contains('dedupe: false'), isTrue);
      expect(form.contains('fetchProductByBarcode(code)'), isTrue);
      expect(form.contains("zxCameraScan(hint: '扫码录入', continuous: false)"),
          isTrue);
      // 商品 Tab 查询是单次 + 无手动输入；销售开单是连续 + 失败手动兜底。
      final shell = _src('lib/src/pages/zx_main_shell.dart');
      expect(shell.contains('zxCameraScan('), isTrue);
      expect(shell.contains('showZxScanSheet'), isFalse);
      expect(doc.contains('showZxScanSheet(context)'), isTrue);
    });

    test('统一能力路由：6 个非拨号首版能力在 Hub；push.register 未配置不可用且说明可见', () {
      final hub = _src('lib/src/hybrid/zx_platform_capability_hub.dart');
      for (final c in <String>[
        'scanner.scan',
        'printer.print',
        'share.share',
        'filePicker.pick',
        'filePicker.download',
        'camera.capture',
      ]) {
        expect(hub.contains("capability: '$c'"), isTrue, reason: c);
      }
      expect(hub.contains("capability: 'push.register'"), isFalse,
          reason: '未接入真实推送服务商时 push.register 不得以可用路由出现');
      final shared = _src('lib/src/hybrid/platform_capabilities.dart');
      expect(shared.contains("'push.register': '消息推送服务未配置（未接入推送服务商），暂不可用'"),
          isTrue);
      final doc = _src('lib/src/render/zx_doc_page.dart');
      expect(doc.contains('showZxBluetoothPrintSheet('), isTrue,
          reason: '销售开单「蓝牙打印」进入真实蓝牙打印面板');
      final sheet = _src('lib/src/render/zx_bluetooth_print_sheet.dart');
      expect(sheet.contains("'printer.print'"), isTrue);
      expect(sheet.contains("'action': action"), isTrue);
      final all = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      for (final f in all) {
        final normalized = f.path.replaceAll('\\', '/');
        if (normalized
            .endsWith('lib/src/hybrid/zx_platform_capability_hub.dart')) {
          continue;
        }
        expect(
            f
                .readAsStringSync()
                .contains('com.zhixiang.zxform_engine/platform'),
            isFalse,
            reason: '${f.path} 不应散落 platform 平台通道调用');
      }
    });
  });

  group('会员/供应商保存请求体归一（真机 500 修复）', () {
    test('会员：空生日/未填写性别不发送；男/女映射 1/2；空可选字段省略', () {
      final minimal = zxBuildMemberMutationBody(
        name: ' 甲 ',
        mobile: ' 13800000000 ',
        customerType: 'retail',
        gender: '未填写',
        birthday: '',
        contact: '',
      );
      expect(minimal, <String, dynamic>{
        'name': '甲',
        'mobile': '13800000000',
        'customerType': 'RETAIL',
      });
      final male = zxBuildMemberMutationBody(
        name: '甲',
        mobile: '13800000000',
        customerType: 'RETAIL',
        gender: '男',
        birthday: '1990-01-02',
        contact: '联系人',
      );
      expect(male['gender'], '1');
      expect(male['birthday'], '1990-01-02');
      expect(male['contact'], '联系人');
      expect(
          zxBuildMemberMutationBody(
              name: '甲',
              mobile: '13800000000',
              customerType: 'RETAIL',
              gender: '女')['gender'],
          '2');
      expect(
          zxBuildMemberMutationBody(
                  name: '甲',
                  mobile: '13800000000',
                  customerType: 'RETAIL',
                  birthday: 'not-a-date')
              .containsKey('birthday'),
          isFalse);
    });

    test('供应商：空/非法 settlementDay 省略；1..31 才发送为数字', () {
      final empty = zxBuildSupplierMutationBody(
          name: '供', settlementDay: '', shortName: '');
      expect(empty.containsKey('settlementDay'), isFalse);
      expect(empty.containsKey('shortName'), isFalse);
      expect(
          zxBuildSupplierMutationBody(
              name: '供', settlementDay: '15')['settlementDay'],
          15);
      expect(
          zxBuildSupplierMutationBody(name: '供', settlementDay: '0')
              .containsKey('settlementDay'),
          isFalse);
      expect(
          zxBuildSupplierMutationBody(name: '供', settlementDay: '32')
              .containsKey('settlementDay'),
          isFalse);
    });
  });
}
