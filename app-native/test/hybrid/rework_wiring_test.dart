import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../lib/src/api/zx_master_api.dart';

String _src(String path) => File(path).readAsStringSync();

void main() {
  group('R1 主壳最小接线：既有入口可达订单/打印/推送/会员供应商详情', () {
    test('主壳仅接既有静态入口 onTap：订单管理、工作记录、打印设置、消息推送', () {
      final shell = _src('lib/src/pages/zx_main_shell.dart');
      expect(shell.contains('onRightTap:'), isTrue);
      expect(
          RegExp(r"onRightTap:\s*\(\)\s*=>\s*Navigator\.of\(context\)\.pushNamed\('/pages/orders/orders'\)")
              .hasMatch(shell),
          isTrue,
          reason: '首页订单进度「查看全部」必须保留最小 onTap 导航');
      expect(
          RegExp(r"pushNamed\('/pages/orders/orders'\)").allMatches(shell).length,
          greaterThanOrEqualTo(2),
          reason: '查看全部 + 工作记录都应进入订单管理');
      expect(shell.contains("'工作记录' =>"), isTrue);
      expect(shell.contains("'打印设置' =>"), isTrue);
      expect(shell.contains("'printer.print'"), isTrue);
      expect(shell.contains("'settingsOnly': true"), isTrue);
      expect(shell.contains("'push.register'"), isTrue);
      expect(shell.contains("items[i] == '消息推送'"), isTrue);
    });

    test('功能入口 客户/会员 与 供应商 打开真实既有详情页，可进入拨号', () {
      final entry = _src('lib/src/render/zx_form_entry.dart');
      expect(entry.contains('zx_member_detail_page.dart'), isTrue);
      expect(entry.contains('zx_supplier_detail_page.dart'), isTrue);
      expect(entry.contains('ZxMemberDetailPage('), isTrue);
      expect(entry.contains('ZxSupplierDetailPage('), isTrue);
      expect(entry.contains('fetchFirstMemberId()'), isTrue);
      expect(entry.contains('fetchFirstSupplierId()'), isTrue);
      expect(entry.contains('memberId: id'), isTrue);
      expect(entry.contains('supplierId: id'), isTrue);
      expect(entry.contains('isNew: id <= 0'), isTrue);
      expect(entry.contains('fetchProducts(pageSize: 1)'), isTrue);
      expect(entry.contains("productId: '20001'"), isFalse);
      for (final page in <String>[
        'lib/src/render/zx_member_detail_page.dart',
        'lib/src/render/zx_supplier_detail_page.dart',
      ]) {
        final src = _src(page);
        expect(src.contains("'phone.dial'"), isTrue);
        expect(src.contains('zxPlatformCapabilities'), isTrue);
      }
    });
  });

  group('R2 平台能力真实接入与可见入口接线', () {
    test('销售单据：分享/打印/扫码接真实能力，移除旧占位；微信卡片明确发版后提供', () {
      final doc = _src('lib/src/render/zx_doc_page.dart');
      expect(doc.contains("'share.share'"), isTrue);
      expect(doc.contains("'printer.print'"), isTrue);
      expect(doc.contains("'scanner.scan'"), isTrue);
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

    test('Android 原生侧真实实现：相机/扫码/打印/分享/文件/下载/推送通道', () {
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
        'MultiFormatReader',
        'RGBLuminanceSource',
        'MediaStore.ACTION_IMAGE_CAPTURE',
        'Intent.ACTION_OPEN_DOCUMENT',
        'Intent.ACTION_SEND',
        'PrintManager',
        'ACTION_PRINT_SETTINGS',
        'NotificationChannel',
        'PERMISSION_DENIED',
        'CANCELLED',
      ]) {
        expect(k.contains(s), isTrue, reason: 'MainActivity 缺少真实实现：$s');
      }
      final manifest = _src('android/app/src/main/AndroidManifest.xml');
      expect(manifest.contains('android.permission.POST_NOTIFICATIONS'), isTrue);
      expect(manifest.contains('android:usesCleartextTraffic="false"'), isTrue);
      final gradle = _src('android/app/build.gradle.kts');
      expect(gradle.contains('com.google.zxing:core:3.5.3'), isTrue);
    });

    test('统一能力路由：7 个非拨号首版能力都在 Hub 中且通道名不散落到页面', () {
      final hub = _src('lib/src/hybrid/zx_platform_capability_hub.dart');
      for (final c in <String>[
        'scanner.scan',
        'printer.print',
        'share.share',
        'filePicker.pick',
        'filePicker.download',
        'camera.capture',
        'push.register',
      ]) {
        expect(hub.contains("capability: '$c'"), isTrue, reason: c);
      }
      final all = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      for (final f in all) {
        final normalized = f.path.replaceAll('\\', '/');
        if (normalized.endsWith('lib/src/hybrid/zx_platform_capability_hub.dart')) {
          continue;
        }
        expect(f.readAsStringSync().contains('com.zhixiang.zxform_engine/platform'),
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
      expect(zxBuildSupplierMutationBody(name: '供', settlementDay: '15')['settlementDay'], 15);
      expect(zxBuildSupplierMutationBody(name: '供', settlementDay: '0').containsKey('settlementDay'), isFalse);
      expect(zxBuildSupplierMutationBody(name: '供', settlementDay: '32').containsKey('settlementDay'), isFalse);
    });
  });
}
