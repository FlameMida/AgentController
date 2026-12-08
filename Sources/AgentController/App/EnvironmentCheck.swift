import Foundation
import ApplicationServices
import CoreBluetooth
import CoreGraphics
import IOKit.hid

/// M6 环境检测纯 API（无 UI），供 M5 首次启动向导（DESIGN §7 三步向导）逐项调用。
///
/// 每项检测返回 `EnvCheckResult`：状态 + 可跳转的系统设置面板/官方下载页 URL。
/// 所有检测均为只读、快速、可重复调用，不触发权限弹窗、不修改系统状态。
enum EnvCheckState {
    case granted   // 已授权 / 已就绪
    case denied    // 明确未授权 / 未就绪
    case unknown   // 系统未返回明确结果（如从未请求过输入监控）
}

struct EnvCheckResult {
    let state: EnvCheckState
    /// 引导用户处理该项的 URL：
    /// 权限项 → 系统设置对应面板（x-apple.systempreferences:...）；
    /// BlackHole → 官方下载页。
    let guideURL: URL?
}

enum EnvironmentCheck {

    // MARK: - 辅助功能（Accessibility）

    /// `AXIsProcessTrusted`：不弹窗，只查询当前进程是否在辅助功能列表。
    static func accessibility() -> EnvCheckResult {
        EnvCheckResult(
            state: AXIsProcessTrusted() ? .granted : .denied,
            guideURL: URL(string:
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"))
    }

    /// 由用户点击授权按钮后调用：让系统登记当前 App 并显示原生辅助功能授权提示。
    @discardableResult
    static func requestAccessibility() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    // MARK: - 输入监控（Input Monitoring）

    /// `IOHIDCheckAccess(listenEvent)`：只读查询，不触发授权弹窗。
    /// 系统从未记录过本进程请求时返回 unknown。
    static func inputMonitoring() -> EnvCheckResult {
        let state: EnvCheckState
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: state = .granted
        case kIOHIDAccessTypeDenied:  state = .denied
        default:                      state = .unknown
        }
        return EnvCheckResult(
            state: state,
            guideURL: URL(string:
                "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"))
    }

    /// 由用户点击授权按钮后调用：请求系统登记输入监控权限。
    @discardableResult
    static func requestInputMonitoring() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    // MARK: - 蓝牙（Bluetooth）

    /// 将 CoreBluetooth 授权枚举映射至统一只读状态，供通用页「系统权限与授权」与自测使用。
    static func bluetoothState(from auth: CBManagerAuthorization) -> EnvCheckState {
        switch auth {
        case .allowedAlways:       return .granted
        case .denied, .restricted: return .denied
        case .notDetermined:       return .unknown
        @unknown default:          return .unknown
        }
    }

    /// 只读查询蓝牙授权状态（不弹授权窗），提供系统设置深链。
    static func bluetooth() -> EnvCheckResult {
        EnvCheckResult(
            state: bluetoothState(from: CBCentralManager.authorization),
            guideURL: URL(string:
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"))
    }

    // MARK: - 屏幕录制（Screen Recording，可选 · 窗口选择器实时缩略图）

    /// 只读查询屏幕录制权限（CGPreflightScreenCaptureAccess 绝不触发系统弹窗）。
    static func screenRecording() -> EnvCheckResult {
        EnvCheckResult(
            state: CGPreflightScreenCaptureAccess() ? .granted : .denied,
            guideURL: URL(string:
                "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"))
    }

    // MARK: - BlackHole 虚拟声卡

    static let blackHoleDriverPath = "/Library/Audio/Plug-Ins/HAL/BlackHole2ch.driver"

    /// 检测 BlackHole 2ch 驱动是否已安装且 CoreAudio `BlackHole2ch_UID` 双向流就绪（遥控器麦克风模式依赖）。
    static func blackHole() -> EnvCheckResult {
        let status = BlackHoleManager.inspect()
        return EnvCheckResult(
            state: status.isReady ? .granted : .denied,
            guideURL: BlackHoleManager.fallbackHomepageURL)
    }

    // MARK: - 遥控器连接

    /// 只读枚举 IOHID 设备集，使用多遥控器匹配规则并通过 RemoteRegistry.acceptsHIDDevice 门控。
    /// 注意：只 create + setDeviceMatchingMultiple + copyDevices，**不调用 IOHIDManagerOpen**——
    /// 枚举 device set 不需要 open，open 会触发输入监控权限判定且可能与
    /// 主 HIDEngine 的会话相互干扰。用完即弃（ARC 释放，无需 close）。
    static func remoteConnected(vendorID: Int? = nil,
                                productID: Int? = nil) -> EnvCheckResult {
        let snap = RemoteIdentity.snapshot()
        let cfgVID = vendorID ?? snap.configuredVendorID
        let cfgPID = productID ?? snap.configuredProductID
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let criteria = RemoteRegistry.hidMatchingCriteria(configuredVendorID: cfgVID,
                                                          configuredProductID: cfgPID)
        IOHIDManagerSetDeviceMatchingMultiple(manager, criteria as CFArray)
        let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
        let matched = devices.contains { dev in
            let vid = (IOHIDDeviceGetProperty(dev, kIOHIDVendorIDKey as CFString) as? NSNumber)?.intValue ?? 0
            let pid = (IOHIDDeviceGetProperty(dev, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue ?? 0
            let name = IOHIDDeviceGetProperty(dev, kIOHIDProductKey as CFString) as? String
            return RemoteRegistry.acceptsHIDDevice(vendorID: vid, productID: pid, productName: name,
                                                   configuredVendorID: cfgVID, configuredProductID: cfgPID)
        }
        return EnvCheckResult(
            state: matched ? .granted : .denied,
            guideURL: URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings"))
    }
}
