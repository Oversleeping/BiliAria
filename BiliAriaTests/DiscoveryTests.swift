import XCTest
@testable import BiliAria

final class DiscoveryTests: XCTestCase {
    func testCommentLikeAndAddRequests() {
        let like = CommentRequests.like(aid: 100, rpid: 999, liked: true, csrf: "c")
        XCTAssertEqual(like.path, "/x/v2/reply/action")
        XCTAssertEqual(like.params["type"], "1")
        XCTAssertEqual(like.params["oid"], "100")
        XCTAssertEqual(like.params["rpid"], "999")
        XCTAssertEqual(like.params["action"], "1")
        XCTAssertEqual(like.params["csrf"], "c")

        let unlike = CommentRequests.like(aid: 100, rpid: 999, liked: false, csrf: "c")
        XCTAssertEqual(unlike.params["action"], "0")

        let comment = CommentRequests.add(aid: 100, message: "你好", root: nil, parent: nil, csrf: "c")
        XCTAssertEqual(comment.path, "/x/v2/reply/add")
        XCTAssertEqual(comment.params["message"], "你好")
        XCTAssertEqual(comment.params["plat"], "1")
        XCTAssertNil(comment.params["root"])
        XCTAssertNil(comment.params["parent"])

        let reply = CommentRequests.add(aid: 100, message: "回复", root: 999, parent: 888, csrf: "c")
        XCTAssertEqual(reply.params["root"], "999")
        XCTAssertEqual(reply.params["parent"], "888")
    }

    func testCommentDecodesLikedAction() throws {
        let json = """
        {"rpid": 1001, "member": {"mid": "666", "uname": "白与蓝与红", "avatar": "//i0.hdslb.com/bfs/face/a.jpg"},
         "content": {"message": "测试评论"}, "like": 400, "rcount": 14, "ctime": 1700000000, "action": 1}
        """
        let comment = try JSONDecoder().decode(BiliComment.self, from: Data(json.utf8))
        XCTAssertTrue(comment.liked)
        XCTAssertEqual(comment.likeCount, 400)
        XCTAssertEqual(comment.replyCount, 14)

        let noAction = """
        {"rpid": 1002, "member": {"mid": 1, "uname": "A"}, "content": {"message": "无 action"}, "like": 0, "rcount": 0, "ctime": 1700000000}
        """
        let decoded = try JSONDecoder().decode(BiliComment.self, from: Data(noAction.utf8))
        XCTAssertFalse(decoded.liked)
    }

    func testDynamicItemDecodingVideo() throws {
        let json = """
        {
          "id_str": "123456789",
          "modules": {
            "module_author": {"mid": 42, "name": "测试UP", "face": "//i0.hdslb.com/bfs/face/a.jpg", "pub_time": "2小时前", "pub_action": "投稿了视频"},
            "module_dynamic": {
              "desc": {"text": "快来看看这个视频"},
              "major": {"type": "MAJOR_TYPE_ARCHIVE", "archive": {
                "aid": 111, "bvid": "BV1test", "title": "动态视频标题",
                "cover": "http://i1.hdslb.com/bfs/archive/c.jpg", "duration_text": "03:21",
                "stat": {"play": "12.3万", "danmaku": "456"}
              }}
            },
            "module_stat": {"comment": {"count": 5}, "forward": {"count": 2}, "like": {"count": 99}}
          }
        }
        """
        let item = try JSONDecoder().decode(DynamicItem.self, from: Data(json.utf8))
        XCTAssertEqual(item.id, "123456789")
        XCTAssertEqual(item.authorName, "测试UP")
        XCTAssertEqual(item.avatarURL?.absoluteString, "https://i0.hdslb.com/bfs/face/a.jpg")
        XCTAssertEqual(item.pubAction, "投稿了视频")
        XCTAssertEqual(item.pubTime, "2小时前")
        XCTAssertEqual(item.content, "快来看看这个视频")
        let video = try XCTUnwrap(item.video)
        XCTAssertEqual(video.bvid, "BV1test")
        XCTAssertEqual(video.aid, 111)
        XCTAssertEqual(video.title, "动态视频标题")
        XCTAssertEqual(video.coverURL?.absoluteString, "https://i1.hdslb.com/bfs/archive/c.jpg")
        XCTAssertEqual(video.durationText, "03:21")
        XCTAssertEqual(video.playText, "12.3万")
        XCTAssertEqual(video.danmakuText, "456")
        XCTAssertEqual(item.likeCount, 99)
        XCTAssertEqual(item.commentCount, 5)
        XCTAssertEqual(item.forwardCount, 2)
    }

    func testDynamicItemDecodingTextOnly() throws {
        let json = """
        {
          "id_str": "987",
          "modules": {
            "module_author": {"name": "文字UP", "pub_time": "刚刚"},
            "module_dynamic": {"desc": {"text": "今天天气不错"}}
          }
        }
        """
        let item = try JSONDecoder().decode(DynamicItem.self, from: Data(json.utf8))
        XCTAssertEqual(item.id, "987")
        XCTAssertEqual(item.authorName, "文字UP")
        XCTAssertEqual(item.content, "今天天气不错")
        XCTAssertNil(item.video)
        XCTAssertNil(item.avatarURL)
        XCTAssertEqual(item.likeCount, 0)
    }

    func testDynamicForwardDecoding() throws {
        let json = """
        {
          "id_str": "555",
          "type": "DYNAMIC_TYPE_FORWARD",
          "modules": {
            "module_author": {"name": "转发者", "face": "//i0.hdslb.com/bfs/face/f.jpg", "pub_time": "2小时前", "pub_action": "转发了动态"},
            "module_dynamic": {"desc": {"text": "转发动态"}},
            "module_stat": {"like": {"count": 34}}
          },
          "orig": {
            "id_str": "444",
            "type": "DYNAMIC_TYPE_AV",
            "modules": {
              "module_author": {"name": "原作者", "face": "//i0.hdslb.com/bfs/face/o.jpg", "pub_time": "3小时前"},
              "module_dynamic": {
                "desc": {"text": "原动态正文"},
                "major": {"type": "MAJOR_TYPE_ARCHIVE", "archive": {
                  "aid": 222, "bvid": "BV1orig", "title": "原视频标题",
                  "cover": "http://i1.hdslb.com/bfs/archive/o.jpg", "duration_text": "01:30",
                  "stat": {"play": "1.1万", "danmaku": "22"}
                }}
              }
            }
          }
        }
        """
        let item = try JSONDecoder().decode(DynamicItem.self, from: Data(json.utf8))
        XCTAssertEqual(item.authorName, "转发者")
        XCTAssertEqual(item.content, "转发动态")
        XCTAssertNil(item.video)
        let forwarded = try XCTUnwrap(item.forwarded)
        XCTAssertEqual(forwarded.authorName, "原作者")
        XCTAssertEqual(forwarded.avatarURL?.absoluteString, "https://i0.hdslb.com/bfs/face/o.jpg")
        XCTAssertEqual(forwarded.pubTime, "3小时前")
        XCTAssertEqual(forwarded.content, "原动态正文")
        XCTAssertEqual(forwarded.video?.bvid, "BV1orig")
        XCTAssertEqual(forwarded.video?.durationText, "01:30")
        XCTAssertTrue(forwarded.images.isEmpty)
        XCTAssertEqual(item.likeCount, 34)

        // 真实接口：转发语 + 顶层 orig 为图片动态（desc 为空，图片在 major.draw.items）
        let withNote = """
        {
          "id_str": "556",
          "type": "DYNAMIC_TYPE_FORWARD",
          "modules": {
            "module_author": {"name": "转发者", "pub_time": "1小时前"},
            "module_dynamic": {"desc": {"text": "漂亮漂亮！"}}
          },
          "orig": {
            "id_str": "445",
            "type": "DYNAMIC_TYPE_DRAW",
            "modules": {
              "module_author": {"name": "原作者", "pub_time": "", "pub_ts": 1797908440},
              "module_dynamic": {
                "desc": {"text": ""},
                "major": {"type": "MAJOR_TYPE_DRAW", "draw": {"items": [
                  {"src": "http://i0.hdslb.com/bfs/new_dyn/a.png", "width": "2560", "height": "1280"},
                  {"src": "//i0.hdslb.com/bfs/new_dyn/b.png", "width": "2560", "height": "1280"}
                ], "id": "1"}}
              }
            }
          }
        }
        """
        let noted = try JSONDecoder().decode(DynamicItem.self, from: Data(withNote.utf8))
        XCTAssertEqual(noted.content, "漂亮漂亮！")
        let notedForwarded = try XCTUnwrap(noted.forwarded)
        XCTAssertEqual(notedForwarded.authorName, "原作者")
        XCTAssertNil(notedForwarded.content)
        XCTAssertNil(notedForwarded.video)
        XCTAssertEqual(notedForwarded.images.map(\.absoluteString), [
            "https://i0.hdslb.com/bfs/new_dyn/a.png",
            "https://i0.hdslb.com/bfs/new_dyn/b.png",
        ])
        XCTAssertNotNil(notedForwarded.pubTime)
    }

    func testDynamicItemDecodesAuthorMidAndOpus() throws {
        let json = """
        {
          "id_str": "777",
          "type": "DYNAMIC_TYPE_DRAW",
          "modules": {
            "module_author": {"mid": "208259", "name": "图文UP", "face": "http://i0.hdslb.com/bfs/face/a.jpg", "pub_time": "12月9日"},
            "module_dynamic": {
              "desc": {"text": ""},
              "major": {"type": "MAJOR_TYPE_OPUS", "opus": {
                "summary": {"text": "新版图文动态正文"},
                "pics": [
                  {"url": "http://i0.hdslb.com/bfs/new_dyn/a.jpg", "width": 1000, "height": 800},
                  {"url": "//i0.hdslb.com/bfs/new_dyn/b.jpg"}
                ]
              }}
            },
            "module_stat": {"like": {"count": 12}, "comment": {"count": 3}, "forward": {"count": 1}}
          }
        }
        """
        let item = try JSONDecoder().decode(DynamicItem.self, from: Data(json.utf8))
        XCTAssertEqual(item.authorMid, 208259)
        XCTAssertEqual(item.authorName, "图文UP")
        XCTAssertEqual(item.content, "新版图文动态正文")
        XCTAssertNil(item.video)
        XCTAssertEqual(item.images.map(\.absoluteString), [
            "https://i0.hdslb.com/bfs/new_dyn/a.jpg",
            "https://i0.hdslb.com/bfs/new_dyn/b.jpg",
        ])
        XCTAssertEqual(item.likeCount, 12)
        XCTAssertEqual(item.commentCount, 3)
        XCTAssertEqual(item.forwardCount, 1)

        let forwardedJSON = """
        {
          "id_str": "888",
          "modules": {
            "module_author": {"mid": 11, "name": "转发者", "pub_time": "1小时前"},
            "module_dynamic": {"desc": {"text": "转发语"}}
          },
          "orig": {
            "modules": {
              "module_author": {"mid": "22", "name": "原作者", "pub_time": "2小时前"},
              "module_dynamic": {"desc": {"text": "原动态"}}
            }
          }
        }
        """
        let forwarded = try JSONDecoder().decode(DynamicItem.self, from: Data(forwardedJSON.utf8))
        XCTAssertEqual(forwarded.authorMid, 11)
        XCTAssertEqual(forwarded.forwarded?.authorMid, 22)
    }

    func testImageOriginalURLStripsResizeSuffix() {
        let raw = URL(string: "https://i0.hdslb.com/bfs/new_dyn/abc.png")!
        XCTAssertEqual(BiliImageSaver.originalURL(from: raw), raw)

        let resized = URL(string: "https://i0.hdslb.com/bfs/archive/abc.jpg@672w_378h_1c.webp")!
        XCTAssertEqual(
            BiliImageSaver.originalURL(from: resized).absoluteString,
            "https://i0.hdslb.com/bfs/archive/abc.jpg"
        )

        let withQuery = URL(string: "https://i0.hdslb.com/bfs/archive/abc.jpg?x=1@2")!
        XCTAssertEqual(BiliImageSaver.originalURL(from: withQuery), withQuery)
    }

    func testVideoRegionsAreUniqueAndComplete() {
        let regions = VideoRegions.all
        XCTAssertEqual(regions.count, 16)
        XCTAssertEqual(Set(regions.map(\.id)).count, regions.count)
        XCTAssertTrue(regions.allSatisfy { !$0.name.isEmpty && !$0.symbol.isEmpty })
        XCTAssertTrue(regions.contains { $0.id == 0 } == false)
    }
}
