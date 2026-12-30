import XCTest
@testable import BiliAria

final class AccountTests: XCTestCase {
    func testParseLoginCookiesFromCrossDomainURL() {
        let url = "https://passport.biligame.com/x/passport-login/web/crossDomain?DedeUserID=123456&DedeUserID__ckMd5=abcdef0123456789&Expires=1893456000&SESSDATA=abc%252C1799999999%252Cxyz*b1&bili_jct=csrf123&gourl=https%3A%2F%2Fwww.bilibili.com"
        let cookies = BiliLoginCookieParser.cookies(fromCrossDomainURL: url)
        XCTAssertEqual(cookies["DedeUserID"], "123456")
        XCTAssertEqual(cookies["DedeUserID__ckMd5"], "abcdef0123456789")
        XCTAssertEqual(cookies["SESSDATA"], "abc%2C1799999999%2Cxyz*b1")
        XCTAssertEqual(cookies["bili_jct"], "csrf123")
        XCTAssertNil(cookies["Expires"])
        XCTAssertNil(cookies["gourl"])
    }

    func testParseLoginCookiesIgnoresInvalidURL() {
        XCTAssertTrue(BiliLoginCookieParser.cookies(fromCrossDomainURL: "").isEmpty)
        XCTAssertTrue(BiliLoginCookieParser.cookies(fromCrossDomainURL: "not a url").isEmpty)
    }
}
