import CoreGraphics

/// 本进程合成 CGEvent 的统一自签标记，供 TapEngine 在事件热路径识别并原样放行，
/// 防止用户配置 F13-F20 等中转键码动作时触发自身 EventTap 自环拦截。
enum SyntheticEventMarker {
    /// "AGCT"（AgentController）ASCII 魔数。
    static let tag: Int64 = 0x4147_4354

    static func mark(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: tag)
    }

    static func isSynthetic(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUserData) == tag
    }
}
