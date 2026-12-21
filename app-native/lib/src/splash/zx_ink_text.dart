/// 品牌字「智享全链」统一渲染：对齐 H5 `.t-ch` / `.t-lch` 双层文字渐变。
///
/// H5 原样式（background-image 两层，background-clip:text）：
///   1) 高光扫过层（在底图之上）：
///      linear-gradient(105deg, transparent 20%, rgba(139,92,246,.62) 40%,
///        rgba(196,181,253,.85) 50%, rgba(139,92,246,.62) 60%, transparent 80%)
///      background-size:300% 100%，background-position 125% → -25%
///  2) 基础渐变层：linear-gradient(180deg,#6366f1 0%,#4f46e5 52%,#3730a3 100%)
/// 动画：titleInkFlow 2.4s linear infinite，逐字 delay -0.6s（即 0.25 周期错峰）。
/// Dart 2.17 兼容。
import 'package:material_ui/material_ui.dart';

class ZxInkChar extends StatelessWidget {
  const ZxInkChar({
    Key? key,
    required this.char,
    required this.phase,
    required this.shine,
    required this.style,
  }) : super(key: key);

  final String char;

  /// 字符序号（0..3）：相位每字前进 0.25 周期（H5 --gi * -0.6s / 2.4s）
  final int phase;

  /// 高光带循环进度 0..1（对应 2.4s linear 周期）
  final double shine;

  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final t = ((shine + phase * 0.25) % 1.0 + 1.0) % 1.0;
    // H5 background-position: 125% → -25%
    final pos = 1.25 - t * 1.5;
    final text = Text(char, style: style.copyWith(color: Colors.white));

    return Stack(
      children: [
        // 基础竖向渐变（180deg：#6366f1 0% → #4f46e5 52% → #3730a3 100%）
        ShaderMask(
          shaderCallback: (Rect bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF6366F1),
              Color(0xFF4F46E5),
              Color(0xFF3730A3),
            ],
            stops: [0.0, 0.52, 1.0],
          ).createShader(bounds),
          blendMode: BlendMode.srcIn,
          child: text,
        ),
        // 高光扫过层（105deg 柔和高光带，随周期从左向右扫过）
        ShaderMask(
          shaderCallback: (Rect bounds) => LinearGradient(
            begin: Alignment(pos - 0.35, -1.0),
            end: Alignment(pos + 0.35, 1.0),
            colors: const [
              Color(0x008B5CF6), // rgba(139,92,246, 0)
              Color(0x9E8B5CF6), // rgba(139,92,246, .62)
              Color(0xD9C4B5FD), // rgba(196,181,253, .85)
              Color(0x9E8B5CF6),
              Color(0x008B5CF6),
            ],
            stops: const [0.20, 0.40, 0.50, 0.60, 0.80],
          ).createShader(bounds),
          blendMode: BlendMode.srcIn,
          child: text,
        ),
      ],
    );
  }
}
