import AppKit
import CoreGraphics

/// 单块显示器的逻辑几何（纯数据，供活跃屏解析单测与生产共用）。
struct ScreenBox: Equatable {
    let frame: CGRect
    let visibleFrame: CGRect
}

/// 多显示器浮层与 HUD 落屏偏好（通用页配置，存 UserDefaults）。
enum HUDDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case activeScreen
    case primaryScreen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .activeScreen:  return "跟随活跃显示器"
        case .primaryScreen: return "固定主显示器"
        }
    }
}

/// 活跃屏解析：光标所在屏 > 前台窗所在屏 > 主屏；支持固定主显示器偏好。
enum ActiveScreen {
    /// 纯逻辑活跃屏挑选（AppKit 坐标系；screens[0] 约定为主屏）。
    static func resolve(cursorPoint: CGPoint,
                        frontWindowFrame: CGRect?,
                        screens: [ScreenBox],
                        mode: HUDDisplayMode = .activeScreen) -> ScreenBox? {
        guard !screens.isEmpty else { return nil }
        if mode == .primaryScreen {
            return screens.first
        }
        if let hit = screens.first(where: { $0.frame.contains(cursorPoint) }) {
            return hit
        }
        if let win = frontWindowFrame {
            var best: (box: ScreenBox, area: CGFloat)?
            for box in screens {
                let inter = box.frame.intersection(win)
                guard !inter.isNull, inter.width > 0, inter.height > 0 else { continue }
                let area = inter.width * inter.height
                if best == nil || area > best!.area {
                    best = (box, area)
                }
            }
            if let best { return best.box }
            let center = CGPoint(x: win.midX, y: win.midY)
            if let hit = screens.first(where: { $0.frame.contains(center) }) {
                return hit
            }
        }
        return screens.first
    }

    /// 运行时获取当前目标屏（主线程调用）。
    @MainActor
    static func current(frontAppPid: pid_t? = nil, mode: HUDDisplayMode = .activeScreen) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return NSScreen.main }
        if mode == .primaryScreen {
            return screens.first
        }
        let boxes = screens.map { ScreenBox(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        let cursor = NSEvent.mouseLocation
        let pid = frontAppPid ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        let winFrame = pid.flatMap { frontWindowAppKitFrame(pid: $0, primaryHeight: screens[0].frame.height) }
        guard let resolved = resolve(cursorPoint: cursor, frontWindowFrame: winFrame, screens: boxes, mode: mode),
              let idx = boxes.firstIndex(of: resolved) else {
            return NSScreen.main ?? screens.first
        }
        return screens[idx]
    }

    /// 读取指定 pid 最前在屏标准窗口的 AppKit 坐标系 frame（CG 左上原点翻转为左下原点）。
    private static func frontWindowAppKitFrame(pid: pid_t, primaryHeight: CGFloat) -> CGRect? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for info in list {
            guard let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner == pid,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let dict = info[kCGWindowBounds as String] as? [String: Any],
                  let cgRect = CGRect(dictionaryRepresentation: dict as CFDictionary),
                  cgRect.width >= 80, cgRect.height >= 60 else { continue }
            let appKitY = primaryHeight - cgRect.maxY
            return CGRect(x: cgRect.minX, y: appKitY, width: cgRect.width, height: cgRect.height)
        }
        return nil
    }
}

/// 多显示器全局坐标并集与光标边界夹紧（CGDisplayBounds 坐标系）。
enum DisplayBounds {
    static func union(of rects: [CGRect]) -> CGRect {
        guard let first = rects.first else { return .zero }
        return rects.dropFirst().reduce(first) { $0.union($1) }
    }

    /// 将目标点夹紧到全部在线显示器的有效区域内：若已落在任一屏内保持原坐标，
    /// 越界时投影到距离最近的显示器内部边界（支持异形多屏排列，不落入屏外死区）。
    static func clamp(_ point: CGPoint, to rects: [CGRect]) -> CGPoint {
        guard !rects.isEmpty else { return point }
        var bestPoint = point
        var bestDistSq = CGFloat.greatestFiniteMagnitude
        for r in rects {
            let maxX = max(r.minX, r.maxX - 1)
            let maxY = max(r.minY, r.maxY - 1)
            let cx = min(max(point.x, r.minX), maxX)
            let cy = min(max(point.y, r.minY), maxY)
            let dx = point.x - cx
            let dy = point.y - cy
            let d2 = dx * dx + dy * dy
            if d2 == 0 { return point }
            if d2 < bestDistSq {
                bestDistSq = d2
                bestPoint = CGPoint(x: cx, y: cy)
            }
        }
        return bestPoint
    }

    /// 枚举当前全部在线活动显示器的 CG 全局边界。
    static func onlineDisplayBounds() -> [CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return [CGDisplayBounds(CGMainDisplayID())]
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else {
            return [CGDisplayBounds(CGMainDisplayID())]
        }
        let bounds = ids.prefix(Int(count)).map { CGDisplayBounds($0) }
        return bounds.isEmpty ? [CGDisplayBounds(CGMainDisplayID())] : bounds
    }
}
