import AppKit
import CoreGraphics
import ModelIO
import SceneKit
import SceneKit.ModelIO
import SwiftUI
import simd

/// 3D 遥控器视角预设。
enum Remote3DCameraPreset: String, CaseIterable, Equatable, Sendable {
    case threeQuarter
    case front
    case side
    case back

    var title: String {
        switch self {
        case .threeQuarter: return "立体 3/4"
        case .front:        return "正面"
        case .side:         return "侧视"
        case .back:         return "背面"
        }
    }

    var systemImage: String {
        switch self {
        case .threeQuarter: return "cube"
        case .front:        return "rectangle.portrait"
        case .side:         return "sidebar.right"
        case .back:         return "arrow.uturn.backward"
        }
    }
}

/// 共面 3D 标注卡数据项（遵循 DESIGN.md 统一配色原则）。
struct CoplanarCalloutItem: Equatable, Sendable {
    enum Side: Equatable, Sendable { case left, right }

    let key: RemoteKey
    let side: Side
    let name: String
    let value: String
    let isUnset: Bool
    let isOverride: Bool
}

/// 共面 3D 标注纯几何布局、背面淡出与 UV 点击命中计算。
enum CoplanarAnnotationLayout {
    struct PlacedCard: Equatable, Sendable {
        let key: RemoteKey
        let side: CoplanarCalloutItem.Side
        let rect: CGRect
        let anchorPoint: CGPoint
        let attachPoint: CGPoint
        let elbowPoint: CGPoint
    }

    /// 按场景返回共面标注卡宽（全屏 178px / 内嵌 148px，独立于深浅色外观）。
    static func cardWidth(isFullscreen: Bool) -> CGFloat {
        isFullscreen ? 178 : 148
    }

    /// 14 轮对称松弛排布，确保同侧卡片纵向间距不小于 minGap 且不出画布边界。
    static func relaxVertical(_ targets: [CGFloat], minY: CGFloat, maxY: CGFloat, minGap: CGFloat) -> [CGFloat] {
        guard !targets.isEmpty else { return [] }
        let indexed = targets.enumerated().sorted { $0.element < $1.element }
        var ys = indexed.map { min(maxY, max(minY, $0.element)) }
        let usableSpan = max(0, maxY - minY)
        let effectiveGap = ys.count > 1 ? min(minGap, usableSpan / CGFloat(ys.count - 1)) : minGap

        for _ in 0..<14 {
            if ys.count > 1 {
                for i in 1..<ys.count {
                    let diff = ys[i] - ys[i - 1]
                    if diff < effectiveGap {
                        let push = (effectiveGap - diff) * 0.5
                        ys[i - 1] -= push
                        ys[i] += push
                    }
                }
            }
            for i in 0..<ys.count {
                ys[i] = min(maxY, max(minY, ys[i]))
            }
        }

        var result = Array(repeating: CGFloat(0), count: targets.count)
        for (sortedIdx, orig) in indexed.enumerated() {
            result[orig.offset] = ys[sortedIdx]
        }
        return result
    }

    /// 背面淡出透明度：相机方向与正面法线点积 >= 0.24 为 1.0，<= 0.06（约 83°）完全隐藏为 0.0。
    static func backfaceOpacity(frontDot: Double) -> Double {
        if frontDot <= 0.06 { return 0.0 }
        if frontDot >= 0.24 { return 1.0 }
        return (frontDot - 0.06) / 0.18
    }

    /// UV 坐标（u: 0..1 左到右, v: 0..1 上到下）命中共面标注卡。
    static func hitTestCard(uv: CGPoint, cards: [PlacedCard], sheetSize: CGSize) -> RemoteKey? {
        guard sheetSize.width > 0, sheetSize.height > 0 else { return nil }
        let pt = CGPoint(x: uv.x * sheetSize.width, y: uv.y * sheetSize.height)
        return cards.first(where: { $0.rect.contains(pt) })?.key
    }

    /// 按遥控器物理排布为每个键分配均衡的左右标注侧（13 键 6/7，15 键 7/8）。
    static func defaultSide(for key: RemoteKey, model: RemoteModel) -> CoplanarCalloutItem.Side {
        switch model {
        case .rc003, .rc001, .generic:
            let left: Set<RemoteKey> = [.power, .up, .left, .back, .home, .menu]
            return left.contains(key) ? .left : .right
        case .g9n9n:
            let left: Set<RemoteKey> = [.up, .left, .down, .back, .home, .youtube, .power]
            return left.contains(key) ? .left : .right
        case .gy3le:
            let left: Set<RemoteKey> = [.up, .left, .back, .voice, .mute, .youtube, .power]
            return left.contains(key) ? .left : .right
        }
    }
}

/// 原生 SceneKit 3D 遥控器控制器（MDLAsset 满材质加载、多材质键体高亮与共面 SCNPlane 标注）。
final class Remote3DController: NSObject, SCNSceneRendererDelegate {

    private struct OriginalMaterialSnapshot {
        let diffuse: Any?
        let emission: Any?
        let emissionIntensity: CGFloat
    }

    let scene = SCNScene()
    private(set) var loadedModel: RemoteModel?

    private let cameraNode = SCNNode()
    private var modelContainer: SCNNode?
    private let renderStateLock = NSLock()
    private var annotationNode: SCNNode?
    private var annotationsActive = false
    private var annotationPlaneSize = CGSize(width: 148, height: 154)
    private var annotationSheetPixels = CGSize(width: 474, height: 493)
    private var placedCards: [CoplanarAnnotationLayout.PlacedCard] = []

    private var manifestEntry: Remote3DManifestEntry?
    private var modelOffset = SCNVector3Zero
    private var modelSize = SCNVector3(35, 138, 8.9)
    private var modelFrontZ: CGFloat = 4.5

    private var keyBodyNodes: [RemoteKey: [SCNNode]] = [:]
    private var hitNodeToKey: [ObjectIdentifier: RemoteKey] = [:]
    private var origMaterials: [ObjectIdentifier: [OriginalMaterialSnapshot]] = [:]
    private var silkInitialDiffuse: [String: Any?] = [:]
    private var silkNodesByName: [String: SCNNode] = [:]
    private var lastAudit: (keyCount: Int, zeroMaterialCount: Int) = (0, 0)

    private var selectedKey: RemoteKey?
    private var flashingKey: RemoteKey?
    private var hoveredKey: RemoteKey?

    private struct OrbitAnimation {
        var startTime: TimeInterval?
        let duration: TimeInterval
        let fromR: Double, toR: Double
        let fromOrientation: simd_quatd
        let toOrientation: simd_quatd
    }

    // 相机局部四元数轨球状态：相对屏幕坐标系做增量旋转，任意仰角/倒置下拖动方向永不反向、无万向节锁。
    private var orbitRadius: Double = 310
    private var orbitOrientation: simd_quatd = Remote3DController.orientationForSpherical(theta: -0.14, phi: .pi / 2 - 0.06)
    private var activeOrbitAnim: OrbitAnimation?
    /// 关联的 SCNView（动画期间临时打开 isPlaying 驱动渲染循环，结束后关闭保持空闲零开销）。
    weak var attachedView: SCNView?
    var distanceScale: Double = 2.24

    static func orientationForSpherical(theta: Double, phi: Double) -> simd_quatd {
        let qYaw = simd_quatd(angle: theta, axis: SIMD3<Double>(0, 1, 0))
        let qPitch = simd_quatd(angle: phi - .pi / 2, axis: SIMD3<Double>(1, 0, 0))
        return simd_normalize(qYaw * qPitch)
    }

    /// 供自测核验当前相机四元数朝向。
    var currentOrbitOrientation: simd_quatd {
        renderStateLock.lock()
        defer { renderStateLock.unlock() }
        return orbitOrientation
    }

    /// 供自测核验是否存在进行中的视角切换动画。
    var hasActiveOrbitAnimation: Bool {
        renderStateLock.lock()
        defer { renderStateLock.unlock() }
        return activeOrbitAnim != nil
    }

    override init() {
        super.init()
        setupCameraAndLights()
    }

    // MARK: - 棚拍灯光与环境

    private func setupCameraAndLights() {
        let cam = SCNCamera()
        cam.fieldOfView = 28
        cam.zNear = 1
        cam.zFar = 2500
        cam.wantsHDR = false
        cameraNode.camera = cam
        scene.rootNode.addChildNode(cameraNode)

        if let envImg = Self.makeStudioEnvironmentImage() {
            scene.lightingEnvironment.contents = envImg
            scene.lightingEnvironment.intensity = 0.88
        }

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.color = NSColor(white: 0.92, alpha: 1)
        ambient.light?.intensity = 190
        scene.rootNode.addChildNode(ambient)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.color = NSColor.white
        keyLight.light?.intensity = 720
        keyLight.position = SCNVector3(150, 175, 195)
        keyLight.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(keyLight)

        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .directional
        fillLight.light?.color = NSColor(red: 0.93, green: 0.96, blue: 1.0, alpha: 1)
        fillLight.light?.intensity = 300
        fillLight.position = SCNVector3(-150, 30, 140)
        fillLight.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(fillLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .directional
        rimLight.light?.color = NSColor(red: 0.86, green: 0.91, blue: 1.0, alpha: 1)
        rimLight.light?.intensity = 460
        rimLight.position = SCNVector3(-40, -110, -195)
        rimLight.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(rimLight)
    }

    private static func makeStudioEnvironmentImage() -> CGImage? {
        let w = 256
        let h = 128
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        let colors = [
            NSColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1).cgColor,
            NSColor(red: 0.82, green: 0.85, blue: 0.90, alpha: 1).cgColor,
            NSColor(red: 0.66, green: 0.70, blue: 0.76, alpha: 1).cgColor,
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0.0, 0.55, 1.0]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(h)),
                                   end: CGPoint(x: 0, y: 0), options: [])
        }
        // 顶部柔和棚拍灯箱高光，让金属机身与抛光边倒角自然反光
        ctx.setFillColor(NSColor(white: 1.0, alpha: 0.85).cgColor)
        ctx.fillEllipse(in: CGRect(x: 44, y: 76, width: 168, height: 36))
        ctx.setFillColor(NSColor(red: 0.92, green: 0.96, blue: 1.0, alpha: 0.55).cgColor)
        ctx.fillEllipse(in: CGRect(x: 16, y: 36, width: 84, height: 28))
        return ctx.makeImage()
    }

    // MARK: - MDLAsset 满材质加载

    @discardableResult
    func load(model: RemoteModel) -> Bool {
        guard let fileName = model.usdzFileName,
              let url = RemoteAssetBundle.usdzURL(fileName: fileName) else {
            return false
        }

        let mdl = MDLAsset(url: url)
        mdl.loadTextures()
        let rawScene = SCNScene(mdlAsset: mdl)
        guard let remoteNode = rawScene.rootNode.childNode(withName: "Remote", recursively: true) else {
            return false
        }
        remoteNode.removeFromParentNode()

        modelContainer?.removeFromParentNode()
        let oldAnnotation: SCNNode? = {
            renderStateLock.lock()
            defer { renderStateLock.unlock() }
            let old = annotationNode
            annotationNode = nil
            annotationsActive = false
            activeOrbitAnim = nil
            return old
        }()
        oldAnnotation?.removeFromParentNode()
        keyBodyNodes.removeAll()
        hitNodeToKey.removeAll()
        origMaterials.removeAll()
        silkInitialDiffuse.removeAll()
        silkNodesByName.removeAll()
        placedCards.removeAll()

        let (bMin, bMax) = remoteNode.boundingBox
        let rawSize = SCNVector3(bMax.x - bMin.x, bMax.y - bMin.y, bMax.z - bMin.z)
        let maxSpan = max(rawSize.x, max(rawSize.y, rawSize.z))
        // RemoteStudio-20261212 USDZ 几何以米为单位（约 0.138m），舞台相机与 manifest 统一按毫米计算
        let unitScale: CGFloat = (maxSpan > 0 && maxSpan < 2.0) ? 1000.0 : 1.0
        remoteNode.scale = SCNVector3(unitScale, unitScale, unitScale)

        let center = SCNVector3(
            (bMin.x + bMax.x) * 0.5 * unitScale,
            (bMin.y + bMax.y) * 0.5 * unitScale,
            (bMin.z + bMax.z) * 0.5 * unitScale
        )
        remoteNode.position = SCNVector3(-center.x, -center.y, -center.z)
        modelOffset = center
        modelSize = SCNVector3(rawSize.x * unitScale, rawSize.y * unitScale, rawSize.z * unitScale)
        modelFrontZ = CGFloat(bMax.z) * unitScale - center.z

        let manifest = RemoteAssetBundle.loadManifest()
        manifestEntry = model.manifestKey.flatMap { manifest?[$0] }
        let allowedKeys = Set(model.supportedKeys)

        var zeroMatCount = 0
        remoteNode.enumerateChildNodes { node, _ in
            guard let geom = node.geometry else { return }
            if geom.materials.isEmpty { zeroMatCount += 1 }

            let nodeName = node.name ?? ""
            if let silkKey = Self.parseSilkOrPrintKey(nodeName) {
                silkNodesByName[nodeName] = node
                silkInitialDiffuse[nodeName] = geom.firstMaterial?.diffuse.contents
                if allowedKeys.contains(silkKey) {
                    hitNodeToKey[ObjectIdentifier(node)] = silkKey
                }
                return
            }

            if let key = Self.resolveKeyBody(for: node, stopAt: remoteNode), allowedKeys.contains(key) {
                // 克隆几何与材质，避免多个共用同材质的按键高亮串色
                let clonedGeom = (geom.copy() as? SCNGeometry) ?? geom
                let clonedMats = geom.materials.map { ($0.copy() as? SCNMaterial) ?? $0 }
                clonedGeom.materials = clonedMats
                node.geometry = clonedGeom

                let snapshots = clonedMats.map { mat in
                    OriginalMaterialSnapshot(
                        diffuse: mat.diffuse.contents,
                        emission: mat.emission.contents,
                        emissionIntensity: mat.emission.intensity
                    )
                }
                origMaterials[ObjectIdentifier(node)] = snapshots
                keyBodyNodes[key, default: []].append(node)
                hitNodeToKey[ObjectIdentifier(node)] = key
            }
        }

        let wrapper = SCNNode()
        wrapper.name = "RemoteContainer"
        wrapper.addChildNode(remoteNode)
        scene.rootNode.addChildNode(wrapper)
        modelContainer = wrapper
        loadedModel = model
        lastAudit = (keyBodyNodes.count, zeroMatCount)

        applyHighlights()
        setCameraPreset(.threeQuarter, animated: false)
        return true
    }

    private static func parseRemoteKey(_ raw: String) -> RemoteKey? {
        if let direct = RemoteKey(rawValue: raw) {
            return direct
        }
        switch raw {
        case "select":    return .ok
        case "vol_up":    return .volUp
        case "vol_down":  return .volDown
        case "assistant": return .voice
        case "input":     return .inputSource
        default:          return nil
        }
    }

    private static func resolveKeyBody(for node: SCNNode, stopAt root: SCNNode) -> RemoteKey? {
        var cur: SCNNode? = node
        while let c = cur, c !== root {
            if let name = c.name, name.hasPrefix("Key_") {
                let raw = String(name.dropFirst(4))
                if let direct = parseRemoteKey(raw) {
                    return direct
                }
                let stripped = stripNumericSuffix(raw)
                if let matched = parseRemoteKey(stripped) {
                    return matched
                }
            }
            cur = c.parent
        }
        return nil
    }

    private static func parseSilkOrPrintKey(_ name: String) -> RemoteKey? {
        let prefixes = [
            "Silk_·_", "Silk · ", "Silk_",
            "Print_·_", "Print · ", "Print_",
            "Legend_", "Recess_index_",
        ]
        for p in prefixes where name.hasPrefix(p) {
            let raw = stripNumericSuffix(String(name.dropFirst(p.count)))
            return parseRemoteKey(raw)
        }
        return nil
    }

    private static func stripNumericSuffix(_ raw: String) -> String {
        guard let idx = raw.lastIndex(of: "_") else { return raw }
        let tail = raw[raw.index(after: idx)...]
        if !tail.isEmpty && tail.allSatisfy(\.isNumber) {
            return String(raw[..<idx])
        }
        return raw
    }

    // MARK: - 多材质键体高亮（保持丝印清晰）

    func setSelectedKey(_ key: RemoteKey?, flashing: RemoteKey? = nil) {
        guard selectedKey != key || flashingKey != flashing else { return }
        selectedKey = key
        flashingKey = flashing
        applyHighlights()
    }

    func setHoveredKey(_ key: RemoteKey?) {
        guard hoveredKey != key else { return }
        hoveredKey = key
        applyHighlights()
    }

    func stopAnimations() {
        renderStateLock.lock()
        activeOrbitAnim = nil
        renderStateLock.unlock()
        setViewPlaying(false)
    }

    private func setViewPlaying(_ playing: Bool) {
        let update: @MainActor () -> Void = { [weak self] in
            guard let self, let view = self.attachedView else { return }
            if playing {
                if !view.isPlaying { view.isPlaying = true }
                view.needsDisplay = true
            } else if !self.hasActiveOrbitAnimation {
                if view.isPlaying { view.isPlaying = false }
            }
        }
        if Thread.isMainThread {
            MainActor.assumeIsolated { update() }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { update() } }
        }
    }

    private func applyHighlights() {
        let selectBlue = NSColor(red: 0.0, green: 0.40, blue: 0.84, alpha: 1.0)    // #0066D6
        let flashBlue  = NSColor(red: 0.11, green: 0.55, blue: 1.0, alpha: 1.0)    // #1D8CFF
        let hoverBlue  = NSColor(red: 0.23, green: 0.51, blue: 0.96, alpha: 1.0)   // #3B82F6

        for (key, nodes) in keyBodyNodes {
            let isFlash = (key == flashingKey)
            let isSel = (key == selectedKey)
            let isHover = (key == hoveredKey)

            for node in nodes {
                guard let geom = node.geometry,
                      let origs = origMaterials[ObjectIdentifier(node)] else { continue }
                for (i, mat) in geom.materials.enumerated() where i < origs.count {
                    let orig = origs[i]
                    if isFlash {
                        mat.diffuse.contents = blendColor(orig.diffuse, with: flashBlue, fraction: 0.78)
                        mat.emission.contents = flashBlue
                        mat.emission.intensity = 0.72
                    } else if isSel {
                        mat.diffuse.contents = blendColor(orig.diffuse, with: selectBlue, fraction: 0.72)
                        mat.emission.contents = NSColor(red: 0.04, green: 0.52, blue: 1.0, alpha: 1.0)
                        mat.emission.intensity = 0.58
                    } else if isHover {
                        mat.diffuse.contents = blendColor(orig.diffuse, with: hoverBlue, fraction: 0.34)
                        mat.emission.contents = hoverBlue
                        mat.emission.intensity = 0.28
                    } else {
                        mat.diffuse.contents = orig.diffuse
                        mat.emission.contents = orig.emission
                        mat.emission.intensity = orig.emissionIntensity
                    }
                }
            }
        }
        // SCNView 默认 isPlaying == false，材质变化后必须主动标脏触发重绘，保证遥控器按下即亮与悬停即时反馈。
        if let view = attachedView {
            if Thread.isMainThread {
                view.needsDisplay = true
            } else {
                DispatchQueue.main.async { [weak view] in view?.needsDisplay = true }
            }
        }
    }

    private static func asSRGBNSColor(_ value: Any?) -> NSColor? {
        if let ns = value as? NSColor {
            return ns.usingColorSpace(.sRGB)
        }
        if let raw = value, CFGetTypeID(raw as CFTypeRef) == CGColor.typeID {
            let cg = raw as! CGColor
            return NSColor(cgColor: cg)?.usingColorSpace(.sRGB)
        }
        return nil
    }

    private func blendColor(_ orig: Any?, with target: NSColor, fraction: CGFloat) -> NSColor {
        if let base = Self.asSRGBNSColor(orig),
           let dst = target.usingColorSpace(.sRGB),
           let blended = base.blended(withFraction: fraction, of: dst) {
            return blended
        }
        return target
    }

    // MARK: - 共面 SCNPlane 同步旋转标注

    private var expectedSheetHeightMm: CGFloat {
        max(142, CGFloat(modelSize.y) + 8)
    }

    func updateAnnotations(items: [CoplanarCalloutItem],
                           selected: RemoteKey?,
                           dark: Bool,
                           isFullscreen: Bool = false,
                           showAll: Bool,
                           backingScale: CGFloat = 2.0) {
        guard let manifestEntry, !items.isEmpty else {
            let old: SCNNode? = {
                renderStateLock.lock()
                defer { renderStateLock.unlock() }
                let existing = annotationNode
                annotationNode = nil
                annotationsActive = false
                return existing
            }()
            old?.removeFromParentNode()
            placedCards = []
            return
        }

        let pxPerMm: CGFloat = 3.2
        let sheetWidthMm: CGFloat = isFullscreen ? 176 : 150
        let sheetHeightMm: CGFloat = expectedSheetHeightMm
        let sheetW = round(sheetWidthMm * pxPerMm)
        let sheetH = round(sheetHeightMm * pxPerMm)
        let cardW: CGFloat = CoplanarAnnotationLayout.cardWidth(isFullscreen: isFullscreen)
        let cardH: CGFloat = items.count > 13 ? 36 : 40

        let cx = sheetW * 0.5
        let cy = sheetH * 0.5
        let halfRemW = (CGFloat(modelSize.x) * 0.5) * pxPerMm
        let gapPx: CGFloat = isFullscreen ? 26 : 16
        let leftCardX = max(4, (cx - halfRemW - gapPx - cardW).rounded())
        let rightCardX = min(sheetW - cardW - 4, (cx + halfRemW + gapPx).rounded())

        struct PendingItem {
            let item: CoplanarCalloutItem
            let ax: CGFloat
            let ay: CGFloat
        }

        var leftPending: [PendingItem] = []
        var rightPending: [PendingItem] = []

        for item in items {
            guard let anchor = manifestEntry.keys[item.key.rawValue]?.anchor, anchor.count >= 2 else { continue }
            let wx = CGFloat(anchor[0]) - CGFloat(modelOffset.x)
            let wy = CGFloat(anchor[1]) - CGFloat(modelOffset.y)
            let ax = cx + wx * pxPerMm
            let ay = cy - wy * pxPerMm
            let entry = PendingItem(item: item, ax: ax, ay: ay)
            if item.side == .left { leftPending.append(entry) }
            else { rightPending.append(entry) }
        }

        let maxPerSide = max(leftPending.count, rightPending.count, 6)
        let minGap = max(cardH + 4, min(isFullscreen ? 54 : 48, (sheetH - 32) / CGFloat(maxPerSide)))
        let minCenterY: CGFloat = cardH * 0.5 + 8
        let maxCenterY: CGFloat = sheetH - cardH * 0.5 - 8

        let leftYs = CoplanarAnnotationLayout.relaxVertical(leftPending.map(\.ay), minY: minCenterY, maxY: maxCenterY, minGap: minGap)
        let rightYs = CoplanarAnnotationLayout.relaxVertical(rightPending.map(\.ay), minY: minCenterY, maxY: maxCenterY, minGap: minGap)

        var cards: [CoplanarAnnotationLayout.PlacedCard] = []
        var cardItems: [(CoplanarCalloutItem, CoplanarAnnotationLayout.PlacedCard)] = []

        func appendPlaced(_ list: [PendingItem], ys: [CGFloat], isLeft: Bool) {
            let xPos = isLeft ? leftCardX : rightCardX
            for (idx, p) in list.enumerated() {
                let yCenter = ys[idx].rounded()
                let rect = CGRect(x: xPos, y: (yCenter - cardH * 0.5).rounded(), width: cardW, height: cardH)
                let attachX = isLeft ? (xPos + cardW) : xPos
                let elbowX = isLeft ? (attachX + 10) : (attachX - 10)
                let placed = CoplanarAnnotationLayout.PlacedCard(
                    key: p.item.key,
                    side: p.item.side,
                    rect: rect,
                    anchorPoint: CGPoint(x: p.ax, y: p.ay),
                    attachPoint: CGPoint(x: attachX, y: yCenter),
                    elbowPoint: CGPoint(x: elbowX, y: yCenter)
                )
                if showAll || p.item.key == selected {
                    cards.append(placed)
                    cardItems.append((p.item, placed))
                }
            }
        }

        appendPlaced(leftPending, ys: leftYs, isLeft: true)
        appendPlaced(rightPending, ys: rightYs, isLeft: false)

        annotationPlaneSize = CGSize(width: sheetWidthMm, height: sheetHeightMm)
        annotationSheetPixels = CGSize(width: sheetW, height: sheetH)
        placedCards = cards

        // 内嵌 3D 禁用 Mipmap 盒式滤波模糊，将纹素/物理像素比控制在 1.3–1.8× 最佳双线性区间（1× 屏 1.5×，Retina 2.5×，全屏 2.5–4×）
        let texScale: CGFloat = isFullscreen
            ? (backingScale >= 2.0 ? 4.0 : 2.5)
            : (backingScale >= 2.0 ? 2.5 : 1.5)

        guard let cgImage = renderAnnotationTexture(
            sheetSize: annotationSheetPixels,
            entries: cardItems,
            selected: selected,
            dark: dark,
            renderScale: texScale
        ) else { return }

        let plane = SCNPlane(width: sheetWidthMm, height: sheetHeightMm)
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.diffuse.contents = cgImage
        mat.diffuse.minificationFilter = .linear
        mat.diffuse.magnificationFilter = .linear
        // 避免 SceneKit 自动生成盒式低分辨率 Mipmap 导致倾斜小号汉字糊成一团
        mat.diffuse.mipFilter = .none
        mat.diffuse.maxAnisotropy = 16
        mat.isDoubleSided = false
        mat.writesToDepthBuffer = false
        mat.readsFromDepthBuffer = true
        plane.materials = [mat]

        let existingNode: SCNNode? = {
            renderStateLock.lock()
            defer { renderStateLock.unlock() }
            return annotationNode
        }()

        if let existing = existingNode {
            existing.geometry = plane
            existing.position = SCNVector3(0, 0, modelFrontZ + 0.65)
            renderStateLock.lock()
            annotationsActive = true
            renderStateLock.unlock()
        } else {
            let node = SCNNode(geometry: plane)
            node.name = "CoplanarAnnotationPlane"
            node.position = SCNVector3(0, 0, modelFrontZ + 0.65)
            node.renderingOrder = 10
            scene.rootNode.addChildNode(node)
            renderStateLock.lock()
            annotationNode = node
            annotationsActive = true
            renderStateLock.unlock()
        }
        updateBackfaceOpacity()
    }

    private func renderAnnotationTexture(
        sheetSize: CGSize,
        entries: [(CoplanarCalloutItem, CoplanarAnnotationLayout.PlacedCard)],
        selected: RemoteKey?,
        dark: Bool,
        renderScale: CGFloat = 2.5
    ) -> CGImage? {
        let scale: CGFloat = renderScale
        let pixelW = max(1, Int(ceil(sheetSize.width * scale)))
        let pixelH = max(1, Int(ceil(sheetSize.height * scale)))
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: pixelW, height: pixelH, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(true)
        ctx.setAllowsFontSubpixelPositioning(true)
        ctx.setShouldSubpixelPositionFonts(true)
        ctx.setAllowsFontSubpixelQuantization(true)
        ctx.setShouldSubpixelQuantizeFonts(true)
        ctx.interpolationQuality = .high

        // 顶部为 y = 0 的逻辑坐标系（与 SwiftUI / SVG 一致，SCNPlane 直接正立贴图）
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: 0, y: sheetSize.height)
        ctx.scaleBy(x: 1, y: -1)

        let accentStroke = dark
            ? NSColor(red: 0.38, green: 0.65, blue: 0.98, alpha: 1.0) // #60A5FA
            : NSColor(red: 0.0, green: 0.40, blue: 0.84, alpha: 1.0)  // #0066D6
        let normalLine = dark
            ? NSColor(red: 0.89, green: 0.91, blue: 0.94, alpha: 0.48)
            : NSColor(red: 0.43, green: 0.43, blue: 0.45, alpha: 0.50)
        let normalDot = dark
            ? NSColor(red: 0.92, green: 0.94, blue: 0.97, alpha: 0.95)
            : NSColor(red: 0.36, green: 0.36, blue: 0.38, alpha: 0.92)
        let dotStroke = dark
            ? NSColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 0.85)
            : NSColor.white

        // 1. 先绘制 3 点折线引线与锚点圆
        for (_, card) in entries {
            let isSel = (card.key == selected)
            ctx.saveGState()
            ctx.setStrokeColor((isSel ? accentStroke : normalLine).cgColor)
            ctx.setLineWidth(isSel ? 2.0 : 1.2)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.move(to: card.anchorPoint)
            ctx.addLine(to: card.elbowPoint)
            ctx.addLine(to: card.attachPoint)
            ctx.strokePath()

            let r: CGFloat = isSel ? 3.5 : 2.4
            let dotRect = CGRect(x: card.anchorPoint.x - r, y: card.anchorPoint.y - r, width: r * 2, height: r * 2)
            ctx.setFillColor((isSel ? accentStroke : normalDot).cgColor)
            ctx.fillEllipse(in: dotRect)
            ctx.setStrokeColor(dotStroke.cgColor)
            ctx.setLineWidth(0.9)
            ctx.strokeEllipse(in: dotRect)
            ctx.restoreGState()
        }

        // 2. 绘制高对比圆角标注卡 + 清晰大号 CoreText 文案（遵循 DESIGN.md 统一配色原则）
        let cardBgNormal = dark
            ? NSColor(red: 0.06, green: 0.08, blue: 0.13, alpha: 0.94)
            : NSColor(white: 1.0, alpha: 0.96)
        let cardBgSel = dark
            ? NSColor(red: 0.10, green: 0.30, blue: 0.72, alpha: 0.46)
            : NSColor(red: 0.92, green: 0.96, blue: 1.0, alpha: 0.98)
        let cardBorderNormal = dark
            ? NSColor(white: 1.0, alpha: 0.22)
            : NSColor(red: 0.74, green: 0.78, blue: 0.84, alpha: 0.95)
        let keyNameColor = dark
            ? NSColor(red: 0.77, green: 0.82, blue: 0.89, alpha: 1.0)
            : NSColor(red: 0.32, green: 0.35, blue: 0.40, alpha: 1.0)
        let valuePrimaryColor = dark
            ? NSColor.white
            : NSColor(red: 0.07, green: 0.08, blue: 0.10, alpha: 1.0)
        let valueUnsetColor = dark
            ? NSColor(red: 0.62, green: 0.68, blue: 0.76, alpha: 1.0)
            : NSColor(red: 0.43, green: 0.43, blue: 0.45, alpha: 1.0)
        let overrideAmber = dark
            ? NSColor(red: 0.96, green: 0.62, blue: 0.04, alpha: 1.0) // #F59E0B
            : NSColor(red: 0.71, green: 0.33, blue: 0.04, alpha: 1.0) // #B45309

        let prevGfx = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        defer { NSGraphicsContext.current = prevGfx }

        let nameFont = NSFont.systemFont(ofSize: 10.8, weight: .medium)
        let valueFont = NSFont.systemFont(ofSize: 12.6, weight: .semibold)

        for (item, card) in entries {
            let isSel = (item.key == selected)
            let path = CGPath(roundedRect: card.rect, cornerWidth: 8, cornerHeight: 8, transform: nil)

            ctx.saveGState()
            ctx.addPath(path)
            ctx.setFillColor((isSel ? cardBgSel : cardBgNormal).cgColor)
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor((isSel ? accentStroke : cardBorderNormal).cgColor)
            ctx.setLineWidth(isSel ? 1.7 : 1.15)
            ctx.strokePath()
            ctx.restoreGState()

            let align: NSTextAlignment = item.side == .left ? .right : .left
            let para = NSMutableParagraphStyle()
            para.alignment = align
            para.lineBreakMode = .byTruncatingTail

            let insetX: CGFloat = 8
            let isCompact = card.rect.height < 38
            var nameRect = CGRect(x: card.rect.minX + insetX, y: (card.rect.minY + (isCompact ? 3.5 : 4.5)).rounded(),
                                  width: card.rect.width - insetX * 2, height: 14)

            // 非全局场景专属覆盖：6px 暖琥珀圆点 #B45309
            if item.isOverride {
                let dotD: CGFloat = 6
                let dotX = item.side == .left ? (card.rect.minX + insetX) : (card.rect.maxX - insetX - dotD)
                let dotRect = CGRect(x: dotX, y: (card.rect.minY + (isCompact ? 7.5 : 8.5)).rounded(), width: dotD, height: dotD)
                ctx.setFillColor(overrideAmber.cgColor)
                ctx.fillEllipse(in: dotRect)
                if item.side == .left {
                    nameRect.origin.x += 10
                    nameRect.size.width -= 10
                } else {
                    nameRect.size.width -= 10
                }
            }

            let nameAttrs: [NSAttributedString.Key: Any] = [
                .font: nameFont,
                .foregroundColor: isSel ? accentStroke : keyNameColor,
                .paragraphStyle: para,
            ]
            NSString(string: item.name).draw(in: nameRect, withAttributes: nameAttrs)

            let valueRect = CGRect(x: card.rect.minX + insetX, y: (card.rect.minY + (isCompact ? 17.5 : 19.5)).rounded(),
                                   width: card.rect.width - insetX * 2, height: 18)
            let valAttrs: [NSAttributedString.Key: Any] = [
                .font: valueFont,
                .foregroundColor: item.isUnset ? valueUnsetColor : valuePrimaryColor,
                .paragraphStyle: para,
            ]
            NSString(string: item.value).draw(in: valueRect, withAttributes: valAttrs)
        }

        return ctx.makeImage()
    }

    // MARK: - 相机轨道、预设与背面淡出

    func setCameraPreset(_ preset: Remote3DCameraPreset,
                         animated: Bool,
                         reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        let dist = Double(max(modelSize.y, 138)) * distanceScale
        let sheetDist = Double(max(CGFloat(modelSize.y), expectedSheetHeightMm)) * distanceScale
        let targetR: Double
        let targetTheta: Double
        let targetPhi: Double
        switch preset {
        case .threeQuarter:
            targetR = dist
            targetTheta = -0.14
            targetPhi = .pi / 2 - 0.06
        case .front:
            targetR = dist
            targetTheta = 0.0
            targetPhi = .pi / 2
        case .side:
            targetR = sheetDist * 1.14
            targetTheta = 0.76
            targetPhi = .pi / 2 - 0.09
        case .back:
            targetR = dist * 0.96
            targetTheta = .pi - 0.24
            targetPhi = .pi / 2 - 0.08
        }
        let targetOrientation = Self.orientationForSpherical(theta: targetTheta, phi: targetPhi)

        if animated && !reduceMotion {
            renderStateLock.lock()
            let fromQ = orbitOrientation
            // 保证四元数点积非负，始终沿最短球面弧插值
            let toQ = simd_dot(fromQ.vector, targetOrientation.vector) < 0
                ? simd_quatd(vector: -targetOrientation.vector)
                : targetOrientation
            activeOrbitAnim = OrbitAnimation(
                startTime: nil,
                duration: 0.34,
                fromR: orbitRadius,
                toR: targetR,
                fromOrientation: fromQ,
                toOrientation: toQ
            )
            renderStateLock.unlock()
            // SCNView 默认 isPlaying == false；必须显式唤醒渲染循环，否则点击预设按钮后不会立即切换视图。
            setViewPlaying(true)
        } else {
            renderStateLock.lock()
            activeOrbitAnim = nil
            orbitRadius = targetR
            orbitOrientation = targetOrientation
            renderStateLock.unlock()
            applyCameraTransformImmediate(r: targetR, orientation: targetOrientation)
            setViewPlaying(false)
        }
    }

    func orbitBy(deltaX: CGFloat, deltaY: CGFloat) {
        // 相机局部轴增量旋转（右乘）：屏幕向右拖 deltaX > 0 绕相机局部 +Y 反向转相机（模型正面随手向右），
        // AppKit 向上拖 deltaY > 0 绕相机局部 +X 正向转相机（模型正面随手向上抬转），任何朝向都不反转。
        let dqYaw = simd_quatd(angle: -Double(deltaX) * 0.0095, axis: SIMD3<Double>(0, 1, 0))
        let dqPitch = simd_quatd(angle: Double(deltaY) * 0.0085, axis: SIMD3<Double>(1, 0, 0))
        renderStateLock.lock()
        activeOrbitAnim = nil
        orbitOrientation = simd_normalize(orbitOrientation * dqYaw * dqPitch)
        let (r, orient) = (orbitRadius, orbitOrientation)
        renderStateLock.unlock()
        applyCameraTransformImmediate(r: r, orientation: orient)
        setViewPlaying(false)
    }

    func zoomBy(delta: CGFloat) {
        let minR = Double(max(modelSize.y, 110)) * 1.15
        let maxR = Double(max(modelSize.y, 110)) * 4.2
        renderStateLock.lock()
        activeOrbitAnim = nil
        orbitRadius = min(maxR, max(minR, orbitRadius * (1.0 - Double(delta) * 0.02)))
        let (r, orient) = (orbitRadius, orbitOrientation)
        renderStateLock.unlock()
        applyCameraTransformImmediate(r: r, orientation: orient)
        setViewPlaying(false)
    }

    private func applyCameraTransformImmediate(r: Double, orientation: simd_quatd) {
        let p = orientation.act(SIMD3<Double>(0, 0, r))
        let pos = SCNVector3(CGFloat(p.x), CGFloat(p.y), CGFloat(p.z))
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        cameraNode.position = pos
        cameraNode.simdOrientation = simd_quatf(
            ix: Float(orientation.imag.x),
            iy: Float(orientation.imag.y),
            iz: Float(orientation.imag.z),
            r: Float(orientation.real)
        )
        updateBackfaceOpacity(cameraPosition: pos)
        SCNTransaction.commit()
        if let view = attachedView {
            if Thread.isMainThread {
                view.needsDisplay = true
            } else {
                DispatchQueue.main.async { [weak view] in view?.needsDisplay = true }
            }
        }
    }

    func updateBackfaceOpacity(cameraPosition: SCNVector3? = nil) {
        let (node, active): (SCNNode?, Bool) = {
            renderStateLock.lock()
            defer { renderStateLock.unlock() }
            return (annotationNode, annotationsActive)
        }()
        guard active, let node else { return }
        let p = cameraPosition ?? cameraNode.presentation.position
        let len = sqrt(Double(p.x * p.x + p.y * p.y + p.z * p.z))
        let frontDot = len > 0.0001 ? Double(p.z) / len : 1.0
        let op = CoplanarAnnotationLayout.backfaceOpacity(frontDot: frontDot)
        node.opacity = CGFloat(op)
        node.isHidden = op <= 0.01
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let step: (r: Double, orientation: simd_quatd, finished: Bool)? = {
            renderStateLock.lock()
            defer { renderStateLock.unlock() }
            guard var anim = activeOrbitAnim else { return nil }
            let start = anim.startTime ?? time
            if anim.startTime == nil {
                anim.startTime = start
                activeOrbitAnim = anim
            }
            let rawT = anim.duration > 0 ? min(1.0, max(0.0, (time - start) / anim.duration)) : 1.0
            let eased = 1.0 - pow(1.0 - rawT, 3.0)
            let r = anim.fromR + (anim.toR - anim.fromR) * eased
            let orient = simd_normalize(simd_slerp(anim.fromOrientation, anim.toOrientation, eased))
            orbitRadius = r
            orbitOrientation = orient
            let finished = rawT >= 1.0
            if finished {
                activeOrbitAnim = nil
            }
            return (r, orient, finished)
        }()
        if let s = step {
            applyCameraTransformImmediate(r: s.r, orientation: s.orientation)
            if s.finished {
                setViewPlaying(false)
            }
        } else {
            updateBackfaceOpacity()
        }
    }

    // MARK: - 双向点击命中（优先共面标注卡 UV -> 3D 按键网格/丝印层，Body 遮挡截断）

    func hitTestKey(in view: SCNView, at point: CGPoint) -> RemoteKey? {
        let hits = view.hitTest(point, options: [
            .searchMode: SCNHitTestSearchMode.all.rawValue,
            .ignoreHiddenNodes: true,
        ])

        let annoNode: SCNNode? = {
            renderStateLock.lock()
            defer { renderStateLock.unlock() }
            return annotationsActive ? annotationNode : nil
        }()

        // 1. 优先命中可见共面标注卡
        if let anno = annoNode, !anno.isHidden, anno.opacity > 0.1 {
            if let annoHit = hits.first(where: { $0.node === anno }) {
                let u = (CGFloat(annoHit.localCoordinates.x) / annotationPlaneSize.width) + 0.5
                let v = 0.5 - (CGFloat(annoHit.localCoordinates.y) / annotationPlaneSize.height)
                if let cardKey = CoplanarAnnotationLayout.hitTestCard(
                    uv: CGPoint(x: u, y: v),
                    cards: placedCards,
                    sheetSize: annotationSheetPixels
                ) {
                    return cardKey
                }
            }
        }

        // 2. 透传命中下方 3D Key_* / Print_* 网格；先命中的非按键机身外壳网格立即截断（防止穿模选中背面键）
        for hit in hits {
            if let anno = annoNode, hit.node === anno { continue }
            var cur: SCNNode? = hit.node
            var belongsToRemote = false
            while let node = cur {
                if let key = hitNodeToKey[ObjectIdentifier(node)] {
                    return key
                }
                if node === modelContainer {
                    belongsToRemote = true
                    break
                }
                cur = node.parent
            }
            if belongsToRemote {
                return nil
            }
        }
        return nil
    }

    /// 射线检测是否命中 3D 遥控器实体网格（排除透明共面标注平面，用于全屏空白背景短点退出判定）。
    func hitTestRemoteGeometry(in view: SCNView, at point: CGPoint) -> Bool {
        let hits = view.hitTest(point, options: [
            .searchMode: SCNHitTestSearchMode.all.rawValue,
            .ignoreHiddenNodes: true,
        ])
        let annoNode: SCNNode? = {
            renderStateLock.lock()
            defer { renderStateLock.unlock() }
            return annotationNode
        }()
        for hit in hits {
            if let anno = annoNode, hit.node === anno { continue }
            var cur: SCNNode? = hit.node
            while let node = cur {
                if node === modelContainer { return true }
                cur = node.parent
            }
        }
        return false
    }

    // MARK: - 自测审计接口

    func geometryAudit() -> (keyCount: Int, zeroMaterialCount: Int) {
        lastAudit
    }

    func keyBodyHighlightState(for key: RemoteKey) -> (slotCount: Int, allHighlighted: Bool) {
        guard let nodes = keyBodyNodes[key], !nodes.isEmpty else { return (0, false) }
        var totalSlots = 0
        var highlightedSlots = 0
        for node in nodes {
            guard let mats = node.geometry?.materials else { continue }
            totalSlots += mats.count
            for mat in mats {
                if let em = Self.asSRGBNSColor(mat.emission.contents),
                   em.blueComponent > 0.3 && mat.emission.intensity > 0.2 {
                    highlightedSlots += 1
                }
            }
        }
        return (totalSlots, totalSlots > 0 && highlightedSlots == totalSlots)
    }

    func silkMaterialUnchanged(nodeName: String) -> Bool {
        guard let node = silkNodesByName[nodeName],
              let mat = node.geometry?.firstMaterial,
              let initial = silkInitialDiffuse[nodeName] else {
            return false
        }
        let em = Self.asSRGBNSColor(mat.emission.contents)
        let isUnlit = em == nil || (em!.redComponent < 0.02 && em!.greenComponent < 0.02 && em!.blueComponent < 0.02)
        guard isUnlit else { return false }
        if let c0 = Self.asSRGBNSColor(initial), let c1 = Self.asSRGBNSColor(mat.diffuse.contents) {
            return abs(c0.redComponent - c1.redComponent) < 0.01
                && abs(c0.greenComponent - c1.greenComponent) < 0.01
                && abs(c0.blueComponent - c1.blueComponent) < 0.01
        }
        return true
    }
}

/// 自定义 SCNView：左键拖拽旋转 + 点击选键；内嵌模式透传滚轮给页面 ScrollView，全屏模式支持滚轮/捏合缩放。
final class Remote3DSCNView: SCNView {
    var enableScrollZoom: Bool = false
    weak var controller: Remote3DController?
    var onSelectKey: ((RemoteKey) -> Void)?
    var onEmptyBackdropClick: (() -> Void)?

    private var dragStartPoint: CGPoint?
    private var lastDragPoint: CGPoint?
    private var maxDragDistance: CGFloat = 0
    private var trackingArea: NSTrackingArea?

    static func shouldForwardScrollWheel(enableZoom: Bool) -> Bool {
        !enableZoom
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds,
                                  options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        dragStartPoint = pt
        lastDragPoint = pt
        maxDragDistance = 0
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if let start = dragStartPoint {
            maxDragDistance = max(maxDragDistance, hypot(pt.x - start.x, pt.y - start.y))
        }
        if let prev = lastDragPoint {
            controller?.orbitBy(deltaX: pt.x - prev.x, deltaY: pt.y - prev.y)
        }
        lastDragPoint = pt
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let dragDist = max(maxDragDistance,
                           dragStartPoint.map { hypot(pt.x - $0.x, pt.y - $0.y) } ?? 0)
        defer {
            dragStartPoint = nil
            lastDragPoint = nil
            maxDragDistance = 0
        }
        if dragDist < 4, let key = controller?.hitTestKey(in: self, at: pt) {
            onSelectKey?(key)
            return
        }
        if let onEmptyBackdropClick {
            let hitRemote = controller?.hitTestRemoteGeometry(in: self, at: pt) ?? false
            if Fullscreen3DPreviewView.shouldDismissBackdrop(dragDistance: dragDist, hitRemoteNode: hitRemote) {
                onEmptyBackdropClick()
            }
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard dragStartPoint == nil else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let hovered = controller?.hitTestKey(in: self, at: pt)
        controller?.setHoveredKey(hovered)
    }

    override func mouseExited(with event: NSEvent) {
        controller?.setHoveredKey(nil)
    }

    override func scrollWheel(with event: NSEvent) {
        if Self.shouldForwardScrollWheel(enableZoom: enableScrollZoom) {
            nextResponder?.scrollWheel(with: event)
            return
        }
        controller?.zoomBy(delta: event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.15 : 1.0))
    }

    override func magnify(with event: NSEvent) {
        if Self.shouldForwardScrollWheel(enableZoom: enableScrollZoom) {
            nextResponder?.magnify(with: event)
            return
        }
        controller?.zoomBy(delta: event.magnification * 18.0)
    }
}

/// 原生 SwiftUI 3D 遥控器舞台封装（支持内嵌映射页与全屏 3D 交互预览复用）。
struct Remote3DSceneView: NSViewRepresentable {
    @Environment(\.displayScale) private var displayScale
    let model: RemoteModel
    @Binding var selected: RemoteKey
    var flashing: RemoteKey? = nil
    var preset: Remote3DCameraPreset = .threeQuarter
    var presetTrigger: Int = 0
    var enableZoom: Bool = false
    var coplanarAnnotations: Bool = true
    var isFullscreen: Bool = false
    var darkAppearance: Bool = false
    var showAllAnnotations: Bool = true
    var calloutItems: [CoplanarCalloutItem] = []
    var onEmptyBackdropClick: (() -> Void)? = nil

    final class Coordinator {
        let controller = Remote3DController()
        var lastModel: RemoteModel?
        var lastPreset: Remote3DCameraPreset?
        var lastPresetTrigger: Int = -1
        var lastItems: [CoplanarCalloutItem] = []
        var lastSelected: RemoteKey?
        var lastDarkAppearance: Bool?
        var lastIsFullscreen: Bool?
        var lastShowAll: Bool?
        var lastCoplanar: Bool?
        var lastBackingScale: CGFloat?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> Remote3DSCNView {
        let view = Remote3DSCNView()
        let ctrl = context.coordinator.controller
        ctrl.distanceScale = enableZoom ? 2.18 : 2.24
        ctrl.attachedView = view
        view.scene = ctrl.scene
        view.delegate = ctrl
        view.controller = ctrl
        view.backgroundColor = .clear
        view.allowsCameraControl = false
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false
        view.enableScrollZoom = enableZoom
        view.onSelectKey = { key in
            DispatchQueue.main.async {
                selected = key
            }
        }
        view.onEmptyBackdropClick = onEmptyBackdropClick
        sync(view: view, coordinator: context.coordinator, initial: true)
        return view
    }

    func updateNSView(_ nsView: Remote3DSCNView, context: Context) {
        nsView.enableScrollZoom = enableZoom
        nsView.onSelectKey = { key in
            DispatchQueue.main.async {
                selected = key
            }
        }
        nsView.onEmptyBackdropClick = onEmptyBackdropClick
        sync(view: nsView, coordinator: context.coordinator, initial: false)
    }

    static func dismantleNSView(_ nsView: Remote3DSCNView, coordinator: Coordinator) {
        coordinator.controller.stopAnimations()
        coordinator.controller.attachedView = nil
        nsView.stop(nil)
        nsView.delegate = nil
        nsView.controller = nil
        nsView.onSelectKey = nil
        nsView.onEmptyBackdropClick = nil
        nsView.scene = nil
    }

    private func sync(view: Remote3DSCNView, coordinator: Coordinator, initial: Bool) {
        let ctrl = coordinator.controller
        ctrl.distanceScale = enableZoom ? 2.18 : 2.24

        if coordinator.lastModel != model {
            coordinator.lastModel = model
            _ = ctrl.load(model: model)
            ctrl.setCameraPreset(preset, animated: false)
            coordinator.lastPreset = preset
            coordinator.lastPresetTrigger = presetTrigger
            // 强制重绘共面标注
            coordinator.lastItems = []
        }

        if coordinator.lastPreset != preset || coordinator.lastPresetTrigger != presetTrigger {
            coordinator.lastPreset = preset
            coordinator.lastPresetTrigger = presetTrigger
            ctrl.setCameraPreset(preset, animated: !initial)
        }

        ctrl.setSelectedKey(selected, flashing: flashing)

        let backingScale = view.window?.backingScaleFactor ?? displayScale
        let annotationsChanged = coordinator.lastItems != calloutItems
            || coordinator.lastSelected != selected
            || coordinator.lastDarkAppearance != darkAppearance
            || coordinator.lastIsFullscreen != isFullscreen
            || coordinator.lastShowAll != showAllAnnotations
            || coordinator.lastCoplanar != coplanarAnnotations
            || coordinator.lastBackingScale != backingScale
        if annotationsChanged {
            coordinator.lastItems = calloutItems
            coordinator.lastSelected = selected
            coordinator.lastDarkAppearance = darkAppearance
            coordinator.lastIsFullscreen = isFullscreen
            coordinator.lastShowAll = showAllAnnotations
            coordinator.lastCoplanar = coplanarAnnotations
            coordinator.lastBackingScale = backingScale
            if coplanarAnnotations {
                ctrl.updateAnnotations(items: calloutItems,
                                       selected: selected,
                                       dark: darkAppearance,
                                       isFullscreen: isFullscreen,
                                       showAll: showAllAnnotations,
                                       backingScale: backingScale)
            } else {
                ctrl.updateAnnotations(items: [],
                                       selected: selected,
                                       dark: darkAppearance,
                                       isFullscreen: isFullscreen,
                                       showAll: false,
                                       backingScale: backingScale)
            }
        }
    }
}
