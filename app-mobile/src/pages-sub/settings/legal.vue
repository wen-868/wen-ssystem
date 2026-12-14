<template>
  <view class="legal-page">
    <page-header :title="doc.title" @back="goBack" />

    <view class="legal-hero">
      <text class="legal-title">{{ doc.title }}</text>
      <text class="legal-updated">更新日期：{{ doc.updatedAt }}</text>
      <text class="legal-intro" v-if="doc.intro">{{ doc.intro }}</text>
    </view>

    <view class="legal-card legal-html" v-if="doc.html">
      <rich-text class="legal-rich" :nodes="doc.html" />
    </view>
    <view class="legal-card" v-else>
      <view class="legal-section" v-for="(section, idx) in doc.sections" :key="idx">
        <text class="legal-section-title">{{ idx + 1 }}. {{ section.title }}</text>
        <text class="legal-section-body">{{ section.body }}</text>
      </view>
    </view>

    <view class="legal-footer">
      <text>如对本内容有疑问，可通过「我的 → 客服帮助」联系 AI 客服。</text>
    </view>
  </view>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue'
import { onLoad } from '@dcloudio/uni-app'
import pageHeader from '@/components/page-header/page-header.vue'
import termsHtmlRaw from '@/assets/legal/terms'
import privacyHtmlRaw from '@/assets/legal/privacy'

interface LegalSection {
  title: string
  body: string
}
interface LegalDoc {
  title: string
  updatedAt: string
  intro: string
  sections: LegalSection[]
  html?: string
}

/** 提取完整文档正文，并补内联样式，保证 H5 / App / 小程序 rich-text 一致 */
function prepareLegalHtml(raw: string): string {
  const matched = raw.match(/<div class="page">([\s\S]*?)<\/div>\s*<\/body>/i)
  let body = matched ? matched[1] : raw
  body = body.replace(/<h1>[\s\S]*?<\/h1>/i, '')
  const h2Style = 'font-size:$zx-font-title;font-weight:700;line-height:1.5;margin:22px 0 10px;padding-left:8px;border-left:3px solid #2563eb;color:#1f2329;'
  const h3Style = 'font-size:$zx-font-subtitle;font-weight:700;line-height:1.6;margin:18px 0 8px;color:#1f2329;'
  const pStyle = 'font-size:$zx-font-body;line-height:1.8;margin:8px 0;color:#4b5563;text-align:justify;word-break:break-word;'
  const strongStyle = 'color:#1f2329;font-weight:600;'
  return body
    .replace(/<h2>/g, `<h2 style="${h2Style}">`)
    .replace(/<h3>/g, `<h3 style="${h3Style}">`)
    .replace(/<p class="li">/g, `<p style="${pStyle}padding-left:14px;">`)
    .replace(/<p>/g, `<p style="${pStyle}">`)
    .replace(/<strong>/g, `<strong style="${strongStyle}">`)
    .trim()
}

const termsHtml = prepareLegalHtml(termsHtmlRaw)
const privacyHtml = prepareLegalHtml(privacyHtmlRaw)

const DOCS: Record<string, LegalDoc> = {
  terms: {
    title: '用户协议',
    updatedAt: '2026 年 8 月 11 日',
    intro: '',
    sections: [],
    html: termsHtml,
  },
  privacy: {
    title: '隐私政策',
    updatedAt: '2026 年 8 月 11 日',
    intro: '',
    sections: [],
    html: privacyHtml,
  },
  permissions: {
    title: '权限说明',
    updatedAt: '2026-12-12',
    intro: '应用仅在你主动使用相关功能时申请系统权限，你可以随时在系统设置中关闭。',
    sections: [
      { title: '相机', body: '用于扫码开单、扫描商品条码、追溯码、物流单号与上传凭证照片。' },
      { title: '相册与文件', body: '用于选择商品图片、公司 LOGO、打印文件与客服沟通附件。' },
      { title: '位置信息', body: '用于门店地址定位、配送范围与即时零售相关配置；不开启不影响基础开单。' },
      { title: '通知', body: '用于订单、库存、审批与系统消息提醒，可在系统设置中关闭。' },
      { title: '蓝牙', body: '用于连接蓝牙打印机打印小票与单据。' },
      { title: '麦克风', body: '用于 AI 语音输入与语音播报，仅在主动触发时使用。' },
    ],
  },
  'personal-info': {
    title: '个人信息收集清单',
    updatedAt: '2026-12-12',
    intro: '以下清单说明本应用在典型业务场景中可能处理的个人信息类型。',
    sections: [
      { title: '账号与身份信息', body: '姓名、账号、岗位、所属门店、手机号、登录凭证。' },
      { title: '企业与门店信息', body: '公司名称、简称、税号、法人、地址、联系方式、收款账号与 LOGO。' },
      { title: '客户与供应商信息', body: '名称、联系人、手机号、地址、结算方式与历史交易记录。' },
      { title: '交易与履约信息', body: '商品、数量、金额、订单状态、物流单号、收款与付款记录。' },
      { title: '设备与日志信息', body: '设备型号、系统版本、操作日志与异常日志，用于安全审计与问题排查。' },
    ],
  },
  sdk: {
    title: '第三方SDK清单',
    updatedAt: '2026-12-12',
    intro: '为实现支付、消息与基础运行能力，应用可能使用以下第三方服务。具体以实际发布版本为准。',
    sections: [
      { title: '微信开放平台', body: '用于微信登录、微信分享与微信支付能力，可能处理设备标识与支付结果信息。' },
      { title: '支付宝开放平台', body: '用于支付宝收款与支付结果查询，可能处理订单号与支付状态信息。' },
      { title: '消息推送服务', body: '用于订单、库存与系统通知送达，可能处理设备推送标识。' },
      { title: '系统基础能力', body: '相机、相册、定位、蓝牙、麦克风等由操作系统提供，仅在对应功能使用时调用。' },
    ],
  },
}

const type = ref('terms')
const doc = computed(() => DOCS[type.value] || DOCS.terms)

onLoad((options: any) => {
  const t = String(options?.type || '')
  if (DOCS[t]) type.value = t
})

function goBack() {
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.reLaunch({ url: '/pages-sub/settings/about' })
}
</script>

<style lang="scss" scoped>
.legal-page {
  min-height: 100vh;
  background: transparent;padding-bottom: calc(40rpx + env(safe-area-inset-bottom));
}

.legal-hero {
  padding: 36rpx $uni-spacing-lg 28rpx;
}

.legal-title {
  display: block;
  font-size: $zx-font-headline;
  font-weight: 800;
  color: $uni-text-color;
}

.legal-updated {
  display: block;
  margin-top: 12rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.legal-intro {
  display: block;
  margin-top: 22rpx;
  font-size: $zx-font-body;
  line-height: 1.7;
  color: $uni-gray-500;
}

.legal-card {
  margin: 0 $uni-spacing-base;
  background: $uni-bg-color;
  border-radius: $uni-border-radius-lg;
  border: 1rpx solid $zx-black-30;
  box-shadow: $uni-shadow-card-sm;
  padding: 8rpx $uni-spacing-lg 28rpx;
}

.legal-html {
  padding: 24rpx $uni-spacing-lg 36rpx;
}

.legal-rich {
  display: block;
  width: 100%;
}

.legal-section {
  padding-top: 28rpx;
}

.legal-section-title {
  display: block;
  font-size: $zx-font-body;
  font-weight: 700;
  color: $uni-text-color;
  line-height: 1.5;
}

.legal-section-body {
  display: block;
  margin-top: 12rpx;
  font-size: $zx-font-body;
  line-height: 1.75;
  color: $uni-gray-500;
}

.legal-footer {
  margin: 28rpx $uni-spacing-lg 0;
  font-size: $zx-font-caption;
  line-height: 1.6;
  color: $uni-gray-300;
}
</style>
