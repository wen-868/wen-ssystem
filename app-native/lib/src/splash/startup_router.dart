import '../api/zx_auth_service.dart';

enum ZxStartupDestination { login, workbench }

/// 启动页结束后的落地页判定：
/// 有效会话（/me 校验通过或离线使用本地会话恢复）→ 工作台；
/// 未登录、401 失效或没有可恢复会话 → 登录页。
ZxStartupDestination destinationForRestore(ZxAuthRestoreOutcome outcome) {
  return outcome == ZxAuthRestoreOutcome.signedIn
      ? ZxStartupDestination.workbench
      : ZxStartupDestination.login;
}
