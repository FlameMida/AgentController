import SwiftUI
import AppKit

// MARK: - 官方语音品牌图标容器（22% macOS Squircle）

@MainActor
struct VoiceBrandLogoView: View {
    let toolID: VoiceToolID
    var size: CGFloat = 30

    /// 进程级解码缓存：避免拾音电平高频刷新时在主线程重复读盘与解码 PNG。
    private static var imageCache: [String: NSImage] = [:]

    var body: some View {
        let radius = size * 0.22
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            backgroundFill(for: toolID)
            if let img = loadBrandImage() {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .padding(internalPadding(for: toolID))
            } else {
                Image(systemName: VoiceToolRegistry.descriptor(for: toolID).sfSymbolFallback)
                    .font(.system(size: size * 0.48, weight: .semibold))
                    .foregroundStyle(toolID == .custom ? Color.primary : Color.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.stroke(Color.primary.opacity(0.10), lineWidth: 0.75))
        .accessibilityHidden(true)
    }

    private func loadBrandImage() -> NSImage? {
        guard let fileName = VoiceToolRegistry.descriptor(for: toolID).logoFileName else {
            return nil
        }
        if let cached = Self.imageCache[fileName] {
            return cached
        }
        guard let url = RemoteAssetBundle.brandLogoURL(fileName: fileName),
              let img = NSImage(contentsOf: url) else {
            return nil
        }
        Self.imageCache[fileName] = img
        return img
    }

    private func internalPadding(for tool: VoiceToolID) -> CGFloat {
        switch tool {
        case .doubao:
            return max(2, (size * 0.14).rounded())
        case .chatterfly, .bageshuo:
            return 0
        case .custom:
            return max(3, (size * 0.16).rounded())
        }
    }

    @ViewBuilder
    private func backgroundFill(for tool: VoiceToolID) -> some View {
        switch tool {
        case .chatterfly:
            Color(.sRGB, red: 0x0F / 255.0, green: 0x10 / 255.0, blue: 0x14 / 255.0, opacity: 1)
        case .doubao:
            Color.white
        case .bageshuo:
            Color(.sRGB, red: 0x18 / 255.0, green: 0x19 / 255.0, blue: 0x1E / 255.0, opacity: 1)
        case .custom:
            Color.secondary.opacity(0.14)
        }
    }
}

// MARK: - 苹果物理按键符号键帽组件（悬浮与点击展示全称与探测路径）

@MainActor
struct KeycapSymbolsView: View {
    let shortcut: VoiceShortcut
    var probeSource: String? = nil
    var compact: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @State private var showPopover = false

    private var tooltipText: String {
        if let probeSource, !probeSource.isEmpty {
            return "\(shortcut.fullDescription)\n探测来源：\(probeSource)"
        }
        return shortcut.fullDescription
    }

    var body: some View {
        Group {
            if compact {
                glyphRow
                    .accessibilityElement(children: .ignore)
            } else {
                Button {
                    showPopover.toggle()
                } label: {
                    glyphRow
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showPopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(shortcut.fullDescription)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)
                        if let probeSource, !probeSource.isEmpty {
                            Text("探测来源：\(probeSource)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("来源：当前工具默认或手动录制")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: 340, alignment: .leading)
                }
            }
        }
        .help(tooltipText)
        .accessibilityLabel(shortcut.fullDescription)
    }

    private var glyphRow: some View {
        HStack(spacing: compact ? 3 : 4) {
            ForEach(Array(shortcut.keycaps.enumerated()), id: \.offset) { _, glyph in
                keycapChip(glyph)
            }
        }
    }

    private func keycapChip(_ glyph: KeycapGlyph) -> some View {
        let height: CGFloat = compact ? 24 : 30
        let minWidth: CGFloat = compact ? 26 : 34
        let corner: CGFloat = compact ? 5 : 7
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        return ZStack {
            shape
                .fill(keycapFill)
                .overlay(shape.stroke(keycapBorder, lineWidth: 0.9))
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 0.5, x: 0, y: 1.2)
            Text(glyph.symbol)
                .font(glyph.isMonospace
                      ? .system(size: compact ? 10 : 12, weight: .semibold, design: .monospaced)
                      : .system(size: compact ? 12 : 14.5, weight: .semibold))
                .foregroundStyle(.primary)
                .offset(y: glyph.side != nil ? -1 : 0)
                .padding(.horizontal, glyph.isMonospace ? (compact ? 5 : 8) : (compact ? 4 : 6))
                .padding(.trailing, glyph.side != nil ? (compact ? 5 : 6) : 0)
            if let side = glyph.side {
                VStack {
                    Spacer(minLength: 0)
                    HStack {
                        Spacer(minLength: 0)
                        Text(side)
                            .font(.system(size: compact ? 7.5 : 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.trailing, compact ? 3 : 4)
                            .padding(.bottom, compact ? 1.5 : 2)
                    }
                }
            }
        }
        .frame(minWidth: minWidth, minHeight: height, maxHeight: height)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var keycapFill: LinearGradient {
        if colorScheme == .dark {
            return LinearGradient(
                colors: [Color.white.opacity(0.14), Color.white.opacity(0.08)],
                startPoint: .top, endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: [Color.white, Color(.sRGB, red: 0.95, green: 0.95, blue: 0.97, opacity: 1)],
            startPoint: .top, endPoint: .bottom
        )
    }

    private var keycapBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.22) : Color.black.opacity(0.16)
    }
}

// MARK: - 语音快捷键录制按钮与弹窗（支持单修饰键左右区分 + 组合键）

@MainActor
struct VoiceShortcutRecorderButton: View {
    let currentShortcut: VoiceShortcut
    var onRecorded: (VoiceShortcut) -> Void

    @State private var showSheet = false

    var body: some View {
        Button("录制快捷键…") {
            showSheet = true
        }
        .controlSize(.small)
        .noWrap()
        .sheet(isPresented: $showSheet) {
            VoiceShortcutRecorderSheet(initialShortcut: currentShortcut) { shortcut in
                onRecorded(shortcut)
            }
        }
    }
}

// MARK: - 快捷键录制纯状态机（支持裸 Esc 取消、左右单修饰键精确区分与多修饰键防误录）

enum VoiceShortcutRecorderOutcome: Equatable, Sendable {
    case pending
    case cancelled
    case captured(VoiceShortcut)
}

struct VoiceShortcutRecorderStateMachine: Sendable {
    private var activeModifiers: Set<String> = []
    private var pendingSoloModifier: String?
    private var taintedByMultiOrKey = false

    mutating func reset() {
        activeModifiers.removeAll()
        pendingSoloModifier = nil
        taintedByMultiOrKey = false
    }

    mutating func handleFlagsChanged(keyCode: CGKeyCode, rawFlags: UInt64) -> VoiceShortcutRecorderOutcome {
        guard let modName = VoiceShortcut.keyName(forVirtualKeyCode: keyCode),
              VoiceShortcut.isModifierKey(modName) else {
            return .pending
        }
        let pressed = Self.isModifierPressed(modName, rawFlags: rawFlags)
        if pressed {
            activeModifiers.insert(modName)
            if activeModifiers.count == 1 && !taintedByMultiOrKey {
                pendingSoloModifier = modName
            } else {
                pendingSoloModifier = nil
                taintedByMultiOrKey = true
            }
            return .pending
        } else {
            activeModifiers.remove(modName)
            if activeModifiers.isEmpty {
                defer { reset() }
                if !taintedByMultiOrKey, let solo = pendingSoloModifier, solo == modName {
                    return .captured(VoiceShortcut(keyName: solo, modifiers: []))
                }
            } else {
                pendingSoloModifier = nil
                taintedByMultiOrKey = true
            }
            return .pending
        }
    }

    mutating func handleKeyDown(keyCode: CGKeyCode, rawFlags: UInt64) -> VoiceShortcutRecorderOutcome {
        let mods = Self.modifierNames(fromRawFlags: rawFlags)
        // 裸按 Esc (keyCode 53) 取消录制并关闭弹窗，不把 Esc 录成快捷键。
        if keyCode == 53 && mods.isEmpty {
            reset()
            return .cancelled
        }
        pendingSoloModifier = nil
        taintedByMultiOrKey = true
        guard let name = VoiceShortcut.keyName(forVirtualKeyCode: keyCode) else {
            return .pending
        }
        reset()
        return .captured(VoiceShortcut(keyName: name, modifiers: mods))
    }

    /// 精确区分左右修饰键的 device-dependent 位，避免按住左 Option 再按右 Option 时判断错位。
    static func isModifierPressed(_ modName: String, rawFlags raw: UInt64) -> Bool {
        let opt = UInt64(NSEvent.ModifierFlags.option.rawValue)
        let ctrl = UInt64(NSEvent.ModifierFlags.control.rawValue)
        let cmd = UInt64(NSEvent.ModifierFlags.command.rawValue)
        let shift = UInt64(NSEvent.ModifierFlags.shift.rawValue)
        let fn = UInt64(NSEvent.ModifierFlags.function.rawValue)
        switch modName {
        case "left_option":  return (raw & opt) != 0 && ((raw & 0x20) != 0 || (raw & 0x60) == 0)
        case "right_option": return (raw & opt) != 0 && (raw & 0x40) != 0
        case "left_ctrl":    return (raw & ctrl) != 0 && ((raw & 0x01) != 0 || (raw & 0x2001) == 0)
        case "right_ctrl":   return (raw & ctrl) != 0 && (raw & 0x2000) != 0
        case "left_cmd":     return (raw & cmd) != 0 && ((raw & 0x08) != 0 || (raw & 0x18) == 0)
        case "right_cmd":    return (raw & cmd) != 0 && (raw & 0x10) != 0
        case "left_shift":   return (raw & shift) != 0 && ((raw & 0x02) != 0 || (raw & 0x06) == 0)
        case "right_shift":  return (raw & shift) != 0 && (raw & 0x04) != 0
        case "fn":           return (raw & fn) != 0
        default:             return false
        }
    }

    static func modifierNames(fromRawFlags raw: UInt64) -> [String] {
        var mods: [String] = []
        if raw & UInt64(NSEvent.ModifierFlags.control.rawValue) != 0 {
            if (raw & 0x2000) != 0 { mods.append("right_ctrl") }
            if (raw & 0x01) != 0 || (raw & 0x2001) == 0 { mods.append("left_ctrl") }
        }
        if raw & UInt64(NSEvent.ModifierFlags.option.rawValue) != 0 {
            if (raw & 0x40) != 0 { mods.append("right_option") }
            if (raw & 0x20) != 0 || (raw & 0x60) == 0 { mods.append("left_option") }
        }
        if raw & UInt64(NSEvent.ModifierFlags.shift.rawValue) != 0 {
            if (raw & 0x04) != 0 { mods.append("right_shift") }
            if (raw & 0x02) != 0 || (raw & 0x06) == 0 { mods.append("left_shift") }
        }
        if raw & UInt64(NSEvent.ModifierFlags.command.rawValue) != 0 {
            if (raw & 0x10) != 0 { mods.append("right_cmd") }
            if (raw & 0x08) != 0 || (raw & 0x18) == 0 { mods.append("left_cmd") }
        }
        return VoiceShortcut.canonicalModifiers(mods)
    }
}

@MainActor
struct VoiceShortcutRecorderSheet: View {
    let initialShortcut: VoiceShortcut
    var onConfirm: (VoiceShortcut) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var recording = false
    @State private var captured: VoiceShortcut?
    @State private var stateMachine = VoiceShortcutRecorderStateMachine()
    @State private var monitor: Any?

    var body: some View {
        SheetScaffold(title: "录制语音触发快捷键",
                      subtitle: "支持单独按一下左侧或右侧修饰键（如右 Option / 右 Control），也支持功能键或组合键；按 Esc 取消。",
                      onClose: { stopMonitor(); dismiss() },
                      closeHelp: "取消录制") {
            VStack(spacing: 14) {
                if let cap = captured {
                    KeycapSymbolsView(shortcut: cap, probeSource: "手动录制", compact: false)
                        .padding(.top, 6)
                    Text(cap.fullDescription)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else if recording {
                    Text("请按下目标快捷键…")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.vertical, 8)
                    Text("单独轻按并松开右侧 Option / Control 等修饰键即可录入单修饰键；按住修饰键再按其他键录入组合键；按 Esc 取消。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    KeycapSymbolsView(shortcut: initialShortcut, compact: false)
                    Button("开始录制") { startMonitor() }
                        .controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        } footer: {
            Button("取消") {
                stopMonitor()
                dismiss()
            }
            Spacer()
            if let cap = captured {
                Button("重录") {
                    captured = nil
                    stateMachine.reset()
                    startMonitor()
                }
                Button("应用快捷键") {
                    stopMonitor()
                    onConfirm(cap)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 380)
        .onAppear { startMonitor() }
        .onDisappear { stopMonitor() }
    }

    private func startMonitor() {
        guard monitor == nil else { recording = true; return }
        recording = true
        stateMachine.reset()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { ev in
            let code = CGKeyCode(ev.keyCode)
            let rawFlags = UInt64(ev.modifierFlags.rawValue)
            let outcome: VoiceShortcutRecorderOutcome
            if ev.type == .flagsChanged {
                outcome = stateMachine.handleFlagsChanged(keyCode: code, rawFlags: rawFlags)
            } else {
                outcome = stateMachine.handleKeyDown(keyCode: code, rawFlags: rawFlags)
            }
            switch outcome {
            case .pending:
                return nil
            case .cancelled:
                stopMonitor()
                dismiss()
                return nil
            case .captured(let shortcut):
                captured = shortcut
                recording = false
                stopMonitor()
                return nil
            }
        }
    }

    private func stopMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        stateMachine.reset()
    }
}
