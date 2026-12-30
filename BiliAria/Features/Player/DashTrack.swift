import Foundation

struct ByteRange: Codable, Sendable, Equatable {
    let offset: Int
    let length: Int
}

struct DashSegment: Codable, Sendable, Equatable {
    let offset: Int
    let length: Int
    let duration: Double
}

struct DashTrackInfo: Sendable {
    let codecs: String
    let bandwidth: Int64
    let width: Int
    let height: Int
    let qualityID: Int
    let codecid: Int
}

/// 由 playurl DASH 单文件 fMP4 的 sidx 索引拆出的分片轨道。
struct DashTrack: Codable, Sendable {
    let kind: String
    let baseURLs: [String]
    let initRange: ByteRange
    let segments: [DashSegment]
    let totalDuration: Double
    let maxSegmentDuration: Double
    let codecs: String
    let bandwidth: Int64
    let width: Int
    let height: Int
    let qualityID: Int
    let codecid: Int
}

struct SidxEntry: Sendable, Equatable {
    let size: Int
    let durationTicks: UInt32
}

struct SidxResult: Sendable, Equatable {
    let timescale: UInt32
    let firstOffset: Int
    let entries: [SidxEntry]
    /// 相对传入数据起点的 sidx box 结束偏移（不含）。
    let boxEnd: Int
}

enum DashTrackError: Error, LocalizedError {
    case missingSegmentBase(String)
    case headFetchFailed(String)
    case sidxNotFound
    case invalidSidx
    case emptySegments(String)

    var errorDescription: String? {
        switch self {
        case .missingSegmentBase(let kind): return "\(kind) 缺少 segment_base"
        case .headFetchFailed(let kind): return "\(kind) 初始化分片获取失败"
        case .sidxNotFound: return "未找到 sidx 索引"
        case .invalidSidx: return "sidx 索引无效"
        case .emptySegments(let kind): return "\(kind) 索引为空"
        }
    }
}

private extension Data {
    func be16(_ offset: Int) -> UInt16 {
        withUnsafeBytes { UInt16(bigEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self)) }
    }
    func be32(_ offset: Int) -> UInt32 {
        withUnsafeBytes { UInt32(bigEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
    }
    func be64(_ offset: Int) -> UInt64 {
        withUnsafeBytes { UInt64(bigEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self)) }
    }
}

/// 解析形如 "935-3278" 的闭区间字节范围。
func parseByteRange(_ text: String) -> ByteRange? {
    let parts = text.split(separator: "-")
    guard parts.count == 2, let start = Int(parts[0]), let end = Int(parts[1]), end >= start else { return nil }
    return ByteRange(offset: start, length: end - start + 1)
}

/// 解析 ISO BMFF 的 sidx box（支持 version 0/1）。
func parseSidx(in data: Data) throws -> SidxResult {
    var pos = 0
    while pos + 8 <= data.count {
        let rawSize = Int(data.be32(pos))
        let type = String(bytes: data[(pos + 4)..<(pos + 8)], encoding: .ascii) ?? ""
        var boxSize = rawSize
        var headerLength = 8
        if rawSize == 1 {
            guard pos + 16 <= data.count else { break }
            boxSize = Int(data.be64(pos + 8))
            headerLength = 16
        } else if rawSize == 0 {
            boxSize = data.count - pos
        }
        guard boxSize >= headerLength, pos + boxSize <= data.count else { break }
        if type == "sidx" {
            let version = data[pos + 8]
            let timescale = data.be32(pos + 16)
            var p = pos + 20
            var firstOffset = 0
            if version == 0 {
                firstOffset = Int(data.be32(p + 4))
                p += 8
            } else {
                firstOffset = Int(data.be64(p + 8))
                p += 16
            }
            guard p + 4 <= pos + boxSize else { throw DashTrackError.invalidSidx }
            p += 2
            let count = Int(data.be16(p))
            p += 2
            guard p + count * 12 <= pos + boxSize else { throw DashTrackError.invalidSidx }
            var entries: [SidxEntry] = []
            entries.reserveCapacity(count)
            for _ in 0..<count {
                let w1 = data.be32(p)
                let w2 = data.be32(p + 4)
                entries.append(SidxEntry(size: Int(w1 & 0x7fff_ffff), durationTicks: w2))
                p += 12
            }
            return SidxResult(timescale: timescale, firstOffset: firstOffset, entries: entries, boxEnd: pos + boxSize)
        }
        pos += boxSize
    }
    throw DashTrackError.sidxNotFound
}

func buildDashTrack(
    kind: String,
    baseURLs: [String],
    initRange: ByteRange,
    indexRange: ByteRange,
    head: Data,
    info: DashTrackInfo
) throws -> DashTrack {
    guard indexRange.offset >= 0, indexRange.length > 0, indexRange.offset + indexRange.length <= head.count else {
        throw DashTrackError.headFetchFailed(kind)
    }
    let indexData = head.subdata(in: indexRange.offset..<(indexRange.offset + indexRange.length))
    let sidx = try parseSidx(in: indexData)
    guard sidx.timescale > 0 else { throw DashTrackError.invalidSidx }

    var cursor = indexRange.offset + sidx.boxEnd + sidx.firstOffset
    var segments: [DashSegment] = []
    segments.reserveCapacity(sidx.entries.count)
    var total = 0.0
    var maxDuration = 0.0
    for entry in sidx.entries {
        let duration = Double(entry.durationTicks) / Double(sidx.timescale)
        segments.append(DashSegment(offset: cursor, length: entry.size, duration: duration))
        cursor += entry.size
        total += duration
        maxDuration = max(maxDuration, duration)
    }
    guard !segments.isEmpty else { throw DashTrackError.emptySegments(kind) }

    return DashTrack(
        kind: kind,
        baseURLs: baseURLs,
        initRange: initRange,
        segments: segments,
        totalDuration: total,
        maxSegmentDuration: maxDuration,
        codecs: info.codecs,
        bandwidth: info.bandwidth,
        width: info.width,
        height: info.height,
        qualityID: info.qualityID,
        codecid: info.codecid
    )
}

extension DashTrack {
    /// 拉取 init/index 字节并解析 sidx；自动在 baseURL 与 backupURL 间回退。
    static func load(stream: PlayInfo.Stream, kind: String, http: BiliHTTP) async throws -> DashTrack {
        var candidates = [stream.baseURL] + stream.backupURLs
        candidates.removeAll { $0.isEmpty }
        guard !candidates.isEmpty else { throw DashTrackError.missingSegmentBase(kind) }
        guard let initRange = parseByteRange(stream.segmentBase?.initialization ?? ""),
              let indexRange = parseByteRange(stream.segmentBase?.indexRange ?? "") else {
            throw DashTrackError.missingSegmentBase(kind)
        }

        let headLength = indexRange.offset + indexRange.length
        // 所有 CDN 候选同时拉取极小的 init+sidx 头部，取最先返回的地址作为后续主地址（顺带完成测速）
        let headURLs = candidates.compactMap { candidate -> (String, URL)? in
            guard let url = URL(string: candidate) else { return nil }
            return (candidate, url)
        }
        var head: Data?
        var workingURL = ""
        var lastError: Error = DashTrackError.headFetchFailed(kind)
        await withTaskGroup(of: (String, Data?).self) { group in
            for (candidate, url) in headURLs {
                group.addTask {
                    do {
                        let data = try await http.data(for: url, headers: ["Range": "bytes=0-\(headLength - 1)"])
                        return (candidate, data.count >= headLength ? data : nil)
                    } catch {
                        return (candidate, nil)
                    }
                }
            }
            while let (candidate, data) = await group.next() {
                if let data {
                    if head == nil {
                        head = data.subdata(in: 0..<headLength)
                        workingURL = candidate
                    }
                    group.cancelAll()
                    break
                }
            }
        }
        guard let head else { throw lastError }

        var ordered = [workingURL]
        ordered.append(contentsOf: candidates.filter { $0 != workingURL })
        let info = DashTrackInfo(
            codecs: stream.codecs ?? "",
            bandwidth: stream.bandwidth,
            width: stream.width ?? 0,
            height: stream.height ?? 0,
            qualityID: stream.id,
            codecid: stream.codecid ?? 0
        )
        return try buildDashTrack(
            kind: kind,
            baseURLs: ordered,
            initRange: initRange,
            indexRange: indexRange,
            head: head,
            info: info
        )
    }
}
