import Foundation

struct QualityOption: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
}

/// 从 playurl 返回的 DASH 列表中选择视频/音频流与生成清晰度选项、文案（纯函数，便于测试）。
enum PlaybackStreamSelection {
    /// 可用视频流：优先 AVC（codecid=7），要求带 segment_base 与 baseURL。
    static func usableVideoStreams(dash: PlayInfo.Dash) -> [PlayInfo.Stream] {
        let usable = dash.video.filter { $0.segmentBase != nil && !$0.baseURL.isEmpty }
        let avc = usable.filter { $0.codecid == 7 }
        return avc.isEmpty ? usable : avc
    }

    /// 默认清晰度：1080P（与原生客户端默认一致，4K 等高码率流需手动切换）。
    static let defaultQualityID = 80

    /// 选视频流：指定清晰度时优先精确匹配，其次回退到不高于它的最高档；未指定（0）时按默认 1080P 选择。
    static func pickVideoStream(dash: PlayInfo.Dash, preferredQuality: Int) -> PlayInfo.Stream? {
        let pool = usableVideoStreams(dash: dash)
        guard !pool.isEmpty else { return nil }
        let preferred = preferredQuality > 0 ? preferredQuality : defaultQualityID
        if let exact = pool.filter({ $0.id == preferred }).max(by: { $0.bandwidth < $1.bandwidth }) {
            return exact
        }
        if let lower = pool.filter({ $0.id <= preferred }).max(by: { lhs, rhs in
            lhs.id != rhs.id ? lhs.id < rhs.id : lhs.bandwidth < rhs.bandwidth
        }) {
            return lower
        }
        return pool.max(by: { $0.bandwidth < $1.bandwidth })
    }

    /// 选音频流：可用范围内码率最高。
    static func pickAudioStream(dash: PlayInfo.Dash) -> PlayInfo.Stream? {
        dash.audio
            .filter { $0.segmentBase != nil && !$0.baseURL.isEmpty }
            .max(by: { $0.bandwidth < $1.bandwidth })
    }

    /// 可选清晰度列表（从实际可用视频流提取，按清晰度 id 降序）。
    static func qualityOptions(from info: PlayInfo) -> [QualityOption] {
        guard let dash = info.dash else { return [] }
        let ids = Set(usableVideoStreams(dash: dash).map(\.id))
        return ids.sorted(by: >).map { QualityOption(id: $0, title: qualityTitle(in: info, qualityID: $0)) }
    }

    static func qualityTitle(in info: PlayInfo, qualityID: Int) -> String {
        if let index = info.acceptQuality.firstIndex(of: qualityID), index < info.acceptDescription.count {
            return info.acceptDescription[index]
        }
        return "清晰度 \(qualityID)"
    }

    /// 播放页信息栏文案，例如「高清 1080P · AVC · 1920×1080」。
    static func qualityLabel(playInfo: PlayInfo, stream: PlayInfo.Stream) -> String {
        let codecName: String
        switch stream.codecid ?? 0 {
        case 7: codecName = "AVC"
        case 12: codecName = "HEVC"
        case 13: codecName = "AV1"
        default: codecName = stream.codecs ?? ""
        }
        var parts: [String] = [qualityTitle(in: playInfo, qualityID: stream.id)]
        if !codecName.isEmpty { parts.append(codecName) }
        if let width = stream.width, let height = stream.height, width > 0, height > 0 {
            parts.append("\(width)×\(height)")
        }
        return parts.joined(separator: " · ")
    }
}
