import XCTest

final class GestureUITests: XCTestCase {
    private let resultsDir = "/Users/yangrui/Documents/Qoder/2026-12-27/d9999051/BiliAria/results"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func save(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let url = URL(fileURLWithPath: resultsDir + "/" + name + ".png")
        try? shot.pngRepresentation.write(to: url)
    }

    private func drag(_ element: XCUIElement, from: CGFloat, to: CGFloat) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
        let end = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    /// 单击视频画面中央（播放页控件隐藏时用于唤出控件）。
    @MainActor
    private func tapVideoCenter(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
    }

    /// 确保播放页内嵌控件处于“刚刚显示”的状态（重置 3 秒自动隐藏计时）。
    /// 若当前可见，等待其自动隐藏后再单击唤出；暂停时控件常显不会隐藏，直接返回。
    @MainActor
    private func revealInlineChrome(_ app: XCUIApplication) {
        let back = app.buttons["返回"]
        if back.exists {
            if back.waitForNonExistence(timeout: 3.5) {
                tapVideoCenter(app)
                _ = back.waitForExistence(timeout: 2)
            }
            return
        }
        tapVideoCenter(app)
        _ = back.waitForExistence(timeout: 2)
    }

    @MainActor
    func testHomeSwipeHidesChrome() throws {
        let app = XCUIApplication()
        app.launch()
        let picker = app.segmentedControls.firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 25), "主页顶部分段控件应出现")
        sleep(5)
        save("ui_home_before")

        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        XCTAssertTrue(list.exists, "推荐列表应可滚动")

        // 向上拖动浏览下方内容 → 顶部导航栏与分段隐藏
        drag(list, from: 0.78, to: 0.22)
        sleep(1)
        XCTAssertFalse(picker.exists, "向下滚动后顶部分段应隐藏")
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "向下滚动后导航栏应隐藏")
        save("ui_home_after_swipe")

        // 向下拖回顶部附近 → 顶部恢复
        drag(list, from: 0.25, to: 0.85)
        sleep(1)
        if !picker.exists {
            drag(list, from: 0.25, to: 0.85)
            sleep(1)
        }
        XCTAssertTrue(picker.waitForExistence(timeout: 3), "向上滚动后顶部分段应恢复")
        save("ui_home_after_scroll_up")
    }

    @MainActor
    func testHomeBottomAutoLoadsMoreRecommendations() throws {
        let app = XCUIApplication()
        app.launch()
        let picker = app.segmentedControls.firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 25), "主页应加载")
        sleep(5)

        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        XCTAssertTrue(list.exists, "推荐列表应可滚动")

        var titles = Set<String>()
        var staleRounds = 0
        for round in 0..<40 {
            let labels = list.cells.allElementsBoundByIndex.map { cell -> String in
                if !cell.label.isEmpty { return cell.label }
                return cell.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: "|")
            }.filter { !$0.isEmpty }
            let before = titles.count
            titles.formUnion(labels)
            if titles.count == before { staleRounds += 1 } else { staleRounds = 0 }
            if round > 1, staleRounds >= 6 { break }
            drag(list, from: 0.82, to: 0.22)
            usleep(400_000)
        }
        save("ui_home_infinite_bottom")
        XCTAssertGreaterThan(titles.count, 35, "滑到底应自动加载下一批推荐（累计看到的不同视频数应超过单页数量）")
        XCTAssertFalse(app.staticTexts["没有更多推荐了"].exists, "推荐流应持续加载")
    }

    @MainActor
    func testInlineChromeAutoHideAndDoubleTap() throws {
        let app = XCUIApplication()
        app.launchEnvironment["BILIARIA_LAUNCH_BVID"] = "BV1SDSGz8Emo"
        app.launch()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 40), "视频应开始播放并显示控件")
        XCTAssertTrue(app.buttons["返回"].exists, "播放初始返回键应集成在视频左上角")
        XCTAssertTrue(app.buttons["全屏播放"].exists, "全屏按钮应集成在视频底部")
        save("ui_inline_chrome_initial")

        // 播放中控件约 3 秒后自动隐藏（含返回键）
        sleep(4)
        XCTAssertFalse(app.buttons["暂停"].exists, "播放中控件应自动隐藏")
        XCTAssertFalse(app.buttons["返回"].exists, "返回键应随控件一起隐藏")
        XCTAssertFalse(app.buttons["全屏播放"].exists, "全屏按钮应随控件一起隐藏")
        save("ui_inline_chrome_hidden")

        // 单击画面唤出控件
        tapVideoCenter(app)
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 3), "单击后控件应重新出现")
        XCTAssertTrue(app.buttons["返回"].exists, "单击后返回键应重新出现")
        save("ui_inline_chrome_shown")

        // 双击画面：暂停（视频保持固定、控件常显、不立即收缩）
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).doubleTap()
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 4), "双击后应暂停并显示播放按钮")
        XCTAssertFalse(app.buttons["暂停"].exists)
        sleep(4)
        XCTAssertTrue(app.buttons["播放"].exists, "暂停时控件应常显不自动隐藏")
        XCTAssertFalse(app.buttons["继续播放"].exists, "暂停后视频不应立即收缩成播放键")
        save("ui_inline_paused")

        // 再次双击恢复播放
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).doubleTap()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 4), "再次双击应恢复播放")
        save("ui_inline_resumed")
    }

    @MainActor
    func testPlayerPinnedOnSwipeAndPauseResume() throws {
        let app = XCUIApplication()
        app.launchEnvironment["BILIARIA_LAUNCH_BVID"] = "BV1SDSGz8Emo"
        app.launch()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 40), "视频应开始播放并显示暂停按钮")
        sleep(1)
        save("ui_player_playing_top")

        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.exists, "播放页应可滚动")

        // 播放中上滑：播放头固定在顶部
        drag(scroll, from: 0.8, to: 0.3)
        sleep(1)
        revealInlineChrome(app)
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 2), "播放中上滑后播放控制应固定在顶部")
        save("ui_player_playing_scrolled")

        // 点击暂停：视频保持固定不立即收缩，控件常显
        revealInlineChrome(app)
        let pinnedPause = app.buttons["暂停"]
        XCTAssertTrue(pinnedPause.waitForExistence(timeout: 2), "播放中上滑后暂停按钮应可点")
        pinnedPause.tap()
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 4), "暂停后应显示播放按钮")
        sleep(1)
        XCTAssertFalse(app.buttons["继续播放"].exists, "暂停后视频应保持固定，不立即收缩")
        save("ui_player_paused_pinned")

        // 暂停状态下上滑：视频随内容划走，顶部出现「继续播放」胶囊
        drag(scroll, from: 0.8, to: 0.35)
        let resume = app.buttons["继续播放"]
        XCTAssertTrue(resume.waitForExistence(timeout: 6), "暂停后上滑视频应收缩成继续播放按钮")
        XCTAssertFalse(app.buttons["播放"].isHittable, "暂停收缩后视频控件应已划走")
        save("ui_player_paused_scrolled")

        // 暂停状态下再上滑一点，播放胶囊仍在
        drag(scroll, from: 0.8, to: 0.35)
        sleep(1)
        XCTAssertTrue(resume.exists, "暂停上滑后继续播放按钮应常驻顶部")
        save("ui_player_paused_scrolled_more")

        // 点击继续播放：恢复播放，视频回到顶部固定
        resume.tap()
        let resumedPause = app.buttons["暂停"]
        XCTAssertTrue(resumedPause.waitForExistence(timeout: 3), "点击继续播放后应恢复播放并固定视频")
        XCTAssertFalse(app.buttons["继续播放"].exists, "恢复播放后继续播放胶囊应消失")
        sleep(1)
        save("ui_player_resumed")
    }

    @MainActor
    func testFullscreenEnterAndExit() throws {
        let app = XCUIApplication()
        app.launchEnvironment["BILIARIA_LAUNCH_BVID"] = "BV1SDSGz8Emo"
        app.launch()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 40), "视频应开始播放")
        revealInlineChrome(app)
        let fullscreen = app.buttons["全屏播放"]
        XCTAssertTrue(fullscreen.waitForExistence(timeout: 5), "视频内应有全屏按钮")
        fullscreen.tap()

        let exit = app.buttons["退出全屏"]
        XCTAssertTrue(exit.waitForExistence(timeout: 8), "应进入全屏播放覆盖层")
        save("ui_fullscreen_entered")

        // 全屏控件约 2.5 秒后自动隐藏
        sleep(4)
        XCTAssertFalse(exit.exists, "全屏控件应自动隐藏")
        save("ui_fullscreen_hidden")

        // 点一下画面唤出控件
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(exit.waitForExistence(timeout: 4), "点按后应重新显示退出全屏按钮")
        save("ui_fullscreen_chrome_shown")
        exit.tap()

        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 8), "退出全屏后应回到播放页并继续播放")
        var portrait = false
        for _ in 0..<20 {
            let size = app.windows.firstMatch.frame.size
            if size.height > size.width {
                portrait = true
                break
            }
            usleep(200_000)
        }
        XCTAssertTrue(portrait, "退出全屏后应恢复竖屏")
        save("ui_fullscreen_exited")
    }

    @MainActor
    func testPushedPlayerFullscreenHidesChrome() throws {
        let app = XCUIApplication()
        app.launch()
        let picker = app.segmentedControls.firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 25), "主页应加载")
        sleep(5)

        let scroll = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        XCTAssertTrue(scroll.exists)
        let firstRow = scroll.cells.firstMatch.exists ? scroll.cells.firstMatch : scroll.buttons.firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 5), "应有推荐视频")
        firstRow.tap()

        let pause = app.buttons["暂停"]
        XCTAssertTrue(pause.waitForExistence(timeout: 40), "点击视频应进入播放页并开始播放")
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "播放页不应显示导航栏")
        XCTAssertFalse(app.tabBars.firstMatch.exists, "播放页不应显示底部标签栏")
        XCTAssertTrue(app.buttons["返回"].waitForExistence(timeout: 3), "视频左上角应有返回按钮")
        save("ui_pushed_player")

        revealInlineChrome(app)
        let fullscreen = app.buttons["全屏播放"]
        XCTAssertTrue(fullscreen.waitForExistence(timeout: 2), "视频内应有全屏按钮")
        fullscreen.tap()
        let exit = app.buttons["退出全屏"]
        XCTAssertTrue(exit.waitForExistence(timeout: 8), "应进入全屏")
        save("ui_pushed_after_fullscreen_tap")

        let toggle = app.buttons["fullscreenPlayToggle"]
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "全屏时导航栏应消失")
        XCTAssertFalse(app.buttons["返回"].exists, "全屏时返回按钮应隐藏")
        XCTAssertTrue(toggle.exists, "全屏刚进入时底部进度条播放开关应可见")
        save("ui_pushed_fullscreen_visible")

        // 约 2.5~3 秒后顶部控件与底部进度条应一起自动隐藏
        sleep(4)
        XCTAssertFalse(exit.exists, "全屏顶部控件应自动隐藏")
        XCTAssertFalse(toggle.exists, "全屏底部进度条/播放开关应自动隐藏")
        save("ui_pushed_fullscreen_hidden")

        // 点按画面唤出
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(exit.waitForExistence(timeout: 4), "点按后顶部控件应重新出现")
        XCTAssertTrue(toggle.exists, "点按后底部进度条/播放开关应重新出现")
        save("ui_pushed_fullscreen_tapped")

        exit.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 8), "退出全屏后应回到播放页")
        XCTAssertTrue(app.buttons["返回"].waitForExistence(timeout: 3), "退出全屏后视频左上角返回按钮应恢复")
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "播放页始终不显示导航栏")
        save("ui_pushed_player_back")

        revealInlineChrome(app)
        let back = app.buttons["返回"]
        XCTAssertTrue(back.waitForExistence(timeout: 2))
        back.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 8), "点击返回应回到主页")
        save("ui_pushed_back_home")
    }

    @MainActor
    func testPlayerEdgeSwipeBack() throws {
        let app = XCUIApplication()
        app.launch()
        let picker = app.segmentedControls.firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 25), "主页应加载")
        sleep(4)

        let scroll = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        let firstRow = scroll.cells.firstMatch.exists ? scroll.cells.firstMatch : scroll.buttons.firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 5), "应有推荐视频")
        firstRow.tap()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 40), "应进入播放页")

        // 从屏幕最左边缘向右滑动返回主页
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.6))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.6))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(picker.waitForExistence(timeout: 8), "左边缘右滑应返回主页")
        save("ui_player_edge_swipe_back")
    }
}
