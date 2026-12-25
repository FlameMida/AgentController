import Foundation
import AVFoundation
import CoreAudio
import AudioToolbox

// 音频输出桥：把 ATVV 解码出的 16kHz Int16 单声道 PCM 实时播放到指定输出设备
// （默认精确绑定 BlackHole2ch_UID，目标设备缺失时拒绝启动，严禁回退至 Mac 扬声器外放）。

enum AudioBridgeError: Error, Equatable, LocalizedError {
    case targetDeviceUnavailable(AudioOutputTarget)
    case missingAudioUnit
    case bindDeviceFailed(OSStatus)
    case invalidSourceFormat

    var errorDescription: String? {
        switch self {
        case .targetDeviceUnavailable(let target):
            return "目标音频输出设备不可用（\(target)），已阻止回退到系统扬声器"
        case .missingAudioUnit:
            return "outputNode 无可用 audioUnit"
        case .bindDeviceFailed(let status):
            return "绑定输出设备失败 (\(status))"
        case .invalidSourceFormat:
            return "无法创建 16kHz PCM 源格式"
        }
    }
}

// MARK: - 线程安全环形缓冲（单生产者/单消费者，Float 样本）

// C1：被音频 render 回调（@Sendable 闭包）捕获，内部所有可变状态由 NSLock 保护，
// 故标注 @unchecked Sendable —— 由锁而非编译器保证并发安全。
private final class RingBuffer: @unchecked Sendable {
    private var storage: [Float]
    private let capacity: Int
    private var readIndex = 0
    private var writeIndex = 0
    private var fillCount = 0
    private let lock = NSLock()

    init(capacity: Int) {
        self.capacity = capacity
        self.storage = [Float](repeating: 0, count: capacity)
    }

    /// 写入样本，缓冲满则丢弃最旧的（保证实时性，宁可丢老数据不阻塞）。
    func write(_ samples: [Float]) {
        lock.lock()
        defer { lock.unlock() }
        for s in samples {
            storage[writeIndex] = s
            writeIndex = (writeIndex + 1) % capacity
            if fillCount == capacity {
                // 满了：覆盖，读指针跟进
                readIndex = (readIndex + 1) % capacity
            } else {
                fillCount += 1
            }
        }
    }

    /// 读取 count 个样本到 dst；不足部分补零（欠载不崩溃）。返回实际读到的有效样本数。
    @discardableResult
    func read(into dst: UnsafeMutablePointer<Float>, count: Int) -> Int {
        lock.lock()
        defer { lock.unlock() }
        let available = min(count, fillCount)
        for i in 0..<available {
            dst[i] = storage[readIndex]
            readIndex = (readIndex + 1) % capacity
        }
        fillCount -= available
        if available < count {
            for i in available..<count { dst[i] = 0 }
        }
        return available
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return fillCount
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        readIndex = 0
        writeIndex = 0
        fillCount = 0
    }
}

// MARK: - AudioBridge

/// 把 16kHz Int16 单声道 PCM 实时播放到指定输出设备。
///
/// C1：start/stop 的状态迁移在 @Sendable 闭包里捕获 self，可变状态统一由串行 stateQueue
/// 串起来（render 回调只碰 ring），因此标注 @unchecked Sendable —— 由 stateQueue 保证隔离。
final class AudioBridge: PCMSink, @unchecked Sendable {

    let target: AudioOutputTarget
    private let deviceResolver: @Sendable (AudioOutputTarget) -> AudioObjectID?
    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private let ring: RingBuffer
    private var sourceSampleRate: Double = 16000
    private var isRunning = false
    private var boundDeviceID: AudioObjectID?

    // C4/S12：所有 started/stopped 状态迁移都排到这条串行 queue，化解二者竞态；
    // 排空+停引擎的阻塞工作再甩到 workQueue，绝不阻塞调用线程。
    private let stateQueue = DispatchQueue(label: "com.agentcontroller.audiobridge.state")
    private let workQueue = DispatchQueue(label: "com.agentcontroller.audiobridge.work", qos: .userInitiated)
    /// 每次状态迁移自增；停机的后台排空完成后据此判断期间是否又来了新的 start（来了则取消停机）。
    private var generation = 0

    private let statusLock = NSLock()
    private var _lastStartError: AudioBridgeError?
    private var _acceptingWrites = false
    var lastStartError: AudioBridgeError? {
        statusLock.lock()
        defer { statusLock.unlock() }
        return _lastStartError
    }

    init(target: AudioOutputTarget = .deviceUID(CoreAudioDevices.blackHole2chUID),
         deviceResolver: @escaping @Sendable (AudioOutputTarget) -> AudioObjectID? = {
             CoreAudioDevices.findOutputDevice(target: $0)
         }) {
        self.target = target
        self.deviceResolver = deviceResolver
        // 4 秒 16kHz 环形缓冲
        self.ring = RingBuffer(capacity: 16000 * 4)
    }

    /// 按配置字符串构造（nil / "BlackHole" / "BlackHole 2ch" 均规范化为精确 UID 绑定）。
    convenience init(deviceName: String?) {
        self.init(target: AudioOutputTarget.forConfiguredName(deviceName))
    }

    /// 解析目标设备 ID；非 `.systemDefault` 且目标缺失时明确失败，绝不回退默认扬声器。
    func resolveTargetDeviceID() -> Result<AudioObjectID?, AudioBridgeError> {
        switch target {
        case .systemDefault:
            return .success(nil)
        case .deviceUID, .deviceNamePrefix:
            if let deviceID = deviceResolver(target) {
                return .success(deviceID)
            }
            return .failure(.targetDeviceUnavailable(target))
        }
    }

    // MARK: PCMSink

    func streamStarted(sampleRate: Double) {
        stateQueue.async { [self] in
            // S12：新的 start 使任何在途的停机失效（下方 stopped 的后台任务会据 generation 放弃）。
            generation += 1
            guard !isRunning else { return }
            sourceSampleRate = sampleRate
            ring.clear()
            // 若上一次 stop 的后台排空尚未真正停机，引擎仍在运行——先确认目标设备仍在位且 AudioObjectID 未漂移再复用。
            if engine.isRunning, sourceNode != nil {
                switch resolveTargetDeviceID() {
                case .failure(let err):
                    setLastStartError(err)
                    setAcceptingWrites(false)
                    stopEngineLocked()
                    NSLog("[AudioBridge] \(err.localizedDescription)")
                    return
                case .success(let resolvedID):
                    if resolvedID == boundDeviceID {
                        setLastStartError(nil)
                        isRunning = true
                        setAcceptingWrites(true)
                        NSLog("[AudioBridge] 复用运行中的引擎（取消上一次停机）")
                        return
                    }
                    // coreaudiod 重载导致设备 AudioObjectID 变更：销毁旧引擎重新绑定新设备 ID。
                    stopEngineLocked()
                }
            }
            do {
                try start()
                setLastStartError(nil)
                isRunning = true
                setAcceptingWrites(true)
            } catch let err as AudioBridgeError {
                setLastStartError(err)
                setAcceptingWrites(false)
                NSLog("[AudioBridge] \(err.localizedDescription)")
            } catch {
                setAcceptingWrites(false)
                NSLog("[AudioBridge] 启动失败: \(error)")
            }
        }
    }

    func write(_ samples: [Int16]) {
        // 未成功启动目标虚拟声卡时直接丢弃样本，避免无意义积压缓冲。
        guard isAcceptingWrites, !samples.isEmpty else { return }
        var floats = [Float](repeating: 0, count: samples.count)
        for i in 0..<samples.count {
            floats[i] = Float(samples[i]) / 32768.0
        }
        ring.write(floats)
    }

    func streamStopped() {
        // C4：调用线程只做一次非阻塞派发；排空+停引擎全部在后台执行。
        stateQueue.async { [self] in
            guard isRunning else { return }
            isRunning = false
            setAcceptingWrites(false)
            generation += 1
            let gen = generation

            workQueue.async { [self] in
                // 缓冲已有数据才需排空 + 尾巴；已空则直接停机，不做无谓 sleep。
                if ring.count > 0 {
                    let deadline = Date().addingTimeInterval(2.0)
                    while ring.count > 0 && Date() < deadline {
                        Thread.sleep(forTimeInterval: 0.02)
                    }
                    Thread.sleep(forTimeInterval: 0.2) // 200ms 尾巴，防截尾
                }
                // 回到状态 queue 真正停机：期间若来了新的 start（generation 变了），取消本次停机。
                stateQueue.async { [self] in
                    guard gen == generation else {
                        NSLog("[AudioBridge] 停机被新的 start 取消")
                        return
                    }
                    stopEngineLocked()
                }
            }
        }
    }

    /// 模式切离遥控器麦克风时立即切断输出：不等排空、清空缓冲并同步停机。
    func stopImmediately() {
        stateQueue.sync {
            generation += 1
            isRunning = false
            setAcceptingWrites(false)
            ring.clear()
            stopEngineLocked()
        }
    }

    /// 供自测同步等待 stateQueue 排空。
    func flushStateForTesting() -> Bool {
        stateQueue.sync { isRunning }
    }

    private func setLastStartError(_ err: AudioBridgeError?) {
        statusLock.lock()
        _lastStartError = err
        statusLock.unlock()
    }

    private func setAcceptingWrites(_ active: Bool) {
        statusLock.lock()
        _acceptingWrites = active
        statusLock.unlock()
    }

    private var isAcceptingWrites: Bool {
        statusLock.lock()
        defer { statusLock.unlock() }
        return _acceptingWrites
    }

    private func stopEngineLocked() {
        if engine.isRunning {
            engine.stop()
        }
        if let node = sourceNode {
            engine.detach(node)
            sourceNode = nil
        }
        // 重置 AVAudioEngine 释放底层 CoreAudio HAL IOUnit，避免虚拟声卡持续处于占用态。
        engine.reset()
        boundDeviceID = nil
    }

    // MARK: 引擎搭建

    private func start() throws {
        // 严格隔离：先验证并绑定目标设备，目标缺失直接抛错中止，绝不回退默认扬声器。
        let resolvedDeviceID: AudioObjectID?
        switch resolveTargetDeviceID() {
        case .failure(let err):
            throw err
        case .success(let maybeID):
            resolvedDeviceID = maybeID
            if let deviceID = maybeID {
                try bindOutputDevice(deviceID)
            }
        }
        boundDeviceID = resolvedDeviceID

        let output = engine.outputNode
        let outputFormat = output.outputFormat(forBus: 0)
        let outputSampleRate = outputFormat.sampleRate > 0 ? outputFormat.sampleRate : 48000

        // 源节点声明为源采样率（16k）单声道 float；engine 自动把 16k→输出设备采样率做上采样。
        guard let srcFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sourceSampleRate,
            channels: 1,
            interleaved: false
        ) else {
            throw AudioBridgeError.invalidSourceFormat
        }

        let ringRef = ring
        let node = AVAudioSourceNode(format: srcFormat) { _, _, frameCount, audioBufferList in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let n = Int(frameCount)
            if let mData = abl[0].mData {
                let ptr = mData.assumingMemoryBound(to: Float.self)
                ringRef.read(into: ptr, count: n)
            }
            return noErr
        }
        self.sourceNode = node
        engine.attach(node)

        let connectFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: outputSampleRate,
            channels: 1,
            interleaved: false
        )
        engine.connect(node, to: engine.mainMixerNode, format: connectFormat)

        // S9：引擎启动失败时回滚已 attach 的节点，避免残留半初始化状态污染下次 start。
        do {
            try engine.start()
        } catch {
            engine.detach(node)
            sourceNode = nil
            throw error
        }
    }

    /// 把 engine.outputNode 底层的 AUHAL 绑定到指定 CoreAudio 设备。
    private func bindOutputDevice(_ deviceID: AudioObjectID) throws {
        guard let au = engine.outputNode.audioUnit else {
            throw AudioBridgeError.missingAudioUnit
        }
        var dev = deviceID
        let status = AudioUnitSetProperty(
            au,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &dev,
            UInt32(MemoryLayout<AudioObjectID>.size)
        )
        guard status == noErr else {
            throw AudioBridgeError.bindDeviceFailed(status)
        }
    }

    // MARK: 静态枚举与自检

    /// 枚举所有输出设备名（给 CLI --list-audio-devices 用）。
    static func listOutputDevices() -> [String] {
        CoreAudioDevices.outputDeviceNames()
    }

    static func selfCheck(into ctx: TestContext) {
        let missingTarget = AudioOutputTarget.deviceUID(CoreAudioDevices.blackHole2chUID)
        let bridge = AudioBridge(target: missingTarget, deviceResolver: { _ in nil })
        let resolved = bridge.resolveTargetDeviceID()
        bridge.streamStarted(sampleRate: 16000)
        bridge.write([1200, -1200, 3000])
        let running = bridge.flushStateForTesting()
        let startErr = bridge.lastStartError
        bridge.stopImmediately()

        let targetsOK = AudioOutputTarget.forConfiguredName(nil) == missingTarget
            && AudioOutputTarget.forConfiguredName("BlackHole 2ch") == missingTarget
            && AudioOutputTarget.forConfiguredName("BlackHole") == missingTarget
            && AudioOutputTarget.forConfiguredName("") == .systemDefault
            && AudioOutputTarget.forConfiguredName("VB-Cable") == .deviceNamePrefix("VB-Cable")

        ctx.expect(resolved == .failure(.targetDeviceUnavailable(missingTarget))
                   && !running
                   && startErr == .targetDeviceUnavailable(missingTarget)
                   && targetsOK,
                   "BlackHole 未安装时启动语音流不外放",
                   detail: "resolved=\(resolved) running=\(running) err=\(String(describing: startErr)) targetsOK=\(targetsOK)")
    }
}

// MARK: - WAVSink（调试用）

/// 把整段流写成 16-bit 单声道 WAV 文件（streamStopped 时落盘）。
final class WAVSink: PCMSink {
    private let url: URL
    private var sampleRate: Double = 16000
    private var samples: [Int16] = []
    private let lock = NSLock()

    init(url: URL) {
        self.url = url
    }

    func streamStarted(sampleRate: Double) {
        lock.lock()
        defer { lock.unlock() }
        self.sampleRate = sampleRate
        samples.removeAll(keepingCapacity: true)
    }

    func write(_ samples: [Int16]) {
        lock.lock()
        defer { lock.unlock() }
        self.samples.append(contentsOf: samples)
    }

    func streamStopped() {
        lock.lock()
        let snapshot = samples
        let sr = sampleRate
        lock.unlock()
        do {
            try Self.writeWAV(samples: snapshot, sampleRate: sr, to: url)
        } catch {
            NSLog("[WAVSink] 写文件失败: \(error)")
        }
    }

    /// 手写 44 字节 WAV 头 + PCM 数据。
    private static func writeWAV(samples: [Int16], sampleRate: Double, to url: URL) throws {
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = UInt32(sampleRate) * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let dataSize = UInt32(samples.count * MemoryLayout<Int16>.size)
        let chunkSize = 36 + dataSize

        var data = Data()
        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: Array("RIFF".utf8))
        appendLE(chunkSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        appendLE(UInt32(16))                    // fmt chunk 大小
        appendLE(UInt16(1))                     // PCM
        appendLE(channels)
        appendLE(UInt32(sampleRate))
        appendLE(byteRate)
        appendLE(blockAlign)
        appendLE(bitsPerSample)
        data.append(contentsOf: Array("data".utf8))
        appendLE(dataSize)
        for s in samples { appendLE(s) }

        try data.write(to: url)
    }
}

// MARK: - TeeSink（广播）

/// 把 PCM 事件广播到多个 sink。
final class TeeSink: PCMSink {
    private let sinks: [PCMSink]

    init(_ sinks: [PCMSink]) {
        self.sinks = sinks
    }

    func streamStarted(sampleRate: Double) { sinks.forEach { $0.streamStarted(sampleRate: sampleRate) } }
    func write(_ samples: [Int16]) { sinks.forEach { $0.write(samples) } }
    func streamStopped() { sinks.forEach { $0.streamStopped() } }
}
