import XCTest
@testable import BiliAria

final class CommentTests: XCTestCase {
    func testBiliCommentDecodesWithPreviewReplies() throws {
        let json = """
        {"rpid": 327893215760, "oid": 117834659141182, "type": 1, "mid": 666736701,
         "root": 0, "parent": 0, "like": 400, "rcount": 14, "ctime": 1798023441,
         "member": {"mid": "666736701", "uname": "白与蓝与红", "avatar": "http://i0.hdslb.com/bfs/face/a.jpg"},
         "content": {"message": "我感觉就这种简短的访谈太短了"},
         "replies": [
            {"rpid": 1, "like": 20, "ctime": 1798023500,
             "member": {"mid": 2, "uname": "浴盐耶耶", "avatar": "https://i0.hdslb.com/bfs/face/b.jpg"},
             "content": {"message": "同意，总觉得每段都太短"}}
         ]}
        """
        let comment = try JSONDecoder().decode(BiliComment.self, from: Data(json.utf8))
        XCTAssertEqual(comment.id, 327893215760)
        XCTAssertEqual(comment.authorName, "白与蓝与红")
        XCTAssertEqual(comment.authorMid, 666736701)
        XCTAssertEqual(comment.authorAvatarURL?.absoluteString, "https://i0.hdslb.com/bfs/face/a.jpg")
        XCTAssertEqual(comment.message, "我感觉就这种简短的访谈太短了")
        XCTAssertEqual(comment.likeCount, 400)
        XCTAssertEqual(comment.replyCount, 14)
        XCTAssertEqual(comment.postedAt.timeIntervalSince1970, 1798023441)
        XCTAssertEqual(comment.previewReplies.count, 1)
        XCTAssertEqual(comment.previewReplies.first?.authorName, "浴盐耶耶")
        XCTAssertEqual(comment.previewReplies.first?.message, "同意，总觉得每段都太短")
    }

    func testBiliCommentToleratesMissingReplies() throws {
        let json = #"{"rpid": 1, "member": {"uname": "x"}, "content": {"message": "hi"}, "like": 0, "ctime": 0}"#
        let comment = try JSONDecoder().decode(BiliComment.self, from: Data(json.utf8))
        XCTAssertTrue(comment.previewReplies.isEmpty)
        XCTAssertNil(comment.authorAvatarURL)
        XCTAssertEqual(comment.replyCount, 0)
    }

    func testBiliCommentDecodesPictures() throws {
        let json = """
        {"rpid": 9, "like": 1, "ctime": 10,
         "member": {"mid": "7", "uname": "带图评论"},
         "content": {"message": "看图", "pictures": [
            {"img_src": "http://i0.hdslb.com/bfs/new_dyn/a.jpg", "img_width": 1200, "img_height": 900},
            {"img_src": "https://i0.hdslb.com/bfs/new_dyn/b.png", "img_width": "600", "img_height": 800},
            {"img_src": ""}
         ]}}
        """
        let comment = try JSONDecoder().decode(BiliComment.self, from: Data(json.utf8))
        XCTAssertEqual(comment.pictures.count, 2)
        XCTAssertEqual(comment.pictures[0].url.absoluteString, "https://i0.hdslb.com/bfs/new_dyn/a.jpg")
        XCTAssertEqual(comment.pictures[0].width, 1200)
        XCTAssertEqual(comment.pictures[0].height, 900)
        XCTAssertEqual(comment.pictures[1].url.absoluteString, "https://i0.hdslb.com/bfs/new_dyn/b.png")
        XCTAssertEqual(comment.pictures[1].width, 600)
        XCTAssertEqual(comment.pictures[1].height, 800)
    }

    func testBiliCommentWithoutPicturesHasEmptyList() throws {
        let json = #"{"rpid": 1, "member": {"uname": "x"}, "content": {"message": "hi"}}"#
        let comment = try JSONDecoder().decode(BiliComment.self, from: Data(json.utf8))
        XCTAssertTrue(comment.pictures.isEmpty)
    }

    func testRelativeTime() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(RelativeTime.string(from: now.addingTimeInterval(-20), now: now), "刚刚")
        XCTAssertEqual(RelativeTime.string(from: now.addingTimeInterval(-180), now: now), "3分钟前")
        XCTAssertEqual(RelativeTime.string(from: now.addingTimeInterval(-7200), now: now), "2小时前")
        XCTAssertEqual(RelativeTime.string(from: now.addingTimeInterval(-86400 * 3), now: now), "3天前")
    }
}
