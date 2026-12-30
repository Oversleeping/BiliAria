import Foundation

/// B 站接口客户端：负责匿名初始化（buvid）、WBI 签名、Cookie 会话与各业务接口。
actor BiliClient {
    private let http: BiliHTTP
    private let credentialStore: BiliCredentialStore
    private var didBootstrap = false
    private var bootstrapTask: Task<Void, Error>?
    private var mixinKey: String?
    private var mixinKeyFetchedAt: Date?
    private let wbiKeyLifetime: TimeInterval = 6 * 3600

    init(http: BiliHTTP = BiliHTTP(), credentialStore: BiliCredentialStore = BiliCredentialStore()) {
        self.http = http
        self.credentialStore = credentialStore
    }

    // MARK: - 会话初始化

    /// 恢复已保存的登录态、获取匿名设备标识（buvid3/buvid4）并预热首页 Cookie（b_nut 等）。可重复调用，仅首次生效。
    func bootstrap() async throws {
        if didBootstrap { return }
        // 单飞：并发调用共享同一次初始化，避免直播页同时发起多个重复请求
        if let task = bootstrapTask {
            try await task.value
            return
        }
        let task = Task { try await self.performBootstrap() }
        bootstrapTask = task
        do {
            try await task.value
            bootstrapTask = nil
        } catch {
            bootstrapTask = nil
            throw error
        }
    }

    private func performBootstrap() async throws {
        if let saved = credentialStore.load(), !saved.isEmpty {
            await http.restoreCookies(saved)
        }
        guard let homeURL = URL(string: "https://www.bilibili.com/") else {
            throw BiliAPIError.invalidURL
        }
        if await http.cookie(named: "buvid3") == nil {
            guard let spiURL = URL(string: "https://api.bilibili.com/x/frontend/finger/spi") else {
                throw BiliAPIError.invalidURL
            }
            let spi: SpiPayload = try decode(try await http.data(for: spiURL))
            if let buvid3 = spi.b3, !buvid3.isEmpty { await http.setCookie(name: "buvid3", value: buvid3) }
            if let buvid4 = spi.b4, !buvid4.isEmpty { await http.setCookie(name: "buvid4", value: buvid4) }
        }
        _ = try await http.data(for: homeURL)
        didBootstrap = true
    }

    // MARK: - 业务接口

    /// 首页推荐流（需 WBI 签名），自动过滤广告、直播等非普通视频条目。
    func recommendFeed(freshIdx: Int = 1, yNum: Int = 4) async throws -> [BiliVideo] {
        try await bootstrap()
        let uniqID = "\(Int(Date().timeIntervalSince1970 * 1000))\(Int.random(in: 10_000_000...99_999_999))"
        let params: [String: String] = [
            "web_location": "1430650",
            "y_num": "\(yNum)",
            "fresh_type": "4",
            "feed_version": "V8",
            "fresh_idx_1h": "1",
            "homepage_ver": "1",
            "fresh_idx": "\(freshIdx)",
            "brush": "0",
            "uniq_id": uniqID,
        ]
        let payload: RecommendFeedPayload = try await fetchSigned("/x/web-interface/wbi/index/top/feed/rcmd", params: params)
        return payload.items.filter { $0.goto == "av" && !$0.bvid.isEmpty && $0.cid > 0 }
    }

    /// 热门视频列表（无需签名）。
    func popular(page: Int = 1, pageSize: Int = 20) async throws -> [BiliVideo] {
        try await bootstrap()
        let payload: PopularPayload = try await fetch("/x/web-interface/popular", params: ["pn": "\(page)", "ps": "\(pageSize)"])
        return payload.items.filter { !$0.bvid.isEmpty }
    }

    /// 视频详情（含 cid 与分 P 列表）。
    func videoDetail(bvid: String) async throws -> VideoDetail {
        try await bootstrap()
        return try await fetch("/x/web-interface/view", params: ["bvid": bvid])
    }

    /// 播放地址（需 WBI 签名），默认请求 DASH 与全部清晰度位（fnval=4048）。
    func playURL(bvid: String, cid: Int64, quality: Int = 80) async throws -> PlayInfo {
        try await bootstrap()
        let params: [String: String] = [
            "bvid": bvid,
            "cid": "\(cid)",
            "fnval": "4048",
            "fnver": "0",
            "fourk": "1",
            "qn": "\(quality)",
        ]
        return try await fetchSigned("/x/player/wbi/playurl", params: params)
    }

    // MARK: - 评论与弹幕

    /// 视频评论（热门排序 2 / 时间排序 0，分页）。
    func comments(aid: Int64, page: Int = 1, pageSize: Int = 20, sort: Int = 2) async throws -> CommentPage {
        try await bootstrap()
        let payload: ReplyPayload = try await fetch("/x/v2/reply", params: [
            "type": "1",
            "oid": "\(aid)",
            "sort": "\(sort)",
            "ps": "\(pageSize)",
            "pn": "\(page)",
        ])
        let items = (payload.replies ?? []).filter { $0.id > 0 }
        let total = Int64(payload.page?.count ?? 0)
        let current = payload.page?.num ?? page
        let size = payload.page?.size ?? pageSize
        let hasMore = !items.isEmpty && Int64(current * size) < max(total, Int64(items.count))
        return CommentPage(items: items, totalCount: total, pageNumber: current, hasMore: hasMore)
    }

    /// 楼中楼回复分页（root 为顶层评论 rpid）。
    func subReplies(aid: Int64, root: Int64, page: Int = 1, pageSize: Int = 20) async throws -> CommentPage {
        try await bootstrap()
        let payload: ReplyPayload = try await fetch("/x/v2/reply/reply", params: [
            "type": "1",
            "oid": "\(aid)",
            "root": "\(root)",
            "ps": "\(pageSize)",
            "pn": "\(page)",
        ])
        let items = (payload.replies ?? []).filter { $0.id > 0 }
        let total = Int64(payload.page?.count ?? 0)
        let current = payload.page?.num ?? page
        let size = payload.page?.size ?? pageSize
        let hasMore = !items.isEmpty && Int64(current * size) < max(total, Int64(items.count))
        return CommentPage(items: items, totalCount: total, pageNumber: current, hasMore: hasMore)
    }

    // MARK: - 评论互动（需要登录 + CSRF）

    func setReplyLike(aid: Int64, rpid: Int64, liked: Bool) async throws {
        try await bootstrap()
        let csrf = try await requireCSRF()
        try await postStatus(CommentRequests.like(aid: aid, rpid: rpid, liked: liked, csrf: csrf))
    }

    /// 发表评论或回复（回复时传 root/parent），返回新评论 rpid。
    func addComment(aid: Int64, message: String, root: Int64? = nil, parent: Int64? = nil) async throws -> Int64 {
        try await bootstrap()
        let csrf = try await requireCSRF()
        let request = CommentRequests.add(aid: aid, message: message, root: root, parent: parent, csrf: csrf)
        guard let url = URL(string: "https://api.bilibili.com" + request.path) else {
            throw BiliAPIError.invalidURL
        }
        let data = try await http.postForm(for: url, params: request.params)
        let payload: CommentAddPayload = try decode(data)
        if let rpid = payload.rpid, rpid > 0 {
            return rpid
        }
        if let text = payload.rpidStr, let value = Int64(text) {
            return value
        }
        return 0
    }

    /// 拉取某一段弹幕（每段约 6 分钟，segmentIndex 从 1 开始）。
    func danmakuSegment(cid: Int64, aid: Int64, segmentIndex: Int) async throws -> [DanmakuRaw] {
        try await bootstrap()
        let query = WBISign.queryString(["type": "1", "oid": "\(cid)", "pid": "\(aid)", "segment_index": "\(segmentIndex)"])
        guard let url = URL(string: "https://api.bilibili.com/x/v2/dm/web/seg.so?" + query) else {
            throw BiliAPIError.invalidURL
        }
        let data = try await http.data(for: url)
        do {
            return try DanmakuProtobuf.parse(data)
        } catch {
            throw BiliAPIError.decoding("弹幕解析失败：\(error)")
        }
    }

    // MARK: - 搜索

    /// 热搜列表。
    func hotSearches(limit: Int = 20) async throws -> [HotSearchItem] {
        try await bootstrap()
        let payload: HotSearchPayload = try await fetch("/x/web-interface/search/square", params: ["limit": "\(limit)"])
        return (payload.trending?.list ?? []).filter { !$0.keyword.isEmpty }
    }

    /// 搜索建议（s.search.bilibili.com，返回按 term 去重后的词条）。
    func searchSuggestions(term: String) async throws -> [SearchSuggestion] {
        try await bootstrap()
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let query = "main_ver=v1&term=" + WBISign.encode(trimmed)
        guard let url = URL(string: "https://s.search.bilibili.com/main/suggest?" + query) else {
            throw BiliAPIError.invalidURL
        }
        let data = try await http.data(for: url)
        let response: SuggestResponse
        do {
            response = try JSONDecoder().decode(SuggestResponse.self, from: data)
        } catch {
            throw BiliAPIError.decoding(String(describing: error))
        }
        var seen = Set<String>()
        var items: [SearchSuggestion] = []
        for tag in response.result?.tag ?? [] {
            let value = (tag.term ?? tag.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, seen.insert(value).inserted else { continue }
            items.append(SearchSuggestion(term: value))
        }
        return items
    }

    /// 视频搜索（WBI 签名，分页）。
    func searchVideos(keyword: String, page: Int = 1, pageSize: Int = 20) async throws -> SearchVideoPage {
        try await bootstrap()
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SearchVideoPage(items: [], page: page, totalCount: 0, hasMore: false)
        }
        let params: [String: String] = [
            "search_type": "video",
            "keyword": trimmed,
            "page": "\(page)",
            "page_size": "\(pageSize)",
            "order": "totalrank",
        ]
        let payload: SearchTypePayload
        do {
            payload = try await fetchSigned(
                "/x/web-interface/wbi/search/type",
                params: params,
                headers: ["Referer": "https://search.bilibili.com/"]
            )
        } catch BiliAPIError.missingData {
            return SearchVideoPage(items: [], page: page, totalCount: 0, hasMore: false)
        }
        let items = (payload.result ?? []).filter { !$0.bvid.isEmpty && $0.aid > 0 }
        let total = payload.numResults ?? 0
        let currentPage = payload.page ?? page
        let numPages = payload.numPages ?? 0
        let hasMore: Bool
        if numPages > 0 {
            hasMore = currentPage < numPages
        } else {
            hasMore = !items.isEmpty && items.count >= pageSize
        }
        return SearchVideoPage(items: items, page: currentPage, totalCount: total, hasMore: hasMore)
    }

    // MARK: - 排行榜与动态

    /// 排行榜（rid=0 为全站，其余为分区）。
    func ranking(rid: Int = 0, type: String = "all") async throws -> [BiliVideo] {
        try await bootstrap()
        let payload: RankingPayload = try await fetch("/x/web-interface/ranking/v2", params: [
            "rid": "\(rid)",
            "type": type,
        ])
        return (payload.list ?? []).filter { !$0.bvid.isEmpty }
    }

    /// 关注动态流（需要登录），offset 用于翻页。
    func dynamicFeed(offset: String?, page: Int) async throws -> DynamicFeedPage {
        try await bootstrap()
        var params: [String: String] = [
            "timezone_offset": "-480",
            "type": "all",
            "page": "\(page)",
        ]
        if let offset, !offset.isEmpty {
            params["offset"] = offset
        }
        let payload: DynamicFeedPayload = try await fetch(
            "/x/polymer/web-dynamic/v1/feed/all",
            params: params,
            headers: ["Referer": "https://t.bilibili.com/"]
        )
        let items = (payload.items ?? []).filter {
            $0.video != nil || !($0.content ?? "").isEmpty || !$0.images.isEmpty || $0.forwarded != nil
        }
        return DynamicFeedPage(items: items, offset: payload.offset, hasMore: payload.hasMore ?? false)
    }

    /// 某个用户发布的动态（个人主页「动态」栏，匿名可读），offset 用于翻页。
    func userDynamics(mid: Int64, offset: String?) async throws -> DynamicFeedPage {
        try await bootstrap()
        var params: [String: String] = [
            "host_mid": "\(mid)",
            "offset": offset ?? "",
        ]
        params["timezone_offset"] = "-480"
        let payload: DynamicFeedPayload = try await fetch(
            "/x/polymer/web-dynamic/v1/feed/space",
            params: params,
            headers: ["Referer": "https://space.bilibili.com/\(mid)/dynamic"]
        )
        let items = (payload.items ?? []).filter {
            $0.video != nil || !($0.content ?? "").isEmpty || !$0.images.isEmpty || $0.forwarded != nil
        }
        return DynamicFeedPage(items: items, offset: payload.offset, hasMore: payload.hasMore ?? false)
    }

    // MARK: - 播放页互动（需要登录 + CSRF）

    /// 查询当前账号对视频的点赞/投币/收藏状态（只读）。
    func interactionState(aid: Int64) async throws -> VideoInteractionState {
        try await bootstrap()
        let like: LikeStatusPayload = try await fetch("/x/web-interface/archive/has/like", params: ["aid": "\(aid)"])
        let coin: CoinStatusPayload = try await fetch("/x/web-interface/archive/coins", params: ["aid": "\(aid)"])
        let fav: FavouredPayload = try await fetch("/x/v2/fav/video/favoured", params: ["aid": "\(aid)"])
        return VideoInteractionState(
            liked: like.liked,
            coined: coin.multiply,
            favorited: fav.favourited,
            favoriteCount: fav.count
        )
    }

    func setLike(aid: Int64, liked: Bool) async throws {
        try await bootstrap()
        let csrf = try await requireCSRF()
        try await postStatus(InteractionRequests.like(aid: aid, liked: liked, csrf: csrf))
    }

    func addCoin(aid: Int64, count: Int, alsoLike: Bool = false) async throws {
        try await bootstrap()
        let csrf = try await requireCSRF()
        try await postStatus(InteractionRequests.coin(aid: aid, count: count, alsoLike: alsoLike, csrf: csrf))
    }

    /// 当前账号创建的收藏夹列表（带 rid 时 favState 表示该视频是否已在收藏夹内）。
    func favoriteFolders(mid: Int64, aid: Int64) async throws -> [FavoriteFolder] {
        try await bootstrap()
        do {
            let payload: FavFolderListPayload = try await fetch("/x/v3/fav/folder/created/list-all", params: [
                "up_mid": "\(mid)",
                "rid": "\(aid)",
            ])
            return (payload.list ?? []).sorted { $0.id < $1.id }
        } catch BiliAPIError.missingData {
            return []
        }
    }

    func setFavorite(aid: Int64, folderIDs: [Int64], add: Bool) async throws {
        try await bootstrap()
        let csrf = try await requireCSRF()
        guard !folderIDs.isEmpty else { return }
        try await postStatus(InteractionRequests.favorite(aid: aid, folderIDs: folderIDs, add: add, csrf: csrf))
    }

    /// 收藏夹内视频分页（只读）。
    func favoriteVideos(mediaID: Int64, page: Int = 1, pageSize: Int = 20) async throws -> FavoriteVideoPage {
        try await bootstrap()
        let payload: FavoriteResourcePayload = try await fetch("/x/v3/fav/resource/list", params: [
            "media_id": "\(mediaID)",
            "pn": "\(page)",
            "ps": "\(pageSize)",
            "type": "0",
            "tid": "0",
            "order": "mtime",
            "platform": "web",
        ])
        return payload.page
    }

    /// 发送弹幕（需要登录 + csrf）；progress 为当前播放秒数。
    func sendDanmaku(
        bvid: String,
        cid: Int64,
        message: String,
        progress: Double,
        mode: Int = 1,
        color: UInt32 = 0xFFFFFF
    ) async throws {
        try await bootstrap()
        let csrf = try await requireCSRF()
        try await postStatus(InteractionRequests.danmaku(
            bvid: bvid,
            cid: cid,
            message: message,
            progress: progress,
            mode: mode,
            color: color,
            csrf: csrf
        ))
    }

    // MARK: - 用户空间

    /// 用户资料卡（昵称、头像、签名、粉丝数、投稿数）。
    func userCard(mid: Int64) async throws -> UserCardPayload {
        try await bootstrap()
        return try await fetch("/x/web-interface/card", params: ["mid": "\(mid)"])
    }

    /// UP 主投稿视频列表（分页）。优先非 WBI 端点，被风控时回退 WBI 签名端点。
    func userVideos(mid: Int64, page: Int = 1, pageSize: Int = 20) async throws -> UserVideoPage {
        try await bootstrap()
        let params = [
            "mid": "\(mid)",
            "ps": "\(pageSize)",
            "pn": "\(page)",
            "order": "pubdate",
            "platform": "web",
        ]
        do {
            let payload: SpaceArcPayload = try await fetch("/x/space/arc/search", params: params)
            return payload.videoPage(mid: mid, requestedPage: page, pageSize: pageSize)
        } catch {
            let payload: SpaceArcPayload = try await fetchSigned("/x/space/wbi/arc/search", params: params)
            return payload.videoPage(mid: mid, requestedPage: page, pageSize: pageSize)
        }
    }

    // MARK: - 直播（只读观看）

    /// 直播推荐列表（webMain/getMoreRecList，分页），过滤广告位与无效房间。
    func liveRooms(page: Int = 1, pageSize: Int = 12) async throws -> [LiveRoom] {
        try await bootstrap()
        let payload: LiveRoomListPayload = try await fetchLive("/xlive/web-interface/v1/webMain/getMoreRecList", params: [
            "platform": "web",
            "page": "\(page)",
            "page_size": "\(pageSize)",
        ])
        return (payload.recommendRoomList ?? []).filter { !$0.isAd && $0.roomID > 0 }
    }

    /// 直播间详情（用于确认开播状态）。
    func liveRoomDetail(roomID: Int64) async throws -> LiveRoomDetail {
        try await bootstrap()
        return try await fetchLive("/room/v1/Room/get_info", params: ["room_id": "\(roomID)"])
    }

    /// 直播播放信息（HLS 候选地址 + 可用清晰度列表 + 当前实际清晰度）。
    func livePlayInfo(roomID: Int64, qn: Int = 10000) async throws -> LivePlayInfo {
        try await bootstrap()
        let payload: LivePlayPayload = try await fetchLive("/xlive/web-room/v2/index/getRoomPlayInfo", params: [
            "room_id": "\(roomID)",
            "protocol": "0,1",
            "format": "0,1,2",
            "codec": "0,1",
            "qn": "\(qn)",
            "platform": "web",
            "ptype": "8",
            "dolby": "5",
            "panorama": "1",
        ])
        return payload.playInfo
    }

    /// 直播 HLS 播放地址候选列表（优先原画 qn=10000）。
    func livePlayURLs(roomID: Int64, qn: Int = 10000) async throws -> [URL] {
        try await livePlayInfo(roomID: roomID, qn: qn).urls
    }

    /// 直播弹幕服务器配置（需 WBI 签名），含 token / wss 地址 / buvid 与会话 Cookie。
    func liveDanmakuConfig(roomID: Int64) async throws -> LiveDanmakuConfig {
        try await bootstrap()
        let payload: LiveDanmakuPayload = try await fetchSignedLive("/xlive/web-room/v1/index/getDanmuInfo", params: [
            "id": "\(roomID)",
            "type": "0",
        ])
        let cookieMap = await http.snapshotCookies()
        let cookieHeader = cookieMap.keys.sorted().map { "\($0)=\(cookieMap[$0] ?? "")" }.joined(separator: "; ")
        let uid = Int64(cookieMap["DedeUserID"] ?? "") ?? 0
        let buvid3 = cookieMap["buvid3"] ?? ""
        let host = (payload.hostList ?? []).first { !($0.host ?? "").isEmpty }
        var wsURL: URL?
        if let host, let hostName = host.host, !hostName.isEmpty {
            wsURL = URL(string: "wss://\(hostName):\(host.wssPort ?? 443)/sub")
        }
        return LiveDanmakuConfig(
            token: payload.token ?? "",
            websocketURL: wsURL,
            uid: uid,
            buvid3: buvid3,
            cookieHeader: cookieHeader
        )
    }

    // MARK: - 字幕

    /// 视频字幕轨道列表（WBI 签名 + 登录后可能包含 AI 字幕）。
    func subtitles(aid: Int64, cid: Int64, bvid: String) async throws -> [SubtitleTrack] {
        try await bootstrap()
        let payload: PlayerV2Payload = try await fetchSigned("/x/player/wbi/v2", params: [
            "aid": "\(aid)",
            "cid": "\(cid)",
            "bvid": bvid,
        ])
        return payload.subtitle?.subtitles ?? []
    }

    /// 拉取字幕 JSON 并解析为时间轴。
    func subtitleCues(url: URL) async throws -> [SubtitleCue] {
        let data = try await http.data(for: url, headers: ["Accept": "*/*"])
        do {
            return try SubtitleTimeline.parse(data)
        } catch {
            throw BiliAPIError.decoding("字幕解析失败：\(error)")
        }
    }

    // MARK: - 账号（扫码登录）

    /// 生成扫码登录二维码。
    func generateQRLogin() async throws -> QRLoginCode {
        try await bootstrap()
        guard let url = URL(string: "https://passport.bilibili.com/x/passport-login/web/qrcode/generate") else {
            throw BiliAPIError.invalidURL
        }
        let payload: QRGeneratePayload = try decode(try await http.data(for: url))
        return QRLoginCode(url: payload.url, key: payload.qrcodeKey)
    }

    /// 轮询扫码状态；确认登录后把登录 Cookie 落入会话并持久化到 Keychain。
    func pollQRLogin(key: String) async throws -> QRLoginStatus {
        let query = WBISign.queryString(["qrcode_key": key])
        guard let url = URL(string: "https://passport.bilibili.com/x/passport-login/web/qrcode/poll?" + query) else {
            throw BiliAPIError.invalidURL
        }
        let payload: QRPollPayload = try decode(try await http.data(for: url))
        switch payload.code {
        case 0:
            // Set-Cookie 已由 BiliHTTP 自动吸收；再用跨域跳转 URL 里的值补齐缺失项
            let fallback = BiliLoginCookieParser.cookies(fromCrossDomainURL: payload.url ?? "")
            for (name, value) in fallback {
                await http.setCookieIfMissing(name: name, value: value)
            }
            let snapshot = await http.snapshotCookies()
            if snapshot["SESSDATA"] != nil {
                credentialStore.save(snapshot)
            } else {
                print("[BiliClient] 登录成功但未收到 SESSDATA")
            }
            return .confirmed
        case 86_101:
            return .pending
        case 86_090:
            return .scanned
        case 86_038:
            return .expired
        default:
            return .failed(payload.message ?? "登录失败（\(payload.code)）")
        }
    }

    /// 当前登录用户；未登录或网络异常返回 nil。
    func currentUser() async -> BiliUser? {
        try? await bootstrap()
        guard let url = URL(string: "https://api.bilibili.com/x/web-interface/nav") else { return nil }
        do {
            let data = try await http.data(for: url)
            let response = try JSONDecoder().decode(NavAccountResponse.self, from: data)
            guard let account = response.data, account.isLogin == true, let mid = account.mid, mid > 0 else {
                return nil
            }
            let faceURL: URL?
            if let face = account.face, !face.isEmpty {
                faceURL = URL(string: face.hasPrefix("//") ? "https:" + face : face)
            } else {
                faceURL = nil
            }
            return BiliUser(
                mid: mid,
                name: account.uname ?? "",
                faceURL: faceURL,
                isVIP: (account.vipStatus ?? 0) == 1,
                level: account.levelInfo?.currentLevel ?? 0
            )
        } catch {
            return nil
        }
    }

    /// 退出登录：清除会话中的登录 Cookie 与 Keychain 存储。
    func logout() async {
        await http.removeCookies(named: BiliLoginCookieParser.loginCookieNames)
        credentialStore.clear()
    }

    // MARK: - 内部实现

    private func requireCSRF() async throws -> String {
        guard let token = await http.cookie(named: "bili_jct"), !token.isEmpty else {
            throw BiliAPIError.notLoggedIn
        }
        return token
    }

    private func postStatus(_ request: InteractionRequests.Request) async throws {
        guard let url = URL(string: "https://api.bilibili.com" + request.path) else {
            throw BiliAPIError.invalidURL
        }
        let data = try await http.postForm(for: url, params: request.params)
        do {
            _ = try JSONDecoder().decode(BiliStatusEnvelope.self, from: data)
        } catch let error as BiliAPIError {
            throw error
        } catch {
            throw BiliAPIError.decoding(String(describing: error))
        }
    }

    private func fetch<Payload: Decodable & Sendable>(
        _ path: String,
        params: [String: String],
        headers: [String: String] = [:]
    ) async throws -> Payload {
        let query = params.isEmpty ? "" : "?" + WBISign.queryString(params)
        guard let url = URL(string: "https://api.bilibili.com" + path + query) else {
            throw BiliAPIError.invalidURL
        }
        return try decode(try await http.data(for: url, headers: headers))
    }

    private func fetchSigned<Payload: Decodable & Sendable>(
        _ path: String,
        params: [String: String],
        headers: [String: String] = [:]
    ) async throws -> Payload {
        var lastError: BiliAPIError?
        for attempt in 0..<2 {
            let key = try await wbiMixinKey(forceRefresh: attempt > 0)
            let query = WBISign.signedQuery(params, mixinKey: key)
            guard let url = URL(string: "https://api.bilibili.com" + path + "?" + query) else {
                throw BiliAPIError.invalidURL
            }
            do {
                return try decode(try await http.data(for: url, headers: headers))
            } catch let error as BiliAPIError {
                lastError = error
                // WBI 校验失败时刷新密钥重试一次
                if case .api(let code, _) = error, code == -403, attempt == 0 { continue }
                throw error
            }
        }
        throw lastError ?? .missingData
    }

    private func fetchLive<Payload: Decodable & Sendable>(
        _ path: String,
        params: [String: String]
    ) async throws -> Payload {
        let query = params.isEmpty ? "" : "?" + WBISign.queryString(params)
        guard let url = URL(string: "https://api.live.bilibili.com" + path + query) else {
            throw BiliAPIError.invalidURL
        }
        return try decode(try await http.data(for: url, headers: ["Referer": "https://live.bilibili.com/"]))
    }

    private func fetchSignedLive<Payload: Decodable & Sendable>(
        _ path: String,
        params: [String: String]
    ) async throws -> Payload {
        var lastError: BiliAPIError?
        for attempt in 0..<2 {
            let key = try await wbiMixinKey(forceRefresh: attempt > 0)
            let query = WBISign.signedQuery(params, mixinKey: key)
            guard let url = URL(string: "https://api.live.bilibili.com" + path + "?" + query) else {
                throw BiliAPIError.invalidURL
            }
            do {
                return try decode(try await http.data(for: url, headers: ["Referer": "https://live.bilibili.com/"]))
            } catch let error as BiliAPIError {
                lastError = error
                // 直播侧 WBI 校验失败（-403/-352）时刷新密钥重试一次
                if attempt == 0 {
                    if case .api(let code, _) = error, code == -403 { continue }
                    if case .riskControl = error { continue }
                }
                throw error
            }
        }
        throw lastError ?? .missingData
    }

    private func wbiMixinKey(forceRefresh: Bool) async throws -> String {
        if !forceRefresh, let mixinKey, let fetchedAt = mixinKeyFetchedAt,
           Date().timeIntervalSince(fetchedAt) < wbiKeyLifetime {
            return mixinKey
        }
        guard let url = URL(string: "https://api.bilibili.com/x/web-interface/nav") else {
            throw BiliAPIError.invalidURL
        }
        let data = try await http.data(for: url)
        let nav: NavResponse
        do {
            nav = try JSONDecoder().decode(NavResponse.self, from: data)
        } catch {
            throw BiliAPIError.decoding(String(describing: error))
        }
        guard let imgURL = nav.data?.wbiImg?.imgURL, let subURL = nav.data?.wbiImg?.subURL,
              !imgURL.isEmpty, !subURL.isEmpty else {
            throw BiliAPIError.decoding("nav 未返回 wbi_img")
        }
        let key = WBISign.mixinKey(imgKey: WBISign.key(fromWbiURL: imgURL), subKey: WBISign.key(fromWbiURL: subURL))
        mixinKey = key
        mixinKeyFetchedAt = Date()
        return key
    }

    private func decode<Payload: Decodable & Sendable>(_ data: Data) throws -> Payload {
        do {
            return try JSONDecoder().decode(BiliEnvelope<Payload>.self, from: data).data
        } catch let error as BiliAPIError {
            throw error
        } catch {
            throw BiliAPIError.decoding(String(describing: error))
        }
    }
}

// MARK: - 接口响应体

private struct SpiPayload: Decodable, Sendable {
    let b3: String?
    let b4: String?

    private enum CodingKeys: String, CodingKey {
        case b3 = "b_3"
        case b4 = "b_4"
    }
}

private struct NavResponse: Decodable, Sendable {
    struct DataPayload: Decodable, Sendable {
        struct WbiImg: Decodable, Sendable {
            let imgURL: String?
            let subURL: String?

            private enum CodingKeys: String, CodingKey {
                case imgURL = "img_url"
                case subURL = "sub_url"
            }
        }

        let wbiImg: WbiImg?

        private enum CodingKeys: String, CodingKey {
            case wbiImg = "wbi_img"
        }
    }

    let data: DataPayload?
}

private struct RecommendFeedPayload: Decodable, Sendable {
    let item: [BiliVideo]?
    var items: [BiliVideo] { item ?? [] }
}

private struct PopularPayload: Decodable, Sendable {
    let list: [BiliVideo]?
    var items: [BiliVideo] { list ?? [] }
}

private struct ReplyPayload: Decodable, Sendable {
    struct Page: Decodable, Sendable {
        let num: Int?
        let size: Int?
        let count: Int?
    }

    let replies: [BiliComment]?
    let page: Page?
}

private struct QRGeneratePayload: Decodable, Sendable {
    let url: String
    let qrcodeKey: String

    private enum CodingKeys: String, CodingKey {
        case url
        case qrcodeKey = "qrcode_key"
    }
}

private struct BiliStatusEnvelope: Decodable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case code, message, msg
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let code = try container.decode(Int.self, forKey: .code)
        var message = ""
        if let value = try? container.decodeIfPresent(String.self, forKey: .message) {
            message = value
        } else if let value = try? container.decodeIfPresent(String.self, forKey: .msg) {
            message = value
        }
        guard code == 0 else {
            throw BiliAPIError.from(code: code, message: message)
        }
    }
}

private struct LikeStatusPayload: Decodable, Sendable {
    let liked: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Int.self) {
            liked = value == 1
        } else if let value = try? container.decode(Bool.self) {
            liked = value
        } else {
            liked = false
        }
    }
}

private struct CoinStatusPayload: Decodable, Sendable {
    let multiply: Int

    private enum CodingKeys: String, CodingKey {
        case multiply, coins
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        multiply = container.flexInt(.multiply) ?? container.flexInt(.coins) ?? 0
    }
}

private struct FavouredPayload: Decodable, Sendable {
    let count: Int
    let favourited: Bool

    private enum CodingKeys: String, CodingKey {
        case count, favoured, favourited
    }

    init(from decoder: Decoder) throws {
        if let flag = try? decoder.singleValueContainer().decode(Bool.self) {
            favourited = flag
            count = 0
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        count = container.flexInt(.count) ?? 0
        if let flag = try? container.decodeIfPresent(Bool.self, forKey: .favoured) {
            favourited = flag
        } else if let flag = try? container.decodeIfPresent(Bool.self, forKey: .favourited) {
            favourited = flag
        } else {
            favourited = (container.flexInt(.favoured) ?? container.flexInt(.favourited) ?? 0) != 0
        }
    }
}

private struct FavFolderListPayload: Decodable, Sendable {
    let list: [FavoriteFolder]?
}

private struct PlayerV2Payload: Decodable, Sendable {
    struct SubtitlePayload: Decodable, Sendable {
        let subtitles: [SubtitleTrack]?
    }

    let subtitle: SubtitlePayload?
}

private struct HotSearchPayload: Decodable, Sendable {
    struct Trending: Decodable, Sendable {
        let list: [HotSearchItem]?
    }

    let trending: Trending?
}

private struct SuggestResponse: Decodable, Sendable {
    struct ResultPayload: Decodable, Sendable {
        let tag: [SuggestTag]?
    }

    struct SuggestTag: Decodable, Sendable {
        let term: String?
        let value: String?
    }

    let result: ResultPayload?
}

private struct SearchTypePayload: Decodable, Sendable {
    let result: [SearchVideo]?
    let page: Int?
    let numPages: Int?
    let numResults: Int?

    private enum CodingKeys: String, CodingKey {
        case result, page, numPages, numResults
    }
}

private struct CommentAddPayload: Decodable, Sendable {
    let rpid: Int64?
    let rpidStr: String?

    private enum CodingKeys: String, CodingKey {
        case rpid
        case rpidStr = "rpid_str"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rpid = container.flexInt64(.rpid)
        rpidStr = container.flexString(.rpidStr)
    }
}

private struct RankingPayload: Decodable, Sendable {
    let list: [BiliVideo]?
}

private struct DynamicFeedPayload: Decodable, Sendable {
    let hasMore: Bool?
    let offset: String?
    let items: [DynamicItem]?

    private enum CodingKeys: String, CodingKey {
        case hasMore, offset, items
        case hasMoreSnake = "has_more"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let flag = try? container.decodeIfPresent(Bool.self, forKey: .hasMore) {
            hasMore = flag
        } else if let flag = try? container.decodeIfPresent(Bool.self, forKey: .hasMoreSnake) {
            hasMore = flag
        } else {
            hasMore = (container.flexInt(.hasMore) ?? container.flexInt(.hasMoreSnake) ?? 0) != 0
        }
        offset = container.flexString(.offset)
        items = try? container.decodeIfPresent([DynamicItem].self, forKey: .items)
    }
}

private struct QRPollPayload: Decodable, Sendable {
    let url: String?
    let code: Int
    let message: String?
}

private struct NavAccountResponse: Decodable, Sendable {
    struct LevelInfo: Decodable, Sendable {
        let currentLevel: Int?

        private enum CodingKeys: String, CodingKey {
            case currentLevel = "current_level"
        }
    }

    struct DataPayload: Decodable, Sendable {
        let isLogin: Bool?
        let uname: String?
        let face: String?
        let mid: Int64?
        let vipStatus: Int?
        let levelInfo: LevelInfo?

        private enum CodingKeys: String, CodingKey {
            case isLogin, uname, face, mid, vipStatus
            case levelInfo = "level_info"
        }
    }

    let data: DataPayload?
}
