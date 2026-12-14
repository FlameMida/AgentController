import Foundation
import CoreGraphics

// MARK: - 3D Manifest 数据契约（Resources/RemoteModels/models-manifest.json）

struct KeyAnchor3D: Codable, Equatable, Sendable {
    let mesh: String
    let center: [Double]
    let anchor: [Double]
    let size: [Double]
}

struct Remote3DManifestEntry: Codable, Equatable, Sendable {
    let bboxMin: [Double]
    let bboxMax: [Double]
    let size: [Double]
    let keys: [String: KeyAnchor3D]
}

// MARK: - 2D 立绘热区数据契约（Resources/RemoteArtwork/<dir>/hotspots.json）

struct RemoteArtworkHotspots: Codable, Equatable, Sendable {
    struct CanvasSpec: Codable, Equatable, Sendable {
        let width: Double
        let height: Double
        let unit: String
        let origin: String
        let x: String
        let y: String
        let rasterScales: [Int]
    }

    struct CameraSpec: Codable, Equatable, Sendable {
        let name: String
        let yawDegrees: Double
        let orthoScaleMm: Double
    }

    struct LeaderAnchors: Codable, Equatable, Sendable {
        let left: [Double]
        let right: [Double]
    }

    struct HotspotKey: Codable, Equatable, Sendable {
        let key: String
        let mesh: String
        let bounds: [Double]
        let hitPaths: [[[Double]]]
        let pressPoint: [Double]
        let leaderAnchors: LeaderAnchors
    }

    let schemaVersion: Int
    let model: String
    let canvas: CanvasSpec
    let camera: CameraSpec
    let keys: [HotspotKey]

    func keySpec(for key: String) -> HotspotKey? {
        keys.first { $0.key == key }
    }

    /// 奇偶规则多边形命中测试（逻辑坐标 180x480 pt）。
    func hitTest(point: CGPoint) -> String? {
        for item in keys {
            if item.bounds.count == 4 {
                let rect = CGRect(x: item.bounds[0], y: item.bounds[1],
                                  width: item.bounds[2], height: item.bounds[3])
                if !rect.insetBy(dx: -1.5, dy: -1.5).contains(point) {
                    continue
                }
            }
            if Self.pointInEvenOddPolygons(point, polygons: item.hitPaths) {
                return item.key
            }
        }
        return nil
    }

    /// 多重闭合轮廓的奇偶规则射线法：所有子轮廓共享奇偶翻转（与 Blender 导出的带孔/扇区轮廓一致）。
    static func pointInEvenOddPolygons(_ point: CGPoint, polygons: [[[Double]]]) -> Bool {
        let px = Double(point.x)
        let py = Double(point.y)
        var inside = false
        for ring in polygons {
            let count = ring.count
            guard count >= 3 else { continue }
            var j = count - 1
            for i in 0..<count {
                let pi = ring[i]
                let pj = ring[j]
                if pi.count >= 2 && pj.count >= 2 {
                    let xi = pi[0], yi = pi[1]
                    let xj = pj[0], yj = pj[1]
                    let intersects = ((yi > py) != (yj > py))
                        && (px < (xj - xi) * (py - yi) / (yj - yi) + xi)
                    if intersects { inside.toggle() }
                }
                j = i
            }
        }
        return inside
    }
}

// MARK: - 运行时 3D/2D 资产定位（兼容 .app Bundle 与 ./build.sh 开发目录）

enum RemoteAssetBundle {
    static let requiredModelFiles: [String] = [
        "rc003.usdz",
        "rc001.usdz",
        "g9n9n.usdz",
        "gy3le.usdz",
        "models-manifest.json",
    ]

    static let requiredArtworkDirectories: [String] = [
        "rc003-xiaomi-2-pro",
        "rc001-xiaomi-2",
        "g9n9n-chromecast",
        "gy3le-google-streamer",
    ]

    static let requiredArtworkFiles: [String] = [
        "light@2x.png",
        "light@3x.png",
        "dark@2x.png",
        "dark@3x.png",
        "hotspots.json",
    ]

    static let requiredBrandAppFiles: [String] = [
        "AppIcon.icns",
        "AppIcon-master.png",
        "MenuBarTemplate.png",
        "MenuBarTemplate@2x.png",
    ]

    private static func hasRemoteAssets(at dir: URL) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: dir.appendingPathComponent("RemoteModels/models-manifest.json").path)
            || fm.fileExists(atPath: dir.appendingPathComponent("RemoteArtwork/rc003-xiaomi-2-pro/hotspots.json").path)
    }

    /// 查找顺序：.app/Contents/Resources -> 可执行文件逐级上溯的 Resources/ -> 当前工作目录 Resources/。
    static func resourcesRoot() -> URL? {
        if let bundleRes = Bundle.main.resourceURL, hasRemoteAssets(at: bundleRes) {
            return bundleRes
        }
        let execURL = URL(fileURLWithPath: CommandLine.arguments.first ?? "").resolvingSymlinksInPath()
        var cursor = execURL.deletingLastPathComponent()
        for _ in 0..<5 {
            let candidate = cursor.appendingPathComponent("Resources", isDirectory: true)
            if hasRemoteAssets(at: candidate) { return candidate }
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path { break }
            cursor = parent
        }
        let cwdRes = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
        if hasRemoteAssets(at: cwdRes) { return cwdRes }
        return nil
    }

    static func usdzURL(fileName: String) -> URL? {
        guard let root = resourcesRoot() else { return nil }
        let url = root.appendingPathComponent("RemoteModels/\(fileName)")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func manifestURL() -> URL? {
        guard let root = resourcesRoot() else { return nil }
        let url = root.appendingPathComponent("RemoteModels/models-manifest.json")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func artworkImageURL(directory: String, dark: Bool, scale: Int) -> URL? {
        guard let root = resourcesRoot() else { return nil }
        let theme = dark ? "dark" : "light"
        let clampedScale = scale >= 3 ? 3 : 2
        let url = root.appendingPathComponent("RemoteArtwork/\(directory)/\(theme)@\(clampedScale)x.png")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func hotspotsURL(directory: String) -> URL? {
        guard let root = resourcesRoot() else { return nil }
        let url = root.appendingPathComponent("RemoteArtwork/\(directory)/hotspots.json")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func audioDriverManifestURL() -> URL? {
        guard let root = resourcesRoot() else { return nil }
        let url = root.appendingPathComponent("AudioDrivers/blackhole.json")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func isSafeAssetFileName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains("\\") && !name.contains("..")
    }

    static func blackHolePkgURL(fileName: String = "BlackHole2ch.pkg") -> URL? {
        guard isSafeAssetFileName(fileName), let root = resourcesRoot() else { return nil }
        let url = root.appendingPathComponent("AudioDrivers/\(fileName)")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func brandLogoURL(fileName: String) -> URL? {
        guard isSafeAssetFileName(fileName), let root = resourcesRoot() else { return nil }
        let url = root.appendingPathComponent("BrandLogos/\(fileName)")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func appIconURL() -> URL? {
        guard let root = resourcesRoot() else { return nil }
        let url = root.appendingPathComponent("AppIcon.icns")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func appIconMasterURL() -> URL? {
        guard let root = resourcesRoot() else { return nil }
        let url = root.appendingPathComponent("AppIcon-master.png")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func menuBarTemplateURL(scale: Int) -> URL? {
        guard let root = resourcesRoot() else { return nil }
        let fileName = scale >= 2 ? "MenuBarTemplate@2x.png" : "MenuBarTemplate.png"
        let url = root.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static let manifestLock = NSLock()
    nonisolated(unsafe) private static var cachedManifest: [String: Remote3DManifestEntry]?

    static func loadManifest() -> [String: Remote3DManifestEntry]? {
        manifestLock.lock()
        if let cached = cachedManifest {
            manifestLock.unlock()
            return cached
        }
        manifestLock.unlock()

        guard let url = manifestURL(),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: Remote3DManifestEntry].self, from: data) else {
            return nil
        }
        manifestLock.lock()
        cachedManifest = decoded
        manifestLock.unlock()
        return decoded
    }

    static func loadHotspots(directory: String) -> RemoteArtworkHotspots? {
        guard let url = hotspotsURL(directory: directory),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(RemoteArtworkHotspots.self, from: data)
    }
}
