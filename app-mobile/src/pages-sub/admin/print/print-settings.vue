<template>
  <view class="print-settings-page">
    <page-header title="打印设置" @back="goBack" />

    <scroll-view v-if="panel === 'settings'" class="ps-page-body" scroll-y>
      <view class="ps-section">
        <text class="ps-section-title">单据保存后立即打印</text>
        <view class="ps-row" v-for="item in toggleItems" :key="item.key" @tap="toggleSetting(item.key)">
          <view class="ps-info">
            <text class="ps-label">{{ item.label }}</text>
            <text class="ps-desc" v-if="item.desc">{{ item.desc }}</text>
          </view>
          <view class="ps-switch" :class="{ 'ps-switch--on': settings[item.key] }">
            <view class="ps-switch-knob"></view>
          </view>
        </view>
      </view>

      <view class="ps-section">
        <text class="ps-section-title">选择打印设备</text>
        <view class="ps-row" v-for="item in deviceItems" :key="item.key" @tap="openOption(item.key)">
          <text class="ps-label">{{ item.label }}</text>
          <view class="ps-value-wrap">
            <text class="ps-value">{{ settings[item.key] || item.placeholder }}</text>
            <text class="ps-chevron">›</text>
          </view>
        </view>
      </view>

      <view class="ps-section">
        <text class="ps-section-title">蓝牙打印设置</text>
        <view class="ps-row" v-for="item in bluetoothItems" :key="item.key" @tap="openOption(item.key)">
          <text class="ps-label">{{ item.label }}</text>
          <view class="ps-value-wrap">
            <text class="ps-value">{{ settings[item.key] || item.placeholder }}</text>
            <text class="ps-chevron">›</text>
          </view>
        </view>
      </view>
      <view class="safe-bottom"></view>
    </scroll-view>

    <scroll-view v-else-if="panel === 'bt'" class="ps-page-body ps-option-body" scroll-y>
      <view class="ps-bt-status">
        <text class="ps-bt-status-text">{{ bluetoothStatusText }}</text>
        <text class="ps-bt-mac" v-if="connectedPrinterMac">{{ connectedPrinterMac }}</text>
      </view>
      <view class="ps-bt-actions">
        <view class="ps-option-item ps-bt-action" @tap="scanBluetoothPrinters">
          <text>{{ scanning ? '搜索中...' : '搜索蓝牙打印机' }}</text>
        </view>
        <view class="ps-option-item ps-bt-action" v-if="connectedPrinterMac || printerConnected" @tap="disconnectBluetoothPrinter">
          <text>断开当前连接</text>
        </view>
      </view>
      <view class="ps-bt-error" v-if="bluetoothError">
        <text class="ps-bt-error-text">{{ bluetoothError }}</text>
        <view class="ps-bt-retry" @tap="scanBluetoothPrinters"><text>重试</text></view>
      </view>
      <view class="ps-bt-empty" v-else-if="!scanning && discoveredPrinters.length === 0">
        <text>未发现蓝牙打印机，请开启打印机后点击「搜索蓝牙打印机」</text>
      </view>
      <view
        class="ps-option-item"
        v-for="device in discoveredPrinters"
        :key="device.mac"
        :class="{ 'ps-option-item--active': connectedPrinterMac === device.mac }"
        @tap="connectBluetoothPrinter(device)"
      >
        <text>{{ device.name }}（{{ device.mac }}）{{ device.bonded ? ' 已配对' : '' }}</text>
        <text v-if="connectedPrinterMac === device.mac" class="ps-option-check">已连接</text>
      </view>
      <view class="safe-bottom"></view>
    </scroll-view>

    <scroll-view v-else class="ps-page-body ps-option-body" scroll-y>
      <view
        class="ps-option-item"
        v-for="option in activeOptions"
        :key="option"
        :class="{ 'ps-option-item--active': settings[activeOption] === option }"
        @tap="selectOption(option)"
      >
        <text>{{ option }}</text>
        <check-icon class="ps-option-check" v-if="settings[activeOption] === option" />
      </view>
    </scroll-view>
  </view>
</template>

<script setup lang="ts">
import { computed, reactive, ref } from 'vue'
import pageHeader from '@/components/page-header/page-header.vue'
import {
  PRINT_OPTION_GROUPS,
  PRINT_SETTINGS_STORAGE_KEY,
  createDefaultPrintSettings,
  normalizePrintSettings,
  type PrintOptionKey,
  type PrintSettings,
  type PrintToggleKey,
} from '@/utils/print-settings'
import {
  search as searchPrinters,
  connect as connectPrinter,
  disconnect as disconnectPrinter,
  checkConnected as checkPrinterConnected,
  getCachedPrinter,
  PrintError,
  type PrinterDevice,
} from '@/native/print'

type Panel = 'settings' | 'option' | 'bt'
interface ToggleItem {
  key: PrintToggleKey
  label: string
  desc?: string
}
interface OptionItem {
  key: PrintOptionKey
  label: string
  placeholder: string
}

const toggleItems: ToggleItem[] = [
  { key: 'autoPrint', label: '保存后自动打印', desc: '开启后保存单据自动按下方设置打印' },
  { key: 'bluetooth', label: '蓝牙打印' },
  { key: 'computer', label: '电脑打印' },
  { key: 'cloud', label: '云打印' },
  { key: 'cloudBox', label: '云盒打印' },
]
const deviceItems: OptionItem[] = [
  { key: 'bluetoothPrinter', label: '蓝牙打印机', placeholder: '点击搜索蓝牙打印机' },
  { key: 'computerEnd', label: '电脑端', placeholder: '请选择电脑端' },
  { key: 'cloudSn', label: '设备云序号', placeholder: '请绑定云序号' },
  { key: 'cloudBoxBind', label: '打印云盒', placeholder: '请绑定打印云盒' },
]
const bluetoothItems: OptionItem[] = [
  { key: 'paperSize', label: '纸张尺寸', placeholder: '80mm' },
  { key: 'printContent', label: '打印内容', placeholder: '全部内容' },
  { key: 'printStyle', label: '打印样式', placeholder: '自适应样式' },
]

function loadSettings(): PrintSettings {
  try {
    return normalizePrintSettings(uni.getStorageSync(PRINT_SETTINGS_STORAGE_KEY))
  } catch {
    return createDefaultPrintSettings()
  }
}

const settings = reactive<PrintSettings>(loadSettings())
const panel = ref<Panel>('settings')
const activeOption = ref<PrintOptionKey>('paperSize')
const activeOptions = computed(() => PRINT_OPTION_GROUPS[activeOption.value].options)

// 蓝牙打印机：真实扫描结果与真实连接状态（不使用固定候选）
const scanning = ref(false)
const discoveredPrinters = ref<PrinterDevice[]>([])
const connectedPrinterMac = ref('')
const printerConnected = ref(false)
const bluetoothError = ref('')

const bluetoothStatusText = computed(() => {
  if (scanning.value) return '正在搜索蓝牙打印机...'
  if (printerConnected.value) return `已连接：${settings.bluetoothPrinter || connectedPrinterMac.value}`
  if (bluetoothError.value) return '蓝牙打印机不可用'
  return '未连接打印机'
})

function persistSettings() {
  try {
    uni.setStorageSync(PRINT_SETTINGS_STORAGE_KEY, { ...settings })
  } catch {
    // 本地偏好保存失败不阻断设置操作
  }
}

function goBack() {
  if (panel.value !== 'settings') {
    panel.value = 'settings'
    uni.setNavigationBarTitle({ title: '打印设置' })
    return
  }
  const pages = getCurrentPages()
  if (pages.length > 1) uni.navigateBack()
  else uni.switchTab({ url: '/pages/home/home' })
}

function toggleSetting(key: PrintToggleKey) {
  settings[key] = !settings[key]
  persistSettings()
  uni.showToast({ title: settings[key] ? '已开启' : '已关闭', icon: 'none' })
}

function openOption(key: PrintOptionKey) {
  if (key === 'bluetoothPrinter') {
    panel.value = 'bt'
    bluetoothError.value = ''
    uni.setNavigationBarTitle({ title: '蓝牙打印机' })
    void refreshPrinterConnection()
    return
  }
  activeOption.value = key
  panel.value = 'option'
  uni.setNavigationBarTitle({ title: PRINT_OPTION_GROUPS[key].title })
}

async function refreshPrinterConnection() {
  try {
    const connected = await checkPrinterConnected()
    printerConnected.value = connected
    connectedPrinterMac.value = connected ? getCachedPrinter() : ''
  } catch {
    printerConnected.value = false
    connectedPrinterMac.value = ''
  }
}

async function scanBluetoothPrinters() {
  if (scanning.value) return
  scanning.value = true
  bluetoothError.value = ''
  discoveredPrinters.value = []
  try {
    const devices = await searchPrinters()
    discoveredPrinters.value = devices
  } catch (err: any) {
    bluetoothError.value = err instanceof PrintError ? err.message : (err?.message || '搜索蓝牙打印机失败，请重试')
    discoveredPrinters.value = []
    uni.showToast({ title: bluetoothError.value, icon: 'none' })
  } finally {
    scanning.value = false
  }
}

async function connectBluetoothPrinter(device: PrinterDevice) {
  if (!device?.mac) return
  bluetoothError.value = ''
  try {
    await connectPrinter(device.mac)
    printerConnected.value = true
    connectedPrinterMac.value = device.mac
    settings.bluetoothPrinter = `${device.name || '蓝牙打印机'} (${device.mac})`
    settings.bluetooth = true
    persistSettings()
    uni.showToast({ title: '打印机已连接', icon: 'success' })
  } catch (err: any) {
    printerConnected.value = false
    connectedPrinterMac.value = ''
    bluetoothError.value = err instanceof PrintError ? err.message : (err?.message || '连接打印机失败，请重试')
    uni.showToast({ title: bluetoothError.value, icon: 'none' })
  }
}

async function disconnectBluetoothPrinter() {
  try {
    await disconnectPrinter()
  } finally {
    printerConnected.value = false
    connectedPrinterMac.value = ''
    settings.bluetoothPrinter = ''
    settings.bluetooth = false
    persistSettings()
    uni.showToast({ title: '已断开打印机', icon: 'none' })
  }
}

function selectOption(value: string) {
  settings[activeOption.value] = value
  persistSettings()
  panel.value = 'settings'
  uni.setNavigationBarTitle({ title: '打印设置' })
}
</script>

<style scoped lang="scss">
.print-settings-page {
  min-height: 100vh;
  background: transparent;}

.ps-page-body {
  height: calc(100vh - 88rpx - var(--safe-top));
}

.ps-section {
  padding: 0 32rpx;
  background: $uni-bg-color;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}

.ps-section-title {
  display: block;
  padding: 24rpx 0 8rpx;
  font-size: $zx-font-caption;
  font-weight: 600;
  color: $uni-gray-500;
}

.ps-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 24rpx;
  padding: 20rpx 0;
  border-bottom: 1rpx solid $uni-gray-50;
}

.ps-row:last-child {
  border-bottom: none;
}

.ps-info {
  flex: 1;
  min-width: 0;
}

.ps-label {
  font-size: $zx-font-body;
  color: $uni-gray-700;
}

.ps-desc {
  display: block;
  margin-top: 4rpx;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ps-switch {
  position: relative;
  flex-shrink: 0;
  width: 92rpx;
  height: 52rpx;
  border-radius: 999rpx;
  background: $uni-gray-200;
  transition: background 0.2s;
}

.ps-switch--on {
  background: $uni-color-primary;
}

.ps-switch-knob {
  position: absolute;
  top: 4rpx;
  left: 4rpx;
  width: 44rpx;
  height: 44rpx;
  border-radius: 50%;
  background: $uni-bg-color;
  box-shadow: 0 2rpx 6rpx rgba(0, 0, 0, 0.15);
  transition: transform 0.2s;
}

.ps-switch--on .ps-switch-knob {
  transform: translateX(40rpx);
}

.ps-value-wrap {
  display: flex;
  align-items: center;
  gap: 8rpx;
  flex-shrink: 0;
}

.ps-value {
  font-size: $zx-font-body;
  color: $uni-gray-400;
  text-align: right;
}

.ps-chevron {
  font-size: $zx-font-subtitle;
  line-height: 1;
  color: $uni-gray-300;
}

.ps-option-body {
  background: $uni-bg-color;
}

.ps-option-item {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 28rpx 32rpx;
  border-bottom: 1rpx solid $uni-gray-50;
  font-size: $zx-font-body;
  color: $uni-gray-700;
}

.ps-option-item--active {
  color: $uni-color-primary;
  background: $uni-color-primary-soft;
}

.ps-option-check {
  color: $uni-color-primary;
  font-weight: 700;
}

.ps-bt-status {
  display: flex;
  flex-direction: column;
  gap: 8rpx;
  padding: 24rpx 32rpx;
  background: $uni-bg-color;
  border-bottom: 1rpx solid $uni-bg-color-grey;
}

.ps-bt-status-text {
  font-size: $zx-font-body;
  font-weight: 600;
  color: $uni-gray-700;
}

.ps-bt-mac {
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}

.ps-bt-actions {
  background: $uni-bg-color;
}

.ps-bt-action {
  color: $uni-color-primary;
}

.ps-bt-error {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16rpx;
  padding: 24rpx 32rpx;
  background: $uni-bg-color;
}

.ps-bt-error-text {
  flex: 1;
  font-size: $zx-font-caption;
  color: $zx-color-error;
}

.ps-bt-retry {
  padding: 8rpx 24rpx;
  border: 1rpx solid $uni-color-primary;
  border-radius: 999rpx;
  font-size: $zx-font-caption;
  color: $uni-color-primary;
}

.ps-bt-empty {
  padding: 40rpx 32rpx;
  text-align: center;
  font-size: $zx-font-caption;
  color: $uni-gray-400;
}
</style>
