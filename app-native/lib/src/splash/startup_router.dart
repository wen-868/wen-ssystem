import '../api/zx_auth_service.dart';

enum ZxStartupDestination { login, workbench }

/// 启动页结束后的落地页判定：
/// 有效会话（/me 校验通过）→ 工作台，不再跳登录页；
/// 未登录、401 失效、或校验暂不可用（会话保留）→ 登录页。
ZxStartupDestination destinationForRestore(ZxAuthRestoreOutcome outcome) {
  return outcome == ZxAuthRestoreOutcome.signedIn
      ? ZxStartupDestination.workbench
      : ZxStartupDestination.login;
}
