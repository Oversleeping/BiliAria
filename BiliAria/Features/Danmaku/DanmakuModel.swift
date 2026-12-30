import Foundation
import Observation
import UIKit

enum DanmakuKind: Sendable, Equatable {
    case scroll
    case top
    case bottom
}

/// 弹幕允许出现的区域：行数或屏幕比例（从视频顶部往下算）。
enum DanmakuArea: String, CaseIterable, Identifiable, Codable, Sendable {
    case oneLine
    case twoLines
    case quarter
    case half
    case full

    var id: String { rawValue }

    var title: String {
        switch self {
        case .oneLine: return "1 行"
        case .twoLines: return "2 行"
        case .quarter: return "1/4 屏"
        case .half: return "1/2 屏"
        case .full: return "全屏"
        }
    }
}

struct DanmakuDisplayItem: Identifiable, Sendable {
    let id: String
    let content: String
    let color: UInt32
    let kind: DanmakuKind
    let startTime: Double
    let duration: Double
    let lane: Int
    let textWidth: Double
}

/// 弹幕显示调度：按 6 分钟分段懒加载，按时间贪心分配滚动/顶部/底部车道，供 Canvas 逐帧渲染。
@MainActor
@Observable
final class DanmakuModel {
    static let laneCount = 16
    static let fixedLaneCount = 3
    static let baseLaneHeight: Double = 24
    static let topInset: Double = 6
    static let bottomInset: Double = 6
    static let speed: Double = 110
    static let nominalWidth: Double = 390
    static let baseFontSize: CGFloat = 15
    static let fixedDuration: Double = 4.0
    static let laneGap: Double = 0.4
    static let segmentLength: Double = 360

    private(set) var items: [DanmakuDisplayItem] = []
    private(set) var isEnabled = true
    private(set) var isLoading = false
    private(set) var loadedSegments: Set<Int> = []

    var opacity: Double = 1.0 {
        didSet {
            guard opacity != oldValue else { return }
            persistSettings()
        }
    }
    var fontScale: Double = 1.0 {
        didSet {
            guard fontScale != oldValue else { return }
            persistSettings()
            rebuildLayout()
        }
    }
    var speedScale: Double = 1.0 {
        didSet {
            guard speedScale != oldValue else { return }
            persistSettings()
            rebuildLayout()
        }
    }
    var area: DanmakuArea = .full {
        didSet {
            guard area != oldValue else { return }
            persistSettings()
        }
    }

    var scaledFontSize: CGFloat { Self.baseFontSize * fontScale }
    var laneHeight: Double { Self.baseLaneHeight * fontScale }
    var scrollSpeed: Double { Self.speed * speedScale }

    /// 当前画布高度与显示区域设置下，最多显示几条滚动弹幕车道。
    func visibleScrollLaneLimit(canvasHeight: Double) -> Int {
        let height = canvasHeight > 0 ? canvasHeight : Self.nominalWidth * 9.0 / 16.0
        let areaHeight: Double
        switch area {
        case .oneLine: areaHeight = Self.topInset + laneHeight
        case .twoLines: areaHeight = Self.topInset + laneHeight * 2
        case .quarter: areaHeight = height * 0.25
        case .half: areaHeight = height * 0.5
        case .full: areaHeight = height
        }
        let fit = Int(floor((areaHeight - Self.topInset) / max(laneHeight, 1)))
        return min(Self.laneCount, max(1, fit))
    }

    private let loader: @Sendable (Int) async -> [DanmakuRaw]?
    private let cid: Int64
    private let aid: Int64
    private let segmentCount: Int
    private let settingsDefaults: UserDefaults
    private var requestedSegments: Set<Int> = []
    private var pendingCount = 0
    private var candidates: [Candidate] = []
    private var maxDuration: Double = 0
    private var started = false

    private struct Candidate {
        let content: String
        let color: UInt32
        let kind: DanmakuKind
        let startTime: Double
        let baseWidth: Double
    }

    private struct StoredSettings: Codable {
        var opacity: Double
        var fontScale: Double
        var speedScale: Double
        var area: DanmakuArea?
    }

    init(
        client: BiliClient,
        cid: Int64,
        aid: Int64,
        totalDuration: Double,
        loader: (@Sendable (Int) async -> [DanmakuRaw]?)? = nil,
        settingsDefaults: UserDefaults = .standard
    ) {
        self.cid = cid
        self.aid = aid
        self.settingsDefaults = settingsDefaults
        let seconds = totalDuration > 0 ? totalDuration : Self.segmentLength
        self.segmentCount = max(1, Int(ceil(seconds / Self.segmentLength)))
        if let loader {
            self.loader = loader
        } else {
            self.loader = { segment in
                try? await client.danmakuSegment(cid: cid, aid: aid, segmentIndex: segment)
            }
        }
        let stored = Self.loadSettings(from: settingsDefaults)
        self.opacity = stored.opacity
        self.fontScale = stored.fontScale
        self.speedScale = stored.speedScale
        self.area = stored.area ?? .full
    }

    // MARK: - 控制

    func toggleEnabled() {
        isEnabled.toggle()
    }

    func resetSettings() {
        opacity = 1.0
        fontScale = 1.0
        speedScale = 1.0
        area = .full
    }

    /// 开始加载首个分段并预取下一段。
    func start() {
        guard !started else { return }
        started = true
        ensureSegment(1)
        ensureSegment(2)
    }

    /// 播放推进到 time 秒时，按需加载当前分段与下一分段。
    func advance(to time: Double) {
        guard started, time.isFinite, time >= 0 else { return }
        let index = min(segmentCount, max(1, Int(time / Self.segmentLength) + 1))
        ensureSegment(index)
        ensureSegment(index + 1)
    }

    /// 当前时间的可见弹幕（依赖 items 按 startTime 升序，二分跳过过期区间）。
    func activeItems(at time: Double) -> [DanmakuDisplayItem] {
        guard isEnabled, !items.isEmpty, time.isFinite else { return [] }
        let lowerBound = time - maxDuration
        var lo = 0
        var hi = items.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if items[mid].startTime < lowerBound { lo = mid + 1 } else { hi = mid }
        }
        var result: [DanmakuDisplayItem] = []
        var index = lo
        while index < items.count, items[index].startTime <= time {
            let item = items[index]
            if time < item.startTime + item.duration {
                result.append(item)
            }
            index += 1
        }
        return result
    }

    /// 直接注入一批原始弹幕并重排（供分段回填与测试使用）。
    func ingest(_ raw: [DanmakuRaw]) {
        absorb(raw)
        rebuildLayout()
    }

    // MARK: - 分段加载

    private func ensureSegment(_ index: Int) {
        guard (1...segmentCount).contains(index), !requestedSegments.contains(index) else { return }
        requestedSegments.insert(index)
        pendingCount += 1
        isLoading = true
        let loader = self.loader
        let segment = index
        Task { [weak self] in
            let raw = await loader(segment)
            self?.finishSegment(segment, raw: raw)
        }
    }

    private func finishSegment(_ segment: Int, raw: [DanmakuRaw]?) {
        pendingCount = max(0, pendingCount - 1)
        if pendingCount == 0 {
            isLoading = false
        }
        guard let raw else { return }
        loadedSegments.insert(segment)
        absorb(raw)
        rebuildLayout()
    }

    // MARK: - 排布

    private func absorb(_ raw: [DanmakuRaw]) {
        for item in raw {
            let kind: DanmakuKind
            switch item.mode {
            case 1, 2, 3:
                kind = .scroll
            case 4:
                kind = .bottom
            case 5:
                kind = .top
            default:
                continue
            }
            guard !item.content.isEmpty, item.content.count <= 40 else { continue }
            candidates.append(Candidate(
                content: item.content,
                color: item.color,
                kind: kind,
                startTime: item.progress,
                baseWidth: Self.measure(item.content)
            ))
        }
    }

    private func rebuildLayout() {
        let sorted = candidates.sorted { $0.startTime < $1.startTime }
        var scrollAvailable = Array(repeating: -1.0, count: Self.laneCount)
        var topAvailable = Array(repeating: -1.0, count: Self.fixedLaneCount)
        var bottomAvailable = Array(repeating: -1.0, count: Self.fixedLaneCount)
        var laidOut: [DanmakuDisplayItem] = []
        laidOut.reserveCapacity(sorted.count)
        var longest: Double = 0
        for (index, candidate) in sorted.enumerated() {
            let width = candidate.baseWidth * fontScale
            let duration: Double
            let lane: Int
            switch candidate.kind {
            case .scroll:
                duration = (Self.nominalWidth + width) / max(scrollSpeed, 1)
                guard let picked = scrollAvailable.firstIndex(where: { $0 <= candidate.startTime - Self.laneGap }) else { continue }
                scrollAvailable[picked] = candidate.startTime + duration
                lane = picked
            case .top:
                duration = Self.fixedDuration
                guard let picked = topAvailable.firstIndex(where: { $0 <= candidate.startTime - Self.laneGap }) else { continue }
                topAvailable[picked] = candidate.startTime + duration
                lane = picked
            case .bottom:
                duration = Self.fixedDuration
                guard let picked = bottomAvailable.firstIndex(where: { $0 <= candidate.startTime - Self.laneGap }) else { continue }
                bottomAvailable[picked] = candidate.startTime + duration
                lane = picked
            }
            longest = max(longest, duration)
            laidOut.append(DanmakuDisplayItem(
                id: "\(index)-\(Int(candidate.startTime * 1000))",
                content: candidate.content,
                color: candidate.color,
                kind: candidate.kind,
                startTime: candidate.startTime,
                duration: duration,
                lane: lane,
                textWidth: width
            ))
        }
        items = laidOut
        maxDuration = longest
    }

    // MARK: - 设置持久化

    private static let settingsKey = "biliaria.danmaku.settings.v1"

    private static func loadSettings(from defaults: UserDefaults) -> StoredSettings {
        guard let data = defaults.data(forKey: settingsKey),
              let decoded = try? JSONDecoder().decode(StoredSettings.self, from: data) else {
            return StoredSettings(opacity: 1.0, fontScale: 1.0, speedScale: 1.0, area: .full)
        }
        return StoredSettings(
            opacity: min(max(decoded.opacity, 0.1), 1.0),
            fontScale: min(max(decoded.fontScale, 0.75), 1.5),
            speedScale: min(max(decoded.speedScale, 0.5), 2.0),
            area: decoded.area ?? .full
        )
    }

    private func persistSettings() {
        let stored = StoredSettings(opacity: opacity, fontScale: fontScale, speedScale: speedScale, area: area)
        if let data = try? JSONEncoder().encode(stored) {
            settingsDefaults.set(data, forKey: Self.settingsKey)
        }
    }

    static func measure(_ text: String) -> Double {
        let font = UIFont.systemFont(ofSize: baseFontSize, weight: .medium)
        return Double((text as NSString).size(withAttributes: [.font: font]).width)
    }
}
