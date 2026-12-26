import Foundation

/// 绑定中的一个动作位：短按 / 长按 / 双击 / 某模式的短按替代（仅层 2 / 层 3）。
enum MappingSlot: Hashable {
    case tap, hold, double, layer(Int)
}

/// 槽位来源：本 profile 显式设置 / 继承全局 / 未设置。
enum SlotSource: Equatable {
    case appOverride, inherited, unset
}

struct SlotResolution: Equatable {
    let action: Action?
    let source: SlotSource
}

/// 槽位来源解析与「恢复继承」（spec「App 场景槽位显示来源并可恢复继承」）。
/// 合并语义与 `MappingDetailResolver.binding` 一致：逐槽位覆盖，手势 / 模式字典逐键合并。
enum SlotResolver {

    static func value(of binding: KeyBinding?, slot: MappingSlot) -> Action? {
        guard let binding else { return nil }
        switch slot {
        case .tap:          return binding.tap
        case .hold:         return binding.hold
        case .double:       return binding.double
        case .layer(let n): return binding.layers?["\(n)"]
        }
    }

    /// 单一事实源：逐槽位合并 base 与 overlay（overlay 显式声明的槽位覆盖 base，layers 逐键合并）。
    static func merge(base: KeyBinding?, overlay: KeyBinding?) -> KeyBinding? {
        guard let overlay else { return base }
        guard var merged = base else { return overlay }
        mergeInto(overlay, dst: &merged, force: true)
        return merged
    }

    /// 按 profile 解析某键的实际生效 KeyBinding（非 global 逐槽位叠加在 global 之上）。
    static func binding(in config: MappingConfig, profile: String, key: RemoteKey) -> KeyBinding? {
        let global = config.profiles["global"]?[key.rawValue]
        guard profile != "global" else { return global }
        return merge(base: global, overlay: config.profiles[profile]?[key.rawValue])
    }

    /// 单键槽位原地合并：force=true 覆盖已有槽位；force=false 仅填空槽。
    static func mergeInto(_ src: KeyBinding, dst: inout KeyBinding, force: Bool) {
        if let v = src.tap,    force || dst.tap == nil    { dst.tap = v }
        if let v = src.hold,   force || dst.hold == nil   { dst.hold = v }
        if let v = src.double, force || dst.double == nil { dst.double = v }
        if let l = src.layers {
            var merged = dst.layers ?? [:]
            for (layer, act) in l where force || merged[layer] == nil { merged[layer] = act }
            dst.layers = merged.isEmpty ? nil : merged
        }
    }

    /// 判断非 global profile 移除某槽位覆盖后，是否仍存在有效回退动作（含全局继承、层回退 tap 或 OK 默认回车）。
    static func hasEffectiveFallbackWhenUnset(config: MappingConfig,
                                              profile: String,
                                              key: RemoteKey,
                                              slot: MappingSlot) -> Bool {
        guard profile != "global" else { return false }
        let globalBinding = config.profiles["global"]?[key.rawValue]
        switch slot {
        case .tap:
            // 非全局 OK 在引擎层 0 恒有原生 Return 回退，选「无」必须显式写 Action.none 才能禁用。
            if key == .ok { return true }
            return effectiveAction(globalBinding?.tap) != nil
        case .hold:
            return effectiveAction(globalBinding?.hold) != nil
        case .double:
            return effectiveAction(globalBinding?.double) != nil
        case .layer(let n):
            if let globalLayer = globalBinding?.layers?["\(n)"] {
                return effectiveAction(globalLayer) != nil
            }
            // 全局该层未设时，引擎会回退到 (profile, key) 合并后的 tap 动作（含 TV 开关层或保护基础 tap）。
            let mergedTap = binding(in: config, profile: profile, key: key)?.tap
            return effectiveAction(mergedTap) != nil
        }
    }

    /// 写入某槽位动作：global 选「无」恒置 nil；非 global 选「无」依 hasEffectiveFallbackWhenUnset 决定写入
    /// Action.none（显式禁用）或 nil（无有效回退直接清理，先归一化空 layers 再移除空 KeyBinding）。
    static func setAction(_ action: Action?,
                          config: MappingConfig,
                          profile: String,
                          key: RemoteKey,
                          slot: MappingSlot) -> MappingConfig {
        let resolvedValue: Action?
        if let concrete = effectiveAction(action) {
            resolvedValue = concrete
        } else if profile != "global",
                  hasEffectiveFallbackWhenUnset(config: config, profile: profile, key: key, slot: slot) {
            resolvedValue = Action.none
        } else {
            resolvedValue = nil
        }

        var out = config
        var table = out.profiles[profile] ?? [:]
        var b = table[key.rawValue] ?? KeyBinding()
        switch slot {
        case .tap:    b.tap = resolvedValue
        case .hold:   b.hold = resolvedValue
        case .double: b.double = resolvedValue
        case .layer(let n):
            var l = b.layers ?? [:]
            if let resolvedValue { l["\(n)"] = resolvedValue } else { l.removeValue(forKey: "\(n)") }
            b.layers = l.isEmpty ? nil : l
        }
        if b.layers?.isEmpty == true { b.layers = nil }
        if b.tap == nil, b.hold == nil, b.double == nil, b.layers == nil {
            table.removeValue(forKey: key.rawValue)
        } else {
            table[key.rawValue] = b
        }
        out.profiles[profile] = table
        return out
    }

    /// 统计非 global profile 的非空专属覆盖键数（含显式写入 Action.none 禁用的键）。
    static func overrideKeyCount(config: MappingConfig, profile: String) -> Int {
        guard profile != "global", let entries = config.profiles[profile] else { return 0 }
        return entries.values.filter { b in
            b.tap != nil || b.hold != nil || b.double != nil || (b.layers?.isEmpty == false)
        }.count
    }

    static func resolve(config: MappingConfig, profile: String, key: RemoteKey, slot: MappingSlot) -> SlotResolution {
        let own = value(of: config.profiles[profile]?[key.rawValue], slot: slot)
        if let own { return SlotResolution(action: own, source: .appOverride) }
        if profile == "global" { return SlotResolution(action: nil, source: .unset) }
        if let inherited = value(of: config.profiles["global"]?[key.rawValue], slot: slot) {
            return SlotResolution(action: inherited, source: .inherited)
        }
        return SlotResolution(action: nil, source: .unset)
    }

    /// 移除非 global profile 中某槽位的显式设置。空字典置 nil；四个字段全空时移除该键条目；
    /// profile 本身即使变空也保留（场景列表不变）。对 global 原样返回。
    static func removingOverride(config: MappingConfig, profile: String, key: RemoteKey, slot: MappingSlot) -> MappingConfig {
        guard profile != "global",
              var entries = config.profiles[profile],
              var binding = entries[key.rawValue] else { return config }
        switch slot {
        case .tap:    binding.tap = nil
        case .hold:   binding.hold = nil
        case .double: binding.double = nil
        case .layer(let n):
            binding.layers?.removeValue(forKey: "\(n)")
        }
        if binding.layers?.isEmpty == true { binding.layers = nil }
        if binding.tap == nil, binding.hold == nil, binding.double == nil, binding.layers == nil {
            entries.removeValue(forKey: key.rawValue)
        } else {
            entries[key.rawValue] = binding
        }
        var out = config
        out.profiles[profile] = entries
        return out
    }

    static func selfCheck() -> Bool {
        let ctx = TestContext(suite: "mapping")
        selfCheck(into: ctx)
        return ctx.failedCount == 0
    }

    static func selfCheck(into ctx: TestContext) {
        func check(_ cond: Bool, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, "SlotResolver: \(msg)", file: file, line: line)
        }
        let ghostty = "com.mitchellh.ghostty"
        let ctrlC = Action.keyStroke(key: "c", mods: ["control"])
        var cfg = MappingConfig()
        cfg.profiles["global"] = [
            "home": KeyBinding(tap: .system("show_desktop")),
            "ok": KeyBinding(layers: ["2": .system("mission_control"), "3": .focusInput]),
        ]
        cfg.profiles[ghostty] = ["home": KeyBinding(tap: ctrlC)]

        check(resolve(config: cfg, profile: "global", key: .home, slot: .tap)
              == SlotResolution(action: .system("show_desktop"), source: .appOverride), "global home tap")
        check(resolve(config: cfg, profile: "global", key: .back, slot: .tap)
              == SlotResolution(action: nil, source: .unset), "global back tap")
        check(resolve(config: cfg, profile: ghostty, key: .home, slot: .tap)
              == SlotResolution(action: ctrlC, source: .appOverride), "ghostty home tap")
        check(resolve(config: cfg, profile: ghostty, key: .home, slot: .hold)
              == SlotResolution(action: nil, source: .unset), "ghostty home hold")
        check(resolve(config: cfg, profile: ghostty, key: .ok, slot: .layer(2))
              == SlotResolution(action: .system("mission_control"), source: .inherited), "ghostty ok layer 2")
        check(resolve(config: cfg, profile: ghostty, key: .ok, slot: .layer(3))
              == SlotResolution(action: .focusInput, source: .inherited), "ghostty ok layer 3")
        check(resolve(config: cfg, profile: ghostty, key: .volUp, slot: .tap)
              == SlotResolution(action: nil, source: .unset), "ghostty volUp tap")

        let restored = removingOverride(config: cfg, profile: ghostty, key: .home, slot: .tap)
        check(resolve(config: restored, profile: ghostty, key: .home, slot: .tap)
              == SlotResolution(action: .system("show_desktop"), source: .inherited), "restored inherits")
        check(restored.profiles[ghostty]?["home"] == nil, "empty entry removed")
        check(restored.profiles[ghostty] != nil, "profile kept")

        var withHold = cfg
        withHold.profiles[ghostty]?["home"]?.hold = .system("lock_screen")
        let onlyTap = removingOverride(config: withHold, profile: ghostty, key: .home, slot: .tap)
        check(onlyTap.profiles[ghostty]?["home"]?.hold == .system("lock_screen"), "hold kept")
        check(onlyTap.profiles[ghostty]?["home"]?.tap == nil, "tap removed")

        var layered = cfg
        layered.profiles[ghostty]?["ok"] = KeyBinding(layers: ["2": .system("launchpad"),
                                                               "3": .system("mute")])
        let l1 = removingOverride(config: layered, profile: ghostty, key: .ok, slot: .layer(2))
        check(l1.profiles[ghostty]?["ok"]?.layers == ["3": .system("mute")], "layer 2 removed")
        let l2 = removingOverride(config: l1, profile: ghostty, key: .ok, slot: .layer(3))
        check(l2.profiles[ghostty]?["ok"] == nil, "entry removed after last layer slot")

        let same = removingOverride(config: cfg, profile: "global", key: .home, slot: .tap)
        check(same.profiles["global"]?["home"]?.tap == .system("show_desktop"), "global untouched")
    }
}
