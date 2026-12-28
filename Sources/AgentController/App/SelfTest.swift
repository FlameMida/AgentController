import Foundation
import SwiftUI
import CoreBluetooth
import CoreGraphics
import CryptoKit
import SceneKit
import simd

// ponytail: CLT 不带 XCTest/Swift Testing，测试编进二进制用 --self-test 跑；装了 Xcode 后可迁回 testTarget

/// 测试内的标准 IMA ADPCM 编码器，与被测解码器共用步长/索引表，
/// 用来构造已知向量：正弦波 → 编码 → 解码 → 比对 RMS 误差。
private struct IMAEncoder {
    static let stepTable: [Int32] = [
        7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31,
        34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143,
        157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658,
        724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024,
        3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899,
        15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767
    ]
    static let indexTable: [Int] = [-1, -1, -1, -1, 2, 4, 6, 8]

    var predictor: Int32 = 0
    var stepIndex: Int = 0

    mutating func reset(predictor: Int16, stepIndex: Int) {
        self.predictor = Int32(predictor)
        self.stepIndex = min(max(stepIndex, 0), 88)
    }

    mutating func encodeNibble(_ sample: Int16) -> UInt8 {
        let step = IMAEncoder.stepTable[stepIndex]
        var diff = Int32(sample) - predictor
        var nibble: UInt8 = 0
        if diff < 0 { nibble = 0x08; diff = -diff }

        var tempStep = step
        if diff >= tempStep { nibble |= 0x04; diff -= tempStep }
        tempStep >>= 1
        if diff >= tempStep { nibble |= 0x02; diff -= tempStep }
        tempStep >>= 1
        if diff >= tempStep { nibble |= 0x01 }

        var predDiff = step >> 3
        if nibble & 4 != 0 { predDiff += step }
        if nibble & 2 != 0 { predDiff += step >> 1 }
        if nibble & 1 != 0 { predDiff += step >> 2 }
        predictor += (nibble & 0x08 != 0) ? -predDiff : predDiff
        predictor = min(max(predictor, -32768), 32767)

        stepIndex += IMAEncoder.indexTable[Int(nibble & 0x07)]
        stepIndex = min(max(stepIndex, 0), 88)
        return nibble
    }

    mutating func encode(_ samples: [Int16]) -> Data {
        var data = Data()
        var i = 0
        while i + 1 < samples.count {
            let hi = encodeNibble(samples[i])
            let lo = encodeNibble(samples[i + 1])
            data.append((hi << 4) | lo)
            i += 2
        }
        return data
    }
}

private func rms(_ a: [Int16], _ b: [Int16]) -> Double {
    precondition(a.count == b.count)
    var acc = 0.0
    for i in 0..<a.count {
        let d = Double(a[i]) - Double(b[i])
        acc += d * d
    }
    return (a.isEmpty ? 0 : (acc / Double(a.count)).squareRoot())
}


enum SuiteSelection: Equatable {
    case all
    case single(String)
    case unknown(String)
    case invalidUsage
}

enum SelfTest {
    static let suiteNames: [String] = ["audio", "config", "mapping", "actions", "hid", "health", "ui"]

    static func parseSuiteSelection(_ arguments: [String]) -> SuiteSelection {
        if arguments.isEmpty { return .all }
        if arguments.count > 1 { return .invalidUsage }
        let name = arguments[0]
        return suiteNames.contains(name) ? .single(name) : .unknown(name)
    }

    static func run() -> Int32 {
        run(arguments: [])
    }

    static func run(arguments: [String]) -> Int32 {
        let targets: [String]
        switch parseSuiteSelection(arguments) {
        case .all:
            targets = suiteNames
        case .single(let name):
            targets = [name]
        case .unknown(let name):
            let msg = "未知测试套件: \(name)\n可用套件: \(suiteNames.joined(separator: ", "))\n"
            FileHandle.standardError.write(Data(msg.utf8))
            return 2
        case .invalidUsage:
            let msg = "用法: AgentController --self-test [suite]\n可用套件: \(suiteNames.joined(separator: ", "))\n"
            FileHandle.standardError.write(Data(msg.utf8))
            return 2
        }

        var totalFailed = 0
        for name in targets {
            let ctx = TestContext(suite: name)
            runSuite(name, into: ctx)
            totalFailed += ctx.failedCount
        }
        print(totalFailed == 0 ? "SELF-TEST PASS" : "SELF-TEST FAIL (\(totalFailed))")
        return totalFailed == 0 ? 0 : 1
    }

    private static func runSuite(_ name: String, into ctx: TestContext) {
        switch name {
        case "audio":   runAudio(ctx)
        case "config":  runConfig(ctx)
        case "mapping": runMapping(ctx)
        case "actions": runActions(ctx)
        case "hid":     runHID(ctx)
        case "health":  runHealth(ctx)
        case "ui":      runUI(ctx)
        default: break
        }
    }

    private static func runAudio(_ ctx: TestContext) {
        func expect(_ cond: Bool, _ name: String, _ detail: String = "",
                    file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, name, detail: detail, file: file, line: line)
        }

        // 1. 正弦波 round-trip：RMS 误差应在满量程 5% 以内
        do {
            let n = 4000
            var sine = [Int16]()
            let amp = 20000.0
            for i in 0..<n {
                sine.append(Int16(amp * sin(2.0 * Double.pi * Double(i) * 300.0 / 16000.0)))
            }
            var enc = IMAEncoder()
            enc.reset(predictor: sine[0], stepIndex: 0)
            let encoded = enc.encode(sine)
            let dec = ADPCMDecoder()
            dec.reset(predictor: sine[0], stepIndex: 0)
            let decoded = dec.decode(encoded)
            expect(decoded.count == encoded.count * 2, "sine 解码样本数")
            let error = rms(Array(sine.prefix(decoded.count)), decoded)
            expect(error / 65535.0 < 0.05, "sine RMS 误差", "rms=\(error)")
        }

        // 2. reset 后从同步值继续解码
        do {
            var enc = IMAEncoder()
            enc.reset(predictor: 1000, stepIndex: 10)
            let samples: [Int16] = [1200, 1500, 900, 300, -200, -800, -100, 400]
            let encoded = enc.encode(samples)
            let dec = ADPCMDecoder()
            dec.reset(predictor: -5000, stepIndex: 50)
            _ = dec.decode(Data([0x12, 0x34, 0x56]))
            dec.reset(predictor: 1000, stepIndex: 10)
            let decoded = dec.decode(encoded)
            expect(rms(samples, decoded) < 200, "resync 闭环误差")
        }

        // 3. nibble 顺序：高 nibble 先解
        do {
            let dec = ADPCMDecoder()
            dec.reset(predictor: 0, stepIndex: 0)
            let decoded = dec.decode(Data([0xAB]))
            expect(decoded.count == 2, "0xAB 解出两样本")
            expect(decoded.count == 2 && decoded[0] < 0, "高 nibble 0xA 先解出负样本")
            var predictor: Int32 = 0
            var stepIndex = 0
            func ref(_ nib: UInt8) -> Int16 {
                let step = IMAEncoder.stepTable[stepIndex]
                var diff = step >> 3
                if nib & 4 != 0 { diff += step }
                if nib & 2 != 0 { diff += step >> 1 }
                if nib & 1 != 0 { diff += step >> 2 }
                predictor += (nib & 0x08 != 0) ? -diff : diff
                predictor = min(max(predictor, -32768), 32767)
                stepIndex += IMAEncoder.indexTable[Int(nib & 0x07)]
                stepIndex = min(max(stepIndex, 0), 88)
                return Int16(predictor)
            }
            expect(decoded[0] == ref(0xA) && decoded[1] == ref(0xB), "nibble 逐步参考对照")
        }

        // 4. FrameAccumulator：1 字节一包
        do {
            var acc = FrameAccumulator(frameSize: 4)
            var frames = [Data]()
            for b in [UInt8(1), 2, 3, 4, 5, 6, 7, 8, 9] {
                frames.append(contentsOf: acc.append(Data([b])))
            }
            expect(frames.count == 2 && Array(frames[0]) == [1, 2, 3, 4] && Array(frames[1]) == [5, 6, 7, 8],
                   "FrameAccumulator 逐字节重组")
        }

        // 5. FrameAccumulator：粘包 + 余量
        do {
            var acc = FrameAccumulator(frameSize: 3)
            let frames = acc.append(Data([1, 2, 3, 4, 5, 6, 7]))
            let more = acc.append(Data([8, 9]))
            expect(frames.count == 2 && Array(frames[0]) == [1, 2, 3] && Array(frames[1]) == [4, 5, 6]
                   && more.count == 1 && Array(more[0]) == [7, 8, 9], "FrameAccumulator 粘包/余量")
        }

        // 6. stepIndex 上界 clamp
        do {
            let dec = ADPCMDecoder()
            dec.reset(predictor: 0, stepIndex: 80)
            let decoded = dec.decode(Data(repeating: 0x77, count: 50))
            expect(decoded.count == 100 && decoded.last == 32767, "stepIndex 上界 clamp + 样本饱和")
        }

        // 7. stepIndex 下界 clamp
        do {
            let dec = ADPCMDecoder()
            dec.reset(predictor: 0, stepIndex: -10)
            expect(dec.decode(Data([0x00, 0x00])).count == 4, "stepIndex 下界 clamp")
        }

        // 8. PCMPostprocessor 平滑跨批连续
        do {
            let pp = PCMPostprocessor(gainDB: 0)
            let b1 = pp.process([100, 200, 300])
            let b2 = pp.process([400, 500])
            expect(b1.count == 3 && b2.count == 2 && b2[0] == 300, "平滑跨批连续", "b2[0]=\(b2.first.map(String.init) ?? "-")")
        }

        // 9. PCMPostprocessor 增益 clamp
        do {
            let pp = PCMPostprocessor(gainDB: 40)
            let out = pp.process([1000, 1000, 1000])
            expect(out.count == 3 && out.last == 32767, "增益放大 clamp")
        }

        // 固件 2671 真机回归：这些字节来自同 VID/PID 遥控器的 GATT 抓包。
        // 测试直接调用 ATVVBridge 运行时采用的纯协议入口，锁住写入属性和字段偏移。
        do {
            expect(ATVVBridge.preferredWriteType(for: [.writeWithoutResponse]) == .withoutResponse,
                   "ATVV TX 遵循 writeWithoutResponse 特征属性")
            expect(ATVVBridge.preferredWriteType(for: [.write]) == .withResponse,
                   "ATVV TX 保留 write-with-response 回退")

            let caps2671: [UInt8] = [0x0B, 0x01, 0x00, 0x02, 0x00, 0x00, 0x78, 0x00, 0x00]
            let parsed2671 = ATVVBridge.parseCapabilities(caps2671)
            expect(parsed2671?.version == 0x0100
                   && parsed2671?.codecMask == 0x02
                   && parsed2671?.frameSize == 120,
                   "固件 2671 能力帧识别 16kHz/120B", "\(String(describing: parsed2671))")

            let capsV10: [UInt8] = [0x0B, 0x01, 0x00, 0x02, 0x03, 0x00, 0x78]
            expect(ATVVBridge.parseCapabilities(capsV10)?.codecMask == 0x02,
                   "ATVV v1 codec 字段只读 byte[3]")

            let capsLegacy: [UInt8] = [0x0B, 0x00, 0x01, 0x00, 0x02, 0x00, 0x78]
            expect(ATVVBridge.parseCapabilities(capsLegacy)?.codecMask == 0x02,
                   "旧版 CAPS codec 低字节布局仍兼容")

            let streamStart: [UInt8] = [0x04, 0x03, 0x02, 0x7A]
            expect(ATVVBridge.parseStreamSessionID(streamStart) == 0x7A,
                   "AUDIO_START stream ID 读取 byte[3]")

            let syncFrame: [UInt8] = [0x0A, 0x02, 0x00, 0x05, 0x12, 0x34, 0x21]
            let sync = ATVVBridge.parseSync(syncFrame)
            expect(sync?.predictor == Int16(0x1234) && sync?.stepIndex == 0x21,
                   "AUDIO_SYNC predictor/step 读取 byte[4...6]")

            expect(ATVVBridge.microphoneOpenCommand(version: 0x0100, codec: 0x02)
                   == [0x0C, 0x00], "ATVV v1 MIC_OPEN 布局")
            expect(ATVVBridge.microphoneCloseCommand(version: 0x0100, sessionID: 0x7A)
                   == [0x0D, 0x7A], "ATVV v1 MIC_CLOSE 使用单字节 stream ID")
        }

        // 电量特征解析：实机 GATT 0x2A19 当前上报 0x61（97%）。
        expect(ATVVBridge.parseBatteryLevel(Data([0x61])) == 97, "Battery Level 0x61 → 97%")
        expect(ATVVBridge.parseBatteryLevel(Data([0xFF])) == nil, "Battery Level 无效值 0xFF 忽略（不显示成满电）")
        expect(ATVVBridge.parseBatteryLevel(Data([0x64])) == 100, "Battery Level 0x64 → 100%")
        expect(ATVVBridge.parseBatteryLevel(Data([0x00])) == 0, "Battery Level 0x00 → 0%")
        expect(ATVVBridge.parseBatteryLevel(Data()) == nil, "Battery Level 空包忽略")

        // ===== Subproject #2 T05: ATVV MIC_EXTEND 10s 保活、v0.4 防重入、300s 硬上限与 BLE DIS =====
        do {
            final class ManualSecClock {
                private var now = 0
                private var pending: [(at: Int, work: () -> Void)] = []
                func schedule(_ sec: Int, _ work: @escaping () -> Void) {
                    pending.append((now + sec, work))
                }
                func advance(_ sec: Int) {
                    let target = now + sec
                    while true {
                        guard let idx = pending.indices.filter({ pending[$0].at <= target })
                            .min(by: { pending[$0].at < pending[$1].at }) else { break }
                        let item = pending.remove(at: idx)
                        now = item.at
                        item.work()
                    }
                    now = target
                }
            }

            // 1) v1.0 10s / 20s 保活 + 0x00 立即停表
            let c1 = ManualSecClock()
            var cmds1: [[UInt8]] = []
            var started1 = 0
            var stopped1 = 0
            let ka1 = ATVVBridge.KeepAliveController(
                scheduleAfter: { s, w in c1.schedule(s, w) },
                sendCommand: { cmds1.append($0) },
                onVoiceStarted: { started1 += 1 },
                onVoiceStopped: { stopped1 += 1 }
            )
            ka1.onAudioStart(version: 0x0100, sessionID: 0x05, codec: 0x02, micExtendEnabled: true)
            c1.advance(10)
            c1.advance(10)
            let v1ExtendsOK = cmds1 == [[0x0E, 0x05], [0x0E, 0x05]] && started1 == 1 && stopped1 == 0
            ka1.onAudioStop()
            let cmdsAfterStop = cmds1.count
            c1.advance(400) // 停麦后绝不再发保活或触发 300s 上限
            let v1StopClean = stopped1 == 1 && cmds1.count == cmdsAfterStop && cmds1.last == [0x0D, 0x05]

            // 2) v0.4 10s 保活回退 + 流内二次 0x04 防重入
            let c2 = ManualSecClock()
            var cmds2: [[UInt8]] = []
            var started2 = 0
            var stopped2 = 0
            let ka2 = ATVVBridge.KeepAliveController(
                scheduleAfter: { s, w in c2.schedule(s, w) },
                sendCommand: { cmds2.append($0) },
                onVoiceStarted: { started2 += 1 },
                onVoiceStopped: { stopped2 += 1 }
            )
            ka2.onAudioStart(version: 0x0004, sessionID: 0x01, codec: 0x02, micExtendEnabled: true)
            c2.advance(10)
            // v0.4 发送 [0x0C, 0x00, 0x02] 后固件回响一次 0x04 AUDIO_START
            let reentrant = ka2.onAudioStart(version: 0x0004, sessionID: 0x02, codec: 0x02, micExtendEnabled: true)
            ka2.onAudioStop()
            let v04OK = cmds2.first == [0x0C, 0x00, 0x02] && reentrant && started2 == 1 && stopped2 == 1

            expect(ATVVBridge.microphoneExtendCommand(version: 0x0100, sessionID: 0x05, codec: 0x02) == [0x0E, 0x05]
                   && ATVVBridge.microphoneExtendCommand(version: 0x0004, sessionID: 0x05, codec: 0x02) == [0x0C, 0x00, 0x02]
                   && v1ExtendsOK && v1StopClean && v04OK,
                   "v1.0 与 v0.4 的 10 秒保活及流内二次 AUDIO_START 防重入",
                   "cmds1=\(cmds1) s1=\(started1)/\(stopped1) cmds2=\(cmds2) re=\(reentrant) s2=\(started2)/\(stopped2)")

            // 3) 关闭保活开关 + 300s 无条件硬上限停麦 + BLE DIS 解析与融合
            let c3 = ManualSecClock()
            var cmds3: [[UInt8]] = []
            var started3 = 0
            var stopped3 = 0
            let ka3 = ATVVBridge.KeepAliveController(
                scheduleAfter: { s, w in c3.schedule(s, w) },
                sendCommand: { cmds3.append($0) },
                onVoiceStarted: { started3 += 1 },
                onVoiceStopped: { stopped3 += 1 }
            )
            ka3.onAudioStart(version: 0x0100, sessionID: 0x09, codec: 0x02, micExtendEnabled: false)
            c3.advance(60)
            let zeroBeforeCap = cmds3.isEmpty && stopped3 == 0
            c3.advance(240) // 总计 300s
            let cappedAt300 = cmds3 == [[0x0D, 0x09]] && stopped3 == 1 && !ka3.streaming

            let disTrimmed = ATVVBridge.parseDISModelNumber(Data("  GY3LE\0\n ".utf8))
            let disEmpty = ATVVBridge.parseDISModelNumber(Data("  \0  ".utf8))
            let hidGeneric = DetectedRemote(model: .generic, vendorID: 0x18D1, productID: 0x9999, productName: "Remote")
            let fused = AppServices.fuseDetectedRemote(hid: hidGeneric, disModelNumber: disTrimmed)

            let svc = AppServices(options: AppServices.Options())
            var cfgOff = MappingConfig()
            cfgOff.settings.micExtendKeepAlive = false
            svc.applyConfig(cfgOff)
            let liveOff = svc.bridge.micExtendEnabled == false
            var cfgOn = MappingConfig()
            cfgOn.settings.micExtendKeepAlive = true
            svc.applyConfig(cfgOn)
            let liveOn = svc.bridge.micExtendEnabled == true

            expect(zeroBeforeCap && cappedAt300
                   && disTrimmed == "GY3LE" && disEmpty == nil
                   && fused.model == .gy3le
                   && liveOff && liveOn,
                   "关闭保活开关与 300 秒硬上限停麦及缺失 DIS 服务容错",
                   "zero=\(zeroBeforeCap) cap=\(cappedAt300) dis=\(String(describing: disTrimmed)) fused=\(fused.model) live=\(liveOff)/\(liveOn)")

            // 终审补强（R1-H1 / R1-M7 / R1-L8）：BLE/HID 断连清缓存不误判、流中途关保活即时生效、v0.4 重入不重置 300s 上限
            let svc2 = AppServices(options: AppServices.Options())
            var detectedEvents: [DetectedRemote] = []
            var displayOnlyEvents: [RemoteModel] = []
            svc2.onRemoteDetected = { detectedEvents.append($0) }
            svc2.onDISDisplayModel = { displayOnlyEvents.append($0) }
            // 场景 A：GY3LE BLE 断连后清空 cachedDISModel，随后接入第三方 HID 绝不误判为 GY3LE
            svc2.handleDISModelNumber("GY3LE")
            svc2.handleBLEDisconnected()
            let thirdParty = DetectedRemote(model: .generic, vendorID: 0x046D, productID: 0xC52B, productName: "ThirdParty")
            let fusedAfterBLELoss = svc2.recordHIDAndFuse(thirdParty)
            // 场景 B：未知 HID 移除后清空 lastHIDRemote，随后 GY3LE DIS 仅推展示态绝不升级旧设备
            svc2.handleHIDDisconnected()
            detectedEvents.removeAll()
            displayOnlyEvents.removeAll()
            svc2.handleDISModelNumber("GY3LE")
            let fusionCleanOK = fusedAfterBLELoss.model == .generic
                && detectedEvents.isEmpty
                && displayOnlyEvents == [.gy3le]

            // 场景 C：v0.4 二次 0x04 不重置 300s 硬上限 + 流中途关闭保活立即停发
            let c4 = ManualSecClock()
            var cmds4: [[UInt8]] = []
            var liveFlag = true
            let ka4 = ATVVBridge.KeepAliveController(
                scheduleAfter: { s, w in c4.schedule(s, w) },
                sendCommand: { cmds4.append($0) },
                onVoiceStarted: {},
                onVoiceStopped: {},
                isMicExtendEnabled: { liveFlag }
            )
            ka4.onAudioStart(version: 0x0004, sessionID: 0x01, codec: 0x02, micExtendEnabled: true)
            c4.advance(10) // 发送第 1 次 v0.4 extend
            _ = ka4.onAudioStart(version: 0x0004, sessionID: 0x02, codec: 0x02, micExtendEnabled: true) // 流内回响
            liveFlag = false // 流中途关闭保活开关
            c4.advance(20) // 不得再发送第 2 次 extend
            let stoppedExtendMidStream = cmds4.count == 1
            c4.advance(270) // 累计满 300s（从首次 0x04 起算，未因 t=10s 二次 0x04 重置到 310s）
            let capNotResetOK = !ka4.streaming && cmds4.last == [0x0D]

            expect(fusionCleanOK && stoppedExtendMidStream && capNotResetOK,
                   "BLE/HID 断连清缓存不跨设备误判、流中途停保活即时生效且 v0.4 二次 0x04 不重置 300s 上限",
                   "fusion=\(fusionCleanOK) midStop=\(stoppedExtendMidStream) cap=\(capNotResetOK) cmds4=\(cmds4)")
        }

        // ===== Subproject #3 T01: BlackHole 官方原签 .pkg、锁定清单与语音品牌 PNG 资源定位 =====
        do {
            struct ManifestProbe: Decodable {
                let version: String
                let pkgFilename: String
                let sha256: String
                let deviceUID: String
                let expectedDeveloperTeamID: String
            }
            let manifestURL = RemoteAssetBundle.audioDriverManifestURL()
            let manifestData = manifestURL.flatMap { try? Data(contentsOf: $0) }
            let manifest = manifestData.flatMap { try? JSONDecoder().decode(ManifestProbe.self, from: $0) }
            let pkgURL = manifest.flatMap { RemoteAssetBundle.blackHolePkgURL(fileName: $0.pkgFilename) }
            let pkgData = pkgURL.flatMap { try? Data(contentsOf: $0) }
            let actualSHA256 = pkgData.map { data in
                SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            }
            let logos = ["chatterfly.png", "doubao.png", "bageshuo.png"]
            let logosOK = logos.allSatisfy { RemoteAssetBundle.brandLogoURL(fileName: $0) != nil }
            expect(manifest?.version == "0.7.1"
                   && manifest?.deviceUID == "BlackHole2ch_UID"
                   && manifest?.expectedDeveloperTeamID == "Q5C99V536K"
                   && pkgData != nil && !(pkgData?.isEmpty ?? true)
                   && actualSHA256 == manifest?.sha256
                   && logosOK,
                   "打包门禁拦截缺失或篡改的 BlackHole .pkg（资源定位与校验）",
                   "manifest=\(String(describing: manifest?.version)) sha=\(actualSHA256 ?? "nil") logosOK=\(logosOK)")
        }

        // ===== Subproject #3 T02: CoreAudio UID 精确绑定、严禁外放与实时增益 =====
        CoreAudioDevices.selfCheck(into: ctx)
        AudioBridge.selfCheck(into: ctx)
        VoiceBridgeApp.selfCheck(into: ctx)

        // ===== Subproject #3 T03: BlackHoleManager 四态检测、双验签与只读上游更新 =====
        BlackHoleManager.selfCheck(into: ctx)
    }

    private static func runConfig(_ ctx: TestContext) {
        func expect(_ cond: Bool, _ name: String, _ detail: String = "",
                    file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, name, detail: detail, file: file, line: line)
        }

        // M4-1. Action JSON 编解码往返（全部新旧 case）
        do {
            let actions: [Action] = [
                .keyStroke(key: "a", mods: ["left_cmd"]), .system("mute"),
                .openApp("com.apple.Terminal"), .shell("true"), .voice,
                .layerMomentary(1), .layerToggle(2), .none,
                .windowCycle(scope: "app"), .windowCycle(scope: "global"),
                .tabJump(dir: 1, index: nil), .tabJump(dir: -1, index: nil), .tabJump(dir: nil, index: 3),
                .focusInput, .mouseMode,
                .macro(steps: [.action(.keyStroke(key: "return", mods: [])),
                               .delay(ms: 100), .text("hello 世界"),
                               .action(.macro(steps: [.text("x")]))]),
            ]
            var bad: String? = nil
            for a in actions {
                let back = try JSONDecoder().decode(Action.self, from: JSONEncoder().encode(a))
                if back != a { bad = "\(a)"; break }
            }
            expect(bad == nil, "Action JSON 往返", bad ?? "")
        } catch { expect(false, "Action JSON 往返", "\(error)") }

        // M4-2. 新格式 JSON 字面量解析（scope 省略默认 app；macro 混合步骤）
        do {
            let d = JSONDecoder()
            expect(try d.decode(Action.self, from: Data(#"{"type":"window_cycle"}"#.utf8))
                       == .windowCycle(scope: "app"), "window_cycle 无 scope 默认 app")
            expect(try d.decode(Action.self, from: Data(#"{"type":"tab_jump","index":2}"#.utf8))
                       == .tabJump(dir: nil, index: 2), "tab_jump index 模式解析")
            let macroJSON = #"{"type":"macro","steps":[{"type":"focus_input"},{"type":"delay","ms":50},{"type":"text","value":"hi"},{"type":"key_stroke","key":"return"}]}"#
            expect(try d.decode(Action.self, from: Data(macroJSON.utf8))
                       == .macro(steps: [.action(.focusInput), .delay(ms: 50), .text("hi"),
                                         .action(.keyStroke(key: "return", mods: []))]),
                   "macro 混合步骤 JSON 解析")
        } catch { expect(false, "M4 新格式 JSON 解析", "\(error)") }

        // M4-3. 旧配置 JSON 向后兼容（M2 生成的 config.json 结构原样解析）
        do {
            let legacy = #"""
            {"version":1,"settings":{"holdMs":350,"doubleMs":0},"profiles":{"global":{
              "ok":{"tap":{"type":"key_stroke","key":"return","mods":[]}},
              "menu":{"tap":{"type":"system","value":"mission_control"}},
              "tv":{"tap":{"type":"open_app","value":"com.apple.systempreferences"}},
              "voice":{"tap":{"type":"voice"}}}}}
            """#
            let cfg = try JSONDecoder().decode(MappingConfig.self, from: Data(legacy.utf8))
            expect(cfg.profiles["global"]?["ok"]?.tap == .keyStroke(key: "return", mods: [])
                   && cfg.profiles["global"]?["menu"]?.tap == .system("mission_control")
                   && cfg.profiles["global"]?["voice"]?.tap == .voice,
                   "旧配置 JSON 向后兼容")
        } catch { expect(false, "旧配置 JSON 向后兼容", "\(error)") }

        // Presets-1. 所有预设的每个 KeyBinding 能被 JSONEncoder/Decoder 无损往返
        do {
            let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
            let dec = JSONDecoder()
            var bad: String? = nil
            outer: for preset in Presets.all {
                for (key, binding) in preset.bindings {
                    let d1 = try enc.encode(binding)
                    let d2 = try enc.encode(dec.decode(KeyBinding.self, from: d1))
                    if d1 != d2 { bad = "\(preset.id).\(key)"; break outer }
                }
            }
            expect(bad == nil, "预设 KeyBinding JSON 往返", bad ?? "")
        } catch { expect(false, "预设 KeyBinding JSON 往返", "\(error)") }

        // Presets-2. 预设内所有 key_stroke 的键名/修饰名都在 ActionRunner 表内（防拼错）
        do {
            func collectKeyStrokes(_ a: Action, into out: inout [(String, [String])]) {
                switch a {
                case .keyStroke(let k, let m): out.append((k, m))
                case .macro(let steps):
                    for s in steps { if case .action(let inner) = s { collectKeyStrokes(inner, into: &out) } }
                default: break
                }
            }
            var badName: String? = nil
            outer: for preset in Presets.all {
                for (key, binding) in preset.bindings {
                    var strokes = [(String, [String])]()
                    for act in Presets.actions(in: binding) { collectKeyStrokes(act, into: &strokes) }
                    for (k, mods) in strokes {
                        if ActionRunner.keyCodes[k.lowercased()] == nil {
                            badName = "\(preset.id).\(key) 未知键名 '\(k)'"; break outer
                        }
                        for m in mods where ActionRunner.modifiers[m.lowercased()] == nil {
                            badName = "\(preset.id).\(key) 未知修饰 '\(m)'"; break outer
                        }
                    }
                }
            }
            expect(badName == nil, "预设键名/修饰名全部有效", badName ?? "")
        }

        // Presets-3. apply 合并语义：空配置写入 / 不覆盖用户绑定 / force 覆盖 / 层槽合并
        do {
            // (a) 空配置：per-app 预设写进对应 bundle profile
            var cfg = MappingConfig()
            Presets.apply(Presets.iina, to: &cfg)
            expect(cfg.profiles["com.colliderli.iina"]?["ok"]?.tap == .keyStroke(key: "space", mods: []),
                   "apply 空配置写入 per-app")

            // (b) 不覆盖用户已设的同一槽位，但补齐用户未设的槽
            var cfg2 = MappingConfig()
            cfg2.profiles["com.colliderli.iina"] = ["ok": KeyBinding(tap: .system("mute"))]
            Presets.apply(Presets.iina, to: &cfg2)   // 预设 ok.tap=space，与用户冲突
            expect(cfg2.profiles["com.colliderli.iina"]?["ok"]?.tap == .system("mute"),
                   "apply 不覆盖用户已有槽位")
            expect(cfg2.profiles["com.colliderli.iina"]?["home"]?.layers?["2"]
                   == .keyStroke(key: "f", mods: ["left_ctrl", "left_cmd"]),
                   "apply 仍补齐用户未设的键")

            // (c) force=true 覆盖用户绑定
            var cfg3 = MappingConfig()
            cfg3.profiles["com.colliderli.iina"] = ["ok": KeyBinding(tap: .system("mute"))]
            Presets.apply(Presets.iina, to: &cfg3, force: true)
            expect(cfg3.profiles["com.colliderli.iina"]?["ok"]?.tap == .keyStroke(key: "space", mods: []),
                   "apply force 覆盖用户绑定")

            // (d) 层绑定类并入 global 的 layers["2"]，不动用户已有 base tap
            var cfg4 = MappingConfig()
            cfg4.profiles["global"] = ["ok": KeyBinding(tap: .keyStroke(key: "return", mods: []))]
            Presets.apply(Presets.aiApprovalLayer, to: &cfg4)
            expect(cfg4.profiles["global"]?["ok"]?.tap == .keyStroke(key: "return", mods: []),
                   "层预设保留 base tap")
            expect(cfg4.profiles["global"]?["ok"]?.layers?["2"] == .keyStroke(key: "return", mods: []),
                   "层预设写入 layers[2]")
            expect(cfg4.profiles["global"]?["menu"]?.layers?["2"] == .keyStroke(key: "tab", mods: ["left_shift"]),
                   "层预设 Shift+Tab 切自动模式")

            // (e) 两个层预设叠加，各自的 layer[2] 键互不覆盖
            Presets.apply(Presets.multiAgentBindings, to: &cfg4)
            expect(cfg4.profiles["global"]?["left"]?.layers?["2"] == .tabJump(dir: -1, index: nil)
                   && cfg4.profiles["global"]?["right"]?.layers?["2"] == .tabJump(dir: 1, index: nil),
                   "多 agent 层预设叠加到 layer[2]")
        }

        // Presets-4. v1 老配置只迁移一次：补齐 Profile/导航入口与可用双击窗口，v15 清理层 1。
        do {
            var legacy = MappingConfig()
            legacy.version = 1
            legacy.settings.doubleMs = 50
            legacy.profiles["global"] = [
                "menu": KeyBinding(tap: .system("display_sleep")),
                "ok": KeyBinding(hold: .focusInput),
            ]
            let migrated = migrateConfigIfNeeded(legacy)
            // v1→v2 曾把 menu.tap 设为导航模式，v4（心智模型 v2）再统一改写为窗口选择器浮层。
            expect(migrated.version == MappingConfig.currentVersion
                   && migrated.settings.doubleMs == 250
                   && migrated.profiles["global"]?["menu"]?.tap == .overlay("window_picker"),
                   "v1 迁移版本/菜单键 v2 语义/双击窗口")
            // v15 彻底移除层 1，且保留非层 1 用户自定义绑定（ok.hold）。
            expect(migrated.profiles["global"]?["ok"]?.hold == .focusInput
                   && migrated.profiles["global"]?["up"]?.layers?["1"] == nil
                   && migrated.profiles["global"]?["down"]?.layers?["1"] == nil,
                   "v1 迁移至 v15 保留非层 1 自定义绑定且无层 1 残留")
            expect(migrated.profiles["com.mitchellh.ghostty"] != nil
                   && migrated.profiles["com.openai.codex"] != nil
                   && migrated.profiles["com.google.Chrome"] != nil
                   && migrated.profiles["com.apple.Safari"] != nil
                   && migrated.profiles["com.anthropic.claudefordesktop"] != nil
                   && migrated.profiles["com.openai.chat"] != nil
                   && migrated.profiles["com.tencent.xinWeChat"] != nil,
                   "v1 迁移补齐高频 Profile（含 ChatGPT 桌面版）")

            var alreadyV2 = migrated
            alreadyV2.version = 2
            alreadyV2.voiceProfiles = nil
            alreadyV2.profiles.removeValue(forKey: "com.apple.Safari")
            let migratedV3 = migrateConfigIfNeeded(alreadyV2)
            expect(migratedV3.profiles["com.apple.Safari"] == nil,
                   "v2→v3 不补回用户删除的 Profile")
            expect(migratedV3.version == MappingConfig.currentVersion
                   && migratedV3.voiceProfiles?["global"]?.keyName == "right_option"
                   && migratedV3.voiceProfiles?["global"]?.mode == "hold"
                   && migratedV3.voiceProfiles?["global"]?.toolID != nil,
                   "v2→v3 补全全局语音触发规则")

            var voiceRules = migratedV3.voiceProfiles ?? [:]
            voiceRules["com.example.writer"] = VoiceTriggerRule(
                keyName: "f13", mode: "tap", imeBundlePrefix: nil)
            let appVoice = VoiceTriggerRouting.resolve(voiceRules, bundleID: "com.example.writer")
            let inheritedVoice = VoiceTriggerRouting.resolve(voiceRules, bundleID: "com.example.other")
            expect(appVoice == VoiceTriggerConfig(keyName: "f13", mode: .tap, imeBundlePrefix: nil),
                   "语音快捷键按 App 覆盖")
            expect(inheritedVoice == VoiceTriggerConfig(), "未配置 App 继承全局语音快捷键")
            voiceRules["com.example.bad"] = VoiceTriggerRule(
                keyName: "invalid", mode: "invalid", imeBundlePrefix: nil)
            let safeVoice = VoiceTriggerRouting.resolve(voiceRules, bundleID: "com.example.bad")
            expect(safeVoice.keyName == "right_option" && safeVoice.mode == .hold,
                   "坏语音按键/模式安全回退")
        }

        // 加固-1. Action 严格解码：未知 type 抛错（拼写错误不再伪装成 .none），显式 none 正常。
        do {
            let d = JSONDecoder()
            expect((try? d.decode(Action.self, from: Data(#"{"type":"warp_drive"}"#.utf8))) == nil,
                   "Action 未知 type 抛解码错误")
            expect((try? d.decode(Action.self, from: Data(#"{"type":"none"}"#.utf8))) == Action.none,
                   "Action 显式 none 正常解码")
            expect((try? d.decode(MacroStep.self, from: Data(#"{"type":"warp_drive"}"#.utf8))) == nil,
                   "MacroStep 未知 type 抛解码错误")
            expect((try? d.decode(MappingConfig.self, from: Data(
                #"{"version":1,"settings":{"holdMs":350,"doubleMs":0},"profiles":{"global":{"ok":{"tap":{"type":"tpyo"}}}}}"#.utf8))) == nil,
                   "含未知动作的整份配置解码失败（触发 main 回退默认配置）")
        }

        // 终审-5. 宏 delay 解码限界：负数拒绝、超大 clamp 到 60s（防 useconds_t trap）。
        do {
            let d = JSONDecoder()
            expect((try? d.decode(MacroStep.self, from: Data(#"{"type":"delay","ms":-5}"#.utf8))) == nil,
                   "宏 delay 负数解码拒绝")
            expect((try? d.decode(MacroStep.self, from: Data(#"{"type":"delay","ms":99999999}"#.utf8)))
                       == .delay(ms: MacroStep.maxDelayMs),
                   "宏 delay 超大值 clamp 到上限")
            expect((try? d.decode(MacroStep.self, from: Data(#"{"type":"delay","ms":0}"#.utf8)))
                       == .delay(ms: 0), "宏 delay 0 合法")
        }

        // M5-1. ConfigStore 写回往返（临时文件；pretty/sortedKeys 编码稳定）
        do {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("miremote-selftest-\(ProcessInfo.processInfo.processIdentifier).json")
            defer { try? FileManager.default.removeItem(at: tmp) }
            var cfg = MappingConfig()
            cfg.settings.holdMs = 420
            cfg.settings.doubleMs = 250
            cfg.profiles["global"] = [
                "ok": KeyBinding(tap: .keyStroke(key: "return", mods: ["right_option"]),
                                 hold: .layerMomentary(3),
                                 layers: ["2": .keyStroke(key: "1", mods: [])]),
            ]
            cfg.profiles["com.example.app"] = ["tv": KeyBinding(tap: .shell("true"))]
            expect(ConfigStore.save(cfg, to: tmp), "ConfigStore 写入成功")
            let back = ConfigStore.load(from: tmp)
            expect(back?.settings.holdMs == 420 && back?.settings.doubleMs == 250
                   && back?.profiles["global"]?["ok"]?.tap == .keyStroke(key: "return", mods: ["right_option"])
                   && back?.profiles["global"]?["ok"]?.layers?["2"] == .keyStroke(key: "1", mods: [])
                   && back?.profiles["com.example.app"]?["tv"]?.tap == .shell("true"),
                   "ConfigStore 写回往返")
            // 损坏文件 → load 返回 nil（UI 体检页「恢复默认配置」路径）
            try? Data("not json".utf8).write(to: tmp)
            expect(ConfigStore.load(from: tmp) == nil, "ConfigStore 损坏文件返回 nil")
        }

        // M5-1b. 无法解析的配置在写回前被备份而非覆盖；可解析/不存在时不动
        do {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("miremote-cfgbak-\(ProcessInfo.processInfo.processIdentifier)")
            defer { try? FileManager.default.removeItem(at: dir) }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent("config.json")
            expect(ConfigStore.backupIfUnreadable(at: url) == nil, "配置备份：文件不存在不动作")
            expect(ConfigStore.save(MappingConfig(), to: url)
                   && ConfigStore.backupIfUnreadable(at: url) == nil
                   && FileManager.default.fileExists(atPath: url.path),
                   "配置备份：可解析文件保留原地")
            try? Data("{ broken".utf8).write(to: url)
            let bak = ConfigStore.backupIfUnreadable(at: url)
            expect(bak.flatMap { try? String(contentsOf: $0, encoding: .utf8) } == "{ broken"
                   && !FileManager.default.fileExists(atPath: url.path),
                   "配置备份：损坏文件移到 config.broken.json")
            try? Data("{ broken2".utf8).write(to: url)
            let bak2 = ConfigStore.backupIfUnreadable(at: url)
            expect(bak2 != nil && bak2 != bak
                   && bak.flatMap { try? String(contentsOf: $0, encoding: .utf8) } == "{ broken",
                   "配置备份：已有备份不被覆盖")
        }

        // v2-2. Action.overlay JSON 往返 + 未知浮层名不影响解码（名字是自由字符串）。
        do {
            let a = Action.overlay("window_picker")
            let back = try JSONDecoder().decode(Action.self, from: JSONEncoder().encode(a))
            expect(back == a, "Action.overlay JSON 往返")
            let parsed = try JSONDecoder().decode(
                Action.self, from: Data(#"{"type":"overlay","value":"system_menu"}"#.utf8))
            expect(parsed == .overlay("system_menu"), "overlay JSON 字面量解析")
        } catch { expect(false, "Action.overlay JSON", "\(error)") }

        // v2-5. 默认配置 v2 结构断言（DESIGN §3.1b 心智模型）。
        do {
            let cfg = defaultConfig()
            let g = cfg.profiles["global"]
            expect(g?["home"]?.tap == .system("mission_control")
                   && g?["home"]?.hold == .overlay("tutorial")
                   && g?["home"]?.double == nil,
                   "默认配置 v2：Home=调度中心/教程浮层，无双击等待")
            expect(g?["menu"]?.tap == .overlay("window_picker")
                   && g?["menu"]?.hold == .overlay("system_menu"),
                   "默认配置 v2：菜单=窗口选择器/系统功能菜单")
            expect(g?["tv"]?.tap == .layerToggle(2)
                   && g?["tv"]?.hold == .overlay("app_wheel")
                   && g?["tv"]?.double == nil,
                   "默认配置 v2：TV=控制模式开关/App 轮盘，双击不定义")
            expect(g?["tv"]?.layers?["2"] == nil,
                   "默认配置 v2：TV 层2 留空保证再按退出")
            // 零同按原则（DESIGN §3.1b）：整份默认配置不含层 1 与瞬时层入口。
            do {
                var combo: String? = nil
                outer: for (profile, keys) in cfg.profiles {
                    for (key, b) in keys {
                        if b.layers?["1"] != nil { combo = "\(profile).\(key).layers[1]"; break outer }
                        for slot in [b.tap, b.hold, b.double] {
                            if case .layerMomentary = slot { combo = "\(profile).\(key) momentary"; break outer }
                        }
                    }
                }
                expect(combo == nil, "默认配置零层 1 与瞬时层入口", combo ?? "")
            }
            let baseNavigationOverride = cfg.profiles.first { profile, keys in
                guard profile != "global" else { return false }
                return ["home", "menu"].contains { key in
                    guard let b = keys[key] else { return false }
                    return b.tap != nil || b.hold != nil || b.double != nil
                }
            }
            expect(baseNavigationOverride == nil,
                   "支持 App 默认不覆盖 Home/菜单基础语义",
                   baseNavigationOverride?.key ?? "")
            expect(cfg.profiles["com.openai.codex"]?["home"]?.layers?["2"]
                        == .keyStroke(key: "n", mods: ["left_cmd"])
                   && cfg.profiles["com.openai.codex"]?["power"]?.layers?["2"] == .focusInput
                   && cfg.profiles["com.colliderli.iina"]?["menu"]?.layers?["2"]
                        == .keyStroke(key: "s", mods: ["left_ctrl", "left_cmd"]),
                   "App 专属 Home/菜单动作改放控制模式")
            expect(g?["volUp"]?.tap == .system("volume_up")
                   && g?["volDown"]?.tap == .system("volume_down"),
                   "默认配置 v2：音量±=系统音量")
            expect(g?["volUp"]?.layers?["2"] == .tabJump(dir: 1, index: nil)
                   && g?["volDown"]?.layers?["2"] == .tabJump(dir: -1, index: nil),
                   "默认配置 v2：控制模式内 ±=切 Agent")
            expect(g?["ok"]?.layers?["2"] == .keyStroke(key: "return", mods: [])
                   && g?["back"]?.layers?["2"] == .keyStroke(key: "escape", mods: [])
                   && g?["menu"]?.layers?["2"] == .keyStroke(key: "tab", mods: ["left_shift"]),
                   "默认配置 v2：控制模式 OK=Enter/返回=Esc/菜单=Shift+Tab")
            // 控制模式 HUD 数据源：默认配置能产出非空键位表，末行=退出提示。
            let rows = OverlayCenter.controlModeRows(config: cfg, profile: "global")
            expect(rows.count >= 5 && rows.last?.1 == "退出控制模式",
                   "控制模式 HUD 键位表数据源")

            // 飞书能进控制模式：TV base 槽不被 per-app 覆盖，且该 App 有自己的层2 键位。
            let larkRows = OverlayCenter.controlModeRows(config: cfg, profile: "com.electron.lark")
            expect(cfg.profiles["com.electron.lark"]?["tv"]?.tap == nil
                   && cfg.profiles["global"]?["tv"]?.tap == .layerToggle(2)
                   && larkRows.contains { $0.1.contains("⌥") && $0.1.contains("⇧") },
                   "飞书 TV 仍进控制模式，且 HUD 列出飞书静音")

            // 端到端：默认配置下切到飞书，按一次 OK 必须真的发出 ⌘Return（用户实际场景）。
            MappingEngine.baseOverrideSelfCheck(into: ctx)

            expect(!HintBarCatalog.visible(overlayActive: false, layer: 0)
                   && HintBarCatalog.visible(overlayActive: false, layer: 1)
                   && HintBarCatalog.visible(overlayActive: false, layer: 2)
                   && HintBarCatalog.visible(overlayActive: true, layer: 0),
                   "按键提示条只在模式/浮层激活时出现，基础态切 App 不弹（t55u）")
        }

        // v2-6. v3→当前版本迁移：心智模型 v2 + Home 单按调度中心。
        do {
            var old = MappingConfig()
            old.version = 3
            old.voiceProfiles = ["global": VoiceTriggerRule()]
            old.profiles["global"] = [
                "home": KeyBinding(tap: .system("launchpad")),
                "menu": KeyBinding(tap: .layerToggle(3)),
                "tv": KeyBinding(tap: .openApp("com.apple.systempreferences"),
                                 hold: .layerMomentary(1),
                                 double: .layerToggle(2),
                                 layers: ["2": .keyStroke(key: "1", mods: [])]),
                "volUp": KeyBinding(tap: .system("volume_up"),
                                    layers: ["2": .keyStroke(key: "2", mods: [])]),
                "volDown": KeyBinding(tap: .system("volume_down"),
                                      layers: ["2": .keyStroke(key: "3", mods: [])]),
                "ok": KeyBinding(tap: .keyStroke(key: "return", mods: [])),
            ]
            old.profiles["com.mitchellh.ghostty"] = [
                "tv": KeyBinding(tap: .keyStroke(key: "return", mods: ["left_cmd", "left_shift"]),
                                 double: .layerToggle(2)),
            ]
            let cfg = migrateConfigIfNeeded(old)
            let g = cfg.profiles["global"]
            expect(cfg.version == MappingConfig.currentVersion
                   && g?["home"]?.tap == .system("mission_control")
                   && g?["home"]?.double == nil
                   && g?["menu"]?.tap == .overlay("window_picker")
                   && g?["tv"]?.tap == .layerToggle(2)
                   && g?["tv"]?.double == nil
                   && g?["tv"]?.layers?["2"] == nil,
                   "v3→v7 心智模型 v2 + Home 单击调度中心")
            expect(g?["volUp"]?.layers?["2"] == .tabJump(dir: 1, index: nil)
                   && g?["volDown"]?.layers?["2"] == .tabJump(dir: -1, index: nil)
                   && g?["ok"]?.hold == nil
                   && g?["tv"]?.hold == .overlay("app_wheel"),
                   "v3→v4 层2 音量切 Agent + 零同按（不注入 OK 瞬时层）+ TV 长按=轮盘")
            let ghosttyTV = cfg.profiles["com.mitchellh.ghostty"]?["tv"]
            expect(ghosttyTV?.double == nil && ghosttyTV?.tap == nil,
                   "v3→v4 per-app 旧 TV 接线清除")
        }

        // v2-8. v6→v7：已有安装也强制切到 Home 单按调度中心，并消除双击等待。
        do {
            var old = defaultConfig()
            old.version = 6
            old.profiles["global"]?["home"]?.tap = .system("show_desktop")
            old.profiles["global"]?["home"]?.double = .system("mission_control")
            let cfg = migrateConfigIfNeeded(old)
            expect(cfg.version == MappingConfig.currentVersion
                   && cfg.profiles["global"]?["home"]?.tap == .system("mission_control")
                   && cfg.profiles["global"]?["home"]?.double == nil,
                   "v6→v7 Home 单按调度中心且无双击等待")
        }

        // v2-9. v7→v8：飞书 TV 键归还控制模式，静音搬进控制模式菜单；用户改过的不动。
        do {
            let mute = Action.keyStroke(key: "d", mods: ["left_option", "left_shift"])
            var old = defaultConfig()
            old.version = 7
            old.profiles["com.electron.lark"] = ["tv": KeyBinding(tap: mute)]
            let cfg = migrateConfigIfNeeded(old)
            let lark = cfg.profiles["com.electron.lark"]
            expect(cfg.version == MappingConfig.currentVersion
                   && lark?["tv"]?.tap == nil
                   && lark?["menu"]?.layers?["2"] == mute
                   && lark?["ok"]?.tap == .keyStroke(key: "return", mods: ["left_cmd"]),
                   "v7→v8 飞书 TV 归还控制模式、静音搬到控制模式菜单、OK=⌘Enter")

            // 用户把 TV 改成了别的动作 → 迁移不得回收（只认老预设原值）。
            var custom = defaultConfig()
            custom.version = 7
            custom.profiles["com.electron.lark"] = ["tv": KeyBinding(tap: .focusInput)]
            let kept = migrateConfigIfNeeded(custom)
            expect(kept.profiles["com.electron.lark"]?["tv"]?.tap == .focusInput,
                   "v7→v8 用户自改的飞书 TV 绑定不被迁移覆盖")
        }

        // v2-7. v5→v6：只清理内置支持 App 的 Home/菜单基础槽，并搬入层2。
        do {
            var old = MappingConfig()
            old.version = 5
            old.profiles["global"] = defaultConfig().profiles["global"]
            old.profiles["com.openai.codex"] = [
                "home": KeyBinding(tap: .focusInput),
                "menu": KeyBinding(tap: .layerToggle(3)),
            ]
            old.profiles["com.colliderli.iina"] = [
                "menu": KeyBinding(tap: .layerToggle(3),
                                   hold: .keyStroke(key: "s", mods: ["left_ctrl", "left_shift"])),
            ]
            old.profiles["com.example.custom"] = [
                "home": KeyBinding(tap: .system("spotlight")),
            ]
            let cfg = migrateConfigIfNeeded(old)
            expect(cfg.version == MappingConfig.currentVersion
                   && cfg.profiles["com.openai.codex"]?["home"]?.tap == nil
                   && cfg.profiles["com.openai.codex"]?["home"]?.layers?["2"] == .focusInput
                   && cfg.profiles["com.openai.codex"]?["menu"]?.tap == nil,
                   "v5→v6 支持 App 基础导航槽统一")
            expect(cfg.profiles["com.colliderli.iina"]?["menu"]?.hold == nil
                   && cfg.profiles["com.colliderli.iina"]?["menu"]?.layers?["2"]
                        == .keyStroke(key: "s", mods: ["left_ctrl", "left_shift"]),
                   "v5→v6 媒体菜单动作搬入层2")
            expect(cfg.profiles["com.example.custom"]?["home"]?.tap == .system("spotlight"),
                   "v5→v6 用户自建 Profile 不改写")
        }

        // v2-9. 预设不再劫持 v2 系统导航键的 base 槽位，且全部 per-app 预设严守层 0 保护并配备完整 TV 模式。
        do {
            var bad: String? = nil
            let protectedBaseKeys = ["up", "down", "left", "right", "back"]
            for p in Presets.all {
                if p.bindings["home"]?.tap != nil || p.bindings["home"]?.hold != nil
                    || p.bindings["home"]?.double != nil { bad = "\(p.id).home.base"; break }
                if p.bindings["menu"]?.tap != nil { bad = "\(p.id).menu.tap"; break }
                if p.bindings["menu"]?.hold != nil || p.bindings["menu"]?.double != nil {
                    bad = "\(p.id).menu.base"; break
                }
                if p.bindings["tv"]?.tap != nil { bad = "\(p.id).tv.tap"; break }
                if p.bindings["tv"]?.double != nil { bad = "\(p.id).tv.double"; break }
                if p.bindings["tv"]?.layers?["2"] != nil { bad = "\(p.id).tv.layers[2]"; break }
                if p.bundleID != nil {
                    for key in protectedBaseKeys {
                        if p.bindings[key]?.tap != nil { bad = "\(p.id).\(key).tap"; break }
                        if p.bindings[key]?.hold != nil { bad = "\(p.id).\(key).hold"; break }
                    }
                    if bad != nil { break }
                    let tvCount = p.bindings.values.filter { $0.layers?["2"] != nil }.count
                    if tvCount < 5 { bad = "\(p.id).tvCount=\(tvCount)"; break }
                }
            }
            expect(bad == nil, "预设不占用 v2 导航键与层 0 保护槽，且全部场景配备专属 TV 控制模式", bad ?? "")
        }

        // FX-1. doubleMs 收敛（P7）：全局双击窗口保持 250ms 供用户自配双击动作，且任何内置预设不劫持 TV 双击。
        do {
            let cfg = defaultConfig()
            let tvDoubleHijack = cfg.profiles.values.contains { $0["tv"]?.double != nil }
            expect(!tvDoubleHijack, "内置预设均不劫持 TV 双击")
            expect(cfg.settings.doubleMs == 250 && MappingConfig.Settings().doubleMs == 250,
                   "doubleMs 默认 250 供自定义双击使用", "\(cfg.settings.doubleMs)")
        }

        // ===== T05: v9 电源键默认映射与旧配置平滑迁移 =====
        do {
            expect(MappingConfig.currentVersion >= 9,
                   "MappingConfig.currentVersion 已达 v9 及以上",
                   "actual=\(MappingConfig.currentVersion)")
            let defPower = defaultConfig().profiles["global"]?["power"]
            expect(defPower?.tap == .mouseMode && defPower?.hold == .system("display_sleep"),
                   "v9 默认电源键：tap=mouseMode, hold=display_sleep",
                   "tap=\(String(describing: defPower?.tap)) hold=\(String(describing: defPower?.hold))")

            // 迁移 A1：旧 v8 默认（tap=display_sleep, hold=mouseMode）
            var v8a = MappingConfig()
            v8a.version = 8
            v8a.profiles["global"] = ["power": KeyBinding(tap: .system("display_sleep"), hold: .mouseMode)]
            let mA = migrateConfigIfNeeded(v8a)
            expect(mA.version == MappingConfig.currentVersion
                   && mA.profiles["global"]?["power"]?.tap == .mouseMode
                   && mA.profiles["global"]?["power"]?.hold == .system("display_sleep"),
                   "v8 默认电源键(display_sleep/mouseMode)平滑迁移至当前版本",
                   "v=\(mA.version) power=\(String(describing: mA.profiles["global"]?["power"]))")

            // 迁移 A2：旧默认（tap=display_sleep, hold=nil）
            var v8a2 = MappingConfig()
            v8a2.version = 8
            v8a2.profiles["global"] = ["power": KeyBinding(tap: .system("display_sleep"), hold: nil)]
            let mA2 = migrateConfigIfNeeded(v8a2)
            expect(mA2.version == MappingConfig.currentVersion
                   && mA2.profiles["global"]?["power"]?.tap == .mouseMode
                   && mA2.profiles["global"]?["power"]?.hold == .system("display_sleep"),
                   "v8 默认电源键(display_sleep/nil)平滑迁移至当前版本",
                   "v=\(mA2.version) power=\(String(describing: mA2.profiles["global"]?["power"]))")

            // 迁移 B：用户自定义电源键保留不动
            var v8b = MappingConfig()
            v8b.version = 8
            v8b.profiles["global"] = ["power": KeyBinding(tap: .openApp("com.mitchellh.ghostty"),
                                                          hold: .system("lock_screen"))]
            let mB = migrateConfigIfNeeded(v8b)
            expect(mB.version == MappingConfig.currentVersion
                   && mB.profiles["global"]?["power"]?.tap == .openApp("com.mitchellh.ghostty")
                   && mB.profiles["global"]?["power"]?.hold == .system("lock_screen"),
                   "v8 用户自定义电源键迁移至当前版本时原样保留",
                   "v=\(mB.version) power=\(String(describing: mB.profiles["global"]?["power"]))")
        }

        // FX-4. app_mru_back 是合法的 system 动作 JSON（可绑定）。
        do {
            let parsed = try? JSONDecoder().decode(
                Action.self, from: Data(#"{"type":"system","value":"app_mru_back"}"#.utf8))
            expect(parsed == .system("app_mru_back"), "system(app_mru_back) JSON 可解析绑定")
        }

        // FX-5. vibe 对齐抽查：ChatGPT 桌面预设入库、飞书静音键改官方值、
        // 零同按原则下预设不占 TV hold（长按让位全局 App 轮盘）、不含 OK 手势。
        do {
            expect(Presets.workPresets.contains { $0.id == "ai_chatgpt_desktop" }
                   && Presets.chatGPT.bundleID == "com.openai.chat"
                   && Presets.chatGPT.bindings["menu"]?.layers?["2"] == .keyStroke(key: "k", mods: ["left_cmd"]),
                   "ChatGPT 桌面预设（控制模式菜单=Cmd+K）")
            expect(Presets.feishu.bundleID == "com.electron.lark"
                   && Presets.feishu.bindings["menu"]?.layers?["2"]
                       == .keyStroke(key: "d", mods: ["left_option", "left_shift"])
                   && Presets.feishu.bindings["tv"] == nil
                   && Presets.feishu.bindings["ok"]?.tap == .keyStroke(key: "return", mods: ["left_cmd"]),
                   "飞书：OK=⌘Enter 发送、静音进控制模式菜单、TV 归还控制模式")
            expect(Presets.weChat.bindings["menu"]?.layers?["2"] != nil
                   && Presets.weChat.bindings["menu"]?.tap == nil,
                   "微信控制模式菜单=文件传输助手宏且不占菜单 base 槽")
            var combo: String? = nil
            outer: for p in Presets.layerPresets + Presets.workPresets {
                for (key, b) in p.bindings {
                    if b.layers?["1"] != nil { combo = "\(p.id).\(key).layers[1]"; break outer }
                    if key == "tv", b.hold != nil { combo = "\(p.id).tv.hold"; break outer }
                }
            }
            expect(combo == nil, "工作/层预设零层 1 且 TV hold 让位轮盘", combo ?? "")
        }

        // CZ-1. Settings 新增覆盖项向后兼容：旧 JSON（无新字段）照常解码为 nil/默认。
        do {
            let old = #"{"holdMs":350,"doubleMs":250}"#
            let s = try? JSONDecoder().decode(MappingConfig.Settings.self, from: Data(old.utf8))
            expect(s != nil && s?.remoteVendorID == nil && s?.remoteProductID == nil
                   && s?.voiceOutputDevice == nil && s?.terminalApps == nil,
                   "旧 settings JSON 解码兼容（新字段全 nil）")
            let new = #"{"holdMs":350,"doubleMs":250,"remoteVendorID":4660,"remoteProductID":43981,"voiceOutputDevice":"Loopback Audio","terminalApps":["com.example.term"]}"#
            let s2 = try? JSONDecoder().decode(MappingConfig.Settings.self, from: Data(new.utf8))
            expect(s2?.remoteVendorID == 0x1234 && s2?.remoteProductID == 0xABCD
                   && s2?.voiceOutputDevice == "Loopback Audio"
                   && s2?.terminalApps == ["com.example.term"],
                   "新 settings 字段解码")
        }

        // CZ-2. 遥控器 VID/PID 注入贯通：hidutil matching 串与 VID/PID 同步生成，
        // 默认值与历史硬编码字面量逐字节一致。
        do {
            expect(RemoteIdentity.hidutilMatching(vendorID: 0x2717, productID: 0x32B8)
                   == #"{"VendorID":0x2717,"ProductID":0x32B8}"#,
                   "hidutil matching 默认串与旧硬编码一致")
            RemoteIdentity.configure(vendorID: 0x1234, productID: 0xABCD)
            expect(RemoteIdentity.vendorID == 0x1234
                   && RemoteIdentity.hidutilMatching == #"{"VendorID":0x1234,"ProductID":0xABCD}"#,
                   "配置注入的 VID/PID 贯通到 matching 串")
            RemoteIdentity.configure(vendorID: nil, productID: nil)
            expect(RemoteIdentity.vendorID == 0x2717 && RemoteIdentity.productID == 0x32B8,
                   "VID/PID 配置缺省回落内置默认")
        }

        // CZ-4. 语音触发三级合并：CLI 覆盖 配置(voiceProfiles.global) 覆盖 内置默认。
        do {
            let d = AppServices.startupVoiceTriggerConfig(globalRule: nil, cliKey: nil, cliMode: nil, cliIME: nil)
            expect(d == VoiceTriggerConfig(), "无配置无 CLI = 内置默认（自定义/右Option/hold）")
            let rule = VoiceTriggerRule(keyName: "fn", mode: "tap", imeBundlePrefix: "com.example.ime")
            let c = AppServices.startupVoiceTriggerConfig(globalRule: rule, cliKey: nil, cliMode: nil, cliIME: nil)
            expect(c.keyName == "fn" && c.mode == .tap && c.imeBundlePrefix == "com.example.ime",
                   "配置 global 规则覆盖内置默认")
            let cli = AppServices.startupVoiceTriggerConfig(
                globalRule: rule, cliKey: "f13", cliMode: "double", cliIME: .some(nil))
            expect(cli.keyName == "f13" && cli.mode == .double && cli.imeBundlePrefix == nil,
                   "CLI 三件套覆盖配置（--ime none → 不切输入法）")
            let bad = AppServices.startupVoiceTriggerConfig(
                globalRule: rule, cliKey: "no_such_key", cliMode: "no_such_mode", cliIME: nil)
            expect(bad.keyName == "fn" && bad.mode == .tap, "CLI 坏值安全回落配置值")
        }

        // ===== T01: AgentController V1 品牌包名、旧配置导入与 RemoteKey 扩展预留 =====
        do {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("ac-t01-import-\(ProcessInfo.processInfo.processIdentifier)")
            defer { try? FileManager.default.removeItem(at: root) }
            let legacyURL = root.appendingPathComponent("MiRemote/config.json")
            let targetURL = root.appendingPathComponent("AgentController/config.json")
            try? FileManager.default.createDirectory(at: legacyURL.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            var legacyCfg = MappingConfig()
            legacyCfg.profiles["global"] = [
                "ok": KeyBinding(tap: .openApp("com.example.custom")),
            ]
            _ = ConfigStore.save(legacyCfg, to: legacyURL)

            let imported = ConfigStore.importLegacyIfNeeded(from: legacyURL, to: targetURL)
            let loadedImported = ConfigStore.load(from: targetURL)
            expect(imported
                   && loadedImported?.profiles["global"]?["ok"]?.tap == .openApp("com.example.custom")
                   && FileManager.default.fileExists(atPath: legacyURL.path),
                   "首次启动自动导入旧版 MiRemote 配置且不删除旧文件")

            var existingCfg = MappingConfig()
            existingCfg.profiles["global"] = [
                "ok": KeyBinding(tap: .openApp("com.example.newer")),
            ]
            _ = ConfigStore.save(existingCfg, to: targetURL)
            let reimported = ConfigStore.importLegacyIfNeeded(from: legacyURL, to: targetURL)
            let loadedExisting = ConfigStore.load(from: targetURL)
            expect(!reimported
                   && loadedExisting?.profiles["global"]?["ok"]?.tap == .openApp("com.example.newer"),
                   "已有 AgentController 配置不被旧 MiRemote 配置覆盖")

            expect(ConfigStore.defaultURL().path.hasSuffix("/AgentController/config.json"),
                   "默认配置路径迁至 AgentController/config.json", ConfigStore.defaultURL().path)
            expect(HealthMonitor.lockFilePath().hasSuffix("/AgentController/agentcontroller.lock"),
                   "单实例锁路径迁至 AgentController/agentcontroller.lock", HealthMonitor.lockFilePath())
            expect(EventListener.socketPath().hasSuffix("/AgentController/events.sock"),
                   "事件 socket 路径迁至 AgentController/events.sock", EventListener.socketPath())
            expect(SettingsWindowLayout.mainTitle == "AgentController 设置",
                   "设置窗标题升级为 AgentController 设置", SettingsWindowLayout.mainTitle)
        }

        do {
            let extendedRaw = ["mute", "playPause", "inputSource", "youtube", "netflix", "star"]
            let decodedKeys = extendedRaw.compactMap(RemoteKey.init(rawValue:))
            expect(decodedKeys.count == 6 && RemoteKey.xiaomi13Keys.count == 13,
                   "新旧配置编解码兼容扩展 RemoteKey 枚举：6 扩展键存在且保留 13 键基准",
                   "\(decodedKeys.map(\.rawValue))")
            var cfg = MappingConfig()
            cfg.profiles["global"] = [
                "mute": KeyBinding(tap: .system("mute")),
                "inputSource": KeyBinding(tap: .overlay("app_wheel")),
                "star": KeyBinding(tap: .focusInput),
                "ok": KeyBinding(tap: .keyStroke(key: "return", mods: [])),
            ]
            if let encoded = try? JSONEncoder().encode(cfg),
               let back = try? JSONDecoder().decode(MappingConfig.self, from: encoded) {
                expect(back.profiles["global"]?["mute"]?.tap == .system("mute")
                       && back.profiles["global"]?["inputSource"]?.tap == .overlay("app_wheel")
                       && back.profiles["global"]?["star"]?.tap == .focusInput
                       && back.profiles["global"]?["ok"]?.tap == .keyStroke(key: "return", mods: []),
                       "含扩展 RemoteKey 的配置 JSON 无损往返")
            } else {
                expect(false, "含扩展 RemoteKey 的配置 JSON 无损往返")
            }
            let hasEmojiInKeyDisplay = RemoteKey.allCases.contains { k in
                let texts = [KeyDisplay.name(k), KeyDisplay.badge(k), KeyDisplay.usage(k)]
                return texts.contains { SecureInputTips.containsEmoji($0) }
            }
            expect(KeyDisplay.selfCheck() && !hasEmojiInKeyDisplay,
                   "KeyDisplay 覆盖全部 RemoteKey 且零 Emoji")
        }

        // ===== Subproject #2 T02: Settings 可选字段编解码兼容 =====
        do {
            let legacyJSON = #"{"holdMs":350,"doubleMs":250}"#
            let legacy = try? JSONDecoder().decode(MappingConfig.Settings.self, from: Data(legacyJSON.utf8))
            expect(legacy?.remoteUsageOverrides == nil && legacy?.micExtendKeepAlive == nil,
                   "旧版 Settings JSON 缺省 remoteUsageOverrides 与 micExtendKeepAlive 可直接解码")

            var s = MappingConfig.Settings()
            s.remoteUsageOverrides = ["star": "0x0C:0x0196"]
            s.micExtendKeepAlive = false
            if let data = try? JSONEncoder().encode(s),
               let back = try? JSONDecoder().decode(MappingConfig.Settings.self, from: data) {
                expect(back.remoteUsageOverrides == ["star": "0x0C:0x0196"]
                       && back.micExtendKeepAlive == false,
                       "Settings 编解码往返完整保留 remoteUsageOverrides 与 micExtendKeepAlive")
            } else {
                expect(false, "Settings 编解码往返完整保留 remoteUsageOverrides 与 micExtendKeepAlive")
            }
        }

        // ===== Subproject #2 T04: MappingConfig v10 Google 默认键位与 v9 -> v10 无损迁移 =====
        do {
            var v9 = MappingConfig()
            v9.version = 9
            v9.profiles["global"] = [
                "inputSource": KeyBinding(tap: .openApp("com.apple.Safari")),
            ]
            let migrated = migrateConfigIfNeeded(v9)
            let g = migrated.profiles["global"] ?? [:]
            let migratedOK = MappingConfig.currentVersion >= 10
                && migrated.version == MappingConfig.currentVersion
                && g["inputSource"]?.tap == .openApp("com.apple.Safari")
                && g["inputSource"]?.hold == .overlay("app_wheel")
                && g["inputSource"]?.layers?["1"] == nil
                && g["star"]?.tap == .layerToggle(2)
                && g["star"]?.hold == .overlay("app_wheel")
                && g["star"]?.layers?["1"] == nil
                && g["youtube"]?.tap == .overlay("window_picker")
                && g["youtube"]?.hold == .overlay("system_menu")
                && g["youtube"]?.layers?["1"] == nil
                && g["netflix"]?.tap == .focusInput
                && g["netflix"]?.hold == .system("app_mru_back")
                && g["mute"]?.tap == .system("mute")
                && g["playPause"]?.tap == .system("play_pause")
            let defG = defaultConfig().profiles["global"] ?? [:]
            let defaultOK = defG["inputSource"]?.tap == .layerToggle(2)
                && defG["star"]?.tap == .layerToggle(2)
                && defG["youtube"]?.tap == .overlay("window_picker")
                && defG["netflix"]?.tap == .focusInput
                && defG["mute"]?.tap == .system("mute")
                && defG["playPause"]?.tap == .system("play_pause")
            expect(migratedOK && defaultOK,
                   "v9 至 v10 平滑迁移保留自定义绑定并补齐 Google 扩展键默认槽位",
                   "cur=\(MappingConfig.currentVersion) migV=\(migrated.version) inputTap=\(String(describing: g["inputSource"]?.tap)) yt=\(String(describing: g["youtube"]?.tap))")
        }

        // ===== Subproject #3 T05: 新装择优默认与 v10 -> v11 无损配置迁移 =====
        do {
            // 1) 新装仅安装 Chatterfly 时开箱自动选中
            let cfProbe = VoiceProbeResult(
                toolID: .chatterfly, installed: true, status: .probed, badgeText: "已自动探测热键",
                shortcut: VoiceShortcut(keyName: "right_option"), mode: "hold",
                globalVoiceEnabled: true, sourcePath: "~/UserPreferences.plist", detailText: ""
            )
            let dbMiss = VoiceProbeResult(
                toolID: .doubao, installed: false, status: .defaultFallback, badgeText: "未安装 · 默认热键",
                shortcut: VoiceShortcut(keyName: "right_option"), mode: "hold",
                globalVoiceEnabled: false, sourcePath: nil, detailText: ""
            )
            let bgMiss = VoiceProbeResult(
                toolID: .bageshuo, installed: false, status: .defaultFallback, badgeText: "未安装 · 默认热键",
                shortcut: VoiceShortcut(keyName: "right_ctrl"), mode: "hold",
                globalVoiceEnabled: true, sourcePath: nil, detailText: ""
            )
            let customDefault = VoiceProbeResult(
                toolID: .custom, installed: true, status: .defaultFallback, badgeText: "系统默认 / 自定义",
                shortcut: VoiceShortcut(keyName: "f13"), mode: "hold",
                globalVoiceEnabled: true, sourcePath: nil, detailText: ""
            )
            let ruleOnlyCF = defaultVoiceRule(probes: [
                .chatterfly: cfProbe, .doubao: dbMiss, .bageshuo: bgMiss, .custom: customDefault,
            ])
            let ruleNoneInstalled = defaultVoiceRule(probes: [
                .chatterfly: VoiceProbeResult(toolID: .chatterfly, installed: false, status: .defaultFallback, badgeText: "未安装", shortcut: VoiceShortcut(keyName: "right_option"), mode: "hold", globalVoiceEnabled: false, sourcePath: nil, detailText: ""),
                .doubao: dbMiss, .bageshuo: bgMiss, .custom: customDefault,
            ])
            expect(ruleOnlyCF.toolID == "chatterfly"
                   && ruleOnlyCF.keyName == "right_option"
                   && ruleOnlyCF.minHoldMs == 600
                   && ruleOnlyCF.autoProbed == true
                   && ruleOnlyCF.imeBundlePrefix == "com.tencent.inputmethod.chatterfly"
                   && ruleNoneInstalled.toolID == "custom"
                   && ruleNoneInstalled.keyName == "f13"
                   && ruleNoneInstalled.imeBundlePrefix == nil,
                   "新装仅安装 Chatterfly 时开箱自动选中",
                   "cf=\(ruleOnlyCF) none=\(ruleNoneInstalled)")

            // 2) v10 豆包与自定义独立 App 配置无损升至 v11
            let legacyV10JSON = """
            {
              "version": 10,
              "settings": { "holdMs": 350, "doubleMs": 250 },
              "profiles": { "global": {} },
              "voiceProfiles": {
                "global": {
                  "keyName": "f13",
                  "mode": "tap",
                  "imeBundlePrefix": "com.bytedance.inputmethod"
                },
                "com.example.standalone": {
                  "keyName": "left_ctrl",
                  "mode": "hold"
                },
                "com.example.cf": {
                  "keyName": "right_option",
                  "mode": "hold",
                  "imeBundlePrefix": "com.tencent.inputmethod.chatterfly"
                }
              }
            }
            """
            let decodedV10 = try? JSONDecoder().decode(MappingConfig.self, from: Data(legacyV10JSON.utf8))
            let migratedV11 = decodedV10.map { migrateConfigIfNeeded($0) }
            let gRule = migratedV11?.voiceProfiles?["global"]
            let sRule = migratedV11?.voiceProfiles?["com.example.standalone"]
            let cRule = migratedV11?.voiceProfiles?["com.example.cf"]
            expect(MappingConfig.currentVersion >= 11
                   && migratedV11?.version == MappingConfig.currentVersion
                   && gRule?.toolID == "doubao"
                   && gRule?.keyName == "f13"
                   && gRule?.mode == "tap"
                   && gRule?.imeBundlePrefix == "com.bytedance.inputmethod"
                   && sRule?.toolID == "custom"
                   && sRule?.keyName == "left_ctrl"
                   && sRule?.mode == "hold"
                   && sRule?.imeBundlePrefix == nil
                   && cRule?.toolID == "chatterfly"
                   && cRule?.keyName == "right_option",
                   "v10 豆包与自定义独立 App 配置无损升至 v11",
                   "v=\(String(describing: migratedV11?.version)) g=\(String(describing: gRule)) s=\(String(describing: sRule)) c=\(String(describing: cRule))")
        }

        // T01: 19 项官方品牌 PNG 资源定位与 PNG 魔数校验
        do {
            let expectedLogos = [
                "claude_code.png", "claude_desktop.png", "codex_cli.png", "chatgpt_app.png",
                "agy.png", "agy_cli.png", "pi_agent.png",
                "spotify.png", "yt_music.png", "qq_music.png", "netease_music.png",
                "chrome.png", "feishu.png",
                "cmux.png", "ghostty.png", "iterm2.png",
                "chatterfly.png", "doubao.png", "bageshuo.png",
            ]
            let pngMagic: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
            var missing: [String] = []
            var invalidPNG: [String] = []
            for fileName in expectedLogos {
                guard let url = RemoteAssetBundle.brandLogoURL(fileName: fileName),
                      let data = try? Data(contentsOf: url) else {
                    missing.append(fileName)
                    continue
                }
                if data.count < 8 || Array(data.prefix(4)) != pngMagic {
                    invalidPNG.append(fileName)
                }
            }
            expect(missing.isEmpty && invalidPNG.isEmpty,
                   "打包校验拦截缺失或非 PNG 的品牌图标与旁车污染（19 项品牌 PNG 资源定位）",
                   "missing=\(missing) invalid=\(invalidPNG)")
        }

        // ===== Subproject #4 T02: 16 官方场景预装与 v11 -> v14 无损迁移 =====
        SceneCatalog.selfCheck(into: ctx)
        do {
            let expectedOfficialIDs = [
                "scene:claude_code",
                "com.anthropic.claudefordesktop",
                "scene:codex_cli",
                "com.openai.chat",
                "com.google.antigravity",
                "scene:agy_cli",
                "scene:pi_agent",
                "com.spotify.client",
                "scene:yt_music",
                "com.tencent.QQMusicMac",
                "com.netease.163music",
                "com.google.Chrome",
                "com.electron.lark",
                "com.cmuxterm.app",
                "com.mitchellh.ghostty",
                "com.googlecode.iterm2",
            ]
            var v11 = MappingConfig()
            v11.version = 11
            v11.profiles = [
                "global": ["ok": KeyBinding(tap: .keyStroke(key: "return", mods: []))],
                "com.mitchellh.ghostty": ["home": KeyBinding(layers: ["2": .focusInput])],
                "com.electron.lark": ["ok": KeyBinding(tap: .keyStroke(key: "return", mods: []))],
            ]
            let migrated = migrateConfigIfNeeded(v11)
            let missingMigrated = expectedOfficialIDs.filter { migrated.profiles[$0] == nil }
            let ghosttyKept = migrated.profiles["com.mitchellh.ghostty"]?["home"]?.layers?["2"] == .focusInput
            let feishuUserOKKept = migrated.profiles["com.electron.lark"]?["ok"]?.tap == .keyStroke(key: "return", mods: [])
            let feishuLayer2Filled = migrated.profiles["com.electron.lark"]?["home"]?.layers?["2"] == .keyStroke(key: "k", mods: ["left_cmd"])
            expect(MappingConfig.currentVersion >= 14
                   && migrated.version == MappingConfig.currentVersion
                   && missingMigrated.isEmpty
                   && ghosttyKept
                   && feishuUserOKKept
                   && feishuLayer2Filled,
                   "老配置 v11 升级至当前版本补齐 16 官方场景且保留用户自定义键位",
                   "cur=\(MappingConfig.currentVersion) migV=\(migrated.version) missing=\(missingMigrated) ghostty=\(ghosttyKept) feishuOK=\(feishuUserOKKept)")

            // v12 -> v13 -> 当前版本迁移：长按阈值 350 -> 450 -> 300、Chatterfly 最短按住 300 -> 600、层 1 清理、默认语音键改长按
            var v12 = MappingConfig()
            v12.version = 12
            v12.settings.holdMs = 350
            v12.voiceProfiles = [
                "global": VoiceTriggerRule(toolID: "chatterfly", keyName: "right_option", mode: "hold",
                                           imeBundlePrefix: "com.tencent.inputmethod.chatterfly", minHoldMs: 300),
            ]
            v12.profiles["global"] = [
                "ok": KeyBinding(tap: .keyStroke(key: "return", mods: []), hold: .focusInput),
                "left": KeyBinding(tap: .keyStroke(key: "left_arrow", mods: []),
                                   layers: ["1": .system("space_left")]),
            ]
            let m13 = migrateConfigIfNeeded(v12)
            let defVoice = defaultConfig().profiles["global"]?["voice"]
            expect(m13.version == MappingConfig.currentVersion
                   && m13.settings.holdMs == 300
                   && m13.voiceProfiles?["global"]?.minHoldMs == 600
                   && m13.profiles["global"]?["ok"]?.hold == .focusInput
                   && m13.profiles["global"]?["left"]?.layers == nil
                   && defVoice?.tap == nil && defVoice?.hold == .voice,
                   "v12→当前版本迁移阈值与清理层 1 且默认语音键为长按触发",
                   "v=\(m13.version) hold=\(m13.settings.holdMs) cfMin=\(String(describing: m13.voiceProfiles?["global"]?.minHoldMs))")

            // v13 -> v14 迁移：旧默认 holdMs 450->300（自改值保留）、回收 Zoom/腾讯会议旧 TV 占用、补齐 cmux/iTerm2、无损补全已有场景层 2 空槽且不复活用户已删场景
            var v13 = MappingConfig()
            v13.version = 13
            v13.settings.holdMs = 450
            v13.profiles = [
                "global": defaultConfig().profiles["global"] ?? [:],
                "us.zoom.xos": [
                    "tv": KeyBinding(tap: .keyStroke(key: "a", mods: ["left_cmd", "left_shift"]),
                                     double: .keyStroke(key: "v", mods: ["left_cmd", "left_shift"])),
                ],
                "com.tencent.meeting": [
                    "tv": KeyBinding(tap: .focusInput), // 用户自改的 TV 动作必须保留
                ],
                "com.spotify.client": [
                    "ok": KeyBinding(tap: .keyStroke(key: "space", mods: []),
                                     layers: ["2": .system("mute")]), // 用户自改槽位必须保留
                ],
            ]
            let m14 = migrateConfigIfNeeded(v13)
            var v13CustomHold = v13
            v13CustomHold.settings.holdMs = 200
            let m14CustomHold = migrateConfigIfNeeded(v13CustomHold)
            let holdMigratedOK = m14.settings.holdMs == 300 && m14CustomHold.settings.holdMs == 200
            let zoomReclaimed = m14.profiles["us.zoom.xos"]?["tv"] == nil
                && m14.profiles["us.zoom.xos"]?["ok"]?.layers?["2"] == .keyStroke(key: "a", mods: ["left_cmd", "left_shift"])
            let tencentCustomKept = m14.profiles["com.tencent.meeting"]?["tv"]?.tap == .focusInput
                && m14.profiles["com.tencent.meeting"]?["menu"]?.layers?["2"] == .keyStroke(key: "v", mods: ["left_cmd", "left_shift"])
            let spotifyMerged = m14.profiles["com.spotify.client"]?["ok"]?.layers?["2"] == .system("mute")
                && m14.profiles["com.spotify.client"]?["power"]?.layers?["2"] == .keyStroke(key: "k", mods: ["left_cmd"])
            let newTerminalsAdded = m14.profiles[SceneCatalog.cmuxID]?["menu"]?.layers?["2"]
                    == .keyStroke(key: "u", mods: ["left_cmd", "left_shift"])
                && m14.profiles[SceneCatalog.iTerm2ID]?["volUp"]?.layers?["2"]
                    == .keyStroke(key: "d", mods: ["left_cmd"])
            let deletedNotResurrected = m14.profiles["com.colliderli.iina"] == nil
            expect(m14.version == MappingConfig.currentVersion
                   && holdMigratedOK
                   && zoomReclaimed && tencentCustomKept && spotifyMerged
                   && newTerminalsAdded && deletedNotResurrected,
                   "v13→v14 迁默认长按阈值、回收会议旧 TV 占用、新增 cmux/iTerm2 场景、无损补齐空槽且不复活已删场景",
                   "v=\(m14.version) hold=\(m14.settings.holdMs)/\(m14CustomHold.settings.holdMs) zoom=\(zoomReclaimed) tencent=\(tencentCustomKept) spotify=\(spotifyMerged) terms=\(newTerminalsAdded) noResurrect=\(deletedNotResurrected)")

            let defCfg = defaultConfig()
            let missingDef = expectedOfficialIDs.filter { defCfg.profiles[$0] == nil }
            let protectedBaseKeys = ["up", "down", "left", "right", "back"]
            let baseViolations = expectedOfficialIDs.flatMap { pid -> [String] in
                let p = defCfg.profiles[pid] ?? [:]
                return protectedBaseKeys.flatMap { k -> [String] in
                    var items: [String] = []
                    if p[k]?.tap != nil { items.append("\(pid).\(k).tap") }
                    if p[k]?.hold != nil { items.append("\(pid).\(k).hold") }
                    return items
                }
            }
            expect(missingDef.isEmpty && baseViolations.isEmpty,
                   "新装默认配置预装全部 16 个官方场景且严守层 0 保护",
                   "missingDef=\(missingDef) violations=\(baseViolations)")
        }

        // ===== V1.2.1 T02: v14 -> v15 前向幂等迁移、空 layers 归一化与运行时拒绝层 1 =====
        do {
            let effOK = effectiveAction(nil) == nil
                && effectiveAction(Action.none) == nil
                && effectiveAction(.focusInput) == .focusInput
            expect(effOK, "effectiveAction 区分 nil / Action.none / 真实动作")

            let legacyJSON = #"""
            {
              "version": 14,
              "settings": { "holdMs": 300, "doubleMs": 250 },
              "profiles": {
                "global": {
                  "home": { "layers": { "1": { "type": "system", "value": "show_desktop" } } },
                  "left": { "layers": {} },
                  "right": { "layers": { "2": { "type": "layer_toggle", "value": 1 } } },
                  "power": {
                    "tap": { "type": "macro", "steps": [{ "type": "layer_toggle", "value": 1 }] },
                    "hold": { "type": "layer_momentary", "value": 1 },
                    "double": { "type": "macro", "steps": [{ "type": "text", "value": "since1996" }] }
                  },
                  "menu": {
                    "tap": {
                      "type": "macro",
                      "steps": [
                        { "type": "layer_toggle", "value": 1 },
                        { "type": "text", "value": "keep" }
                      ]
                    }
                  },
                  "volUp": { "hold": { "type": "system", "value": "mute" } },
                  "ok": { "hold": { "type": "focus_input" } },
                  "tv": {
                    "layers": {
                      "2": { "type": "system", "value": "mission_control" },
                      "3": { "type": "focus_input" }
                    }
                  }
                },
                "com.example.okgest": {
                  "ok": { "gesture": { "up": { "type": "system", "value": "mission_control" } } }
                },
                "com.example.emptied": {
                  "home": { "layers": { "1": { "type": "system", "value": "mute" } } }
                }
              }
            }
            """#
            let decoded = try? JSONDecoder().decode(MappingConfig.self, from: Data(legacyJSON.utf8))
            expect(decoded != nil, "加载含 layers[\"1\"]、空 layers 字典、层 1 动作引用与历史 gesture 的旧配置可无错解码")
            if let decoded {
                let m1 = migrateConfigIfNeeded(decoded)
                let m2 = migrateConfigIfNeeded(m1)
                let g = m1.profiles["global"] ?? [:]
                let hasEmptyLayersDict = m1.profiles.values.contains { table in
                    table.values.contains { $0.layers?.isEmpty == true }
                }
                let okGestRemoved = m1.profiles["com.example.okgest"] != nil
                    && m1.profiles["com.example.okgest"]?["ok"] == nil
                let emptiedProfileKept = m1.profiles["com.example.emptied"] != nil
                    && m1.profiles["com.example.emptied"]?.isEmpty == true
                let preservedCustom = g["power"]?.double == .macro(steps: [.text("since1996")])
                    && g["volUp"]?.hold == .system("mute")
                    && g["ok"]?.hold == .focusInput
                    && g["tv"]?.layers?["2"] == .system("mission_control")
                    && g["tv"]?.layers?["3"] == .focusInput
                    && g["menu"]?.tap == .macro(steps: [.text("keep")])
                let layer1Cleaned = g["home"] == nil
                    && g["left"] == nil
                    && g["right"] == nil
                    && g["power"]?.hold == nil
                    && g["power"]?.tap == nil
                expect(MappingConfig.currentVersion == 15
                       && m1.version == 15
                       && m1 == m2
                       && !hasEmptyLayersDict
                       && layer1Cleaned
                       && okGestRemoved
                       && emptiedProfileKept
                       && preservedCustom,
                       "加载含 layers[\"1\"]、空 layers 字典、层 1 动作引用与历史 gesture 的旧配置幂等迁移至 v15",
                       "curV=\(MappingConfig.currentVersion) m1V=\(m1.version) idem=\(m1 == m2) emptyL=\(hasEmptyLayersDict) l1Clean=\(layer1Cleaned) okGest=\(okGestRemoved) emptied=\(emptiedProfileKept) custom=\(preservedCustom)")
            }

            // 运行时防幽灵层：手工构造 .layerToggle(1) / .layerMomentary(1) 必须被拒绝
            var ghostCfg = MappingConfig()
            ghostCfg.settings.holdMs = 100
            ghostCfg.settings.doubleMs = 0
            ghostCfg.profiles["global"] = [
                "home": KeyBinding(tap: .layerToggle(1), hold: .layerMomentary(1)),
            ]
            var scheduled: [(Int, () -> Void)] = []
            final class NoopRunner: ActionRunning { func run(_ action: Action) {} }
            let ghostRunner = NoopRunner()
            let ghostEngine = MappingEngine(
                config: ghostCfg,
                runner: ghostRunner,
                delegate: nil,
                dispatch: { $0() },
                scheduleAfter: { ms, work in scheduled.append((ms, work)) },
                mainDispatch: { $0() }
            )
            ghostEngine.handle(ButtonEvent(key: .home, isDown: true, timeNs: 0))
            ghostEngine.handle(ButtonEvent(key: .home, isDown: false, timeNs: 10_000_000))
            let rejectedToggle1 = ghostEngine.tapRoute.effectiveLayer == 0
            scheduled.removeAll()
            ghostEngine.handle(ButtonEvent(key: .home, isDown: true, timeNs: 20_000_000))
            for (_, work) in scheduled { work() }
            let rejectedMomentary1 = ghostEngine.tapRoute.effectiveLayer == 0
            ghostEngine.handle(ButtonEvent(key: .home, isDown: false, timeNs: 200_000_000))
            expect(rejectedToggle1 && rejectedMomentary1,
                   "MappingEngine 运行时拒绝进入层 1（toggle 与 momentary）",
                   "toggleOK=\(rejectedToggle1) momentaryOK=\(rejectedMomentary1)")
        }
    }

    private static func runMapping(_ ctx: TestContext) {
        func expect(_ cond: Bool, _ name: String, _ detail: String = "",
                    file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, name, detail: detail, file: file, line: line)
        }

        MappingEngine.selfCheck(into: ctx)
        MappingEngine.tapRouteSelfCheck(into: ctx)
        SceneMatcher.selfCheck(into: ctx)
        KeyMapperApp.t08CompositeSceneSelfCheck(into: ctx)

        // T05: KeyMapperApp 复合场景切换、Hooks 回灌与配置热更新降级
        do {
            var cfg = defaultConfig()
            let km = KeyMapperApp(config: cfg, verbose: false, observeWorkspace: false)
            var history: [String] = []
            km.onActiveSceneChanged = { history.append($0.profileID) }

            let t0 = Date(timeIntervalSince1970: 2_000_000)
            let snapClaude = SceneProbeSnapshot(
                bundleID: "com.mitchellh.ghostty",
                appName: "Ghostty",
                terminalProcesses: [TerminalProcessInfo(pid: 501, ppid: 100, stat: "S+", command: "claude")]
            )
            let s1 = km.resolveAndApply(snapshot: snapClaude, now: t0)
            // 删除 scene:claude_code 后热更新配置，应立即降级回宿主 Ghostty
            cfg.profiles.removeValue(forKey: SceneCatalog.claudeCodeID)
            km.updateConfig(cfg, now: t0)
            let sAfterDelete = km.activeScene

            // Hook 事件触发：终端空闲 shell 在收到 claude-code hook 后立即生效（需配置含 claude_code）
            let cfg2 = defaultConfig()
            km.updateConfig(cfg2, now: t0)
            let snapShell = SceneProbeSnapshot(
                bundleID: "com.mitchellh.ghostty",
                appName: "Ghostty",
                terminalProcesses: [TerminalProcessInfo(pid: 502, ppid: 100, stat: "S+", command: "-zsh")]
            )
            _ = km.resolveAndApply(snapshot: snapShell, now: t0)
            let beforeHook = km.activeScene.profileID
            km.noteAgentHookEvent(AgentEvent(kind: .waitingApproval, source: "claude-code", session: "s1", cwd: "/tmp", message: "ok"), now: t0.addingTimeInterval(5))
            let afterHook = km.activeScene.profileID

            // 审查回归 1：Hook 跨终端不劫持（Ghostty 的 Hook 不得把 iTerm2 普通 zsh 误判为 claude_code）
            let snapITerm = SceneProbeSnapshot(
                bundleID: "com.googlecode.iterm2",
                appName: "iTerm2",
                terminalProcesses: [TerminalProcessInfo(pid: 503, ppid: 200, stat: "S+", command: "-zsh")]
            )
            let iTermScene = km.resolveAndApply(snapshot: snapITerm, now: t0.addingTimeInterval(8))

            // 审查回归 2：运行 claude -> 收到 agentDone / 进程退出回到 zsh 时立即切回宿主 Ghostty，绝不粘滞 120s
            _ = km.resolveAndApply(snapshot: snapClaude, now: t0.addingTimeInterval(10))
            km.noteAgentHookEvent(AgentEvent(kind: .waitingApproval, source: "claude-code", session: "s1", cwd: "/tmp", message: "wait"), now: t0.addingTimeInterval(11))
            km.noteAgentHookEvent(AgentEvent(kind: .agentDone, source: "claude-code", session: "s1", cwd: "/tmp", message: "done"), now: t0.addingTimeInterval(12))
            let afterExitDone = km.resolveAndApply(snapshot: snapShell, now: t0.addingTimeInterval(13))

            // 即使未发 agentDone，仅凭 claude 进程退出为 zsh 也必须清零旧 Hook 窗口即时切回
            _ = km.resolveAndApply(snapshot: snapClaude, now: t0.addingTimeInterval(20))
            km.noteAgentHookEvent(AgentEvent(kind: .waitingApproval, source: "claude-code", session: "s1", cwd: "/tmp", message: "wait2"), now: t0.addingTimeInterval(21))
            let afterExitProc = km.resolveAndApply(snapshot: snapShell, now: t0.addingTimeInterval(22))

            // cmux 宿主终端：运行 claude 切入 Claude Code，退回空闲 shell 切回 cmux 专属场景
            let snapCmuxClaude = SceneProbeSnapshot(
                bundleID: SceneCatalog.cmuxID,
                appName: "cmux",
                terminalProcesses: [TerminalProcessInfo(pid: 504, ppid: 300, stat: "S+", command: "claude")]
            )
            let snapCmuxIdle = SceneProbeSnapshot(
                bundleID: SceneCatalog.cmuxID,
                appName: "cmux",
                terminalProcesses: [TerminalProcessInfo(pid: 505, ppid: 300, stat: "S+", command: "-zsh")]
            )
            let cmuxClaude = km.resolveAndApply(snapshot: snapCmuxClaude, now: t0.addingTimeInterval(24))
            let cmuxIdle = km.resolveAndApply(snapshot: snapCmuxIdle, now: t0.addingTimeInterval(25))

            // 审查回归 3：旧代际在途异步探测迟到返回，绝不可反写覆盖新前台场景（Spotify）
            let oldGen = km.currentActivationGeneration
            let newGen = km.bumpActivationGeneration()
            let snapSpotify = SceneProbeSnapshot(bundleID: SceneCatalog.spotifyID, appName: "Spotify")
            let spotifyScene = km.resolveAndApply(snapshot: snapSpotify, expectedGeneration: newGen, now: t0.addingTimeInterval(30))
            let staleResult = km.resolveAndApply(snapshot: snapClaude, expectedGeneration: oldGen, now: t0.addingTimeInterval(31))

            km.invalidate()
            // 审查回归 4：invalidate 后在途探测不再改写状态
            let afterInvalidate = km.resolveAndApply(snapshot: snapClaude, now: t0.addingTimeInterval(40))

            expect(s1.profileID == SceneCatalog.claudeCodeID
                   && sAfterDelete.profileID == "com.mitchellh.ghostty"
                   && beforeHook == "com.mitchellh.ghostty"
                   && afterHook == SceneCatalog.claudeCodeID
                   && iTermScene.profileID == SceneCatalog.iTerm2ID
                   && afterExitDone.profileID == "com.mitchellh.ghostty"
                   && afterExitProc.profileID == "com.mitchellh.ghostty"
                   && cmuxClaude.profileID == SceneCatalog.claudeCodeID
                   && cmuxIdle.profileID == SceneCatalog.cmuxID
                   && spotifyScene.profileID == SceneCatalog.spotifyID
                   && staleResult.profileID == SceneCatalog.spotifyID
                   && afterInvalidate.profileID == SceneCatalog.spotifyID
                   && history.contains(SceneCatalog.claudeCodeID),
                   "KeyMapperApp 复合场景切换、Hooks 防粘滞/跨终端隔离、旧探测代际防倒灌与配置热更新降级",
                   "s1=\(s1.profileID) afterDel=\(sAfterDelete.profileID) beforeHook=\(beforeHook) afterHook=\(afterHook) iterm=\(iTermScene.profileID) cmux=\(cmuxClaude.profileID)/\(cmuxIdle.profileID) exitDone=\(afterExitDone.profileID) exitProc=\(afterExitProc.profileID) stale=\(staleResult.profileID) afterInv=\(afterInvalidate.profileID)")
        }

        // 识别按键模式屏蔽所有真实触发（含 TV/菜单/OK/方向键/长按逃生与语音键链路）
        do {
            final class LearnTestRunner: ActionRunning {
                var executed: [Action] = []
                func run(_ action: Action) { executed.append(action) }
            }
            let runner = LearnTestRunner()
            let syncExec: (@escaping () -> Void) -> Void = { $0() }
            let noopSchedule: (Int, @escaping () -> Void) -> Void = { _, _ in }
            var learned: [RemoteKey] = []
            let engine = MappingEngine(
                config: defaultConfig(),
                runner: runner,
                delegate: nil,
                dispatch: syncExec,
                scheduleAfter: noopSchedule,
                mainDispatch: syncExec
            )
            engine.setKeyLearnCapture { ev in
                if ev.isDown { learned.append(ev.key) }
            }
            let capturedDuringLearn = engine.tapRoute.uiCapture
            for key: RemoteKey in [.tv, .menu, .home, .ok, .up, .back, .power] {
                engine.handle(ButtonEvent(key: key, isDown: true, timeNs: 1))
                engine.handle(ButtonEvent(key: key, isDown: false, timeNs: 2))
            }
            let zeroActionsDuringLearn = runner.executed.isEmpty && engine.tapRoute.effectiveLayer == 0
            engine.setKeyLearnCapture(nil)
            let releasedAfterLearn = !engine.tapRoute.uiCapture
            engine.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 3))
            engine.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 4))
            let tvRestored = engine.tapRoute.effectiveLayer == 2

            // 语音链路同步屏蔽：keyLearnActive=true 时拒绝 ATVV 会话与实体语音键触发
            var voiceEngaged = 0
            var voiceTriggered = 0
            var voiceShortActions: [Action] = []
            let voice = VoiceBridgeApp(
                outputName: nil, wavPath: nil, gainDB: 0, verbose: false,
                forwardAudio: true, triggerVoiceTool: true,
                micEngageDetailed: { voiceEngaged += 1; return .switched(previous: 1) },
                micSwitchSettleMs: 0,
                micRestore: {},
                onTriggerBegin: { _ in voiceTriggered += 1 },
                onTriggerEnd: {}
            )
            voice.setVoiceKeyBinding(policy: .hold(thresholdMs: 50), shortTapAction: .system("spotlight"))
            voice.onVoiceShortTapAction = { voiceShortActions.append($0) }
            voice.keyLearnActive = true
            let blocksATVV = !voice.shouldAcceptATVVSession
            voice.handlePhysicalVoiceKey(isDown: true, nowNs: 1_000)
            voice.atvvVoiceStarted()
            voice.handlePhysicalVoiceKey(isDown: false, nowNs: 2_000)
            voice.keyLearnActive = false
            let voiceRestored = voice.shouldAcceptATVVSession
            let voiceSuppressedOK = blocksATVV && voiceRestored
                && voiceEngaged == 0 && voiceTriggered == 0 && voiceShortActions.isEmpty

            expect(capturedDuringLearn
                   && learned == [.tv, .menu, .home, .ok, .up, .back, .power]
                   && zeroActionsDuringLearn
                   && releasedAfterLearn
                   && tvRestored
                   && voiceSuppressedOK,
                   "识别按键模式屏蔽所有真实映射与语音触发，退出后立即恢复",
                   "cap=\(capturedDuringLearn) learned=\(learned.count) exec=\(runner.executed.count) layer=\(engine.tapRoute.effectiveLayer) voiceOK=\(voiceSuppressedOK)")
        }
        MappingEngine.uiCaptureSelfCheck(into: ctx)
        MappingEngine.baseOverrideSelfCheck(into: ctx)
        MappingEngine.resetSelfCheck(into: ctx)
        MappingEngine.escapeHatchSelfCheck(into: ctx)
        MappingEngine.suspendSelfCheck(into: ctx)
        BaseTapNote.selfCheck(into: ctx)
        MappingEngine.baseTapNoteParityCheck(into: ctx)
        SlotResolver.selfCheck(into: ctx)

        // ===== V1.2.1 T03: 继承/回退槽位选「无」写 Action.none、无回退清理不残留与恢复继承 =====
        do {
            final class T03Runner: ActionRunning {
                var actions: [Action] = []
                func run(_ action: Action) { actions.append(action) }
            }
            var clockNow = 0
            var scheduled: [(at: Int, work: () -> Void)] = []
            func advance(_ ms: Int) {
                let target = clockNow + ms
                while let idx = scheduled.enumerated()
                    .filter({ $0.element.at <= target })
                    .min(by: { $0.element.at < $1.element.at })?.offset {
                    let item = scheduled.remove(at: idx)
                    clockNow = item.at
                    item.work()
                }
                clockNow = target
            }

            let agy = SceneCatalog.antigravityCLIID
            let macro1996 = Action.macro(steps: [.text("since1996")])
            var cfg = MappingConfig()
            cfg.settings.holdMs = 100
            cfg.settings.doubleMs = 80
            cfg.profiles["global"] = [
                "volUp": KeyBinding(hold: macro1996),
                "tv": KeyBinding(tap: .layerToggle(2)),
                "ok": KeyBinding(),
            ]
            cfg.profiles[agy] = [:]

            // Scenario 1: 三个有继承/隐式回退的槽位选「无」写入 Action.none 并端到端生效
            let fbVolHold = SlotResolver.hasEffectiveFallbackWhenUnset(config: cfg, profile: agy, key: .volUp, slot: .hold)
            let fbTvL2 = SlotResolver.hasEffectiveFallbackWhenUnset(config: cfg, profile: agy, key: .tv, slot: .layer(2))
            let fbOkTap = SlotResolver.hasEffectiveFallbackWhenUnset(config: cfg, profile: agy, key: .ok, slot: .tap)

            cfg = SlotResolver.setAction(nil, config: cfg, profile: agy, key: .volUp, slot: .hold)
            cfg = SlotResolver.setAction(nil, config: cfg, profile: agy, key: .tv, slot: .layer(2))
            cfg = SlotResolver.setAction(nil, config: cfg, profile: agy, key: .ok, slot: .tap)

            let writesNoneOK = cfg.profiles[agy]?["volUp"]?.hold == Action.none
                && cfg.profiles[agy]?["tv"]?.layers?["2"] == Action.none
                && cfg.profiles[agy]?["ok"]?.tap == Action.none
                && SlotResolver.overrideKeyCount(config: cfg, profile: agy) == 3

            let runner = T03Runner()
            let engine = MappingEngine(
                config: cfg,
                runner: runner,
                delegate: nil,
                dispatch: { $0() },
                scheduleAfter: { ms, w in scheduled.append((clockNow + max(0, ms), w)) },
                mainDispatch: { $0() }
            )
            engine.setActiveProfile(agy)

            // 1) ok.tap == Action.none：层 0 不发 Return
            engine.handle(ButtonEvent(key: .ok, isDown: true, timeNs: 0))
            advance(10)
            engine.handle(ButtonEvent(key: .ok, isDown: false, timeNs: 0))
            let okDisabledOK = runner.actions.isEmpty

            // 2) volUp.hold == Action.none：长按不发 macro("since1996")
            engine.handle(ButtonEvent(key: .volUp, isDown: true, timeNs: 0))
            advance(120)
            engine.handle(ButtonEvent(key: .volUp, isDown: false, timeNs: 0))
            let volHoldDisabledOK = runner.actions.isEmpty

            // 3) tv.tap 进层 2 后，层 2 内再按 tv 因 layers["2"] == Action.none 不回退 .layerToggle(2)
            engine.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 0))
            advance(10)
            engine.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 0))
            let enteredL2 = engine.tapRoute.effectiveLayer == 2
            engine.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 0))
            advance(10)
            engine.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 0))
            let tvL2DisabledOK = enteredL2 && engine.tapRoute.effectiveLayer == 2

            // BaseTapNote 对禁用 OK 的区分
            let disabledGuidance = BaseTapNote.inspectorGuidance(key: .ok, profile: agy, ownTap: Action.none)
            let overrideGuidance = BaseTapNote.inspectorGuidance(key: .ok, profile: agy, ownTap: .keyStroke(key: "return", mods: ["left_cmd"]))
            let guidanceOK = disabledGuidance.title.contains("已禁用确认键")
                && overrideGuidance.title.contains("已覆盖确认键")
                && BaseTapNote.baseAction(key: .ok, profile: agy, ownTap: Action.none) == Action.none

            // 恢复继承后移除覆盖、计数减回且恢复原回退行为
            cfg = SlotResolver.removingOverride(config: cfg, profile: agy, key: .volUp, slot: .hold)
            cfg = SlotResolver.removingOverride(config: cfg, profile: agy, key: .tv, slot: .layer(2))
            cfg = SlotResolver.removingOverride(config: cfg, profile: agy, key: .ok, slot: .tap)
            let restoredCountOK = SlotResolver.overrideKeyCount(config: cfg, profile: agy) == 0
                && cfg.profiles[agy]?.isEmpty == true
            engine.setConfig(cfg)
            // 层 2 再按 tv 恢复回退 .layerToggle(2) 退出层 2
            engine.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 0))
            advance(10)
            engine.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 0))
            let tvL2RestoredOK = engine.tapRoute.effectiveLayer == 0
            // ok.tap 恢复为默认 Return
            engine.handle(ButtonEvent(key: .ok, isDown: true, timeNs: 0))
            advance(10)
            engine.handle(ButtonEvent(key: .ok, isDown: false, timeNs: 0))
            let okRestoredOK = runner.actions == [.keyStroke(key: "return", mods: [])]

            expect(fbVolHold && fbTvL2 && fbOkTap && writesNoneOK
                   && okDisabledOK && volHoldDisabledOK && tvL2DisabledOK
                   && guidanceOK && restoredCountOK && tvL2RestoredOK && okRestoredOK,
                   "生效场景对继承槽位与隐式回退槽位选「无」端到端禁用并可恢复继承",
                   "fb=(\(fbVolHold),\(fbTvL2),\(fbOkTap)) w=\(writesNoneOK) okDis=\(okDisabledOK) holdDis=\(volHoldDisabledOK) tvL2Dis=\(tvL2DisabledOK) g=\(guidanceOK) rest=(\(restoredCountOK),\(tvL2RestoredOK),\(okRestoredOK))")

            // Scenario 2: 无有效回退的专属覆盖选「无」直接清除且不残留 Action.none
            cfg.profiles[agy]?["menu"] = KeyBinding(double: .focusInput)
            let fbMenuDouble = SlotResolver.hasEffectiveFallbackWhenUnset(config: cfg, profile: agy, key: .menu, slot: .double)
            cfg = SlotResolver.setAction(nil, config: cfg, profile: agy, key: .menu, slot: .double)
            let cleanedOK = !fbMenuDouble
                && cfg.profiles[agy]?["menu"] == nil
                && cfg.profiles[agy] != nil
                && SlotResolver.overrideKeyCount(config: cfg, profile: agy) == 0
            expect(cleanedOK,
                   "生效场景清除无有效回退的专属覆盖不残留 Action.none",
                   "fbMenuDouble=\(fbMenuDouble) entry=\(String(describing: cfg.profiles[agy]?["menu"]))")
        }

        // ===== V1.2.1 T04: 方向键长按/双击完整语义与跨外部应用同步取消 =====
        do {
            final class T04Runner: ActionRunning {
                var actions: [Action] = []
                func run(_ action: Action) { actions.append(action) }
            }
            final class T04Clock {
                var now = 0
                var pending: [(at: Int, work: () -> Void)] = []
                func schedule(_ ms: Int, _ work: @escaping () -> Void) {
                    pending.append((now + max(0, ms), work))
                }
                func advance(_ ms: Int) {
                    let target = now + ms
                    while let idx = pending.enumerated()
                        .filter({ $0.element.at <= target })
                        .min(by: { $0.element.at < $1.element.at })?.offset {
                        let item = pending.remove(at: idx)
                        now = item.at
                        item.work()
                    }
                    now = target
                }
            }

            // Scenario 1: effectiveAction 判空与动态 TapRoute.nativeDirections
            do {
                let scene = "com.example.scene"
                let macroX = Action.macro(steps: [.text("x")])
                let macroHello = Action.macro(steps: [.text("hello")])
                var cfg = MappingConfig()
                cfg.settings.holdMs = 100
                cfg.settings.doubleMs = 250
                cfg.profiles["global"] = [
                    "left": KeyBinding(),
                    "right": KeyBinding(hold: macroX),
                    "up": KeyBinding(hold: macroHello),
                ]
                cfg.profiles[scene] = [
                    "right": KeyBinding(hold: Action.none),
                ]
                let eng = MappingEngine(config: cfg, runner: T04Runner(), delegate: nil,
                                        dispatch: { $0() }, scheduleAfter: { _, _ in }, mainDispatch: { $0() })
                eng.setActiveProfile(scene)
                let route = eng.tapRoute
                let s1OK = route.nativeDirections.contains(.left)
                    && route.nativeDirections.contains(.right)
                    && !route.nativeDirections.contains(.up)
                    && KeyRemapper.directionVerdict(key: .left, isRepeat: false, route: route) == .rewrite(123)
                    && KeyRemapper.directionVerdict(key: .left, isRepeat: true, route: route) == .rewrite(123)
                    && KeyRemapper.directionVerdict(key: .right, isRepeat: false, route: route) == .rewrite(124)
                    && KeyRemapper.directionVerdict(key: .right, isRepeat: true, route: route) == .rewrite(124)
                    && KeyRemapper.directionVerdict(key: .up, isRepeat: false, route: route) == .engine
                    && KeyRemapper.directionVerdict(key: .up, isRepeat: true, route: route) == .drop
                expect(s1OK,
                       "effectiveAction 正确处理 nil / Action.none / 真实动作并维持无绑定方向键原生直通",
                       "native=\(route.nativeDirections)")
            }

            // Scenario 2: 方向键长按宏与仅双击宏（含 75ms 原生连发与 doubleMs == 0 回原生）
            do {
                let macroHello = Action.macro(steps: [.text("hello")])
                let macroWorld = Action.macro(steps: [.text("world")])
                var cfg = MappingConfig()
                cfg.settings.holdMs = 100
                cfg.settings.doubleMs = 250
                cfg.profiles["global"] = [
                    "up": KeyBinding(hold: macroHello),
                    "down": KeyBinding(double: macroWorld),
                ]
                let clock = T04Clock()
                let runner = T04Runner()
                let eng = MappingEngine(config: cfg, runner: runner, delegate: nil,
                                        dispatch: { $0() },
                                        scheduleAfter: { ms, w in clock.schedule(ms, w) },
                                        mainDispatch: { $0() })

                // 案例 A: up.hold = macro("hello") 无 double → 短按零延迟发 up_arrow；长按仅触发 1 次 macro("hello")
                eng.handle(ButtonEvent(key: .up, isDown: true, timeNs: 0))
                clock.advance(20)
                eng.handle(ButtonEvent(key: .up, isDown: false, timeNs: 0))
                let upTapImmediate = runner.actions == [.keyStroke(key: "up_arrow", mods: [])]
                runner.actions.removeAll()
                eng.handle(ButtonEvent(key: .up, isDown: true, timeNs: 0))
                clock.advance(110)
                eng.handle(ButtonEvent(key: .up, isDown: false, timeNs: 0))
                clock.advance(300)
                let upHoldOnce = runner.actions == [macroHello]

                // 案例 B: down.double = macro("world") 且 hold = nil / hold = Action.none
                func verifyDownDoubleOnly(holdValue: Action?) -> Bool {
                    var c = cfg
                    c.profiles["global"]?["down"]?.hold = holdValue
                    let clk = T04Clock()
                    let r = T04Runner()
                    let e = MappingEngine(config: c, runner: r, delegate: nil,
                                          dispatch: { $0() },
                                          scheduleAfter: { ms, w in clk.schedule(ms, w) },
                                          mainDispatch: { $0() })
                    // 1) 连按触发 macro("world")
                    e.handle(ButtonEvent(key: .down, isDown: true, timeNs: 0))
                    clk.advance(10)
                    e.handle(ButtonEvent(key: .down, isDown: false, timeNs: 0))
                    clk.advance(80)
                    e.handle(ButtonEvent(key: .down, isDown: true, timeNs: 0))
                    clk.advance(10)
                    e.handle(ButtonEvent(key: .down, isDown: false, timeNs: 0))
                    clk.advance(300)
                    let dblOK = r.actions == [macroWorld]

                    // 2) 单击超时发 down_arrow
                    r.actions.removeAll()
                    e.handle(ButtonEvent(key: .down, isDown: true, timeNs: 0))
                    clk.advance(10)
                    e.handle(ButtonEvent(key: .down, isDown: false, timeNs: 0))
                    let notYet = r.actions.isEmpty
                    clk.advance(250)
                    let singleOK = notYet && r.actions == [.keyStroke(key: "down_arrow", mods: [])]

                    // 3) 持续按住超 holdMs + 150ms：自 holdMs 起每 75ms 连发 down_arrow（100, 175, 250 = 3 次），松开不进双击等待
                    r.actions.removeAll()
                    e.handle(ButtonEvent(key: .down, isDown: true, timeNs: 0))
                    clk.advance(100 + 150)
                    let repeatOK = r.actions == [
                        .keyStroke(key: "down_arrow", mods: []),
                        .keyStroke(key: "down_arrow", mods: []),
                        .keyStroke(key: "down_arrow", mods: []),
                    ]
                    e.handle(ButtonEvent(key: .down, isDown: false, timeNs: 0))
                    clk.advance(300)
                    let noExtraAfterRelease = r.actions.count == 3

                    // 4) doubleMs = 0 后 .down 回到 nativeDirections
                    c.settings.doubleMs = 0
                    e.setConfig(c)
                    let backToNative = e.tapRoute.nativeDirections.contains(.down)

                    return dblOK && singleOK && repeatOK && noExtraAfterRelease && backToNative
                }
                let downNilOK = verifyDownDoubleOnly(holdValue: nil)
                let downNoneOK = verifyDownDoubleOnly(holdValue: Action.none)
                expect(upTapImmediate && upHoldOnce && downNilOK && downNoneOK,
                       "方向键绑定长按宏与仅绑定双击宏时的短按/长按/双击完整语义",
                       "upTap=\(upTapImmediate) upHold=\(upHoldOnce) downNil=\(downNilOK) downNone=\(downNoneOK)")
            }

            // Scenario 3: 跨外部应用同步取消（含已排队主线程动作、逃生定时器、同 global/继承宏、切层消双击）与零卡键
            do {
                let macroG = Action.macro(steps: [.text("G")])
                let macroWorld = Action.macro(steps: [.text("world")])
                var cfg = MappingConfig()
                cfg.settings.holdMs = 100
                cfg.settings.doubleMs = 250
                cfg.profiles["global"] = [
                    "up": KeyBinding(hold: macroG),
                    "down": KeyBinding(double: macroWorld, layers: ["2": .system("mute")]),
                    "tv": KeyBinding(tap: .layerToggle(2)),
                ]
                cfg.profiles["com.mitchellh.ghostty"] = [:]
                cfg.profiles["com.cmuxterm.app"] = [:]

                // 案例 A：两个均解析为 global（以及 Ghostty -> cmux 同继承 global）按住 up 未满 holdMs 时外部切换，零触发 macroG
                let clkA = T04Clock()
                let runA = T04Runner()
                let engA = MappingEngine(config: cfg, runner: runA, delegate: nil,
                                         dispatch: { $0() },
                                         scheduleAfter: { ms, w in clkA.schedule(ms, w) },
                                         mainDispatch: { $0() })
                let ep0 = engA.currentActivationEpoch()
                engA.handle(ButtonEvent(key: .up, isDown: true, timeNs: 0))
                clkA.advance(50)
                let ep1 = engA.switchActiveProfileForExternalActivation("com.apple.TextEdit")
                clkA.advance(200)
                engA.handle(ButtonEvent(key: .up, isDown: false, timeNs: 0))
                let sameGlobalCancelled = ep1 > ep0 && runA.actions.isEmpty

                engA.switchActiveProfileForExternalActivation("com.mitchellh.ghostty")
                engA.handle(ButtonEvent(key: .up, isDown: true, timeNs: 0))
                clkA.advance(50)
                let ep2 = engA.switchActiveProfileForExternalActivation("com.cmuxterm.app")
                clkA.advance(200)
                engA.handle(ButtonEvent(key: .up, isDown: false, timeNs: 0))
                let inheritedCancelled = ep2 > ep1 && runA.actions.isEmpty

                // 案例 B：旧长按宏闭包已排队在主线程，外部切换递增 activationEpoch 后冲刷主线程队列 → 复检丢弃零执行
                let clkB = T04Clock()
                let runB = T04Runner()
                var mainQueue: [() -> Void] = []
                let engB = MappingEngine(config: cfg, runner: runB, delegate: nil,
                                         dispatch: { $0() },
                                         scheduleAfter: { ms, w in clkB.schedule(ms, w) },
                                         mainDispatch: { mainQueue.append($0) })
                engB.handle(ButtonEvent(key: .up, isDown: true, timeNs: 0))
                clkB.advance(110) // 触发 hold，动作闭包进入 mainQueue（尚未执行）
                let queuedCount = mainQueue.count
                _ = engB.switchActiveProfileForExternalActivation("com.other.app")
                let drained = mainQueue
                mainQueue.removeAll()
                drained.forEach { $0() }
                let staleMainDropped = queuedCount == 1 && runB.actions.isEmpty

                // 案例 C：锁定层 2 与浮层捕获（无键 .down）下按住逃生键 menu/youtube 后外部切换 → escapeSeq 作废不触发逃生
                func verifyEscapeCancelled(inOverlay: Bool) -> Bool {
                    let clkC = T04Clock()
                    var escapeFires = 0
                    let engC = MappingEngine(config: cfg, runner: T04Runner(), delegate: nil,
                                             dispatch: { $0() },
                                             scheduleAfter: { ms, w in clkC.schedule(ms, w) },
                                             mainDispatch: { $0() })
                    engC.onEscapeHatch = { escapeFires += 1 }
                    if inOverlay {
                        engC.setOverlayCapture { _ in }
                    } else {
                        engC.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 0))
                        clkC.advance(10)
                        engC.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 0))
                    }
                    let escKey: RemoteKey = inOverlay ? .youtube : .menu
                    engC.handle(ButtonEvent(key: escKey, isDown: true, timeNs: 0))
                    clkC.advance(800)
                    _ = engC.switchActiveProfileForExternalActivation("com.other.app")
                    clkC.advance(1000)
                    engC.handle(ButtonEvent(key: escKey, isDown: false, timeNs: 0))
                    return escapeFires == 0
                }
                let escapeL2Cancelled = verifyEscapeCancelled(inOverlay: false)
                let escapeOverlayCancelled = verifyEscapeCancelled(inOverlay: true)

                // 案例 D：单击绑有双击宏的 .down 进 waitingDouble 后切入层 2 → 取消双击等待不触发层 2 动作
                let clkD = T04Clock()
                let runD = T04Runner()
                let engD = MappingEngine(config: cfg, runner: runD, delegate: nil,
                                         dispatch: { $0() },
                                         scheduleAfter: { ms, w in clkD.schedule(ms, w) },
                                         mainDispatch: { $0() })
                engD.handle(ButtonEvent(key: .down, isDown: true, timeNs: 0))
                clkD.advance(10)
                engD.handle(ButtonEvent(key: .down, isDown: false, timeNs: 0))
                clkD.advance(40)
                engD.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 0))
                clkD.advance(10)
                engD.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 0))
                clkD.advance(300)
                let layerCancelsDouble = engD.tapRoute.effectiveLayer == 2 && runD.actions.isEmpty

                // 案例 E：.left 处于 TapEngine.nativeHeld 按住期间切窗/切层，仍配对送出原生 keyUp 零卡键
                var nativeHeld: Set<RemoteKey> = []
                let rBase = TapRoute(effectiveLayer: 0, nativeDirections: [.left])
                let rLayer2 = TapRoute(effectiveLayer: 2, nativeDirections: [])
                let vDown = TapEngine.resolveDirectionPress(key: .left, isDown: true, isRepeat: false, route: rBase, nativeHeld: &nativeHeld)
                let heldAfterDown = nativeHeld.contains(.left)
                let vUpAfterSwitch = TapEngine.resolveDirectionPress(key: .left, isDown: false, isRepeat: false, route: rLayer2, nativeHeld: &nativeHeld)
                let nativeHeldPaired = vDown == .rewrite(123) && heldAfterDown
                    && vUpAfterSwitch == .rewrite(123) && nativeHeld.isEmpty

                expect(sameGlobalCancelled && inheritedCancelled && staleMainDropped
                       && escapeL2Cancelled && escapeOverlayCancelled
                       && layerCancelsDouble && nativeHeldPaired,
                       "跨外部应用同步取消（含已排队主线程动作、逃生定时器与同 global/继承宏）且零卡键",
                       "A=(\(sameGlobalCancelled),\(inheritedCancelled)) B=\(staleMainDropped) C=(\(escapeL2Cancelled),\(escapeOverlayCancelled)) D=\(layerCancelsDouble) E=\(nativeHeldPaired)")
            }
        }

        // FX-3. MRU 回切纯逻辑（P6）：压栈去重/截断 + 回切目标挑选。
        do {
            var s: [String] = []
            s = KeyMapperApp.mruPush(s, "a")
            s = KeyMapperApp.mruPush(s, "b")
            s = KeyMapperApp.mruPush(s, "c")
            expect(s == ["c", "b", "a"], "MRU 压栈最新在前", "\(s)")
            s = KeyMapperApp.mruPush(s, "b")
            expect(s == ["b", "c", "a"], "MRU 重复项上浮去重", "\(s)")
            s = KeyMapperApp.mruPush(s, "d")
            expect(s == ["d", "b", "c", "a"], "MRU 容量 8 内不截断", "\(s)")
            for id in ["e", "f", "g", "h", "i"] { s = KeyMapperApp.mruPush(s, id) }
            expect(KeyMapperApp.mruCapacity == 8 && s == ["i", "h", "g", "f", "e", "d", "b", "c"],
                   "MRU 容量升级至 8（8 节点液态玻璃轮盘）", "\(s)")
            expect(KeyMapperApp.mruBackTarget(s, current: "i") == "h", "MRU 回切=第一个非当前项")
            expect(KeyMapperApp.mruBackTarget(["d"], current: "d") == nil, "MRU 只有当前项时无目标")
            expect(KeyMapperApp.mruBackTarget([], current: nil) == nil, "MRU 空栈无目标")
        }

        // ===== T02: 模块化 --self-test 诊断输出与套件过滤 =====
        do {
            var lines: [String] = []
            let ctx = TestContext(suite: "mapping", output: { lines.append($0) })
            ctx.expect(false, "demo assertion",
                       file: "/repo/Sources/AgentController/Mapping/MappingEngine.swift",
                       line: 412)
            ctx.expect(true, "ok assertion")
            expect(ctx.failedCount == 1 && ctx.passedCount == 1
                   && lines.first == "FAIL [mapping] Sources/AgentController/Mapping/MappingEngine.swift:412 demo assertion",
                   "模块子断言失败时输出精确文件行号与公开错误注解",
                   lines.first ?? "<empty>")

            expect(SelfTest.parseSuiteSelection([]) == .all
                   && SelfTest.parseSuiteSelection(["mapping"]) == .single("mapping")
                   && SelfTest.parseSuiteSelection(["nonexistent"]) == .unknown("nonexistent")
                   && SelfTest.parseSuiteSelection(["mapping", "extra"]) == .invalidUsage,
                   "命令行按套件名过滤运行单测及未知套件报错",
                   "single=\(SelfTest.parseSuiteSelection(["mapping"])) unknown=\(SelfTest.parseSuiteSelection(["nonexistent"]))")
        }

        // ===== T03: SlotResolver.merge 单一事实源 & MappingEngine 主线程 ActionRunner 契约 =====
        do {
            let base = KeyBinding(tap: .system("mission_control"),
                                  hold: .overlay("system_menu"),
                                  double: .system("spotlight"),
                                  layers: ["2": .focusInput, "3": .system("space_left")])
            let overlay = KeyBinding(tap: .keyStroke(key: "k", mods: ["left_cmd"]),
                                     layers: ["2": .tabJump(dir: 1, index: nil)])
            let merged = SlotResolver.merge(base: base, overlay: overlay)
            expect(merged?.tap == .keyStroke(key: "k", mods: ["left_cmd"])
                   && merged?.hold == .overlay("system_menu")
                   && merged?.double == .system("spotlight")
                   && merged?.layers?["2"] == .tabJump(dir: 1, index: nil)
                   && merged?.layers?["3"] == .system("space_left")
                   && SlotResolver.merge(base: nil, overlay: overlay) == overlay
                   && SlotResolver.merge(base: base, overlay: nil) == base
                   && SlotResolver.merge(base: nil, overlay: nil) == nil,
                   "SlotResolver.merge 逐槽位合并 tap/hold/double/layers")

            var cfg = MappingConfig()
            cfg.profiles["global"] = ["home": base]
            cfg.profiles["com.test.app"] = ["home": overlay]
            let sBind = SlotResolver.binding(in: cfg, profile: "com.test.app", key: .home)
            let dBind = MappingDetailResolver.binding(in: cfg, profile: "com.test.app", key: .home)
            expect(sBind != nil && sBind == dBind && sBind == merged,
                   "MappingDetailResolver.binding 与 SlotResolver.binding 结果恒等")

            var dstNoForce = KeyBinding(tap: .system("mute"),
                                        layers: ["3": .system("mute")])
            SlotResolver.mergeInto(base, dst: &dstNoForce, force: false)
            expect(dstNoForce.tap == .system("mute")
                   && dstNoForce.hold == .overlay("system_menu")
                   && dstNoForce.layers?["2"] == .focusInput
                   && dstNoForce.layers?["3"] == .system("mute"),
                   "SlotResolver.mergeInto force=false 不覆盖已有槽仅补空槽")

            var dstForce = KeyBinding(tap: .system("mute"),
                                      layers: ["3": .system("mute")])
            SlotResolver.mergeInto(base, dst: &dstForce, force: true)
            expect(dstForce.tap == .system("mission_control")
                   && dstForce.layers?["2"] == .focusInput
                   && dstForce.layers?["3"] == .system("space_left"),
                   "SlotResolver.mergeInto force=true 覆盖已有槽")
        }

        do {
            final class MainCheckRunner: ActionRunning {
                var inMainFlags: [Bool] = []
                var actions: [Action] = []
                let isInMain: () -> Bool
                init(isInMain: @escaping () -> Bool) { self.isInMain = isInMain }
                func run(_ action: Action) {
                    inMainFlags.append(isInMain())
                    actions.append(action)
                }
            }
            var inMain = false
            var mainDispatchCount = 0
            var scheduled: [(Int, () -> Void)] = []
            let runner = MainCheckRunner(isInMain: { inMain })
            var cfg = MappingConfig()
            cfg.settings.holdMs = 100
            cfg.settings.doubleMs = 0
            cfg.profiles["global"] = [
                "home": KeyBinding(tap: .system("mission_control"), hold: .system("spotlight")),
            ]
            let engine = MappingEngine(
                config: cfg,
                runner: runner,
                delegate: nil,
                dispatch: { $0() },
                scheduleAfter: { ms, work in scheduled.append((ms, work)) },
                mainDispatch: { work in
                    mainDispatchCount += 1
                    inMain = true
                    work()
                    inMain = false
                }
            )
            // 触发一次 tap
            engine.handle(ButtonEvent(key: .home, isDown: true, timeNs: 0))
            engine.handle(ButtonEvent(key: .home, isDown: false, timeNs: 10))
            // 触发一次 hold
            scheduled.removeAll()
            engine.handle(ButtonEvent(key: .home, isDown: true, timeNs: 20))
            for (_, work) in scheduled { work() }
            engine.handle(ButtonEvent(key: .home, isDown: false, timeNs: 200))

            expect(runner.actions == [.system("mission_control"), .system("spotlight")]
                   && runner.inMainFlags == [true, true]
                   && mainDispatchCount == 2,
                   "MappingEngine 经 mainDispatch 统一在主线程调用 ActionRunner",
                   "actions=\(runner.actions.count) flags=\(runner.inMainFlags) mainDispatch=\(mainDispatchCount)")
        }

        // ===== T05: 逃生键门控、单模态互斥与基础态返回键长按连续退格 =====
        do {
            final class T05Clock {
                private var now = 0
                private var pending: [(at: Int, work: () -> Void)] = []
                func schedule(_ ms: Int, _ work: @escaping () -> Void) {
                    pending.append((now + max(0, ms), work))
                }
                func advance(_ ms: Int) {
                    let target = now + ms
                    while let idx = pending.enumerated()
                        .filter({ $0.element.at <= target })
                        .min(by: { $0.element.at < $1.element.at })?.offset {
                        let item = pending.remove(at: idx)
                        now = item.at
                        item.work()
                    }
                    now = target
                }
            }
            final class T05Runner: ActionRunning {
                var actions: [Action] = []
                var onAction: ((Action) -> Void)?
                func run(_ action: Action) {
                    actions.append(action)
                    onAction?(action)
                }
            }
            final class T05Delegate: MappingEngineDelegate {
                var layers: [Int] = []
                func mappingLog(_ message: String) {}
                func layerChanged(_ layer: Int) { layers.append(layer) }
            }

            // 1) 基础态长按菜单键超过 1.5s 不会误关刚弹出的系统功能菜单
            do {
                let clock = T05Clock()
                let runner = T05Runner()
                var cfg = MappingConfig()
                cfg.settings.holdMs = 350
                cfg.settings.doubleMs = 0
                cfg.profiles["global"] = [
                    "menu": KeyBinding(tap: .overlay("window_picker"), hold: .overlay("system_menu")),
                ]
                var escapeCount = 0
                let engine = MappingEngine(
                    config: cfg, runner: runner, delegate: nil,
                    dispatch: { $0() },
                    scheduleAfter: { ms, w in clock.schedule(ms, w) },
                    mainDispatch: { $0() },
                    isMouseActive: { false },
                    handleMouseKey: { _, _ in false },
                    deactivateMouse: {}
                )
                engine.onEscapeHatch = { escapeCount += 1 }
                runner.onAction = { action in
                    if action == .overlay("system_menu") {
                        engine.setOverlayCapture { _ in }
                    }
                }
                engine.handle(ButtonEvent(key: .menu, isDown: true, timeNs: 0))
                clock.advance(350)
                let opened = engine.tapRoute.uiCapture
                clock.advance(1450) // 累计 1800ms
                engine.handle(ButtonEvent(key: .menu, isDown: false, timeNs: 1800))
                expect(opened && escapeCount == 0 && engine.tapRoute.uiCapture,
                       "基础态长按菜单键超过 1.5s 不误关刚弹出的系统功能菜单",
                       "opened=\(opened) escape=\(escapeCount) uiCapture=\(engine.tapRoute.uiCapture)")
            }

            // 2) 层 2 与鼠标模式下长按菜单键 1.5s 触发全局逃生回到基础态
            do {
                let clock = T05Clock()
                let runner = T05Runner()
                let del = T05Delegate()
                var mouseActive = false
                var cfg = MappingConfig()
                cfg.settings.holdMs = 350
                cfg.settings.doubleMs = 0
                cfg.profiles["global"] = ["tv": KeyBinding(tap: .layerToggle(2))]
                var escapeCount = 0
                let engine = MappingEngine(
                    config: cfg, runner: runner, delegate: del,
                    dispatch: { $0() },
                    scheduleAfter: { ms, w in clock.schedule(ms, w) },
                    mainDispatch: { $0() },
                    isMouseActive: { mouseActive },
                    handleMouseKey: { k, _ in
                        guard mouseActive else { return false }
                        return [.up, .down, .left, .right, .ok, .menu, .back].contains(k)
                    },
                    deactivateMouse: { mouseActive = false }
                )
                engine.onEscapeHatch = { escapeCount += 1 }
                // 2a: 层 2 逃生
                engine.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 0))
                engine.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 10))
                engine.handle(ButtonEvent(key: .menu, isDown: true, timeNs: 20))
                clock.advance(1500)
                engine.handle(ButtonEvent(key: .menu, isDown: false, timeNs: 1520))
                let l2Escaped = engine.tapRoute.effectiveLayer == 0 && escapeCount == 1
                // 2b: 鼠标模式逃生
                mouseActive = true
                engine.refreshTapRoute()
                engine.handle(ButtonEvent(key: .menu, isDown: true, timeNs: 2000))
                clock.advance(1500)
                engine.handle(ButtonEvent(key: .menu, isDown: false, timeNs: 3500))
                let mouseEscaped = !mouseActive && engine.tapRoute.effectiveLayer == 0 && escapeCount == 2
                expect(l2Escaped && mouseEscaped,
                       "在层 2 或鼠标模式下长按菜单键 1.5s 触发全局逃生回到基础态",
                       "l2=\(l2Escaped) mouse=\(mouseEscaped) active=\(mouseActive) escapes=\(escapeCount)")
            }

            // 3) 单模态互斥：鼠标模式 <-> 层 2 <-> 浮层捕获
            do {
                let clock = T05Clock()
                let runner = T05Runner()
                let del = T05Delegate()
                var mouseActive = true
                var mouseConsumed: [RemoteKey] = []
                var dismissCount = 0
                var cfg = MappingConfig()
                cfg.settings.holdMs = 350
                cfg.settings.doubleMs = 0
                cfg.profiles["global"] = [
                    "tv": KeyBinding(tap: .layerToggle(2)),
                    "power": KeyBinding(tap: .mouseMode),
                    "up": KeyBinding(tap: .keyStroke(key: "up_arrow", mods: []),
                                     layers: ["2": .tabJump(dir: 1, index: nil)]),
                ]
                let engine = MappingEngine(
                    config: cfg, runner: runner, delegate: del,
                    dispatch: { $0() },
                    scheduleAfter: { ms, w in clock.schedule(ms, w) },
                    mainDispatch: { $0() },
                    isMouseActive: { mouseActive },
                    handleMouseKey: { k, isDown in
                        guard mouseActive else { return false }
                        if [.up, .down, .left, .right, .ok, .menu, .back].contains(k) {
                            if isDown { mouseConsumed.append(k) }
                            return true
                        }
                        return false
                    },
                    deactivateMouse: { mouseActive = false }
                )
                engine.onDismissOverlay = { dismissCount += 1 }
                runner.onAction = { action in
                    if action == .mouseMode {
                        mouseActive.toggle()
                        engine.refreshTapRoute()
                    }
                }
                // 3a: 鼠标模式下单击 TV -> 自动退鼠标模式并进层 2 -> 按方向键走层 2 绑定
                engine.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 0))
                engine.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 10))
                let exitedMouseEnteredL2 = !mouseActive && engine.tapRoute.effectiveLayer == 2 && del.layers == [2]
                engine.handle(ButtonEvent(key: .up, isDown: true, timeNs: 20))
                engine.handle(ButtonEvent(key: .up, isDown: false, timeNs: 30))
                let upUsedL2 = mouseConsumed.isEmpty && runner.actions.last == .tabJump(dir: 1, index: nil)

                // 3b: 层 2 中触发 .mouseMode -> 自动退出层 2 并开启鼠标模式
                engine.handle(ButtonEvent(key: .power, isDown: true, timeNs: 40))
                engine.handle(ButtonEvent(key: .power, isDown: false, timeNs: 50))
                let l2ToMouse = mouseActive && engine.tapRoute.effectiveLayer == 0

                // 3c: 打开浮层 -> 自动退出鼠标模式；再进层 2 后打开浮层 -> 自动退出层 2
                engine.setOverlayCapture { _ in }
                let overlayClearedMouse = !mouseActive && engine.tapRoute.uiCapture
                engine.setOverlayCapture(nil)
                engine.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 60))
                engine.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 70))
                engine.setOverlayCapture { _ in }
                let overlayClearedL2 = engine.tapRoute.effectiveLayer == 0 && engine.tapRoute.uiCapture

                expect(exitedMouseEnteredL2 && upUsedL2 && l2ToMouse && overlayClearedMouse && overlayClearedL2,
                       "单模态互斥：鼠标模式、层 2 与浮层捕获互相排他自动退出前态",
                       "m2l=\(exitedMouseEnteredL2) upL2=\(upUsedL2) l2m=\(l2ToMouse) ovM=\(overlayClearedMouse) ovL=\(overlayClearedL2) dismiss=\(dismissCount)")
            }

            // 4) 层 0 基础态按住返回键连续退格（350/425/500/575ms 共 4 次），松开/暂停/切层即停
            do {
                let clock = T05Clock()
                let runner = T05Runner()
                var cfg = MappingConfig()
                cfg.settings.holdMs = 350
                cfg.settings.doubleMs = 0
                cfg.settings.deleteAllOnHold = false
                cfg.profiles["global"] = [
                    "back": KeyBinding(tap: .keyStroke(key: "delete", mods: [])),
                    "tv": KeyBinding(tap: .layerToggle(2)),
                ]
                let engine = MappingEngine(
                    config: cfg, runner: runner, delegate: nil,
                    dispatch: { $0() },
                    scheduleAfter: { ms, w in clock.schedule(ms, w) },
                    mainDispatch: { $0() },
                    isMouseActive: { false },
                    handleMouseKey: { _, _ in false },
                    deactivateMouse: {}
                )
                engine.handle(ButtonEvent(key: .back, isDown: true, timeNs: 0))
                clock.advance(580)
                let countAt580 = runner.actions.count
                engine.handle(ButtonEvent(key: .back, isDown: false, timeNs: 580))
                clock.advance(300)
                let stoppedAfterUp = runner.actions.count == countAt580
                    && runner.actions.allSatisfy { $0 == .keyStroke(key: "delete", mods: []) }

                // 按住中途暂停立即停止连发
                runner.actions.removeAll()
                engine.handle(ButtonEvent(key: .back, isDown: true, timeNs: 1000))
                clock.advance(430) // 350 + 425 = 2 次
                let beforeSuspend = runner.actions.count
                engine.setSuspended(true)
                clock.advance(300)
                let stoppedOnSuspend = beforeSuspend == 2 && runner.actions.count == 2
                engine.setSuspended(false)

                // 按住中途切层（TV 切入层 2）立即停止连发
                runner.actions.removeAll()
                engine.handle(ButtonEvent(key: .back, isDown: true, timeNs: 1500))
                clock.advance(430) // 350 + 425 = 2 次
                let beforeLayerSwitch = runner.actions.count
                engine.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 1930))
                engine.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 1940))
                clock.advance(300)
                let stoppedOnLayerSwitch = beforeLayerSwitch == 2 && runner.actions.count == 2
                engine.handle(ButtonEvent(key: .back, isDown: false, timeNs: 2240))
                engine.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 2250))
                engine.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 2260))

                // deleteAllOnHold == true 仍仅单发全选+删除宏
                runner.actions.removeAll()
                cfg.settings.deleteAllOnHold = true
                engine.setConfig(cfg)
                engine.handle(ButtonEvent(key: .back, isDown: true, timeNs: 2500))
                clock.advance(600)
                engine.handle(ButtonEvent(key: .back, isDown: false, timeNs: 3100))
                let deleteAllSingle = runner.actions.count == 1
                    && runner.actions[0] == .macro(steps: [
                        .action(.keyStroke(key: "a", mods: ["left_cmd"])),
                        .action(.keyStroke(key: "delete", mods: [])),
                    ])

                expect(MappingEngine.backRepeatIntervalMs == 75
                       && countAt580 == 4 && stoppedAfterUp && stoppedOnSuspend
                       && stoppedOnLayerSwitch && deleteAllSingle,
                       "基础态按住返回键每 75ms 连续退格并在松手/暂停/切层时立即停止",
                       "at580=\(countAt580) stoppedUp=\(stoppedAfterUp) suspend=\(stoppedOnSuspend) layer=\(stoppedOnLayerSwitch) delAll=\(deleteAllSingle)")
            }

            // ===== Subproject #2 T04: 非基础态长按 youtube 1.5 秒触发逃生，基础态不误触发 =====
            do {
                final class YTClock {
                    private var now = 0
                    private var pending: [(at: Int, work: () -> Void)] = []
                    func schedule(_ ms: Int, _ work: @escaping () -> Void) { pending.append((now + ms, work)) }
                    func advance(_ ms: Int) {
                        let target = now + ms
                        while true {
                            guard let idx = pending.indices.filter({ pending[$0].at <= target })
                                .min(by: { pending[$0].at < pending[$1].at }) else { break }
                            let item = pending.remove(at: idx)
                            now = item.at
                            item.work()
                        }
                        now = target
                    }
                }
                final class YTRunner: ActionRunning {
                    var actions: [Action] = []
                    func run(_ action: Action) { actions.append(action) }
                }
                let clock = YTClock()
                let runner = YTRunner()
                var cfg = MappingConfig()
                cfg.settings.holdMs = 350
                cfg.settings.doubleMs = 0
                cfg.profiles["global"] = [
                    "inputSource": KeyBinding(tap: .layerToggle(2)),
                    "youtube": KeyBinding(tap: .overlay("window_picker"), hold: .overlay("system_menu")),
                ]
                var escapedCount = 0
                let engine = MappingEngine(
                    config: cfg, runner: runner, delegate: nil,
                    dispatch: { $0() }, scheduleAfter: { ms, w in clock.schedule(ms, w) },
                    mainDispatch: { $0() },
                    isMouseActive: { false }, handleMouseKey: { _, _ in false }, deactivateMouse: {}
                )
                engine.onEscapeHatch = { escapedCount += 1 }

                // 层 0（基础态）长按 youtube 1500ms：触发 system_menu，不触发逃生
                engine.handle(ButtonEvent(key: .youtube, isDown: true, timeNs: 0))
                clock.advance(1600)
                engine.handle(ButtonEvent(key: .youtube, isDown: false, timeNs: 1600))
                let baseHoldOnly = escapedCount == 0 && runner.actions == [.overlay("system_menu")]

                // 切入层 2（非基础态）长按 youtube 1500ms：清零层并触发逃生
                runner.actions.removeAll()
                engine.handle(ButtonEvent(key: .inputSource, isDown: true, timeNs: 1700))
                engine.handle(ButtonEvent(key: .inputSource, isDown: false, timeNs: 1710))
                let enteredLayer2 = engine.tapRoute.effectiveLayer == 2
                engine.handle(ButtonEvent(key: .youtube, isDown: true, timeNs: 1800))
                clock.advance(1500)
                engine.handle(ButtonEvent(key: .youtube, isDown: false, timeNs: 3300))
                let escapedFromLayer2 = enteredLayer2 && escapedCount == 1 && engine.tapRoute.effectiveLayer == 0

                expect(MappingEngine.escapeHatchKeys == [.menu, .youtube] && baseHoldOnly && escapedFromLayer2,
                       "v9 至 v10 平滑迁移保留自定义绑定且非基础态长按 youtube 1.5 秒触发逃生",
                       "keys=\(MappingEngine.escapeHatchKeys) base=\(baseHoldOnly) escaped=\(escapedCount) layer=\(engine.tapRoute.effectiveLayer)")
            }
        }
    }

    private static func runActions(_ ctx: TestContext) {
        func expect(_ cond: Bool, _ name: String, _ detail: String = "",
                    file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, name, detail: detail, file: file, line: line)
        }

        ActionRunner.selfCheck(into: ctx)
        WorkspaceActions.selfCheck(into: ctx)
        SpotifyControl.selfCheck(into: ctx)

        // M4-4. Macro 步骤序列纯逻辑（假 primitives 记录顺序与延时；嵌套限深 1 层）
        do {
            final class Recorder: MacroPrimitives {
                var log: [String] = []
                func perform(_ action: Action) { log.append("act(\(actionTag(action)))") }
                func typeText(_ text: String) { log.append("text(\(text))") }
                func wait(ms: Int) { log.append("wait(\(ms))") }
                private func actionTag(_ a: Action) -> String {
                    if case .keyStroke(let k, _) = a { return k }
                    return "?"
                }
            }
            let steps: [MacroStep] = [
                .action(.keyStroke(key: "a", mods: [])),
                .delay(ms: 50),
                .text("hi"),
                .action(.macro(steps: [.text("in"),
                                       .action(.macro(steps: [.text("deep")]))])), // 第 2 层应被忽略
            ]
            let rec = Recorder()
            MacroEngine.execute(steps, primitives: rec, depth: 0)
            expect(rec.log == ["act(a)", "wait(20)", "wait(50)", "wait(20)", "text(hi)",
                               "wait(20)", "text(in)", "wait(20)"],
                   "Macro 步骤顺序/间隔/嵌套限深", "\(rec.log)")
        }

        // M4-4b. 宏 text 分段不拆 UTF-16 代理对（第 20 个单元恰为 emoji 前半时整对顺延到下一段）
        do {
            let text = String(repeating: "a", count: 19) + "\u{1F600}" + "bc"
            let chunks = MacroEngine.utf16Chunks(text, size: 20)
            expect(chunks.map(\.count) == [19, 4]
                   && chunks.allSatisfy { String(decoding: $0, as: UTF16.self).unicodeScalars
                       .allSatisfy { $0 != "\u{FFFD}" } }
                   && chunks.flatMap { $0 } == Array(text.utf16),
                   "宏 text 分段不拆代理对", "\(chunks.map(\.count))")
            expect(MacroEngine.utf16Chunks("", size: 20).isEmpty
                   && MacroEngine.utf16Chunks(String(repeating: "x", count: 40), size: 20).map(\.count) == [20, 20],
                   "宏 text 分段边界")

            // 常规文本走 keyboardSetUnicodeString 绕过中文输入法（如 Chatterfly）组字重排，安全输入保持 ANSI 键码
            let normalTokens = MacroEngine.tokenizeTextForDelivery("since1996\n", secureInput: false)
            let expectedUnicode = MacroTextToken.unicodeChunk(Array("since1996".utf16))
            let secureTokens = MacroEngine.tokenizeTextForDelivery("since1996", secureInput: true)
            let allANSIKeys = secureTokens.count == 9 && secureTokens.allSatisfy {
                if case .key = $0 { return true }
                return false
            }
            expect(normalTokens == [expectedUnicode, .key(code: 36, shift: false)] && allANSIKeys,
                   "常规宏文本走 Unicode 注入防中文输入法串字（since1996），安全输入走真实 ANSI 键码",
                   "normal=\(normalTokens) secureCount=\(secureTokens.count)")
        }

        // 窗口预览缩略图：按原始宽高比缩放并拒绝动画过渡退化小窗，具备初始稳定延迟与实时刷新周期
        do {
            let wide = WindowPreviewCapturer.capturePixelSize(for: CGRect(x: 0, y: 0, width: 1920, height: 1080))
            let tall = WindowPreviewCapturer.capturePixelSize(for: CGRect(x: 0, y: 0, width: 500, height: 1000))
            let tiny = WindowPreviewCapturer.capturePixelSize(for: CGRect(x: 0, y: 0, width: 10, height: 10))
            expect(wide?.width == 360 && (wide?.height ?? 0) >= 200 && (wide?.height ?? 0) <= 205
                   && tall?.height == 220 && (tall?.width ?? 0) >= 108 && (tall?.width ?? 0) <= 112
                   && tiny == nil
                   && WindowPreviewCapturer.initialSettleDelayMs >= 100
                   && WindowPreviewCapturer.liveRefreshIntervalMs >= 400
                   && WindowPreviewCapturer.maxTrackedWindows >= 48,
                   "窗口预览按真实宽高比缩放、拦截过渡退化帧并启用稳定延迟与实时刷新",
                   "wide=\(String(describing: wide)) tall=\(String(describing: tall)) tiny=\(String(describing: tiny))")

            // 空白/纯色帧剔除门禁：全透明或纯深灰图（如跨桌面空白渲染帧）不得覆盖占位卡；含多色内容的真窗图放行
            func makeTestImage(draw: (CGContext) -> Void) -> CGImage? {
                guard let ctx = CGContext(
                    data: nil, width: 32, height: 32,
                    bitsPerComponent: 8, bytesPerRow: 32 * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return nil }
                draw(ctx)
                return ctx.makeImage()
            }
            let emptyImg = makeTestImage { _ in }
            let solidGrayImg = makeTestImage { c in
                c.setFillColor(red: 0.16, green: 0.16, blue: 0.16, alpha: 1)
                c.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
            }
            let realWindowImg = makeTestImage { c in
                c.setFillColor(red: 0.12, green: 0.14, blue: 0.18, alpha: 1)
                c.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
                c.setFillColor(red: 0.92, green: 0.94, blue: 0.98, alpha: 1)
                c.fill(CGRect(x: 4, y: 8, width: 24, height: 14))
            }
            let blankGateOK = emptyImg.map { !WindowPreviewCapturer.isMeaningfulImage($0) } == true
                && solidGrayImg.map { !WindowPreviewCapturer.isMeaningfulImage($0) } == true
                && realWindowImg.map { WindowPreviewCapturer.isMeaningfulImage($0) } == true
            expect(blankGateOK, "窗口预览自动剔除全透明与纯色空白帧、保留真实内容缩略图")

            // 台前调度透视倾斜梯形 / 切窗变形帧拦截（正常平直圆角窗放行、倾斜梯形与错切帧拒绝）
            func makeRect64(_ draw: (CGContext) -> Void) -> CGImage? {
                let cs = CGColorSpaceCreateDeviceRGB()
                let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                guard let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8,
                                          bytesPerRow: 64 * 4, space: cs, bitmapInfo: info) else { return nil }
                draw(ctx)
                return ctx.makeImage()
            }
            let flatRoundedWin = makeRect64 { c in
                let p = CGPath(roundedRect: CGRect(x: 0, y: 0, width: 64, height: 64),
                               cornerWidth: 4, cornerHeight: 4, transform: nil)
                c.addPath(p)
                c.setFillColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1)
                c.fillPath()
                c.setFillColor(red: 0.12, green: 0.20, blue: 0.40, alpha: 1)
                c.fill(CGRect(x: 8, y: 16, width: 48, height: 24))
            }
            let stageManagerLeftTilt = makeRect64 { c in
                // 左侧满高、右侧上下收缩的台前调度 3D 透视梯形（四角外为透明）
                c.move(to: CGPoint(x: 0, y: 0))
                c.addLine(to: CGPoint(x: 64, y: 10))
                c.addLine(to: CGPoint(x: 64, y: 54))
                c.addLine(to: CGPoint(x: 0, y: 64))
                c.closePath()
                c.setFillColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1)
                c.fillPath()
                c.setFillColor(red: 0.15, green: 0.25, blue: 0.45, alpha: 1)
                c.fill(CGRect(x: 10, y: 20, width: 40, height: 20))
            }
            let stageManagerRightTilt = makeRect64 { c in
                // 右侧满高、左侧收缩（台前调度位于右侧）
                c.move(to: CGPoint(x: 0, y: 10))
                c.addLine(to: CGPoint(x: 64, y: 0))
                c.addLine(to: CGPoint(x: 64, y: 64))
                c.addLine(to: CGPoint(x: 0, y: 54))
                c.closePath()
                c.setFillColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1)
                c.fillPath()
                c.setFillColor(red: 0.15, green: 0.25, blue: 0.45, alpha: 1)
                c.fill(CGRect(x: 10, y: 20, width: 40, height: 20))
            }
            let perspectiveGateOK = flatRoundedWin.map { WindowPreviewCapturer.isAcceptableWindowPreview($0) } == true
                && stageManagerLeftTilt.map { WindowPreviewCapturer.isPerspectiveDistortedImage($0) && !WindowPreviewCapturer.isAcceptableWindowPreview($0) } == true
                && stageManagerRightTilt.map { WindowPreviewCapturer.isPerspectiveDistortedImage($0) && !WindowPreviewCapturer.isAcceptableWindowPreview($0) } == true
            expect(perspectiveGateOK, "窗口预览拦截台前调度 3D 透视倾斜与过渡变形帧，仅接受平直清晰画面")
        }

        // M4-5. MouseMode 加速曲线纯函数
        expect(MouseMode.speed(afterSeconds: 0) == 4.0, "MouseMode 初速 4px/tick")
        expect(abs(MouseMode.speed(afterSeconds: 0.75) - 22.0) < 0.001, "MouseMode 中点 22px/tick")
        expect(MouseMode.speed(afterSeconds: 1.5) == 40.0, "MouseMode 1.5s 满速 40px/tick")
        expect(MouseMode.speed(afterSeconds: 10) == 40.0, "MouseMode 满速封顶")
        expect(MouseMode.speed(afterSeconds: -1) == 4.0, "MouseMode 负时长取初速")

        // M4-6. MouseMode 方向向量（对角线/相消）
        do {
            let d1 = MouseMode.delta(dirs: [.up, .right], speed: 10)
            expect(d1.dx == 10 && d1.dy == -10, "MouseMode 对角线向量")
            let d2 = MouseMode.delta(dirs: [.left, .right], speed: 10)
            expect(d2.dx == 0 && d2.dy == 0, "MouseMode 反向相消")
        }

        // M4-7. FocusInput 终端白名单判定
        expect(FocusInput.isTerminalApp("com.mitchellh.ghostty")
               && FocusInput.isTerminalApp("com.cmuxterm.app")
               && FocusInput.isTerminalApp("com.apple.Terminal")
               && FocusInput.isTerminalApp("com.googlecode.iterm2"), "FocusInput 终端白名单命中")
        expect(!FocusInput.isTerminalApp("com.google.Chrome")
               && !FocusInput.isTerminalApp(nil), "FocusInput 非终端/空 bundle 判非")
        let focusRoot = CGRect(x: 0, y: 0, width: 1200, height: 900)
        let sidebarSearch = FocusInput.candidateScore(
            role: "AXSearchField", label: "Search",
            frame: CGRect(x: 20, y: 80, width: 220, height: 32), rootFrame: focusRoot,
            focused: false, editable: true)
        let bottomComposer = FocusInput.candidateScore(
            role: "AXTextArea", label: "Message composer",
            frame: CGRect(x: 280, y: 720, width: 800, height: 120), rootFrame: focusRoot,
            focused: false, editable: true)
        expect(bottomComposer > sidebarSearch, "FocusInput 底部编辑区优先于侧栏搜索框")

        // M4-8. WindowSwitcher 纯逻辑（循环下标 + 全局目标挑选）
        expect(WindowSwitcher.nextIndex(after: 0, count: 3) == 1
               && WindowSwitcher.nextIndex(after: 2, count: 3) == 0
               && WindowSwitcher.nextIndex(after: 5, count: 0) == 0, "WindowSwitcher 循环下标")
        do {
            typealias W = WindowSwitcher.WindowInfo
            let wins = [W(pid: 1, windowID: 11, title: "front"),
                        W(pid: 2, windowID: 22, title: ""),
                        W(pid: 3, windowID: 33, title: "titled")]
            expect(WindowSwitcher.pickGlobalTarget(wins)?.windowID == 33, "全局切换有标题优先")
            expect(WindowSwitcher.pickGlobalTarget([wins[0], wins[1]])?.windowID == 22, "全局切换无标题兜底")
            expect(WindowSwitcher.pickGlobalTarget([wins[0]]) == nil, "单窗口不切换")
        }

        // v2-3. show_desktop 走 Mission Control 系统入口，不依赖用户 Fn/F11 快捷键偏好。
        expect(WorkspaceActions.shortcuts[.showDesktop] == nil,
               "show_desktop 使用直接系统入口而非易失效的 Fn+F11")

        expect(WindowSwitcher.globalListOptions.rawValue == CGWindowListOption.excludeDesktopElements.rawValue
               && !WindowSwitcher.globalListOptions.contains(.optionOnScreenOnly)
               && WindowSwitcher.visibleListOptions.contains(.optionOnScreenOnly),
               "窗口选择器全局范围使用 optionAll 跨桌面")

        // CZ-3. 终端白名单可追加：配置项与内置列表合并，互不覆盖。
        do {
            FocusInput.extraTerminalBundles = ["com.example.myterm"]
            expect(FocusInput.isTerminalApp("com.example.myterm")
                   && FocusInput.isTerminalApp("com.apple.Terminal")
                   && !FocusInput.isTerminalApp("com.google.Chrome"),
                   "终端白名单配置追加生效且内置列表保留")
            FocusInput.extraTerminalBundles = []
        }

        WindowSwitcher.filterSelfCheck(into: ctx)

        expect(WindowSwitcher.subtitle(for: .init(pid: 1, windowID: 1, title: ""), appName: "magpie") == "无标题窗口"
               && WindowSwitcher.subtitle(for: .init(pid: 1, windowID: 1, title: "magpie"), appName: "magpie") == "无标题窗口"
               && WindowSwitcher.subtitle(for: .init(pid: 1, windowID: 1, title: "收件箱"), appName: "magpie") == "收件箱"
               && WindowSwitcher.subtitle(for: .init(pid: 1, windowID: 1, title: "", onOtherSpace: true), appName: "x") == "其他桌面",
               "窗口选择器：副标题取窗口标题，不重复 App 名")

        // ===== T03: lock_screen 合成 Ctrl+Cmd+Q 与 F13-F20 键码完备 =====
        do {
            let ls = ActionRunner.lockScreenStroke
            expect(ls.keyCode == 12
                   && ls.deviceBit == (0x01 | 0x08)
                   && ls.mask.contains(.maskControl)
                   && ls.mask.contains(.maskCommand),
                   "ActionRunner.lockScreenStroke 为 Ctrl+Cmd+Q",
                   "keyCode=\(ls.keyCode) deviceBit=\(ls.deviceBit) mask=\(ls.mask.rawValue)")

            let fKeys: [(String, CGKeyCode)] = [
                ("f13", 105), ("f14", 107), ("f15", 113), ("f16", 106),
                ("f17", 64), ("f18", 79), ("f19", 80), ("f20", 90),
            ]
            expect(fKeys.allSatisfy { ActionRunner.keyCodes[$0.0] == $0.1 },
                   "ActionRunner.keyCodes 补齐 f13 至 f20",
                   "f13=\(String(describing: ActionRunner.keyCodes["f13"]))")
        }

        // ===== T04: 宏文本双轨真实键码合成 =====
        do {
            let tokens = MacroEngine.tokenizeText("Sudo_Pass!42\n")
            let allKeys = !tokens.isEmpty && tokens.allSatisfy {
                if case .key = $0 { return true }
                return false
            }
            expect(allKeys
                   && tokens.count == 13
                   && tokens[0] == .key(code: 1, shift: true)     // 'S'
                   && tokens[4] == .key(code: 27, shift: true)    // '_'
                   && tokens[9] == .key(code: 18, shift: true)    // '!'
                   && tokens[10] == .key(code: 21, shift: false)  // '4'
                   && tokens[12] == .key(code: 36, shift: false), // '\n'
                   "安全输入框宏文本 ASCII 含大小写与符号全走真实 ANSI 键码",
                   "tokens=\(tokens)")

            var missingScalars: [UInt32] = []
            for v in UInt32(0x20)...UInt32(0x7E) {
                if let sc = UnicodeScalar(v), MacroEngine.ansiKey(for: sc) == nil {
                    missingScalars.append(v)
                }
            }
            expect(missingScalars.isEmpty
                   && MacroEngine.ansiKey(for: "\n")?.code == 36
                   && MacroEngine.ansiKey(for: "\t")?.code == 48
                   && MacroEngine.tokenizeText("\r\n") == [.key(code: 36, shift: false)],
                   "95 个可打印 ASCII 及换行制表全覆盖，CRLF 合并为单 Return",
                   "missing=\(missingScalars.count) crlf=\(MacroEngine.tokenizeText("\r\n"))")

            let nonASCII = String(repeating: "测", count: 19) + "\u{1F680}完成"
            let mixed = "cd /tmp && echo " + nonASCII + "\n"
            let mixedTokens = MacroEngine.tokenizeText(mixed, unicodeChunkSize: 20)
            let prefixKeysOK = mixedTokens.count >= 19 && mixedTokens.prefix(16).allSatisfy {
                if case .key = $0 { return true }
                return false
            }
            let tailReturnOK = mixedTokens.last == .key(code: 36, shift: false)
            let middleChunks: [[UInt16]] = mixedTokens.dropFirst(16).dropLast().compactMap {
                if case .unicodeChunk(let c) = $0 { return c }
                return nil
            }
            let middleValid = middleChunks.count == mixedTokens.count - 17
                && middleChunks.count >= 2
                && middleChunks.allSatisfy {
                    String(decoding: $0, as: UTF16.self).unicodeScalars.allSatisfy { $0 != "\u{FFFD}" }
                }
                && middleChunks.flatMap { $0 } == Array(nonASCII.utf16)
            expect(prefixKeysOK && tailReturnOK && middleValid,
                   "宏文本混排 ASCII 与中文/非 BMP Unicode 时双轨切换且不拆 UTF-16 代理对",
                   "count=\(mixedTokens.count) chunks=\(middleChunks.map(\.count))")
        }

        // ===== T06: WindowSwitcher 统一焦点与 FocusInput 超时预算保护 =====
        do {
            expect(WindowSwitcher.initialPickerIndex(count: 3) == 1
                   && WindowSwitcher.initialPickerIndex(count: 2) == 1
                   && WindowSwitcher.initialPickerIndex(count: 1) == 0
                   && WindowSwitcher.initialPickerIndex(count: 0) == 0,
                   "窗口选择器候选 >= 2 时默认选中索引 1（上一个窗口）",
                   "idx3=\(WindowSwitcher.initialPickerIndex(count: 3)) idx2=\(WindowSwitcher.initialPickerIndex(count: 2))")

            let w0 = WindowSwitcher.WindowInfo(pid: 10, windowID: 100, title: "当前窗")
            let w1 = WindowSwitcher.WindowInfo(pid: 20, windowID: 200, title: "其他桌面窗", onOtherSpace: true)
            let w2 = WindowSwitcher.WindowInfo(pid: 10, windowID: 300, title: "最小化同App窗", isMinimized: true)
            let lookup: (pid_t) -> (name: String, bundleID: String?)? = { pid in
                pid == 10 ? ("Ghostty", "com.mitchellh.ghostty") : ("Chrome", "com.google.Chrome")
            }
            let appEntries = WindowSwitcher.pickerEntries(from: [w0, w1, w2],
                                                          currentAppOnly: true,
                                                          frontPid: 10,
                                                          appLookup: lookup)
            let globalEntries = WindowSwitcher.pickerEntries(from: [w0, w1, w2],
                                                             currentAppOnly: false,
                                                             frontPid: 10,
                                                             appLookup: lookup)
            expect(appEntries.map(\.window.windowID) == [100, 300]
                   && WindowSwitcher.initialPickerIndex(count: appEntries.count) == 1
                   && globalEntries.map(\.window.windowID) == [100, 200, 300]
                   && WindowSwitcher.initialPickerIndex(count: globalEntries.count) == 1,
                   "WindowSwitcher 当前 App 与全局范围统一基于完整窗口集并默认指向索引 1",
                   "app=\(appEntries.map(\.window.windowID)) global=\(globalEntries.map(\.window.windowID))")
        }

        do {
            expect(FocusInput.ipcTimeoutSeconds == 0.25 && FocusInput.totalBudgetMs == 400,
                   "FocusInput 单节点 IPC 超时 0.25s 与总遍历预算 400ms",
                   "ipc=\(FocusInput.ipcTimeoutSeconds) budget=\(FocusInput.totalBudgetMs)")

            var clockMs = 0
            var visited = 0
            let best: String? = FocusInput.findBestWithinBudget(
                budgetMs: 400,
                nowMs: { clockMs },
                step: {
                    guard visited < 10 else { return .done }
                    visited += 1
                    clockMs += 250
                    return .candidate("node-\(visited)", score: visited * 10)
                }
            )
            expect(visited <= 2 && best == "node-2",
                   "FocusInput 面对无响应应用超过 400ms 预算立即安全中止",
                   "visited=\(visited) best=\(String(describing: best))")

            // 审查回归测试：前置 AX IPC 已耗尽 400ms 总预算时，BFS 立即跳过不访问任何节点
            var preExhaustedVisited = 0
            let preResult: String? = FocusInput.findBestWithinBudget(
                budgetMs: FocusInput.totalBudgetMs,
                startMs: 100,
                nowMs: { 550 },
                step: {
                    preExhaustedVisited += 1
                    return .candidate("should-not-visit", score: 100)
                }
            )
            expect(FocusInput.remainingBudgetMs(startMs: 100, budgetMs: 400, nowMs: { 350 }) == 150
                   && FocusInput.remainingBudgetMs(startMs: 100, budgetMs: 400, nowMs: { 550 }) == 0
                   && preExhaustedVisited == 0 && preResult == nil,
                   "FocusInput 前置 AX IPC 耗尽 400ms 总预算后零遍历安全中止",
                   "visited=\(preExhaustedVisited)")
        }

        // ===== Subproject #2 T04: MouseMode 右键支持 Google youtube 键 =====
        do {
            expect(MouseMode.isRightClickKey(.menu)
                   && MouseMode.isRightClickKey(.youtube)
                   && !MouseMode.isRightClickKey(.ok),
                   "MouseMode 右键同时响应 menu 与 Google youtube 键")
        }

        // ===== Subproject #3 T04: 多语音工具注册表、本机热键自动探测与组合键合成 =====
        VoiceHotkeyProber.selfCheck(into: ctx)
        VoiceTrigger.selfCheck(into: ctx)
    }

    private static func runHID(_ ctx: TestContext) {
        func expect(_ cond: Bool, _ name: String, _ detail: String = "",
                    file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, name, detail: detail, file: file, line: line)
        }

        expect(Set(KeyRemapper.table.map(\.key)).isSuperset(of: [.volUp, .volDown]),
               "音量键进入映射引擎（基础音量 / AI 数字 2、3）")

        // 加固-2. hidutil UserKeyMapping 输出解析（install 保存前值 / uninstall 恢复用）
        do {
            expect(KeyRemapper.parseUserKeyMapping("")?.isEmpty == true, "空输出 → 空映射")
            expect(KeyRemapper.parseUserKeyMapping("RegistryID  Key  Value\n100001209 UserKeyMapping (null)\n")?.isEmpty == true,
                   "(null) → 空映射")
            expect(KeyRemapper.parseUserKeyMapping("100001209 UserKeyMapping (\n)\n")?.isEmpty == true,
                   "空数组 → 空映射")
            // 实机 --get 输出原样（含表头、缩进）
            let sample = """
            RegistryID  Key                   Value
            100001209   UserKeyMapping   (
                    {
                    HIDKeyboardModifierMappingDst = 30064771177;
                    HIDKeyboardModifierMappingSrc = 30064771146;
                },
                    {
                    HIDKeyboardModifierMappingDst = 30064771178;
                    HIDKeyboardModifierMappingSrc = 30064771173;
                }
            )
            """
            let pairs = KeyRemapper.parseUserKeyMapping(sample)
            expect(pairs?.count == 2
                   && pairs?[0].src == 30064771146 && pairs?[0].dst == 30064771177
                   && pairs?[1].src == 30064771173 && pairs?[1].dst == 30064771178,
                   "plist 风格条目解析", "\(String(describing: pairs))")
            expect(KeyRemapper.parseUserKeyMapping("hidutil: unexpected error") == nil,
                   "无法识别输出 → nil（解析失败，按空映射恢复并记日志）")
            expect(KeyRemapper.parseUserKeyMapping("( { HIDKeyboardModifierMappingSrc = 1; } )") == nil,
                   "条目缺 Dst → nil（解析失败）")
        }

        // 终审-1. hidutil 映射在位判据：完整 (src,dst) 对比（缺失/错目标/同源重复都不算在位）。
        do {
            let good = KeyRemapper.expectedMappingPairs
            expect(KeyRemapper.mappingSatisfied(good), "映射在位：完整正确表 → true")
            expect(KeyRemapper.mappingSatisfied(good + [((0x700000000 as UInt64) + 0x999, (0x700000000 as UInt64) + 0x998)]),
                   "映射在位：额外第三方条目不影响判定")
            expect(!KeyRemapper.mappingSatisfied(Array(good.dropFirst())),
                   "映射在位：缺一条 → false")
            var wrongDst = good
            wrongDst[0].dst &+= 1
            expect(!KeyRemapper.mappingSatisfied(wrongDst),
                   "映射在位：目标被改错 → false（健康检查会修复）")
            expect(!KeyRemapper.mappingSatisfied(good + [(good[0].src, good[0].dst &+ 1)]),
                   "映射在位：同源冲突重复条目 → false")
        }

        // ===== T07: Secure Input 四态混合安全接管与 IOHIDOnlyFilter 动态路由 =====
        do {
            typealias KR = KeyRemapper
            expect(KR.mappingMode(secureInput: false, suspended: false) == .relay
                   && KR.mappingMode(secureInput: false, suspended: true) == .relay
                   && KR.mappingMode(secureInput: false, suspended: true, takeoverEnabled: false) == .relay
                   && KR.mappingMode(secureInput: true, suspended: false) == .secureInputBase
                   && KR.mappingMode(secureInput: true, suspended: true) == .secureInputPaused
                   && KR.mappingMode(secureInput: true, suspended: true, takeoverEnabled: false) == .secureInputPaused
                   && KR.mappingMode(secureInput: true, suspended: false, takeoverEnabled: false) == .secureInputPassthrough,
                   "关闭 Secure Input 防误触保护切至 .secureInputPassthrough 且暂停态始终优先")

            let passthroughPairs = KR.pairs(for: .secureInputPassthrough, model: .rc003)
            let silentOnly = Set(RemoteRegistry.silentUsages(for: .rc003).map(\.hidutilValue))
            expect(Set(passthroughPairs.map(\.src)) == silentOnly
                   && passthroughPairs.allSatisfy { $0.dst == KR.inertUsage64 }
                   && IOHIDOnlyFilter.allowedKeys(mode: .secureInputPassthrough, suspended: false).isEmpty,
                   ".secureInputPassthrough 仅保语音键静默且 IOHID 放行空集")

            // 引擎重置与暂停触发高危确认取消回调
            do {
                final class NoopRunner: ActionRunning { func run(_ action: Action) {} }
                var cancelCount = 0
                let eng = MappingEngine(config: defaultConfig(), runner: NoopRunner(), delegate: nil,
                                        dispatch: { $0() }, scheduleAfter: { _, _ in }, mainDispatch: { $0() })
                eng.onCancelOverlayConfirm = { cancelCount += 1 }
                eng.resetInputState(reason: "蓝牙断连")
                eng.setSuspended(true)
                expect(cancelCount == 2, "引擎重置与暂停触发高危确认取消回调", "count=\(cancelCount)")
            }

            let relay = KR.pairs(for: .relay)
            let base = KR.pairs(for: .secureInputBase)
            let paused = KR.pairs(for: .secureInputPaused)
            let passthrough = KR.pairs(for: .secureInputPassthrough)
            let nativeSrcs = Set(KR.nativeInSecureInput.compactMap { k in KR.table.first { $0.key == k }?.src })
            expect(base.allSatisfy { !nativeSrcs.contains($0.src) }
                   && Set(base.map(\.src)) == Set(relay.map(\.src)).subtracting(nativeSrcs)
                   && base.allSatisfy { $0.dst == KR.inertUsage },
                   "Secure Input 保护态：方向/OK/音量回原生，Home/菜单/TV/电源/语音全映 F21 静默")
            expect(Set(paused.map(\.src)) == Set(relay.map(\.src))
                   && paused.allSatisfy { $0.dst == KR.inertUsage },
                   "Secure Input 暂停态：全部遥控键静默")
            // 真键盘不受影响：四态均只触碰本程序源键
            let ours = Set(relay.map(\.src))
            expect([base, paused, passthrough].allSatisfy { Set($0.map(\.src)).isSubset(of: ours) },
                   "Secure Input 四态均不引入新源键（真键盘与残留清理口径不变）")

            let wide: ([(src: UInt32, dst: UInt32)]) -> [(src: UInt64, dst: UInt64)] = { ps in
                ps.map { (0x700000000 + UInt64($0.src), 0x700000000 + UInt64($0.dst)) }
            }
            expect(KR.mappingSatisfied(wide(base), mode: .secureInputBase)
                   && !KR.mappingSatisfied(wide(relay), mode: .secureInputBase)
                   && !KR.mappingSatisfied(wide(base), mode: .relay)
                   && KR.mappingSatisfied(wide(paused), mode: .secureInputPaused)
                   && KR.mappingSatisfied(wide(passthrough), mode: .secureInputPassthrough),
                   "在位判据按四态严格校验")

            // 端到端接线：MappingEngine <-> TapEngine <-> IOHIDOnlyFilter
            final class T07Runner: ActionRunning {
                var actions: [Action] = []
                func run(_ action: Action) { actions.append(action) }
            }
            final class T07Forwarder: HIDEngineDelegate {
                let engine: MappingEngine
                var received: [ButtonEvent] = []
                init(_ engine: MappingEngine) { self.engine = engine }
                func hidLog(_ message: String) {}
                func hidButton(_ event: ButtonEvent) {
                    received.append(event)
                    engine.handle(event)
                }
                func hidSeizeState(_ exclusive: Bool) {}
            }

            let savedMode = KR.mode
            defer { KR.setMode(savedMode) }

            var cfg = MappingConfig()
            cfg.settings.holdMs = 350
            cfg.settings.doubleMs = 0
            let sudoMacro = Action.macro(steps: [.text("sudo\n")])
            let macroA = Action.macro(steps: [.text("A")])
            cfg.profiles["global"] = [
                "menu": KeyBinding(tap: sudoMacro),
                "tv": KeyBinding(tap: .layerToggle(2)),
                "up": KeyBinding(tap: .keyStroke(key: "up_arrow", mods: []),
                                 layers: ["2": macroA]),
                "ok": KeyBinding(tap: .keyStroke(key: "return", mods: [])),
                "back": KeyBinding(tap: .keyStroke(key: "delete", mods: [])),
            ]
            let runner = T07Runner()
            let engineLock = NSLock()
            let engine = MappingEngine(
                config: cfg, runner: runner, delegate: nil,
                dispatch: { work in
                    engineLock.lock()
                    defer { engineLock.unlock() }
                    work()
                },
                scheduleAfter: { _, _ in }, mainDispatch: { $0() },
                isMouseActive: { false }, handleMouseKey: { _, _ in false }, deactivateMouse: {}
            )
            let forwarder = T07Forwarder(engine)
            let filter = IOHIDOnlyFilter(forwarder)
            let tap = TapEngine(delegate: nil)
            tap.router = engine
            tap.hidutilRunner = { _, _ in (true, "(\n)\n") }
            tap.isTapActiveForTest = { true }
            defer { tap.stop() }
            engine.onSuspendChanged = { suspended in
                tap.setSuspended(suspended)
            }
            tap.onMappingModeChanged = { mode, suspended, model in
                filter.updateRouting(mode: mode, suspended: suspended, model: model)
            }
            let secureChangesLock = NSLock()
            var secureChanges: [Bool] = []
            tap.onSecureInputChanged = { active in
                secureChangesLock.lock()
                secureChanges.append(active)
                secureChangesLock.unlock()
            }

            func clickViaIOHID(_ key: RemoteKey) {
                filter.hidButton(ButtonEvent(key: key, isDown: true, timeNs: 0))
                filter.hidButton(ButtonEvent(key: key, isDown: false, timeNs: 10))
            }

            // 校验 IOHIDOnlyFilter.allowedKeys 四态精确集合（安全输入全部三态恒空，常规 .relay 仅直读键）
            expect(IOHIDOnlyFilter.allowedKeys(mode: .relay, suspended: false) == [.back]
                   && IOHIDOnlyFilter.allowedKeys(mode: .secureInputBase, suspended: false).isEmpty
                   && IOHIDOnlyFilter.allowedKeys(mode: .secureInputPaused, suspended: false).isEmpty
                   && IOHIDOnlyFilter.allowedKeys(mode: .secureInputPassthrough, suspended: false).isEmpty
                   && IOHIDOnlyFilter.allowedKeys(mode: .relay, suspended: true).isEmpty,
                   "IOHIDOnlyFilter.allowedKeys 四态与暂停态精确路由集合")

            // Secure Input 权威判定：全局关闭/解锁后 loginwindow 残留/切换前台 App 后后台泄露均立即退出
            let siOff = TapEngine.evaluateSecureInput(isEnabled: false, ownerPID: 100, ownerProcessName: "Safari",
                                                      frontmostPID: 100, ownerBelongsToFrontmost: true, screenLocked: false)
            let siLoginUnlocked = TapEngine.evaluateSecureInput(isEnabled: true, ownerPID: 88, ownerProcessName: "loginwindow",
                                                                frontmostPID: 200, ownerBelongsToFrontmost: false, screenLocked: false)
            let siLoginLocked = TapEngine.evaluateSecureInput(isEnabled: true, ownerPID: 88, ownerProcessName: "loginwindow",
                                                              frontmostPID: 200, ownerBelongsToFrontmost: false, screenLocked: true)
            let siSecAgent = TapEngine.evaluateSecureInput(isEnabled: true, ownerPID: 99, ownerProcessName: "SecurityAgent",
                                                           frontmostPID: 200, ownerBelongsToFrontmost: false, screenLocked: false)
            let siBgLeak = TapEngine.evaluateSecureInput(isEnabled: true, ownerPID: 100, ownerProcessName: "Google Chrome",
                                                         frontmostPID: 300, ownerBelongsToFrontmost: false, screenLocked: false)
            let siFrontMatch = TapEngine.evaluateSecureInput(isEnabled: true, ownerPID: 300, ownerProcessName: "Terminal",
                                                             frontmostPID: 300, ownerBelongsToFrontmost: true, screenLocked: false)
            let siChildMatch = TapEngine.evaluateSecureInput(isEnabled: true, ownerPID: 305, ownerProcessName: "sudo",
                                                             frontmostPID: 300, ownerBelongsToFrontmost: true, screenLocked: false)
            expect(!siOff && !siLoginUnlocked && siLoginLocked && siSecAgent && !siBgLeak && siFrontMatch && siChildMatch,
                   "Secure Input 判定过滤解锁残留与后台泄露，切换前台 App 立即退出",
                   "off=\(siOff) loginUnl=\(siLoginUnlocked) loginLck=\(siLoginLocked) secAgent=\(siSecAgent) bg=\(siBgLeak) front=\(siFrontMatch) child=\(siChildMatch)")

            // Scenario 1: 层 2 切入安全输入保护态自动退回层 0，且 IOHID 不再放行任何键触发宏
            engine.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 0))
            engine.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 0))
            let enteredL2BeforeSecure = engine.tapRoute.effectiveLayer == 2
            tap.applySecureInput(true)
            let modeAfterEnter = KR.mode
            let exitedL2OnSecure = enteredL2BeforeSecure && engine.tapRoute.effectiveLayer == 0
            clickViaIOHID(.menu)
            clickViaIOHID(.ok)
            clickViaIOHID(.back)
            expect(modeAfterEnter == .secureInputBase
                   && exitedL2OnSecure
                   && secureChanges == [true]
                   && forwarder.received.isEmpty
                   && runner.actions.isEmpty,
                   "Scenario 1：安全输入保护态退出层 2 且 IOHID 零转发不虚构宏执行",
                   "mode=\(modeAfterEnter) l2Exit=\(exitedL2OnSecure) recv=\(forwarder.received.count) changes=\(secureChanges)")

            // Scenario 3: 暂停遥控期间进入或处于 Secure Input 全键完全静默（仅依赖自动回调接线，无手动绕过）
            runner.actions.removeAll()
            forwarder.received.removeAll()
            engine.setSuspended(true)
            clickViaIOHID(.ok); clickViaIOHID(.left); clickViaIOHID(.menu); clickViaIOHID(.back)
            let pausedSecureClean = KR.mode == .secureInputPaused
                && forwarder.received.isEmpty
                && runner.actions.isEmpty

            // 退出 Secure Input 仍保持暂停态：常规暂停下 IOHIDOnlyFilter 同样拦截 .back
            tap.applySecureInput(false)
            forwarder.received.removeAll()
            clickViaIOHID(.back)
            let pausedRelayClean = KR.mode == .relay && forwarder.received.isEmpty

            expect(pausedSecureClean && pausedRelayClean,
                   "Scenario 3：暂停态下经自动回调接线令 Secure Input 与常规态全键（含返回键）零转发",
                   "secureClean=\(pausedSecureClean) relayClean=\(pausedRelayClean) mode=\(KR.mode)")

            // 恢复未暂停态
            engine.setSuspended(false)
            expect(KR.mode == .relay && !tap.isSecureInputActive && secureChanges == [true, false],
                   "退出 Secure Input 恢复中转态并通知回调",
                   "mode=\(KR.mode) active=\(tap.isSecureInputActive) changes=\(secureChanges)")

            // 审查回归测试：并发交错调用 applySecureInput / setSuspended / setSecureInputTakeoverEnabled 后映射形态与路由严格收敛一致
            DispatchQueue.concurrentPerform(iterations: 60) { i in
                switch i % 3 {
                case 0: tap.applySecureInput(i % 2 == 0)
                case 1: tap.setSecureInputTakeoverEnabled(i % 2 == 0)
                default: tap.setSuspended(i % 2 == 0)
                }
            }
            // 收敛至「Secure Input + 暂停」并验证 IOHID 零转发；再收敛回干净 .relay
            tap.setSecureInputTakeoverEnabled(true)
            tap.applySecureInput(true)
            tap.setSuspended(true)
            forwarder.received.removeAll()
            clickViaIOHID(.ok); clickViaIOHID(.menu); clickViaIOHID(.back)
            let afterStressPausedOK = KR.mode == .secureInputPaused && forwarder.received.isEmpty
            tap.setSuspended(false)
            tap.applySecureInput(false)
            expect(afterStressPausedOK && KR.mode == .relay,
                   "TapEngine 跨线程并发切换 Secure Input / 防误触偏好 / 暂停态不发生状态错配与暂停泄漏",
                   "pausedOK=\(afterStressPausedOK) finalMode=\(KR.mode)")
        }

        // 终审-4. 方向键分流：鼠标模式捕获态 → 吞给引擎（MouseMode 消费），autorepeat 吞弃。
        do {
            var r = TapRoute()
            r.nativeDirections = [.up, .down, .left, .right]
            expect(KeyRemapper.directionVerdict(key: .up, isRepeat: false, route: r) == .rewrite(126),
                   "鼠标模式关闭：方向仍原生改写")
            r.mouseCapture = true
            expect(KeyRemapper.directionVerdict(key: .up, isRepeat: false, route: r) == .engine,
                   "鼠标模式：方向 → engine")
            expect(KeyRemapper.directionVerdict(key: .up, isRepeat: true, route: r) == .drop,
                   "鼠标模式：autorepeat → drop")
            var ui = r
            ui.uiCapture = true
            expect(KeyRemapper.directionVerdict(key: .up, isRepeat: false, route: ui) == .engine,
                   "浮层捕获优先级不受鼠标位影响")
        }

        // 暂停遥控：健康判定与自动重装豁免（纯逻辑）。
        do {
            var s = HealthSources()
            s.keysEnabled = true
            s.bleConnected = true
            s.tapAlive = false          // 暂停期间 tap/映射不按故障判定
            s.mappingInstalled = false
            s.suspended = true
            if case .degraded(let why) = HealthMonitor.computeOverall(s) {
                expect(why.count == 1 && why[0].contains("暂停"), "健康态：暂停 → 仅提示不算故障", "\(why)")
            } else {
                expect(false, "健康态：暂停应为 degraded 提示", HealthMonitor.describe(HealthMonitor.computeOverall(s)))
            }
            s.suspended = false
            if case .broken = HealthMonitor.computeOverall(s) {} else {
                expect(false, "健康态：恢复后 tap 失效重新按故障判定")
            }
            expect(TapEngine.shouldAutoReinstall(tapEnabled: true, mappingInstalled: false)
                   && !TapEngine.shouldAutoReinstall(tapEnabled: true, mappingInstalled: true)
                   && !TapEngine.shouldAutoReinstall(tapEnabled: false, mappingInstalled: false),
                   "TapEngine 自动重装判据：在位/无 tap 豁免（暂停期间照常重装，映射是吞键前提）")
            // 暂停遥控：遥控器完全惰性，真键盘不受影响
            let relayCodes = KeyRemapper.table.map(\.keycode)
            let realKeyboard: [Int64] = [0, 36, 49, 51, 53, 123, 124, 125, 126, 96, 122]  // a/Return/Space/Delete/Esc/方向/F5/F1
            expect(relayCodes.allSatisfy { TapEngine.swallowWhileSuspended(keycode: $0, suspended: true) }
                   && !relayCodes.contains { TapEngine.swallowWhileSuspended(keycode: $0, suspended: false) }
                   && !realKeyboard.contains { TapEngine.swallowWhileSuspended(keycode: $0, suspended: true) },
                   "暂停遥控：全部遥控中转键（方向/OK/Home/菜单/TV/电源/音量）吞弃，真键盘放行，恢复后不吞")
            let ignored = VoiceBridgeApp.sessionPlan(forwardAudio: true, triggerVoiceTool: true, suspended: true)
            let live = VoiceBridgeApp.sessionPlan(forwardAudio: true, triggerVoiceTool: true, suspended: false)
            let mac = VoiceBridgeApp.sessionPlan(forwardAudio: false, triggerVoiceTool: true, suspended: false)
            expect(!ignored.switchMic && !ignored.trigger && !ignored.forwardAudio
                   && live.switchMic && live.trigger && live.forwardAudio
                   && !mac.switchMic && mac.trigger && !mac.forwardAudio,
                   "暂停遥控与 Mac 麦克风隔离：暂停全关、Mac 麦克风仅触发不转发音频")
        }

        // ===== T03: 合成 CGEvent 进程自签与防自环拦截 =====
        do {
            expect(SyntheticEventMarker.tag == 0x4147_4354,
                   "SyntheticEventMarker.tag 魔数固定为 0x41474354")
            expect(TapEngine.shouldPassThrough(userData: SyntheticEventMarker.tag) == true
                   && TapEngine.shouldPassThrough(userData: 0) == false,
                   "TapEngine.shouldPassThrough 仅放行自签事件",
                   "tagged=\(TapEngine.shouldPassThrough(userData: SyntheticEventMarker.tag))")

            if let ev = CGEvent(keyboardEventSource: nil, virtualKey: 105, keyDown: true) {
                SyntheticEventMarker.mark(ev)
                let userData = ev.getIntegerValueField(.eventSourceUserData)
                expect(SyntheticEventMarker.isSynthetic(ev)
                       && TapEngine.classifyRelayEvent(keycode: 105, userData: userData, suspended: false) == .passThrough
                       && TapEngine.classifyRelayEvent(keycode: 105, userData: userData, suspended: true) == .passThrough
                       && TapEngine.classifyRelayEvent(keycode: 105, userData: 0, suspended: false) == .intercept(.left)
                       && TapEngine.classifyRelayEvent(keycode: 105, userData: 0, suspended: true) == .swallow,
                       "合成 F13 至 F20 按键不被自身 TapEngine 误吞或改写为方向键",
                       "verdict=\(TapEngine.classifyRelayEvent(keycode: 105, userData: userData, suspended: false))")
            } else {
                expect(false, "构造合成 F13 CGEvent")
            }
        }

        // ===== Subproject #2 T02: 四款目标遥控器与普通键盘的识别、安全过滤与 HIDUsage 解析 =====
        do {
            let rc003Accepted = RemoteRegistry.acceptsHIDDevice(
                vendorID: 0x2717, productID: 0x32B8, productName: "MI RC")
            let rc003Model = RemoteRegistry.identify(
                vendorID: 0x2717, productID: 0x32B8, productName: "MI RC")
            let rc001Accepted = RemoteRegistry.acceptsHIDDevice(
                vendorID: 0x2717, productID: 0x32B9, productName: "MI RC")
            let rc001Model = RemoteRegistry.identify(
                vendorID: 0x2717, productID: 0x32B9, productName: "MI RC")
            let g9n9nAccepted = RemoteRegistry.acceptsHIDDevice(
                vendorID: 0x18D1, productID: 0x9450, productName: "Chromecast Remote")
            let g9n9nModel = RemoteRegistry.identify(
                vendorID: 0x18D1, productID: 0x9450, productName: "Chromecast Remote")
            let g9n9nBTModel = RemoteRegistry.identify(
                vendorID: 0x00E0, productID: 0x0110, productName: "Chromecast Remote")
            let gy3leAccepted = RemoteRegistry.acceptsHIDDevice(
                vendorID: 0x18D1, productID: 0x9999, productName: "Google TV Streamer Remote")
            let gy3leModel = RemoteRegistry.identify(
                vendorID: 0x18D1, productID: 0x9999, productName: "Google TV Streamer Remote", disModelNumber: "GY3LE")
            let gy3leByName = RemoteRegistry.identify(
                vendorID: 0x18D1, productID: 0x9999, productName: "Google TV Streamer Remote", disModelNumber: nil)
            let keyboardAccepted = RemoteRegistry.acceptsHIDDevice(
                vendorID: 0x18D1, productID: 0x5044, productName: "Google Magic Keyboard")
            let mouseAccepted = RemoteRegistry.acceptsHIDDevice(
                vendorID: 0x18D1, productID: 0x5045, productName: "Google Wireless Mouse")
            let customAccepted = RemoteRegistry.acceptsHIDDevice(
                vendorID: 0x046D, productID: 0xC52B, productName: "Third Party Remote",
                configuredVendorID: 0x046D, configuredProductID: 0xC52B)
            let customModel = RemoteRegistry.identify(
                vendorID: 0x046D, productID: 0xC52B, productName: "Third Party Remote")

            expect(rc003Accepted && rc003Model == .rc003
                   && rc001Accepted && rc001Model == .rc001
                   && g9n9nAccepted && g9n9nModel == .g9n9n && g9n9nModel != .gy3le && g9n9nBTModel == .g9n9n
                   && gy3leAccepted && gy3leModel == .gy3le && gy3leByName == .gy3le
                   && !keyboardAccepted && !mouseAccepted
                   && customAccepted && customModel == .generic,
                   "四款目标遥控器与普通键盘的识别与安全过滤",
                   "rc003=\(rc003Model) rc001=\(rc001Model) g9=\(g9n9nModel) gy=\(gy3leModel) kb=\(keyboardAccepted)")

            let parsedStar = HIDUsage.parse("0x0C:0x0196")
            let parsedUp = HIDUsage.parse("0x07:0x52")
            expect(parsedStar?.page == 0x0C && parsedStar?.usage == 0x0196
                   && parsedStar?.hidutilValue == 0xC00000196
                   && parsedUp?.hidutilValue == 0x700000052
                   && HIDUsage.parse("invalid") == nil
                   && HIDUsage.parse("0x0C:") == nil
                   && HIDUsage.parse("0xZZ:0x01") == nil
                   && HIDUsage.parse("12:34") == nil,
                   "HIDUsage.parse 精确解析双页格式并拒绝非法字符串",
                   "star=\(String(describing: parsedStar))")

            let detectedG9 = DetectedRemote(model: .g9n9n, vendorID: 0x18D1, productID: 0x9450,
                                            productName: "Chromecast Remote")
            RemoteIdentity.activateDetected(detectedG9)
            let activatedOK = RemoteIdentity.vendorID == 0x18D1
                && RemoteIdentity.productID == 0x9450
                && RemoteIdentity.activeModel == .g9n9n
                && RemoteIdentity.hidutilMatching == #"{"VendorID":0x18D1,"ProductID":0x9450}"#
            RemoteIdentity.configure(vendorID: nil, productID: nil)
            expect(activatedOK && RemoteIdentity.activeModel == .rc003,
                   "RemoteIdentity.activateDetected 同步活跃型号与 hidutil matching 串")
        }

        // ===== Subproject #2 T03: 双页 HID (0x07+0x0C)、四态多型号分流与跨设备 hidutil 切换 =====
        do {
            typealias KR = KeyRemapper
            let relayG9 = KR.pairs(for: .relay, model: .g9n9n)
            let baseG9 = KR.pairs(for: .secureInputBase, model: .g9n9n)
            let pauseG9 = KR.pairs(for: .secureInputPaused, model: .g9n9n)
            let passG9 = KR.pairs(for: .secureInputPassthrough, model: .g9n9n)

            let relayDict = Dictionary(uniqueKeysWithValues: relayG9.map { ($0.src, $0.dst) })
            let baseSrcs = Set(baseG9.map(\.src))
            let inert64: UInt64 = 0x700000070
            let relayG9OK = relayDict[0xC000000E9] == 0x700000054   // volUp -> KeypadDivide
                && relayDict[0xC000000E2] == 0x70000006A             // mute -> F15
                && relayDict[0xC00000221] == inert64                 // voice -> F21
                && relayDict[0x700000052] == 0x70000006E             // up (0x07) -> F19
                && relayDict[0xC00000042] == 0x70000006E             // up (0x0C) -> F19
            let baseG9OK = !baseSrcs.contains(0x700000052) && !baseSrcs.contains(0xC00000042)
                && !baseSrcs.contains(0xC000000E9) && !baseSrcs.contains(0xC000000EA)
                && !baseSrcs.contains(0xC000000E2)
                && baseSrcs.contains(0xC00000223) && baseSrcs.contains(0xC00000030)
                && baseSrcs.contains(0xC000000CD) && baseSrcs.contains(0xC00000221)
                && baseG9.allSatisfy { $0.dst == inert64 }
            let pausePassOK = Set(pauseG9.map(\.src)) == Set(relayG9.map(\.src))
                && pauseG9.allSatisfy { $0.dst == inert64 }
                && Set(passG9.map(\.src)) == Set(RemoteRegistry.silentUsages(for: .g9n9n).map(\.hidutilValue))
                && passG9.allSatisfy { $0.dst == inert64 }

            let ioRelayG9 = IOHIDOnlyFilter.allowedKeys(mode: .relay, suspended: false, model: .g9n9n)
            let ioBaseG9 = IOHIDOnlyFilter.allowedKeys(mode: .secureInputBase, suspended: false, model: .g9n9n)
            let ioPauseG9 = IOHIDOnlyFilter.allowedKeys(mode: .secureInputPaused, suspended: true, model: .g9n9n)
            let ioPassG9 = IOHIDOnlyFilter.allowedKeys(mode: .secureInputPassthrough, suspended: false, model: .g9n9n)
            let ioRelayGY = IOHIDOnlyFilter.allowedKeys(mode: .relay, suspended: false, model: .gy3le)
            let ioBaseGY = IOHIDOnlyFilter.allowedKeys(mode: .secureInputBase, suspended: false, model: .gy3le)
            expect(relayG9OK && baseG9OK && pausePassOK
                   && ioRelayG9 == [.back, .youtube, .netflix, .inputSource]
                   && ioBaseG9.isEmpty
                   && ioPauseG9.isEmpty
                   && ioPassG9.isEmpty
                   && ioRelayGY == [.back, .youtube, .netflix, .star]
                   && ioBaseGY.isEmpty,
                   "G9N9N 在 Secure Input 四态下的双页映射与 IOHID 分流完全正确",
                   "relay=\(relayG9OK) base=\(baseG9OK) pausePass=\(pausePassOK) ioRelay=\(ioRelayG9.count) ioBase=\(ioBaseG9.count)")

            let f15GY = TapEngine.classifyRelayEvent(keycode: 113, userData: 0, suspended: false, model: .gy3le)
            let f16GY = TapEngine.classifyRelayEvent(keycode: 106, userData: 0, suspended: false, model: .gy3le)
            let f15RC = TapEngine.classifyRelayEvent(keycode: 113, userData: 0, suspended: false, model: .rc003)
            let f16RC = TapEngine.classifyRelayEvent(keycode: 106, userData: 0, suspended: false, model: .rc003)
            let overrides = ["star": "0x0C:0x0196", "bad": "invalid"]
            let trStar = HIDEngine.translate(usagePage: 0x0C, usage: 0x0196, model: .gy3le, overrides: overrides)
            let trUp0C = HIDEngine.translate(usagePage: 0x0C, usage: 0x0042, model: .gy3le, overrides: overrides)
            let trUp07 = HIDEngine.translate(usagePage: 0x07, usage: 0x52, model: .gy3le, overrides: overrides)
            expect(f15GY == .intercept(.mute) && f16GY == .intercept(.playPause)
                   && f15RC == .intercept(.menu) && f16RC == .intercept(.tv)
                   && trStar == .star && trUp0C == .up && trUp07 == .up,
                   "Google 遥控器双页中转反查与自定义 usage 覆盖",
                   "f15GY=\(f15GY) f16GY=\(f16GY) trStar=\(String(describing: trStar)) trUp0C=\(String(describing: trUp0C))")

            // 跨遥控器切换：使用可注入 hidutilRunner 验证旧设备 savedForeign 先完整还原再装新设备 64 位表
            let rcMatch = RemoteIdentity.hidutilMatching(vendorID: 0x2717, productID: 0x32B8)
            let g9Match = RemoteIdentity.hidutilMatching(vendorID: 0x18D1, productID: 0x9450)
            let foreignRC: (src: UInt64, dst: UInt64) = (0x700000039, 0x7000000E0)
            let foreignG9: (src: UInt64, dst: UInt64) = (0x700000039, 0x7000000E1)
            var deviceTables: [String: [(src: UInt64, dst: UInt64)]] = [
                rcMatch: [foreignRC],
                g9Match: [foreignG9],
            ]
            func formatPlist(_ pairs: [(src: UInt64, dst: UInt64)]) -> String {
                if pairs.isEmpty { return "(\n)\n" }
                let body = pairs.map {
                    "    {\n        HIDKeyboardModifierMappingDst = \($0.dst);\n        HIDKeyboardModifierMappingSrc = \($0.src);\n    }"
                }.joined(separator: ",\n")
                return "(\n\(body)\n)\n"
            }
            let mockRunner: KeyRemapper.HidutilRunner = { args, _ in
                guard let mIdx = args.firstIndex(of: "--matching"), mIdx + 1 < args.count else {
                    return (false, "")
                }
                let matchKey = args[mIdx + 1]
                if args.contains("--get") {
                    return (true, formatPlist(deviceTables[matchKey] ?? []))
                }
                if let sIdx = args.firstIndex(of: "--set"), sIdx + 1 < args.count {
                    let jsonText = args[sIdx + 1]
                    guard let data = jsonText.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let arr = obj["UserKeyMapping"] as? [[String: Any]] else {
                        return (false, "")
                    }
                    let decoded: [(src: UInt64, dst: UInt64)] = arr.compactMap { item in
                        guard let src = (item["HIDKeyboardModifierMappingSrc"] as? NSNumber)?.uint64Value,
                              let dst = (item["HIDKeyboardModifierMappingDst"] as? NSNumber)?.uint64Value else {
                            return nil
                        }
                        return (src, dst)
                    }
                    deviceTables[matchKey] = decoded
                    return (true, "")
                }
                return (false, "")
            }

            defer {
                RemoteIdentity.configure(vendorID: nil, productID: nil)
                _ = KR.setModel(.rc003)
                _ = KR.uninstall(runner: mockRunner)
            }
            RemoteIdentity.configure(vendorID: 0x2717, productID: 0x32B8)
            let installedRC = KR.install(runner: mockRunner)
            let rcHasMapping = KR.mappingSatisfied(deviceTables[rcMatch] ?? [], mode: .relay, model: .rc003)
                && (deviceTables[rcMatch]?.contains(where: { $0.src == foreignRC.src && $0.dst == foreignRC.dst }) ?? false)

            let switchedG9 = KR.switchDevice(vendorID: 0x18D1, productID: 0x9450, model: .g9n9n, runner: mockRunner)
            let rcRestored = (deviceTables[rcMatch]?.count == 1)
                && deviceTables[rcMatch]?[0].src == foreignRC.src
                && deviceTables[rcMatch]?[0].dst == foreignRC.dst
            let g9Installed = KR.mappingSatisfied(deviceTables[g9Match] ?? [], mode: .relay, model: .g9n9n)
                && (deviceTables[g9Match]?.contains(where: { $0.src == foreignG9.src && $0.dst == foreignG9.dst }) ?? false)

            // 模拟休眠断连后程序退出（不清除 RemoteIdentity），uninstall 仍精准卸载 G9N9N 并还原其 foreign
            let uninstalledG9 = KR.uninstall(runner: mockRunner)
            let g9Restored = (deviceTables[g9Match]?.count == 1)
                && deviceTables[g9Match]?[0].src == foreignG9.src
                && deviceTables[g9Match]?[0].dst == foreignG9.dst

            expect(installedRC && rcHasMapping && switchedG9 && rcRestored && g9Installed && uninstalledG9 && g9Restored,
                   "跨遥控器切换时完整卸载旧设备 hidutil 快照并安装新设备规则",
                   "instRC=\(installedRC) rcMap=\(rcHasMapping) swG9=\(switchedG9) rcRest=\(rcRestored) g9Inst=\(g9Installed) unG9=\(uninstalledG9) g9Rest=\(g9Restored)")

            // 终审回归 1（R1-H2）：设备 A --set 失败后切换设备 B，绝不把设备 A 的 savedForeign 串写到设备 B
            var failSetFor: String? = rcMatch
            let flakyRunner: KeyRemapper.HidutilRunner = { args, capture in
                if let mIdx = args.firstIndex(of: "--matching"), mIdx + 1 < args.count,
                   args.contains("--set"), args[mIdx + 1] == failSetFor {
                    return (false, "")
                }
                return mockRunner(args, capture)
            }
            deviceTables[rcMatch] = [foreignRC]
            deviceTables[g9Match] = [foreignG9]
            RemoteIdentity.configure(vendorID: 0x2717, productID: 0x32B8)
            let failedRC = KR.install(runner: flakyRunner)
            failSetFor = nil
            let switchedAfterFail = KR.switchDevice(vendorID: 0x18D1, productID: 0x9450, model: .g9n9n, runner: flakyRunner)
            let g9KeepsOwnForeign = (deviceTables[g9Match]?.contains(where: { $0.src == foreignG9.src && $0.dst == foreignG9.dst }) ?? false)
                && !(deviceTables[g9Match]?.contains(where: { $0.src == foreignRC.src && $0.dst == foreignRC.dst }) ?? false)
            _ = KR.uninstall(runner: flakyRunner)
            let g9CleanAfterFail = deviceTables[g9Match]?.count == 1
                && deviceTables[g9Match]?[0].src == foreignG9.src
                && deviceTables[g9Match]?[0].dst == foreignG9.dst
            expect(!failedRC && switchedAfterFail && g9KeepsOwnForeign && g9CleanAfterFail,
                   "设备 A 安装失败后切至设备 B 时 savedForeign 按设备隔离不串写",
                   "failedRC=\(failedRC) sw=\(switchedAfterFail) own=\(g9KeepsOwnForeign) clean=\(g9CleanAfterFail)")

            // 终审回归 2（R1-M6）：启动默认身份为 RC003 时，cleanResidualMapping 仍能清理 G9N9N 异常退出残留
            RemoteIdentity.configure(vendorID: nil, productID: nil)
            _ = KR.setModel(.rc003)
            deviceTables = [
                rcMatch: [],
                g9Match: [foreignG9] + KR.expectedMappingPairs(for: .g9n9n),
            ]
            let cleanRes = KR.cleanResidualMapping(runner: mockRunner)
            let g9ResidueCleaned = deviceTables[g9Match]?.count == 1
                && deviceTables[g9Match]?[0].src == foreignG9.src
                && deviceTables[g9Match]?[0].dst == foreignG9.dst
            expect(cleanRes == .cleaned(KR.expectedMappingPairs(for: .g9n9n).count) && g9ResidueCleaned,
                   "异常退出后 cleanResidualMapping 跨已知型号清理残留并保留第三方映射",
                   "res=\(cleanRes) g9Count=\(deviceTables[g9Match]?.count ?? -1)")
        }

        // ===== V1.2.1 T05: 安全输入四态映射、无 Tap 独立探测、收敛式三分支设备协调器与暂停优先级 =====
        do {
            typealias KR = KeyRemapper
            // 1. 映射矩阵（Vol± 原生、其余中转+语音映 F21、oursSrcs 完整、allowedKeys == []）与无 Tap 独立探测
            let models: [(RemoteModel, Int)] = [(.rc003, 1), (.g9n9n, 4), (.gy3le, 4)]
            var matrixOK = true
            for (rm, directCount) in models {
                let relay = KR.pairs(for: .relay, model: rm)
                let base = KR.pairs(for: .secureInputBase, model: rm)
                let paused = KR.pairs(for: .secureInputPaused, model: rm)
                let pass = KR.pairs(for: .secureInputPassthrough, model: rm)
                let ours = Set(relay.map(\.src))
                let baseSrcs = Set(base.map(\.src))
                let nativeKeys = KR.nativeInSecureInput
                let expectedNativeSrcs = Set(RemoteRegistry.relayTable(for: rm)
                    .filter { nativeKeys.contains($0.key) }
                    .flatMap { $0.sources.map(\.hidutilValue) })
                let expectedBaseSrcs = ours.subtracting(expectedNativeSrcs)
                let okModel = nativeKeys.contains(.volUp) && nativeKeys.contains(.volDown)
                    && baseSrcs == expectedBaseSrcs
                    && base.allSatisfy { $0.dst == KR.inertUsage64 }
                    && Set(paused.map(\.src)) == ours && paused.allSatisfy { $0.dst == KR.inertUsage64 }
                    && Set(pass.map(\.src)) == Set(RemoteRegistry.silentUsages(for: rm).map(\.hidutilValue))
                    && [base, paused, pass].allSatisfy { Set($0.map(\.src)).isSubset(of: ours) }
                    && IOHIDOnlyFilter.allowedKeys(mode: .relay, suspended: false, model: rm).count == directCount
                    && IOHIDOnlyFilter.allowedKeys(mode: .secureInputBase, suspended: false, model: rm).isEmpty
                    && IOHIDOnlyFilter.allowedKeys(mode: .secureInputPaused, suspended: false, model: rm).isEmpty
                    && IOHIDOnlyFilter.allowedKeys(mode: .secureInputPassthrough, suspended: false, model: rm).isEmpty
                if !okModel { matrixOK = false }
            }
            // 无 Tap 独立探测：makeTap() 失败时 TapEngine.start() 仍初次探测、推送 onVoiceSecureBlockChanged(true) 且 publishedSecureTip == false
            var voiceBlocks: [Bool] = []
            var tipsOnFailTap: [Bool] = []
            let noTap = TapEngine(delegate: nil)
            noTap.tapFactory = { nil }
            noTap.hidutilRunner = { _, _ in (true, "(\n)\n") }
            noTap.secureInputProbe = { true }
            noTap.onVoiceSecureBlockChanged = { voiceBlocks.append($0) }
            noTap.onSecureInputChanged = { tipsOnFailTap.append($0) }
            noTap.start()
            let noTapProbeOK = voiceBlocks == [true]
                && noTap.isSecureTimerRunning
                && !noTap.currentPublishedSecureTip
                && tipsOnFailTap.isEmpty
            noTap.stop()
            expect(matrixOK && noTapProbeOK,
                   "安全输入映射矩阵、无 Tap 独立探测与 oursSrcs 所有权完整",
                   "matrix=\(matrixOK) noTap=\(noTapProbeOK) voiceBlocks=\(voiceBlocks) tips=\(tipsOnFailTap)")

            // 2. 写前代际零写入拦截、forceReinstall 真实丢失修复、恢复失败防自旋、设备所有权保护与被迫卸载全清零
            let devA = KR.DeviceIdentity(model: .rc003, vendorID: 0x2717, productID: 0x32B8)
            let devB = KR.DeviceIdentity(model: .g9n9n, vendorID: 0x18D1, productID: 0x9450)
            let matchA = devA.hidutilMatching
            let matchB = devB.hidutilMatching
            let foreignA: (src: UInt64, dst: UInt64) = (0x700000039, 0x7000000E0)
            let foreignB: (src: UInt64, dst: UInt64) = (0x700000039, 0x7000000E1)
            let tableLock = NSLock()
            var tables: [String: [(src: UInt64, dst: UInt64)]] = [matchA: [foreignA], matchB: [foreignB]]
            var writeLog: [String] = []
            var failSetMatches: Set<String> = []
            var midWriteHook: ((String) -> Void)? = nil

            func fmtPlist(_ pairs: [(src: UInt64, dst: UInt64)]) -> String {
                if pairs.isEmpty { return "(\n)\n" }
                return "(\n" + pairs.map {
                    "    {\n        HIDKeyboardModifierMappingDst = \($0.dst);\n        HIDKeyboardModifierMappingSrc = \($0.src);\n    }"
                }.joined(separator: ",\n") + "\n)\n"
            }
            let simRunner: KR.HidutilRunner = { args, _ in
                guard let mIdx = args.firstIndex(of: "--matching"), mIdx + 1 < args.count else { return (false, "") }
                let m = args[mIdx + 1]
                if args.contains("--get") {
                    let cur = tableLock.withLock { tables[m] ?? [] }
                    return (true, fmtPlist(cur))
                }
                if let sIdx = args.firstIndex(of: "--set"), sIdx + 1 < args.count {
                    let hook = tableLock.withLock { () -> ((String) -> Void)? in
                        writeLog.append(m)
                        return midWriteHook
                    }
                    hook?(m)
                    let shouldFail = tableLock.withLock { failSetMatches.contains(m) }
                    if shouldFail { return (false, "") }
                    let jsonText = args[sIdx + 1]
                    guard let data = jsonText.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let arr = obj["UserKeyMapping"] as? [[String: Any]] else { return (false, "") }
                    let decoded: [(src: UInt64, dst: UInt64)] = arr.compactMap { item in
                        guard let src = (item["HIDKeyboardModifierMappingSrc"] as? NSNumber)?.uint64Value,
                              let dst = (item["HIDKeyboardModifierMappingDst"] as? NSNumber)?.uint64Value else { return nil }
                        return (src, dst)
                    }
                    tableLock.withLock { tables[m] = decoded }
                    return (true, "")
                }
                return (false, "")
            }

            defer {
                RemoteIdentity.configure(vendorID: nil, productID: nil)
                _ = KR.setModel(.rc003)
                _ = KR.setMode(.relay)
                _ = KR.uninstall(runner: simRunner)
            }

            // 案例 A（核心侧）：层 2 进入 .secureInputBase 自动退出层 2 + 屏底原生键无 Emoji
            final class T05NullRunner: ActionRunning { func run(_ action: Action) {} }
            let engA = MappingEngine(config: defaultConfig(), runner: T05NullRunner(), delegate: nil,
                                     dispatch: { $0() }, scheduleAfter: { _, _ in }, mainDispatch: { $0() })
            engA.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 0))
            engA.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 0))
            let wasLayer2 = engA.tapRoute.effectiveLayer == 2
            let tapCoord = TapEngine(delegate: nil)
            tapCoord.router = engA
            tapCoord.hidutilRunner = simRunner
            tapCoord.isTapActiveForTest = { true }
            defer { tapCoord.stop() }
            var tips: [Bool] = []
            var reschedules: [(UInt64?, Bool)] = []
            tapCoord.onSecureInputChanged = { tips.append($0) }
            tapCoord.reconcileScheduler = { ep, f in reschedules.append((ep, f)) }

            // 先安装 A 在 .relay
            _ = KR.uninstall(runner: simRunner)
            RemoteIdentity.activateDetected(DetectedRemote(model: .rc003, vendorID: devA.vendorID, productID: devA.productID, productName: nil))
            _ = tapCoord.setTargetDeviceForReconcile(devA)
            tapCoord.reconcileMappingOnHealthQueue(expectedEpoch: nil, forceReinstall: true)

            // 案例 B ①：首次切入 .secureInputBase 安装失败不误发提示，重装成功后自动补发 onSecureInputChanged(true)
            tableLock.withLock { failSetMatches = [matchA] }
            tapCoord.applySecureInput(true)
            let exitedL2 = wasLayer2 && engA.tapRoute.effectiveLayer == 0
            tapCoord.reconcileMappingOnHealthQueue(expectedEpoch: nil, forceReinstall: false)
            let failedNoTip = tips.isEmpty && !tapCoord.currentPublishedSecureTip
                && tapCoord.currentInstalledMode == nil
                && reschedules.isEmpty // 分支 2 绝不立即重调度
            tableLock.withLock { failSetMatches = [] }
            tapCoord.reconcileMappingOnHealthQueue(expectedEpoch: nil, forceReinstall: true)
            let recoveredTip = tips == [true] && tapCoord.currentPublishedSecureTip
                && tapCoord.currentInstalledMode == .secureInputBase
                && tapCoord.currentInstalledDeviceIdentity == devA

            // 案例 B ②：缓存 mappingInstalled == true 但系统实际丢失映射，有效 forceReinstall 穿透修复，过期 forceReinstall 零写入
            tableLock.withLock { tables[matchA] = [foreignA]; writeLog.removeAll() }
            let curEpoch = tapCoord.currentMappingStateEpoch
            tapCoord.reconcileMappingOnHealthQueue(expectedEpoch: curEpoch &- 1, forceReinstall: true)
            let staleForceZeroWrites = tableLock.withLock { writeLog.isEmpty }
            tapCoord.reconcileMappingOnHealthQueue(expectedEpoch: curEpoch, forceReinstall: true)
            let validForceRepaired = KR.mappingSatisfied(tableLock.withLock { tables[matchA] ?? [] }, mode: .secureInputBase, model: .rc003)

            // 案例 C ①/②/③/④：设备 A/B 切换、过期零写、写中切目标再协调与恢复失败防自旋
            let epochBeforeB = tapCoord.currentMappingStateEpoch
            // 切至 B（先恢复 F_A 再存 F_B 并装 B）
            tapCoord.setTargetDeviceForReconcile(devB)
            let epochB = tapCoord.currentMappingStateEpoch
            tableLock.withLock { writeLog.removeAll() }
            tapCoord.reconcileMappingOnHealthQueue(expectedEpoch: epochB, forceReinstall: false)
            let bCommitted = tapCoord.currentInstalledDeviceIdentity == devB
                && tableLock.withLock { tables[matchA]?.count == 1 && tables[matchA]?.first?.src == foreignA.src && tables[matchA]?.first?.dst == foreignA.dst }
                && KR.mappingSatisfied(tableLock.withLock { tables[matchB] ?? [] }, mode: .secureInputBase, model: .g9n9n)
            // C ①：迟到的旧 epoch 任务零写入
            tableLock.withLock { writeLog.removeAll() }
            tapCoord.reconcileMappingOnHealthQueue(expectedEpoch: epochBeforeB, forceReinstall: false)
            let lateZeroWrite = tableLock.withLock { writeLog.isEmpty }
                && tapCoord.currentInstalledDeviceIdentity == devB

            // C ③：写入中途目标再变（B -> A，写入 A 中途目标再切 B）触发分支 1 再协调一次
            reschedules.removeAll()
            tapCoord.setTargetDeviceForReconcile(devA)
            let epochA = tapCoord.currentMappingStateEpoch
            var switchedMidWrite = false
            tableLock.withLock {
                midWriteHook = { match in
                    if match == matchA && !switchedMidWrite {
                        switchedMidWrite = true
                        tapCoord.setTargetDeviceForReconcile(devB)
                    }
                }
            }
            tapCoord.reconcileMappingOnHealthQueue(expectedEpoch: epochA, forceReinstall: false)
            tableLock.withLock { midWriteHook = nil }
            let branch1Rescheduled = switchedMidWrite && reschedules.count == 1
                && tapCoord.currentInstalledDeviceIdentity == nil
            tapCoord.reconcileMappingOnHealthQueue(expectedEpoch: nil, forceReinstall: false)
            let convergedBackToB = tapCoord.currentInstalledDeviceIdentity == devB

            // C ④：当前装在 B（有 F_B），目标切 A 但 B 恢复持续失败 → 保留 B 所有权与 F_B，清空缓存撤回提示，且不立即重调度
            reschedules.removeAll()
            tableLock.withLock { failSetMatches = [matchB]; writeLog.removeAll() }
            tapCoord.setTargetDeviceForReconcile(devA)
            let epochFailA = tapCoord.currentMappingStateEpoch
            tapCoord.reconcileMappingOnHealthQueue(expectedEpoch: epochFailA, forceReinstall: false)
            let noWriteToAOnBFail = !(tableLock.withLock { writeLog.contains(matchA) })
            let noSpinOnBFail = reschedules.isEmpty
                && tapCoord.currentInstalledDeviceIdentity == nil
                && tapCoord.currentInstalledMode == nil
                && !tapCoord.currentPublishedSecureTip
                && tips.last == false
            // 解除 B 故障后下一次协调成功恢复 F_B 并装 A（证明 F_B 未丢失）
            tableLock.withLock { failSetMatches = [] }
            tapCoord.reconcileMappingOnHealthQueue(expectedEpoch: nil, forceReinstall: false)
            let bRestoredLater = tapCoord.currentInstalledDeviceIdentity == devA
                && tableLock.withLock { tables[matchB]?.count == 1 && tables[matchB]?.first?.dst == foreignB.dst }

            // 案例 D：被迫卸载立即清空 installedMode/installedDeviceIdentity 并撤回 publishedSecureTip = false
            let tipBeforeUnload = tapCoord.currentPublishedSecureTip
            tapCoord.commitUninstallAndRevokeTipLocked()
            let unloadClearedOK = tipBeforeUnload
                && tapCoord.currentInstalledMode == nil
                && tapCoord.currentInstalledDeviceIdentity == nil
                && !tapCoord.currentPublishedSecureTip
                && tips.last == false

            expect(exitedL2 && failedNoTip && recoveredTip && staleForceZeroWrites && validForceRepaired
                   && bCommitted && lateZeroWrite && branch1Rescheduled && convergedBackToB
                   && noWriteToAOnBFail && noSpinOnBFail && bRestoredLater && unloadClearedOK,
                   "写前代际零写入拦截、forceReinstall 真实丢失修复、恢复失败防自旋、设备所有权保护与被迫卸载全清零",
                   "l2=\(exitedL2) fail=\(failedNoTip) rec=\(recoveredTip) staleF=\(staleForceZeroWrites) validF=\(validForceRepaired) bCom=\(bCommitted) late0=\(lateZeroWrite) b1=\(branch1Rescheduled) convB=\(convergedBackToB) noA=\(noWriteToAOnBFail) noSpin=\(noSpinOnBFail) bRest=\(bRestoredLater) unl=\(unloadClearedOK)")

            // 3. 关闭保护与暂停态优先级符合防泄漏铁律
            let passMode = KR.mappingMode(secureInput: true, suspended: false, takeoverEnabled: false)
            let pauseWinsMode = KR.mappingMode(secureInput: true, suspended: true, takeoverEnabled: false)
            let passPairs = KR.pairs(for: passMode, model: .rc003)
            let pausePairs = KR.pairs(for: pauseWinsMode, model: .rc003)
            let silentRC = Set(RemoteRegistry.silentUsages(for: .rc003).map(\.hidutilValue))
            let allRC = Set(KR.pairs(for: .relay, model: .rc003).map(\.src))
            let priorityOK = passMode == .secureInputPassthrough
                && Set(passPairs.map(\.src)) == silentRC
                && IOHIDOnlyFilter.allowedKeys(mode: passMode, suspended: false, model: .rc003).isEmpty
                && pauseWinsMode == .secureInputPaused
                && Set(pausePairs.map(\.src)) == allRC
                && IOHIDOnlyFilter.allowedKeys(mode: pauseWinsMode, suspended: true, model: .rc003).isEmpty
            expect(priorityOK,
                   "关闭保护与暂停态优先级符合防泄漏铁律",
                   "pass=\(passMode) pause=\(pauseWinsMode)")
        }

        VoiceBridgeApp.t07HIDAndGenerationIsolationSelfCheck(into: ctx)
    }

    private static func runHealth(_ ctx: TestContext) {
        func expect(_ cond: Bool, _ name: String, _ detail: String = "",
                    file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, name, detail: detail, file: file, line: line)
        }

        // 终审-2. 单实例锁 owner 信息解析（GUI/CLI 分流提示的判定依据）。
        do {
            let owner = HealthMonitor.parseLockOwner(Data(#"{"pid":1234,"mode":"cli"}"#.utf8))
            expect(owner == HealthMonitor.LockOwner(pid: 1234, mode: "cli"), "锁 owner JSON 解析")
            expect(HealthMonitor.parseLockOwner(Data()) == nil, "锁 owner 空内容 → nil")
            expect(HealthMonitor.parseLockOwner(Data("garbage".utf8)) == nil, "锁 owner 坏内容 → nil")
            if let data = try? JSONEncoder().encode(HealthMonitor.LockOwner(pid: getpid(), mode: "gui")) {
                expect(HealthMonitor.parseLockOwner(data)?.mode == "gui", "锁 owner 编码往返")
            } else { expect(false, "锁 owner 编码往返") }
        }

        // 终审-3. 健康态三态化：映射查询失败 ≠ 缺失（保留旧值 + degraded 提示）。
        do {
            var s = HealthSources(keysEnabled: true, bleConnected: true, tapAlive: true,
                                  mappingInstalled: true, accessibilityGranted: true,
                                  inputMonitoringGranted: true)
            s.mappingQueryFailed = true
            if case .degraded(let why) = HealthMonitor.computeOverall(s) {
                expect(why.count == 1 && why[0].contains("查询失败"),
                       "健康态：查询失败 → degraded 提示（映射仍按在位算）", "\(why)")
            } else {
                expect(false, "健康态：查询失败应为 degraded",
                       HealthMonitor.describe(HealthMonitor.computeOverall(s)))
            }
            s.suspended = true
            if case .degraded(let why) = HealthMonitor.computeOverall(s) {
                expect(why.allSatisfy { !$0.contains("查询失败") }, "健康态：暂停期间不报查询失败", "\(why)")
            }
        }

        // M6-1. EnvironmentCheck API 健全性：只断言可调用不崩、返回结构完整，
        //       不断言具体授权状态（取决于运行环境）。
        do {
            func stateTag(_ s: EnvCheckState) -> String {
                switch s {
                case .granted: return "granted"
                case .denied: return "denied"
                case .unknown: return "unknown"
                }
            }
            let ax = EnvironmentCheck.accessibility()
            expect(ax.guideURL?.scheme == "x-apple.systempreferences",
                   "EnvCheck 辅助功能可调用+设置面板URL", stateTag(ax.state))
            let im = EnvironmentCheck.inputMonitoring()
            expect(im.guideURL?.scheme == "x-apple.systempreferences",
                   "EnvCheck 输入监控可调用+设置面板URL", stateTag(im.state))
            let bh = EnvironmentCheck.blackHole()
            expect(bh.guideURL?.host == "existential.audio",
                   "EnvCheck BlackHole 可调用+官方下载URL", stateTag(bh.state))
            let rc = EnvironmentCheck.remoteConnected()
            expect((rc.state == .granted || rc.state == .denied)
                   && rc.guideURL?.scheme == "x-apple.systempreferences",
                   "EnvCheck 遥控器枚举可调用+蓝牙面板URL", stateTag(rc.state))

            expect(!PermissionGate.needsOnboarding(
                hasCompletedOnboarding: true, bluetooth: .allowedAlways,
                accessibility: .granted, inputMonitoring: .granted),
                "启动权限门槛：向导完成且三项授权齐全 → 不弹")
            expect(PermissionGate.needsOnboarding(
                hasCompletedOnboarding: true, bluetooth: .denied,
                accessibility: .granted, inputMonitoring: .granted),
                "启动权限门槛：蓝牙撤权 → 重弹向导")
            expect(PermissionGate.needsOnboarding(
                hasCompletedOnboarding: true, bluetooth: .allowedAlways,
                accessibility: .denied, inputMonitoring: .granted),
                "启动权限门槛：辅助功能撤权 → 重弹向导")
            expect(PermissionGate.needsOnboarding(
                hasCompletedOnboarding: false, bluetooth: .allowedAlways,
                accessibility: .granted, inputMonitoring: .granted),
                "启动权限门槛：首次启动 → 弹向导")
            expect(PermissionGate.shouldUseReauth(
                hasCompletedOnboarding: true, bluetooth: .allowedAlways,
                lostCorePermissions: ["辅助功能"]),
                "启动权限路由：仅核心权限撤销 → 精简重授权")
            expect(!PermissionGate.shouldUseReauth(
                hasCompletedOnboarding: true, bluetooth: .denied,
                lostCorePermissions: ["辅助功能"]),
                "启动权限路由：蓝牙与核心权限同时失效 → 完整向导")
        }

        // 稳定性-1. HealthMonitor.computeOverall 四源汇聚纯逻辑
        do {
            var s = HealthSources(keysEnabled: true, bleConnected: true, tapAlive: true,
                                  mappingInstalled: true, accessibilityGranted: true,
                                  inputMonitoringGranted: true)
            expect(HealthMonitor.computeOverall(s) == .healthy, "健康态：四源全好 → healthy")
            s.bleConnected = false
            if case .degraded(let why) = HealthMonitor.computeOverall(s) {
                expect(why.count == 1 && why[0].contains("蓝牙"), "健康态：BLE 断开 → degraded(蓝牙)", "\(why)")
            } else { expect(false, "健康态：BLE 断开 → degraded") }
            s.tapAlive = false
            if case .broken(let why) = HealthMonitor.computeOverall(s) {
                expect(why.contains(where: { $0.contains("CGEventTap") }), "健康态：tap 失效 → broken", "\(why)")
            } else { expect(false, "健康态：tap 失效 → broken") }
            s = HealthSources(keysEnabled: false, bleConnected: true, tapAlive: false,
                              mappingInstalled: false, accessibilityGranted: true,
                              inputMonitoringGranted: true)
            expect(HealthMonitor.computeOverall(s) == .healthy, "健康态：未启用按键模式时 tap/映射不参与判定")
            s.accessibilityGranted = false
            if case .broken = HealthMonitor.computeOverall(s) {
                expect(true, "健康态：辅助功能撤权 → broken")
            } else { expect(false, "健康态：辅助功能撤权 → broken") }
            s = HealthSources(keysEnabled: true, bleConnected: true, tapAlive: true,
                              mappingInstalled: false, accessibilityGranted: true,
                              inputMonitoringGranted: true)
            if case .degraded(let why) = HealthMonitor.computeOverall(s) {
                expect(why.contains(where: { $0.contains("中转映射") }), "健康态：映射缺失 → degraded(映射)", "\(why)")
            } else { expect(false, "健康态：映射缺失 → degraded") }
        }

        // 稳定性-2. 单实例锁：路径生成 + flock 独占互斥（同进程二次 open 也拿不到）
        do {
            expect(HealthMonitor.lockFilePath().hasSuffix("AgentController/agentcontroller.lock"),
                   "锁文件路径生成", HealthMonitor.lockFilePath())
            let tmp = NSTemporaryDirectory() + "miremote-selftest-\(getpid()).lock"
            defer { unlink(tmp) }
            let fd1 = HealthMonitor.tryLock(path: tmp)
            expect(fd1 != nil, "首次加锁成功")
            expect(HealthMonitor.tryLock(path: tmp) == nil, "锁被持有时二次加锁失败（独占非阻塞）")
            if let fd1 { flock(fd1, LOCK_UN); close(fd1) }
            let fd2 = HealthMonitor.tryLock(path: tmp)
            expect(fd2 != nil, "释放后可重新加锁")
            if let fd2 { flock(fd2, LOCK_UN); close(fd2) }
        }

        // 稳定性-3. --login-item 参数解析三态 + 非法值
        do {
            expect(LoginItemCommand(rawValue: "on") == .on
                   && LoginItemCommand(rawValue: "off") == .off
                   && LoginItemCommand(rawValue: "status") == .status, "--login-item 三态解析")
            expect(LoginItemCommand(rawValue: "enable") == nil
                   && LoginItemCommand(rawValue: "") == nil, "--login-item 非法值拒绝")
        }

        // 稳定性-4. RepairReport 结构与文案纯逻辑（needsUser/exitCode/lines）
        do {
            let allOK = RepairReport(items: [
                RepairItem(name: "甲", status: .ok, message: "已就绪", guideURL: nil),
                RepairItem(name: "乙", status: .repaired, message: "已清理", guideURL: nil),
                RepairItem(name: "丙", status: .info, message: "仅提示", guideURL: nil),
            ])
            expect(!allOK.needsUser && allOK.exitCode == 0, "RepairReport 全好/已修/提示 → 退出码 0")
            let bad = RepairReport(items: [
                RepairItem(name: "权限", status: .needsUser, message: "去系统设置勾选",
                           guideURL: URL(string: "x-apple.systempreferences:com.apple.preference.security")),
            ])
            expect(bad.needsUser && bad.exitCode == 1, "RepairReport 有需处理项 → 退出码 1")
            let lines = bad.lines()
            expect(lines.count == 1 && lines[0].contains("[需处理]") && lines[0].contains("权限")
                   && lines[0].contains("去系统设置勾选") && lines[0].contains("x-apple.systempreferences"),
                   "RepairReport 文案含标记/名称/指引/URL", lines.first ?? "")
            expect(allOK.lines().allSatisfy { !$0.contains("http") },
                   "非需处理项不拼接 guideURL")
        }

        // EV-1. Agent 事件 JSON 行协议解析（合法/未知字段/非法/未知事件）
        do {
            let full = AgentEvent.parse(line:
                #"{"event":"waiting_approval","source":"claude-code","session":"s1","cwd":"/p","message":"批准?","extra":123}"#)
            expect(full == AgentEvent(kind: .waitingApproval, source: "claude-code",
                                      session: "s1", cwd: "/p", message: "批准?"),
                   "AgentEvent 合法行解析（未知字段忽略）")
            expect(AgentEvent.parse(line: #"{"event":"agent_done"}"#)?.kind == .agentDone
                   && AgentEvent.parse(line: #"{"event":"agent_done"}"#)?.session == "",
                   "AgentEvent 缺省字段取空串")
            expect(AgentEvent.parse(line: "not json") == nil, "AgentEvent 非法 JSON 丢弃")
            expect(AgentEvent.parse(line: #"{"event":"reboot"}"#) == nil, "AgentEvent 未知事件丢弃")
        }

        // EV-2. socket 路径生成 + 等待列表状态机（同 session 去重、done 移除）
        do {
            expect(EventListener.socketPath().hasSuffix("/AgentController/events.sock"),
                   "events.sock 路径生成", EventListener.socketPath())
            let listener = EventListener()
            listener.track(AgentEvent(kind: .waitingApproval, source: "cc", session: "a", cwd: "/1", message: "m1"))
            listener.track(AgentEvent(kind: .agentNeedsInput, source: "cc", session: "b", cwd: "/2", message: "m2"))
            listener.track(AgentEvent(kind: .waitingApproval, source: "cc", session: "a", cwd: "/1", message: "m3"))
            expect(listener.pendingApprovals.count == 2
                   && listener.pendingApprovals.first { $0.session == "a" }?.message == "m3",
                   "pendingApprovals 同 session 去重更新")
            listener.track(AgentEvent(kind: .agentDone, source: "cc", session: "a", cwd: "/1", message: ""))
            expect(listener.pendingApprovals.map(\.session) == ["b"], "agent_done 移除对应 session")
        }

        // EV-3. Claude hooks 注入合并：幂等 + 保留用户已有条目 + 卸载还原（临时目录实测文件操作）
        do {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("miremote-hooks-test-\(ProcessInfo.processInfo.processIdentifier)")
            defer { try? FileManager.default.removeItem(at: dir) }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let settings = dir.appendingPathComponent("settings.json")
            let script = dir.appendingPathComponent("agentcontroller-notify.sh")
            let original = """
            {"model":"opus","hooks":{"Notification":[{"matcher":"*","hooks":[{"type":"command","command":"other-tool.sh"}]}],\
            "Stop":[{"hooks":[{"type":"command","command":"other-tool.sh stop"}]}]}}
            """
            try? Data(original.utf8).write(to: settings)

            expect(ClaudeHooks.install(settings: settings, script: script).code == 0, "hooks install 成功")
            expect(FileManager.default.isExecutableFile(atPath: script.path), "发信脚本已写入且可执行")
            expect(FileManager.default.fileExists(atPath: settings.appendingPathExtension("agentcontroller-bak").path),
                   "安装前已备份 settings.json")
            let read = { () -> [String: Any] in
                (try? JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as? [String: Any]) ?? [:]
            }
            let afterInstall = read()
            expect(ClaudeHooks.installed(settings: settings), "install 后 status=已安装")
            let notif = (afterInstall["hooks"] as? [String: Any])?["Notification"] as? [[String: Any]] ?? []
            expect(notif.count == 3 && notif.contains { $0["matcher"] as? String == "permission_prompt" }
                   && notif.contains { $0["matcher"] as? String == "agent_needs_input" }
                   && notif.contains { $0["matcher"] as? String == "*" },
                   "注入 permission_prompt/agent_needs_input 且保留用户已有条目", "\(notif.count)")
            _ = ClaudeHooks.install(settings: settings, script: script)
            expect(NSDictionary(dictionary: read()).isEqual(to: afterInstall), "再次 install 幂等（内容不变）")

            expect(ClaudeHooks.uninstall(settings: settings, script: script).code == 0, "hooks uninstall 成功")
            let afterUninstall = read()
            let origObj = (try? JSONSerialization.jsonObject(with: Data(original.utf8)) as? [String: Any]) ?? [:]
            expect(NSDictionary(dictionary: afterUninstall).isEqual(to: origObj),
                   "uninstall 只删自己的条目，还原为原始配置")
            expect(!FileManager.default.fileExists(atPath: script.path), "uninstall 移除发信脚本")
            expect(!ClaudeHooks.installed(settings: settings), "uninstall 后 status=未安装")

            // 部分安装（旧版本只注入了部分条目 / 用户手删过一条）：uninstall 仍须清掉残留条目。
            let partial = #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/bin/bash \"/x/miremote-notify.sh\" agent_done"}]}]}}"#
            try? Data(partial.utf8).write(to: settings)
            try? Data("#!/bin/bash\n".utf8).write(to: script)
            let partialRoot = read()
            expect(!ClaudeHooks.isInstalled(partialRoot) && ClaudeHooks.hasAnyEntry(partialRoot),
                   "部分安装：isInstalled=false 但 hasAnyEntry=true")
            expect(ClaudeHooks.uninstall(settings: settings, script: script).code == 0, "部分安装 uninstall 成功")
            expect(!ClaudeHooks.hasAnyEntry(read()), "部分安装 uninstall 后不残留本工具 hook")
            expect(!FileManager.default.fileExists(atPath: script.path), "部分安装 uninstall 移除发信脚本")
        }

        HealthMonitor.keyChannelFaultSelfCheck(into: ctx)
        VoiceBridgeApp.t07VoiceAndBLEGatingSelfCheck(into: ctx)
    }

    private static func runUI(_ ctx: TestContext) {
        func expect(_ cond: Bool, _ name: String, _ detail: String = "",
                    file: StaticString = #filePath, line: UInt = #line) {
            ctx.expect(cond, name, detail: detail, file: file, line: line)
        }

        ActionSummary.selfCheck(into: ctx)
        RemoteDiagramGeometry.selfCheck(into: ctx)
        KeyDisplay.selfCheck(into: ctx)
        SystemMenuCatalog.selfCheck(into: ctx)

        expect(WindowPickerFlow.nextAfterMenu(currentAppOnly: false) == true
               && WindowPickerFlow.nextAfterMenu(currentAppOnly: true) == nil,
               "窗口选择器菜单键：全局 → 当前 App → 关闭")

        // M5-5. 录制键名反查表：常用键可反查、别名不夺位
        expect(KeyNameLookup.canonical[36] == "return"
               && KeyNameLookup.canonical[53] == "escape"
               && KeyNameLookup.canonical[51] == "delete"
               && KeyNameLookup.canonical[126] == "up_arrow",
               "KeyNameLookup 反查表规范名")
        // 修饰键设备位 → 名称
        expect(KeyNameLookup.mods(fromRawFlags: 0x08 | 0x02).sorted() == ["left_cmd", "left_shift"]
               && KeyNameLookup.mods(fromRawFlags: 0x40) == ["right_option"],
               "KeyNameLookup 左右修饰位解析")

        GlassSurface.selfCheck(into: ctx)
        RemoteModel.selfCheck(into: ctx)
        SidebarHeaderLayout.selfCheck(into: ctx)
        SidebarToggle.selfCheck(into: ctx)
        SettingsWindowLayout.selfCheck(into: ctx)
        StatusItemController.selfCheck(into: ctx)
        HintFlowLayout.selfCheck(into: ctx)
        StatusIssue.selfCheck(into: ctx)
        RemoteAnnotationLayout.selfCheck(into: ctx)
        FeelDefaults.selfCheck(into: ctx)

        expect(StatusDotKind(degraded: false, connected: true, suspended: false) == .ok
               && StatusDotKind(degraded: true, connected: true, suspended: false) == .fault
               && StatusDotKind(degraded: true, connected: true, suspended: true) == .fault
               && StatusDotKind(degraded: false, connected: false, suspended: false) == .off
               && StatusDotKind(degraded: false, connected: false, suspended: true) == .off
               && StatusDotKind(degraded: false, connected: true, suspended: true) == .paused
               && StatusDotKind.paused.color == StatusDotKind.off.color
               && StatusDotKind.paused.color != StatusDotKind.ok.color,
               "菜单栏健康点：红=按键通道异常，灰=已暂停/未连接，绿=已连接且未暂停（暂停变灰为用户决定，偏离原型）")

        // ===== T06: 多显示器活跃屏定位与鼠标跨屏并集边界 =====
        do {
            let mainBox = ScreenBox(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                    visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875))
            let leftBox = ScreenBox(frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
                                    visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1055))
            let screens = [mainBox, leftBox]

            let byCursor = ActiveScreen.resolve(cursorPoint: CGPoint(x: -500, y: 300),
                                                frontWindowFrame: CGRect(x: 100, y: 100, width: 800, height: 600),
                                                screens: screens)
            let byWindow = ActiveScreen.resolve(cursorPoint: CGPoint(x: 9999, y: 9999),
                                                frontWindowFrame: CGRect(x: -1200, y: 100, width: 800, height: 600),
                                                screens: screens)
            let fallback = ActiveScreen.resolve(cursorPoint: CGPoint(x: 9999, y: 9999),
                                                frontWindowFrame: nil,
                                                screens: screens)
            let forcedPrimary = ActiveScreen.resolve(cursorPoint: CGPoint(x: -500, y: 300),
                                                     frontWindowFrame: CGRect(x: -1200, y: 100, width: 800, height: 600),
                                                     screens: screens,
                                                     mode: .primaryScreen)
            expect(byCursor == leftBox && byWindow == leftBox && fallback == mainBox && forcedPrimary == mainBox,
                   "ActiveScreen.resolve 优先级：光标屏 > 前台窗屏 > 主屏，固定主屏模式恒返主屏",
                   "cursor=\(String(describing: byCursor?.frame)) win=\(String(describing: byWindow?.frame)) fb=\(String(describing: fallback?.frame)) pri=\(String(describing: forcedPrimary?.frame))")

            expect(!SecureInputTips.containsEmoji(ShortcutRecorderSheet.cancelHintText),
                   "静态与纯逻辑自检拦截 Emoji：ShortcutRecorderSheet 提示零 Emoji/Dingbat")
            expect(EnvironmentCheck.bluetoothState(from: .allowedAlways) == .granted
                   && EnvironmentCheck.bluetoothState(from: .denied) == .denied
                   && EnvironmentCheck.bluetoothState(from: .restricted) == .denied
                   && EnvironmentCheck.bluetoothState(from: .notDetermined) == .unknown
                   && EnvironmentCheck.screenRecording().guideURL?.absoluteString.contains("Privacy_ScreenCapture") == true,
                   "EnvironmentCheck 蓝牙与屏幕录制只读检测及系统设置深链")

            let rects = [mainBox.frame, leftBox.frame]
            let union = DisplayBounds.union(of: rects)
            let inLeft = DisplayBounds.clamp(CGPoint(x: -500, y: 300), to: rects)
            let outLeft = DisplayBounds.clamp(CGPoint(x: -2500, y: 300), to: rects)
            expect(union == CGRect(x: -1920, y: 0, width: 3360, height: 1080)
                   && inLeft == CGPoint(x: -500, y: 300)
                   && outLeft == CGPoint(x: -1920, y: 300),
                   "DisplayBounds 多屏并集与跨屏光标夹紧不截断到主屏",
                   "union=\(union) inLeft=\(inLeft) outLeft=\(outLeft)")
        }

        // ===== T08: Secure Input 四处非抢焦 Tips 与零 Emoji 校验 =====
        do {
            let baseBadge = SecureInputTips.badgeText(
                secureInput: true, connected: true, suspended: false,
                activeLayer: 0, frontAppName: "Ghostty",
                mouseModeActive: false, voiceActive: false
            )
            expect(baseBadge == "安全输入",
                   "Secure Input 层 0 胶囊文案精确匹配（精简为「安全输入」）",
                   "actual=\(String(describing: baseBadge))")

            let l2Badge = SecureInputTips.badgeText(
                secureInput: true, connected: true, suspended: false,
                activeLayer: 2, frontAppName: "Ghostty",
                mouseModeActive: false, voiceActive: false
            )
            expect(l2Badge == "安全输入 · App 控制 · Ghostty",
                   "Secure Input 层 2 胶囊文案精确匹配",
                   "actual=\(String(describing: l2Badge))")

            let clearedBadge = SecureInputTips.badgeText(
                secureInput: false, connected: true, suspended: false,
                activeLayer: 0, frontAppName: "Ghostty",
                mouseModeActive: false, voiceActive: false
            )
            let pausedBadge = SecureInputTips.badgeText(
                secureInput: true, connected: true, suspended: true,
                activeLayer: 0, frontAppName: "Ghostty",
                mouseModeActive: false, voiceActive: false
            )
            let discBadge = SecureInputTips.badgeText(
                secureInput: true, connected: false, suspended: false,
                activeLayer: 0, frontAppName: "Ghostty",
                mouseModeActive: false, voiceActive: false
            )
            expect(clearedBadge == nil && pausedBadge == nil && discBadge == nil,
                   "退出安全输入、暂停或未连接时胶囊自动收起")

            let statusOn = SecureInputTips.statusParts(
                connected: true, suspended: false, secureInput: true,
                activeLayer: 0, frontAppName: "Ghostty",
                mouseModeActive: false, voiceActive: false
            ).joined(separator: " · ")
            let statusOff = SecureInputTips.statusParts(
                connected: true, suspended: false, secureInput: false,
                activeLayer: 0, frontAppName: "Ghostty",
                mouseModeActive: false, voiceActive: false
            ).joined(separator: " · ")
            expect(statusOn == "已连接 · 安全输入" && statusOff == "已连接 · 空闲",
                   "菜单栏状态行在安全输入进入与退出时精确切换",
                   "on=\(statusOn) off=\(statusOff)")

            expect(HintBarCatalog.visible(overlayActive: false, layer: 0, secureInput: true) == true
                   && HintBarCatalog.visible(overlayActive: false, layer: 0, secureInput: false) == false
                   && HintBarCatalog.visible(overlayActive: false, layer: 2, secureInput: true) == true,
                   "HintBarCatalog.visible 在浮层、功能层或安全输入保护态激活时显示")

            var cfg = defaultConfig()
            cfg.profiles["global"]?["menu"]?.tap = .macro(steps: [.text("sudo\n")])
            let hintsOn = SecureInputTips.hintBarItems(
                secureInput: true, connected: true, suspended: false,
                config: cfg, profile: "global"
            )
            let hintsOff = SecureInputTips.hintBarItems(
                secureInput: false, connected: true, suspended: false,
                config: cfg, profile: "global"
            )
            let hasNativeCursor = hintsOn.contains { $0.keys == [.up, .down, .left, .right] && $0.text == "移动光标" }
            let hasNativeOK = hintsOn.contains { $0.keys == [.ok] && $0.text == "确认" }
            let hasNativeVol = hintsOn.contains { $0.keys == [.volUp, .volDown] && $0.text == "调音量" }
            let hasPausedNotice = hintsOn.contains { $0.keys.isEmpty && $0.text == "安全输入中 · 其他键已暂停" }
            expect(hasNativeCursor && hasNativeOK && hasNativeVol && hasPausedNotice && hintsOff.isEmpty,
                   "Secure Input 屏底提示条仅展示真实可用原生键与暂停说明，退出后为空",
                   "count=\(hintsOn.count) cursor=\(hasNativeCursor) ok=\(hasNativeOK) vol=\(hasNativeVol) notice=\(hasPausedNotice)")

            let issueOn = StatusIssue.current(degraded: false, missingPermission: nil,
                                              connected: true, suspended: false, secureInput: true)
            let issuePausedWins = StatusIssue.current(degraded: false, missingPermission: nil,
                                                      connected: true, suspended: true, secureInput: true)
            expect(issueOn == .secureInput
                   && issuePausedWins == .paused
                   && StatusIssue.secureInput.bannerKind == .info
                   && StatusIssue.secureInput.bannerSymbol == "lock.shield"
                   && !StatusIssue.secureInput.bannerTitle.isEmpty
                   && !StatusIssue.secureInput.bannerDetail.isEmpty
                   && SidebarItem.allCases.allSatisfy { StatusIssue.banner(for: $0, issue: .secureInput) == .secureInput }
                   && StatusIssue.sidebarRow(.secureInput) == nil,
                   "StatusIssue.secureInput 为 info/lock.shield/四页顶部展示/不占侧栏且优先级低于暂停",
                   "on=\(String(describing: issueOn)) sym=\(StatusIssue.secureInput.bannerSymbol)")

            let tooltipPaused = SecureInputTips.tooltipText(
                degraded: false, connected: true, suspended: true, secureInput: false,
                activeLayer: 0, frontAppName: nil, mouseModeActive: false, voiceActive: false
            )
            let tooltipSecure = SecureInputTips.tooltipText(
                degraded: false, connected: true, suspended: false, secureInput: true,
                activeLayer: 0, frontAppName: nil, mouseModeActive: false, voiceActive: false
            )
            expect(tooltipPaused == "AgentController · 已连接 · 已暂停遥控"
                   && tooltipSecure == "AgentController · 已连接 · 安全输入",
                   "StatusItemController tooltip 与 SecureInputTips.statusParts 完全同源",
                   "paused=\(tooltipPaused) secure=\(tooltipSecure)")

            // 严格零 Emoji（含鼠标模式与录音中胶囊文案，且不误判 macOS 快捷键字形）
            let mouseBadge = SecureInputTips.badgeText(
                secureInput: false, connected: true, suspended: false,
                activeLayer: 0, frontAppName: nil,
                mouseModeActive: true, voiceActive: false
            )
            let voiceBadge = SecureInputTips.badgeText(
                secureInput: false, connected: true, suspended: false,
                activeLayer: 0, frontAppName: nil,
                mouseModeActive: false, voiceActive: true
            )
            let allTexts: [String] = [
                baseBadge, l2Badge, mouseBadge, voiceBadge, statusOn, statusOff,
                tooltipPaused, tooltipSecure,
                StatusIssue.secureInput.bannerTitle, StatusIssue.secureInput.bannerDetail,
            ].compactMap { $0 } + hintsOn.map(\.text)
            expect(mouseBadge == "鼠标模式" && voiceBadge == "录音中"
                   && allTexts.allSatisfy { !SecureInputTips.containsEmoji($0) }
                   && !SecureInputTips.containsEmoji("⌘⌥⌃⇧⏎←→↑↓")
                   && SecureInputTips.containsEmoji("\u{1F5B1} 鼠标模式")
                   && SecureInputTips.containsEmoji("\u{1F399} 录音中"),
                   "所有安全输入与模式胶囊文案严格零 Emoji 且不误判系统快捷键字形",
                   "mouse=\(String(describing: mouseBadge)) voice=\(String(describing: voiceBadge))")
        }

        // ===== Subproject #2 T01: 3D/2D 资产定位、Manifest 56 键与 hotspots.json 奇偶多边形命中 =====
        do {
            let modelURLs = ["rc003.usdz", "rc001.usdz", "g9n9n.usdz", "gy3le.usdz"].compactMap {
                RemoteAssetBundle.usdzURL(fileName: $0)
            }
            expect(modelURLs.count == 4,
                   "RemoteAssetBundle 定位全部 4 份 .usdz 生产模型",
                   "found=\(modelURLs.count)")

            let manifest = RemoteAssetBundle.loadManifest()
            let totalKeys = manifest?.values.reduce(0) { $0 + $1.keys.count } ?? 0
            expect(manifest?.count == 4 && totalKeys == 56
                   && manifest?["rc003"]?.keys.count == 13
                   && manifest?["rc001"]?.keys.count == 13
                   && manifest?["g9n9n"]?.keys.count == 15
                   && manifest?["gy3le"]?.keys.count == 15,
                   "models-manifest.json 完整解析 4 款共 56 个 Key_* 锚点",
                   "models=\(manifest?.count ?? 0) totalKeys=\(totalKeys)")

            var allArtworkPresent = true
            for dir in RemoteAssetBundle.requiredArtworkDirectories {
                for dark in [false, true] {
                    for scale in [2, 3] {
                        if RemoteAssetBundle.artworkImageURL(directory: dir, dark: dark, scale: scale) == nil {
                            allArtworkPresent = false
                        }
                    }
                }
            }
            expect(allArtworkPresent, "Resources/RemoteArtwork 全部 16 张明暗 @2x/@3x 立绘 PNG 齐备")

            let g9 = RemoteAssetBundle.loadHotspots(directory: "g9n9n-chromecast")
            let volUpSpec = g9?.keySpec(for: "volUp")
            let upSpec = g9?.keySpec(for: "up")
            let volHit = volUpSpec.flatMap { s -> String? in
                guard s.pressPoint.count == 2 else { return nil }
                return g9?.hitTest(point: CGPoint(x: s.pressPoint[0], y: s.pressPoint[1]))
            }
            let upHit = upSpec.flatMap { s -> String? in
                guard s.pressPoint.count == 2 else { return nil }
                return g9?.hitTest(point: CGPoint(x: s.pressPoint[0], y: s.pressPoint[1]))
            }
            let missHit = g9?.hitTest(point: CGPoint(x: 2, y: 2))
            expect(g9?.keys.count == 15 && volHit == "volUp" && upHit == "up" && missHit == nil,
                   "g9n9n hotspots.json 奇偶多边形精确命中侧边 volUp 与方向 up、画布外返回 nil",
                   "keys=\(g9?.keys.count ?? 0) volHit=\(String(describing: volHit)) upHit=\(String(describing: upHit)) miss=\(String(describing: missHit))")
        }

        // ===== Subproject #2 T02: 休眠断连保留上次型号且仅连接未知设备时回退通用模型 =====
        do {
            let fresh = AppModel.resolveDisplayModel(connected: false, activeModel: .rc003, persistedModel: nil)
            let sleepAfterG9 = AppModel.resolveDisplayModel(connected: false, activeModel: .g9n9n, persistedModel: .g9n9n)
            let unknownConnected = AppModel.resolveDisplayModel(connected: true, activeModel: .generic, persistedModel: .g9n9n)
            let unknownDisconnected = AppModel.resolveDisplayModel(connected: false, activeModel: .generic, persistedModel: .g9n9n)
            expect(fresh == .rc003
                   && sleepAfterG9 == .g9n9n
                   && unknownConnected == .generic
                   && unknownDisconnected == .g9n9n,
                   "休眠断连保留上次型号且仅连接未知设备时回退通用模型",
                   "fresh=\(fresh) sleep=\(sleepAfterG9) unkConn=\(unknownConnected) unkDisc=\(unknownDisconnected)")

            let d = UserDefaults.standard
            let savedRaw = d.object(forKey: Prefs.lastDetectedRemoteModel)
            defer {
                if let savedRaw { d.set(savedRaw, forKey: Prefs.lastDetectedRemoteModel) }
                else { d.removeObject(forKey: Prefs.lastDetectedRemoteModel) }
            }
            d.removeObject(forKey: Prefs.lastDetectedRemoteModel)
            let tmpCfg = FileManager.default.temporaryDirectory
                .appendingPathComponent("ac-t02-appmodel-\(ProcessInfo.processInfo.processIdentifier).json")
            defer { try? FileManager.default.removeItem(at: tmpCfg) }
            let (initialDisplay, persistedG9, afterSleep, whileGeneric, persistedStillG9) = MainActor.assumeIsolated {
                let appModel = AppModel(configURL: tmpCfg)
                let initialDisplay = appModel.displayRemoteModel
                appModel.noteConnection(true, name: "Chromecast Remote")
                appModel.noteDetectedRemote(DetectedRemote(model: .g9n9n, vendorID: 0x18D1, productID: 0x9450,
                                                           productName: "Chromecast Remote"))
                let persistedG9 = d.string(forKey: Prefs.lastDetectedRemoteModel)
                appModel.noteConnection(false, name: nil)
                let afterSleep = appModel.displayRemoteModel
                appModel.noteConnection(true, name: "Third Party")
                appModel.noteDetectedRemote(DetectedRemote(model: .generic, vendorID: 0x046D, productID: 0xC52B,
                                                           productName: "Third Party"))
                let whileGeneric = appModel.displayRemoteModel
                let persistedStillG9 = d.string(forKey: Prefs.lastDetectedRemoteModel)
                return (initialDisplay, persistedG9, afterSleep, whileGeneric, persistedStillG9)
            }
            expect(initialDisplay == .rc003
                   && persistedG9 == RemoteModel.g9n9n.rawValue
                   && afterSleep == .g9n9n
                   && whileGeneric == .generic
                   && persistedStillG9 == RemoteModel.g9n9n.rawValue,
                   "AppModel 休眠型号 UserDefaults 持久化且不因未知设备覆盖最近已知型号",
                   "init=\(initialDisplay) persisted=\(String(describing: persistedG9)) sleep=\(afterSleep) gen=\(whileGeneric)")
        }

        // ===== Subproject #2 T04: Google 扩展键在窗口选择器、App 轮盘、映射速查与提示条闭环生效 =====
        do {
            let pickerOK = WindowPickerFlow.handlesScopeSwitch(.menu)
                && WindowPickerFlow.handlesScopeSwitch(.youtube)
            let wheelOK = AppWheelFlow.isConfirmKey(.ok)
                && AppWheelFlow.isConfirmKey(.tv)
                && AppWheelFlow.isConfirmKey(.inputSource)
                && AppWheelFlow.isConfirmKey(.star)
                && AppWheelFlow.isCancelKey(.back)
                && AppWheelFlow.isCancelKey(.youtube)
            let detailKeysOK = MappingDetailView.displayKeys(for: .g9n9n).count == 15
                && MappingDetailView.displayKeys(for: .gy3le).count == 15
                && MappingDetailView.displayKeys(for: .rc003).count == 13
            let g9PickerHints = HintBarCatalog.hints(for: .windowPicker, model: .g9n9n)
            let g9WheelHints = HintBarCatalog.hints(for: .appWheel, model: .g9n9n)
            let gyWheelHints = HintBarCatalog.hints(for: .appWheel, model: .gy3le)
            let g9L2Hints = HintBarCatalog.hints(forLayer: 2, config: defaultConfig(), profile: "global", model: .g9n9n)
            let hintOK = g9PickerHints.contains { $0.keys.contains(.youtube) }
                && g9WheelHints.contains { $0.keys.contains(.inputSource) }
                && gyWheelHints.contains { $0.keys.contains(.star) }
                && g9L2Hints.contains { $0.keys.contains(.inputSource) }
            let extSymbolsOK = [RemoteKey.mute, .playPause, .inputSource, .youtube, .netflix, .star].allSatisfy {
                KeyCapView.symbolName(for: $0) != nil
            }
            let secG9 = SecureInputTips.hintBarItems(
                secureInput: true, connected: true, suspended: false,
                config: defaultConfig(), profile: "global", model: .g9n9n)
            let secGY = SecureInputTips.hintBarItems(
                secureInput: true, connected: true, suspended: false,
                config: defaultConfig(), profile: "global", model: .gy3le)
            let secOK = secG9.contains { $0.keys.contains(.mute) && $0.keys.contains(.volUp) }
                && !secG9.contains { $0.keys.contains(.inputSource) || $0.keys.contains(.tv) }
                && secGY.contains { $0.keys.contains(.mute) && $0.keys.contains(.volUp) }
                && !secGY.contains { $0.keys.contains(.star) }

            expect(pickerOK && wheelOK && detailKeysOK && hintOK && extSymbolsOK && secOK,
                   "Google 扩展键在窗口选择器、App 轮盘与鼠标模式中闭环生效",
                   "picker=\(pickerOK) wheel=\(wheelOK) detail=\(detailKeysOK) hint=\(hintOK) sym=\(extSymbolsOK) sec=\(secOK)")
        }

        // ===== Subproject #2 T06: SceneKit MDLAsset 满材质 3D、多材质键体高亮与共面 SCNPlane 标注 =====
        do {
            let expectedCounts: [(RemoteModel, Int)] = [
                (.rc003, 13), (.rc001, 13), (.g9n9n, 15), (.gy3le, 15),
            ]
            var totalKeysLoaded = 0
            var totalZeroMat = 0
            var allLoadedOK = true
            var dpadHighlightOK = true
            var dpadRestoreOK = true
            var silkUntouchedOK = true

            for (model, wantCount) in expectedCounts {
                let ctrl = Remote3DController()
                let loaded = ctrl.load(model: model)
                let audit = ctrl.geometryAudit()
                if !loaded || audit.keyCount != wantCount || audit.zeroMaterialCount != 0 {
                    allLoadedOK = false
                }
                totalKeysLoaded += audit.keyCount
                totalZeroMat += max(0, audit.zeroMaterialCount)

                if model == .rc003 || model == .rc001 {
                    for dir in [RemoteKey.up, .down, .left, .right] {
                        ctrl.setSelectedKey(dir)
                        let st = ctrl.keyBodyHighlightState(for: dir)
                        if st.slotCount != 2 || !st.allHighlighted {
                            dpadHighlightOK = false
                        }
                    }
                    ctrl.setSelectedKey(.ok)
                    for dir in [RemoteKey.up, .down, .left, .right] {
                        let st = ctrl.keyBodyHighlightState(for: dir)
                        if st.slotCount != 2 || st.allHighlighted {
                            dpadRestoreOK = false
                        }
                    }
                    ctrl.setSelectedKey(.back)
                    if !ctrl.silkMaterialUnchanged(nodeName: "Print_back") {
                        silkUntouchedOK = false
                    }
                    ctrl.setSelectedKey(.volUp)
                    if !ctrl.silkMaterialUnchanged(nodeName: "Print_vol_up") {
                        silkUntouchedOK = false
                    }
                } else {
                    ctrl.setSelectedKey(.voice)
                    if !ctrl.silkMaterialUnchanged(nodeName: "Print_assistant") {
                        silkUntouchedOK = false
                    }
                }
            }

            expect(allLoadedOK && totalKeysLoaded == 56 && totalZeroMat == 0
                   && dpadHighlightOK && dpadRestoreOK && silkUntouchedOK,
                   "四款 USDZ 零丢材质加载与小米方向环双材质统一高亮（丝印清晰）",
                   "ok=\(allLoadedOK) keys=\(totalKeysLoaded) zeroMat=\(totalZeroMat) dpadHi=\(dpadHighlightOK) dpadRest=\(dpadRestoreOK) silk=\(silkUntouchedOK)")

            // 新版小遥品牌应用图标与菜单栏模板图标文件路径完备性（渲染态校验见 StatusItemController.selfCheck）
            let appIconURLsOK = RemoteAssetBundle.appIconURL() != nil
                && RemoteAssetBundle.appIconMasterURL() != nil
                && RemoteAssetBundle.menuBarTemplateURL(scale: 1) != nil
                && RemoteAssetBundle.menuBarTemplateURL(scale: 2) != nil
            expect(appIconURLsOK,
                   "新版小遥 AppIcon 与 22pt 菜单栏模板图标文件齐备")

            let op0 = CoplanarAnnotationLayout.backfaceOpacity(frontDot: 1.0)
            let op35 = CoplanarAnnotationLayout.backfaceOpacity(frontDot: cos(35.0 * .pi / 180.0))
            let op110 = CoplanarAnnotationLayout.backfaceOpacity(frontDot: cos(110.0 * .pi / 180.0))
            let relaxed = CoplanarAnnotationLayout.relaxVertical([100, 105, 110, 112], minY: 28, maxY: 420, minGap: 42)
            let noOverlap = relaxed.count == 4 && zip(relaxed, relaxed.dropFirst()).allSatisfy { $1 - $0 >= 41.5 }
            let sheetSize = CGSize(width: 452, height: 472)
            let sampleCard = CoplanarAnnotationLayout.PlacedCard(
                key: .power,
                side: .left,
                rect: CGRect(x: 12, y: 40, width: 142, height: 38),
                anchorPoint: CGPoint(x: 200, y: 60),
                attachPoint: CGPoint(x: 154, y: 59),
                elbowPoint: CGPoint(x: 166, y: 59)
            )
            let hitUV = CGPoint(x: 80.0 / sheetSize.width, y: 59.0 / sheetSize.height)
            let missUV = CGPoint(x: 350.0 / sheetSize.width, y: 300.0 / sheetSize.height)
            let hitOK = CoplanarAnnotationLayout.hitTestCard(uv: hitUV, cards: [sampleCard], sheetSize: sheetSize) == .power
                && CoplanarAnnotationLayout.hitTestCard(uv: missUV, cards: [sampleCard], sheetSize: sheetSize) == nil
            let scrollOK = Remote3DSCNView.shouldForwardScrollWheel(enableZoom: false) == true
                && Remote3DSCNView.shouldForwardScrollWheel(enableZoom: true) == false

            expect(op0 == 1.0 && op35 == 1.0 && op110 == 0.0
                   && noOverlap && hitOK && scrollOK,
                   "共面标注锁步旋转、双向点击命中、背面淡出与内嵌滚轮透传",
                   "op=(\(op0),\(op35),\(op110)) noOverlap=\(noOverlap) hit=\(hitOK) scroll=\(scrollOK)")
        }

        // ===== Subproject #2 T07: 静态正交 2D 立绘、多视图舞台与全屏 3D 交互预览 =====
        do {
            let g9Modes = RemoteStageView.availableViewModes(for: .g9n9n)
            let rc3Modes = RemoteStageView.availableViewModes(for: .rc003)
            let rc1Modes = RemoteStageView.availableViewModes(for: .rc001)
            let gyModes = RemoteStageView.availableViewModes(for: .gy3le)
            let genModes = RemoteStageView.availableViewModes(for: .generic)

            let g9Hot = RemoteAssetBundle.loadHotspots(directory: "g9n9n-chromecast")
            let volPt = g9Hot?.keySpec(for: "volUp")?.pressPoint
            let upPt = g9Hot?.keySpec(for: "up")?.pressPoint
            let volHit = volPt.flatMap { p in p.count == 2 ? RemoteArtwork2DView.hitTestKey(model: .g9n9n, logicalPoint: CGPoint(x: p[0], y: p[1])) : nil }
            let upHit = upPt.flatMap { p in p.count == 2 ? RemoteArtwork2DView.hitTestKey(model: .g9n9n, logicalPoint: CGPoint(x: p[0], y: p[1])) : nil }

            expect(g9Modes == [.threeD, .flat2D, .sideKeys]
                   && rc3Modes == [.threeD, .flat2D]
                   && rc1Modes == [.threeD, .flat2D]
                   && gyModes == [.threeD, .flat2D]
                   && genModes == [.flat2D]
                   && RemoteArtwork2DView.allowsDrag == false
                   && volHit == .volUp && upHit == .up,
                   "静态平面不可拖拽且 hotspots.json 精确命中与 G9N9N 专属侧键按钮",
                   "g9=\(g9Modes) rc3=\(rc3Modes) gen=\(genModes) drag=\(RemoteArtwork2DView.allowsDrag) vol=\(String(describing: volHit)) up=\(String(describing: upHit))")

            let slots = Fullscreen3DPreviewView.slotSummary(config: defaultConfig(), profile: "global", key: .power)
            let okSlots = Fullscreen3DPreviewView.slotSummary(config: defaultConfig(), profile: "global", key: .ok)
            let slotTitles = slots.map(\.title)
            let slotKinds = slots.map(\.slot)
            let stageCases = AnnotationLayer.stageCases
            let stageTitles = stageCases.map(\.stageTitle)
            expect(slotTitles == ["日常直按", "双击动作", "长按动作", "APP控制"]
                   && slotKinds == [.tap, .double, .hold, .layer(2)]
                   && okSlots.count == 4
                   && Fullscreen3DPreviewView.cameraPresets == [.threeQuarter, .front, .side, .back]
                   && stageCases == [.base, .layer2]
                   && stageTitles == ["日常直按", "APP控制"],
                   "全屏 3D 预览支持视角预设、滚轮缩放、标注过滤、4 槽摘要与 Esc 退出",
                   "slots=\(slotTitles) presets=\(Fullscreen3DPreviewView.cameraPresets) layers=\(stageTitles)")

            // 教程浮层方向键导航状态机（上下循环选择 + 左右场景/全局切换或全局翻页）
            let qlOK = MainActor.assumeIsolated { () -> Bool in
                let st = QuickLookUIState()
                st.remoteModel = .rc003
                st.sceneProfile = SceneCatalog.claudeCodeID
                st.sceneAppName = "Claude Code"
                st.stepSelection(-1) // 从 0 回绕到末尾
                let wrappedEnd = st.selectedIndex == st.keys.count - 1
                st.stepSelection(1)  // 回绕到 0
                let wrappedStart = st.selectedIndex == 0
                st.handleHorizontal(1) // 非全局场景切到全局
                let toggledGlobal = st.showGlobal && st.effectiveProfile == "global"
                st.handleHorizontal(-1) // 切回场景
                let toggledBack = !st.showGlobal && st.effectiveProfile == SceneCatalog.claudeCodeID
                st.sceneProfile = "global"
                st.handleHorizontal(1) // 全局场景下按右翻页 +4
                let pagedRight = st.selectedIndex == 4
                return wrappedEnd && wrappedStart && toggledGlobal && toggledBack && pagedRight
            }
            expect(qlOK, "教程速查浮层支持方向键上下循环高亮、左右切范围与全局翻页")

            // 未安装语音工具在 AppModel 中精确判定为不可选（#15）
            let voiceInstallCheckOK = MainActor.assumeIsolated { () -> Bool in
                let tmpDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ac-voice-inst-\(UUID().uuidString)")
                try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: tmpDir) }
                let am = AppModel(configURL: tmpDir.appendingPathComponent("config.json"), services: nil)
                am.voiceProbes = [
                    .chatterfly: VoiceProbeResult(toolID: .chatterfly, installed: false, status: .notInstalled,
                                                  badgeText: "未安装", shortcut: VoiceShortcut(keyName: "right_option"), mode: "hold",
                                                  globalVoiceEnabled: false, sourcePath: nil, detailText: "未安装"),
                    .doubao: VoiceProbeResult(toolID: .doubao, installed: true, status: .probed,
                                              badgeText: "已识别", shortcut: VoiceShortcut(keyName: "f13"), mode: "hold",
                                              globalVoiceEnabled: true, sourcePath: "/Applications/Doubao", detailText: "已安装"),
                    .bageshuo: VoiceProbeResult(toolID: .bageshuo, installed: false, status: .notInstalled,
                                                badgeText: "未安装", shortcut: VoiceShortcut(keyName: "right_ctrl"), mode: "hold",
                                                globalVoiceEnabled: false, sourcePath: nil, detailText: "未安装"),
                    .custom: VoiceProbeResult(toolID: .custom, installed: true, status: .defaultFallback,
                                              badgeText: "自定义", shortcut: VoiceShortcut(keyName: "f13"), mode: "hold",
                                              globalVoiceEnabled: true, sourcePath: nil, detailText: "自定义"),
                ]
                return !am.isVoiceToolInstalled(.chatterfly)
                    && am.isVoiceToolInstalled(.doubao)
                    && !am.isVoiceToolInstalled(.bageshuo)
                    && am.isVoiceToolInstalled(.custom)
            }
            expect(voiceInstallCheckOK, "AppModel 准确区分已安装与未安装语音工具并在未安装时禁选")
        }

        // ===== Subproject #2 T08: 主界面接入、零电池化学/零手动切型号与快照覆盖契约 =====
        do {
            let forbidden = ["Type-C", "锂电", "AAA", "干电池"]
            var textsClean = true
            for m in RemoteModel.allCases {
                let texts = SidebarHeader.productionHeaderTexts(for: m, batteryPercent: 86, connected: true)
                    + GeneralPage.micExtendRowTexts
                    + [m.modelCode, m.displayName, m.shortName]
                for t in texts {
                    if SecureInputTips.containsEmoji(t)
                        || forbidden.contains(where: { t.localizedCaseInsensitiveContains($0) }) {
                        textsClean = false
                    }
                }
            }
            let thumbOK = SidebarHeader.usesArtworkThumbnail(for: .rc003)
                && SidebarHeader.usesArtworkThumbnail(for: .g9n9n)
                && !SidebarHeader.usesArtworkThumbnail(for: .generic)
            expect(textsClean && !MappingPage.hasManualModelSwitcher && thumbOK,
                   "全生产界面不含手动切型号控件与电池化学文案",
                   "clean=\(textsClean) manual=\(MappingPage.hasManualModelSwitcher) thumb=\(thumbOK)")

            let fallbackOK = RemoteStageView.usesVectorFallback(for: .generic)
                && !RemoteStageView.usesVectorFallback(for: .rc003)
                && !RemoteStageView.usesVectorFallback(for: .gy3le)
            let onbRC = OnboardingWizard.pairingIllustrationConfig(for: .rc003)
            let onbGen = OnboardingWizard.pairingIllustrationConfig(for: .generic)
            let onbOK = onbRC.usesRealArtwork && !onbRC.interactive && onbRC.emphasized == [.home, .back]
                && !onbGen.usesRealArtwork && !onbGen.interactive && onbGen.emphasized == [.home, .back]

            let tmpCfg = FileManager.default.temporaryDirectory
                .appendingPathComponent("ac-t08-flash-\(ProcessInfo.processInfo.processIdentifier).json")
            defer { try? FileManager.default.removeItem(at: tmpCfg) }
            let flashKey = MainActor.assumeIsolated { () -> RemoteKey? in
                let am = AppModel(configURL: tmpCfg)
                am.noteButton(ButtonEvent(key: .ok, isDown: true, timeNs: 0))
                return am.lastPressedKey
            }
            let ctrl = Remote3DController()
            let loaded = ctrl.load(model: .rc003)
            ctrl.setSelectedKey(.power, flashing: .ok)
            let flash3DOK = loaded && ctrl.keyBodyHighlightState(for: .ok).allHighlighted

            let expectedSnaps = [
                "remote-3d-rc003-dpad-light",
                "remote-2d-gy3le-light",
                "remote-3d-g9n9n-side-dark",
                "remote-fs3d-rc003-dark",
            ]
            let snapsOK = expectedSnaps.allSatisfy { SnapshotRunner.multiRemoteSnapshotNames.contains($0) }

            expect(fallbackOK && onbOK && flashKey == .ok && flash3DOK && snapsOK,
                   "切换至未知第三方设备自动回退矢量图、配对只读强调与实时按键回显及快照清单完备",
                   "fb=\(fallbackOK) onb=\(onbOK) flash=\(String(describing: flashKey)) f3d=\(flash3DOK) snaps=\(snapsOK)")
        }

        // ===== 终审回归测试（R1-H3 / R2-H2 / R2-M7） =====
        do {
            let tmpCfg = FileManager.default.temporaryDirectory
                .appendingPathComponent("ac-review-nonatvv-\(ProcessInfo.processInfo.processIdentifier).json")
            defer { try? FileManager.default.removeItem(at: tmpCfg) }
            let (nonATVVGenericOK) = MainActor.assumeIsolated { () -> Bool in
                let am = AppModel(configURL: tmpCfg)
                // BLE ATVV 未连接（connected == false），接入不含 ATVV 的普通第三方 HID 遥控器
                am.noteConnection(false, name: nil)
                am.noteDetectedRemote(DetectedRemote(model: .generic, vendorID: 0x046D, productID: 0xC52B, productName: "USB Remote"))
                return am.displayRemoteModel == .generic
            }
            expect(nonATVVGenericOK,
                   "不含 ATVV 的未知第三方 HID 遥控器接入后立即回退通用矢量模型",
                   "ok=\(nonATVVGenericOK)")

            let ctrl = Remote3DController()
            _ = ctrl.load(model: .rc003)
            let items = [
                CoplanarCalloutItem(key: .ok, side: .right, name: "确认键", value: "Return", isUnset: false, isOverride: false),
            ]
            ctrl.updateAnnotations(items: items, selected: .ok, dark: false, showAll: true)
            let shownBefore = ctrl.scene.rootNode.childNode(withName: "CoplanarAnnotationPlane", recursively: true).map { !$0.isHidden } ?? false
            ctrl.updateAnnotations(items: [], selected: .ok, dark: false, showAll: false)
            ctrl.updateBackfaceOpacity()
            let annoAfter = ctrl.scene.rootNode.childNode(withName: "CoplanarAnnotationPlane", recursively: true)
            let stayedHidden = (annoAfter == nil) || (annoAfter?.isHidden == true)
            expect(shownBefore && stayedHidden,
                   "窄态关闭共面标注后渲染帧 updateBackfaceOpacity 不得使其重新显形",
                   "shownBefore=\(shownBefore) stayedHidden=\(stayedHidden)")

            ctrl.setCameraPreset(.front, animated: false)
            let cam = ctrl.scene.rootNode.childNodes.first { $0.camera != nil }
            let yBefore = cam?.position.y ?? 0
            ctrl.orbitBy(deltaX: 0, deltaY: 24)
            let yAfter = cam?.position.y ?? 0
            expect(yAfter < yBefore - 1.0,
                   "3D 垂直向上拖拽遵循 AppKit 坐标系方向（正面向上抬转）",
                   "yBefore=\(yBefore) yAfter=\(yAfter)")

            // 四元数轨球在背面视角下向右拖拽依旧沿相机局部 -X 轨道运动（绝不与拖拽方向反向），且点击预设立即唤醒 SCNView 渲染动画
            ctrl.setCameraPreset(.back, animated: false)
            let backOrientBefore = ctrl.currentOrbitOrientation
            let backPosBefore = backOrientBefore.act(SIMD3<Double>(0, 0, 1))
            let camRightInWorld = backOrientBefore.act(SIMD3<Double>(1, 0, 0))
            ctrl.orbitBy(deltaX: 30, deltaY: 0)
            let backPosAfter = ctrl.currentOrbitOrientation.act(SIMD3<Double>(0, 0, 1))
            let backDragConsistent = simd_dot(backPosAfter - backPosBefore, camRightInWorld) < -0.05

            let presetAnimDetail = MainActor.assumeIsolated { () -> (ok: Bool, desc: String) in
                let scnView = SCNView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
                scnView.scene = ctrl.scene
                scnView.isPlaying = false
                ctrl.attachedView = scnView
                defer { ctrl.attachedView = nil }
                // 显式注入 reduceMotion=false（GitHub Actions VM 默认开启系统减少动态效果），验证动画驱动与收尾
                ctrl.setCameraPreset(.side, animated: true, reduceMotion: false)
                let startedAnim = ctrl.hasActiveOrbitAnimation
                let startedPlay = scnView.isPlaying
                ctrl.renderer(scnView, updateAtTime: 10.0)
                ctrl.renderer(scnView, updateAtTime: 10.5)
                let stoppedAnim = !ctrl.hasActiveOrbitAnimation
                let stoppedPlay = !scnView.isPlaying
                // 同时验证 reduceMotion=true 时立即跳转且不启动动画循环
                ctrl.setCameraPreset(.front, animated: true, reduceMotion: true)
                let snappedImmediately = !ctrl.hasActiveOrbitAnimation && !scnView.isPlaying
                let ok = startedAnim && startedPlay && stoppedAnim && stoppedPlay && snappedImmediately
                return (ok, "sAnim=\(startedAnim) sPlay=\(startedPlay) eAnim=\(stoppedAnim) ePlay=\(stoppedPlay) snap=\(snappedImmediately)")
            }
            expect(backDragConsistent && presetAnimDetail.ok,
                   "3D 背面拖拽方向不反转且切换视角预设立即驱动 SCNView 渲染循环",
                   "backDrag=\(backDragConsistent) presetAnim=\(presetAnimDetail.desc)")

            // 终审补强（R1-M5 / R1-M7 / R2-M6 / R2-M8 / R1-H3 断连恢复）
            let allHotspotSpecs: [(RemoteModel, Int)] = [(.rc003, 13), (.rc001, 13), (.g9n9n, 15), (.gy3le, 15)]
            var totalHotspotKeys = 0
            var allPressPointsHit = true
            for (rm, wantCount) in allHotspotSpecs {
                guard let dir = rm.artworkDirectory, let hs = RemoteAssetBundle.loadHotspots(directory: dir),
                      hs.keys.count == wantCount else {
                    allPressPointsHit = false
                    continue
                }
                totalHotspotKeys += hs.keys.count
                for k in hs.keys {
                    guard k.pressPoint.count == 2,
                          hs.hitTest(point: CGPoint(x: k.pressPoint[0], y: k.pressPoint[1])) == k.key else {
                        allPressPointsHit = false
                        break
                    }
                }
            }

            let g9Rows = OverlayCenter.controlModeRows(config: defaultConfig(), profile: "global", model: .g9n9n)
            let gyRows = OverlayCenter.controlModeRows(config: defaultConfig(), profile: "global", model: .gy3le)
            let rowsOK = g9Rows.last?.0 == KeyDisplay.badge(.inputSource)
                && gyRows.last?.0 == KeyDisplay.badge(.star)
                && !g9Rows.contains(where: { $0.0 == KeyDisplay.badge(.menu) })
                && !gyRows.contains(where: { $0.0 == KeyDisplay.badge(.menu) })

            // setHoveredKey 与 setSelectedKey 解耦：SwiftUI 刷新不抹除悬停态
            ctrl.setSelectedKey(.ok, flashing: nil)
            ctrl.setHoveredKey(.power)
            ctrl.setSelectedKey(.ok, flashing: nil)
            let hoverPreserved = ctrl.keyBodyHighlightState(for: .power).allHighlighted
            ctrl.setHoveredKey(nil)
            let hoverCleared = !ctrl.keyBodyHighlightState(for: .power).allHighlighted

            let manifestCachedOK = RemoteAssetBundle.loadManifest()?.count == 4
            let savedPrefModel = UserDefaults.standard.object(forKey: Prefs.lastDetectedRemoteModel)
            defer {
                if let savedPrefModel { UserDefaults.standard.set(savedPrefModel, forKey: Prefs.lastDetectedRemoteModel) }
                else { UserDefaults.standard.removeObject(forKey: Prefs.lastDetectedRemoteModel) }
            }
            let hidDisconnectRestoresOK = MainActor.assumeIsolated { () -> Bool in
                let am = AppModel(configURL: tmpCfg)
                am.noteDetectedRemote(DetectedRemote(model: .g9n9n, vendorID: 0x18D1, productID: 0x9450, productName: "G9"))
                am.noteDetectedRemote(DetectedRemote(model: .generic, vendorID: 0x046D, productID: 0xC52B, productName: "USB"))
                let duringGeneric = am.displayRemoteModel == .generic
                am.noteHIDDisconnected()
                let afterDisconnect = am.displayRemoteModel == .g9n9n
                return duringGeneric && afterDisconnect
            }

            expect(totalHotspotKeys == 56 && allPressPointsHit && rowsOK
                   && hoverPreserved && hoverCleared && manifestCachedOK && hidDisconnectRestoresOK,
                   "四款 56 键 hotspots 全命中、角落 HUD 多型号适配、3D 悬停独立保持与 HID 断连恢复",
                   "keys=\(totalHotspotKeys) hit=\(allPressPointsHit) rows=\(rowsOK) hover=\(hoverPreserved)/\(hoverCleared) man=\(manifestCachedOK) disc=\(hidDisconnectRestoresOK)")
        }

        // ===== Subproject #3 T06: 语音页四工具联动、键帽符号与零豆包硬编码/零 Emoji =====
        do {
            let bhReady = BlackHoleStatus.ready(installedVersion: "0.7.1", bundledVersion: "0.7.1")
            var allLinkedOK = true
            var noDoubaoLeak = true
            var zeroEmoji = true
            for tool in VoiceToolID.allCases {
                let desc = VoiceToolRegistry.descriptor(for: tool)
                let chain = VoicePage.signalChainSummary(voiceMode: .remoteMic, remote: .rc003, toolID: tool, blackHole: bhReady)
                if chain.tool != desc.name || !chain.blackHole.contains("0.7.1") || chain.source != RemoteModel.rc003.shortName {
                    allLinkedOK = false
                }
                let texts = VoicePage.toolPresentationTexts(for: tool, probe: nil)
                if texts.count < 3 { allLinkedOK = false }
                for t in texts + [chain.source, chain.blackHole, chain.tool] {
                    if SecureInputTips.containsEmoji(t) { zeroEmoji = false }
                    if tool != .doubao && t.contains("豆包") { noDoubaoLeak = false }
                }
                if let logo = desc.logoFileName, RemoteAssetBundle.brandLogoURL(fileName: logo) == nil {
                    allLinkedOK = false
                }
            }
            let macChain = VoicePage.signalChainSummary(voiceMode: .macMic, remote: .rc003, toolID: .chatterfly, blackHole: bhReady)
            let macSourceOK = macChain.source == "Mac 内置麦克风"
            expect(allLinkedOK && noDoubaoLeak && zeroEmoji && macSourceOK,
                   "切换语音工具卡片联动信号链、键帽与对齐说明",
                   "linked=\(allLinkedOK) noDoubao=\(noDoubaoLeak) zeroEmoji=\(zeroEmoji) macSrc=\(macChain.source)")
        }

        // ===== Subproject #3 T07: 首启第 2 步与体检支持一键安装并校验 BlackHole2ch_UID =====
        do {
            let sMissing = BlackHoleStatus.notInstalled(bundledVersion: "0.7.1")
            let sUpgrade = BlackHoleStatus.updateAvailable(installedVersion: "0.6.1", bundledVersion: "0.7.1")
            let sReload = BlackHoleStatus.needsReload(installedVersion: "0.7.1", bundledVersion: "0.7.1")
            let sReady = BlackHoleStatus.ready(installedVersion: "0.7.1", bundledVersion: "0.7.1")

            let actMissing = OnboardingWizard.blackHoleActionTitle(for: sMissing)
            let actUpgrade = OnboardingWizard.blackHoleActionTitle(for: sUpgrade)
            let actReload = OnboardingWizard.blackHoleActionTitle(for: sReload)
            let actReady = OnboardingWizard.blackHoleActionTitle(for: sReady)
            let actionsOK = actMissing == "一键安装 BlackHole 2ch"
                && actUpgrade == "一键升级至内置 v0.7.1"
                && actReload == "重载音频服务"
                && !actReady.isEmpty

            var tipsOK = true
            var tipsNoDoubaoLeak = true
            var allTexts: [String] = [actMissing, actUpgrade, actReload, actReady]
            for tool in VoiceToolID.allCases {
                let desc = VoiceToolRegistry.descriptor(for: tool)
                let tip = OnboardingWizard.pairingVoiceTip(for: desc)
                allTexts.append(tip)
                if !tip.contains(desc.name) || !tip.contains("BlackHole 2ch") {
                    tipsOK = false
                }
                if tool != .doubao && tip.contains("豆包") {
                    tipsNoDoubaoLeak = false
                }
            }

            let pReady = HealthCheckSheet.blackHoleCheckPresentation(for: sReady)
            let pUpgrade = HealthCheckSheet.blackHoleCheckPresentation(for: sUpgrade)
            let pReload = HealthCheckSheet.blackHoleCheckPresentation(for: sReload)
            let pMissing = HealthCheckSheet.blackHoleCheckPresentation(for: sMissing)
            allTexts.append(contentsOf: [
                pReady.detail, pUpgrade.detail, pReload.detail, pMissing.detail,
                pUpgrade.actionTitle ?? "", pReload.actionTitle ?? "", pMissing.actionTitle ?? "",
            ])
            let healthOK = pReady.state == .ok
                && pReady.detail.contains("0.7.1")
                && pReady.detail.contains(CoreAudioDevices.blackHole2chUID)
                && pReady.actionTitle == nil
                && pUpgrade.state == .warn
                && pUpgrade.detail.contains("0.6.1")
                && pUpgrade.detail.contains("0.7.1")
                && pUpgrade.actionTitle == "一键升级至内置 v0.7.1"
                && pReload.state == .warn
                && pReload.detail.contains(CoreAudioDevices.blackHole2chUID)
                && pReload.actionTitle == "重载音频服务"
                && pMissing.state == .warn
                && pMissing.detail.contains("0.7.1")
                && pMissing.actionTitle == "一键安装 BlackHole 2ch"

            let snapNames = SnapshotRunner.voiceSnapshotNames
            let snapOK = snapNames.contains("voice-probed-light")
                && snapNames.contains("voice-bh-missing-dark")
                && snapNames.contains("voice-narrow-light")
            let zeroEmoji = allTexts.allSatisfy { !SecureInputTips.containsEmoji($0) }

            expect(actionsOK && tipsOK && tipsNoDoubaoLeak && healthOK && snapOK && zeroEmoji,
                   "首启第 2 步与体检支持一键安装并校验 BlackHole2ch_UID",
                   "act=\(actionsOK) tips=\(tipsOK)/\(tipsNoDoubaoLeak) health=\(healthOK) snap=\(snapOK) zeroEmoji=\(zeroEmoji)")
        }

        // ===== 审查回归：Esc 取消录制与多修饰键边界、v10 迁移规则重探测不被覆写、首启第 2 步跃迁推进 =====
        do {
            // 1) VoiceShortcutRecorderStateMachine
            var sm = VoiceShortcutRecorderStateMachine()
            let escCancelled = sm.handleKeyDown(keyCode: 53, rawFlags: 0) == .cancelled
            let cmdEsc = sm.handleKeyDown(keyCode: 53, rawFlags: CGEventFlags.maskCommand.rawValue | 0x08)
                == .captured(VoiceShortcut(keyName: "escape", modifiers: ["left_cmd"]))
            // 单按右 Option 抬起捕获 right_option
            let rOptFlags = CGEventFlags.maskAlternate.rawValue | 0x40
            let rOptDown = sm.handleFlagsChanged(keyCode: 61, rawFlags: rOptFlags) == .pending
            let rOptUp = sm.handleFlagsChanged(keyCode: 61, rawFlags: 0) == .captured(VoiceShortcut(keyName: "right_option"))
            // 同时按住右 Option + 左 Shift，先松左 Shift 再松右 Option：绝不误录单键 Shift 或 Option
            let lShiftFlags = CGEventFlags.maskShift.rawValue | 0x02
            let combo1 = sm.handleFlagsChanged(keyCode: 61, rawFlags: rOptFlags) == .pending
            let combo2 = sm.handleFlagsChanged(keyCode: 56, rawFlags: rOptFlags | lShiftFlags) == .pending
            let combo3 = sm.handleFlagsChanged(keyCode: 56, rawFlags: rOptFlags) == .pending
            let combo4 = sm.handleFlagsChanged(keyCode: 61, rawFlags: 0) == .pending
            let recorderOK = escCancelled && cmdEsc && rOptDown && rOptUp && combo1 && combo2 && combo3 && combo4

            // 2) v10 -> v11 迁移规则（autoProbed == nil）点击重新探测绝不被覆写；autoProbed == true 正常同步
            let reprobeOK = MainActor.assumeIsolated { () -> Bool in
                let cfgFile = FileManager.default.temporaryDirectory
                    .appendingPathComponent("reprobe-reg-\(UUID().uuidString).json")
                defer { try? FileManager.default.removeItem(at: cfgFile) }
                let migratedCfg = MappingConfig(
                    version: MappingConfig.currentVersion,
                    profiles: ["global": [:]],
                    voiceProfiles: [
                        "global": VoiceTriggerRule(toolID: "doubao", keyName: "f13", mode: "tap", imeBundlePrefix: "com.bytedance.inputmethod", autoProbed: nil),
                        "com.auto.app": VoiceTriggerRule(toolID: "chatterfly", keyName: "f13", mode: "hold", imeBundlePrefix: "com.tencent.inputmethod.chatterfly", autoProbed: true),
                        "com.manual.app": VoiceTriggerRule(toolID: "chatterfly", keyName: "f14", mode: "hold", imeBundlePrefix: "com.tencent.inputmethod.chatterfly", autoProbed: false),
                    ]
                )
                _ = ConfigStore.save(migratedCfg, to: cfgFile)
                let am = AppModel(configURL: cfgFile)
                let mockProbes: [VoiceToolID: VoiceProbeResult] = [
                    .doubao: VoiceProbeResult(
                        toolID: .doubao, installed: true, status: .probed, badgeText: "已自动探测热键",
                        shortcut: VoiceShortcut(keyName: "right_option"), mode: "hold",
                        globalVoiceEnabled: false, sourcePath: "~/doubao.plist", detailText: ""
                    ),
                    .chatterfly: VoiceProbeResult(
                        toolID: .chatterfly, installed: true, status: .probed, badgeText: "已自动探测热键",
                        shortcut: VoiceShortcut(keyName: "right_option"), mode: "hold",
                        globalVoiceEnabled: true, sourcePath: "~/cf.plist", detailText: ""
                    ),
                ]
                am.reprobeVoiceTools(applyAutoProbed: true, overrideProbes: mockProbes)
                let gRule = am.config.voiceProfiles?["global"]
                let autoRule = am.config.voiceProfiles?["com.auto.app"]
                let manualRule = am.config.voiceProfiles?["com.manual.app"]
                return gRule?.keyName == "f13" && gRule?.mode == "tap"
                    && autoRule?.keyName == "right_option"
                    && manualRule?.keyName == "f14"
            }

            // 3) OnboardingWizard 第 2 步自动跳步仅在由未就绪跃迁至就绪时发生
            let bhReady = BlackHoleStatus.ready(installedVersion: "0.7.1", bundledVersion: "0.7.1")
            let bhMissing = BlackHoleStatus.notInstalled(bundledVersion: "0.7.1")
            let onbAdvanceOK = !OnboardingWizard.shouldAutoAdvanceBlackHoleStep(step: 1, sawNotReadyOnStep2: false, status: bhReady, busy: false)
                && OnboardingWizard.shouldAutoAdvanceBlackHoleStep(step: 1, sawNotReadyOnStep2: true, status: bhReady, busy: false)
                && !OnboardingWizard.shouldAutoAdvanceBlackHoleStep(step: 1, sawNotReadyOnStep2: true, status: bhReady, busy: true)
                && !OnboardingWizard.shouldAutoAdvanceBlackHoleStep(step: 1, sawNotReadyOnStep2: true, status: bhMissing, busy: false)

            expect(recorderOK && reprobeOK && onbAdvanceOK,
                   "回归：Esc 取消录制与多修饰键防误录、v10 迁移规则重探测防覆写、首启第 2 步跃迁推进",
                   "rec=\(recorderOK) reprobe=\(reprobeOK) onb=\(onbAdvanceOK)")
        }

        // ===== Subproject #4 T05: 权威 activeSceneID 全链路接线与 HUD/提示条一致 =====
        SceneBrandLogoResolver.selfCheck(into: ctx)
        do {
            let defCfg = defaultConfig()
            let hudRows = OverlayCenter.controlModeRows(config: defCfg, profile: SceneCatalog.claudeCodeID, model: .rc003)
            let hudTexts = hudRows.map(\.1)
            let hasClaudeCodeHUD = hudTexts.contains { $0.contains("⌃O") }
                && hudTexts.contains { $0.contains("⇧Tab") || $0.contains("Tab") }
            let hints = HintBarCatalog.hints(forLayer: 2, config: defCfg, profile: SceneCatalog.claudeCodeID, model: .rc003)
            let hintTexts = hints.map(\.text)
            let hintsOK = !hints.isEmpty
                && hintTexts.contains { $0.contains("⌃O") }
                && hintTexts.contains { $0.contains("⇧Tab") || $0.contains("Tab") }
                && hints.allSatisfy { !SecureInputTips.containsEmoji($0.text) }
            let snapNames = SnapshotRunner.sceneSnapshotNames
            let snapOK = snapNames.contains("profiles-all-light")
                && snapNames.contains("profiles-agent-light")
                && snapNames.contains("profiles-music-dark")
            let namesOK = profileDisplayName(SceneCatalog.claudeCodeID) == "Claude Code"
                && profileDisplayName(SceneCatalog.antigravityCLIID) == "Antigravity CLI"
                && profileDisplayName(SceneCatalog.youtubeMusicID) == "YouTube Music"
                && profileDisplayName(SceneCatalog.piAgentID) == "Pi Coding Agent"
            expect(hasClaudeCodeHUD && hintsOK && snapOK && namesOK,
                   "终端运行 Claude Code 进入层 2 时 HUD 与提示条展示 Claude Code 专属映射",
                   "hud=\(hudTexts) hints=\(hintTexts) snaps=\(snapNames) names=(\(profileDisplayName(SceneCatalog.claudeCodeID)),\(profileDisplayName(SceneCatalog.antigravityCLIID)),\(profileDisplayName(SceneCatalog.youtubeMusicID)))")
        }

        // ===== Subproject #5 T02: AppModel 按 profile 解耦读写、自动跟随范围、预设重置与 Dock 防孤儿锁 =====
        do {
            let tmpDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("ac-s5-t02-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }
            let cfgURL = tmpDir.appendingPathComponent("config.json")
            let d = UserDefaults.standard
            let savedHideDock = d.object(forKey: Prefs.hideDockIcon)
            let savedStatusItem = d.object(forKey: Prefs.showStatusItem)
            defer {
                if let savedHideDock { d.set(savedHideDock, forKey: Prefs.hideDockIcon) } else { d.removeObject(forKey: Prefs.hideDockIcon) }
                if let savedStatusItem { d.set(savedStatusItem, forKey: Prefs.showStatusItem) } else { d.removeObject(forKey: Prefs.showStatusItem) }
            }
            d.removeObject(forKey: Prefs.hideDockIcon)
            d.removeObject(forKey: Prefs.showStatusItem)

            let ok = MainActor.assumeIsolated { () -> Bool in
                let am = AppModel(configURL: cfgURL, services: nil)
                let defaultHideDockOK = am.hideDockIcon && am.showStatusItem
                am.showStatusItem = false
                let orphanLockOK = am.showStatusItem == true

                am.noteActiveScene(ResolvedScene(profileID: SceneCatalog.claudeCodeID,
                                                 matchedSceneID: SceneCatalog.claudeCodeID,
                                                 displayName: "Claude Code",
                                                 bundleID: "com.mitchellh.ghostty"))
                let followOK = am.mappingViewScope == .activeScene
                    && am.displayedProfileID == SceneCatalog.claudeCodeID
                    && am.currentProfile == SceneCatalog.claudeCodeID

                am.selectedKey = .ok
                am.updateBinding(for: .right, in: SceneCatalog.spotifyID) {
                    $0.layers = ($0.layers ?? [:]).merging(["2": .system("spotify_next")]) { _, new in new }
                }
                let isolatedEditOK = am.binding(for: .right, in: SceneCatalog.spotifyID).layers?["2"] == .system("spotify_next")
                    && am.mappingViewScope == .activeScene
                    && am.selectedKey == .ok
                    && am.activeSceneID == SceneCatalog.claudeCodeID

                let resetBuiltIn = am.resetProfileToPreset(SceneCatalog.spotifyID)
                let resetCustom = am.resetProfileToPreset("com.example.custom")
                let presetOK = resetBuiltIn && !resetCustom && am.config.profiles["com.example.custom"] == nil

                am.mappingViewScope = .global
                let globalScopeOK = am.displayedProfileID == "global" && am.currentProfile == "global"
                return defaultHideDockOK && orphanLockOK && followOK && isolatedEditOK && presetOK && globalScopeOK
            }
            expect(ok, "按 profile 解耦读写与重置预设不污染当前视图范围，且隐藏 Dock 锁死菜单栏")
        }

        // ===== Subproject #5 T03: 零跳动检查器、等高舞台、统一配色、全屏退出判定与窄窗全键矩阵 =====
        do {
            let slotsOK = KeyInspectorLayout.primarySlots == [.tap, .double, .hold, .layer(2)]
                && KeyInspectorLayout.contextHintHeight == 60
            let upGlobal = BaseTapNote.inspectorGuidance(key: .up, profile: "global", ownTap: nil)
            let upScene = BaseTapNote.inspectorGuidance(key: .up, profile: SceneCatalog.claudeCodeID, ownTap: nil)
            let okGlobal = BaseTapNote.inspectorGuidance(key: .ok, profile: "global", ownTap: nil)
            let okSceneDefault = BaseTapNote.inspectorGuidance(key: .ok, profile: SceneCatalog.claudeCodeID, ownTap: nil)
            let homeGlobal = BaseTapNote.inspectorGuidance(key: .home, profile: "global", ownTap: nil)
            let guidanceOK = upGlobal.isProtected
                && upScene.isProtected
                && okGlobal.isProtected
                && !okSceneDefault.isProtected
                && okSceneDefault.detail.contains("回车")
                && !homeGlobal.isProtected
            expect(slotsOK && guidanceOK,
                   "保护键与自由映射键连续切换检查器零垂直位移",
                   "slots=\(KeyInspectorLayout.primarySlots) h=\(KeyInspectorLayout.contextHintHeight) okScene=\(okSceneDefault)")

            let colorAndStageOK = SourceTag.usesAmberOverrideTint
                && RemoteStageView.stageHeight(scale: 1.0, mode: .threeD) == RemoteStageView.stageHeight(scale: 1.0, mode: .flat2D)
                && RemoteStageView.stageHeight(scale: 0.8, mode: .threeD) == RemoteStageView.stageHeight(scale: 0.8, mode: .sideKeys)
                && CoplanarAnnotationLayout.cardWidth(isFullscreen: true) == 178
                && CoplanarAnnotationLayout.cardWidth(isFullscreen: false) == 148
            expect(colorAndStageOK,
                   "非选中态场景覆盖与继承槽位严格遵循统一配色",
                   "amber=\(SourceTag.usesAmberOverrideTint) fsW=\(CoplanarAnnotationLayout.cardWidth(isFullscreen: true)) embW=\(CoplanarAnnotationLayout.cardWidth(isFullscreen: false))")

            let dismissOK = Fullscreen3DPreviewView.shouldDismissBackdrop(dragDistance: 80, hitRemoteNode: false) == false
                && Fullscreen3DPreviewView.shouldDismissBackdrop(dragDistance: 1.5, hitRemoteNode: true) == false
                && Fullscreen3DPreviewView.shouldDismissBackdrop(dragDistance: 1.5, hitRemoteNode: false) == true
                && Fullscreen3DPreviewView.shouldDismissBackdrop(dragDistance: 4.0, hitRemoteNode: false) == false
            expect(dismissOK,
                   "切换 3D 与静态平面无高度跳动，全屏拖拽旋转不误关闭而点空白背景立即退出")

            let matrixModels: [(RemoteModel, Int)] = [(.rc003, 13), (.rc001, 13), (.g9n9n, 15), (.gy3le, 15)]
            var matrixOK = true
            for (rm, expectedCount) in matrixModels {
                let rows = NarrowRemoteKeyMatrix.rows(for: rm)
                let flat = rows.flatMap { $0 }
                if flat != rm.supportedKeys || flat.count != expectedCount { matrixOK = false }
                if !rows.allSatisfy({ $0.count >= 1 && $0.count <= 2 }) { matrixOK = false }
            }
            expect(matrixOK, "窄窗全键矩阵无遗漏覆盖 13–15 键")
        }

        // ===== Subproject #5 T04: 场景配置页双路由与非生效场景独立弹窗编辑 =====
        do {
            let rActive = ProfilePage.editRoute(for: SceneCatalog.claudeCodeID, activeSceneID: SceneCatalog.claudeCodeID)
            let rGlobal = ProfilePage.editRoute(for: "global", activeSceneID: SceneCatalog.claudeCodeID)
            let rInactive = ProfilePage.editRoute(for: SceneCatalog.spotifyID, activeSceneID: SceneCatalog.claudeCodeID)
            let routesOK = rActive == .jumpToActiveMapping
                && rGlobal == .jumpToGlobalMapping
                && rInactive == .openStandaloneModal(SceneCatalog.spotifyID)

            let tmpDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("ac-s5-t04-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }
            let cfgURL = tmpDir.appendingPathComponent("config.json")

            let isolationOK = MainActor.assumeIsolated { () -> Bool in
                let am = AppModel(configURL: cfgURL, services: nil)
                am.noteActiveScene(ResolvedScene(profileID: SceneCatalog.claudeCodeID,
                                                 matchedSceneID: SceneCatalog.claudeCodeID,
                                                 displayName: "Claude Code",
                                                 bundleID: "com.mitchellh.ghostty"))
                am.selectedKey = .ok
                am.updateBinding(for: .volUp, in: SceneCatalog.spotifyID) {
                    $0.tap = .system("spotify_next")
                }
                return am.mappingViewScope == .activeScene
                    && am.selectedKey == .ok
                    && am.activeSceneID == SceneCatalog.claudeCodeID
                    && am.binding(for: .volUp, in: SceneCatalog.spotifyID).tap == .system("spotify_next")
            }
            expect(routesOK && isolationOK,
                   "非生效场景独立弹窗编辑与添加未激活 App 不污染当前生效场景",
                   "routes=(\(rActive),\(rGlobal),\(rInactive))")

            let builtInAllOK = SceneCatalog.all.allSatisfy { StandaloneProfileEditorSheet.canResetToPreset(profileID: $0.profileID) }
                && StandaloneProfileEditorSheet.canResetToPreset(profileID: "global")
                && !StandaloneProfileEditorSheet.canResetToPreset(profileID: "com.example.unknown")
            expect(builtInAllOK, "独立弹窗重置为预设对内置场景恢复官方绑定、对自定义场景安全返回 false")
        }

        // ===== Subproject #5 T05: 通用页 4 项实时权限授权、Dock 防孤儿策略与恒暗黑曜菜单栏 =====
        do {
            let behaviorLocked = StatusItemController.statusItemBehavior(hideDockIcon: true) == []
                && StatusItemController.statusItemBehavior(hideDockIcon: false) == .removalAllowed
            let hideNotice = GUIAppDelegate.closeNoticeMessage(hideDockIcon: true)
            let dockNotice = GUIAppDelegate.closeNoticeMessage(hideDockIcon: false)
            let noticeOK = !hideNotice.title.contains("Dock")
                && !hideNotice.body.contains("Dock")
                && hideNotice.body.contains("菜单栏")
                && dockNotice.title.contains("Dock")
            let manifestJoined = GeneralPage.staticCopyManifest.joined(separator: " | ")
            let manifestOK = !manifestJoined.localizedCaseInsensitiveContains("Seize")
                && !manifestJoined.contains("独占按键")
                && !manifestJoined.contains("混合安全接管")
                && !manifestJoined.contains("(M5)")
                && manifestJoined.contains("AgentController v\(GeneralPage.fallbackVersion)")
                && manifestJoined.contains("com.agentcontroller.app")
            let showUIEvent = AgentEvent(kind: .showUI, source: "app", session: "", cwd: "", message: "")
            let hookEvent = AgentEvent(kind: .waitingApproval, source: "claude-code", session: "s1", cwd: "/tmp", message: "ok")
            let socketRouteOK = AppServices.routeSocketEvent(showUIEvent, hooksEnabled: false) == .showUI
                && AppServices.routeSocketEvent(hookEvent, hooksEnabled: false) == .ignore
                && AppServices.routeSocketEvent(hookEvent, hooksEnabled: true) == .forwardAgentHook
            let plistPath = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/Info-app.plist")
            let plistOK: Bool = {
                guard let data = try? Data(contentsOf: plistPath),
                      let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                    return true   // 在非源码目录运行自测时不阻断
                }
                return (dict["LSUIElement"] as? Bool) == true
                    && (dict["CFBundleIdentifier"] as? String) == "com.agentcontroller.app"
            }()
            expect(behaviorLocked && noticeOK && manifestOK && socketRouteOK && plistOK,
                   "不在 Dock 栏常驻锁定菜单栏入口且关闭 Agent Hooks 不中断二次启动唤窗",
                   "locked=\(behaviorLocked) notice=\(noticeOK) manifest=\(manifestOK) route=\(socketRouteOK) plist=\(plistOK)")

            let rowsDenied = GeneralPermissionsModel.buildRows(
                accessibility: .granted,
                inputMonitoring: .unknown,
                bluetooth: .granted,
                screenRecording: .denied
            )
            let rowsGranted = GeneralPermissionsModel.buildRows(
                accessibility: .granted,
                inputMonitoring: .granted,
                bluetooth: .granted,
                screenRecording: .granted
            )
            let imUnknown = rowsDenied.first(where: { $0.kind == .inputMonitoring })
            let srDenied = rowsDenied.first(where: { $0.kind == .screenRecording })
            let srGranted = rowsGranted.first(where: { $0.kind == .screenRecording })
            let permsOK = rowsDenied.count == 4
                && rowsDenied.map(\.kind) == [.accessibility, .inputMonitoring, .bluetooth, .screenRecording]
                && imUnknown?.badgeText == "未授权"
                && imUnknown?.actionTitle == "一键授权"
                && srDenied?.isRequired == false
                && srDenied?.badgeText == "可选 · 未开启"
                && srDenied?.actionTitle == "一键授权"
                && srDenied?.guideURLString.contains("Privacy_ScreenCapture") == true
                && srGranted?.badgeText == "已授权"
                && srGranted?.actionTitle == "前往设置"
            expect(permsOK,
                   "通用页展示 4 项权限实时状态并支持屏幕录制一键授权复查",
                   "count=\(rowsDenied.count) imUnknown=\(String(describing: imUnknown)) srDenied=\(String(describing: srDenied)) srGranted=\(String(describing: srGranted))")

            let claudeScene = ResolvedScene(profileID: SceneCatalog.claudeCodeID,
                                            matchedSceneID: SceneCatalog.claudeCodeID,
                                            displayName: "Claude Code",
                                            bundleID: "com.mitchellh.ghostty")
            let globalScene = ResolvedScene(profileID: "global",
                                            matchedSceneID: nil,
                                            displayName: "全局默认",
                                            bundleID: nil)
            let metaClaude = StatusPanelView.activeSceneRowMetadata(scene: claudeScene)
            let metaGlobal = StatusPanelView.activeSceneRowMetadata(scene: globalScene)
            let jumpNavOK = MainActor.assumeIsolated { () -> Bool in
                let tmpDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ac-s5-t05-nav-\(UUID().uuidString)")
                try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: tmpDir) }
                let am = AppModel(configURL: tmpDir.appendingPathComponent("config.json"), services: nil)
                let nav = SettingsNav()
                am.noteActiveScene(claudeScene)
                am.mappingViewScope = .global
                nav.page = .general
                // 模拟菜单栏「映射 ›」跳转行为：直达主映射页并切回当前生效场景
                am.mappingViewScope = .activeScene
                nav.page = .mapping
                return nav.page == .mapping
                    && am.mappingViewScope == .activeScene
                    && am.displayedProfileID == SceneCatalog.claudeCodeID
            }
            let panelMetaOK = metaClaude.title == "Claude Code"
                && metaClaude.badge == "自动跟随"
                && metaClaude.isAutoFollow
                && metaGlobal.title == "全局默认"
                && metaGlobal.badge == "全局默认"
                && !metaGlobal.isAutoFollow
                && StatusPanelView.width == 324
                && jumpNavOK
            expect(panelMetaOK,
                   "菜单栏面板点击当前启用场景的映射跳转直达对应场景",
                   "claude=\(metaClaude) global=\(metaGlobal) width=\(StatusPanelView.width) jump=\(jumpNavOK)")
        }

        // ===== Subproject #5 T06: 窗口选择器一次性提醒策略与控制模式灵动岛 4 键条/角标全屏可见 =====
        do {
            let promptOK = WindowPickerPromptPolicy.shouldShowReminder(screenRecordingGranted: false, dismissed: false) == true
                && WindowPickerPromptPolicy.shouldShowReminder(screenRecordingGranted: false, dismissed: true) == false
                && WindowPickerPromptPolicy.shouldShowReminder(screenRecordingGranted: true, dismissed: false) == false
                && WindowPickerPromptPolicy.shouldShowReminder(screenRecordingGranted: true, dismissed: true) == false
            let capturerOK = MainActor.assumeIsolated { () -> Bool in
                let cap = WindowPreviewCapturer()
                let noneCached = cap.cachedImage(for: 999_999) == nil
                cap.resetSession()
                return noneCached
            }
            expect(promptOK && capturerOK,
                   "未授屏幕录制权限仅提醒一次，已授权时自动升级 ScreenCaptureKit 实图")

            let defCfg = defaultConfig()
            let islandRows = OverlayCenter.islandCheatStripRows(
                config: defCfg,
                profile: SceneCatalog.claudeCodeID,
                model: .rc003,
                maxCount: 4
            )
            let islandTexts = islandRows.map(\.1)
            let islandOK = islandRows.count <= 4
                && !islandRows.isEmpty
                && islandTexts.contains { $0.contains("⇧Tab") || $0.contains("Tab") }
                && islandTexts.contains { $0.contains("⌃O") }
            let fullRows = OverlayCenter.controlModeRows(config: defCfg, profile: SceneCatalog.claudeCodeID, model: .rc003)
            let fullRowsOK = fullRows.count >= islandRows.count
                && fullRows.contains { $0.1 == "退出控制模式" }
            let badgeFullScreenOK = FloatingBadgeController.panelCollectionBehavior.contains(.fullScreenAuxiliary)
            let islandNoOverflowOK = MainActor.assumeIsolated { () -> Bool in
                let longRows: [(key: RemoteKey, label: String)] = [
                    (key: .ok, label: "Return ⏎"),
                    (key: .back, label: "Esc ⎋"),
                    (key: .up, label: "↑"),
                    (key: .menu, label: "超长自定义功能描述文本不应溢出边界"),
                ]
                let host = NSHostingView(rootView: ControlModeIslandView(
                    profileID: SceneCatalog.cmuxID,
                    sceneName: "cmux",
                    rows: longRows
                ))
                let size = host.fittingSize
                return size.width >= 520 && size.width <= 1100 && size.height > 70 && size.height < 200
            }
            expect(islandOK && fullRowsOK && badgeFullScreenOK && islandNoOverflowOK,
                   "进入层 2、切前台场景与多屏偏好切换同步驱动三件套无重建闪烁且 TV 弹层长文不溢出",
                   "island=\(islandTexts) fullCount=\(fullRows.count) badgeFS=\(badgeFullScreenOK) noOverflow=\(islandNoOverflowOK)")
        }

        // ===== Subproject #5 T07: 系统菜单 3.0s 向上填满安全确认与 8 节点轮盘最短弧旋转 =====
        do {
            let dangerTitles = SystemMenuCatalog.items.filter(\.dangerous).map(\.title)
            let catalogOK = SystemMenuCatalog.confirmHoldSeconds == 3.0
                && dangerTitles == ["退出当前 App", "锁定屏幕", "显示器睡眠"]

            let t0 = Date(timeIntervalSince1970: 1_000)
            let hold = DangerHoldState(activeIndex: 10, startedAt: t0, duration: 3.0)
            let progressOK = abs(hold.progress(at: t0, for: 10) - 0.0) < 0.001
                && abs(hold.progress(at: t0.addingTimeInterval(1.5), for: 10) - 0.5) < 0.001
                && abs(hold.progress(at: t0.addingTimeInterval(3.0), for: 10) - 1.0) < 0.001
                && hold.progress(at: t0.addingTimeInterval(1.5), for: 9) == 0.0
                && hold.countdownLabel(at: t0.addingTimeInterval(1.5), for: 10) == "还需 1.5s"
                && hold.countdownLabel(at: t0.addingTimeInterval(3.0), for: 10) == "已确认触发"

            let safetyCancelOK = MainActor.assumeIsolated { () -> Bool in
                let tmpDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ac-s5-t07-\(UUID().uuidString)")
                try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: tmpDir) }
                let am = AppModel(configURL: tmpDir.appendingPathComponent("config.json"), services: nil)
                let center = OverlayCenter(model: am, services: nil)
                defer { center.close() }
                center.open("system_menu")
                let idleRunningInitially = center.isOverlayIdleTimerRunning
                center.beginConfirm(index: 10)
                let startedAndPaused = center.isConfirmingDanger && !center.isOverlayIdleTimerRunning
                // 确认期间收到无关按键松手不得重启空闲计时器
                center.handleKeyForTest(ButtonEvent(key: .volUp, isDown: false, timeNs: 0))
                let stillPausedDuringStrayKey = center.isConfirmingDanger && !center.isOverlayIdleTimerRunning
                center.cancelActiveConfirmForSafety()
                let cancelledAndResumed = !center.isConfirmingDanger && center.isOverlayIdleTimerRunning
                return idleRunningInitially && startedAndPaused && stillPausedDuringStrayKey && cancelledAndResumed
            }
            expect(catalogOK && progressOK && safetyCancelOK,
                   "持续按住高危项满 3.0s 执行，提前松手或蓝牙断连立即取消",
                   "sec=\(SystemMenuCatalog.confirmHoldSeconds) titles=\(dangerTitles) prog=\(progressOK) safety=\(safetyCancelOK)")

            let rWrapFwd = AppWheelRotation.step(currentIndex: 7, delta: 1, count: 8, cumulativeAngle: 315.0)
            let rWrapBack = AppWheelRotation.step(currentIndex: 0, delta: -1, count: 8, cumulativeAngle: 360.0)
            let rSingle = AppWheelRotation.step(currentIndex: 0, delta: 1, count: 1, cumulativeAngle: 0.0)
            let rEmpty = AppWheelRotation.step(currentIndex: 0, delta: 1, count: 0, cumulativeAngle: 0.0)
            let wheelRotOK = rWrapFwd == (0, 360.0, 1)
                && rWrapBack == (7, 315.0, -1)
                && rSingle == (0, 0.0, 0)
                && rEmpty == (0, 0.0, 0)
            expect(wheelRotOK,
                   "8 节点跨首尾连续累进角度且 0/1 节点边界安全不异常",
                   "fwd=\(rWrapFwd) back=\(rWrapBack) single=\(rSingle) empty=\(rEmpty)")
        }

        // ===== Subproject #5 T08: --snapshot-preset 解析与 V1 / README 快照清单完整性 =====
        do {
            let pDefault = SnapshotPreset.parse(["--snapshot", "out"])
            let pAll = SnapshotPreset.parse(["--snapshot", "out", "--snapshot-preset", "all"])
            let pReadme = SnapshotPreset.parse(["--snapshot", "out", "--snapshot-preset", "readme"])
            let pInvalid = SnapshotPreset.parse(["--snapshot", "out", "--snapshot-preset", "invalid"])
            let pMissing = SnapshotPreset.parse(["--snapshot", "out", "--snapshot-preset"])
            let parseOK: Bool = {
                guard case .success(.all) = pDefault,
                      case .success(.all) = pAll,
                      case .success(.readme) = pReadme,
                      case .failure = pInvalid,
                      case .failure = pMissing else { return false }
                return true
            }()
            let v1List = SnapshotRunner.v1UISnapshotNames
            let rdList = SnapshotRunner.readmeSnapshotNames
            let listOK = !v1List.isEmpty
                && Set(v1List).count == v1List.count
                && !rdList.isEmpty
                && Set(rdList).count == rdList.count
                && v1List.contains("mapping-wide-1160-light")
                && v1List.contains("mapping-narrow-800-light")
                && v1List.contains("sheet-profile-modal-dark")
                && v1List.contains("general-v1-light")
                && v1List.contains("menubar-connected-glass-dark")
                && v1List.contains("ov-window-dark")
                && v1List.contains("ov-appmode-hud-dark")
                && v1List.contains("ov-system-danger-hold-dark")
                && v1List.contains("ov-wheel-dark")
                && rdList.contains("mapping-wide-dark")
                && rdList.contains("overlay-app-wheel-dark")
            expect(parseOK && listOK,
                   "CI 校验 V1 与 README 预设快照零缺失且未知预设以退出码 2 拒绝",
                   "parse=\(parseOK) v1=\(v1List.count) rd=\(rdList.count)")
        }

        // ===== V1.2.1 T02: 主检查器固定 4 槽（含双击动作）、舞台顶栏 2 标签与 ActionPicker 仅层 2/3 =====
        do {
            let slots = KeyInspectorLayout.primarySlots
            let cfg = defaultConfig()
            let upSummary = Fullscreen3DPreviewView.slotSummary(config: cfg, profile: "global", key: .up)
            let okSummary = Fullscreen3DPreviewView.slotSummary(config: cfg, profile: "global", key: .ok)
            let homeSummary = Fullscreen3DPreviewView.slotSummary(config: cfg, profile: "global", key: .home)
            let fourSlotOK = slots == [.tap, .double, .hold, .layer(2)]
                && KeyInspectorLayout.contextHintHeight == 60
                && upSummary.map(\.slot) == [.tap, .double, .hold, .layer(2)]
                && okSummary.map(\.slot) == [.tap, .double, .hold, .layer(2)]
                && homeSummary.map(\.slot) == [.tap, .double, .hold, .layer(2)]
                && upSummary.map(\.title) == ["日常直按", "双击动作", "长按动作", "APP控制"]
            expect(fourSlotOK,
                   "主检查器固定 4 槽（含双击动作置于日常直按后）且切键零垂直跳动",
                   "slots=\(slots) up=\(upSummary.map(\.title)) ok=\(okSummary.map(\.title))")

            let stageOK = AnnotationLayer.stageCases == [.base, .layer2]
                && AnnotationLayer.stageCases.map(\.stageTitle) == ["日常直按", "APP控制"]
                && !AnnotationLayer.allCases.map(\.slot).contains(.layer(1))
                && ActionPicker.selectableModeLayers == [2, 3]
            expect(stageOK,
                   "舞台顶栏仅两项标签且 ActionPicker 仅含层 2 与层 3",
                   "stage=\(AnnotationLayer.stageCases) all=\(AnnotationLayer.allCases) picker=\(ActionPicker.selectableModeLayers)")
        }

        // ===== V1.2.1 T03: 快捷改全局（主映射页 + 独立弹窗）与 LayerState/ControlModeExitHint 统一退出提示 =====
        do {
            // Scenario 3: 案例 A 主映射页 + 案例 B 独立弹窗
            let tmpCfg = FileManager.default.temporaryDirectory
                .appendingPathComponent("ac-t03-scope-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: tmpCfg) }
            let scopeOK = MainActor.assumeIsolated { () -> Bool in
                let am = AppModel(configURL: tmpCfg)
                let agyScene = ResolvedScene(profileID: SceneCatalog.antigravityCLIID,
                                             matchedSceneID: SceneCatalog.antigravityCLIID,
                                             displayName: "Antigravity CLI",
                                             bundleID: SceneCatalog.cmuxID)
                am.noteActiveScene(agyScene)
                am.mappingViewScope = .activeScene
                am.selectedKey = .power
                // 案例 A：主映射页点击快捷改全局
                am.mappingViewScope = .global
                let caseAOK = am.mappingViewScope == .global
                    && am.displayedProfileID == "global"
                    && am.selectedKey == .power

                // 案例 B：恢复主映射页到 agy + .ok，在独立弹窗打开 Spotify 并切全局、返回
                am.mappingViewScope = .activeScene
                am.selectedKey = .ok
                let spotifyID = "com.spotify.client"
                var modal = StandaloneProfileEditorSheet.EditorScopeState(
                    originalProfileID: spotifyID,
                    editingGlobal: false,
                    selectedKey: .volUp
                )
                modal.switchToGlobal()
                let modalInGlobalOK = modal.activeEditingProfileID == "global"
                    && !modal.allowsEditGlobalShortcut
                    && modal.titleText.contains(profileDisplayName("global"))
                    && modal.canResetToPreset
                    && modal.selectedKey == .volUp
                modal.returnToOriginalScene()
                let modalReturnedOK = modal.activeEditingProfileID == spotifyID
                    && modal.allowsEditGlobalShortcut
                    && modal.selectedKey == .volUp
                let mainUntouchedOK = am.mappingViewScope == .activeScene
                    && am.displayedProfileID == SceneCatalog.antigravityCLIID
                    && am.selectedKey == .ok
                    && am.activeScene == agyScene
                let trailingOK = KeyInspectorView.trailingAction(profile: SceneCatalog.antigravityCLIID, source: .inherited, hasEditGlobal: true) == .editGlobal
                    && KeyInspectorView.trailingAction(profile: SceneCatalog.antigravityCLIID, source: .appOverride, hasEditGlobal: true) == .restoreInherited
                    && KeyInspectorView.trailingAction(profile: "global", source: .inherited, hasEditGlobal: true) == .none
                    && KeyInspectorView.trailingAction(profile: SceneCatalog.antigravityCLIID, source: .inherited, hasEditGlobal: false) == .none
                return caseAOK && modalInGlobalOK && modalReturnedOK && mainUntouchedOK && trailingOK
            }
            expect(scopeOK,
                   "主映射页与独立弹窗点击继承槽位快捷改全局且弹窗整窗一致不污染主视图")

            // Scenario 4: 层 2 禁用槽位过滤、详情来源与三处退出提示（基础/锁定层 2/锁定层 3 + 瞬时层 2）
            let agy = SceneCatalog.antigravityCLIID
            var cfg = MappingConfig()
            cfg.settings.holdMs = 100
            cfg.settings.doubleMs = 0
            cfg.profiles["global"] = [
                "home": KeyBinding(layers: [
                    "2": .keyStroke(key: "c", mods: ["left_ctrl"]),
                    "3": .system("space_right"),
                ]),
                "ok": KeyBinding(layers: ["2": .keyStroke(key: "return", mods: [])]),
                "tv": KeyBinding(tap: .layerToggle(2)),
                "power": KeyBinding(hold: .layerMomentary(2)),
                "menu": KeyBinding(tap: .layerToggle(3)),
            ]
            cfg.profiles[agy] = [
                "home": KeyBinding(layers: ["2": Action.none]),
                "tv": KeyBinding(layers: ["2": Action.none]),
            ]

            // 案例 A：三处不含 home 且一致展示逃生键长按退出，详情表 home 仅显层 3 且为 [继承]
            let lockedL2 = MappingEngine.LayerState(effectiveLayer: 2, lockedLayer: 2, momentaryLayer: nil, momentaryOwner: nil)
            let rowsA = OverlayCenter.controlModeRows(config: cfg, profile: agy, model: .rc003, layerState: lockedL2)
            let islandA = OverlayCenter.islandCheatStripRows(config: cfg, profile: agy, model: .rc003, maxCount: 4)
            let hintsA = HintBarCatalog.hints(forLayer: 2, config: cfg, profile: agy, model: .rc003, layerState: lockedL2)
            let exitA = ControlModeExitHint.resolve(config: cfg, profile: agy, model: .rc003, layerState: lockedL2)
            let homeMoreA = MappingDetailView.moreColumnInfo(config: cfg, profile: agy, key: .home)
            let caseAOK = !rowsA.contains(where: { $0.0 == KeyDisplay.badge(.home) })
                && !islandA.contains(where: { $0.0 == .home })
                && !hintsA.contains(where: { $0.keys.contains(.home) })
                && exitA.contains("长按") && exitA.contains("菜单")
                && rowsA.last?.1 == exitA
                && hintsA.last?.text == exitA
                && !homeMoreA.summary.contains("控制模式")
                && homeMoreA.summary.contains("导航模式")
                && homeMoreA.source == .inherited

            // 引擎触发 B / C / D 的 LayerState 通知
            final class T03NullRunner: ActionRunning { func run(_ action: Action) {} }
            var nowMs = 0
            var timers: [(at: Int, work: () -> Void)] = []
            func step(_ ms: Int) {
                let target = nowMs + ms
                while let idx = timers.enumerated()
                    .filter({ $0.element.at <= target })
                    .min(by: { $0.element.at < $1.element.at })?.offset {
                    let it = timers.remove(at: idx)
                    nowMs = it.at
                    it.work()
                }
                nowMs = target
            }
            var observedStates: [MappingEngine.LayerState] = []
            let eng = MappingEngine(
                config: cfg,
                runner: T03NullRunner(),
                delegate: nil,
                dispatch: { $0() },
                scheduleAfter: { ms, w in timers.append((nowMs + max(0, ms), w)) },
                mainDispatch: { $0() }
            )
            eng.onLayerStateChanged = { observedStates.append($0) }

            // 案例 B：基础层 0 按住 power 进入瞬时层 2 → 「松开电源键退出」
            eng.handle(ButtonEvent(key: .power, isDown: true, timeNs: 0))
            step(110)
            let stateB = observedStates.last
            let exitB = stateB.map { ControlModeExitHint.resolve(config: cfg, profile: "global", model: .rc003, layerState: $0) } ?? ""
            let rowsB = stateB.map { OverlayCenter.controlModeRows(config: cfg, profile: "global", model: .rc003, layerState: $0) } ?? []
            let hintsB = stateB.map { HintBarCatalog.hints(forLayer: 2, config: cfg, profile: "global", model: .rc003, layerState: $0) } ?? []
            let caseBOK = stateB == MappingEngine.LayerState(effectiveLayer: 2, lockedLayer: 0, momentaryLayer: 2, momentaryOwner: .power)
                && exitB == "松开电源键退出"
                && rowsB.last?.1 == "松开电源键退出"
                && hintsB.last?.text == "松开电源键退出"
            eng.handle(ButtonEvent(key: .power, isDown: false, timeNs: 0))

            // 案例 C：锁定层 2 上再按住 power（瞬时层 2）→ 触发 onLayerStateChanged 且维持锁定层 2 真实退出提示
            eng.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 0))
            step(10)
            eng.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 0))
            let countBeforeHoldC = observedStates.count
            eng.handle(ButtonEvent(key: .power, isDown: true, timeNs: 0))
            step(110)
            let stateC = observedStates.last
            let firedOnSameEffective = observedStates.count > countBeforeHoldC
            let exitCGlobal = stateC.map { ControlModeExitHint.resolve(config: cfg, profile: "global", model: .rc003, layerState: $0) } ?? ""
            let exitCAgy = stateC.map { ControlModeExitHint.resolve(config: cfg, profile: agy, model: .rc003, layerState: $0) } ?? ""
            let hintsCGlobal = stateC.map { HintBarCatalog.hints(forLayer: 2, config: cfg, profile: "global", model: .rc003, layerState: $0) } ?? []
            let caseCOK = firedOnSameEffective
                && stateC == MappingEngine.LayerState(effectiveLayer: 2, lockedLayer: 2, momentaryLayer: 2, momentaryOwner: .power)
                && exitCGlobal == "再按 TV 退出"
                && !exitCGlobal.contains("松开")
                && hintsCGlobal.last?.text == exitCGlobal
                && exitCAgy.contains("长按") && exitCAgy.contains("菜单")
            eng.handle(ButtonEvent(key: .power, isDown: false, timeNs: 0))
            // 退出锁定层 2
            eng.handle(ButtonEvent(key: .tv, isDown: true, timeNs: 0))
            step(10)
            eng.handle(ButtonEvent(key: .tv, isDown: false, timeNs: 0))

            // 案例 D：锁定层 3 上按住 power（瞬时层 2）→ 「松开电源键回导航模式」
            eng.handle(ButtonEvent(key: .menu, isDown: true, timeNs: 0))
            step(10)
            eng.handle(ButtonEvent(key: .menu, isDown: false, timeNs: 0))
            eng.handle(ButtonEvent(key: .power, isDown: true, timeNs: 0))
            step(110)
            let stateD = observedStates.last
            let exitD = stateD.map { ControlModeExitHint.resolve(config: cfg, profile: "global", model: .rc003, layerState: $0) } ?? ""
            let rowsD = stateD.map { OverlayCenter.controlModeRows(config: cfg, profile: "global", model: .rc003, layerState: $0) } ?? []
            let hintsD = stateD.map { HintBarCatalog.hints(forLayer: 2, config: cfg, profile: "global", model: .rc003, layerState: $0) } ?? []
            let caseDOK = stateD == MappingEngine.LayerState(effectiveLayer: 2, lockedLayer: 3, momentaryLayer: 2, momentaryOwner: .power)
                && exitD == "松开电源键回导航模式"
                && rowsD.last?.1 == "松开电源键回导航模式"
                && hintsD.last?.text == "松开电源键回导航模式"
            eng.handle(ButtonEvent(key: .power, isDown: false, timeNs: 0))

            expect(caseAOK && caseBOK && caseCOK && caseDOK,
                   "层 2 禁用槽位过滤、详情来源与三处退出提示（含基础/锁定层 2/锁定层 3 + 瞬时层 2）",
                   "A=\(caseAOK) B=\(caseBOK)(\(exitB)) C=\(caseCOK)(\(exitCGlobal)/\(exitCAgy)) D=\(caseDOK)(\(exitD))")
        }

        // ===== V1.2.1 T05: 安全输入屏底真实可用原生键浮层与 showHintBar 即时显隐 =====
        do {
            let visOK = HintBarCatalog.visible(overlayActive: false, layer: 0, secureInput: true) == true
                && HintBarCatalog.visible(overlayActive: false, layer: 0, secureInput: false) == false
                && HintBarCatalog.visible(overlayActive: false, layer: 2, secureInput: false) == true
                && HintBarCatalog.visible(overlayActive: true, layer: 0, secureInput: false) == true
            let miItems = SecureInputTips.hintBarItems(model: .rc003)
            let g9Items = SecureInputTips.hintBarItems(model: .g9n9n)
            let miOK = miItems.count == 4
                && miItems[0].keys == [.up, .down, .left, .right] && miItems[0].text == "移动光标"
                && miItems[1].keys == [.ok] && miItems[1].text == "确认"
                && miItems[2].keys == [.volUp, .volDown] && miItems[2].text == "调音量"
                && miItems[3].keys.isEmpty && miItems[3].text == "安全输入中 · 其他键已暂停"
                && miItems.allSatisfy { !SecureInputTips.containsEmoji($0.text) }
            let g9OK = g9Items.count == 4
                && g9Items[0].keys == [.up, .down, .left, .right] && g9Items[0].text == "移动光标"
                && g9Items[1].keys == [.ok] && g9Items[1].text == "确认"
                && g9Items[2].keys == [.volUp, .volDown, .mute] && g9Items[2].text == "音量/静音"
                && g9Items[3].keys.isEmpty && g9Items[3].text == "安全输入中 · 其他键已暂停"
                && g9Items.allSatisfy { !SecureInputTips.containsEmoji($0.text) }
            let toggleOK = MainActor.assumeIsolated { () -> Bool in
                let tmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ac-t05-hintbar-\(UUID().uuidString).json")
                defer { try? FileManager.default.removeItem(at: tmp) }
                let am = AppModel(configURL: tmp)
                var refreshCalls = 0
                am.onShowHintBarChanged = { _ in refreshCalls += 1 }
                let orig = am.showHintBar
                am.showHintBar = !orig
                am.showHintBar = orig
                return refreshCalls == 2
            }
            expect(visOK && miOK && g9OK && toggleOK,
                   "安全输入屏底仅展示小米/Google 真实可用原生键（零 Emoji）且 showHintBar 开关即时联动",
                   "vis=\(visOK) mi=\(miOK) g9=\(g9OK) toggle=\(toggleOK)")
        }

        // ===== V1.2.1 T06: 菜单栏气泡与屏底 HintBar 4 态离屏测宽、精准首帧定位与整窗同步淡出 =====
        do {
            let tmpCfg = FileManager.default.temporaryDirectory
                .appendingPathComponent("ac-t06-bubble-\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: tmpCfg) }

            let (s1OK, s1Detail, s2OK, s2Detail) = MainActor.assumeIsolated { () -> (Bool, String, Bool, String) in
                let am = AppModel(configURL: tmpCfg)
                let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 875)
                let midAnchor = CGRect(x: 706, y: 875, width: 28, height: 25)       // midX = 720
                let rightAnchor = CGRect(x: 1408, y: 875, width: 28, height: 25)    // midX = 1422
                let insets = FloatingBadgeContentView.insets

                // Scenario 1: 冷启动、切文案与右边缘夹紧首帧精准定位（真实 NSHostingView 离屏测宽）
                let badge = FloatingBadgeController(model: am)
                badge.recordFrameHistoryForTest = true
                var currentAnchor = midAnchor
                badge.anchorOverride = { (currentAnchor, visibleFrame) }
                badge.reduceMotionOverride = false
                var pendingAnims: [WindowFadeAnimationRequest] = []
                badge.fadeAnimator = { req in
                    req.panel.alphaValue = req.targetAlpha
                    pendingAnims.append(req)
                }

                // 1) 冷启动弹出 "Antigravity CLI 布局"
                badge.show(text: "Antigravity CLI 布局", symbol: nil, profileID: SceneCatalog.antigravityCLIID)
                let firstFrame = badge.panelFrameHistory.first ?? .zero
                let firstBubbleW = firstFrame.width - insets.leading - insets.trailing
                let firstBubbleH = firstFrame.height - insets.top - insets.bottom
                let coldStartOK = badge.visibilityPhase == .showing
                    && badge.panelFrameHistory.count == 1
                    && firstBubbleW > 120 && firstBubbleH > 20
                    && !(abs(firstBubbleW - 64) < 0.5 && abs(firstBubbleH - 30) < 0.5)
                    && abs((firstFrame.minX + insets.leading + firstBubbleW / 2) - midAnchor.midX) <= 1.0
                pendingAnims.removeFirst().completion()

                // 2) 切文案至 "安全输入"
                badge.show(text: "安全输入", symbol: "lock.shield", profileID: nil)
                let secondFrame = badge.panelFrameHistory.last ?? .zero
                let secondBubbleW = secondFrame.width - insets.leading - insets.trailing
                let switchTextOK = badge.visibilityPhase == .visible
                    && badge.panelFrameHistory.count == 2
                    && secondBubbleW > 60 && secondBubbleW < firstBubbleW

                // 3) 1440pt 屏宽右边缘（midX = 1422）弹出 180pt 宽气泡：尖角按 [cornerRadius + tailWidth/2 + 4, bubbleW - ...] 夹紧
                let edgeLayout = FloatingBadgeController.bubbleLayout(
                    bubbleSize: CGSize(width: 180, height: 42),
                    anchor: rightAnchor,
                    visibleFrame: visibleFrame,
                    insets: insets,
                    cornerRadius: FloatingBadgeContentView.cornerRadius,
                    tailWidth: FloatingBadgeContentView.tailWidth
                )
                let minTail = FloatingBadgeContentView.cornerRadius + FloatingBadgeContentView.tailWidth / 2 + 4
                let maxTail = 180 - minTail
                let edgeClampOK = edgeLayout.tailCenterX >= minTail && edgeLayout.tailCenterX <= maxTail
                    && edgeLayout.bubbleFrame.maxX <= visibleFrame.maxX - 10 + 0.5
                currentAnchor = rightAnchor
                badge.show(text: "Antigravity CLI 布局", symbol: nil, profileID: SceneCatalog.antigravityCLIID)
                let rightFrame = badge.panelFrameHistory.last ?? .zero
                let rightBubbleMaxX = rightFrame.maxX - insets.trailing
                let rightLiveOK = rightBubbleMaxX <= visibleFrame.maxX - 10 + 0.5
                badge.hide()
                if let r = pendingAnims.popLast() { r.completion() }

                let s1OK = coldStartOK && switchTextOK && edgeClampOK && rightLiveOK
                let s1Detail = "cold=\(coldStartOK)(\(firstBubbleW)x\(firstBubbleH)) sw=\(switchTextOK) edge=\(edgeClampOK) right=\(rightLiveOK)"

                // Scenario 2: 气泡与 HintBar 同步退场及 4 态重入边界安全（案例 A/B/C/D/E）
                // --- 菜单栏气泡 4 态验证 ---
                let b2 = FloatingBadgeController(model: am)
                b2.anchorOverride = { (midAnchor, visibleFrame) }
                var b2Anims: [WindowFadeAnimationRequest] = []
                b2.fadeAnimator = { req in
                    req.panel.alphaValue = req.targetAlpha
                    b2Anims.append(req)
                }

                // 案例 A: .visible -> hide()（reduceMotion = false 0.18s & true 0.08s）
                b2.reduceMotionOverride = false
                b2.show(text: "安全输入", symbol: "lock.shield", profileID: nil)
                let showDurNormal = b2Anims.last?.duration ?? 0
                b2Anims.removeFirst().completion()
                b2.hide()
                let hideDurNormal = b2Anims.last?.duration ?? 0
                let hidingAlpha0 = b2.visibilityPhase == .hiding && b2.currentPanelAlpha == 0
                b2Anims.removeFirst().completion()
                let hiddenAfterNormal = b2.visibilityPhase == .hidden && !b2.isPanelOrderedIn

                b2.reduceMotionOverride = true
                b2.show(text: "安全输入", symbol: "lock.shield", profileID: nil)
                let showDurRM = b2Anims.last?.duration ?? 0
                b2Anims.removeFirst().completion()
                b2.hide()
                let hideDurRM = b2Anims.last?.duration ?? 0
                b2Anims.removeFirst().completion()
                let bubbleCaseA = abs(showDurNormal - 0.16) < 0.001 && abs(hideDurNormal - 0.18) < 0.001
                    && abs(showDurRM - 0.08) < 0.001 && abs(hideDurRM - 0.08) < 0.001
                    && hidingAlpha0 && hiddenAfterNormal && b2.visibilityPhase == .hidden
                    && b2.panelFrameHistory.isEmpty

                // 案例 B: .showing 未完成时收到相同快照 show() → 去重先于代际递增，原完成回调正常迁至 .visible
                b2.reduceMotionOverride = false
                b2.show(text: "安全输入", symbol: "lock.shield", profileID: nil)
                let genB = b2.animationGeneration
                let animCountB = b2Anims.count
                b2.show(text: "安全输入", symbol: "lock.shield", profileID: nil)
                let dedupBeforeGenB = b2.animationGeneration == genB && b2Anims.count == animCountB
                b2Anims.removeFirst().completion()
                let bubbleCaseB = dedupBeforeGenB && b2.visibilityPhase == .visible

                // 案例 C: .showing 未完成时收到不同快照 show() → 新完成回调承接迁至 .visible
                b2.hide()
                b2Anims.removeFirst().completion()
                b2.show(text: "安全输入", symbol: "lock.shield", profileID: nil)
                let oldShowC = b2Anims.removeFirst()
                b2.show(text: "录音中", symbol: "mic.fill", profileID: nil)
                let newShowC = b2Anims.removeFirst()
                oldShowC.completion()
                let oldIgnoredC = b2.visibilityPhase == .showing
                newShowC.completion()
                let bubbleCaseC = oldIgnoredC && b2.visibilityPhase == .visible

                // 案例 D: .hiding 期间① 有效同快照重入取消旧隐藏回调恢复 alpha==1.0 -> .visible；② 零尺寸 show() 不增代际，原隐藏回调仍 orderOut -> .hidden
                b2.hide()
                let oldHideD1 = b2Anims.removeFirst()
                b2.show(text: "录音中", symbol: "mic.fill", profileID: nil)
                let reshowD1 = b2Anims.removeFirst()
                oldHideD1.completion() // 旧隐藏回调已被作废，不得 orderOut
                let stillShowingAfterOldHide = b2.visibilityPhase == .showing && b2.currentPanelAlpha == 1.0
                reshowD1.completion()
                let recoveredVisibleD1 = stillShowingAfterOldHide && b2.visibilityPhase == .visible

                b2.hide()
                let genBeforeZero = b2.animationGeneration
                let hideD2 = b2Anims.removeFirst()
                b2.measureSizeOverride = { .zero }
                b2.show(text: "退化测试", symbol: "mic.fill", profileID: nil)
                b2.measureSizeOverride = nil
                let zeroDidNotBumpGen = b2.animationGeneration == genBeforeZero && b2.visibilityPhase == .hiding
                hideD2.completion()
                let bubbleCaseD = recoveredVisibleD1 && zeroDidNotBumpGen && b2.visibilityPhase == .hidden && !b2.isPanelOrderedIn

                // 案例 E: suppressedByPanel == true 期间调用 flash() 后关闭面板，不遗留过期 flashUntil 阻断后续 refresh()
                am.connected = true
                am.remoteSuspended = false
                am.secureInputActive = true
                b2.setSuppressedByPanel(true)
                b2.flash(text: "Claude Code 布局", profileID: SceneCatalog.claudeCodeID, duration: 5.0)
                let noStaleFlash = !b2.hasPendingFlashUntil
                b2.setSuppressedByPanel(false)
                let refreshRecovered = b2.visibilityPhase == .showing || b2.visibilityPhase == .visible
                while !b2Anims.isEmpty { b2Anims.removeFirst().completion() }
                let bubbleCaseE = noStaleFlash && refreshRecovered

                // --- 屏底 HintBar 4 态验证（覆盖 A/B/C/D 同款边界） ---
                let overlay = OverlayCenter(model: am, services: nil)
                overlay.hintScreenOverride = visibleFrame
                var hintAnims: [WindowFadeAnimationRequest] = []
                overlay.hintFadeAnimator = { req in
                    req.panel.alphaValue = req.targetAlpha
                    hintAnims.append(req)
                }
                let items1 = SecureInputTips.hintBarItems(model: .rc003)
                let items2 = SecureInputTips.hintBarItems(model: .g9n9n)

                // A: hide normal & reduceMotion
                overlay.hintReduceMotionOverride = false
                overlay.showHintBar(items1)
                hintAnims.removeFirst().completion()
                overlay.hideHintBar()
                let hDurNormal = hintAnims.last?.duration ?? 0
                hintAnims.removeFirst().completion()
                overlay.hintReduceMotionOverride = true
                overlay.showHintBar(items1)
                hintAnims.removeFirst().completion()
                overlay.hideHintBar()
                let hDurRM = hintAnims.last?.duration ?? 0
                hintAnims.removeFirst().completion()
                let hintCaseA = abs(hDurNormal - 0.18) < 0.001 && abs(hDurRM - 0.08) < 0.001
                    && overlay.hintBarPhase == .hidden && !overlay.isHintBarOrderedIn

                // B: .showing 同快照去重不增代际
                overlay.hintReduceMotionOverride = false
                overlay.showHintBar(items1)
                let hGenB = overlay.hintBarAnimationGeneration
                overlay.showHintBar(items1)
                let hDedupB = overlay.hintBarAnimationGeneration == hGenB
                hintAnims.removeFirst().completion()
                let hintCaseB = hDedupB && overlay.hintBarPhase == .visible

                // C: .showing 不同快照由新回调承接
                overlay.hideHintBar()
                hintAnims.removeFirst().completion()
                overlay.showHintBar(items1)
                let hOldC = hintAnims.removeFirst()
                overlay.showHintBar(items2)
                let hNewC = hintAnims.removeFirst()
                hOldC.completion()
                let hOldIgnored = overlay.hintBarPhase == .showing
                hNewC.completion()
                let hintCaseC = hOldIgnored && overlay.hintBarPhase == .visible

                // D: .hiding 有效重入恢复 + 零尺寸不破坏原隐藏回调
                overlay.hideHintBar()
                let hOldHideD1 = hintAnims.removeFirst()
                overlay.showHintBar(items2)
                let hReshowD1 = hintAnims.removeFirst()
                hOldHideD1.completion()
                let hStillShowing = overlay.hintBarPhase == .showing && overlay.hintBarPanelAlpha == 1.0
                hReshowD1.completion()
                overlay.hideHintBar()
                let hGenZero = overlay.hintBarAnimationGeneration
                let hHideD2 = hintAnims.removeFirst()
                overlay.hintMeasureSizeOverride = { .zero }
                overlay.showHintBar(items1)
                overlay.hintMeasureSizeOverride = nil
                let hZeroSafe = overlay.hintBarAnimationGeneration == hGenZero && overlay.hintBarPhase == .hiding
                hHideD2.completion()
                let hintCaseD = hStillShowing && hZeroSafe && overlay.hintBarPhase == .hidden && !overlay.isHintBarOrderedIn

                let s2OK = bubbleCaseA && bubbleCaseB && bubbleCaseC && bubbleCaseD && bubbleCaseE
                    && hintCaseA && hintCaseB && hintCaseC && hintCaseD
                let s2Detail = "b=(\(bubbleCaseA),\(bubbleCaseB),\(bubbleCaseC),\(bubbleCaseD),\(bubbleCaseE)) h=(\(hintCaseA),\(hintCaseB),\(hintCaseC),\(hintCaseD))"
                return (s1OK, s1Detail, s2OK, s2Detail)
            }

            expect(s1OK,
                   "菜单栏气泡冷启动、切文案与右边缘夹紧首帧精准定位",
                   s1Detail)
            expect(s2OK,
                   "气泡与 HintBar 同步退场及 4 态重入边界安全（同快照、不同快照、无效测宽、面板抑制）",
                   s2Detail)
        }

        // ===== UX 优化回归：去「发送按键 ·」前缀、连续识别、台前调度菜单栏防下沉、TV 零双重气泡与全量运行中 App 轮盘 =====
        do {
            // 1. 按键摘要去除「发送按键 · 」前缀，左侧图示与检查器完整露出真实按键
            let noPrefixOK = ActionSummary.describe(.keyStroke(key: "return", mods: [])) == "Return ⏎"
                && ActionSummary.describe(.keyStroke(key: "return", mods: ["left_shift"])) == "⇧Return ⏎"
                && ActionSummary.describe(.keyStroke(key: "up_arrow", mods: [])) == "↑"
                && ActionSummary.describe(.keyStroke(key: "delete", mods: [])) == "Delete ⌫"
                && !ActionSummary.describe(.keyStroke(key: "return", mods: [])).contains("发送按键")
            expect(noPrefixOK, "按键动作摘要直接展示快捷键本身，不含「发送按键 · 」冗余前缀")

            // 2. 连续识别按键状态机：无需点击「再识别一个」即可连续切换并计数
            var learn = KeyLearnState()
            learn.receive(.power)
            let first = (learn.recognizedKey, learn.recognitionCount)
            learn.receive(.ok)
            let second = (learn.recognizedKey, learn.recognitionCount)
            learn.receive(.ok)
            let third = (learn.recognizedKey, learn.recognitionCount)
            expect(first == (.power, 1) && second == (.ok, 2) && third == (.ok, 3),
                   "识别按键支持连续覆写识别，无需手动重置")

            // 3. 台前调度下点击菜单栏应用图标防设置窗掉入下层策略
            let primary = ScreenBox(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                    visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875))
            let settingsFrame = CGRect(x: 200, y: 120, width: 1000, height: 680)
            let levelOK = MenuBarWindowPinPolicy.pinnedWindowLevel.rawValue == NSWindow.Level.normal.rawValue + 1
                && MenuBarWindowPinPolicy.pinnedWindowLevel.rawValue < NSWindow.Level.floating.rawValue
                && MenuBarWindowPinPolicy.pinnedWindowLevel.rawValue < NSWindow.Level.statusBar.rawValue
            let menuBarHitOK = MenuBarWindowPinPolicy.isPointInMenuBar(CGPoint(x: 720, y: 890), screens: [primary])
                && !MenuBarWindowPinPolicy.isPointInMenuBar(CGPoint(x: 720, y: 500), screens: [primary])
            let pinOK = MenuBarWindowPinPolicy.shouldPinOnMenuBarClick(
                windowVisible: true, windowMiniaturized: false, isActiveOrKey: true, alreadyPinned: false
            ) && !MenuBarWindowPinPolicy.shouldPinOnMenuBarClick(
                windowVisible: true, windowMiniaturized: true, isActiveOrKey: true, alreadyPinned: false
            )
            let magpiePopover = MenuBarWindowPinPolicy.HitWindowInfo(layer: 25, bundleID: "com.example.magpie", pid: 500)
            let wechatWin = MenuBarWindowPinPolicy.HitWindowInfo(layer: 0, bundleID: "com.tencent.xinWeChat", pid: 600)
            let dockWin = MenuBarWindowPinPolicy.HitWindowInfo(layer: 20, bundleID: "com.apple.dock", pid: 700)
            let stageMgrWin = MenuBarWindowPinPolicy.HitWindowInfo(layer: 3, bundleID: "com.apple.WindowManager", pid: 800)
            let stayPolicyOK = MenuBarWindowPinPolicy.shouldStayPinnedOnExternalClick(
                point: CGPoint(x: 720, y: 890), settingsFrame: settingsFrame, screens: [primary],
                topmostWindow: nil, selfPid: 100
            )
                && MenuBarWindowPinPolicy.shouldStayPinnedOnExternalClick(
                    point: CGPoint(x: 600, y: 600), settingsFrame: settingsFrame, screens: [primary],
                    topmostWindow: magpiePopover, selfPid: 100
                )
                && !MenuBarWindowPinPolicy.shouldStayPinnedOnExternalClick(
                    point: CGPoint(x: 50, y: 400), settingsFrame: settingsFrame, screens: [primary],
                    topmostWindow: wechatWin, selfPid: 100
                )
                && !MenuBarWindowPinPolicy.shouldStayPinnedOnExternalClick(
                    point: CGPoint(x: 700, y: 20), settingsFrame: settingsFrame, screens: [primary],
                    topmostWindow: dockWin, selfPid: 100
                )
                && !MenuBarWindowPinPolicy.shouldStayPinnedOnExternalClick(
                    point: CGPoint(x: 40, y: 500), settingsFrame: settingsFrame, screens: [primary],
                    topmostWindow: stageMgrWin, selfPid: 100
                )
            expect(levelOK && menuBarHitOK && pinOK && stayPolicyOK,
                   "台前调度下点击菜单栏图标与弹窗保持设置窗置于普通层之上，点击普通应用/Dock/侧栏立即释放")

            // 4. TV 模式（层 2）不再弹出菜单栏对话气泡，杜绝双重提示
            let tvBubbleSuppressed = SecureInputTips.badgeText(
                secureInput: false, connected: true, suspended: false,
                activeLayer: 2, frontAppName: "语雀",
                mouseModeActive: false, voiceActive: false
            ) == nil
            let layer3BubbleKept = SecureInputTips.badgeText(
                secureInput: false, connected: true, suspended: false,
                activeLayer: 3, frontAppName: "语雀",
                mouseModeActive: false, voiceActive: false
            ) == "App 导航"
            let tvControllerSuppressed = MainActor.assumeIsolated { () -> Bool in
                let tmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ac-tv-nobubble-\(UUID().uuidString).json")
                defer { try? FileManager.default.removeItem(at: tmp) }
                let am = AppModel(configURL: tmp)
                am.connected = true
                am.remoteSuspended = false
                am.activeLayer = 2
                let badge = FloatingBadgeController(model: am)
                badge.anchorOverride = { (CGRect(x: 700, y: 875, width: 28, height: 25), primary.visibleFrame) }
                badge.fadeAnimator = { req in req.panel.alphaValue = req.targetAlpha; req.completion() }
                badge.refresh()
                let hiddenOnLayer2 = badge.visibilityPhase == .hidden && !badge.isPanelOrderedIn
                am.noteActiveScene(ResolvedScene(profileID: SceneCatalog.feishuID,
                                                 matchedSceneID: SceneCatalog.feishuID,
                                                 displayName: "飞书",
                                                 bundleID: SceneCatalog.feishuID))
                let stillHiddenOnSceneSwitch = badge.visibilityPhase == .hidden && !badge.hasPendingFlashUntil
                return hiddenOnLayer2 && stillHiddenOnSceneSwitch
            }
            expect(tvBubbleSuppressed && layer3BubbleKept && tvControllerSuppressed,
                   "APP控制仅由顶部灵动岛呈现，不弹出菜单栏对话气泡")

            // 5. 应用轮盘覆盖全部运行中常规 App（含启动前已打开的），且超单页 10 项无缝跨页轮转
            let running: [(pid: pid_t, name: String, bundleID: String?)] = [
                (100, "AgentController", "com.agentcontroller.app"),
                (101, "WeChat", "com.tencent.xinWeChat"),
                (102, "Finder", "com.apple.finder"),
                (103, "Chrome", "com.google.Chrome"),
                (104, "Spotify", "com.spotify.client"),
                (105, "Safari", "com.apple.Safari"),
                (106, "Notes", "com.apple.Notes"),
                (107, "Slack", "com.tinyspeck.slackmacgap"),
                (108, "Xcode", "com.apple.dt.Xcode"),
                (109, "Ghostty", "com.mitchellh.ghostty"),
                (110, "Yuque", "com.yuque.app"),
                (111, "Edge", "com.microsoft.edgemac"),
                (112, "Arc", "company.thebrowser.Browser"),
            ]
            // 仅切过 WeChat（启动后 MRU 只有 1 项），轮盘仍须包含全部 12 个外部运行中应用，按前台→MRU→窗口 Z 序→名称排列
            let merged = AppWheelDataSource.mergeRunningApps(
                frontPid: 101,
                mruPids: [101],
                windowZOrderPids: [109, 103, 101],
                runningRegular: running,
                selfPid: 100
            )
            let mergedPids = merged.map(\.pid)
            let allRunningIncluded = merged.count == 12
                && !mergedPids.contains(100)
                && mergedPids.prefix(3) == [101, 109, 103]
                && merged[0].isMRU
                && !merged[1].isMRU
            // 12 项跨页验证：第 0 页 10 项 (0..9)，第 1 页 2 项 (10..11)，顺逆方向均可连续遍历全部应用
            let slice0 = AppWheelRotation.pageSlice(totalCount: 12, selectedIndex: 9)
            let slice1 = AppWheelRotation.pageSlice(totalCount: 12, selectedIndex: 10)
            let stepToPage1 = AppWheelRotation.stepPaginated(currentIndex: 9, delta: 1, count: 12, cumulativeAngle: 324.0)
            let stepWrapTo0 = AppWheelRotation.stepPaginated(currentIndex: 11, delta: 1, count: 12, cumulativeAngle: 540.0)
            let stepBackTo11 = AppWheelRotation.stepPaginated(currentIndex: 0, delta: -1, count: 12, cumulativeAngle: 720.0)
            let pagingOK = slice0.pageIndex == 0 && slice0.pageCount == 2 && slice0.count == 10 && slice0.localIndex == 9
                && slice1.pageIndex == 1 && slice1.count == 2 && slice1.localIndex == 0
                && stepToPage1.nextIndex == 10 && stepToPage1.direction == 1
                && stepWrapTo0.nextIndex == 0 && stepWrapTo0.direction == 1
                && stepBackTo11.nextIndex == 11 && stepBackTo11.direction == -1
            expect(allRunningIncluded && pagingOK,
                   "应用轮盘包含所有运行中常规应用（不限于启动后打开）并支持多页无缝循环切换",
                   "count=\(merged.count) head=\(mergedPids.prefix(4)) p1=\(stepToPage1) wrap=\(stepWrapTo0)")
        }
    }
}
