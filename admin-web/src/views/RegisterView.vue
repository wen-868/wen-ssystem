<template>
  <div class="register-page zxql-frozen-login">
    <div class="login-card-wrap visible">
      <div class="login-card">
        <div class="login-brand">
          <div class="login-logo-slot"><img class="brand-logo visible" src="/zxql-frozen-logo.png" alt="智享全链" /></div>
          <div class="login-brand-name">智享全链</div>
          <div class="login-brand-line"></div>
        </div>
        <div class="auth-view active-view register-view">
        <h1 class="register-title">创建账号</h1>
        <p class="register-subtitle">开通你的智享全链工作台</p>
        <el-form ref="formRef" :model="form" :rules="rules" size="large" class="login-form" @submit.prevent>
          <el-form-item prop="mobile">
            <el-input v-model="form.mobile" placeholder="商户名 / 手机号" maxlength="11" clearable>
              <template #prefix><span class="input-prefix">账号</span></template>
            </el-input>
          </el-form-item>
          <el-form-item prop="password">
            <el-input v-model="form.password" type="password" placeholder="请输入密码" show-password>
              <template #prefix><span class="input-prefix">密 码</span></template>
            </el-input>
          </el-form-item>
          <el-form-item prop="confirmPassword">
            <el-input v-model="form.confirmPassword" type="password" placeholder="请再次输入密码" show-password>
              <template #prefix><span class="input-prefix">确认</span></template>
            </el-input>
          </el-form-item>
          <div class="register-agreement">
            <el-checkbox v-model="form.agreement">我已阅读并同意</el-checkbox>
            <span class="agreement-link">《用户服务协议》与《隐私政策》</span>
          </div>
          <el-button type="primary" :loading="loading" class="submit-btn login-btn" @click="handleRegister">注册并进入</el-button>
          <div class="register-footer">
            <button class="login-switch-link" type="button" @click="router.push('/login')">返回登录</button>
          </div>
        </el-form>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { reactive, ref } from "vue";
import { useRouter } from "vue-router";
import { ElMessage, type FormInstance, type FormRules } from "element-plus";
import { adminLogin, tenantRegister } from "../api";
import { useAuthStore } from "../stores/auth";
import { resolveLandingPath } from "../router/landing";

const router = useRouter();
const auth = useAuthStore();
const formRef = ref<FormInstance>();
const loading = ref(false);

const form = reactive({ mobile: "", password: "", confirmPassword: "", agreement: false });

const rules: FormRules = {
  mobile: [
    { required: true, message: "请输入手机号", trigger: "blur" },
    { pattern: /^1[3-9]\d{9}$/, message: "请输入有效的手机号码", trigger: "blur" },
  ],
  password: [
    { required: true, message: "请输入密码", trigger: "blur" },
    { min: 8, max: 32, message: "密码长度为8-32位", trigger: "blur" },
    { pattern: /^(?=.*[A-Za-z])(?=.*\d)(?=.*[@$!%*?&])[A-Za-z\d@$!%*?&]{8,32}$/, message: "密码需包含字母、数字和特殊字符", trigger: "blur" },
  ],
  confirmPassword: [
    { required: true, message: "请再次输入密码", trigger: "blur" },
    {
      validator: (_r: unknown, v: string, cb: (e?: Error) => void) => {
        if (v !== form.password) cb(new Error("两次输入的密码不一致"));
        else cb();
      },
      trigger: "blur",
    },
  ],
};

async function handleRegister() {
  if (!form.agreement) {
    ElMessage.warning("请先阅读并同意用户服务协议与隐私政策");
    return;
  }
  const valid = await formRef.value?.validate().catch(() => false);
  if (!valid) return;
  loading.value = true;
  try {
    await tenantRegister({
      company_name: form.mobile,
      contact_person: form.mobile,
      contact_mobile: form.mobile,
      admin_username: form.mobile,
      admin_password: form.password,
      admin_real_name: form.mobile,
      sms_code: "",
    });
    const res: any = await adminLogin(form.mobile, form.password);
    if (res?.mfaRequired) {
      ElMessage.success("注册成功，请使用新账号完成登录验证");
      router.push("/login");
      return;
    }
    const token = res?.token || res?.data?.token;
    if (!token) throw new Error("注册成功，但自动登录失败，请手动登录");
    const csrfToken = res?.csrfToken || res?.data?.csrfToken;
    const userInfo = res?.data?.user || res?.user || { username: form.mobile, realName: form.mobile };
    auth.setAuth(token, userInfo, csrfToken);
    ElMessage.success("注册成功，正在进入系统");
    router.push(resolveLandingPath(auth.userRoles, auth.user?.defaultHomepage, router.getRoutes()));
  } catch (e: any) {
    ElMessage.error(e?.response?.data?.msg || e?.message || "注册失败，请重试");
  } finally {
    loading.value = false;
  }
}
</script>

<style scoped>
.zxql-frozen-login { min-height: 100vh; height: 100vh; overflow-y: auto; background: #fafafa; }
.zxql-frozen-login .login-card-wrap { width: 100%; min-height: 100%; }
.zxql-frozen-login .login-card { width: 400px; max-width: calc(100vw - 48px); }
.zxql-frozen-login .login-brand { display: flex; flex-direction: column; align-items: center; gap: 22px; margin-bottom: 28px; }
.zxql-frozen-login .login-logo-slot { width: 108px; height: 76px; }
.zxql-frozen-login .login-logo-slot .brand-logo { width: 100%; height: 100%; object-fit: contain; }
.zxql-frozen-login .login-brand-name { font-size: 23px; font-weight: 800; letter-spacing: .22em; color: #171717; }
.zxql-frozen-login .login-brand-line { width: 72px; height: 2px; border-radius: 2px; opacity: .9; background: linear-gradient(90deg,transparent,#818cf8 30%,#4f46e5 50%,#818cf8 70%,transparent); }
.zxql-frozen-login .register-title { margin-bottom: 6px; }
.zxql-frozen-login .register-footer { text-align: center; margin-top: 16px; }
.register-page { display: flex; min-height: 100vh; background: #f0f2f5; }
.brand-panel {
  flex: 1;
  position: relative;
  display: flex;
  align-items: center;
  justify-content: center;
  background: linear-gradient(135deg, #2563eb 0%, #1d4ed8 100%);
  overflow: hidden;
  padding: 40px;
}
.brand-glow { position: absolute; border-radius: 50%; filter: blur(60px); opacity: .5; }
.brand-glow--a { width: 300px; height: 300px; background: rgba(255,255,255,.18); top: -60px; left: -40px; }
.brand-glow--b { width: 260px; height: 260px; background: rgba(255,255,255,.12); bottom: -40px; right: -60px; }
.brand-inner { position: relative; z-index: 1; color: #fff; max-width: 420px; }
.brand-logo { display: flex; align-items: center; gap: 12px; }
.logo-mark { width: 44px; height: 44px; border-radius: 12px; background: #fff; color: #2563eb; font-size: 24px; font-weight: 800; display: flex; align-items: center; justify-content: center; }
.logo-name { font-size: 22px; font-weight: 700; }
.brand-title { font-size: 34px; font-weight: 800; margin: 24px 0 12px; }
.brand-subtitle { font-size: 16px; opacity: .9; line-height: 1.6; }
.login-panel { width: 440px; display: flex; align-items: center; justify-content: center; padding: 40px; }
.login-box { width: 100%; }
.login-title { font-size: 26px; font-weight: 700; color: #303133; margin-bottom: 24px; text-align: center; }
.login-form .el-input__wrapper { height: 46px; }
.input-prefix { color: #909399; font-size: 14px; margin-right: 6px; }
.register-agreement { display: flex; align-items: center; gap: 6px; margin-bottom: 16px; }
.agreement-link { color: #2563eb; font-size: 13px; }
.submit-btn { width: 100%; height: 44px; }
.register-hint { text-align: center; margin-top: 16px; color: #606266; font-size: 14px; }
.register-link { color: #2563eb; cursor: pointer; }
</style>
