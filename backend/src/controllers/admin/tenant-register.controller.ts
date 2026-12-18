import { applyTenantRegister, approveTenantApplication, rejectTenantApplication, listTenantApplications, getTenantApplication } from "../../services/tenant-register.service";
import { sendSmsCode, isSmsVerifyEnabled } from "../../services/sms.service";
import { ok } from "../../shared/response";

/** 注册配置（公开）：前端据此决定是否展示验证码输入 */
export async function handleGetRegisterConfig(_req: any, res: any) {
  const smsVerifyEnabled = await isSmsVerifyEnabled("default");
  res.json(ok({ smsVerifyEnabled }));
}

export async function handleSendRegisterSmsCode(req: any, res: any) {
  const { mobile } = req.body || {};
  if (!mobile) {
    res.status(400).json({ success: false, code: "400", message: "手机号不能为空" });
    return;
  }
  // 总台短信验证开关关闭时无需验证码
  if (!(await isSmsVerifyEnabled("default"))) {
    res.json(ok({ success: true, message: "短信验证未开启，注册无需验证码" }));
    return;
  }
  // 租户注册为公开流程，验证码记录挂 default 租户（按手机号+用途校验）
  const result = await sendSmsCode(mobile, "TENANT_REGISTER", "default");
  res.json(ok(result));
}

export async function handleApplyTenantRegister(req: any, res: any) {
  const result = await applyTenantRegister(req.body);
  res.json(ok({
    applicationId: result.applicationId,
    tenantId: result.tenantId,
    adminUsername: result.adminUsername,
    loginReady: result.loginReady,
    message: "注册成功，可用新账号登录",
  }));
}

export async function handleListApplications(req: any, res: any) {
  const status = req.query.status as string | undefined;
  const page = Number(req.query.page || 1);
  const pageSize = Number(req.query.pageSize || 20);
  const result = await listTenantApplications({ status, page, pageSize });
  res.json(ok(result));
}

export async function handleGetApplication(req: any, res: any) {
  const application = await getTenantApplication(Number(req.params.id));
  if (!application) {
    res.status(404).json({ success: false, code: "404", message: "申请不存在" });
    return;
  }
  res.json(ok(application));
}

export async function handleApproveApplication(req: any, res: any) {
  const { reviewerId } = req.body;
  const result = await approveTenantApplication(Number(req.params.id), reviewerId || req.user?.id);
  res.json(ok(result));
}

export async function handleRejectApplication(req: any, res: any) {
  const { rejectReason, reviewerId } = req.body;
  if (!rejectReason) {
    res.status(400).json({ success: false, code: "400", message: "驳回原因不能为空" });
    return;
  }
  const result = await rejectTenantApplication(Number(req.params.id), reviewerId || req.user?.id, rejectReason);
  res.json(ok(result));
}
