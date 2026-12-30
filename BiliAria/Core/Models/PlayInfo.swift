import Foundation

/// 播放地址接口返回的播放信息，以 DASH（音视频分离）为主，保留 durl 兼容。
struct PlayInfo: Decodable, Sendable {
    struct Stream: Decodable, Sendable {
        struct SegmentBase: Decodable, Sendable {
            /// 形如 "0-934" 的闭区间字节范围。
            let initialization: String?
            /// 形如 "935-3278" 的闭区间字节范围。
            let indexRange: String?

            private enum CodingKeys: String, CodingKey {
                case initialization = "Initialization"
                case indexRange
                case initializationSnake = "initialization"
                case indexRangeSnake = "index_range"
            }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                initialization = (try? container.decodeIfPresent(String.self, forKey: .initialization))
                    ?? (try? container.decodeIfPresent(String.self, forKey: .initializationSnake))
                indexRange = (try? container.decodeIfPresent(String.self, forKey: .indexRange))
                    ?? (try? container.decodeIfPresent(String.self, forKey: .indexRangeSnake))
            }
        }

        let id: Int
        let baseURL: String
        let backupURLs: [String]
        let bandwidth: Int64
        let mimeType: String?
        let codecs: String?
        let width: Int?
        let height: Int?
        let codecid: Int?
        let frameRate: String?
        let segmentBase: SegmentBase?

        private enum CodingKeys: String, CodingKey {
            case id, bandwidth, codecs, width, height, codecid
            case baseUrl, baseURLSnake = "base_url"
            case backupUrl, backupURLSnake = "backup_url"
            case mimeType, mimeTypeSnake = "mime_type"
            case frameRate, frameRateSnake = "frame_rate"
            case segmentBase = "SegmentBase"
            case segmentBaseSnake = "segment_base"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = container.flexInt(.id) ?? 0
            baseURL = container.flexString(.baseUrl) ?? container.flexString(.baseURLSnake) ?? ""
            backupURLs = (try? container.decodeIfPresent([String].self, forKey: .backupUrl))
                ?? (try? container.decodeIfPresent([String].self, forKey: .backupURLSnake))
                ?? []
            bandwidth = container.flexInt64(.bandwidth) ?? 0
            mimeType = container.flexString(.mimeType) ?? container.flexString(.mimeTypeSnake)
            codecs = container.flexString(.codecs)
            width = container.flexInt(.width)
            height = container.flexInt(.height)
            codecid = container.flexInt(.codecid)
            frameRate = container.flexString(.frameRate) ?? container.flexString(.frameRateSnake)

            if let base = try? container.decodeIfPresent(SegmentBase.self, forKey: .segmentBase) {
                segmentBase = base
            } else if let base = try? container.decodeIfPresent(SegmentBase.self, forKey: .segmentBaseSnake) {
                segmentBase = base
            } else {
                segmentBase = nil
            }
        }
    }

    struct Durl: Decodable, Sendable {
        let length: Int?
        let size: Int64?
        let url: String?
        let backupURLs: [String]

        private enum CodingKeys: String, CodingKey {
            case length, size, url
            case backupUrl, backupURLSnake = "backup_url"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            length = container.flexInt(.length)
            size = container.flexInt64(.size)
            url = container.flexString(.url)
            backupURLs = (try? container.decodeIfPresent([String].self, forKey: .backupUrl))
                ?? (try? container.decodeIfPresent([String].self, forKey: .backupURLSnake))
                ?? []
        }
    }

    struct Dash: Decodable, Sendable {
        let duration: Int?
        let video: [Stream]
        let audio: [Stream]
    }

    let quality: Int
    let format: String?
    let timelength: Int?
    let acceptQuality: [Int]
    let acceptDescription: [String]
    let dash: Dash?
    let durl: [Durl]?

    private enum CodingKeys: String, CodingKey {
        case quality, format, timelength, dash, durl
        case acceptQuality = "accept_quality"
        case acceptDescription = "accept_description"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        quality = container.flexInt(.quality) ?? 0
        format = container.flexString(.format)
        timelength = container.flexInt(.timelength)
        acceptQuality = (try? container.decodeIfPresent([Int].self, forKey: .acceptQuality)) ?? []
        acceptDescription = (try? container.decodeIfPresent([String].self, forKey: .acceptDescription)) ?? []
        dash = try? container.decodeIfPresent(Dash.self, forKey: .dash)
        durl = try? container.decodeIfPresent([Durl].self, forKey: .durl)
    }
}
