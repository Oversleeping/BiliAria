import Foundation

/// 把 DASH 分片轨道生成为 AVPlayer 可播的 HLS 播放列表（video/audio 双轨）。
enum DashHLSPlaylist {
    static func master(base: String, video: DashTrack, audio: DashTrack) -> String {
        let bandwidth = video.bandwidth + audio.bandwidth
        let codecs = [video.codecs, audio.codecs].filter { !$0.isEmpty }.joined(separator: ",")
        let streamAttributes = [
            "BANDWIDTH=\(bandwidth)",
            video.width > 0 && video.height > 0 ? "RESOLUTION=\(video.width)x\(video.height)" : nil,
            codecs.isEmpty ? nil : "CODECS=\"\(codecs)\"",
            "AUDIO=\"aud\"",
        ].compactMap { $0 }.joined(separator: ",")
        return [
            "#EXTM3U",
            "#EXT-X-VERSION:7",
            "#EXT-X-INDEPENDENT-SEGMENTS",
            "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"aud\",NAME=\"Audio\",DEFAULT=YES,AUTOSELECT=YES,URI=\"\(base)/audio.m3u8\"",
            "#EXT-X-STREAM-INF:\(streamAttributes)",
            "\(base)/video.m3u8",
        ].joined(separator: "\n") + "\n"
    }

    static func media(base: String, track: DashTrack, prefix: String) -> String {
        var lines = [
            "#EXTM3U",
            "#EXT-X-VERSION:7",
            "#EXT-X-TARGETDURATION:\(Int(ceil(track.maxSegmentDuration)))",
            "#EXT-X-MEDIA-SEQUENCE:0",
            "#EXT-X-PLAYLIST-TYPE:VOD",
            "#EXT-X-MAP:URI=\"\(base)/\(prefix)/init\"",
        ]
        for (index, segment) in track.segments.enumerated() {
            lines.append(String(format: "#EXTINF:%.6f,", segment.duration))
            lines.append("\(base)/\(prefix)/seg/\(index)")
        }
        lines.append("#EXT-X-ENDLIST")
        return lines.joined(separator: "\n") + "\n"
    }
}
