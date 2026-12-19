import XCTest
import UIKit
import Vision

extension ZoetUITests {
    @MainActor func testPublication201Screenshots() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_PUBLICATION_201"] == "1" else { throw XCTSkip("Isolated public demo screenshots only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-v2-preview", "-appAppearance", "light", "-controlsDelay", "120", "-localPlaybackEngine", "avPlayer"]
        app.launch()
        XCTAssertTrue(app.buttons["workspace.resume.demo-0"].waitForExistence(timeout: 20), app.debugDescription)
        publication201Shot("01-Watching")
        let video = app.buttons["video.demo-0"]
        workspaceOpen(app.tabBars.buttons["片库"].firstMatch, until: video)
        XCTAssertTrue(video.waitForExistence(timeout: 10), app.debugDescription)
        publication201Shot("02-Library")
        video.tap()
        let canvas = app.otherElements["player.canvas"].firstMatch
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 20)
        let toggle = app.buttons["player.toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), app.debugDescription)
        if toggle.label == "暂停" { toggle.tap() }
        publication201Shot("03-Fullscreen-Controls")
        app.buttons["播放设置"].tap()
        let panel = app.buttons["player.layout.toggle"]
        if panel.waitForExistence(timeout: 3) {
            panel.tap()
            let fullscreen = app.buttons["player.layout.fullscreen"]
            XCTAssertTrue(fullscreen.waitForExistence(timeout: 8), app.debugDescription)
            publication201Shot("04-Control-Panel")
            fullscreen.tap()
        } else { app.buttons["player.settings.done"].tap() }
        canvas.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: toggle)], timeout: 8), .completed)
        publication201Shot("05-Fullscreen-Picture")
        app.terminate()
        app.launchArguments = ["--glide-v2-preview", "--glide-ui-audit", "-appAppearance", "dark"]
        app.launch()
        XCTAssertTrue(app.buttons["video.demo-0"].waitForExistence(timeout: 15), app.debugDescription)
        publication201Shot("06-Library-Dark")
    }
    @MainActor private func publication201Shot(_ name: String) {
        // Duo XCTest screenshots can target the inactive display. The host captures
        // the selected real framebuffer through simctl, then acknowledges this stage.
        let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Publishing201")
        let nonce = UUID().uuidString
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: ["stage": name, "nonce": nonce])
            try data.write(to: root.appendingPathComponent("stage.json"), options: .atomic)
        } catch { XCTFail("Cannot publish screenshot stage: \(error)"); return }
        let captured = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let data = try? Data(contentsOf: root.appendingPathComponent("captured.json")),
                  let ack = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return false }
            return ack["nonce"] == nonce
        }, object: self)
        XCTAssertEqual(XCTWaiter.wait(for: [captured], timeout: 45), .completed, "Host must capture \(name) from the active display")
    }
    @MainActor func testWorkspaceV2NavigationAndPlayback() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_V2_FIXTURE"] == "1" else { throw XCTSkip("Isolated 2.0 preview only") }
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["--glide-v2-preview","-appAppearance","system","-controlsDelay","120"]
        app.launch()
        let tabs=app.tabBars.firstMatch
        XCTAssertTrue(tabs.buttons["在看"].waitForExistence(timeout:20),app.debugDescription)
        for label in ["在看","片库","珍藏","随身"] { XCTAssertTrue(tabs.buttons[label].exists) }
        XCTAssertFalse(tabs.buttons["More"].exists)
        XCTAssertTrue(app.buttons["workspace.resume.demo-0"].waitForExistence(timeout:10))
        workspaceShot("01 Watching Light",app)
        tabs.buttons["珍藏"].tap()
        let mode=app.descendants(matching: .any)["personal.mode"].firstMatch
        XCTAssertTrue(mode.waitForExistence(timeout:8),app.debugDescription)
        mode.buttons["历史"].tap()
        let history=app.buttons["personal.video.demo-0"]
        XCTAssertTrue(history.waitForExistence(timeout:8),app.debugDescription)
        let historyCanvas=app.otherElements["player.canvas"].firstMatch
        workspaceOpen(history,until:historyCanvas)
        XCTAssertTrue(historyCanvas.waitForExistence(timeout:12),app.debugDescription)
        XCTAssertFalse(app.buttons["上一个视频"].exists)
        XCTAssertFalse(app.buttons["下一个视频"].exists)
        workspaceShot("10 Single Video from History",app)
        app.buttons["返回片库"].tap()
        XCTAssertTrue(app.buttons["workspace.settings"].waitForExistence(timeout:8))
        let video=app.buttons["video.demo-0"]
        workspaceOpen(tabs.buttons["片库"],until:video)
        XCTAssertTrue(video.waitForExistence(timeout:10),app.debugDescription)
        let metrics=XCTAttachment(string:"{\"firstMediaTopPoints\":\(video.frame.minY),\"viewportWidthPoints\":\(app.windows.firstMatch.frame.width),\"viewportHeightPoints\":\(app.windows.firstMatch.frame.height)}")
        metrics.name="Workspace layout metrics";metrics.lifetime = .keepAlways;add(metrics)
        XCTAssertLessThan(video.frame.minY,300,"The first media preview should appear without a redundant hero or toolbar stack")
        XCTAssertGreaterThanOrEqual(app.buttons["demo.play"].frame.height,44)
        workspaceShot("02 Library Light",app)
        app.buttons["library.sort"].tap()
        XCTAssertTrue(app.switches["只看收藏"].exists || app.buttons["只看收藏"].exists,app.debugDescription)
        app.tap() // Dismiss the menu before navigating.
        tabs.buttons["珍藏"].tap()
        XCTAssertTrue(mode.waitForExistence(timeout:8),app.debugDescription)
        mode.buttons["收藏"].tap()
        XCTAssertTrue(app.staticTexts["落日海岸"].waitForExistence(timeout:8),app.debugDescription)
        workspaceShot("03 Collection Light",app)
        tabs.buttons["随身"].tap()
        XCTAssertTrue(app.navigationBars["随身"].waitForExistence(timeout:8),app.debugDescription)
        XCTAssertTrue(app.buttons["trip.create"].waitForExistence(timeout:8),app.debugDescription)
        workspaceShot("04 Tasks Light",app)
        tabs.buttons["在看"].tap()
        app.buttons["workspace.settings"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout:8))
        XCTAssertTrue(app.buttons["媒体来源"].exists)
        workspaceShot("05 Settings Light",app)
        app.buttons["完成"].tap()
        tabs.buttons["片库"].tap()
        video.tap()
        let canvas=app.otherElements["player.canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout:15),app.debugDescription)
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","已显示画面"),object:canvas)],timeout:20),.completed,app.debugDescription)
        XCTAssertTrue(app.buttons["player.toggle"].exists)
        workspaceShot("06 Player Light",app)
    }
    @MainActor func testWorkspaceShortcutsAndLibraryLayout() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_V2_FIXTURE"] == "1" else { throw XCTSkip("Isolated demo only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-v2-preview", "-appAppearance", "light", "-controlsDelay", "120", "-seekInterval", "5"]
        app.launch()
        XCTAssertTrue(app.buttons["workspace.resume.demo-0"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["workspace.featured.demo-0"].exists)
        let channels = app.buttons["workspace.channels"]
        if !channels.isHittable { app.swipeUp() }
        XCTAssertTrue(channels.waitForExistence(timeout: 5) && channels.isHittable)
        let timePick = app.buttons["discovery.time.open"]
        if !timePick.isHittable { app.swipeUp() }
        XCTAssertTrue(timePick.waitForExistence(timeout: 5) && timePick.isHittable)
        workspaceShot("16 Watch Light", app)
        let layout = app.buttons["library.layout"]
        workspaceOpen(app.tabBars.buttons["片库"], until: layout)
        openLinks(in: app)
        XCTAssertTrue(app.buttons["links.import"].isHittable)
        app.navigationBars.buttons.firstMatch.tap()
        if app.buttons["完成"].waitForExistence(timeout: 5) { app.buttons["完成"].tap() }
        XCTAssertTrue(layout.waitForExistence(timeout: 8))
        let initial = layout.label
        layout.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", initial), object: layout)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
        XCTAssertTrue(app.buttons["video.demo-1"].isHittable)
        workspaceShot("17 Library Rows", app)
        layout.tap()
        app.buttons["video.demo-0"].tap()
        let canvas = app.otherElements["player.canvas"].firstMatch
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 20)
        XCTAssertTrue(app.buttons["快退 5 秒"].isHittable)
        XCTAssertTrue(app.buttons["快进 5 秒"].isHittable)
        workspaceShot("18 Seek Interval", app)
    }

    @MainActor func testWorkspaceV2DarkAndAccessibility() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_V2_FIXTURE"] == "1" else { throw XCTSkip("Isolated 2.0 preview only") }
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["--glide-v2-preview","-appAppearance","dark"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["在看"].waitForExistence(timeout:15))
        XCTAssertTrue(app.buttons["workspace.resume.demo-0"].waitForExistence(timeout:10))
        workspaceShot("07 Watching Dark",app)
        workspaceOpen(app.tabBars.buttons["片库"],until:app.buttons["video.demo-0"])
        XCTAssertTrue(app.buttons["video.demo-0"].waitForExistence(timeout:8))
        workspaceShot("08 Library Dark",app)
        app.terminate()
        app.launchArguments=["--glide-v2-preview","-appAppearance","system","-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["片库"].waitForExistence(timeout:15))
        let video=app.buttons["video.demo-0"]
        workspaceOpen(app.tabBars.buttons["片库"],until:video)
        XCTAssertTrue(video.waitForExistence(timeout:8),app.debugDescription)
        XCTAssertGreaterThan(video.frame.width,app.windows.firstMatch.frame.width*0.6,"Accessibility text uses a readable single column")
        XCTAssertTrue(app.staticTexts["片长 00:12"].firstMatch.exists)
        workspaceShot("09 Library Accessibility",app)
    }
    @MainActor func testCatalogDensityAndSidebar() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WORKSPACE_FIXTURE"] == "1" else {
            throw XCTSkip("Local gallery fixture only")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        var previous: CGFloat = 0
        for density in ["compact", "standard", "spacious"] {
            app.launchArguments = ["--glide-jellyfin-fixture", "--glide-ui-audit", "-appAppearance", "dark",
                                   "-glide.mediaDensity", density]
            app.launch()
            await openProfessionalMovieCatalog(app)
            let card = app.buttons["catalog.demo0"]
            XCTAssertTrue(card.waitForExistence(timeout: 12))
            let toggle = app.buttons["library.sidebar.toggle"]
            let width = card.frame.width
            XCTAssertGreaterThan(width, previous, "Increasing density size must enlarge a poster on reference devices")
            if density == "standard" {
                let wide = app.windows.firstMatch.frame.width >= 800
                if wide { XCTAssertTrue(toggle.waitForExistence(timeout: 4)) }
                XCTAssertLessThanOrEqual(width, wide ? 158 : 134)
            }
            previous = width
            workspaceShot("Density " + density, app)
            if density == "standard", toggle.exists {
                let sidebar = app.scrollViews["library.sidebar"]
                XCTAssertTrue(sidebar.exists)
                toggle.tap()
                XCTAssertTrue(sidebar.waitForNonExistence(timeout: 6))
                XCTAssertTrue(card.isHittable)
                workspaceShot("Expanded catalog", app)
                toggle.tap()
                XCTAssertTrue(sidebar.waitForExistence(timeout: 6))
                XCTAssertEqual(card.frame.width, width, accuracy: 1)
            }
            app.terminate()
        }
    }

    @MainActor func testCatalogDensityMenu() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WORKSPACE_FIXTURE"] == "1" else {
            throw XCTSkip("Local gallery fixture only")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "--glide-ui-audit", "-appAppearance", "dark"]
        app.launch()
        await openProfessionalMovieCatalog(app)
        let card = app.buttons["catalog.demo0"]
        XCTAssertTrue(card.waitForExistence(timeout: 12))
        func choose(_ title: String) {
            app.buttons["rotation.batch.menu"].tap()
            let choice = app.buttons[title].firstMatch
            if !choice.waitForExistence(timeout: 2) {
                let density = app.buttons.matching(NSPredicate(format: "identifier == 'library.density' OR label CONTAINS '浏览密度'")).firstMatch
                XCTAssertTrue(density.waitForExistence(timeout: 4), app.debugDescription)
                density.tap()
            }
            XCTAssertTrue(choice.waitForExistence(timeout: 5), app.debugDescription)
            choice.tap()
            XCTAssertTrue(card.waitForExistence(timeout: 5))
        }
        choose("紧凑")
        let small = card.frame.width
        choose("标准")
        XCTAssertGreaterThan(card.frame.width, small)
    }

    @MainActor func testWideCatalogRotation() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WORKSPACE_FIXTURE"] == "1",
              UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("Local iPad gallery only") }
        continueAfterFailure = false
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "--glide-ui-audit", "-appAppearance", "dark"]
        app.launch()
        await openProfessionalMovieCatalog(app)
        let card = app.buttons["catalog.demo0"]
        XCTAssertTrue(card.waitForExistence(timeout: 12))
        XCUIDevice.shared.orientation = .landscapeRight
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.frame.width > app.frame.height && card.isHittable
        }, object: app)
        let result = await XCTWaiter.fulfillment(of: [rotated], timeout: 12)
        XCTAssertEqual(result, .completed)
        XCTAssertTrue(app.buttons["library.sidebar.toggle"].isHittable)
        XCTAssertLessThan(card.frame.minX, app.frame.width * 0.32, "Only the app source column should take horizontal space")
        XCTAssertLessThan(card.frame.width, 166)
        XCTAssertLessThan(card.frame.minY, 170)
        // XCUIApplication.screenshot can retain the pre-rotation crop on iPad.
        func captureLandscape(_ title: String) {
            let shot = XCUIScreen.main.screenshot()
            XCTAssertGreaterThan(shot.image.size.width, shot.image.size.height)
            let metrics = XCTAttachment(string: "Window \(app.windows.firstMatch.frame), first card \(card.frame)")
            metrics.name = title + " layout"
            metrics.lifetime = .keepAlways
            add(metrics)
            let attachment = XCTAttachment(screenshot: shot)
            attachment.name = title
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        captureLandscape("Wide standard")
        app.buttons["rotation.inline.begin"].tap()
        card.tap()
        XCTAssertEqual(card.value as? String, "已选择")
        XCTAssertLessThan(card.frame.minY, 120, "Hidden tabs must release their top inset")
        captureLandscape("Wide selection")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.buttons["rotation.inline.cancel"].waitForExistence(timeout: 6))
        XCTAssertEqual(card.value as? String, "已选择")
        app.buttons["rotation.inline.cancel"].tap()
    }

    @MainActor func testCatalogSearchAndReturn() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WORKSPACE_FIXTURE"] == "1" else {
            throw XCTSkip("Local catalog only")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "--glide-ui-audit", "-appAppearance", "dark"]
        app.launch()
        await openProfessionalMovieCatalog(app)
        let movie = app.buttons["catalog.demo0"]
        XCTAssertTrue(movie.waitForExistence(timeout: 10))
        app.buttons["library.search.open"].tap()
        let field = app.textFields["library.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("no such film\n")
        XCTAssertTrue(movie.waitForNonExistence(timeout: 10))
        app.buttons["清除搜索"].tap()
        XCTAssertTrue(movie.waitForExistence(timeout: 10))
        app.buttons["取消"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        app.buttons["catalog.sort"].tap()
        app.buttons["名称"].firstMatch.tap()
        XCTAssertTrue(movie.waitForExistence(timeout: 10))
        movie.tap()
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(movie.waitForExistence(timeout: 10))
        app.buttons["catalog.back"].tap()
        XCTAssertTrue(app.buttons["folder.fixture-movies"].waitForExistence(timeout: 10))
    }

    @MainActor func testWorkspaceV2CatalogAndInlineSelection() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WORKSPACE_FIXTURE"] == "1" else { throw XCTSkip("Authored localhost catalog only") }
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["--glide-jellyfin-fixture","--glide-ui-audit","-appAppearance","system"]
        app.launch()
        await openProfessionalMovieCatalog(app)
        let card=app.buttons["catalog.demo0"]
        XCTAssertTrue(card.waitForExistence(timeout:15))
        workspaceShot("13 Movie Library",app)
        workspaceOpen(app.buttons["rotation.inline.begin"],until:app.buttons["rotation.inline.selectAll"])
        card.press(forDuration:0.15)
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@","已选择"),object:card)],timeout:8),.completed,app.debugDescription)
        XCTAssertTrue(app.buttons["rotation.inline.selectAll"].exists)
        XCTAssertFalse(app.otherElements["player.canvas"].exists)
        workspaceShot("14 Original Grid Selection",app)
        app.buttons["rotation.inline.cancel"].tap()
        card.tap()
        let play=app.buttons["detail.play"]
        XCTAssertTrue(play.waitForExistence(timeout:12));XCTAssertTrue(play.isHittable)
        XCTAssertGreaterThanOrEqual(play.frame.height,44)
        workspaceShot("15 Movie Detail",app)
    }
    @MainActor private func startCleanupFixture(legacy: Bool = false) async throws -> XCUIApplication {
        guard ProcessInfo.processInfo.environment["GLIDE_WORKSPACE_FIXTURE"] == "1" else { throw XCTSkip("Loopback cleanup fixture only") }
        continueAfterFailure = false
        var reset = URLRequest(url: URL(string: "http://127.0.0.1:8768/debug/reset-cleanup")!)
        reset.httpMethod = "POST"
        reset.httpBody = try JSONEncoder().encode(["legacy": legacy])
        let (_, response) = try await URLSession.shared.data(for: reset)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 204)
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "--glide-ui-audit", "-appAppearance", "light", "-glideSubtitleSwitchFixture", "NO"]
        openServerTasks(app)
        let shortcut = app.buttons["workspace.cleanup"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 8))
        shortcut.tap()
        XCTAssertTrue(app.buttons["cleanup.all.rotation"].waitForExistence(timeout: 12), app.debugDescription)
        return app
    }

    @MainActor func testServerCleanupStopAndLegacyPreview() async throws {
        let app = try await startCleanupFixture()
        app.buttons["cleanup.all.rotation"].tap()
        app.buttons["cleanup.review"].tap()
        app.alerts.buttons["永久删除"].tap()
        let stop = app.buttons["cleanup.stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 4))
        stop.tap()
        let result = app.staticTexts["cleanup.result"]
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertTrue(result.label.contains("已停止后续清理"))
        XCTAssertTrue(app.buttons["cleanup.item.backup1"].waitForExistence(timeout: 5))
        app.terminate()
        let legacy = try await startCleanupFixture(legacy: true)
        XCTAssertFalse(legacy.buttons["cleanup.all.rotation"].isEnabled)
        XCTAssertFalse(legacy.buttons["cleanup.review"].exists)
    }

    @MainActor func testServerCleanupRequiresConfirmation() async throws {
        let app = try await startCleanupFixture()
        let select = app.buttons["cleanup.all.rotation"]
        XCTAssertTrue(select.waitForExistence(timeout: 12), app.debugDescription)
        let review = app.buttons["cleanup.review"]
        XCTAssertFalse(review.isEnabled)
        workspaceShot("13 Storage Overview", app)
        select.tap()
        XCTAssertTrue(review.isEnabled)
        XCTAssertTrue(review.label.contains("2 项备份，共 3 个文件"))
        review.tap()
        XCTAssertTrue(app.alerts.buttons["取消"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.staticTexts["永久删除 2 项备份，共 3 个文件？"].exists)
        workspaceShot("14 Cleanup Confirmation", app)
        app.alerts.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["cleanup.item.backup1"].exists)
        review.tap()
        app.alerts.buttons["永久删除"].tap()
        XCTAssertTrue(app.buttons["cleanup.stop"].waitForExistence(timeout: 4))
        app.terminate()
        openServerTasks(app)
        let shortcut = app.buttons["workspace.cleanup"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 8))
        shortcut.tap()
        XCTAssertTrue(app.staticTexts["cleanup.result"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["cleanup.result"].label.contains("已清理 2 项"))
        XCTAssertFalse(app.buttons["cleanup.item.backup1"].exists)
        XCTAssertTrue(app.buttons["cleanup.item.trash1"].waitForExistence(timeout: 8))
        XCTAssertFalse(review.isEnabled)
        workspaceShot("15 Cleanup Result", app)
        app.buttons["cleanup.item.trash1"].tap()
        review.tap()
        XCTAssertTrue(app.alerts.staticTexts["永久删除 1 项回收视频，共 2 个文件？"].waitForExistence(timeout: 5))
        app.alerts.buttons["永久删除"].tap()
        XCTAssertTrue(app.staticTexts["没有可清理的文件"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["cleanup.item.trash1"].exists)
    }

    @MainActor func testWorkspaceV2RemoteTaskOverview() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WORKSPACE_FIXTURE"] == "1" else { throw XCTSkip("Authored localhost queue summaries only") }
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["--glide-jellyfin-fixture","--glide-ui-audit","-appAppearance","system"]
        openServerTasks(app)
        let active=app.buttons["workspace.rotation.00000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(active.waitForExistence(timeout:20),app.debugDescription)
        XCTAssertTrue(active.label.contains("已保存 2 · 待处理 3 · 共 5 个"),active.label)
        workspaceShot("11 Active Rotation Task",app)
        app.segmentedControls.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "需处理")).firstMatch.tap()
        let attention=app.buttons["workspace.rotation.00000000-0000-0000-0000-000000000002"]
        XCTAssertTrue(attention.waitForExistence(timeout:8))
        XCTAssertTrue(attention.label.contains("需核对 1 · 未完成 2"),attention.label)
        XCTAssertFalse(active.exists)
        workspaceShot("12 Task Needs Attention",app)
        attention.tap()
        XCTAssertTrue(app.navigationBars["旋转任务详情"].waitForExistence(timeout:10))
        XCTAssertFalse(app.buttons["重试未完成的视频"].exists,"Unverified commits must retain their existing safe recovery flow")
        let codes = app.staticTexts.matching(identifier: "rotation.failure.code")
        XCTAssertTrue(codes.firstMatch.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(codes.matching(NSPredicate(format: "label CONTAINS %@", "invalid_container · trak.bounds")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "轨道中有数据块超出边界")).firstMatch.exists)
        XCTAssertTrue(codes.matching(NSPredicate(format: "label CONTAINS %@", "unsupported_matrix")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "方向矩阵")).firstMatch.exists)
        workspaceShot("Rotation format error", app)
        if app.windows.firstMatch.frame.width >= 800 && UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertTrue(app.buttons["收起详情"].waitForExistence(timeout: 5))
            XCTAssertTrue(attention.isHittable)
            workspaceShot("Tasks side by side 204", app)
            app.buttons["收起详情"].tap()
        }
    }
    @MainActor private func openServerTasks(_ app: XCUIApplication) {
        app.launch()
        // The adaptable iPad toolbar exposes its tabs as nested buttons.
        let offline = app.buttons.matching(identifier: "随身").firstMatch
        XCTAssertTrue(offline.waitForExistence(timeout: 20), app.debugDescription)
        offline.tap()
        let tasks = app.buttons["workspace.tasks.open"].firstMatch
        XCTAssertTrue(tasks.waitForExistence(timeout: 10), app.debugDescription)
        tasks.tap()
        XCTAssertTrue(app.descendants(matching: .any)["tasks.scope"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
    }

    @MainActor private func openV2Settings(_ app:XCUIApplication) {
        app.tabBars.buttons["在看"].tap()
        let gear=app.buttons["workspace.settings"]
        XCTAssertTrue(gear.waitForExistence(timeout:8))
        let settings=app.navigationBars["设置"]
        for _ in 0..<3 {
            gear.tap()
            if settings.waitForExistence(timeout:5) { return }
        }
        XCTFail("Settings must open after tapping its toolbar action")
    }
    @MainActor private func openV2Offline(_ app:XCUIApplication) {
        app.tabBars.buttons["随身"].tap()
        XCTAssertTrue(app.navigationBars["随身"].waitForExistence(timeout:8))
    }
    @MainActor private func workspaceOpen(_ trigger:XCUIElement,until destination:XCUIElement) {
        for _ in 0..<3 {
            if destination.exists && destination.isHittable { return }
            XCTAssertTrue(trigger.waitForExistence(timeout:5))
            trigger.press(forDuration:0.15)
            if destination.waitForExistence(timeout:5),destination.isHittable { return }
        }
        XCTFail("Navigation must reach its visible destination")
    }
    @MainActor private func workspaceShot(_ title:String,_ app:XCUIApplication) {
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="Glide 2 "+title;shot.lifetime = .keepAlways;add(shot)
    }
}


extension ZoetUITests {
    @MainActor func testJellyfinBatchRotationFromLibrary() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_JELLYFIN_ROTATION_FIXTURE"] == "1" else { throw XCTSkip("Authored localhost Jellyfin only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-rotation-fixture", "--glide-jellyfin-batch-fixture", "--glide-ui-audit", "-glideRotationQAReader", "NO"]
        app.launch()
        let begin = app.buttons["rotation.inline.begin"]
        XCTAssertTrue(begin.waitForExistence(timeout:40),app.debugDescription);begin.tap()
        let card0 = app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","catalog.","GlideBatchUI0")).firstMatch
        let card1 = app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","catalog.","GlideBatchUI1")).firstMatch
        XCTAssertTrue(card0.waitForExistence(timeout:20),app.debugDescription)
        XCTAssertTrue(app.buttons["rotation.inline.selectAll"].exists)
        XCTAssertFalse(app.searchFields["筛选待旋转的视频"].exists)
        card0.tap();card1.tap()
        XCTAssertEqual(card0.value as? String,"已选择")
        XCTAssertEqual(card1.value as? String,"已选择")
        XCTAssertFalse(app.otherElements["player.canvas"].exists)
        let submit = app.buttons["rotation.batch.submit"]
        XCTAssertTrue(submit.isEnabled, app.debugDescription)
        let before = XCTAttachment(screenshot: app.screenshot()); before.name = "Batch selection"; before.lifetime = .keepAlways; add(before)
        submit.tap()
        app.buttons["在服务器旋转并保存"].tap()
        let finished = app.staticTexts["处理结束"].firstMatch
        XCTAssertTrue(finished.waitForExistence(timeout: 60), app.debugDescription)
        XCTAssertTrue(app.staticTexts["已保存 2 · 剩余 0 · 未完成 0"].exists, app.debugDescription)
        let result = XCTAttachment(screenshot: app.screenshot()); result.name = "Batch completed"; result.lifetime = .keepAlways; add(result)
        XCTAssertFalse(app.buttons["重试未完成的视频"].exists)
    }
    @MainActor func testJellyfinSavedDirectionPreviewInHomeList() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_JELLYFIN_ROTATION_FIXTURE"] == "1" else { throw XCTSkip("Authored localhost Jellyfin only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-rotation-fixture", "--glide-jellyfin-batch-fixture", "--glide-jellyfin-batch-home-fixture", "--glide-ui-audit", "-glideRotationQAReader", "NO"]
        app.launch()
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "video.", "GlideBatchUI0")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 40), app.debugDescription)
        let itemID = String(card.identifier.dropFirst("video.".count))
        let preview = app.otherElements.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "video.preview.", itemID)).firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "缩略图已显示"), object: preview)], timeout: 35), .completed, app.debugDescription)
        XCTAssertTrue(card.label.contains("方向已保存"), app.debugDescription)
        app.buttons["rotation.inline.begin"].tap()
        XCTAssertTrue(app.buttons["rotation.batch.submit"].exists)
        if !card.isHittable { app.swipeUp() }
        card.tap();XCTAssertEqual(card.value as? String,"已选择")
        XCTAssertFalse(app.otherElements["player.canvas"].exists)
        XCTAssertTrue(preview.exists)
        let proof = XCTAttachment(screenshot: app.screenshot()); proof.name = "Inline home grid selection"; proof.lifetime = .keepAlways; add(proof)
        app.buttons["rotation.inline.cancel"].tap()
        XCTAssertFalse(app.buttons["rotation.batch.submit"].exists)
    }
    @MainActor func testJellyfinServerRotationSaveAndRestore() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_JELLYFIN_ROTATION_FIXTURE"] == "1" else { throw XCTSkip("Official local Jellyfin 12.2 with authored media only") }
        continueAfterFailure=false
        let app=XCUIApplication();app.launchArguments=["--glide-jellyfin-rotation-fixture","--glide-ui-audit","-glideRotationQAReader","NO","-controlsDelay","120"];app.launch()
        let open=app.buttons["jellyfin.rotation.qa.play"];XCTAssertTrue(open.waitForExistence(timeout:30),app.debugDescription);open.tap()
        let canvas=app.otherElements["player.canvas"].firstMatch
        if !canvas.waitForExistence(timeout:3),open.exists { open.tap() }
        XCTAssertTrue(canvas.waitForExistence(timeout:20))
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","已显示画面"),object:canvas)],timeout:30),.completed,app.debugDescription)
        app.buttons["播放设置"].tap();let rotation=app.buttons["player.rotation"];XCTAssertTrue(rotation.waitForExistence(timeout:5));rotation.tap()
        let right=app.buttons["player.rotation.right"];XCTAssertTrue(right.waitForExistence(timeout:8));right.tap()
        let save=app.buttons["player.rotation.save"]
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:save)],timeout:20),.completed,app.debugDescription)
        XCTAssertTrue(save.label.contains("服务器"));save.tap();app.buttons["player.rotation.confirm"].firstMatch.tap()
        let result=app.staticTexts["player.rotation.result"]
        XCTAssertTrue(result.waitForExistence(timeout:60),app.debugDescription)
        XCTAssertTrue(result.label.contains("已保存到服务器原文件"),result.label)
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","已显示画面"),object:canvas)],timeout:30),.completed,app.debugDescription)
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="Jellyfin server-side rotation saved";shot.lifetime = .keepAlways;add(shot)
        app.buttons["player.rotation.restore"].tap();app.buttons["player.rotation.restore.confirm"].firstMatch.tap()
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","已在服务器从备份还原原文件"),object:result)],timeout:60),.completed,app.debugDescription)
    }
    @MainActor func testJellyfinServerRotationRequiresWriteAuthorization() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_JELLYFIN_ROTATION_FIXTURE"] == "1" else { throw XCTSkip("Official local Jellyfin 12.2 only") }
        continueAfterFailure=false
        let app=XCUIApplication();app.launchArguments=["--glide-jellyfin-rotation-fixture","--glide-ui-audit","-glideRotationQAReader","YES","-controlsDelay","120"];app.launch()
        let open=app.buttons["jellyfin.rotation.qa.play"];XCTAssertTrue(open.waitForExistence(timeout:30));open.tap()
        let canvas=app.otherElements["player.canvas"].firstMatch
        if !canvas.waitForExistence(timeout:3),open.exists { open.tap() }
        XCTAssertTrue(canvas.waitForExistence(timeout:20),app.debugDescription)
        let settings=app.buttons["播放设置"];XCTAssertTrue(settings.waitForExistence(timeout:30));settings.tap()
        let rotation=app.buttons["player.rotation"];XCTAssertTrue(rotation.waitForExistence(timeout:20));rotation.tap()
        let error=app.staticTexts["player.rotation.error"]
        XCTAssertTrue(error.waitForExistence(timeout:15));XCTAssertTrue(error.label.contains("权限"),error.label)
        app.buttons["player.rotation.right"].tap();XCTAssertFalse(app.buttons["player.rotation.save"].isEnabled)
    }
    @MainActor func testWebDAVVideoThumbnailsAndCache() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WEBDAV_ARTWORK_FIXTURE"] == "1" else { throw XCTSkip("Authored WebDAV video artwork only") }
        let app=XCUIApplication();app.launchArguments=["--glide-webdav-artwork-probe","--glide-ui-audit"];app.launch()
        for index in 0..<3 {
            let image=app.otherElements["video.preview.dav-art-\(index)"]
            XCTAssertTrue(image.waitForExistence(timeout:10))
            XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@","缩略图已显示"),object:image)],timeout:50),.completed,app.debugDescription)
        }
        let button=app.buttons["dav.artwork.verify"]
        if !button.isHittable { app.swipeUp() };button.tap()
        let status=app.staticTexts["dav.artwork.status"]
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@ OR label == %@","验证通过","验证失败"),object:status)],timeout:30),.completed)
        XCTAssertEqual(status.label,"验证通过",app.debugDescription)
        app.swipeDown()
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="WebDAV native and compatibility video thumbnails";shot.lifetime = .keepAlways;add(shot)
    }
    @MainActor func testWebDAVAuthenticatedCompatibilityPlayback() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WEBDAV_PLAYBACK_FIXTURE"] == "1" else { throw XCTSkip("Authored WebDAV playback fixture only") }
        let app = XCUIApplication()
        app.launchArguments = ["--glide-webdav-playback-probe", "--glide-ui-audit"]
        app.launch()
        let status = app.staticTexts["dav.playback.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@ OR label == %@", "验证通过", "验证失败"), object: status)], timeout: 180), .completed)
        XCTAssertEqual(status.label, "验证通过", app.debugDescription)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Authenticated WebDAV playback regression"; shot.lifetime = .keepAlways; add(shot)
    }
    @MainActor func testWebDAVInlineRotationAndInheritedFolderCovers() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WEBDAV_PRESENTATION_FIXTURE"]=="1" else { throw XCTSkip("Authored WebDAV presentation fixture only") }
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["--glide-webdav-presentation-fixture","--glide-ui-audit","-controlsDelay","120","-localPlaybackEngine","avPlayer"]
        app.launch()
        let play=app.buttons["dav.qa.play"]
        XCTAssertTrue(play.waitForExistence(timeout:20))
        for name in ["Direct","Nested"] {
            let cover=app.otherElements["folder.preview."+name]
            XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == %@","封面已显示"),object:cover)],timeout:45),.completed,app.debugDescription)
        }
        let folderShot=XCTAttachment(screenshot:app.screenshot());folderShot.name="WebDAV direct and inherited video covers";folderShot.lifetime = .keepAlways;add(folderShot)
        play.tap()
        let canvas=app.otherElements["player.canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout:20))
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label CONTAINS %@","已显示画面"),object:canvas)],timeout:20),.completed)
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@","原画直放"),object:app.staticTexts["player.delivery"])],timeout:20),.completed)
        let before=canvas.value as? String ?? ""
        app.buttons["播放设置"].tap()
        let rotation=app.buttons["player.rotation"]
        for _ in 0..<5 { if rotation.exists && rotation.isHittable { break };app.swipeUp() }
        XCTAssertTrue(rotation.exists,app.debugDescription);rotation.tap()
        XCTAssertTrue(app.buttons["player.rotation.right"].waitForExistence(timeout:8),app.debugDescription)
        XCTAssertFalse(app.textFields["rotation.connection.address"].exists)
        XCTAssertFalse(app.buttons["添加 WebDAV 写入目录"].exists)
        app.buttons["player.rotation.right"].tap()
        let after=canvas.value as? String ?? ""
        XCTAssertTrue(after.contains("方向 90°"),after)
        XCTAssertTrue(app.buttons["player.toggle"].isHittable,"旋转操作区不应遮挡播放按钮")
        XCTAssertTrue(app.otherElements["player.seekBar"].isHittable,"旋转操作区不应遮挡进度条")
        XCTAssertTrue(before.contains("opens=1;") && after.contains("opens=1;"),after)
        func layer(_ text: String) -> String { text.components(separatedBy:"layer=").last?.components(separatedBy:";").first ?? "" }
        XCTAssertEqual(layer(before),layer(after))
        let preview=XCTAttachment(screenshot:app.screenshot());preview.name="Same player rotated with fixed controls";preview.lifetime = .keepAlways;add(preview)
        app.buttons["player.rotation.save"].tap()
        let confirm=app.buttons["player.rotation.confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout:5));confirm.tap()
        let result=app.staticTexts["player.rotation.result"]
        XCTAssertTrue(result.waitForExistence(timeout:40),app.debugDescription)
        XCTAssertEqual(result.label,"已保存到原文件，原始备份已保留。")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"value CONTAINS %@","opens=2;"),object:canvas)],timeout:15),.completed)
        XCTAssertTrue((canvas.value as? String ?? "").contains("方向 0°"))
        app.buttons["player.rotation.restore"].tap();app.buttons["player.rotation.restore.confirm"].firstMatch.tap()
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@","已从备份还原原文件。"),object:result)],timeout:40),.completed,app.debugDescription)
        let saved=XCTAttachment(screenshot:app.screenshot());saved.name="Inline save and exact backup restore";saved.lifetime = .keepAlways;add(saved)
    }
    @MainActor func testWebDAVDirectoryCacheProductionPathsAndProcessRestart() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DIRECTORY_CACHE_FIXTURE"]=="1" else { throw XCTSkip("Loopback directory-cache fixture only") }
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["--glide-directory-cache-probe","--glide-ui-audit"]
        app.launch()
        let result=app.staticTexts["directory.qa.status"]
        XCTAssertTrue(result.waitForExistence(timeout:10))
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@ OR label == %@","验证通过","验证失败"),object:result)],timeout:90),.completed)
        XCTAssertEqual(result.label,"验证通过",app.debugDescription)
        let first=XCTAttachment(screenshot:app.screenshot());first.name="Directory cache production paths";first.lifetime = .keepAlways;add(first)
        app.terminate();app.launchArguments=["--glide-directory-cache-probe","--glide-directory-cache-resume","--glide-ui-audit"];app.launch()
        XCTAssertTrue(result.waitForExistence(timeout:10))
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@ OR label == %@","验证通过","验证失败"),object:result)],timeout:30),.completed)
        XCTAssertEqual(result.label,"验证通过",app.debugDescription)
        let resumed=XCTAttachment(screenshot:app.screenshot());resumed.name="Directory cache survives process restart";resumed.lifetime = .keepAlways;add(resumed)
    }
    @MainActor func testRotationValidationBundleOpensWithoutQALaunchFlags() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_ROTATION_FIXTURE"] == "1" else { throw XCTSkip("Independent rotation QA bundle only") }
        let app=XCUIApplication()
        app.launchArguments=["--glide-rotation-fixture"]
        app.launch()
        XCTAssertTrue(app.navigationBars["修正视频方向"].waitForExistence(timeout:15),app.debugDescription)
        XCTAssertTrue(app.buttons["添加 WebDAV 写入目录"].exists)
    }
    @MainActor func testRotationEditorSaveRestoreAndPreview() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_ROTATION_FIXTURE"] == "1" else { throw XCTSkip("Loopback authored-media rotation fixture only") }
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["--glide-rotation-qa","--glide-rotation-fixture","--glide-ui-audit","-glideRotationQAAddress","http://127.0.0.1:8828/lock-ui-"+UUID().uuidString+"/"]
        app.launch()
        let addConnection=app.buttons["添加 WebDAV 写入目录"]
        XCTAssertTrue(addConnection.waitForExistence(timeout:15));addConnection.tap()
        let user=app.textFields["rotation.connection.username"]
        XCTAssertTrue(user.waitForExistence(timeout:5));user.tap();user.typeText("glide")
        let password=app.secureTextFields["rotation.connection.password"]
        password.tap();password.typeText("rotation-fixture")
        app.buttons["连接并保存"].tap()
        let original=app.buttons["original.mp4"]
        for _ in 0..<5 { if original.exists && original.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(original.waitForExistence(timeout:15));original.tap()
        let turn=app.buttons["rotation.right"]
        for _ in 0..<6 { if turn.exists && turn.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(turn.waitForExistence(timeout:15),app.debugDescription);turn.tap()
        let confirm=app.switches["rotation.confirmFile"]
        if !confirm.isHittable { app.swipeUp() }
        confirm.coordinate(withNormalizedOffset:CGVector(dx:0.9,dy:0.5)).tap()
        let save=app.buttons["rotation.save"]
        if !save.isHittable { app.swipeUp() }
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:save)],timeout:20),.completed)
        let preview=XCTAttachment(screenshot:app.screenshot());preview.name="Rotation preview with fixed controls";preview.lifetime = .keepAlways;add(preview)
        save.tap()
        let publish=app.buttons["rotation.publish.confirm"].firstMatch
        XCTAssertTrue(publish.waitForExistence(timeout:5),app.debugDescription);publish.tap()
        let success=app.staticTexts["已替换所选目录中的原文件，原始备份已保留。"]
        XCTAssertTrue(success.waitForExistence(timeout:30),app.debugDescription)
        let restore=app.buttons["从备份还原原文件"].firstMatch
        for _ in 0..<7 { if restore.exists && restore.isHittable { break };app.swipeUp() }
        XCTAssertTrue(restore.waitForExistence(timeout:10));restore.tap();app.buttons["rotation.restore.confirm"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["原文件已从备份还原；此次还原前的文件也已备份。"].waitForExistence(timeout:30),app.debugDescription)
        let qa=app.buttons["rotation.qa.run"]
        for _ in 0..<8 { if qa.exists && qa.isHittable { break };app.swipeDown() }
        XCTAssertTrue(qa.isHittable);qa.tap()
        let result=app.staticTexts["rotation.qa.result"]
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"label == %@ OR label == %@","验证通过","验证失败"),object:result)],timeout:60),.completed)
        XCTAssertEqual(result.label,"验证通过",app.debugDescription)
        let shot=XCTAttachment(screenshot:app.screenshot());shot.name="Rotation backup restore and native playback contract";shot.lifetime = .keepAlways;add(shot)
    }
}

extension ZoetUITests {
    @MainActor private func unifiedApp(probe: Bool = false) throws -> XCUIApplication {
        guard ProcessInfo.processInfo.environment["GLIDE_UNIFIED_FIXTURE"] == "1" else { throw XCTSkip("Original unified-library fixture only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-unified-fixture", "-controlsDelay", "120"] + (probe ? ["--glide-unified-probe"] : [])
        app.launch(); return app
    }
    @MainActor private func unifiedSearch(_ text: String, app: XCUIApplication) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15)); field.tap(); field.typeText(text)
        if app.keyboards.buttons["Search"].exists { app.keyboards.buttons["Search"].tap() }
        else if app.keyboards.buttons["搜索"].exists { app.keyboards.buttons["搜索"].tap() }
    }
    @MainActor private func unifiedTap(_ button: XCUIElement, app: XCUIApplication) {
        _ = button.waitForExistence(timeout: 3)
        for _ in 0..<6 { if button.exists && button.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.isHittable); button.tap()
    }
    @MainActor func testUnifiedLibraryProductionContractProbe() throws {
        let app = try unifiedApp(probe: true), state = app.staticTexts["unified.probe.status"]
        XCTAssertTrue(state.waitForExistence(timeout: 15))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@ OR label == %@", "验证通过", "验证失败"), object: state)], timeout: 160), .completed)
        XCTAssertEqual(state.label, "验证通过", app.debugDescription)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Unified Production Contract"; shot.lifetime = .keepAlways; add(shot)
    }
    @MainActor func testUnifiedLibrarySearchVersionsPlaybackAndRestart() async throws {
        let app = try unifiedApp(); unifiedSearch("原创海岸", app: app)
        let work = app.buttons["unified.work.Movie:tmdb:113001"]
        unifiedTap(work, app: app)
        let version = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "unified.variant.", ":v2")).firstMatch
        unifiedTap(version, app: app)
        XCTAssertTrue(version.isSelected)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Unified Work and Versions"; shot.lifetime = .keepAlways; add(shot)
        unifiedTap(app.buttons["unified.play"], app: app)
        let canvas = app.otherElements["player.canvas"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 25), .completed)
        let played = XCTAttachment(screenshot: app.screenshot()); played.name = "Selected Version Actual Frame"; played.lifetime = .keepAlways; add(played)
        app.buttons["返回作品"].tap(); app.terminate(); app.launch()
        unifiedSearch("原创海岸", app: app); unifiedTap(work, app: app)
        XCTAssertTrue(version.waitForExistence(timeout: 15))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: version)], timeout: 10), .completed)
        _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8813/control/remove-v2")!)
        app.terminate(); app.launch(); unifiedSearch("原创海岸", app: app); unifiedTap(work, app: app)
        let warning = app.staticTexts["unified.error"]
        XCTAssertTrue(warning.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["unified.play"].isEnabled, "A missing remembered version must require explicit reselection")
        _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8813/control/reset")!)
    }
    @MainActor func testUnifiedLibraryActionsReuseChannelAndOfflineComposer() throws {
        let app = try unifiedApp(); unifiedSearch("原创旅程", app: app)
        unifiedTap(app.buttons["unified.work.Series:tmdb:113010"], app: app)
        unifiedTap(app.buttons["unified.channel"], app: app)
        unifiedTap(app.buttons["unified.channel.new"], app: app)
        XCTAssertTrue(app.buttons["unified.trip"].waitForExistence(timeout: 10))
        unifiedTap(app.buttons["unified.trip"], app: app)
        let toggle = app.switches["trip.episodes"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, "1")
        unifiedTap(app.buttons["trip.generate"], app: app)
        let confirm = app.buttons["trip.confirm"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: confirm)], timeout: 20), .completed)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Search Result to Episode Trip"; shot.lifetime = .keepAlways; add(shot)
        confirm.tap()
        XCTAssertTrue(app.buttons["unified.play"].waitForExistence(timeout: 15))
        unifiedTap(app.buttons["unified.play"], app: app)
        XCTAssertTrue(app.buttons["episode.episode1"].waitForExistence(timeout: 15), app.debugDescription)
    }
}

extension ZoetUITests {
    @MainActor func testOfflineTripContractProbe() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_TRIP_FIXTURE"] == "1" else { throw XCTSkip("Authored offline-trip acceptance only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-trip-fixture", "--glide-trip-probe", "-subtitlesOff", "NO", "-subtitleLanguage", "zh"]
        app.launch()
        let status = app.staticTexts["trip.probe.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        let completion = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@ OR label == %@", "验证通过", "验证失败"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [completion], timeout: 180), .completed)
        XCTAssertEqual(status.label, "验证通过", app.debugDescription)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Offline MP4 and MKV Contract Probe"; shot.lifetime = .keepAlways; add(shot)
    }
    @MainActor func testOfflineTripCreationInspectionRestartAndContinuousPlayback() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_TRIP_FIXTURE"] == "1" else { throw XCTSkip("Authored offline-trip acceptance only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-trip-fixture", "--glide-trip-reset-demo-progress", "-controlsDelay", "120"]
        let tripName = "UI Train " + String(UUID().uuidString.prefix(6))
        app.launch()
        let create = app.buttons["trip.create"]
        XCTAssertTrue(create.waitForExistence(timeout: 15))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: create)], timeout: 10), .completed)
        create.tap()
        let field = app.textFields["trip.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { field.tap() }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: (field.value as? String ?? "").count) + tripName)
        if app.keyboards.buttons["Done"].exists { app.keyboards.buttons["Done"].tap() }
        else if app.keyboards.buttons["完成"].exists { app.keyboards.buttons["完成"].tap() }
        app.buttons["trip.generate"].tap()
        let confirmation = app.buttons["trip.confirm"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: confirmation)], timeout: 20), .completed)
        let created = XCTAttachment(screenshot: app.screenshot()); created.name = "Trip Candidates and Budgets"; created.lifetime = .keepAlways; add(created)
        confirmation.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "trip.open.", tripName)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15)); row.tap()
        let check = app.buttons["trip.check"]
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: check)], timeout: 20), .completed)
        check.tap()
        let state = app.staticTexts["trip.check.state"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "检查完成"), object: state)], timeout: 100), .completed)
        XCTAssertEqual(app.staticTexts["trip.check.summary"].label, "已通过 3 / 3", app.debugDescription)
        app.buttons["完成"].tap()
        app.terminate(); app.launch()
        XCTAssertTrue(row.waitForExistence(timeout: 15)); row.tap()
        XCTAssertTrue(app.buttons["trip.play"].waitForExistence(timeout: 10)); app.buttons["trip.play"].tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 20), .completed)
        app.buttons["下一个视频"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "落日海岸", "已显示画面"), object: canvas)], timeout: 20), .completed)
        let played = XCTAttachment(screenshot: app.screenshot()); played.name = "Offline Queue after Relaunch"; played.lifetime = .keepAlways; add(played)
    }
}

extension ZoetUITests {
    @MainActor private func discoveryApp(reset: Bool = true) throws -> XCUIApplication {
        guard ProcessInfo.processInfo.environment["GLIDE_DISCOVERY_FIXTURE"] == "1" else { throw XCTSkip("Authored discovery UI acceptance only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-discovery-fixture", "-controlsDelay", "120", "-selectedServer", "00000000-0000-0000-0000-000000000000"]
        if reset { app.launchArguments.append("--glide-discovery-reset") }
        app.launch()
        XCTAssertTrue(app.buttons["discovery.time.open"].waitForExistence(timeout: 15))
        return app
    }
    @MainActor func testDiscoveryChannelCreateAutomaticAdvanceEditAndRestart() throws {
        let app = try discoveryApp()
        let channels = app.buttons["workspace.channels"]
        if !channels.isHittable { app.swipeUp() }
        channels.tap()
        app.buttons["discovery.channel.create"].tap()
        let name = app.textFields["discovery.channel.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5)); name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: (name.value as? String ?? "").count) + "下饭频道")
        app.buttons["discovery.channel.save"].tap()
        let channel = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "discovery.channel.", "下饭频道")).firstMatch
        XCTAssertTrue(channel.waitForExistence(timeout: 8)); channel.tap()
        let play = app.buttons["discovery.channel.play"]
        let prepared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true AND label CONTAINS %@", "3"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [prepared], timeout: 15), .completed)
        let secondRow = app.descendants(matching: .any)["discovery.queue.1"].firstMatch
        XCTAssertTrue(secondRow.waitForExistence(timeout: 5))
        let secondTitle = secondRow.label
        XCTAssertFalse(secondTitle.isEmpty)
        let preview = XCTAttachment(screenshot: app.screenshot()); preview.name = "Private Channel Preview"; preview.lifetime = .keepAlways; add(preview)
        play.tap()
        let canvas = app.otherElements["player.canvas"]
        let frame = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [frame], timeout: 20), .completed)
        XCTAssertFalse(app.buttons["player.mode"].exists, "Channel order must remain protected from file-level shuffle")
        let automatic = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", secondTitle, "已显示画面"), object: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [automatic], timeout: 25), .completed, "Actual EOF must automatically open the next channel item")
        XCTAssertTrue(app.buttons["上一个视频"].isEnabled)
        app.buttons["暂停"].tap()
        let playerShot = XCTAttachment(screenshot: app.screenshot()); playerShot.name = "Private Channel Playing"; playerShot.lifetime = .keepAlways; add(playerShot)
        app.buttons["返回频道"].tap()
        let reduced = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true AND label CONTAINS %@", "1"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [reduced], timeout: 10), .completed, "Only actual first frames should enter recent-play exclusion")
        chooseMenuItem("编辑频道", from: "discovery.channel.more", in: app)
        let recent = app.switches["discovery.channel.recent"]
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        recent.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertEqual(recent.value as? String, "0")
        XCTAssertTrue(app.buttons["discovery.channel.save"].isEnabled)
        app.buttons["discovery.channel.save"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true AND label CONTAINS %@", "3"), object: play)], timeout: 10), .completed)
        app.terminate()
        let reopened = try discoveryApp(reset: false)
        XCTAssertTrue(reopened.buttons.matching(NSPredicate(format: "(identifier BEGINSWITH %@ OR identifier BEGINSWITH %@) AND label CONTAINS %@", "watch.channel.", "discovery.channel.", "下饭频道")).firstMatch.waitForExistence(timeout: 8))
    }
    @MainActor func testDiscoveryTimePickPreferencesScopeAndActualPlayback() throws {
        let app = try discoveryApp()
        let home = XCTAttachment(screenshot: app.screenshot()); home.name = "Discovery Home"; home.lifetime = .keepAlways; add(home)
        let timePick = app.buttons["discovery.time.open"]
        if !timePick.isHittable { app.swipeUp() }
        timePick.tap()
        let picks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.pick."))
        XCTAssertTrue(picks.firstMatch.waitForExistence(timeout: 15)); XCTAssertEqual(picks.count, 3)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "可在 45 分钟内看完")).firstMatch.exists)
        chooseMenuItem("电影", from: "discovery.time.preference", in: app)
        XCTAssertTrue(app.staticTexts["当前没有合适的内容"].waitForExistence(timeout: 5))
        chooseMenuItem("都可以", from: "discovery.time.preference", in: app)
        XCTAssertTrue(picks.firstMatch.waitForExistence(timeout: 5))
        let segments = app.segmentedControls["discovery.time.minutes"]
        segments.buttons["20 分钟"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "可在 20 分钟内看完")).firstMatch.waitForExistence(timeout: 5))
        app.buttons["discovery.time.scopes"].tap()
        XCTAssertTrue(app.buttons["discovery.scope.current"].waitForExistence(timeout: 5))
        app.buttons["discovery.scope.done"].tap()
        XCTAssertTrue(picks.firstMatch.waitForExistence(timeout: 5))
        unifiedTap(app.buttons["discovery.time.refresh"], app: app)
        XCTAssertTrue(app.staticTexts["符合条件的候选数量有限，已重新展示。"].waitForExistence(timeout: 5))
        let timeShot = XCTAttachment(screenshot: app.screenshot()); timeShot.name = "Time Recommendations"; timeShot.lifetime = .keepAlways; add(timeShot)
        picks.firstMatch.tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 20), .completed)
        app.buttons["暂停"].tap(); app.buttons["返回选片"].tap()
        XCTAssertTrue(picks.firstMatch.waitForExistence(timeout: 10))
    }
    @MainActor func testDiscoveryProductionPlayerQueueAndIsolatedStoreProbe() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DISCOVERY_FIXTURE"] == "1" else { throw XCTSkip("Authored discovery production acceptance only") }
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["--glide-discovery-probe"]; app.launch()
        let status = app.staticTexts["discovery.probe.status"]
        let passed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "私人频道与时间选片验证通过"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [passed], timeout: 100), .completed)
        XCTAssertEqual(app.staticTexts["discovery.probe.count"].label, "通过 12 项")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Discovery Production Probe"; shot.lifetime = .keepAlways; add(shot)
    }
    @MainActor func testDiscoveryScopedServerSelectionPagingAndPlayback() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DISCOVERY_SERVER_FIXTURE"] == "1" else { throw XCTSkip("Loopback-only authored server on 8768") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-discovery-fixture", "--glide-discovery-reset", "--glide-jellyfin-fixture", "-controlsDelay", "120"]
        app.launch()
        let timePick = app.buttons["discovery.time.open"]
        XCTAssertTrue(timePick.waitForExistence(timeout: 15))
        if !timePick.isHittable { app.swipeUp() }
        timePick.tap()
        app.buttons["discovery.time.scopes"].tap()
        let fixture = app.buttons["Glide Recovery Fixture"]
        XCTAssertTrue(fixture.waitForExistence(timeout: 15))
        let removes = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "移除“"))
        for _ in 0..<16 { if removes.count == 0 { break }; removes.firstMatch.tap() }
        fixture.tap()
        let movies = app.buttons["选择“Fixture Movies”"]
        XCTAssertTrue(movies.waitForExistence(timeout: 15)); movies.tap()
        app.buttons["discovery.scope.done"].tap()
        let picks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.pick."))
        XCTAssertTrue(picks.firstMatch.waitForExistence(timeout: 20)); XCTAssertEqual(picks.count, 2, "Both forced API pages of the selected movie library must be included")
        XCTAssertTrue(app.staticTexts["Fixture Movies"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Scoped Server Recommendations"; shot.lifetime = .keepAlways; add(shot)
        picks.firstMatch.tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 25), .completed)
        app.buttons["暂停"].tap(); app.buttons["返回选片"].tap()
        XCTAssertTrue(picks.firstMatch.waitForExistence(timeout: 15))
    }
}

final class ZoetUITests: XCTestCase {
    @MainActor func testVideoZoomGeometryContract() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_ZOOM_FIXTURE"] == "1" else { throw XCTSkip("Isolated zoom regression only") }
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["--glide-zoom-probe"]; app.launch()
        XCTAssertTrue(app.staticTexts["验证通过"].waitForExistence(timeout: 20), app.debugDescription)
    }
    @MainActor func testPinchNative4KContinuity() throws { try checkPinchContinuity(engine: "avPlayer") }
    @MainActor func testPinchCompatibility4KContinuity() throws { try checkPinchContinuity(engine: "vlc") }
    @MainActor private func checkPinchContinuity(engine: String) throws {
        guard ProcessInfo.processInfo.environment["GLIDE_ZOOM_FIXTURE"] == "1" else { throw XCTSkip("Authored 4K zoom fixture only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-duo-fixture", "--glide-zoom-4k", "--glide-ui-audit", "-localPlaybackEngine", engine, "-controlsDelay", "120"]
        app.launch()
        let play = app.buttons["duo.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 30), app.debugDescription); play.tap()
        let canvas = app.otherElements["player.canvas"].firstMatch
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 40)
        func context() -> [String: String] {
            Dictionary((canvas.value as? String ?? "").split(separator: ";").compactMap { part in
                let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
                return pair.count == 2 ? (pair[0], pair[1]) : nil
            }, uniquingKeysWith: { _, last in last })
        }
        let before = context()
        XCTAssertEqual(before["opens"], "1"); XCTAssertEqual(before["requested"], "true")
        // Remove transport controls from the two-finger touch path.
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["播放设置"])], timeout: 5), .completed)
        for _ in 0..<3 {
            canvas.pinch(withScale: 2, velocity: 1.5)
            let zoom = Double((canvas.value as? String ?? "").split(separator: " ").dropFirst().first ?? "1") ?? 1
            XCTAssertGreaterThan(zoom, 1.1)
            canvas.pinch(withScale: 0.4, velocity: -1.5)
            XCTAssertTrue((canvas.value as? String ?? "").hasPrefix("缩放 1.0 倍"))
        }
        let after = context()
        for key in ["session", "layer", "opens", "requested"] { XCTAssertEqual(before[key], after[key], key) }
        XCTAssertGreaterThan(Double(after["time"] ?? "0") ?? 0, Double(before["time"] ?? "0") ?? 0)
        XCTAssertFalse(app.staticTexts["player.error"].exists)
        clipShot("4K Pinch Continuity " + engine, app: app)
    }
    @MainActor func testRecommendationWorkIdentity() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DUO_FIXTURE"] == "1" || ProcessInfo.processInfo.environment["GLIDE_DISCOVERY_FIXTURE"] == "1" else { throw XCTSkip("Original recommendation fixture only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-discovery-fixture", "--glide-discovery-reset", "--glide-recommendation-fixture", "-selectedServer", "00000000-0000-0000-0000-000000000000"]
        app.launch()
        let timePick = app.buttons["discovery.time.open"]
        XCTAssertTrue(timePick.waitForExistence(timeout: 20))
        if !timePick.isHittable { app.swipeUp() }
        timePick.tap()
        let picks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery.pick."))
        XCTAssertTrue(picks.firstMatch.waitForExistence(timeout: 20))
        app.swipeUp()
        let combined = picks.allElementsBoundByIndex.map(\.label).joined(separator: "\n")
        for value in ["原创山野物语", "第 2 季", "第 3 集", "重返山脊", "落日海岸", "电影", "2025", "原创蓝色时分"] { XCTAssertTrue(combined.contains(value), combined) }
        clipShot("Recommendation Work Identity", app: app)
    }
    @MainActor private func waitForDuoPose(_ stage: String, app: XCUIApplication, element: XCUIElement) {
        guard ProcessInfo.processInfo.environment["GLIDE_DUO_POSE_ACCEPTANCE"] == "1" else { return }
        let original = element.frame.size
        print("DUO_STAGE_\(stage): change the official simulator pose")
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let current = element.frame.size
            return current.width > 0 && current.height > 0 && (abs(current.width - original.width) > 16 || abs(current.height - original.height) > 16)
        }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 120), .completed)
    }
    @MainActor func testDuoControlsAndEditingDraft() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DUO_FIXTURE"] == "1" else { throw XCTSkip("Isolated original Duo material only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-duo-fixture", "--glide-ui-audit", "-controlsDelay", "120", "-localPlaybackEngine", "avPlayer"]
        app.launch()
        let play = app.buttons["duo.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 30))
        if !app.textFields["library.search"].exists, app.buttons["library.search.open"].exists { app.buttons["library.search.open"].tap() }
        let search = app.textFields["library.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 15)); search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5)); search.typeText("mp4")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "mp4"), object: search)], timeout: 5), .completed)
        XCTAssertEqual(search.value as? String, "mp4")
        search.typeText("\n")
        XCTAssertEqual(search.value as? String, "mp4")
        clipShot("Duo Library Search", app: app)
        play.tap()
        let canvas = app.otherElements["player.canvas"].firstMatch
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 30)
        XCTAssertTrue((canvas.value as? String ?? "").contains("opens=1;"))
        app.buttons["暂停"].tap()
        let speedMenu = app.descendants(matching: .any)["player.quick.speed"].firstMatch
        XCTAssertTrue(speedMenu.waitForExistence(timeout: 5))
        speedMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let faster = app.buttons["1.5×"]
        if !faster.waitForExistence(timeout: 3) { speedMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(faster.waitForExistence(timeout: 5)); faster.tap()
        let audioMenu = app.descendants(matching: .any)["player.quick.audio"].firstMatch
        audioMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let audioItems = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "player.audio.audio-"))
        if !audioItems.firstMatch.waitForExistence(timeout: 5) { audioMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(audioItems.firstMatch.waitForExistence(timeout: 10))
        let audio = audioItems.allElementsBoundByIndex
        XCTAssertGreaterThanOrEqual(audio.count, 2); audio.last!.tap()
        XCTAssertTrue((canvas.value as? String ?? "").contains("rate=1.5;"))
        XCTAssertTrue((canvas.value as? String ?? "").contains("requested=false;"))
        clipShot("Duo Playback Controls", app: app)
        let settingsButton = app.buttons["播放设置"]
        if !settingsButton.waitForExistence(timeout: 5) { canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        settingsButton.tap(); app.buttons["player.clip.create"].tap()
        let name = app.textFields["clip.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 15)); name.tap(); name.typeText("Duo draft")
        waitForDuoPose("DRAFT", app: app, element: name)
        XCTAssertEqual(name.value as? String, "Duo draft")
        clipShot("Duo Clip Draft and Keyboard", app: app)
    }
    @MainActor func testDuoPausedPlaybackPose() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DUO_FIXTURE"] == "1" else { throw XCTSkip("Original Duo material only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-duo-fixture", "--glide-ui-audit", "--glide-duo-continuity", "--glide-duo-paused", "-controlsDelay", "120", "-localPlaybackEngine", "avPlayer"]
        app.launch()
        let canvas = app.otherElements["player.canvas"].firstMatch
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 30)
        let beforePose = canvas.value as? String ?? ""
        XCTAssertTrue(beforePose.contains("requested=false;")); XCTAssertTrue(beforePose.contains("rate=1.5;"))
        waitForDuoPose("PLAYBACK", app: app, element: canvas)
        let afterPose = canvas.value as? String ?? ""
        for key in ["session", "layer", "opens", "rate", "audio", "requested"] {
            let before = beforePose.components(separatedBy: ";").first { $0.hasPrefix(key + "=") }
            let after = afterPose.components(separatedBy: ";").first { $0.hasPrefix(key + "=") }
            XCTAssertNotNil(before); XCTAssertEqual(before, after)
        }
        clipShot("Duo Paused Playback Continuity", app: app)
    }
    @MainActor func testDuoViewportDoesNotCropFittedVideo() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DUO_VIEWPORT_FIXTURE"] == "1" else { throw XCTSkip("Original video on official simulator displays only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        let engine = ProcessInfo.processInfo.environment["GLIDE_DUO_VIEWPORT_ENGINE"] ?? "avPlayer"
        app.launchArguments = ["--glide-duo-fixture", "--glide-ui-audit", "--glide-duo-continuity", "--glide-duo-paused", "-controlsDelay", "120", "-localPlaybackEngine", engine]
        let landscapeVideo = ProcessInfo.processInfo.environment["GLIDE_DUO_VIEWPORT_LANDSCAPE_VIDEO"] == "1"
        if landscapeVideo { app.launchArguments.append("--glide-duo-landscape") }
        app.launchArguments.append("--glide-duo-player-metadata")
        app.launch()
        let canvas = app.otherElements["player.canvas"].firstMatch
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 90)
        func number(_ key: String) -> Double? {
            (canvas.value as? String ?? "").components(separatedBy: ";").first { $0.hasPrefix(key + "=") }.flatMap { Double($0.dropFirst(key.count + 1)) }
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (number("pictureAspect") ?? 0) > 0 && (number("croppedFraction") ?? -1) >= 0
        }, object: canvas)], timeout: 10), .completed)
        XCTAssertLessThan(try XCTUnwrap(number("croppedFraction")), 0.005, "Fit mode must preserve the whole decoded picture, including after safe-area changes. \(canvas.value ?? "")")
        XCTAssertEqual(try XCTUnwrap(number("pictureAspect")), landscapeVideo ? 16.0 / 9.0 : 480.0 / 854.0, accuracy: 0.002)
        XCTAssertLessThan(app.staticTexts["player.queuePosition"].frame.height, 24, "Long episode metadata must stay on one line")
        XCTAssertLessThan(app.staticTexts["player.identity.title"].frame.height, 32)
        XCTAssertTrue(app.buttons["player.rotate"].isHittable)
        XCTAssertTrue(app.buttons["播放设置"].isHittable)
        clipShot("Duo fitted viewport", app: app)
        let initial = canvas.value as? String ?? ""
        for turn in 1...2 {
            let rotate = app.buttons["player.rotate"]
            let previousLabel = rotate.label
            rotate.tap()
            clipShot("Player rotation request \(turn)", app: app)
            // AX reports physical-display coordinates; the rectangle may keep
            // its dimensions while the interface rotates within that display.
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", previousLabel), object: rotate)], timeout: 15), .completed)
            XCTAssertLessThan(try XCTUnwrap(number("croppedFraction")), 0.005)
            XCTAssertEqual(try XCTUnwrap(number("pictureAspect")), landscapeVideo ? 16.0 / 9.0 : 480.0 / 854.0, accuracy: 0.002)
            let value = canvas.value as? String ?? ""
            for key in ["session", "layer", "opens", "rate", "audio", "requested", "time"] {
                let old = initial.components(separatedBy: ";").first { $0.hasPrefix(key + "=") }
                XCTAssertNotNil(old)
                XCTAssertEqual(old, value.components(separatedBy: ";").first { $0.hasPrefix(key + "=") })
            }
            XCTAssertTrue(app.buttons["播放设置"].isHittable)
            clipShot("Duo fitted viewport rotation \(turn)", app: app)
        }
    }
    @MainActor func testDuoFullScreenAndOptionalPanel() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DUO_FULLSCREEN_FIXTURE"] == "1" else { throw XCTSkip("Official expanded Duo with original material only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-duo-fixture", "--glide-ui-audit", "--glide-duo-continuity", "--glide-duo-paused", "-controlsDelay", "8", "-localPlaybackEngine", "avPlayer"]
        app.launch()
        let canvas = app.otherElements["player.canvas"].firstMatch
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 30)
        func field(_ key: String) -> String? {
            (canvas.value as? String ?? "").components(separatedBy: ";").first { $0.hasPrefix(key + "=") }
        }
        func waitValue(_ value: String) {
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", value), object: canvas)], timeout: 15), .completed, app.debugDescription)
        }
        waitValue("wide=true;")
        waitValue("panel=false;")
        let initial = Dictionary(uniqueKeysWithValues: ["session", "layer", "opens", "rate", "audio", "requested", "time"].compactMap { key in field(key).map { (key, $0) } })
        XCTAssertEqual(initial["opens"], "opens=1")
        XCTAssertEqual(initial["requested"], "requested=false")
        XCTAssertEqual(initial["rate"], "rate=1.5")
        XCTAssertEqual(initial["audio"], "audio=audio-1")
        let fullFrame = canvas.frame, window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(fullFrame.width, window.width * 0.94)
        XCTAssertGreaterThan(fullFrame.height, window.height * 0.94)
        XCTAssertFalse(app.buttons["player.layout.fullscreen"].isHittable)
        clipShot("Duo Expanded Default Full Screen", app: app)
        app.buttons["播放设置"].tap()
        let toggle = app.buttons["player.layout.toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8), app.debugDescription)
        toggle.tap()
        let fullscreen = app.buttons["player.layout.fullscreen"]
        XCTAssertTrue(fullscreen.waitForExistence(timeout: 10), app.debugDescription)
        waitValue("panel=true;")
        XCTAssertLessThan(canvas.frame.width * canvas.frame.height, fullFrame.width * fullFrame.height * 0.9)
        clipShot("Duo Optional Control Panel", app: app)
        fullscreen.tap()
        waitValue("panel=false;")
        XCTAssertEqual(canvas.frame.width, fullFrame.width, accuracy: 2)
        XCTAssertEqual(canvas.frame.height, fullFrame.height, accuracy: 2)
        for (key, value) in initial { XCTAssertEqual(field(key), value, "Panel changes must preserve \(key)") }
        app.buttons["player.toggle"].tap()
        waitValue("requested=true;")
        waitValue("controls=false;")
        XCTAssertFalse(app.buttons["player.toggle"].exists)
        clipShot("Duo Expanded Auto Hidden Controls", app: app)
        canvas.tap()
        waitValue("controls=true;")
        XCTAssertTrue(app.buttons["player.toggle"].exists)
        canvas.tap()
        waitValue("controls=false;")
        for key in ["session", "layer", "opens", "rate", "audio"] { XCTAssertEqual(field(key), initial[key]) }
        XCTAssertGreaterThan(Int((field("time") ?? "time=0").dropFirst(5)) ?? 0, 0)
    }
    @MainActor func testDuoPictureInPictureAcrossAnotherApp() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DUO_PIP_FIXTURE"] == "1" else { throw XCTSkip("Original Duo video and system PiP only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-duo-fixture", "--glide-ui-audit", "--glide-duo-continuity", "-controlsDelay", "120", "-localPlaybackEngine", "avPlayer"]
        app.launch()
        let canvas = app.otherElements["player.canvas"].firstMatch
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 30)
        func field(_ key: String) -> String? {
            (canvas.value as? String ?? "").components(separatedBy: ";").first { $0.hasPrefix(key + "=") }
        }
        let pip = app.buttons["player.quick.pip"].firstMatch
        XCTAssertTrue(pip.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertGreaterThanOrEqual(pip.frame.width, 44)
        XCTAssertGreaterThanOrEqual(pip.frame.height, 44)
        if field("pipSupported") == "pipSupported=false" {
            XCTAssertFalse(pip.isEnabled)
            throw XCTSkip("Runtime reports AVPictureInPictureController.isPictureInPictureSupported() = false; requires physical device")
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: pip)], timeout: 20), .completed, app.debugDescription)
        let identity = Dictionary(uniqueKeysWithValues: ["session", "layer", "opens", "rate", "audio"].compactMap { key in field(key).map { (key, $0) } })
        let before = Int((field("time") ?? "time=0").dropFirst(5)) ?? 0
        pip.tap()
        // Leave immediately: AVKit may still be animating the transition.
        let other = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        other.activate()
        XCTAssertTrue(other.wait(for: .runningForeground, timeout: 10))
        let began = Date()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in Date().timeIntervalSince(began) >= 8 }, object: other)], timeout: 12), .completed)
        let background = XCTAttachment(string: other.debugDescription); background.name = "Other app with system PiP"; background.lifetime = .keepAlways; add(background)
        app.activate()
        XCTAssertTrue(canvas.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertEqual(field("requested"), "requested=true")
        XCTAssertEqual(field("pip"), "pip=true", app.debugDescription)
        let after = Int((field("time") ?? "time=0").dropFirst(5)) ?? 0
        XCTAssertGreaterThan(after - before, 8, "Playback must advance while another app is foreground")
        for (key, value) in identity { XCTAssertEqual(field(key), value) }
        pip.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "pip=false;"), object: canvas)], timeout: 10), .completed, app.debugDescription)
        for (key, value) in identity { XCTAssertEqual(field(key), value) }
        clipShot("Duo Return from System Picture in Picture", app: app)
    }
    @MainActor func testGridReflowsAcrossReservedSpaceAndForeground() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_GRID_LAYOUT_FIXTURE"] == "1" else { throw XCTSkip("Authored grid geometry fixture only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-grid-layout-fixture", "--glide-ui-audit"]
        app.launch()
        let cell = app.buttons["grid.qa.cell.0"]
        XCTAssertTrue(cell.waitForExistence(timeout: 20), app.debugDescription)
        cell.tap()
        XCTAssertEqual(cell.value as? String, "已选择")
        let metrics = app.staticTexts["grid.qa.metrics"]
        func values() -> [String: Double] {
            (metrics.value as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Double] } ?? [:]
        }
        func fits() -> Bool {
            let v = values()
            guard let width = v["gridWidth"], let viewport = v["viewportWidth"], viewport > 0, width > 0 else { return false }
            return width <= viewport - 31 && width >= viewport - 33
        }
        func waitForFit(_ stage: String) {
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in fits() }, object: metrics)], timeout: 12), .completed, stage + ": " + String(describing: metrics.value))
            let v = values()
            for index in 0..<8 {
                let card = app.buttons["grid.qa.cell.\(index)"]
                if card.exists && card.isHittable {
                    XCTAssertGreaterThanOrEqual(card.frame.minX, (v["viewportMinX"] ?? 0) + 15, stage)
                    XCTAssertLessThanOrEqual(card.frame.maxX, (v["viewportMaxX"] ?? 0) - 15, stage)
                }
            }
            XCTAssertEqual(cell.value as? String, "已选择", stage)
            clipShot(stage, app: app)
        }
        waitForFit("Grid initial proposal")
        let initial = values()["viewportWidth"] ?? 0
        app.buttons["grid.qa.toggleReserve"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in (values()["viewportWidth"] ?? initial) < initial - 40 }, object: metrics)], timeout: 8), .completed, String(describing: metrics.value))
        XCTAssertLessThan(values()["viewportWidth"] ?? initial, initial - 40)
        waitForFit("Grid after trailing space reservation")
        for index in 1...3 {
            // Switching to a real system app verifies the visible transition;
            // app state can remain foreground on Duo's other display.
            let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
            settings.activate()
            XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 10))
            XCUIDevice.shared.press(.home)
            let icon = XCUIApplication(bundleIdentifier: "com.apple.springboard").icons["Zoet 兼容验证"].firstMatch
            if icon.waitForExistence(timeout: 4), icon.isHittable { icon.tap() }
            else { app.activate() }
            XCTAssertTrue(metrics.waitForExistence(timeout: 15), app.debugDescription)
            waitForFit("Grid foreground \(index)")
        }
        app.buttons["grid.qa.toggleReserve"].tap()
        waitForFit("Grid after full width restoration")
    }
    @MainActor func testDuoSearchPose() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DUO_FIXTURE"] == "1" else { throw XCTSkip("Original Duo material only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-duo-fixture", "--glide-ui-audit"]
        app.launch()
        if !app.textFields["library.search"].exists, app.buttons["library.search.open"].exists { app.buttons["library.search.open"].tap() }
        let search = app.textFields["library.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 30)); search.tap(); search.typeText("mp4\n")
        waitForDuoPose("SEARCH", app: app, element: search)
        XCTAssertEqual(search.value as? String, "mp4")
        XCTAssertTrue(app.staticTexts["videos.heading"].firstMatch.exists)
        clipShot("Duo Search Continuity", app: app)
    }
    @MainActor func testNativeAppearanceAndLibraryNavigation() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_NATIVE_UI_FIXTURE"] == "1" else { throw XCTSkip("Isolated simulator appearance review only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-link-fixture"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["珍藏"].waitForExistence(timeout: 15))
        openLinks(in: app)
        app.navigationBars.buttons.firstMatch.tap()
        if app.buttons["完成"].waitForExistence(timeout: 5) { app.buttons["完成"].tap() }
        revealLibraryAction("pins.open", in: app); app.buttons["pins.open"].tap()
        XCTAssertTrue(app.navigationBars["固定目录"].waitForExistence(timeout: 5))
        app.buttons["完成"].tap()
        openV2Settings(app)
        let appearance = app.descendants(matching: .any)["settings.appearance"].firstMatch
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        for mode in ["深色", "浅色", "跟随系统"] {
            chooseMenuItem(mode, from: "settings.appearance", in: app)
            if app.navigationBars.buttons["设置"].exists { app.navigationBars.buttons["设置"].tap() }
            XCTAssertTrue(appearance.waitForExistence(timeout: 5))
            XCTAssertTrue(appearance.label.contains(mode) || (appearance.value as? String ?? "").contains(mode))
            let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Native Appearance " + mode; shot.lifetime = .keepAlways; add(shot)
        }
        app.buttons["完成"].tap();openV2Offline(app)
        XCTAssertTrue(app.staticTexts["downloads.storage"].waitForExistence(timeout: 5))
        app.tabBars.buttons["片库"].tap()
        XCTAssertTrue(app.buttons["library.more"].waitForExistence(timeout: 5))
    }
    @MainActor func testPhysicalUIWalkthrough() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DEVICE_UI_AUDIT"] == "1" else { throw XCTSkip("Explicit physical-device UI audit only") }
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.songpeng.glide")
        app.launchArguments = ["--glide-ui-audit", "-controlsDelay", "120"]
        app.launch()
        let phase = ProcessInfo.processInfo.environment["GLIDE_DEVICE_UI_AUDIT_PHASE"] ?? "Baseline"
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = phase + "-" + name; shot.lifetime = .keepAlways; add(shot)
        }
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 25))
        capture("01-Library")
        openV2Settings(app)
        XCTAssertTrue(app.descendants(matching: .any)["settings.screen"].firstMatch.waitForExistence(timeout: 8)); capture("02-Settings")
        app.swipeUp(); capture("03-Settings-Footer")
        app.buttons["完成"].tap(); openV2Offline(app); capture("04-Downloads")
        let personalTab = app.tabBars.buttons["珍藏"]
        personalTab.tap();app.descendants(matching: .any)["personal.mode"].firstMatch.buttons["历史"].tap(); capture("05-Continue")
        let recent = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'personal.video.'")).firstMatch
        if recent.waitForExistence(timeout: 8) {
            recent.tap()
            let canvas = app.otherElements["player.canvas"]
            XCTAssertTrue(canvas.waitForExistence(timeout: 15))
            _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: canvas)], timeout: 40)
            capture("06-Player-Portrait")
            if app.buttons["暂停"].exists { pausePlayerAndWait(app) }
            if app.buttons["player.quick.audio"].exists && app.buttons["player.quick.audio"].isEnabled {
                app.buttons["player.quick.audio"].tap(); capture("07-Audio-Menu")
                app.tap()
            }
            if app.buttons["播放设置"].exists {
                app.buttons["播放设置"].tap(); capture("08-Player-Settings")
                if app.buttons["完成"].exists { app.buttons["完成"].tap() }
            }
            if app.buttons["player.rotate"].exists { app.buttons["player.rotate"].tap(); capture("09-Player-Landscape") }
            if app.buttons["返回片库"].exists { app.buttons["返回片库"].tap() }
            XCUIDevice.shared.orientation = .portrait
        }
        app.tabBars.buttons["片库"].tap()
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'catalog.' AND identifier != 'catalog.sort' AND identifier != 'catalog.more' AND identifier != 'catalog.back'")).firstMatch
        if card.waitForExistence(timeout: 12) {
            card.tap(); capture("10-Detail-Top")
            app.swipeUp(); capture("11-Detail-Metadata")
            if app.navigationBars.buttons.firstMatch.exists { app.navigationBars.buttons.firstMatch.tap() }
        }
        if app.buttons["catalog.back"].exists { app.buttons["catalog.back"].tap() }
        else if app.buttons["返回媒体库"].exists { app.buttons["返回媒体库"].tap() }
        capture("12-Library-Root")
        if app.buttons["sources.open"].exists {
            app.buttons["sources.open"].tap(); capture("13-Sources")
            if app.buttons["完成"].exists { app.buttons["完成"].tap() }
        }
        capture("14-End")
    }
    @MainActor private func openTrackMenu(_ menu: XCUIElement, item: XCUIElement) {
        for _ in 0..<3 {
            if item.exists { return }
            menu.tap()
            if item.waitForExistence(timeout: 3) { return }
        }
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Track menu must open after its preceding dismissal")
    }
    @MainActor private func pausePlayerAndWait(_ app: XCUIApplication) {
        for _ in 0..<3 {
            if app.buttons["播放"].exists { break }
            let pause = app.buttons["暂停"]
            XCTAssertTrue(pause.waitForExistence(timeout: 8)); pause.tap()
            if app.buttons["播放"].waitForExistence(timeout: 3) { break }
        }
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 5))
    }
    @MainActor private func configureSubtitleDelay(_ options: [String: Bool]) async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_SUBTITLE_SWITCH_FIXTURE"] == "1" else { throw XCTSkip("Run subtitle-switch fixture on 8793") }
        continueAfterFailure = false
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8793/debug/next-subtitle")!)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(options)
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    }
    @MainActor private func playWithDelayedSubtitle(timeout: Bool = false, pgs: Bool = false, manyPGS: Bool = false) async throws -> XCUIApplication {
        try await configureSubtitleDelay(["timeout": timeout, "pgs": pgs, "manyPGS": manyPGS])
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "--glide-subtitle-reset", "-glideSubtitleSwitchFixture", "YES",
                               "-controlsDelay", "120", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO"]
        app.launch()
        await openProfessionalMovieCatalog(app)
        app.buttons["catalog.demo0"].tap()
        playFixtureFromBeginning(app)
        let canvas = app.otherElements["player.canvas"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: canvas)
        let result = await XCTWaiter.fulfillment(of: [ready], timeout: 7)
        XCTAssertEqual(result, .completed, "Video must start before the default subtitle responds")
        let menu = app.descendants(matching: .any)["player.quick.subtitle"].firstMatch
        if manyPGS {
            XCTAssertTrue(app.staticTexts["player.subtitle.overlay"].waitForExistence(timeout: 5))
        } else {
            XCTAssertFalse(app.staticTexts["player.subtitle.overlay"].exists)
            XCTAssertTrue((menu.value as? String ?? "").contains("正在读取字幕"))
        }
        return app
    }

    @MainActor private func openStreamingPGS() async throws -> XCUIApplication {
        let app = try await playWithDelayedSubtitle(manyPGS: true)
        let quick = app.descendants(matching: .any)["player.quick.subtitle"].firstMatch
        XCTAssertTrue((quick.value as? String ?? "").contains("#13"))
        let fourth = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR (label CONTAINS %@ AND label CONTAINS %@)", "player.subtitle.server.4", "PGS", "#4"
        )).firstMatch
        openTrackMenu(quick, item: fourth)
        fourth.tap()
        XCTAssertTrue((quick.value as? String ?? "").contains("等待服务器"))
        XCTAssertEqual(app.staticTexts["player.subtitle.overlay"].label, "第一路中文字幕")
        let bitmap = app.descendants(matching: .any)["player.subtitle.bitmap"].firstMatch
        XCTAssertTrue(bitmap.waitForExistence(timeout: 10), "Display the closed cue before the server sends the rest")
        let status = quick.value as? String ?? ""
        XCTAssertTrue(status.contains("#4") && status.contains("已接收"), status)
        XCTAssertFalse(app.staticTexts["player.subtitle.overlay"].exists)
        return app
    }

    @MainActor func testJellyfinStreamingPGSShowsBeforeTransferCompletes() async throws {
        let app = try await openStreamingPGS()
        let quick = app.descendants(matching: .any)["player.quick.subtitle"].firstMatch
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate(
            format: "value CONTAINS %@ AND value CONTAINS %@", "PGS", "#4"
        ), object: quick)
        let result = await XCTWaiter.fulfillment(of: [finished], timeout: 22)
        XCTAssertEqual(result, .completed, quick.value as? String ?? "")
        XCTAssertTrue(app.descendants(matching: .any)["player.subtitle.bitmap"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["暂停"].exists)
    }

    @MainActor func testJellyfinSwitchAwayFromStreamingPGS() async throws {
        let app = try await playWithDelayedSubtitle(manyPGS: true)
        let quick = app.descendants(matching: .any)["player.quick.subtitle"].firstMatch
        // Keep the server list open. Waiting for the system's transient menu
        // to settle can otherwise defer the second tap until after download.
        let controls = app.buttons["player.subtitle.controls"]
        openTrackMenu(quick, item: controls)
        controls.tap()
        let server = app.buttons["subtitles.server.open"]
        XCTAssertTrue(server.waitForExistence(timeout: 6)); server.tap()
        let fourth = app.buttons["subtitles.server.4"]
        XCTAssertTrue(fourth.waitForExistence(timeout: 6))
        let start = ContinuousClock.now
        fourth.tap()
        let receiving = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "已接收"), object: fourth)
        let received = await XCTWaiter.fulfillment(of: [receiving], timeout: 10)
        XCTAssertEqual(received, .completed)
        let text = app.buttons["subtitles.server.13"]
        if !text.isHittable { app.swipeUp() }
        text.tap()
        XCTAssertLessThan(start.duration(to: .now), .seconds(17), "Switch before the final bytes arrive")
        app.navigationBars.buttons["字幕控制"].tap(); app.buttons["subtitles.done"].tap()
        let caption = app.staticTexts["player.subtitle.overlay"]
        XCTAssertTrue(caption.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["player.subtitle.bitmap"].firstMatch.exists)
        try await Task.sleep(until: start + .seconds(20), clock: .continuous)
        XCTAssertEqual(caption.label, "第一路中文字幕")
        XCTAssertTrue((quick.value as? String ?? "").contains("#13"))
    }

    @MainActor func testJellyfinSlowPGSUsesChineseTextThenHonorsManualPGS() async throws {
        let app = try await playWithDelayedSubtitle(pgs: true)
        let quick = app.descendants(matching: .any)["player.quick.subtitle"].firstMatch
        XCTAssertTrue((quick.value as? String ?? "").contains("#7"))
        let caption = app.staticTexts["player.subtitle.overlay"]
        XCTAssertTrue(caption.waitForExistence(timeout: 10))
        XCTAssertEqual(caption.label, "第一路中文字幕")
        XCTAssertTrue((quick.value as? String ?? "").contains("#4"))
        try await configureSubtitleDelay(["manualPGS": true])
        let pgs = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR label CONTAINS %@", "player.subtitle.server.7", "PGS"
        )).firstMatch
        openTrackMenu(quick, item: pgs)
        pgs.tap()
        XCTAssertTrue((quick.value as? String ?? "").contains("#7"))
        XCTAssertEqual(caption.label, "第一路中文字幕", "Keep the current subtitle until the selected track has loaded")
        let bitmap = app.descendants(matching: .any)["player.subtitle.bitmap"].firstMatch
        XCTAssertTrue(bitmap.waitForExistence(timeout: 42), "A manually selected embedded track can need more than 25 seconds")
        XCTAssertFalse(caption.exists)
        XCTAssertTrue((quick.value as? String ?? "").contains("PGS"))
        let styled = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR (label CONTAINS %@ AND label CONTAINS %@)", "player.subtitle.server.6", "ASS", "#6"
        )).firstMatch
        openTrackMenu(quick, item: styled)
        styled.tap()
        let rendered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "ASS已渲染"),
                                                  object: app.otherElements["player.canvas"])
        let result = await XCTWaiter.fulfillment(of: [rendered], timeout: 12)
        XCTAssertEqual(result, .completed)
        XCTAssertFalse(bitmap.exists)
        XCTAssertTrue((quick.value as? String ?? "").contains("ASS"))
        XCTAssertTrue(app.buttons["暂停"].exists)
    }

    @MainActor func testJellyfinDetailSubtitleOverridesRememberedOff() async throws {
        let app = try await playWithDelayedSubtitle()
        let quick = app.descendants(matching: .any)["player.quick.subtitle"].firstMatch
        let off = app.buttons["player.subtitle.off"]
        openTrackMenu(quick, item: off)
        off.tap()
        app.buttons["返回片库"].tap()
        let picker = app.buttons["detail.subtitle"]
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        picker.tap()
        let english = app.buttons["English fixture subtitles"]
        XCTAssertTrue(english.waitForExistence(timeout: 6))
        english.tap()
        playFixtureFromBeginning(app)
        let caption = app.staticTexts["player.subtitle.overlay"]
        XCTAssertTrue(caption.waitForExistence(timeout: 12))
        XCTAssertEqual(caption.label, "English fixture subtitles")
        XCTAssertTrue((quick.value as? String ?? "").contains("#5"))
    }

    @MainActor func testJellyfinSlowSubtitleJoinsPlayingVideo() async throws {
        let app = try await playWithDelayedSubtitle()
        let caption = app.staticTexts["player.subtitle.overlay"]
        XCTAssertTrue(caption.waitForExistence(timeout: 14))
        XCTAssertEqual(caption.label, "第一路中文字幕")
        XCTAssertTrue(app.buttons["暂停"].exists)
    }

    @MainActor func testJellyfinSubtitleTimeoutKeepsPlayingAndAllowsRetry() async throws {
        let app = try await playWithDelayedSubtitle(timeout: true)
        let elapsed = app.staticTexts["player.elapsed"]
        let advanced = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= '00:27'"), object: elapsed)
        let result = await XCTWaiter.fulfillment(of: [advanced], timeout: 36)
        XCTAssertEqual(result, .completed, "Video must keep playing past the 25 s subtitle timeout")
        let quick = app.descendants(matching: .any)["player.quick.subtitle"].firstMatch
        // The same menu action can appear as a menu item or a button across runtimes.
        let retry = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR (label CONTAINS %@ AND label CONTAINS %@)", "player.subtitle.server.4", "重试", "#4"
        )).firstMatch
        openTrackMenu(quick, item: retry)
        XCTAssertTrue(retry.label.contains("重试"), retry.label)
        XCTAssertFalse(app.buttons["关闭字幕 ✓"].exists)
        retry.tap()
        let caption = app.staticTexts["player.subtitle.overlay"]
        XCTAssertTrue(caption.waitForExistence(timeout: 6))
        XCTAssertEqual(caption.label, "第一路中文字幕")
        XCTAssertTrue(app.buttons["暂停"].exists)
    }

    @MainActor func testJellyfinClosingPendingSubtitleKeepsItOff() async throws {
        let app = try await playWithDelayedSubtitle()
        let quick = app.descendants(matching: .any)["player.quick.subtitle"].firstMatch
        let off = app.buttons["player.subtitle.off"]
        openTrackMenu(quick, item: off)
        off.tap()
        let elapsed = app.staticTexts["player.elapsed"]
        let advanced = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= '00:12'"), object: elapsed)
        let result = await XCTWaiter.fulfillment(of: [advanced], timeout: 18)
        XCTAssertEqual(result, .completed)
        XCTAssertFalse(app.staticTexts["player.subtitle.overlay"].exists)
    }

    @MainActor func testJellyfinSwitchWhileDefaultSubtitlePending() async throws {
        let app = try await playWithDelayedSubtitle()
        let quick = app.descendants(matching: .any)["player.quick.subtitle"].firstMatch
        let english = app.buttons["player.subtitle.server.5"]
        openTrackMenu(quick, item: english)
        english.tap()
        let caption = app.staticTexts["player.subtitle.overlay"]
        XCTAssertTrue(caption.waitForExistence(timeout: 6))
        let advanced = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= '00:12'"), object: app.staticTexts["player.elapsed"])
        let result = await XCTWaiter.fulfillment(of: [advanced], timeout: 18)
        XCTAssertEqual(result, .completed)
        XCTAssertEqual(caption.label, "English fixture subtitles")
    }

    @MainActor func testJellyfinPGSAndAudioSwitchDuringPlayback() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_SUBTITLE_SWITCH_FIXTURE"] == "1" else { throw XCTSkip("Run original PGS and two-audio fixture on 8793") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "-glideSubtitleSwitchFixture", "YES", "-controlsDelay", "120", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", "zh", "-forcedSubtitlesOnly", "NO"]
        app.launch(); await openProfessionalMovieCatalog(app)
        for _ in 0..<3 {
            if app.buttons["detail.play"].exists { break }
            app.buttons["catalog.demo0"].tap()
            if app.buttons["detail.play"].waitForExistence(timeout: 4) { break }
        }
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 10)); app.buttons["detail.play"].tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: canvas)], timeout: 30), .completed)
        pausePlayerAndWait(app)
        let captions = app.descendants(matching: .any)["player.quick.subtitle"].firstMatch, audio = app.descendants(matching: .any)["player.quick.audio"].firstMatch
        XCTAssertTrue((audio.value as? String ?? "").contains("2 条"))
        openTrackMenu(captions, item: app.buttons["player.subtitle.server.7"]); app.buttons["player.subtitle.server.7"].tap()
        let bitmap = app.descendants(matching: .any)["player.subtitle.bitmap"].firstMatch
        XCTAssertTrue(bitmap.waitForExistence(timeout: 20), "Real SUP data must produce a visible image layer")
        XCTAssertTrue(app.buttons["播放"].exists)
        openTrackMenu(audio, item: app.buttons["player.audio.server.1"])
        XCTAssertTrue(app.buttons["player.audio.server.1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["player.audio.server.2"].exists)
        app.buttons["player.audio.server.2"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: canvas)], timeout: 30), .completed)
        XCTAssertTrue(bitmap.waitForExistence(timeout: 20)); XCTAssertTrue(app.buttons["播放"].exists)
        openTrackMenu(audio, item: app.buttons["player.audio.server.2"]); XCTAssertTrue(app.buttons["player.audio.server.2"].label.contains("✓"))
        app.buttons["player.audio.server.2"].tap()
        let image = XCTAttachment(screenshot: app.screenshot()); image.name = "PGS rendered with alternate audio"; image.lifetime = .keepAlways; add(image)
        openTrackMenu(captions, item: app.buttons["player.subtitle.off"]); app.buttons["player.subtitle.off"].tap()
        XCTAssertFalse(bitmap.exists)
        openTrackMenu(captions, item: app.buttons["player.subtitle.server.5"]); app.buttons["player.subtitle.server.5"].tap()
        let text = app.staticTexts["player.subtitle.overlay"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'English fixture subtitles'"), object: text)], timeout: 15), .completed)
        app.buttons["播放"].tap(); XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 10))
        openTrackMenu(audio, item: app.buttons["player.audio.server.1"]); app.buttons["player.audio.server.1"].tap()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 30))
        XCTAssertEqual(text.label, "English fixture subtitles")
        app.buttons["返回片库"].tap()
    }
    @MainActor func testJellyfinServerSubtitleMenuSwitchOffAndReenable() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_SUBTITLE_SWITCH_FIXTURE"] == "1" else { throw XCTSkip("Run authored subtitle-switch fixture on 8793") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "-glideSubtitleSwitchFixture", "YES", "-controlsDelay", "120", "-glideQAStartPaused", "YES", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", "zh", "-forcedSubtitlesOnly", "NO"]
        app.launch(); await openProfessionalMovieCatalog(app)
        for _ in 0..<3 {
            if app.buttons["detail.play"].exists { break }
            app.buttons["catalog.demo0"].tap()
            if app.buttons["detail.play"].waitForExistence(timeout: 4) { break }
        }
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 10)); app.buttons["detail.play"].tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: canvas)], timeout: 30), .completed)
        pausePlayerAndWait(app)
        let quick = app.descendants(matching: .any)["player.quick.subtitle"].firstMatch
        XCTAssertTrue(quick.waitForExistence(timeout: 8))
        XCTAssertTrue((quick.value as? String ?? "").contains("4 条可选"))
        openTrackMenu(quick, item: app.buttons["player.subtitle.server.4"])
        for index in [4, 5, 6, 7] { XCTAssertTrue(app.buttons["player.subtitle.server.\(index)"].waitForExistence(timeout: 5)) }
        app.buttons["player.subtitle.server.5"].tap()
        let caption = app.staticTexts["player.subtitle.overlay"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'English fixture subtitles'"), object: caption)], timeout: 15), .completed)
        XCTAssertTrue(app.buttons["播放"].exists, "Selecting subtitles preserves pause")
        openTrackMenu(quick, item: app.buttons["player.subtitle.off"]); app.buttons["player.subtitle.off"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: caption)], timeout: 8), .completed)
        openTrackMenu(quick, item: app.buttons["player.subtitle.server.6"]); app.buttons["player.subtitle.server.6"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '第二路中文字幕'"), object: caption)], timeout: 15), .completed)
        openTrackMenu(quick, item: app.buttons["player.subtitle.controls"]); app.buttons["player.subtitle.controls"].tap()
        XCTAssertTrue(app.buttons["subtitles.server.open"].waitForExistence(timeout: 8)); app.buttons["subtitles.server.open"].tap()
        XCTAssertTrue(app.buttons["subtitles.server.7"].waitForExistence(timeout: 8))
        let image = XCTAttachment(screenshot: app.screenshot()); image.name = "Server subtitle variants and formats"; image.lifetime = .keepAlways; add(image)
        app.buttons["subtitles.server.5"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '已选择'"), object: app.buttons["subtitles.server.5"])], timeout: 10), .completed)
        app.navigationBars.buttons["字幕控制"].tap(); app.buttons["subtitles.done"].tap()
        XCTAssertEqual(caption.label, "English fixture subtitles")
        app.buttons["返回片库"].tap()
    }
    @MainActor func testSubtitleStudyProductionProbe() throws {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["--glide-subtitle-study-probe", "-cellularPlayback", "NO"]
        app.launch()
        let status = app.staticTexts["study.probe.status"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '字幕导航验证通过' OR label == '字幕导航验证未完成'"), object: status)], timeout: 210), .completed)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "1.9 production subtitle navigation and loops"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertEqual(status.label, "字幕导航验证通过")
    }
    @MainActor func testSubtitleStudyNavigationStylesAndLoopUI() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-dual-subtitle-fixture", "--glide-dual-subtitle-reset", "-localPlaybackEngine", "avPlayer", "-preferredSubtitleLanguage", "zh", "-forcedSubtitlesOnly", "NO", "-glideQAStartPaused", "YES", "-controlsDelay", "120"]
        app.launch()
        let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.' AND identifier ENDSWITH ':local:paired.mp4'")).firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 20))
        for _ in 0..<3 {
            if app.otherElements["player.canvas"].exists { break }
            video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(forDuration: 0.2)
            if app.otherElements["player.canvas"].waitForExistence(timeout: 4) { break }
        }
        XCTAssertTrue(app.staticTexts["player.subtitle.overlay"].waitForExistence(timeout: 15))
        func controls() {
            app.buttons["player.quick.subtitle"].tap()
            let open = app.buttons["player.subtitle.controls"]
            XCTAssertTrue(open.waitForExistence(timeout: 5)); Thread.sleep(forTimeInterval: 0.6); open.tap()
            XCTAssertTrue(app.collectionViews["subtitles.controls.list"].waitForExistence(timeout: 8))
        }
        func attach(_ name: String) { let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot) }
        controls(); app.buttons["subtitles.transcript.open"].tap()
        let second = app.buttons["subtitles.transcript.cue.4.0"]
        XCTAssertTrue(second.waitForExistence(timeout: 8)); second.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '当前句'"), object: second)], timeout: 10), .completed)
        let search = app.searchFields.firstMatch
        search.tap(); search.typeText("暂停")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["subtitles.transcript.cue.0.0"])], timeout: 5), .completed)
        XCTAssertTrue(second.exists); attach("1.9 transcript search and current line")
        app.navigationBars.buttons["字幕控制"].tap()
        app.buttons["subtitles.appearance.open"].tap()
        let size = app.descendants(matching: .any)["subtitles.appearance.primary.size"].firstMatch
        XCTAssertTrue(size.waitForExistence(timeout: 8))
        let oldSize = size.label
        size.buttons.element(boundBy: 1).tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", oldSize), object: size)], timeout: 5), .completed)
        let newSize = size.label
        XCTAssertTrue(app.descendants(matching: .any)["subtitles.appearance.preview"].exists)
        attach("1.9 live subtitle appearance preview")
        app.navigationBars.buttons["字幕控制"].tap(); app.buttons["subtitles.appearance.open"].tap()
        XCTAssertEqual(size.label, newSize)
        app.swipeUp(); app.buttons["subtitles.appearance.reset"].tap()
        app.navigationBars.buttons["字幕控制"].tap()
        app.buttons["subtitles.loop.open"].tap()
        let markA = app.buttons["loop.markA"]
        XCTAssertTrue(markA.waitForExistence(timeout: 8)); markA.tap()
        app.buttons["快进 5 秒"].tap(); Thread.sleep(forTimeInterval: 1)
        app.buttons["loop.markB"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["loop.status"].waitForExistence(timeout: 8)); attach("1.9 A-B repeat controls")
        app.buttons["loop.clear"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["loop.status"].exists)
        app.navigationBars.buttons["字幕控制"].tap(); app.buttons["subtitles.done"].tap()
        app.buttons["返回片库"].tap()
    }
    @MainActor func testDualSubtitleProductionProbe() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-dual-subtitle-probe", "-cellularPlayback", "NO"]
        app.launch()
        let status = app.staticTexts["dual.probe.status"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '双字幕验证通过' OR label == '双字幕验证未完成'"), object: status)], timeout: 180), .completed)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "1.8 dual subtitle production probe"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertEqual(status.label, "双字幕验证通过")
        XCTAssertTrue(app.staticTexts["player.subtitle.overlay"].exists)
        XCTAssertTrue(app.staticTexts["player.subtitle.secondary.overlay"].exists)
    }
    @MainActor func testDualSubtitleControlsOffsetsAndRestart() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-dual-subtitle-fixture", "--glide-dual-subtitle-reset", "-localPlaybackEngine", "avPlayer", "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO", "-glideQAStartPaused", "YES", "-controlsDelay", "120"]
        func openVideo() {
            app.launch()
            let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.' AND identifier ENDSWITH ':local:paired.mp4'")).firstMatch
            XCTAssertTrue(video.waitForExistence(timeout: 20))
            let canvas = app.otherElements["player.canvas"]
            for _ in 0..<3 {
                if canvas.exists { break }
                video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(forDuration: 0.2)
                if canvas.waitForExistence(timeout: 4) { break }
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: canvas)], timeout: 20), .completed)
        }
        func openControls() {
            for _ in 0..<3 {
                if app.collectionViews["subtitles.controls.list"].exists { return }
                let menu = app.descendants(matching: .any)["player.quick.subtitle"]
                menu.tap()
                let button = app.buttons["player.subtitle.controls"]
                if button.waitForExistence(timeout: 3) {
                    // UIKit reverses this bottom-anchored menu as its content changes.
                    // Existence precedes the end of that positioning animation.
                    Thread.sleep(forTimeInterval: 0.6)
                    button.tap()
                }
                if app.collectionViews["subtitles.controls.list"].waitForExistence(timeout: 5) { return }
            }
            XCTAssertTrue(app.collectionViews["subtitles.controls.list"].exists)
        }
        func reveal(_ element: XCUIElement) {
            let list = app.collectionViews["subtitles.controls.list"]
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: list)], timeout: 5), .completed)
            for _ in 0..<9 {
                let top = max(list.frame.minY, app.buttons["subtitles.done"].frame.maxY) + 8
                let bottom = min(list.frame.maxY - 12, app.frame.maxY - 40)
                let frame = element.exists ? element.frame : .zero
                if element.isHittable, frame.minY >= top, frame.maxY <= bottom { return }
                let upwards = frame.isEmpty || frame.minY >= top
                let from = list.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: upwards ? 0.75 : 0.3))
                let to = list.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: upwards ? 0.35 : 0.7))
                from.press(forDuration: 0.01, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0)
            }
            XCTAssertTrue(element.isHittable)
        }
        openVideo(); openControls()
        let mainMenu = app.buttons["subtitles.primary.candidates"]
        reveal(mainMenu); mainMenu.tap()
        app.buttons["subtitles.primary.sidecar.paired.zh-Hans.srt"].tap()
        let secondMenu = app.buttons["subtitles.secondary.candidates"]
        reveal(secondMenu)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: secondMenu)], timeout: 5), .completed)
        secondMenu.tap(); app.buttons["subtitles.secondary.sidecar.paired.en.vtt"].tap()
        let primaryDelay = app.descendants(matching: .any)["subtitles.primary.delay"].firstMatch
        XCTAssertTrue(primaryDelay.waitForExistence(timeout: 5)); reveal(primaryDelay); app.buttons["subtitles.primary.delay-Increment"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '0.1'"), object: primaryDelay)], timeout: 5), .completed)
        let secondaryDelay = app.descendants(matching: .any)["subtitles.secondary.delay"].firstMatch
        reveal(secondaryDelay); app.buttons["subtitles.secondary.delay-Decrement"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '-0.1'"), object: secondaryDelay)], timeout: 5), .completed)
        let controls = XCTAttachment(screenshot: app.screenshot()); controls.name = "1.8 independent subtitle offsets"; controls.lifetime = .keepAlways; add(controls)
        app.buttons["subtitles.done"].tap()
        let seek = app.descendants(matching: .any)["player.seekBar"].firstMatch
        seek.movePlaybackThumb(to: 0.18, hold: 1)
        let primary = app.staticTexts["player.subtitle.overlay"], secondary = app.staticTexts["player.subtitle.secondary.overlay"]
        XCTAssertTrue(primary.waitForExistence(timeout: 10)); XCTAssertTrue(secondary.exists)
        XCTAssertEqual(primary.label, "你好，世界。"); XCTAssertEqual(secondary.label, "Hello, world.")
        XCTAssertLessThanOrEqual(primary.frame.maxY, secondary.frame.minY)
        XCTAssertLessThan(secondary.frame.maxY, seek.frame.minY - 4, "Subtitles must clear the timeline when controls are visible")
        XCTAssertTrue(app.buttons["播放"].exists)
        let screenshot = app.screenshot(), shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "1.8 rendered bilingual subtitles"; shot.lifetime = .keepAlways; add(shot)
        let request = VNRecognizeTextRequest(); request.recognitionLevel = .accurate; request.recognitionLanguages = ["zh-Hans", "en-US"]
        try VNImageRequestHandler(cgImage: XCTUnwrap(screenshot.image.cgImage), options: [:]).perform([request])
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
        XCTAssertTrue(text.contains("你好") && text.lowercased().contains("hello"), "Both subtitle rows must render readable pixels")
        app.buttons["返回片库"].tap(); app.terminate(); app.launchArguments.removeAll { $0 == "--glide-dual-subtitle-reset" }; openVideo()
        app.descendants(matching: .any)["player.seekBar"].firstMatch.movePlaybackThumb(to: 0.18, hold: 1)
        XCTAssertTrue(primary.waitForExistence(timeout: 10)); XCTAssertTrue(secondary.exists)
        openControls(); reveal(secondaryDelay); XCTAssertTrue(secondaryDelay.label.contains("-0.1"))
        let off = app.buttons["subtitles.secondary.off"]; reveal(off); off.tap(); app.buttons["subtitles.done"].tap()
        XCTAssertTrue(primary.exists); XCTAssertFalse(secondary.exists)
        openControls()
        let importSecond = app.buttons["subtitles.secondary.import"]; reveal(importSecond); importSecond.tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["取消", "Cancel"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10)); cancel.tap()
        XCTAssertTrue(app.collectionViews["subtitles.controls.list"].waitForExistence(timeout: 10))
        app.buttons["subtitles.done"].tap(); app.buttons["返回片库"].tap()
    }

    @MainActor func testEmbyProductionProbe() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_EMBY_FIXTURE"] == "1" else { throw XCTSkip("Run isolated official Emby fixture on 8772") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-emby-probe", "-cellularPlayback", "NO"]
        app.launch()
        let status = app.staticTexts["emby.probe.status"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == 'Emby 验证通过' OR label == 'Emby 验证未完成'"), object: status)], timeout: 180), .completed)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "1.7 official Emby production probe"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertEqual(status.label, "Emby 验证通过")
    }
    @MainActor func testEmbyAddSourceCatalogAndPlaybackUI() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_EMBY_FIXTURE"] == "1" else { throw XCTSkip("Run isolated official Emby fixture on 8772") }
        continueAfterFailure = false
        let app = XCUIApplication(), fixtureName = "1.7 UI Emby " + UUID().uuidString.prefix(6)
        app.launchArguments = ["--glide-link-fixture", "-controlsDelay", "120", "-cellularPlayback", "NO"]
        app.launch()
        func open(_ button: XCUIElement, until target: XCUIElement) {
            for _ in 0..<3 {
                XCTAssertTrue(button.waitForExistence(timeout: 8))
                button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
                if target.waitForExistence(timeout: 4) { return }
            }
            XCTAssertTrue(target.exists)
        }
        open(app.buttons["sources.open"], until: app.buttons["sources.add"])
        let name = app.textFields["名称（可选）"]
        open(app.buttons["sources.add"], until: name)
        app.segmentedControls.buttons["Emby"].tap()
        XCTAssertTrue(app.segmentedControls.buttons["Emby"].isSelected)
        let form = XCTAttachment(screenshot: app.screenshot()); form.name = "1.7 Emby source form"; form.lifetime = .keepAlways; add(form)
        Thread.sleep(forTimeInterval: 0.8)
        func fill(_ field: XCUIElement, _ value: String) {
            for _ in 0..<3 {
                if field.frame.maxY >= app.buttons["sources.connect"].frame.minY - 12 {
                    app.collectionViews.containing(.textField, identifier: "服务器地址").firstMatch.swipeUp()
                }
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).press(forDuration: 0.2)
                if field.value(forKey: "hasKeyboardFocus") as? Bool == true { break }
                Thread.sleep(forTimeInterval: 0.4)
            }
            XCTAssertEqual(field.value(forKey: "hasKeyboardFocus") as? Bool, true)
            field.typeText(value)
        }
        fill(name, String(fixtureName))
        fill(app.textFields["服务器地址"], "http://127.0.0.1:8772/emby")
        fill(app.textFields["用户名"], "glide-fixture\n")
        fill(app.secureTextFields["密码"], "glide170-fixture\n")
        let connected = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'source.' AND label CONTAINS %@", String(fixtureName))).firstMatch
        open(app.buttons["sources.connect"], until: connected)
        let folder = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'folder.' AND label CONTAINS 'Glide Movies'")).firstMatch
        open(app.buttons["完成"], until: folder)
        let movie = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'catalog.' AND label CONTAINS 'Glide 原创电影'")).firstMatch
        open(folder, until: movie)
        open(movie, until: app.buttons["detail.play"])
        XCTAssertTrue(app.buttons["detail.audio"].waitForExistence(timeout: 5))
        let detail = XCTAttachment(screenshot: app.screenshot()); detail.name = "1.7 Emby movie metadata"; detail.lifetime = .keepAlways; add(detail)
        open(app.buttons["detail.play"], until: app.buttons["返回片库"])
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: app.otherElements["player.canvas"])], timeout: 30), .completed)
        if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
        XCTAssertFalse(app.staticTexts["暂时无法播放"].exists)
        let play = XCTAttachment(screenshot: app.screenshot()); play.name = "1.7 Emby native playback"; play.lifetime = .keepAlways; add(play)
        app.buttons["返回片库"].tap()
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 10))
    }
    @MainActor private func openLinks(in app: XCUIApplication) {
        let sources = app.buttons["sources.open"].firstMatch
        if !sources.waitForExistence(timeout: 3) {
            revealLibraryAction("sources.open", in: app)
        }
        XCTAssertTrue(sources.waitForExistence(timeout: 10))
        let links = app.buttons["sources.links"].firstMatch
        for _ in 0..<3 {
            if links.exists { break }
            sources.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
            if links.waitForExistence(timeout: 4) { break }
        }
        XCTAssertTrue(links.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<3 {
            links.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
            if app.buttons["links.add"].waitForExistence(timeout: 4) { return }
        }
        XCTFail("Link library did not open")
    }
    @MainActor private func revealLibraryAction(_ identifier: String, in app: XCUIApplication) {
        for _ in 0..<3 {
            if app.buttons[identifier].exists { return }
            let more = app.descendants(matching: .any)["library.more"].firstMatch
            XCTAssertTrue(more.waitForExistence(timeout: 8))
            more.tap()
            if app.buttons[identifier].waitForExistence(timeout: 3) { return }
        }
        XCTFail("Library action must be available after the preceding sheet dismissal: " + identifier)
    }
    @MainActor private func chooseMenuItem(_ title: String, from identifier: String, in app: XCUIApplication) {
        let trigger = app.descendants(matching: .any)[identifier].firstMatch
        let option = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", title)).firstMatch
        openTrackMenu(trigger, item: option)
        option.tap()
    }
    @MainActor func testLinkSkipProductionProbe() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_LINK_FIXTURE"] == "1" else { throw XCTSkip("Run authored link fixture on 8770") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-link-skip-probe", "-cellularPlayback", "NO"]
        app.launch()
        let status = app.staticTexts["link.probe.status"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '链接与跳过验证通过' OR label == '链接与跳过验证未完成'"), object: status)], timeout: 180), .completed)
        XCTAssertEqual(status.label, "链接与跳过验证通过")
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = "1.6 production probe"; attachment.lifetime = .keepAlways; add(attachment)
        app.terminate()
        app.launchArguments = ["--glide-link-fixture", "-cellularPlayback", "NO"]
        app.launch()
        openLinks(in: app)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'links.video.' AND label CONTAINS '1.6 QA HLS'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5)); row.press(forDuration: 1)
        let edit = app.buttons["编辑链接"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        for _ in 0..<3 {
            if edit.isHittable { edit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2) }
            if app.textFields["links.name"].waitForExistence(timeout: 3) { break }
            if row.isHittable { row.press(forDuration: 1) }
        }
        XCTAssertTrue(app.textFields["links.name"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["links.name"].value as? String, "1.6 QA HLS")
        let editor = XCTAttachment(screenshot: app.screenshot()); editor.name = "1.6 context menu editor"; editor.lifetime = .keepAlways; add(editor)
        app.buttons["取消"].tap()
    }
    @MainActor func testLinkPlaybackSkipMemoryAndCRUD() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_LINK_FIXTURE"] == "1" else { throw XCTSkip("Run authored link fixture on 8770") }
        continueAfterFailure = false
        let app = XCUIApplication(), name = "1.6 UI " + UUID().uuidString.prefix(6)
        app.launchArguments = ["--glide-link-fixture", "-controlsDelay", "120", "-cellularPlayback", "NO"]
        app.launch()
        openLinks(in: app)
        app.buttons["links.add"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
        let address = app.descendants(matching: .any)["links.address"], title = app.textFields["links.name"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.7) // Let the native iPad sheet finish moving before focusing its form.
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2); title.typeText(name)
        address.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2); address.typeText("file:///private/movie.mp4")
        app.buttons["links.save"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
        XCTAssertTrue(app.staticTexts["links.error"].waitForExistence(timeout: 5))
        address.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
        address.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 40) + "http://127.0.0.1:8770/sample.mp4?token=fixture-ui")
        app.buttons["links.save"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'links.video.' AND label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5)); let rowID = row.identifier
        func openVideo() {
            let item = app.buttons[rowID]
            XCTAssertTrue(item.waitForExistence(timeout: 10)); item.tap()
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: app.otherElements["player.canvas"])], timeout: 25), .completed)
            if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
        }
        func openRules() {
            let button = app.buttons["player.skip.settings"]
            for _ in 0..<3 {
                app.buttons["播放设置"].tap()
                if app.collectionViews["player.settings.list"].waitForExistence(timeout: 3) { break }
            }
            let list = app.collectionViews["player.settings.list"]
            for _ in 0..<7 {
                if button.isHittable { break }
                list.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.85)).press(forDuration: 0.01, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.3)), withVelocity: .fast, thenHoldForDuration: 0)
            }
            XCTAssertTrue(button.isHittable)
            for _ in 0..<3 {
                button.press(forDuration: 0.1)
                if app.textFields["skip.intro"].waitForExistence(timeout: 3) { break }
            }
            XCTAssertTrue(app.textFields["skip.intro"].exists)
        }
        openVideo(); openRules()
        let intro = app.textFields["skip.intro"]
        intro.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).press(forDuration: 0.2)
        intro.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10) + "13")
        XCTAssertEqual(intro.value as? String, "13")
        XCTAssertTrue(app.buttons["skip.save"].isEnabled)
        for _ in 0..<3 {
            app.buttons["skip.save"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
            if app.alerts["无法保存规则"].waitForExistence(timeout: 2) { break }
        }
        XCTAssertTrue(app.alerts["无法保存规则"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS '合计需小于视频时长'")).firstMatch.exists)
        for _ in 0..<3 {
            app.alerts.buttons["知道了"].press(forDuration: 0.2)
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.alerts["无法保存规则"])], timeout: 2) == .completed { break }
        }
        XCTAssertFalse(app.alerts["无法保存规则"].exists)
        for _ in 0..<3 {
            intro.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).press(forDuration: 0.2)
            intro.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10) + "4")
            if intro.value as? String == "4" { break }
        }
        XCTAssertEqual(intro.value as? String, "4")
        app.buttons["skip.save"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
        XCTAssertTrue(app.collectionViews["player.settings.list"].waitForExistence(timeout: 5))
        app.buttons["player.settings.done"].tap()
        let seek = app.descendants(matching: .any)["player.seekBar"].firstMatch
        XCTAssertTrue(seek.waitForExistence(timeout: 5)); seek.movePlaybackThumb(to: 0.05, hold: 3)
        let action = app.buttons["player.skip.action"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: action)], timeout: 10), .completed)
        action.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= '00:03' AND label <= '00:05'"), object: app.staticTexts["player.elapsed"])], timeout: 15), .completed)
        XCTAssertTrue(app.buttons["播放"].exists, "Manual skip preserves pause")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "1.6 manual skip preserves pause"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["返回片库"].tap(); app.terminate(); app.launch()
        openLinks(in: app); openVideo(); openRules()
        XCTAssertEqual(app.textFields["skip.intro"].value as? String, "4.0")
        let restored = XCTAttachment(screenshot: app.screenshot()); restored.name = "1.6 skip rule restored"; restored.lifetime = .keepAlways; add(restored)
        let clear = app.buttons["skip.clear"]
        let rules = app.collectionViews.containing(.textField, identifier: "skip.intro").firstMatch
        for _ in 0..<5 {
            if clear.isHittable { break }
            rules.swipeUp()
        }
        XCTAssertTrue(clear.isHittable); clear.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
        XCTAssertTrue(app.buttons["player.settings.done"].waitForExistence(timeout: 5))
        app.buttons["player.settings.done"].tap(); app.buttons["返回片库"].tap()
        app.buttons[rowID].swipeLeft()
        XCTAssertTrue(app.buttons["编辑"].waitForExistence(timeout: 5))
        app.buttons["编辑"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
        XCTAssertTrue(title.waitForExistence(timeout: 5)); Thread.sleep(forTimeInterval: 0.7)
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2); title.typeText(" 已编辑")
        app.buttons["links.save"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已编辑'"), object: app.buttons[rowID])], timeout: 5), .completed)
        let links = XCTAttachment(screenshot: app.screenshot()); links.name = "1.6 saved links"; links.lifetime = .keepAlways; add(links)
        app.buttons[rowID].swipeLeft()
        XCTAssertTrue(app.buttons["删除"].waitForExistence(timeout: 5))
        app.buttons["删除"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons[rowID])], timeout: 5), .completed)
    }
    @MainActor func testManagedSubtitleOffRestartAndReenable() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-subtitle-probe", "-cellularPlayback", "NO"]
        app.launch()
        let status = app.staticTexts["subtitle.probe.status"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '字幕验证通过' OR label == '字幕验证未通过'"), object: status)], timeout: 150), .completed)
        XCTAssertEqual(status.label, "字幕验证通过")
        app.terminate()
        app.launchArguments = ["--glide-subtitle-fixture", "-glideQAStartPaused", "YES", "-controlsDelay", "120", "-localPlaybackEngine", "avPlayer"]
        func open() {
            app.launch()
            let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.' AND identifier ENDSWITH 'import.mp4'")).firstMatch
            XCTAssertTrue(video.waitForExistence(timeout: 20))
            for _ in 0..<3 {
                video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(forDuration: 0.2)
                if app.descendants(matching: .any)["player.quick.subtitle"].waitForExistence(timeout: 4) { break }
            }
            XCTAssertTrue(app.descendants(matching: .any)["player.quick.subtitle"].waitForExistence(timeout: 15))
        }
        func chooseSubtitleMenu(_ item: XCUIElement) {
            for _ in 0..<3 {
                app.descendants(matching: .any)["player.quick.subtitle"].tap()
                if item.waitForExistence(timeout: 3) {
                    Thread.sleep(forTimeInterval: 0.6)
                    item.tap(); return
                }
            }
            XCTAssertTrue(item.exists)
        }
        let overlay = app.staticTexts["player.subtitle.overlay"]
        open(); XCTAssertTrue(overlay.waitForExistence(timeout: 10)); XCTAssertEqual(overlay.label, "手动导入保留副本")
        chooseSubtitleMenu(app.buttons.matching(NSPredicate(format: "label BEGINSWITH '关闭字幕'")).firstMatch)
        app.buttons["返回片库"].tap(); app.terminate(); open()
        XCTAssertFalse(overlay.exists)
        chooseSubtitleMenu(app.buttons["player.subtitle.imported"])
        XCTAssertTrue(overlay.waitForExistence(timeout: 10)); XCTAssertEqual(overlay.label, "手动导入保留副本")
        let screenshot = XCTAttachment(screenshot: app.screenshot()); screenshot.name = "Managed subtitle reenabled after restart"; screenshot.lifetime = .keepAlways; add(screenshot)
        app.buttons["返回片库"].tap()
    }
    @MainActor func testSidecarSelectionDelayOffAndRestart() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-subtitle-fixture", "--glide-subtitle-reset", "-localPlaybackEngine", "avPlayer", "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO", "-glideQAStartPaused", "YES", "-controlsDelay", "120"]
        app.launch()
        func open() {
            let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.' AND identifier ENDSWITH 'multi.mp4'")).firstMatch
            XCTAssertTrue(video.waitForExistence(timeout: 20)); video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
            XCTAssertTrue(app.descendants(matching: .any)["player.quick.subtitle"].waitForExistence(timeout: 15))
            let canvas = app.otherElements["player.canvas"]
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: canvas)], timeout: 15), .completed)
            app.descendants(matching: .any)["player.seekBar"].firstMatch.movePlaybackThumb(to: 0.2, hold: 1)
        }
        func settingsDelay() -> XCUIElement {
            let delay = app.descendants(matching: .any)["player.subtitle.delay"].firstMatch, list = app.collectionViews["player.settings.list"]
            for _ in 0..<3 {
                app.buttons["播放设置"].tap()
                if list.waitForExistence(timeout: 3) { break }
            }
            XCTAssertTrue(list.exists)
            for _ in 0..<8 {
                if delay.isHittable { break }
                list.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.85)).press(forDuration: 0.01, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.3)), withVelocity: .fast, thenHoldForDuration: 0)
            }
            XCTAssertTrue(delay.isHittable)
            return delay
        }
        open()
        XCTAssertFalse(app.staticTexts["player.subtitle.overlay"].exists, "Ambiguous sidecars must await selection")
        app.descendants(matching: .any)["player.quick.subtitle"].tap()
        app.buttons["player.subtitle.sidecar.multi.zh-Hans.srt"].tap()
        let overlay = app.staticTexts["player.subtitle.overlay"]
        XCTAssertTrue(overlay.waitForExistence(timeout: 10)); XCTAssertEqual(overlay.label, "选择简体中文字幕")
        let delay = settingsDelay()
        delay.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(delay.label.contains("0.5"))
        let screenshot = XCTAttachment(screenshot: app.screenshot()); screenshot.name = "Sidecar delay memory"; screenshot.lifetime = .keepAlways; add(screenshot)
        app.buttons["完成"].tap(); app.buttons["返回片库"].tap()
        app.terminate(); app.launchArguments.removeAll { $0 == "--glide-subtitle-reset" }; app.launch(); open()
        XCTAssertTrue(overlay.waitForExistence(timeout: 10)); XCTAssertEqual(overlay.label, "选择简体中文字幕")
        XCTAssertTrue(settingsDelay().label.contains("0.5")); app.buttons["完成"].tap()
        app.descendants(matching: .any)["player.quick.subtitle"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '关闭字幕'")).firstMatch.tap()
        app.buttons["返回片库"].tap(); app.terminate(); app.launch(); open()
        XCTAssertFalse(overlay.exists)
        XCTAssertEqual(app.descendants(matching: .any)["player.quick.subtitle"].value as? String, "关闭")
        app.descendants(matching: .any)["player.quick.subtitle"].tap(); app.buttons["player.subtitle.forget"].tap()
        app.buttons["返回片库"].tap()
    }

    @MainActor func testSidecarRenderedClockOnNativeVLCAndSMB() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_SMB_FIXTURE"] == "1" else { throw XCTSkip("Run authored read-only SMB fixture") }
        continueAfterFailure = false
        let app = XCUIApplication()
        for (fixture, engine, name) in [("--glide-subtitle-fixture", "avPlayer", "Native"), ("--glide-subtitle-fixture", "vlc", "VLC"), ("--glide-subtitle-smb-fixture", "vlc", "SMB")] {
            app.launchArguments = [fixture, "--glide-subtitle-reset", "--glide-smb-seek-probe", "-localPlaybackEngine", engine, "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO", "-glideQAStartPaused", "YES", "-controlsDelay", "120", "-glideSMBFixtureAddress", "127.0.0.1:1445"]
            app.launch()
            let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.' AND identifier ENDSWITH 'auto.mp4'")).firstMatch
            XCTAssertTrue(video.waitForExistence(timeout: 20)); video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
            let overlay = app.staticTexts["player.subtitle.overlay"]
            XCTAssertTrue(overlay.waitForExistence(timeout: 20)); XCTAssertEqual(overlay.label, "自动匹配中文字幕")
            let canvas = app.otherElements["player.canvas"]
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: canvas)], timeout: 20), .completed)
            let seek = app.descendants(matching: .any)["player.seekBar"].firstMatch
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS '/ 00:12'"), object: seek)], timeout: 10), .completed)
            seek.movePlaybackThumb(to: 0.6, hold: 3)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == '暂停拖动字幕时钟'"), object: overlay)], timeout: 15), .completed)
            XCTAssertTrue(app.buttons["播放"].exists, "Seeking keeps the player paused")
            let shot = app.screenshot(), attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "Sidecar rendered clock " + name; attachment.lifetime = .keepAlways; add(attachment)
            let request = VNRecognizeTextRequest(); request.recognitionLevel = .accurate; request.recognitionLanguages = ["zh-Hans", "en-US"]
            try VNImageRequestHandler(cgImage: XCTUnwrap(shot.image.cgImage), options: [:]).perform([request])
            let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
            XCTAssertTrue(text.contains("暂停拖动字幕时钟"), "Actual subtitle pixels must be readable: " + text)
            app.buttons["返回片库"].tap(); app.terminate()
        }
    }
    @MainActor func testSMBChineseSubtitles() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_SMB_FIXTURE"] == "1" else { throw XCTSkip("Run authored SMB fixtures") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-smb-fixture", "-controlsDelay", "60", "-glideQAStartPaused", "YES", "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO"]
        if let host = ProcessInfo.processInfo.environment["GLIDE_SMB_FIXTURE_ADDRESS"] { app.launchArguments += ["-glideSMBFixtureAddress", host] }
        app.launch()
        for (name, expected) in [("12-cjk-ass.mkv", "中文字幕正常显示"), ("13-cjk-ass.mkv", "繁體字幕正常顯示"), ("14-cjk-srt.mkv", "中文字幕正常显示")] {
            let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.' AND identifier ENDSWITH %@", name)).firstMatch
            XCTAssertTrue(video.waitForExistence(timeout: 20))
            for _ in 0..<5 { if video.isHittable { break }; app.swipeUp() }
            let canvas = app.otherElements["player.canvas"]
            for _ in 0..<3 {
                video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
                if canvas.waitForExistence(timeout: 4) { break }
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: canvas)], timeout: 25), .completed)
            if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
            let subtitle = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'player.subtitle.subtitle-'")).firstMatch
            for _ in 0..<3 {
                app.descendants(matching: .any)["player.quick.subtitle"].tap()
                if subtitle.waitForExistence(timeout: 3) { break }
            }
            XCTAssertTrue(subtitle.exists)
            subtitle.tap()
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != '关闭'"), object: app.descendants(matching: .any)["player.quick.subtitle"])], timeout: 5), .completed)
            // Selecting a VLC track while paused needs a decoded frame before inspecting its pixels.
            let seek = app.descendants(matching: .any)["player.seekBar"].firstMatch
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS '/ 00:20'"), object: seek)], timeout: 10), .completed)
            seek.movePlaybackThumb(to: 0.25, hold: 3)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= '00:04' AND label <= '00:06'"), object: app.staticTexts["player.elapsed"])], timeout: 15), .completed)
            XCTAssertTrue(app.buttons["播放"].exists, "Subtitle selection and seek preserve pause")
            let shot = app.screenshot()
            let attachment = XCTAttachment(screenshot: shot); attachment.name = "SMB CJK " + name; attachment.lifetime = .keepAlways; add(attachment)
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate; request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            request.regionOfInterest = CGRect(x: 0.2, y: 0.28, width: 0.6, height: 0.16)
            try VNImageRequestHandler(cgImage: XCTUnwrap(shot.image.cgImage), options: [:]).perform([request])
            // Keep OCR alternatives for similar glyphs such as 幕/墓; missing glyph boxes still cannot match the full cue.
            let text = (request.results ?? []).flatMap { $0.topCandidates(5).map(\.string) }.joined(separator: " ")
            XCTAssertTrue(text.contains(expected), "Actual rendered Chinese subtitle must be readable: " + text)
            app.buttons["返回片库"].tap()
        }
    }
    @MainActor func testSMBSourceBrowseAndPlayback() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_SMB_FIXTURE"] == "1" else { throw XCTSkip("Run the isolated SMB fixtures") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-controlsDelay", "60"]
        app.launch()
        app.buttons["sources.open"].tap(); app.buttons["sources.add"].tap()
        app.segmentedControls.buttons["SMB"].tap()
        let name = app.textFields["名称（可选）"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Glide SMB UI Fixture")
        let address = app.textFields["服务器地址"]
        address.tap(); address.typeText(ProcessInfo.processInfo.environment["GLIDE_SMB_FIXTURE_ADDRESS"] ?? "127.0.0.1:1445")
        app.textFields["sources.smbShare"].tap(); app.textFields["sources.smbShare"].typeText("media")
        app.textFields["用户名"].tap(); app.textFields["用户名"].typeText("glide")
        app.secureTextFields["密码"].tap(); app.secureTextFields["密码"].typeText("glide150-fixture\n")
        let test = app.buttons["sources.testSMB"]
        if !test.isHittable { app.swipeUp() }
        test.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '连接成功'")).firstMatch.waitForExistence(timeout: 20))
        app.buttons["sources.connect"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 20)); app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["directory.play"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.segmentedControls["library.contentView"].exists)
        let browse = XCTAttachment(screenshot: app.screenshot()); browse.name = "SMB portrait media"; browse.lifetime = .keepAlways; add(browse)
        for name in ["1080p.mp4", "11-hd-dual-ass.mkv", "4k-hevc.mp4"] {
            let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.' AND identifier ENDSWITH %@", name)).firstMatch
            for _ in 0..<6 { if video.isHittable { break }; app.swipeUp() }
            XCTAssertTrue(video.isHittable)
            video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
            let canvas = app.otherElements["player.canvas"]
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: canvas)], timeout: 25), .completed)
            app.buttons["暂停"].tap()
            app.descendants(matching: .any)["player.seekBar"].firstMatch.movePlaybackThumb(to: 0.7)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= '00:40' AND label <= '00:44'"), object: app.staticTexts["player.elapsed"])], timeout: 20), .completed)
            XCTAssertTrue(app.buttons["播放"].exists, "Seek preserves pause")
            let player = XCTAttachment(screenshot: app.screenshot()); player.name = "SMB production player " + name; player.lifetime = .keepAlways; add(player)
            app.buttons["返回片库"].tap()
        }
        for _ in 0..<4 { app.swipeDown() }
        let directory = app.buttons.matching(NSPredicate(format: "label CONTAINS '家庭 视频'")).firstMatch
        XCTAssertTrue(directory.waitForExistence(timeout: 10)); directory.tap()
        XCTAssertTrue(app.buttons["directory.back"].waitForExistence(timeout: 10))
        revealLibraryAction("sources.open", in: app)
        app.buttons["sources.open"].tap()
        let fixture = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'source.' AND label CONTAINS 'Glide SMB UI Fixture'")).firstMatch
        XCTAssertTrue(fixture.waitForExistence(timeout: 5)); fixture.swipeLeft()
        app.buttons["移除"].tap(); app.buttons["同时删除此来源的离线影片"].firstMatch.tap()
        app.buttons["完成"].tap()
    }
    /// Requires synthetic samples from Scripts/generate_playback_fixtures.py in the QA sandbox.
    @MainActor func testNativeFormatMatrix() throws {
        try validateNativeFormats(["01-h264-aac.mp4", "02-hevc-aac.mp4", "03-h264-aac.mkv", "04-mpeg4-mp3.avi"])
    }
    @MainActor func testNativeFormatEdgeCases() throws {
        try validateNativeFormats(["05-renamed-mkv.mp4", "06-truncated.mp4", "07-audio-only.mp4", "08-multi-track.mp4"])
    }
    @MainActor private func validateNativeFormats(_ samples: [String]) throws {
        guard ProcessInfo.processInfo.environment["GLIDE_FORMAT_FIXTURES"] == "1" else {
            throw XCTSkip("Install synthetic FormatFixtures in the dedicated QA simulator")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["--glide-format-fixtures", "-localPlaybackEngine", "avPlayer", "-glideQAStartPaused", "YES", "-controlsDelay", "30", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO"]
        var results: [[String: Any]] = []
        for sample in samples {
            app.launch()
            let source = app.buttons["sources.open"]
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'FormatFixtures'"), object: source)], timeout: 20), .completed)
            let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "video.", ":local:" + sample)).firstMatch
            for _ in 0..<5 { if video.isHittable { break }; app.swipeUp() }
            XCTAssertTrue(video.waitForExistence(timeout: 10)); video.tap()
            let canvas = app.otherElements["player.canvas"], failure = app.staticTexts["player.error"]
            let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                canvas.exists && canvas.label.contains("已显示画面") || failure.exists
            }, object: app)
            XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 35), .completed, "Playback must settle: " + sample)
            let displayed = canvas.label.contains("已显示画面")
            if sample == "01-h264-aac.mp4" || sample == "08-multi-track.mp4" { XCTAssertTrue(displayed, sample) }
            if sample == "06-truncated.mp4" || sample == "07-audio-only.mp4" { XCTAssertFalse(displayed, sample) }
            if sample == "07-audio-only.mp4" {
                XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '没有视频轨道'"), object: failure)], timeout: 10), .completed)
            }
            let failureText = failure.exists ? failure.label : ""
            if displayed {
                if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
                app.buttons["播放设置"].tap()
                let settings = app.collectionViews["player.settings.list"]
                for _ in 0..<5 {
                    if app.buttons["player.diagnostic"].isHittable { break }
                    settings.swipeUp()
                }
                app.buttons["player.diagnostic"].tap()
            } else { app.buttons["播放诊断"].firstMatch.tap() }
            let json = app.staticTexts["diagnostic.json"]
            XCTAssertTrue(json.waitForExistence(timeout: 8))
            let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.label.utf8)) as? [String: Any])
            let report = try XCTUnwrap(object["localMedia"] as? [String: Any], "Format inspection completes for " + sample)
            XCTAssertFalse(json.label.contains("file://"))
            XCTAssertFalse(json.label.contains("FormatFixtures"))
            if sample == "05-renamed-mkv.mp4" { XCTAssertEqual(report["container"] as? String, "matroska") }
            if displayed { XCTAssertNotNil(object["firstFrameSeconds"]) }
            results.append(["sample": sample, "displayedFrame": displayed, "error": failureText, "inspection": report, "diagnostic": object])
            let screenshot = XCTAttachment(screenshot: app.screenshot()); screenshot.name = sample; screenshot.lifetime = .keepAlways; add(screenshot)
            app.terminate()
        }
        let data = try JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "Native format matrix"; attachment.lifetime = .keepAlways; add(attachment)
        print("GLIDE_FORMAT_MATRIX=" + String(decoding: data, as: UTF8.self))
    }

    @MainActor func testNativeTrackSelection() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_FORMAT_FIXTURES"] == "1" else { throw XCTSkip("Install FormatFixtures") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["--glide-format-fixtures", "-localPlaybackEngine", "avPlayer", "-glideQAStartPaused", "YES", "-controlsDelay", "30", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO"]
        app.launch()
        let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "video.", ":local:08-multi-track.mp4")).firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 20))
        for _ in 0..<5 { if video.isHittable { break }; app.swipeUp() }
        let canvas = app.otherElements["player.canvas"]
        for _ in 0..<3 {
            video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(forDuration: 0.2)
            if canvas.waitForExistence(timeout: 3) { break }
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS '已显示画面'"), object: canvas)], timeout: 15), .completed)
        if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }; app.buttons["播放设置"].tap()
        let list = app.collectionViews["player.settings.list"]
        let audio = app.buttons["player.audio.audio-1"], subtitle = app.buttons["player.subtitle.subtitle-0"]
        let audioMenu = app.buttons["player.audio.menu"], subtitleMenu = app.buttons["player.subtitle.menu"]
        func reveal(_ element: XCUIElement) {
            for _ in 0..<8 {
                if element.isHittable, list.frame.insetBy(dx: 0, dy: 16).contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) { return }
                list.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.85)).press(forDuration: 0.01, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.3)), withVelocity: .fast, thenHoldForDuration: 0)
            }
            XCTAssertTrue(element.isHittable)
        }
        for _ in 0..<8 { if audioMenu.isHittable { break }; if list.exists { list.swipeUp() } else { app.swipeUp() } }
        XCTAssertTrue(audioMenu.isHittable); reveal(audioMenu); audioMenu.press(forDuration: 0.2)
        XCTAssertTrue(audio.waitForExistence(timeout: 5)); audio.tap()
        reveal(audioMenu); audioMenu.press(forDuration: 0.2)
        XCTAssertTrue(audio.waitForExistence(timeout: 5)); XCTAssertTrue(audio.label.contains("✓"), "Selected native audio is reflected through the generic track ID")
        audio.tap() // Close the native pop-up through its selected item; its backdrop obscures the sheet header on iPad.
        reveal(subtitleMenu); subtitleMenu.press(forDuration: 0.2)
        XCTAssertTrue(subtitle.waitForExistence(timeout: 5)); subtitle.tap()
        reveal(subtitleMenu); subtitleMenu.press(forDuration: 0.2)
        XCTAssertTrue(subtitle.waitForExistence(timeout: 5)); XCTAssertTrue(subtitle.label.contains("✓"))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '关闭字幕'")).firstMatch.tap()
        reveal(subtitleMenu); subtitleMenu.press(forDuration: 0.2)
        XCTAssertTrue(subtitle.waitForExistence(timeout: 5)); XCTAssertFalse(subtitle.label.contains("✓"))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '关闭字幕'")).firstMatch.tap()
        let screenshot = XCTAttachment(screenshot: app.screenshot()); screenshot.name = "Native track selection"; screenshot.lifetime = .keepAlways; add(screenshot)
        for _ in 0..<8 { if app.buttons["视频信息"].isHittable { break }; if list.exists { list.swipeDown() } else { app.swipeDown() } }
        app.buttons["视频信息"].tap()
        XCTAssertTrue(app.collectionViews["player.info.list"].waitForExistence(timeout: 8))
        let container = app.descendants(matching: .any)["player.info.container"].firstMatch
        for _ in 0..<4 { if container.isHittable { break }; app.collectionViews["player.info.list"].swipeUp() }
        XCTAssertTrue(container.isHittable)
        let info = XCTAttachment(screenshot: app.screenshot()); info.name = "Native format information"; info.lifetime = .keepAlways; add(info)
    }

    @MainActor func testLocalImportMountedDirectoryAndRestart() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["--glide-local-fixture", "-controlsDelay", "30", "-localPlaybackEngine", "avPlayer"]
        app.launch()
        func wait(_ element: XCUIElement, _ predicate: String, timeout: Double = 10) {
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate), object: element)], timeout: timeout), .completed)
        }
        func video(_ suffix: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "video.", ":local:" + suffix)).firstMatch
        }
        let sources = app.buttons["sources.open"]
        wait(sources, "value CONTAINS '本地验证目录'", timeout: 20)
        let childVideo = video("子目录/第二片段.mp4")
        XCTAssertFalse(childVideo.exists)
        let photo = XCTAttachment(screenshot: app.screenshot()); photo.name = "1.2 本地目录"; photo.lifetime = .keepAlways; add(photo)
        let folder = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "folder.", "子目录")).firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        let back = app.buttons["directory.back"]
        for _ in 0..<3 {
            folder.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
            if back.waitForExistence(timeout: 3) { break }
        }
        XCTAssertTrue(back.exists, "Enter the child before checking restoration")
        XCTAssertTrue(childVideo.waitForExistence(timeout: 10))
        childVideo.press(forDuration: 1)
        app.buttons["收藏视频"].tap()
        app.terminate(); app.launchArguments.removeAll { $0 == "--glide-local-fixture" }; app.launch()
        XCTAssertTrue(app.buttons["directory.back"].waitForExistence(timeout: 10), "Restart restores the authorized descendant")
        XCTAssertTrue(childVideo.waitForExistence(timeout: 10))
        if UIDevice.current.userInterfaceIdiom == .pad { app.staticTexts["收藏与继续观看"].firstMatch.tap() }
        else { app.tabBars.buttons["珍藏"].tap(); app.descendants(matching: .any)["personal.mode"].firstMatch.buttons["历史"].tap() }
        app.descendants(matching: .any)["personal.mode"].firstMatch.buttons["收藏"].tap()
        let favorite = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "personal.video.", ":local:子目录/第二片段.mp4")).firstMatch
        XCTAssertTrue(favorite.waitForExistence(timeout: 10)); favorite.tap()
        let canvas = app.otherElements["player.canvas"]
        wait(canvas, "label CONTAINS '已显示画面'", timeout: 15)
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 5)); app.buttons["暂停"].tap()
        let seek = app.descendants(matching: .any)["player.seekBar"].firstMatch
        XCTAssertTrue(seek.waitForExistence(timeout: 5))
        seek.movePlaybackThumb(to: 0.8, hold: 3)
        XCTAssertFalse(app.otherElements["player.timelinePreview"].exists, "Releasing the timeline dismisses the preview")
        wait(app.staticTexts["player.elapsed"], "label >= '00:08'")
        app.buttons["返回片库"].tap()
        if UIDevice.current.userInterfaceIdiom == .pad { app.staticTexts["媒体库"].firstMatch.tap() }
        else { app.tabBars.buttons["片库"].tap() }
        sources.tap()
        XCTAssertTrue(app.buttons["sources.importVideos"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sources.mountDirectory"].exists)
        let imported = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", "导入的视频")).firstMatch
        for _ in 0..<12 {
            if imported.exists && imported.isHittable { break }
            let list = app.collectionViews["sources.list"]
            // Keep the stroke in the list gutter, away from source-row context menus.
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.8)).press(forDuration: 0.01,
                thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.3)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        XCTAssertTrue(imported.waitForExistence(timeout: 5))
        imported.tap()
        let duplicate = video("demo0 (2).mp4")
        XCTAssertTrue(duplicate.waitForExistence(timeout: 10), "Duplicate imports keep distinct copies")
        // LazyVGrid only exposes instantiated cards; use the library's complete count.
        XCTAssertTrue(app.staticTexts["0 个目录 · 3 个视频"].exists, "Failed mixed selection publishes no partial files")
        duplicate.press(forDuration: 1); app.buttons["删除导入的视频"].tap(); app.buttons["删除 Zoet 内的副本"].tap()
        wait(duplicate, "exists == false")
        XCTAssertTrue(app.staticTexts["0 个目录 · 2 个视频"].exists)
        app.terminate(); app.launch()
        XCTAssertTrue(video("demo0.mp4").waitForExistence(timeout: 10)); XCTAssertFalse(duplicate.exists)
    }

    @MainActor func testOfflineDownloadIntegrityRetryAndRestart() throws {
        guard let fixtureID = ProcessInfo.processInfo.environment["GLIDE_DOWNLOAD_FIXTURE_ID"] else {
            throw XCTSkip("Run the download fixture with GLIDE_DOWNLOAD_FIXTURE_ID")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-controlsDelay", "30"]
        app.launch()
        func open(_ button: XCUIElement, until element: XCUIElement) {
            for _ in 0..<3 {
                if element.exists { return }
                if button.isHittable { button.press(forDuration: 0.15) }
                if element.waitForExistence(timeout: 4) { return }
            }
            XCTAssertTrue(element.exists)
        }
        if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { open(app.buttons["媒体库"], until: app.buttons["sources.open"]) }
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 8))
        open(app.buttons["sources.open"], until: app.buttons["sources.add"])
        let name = app.textFields["名称（可选）"]
        open(app.buttons["sources.add"], until: name)
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let fixtureName = "Glide Offline Fixture " + String(UUID().uuidString.prefix(6))
        name.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { name.tap() }
        name.typeText(fixtureName)
        let address = app.textFields["服务器地址"]
        address.tap(); address.typeText("http://127.0.0.1:8768/mock/jellyfin")
        app.textFields["用户名"].tap(); app.textFields["用户名"].typeText("demo")
        app.secureTextFields["密码"].tap(); app.secureTextFields["密码"].typeText("demo\n")
        let connect = app.buttons["sources.connect"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true AND hittable == true"), object: connect)], timeout: 5), .completed)
        connect.press(forDuration: 0.1)
        let connected = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", fixtureName)).firstMatch
        if !connected.waitForExistence(timeout: 10), connect.isHittable { connect.press(forDuration: 0.1) }
        XCTAssertTrue(connected.waitForExistence(timeout: 15))
        let done = app.buttons["完成"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: done)], timeout: 5), .completed)
        done.press(forDuration: 0.1)
        let movie = app.buttons["catalog." + fixtureID]
        XCTAssertTrue(app.buttons["folder.fixture-movies"].waitForExistence(timeout: 10))
        open(app.buttons["folder.fixture-movies"], until: movie)
        open(movie, until: app.buttons["detail.play"])
        let download = app.buttons["detail.download"]
        for _ in 0..<5 { if download.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(download.isHittable); download.press(forDuration: 0.15)
        XCTAssertTrue(app.buttons["加入下载队列"].firstMatch.waitForExistence(timeout: 5)); app.buttons["加入下载队列"].firstMatch.tap()
        let state = app.staticTexts["download.state." + fixtureID]
        open(app.buttons["离线下载"], until: state)
        // First fixture response is truncated; integrity validation must reject it.
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "下载失败"), object: state)], timeout: 20), .completed)
        XCTAssertTrue(app.staticTexts["文件大小不完整，请重试下载。"].exists)
        let offline = app.buttons["offline.play." + fixtureID]
        open(app.buttons["download.resume." + fixtureID], until: offline)
        XCTAssertTrue(offline.waitForExistence(timeout: 30), "The complete MP4 must pass validation and become available offline")
        XCTAssertEqual(state.label, "已完成")
        XCTAssertFalse(app.staticTexts["正在重新下载。"].exists)
        XCTAssertEqual(fixtureMetric("/mock/jellyfin/Items/" + fixtureID + "/Download"), 2)
        // Reopening the downloads page must not misclassify a finished transfer.
        open(app.navigationBars.buttons.element(boundBy: 0), until: app.buttons["detail.play"])
        open(app.buttons["离线下载"], until: offline)
        XCTAssertTrue(offline.waitForExistence(timeout: 10)); XCTAssertEqual(state.label, "已完成")
        app.terminate(); app.launch()
        openV2Offline(app)
        XCTAssertTrue(offline.waitForExistence(timeout: 10)); XCTAssertEqual(state.label, "已完成")
        let streamPath = "/mock/jellyfin/Videos/" + fixtureID + "/stream"
        let streamsBefore = fixtureMetric(streamPath)
        let canvas = app.otherElements["player.canvas"]
        open(offline, until: canvas)
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 15), .completed)
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 5)); app.buttons["暂停"].tap()
        XCTAssertEqual(fixtureMetric(streamPath), streamsBefore, "Offline playback must not request the remote video stream")
        XCTAssertEqual(fixtureMetric("/mock/jellyfin/Items/" + fixtureID + "/Download"), 2, "Restart must reuse the local file")
        app.buttons["返回片库"].tap()
        app.tabBars.buttons["片库"].tap()
        app.buttons["媒体库"].tap()
        app.buttons["sources.open"].tap()
        let fixture = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", fixtureName)).firstMatch
        XCTAssertTrue(fixture.waitForExistence(timeout: 5)); fixture.swipeLeft()
        app.buttons["移除"].tap(); app.buttons["移除来源，保留已下载影片"].firstMatch.tap(); app.buttons["完成"].tap()
        openV2Offline(app)
        XCTAssertTrue(offline.waitForExistence(timeout: 10), "Removing a source may retain completed local files")
        let afterRemove = fixtureMetric(streamPath)
        open(offline, until: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 15), .completed)
        XCTAssertEqual(fixtureMetric(streamPath), afterRemove)
        app.buttons["返回片库"].tap()
        offline.swipeLeft(); app.buttons["删除"].firstMatch.tap()
        XCTAssertFalse(offline.exists)
    }

    @MainActor func testJellyfinBatchMoveDeleteAndRestoreFromOriginalGrid() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["--glide-file-management-fixture"]
        app.launch()
        let begin = app.buttons["rotation.inline.begin"]
        XCTAssertTrue(begin.waitForExistence(timeout: 30), app.debugDescription)
        begin.tap()
        func choose(_ name: String) {
            let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "video.", name)).firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            let limit = app.buttons["rotation.inline.selectAll"].frame.minY - 35
            for _ in 0..<5 where card.frame.midY > limit {
                let scroll = app.scrollViews.containing(.button, identifier: card.identifier).firstMatch
                let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
                let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
            card.tap()
            let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "已选择"), object: card)
            XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed, app.debugDescription)
        }
        choose("move-a"); choose("move-b")
        workspaceShot("File Management 01 Original Grid Selection", app)
        app.buttons["files.move"].tap()
        XCTAssertTrue(app.buttons["files.destination"].waitForExistence(timeout: 15))
        let rootFolder = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "files.folder.", "Original File QA")).firstMatch
        workspaceOpen(app.buttons["files.destination"], until: rootFolder)
        for name in ["Original File QA", "media", "destination"] {
            let folder = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "files.folder.", name)).firstMatch
            if folder.waitForExistence(timeout: 5) { folder.tap() }
        }
        app.buttons["files.chooseDestination"].tap()
        workspaceShot("File Management 02 Move Confirmation", app)
        let confirm = app.buttons["files.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10)); XCTAssertTrue(confirm.isEnabled); confirm.tap()
        app.buttons["在服务器移动"].tap()
        let restore = app.buttons["files.restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 20), app.debugDescription)
        workspaceShot("File Management 03 Completed Move", app)
        restore.tap(); app.buttons["在服务器还原"].tap()
        XCTAssertTrue(app.staticTexts["还原到原目录"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(begin.waitForExistence(timeout: 15)); begin.tap()
        choose("trash-a"); choose("trash-b")
        app.buttons["files.trash"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 10)); confirm.tap()
        workspaceShot("File Management 04 Delete Confirmation", app)
        app.buttons["删除到服务器回收目录"].tap()
        XCTAssertTrue(restore.waitForExistence(timeout: 20)); restore.tap()
        app.buttons["在服务器还原"].tap()
        XCTAssertTrue(app.staticTexts["还原到原目录"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(begin.waitForExistence(timeout: 15))
    }

    @MainActor func testFileSizeSortCoversWholeJellyfinFolder() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["--glide-file-size-fixture", "--glide-ui-audit"]
        app.launch()
        let menu = app.buttons["library.sort"]
        XCTAssertTrue(menu.waitForExistence(timeout: 35), app.debugDescription)
        func sort(_ title: String) {
            menu.press(forDuration: 0.15)
            let picker = app.buttons["视频排序"]
            if picker.waitForExistence(timeout: 2), picker.isHittable { picker.tap() }
            let option = app.buttons[title]
            XCTAssertTrue(option.waitForExistence(timeout: 5), app.debugDescription)
            option.press(forDuration: 0.15)
        }
        func card(_ name: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@ AND label CONTAINS %@","video.",name)).firstMatch
        }
        sort("文件大小：从大到小")
        let largest = card("size204")
        XCTAssertTrue(largest.waitForExistence(timeout: 35), app.debugDescription)
        XCTAssertTrue(largest.isHittable)
        XCTAssertFalse(largest.label.contains("大小未知"))
        app.buttons["rotation.inline.begin"].tap()
        XCTAssertTrue(app.buttons["rotation.inline.selectAll"].label.contains("205"), app.debugDescription)
        workspaceShot("File Size 01 All Pages Descending", app)
        app.buttons["rotation.inline.cancel"].tap()
        sort("文件大小：从小到大")
        let smallest = card("size000")
        XCTAssertTrue(smallest.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(smallest.isHittable)
        XCTAssertFalse(smallest.label.contains("大小未知"))
        workspaceShot("File Size 02 Ascending", app)
    }

    @MainActor func testJellyfinFeedSwipeConsumesPreparedStartupBytes() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["--glide-feed-warmup-ui", "-controlsDelay", "30", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO"]
        app.launch()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 20), .completed)
        let elapsed = app.staticTexts["player.elapsed"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= %@", "00:04"), object: elapsed)], timeout: 12), .completed)
        if app.buttons["播放设置"].isHittable { canvas.tap() }
        canvas.swipeUp()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "direct"), object: canvas)], timeout: 8), .completed)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 12), .completed)
        if !app.buttons["暂停"].isHittable { canvas.tap() }
        app.buttons["暂停"].tap()
        app.buttons["播放设置"].tap(); app.buttons["player.diagnostic"].tap()
        XCTAssertTrue(app.buttons["diagnostic.share"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "warmup_startup_bytes")).firstMatch.exists)
        app.buttons["完成"].tap()
        if app.buttons["播放设置"].isHittable { canvas.tap() }
        canvas.swipeDown()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "cold"), object: canvas)], timeout: 8), .completed)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 15), .completed)
    }

    @MainActor func testPreparedLocalNextItem() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-controlsDelay", "30", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO"]
        app.launch()
        if !app.buttons["demo.play"].exists {
            if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
            app.buttons["sources.open"].tap(); app.buttons["离线演示片库"].tap()
        }
        app.segmentedControls.buttons["顺序播放"].tap(); app.buttons["demo.play"].tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        let elapsed = app.staticTexts["player.elapsed"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= %@", "00:03"), object: elapsed)], timeout: 10), .completed)
        app.buttons["下一个视频"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 15), .completed)
        app.buttons["暂停"].tap()
        app.buttons["播放设置"].tap(); app.buttons["player.diagnostic"].tap()
        XCTAssertTrue(app.buttons["diagnostic.share"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "warmup_hit")).firstMatch.exists, "A completed local asset preparation is reused by the next item")
        app.buttons["完成"].tap(); app.buttons["返回片库"].tap()
    }

    @MainActor func testRapidReopenKeepsNativePlaybackResponsive() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-controlsDelay", "30"]
        app.launch()
        if !app.buttons["demo.play"].exists {
            if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
            app.buttons["sources.open"].tap()
            app.buttons["离线演示片库"].tap()
        }
        app.segmentedControls.buttons["顺序播放"].tap()
        let play = app.buttons["demo.play"]
        let canvas = app.otherElements["player.canvas"]
        for attempt in 0..<3 {
            XCTAssertTrue(play.waitForExistence(timeout: 10))
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true AND hittable == true"), object: play)], timeout: 10), .completed)
            play.tap()
            XCTAssertTrue(canvas.waitForExistence(timeout: 10))
            // Exit during startup; an old session release must not affect the next player.
            let close = app.buttons["返回片库"]
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: close)], timeout: 5), .completed)
            close.press(forDuration: 0.1)
            let dismissed = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: canvas)], timeout: 5)
            if dismissed != .completed {
                let screenshot = XCTAttachment(screenshot: app.screenshot())
                screenshot.lifetime = .keepAlways; add(screenshot)
                let hierarchy = XCTAttachment(string: app.debugDescription)
                hierarchy.lifetime = .keepAlways; add(hierarchy)
            }
            XCTAssertEqual(dismissed, .completed, "Return must work on attempt \(attempt + 1)")
        }
        play.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 15), .completed)
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 5))
        app.buttons["暂停"].tap()
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 3))
        app.buttons["播放"].tap()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 5))
        app.buttons["返回片库"].tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
    }

    @MainActor func testIdleAutoHideThenTapShowsControls() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Accessibility snapshots can arrive >2 seconds after a tap. Keep the
        // controls visible long enough to observe one wake-up after auto-hide.
        app.launchArguments += ["-controlsDelay", "6"]
        app.launch()
        if !app.buttons["demo.play"].exists {
            if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
            app.buttons["sources.open"].tap()
            app.buttons["离线演示片库"].tap()
        }
        let play = app.buttons["video.demo-0"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: play)], timeout: 10), .completed)
        play.tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 15))
        let settings = app.buttons["播放设置"]
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false OR hittable == false"), object: settings)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 12), .completed,
                       "Controls should auto-hide without user interaction")
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: settings)], timeout: 3), .completed,
                      "One short tap after automatic hiding must bring controls back")
    }

    @MainActor func testPlayingSwipeThenTapShowsControls() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-controlsDelay", "8"]
        app.launch()
        if !app.buttons["demo.play"].exists {
            if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
            app.buttons["sources.open"].tap()
            app.buttons["离线演示片库"].tap()
        }
        XCTAssertTrue(app.buttons["demo.play"].waitForExistence(timeout: 10))
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: app.buttons["demo.play"])
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed)
        app.buttons["video.demo-0"].tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["播放设置"].waitForExistence(timeout: 5))
        canvas.swipeRight(velocity: .slow)
        canvas.swipeLeft(velocity: .slow)
        let settings = app.buttons["播放设置"]
        if settings.exists { canvas.tap() }
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: settings)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed)
        canvas.tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 2), "A tap after horizontal scrubbing must show controls while video is playing")
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        let slightMove = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.54, dy: 0.45))
        start.press(forDuration: 0.1, thenDragTo: slightMove)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: settings)], timeout: 3), .completed,
                       "A short touch with slight finger movement must not be swallowed by the pan recognizer")
        canvas.tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 2))
    }

    @MainActor func testTapControlsAndHoldToSeek() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-controlsDelay", "8", "-seekInterval", "5"]
        app.launch()
        if !app.buttons["demo.play"].exists {
            if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
            app.buttons["sources.open"].tap()
            app.buttons["离线演示片库"].tap()
        }
        XCTAssertTrue(app.buttons["demo.play"].waitForExistence(timeout: 10))
        app.buttons["video.demo-0"].tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 15))
        app.buttons["暂停"].tap()
        let elapsed = app.staticTexts["player.elapsed"]
        let before = elapsed.label
        let seconds: (String) -> Int = { label in
            label.split(separator: ":").reduce(0) { $0 * 60 + (Int($1) ?? 0) }
        }

        canvas.tap()
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["播放设置"])
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 3), .completed)
        canvas.tap()
        XCTAssertTrue(app.buttons["播放设置"].waitForExistence(timeout: 3))
        XCTAssertEqual(elapsed.label, before, "A short tap must only toggle controls")

        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.45)).press(forDuration: 0.7)
        let forward = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: elapsed)
        XCTAssertEqual(XCTWaiter.wait(for: [forward], timeout: 5), .completed)
        let advanced = seconds(elapsed.label)
        XCTAssertGreaterThanOrEqual(advanced, seconds(before) + 4)

        let forwardTime = elapsed.label
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45)).press(forDuration: 0.7)
        let backward = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", forwardTime), object: elapsed)
        XCTAssertEqual(XCTWaiter.wait(for: [backward], timeout: 5), .completed)
        XCTAssertLessThanOrEqual(seconds(elapsed.label), seconds(before) + 1)
    }

    @MainActor func testSwipeZoomLockAndReturn() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-controlsDelay", "8"]
        app.launch()
        if !app.buttons["demo.play"].exists {
            if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
            app.buttons["sources.open"].tap()
            app.buttons["离线演示片库"].tap()
        }
        XCTAssertTrue(app.buttons["demo.play"].waitForExistence(timeout: 10))
        app.segmentedControls.buttons["顺序播放"].tap()
        app.buttons["demo.play"].tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 15))
        let firstFrame = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [firstFrame], timeout: 15), .completed)
        let seekBar = app.descendants(matching: .any)["player.seekBar"]
        if !seekBar.exists { canvas.tap() }
        XCTAssertTrue(seekBar.waitForExistence(timeout: 5))
        XCTAssertTrue(seekBar.isHittable)
        if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
        // Keep the swipe start above the overlaid timeline and transport controls.
        let swipeStart = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        let swipeEnd = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        swipeStart.press(forDuration: 0.05, thenDragTo: swipeEnd)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "落日海岸"), object: canvas)], timeout: 5), .completed)
        if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
        canvas.swipeRight(velocity: .slow)
        if !app.buttons["播放设置"].exists { canvas.tap() }
        app.buttons["播放设置"].tap()
        let settings = app.collectionViews["player.settings.list"]
        let speedMenu = app.buttons["player.speed.menu"]
        for _ in 0..<4 { if speedMenu.isHittable { break }; settings.swipeUp() }
        XCTAssertTrue(speedMenu.waitForExistence(timeout: 5))
        XCTAssertTrue(speedMenu.label.contains("1×"), "Right swipe must preserve playback rate")
        app.buttons["player.settings.done"].tap()
        canvas.swipeLeft(velocity: .slow)
        if !app.buttons["播放设置"].exists { canvas.tap() }
        app.buttons["播放设置"].tap()
        for _ in 0..<4 { if speedMenu.isHittable { break }; settings.swipeUp() }
        XCTAssertTrue(speedMenu.waitForExistence(timeout: 5))
        XCTAssertTrue(speedMenu.label.contains("1×"), "Left swipe must preserve playback rate")
        app.buttons["player.settings.done"].tap()
        if !app.buttons["返回片库"].exists { canvas.tap() }
        if app.buttons["暂停"].waitForExistence(timeout: 5) { app.buttons["暂停"].tap() }
        // Pinch the unobstructed video surface, not the overlaid transport buttons.
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["播放设置"])], timeout: 3), .completed)
        canvas.pinch(withScale: 2, velocity: 1)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", "缩放 1.0 倍"), object: canvas)], timeout: 3), .completed)
        XCTAssertNotNil(canvas.value as? String)
        let zoomedVideo = canvas.label
        canvas.swipeUp(velocity: .slow)
        canvas.swipeLeft(velocity: .slow)
        XCTAssertEqual(canvas.label, zoomedVideo, "Dragging zoomed content must not change the current video")
        // Show controls if auto-hide occurred during the pinch.
        if !app.buttons["锁定触控"].exists { canvas.tap() }
        app.buttons["锁定触控"].tap()
        canvas.swipeUp(velocity: .slow)
        if !app.buttons["解锁触控"].exists { canvas.tap() }
        XCTAssertTrue(app.buttons["解锁触控"].waitForExistence(timeout: 3))
        app.buttons["解锁触控"].tap()
        XCTAssertTrue(app.staticTexts["2 / 3"].exists)
        app.buttons["返回片库"].tap()
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 3))
    }

    @MainActor func testVideoInfoShowsOriginalPathAndNativeBuffering() async throws {
        guard (try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8768/debug/metrics")!)) != nil else {
            throw XCTSkip("Run Scripts/fixture_server.py to test source file paths")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        let transportMenu = ProcessInfo.processInfo.environment["GLIDE_TRANSPORT_MENU_FIXTURE"] == "1"
        if transportMenu {
            app.launchArguments += ["--glide-jellyfin-fixture", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO"]
        }
        app.launchArguments += ["-controlsDelay", "60"]
        app.launch()
        if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 10))
        app.buttons["sources.open"].tap()
        let existing = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@ AND (label CONTAINS %@ OR label CONTAINS %@)", "source.", "127.0.0.1:8768", "Glide Recovery Fixture", "Glide Buffer Fixture")).firstMatch
        if existing.exists {
            for _ in 0..<8 { if existing.isHittable { break }; app.collectionViews.firstMatch.swipeUp() }
            XCTAssertTrue(existing.isHittable); existing.tap()
        } else {
            app.buttons["sources.add"].tap()
            let name = app.textFields["名称（可选）"]
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            name.tap(); name.typeText("Glide Buffer Fixture")
            app.textFields["服务器地址"].tap(); app.textFields["服务器地址"].typeText("http://127.0.0.1:8768/mock/jellyfin")
            app.textFields["用户名"].tap(); app.textFields["用户名"].typeText("demo")
            app.secureTextFields["密码"].tap(); app.secureTextFields["密码"].typeText("demo\n")
            app.buttons["sources.connect"].tap()
            XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 15)); app.buttons["完成"].tap()
        }
        let movies = app.buttons["folder.fixture-movies"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: movies)
        if await XCTWaiter.fulfillment(of: [ready], timeout: 5) != .completed, app.buttons["完成"].isHittable { app.buttons["完成"].tap() }
        XCTAssertTrue(movies.waitForExistence(timeout: 10)); movies.tap()
        let movie = app.buttons["catalog.demo0"]
        XCTAssertTrue(movie.waitForExistence(timeout: 10)); movie.tap()
        playFixtureFromBeginning(app)
        let canvas = app.otherElements["player.canvas"]
        let firstFrame = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)
        let frameResult = await XCTWaiter.fulfillment(of: [firstFrame], timeout: 20)
        XCTAssertEqual(frameResult, .completed)
        if app.buttons["暂停"].isHittable { app.buttons["暂停"].tap() }
        app.buttons["播放设置"].tap()
        let info = app.buttons["视频信息"]
        XCTAssertTrue(app.buttons["player.transport.original"].waitForExistence(timeout: 5))
        if transportMenu {
            let trial = app.buttons["player.transport.original"]
            XCTAssertTrue(trial.isEnabled, "DirectStream=false must not hide or disable a user-requested trial")
            trial.tap()
            XCTAssertTrue(app.buttons["播放设置"].waitForExistence(timeout: 10)); app.buttons["播放设置"].tap()
            let retry = app.buttons["player.transport.original"]
            let retryReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true AND label CONTAINS %@", "重试原画兼容"), object: retry)
            let retryResult = await XCTWaiter.fulfillment(of: [retryReady], timeout: 15)
            XCTAssertEqual(retryResult, .completed)
            let failed = XCTAttachment(screenshot: app.screenshot()); failed.name = "Manual retry remains after negotiation failure"; failed.lifetime = .keepAlways; add(failed)
            retry.tap()
            XCTAssertTrue(app.buttons["播放设置"].waitForExistence(timeout: 10)); app.buttons["播放设置"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["player.transport.active"].firstMatch.waitForExistence(timeout: 20), "Confirmed video-copy stream must show active status")
        }
        XCTAssertTrue(info.waitForExistence(timeout: 5))
        let infoReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: info)
        let infoReadyResult = await XCTWaiter.fulfillment(of: [infoReady], timeout: 5)
        XCTAssertEqual(infoReadyResult, .completed)
        info.tap()
        let infoList = app.descendants(matching: .any)["player.info.list"].firstMatch
        XCTAssertTrue(infoList.waitForExistence(timeout: 10))
        let bufferedAhead = app.descendants(matching: .any)["player.info.bufferedAhead"].firstMatch
        for _ in 0..<6 { if bufferedAhead.exists { break }; infoList.swipeUp() }
        XCTAssertTrue(bufferedAhead.exists)
        let path = app.staticTexts["player.info.path"]
        for _ in 0..<6 { if path.exists { break }; infoList.swipeUp() }
        XCTAssertTrue(path.waitForExistence(timeout: 8))
        XCTAssertEqual(path.label, "/fixture/家庭视频/demo0.mp4", "Show the chosen source file, never the authenticated streaming URL")
        let copy = app.buttons["player.info.copyPath"]
        for _ in 0..<4 { if copy.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(copy.isHittable); copy.tap()
        XCTAssertEqual(copy.label, "已复制")
        app.buttons["完成"].tap()
        app.buttons["播放设置"].tap(); app.buttons["player.diagnostic"].tap()
        let json = app.staticTexts["diagnostic.json"]
        XCTAssertTrue(json.waitForExistence(timeout: 8))
        let data = try XCTUnwrap(json.label.data(using: .utf8))
        let diagnostic = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(diagnostic["schema"] as? Int, 9)
        XCTAssertEqual(diagnostic["forwardBufferTargetSeconds"] as? Double, 30)
        XCTAssertNotNil(diagnostic["bufferedAheadSeconds"])
        XCTAssertFalse(json.label.contains("/fixture/"), "Exported playback diagnostics must omit file paths")
        if transportMenu {
            XCTAssertEqual(diagnostic["originalTransportAttempts"] as? Int, 2)
            XCTAssertEqual(diagnostic["originalTransportOutcome"] as? String, "active")
            XCTAssertEqual(diagnostic["directStreamFlag"] as? Bool, false)
            let attachment = XCTAttachment(string: json.label)
            attachment.name = "Manual retry survives failure and accepts confirmed copy with false flag"; attachment.lifetime = .keepAlways; add(attachment)
        }
    }

    @MainActor func testCombinedTimelineSeekAndBuffer() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-controlsDelay", "30", "-localPlaybackEngine", "avPlayer"]
        app.launch()
        if !app.buttons["demo.play"].exists {
            if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
            app.buttons["sources.open"].tap()
            app.buttons["离线演示片库"].tap()
        }
        XCTAssertTrue(app.buttons["demo.play"].waitForExistence(timeout: 10))
        app.buttons["demo.play"].tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 15))
        let seekBar = app.descendants(matching: .any)["player.seekBar"]
        if !seekBar.exists { canvas.tap() }
        XCTAssertTrue(seekBar.waitForExistence(timeout: 5))
        XCTAssertTrue(seekBar.isHittable)
        app.buttons["暂停"].tap()
        let pausedTime = app.staticTexts["player.elapsed"].label
        let elapsedSeconds = Int(pausedTime.split(separator: ":").last ?? "") ?? 0
        let target = elapsedSeconds > 6 ? 0.2 : 0.8
        let seekWidth = seekBar.frame.width
        let startX = (15 + (seekWidth - 30) * CGFloat(elapsedSeconds) / 12) / seekWidth
        let targetX = (15 + (seekWidth - 30) * CGFloat(target)) / seekWidth
        seekBar.coordinate(withNormalizedOffset: CGVector(dx: startX, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: seekBar.coordinate(withNormalizedOffset: CGVector(dx: targetX, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.3)
        let lower = target < 0.5 ? "00:01" : "00:08"
        let upper = target < 0.5 ? "00:04" : "00:11"
        let seekedTime = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= %@ AND label <= %@", lower, upper), object: app.staticTexts["player.elapsed"])
        XCTAssertEqual(XCTWaiter.wait(for: [seekedTime], timeout: 5), .completed,
                       "The combined bar must still seek; bar=\(String(describing: seekBar.value)), label=\(seekBar.label), elapsed=\(app.staticTexts["player.elapsed"].label)")
    }

    @MainActor func testCompactPlayerControls() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-controlsDelay", "3", "-seekInterval", "10", "-playbackMode", "sequential"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
        if !app.buttons["demo.play"].exists {
            XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 8)); app.buttons["sources.open"].tap()
            XCTAssertTrue(app.buttons["离线演示片库"].waitForExistence(timeout: 5)); app.buttons["离线演示片库"].tap()
        }
        XCTAssertTrue(app.buttons["demo.play"].waitForExistence(timeout: 8)); app.buttons["demo.play"].tap()
        XCTAssertTrue(app.buttons["播放设置"].waitForExistence(timeout: 8))
        app.buttons["播放设置"].tap()
        XCTAssertTrue(app.buttons["player.settings.done"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 4) // The popover must outlive the controls' three-second timer.
        XCTAssertTrue(app.buttons["player.settings.done"].isHittable)
        let portraitMenu = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        portraitMenu.name = "Player settings portrait"; portraitMenu.lifetime = .keepAlways; add(portraitMenu)
        app.buttons["player.settings.done"].tap()
        if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
        XCTAssertTrue(app.buttons["播放"].waitForExistence(timeout: 8))
        let portrait = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); portrait.name = "Compact player portrait"; portrait.lifetime = .keepAlways; add(portrait)
        app.buttons["player.rotate"].tap()
        XCUIDevice.shared.orientation = .landscapeRight
        defer { XCUIDevice.shared.orientation = .portrait }
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "切换竖屏"), object: app.buttons["player.rotate"])
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 5), .completed)
        Thread.sleep(forTimeInterval: 1) // Wait for the window rotation animation before measuring/capturing.
        XCTAssertLessThanOrEqual(app.buttons["播放"].frame.height, 48)
        XCTAssertGreaterThan(app.descendants(matching: .any)["player.seekBar"].frame.minY, app.frame.height * 0.60)
        let landscape = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); landscape.name = "Compact player landscape"; landscape.lifetime = .keepAlways; add(landscape)
        app.buttons["播放设置"].tap()
        XCTAssertTrue(app.buttons["player.settings.done"].waitForExistence(timeout: 3))
        let landscapeMenu = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscapeMenu.name = "Player settings landscape"; landscapeMenu.lifetime = .keepAlways; add(landscapeMenu)
        app.buttons["player.settings.done"].tap()
        // Start a fresh authored sample; the paused first clip can be near its end.
        app.buttons["下一个视频"].tap()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 5))
        let freshFrame = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: app.otherElements["player.canvas"])
        XCTAssertEqual(XCTWaiter.wait(for: [freshFrame], timeout: 5), .completed)
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["返回片库"])
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 6), .completed)
        app.otherElements["player.canvas"].tap()
        XCTAssertTrue(app.buttons["返回片库"].waitForExistence(timeout: 3)); app.buttons["返回片库"].tap()
    }

    @MainActor func testAddSourceValidation() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.buttons["sources.open"].tap()
        app.buttons["sources.add"].tap()
        let address = app.textFields["服务器地址"]
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        address.tap(); address.typeText("smb://nas/video")
        let username = app.textFields["用户名"]
        username.tap(); username.typeText("tester\n")
        app.buttons["sources.connect"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "请输入完整的 http://")).firstMatch.waitForExistence(timeout: 3))
    }
    @MainActor func testConnectedServerDirectoryPlayback() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_LIVE_TEST"] == "1" else {
            throw XCTSkip("Set GLIDE_LIVE_TEST=1 to test an already configured Jellyfin server.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.buttons["sources.open"].tap()
        let server = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "https://")).firstMatch
        XCTAssertTrue(server.waitForExistence(timeout: 5), "Configure a Jellyfin HTTPS source before running live tests")
        server.tap()
        for _ in 0..<8 {
            if app.buttons["directory.back"].exists { app.buttons["directory.back"].tap() }
            else { break }
        }
        let library = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "folder.")).firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 20))
        library.tap()
        for _ in 0..<6 {
            if app.buttons["directory.play"].waitForExistence(timeout: 3) { break }
            let folder = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "folder.")).firstMatch
            XCTAssertTrue(folder.waitForExistence(timeout: 10))
            folder.tap()
        }
        XCTAssertTrue(app.buttons["directory.refresh"].exists)
        app.buttons["directory.refresh"].tap()
        let play = app.buttons["directory.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 20))
        play.tap()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 30), "The selected playback engine should reach playing state")
        app.buttons["暂停"].tap()
        XCTAssertFalse(app.staticTexts["暂时无法播放"].exists)
        XCTAssertFalse(app.buttons["player.quality"].exists)
        app.buttons["播放"].tap()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 30))
        app.buttons["暂停"].tap()
        app.buttons["返回片库"].tap()
        XCTAssertTrue(app.buttons["directory.back"].waitForExistence(timeout: 5))
    }

    @MainActor func testWebDAVRangePlaybackAndLandscape() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DAV_FIXTURE"] == "1" else {
            throw XCTSkip("Run Scripts/fixture_server.py and set GLIDE_DAV_FIXTURE=1")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.buttons["sources.open"].tap()
        app.buttons["sources.add"].tap()
        app.segmentedControls.buttons["WebDAV"].tap()
        let name = app.textFields["名称（可选）"]
        if !name.waitForExistence(timeout: 5), app.buttons["sources.add"].isHittable { app.buttons["sources.add"].tap() }
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Glide WebDAV Fixture")
        let address = app.textFields["服务器地址"]
        address.tap(); address.typeText(ProcessInfo.processInfo.environment["GLIDE_DAV_FIXTURE_ADDRESS"] ?? "http://127.0.0.1:8768/dav/")
        let username = app.textFields["用户名"]
        username.tap(); username.typeText("demo")
        let password = app.secureTextFields["密码"]
        password.tap(); password.typeText("demo\n")
        app.buttons["sources.connect"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 15))
        app.buttons["完成"].tap()
        let play = app.buttons["directory.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.tap()
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 15))
        app.buttons["暂停"].tap()
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        else { app.buttons["player.rotate"].tap() }
        let landscape = NSPredicate { _, _ in app.frame.width > app.frame.height }
        expectation(for: landscape, evaluatedWith: app)
        waitForExpectations(timeout: 8)
        defer { XCUIDevice.shared.orientation = .portrait }
        let back = app.buttons["返回片库"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["播放"].isHittable)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "WebDAV landscape playback"; shot.lifetime = .keepAlways; add(shot)
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .portrait }
        else { app.buttons["player.rotate"].tap() }
        let portrait = NSPredicate { _, _ in app.frame.height > app.frame.width }
        expectation(for: portrait, evaluatedWith: app)
        waitForExpectations(timeout: 8)
        back.tap()
        XCUIDevice.shared.orientation = .portrait
        app.buttons["sources.open"].tap()
        let fixture = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", "Glide WebDAV Fixture")).firstMatch
        XCTAssertTrue(fixture.waitForExistence(timeout: 5))
        fixture.swipeLeft()
        app.buttons["移除"].tap(); app.buttons["同时删除此来源的离线影片"].firstMatch.tap()
        app.buttons["完成"].tap()
    }

    @MainActor func testCatalogPolishCacheAndOffline() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DAV_FIXTURE"] == "1" else {
            throw XCTSkip("Run Scripts/fixture_server.py and set GLIDE_DAV_FIXTURE=1")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 8))
        app.buttons["sources.open"].tap()
        if !app.buttons["sources.add"].waitForExistence(timeout: 3), app.buttons["sources.open"].exists { app.buttons["sources.open"].tap() }
        XCTAssertTrue(app.buttons["sources.add"].waitForExistence(timeout: 5))
        app.buttons["sources.add"].tap()
        let name = app.textFields["名称（可选）"]
        if !name.waitForExistence(timeout: 5), app.buttons["sources.add"].isHittable { app.buttons["sources.add"].tap() }
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let fixtureName = "Glide Polish Fixture " + String(UUID().uuidString.prefix(6))
        name.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { name.tap() }
        name.typeText(fixtureName)
        let address = app.textFields["服务器地址"]
        address.tap(); address.typeText("http://127.0.0.1:8768/mock/jellyfin")
        let username = app.textFields["用户名"]
        username.tap(); username.typeText("demo")
        let password = app.secureTextFields["密码"]
        password.tap(); password.typeText("demo\n")
        app.buttons["sources.connect"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 15))
        app.buttons["完成"].tap()
        app.buttons["folder.fixture-movies"].tap()
        XCTAssertTrue(app.buttons["catalog.demo0"].waitForExistence(timeout: 10))
        // Fixture serves one item per page: automatic pagination must settle, not cancel/restart.
        XCTAssertTrue(app.buttons["catalog.broken"].waitForExistence(timeout: 10))
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.staticTexts["正在读取片库…"])
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed)
        app.buttons["catalog.sort"].tap(); app.buttons["评分"].tap()
        app.buttons["catalog.sort"].tap(); app.buttons["改为降序"].tap()
        XCTAssertTrue(app.buttons["catalog.broken"].waitForExistence(timeout: 10))
        app.buttons["catalog.sort"].tap(); app.buttons["名称"].tap()
        app.buttons["catalog.sort"].tap(); app.buttons["改为升序"].tap()
        XCTAssertTrue(app.buttons["catalog.demo0"].waitForExistence(timeout: 10)); app.buttons["catalog.demo0"].tap()
        XCTAssertTrue(app.buttons["detail.audio"].waitForExistence(timeout: 10))
        app.buttons["detail.audio"].tap()
        let longAudio = "English DD_2.0 · Dolby Digital+ · Stereo · Original commentary track"
        XCTAssertTrue(app.buttons[longAudio].waitForExistence(timeout: 5)); app.buttons[longAudio].tap()
        app.buttons["detail.subtitle"].tap()
        let longSubtitle = "中上英下 SUP_YYeTs 字幕 Chinese 默认 强制的 PGS Subtitle Extended Track"
        XCTAssertTrue(app.buttons[longSubtitle].waitForExistence(timeout: 5)); app.buttons[longSubtitle].tap()
        let audio = app.buttons["detail.audio"], subtitle = app.buttons["detail.subtitle"]
        XCTAssertLessThanOrEqual(audio.frame.maxY, subtitle.frame.minY)
        XCTAssertFalse(app.buttons["detail.quality"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Long track labels fixed"; shot.lifetime = .keepAlways; add(shot)
        let before = fixtureMetric("/mock/jellyfin/Users/fixture-user/Items/demo0")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["catalog.demo0"].tap()
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 10))
        XCTAssertEqual(fixtureMetric("/mock/jellyfin/Users/fixture-user/Items/demo0"), before, "Re-entering detail uses cached metadata")
        let imageCount = fixtureMetric("/mock/jellyfin/Items/demo0/Images/Primary")
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["catalog.demo0"].waitForExistence(timeout: 10)); app.buttons["catalog.demo0"].tap()
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 10))
        XCTAssertEqual(fixtureMetric("/mock/jellyfin/Users/fixture-user/Items/demo0"), before, "Metadata persists on disk across process restarts")
        XCTAssertEqual(fixtureMetric("/mock/jellyfin/Items/demo0/Images/Primary"), imageCount, "Poster persists on disk across process restarts")
        app.swipeUp()
        let download = app.buttons["detail.download"]
        XCTAssertTrue(download.waitForExistence(timeout: 8)); download.tap()
        XCTAssertTrue(app.buttons["加入下载队列"].firstMatch.waitForExistence(timeout: 5)); app.buttons["加入下载队列"].firstMatch.tap()
        app.buttons["离线下载"].tap()
        let offline = app.buttons["offline.play.demo0"]
        XCTAssertTrue(offline.waitForExistence(timeout: 30))
        let streamBefore = fixtureMetric("/mock/jellyfin/Videos/demo0/stream")
        offline.tap()
        XCTAssertTrue(app.otherElements["player.canvas"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 10)); app.buttons["暂停"].tap()
        XCTAssertTrue(app.staticTexts["本地播放"].exists)
        XCTAssertEqual(fixtureMetric("/mock/jellyfin/Videos/demo0/stream"), streamBefore)
        app.buttons["返回片库"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["媒体库"].tap()
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 8)); app.buttons["sources.open"].tap()
        let fixture = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", fixtureName)).firstMatch
        fixture.swipeLeft(); app.buttons["移除"].tap(); app.buttons["同时删除此来源的离线影片"].firstMatch.tap(); app.buttons["完成"].tap()
    }

    private func fixtureMetric(_ path: String) -> Int {
        let done = expectation(description: "Local fixture metrics")
        var value = -1
        URLSession.shared.dataTask(with: URL(string: "http://127.0.0.1:8768/debug/metrics")!) { data, _, _ in
            if let data, let metrics = try? JSONDecoder().decode([String: Int].self, from: data) { value = metrics[path, default: 0] }
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 5)
        XCTAssertGreaterThanOrEqual(value, 0)
        return value
    }

    @MainActor func testRecoveredBufferingRetainsTheWorkingVideoStream() async throws {
        guard let (metricsData, _) = try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8768/debug/metrics")!),
              let metrics = try? JSONDecoder().decode([String: Int].self, from: metricsData), metrics["buffering_fixture"] == 1 else {
            throw XCTSkip("Run Scripts/fixture_server.py with GLIDE_BUFFERING_FIXTURE=1")
        }
        continueAfterFailure = false
        let negotiations = fixtureMetric("/mock/jellyfin/Items/buffered/PlaybackInfo")
        let delays = fixtureMetric("buffer_delay_finished")
        let app = XCUIApplication()
        if ProcessInfo.processInfo.environment["GLIDE_JELLYFIN_FIXTURE"] == "1" { app.launchArguments += ["--glide-jellyfin-fixture"] }
        app.launchArguments += ["-controlsDelay", "120", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", ""]
        app.launch()
        if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 10)); app.buttons["sources.open"].tap()
        let existing = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@ AND (label CONTAINS %@ OR label CONTAINS %@ OR label CONTAINS %@)", "source.", "127.0.0.1:8768", "Glide Stall Fixture", "Glide Recovery Fixture", "Glide Buffer Fixture")).firstMatch
        if existing.exists {
            for _ in 0..<8 { if existing.isHittable { break }; app.collectionViews.firstMatch.swipeUp() }
            XCTAssertTrue(existing.isHittable); existing.tap()
        } else {
            app.buttons["sources.add"].tap()
            let name = app.textFields["名称（可选）"]
            XCTAssertTrue(name.waitForExistence(timeout: 5)); name.tap()
            if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { name.tap() }
            name.typeText("Glide Stall Fixture")
            app.textFields["服务器地址"].tap(); app.textFields["服务器地址"].typeText("http://127.0.0.1:8768/mock/jellyfin")
            app.textFields["用户名"].tap(); app.textFields["用户名"].typeText("demo")
            app.secureTextFields["密码"].tap(); app.secureTextFields["密码"].typeText("demo\n")
            app.buttons["sources.connect"].tap()
            XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 15)); app.buttons["完成"].tap()
        }
        let movies = app.buttons["folder.fixture-movies"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: movies)
        if await XCTWaiter.fulfillment(of: [ready], timeout: 5) != .completed, app.buttons["完成"].isHittable { app.buttons["完成"].tap() }
        XCTAssertTrue(movies.waitForExistence(timeout: 10)); movies.tap()
        let movie = app.buttons["catalog.buffered"]
        // The same local account is reused while the fixture changes modes.
        if !movie.exists { app.scrollViews.firstMatch.swipeDown() }
        XCTAssertTrue(movie.waitForExistence(timeout: 10)); movie.tap()
        playFixtureFromBeginning(app)
        let canvas = app.otherElements["player.canvas"]
        let firstFrame = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)
        let frameResult = await XCTWaiter.fulfillment(of: [firstFrame], timeout: 20)
        if frameResult != .completed, app.buttons["播放设置"].isHittable {
            app.buttons["播放设置"].tap(); app.buttons["player.diagnostic"].tap()
            let json = app.staticTexts["diagnostic.json"]
            if json.waitForExistence(timeout: 8) {
                let failure = XCTAttachment(string: json.label)
                failure.name = "Buffering fixture startup diagnostic"; failure.lifetime = .keepAlways; add(failure)
                print("Local buffering fixture diagnostic: " + json.label)
            }
        }
        XCTAssertEqual(frameResult, .completed)
        let elapsed = app.staticTexts["player.elapsed"]
        let initialParts = elapsed.label.split(separator: ":").compactMap { Int($0) }
        XCTAssertEqual(initialParts.count, 2)
        XCTAssertLessThan(initialParts[0] * 60 + initialParts[1], 8, "From beginning must not reuse a previous resume position")
        let resumed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let parts = elapsed.label.split(separator: ":").compactMap { Int($0) }
            return parts.count == 2 && parts[0] * 60 + parts[1] >= 30
        }, object: elapsed)
        let resumeResult = await XCTWaiter.fulfillment(of: [resumed], timeout: 65)
        XCTAssertEqual(resumeResult, .completed, "The original stream must resume after the delayed segment")
        XCTAssertGreaterThan(fixtureMetric("buffer_delay_finished"), delays)
        app.buttons["暂停"].tap()
        XCTAssertEqual(app.staticTexts["player.delivery"].value as? String, "原画重封装")
        XCTAssertEqual(fixtureMetric("/mock/jellyfin/Items/buffered/PlaybackInfo") - negotiations, 1,
                       "A recovered buffer must not restart negotiation or force video conversion")
        app.buttons["播放设置"].tap(); app.buttons["player.diagnostic"].tap()
        let json = app.staticTexts["diagnostic.json"]
        XCTAssertTrue(json.waitForExistence(timeout: 10))
        let data = try XCTUnwrap(json.label.data(using: .utf8))
        let diagnostic = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let attachment = XCTAttachment(string: json.label)
        attachment.name = "Recovered buffering retains original stream"; attachment.lifetime = .keepAlways; add(attachment)
        XCTAssertEqual(diagnostic["recoveryCount"] as? Int, 0)
        XCTAssertEqual(diagnostic["requestedQuality"] as? String, "automatic")
        XCTAssertGreaterThanOrEqual(diagnostic["bufferingSeconds"] as? Double ?? 0, 8)
        XCTAssertTrue((diagnostic["events"] as? [String] ?? []).contains("buffering_recovered"))
        app.buttons["完成"].tap(); app.buttons["返回片库"].tap()
    }

    @MainActor func testAutomaticPlaybackRecovery() async throws {
        let masterFixture = ProcessInfo.processInfo.environment["GLIDE_HLS_MASTER_FIXTURE"] == "1"
        let localFixture = URL(string: "http://127.0.0.1:8768/debug/metrics")!
        guard (try? await URLSession.shared.data(from: localFixture)) != nil else {
            throw XCTSkip("Run Scripts/fixture_server.py to test automatic playback recovery")
        }
        continueAfterFailure = false
        let negotiationBaseline = fixtureMetric("/mock/jellyfin/Items/broken/PlaybackInfo")
        let app = XCUIApplication()
        if ProcessInfo.processInfo.environment["GLIDE_JELLYFIN_FIXTURE"] == "1" { app.launchArguments += ["--glide-jellyfin-fixture"] }
        app.launchArguments += ["-controlsDelay", "60", "-localPlaybackEngine", "vlc"]
        app.launch()
        if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 8))
        app.buttons["sources.open"].tap()
        var fixtureName = "Glide Recovery Fixture"
        let existing = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@ AND label CONTAINS %@", "source.", fixtureName, "127.0.0.1:8768")).firstMatch
        if existing.exists {
            // A failed run can leave its local fixture source behind. Reuse
            // that source rather than accumulating more accounts on retries.
            for _ in 0..<8 {
                if existing.isHittable { break }
                app.collectionViews.firstMatch.swipeUp()
            }
            XCTAssertTrue(existing.isHittable)
            existing.tap()
        } else {
            for _ in 0..<8 {
                if app.buttons["sources.add"].isHittable { break }
                app.collectionViews.firstMatch.swipeUp()
            }
            XCTAssertTrue(app.buttons["sources.add"].waitForExistence(timeout: 5))
            app.buttons["sources.add"].tap()
            let name = app.textFields["名称（可选）"]
            if !name.waitForExistence(timeout: 5), app.buttons["sources.add"].isHittable { app.buttons["sources.add"].tap() }
            XCTAssertTrue(name.waitForExistence(timeout: 5))
            fixtureName += " " + String(UUID().uuidString.prefix(6))
            name.tap()
            if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { name.tap() }
            name.typeText(fixtureName)
            let address = app.textFields["服务器地址"]
            address.tap(); address.typeText("http://127.0.0.1:8768/mock/jellyfin")
            let username = app.textFields["用户名"]
            username.tap(); username.typeText("demo")
            let password = app.secureTextFields["密码"]
            password.tap(); password.typeText("demo\n")
            app.buttons["sources.connect"].tap()
            let addSourceClosed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.navigationBars["添加媒体源"])
            let waitResult1 = await XCTWaiter.fulfillment(of: [addSourceClosed], timeout: 15)
            XCTAssertEqual(waitResult1, .completed, "Fixture login should close the add-source form")
            XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 15))
            app.buttons["完成"].tap()
        }
        let movies = app.buttons["folder.fixture-movies"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: movies)
        if await XCTWaiter.fulfillment(of: [ready], timeout: 5) != .completed, app.buttons["完成"].isHittable { app.buttons["完成"].tap() }
        let readyAgain = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: movies)
        let waitResult2 = await XCTWaiter.fulfillment(of: [readyAgain], timeout: 8)
        XCTAssertEqual(waitResult2, .completed)
        movies.tap()
        XCTAssertTrue(app.buttons["catalog.sort"].waitForExistence(timeout: 10))
        let recoveryCard = app.buttons["catalog.broken"]
        // Switching the local server from the buffering fixture can leave its
        // previous catalog in the metadata cache. Refresh through the real UI.
        if !recoveryCard.exists, app.buttons["catalog.buffered"].exists {
            app.scrollViews.firstMatch.swipeDown()
        }
        XCTAssertTrue(recoveryCard.waitForExistence(timeout: 10))
        let cardReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: recoveryCard)
        let cardWait = await XCTWaiter.fulfillment(of: [cardReady], timeout: 10)
        XCTAssertEqual(cardWait, .completed)
        recoveryCard.tap()
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 10))
        playFixtureFromBeginning(app)
        let delivery = app.staticTexts["player.delivery"]
        let allowedDeliveries = masterFixture ? ["服务器流（方式待确认）", "视频转码"] : ["视频转码"]
        let converted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value IN %@", allowedDeliveries), object: delivery)
        let waitResult3 = await XCTWaiter.fulfillment(of: [converted], timeout: 45)
        if waitResult3 != .completed {
            if !app.buttons["播放设置"].isHittable { app.otherElements["player.canvas"].tap() }
            if app.buttons["播放设置"].isHittable {
                app.buttons["播放设置"].tap()
                if app.buttons["player.diagnostic"].waitForExistence(timeout: 3) {
                    app.buttons["player.diagnostic"].tap()
                    let json = app.staticTexts["diagnostic.json"]
                    if json.waitForExistence(timeout: 3) {
                        let diagnostic = XCTAttachment(string: json.label)
                        diagnostic.name = "Recovery failure diagnostic"; diagnostic.lifetime = .keepAlways; add(diagnostic)
                        print("Local recovery fixture diagnostic: " + json.label)
                    }
                }
            }
        }
        XCTAssertEqual(waitResult3, .completed)
        let recoveredFrame = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: app.otherElements["player.canvas"])
        let waitResult4 = await XCTWaiter.fulfillment(of: [recoveredFrame], timeout: 20)
        XCTAssertEqual(waitResult4, .completed, "HLS recovery must display a video frame")
        if !app.descendants(matching: .any)["player.seekBar"].exists { app.otherElements["player.canvas"].tap() }
        let buffered = app.descendants(matching: .any)["player.seekBar"].firstMatch
        XCTAssertTrue(buffered.waitForExistence(timeout: 5))
        let hasBufferedMedia = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "至"), object: buffered)
        let waitResult5 = await XCTWaiter.fulfillment(of: [hasBufferedMedia], timeout: 10)
        XCTAssertEqual(waitResult5, .completed, "HLS should report loaded segments")
        if !app.buttons["暂停"].isHittable { app.otherElements["player.canvas"].tap() }
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 10)); app.buttons["暂停"].tap()
        let finalDelivery = delivery.value as? String ?? ""
        app.buttons["播放设置"].tap()
        XCTAssertTrue(app.buttons["player.settings.done"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["player.pip"].exists, "Online Jellyfin keeps the native engine despite the local VLC preference")
        app.buttons["player.settings.done"].tap()
        XCTAssertTrue(allowedDeliveries.contains(finalDelivery))
        XCTAssertFalse(app.buttons["player.quality"].exists)
        let recovered = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        recovered.name = "Recovered video frame"; recovered.lifetime = .keepAlways; add(recovered)
        let firstNegotiations = fixtureMetric("/mock/jellyfin/Items/broken/PlaybackInfo")
        if masterFixture {
            XCTAssertEqual(firstNegotiations - negotiationBaseline, finalDelivery == "视频转码" ? 2 : 1,
                           "The HDR master may play as native SDR or recover once; it must never be unwrapped")
            app.buttons["播放设置"].tap()
            XCTAssertTrue(app.buttons["player.diagnostic"].waitForExistence(timeout: 5))
            app.buttons["player.diagnostic"].tap()
            let json = app.staticTexts["diagnostic.json"]
            XCTAssertTrue(json.waitForExistence(timeout: 5))
            XCTAssertFalse(json.label.contains("hls_single_variant"), "HDR source must retain native master validation")
            XCTAssertTrue(json.label.contains("\"playlistMode\" : \"master\""))
            XCTAssertTrue(json.label.contains("HDR10"))
            XCTAssertTrue(json.label.contains("hdr_sdr_output_requested"))
            XCTAssertTrue(json.label.contains("\"requestedOutputRange\" : \"SDR\""))
            let fields = try JSONSerialization.jsonObject(with: Data(json.label.utf8)) as? [String: Any]
            XCTAssertEqual(fields?["outputColorTransfer"] as? String, "ITU_R_709_2", "The native decoded-frame probe must provide actual SDR color evidence")
            XCTAssertEqual(fields?["outputColorEvidence"] as? String, "decodedFrame")
            app.buttons["完成"].tap()
        }
        app.buttons["返回片库"].tap()
        if !masterFixture && firstNegotiations - negotiationBaseline == 2 {
            // A stuck direct stream must be remembered after conversion succeeds.
            XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 8))
            app.buttons["detail.play"].tap()
            let waitResult6 = await XCTWaiter.fulfillment(of: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "视频转码"), object: app.staticTexts["player.delivery"])], timeout: 25)
            XCTAssertEqual(waitResult6, .completed)
            let waitResult7 = await XCTWaiter.fulfillment(of: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: app.otherElements["player.canvas"])], timeout: 25)
            XCTAssertEqual(waitResult7, .completed)
            XCTAssertEqual(fixtureMetric("/mock/jellyfin/Items/broken/PlaybackInfo"), firstNegotiations + 1)
            app.buttons["返回片库"].tap()
        }
        // Keep this dedicated local fixture account for repeatable playback
        // runs. Source deletion is covered by the offline integrity test.
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }


    @MainActor func testTagsAndSimilarMedia() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DAV_FIXTURE"] == "1" else {
            throw XCTSkip("Run Scripts/fixture_server.py and set GLIDE_DAV_FIXTURE=1")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 8))
        app.buttons["sources.open"].tap()
        if !app.buttons["sources.add"].waitForExistence(timeout: 3), app.buttons["sources.open"].exists { app.buttons["sources.open"].tap() }
        XCTAssertTrue(app.buttons["sources.add"].waitForExistence(timeout: 5))
        app.buttons["sources.add"].tap()
        let name = app.textFields["名称（可选）"]
        if !name.waitForExistence(timeout: 5), app.buttons["sources.add"].isHittable { app.buttons["sources.add"].tap() }
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let fixtureName = "Glide Discovery Fixture " + String(UUID().uuidString.prefix(6))
        name.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { name.tap() }
        name.typeText(fixtureName)
        let address = app.textFields["服务器地址"]
        address.tap(); address.typeText("http://127.0.0.1:8768/mock/jellyfin")
        let username = app.textFields["用户名"]
        username.tap(); username.typeText("demo")
        let password = app.secureTextFields["密码"]
        password.tap(); password.typeText("demo\n")
        app.buttons["sources.connect"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 15))
        app.buttons["完成"].tap()
        let movies = app.buttons["folder.fixture-movies"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: movies)
        if XCTWaiter.wait(for: [ready], timeout: 5) != .completed, app.buttons["完成"].isHittable { app.buttons["完成"].tap() }
        let readyAgain = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: movies)
        XCTAssertEqual(XCTWaiter.wait(for: [readyAgain], timeout: 8), .completed)
        movies.tap()
        XCTAssertTrue(app.buttons["catalog.demo0"].waitForExistence(timeout: 10)); app.buttons["catalog.demo0"].tap()
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 10))
        let tag = app.buttons["facet.Tags:精彩 & 推荐"]
        for _ in 0..<6 { if tag.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(tag.isHittable); tag.tap()
        XCTAssertTrue(app.buttons["facet.media.demo0"].waitForExistence(timeout: 10))
        let more = app.buttons["facet.more"]
        for _ in 0..<3 { if more.isHittable { break }; app.swipeUp() }
        more.tap()
        XCTAssertTrue(app.buttons["facet.media.series"].waitForExistence(timeout: 10)); app.buttons["facet.media.series"].tap()
        XCTAssertTrue(app.buttons["detail.season"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let similar = app.buttons["similar.series"]
        for _ in 0..<6 { if similar.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(similar.isHittable)
        XCTAssertFalse(app.buttons["similar.demo0"].exists, "Do not recommend the current movie")
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Tags and similar recommendations"; shot.lifetime = .keepAlways; add(shot)
        similar.tap()
        XCTAssertTrue(app.buttons["detail.season"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap(); app.buttons["媒体库"].tap()
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 8)); app.buttons["sources.open"].tap()
        let fixture = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", fixtureName)).firstMatch
        fixture.swipeLeft(); app.buttons["移除"].tap(); app.buttons["同时删除此来源的离线影片"].firstMatch.tap(); app.buttons["完成"].tap()
    }

    @MainActor func testPersonPortraitAndRelatedMedia() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DAV_FIXTURE"] == "1" else {
            throw XCTSkip("Run Scripts/fixture_server.py and set GLIDE_DAV_FIXTURE=1")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 8))
        app.buttons["sources.open"].tap()
        app.buttons["sources.add"].tap()
        let name = app.textFields["名称（可选）"]
        if !name.waitForExistence(timeout: 5), app.buttons["sources.add"].isHittable { app.buttons["sources.add"].tap() }
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let fixtureName = "Glide Person Fixture " + String(UUID().uuidString.prefix(6))
        name.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { name.tap() }
        name.typeText(fixtureName)
        let address = app.textFields["服务器地址"]
        address.tap(); address.typeText("http://127.0.0.1:8768/mock/jellyfin")
        let username = app.textFields["用户名"]
        username.tap(); username.typeText("demo")
        let password = app.secureTextFields["密码"]
        password.tap(); password.typeText("demo\n")
        app.buttons["sources.connect"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 15))
        app.buttons["完成"].tap()
        app.buttons["folder.fixture-movies"].tap()
        XCTAssertTrue(app.buttons["catalog.demo0"].waitForExistence(timeout: 10)); app.buttons["catalog.demo0"].tap()
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 10))
        app.swipeUp()
        let actor = app.buttons["person.person-a"]
        XCTAssertTrue(actor.waitForExistence(timeout: 8)); actor.tap()
        let firstMedia = app.buttons["person.media.demo0"]
        XCTAssertTrue(firstMedia.waitForExistence(timeout: 10))
        let personShot = XCTAttachment(screenshot: app.screenshot()); personShot.name = "Person related media"; personShot.lifetime = .keepAlways; add(personShot)
        let more = app.buttons["person.more"]
        if !more.isHittable { app.swipeUp() }
        XCTAssertTrue(more.waitForExistence(timeout: 5)); more.tap()
        XCTAssertTrue(app.buttons["person.media.series"].waitForExistence(timeout: 8))
        app.buttons["person.media.series"].tap()
        XCTAssertTrue(app.buttons["detail.season"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let director = app.buttons["person.person-b"]
        if !director.isHittable { app.swipeUp() }
        XCTAssertTrue(director.waitForExistence(timeout: 5)); director.tap()
        XCTAssertTrue(app.staticTexts["暂无相关媒体"].waitForExistence(timeout: 8), "Same name, different person ID must not return the actor's films")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let castShot = XCTAttachment(screenshot: app.screenshot()); castShot.name = "Cast portraits"; castShot.lifetime = .keepAlways; add(castShot)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["媒体库"].tap()
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 8)); app.buttons["sources.open"].tap()
        let fixture = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", fixtureName)).firstMatch
        fixture.swipeLeft(); app.buttons["移除"].tap(); app.buttons["同时删除此来源的离线影片"].firstMatch.tap(); app.buttons["完成"].tap()
    }

    @MainActor func testMovieAndTelevisionCatalog() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DAV_FIXTURE"] == "1" else {
            throw XCTSkip("Run Scripts/fixture_server.py and set GLIDE_DAV_FIXTURE=1")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-controlsDelay", "8"]
        app.launch()
        if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 8))
        app.buttons["sources.open"].tap()
        app.buttons["sources.add"].tap()
        let name = app.textFields["名称（可选）"]
        if !name.waitForExistence(timeout: 5), app.buttons["sources.add"].isHittable { app.buttons["sources.add"].tap() }
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let fixtureName = "Glide Catalog Fixture " + String(UUID().uuidString.prefix(6))
        name.tap(); name.typeText(fixtureName)
        let address = app.textFields["服务器地址"]
        address.tap(); address.typeText("http://127.0.0.1:8768/mock/jellyfin")
        let username = app.textFields["用户名"]
        username.tap(); username.typeText("demo")
        let password = app.secureTextFields["密码"]
        password.tap(); password.typeText("demo\n")
        app.buttons["sources.connect"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 15))
        app.buttons["完成"].tap()
        let movies = app.buttons["folder.fixture-movies"]
        let moviesReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: movies)
        if XCTWaiter.wait(for: [moviesReady], timeout: 5) != .completed, app.buttons["完成"].isHittable { app.buttons["完成"].tap() }
        XCTAssertTrue(movies.waitForExistence(timeout: 10))
        movies.tap()
        XCTAssertTrue(app.buttons["catalog.demo0"].waitForExistence(timeout: 10))
        app.buttons["catalog.demo0"].tap()
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["简介"].exists)
        app.buttons["detail.audio"].tap()
        XCTAssertTrue(app.buttons["English DD_2.0 · Dolby Digital+ · Stereo · Original commentary track"].waitForExistence(timeout: 5))
        app.buttons["English DD_2.0 · Dolby Digital+ · Stereo · Original commentary track"].tap()
        app.buttons["detail.subtitle"].tap()
        XCTAssertTrue(app.buttons["中上英下 SUP_YYeTs 字幕 Chinese 默认 强制的 PGS Subtitle Extended Track"].waitForExistence(timeout: 5))
        app.buttons["中上英下 SUP_YYeTs 字幕 Chinese 默认 强制的 PGS Subtitle Extended Track"].tap()
        let movieShot = XCTAttachment(screenshot: app.screenshot()); movieShot.name = "Movie details"; movieShot.lifetime = .keepAlways; add(movieShot)
        app.buttons["detail.play"].tap()
        XCTAssertTrue(app.otherElements["player.canvas"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 15))
        let movieFrame = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: app.otherElements["player.canvas"])
        XCTAssertEqual(XCTWaiter.wait(for: [movieFrame], timeout: 20), .completed, "Movie must display a frame, not merely start the audio clock")
        app.buttons["暂停"].tap()
        XCTAssertFalse(app.buttons["player.mode"].exists)
        app.otherElements["player.canvas"].swipeLeft()
        XCTAssertTrue(app.otherElements["player.canvas"].label.contains("Fixture Movie"))
        app.buttons["返回片库"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["媒体库"].tap()
        XCTAssertTrue(app.buttons["folder.fixture-shows"].waitForExistence(timeout: 10))
        app.buttons["folder.fixture-shows"].tap()
        XCTAssertTrue(app.buttons["catalog.series"].waitForExistence(timeout: 10))
        app.buttons["catalog.series"].tap()
        let episode = app.buttons["episode.demo1"]
        if !episode.waitForExistence(timeout: 8) { app.swipeUp() }
        XCTAssertTrue(episode.waitForExistence(timeout: 8))
        XCTAssertLessThan(episode.frame.minY, app.buttons["episode.demo2"].frame.minY)
        let showShot = XCTAttachment(screenshot: app.screenshot()); showShot.name = "Season and episode ordering"; showShot.lifetime = .keepAlways; add(showShot)
        app.buttons["detail.season"].tap(); app.buttons["Season 2"].tap()
        XCTAssertTrue(app.staticTexts["本季暂无可用剧集。"].waitForExistence(timeout: 8))
        app.buttons["detail.season"].tap(); app.buttons["Season 1"].tap()
        XCTAssertTrue(episode.waitForExistence(timeout: 8)); episode.tap()
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 8))
        app.buttons["detail.play"].tap()
        XCTAssertTrue(app.otherElements["player.canvas"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 15))
        let episodeFrame = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: app.otherElements["player.canvas"])
        XCTAssertEqual(XCTWaiter.wait(for: [episodeFrame], timeout: 20), .completed, "Episode must display a frame before playback is considered usable")
        app.buttons["暂停"].tap()
        app.buttons["下一集"].tap()
        XCTAssertTrue(app.otherElements["player.canvas"].label.contains("Episode Ten"))
        app.buttons["返回片库"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["媒体库"].tap()
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 8))
        app.buttons["sources.open"].tap()
        let fixture = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", fixtureName)).firstMatch
        fixture.swipeLeft(); app.buttons["移除"].tap(); app.buttons["同时删除此来源的离线影片"].firstMatch.tap(); app.buttons["完成"].tap()
    }

    @MainActor func testEpisodeSwipeAndSelection() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_EPISODE_FIXTURE"] == "1" else {
            throw XCTSkip("Run the local fixture with GLIDE_EPISODE_FIXTURE=1")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-controlsDelay", "60"]
        app.launch()
        func open(_ button: XCUIElement, until target: XCUIElement) {
            for _ in 0..<3 {
                if target.exists && target.isHittable { return }
                if button.isHittable { button.press(forDuration: 0.15) }
                let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: target)
                if XCTWaiter.wait(for: [ready], timeout: 4) == .completed { return }
            }
            XCTAssertTrue(target.exists && target.isHittable)
        }
        if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists {
            open(app.buttons["媒体库"], until: app.buttons["sources.open"])
        }
        open(app.buttons["sources.open"], until: app.buttons["sources.add"])
        let name = app.textFields["名称（可选）"]
        open(app.buttons["sources.add"], until: name)
        let fixtureName = "Glide Episode Fixture " + String(UUID().uuidString.prefix(6))
        name.tap(); name.typeText(fixtureName)
        app.textFields["服务器地址"].tap(); app.textFields["服务器地址"].typeText("http://127.0.0.1:8768/mock/jellyfin")
        app.textFields["用户名"].tap(); app.textFields["用户名"].typeText("demo")
        app.secureTextFields["密码"].tap(); app.secureTextFields["密码"].typeText("demo\n")
        app.buttons["sources.connect"].press(forDuration: 0.15)
        let connected = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", fixtureName)).firstMatch
        XCTAssertTrue(connected.waitForExistence(timeout: 15))
        open(app.buttons["完成"], until: app.buttons["folder.fixture-shows"])
        open(app.buttons["folder.fixture-shows"], until: app.buttons["catalog.series"])
        open(app.buttons["catalog.series"], until: app.buttons["detail.season"])
        let first = app.buttons["episode.demo1"]
        for _ in 0..<4 { if first.isHittable { break }; app.swipeUp() }
        open(first, until: app.buttons["detail.play"])
        let canvas = app.otherElements["player.canvas"]
        open(app.buttons["detail.play"], until: canvas)
        func pauseEpisode(_ title: String) {
            let frame = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", title, "已显示画面"), object: canvas)
            XCTAssertEqual(XCTWaiter.wait(for: [frame], timeout: 20), .completed)
            if !app.buttons["暂停"].exists { canvas.tap() }
            if app.buttons["暂停"].waitForExistence(timeout: 3) { app.buttons["暂停"].press(forDuration: 0.15) }
        }
        func swipeEpisode(forward: Bool) {
            let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: forward ? 0.58 : 0.30))
            let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: forward ? 0.30 : 0.58))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        pauseEpisode("Episode Two")
        XCTAssertFalse(app.buttons["上一集"].isEnabled)
        swipeEpisode(forward: false)
        XCTAssertTrue(canvas.label.contains("Episode Two"), "Swiping before the first episode must stay on that episode")
        swipeEpisode(forward: true); pauseEpisode("Episode Ten")
        canvas.tap()
        XCTAssertFalse(app.buttons["player.episodes"].exists)
        canvas.pinch(withScale: 2, velocity: 2)
        let zoom = Double((canvas.value as? String)?.split(separator: " ").dropFirst().first ?? "1") ?? 1
        XCTAssertGreaterThan(zoom, 1.1)
        swipeEpisode(forward: false)
        XCTAssertTrue(canvas.label.contains("Episode Ten"), "Zoomed gestures pan the picture instead of switching episodes")
        canvas.pinch(withScale: 0.25, velocity: -2)
        swipeEpisode(forward: false); pauseEpisode("Episode Two")
        open(app.buttons["player.episodes"], until: app.buttons["player.episode.demo1"])
        XCTAssertTrue(app.buttons["player.episode.demo1"].label.contains("正在播放"))
        XCTAssertTrue(app.buttons["player.episode.demo2"].exists)
        XCTAssertFalse(app.buttons["player.episode.demo0"].exists)
        open(app.buttons["player.episodeSeason"], until: app.buttons["第 2 季"])
        open(app.buttons["第 2 季"], until: app.buttons["player.episode.demo0"])
        open(app.buttons["player.episode.demo0"], until: app.buttons["player.episodes"])
        pauseEpisode("Season Two Premiere")
        XCTAssertFalse(app.buttons["下一集"].isEnabled)
        swipeEpisode(forward: true)
        XCTAssertTrue(canvas.label.contains("Season Two Premiere"), "The last episode must not wrap around")
        swipeEpisode(forward: false); pauseEpisode("Episode Ten")
        // Picking the current episode dismisses the sheet without starting it again.
        let elapsed = app.staticTexts["player.elapsed"].label
        open(app.buttons["player.episodes"], until: app.buttons["player.episode.demo2"])
        open(app.buttons["player.episode.demo2"], until: app.buttons["player.episodes"])
        XCTAssertEqual(app.staticTexts["player.elapsed"].label, elapsed)
        XCTAssertTrue(app.buttons["播放"].exists)
        let beforeLock = canvas.label
        app.buttons["锁定触控"].press(forDuration: 0.15)
        XCTAssertTrue(app.buttons["解锁触控"].waitForExistence(timeout: 4), "Lock action must visibly enter the locked state")
        swipeEpisode(forward: true)
        let lockShot = XCTAttachment(screenshot: app.screenshot()); lockShot.name = "Episode locked"; lockShot.lifetime = .keepAlways; add(lockShot)
        XCTAssertEqual(canvas.label, beforeLock)
        XCTAssertTrue(canvas.label.contains("Episode Ten"), "Locking disables episode swipes")
        app.buttons["解锁触控"].press(forDuration: 0.15)
        open(app.buttons["返回片库"], until: app.buttons["detail.play"])
        app.tabBars.buttons["珍藏"].tap(); app.descendants(matching: .any)["personal.mode"].firstMatch.buttons["历史"].tap()
        let showRows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "personal.video.", fixtureName))
        XCTAssertTrue(showRows.firstMatch.waitForExistence(timeout: 8)); XCTAssertEqual(showRows.count, 1, "Episode history is one series entry")
        XCTAssertTrue(showRows.firstMatch.label.contains("Fixture Show"))
        app.tabBars.buttons["片库"].tap()
        app.navigationBars.buttons.element(boundBy: 0).press(forDuration: 0.15)
        app.navigationBars.buttons.element(boundBy: 0).press(forDuration: 0.15)
        open(app.buttons["媒体库"], until: app.buttons["sources.open"])
        open(app.buttons["sources.open"], until: app.buttons["sources.add"])
        connected.swipeLeft(); app.buttons["移除"].tap(); app.buttons["同时删除此来源的离线影片"].firstMatch.tap(); app.buttons["完成"].tap()
    }

    @MainActor func testScopeSortAndPinnedDirectory() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DAV_FIXTURE"] == "1" else {
            throw XCTSkip("Run Scripts/fixture_server.py and set GLIDE_DAV_FIXTURE=1")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        // Directory behavior uses the fixed loopback account; authentication UI is tested separately.
        app.launchArguments += ["--glide-jellyfin-fixture", "--glide-ui-audit", "-controlsDelay", "60", "-playbackMode", "sequential"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let fixtureName = "Glide Recovery Fixture"
        let folder = app.buttons["folder.fixture-library"]
        for _ in 0..<4 {
            if folder.waitForExistence(timeout: 3), folder.isHittable { break }
            let back = app.buttons["directory.back"]
            if back.exists && back.isHittable { back.tap() }
            else if app.scrollViews.firstMatch.exists { app.scrollViews.firstMatch.swipeUp() }
        }
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        XCTAssertTrue(NSPredicate(format: "hittable == true").evaluate(with: folder) || XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: folder)], timeout: 8) == .completed)
        folder.tap()
        let nested = app.buttons["folder.fixture-parent"]
        let sort = app.buttons["library.sort"]
        XCTAssertTrue(nested.waitForExistence(timeout: 10))
        chooseMenuItem("包含子目录", from: "library.sort", in: app)
        chooseMenuItem("名称升序", from: "library.sort", in: app)
        revealLibraryAction("directory.pin", in: app)
        if app.buttons["directory.pin"].label.contains("取消固定") {
            app.buttons["directory.pin"].tap()
            revealLibraryAction("directory.pin", in: app)
        }
        app.buttons["directory.pin"].tap()
        chooseMenuItem("仅当前层", from: "library.sort", in: app)
        XCTAssertTrue(nested.waitForExistence(timeout: 8))
        XCTAssertTrue((sort.value as? String)?.contains("仅当前层") == true)
        app.buttons["library.search.open"].tap()
        let search = app.textFields["library.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Fixture C\n")
        XCTAssertTrue(app.buttons["library.clearFilters"].waitForExistence(timeout: 8))
        chooseMenuItem("包含子目录", from: "library.sort", in: app)
        XCTAssertTrue(app.buttons["video.demo2"].waitForExistence(timeout: 8), "Changing scope keeps and reruns the search")
        app.buttons["library.search.cancel"].tap()
        chooseMenuItem("名称降序", from: "library.sort", in: app)
        XCTAssertTrue(nested.waitForExistence(timeout: 8))
        app.buttons["directory.play"].tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        XCTAssertTrue(canvas.label.contains("Fixture C"), "Descending queue starts with C")
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 15))
        app.buttons["暂停"].tap()
        app.buttons["返回片库"].tap()
        app.buttons["directory.back"].tap()
        XCTAssertTrue(app.buttons["folder.fixture-library"].waitForExistence(timeout: 5))
        revealLibraryAction("pins.open", in: app); app.buttons["pins.open"].tap()
        let pin = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "pin.", fixtureName)).firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 5))
        pin.tap()
        XCTAssertTrue(app.buttons["library.sort"].waitForExistence(timeout: 8))
        XCTAssertTrue((sort.value as? String)?.contains("名称升序") == true, "Opening a saved view restores its own original sort rule")
        chooseMenuItem("仅当前层", from: "library.sort", in: app)
        XCTAssertTrue(nested.waitForExistence(timeout: 8))
        app.terminate(); app.launch()
        XCTAssertTrue(nested.waitForExistence(timeout: 10))
        XCTAssertTrue((sort.value as? String)?.contains("仅当前层") == true)
        XCTAssertTrue((sort.value as? String)?.contains("名称升序") == true, "Opening a saved view restores its own original sort rule")
        revealLibraryAction("pins.open", in: app); app.buttons["pins.open"].tap()
        XCTAssertTrue(pin.waitForExistence(timeout: 5), "Pinned directory survives relaunch")
        pin.swipeRight()
        if !app.textFields["bookmark.name"].exists { app.buttons["编辑"].tap() }
        let savedName = app.textFields["bookmark.name"]
        XCTAssertTrue(savedName.waitForExistence(timeout: 5)); savedName.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { savedName.tap() }
        savedName.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: (savedName.value as? String ?? "").count) + "家庭常看")
        app.buttons["bookmark.sort"].tap(); app.buttons["名称降序"].firstMatch.tap()
        app.buttons["bookmark.mode"].tap(); app.buttons["随机播放"].firstMatch.tap()
        app.buttons["bookmark.save"].tap()
        XCTAssertTrue(pin.waitForExistence(timeout: 5)); XCTAssertTrue(pin.label.contains("家庭常看"))
        pin.swipeLeft(); app.buttons["取消固定"].tap()
        app.buttons["完成"].tap()
        revealLibraryAction("directory.pin", in: app)
        XCTAssertEqual(app.buttons["directory.pin"].label, "固定此目录")
        app.buttons["sources.open"].tap()
        let fixture = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", fixtureName)).firstMatch
        XCTAssertTrue(fixture.waitForExistence(timeout: 8))
        fixture.swipeLeft(); app.buttons["移除"].tap(); app.buttons["同时删除此来源的离线影片"].firstMatch.tap()
        if UIDevice.current.userInterfaceIdiom == .pad { app.staticTexts["媒体库"].firstMatch.tap() }
        else { app.buttons["完成"].tap() }
    }

    @MainActor func testScopedSearchAndPersonalLibrary() throws {
        let fixtureURL = URL(string: "http://127.0.0.1:8768/debug/metrics")!
        guard (try? Data(contentsOf: fixtureURL)) != nil else {
            throw XCTSkip("Run Scripts/fixture_server.py to test scoped search and history")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.buttons["sources.open"].tap()
        app.buttons["sources.add"].tap()
        let name = app.textFields["名称（可选）"]
        if !name.waitForExistence(timeout: 5), app.buttons["sources.add"].isHittable { app.buttons["sources.add"].tap() }
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let fixtureName = "Glide Queue Fixture " + String(UUID().uuidString.prefix(6))
        name.tap(); name.typeText(fixtureName)
        let address = app.textFields["服务器地址"]
        address.tap(); address.typeText("http://127.0.0.1:8768/mock/jellyfin")
        let username = app.textFields["用户名"]
        username.tap(); username.typeText("demo")
        let password = app.secureTextFields["密码"]
        password.tap(); password.typeText("demo\n")
        app.buttons["sources.connect"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 15))
        app.buttons["完成"].tap()
        let folder = app.buttons["folder.fixture-library"]
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        folder.tap()
        XCTAssertTrue(app.buttons["folder.fixture-parent"].waitForExistence(timeout: 8))
        if !app.textFields["library.search"].exists, app.buttons["library.search.open"].exists { app.buttons["library.search.open"].tap() }
        let search = app.textFields["library.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        for _ in 0..<3 {
            search.tap()
            if app.keyboards.firstMatch.waitForExistence(timeout: 2) { break }
        }
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Search field should have keyboard focus before typing")
        search.typeText("Fixture C\n")
        XCTAssertTrue(app.buttons["video.demo2"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["video.demo0"].exists)
        let card = app.buttons["video.demo2"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        for _ in 0..<3 { if card.isHittable { break }; app.swipeUp() }
        card.tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        XCTAssertTrue(canvas.label.contains("Fixture C"))
        XCTAssertTrue(app.staticTexts["1 / 1"].exists, "Search playback must use the filtered queue")
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 15))
        app.buttons["播放设置"].tap()
        XCTAssertTrue(app.buttons["视频信息"].waitForExistence(timeout: 5))
        app.buttons["视频信息"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "AVPlayer")).firstMatch.waitForExistence(timeout: 5), "Remote Jellyfin feed should use the native player")
        app.buttons["完成"].tap()
        app.buttons["暂停"].tap()
        let beforeSeek = app.staticTexts["player.elapsed"].label
        app.descendants(matching: .any)["player.seekBar"].firstMatch.movePlaybackThumb(to: 0.35)
        let seekCompleted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", beforeSeek), object: app.staticTexts["player.elapsed"])
        XCTAssertEqual(XCTWaiter.wait(for: [seekCompleted], timeout: 8), .completed, "Native Jellyfin playback must react to slider seeking")
        app.buttons["播放设置"].tap(); app.buttons["收藏视频"].tap()
        app.buttons["返回片库"].tap()
        app.tabBars.buttons["珍藏"].tap(); app.descendants(matching: .any)["personal.mode"].firstMatch.buttons["历史"].tap()
        let history = app.buttons["personal.video.demo2"]
        XCTAssertFalse(history.exists, "Browsing playback must not create a history entry")
        app.segmentedControls.buttons["收藏"].tap()
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        app.tabBars.buttons["片库"].tap()
        app.terminate(); app.launch()
        app.tabBars.buttons["珍藏"].tap(); app.descendants(matching: .any)["personal.mode"].firstMatch.buttons["历史"].tap()
        app.segmentedControls.buttons["收藏"].tap()
        XCTAssertTrue(history.waitForExistence(timeout: 5), "Favorite survives app relaunch")
        history.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        XCTAssertTrue(canvas.label.contains("Fixture C"))
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 15))
        app.buttons["暂停"].tap()
        app.buttons["返回片库"].tap()
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.swipeLeft(); app.buttons["取消收藏"].tap()
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: history)
        XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 5), .completed)
        app.tabBars.buttons["片库"].tap()
        app.terminate(); app.launch()
        app.tabBars.buttons["珍藏"].tap(); app.descendants(matching: .any)["personal.mode"].firstMatch.buttons["历史"].tap()
        XCTAssertFalse(history.exists)
        app.segmentedControls.buttons["收藏"].tap(); XCTAssertFalse(history.exists)
        app.tabBars.buttons["片库"].tap()
        app.buttons["sources.open"].tap()
        let fixture = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", fixtureName)).firstMatch
        fixture.swipeLeft(); app.buttons["移除"].tap(); app.buttons["同时删除此来源的离线影片"].firstMatch.tap(); app.buttons["完成"].tap()
    }

    @MainActor func testFolderFirstLibraryAndRestoration() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DAV_FIXTURE"] == "1" else {
            throw XCTSkip("Run Scripts/fixture_server.py and set GLIDE_DAV_FIXTURE=1")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "-controlsDelay", "30"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        func snapshot(_ name: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = "Professional Family " + name; image.lifetime = .keepAlways; add(image)
        }
        let folder = app.buttons["folder.fixture-library"]
        for _ in 0..<5 {
            if folder.exists && folder.isHittable { break }
            if app.buttons["directory.back"].exists { app.buttons["directory.back"].tap() }
            else if app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
            else { app.scrollViews.firstMatch.swipeUp() }
        }
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        snapshot("00 libraries")
        folder.tap()
        let parent = app.buttons["folder.fixture-parent"]
        XCTAssertTrue(parent.waitForExistence(timeout: 10))
        XCTAssertFalse(app.segmentedControls["library.contentView"].exists)
        XCTAssertFalse(app.buttons["video.demo0"].exists)
        XCTAssertTrue(app.buttons["directory.play"].isHittable)
        snapshot("01 folders")
        parent.tap()
        let leaf = app.buttons["folder.fixture-leaf"]
        XCTAssertTrue(leaf.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["video.demo0"].exists)
        revealLibraryAction("directory.refresh", in: app)
        app.buttons["directory.refresh"].tap()
        XCTAssertTrue(leaf.waitForExistence(timeout: 10))
        leaf.tap()
        let card = app.buttons["video.demo0"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertFalse(leaf.exists)
        snapshot("02 media")
        app.terminate()
        app.launchArguments = ["-controlsDelay", "30"]
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        for target in [leaf, parent, folder] {
            app.buttons["directory.back"].tap()
            XCTAssertTrue(target.waitForExistence(timeout: 10))
            XCTAssertFalse(card.exists)
        }
    }

    @MainActor func testRecursiveDirectoryPlaybackModes() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DAV_FIXTURE"] == "1" else {
            throw XCTSkip("Run Scripts/fixture_server.py and set GLIDE_DAV_FIXTURE=1")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        app.buttons["sources.open"].tap()
        app.buttons["sources.add"].tap()
        let name = app.textFields["名称（可选）"]
        if !name.waitForExistence(timeout: 5), app.buttons["sources.add"].isHittable { app.buttons["sources.add"].tap() }
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let fixtureName = "Glide Queue Fixture " + String(UUID().uuidString.prefix(6))
        name.tap(); name.typeText(fixtureName)
        let address = app.textFields["服务器地址"]
        address.tap(); address.typeText("http://127.0.0.1:8768/mock/jellyfin")
        let username = app.textFields["用户名"]
        username.tap(); username.typeText("demo")
        let password = app.secureTextFields["密码"]
        password.tap(); password.typeText("demo\n")
        app.buttons["sources.connect"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 15))
        app.buttons["完成"].tap()
        let folder = app.buttons["folder.fixture-library"]
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        folder.tap()
        XCTAssertTrue(app.buttons["folder.fixture-parent"].waitForExistence(timeout: 8))
        app.buttons["directory.play"].tap()
        let canvas = app.otherElements["player.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        let expandedQueue = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1 / 3"), object: app.buttons["player.queue"].firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [expandedQueue], timeout: 12), .completed, "Both pages of descendant videos must be collected")
        XCTAssertTrue(canvas.label.contains("Fixture A"))
        let advanced = NSPredicate(format: "label CONTAINS %@", "Fixture B")
        expectation(for: advanced, evaluatedWith: canvas)
        waitForExpectations(timeout: 25)
        if !app.buttons["返回片库"].exists { canvas.tap() }
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 15))
        app.buttons["暂停"].tap()
        let title = canvas.label
        let mode = app.buttons["player.mode"]
        mode.tap()
        XCTAssertEqual(canvas.label, title, "Switching mode must not restart or change the current video")
        XCTAssertTrue(mode.label.contains("随机播放"))
        app.buttons["下一个视频"].tap()
        XCTAssertNotEqual(canvas.label, title)
        if !app.buttons["上一个视频"].exists { canvas.tap() }
        app.buttons["上一个视频"].tap()
        XCTAssertEqual(canvas.label, title)
        if !app.buttons["返回片库"].exists { canvas.tap() }
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 10))
        app.buttons["暂停"].tap()
        XCTAssertFalse(app.buttons["player.quality"].exists)
        XCTAssertFalse(app.staticTexts["暂时无法播放"].exists)
        app.buttons["返回片库"].tap()
        XCTAssertTrue(app.segmentedControls.buttons["随机播放"].isSelected)
        app.segmentedControls.buttons["顺序播放"].tap()
        app.buttons["sources.open"].tap()
        let fixture = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", fixtureName)).firstMatch
        fixture.swipeLeft(); app.buttons["移除"].tap(); app.buttons["同时删除此来源的离线影片"].firstMatch.tap(); app.buttons["完成"].tap()
    }

    /// Synthetic loopback media only; records the redesigned hierarchy and one-tap controls.
    @MainActor func testProfessionalMediaLayout() async throws {
        guard (try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8768/debug/metrics")!)) != nil else {
            throw XCTSkip("Run the standard Scripts/fixture_server.py for the professional layout review")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["--glide-jellyfin-fixture", "-controlsDelay", "60", "-glideQAStartPaused", "YES", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO"]
        app.launch()
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "Professional " + name; attachment.lifetime = .keepAlways; add(attachment)
        }
        func open(_ button: XCUIElement, until target: XCUIElement) {
            for _ in 0..<3 {
                if target.exists && target.isHittable { return }
                if button.isHittable { button.tap() }
                if target.waitForExistence(timeout: 4), target.isHittable { return }
            }
            XCTAssertTrue(target.exists && target.isHittable)
        }
        func destination(phone: String, tablet: String) {
            let tab = app.tabBars.buttons[phone]
            if tab.exists { tab.tap(); return }
            let sidebarTitle = app.staticTexts[tablet].firstMatch
            if !sidebarTitle.isHittable {
                let toggle = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS[c] %@", "边栏", "sidebar")).firstMatch
                if toggle.exists { toggle.tap() }
            }
            XCTAssertTrue(sidebarTitle.waitForExistence(timeout: 5)); sidebarTitle.tap()
        }
        await openProfessionalMovieCatalog(app)
        XCTAssertTrue(app.buttons["catalog.sort"].exists)
        capture("01 Catalog")
        open(app.buttons["catalog.demo0"], until: app.buttons["detail.play"])
        let audio = app.buttons["detail.audio"], subtitle = app.buttons["detail.subtitle"]
        XCTAssertTrue(audio.waitForExistence(timeout: 10)); XCTAssertTrue(subtitle.exists)
        XCTAssertGreaterThanOrEqual(audio.frame.height, 44); XCTAssertGreaterThanOrEqual(subtitle.frame.height, 44)
        XCTAssertGreaterThanOrEqual(app.buttons["detail.play"].frame.height, 44)
        XCTAssertTrue(app.buttons["detail.play"].isHittable, "Primary playback stays reachable without scrolling")
        XCTAssertTrue(app.staticTexts["媒体信息"].exists, "Available server metadata is grouped instead of mixed into track titles")
        capture("02 Detail")
        let favorite = app.buttons["detail.favorite"]
        if !favorite.label.contains("已收藏") { favorite.tap() }
        audio.tap()
        let longAudio = "English DD_2.0 · Dolby Digital+ · Stereo · Original commentary track"
        XCTAssertTrue(app.buttons[longAudio].waitForExistence(timeout: 5))
        capture("03 Audio Tracks")
        app.buttons["服务器默认"].tap()
        subtitle.tap()
        XCTAssertTrue(app.buttons["关闭字幕"].waitForExistence(timeout: 5))
        capture("04 Subtitle Tracks")
        app.buttons["服务器默认"].tap()
        playFixtureFromBeginning(app)
        let canvas = app.otherElements["player.canvas"]
        let displayed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)
        let result = await XCTWaiter.fulfillment(of: [displayed], timeout: 20)
        XCTAssertEqual(result, .completed)
        if app.buttons["暂停"].isHittable { app.buttons["暂停"].tap() }
        if !app.descendants(matching: .any)["player.quick.speed"].isHittable { canvas.tap() }
        let quickSpeed = app.descendants(matching: .any)["player.quick.speed"]
        XCTAssertTrue(quickSpeed.waitForExistence(timeout: 5)); XCTAssertTrue(quickSpeed.isHittable)
        XCTAssertTrue(app.descendants(matching: .any)["player.quick.audio"].exists); XCTAssertTrue(app.descendants(matching: .any)["player.quick.subtitle"].exists)
        capture("05 Player")
        quickSpeed.tap()
        XCTAssertTrue(app.buttons["1.25×"].waitForExistence(timeout: 5)); capture("06 Quick Speed")
        app.buttons["1.25×"].tap()
        let quickAudio = app.descendants(matching: .any)["player.quick.audio"]
        if quickAudio.isEnabled {
            quickAudio.tap()
            let audioOption = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "player.audio.")).firstMatch
            XCTAssertTrue(audioOption.waitForExistence(timeout: 5)); capture("07 Quick Audio")
            audioOption.tap()
        } else {
            XCTAssertEqual(quickAudio.value as? String, "无可切换音轨")
            capture("07 Audio Availability")
        }
        app.descendants(matching: .any)["player.quick.subtitle"].tap()
        let subtitlesOff = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "关闭字幕")).firstMatch
        XCTAssertTrue(subtitlesOff.waitForExistence(timeout: 5))
        capture("08 Quick Subtitles")
        subtitlesOff.tap()
        app.buttons["播放设置"].tap()
        XCTAssertTrue(app.buttons["player.settings.done"].waitForExistence(timeout: 5)); capture("09 Playback Settings")
        app.buttons["player.settings.done"].tap()
        app.buttons["返回片库"].tap()
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 5))
        destination(phone: "我的", tablet: "收藏与继续观看")
        let mode = app.descendants(matching: .any)["personal.mode"].firstMatch
        XCTAssertTrue(mode.waitForExistence(timeout: 5)); mode.buttons["收藏"].tap()
        XCTAssertTrue(app.buttons["personal.video.demo0"].waitForExistence(timeout: 5)); capture("10 Personal")
        destination(phone: "离线", tablet: "离线下载")
        XCTAssertTrue(app.staticTexts["downloads.storage"].waitForExistence(timeout: 5)); capture("11 Downloads")
        destination(phone: "设置", tablet: "设置")
        XCTAssertTrue(app.staticTexts["声音与字幕"].waitForExistence(timeout: 5)); capture("12 Settings")
    }

    @MainActor func testProfessionalMediaAccessibilityLayout() async throws {
        guard (try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8768/debug/metrics")!)) != nil else {
            throw XCTSkip("Run the standard Scripts/fixture_server.py for the accessibility layout review")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["--glide-jellyfin-fixture", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-controlsDelay", "60"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        XCUIDevice.shared.orientation = .portrait
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "Professional AX " + name; attachment.lifetime = .keepAlways; add(attachment)
        }
        func reveal(_ element: XCUIElement) {
            for _ in 0..<10 {
                if element.exists && element.isHittable { return }
                app.scrollViews.firstMatch.swipeUp()
            }
            XCTAssertTrue(element.exists && element.isHittable)
        }
        await openProfessionalMovieCatalog(app)
        let movie = app.buttons["catalog.demo0"]
        XCTAssertTrue(movie.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(movie.frame.width, app.windows.firstMatch.frame.width * 0.5, "Accessibility sizes use a single horizontal media row")
        capture("01 Catalog")
        movie.tap()
        let play = app.buttons["detail.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 10)); XCTAssertTrue(play.isHittable)
        XCTAssertGreaterThanOrEqual(play.frame.height, 44)
        capture("02 Detail")
        let audio = app.buttons["detail.audio"]
        reveal(audio); XCTAssertGreaterThanOrEqual(audio.frame.height, 44)
        audio.tap()
        XCTAssertTrue(app.buttons["服务器默认"].waitForExistence(timeout: 5)); capture("03 Audio Tracks")
        app.buttons["服务器默认"].tap()
        let subtitle = app.buttons["detail.subtitle"]
        reveal(subtitle); XCTAssertGreaterThanOrEqual(subtitle.frame.height, 44)
        XCTAssertTrue(play.isHittable, "Playback remains available after scrolling metadata")
        capture("04 Language Controls")
    }

    @MainActor func testProfessionalCatalogScroll() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_DESIGN_FIXTURE"] == "1" else {
            throw XCTSkip("Run the dense local catalog with GLIDE_DESIGN_FIXTURE=1")
        }
        func metrics() async throws -> [String: Int] {
            let (data, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8768/debug/metrics")!)
            return try JSONDecoder().decode([String: Int].self, from: data)
        }
        guard let initialMetrics = try? await metrics(), initialMetrics["design_fixture"] == 1 else {
            throw XCTSkip("The loopback server must also use GLIDE_DESIGN_FIXTURE=1")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["--glide-jellyfin-fixture", "-controlsDelay", "60"]
        app.launch()
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = "Professional Scroll " + name; attachment.lifetime = .keepAlways; add(attachment)
        }
        func frameValues(_ frame: CGRect) -> [String: Double] {
            ["x": Double(frame.minX), "y": Double(frame.minY), "width": Double(frame.width), "height": Double(frame.height)]
        }
        await openProfessionalMovieCatalog(app)
        let first = app.buttons["catalog.demo0"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["38 部电影"].exists, "The stress catalog contains the two original titles and 36 authored samples")
        let firstIdentifier = first.identifier
        let firstFrame = first.frame
        let beforePoster = try await metrics()
        capture("01 First Card")
        var afterPoster = beforePoster
        for _ in 0..<40 {
            afterPoster = try await metrics()
            if afterPoster["design_first_poster_delivered", default: 0] > 0 { break }
            try await Task.sleep(for: .milliseconds(250))
        }
        XCTAssertGreaterThan(afterPoster["design_first_poster_delivered", default: 0], 0, "The authored poster response must finish")
        // Allow the completed image response to be applied by the next render pass.
        try await Task.sleep(for: .milliseconds(250))
        let loadedFrame = first.frame
        XCTAssertEqual(loadedFrame.width, firstFrame.width, accuracy: 1)
        XCTAssertEqual(loadedFrame.height, firstFrame.height, accuracy: 1)
        XCTAssertEqual(loadedFrame.minY, firstFrame.minY, accuracy: 2, "Artwork replacement must preserve the card layout")
        capture("02 Poster Loaded")
        let scroll = app.scrollViews.firstMatch
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ OR identifier == %@ OR identifier == %@", "catalog.design-", "catalog.demo0", "catalog.broken"))
        var seen = Set<String>()
        func recordVisibleCards() {
            let viewport = scroll.frame
            for card in cards.allElementsBoundByIndex {
                if card.frame.intersects(viewport), card.isHittable { seen.insert(card.identifier) }
            }
        }
        recordVisibleCards()
        for _ in 0..<10 { scroll.swipeUp(); recordVisibleCards() }
        XCTAssertGreaterThanOrEqual(seen.count, 24, "Scrolling exposes multiple pages rather than recycling two fixture cards")
        capture("03 Lower Catalog")
        for _ in 0..<12 {
            if first.exists && first.isHittable { break }
            scroll.swipeDown()
        }
        XCTAssertTrue(first.exists && first.isHittable)
        XCTAssertEqual(first.frame.width, firstFrame.width, accuracy: 1)
        XCTAssertEqual(first.frame.height, firstFrame.height, accuracy: 1)
        capture("04 Returned To Beginning")
        // Select a middle-page title by stable identity, independent of its translated name.
        scroll.swipeUp(); scroll.swipeUp()
        let viewport = scroll.frame
        let middle = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "catalog.design-")).allElementsBoundByIndex.first {
            $0.isHittable && $0.frame.minY >= viewport.minY + 4 && $0.frame.maxY <= viewport.maxY - 4
        }
        let selected = try XCTUnwrap(middle, "A complete card from the authored dense catalog must be reachable")
        let selectedID = selected.identifier
        let anchorFrame = selected.frame
        let mediaID = String(selectedID.dropFirst("catalog.".count))
        let detailPath = "/mock/jellyfin/Users/fixture-user/Items/" + mediaID
        let posterPath = "/mock/jellyfin/Items/" + mediaID + "/Images/Primary"
        func backToCatalog() {
            let namedBack = app.navigationBars.buttons["Fixture Movies"]
            if namedBack.exists && namedBack.isHittable { namedBack.tap() }
            else { app.navigationBars.element(boundBy: app.navigationBars.count - 1).buttons.element(boundBy: 0).tap() }
        }
        selected.tap()
        let play = app.buttons["detail.play"]
        let firstDetailReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: play)
        let firstDetailResult = await XCTWaiter.fulfillment(of: [firstDetailReady], timeout: 10)
        XCTAssertEqual(firstDetailResult, .completed)
        let firstVisit = try await metrics()
        backToCatalog()
        let anchor = app.buttons[selectedID]
        XCTAssertTrue(anchor.waitForExistence(timeout: 5)); XCTAssertTrue(anchor.isHittable)
        let restoredFrame = anchor.frame
        XCTAssertLessThan(abs(restoredFrame.minY - anchorFrame.minY), max(44, anchorFrame.height + 18), "Returning from detail preserves the browsed row")
        capture("05 Detail Return Anchor")
        anchor.tap()
        let repeatedDetailReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: play)
        let repeatedDetailResult = await XCTWaiter.fulfillment(of: [repeatedDetailReady], timeout: 10)
        XCTAssertEqual(repeatedDetailResult, .completed)
        let repeatedVisit = try await metrics()
        XCTAssertEqual(repeatedVisit[detailPath, default: 0], firstVisit[detailPath, default: 0], "Repeated entry uses cached detail metadata")
        XCTAssertEqual(repeatedVisit[posterPath, default: 0], firstVisit[posterPath, default: 0], "Repeated entry reuses the decoded or disk-cached poster")
        backToCatalog()
        XCTAssertTrue(anchor.waitForExistence(timeout: 5)); XCTAssertTrue(anchor.isHittable)
        let result: [String: Any] = [
            "catalogTotal": 38, "distinctVisibleCards": seen.count,
            "posterPendingPhaseObserved": beforePoster["design_first_poster_delivered", default: 0] == 0,
            "firstCard": firstIdentifier, "firstFrame": frameValues(firstFrame), "loadedFrame": frameValues(loadedFrame),
            "anchor": selectedID, "anchorBefore": frameValues(anchorFrame), "anchorAfter": frameValues(restoredFrame),
            "detailRequestsAfterFirstVisit": firstVisit[detailPath, default: 0], "detailRequestsAfterRepeatedVisit": repeatedVisit[detailPath, default: 0],
            "posterRequestsAfterFirstVisit": firstVisit[posterPath, default: 0], "posterRequestsAfterRepeatedVisit": repeatedVisit[posterPath, default: 0]
        ]
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "Professional catalog scroll measurements"; attachment.lifetime = .keepAlways; add(attachment)
    }

    /// Source selection restores its saved directory; accept either the library root or catalog.
    @MainActor private func playFixtureFromBeginning(_ app: XCUIApplication) {
        let primary = app.buttons["detail.play"]
        XCTAssertTrue(primary.waitForExistence(timeout: 10))
        let restart = app.buttons["从头播放"]
        if restart.exists {
            restart.tap()
        } else {
            XCTAssertTrue(primary.label.contains("开始播放"))
            primary.tap()
        }
    }

    @MainActor private func openProfessionalMovieCatalog(_ app: XCUIApplication) async {
        // iPad exposes the top navigation outside the phone's tab bar.
        let library = app.buttons["片库"].firstMatch
        if library.waitForExistence(timeout: 5), !library.isSelected { library.tap() }
        let movie = app.buttons["catalog.demo0"]
        let folder = app.buttons["folder.fixture-movies"]
        let sort = app.buttons["catalog.sort"]
        let root = app.buttons["sources.open"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            movie.exists || folder.exists || sort.exists || root.exists
        }, object: app)
        let result = await XCTWaiter.fulfillment(of: [ready], timeout: 20)
        XCTAssertEqual(result, .completed)
        if movie.exists && movie.isHittable { return }
        if sort.exists {
            for _ in 0..<8 {
                if movie.exists && movie.isHittable { return }
                app.scrollViews.firstMatch.swipeDown()
            }
            let libraryRoot = app.buttons["媒体库"]
            if libraryRoot.exists && libraryRoot.isHittable { libraryRoot.tap() }
        }
        // Root directories are lazy; the movie library can be below the fold at AX sizes.
        for _ in 0..<10 {
            if folder.waitForExistence(timeout: 1), folder.isHittable { break }
            app.scrollViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(folder.exists && folder.isHittable); folder.tap()
        XCTAssertTrue(movie.waitForExistence(timeout: 10))
    }

    @MainActor func testStageSettingsAndDiagnostics() throws {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launch()
        openV2Settings(app)
        for title in ["声音与字幕","下载与存储"] {
            let header=app.staticTexts[title]
            for _ in 0..<6 { if header.exists { break };app.swipeUp() }
            XCTAssertTrue(header.exists,app.debugDescription)
        }
        let diagnostics = app.buttons["最近一次播放诊断"]
        for _ in 0..<4 { if diagnostics.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(diagnostics.isHittable)
        diagnostics.tap()
        XCTAssertTrue(app.buttons["diagnostic.share"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["播放诊断"].exists)
    }

    @MainActor func testCleanupLocalFixtures() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_CLEANUP_FIXTURES"] == "1" else {
            throw XCTSkip("Opt-in cleanup of local integration-test sources only")
        }
        let app = XCUIApplication()
        app.launch()
        if !app.buttons["sources.open"].exists, app.buttons["媒体库"].exists { app.buttons["媒体库"].tap() }
        XCTAssertTrue(app.buttons["sources.open"].waitForExistence(timeout: 8))
        app.buttons["sources.open"].tap()
        let query = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@ AND label CONTAINS %@", "source.", "127.0.0.1:8768", "Fixture"))
        for _ in 0..<20 {
            guard query.firstMatch.waitForExistence(timeout: 2) else { break }
            let identifier = query.firstMatch.identifier
            let fixture = app.buttons[identifier]
            guard fixture.exists else { continue }
            fixture.swipeLeft(); app.buttons["移除"].tap(); app.buttons["同时删除此来源的离线影片"].firstMatch.tap()
            let removed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: fixture)
            XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: 5), .completed)
        }
        XCTAssertEqual(query.count, 0)
        let realServer = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "source.", "https://")).firstMatch
        if realServer.exists { realServer.tap() }
        else if app.buttons["完成"].exists { app.buttons["完成"].tap() }
    }

}

extension ZoetUITests {
    @MainActor private func mapApp(reset: Bool = true, player: Bool = true) throws -> XCUIApplication {
        guard ProcessInfo.processInfo.environment["GLIDE_MAP_FIXTURE"] == "1" else { throw XCTSkip("Authored video navigation only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-map-fixture", "-controlsDelay", "120", "-localPlaybackEngine", "avPlayer", "-selectedServer", "00000000-0000-0000-0000-000000000000"]
        if reset { app.launchArguments.append("--glide-map-reset") }
        if player { app.launchArguments += ["--glide-ui-audit", "--glide-ui-audit-player"] }
        app.launch(); return app
    }
    @MainActor private func waitForMapPlayer(_ app: XCUIApplication) {
        let canvas = app.otherElements["player.canvas"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 25), .completed)
    }
    @MainActor func testContentMapRefinementCacheAndActualSeek() throws {
        let app = try mapApp()
        waitForMapPlayer(app)
        if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
        app.buttons["player.navigation"].tap()
        let frame = app.buttons["map.frame.0"]
        XCTAssertTrue(frame.waitForExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: frame)], timeout: 15), .completed)
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Video Content Map"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["map.zoom.0"].tap()
        XCTAssertTrue(app.buttons["map.zoom.back"].waitForExistence(timeout: 5)); app.buttons["map.zoom.back"].tap()
        XCTAssertTrue(app.buttons["map.frame.0"].waitForExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: frame)], timeout: 10), .completed)
        app.buttons["map.frame.0"].tap()
        XCTAssertTrue(app.buttons["player.navigation"].waitForExistence(timeout: 10))
        waitForMapPlayer(app)
        XCTAssertFalse(app.staticTexts["player.error"].exists)
        app.buttons["暂停"].tap(); app.buttons["player.navigation"].tap()
        app.buttons["内容地图选项"].tap(); app.buttons["清理内容地图缓存"].tap()
        XCTAssertTrue(app.buttons["map.frame.0"].waitForExistence(timeout: 10))
        app.segmentedControls["map.mode"].buttons["章节"].tap()
        XCTAssertTrue(app.staticTexts["暂无章节"].waitForExistence(timeout: 5))
        app.buttons["map.done"].tap()
    }
    @MainActor func testMomentCreateRestartRenameOpenAndDelete() throws {
        let app = try mapApp()
        waitForMapPlayer(app)
        if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
        app.buttons["player.navigation"].tap()
        let create = app.buttons["map.saveMoment"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: create)], timeout: 15), .completed)
        create.tap()
        let name = app.textFields["moment.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5)); name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: (name.value as? String ?? "").count) + "生日时刻")
        app.buttons["moment.save"].tap()
        XCTAssertTrue(app.buttons["map.done"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["--glide-map-fixture", "-controlsDelay", "120", "-localPlaybackEngine", "avPlayer"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["珍藏"].waitForExistence(timeout: 10)); app.tabBars.buttons["珍藏"].tap()
        app.descendants(matching: .any)["personal.mode"].firstMatch.buttons["时刻"].tap()
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "moments.item.")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 8)); XCTAssertTrue(item.label.contains("生日时刻"))
        item.swipeLeft(); app.buttons["重命名"].tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5)); name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: (name.value as? String ?? "").count) + "旅行时刻")
        app.buttons["moment.save"].tap()
        XCTAssertTrue(item.waitForExistence(timeout: 5)); XCTAssertTrue(item.label.contains("旅行时刻"))
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Saved Video Moments"; shot.lifetime = .keepAlways; add(shot)
        item.tap(); waitForMapPlayer(app)
        XCTAssertFalse(app.staticTexts["player.error"].exists)
        app.buttons["返回时刻收藏"].tap()
        XCTAssertTrue(item.waitForExistence(timeout: 5)); item.swipeLeft(); app.buttons["删除"].tap()
        XCTAssertTrue(app.staticTexts["还没有时刻收藏"].waitForExistence(timeout: 5))
    }
    @MainActor func testNavigationProductionProbe() throws {
        let app = try mapApp(player: false)
        app.terminate(); app.launchArguments = ["--glide-map-probe", "-localPlaybackEngine", "avPlayer"]
        app.launch()
        let status = app.staticTexts["map.probe.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "内容地图与时刻验证通过"), object: status)], timeout: 55), .completed)
        XCTAssertEqual(app.staticTexts["map.probe.count"].label, "通过 14 项")
    }
    @MainActor func testJellyfinTrickplayAndChapterNavigation() async throws {
        let app = try mapApp(player: false)
        app.terminate(); app.launchArguments = ["--glide-map-fixture", "--glide-jellyfin-fixture", "--glide-v3-timing", "-controlsDelay", "120"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["片库"].waitForExistence(timeout: 15)); app.tabBars.buttons["片库"].tap()
        let movies = app.buttons["folder.fixture-movies"]
        let catalogBack = app.buttons["catalog.back"]
        let directoryBack = app.buttons["directory.back"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in movies.exists || catalogBack.exists || directoryBack.exists }, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        if catalogBack.exists { catalogBack.tap() }
        else if directoryBack.exists { app.buttons["媒体库"].tap() }
        XCTAssertTrue(movies.waitForExistence(timeout: 15)); movies.tap()
        XCTAssertTrue(app.buttons["catalog.demo0"].waitForExistence(timeout: 10))
        app.buttons["catalog.demo0"].tap()
        XCTAssertTrue(app.buttons["detail.play"].waitForExistence(timeout: 10)); app.buttons["detail.play"].tap()
        waitForMapPlayer(app)
        if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
        let seek = app.descendants(matching: .any)["player.seekBar"].firstMatch
        seek.movePlaybackThumb(to: 0.5, hold: 1.5)
        let preview = app.otherElements["player.canvas"].value as? String ?? ""
        XCTAssertTrue(preview.contains("previews=") && !preview.contains("previews=0;"), preview)
        app.buttons["player.navigation"].tap()
        let frame = app.buttons["map.frame.0"]
        XCTAssertTrue(frame.waitForExistence(timeout: 15))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: frame)], timeout: 15), .completed)
        XCTAssertTrue(app.staticTexts["map.status"].label.contains("服务器缩略图"))
        app.segmentedControls["map.mode"].buttons["章节"].tap()
        let chapter = app.buttons["map.chapter.chapter-1"]
        XCTAssertTrue(chapter.waitForExistence(timeout: 5))
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Jellyfin Chapters"; shot.lifetime = .keepAlways; add(shot)
        chapter.tap(); waitForMapPlayer(app)
        XCTAssertFalse(app.staticTexts["player.error"].exists)
        if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
        let navigation = app.buttons["player.navigation"]
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: navigation)], timeout: 20), .completed)
        navigation.tap()
        let saveMoment = app.buttons["map.saveMoment"]
        XCTAssertTrue(saveMoment.waitForExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: saveMoment)], timeout: 15), .completed)
        saveMoment.tap()
        let name = app.textFields["moment.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5)); name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: (name.value as? String ?? "").count) + "服务器时刻")
        app.buttons["moment.save"].tap()
        app.terminate(); app.launchArguments = ["--glide-map-fixture", "-controlsDelay", "120"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["珍藏"].waitForExistence(timeout: 10)); app.tabBars.buttons["珍藏"].tap()
        app.descendants(matching: .any)["personal.mode"].firstMatch.buttons["时刻"].tap()
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "moments.item.", "服务器时刻")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10)); saved.tap(); waitForMapPlayer(app)
        XCTAssertFalse(app.staticTexts["player.error"].exists)
    }
}


extension ZoetUITests {
    @MainActor func testConvertedASSBilingualTextNativeAndCompatibility() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_ASS_FIXTURE"] == "1" else { throw XCTSkip("Authored ASS-in-SRT reproduction only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        for engine in ["avPlayer", "vlc"] {
            app.launchArguments = ["--glide-ui-audit", "--glide-subtitle-fixture", "--glide-subtitle-reset", "--glide-ass-fixture", "-glideQAStartPaused", "YES", "-controlsDelay", "120", "-localPlaybackEngine", engine, "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO"]
            app.launch()
            let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.' AND identifier ENDSWITH 'ass-fallback.mp4'")).firstMatch
            XCTAssertTrue(video.waitForExistence(timeout: 20))
            video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
            let canvas = app.otherElements["player.canvas"]
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 20), .completed)
            let overlay = app.staticTexts["player.subtitle.overlay"]
            XCTAssertTrue(overlay.waitForExistence(timeout: 10))
            XCTAssertEqual(overlay.label, "原创中文测试\nOriginal bilingual caption.")
            XCTAssertFalse(overlay.label.contains("\\") || overlay.label.contains("{"))
            app.descendants(matching: .any)["player.seekBar"].firstMatch.movePlaybackThumb(to: 0.5, hold: 1)
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "第二句字幕\nSecond caption."), object: overlay)], timeout: 15), .completed)
            let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "ASS converted text " + engine; shot.lifetime = .keepAlways; add(shot)
            app.descendants(matching: .any)["player.quick.subtitle"].tap()
            let off = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "关闭字幕")).firstMatch
            XCTAssertTrue(off.waitForExistence(timeout: 5)); off.tap()
            XCTAssertFalse(overlay.exists)
            app.descendants(matching: .any)["player.quick.subtitle"].tap()
            app.buttons["player.subtitle.sidecar.ass-fallback.srt"].tap()
            XCTAssertTrue(overlay.waitForExistence(timeout: 10)); XCTAssertEqual(overlay.label, "第二句字幕\nSecond caption.")
            app.buttons["返回片库"].tap(); app.terminate()
        }
    }
    @MainActor func testOriginalASSStylesNativeAndCompatibility() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        for engine in ["avPlayer", "vlc"] {
            app.launchArguments = ["--glide-ui-audit", "--glide-subtitle-fixture", "--glide-subtitle-reset", "--glide-ass-style-fixture", "-glideQAStartPaused", "YES", "-controlsDelay", "120", "-localPlaybackEngine", engine, "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO"]
            app.launch()
            let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'video.' AND identifier ENDSWITH 'ass-style.mp4'")).firstMatch
            XCTAssertTrue(video.waitForExistence(timeout: 30))
            video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
            let canvas = app.otherElements["player.canvas"]
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "已显示画面"), object: canvas)], timeout: 25), .completed)
            app.descendants(matching: .any)["player.seekBar"].firstMatch.movePlaybackThumb(to: 0.1, hold: 1)
            func expectRendered() {
                XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "ASS已渲染"), object: canvas)], timeout: 15), .completed)
            }
            expectRendered()
            XCTAssertFalse(app.descendants(matching: .any)["player.subtitle.overlay"].exists)
            let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "Original ASS colours and fonts " + engine; shot.lifetime = .keepAlways; add(shot)
            app.descendants(matching: .any)["player.seekBar"].firstMatch.movePlaybackThumb(to: 0.2, hold: 1)
            expectRendered() // Static colour/drawing layers can be unchanged across a seek.

            app.descendants(matching: .any)["player.seekBar"].firstMatch.movePlaybackThumb(to: 0.5, hold: 1)
            expectRendered()
            let moved = XCTAttachment(screenshot: app.screenshot()); moved.name = "Original ASS motion " + engine; moved.lifetime = .keepAlways; add(moved)
            func selectSubtitle(_ identifier: String) {
                let shortcut = app.descendants(matching: .any)["player.quick.subtitle"].firstMatch
                let option = app.descendants(matching: .any)[identifier].firstMatch
                XCTAssertTrue(shortcut.waitForExistence(timeout: 5))
                // SwiftUI Menu can be reported as either Button or PopUpButton.
                // Tap its visible centre and wait for the actual menu item.
                shortcut.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                if !option.waitForExistence(timeout: 3) {
                    shortcut.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                }
                XCTAssertTrue(option.waitForExistence(timeout: 5))
                // Let XCTest scroll an overflowing native menu item into view.
                option.tap()
                XCTAssertTrue(option.waitForNonExistence(timeout: 5))
            }
            selectSubtitle("player.subtitle.off")
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "NOT (value CONTAINS %@)", "ASS已渲染"), object: canvas)], timeout: 8), .completed)
            selectSubtitle("player.subtitle.sidecar.ass-style.ass")
            expectRendered()
            app.buttons["返回片库"].tap(); app.terminate()
        }
    }
}


extension ZoetUITests {
    @MainActor private func clipApp(reset: Bool = true, probe: Bool = false, paused: Bool = false) throws -> XCUIApplication {
        guard ProcessInfo.processInfo.environment["GLIDE_CLIP_FIXTURE"] == "1" else { throw XCTSkip("Original clip fixture only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-clip-fixture", "-controlsDelay", "120", "-localPlaybackEngine", "avPlayer"] + (reset ? ["--glide-clip-reset"] : []) + (probe ? ["--glide-clip-probe"] : []) + (paused ? ["--glide-clip-start-paused"] : [])
        app.launch(); return app
    }
    @MainActor private func clipShot(_ name: String, app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
    @MainActor private func clipWaitLabel(_ element: XCUIElement, contains value: String, seconds: Double = 15) {
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", value), object: element)], timeout: seconds)
        if result != .completed { XCTFail("Expected \(value): " + XCUIApplication().debugDescription) }
    }
    @MainActor func testClipProductionContractProbe() throws {
        let app = try clipApp(probe: true), status = app.staticTexts["clips.probe.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@ OR label == %@", "验证通过", "验证失败"), object: status)], timeout: 120), .completed)
        XCTAssertEqual(status.label, "验证通过", app.debugDescription)
        clipShot("Clip Production Contract", app: app)
    }
    @MainActor func testClipCreatePreviewSaveAndRestart() throws {
        let app = try clipApp(paused: true)
        XCTAssertTrue(app.buttons["clips.demo"].waitForExistence(timeout: 15)); app.buttons["clips.demo"].tap()
        clipWaitLabel(app.otherElements["player.canvas"], contains: "已显示画面", seconds: 25)
        app.buttons["播放设置"].tap(); app.buttons["player.clip.create"].tap()
        let name = app.textFields["clip.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 15)); name.tap(); name.typeText("日落片段")
        if app.buttons["收起键盘"].exists { app.buttons["收起键盘"].tap() }
        else { name.typeText("\n") }
        let end = app.sliders["clip.endSlider"]
        for _ in 0..<4 { if end.exists && end.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(end.waitForExistence(timeout: 5)); end.adjust(toNormalizedSliderPosition: 0.5)
        unifiedTap(app.buttons["clip.preview"], app: app)
        XCTAssertTrue(app.staticTexts["clip.range"].waitForExistence(timeout: 15))
        clipWaitLabel(app.otherElements["player.canvas"].firstMatch, contains: "已显示画面", seconds: 15)
        clipShot("Clip Range Preview", app: app)
        app.buttons["clip.toggle"].tap()
        XCTAssertTrue(app.staticTexts["预览完成"].waitForExistence(timeout: 20))
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["clip.save"].waitForExistence(timeout: 10)); app.buttons["clip.save"].tap()
        XCTAssertTrue(app.buttons["返回片段集"].waitForExistence(timeout: 10)); app.buttons["返回片段集"].tap()
        app.terminate(); app.launchArguments.removeAll { $0 == "--glide-clip-reset" }; app.launch()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15)); field.tap(); field.typeText("日落片段")
        XCTAssertTrue(app.staticTexts["日落片段"].waitForExistence(timeout: 10))
        clipShot("Clip Saved after Relaunch", app: app)
    }
    @MainActor func testClipCollectionCursorAndFullVideoReturn() throws {
        let app = try clipApp()
        app.terminate(); app.launchArguments.append("--glide-clip-start-paused"); app.launch()
        XCTAssertTrue(app.buttons["clips.collection.11400000-0000-0000-0000-000000000001"].waitForExistence(timeout: 15))
        app.buttons["clips.collection.11400000-0000-0000-0000-000000000001"].tap()
        XCTAssertTrue(app.buttons["clips.playCollection"].waitForExistence(timeout: 10)); app.buttons["clips.playCollection"].tap()
        clipWaitLabel(app.otherElements["player.canvas"], contains: "已显示画面", seconds: 25)
        // Pause the first range so the manual switch and saved cursor are observable.
        if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
        app.buttons["下一个片段"].tap()
        clipWaitLabel(app.staticTexts["player.queuePosition"], contains: "片段 2 / 3")
        clipWaitLabel(app.otherElements["player.canvas"], contains: "已显示画面", seconds: 20)
        if app.buttons["暂停"].exists { app.buttons["暂停"].tap() }
        clipShot("Clip Collection Second Range", app: app)
        app.buttons["返回片段集"].tap()
        app.terminate(); app.launchArguments.removeAll { $0 == "--glide-clip-reset" }; app.launch()
        XCTAssertTrue(app.buttons["clips.collection.11400000-0000-0000-0000-000000000001"].waitForExistence(timeout: 15)); app.buttons["clips.collection.11400000-0000-0000-0000-000000000001"].tap()
        XCTAssertTrue(app.buttons["接着刷"].waitForExistence(timeout: 10)); app.buttons["接着刷"].tap()
        clipWaitLabel(app.staticTexts["player.queuePosition"], contains: "片段 2 / 3")
        app.buttons["clip.fullVideo"].tap()
        XCTAssertTrue(app.buttons["返回精彩片段"].waitForExistence(timeout: 15))
        clipWaitLabel(app.otherElements["player.canvas"], contains: "已显示画面", seconds: 25)
        XCTAssertFalse(app.staticTexts["clip.range"].exists)
        app.buttons["返回精彩片段"].tap()
        XCTAssertTrue(app.staticTexts["clip.range"].waitForExistence(timeout: 15))
        clipShot("Full Video Returns to Clip", app: app)
    }
}


extension ZoetUITests {
    @MainActor func testClipCollectionAutomaticallyFinishesAllRanges() throws {
        let app = try clipApp()
        let collection = app.buttons["clips.collection.11400000-0000-0000-0000-000000000001"]
        XCTAssertTrue(collection.waitForExistence(timeout: 15)); collection.tap()
        app.buttons["clips.playCollection"].tap()
        XCTAssertTrue(app.staticTexts["合集已刷完"].waitForExistence(timeout: 25))
        clipShot("Clip Collection Finished", app: app)
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["重新刷看"].waitForExistence(timeout: 10))
    }
    @MainActor func testClipCollectionCoverOrderRenameAndRemove() throws {
        let app = try clipApp()
        let collection = app.buttons["clips.collection.11400000-0000-0000-0000-000000000001"]
        XCTAssertTrue(collection.waitForExistence(timeout: 15)); collection.tap()
        let second = app.buttons["clips.entry.11400000-0000-0000-0000-000000000012"]
        unifiedTap(second, app: app) // A direct row starts playback; return to exercise the row menu.
        XCTAssertTrue(app.buttons["返回片段集"].waitForExistence(timeout: 10)); app.buttons["返回片段集"].tap()
        second.press(forDuration: 1.1); app.buttons["设为合集封面"].tap()
        XCTAssertEqual(second.value as? String, "合集封面")
        second.press(forDuration: 1.1); app.buttons["上移"].tap()
        let first = app.buttons["clips.entry.11400000-0000-0000-0000-000000000011"]
        XCTAssertLessThan(second.frame.minY, first.frame.minY)
        clipShot("Clip Collection Cover and Order", app: app)
        app.buttons["合集选项"].tap(); app.buttons["重命名"].tap()
        let field = app.alerts.textFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap()
        if let value = field.value as? String { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count)) }
        field.typeText("旅行精选"); app.alerts.buttons["保存"].tap()
        XCTAssertTrue(app.navigationBars["旅行精选"].waitForExistence(timeout: 10))
        second.press(forDuration: 1.1); app.buttons["从合集中移除"].tap()
        XCTAssertFalse(second.exists)
        app.buttons["合集选项"].tap(); app.buttons["删除合集"].tap(); app.buttons["删除合集"].tap()
        XCTAssertTrue(app.buttons["clips.item.11400000-0000-0000-0000-000000000012"].waitForExistence(timeout: 10))
        XCTAssertFalse(collection.exists)
    }
}

extension ZoetUITests {
    @MainActor func testHistoricalCoversWithExistingPrimary() async throws {
        try await checkHistoricalCovers(indexed: true)
    }

    @MainActor func testHistoricalCoversOnLegacyToolkit() async throws {
        try await checkHistoricalCovers(indexed: false)
    }

    @MainActor private func checkHistoricalCovers(indexed: Bool) async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_COVER_FIXTURE"] == "1" else { throw XCTSkip("Local cover fixture only") }
        continueAfterFailure = false
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8768/debug/cover")!)
        request.httpMethod = "POST"
        request.setValue("fixture-token", forHTTPHeaderField: "Authorization")
        request.httpBody = Data(#"{"state":"portrait","indexed":\#(indexed)}"#.utf8)
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 204)
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "--glide-ui-audit", "-appAppearance", "light"]
        app.launch()
        let root = app.buttons["folder.fixture-library"]
        let folder = app.buttons["folder.fixture-parent"], locked = app.buttons["folder.fixture-locked"]
        if root.waitForExistence(timeout: 6) { root.tap() }
        XCTAssertTrue(folder.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertTrue(locked.waitForExistence(timeout: 8))
        // A landscape frame is letterboxed at this height. The upright demo
        // frame fills the top centre with dark teal, even on a fresh install.
        func isPortrait(_ tile: XCUIElement) -> Bool {
            guard let image = tile.screenshot().image.cgImage else { return false }
            let width = CGFloat(image.width)
            guard let sample = image.cropping(to: CGRect(x: width * 0.45, y: width * 0.2,
                                                         width: width * 0.1, height: width * 0.1)) else { return false }
            var color = [UInt8](repeating: 0, count: 4)
            return color.withUnsafeMutableBytes { bytes in
                guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                              bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                return bytes[0] < 130 && Int(bytes[1]) - Int(bytes[0]) > 15
            }
        }
        let until = Date().addingTimeInterval(14)
        while Date() < until, !isPortrait(folder) { try await Task.sleep(for: .milliseconds(500)) }
        workspaceShot(indexed ? "Historical folder index" : "Legacy rotated folder", app)
        XCTAssertTrue(isPortrait(folder))
        XCTAssertFalse(isPortrait(locked))
        func counts() async throws -> (lookups: Int, previews: Int, originals: Int) {
            let (data, _) = try await URLSession.shared.data(from: URL(string:"http://127.0.0.1:8768/debug/metrics")!)
            let metrics = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String:Any])
            let item = indexed ? "historic" : "demo2"
            return (metrics[indexed ? "historyLookups" : "coverChecks"] as? Int ?? 0,
                    metrics["/mock/jellyfin/GlideToolkit/Items/\(item)/RotationPreview"] as? Int ?? 0,
                    metrics["/mock/jellyfin/Items/fixture-parent/Images/Primary"] as? Int ?? 0)
        }
        if indexed {
            let initial = try await counts()
            revealLibraryAction("directory.refresh", in: app)
            app.buttons["directory.refresh"].tap()
            let until = Date().addingTimeInterval(8)
            var refreshed = try await counts()
            while refreshed.lookups == initial.lookups, Date() < until {
                try await Task.sleep(for: .milliseconds(150))
                refreshed = try await counts()
            }
            XCTAssertGreaterThan(refreshed.lookups, initial.lookups)
            XCTAssertTrue(folder.waitForExistence(timeout: 8))
            XCTAssertTrue(isPortrait(folder))
            XCTAssertEqual(refreshed.previews, initial.previews)
            XCTAssertEqual(refreshed.originals, initial.originals)
        }
        app.terminate()
        let before = try await counts()
        XCTAssertGreaterThan(before.lookups, 0)
        XCTAssertGreaterThan(before.previews, 0)

        // Keep the directory list online, but fail both revision lookup and
        // preview download. No in-memory image or original poster can help.
        request.httpBody = Data(#"{"state":"portrait","indexed":\#(indexed),"offline":true}"#.utf8)
        let (_, offline) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((offline as? HTTPURLResponse)?.statusCode, 204)
        app.launchArguments.append("--glide-keep-cover-cache")
        app.launch()
        if !folder.waitForExistence(timeout: 3), root.waitForExistence(timeout: 6) { root.tap() }
        XCTAssertTrue(folder.waitForExistence(timeout: 10), app.debugDescription)
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline, !isPortrait(folder) { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(isPortrait(folder))
        XCTAssertFalse(isPortrait(locked))
        workspaceShot(indexed ? "Persisted folder after restart" : "Persisted legacy folder after restart", app)
        let after = try await counts()
        XCTAssertGreaterThan(after.lookups, before.lookups)
        XCTAssertEqual(after.previews, before.previews)
        XCTAssertEqual(after.originals, before.originals)
        request.httpBody = Data(#"{"state":"portrait","indexed":\#(indexed)}"#.utf8)
        _ = try await URLSession.shared.data(for: request)
    }

    @MainActor func testFolderCoverTracksRotationAndRestore() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_COVER_FIXTURE"] == "1" else { throw XCTSkip("Local cover fixture only") }
        continueAfterFailure = false
        func direction(_ state: String) async throws {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:8768/debug/cover")!)
            request.httpMethod = "POST"
            request.setValue("fixture-token", forHTTPHeaderField: "Authorization")
            request.httpBody = try JSONEncoder().encode(["state": state])
            let (_, response) = try await URLSession.shared.data(for: request)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 204)
        }
        try await direction("original")
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "--glide-ui-audit", "-appAppearance", "light"]
        app.launch()
        let folder = app.buttons["folder.fixture-library"]
        if !folder.waitForExistence(timeout: 4), app.buttons["directory.path"].waitForExistence(timeout: 8) {
            app.buttons["directory.path"].tap()
            app.buttons["directory.jump.0"].tap()
        }
        XCTAssertTrue(folder.waitForExistence(timeout: 20), app.debugDescription)
        try await Task.sleep(for: .seconds(2))
        let original = folder.screenshot().pngRepresentation
        workspaceShot("Folder original", app)
        try await direction("rotated")
        let limit = Date().addingTimeInterval(48)
        while Date() < limit, folder.screenshot().pngRepresentation == original {
            try await Task.sleep(for: .seconds(1))
        }
        let rotated = folder.screenshot().pngRepresentation
        XCTAssertNotEqual(original, rotated)
        workspaceShot("Folder rotated", app)
        try await direction("restored")
        let end = Date().addingTimeInterval(48)
        while Date() < end, folder.screenshot().pngRepresentation != original {
            try await Task.sleep(for: .seconds(1))
        }
        XCTAssertEqual(folder.screenshot().pngRepresentation, original)
        workspaceShot("Folder restored", app)
        let (data, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8768/debug/metrics")!)
        let metrics = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertGreaterThanOrEqual(metrics["/mock/jellyfin/GlideToolkit/Items/demo2/RotationPreview"] as? Int ?? 0, 2)
    }
}

extension ZoetUITests {
    @MainActor func testNewLibraryConnectionShortcuts() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_FIRST_RUN_FIXTURE"] == "1" else { throw XCTSkip("Fresh QA bundle only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-appAppearance", "light"]
        app.launch()
        XCTAssertTrue(app.buttons["welcome.connect.jellyfin"].waitForExistence(timeout: 20), app.debugDescription)
        for id in ["jellyfin", "emby", "smb", "webDAV"] {
            XCTAssertTrue(app.buttons["welcome.connect." + id].isHittable)
        }
        workspaceShot("Connect first", app)
        app.buttons["welcome.connect.smb"].tap()
        XCTAssertTrue(app.textFields["sources.smbShare"].waitForExistence(timeout: 8), app.debugDescription)
        app.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(app.buttons["welcome.folder"].waitForExistence(timeout: 8))
    }
}

extension ZoetUITests {
    @MainActor func testWatchLineupStartsRequestedVideoAndReturns() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_V2_FIXTURE"] == "1" else { throw XCTSkip("Demo bundle only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-v2-preview", "-appAppearance", "light", "-controlsDelay", "120"]
        app.launch()
        let resume = app.buttons["workspace.resume.demo-0"]
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        XCTAssertTrue(resume.label.contains("00:04"))
        let favorite = app.buttons["watch.favorite"]
        let old = favorite.label
        favorite.tap()
        XCTAssertTrue(favorite.wait(for: \.label, toEqual: old == "收藏视频" ? "取消收藏" : "收藏视频", timeout: 4))
        favorite.tap()
        workspaceShot("Watch 204", app)
        let queue = app.navigationBars["播放队列"]
        workspaceOpen(app.buttons["播放队列"].firstMatch, until: queue)
        workspaceShot("Watch queue 204", app)
        let chosen = app.buttons["watch.queue.demo-1"].firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 6))
        chosen.tap()
        let canvas = app.otherElements["player.canvas"].firstMatch
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 25)
        XCTAssertTrue(app.buttons["上一个视频"].exists)
        XCTAssertTrue(app.buttons["下一个视频"].exists)
        workspaceShot("Watch playing second", app)
        let back = app.buttons["返回在看"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
    }

    @MainActor func testWatchRecentFolderReopensAfterRestart() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WORKSPACE_FIXTURE"] == "1" else { throw XCTSkip("Local fixture only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "--glide-ui-audit", "-appAppearance", "light"]
        app.launch()
        let root = app.buttons["folder.fixture-library"]
        let back = app.buttons["directory.back"]
        if !root.waitForExistence(timeout: 5), back.waitForExistence(timeout: 6) { back.tap() }
        XCTAssertTrue(root.waitForExistence(timeout: 12))
        root.tap()
        let videos = app.staticTexts.matching(NSPredicate(format: "label == %@", "3 个视频 · 包含子目录")).firstMatch
        XCTAssertTrue(videos.waitForExistence(timeout: 12))
        workspaceShot("Library directory 204", app)
        XCTAssertTrue(back.waitForExistence(timeout: 4))
        back.tap()
        XCTAssertTrue(root.waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(root.waitForExistence(timeout: 12))
        app.buttons.matching(identifier: "在看").firstMatch.tap()
        let place = app.buttons["watch.recent.Fixture Library"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 8))
        if !place.isHittable { app.swipeUp() }
        workspaceShot("Watch places 204", app)
        place.tap()
        XCTAssertTrue(videos.waitForExistence(timeout: 10))
        app.buttons["directory.back"].tap()
        XCTAssertTrue(root.waitForExistence(timeout: 10))
    }
}

extension ZoetUITests {
    @MainActor func testSourceRetryKeepsOtherTaskResults() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WORKSPACE_FIXTURE"] == "1" else { throw XCTSkip("Local fixture only") }
        func outage(_ enabled: Bool) async throws {
            var req = URLRequest(url: URL(string: "http://127.0.0.1:8768/debug/task-outage")!)
            req.httpMethod = "POST"
            req.httpBody = try JSONEncoder().encode(["enabled": enabled])
            let (_, response) = try await URLSession.shared.data(for: req)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 204)
        }
        try await outage(true)
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "--glide-ui-audit", "-appAppearance", "light"]
        openServerTasks(app)
        let retry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tasks.retry.")).firstMatch
        let failed = retry.waitForExistence(timeout: 18)
        try await outage(false)
        XCTAssertTrue(failed)
        guard failed else { return }
        let active = app.buttons["workspace.rotation.00000000-0000-0000-0000-000000000001"]
        XCTAssertTrue(active.waitForExistence(timeout: 6))
        workspaceShot("Source failure 204", app)
        retry.tap()
        XCTAssertTrue(retry.waitForNonExistence(timeout: 12))
        XCTAssertTrue(active.exists)
        workspaceShot("Source recovered 204", app)
    }
}

extension ZoetUITests {
    @MainActor private func openDemoPlayer(extra: [String] = []) throws -> XCUIApplication {
        guard ProcessInfo.processInfo.environment["GLIDE_V2_FIXTURE"] == "1" else { throw XCTSkip("Demo bundle only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-v2-preview", "--glide-v3-timing", "-appAppearance", "light", "-controlsDelay", "120",
                               "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", "", "-forcedSubtitlesOnly", "NO", "-localPlaybackEngine", "avPlayer"]
        app.launchArguments += extra
        app.launch()
        let resume = app.buttons["workspace.resume.demo-0"]
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        resume.tap()
        return app
    }

    @MainActor private func waitForDemo(_ index: Int, opens: Int, in app: XCUIApplication) {
        let canvas = app.otherElements["player.canvas"].firstMatch
        let title = ["静谧山野", "落日海岸", "蓝色时分"][index]
        let ready = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS '已显示画面' AND value CONTAINS %@ AND NOT (value CONTAINS 'firstMS=-1')", title, ";opens=\(opens);")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: canvas)], timeout: 12), .completed, canvas.label + " " + (canvas.value as? String ?? ""))
        print("GLIDE_V3_TIMING \(index) \(canvas.value as? String ?? "")")
    }

    @MainActor func testV3SwitchTiming() throws {
        let app = try openDemoPlayer()
        var last = 0
        for (step, video) in [0, 1, 2, 1, 0, 1, 2, 1, 0].enumerated() {
            if step > 0 { app.buttons[video > last ? "下一个视频" : "上一个视频"].firstMatch.tap() }
            waitForDemo(video, opens: step + 1, in: app)
            if step == 1 { workspaceShot("V3 Playback", app) }
            last = video
        }
    }
}

extension ZoetUITests {
    @MainActor func testV3QueueJumpAndReturn() throws {
        let app = try openDemoPlayer()
        waitForDemo(0, opens: 1, in: app)
        let toggle = app.buttons["player.toggle"].firstMatch
        toggle.tap()
        let queue = app.buttons["player.queue"].firstMatch
        XCTAssertTrue(queue.isHittable)
        queue.tap()
        let current = app.buttons["player.queue.demo-0"].firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertTrue(current.isSelected)
        workspaceShot("V3 Queue", app)
        current.tap()
        waitForDemo(0, opens: 1, in: app)
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 4))
        queue.tap()
        let target = app.buttons["player.queue.demo-2"].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        target.tap()
        waitForDemo(2, opens: 2, in: app)
        XCTAssertFalse(app.buttons["下一个视频"].firstMatch.isEnabled)
        app.buttons["上一个视频"].firstMatch.tap()
        waitForDemo(1, opens: 3, in: app)
        XCTAssertTrue(app.buttons["返回在看"].firstMatch.isHittable)
        app.buttons["返回在看"].firstMatch.tap()
        XCTAssertTrue(app.buttons["workspace.resume.demo-0"].waitForExistence(timeout: 8))
    }

    @MainActor func testTimelineAndCanvasScrub() throws {
        let app = try openDemoPlayer(extra: ["--glide-duo-continuity", "--glide-duo-paused"])
        waitForDemo(0, opens: 1, in: app)
        let canvas = app.otherElements["player.canvas"].firstMatch
        let toggle = app.buttons["player.toggle"].firstMatch
        let bar = app.descendants(matching: .any)["player.seekBar"].firstMatch
        let elapsed = app.staticTexts["player.elapsed"].firstMatch
        if toggle.label == "暂停" { toggle.tap() }
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 4))
        func count() -> Int {
            let parts = (canvas.value as? String ?? "").split(separator: ";")
            return parts.first { $0.hasPrefix("previews=") }.flatMap { Int($0.dropFirst(9)) } ?? 0
        }
        func position() -> Int { Int(elapsed.label.suffix(2)) ?? -1 }
        func pan(from start: CGFloat, to end: CGFloat) {
            let before = count()
            let a = canvas.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.4))
            let b = canvas.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.4))
            a.press(forDuration: 0.05, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 1.3)
            XCTAssertGreaterThan(count(), before, "A new frame was expected for this drag")
            XCTAssertFalse(app.descendants(matching: .any)["player.timelinePreview"].firstMatch.exists)
            XCTAssertTrue((canvas.value as? String ?? "").contains("rate=1.5;"))
            XCTAssertTrue(toggle.wait(for: \.label, toEqual: "播放", timeout: 3))
        }
        XCTAssertTrue(bar.waitForExistence(timeout: 6))
        bar.movePlaybackThumb(to: 0.20, hold: 1.3)
        XCTAssertGreaterThan(count(), 0)
        XCTAssertEqual(position(), 2, accuracy: 1)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)).tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 3))
        pan(from: 0.20, to: 0.68)
        XCTAssertEqual(position(), 8, accuracy: 1)
        pan(from: 0.64, to: 0.33)
        XCTAssertEqual(position(), 4, accuracy: 1)
        waitForDemo(0, opens: 1, in: app)
    }

    @MainActor func testV3SwipeLockAndRotate() throws {
        let app = try openDemoPlayer()
        defer { XCUIDevice.shared.orientation = .portrait }
        waitForDemo(0, opens: 1, in: app)
        let canvas = app.otherElements["player.canvas"].firstMatch
        func swipe() {
            let center = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: 3, dy: -146)))
        }
        app.buttons["player.toggle"].firstMatch.tap()
        app.buttons["锁定触控"].firstMatch.tap()
        swipe()
        waitForDemo(0, opens: 1, in: app)
        app.buttons["解锁触控"].firstMatch.tap()
        swipe()
        waitForDemo(1, opens: 2, in: app)
        app.buttons["player.toggle"].firstMatch.tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        waitForDemo(1, opens: 2, in: app)
        let wide = NSPredicate { _, _ in app.frame.width > app.frame.height }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: wide, object: app)], timeout: 8), .completed)
        let screen = XCUIScreen.main.screenshot()
        XCTAssertGreaterThan(screen.image.size.width, screen.image.size.height)
        let attachment = XCTAttachment(screenshot: screen)
        attachment.name = "V3 Wide"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(app.buttons["player.queue"].firstMatch.isHittable)
        XCTAssertTrue(app.buttons["播放设置"].firstMatch.isHittable)
    }
}

extension ZoetUITests {
    @MainActor func testV3AutoAdvance() throws {
        let app = try openDemoPlayer()
        waitForDemo(0, opens: 1, in: app)
        // The first demo starts at four seconds and ends at twelve.
        waitForDemo(1, opens: 2, in: app)
        let toggle = app.buttons["player.toggle"].firstMatch
        toggle.tap()
        app.buttons["player.queue"].firstMatch.tap()
        let mode = app.buttons["player.queue.mode"].firstMatch
        XCTAssertTrue(mode.waitForExistence(timeout: 4))
        mode.tap()
        XCTAssertTrue(mode.wait(for: \.label, toEqual: "随机播放", timeout: 4))
        mode.tap()
        XCTAssertTrue(mode.wait(for: \.label, toEqual: "顺序播放", timeout: 4))
        XCTAssertTrue(app.buttons["player.queue.demo-1"].firstMatch.isSelected)
        app.buttons["player.queue.close"].firstMatch.tap()
        waitForDemo(1, opens: 2, in: app)
        XCTAssertEqual(toggle.label, "播放")
    }
}

extension ZoetUITests {
    @MainActor func testV3RetryAndSearch() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_V2_FIXTURE"] == "1" else { throw XCTSkip("Demo bundle only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-v3-queue-fixture", "--glide-v3-timing", "-controlsDelay", "120"]
        app.launch()
        waitForDemo(0, opens: 1, in: app)
        app.buttons["player.toggle"].firstMatch.tap()
        let retry = app.buttons["player.retryQueue"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
        workspaceShot("V3 Retry", app)
        retry.tap()
        let queue = app.buttons["player.queue"].firstMatch
        let expanded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1 / 30"), object: queue)
        XCTAssertEqual(XCTWaiter.wait(for: [expanded], timeout: 5), .completed, app.otherElements["player.canvas"].firstMatch.value as? String ?? "")
        queue.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("29")
        let result = app.buttons["player.queue.fixture-29"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 6))
        result.tap()
        clipWaitLabel(app.otherElements["player.canvas"].firstMatch, contains: "演示视频 29，已显示画面")
        XCTAssertEqual(queue.value as? String, "29 / 30")
    }

    @MainActor func testV3StartupAndSegmentReuse() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_FEED_FIXTURE"] == "1" else { throw XCTSkip("Authored loopback fixture only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-feed-warmup-probe", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", "",
                               "-forcedSubtitlesOnly", "NO", "-localPlaybackEngine", "avPlayer"]
        app.launch()
        let status = app.staticTexts["feed.probe.status"].firstMatch
        let finished = NSPredicate(format: "label CONTAINS '验证通过' OR label CONTAINS '验证失败'")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: finished, object: status)], timeout: 100), .completed)
        XCTAssertEqual(status.label, "相邻视频预加载验证通过")
    }
}

extension ZoetUITests {
    @MainActor private func beta2Demo() throws -> XCUIApplication {
        guard ProcessInfo.processInfo.environment["GLIDE_V2_FIXTURE"] == "1" else { throw XCTSkip("Demo bundle only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-v2-preview", "-appAppearance", "light", "-controlsDelay", "120"]
        app.launch()
        XCTAssertTrue(app.buttons["workspace.resume.demo-0"].waitForExistence(timeout: 18))
        return app
    }

    @MainActor func testV3PreviewAndPlay() throws {
        let app = try beta2Demo()
        let first = app.buttons["workspace.resume.demo-0"]
        let second = app.buttons["workspace.featured.demo-1"]
        workspaceShot("Beta2 Home", app)
        first.swipeLeft()
        XCTAssertTrue(second.waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["watch.preview.demo-1"].isSelected)
        XCTAssertFalse(app.otherElements["player.canvas"].exists)
        app.buttons["watch.preview.demo-0"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        XCTAssertTrue(first.label.contains("00:04"))
        app.buttons["watch.preview.demo-1"].tap()
        XCTAssertTrue(second.waitForExistence(timeout: 6))
        workspaceShot("Beta2 Preview", app)
        second.tap()
        let canvas = app.otherElements["player.canvas"].firstMatch
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 18)
        XCTAssertTrue(canvas.label.contains("落日海岸"))
        XCTAssertTrue(app.buttons["上一个视频"].exists && app.buttons["下一个视频"].exists)
        app.buttons["返回在看"].tap()
        XCTAssertTrue(app.buttons["watch.favorite"].waitForExistence(timeout: 7))
    }

    @MainActor func testV3LibraryFiltersAndPlayback() throws {
        let app = try beta2Demo()
        let unfinished = app.buttons["library.filter.inProgress"]
        workspaceOpen(app.buttons.matching(identifier: "片库").firstMatch, until: unfinished)
        let a = app.buttons["video.demo-0"], b = app.buttons["video.demo-1"]
        XCTAssertTrue(a.waitForExistence(timeout: 6))
        workspaceShot("Beta2 Library", app)
        unfinished.tap()
        XCTAssertTrue(b.waitForNonExistence(timeout: 6))
        XCTAssertTrue(a.waitForExistence(timeout: 6))
        app.buttons["library.filter.favorites"].tap()
        XCTAssertTrue(b.waitForExistence(timeout: 6))
        XCTAssertFalse(a.exists)
        if !app.textFields["library.search"].exists, app.buttons["library.search.open"].exists { app.buttons["library.search.open"].tap() }
        let search = app.textFields["library.search"]
        search.tap()
        search.typeText("no-match\n")
        XCTAssertTrue(app.buttons["library.clearFilters"].waitForExistence(timeout: 8))
        XCTAssertFalse(b.exists)
        app.buttons["清除搜索"].tap()
        XCTAssertTrue(b.waitForExistence(timeout: 8))
        XCTAssertFalse(a.exists)
        workspaceShot("Beta2 Favorites", app)
        app.buttons["demo.play"].tap()
        let canvas = app.otherElements["player.canvas"].firstMatch
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 18)
        XCTAssertTrue(canvas.label.contains("落日海岸"))
        XCTAssertFalse(app.buttons["下一个视频"].exists && app.buttons["下一个视频"].isEnabled)
    }

    @MainActor func testV3DirectoryAndBatchReview() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WORKSPACE_FIXTURE"] == "1" else { throw XCTSkip("Loopback only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-jellyfin-fixture", "--glide-ui-audit", "-appAppearance", "light"]
        app.launch()
        let root = app.buttons["folder.fixture-library"]
        let jump = app.buttons["directory.jump.0"]
        if !root.waitForExistence(timeout: 5) {
            if app.buttons["catalog.back"].exists { app.buttons["catalog.back"].tap() }
            else if app.buttons["directory.path"].waitForExistence(timeout: 6) {
                app.buttons["directory.path"].tap()
                jump.tap()
            }
        }
        XCTAssertTrue(root.waitForExistence(timeout: 10))
        root.tap()
        let a = app.buttons["video.demo0"], b = app.buttons["video.demo1"]
        let nested = app.buttons["folder.fixture-parent"]
        XCTAssertTrue(nested.waitForExistence(timeout: 7))
        XCTAssertFalse(a.exists)
        nested.tap()
        XCTAssertTrue(app.buttons["folder.fixture-leaf"].waitForExistence(timeout: 8))
        app.buttons["directory.path"].tap()
        XCTAssertTrue(app.buttons["directory.jump.1"].waitForExistence(timeout: 8))
        workspaceShot("Beta2 Breadcrumb", app)
        jump.tap()
        XCTAssertTrue(root.waitForExistence(timeout: 8))
        root.tap()
        XCTAssertTrue(nested.waitForExistence(timeout: 10))
        app.buttons["rotation.inline.begin"].tap()
        XCTAssertTrue(a.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["rotation.inline.selectAll"].waitForExistence(timeout: 5))
        a.tap()
        b.tap()
        let review = app.buttons["rotation.inline.review"]
        clipWaitLabel(review, contains: "2", seconds: 5)
        let direction = app.buttons["rotation.inline.direction"]
        XCTAssertTrue(direction.waitForExistence(timeout: 5))
        XCTAssertLessThan(direction.frame.height, 65, "The rotation direction must fit on one line at default type size.")
        XCTAssertTrue(app.buttons["files.trash"].isHittable)
        workspaceShot("Beta2 Selection", app)
        app.buttons["library.filter.inProgress"].tap()
        XCTAssertTrue(a.waitForNonExistence(timeout: 6))
        review.tap()
        let remove = app.buttons["selection.remove.demo0"]
        XCTAssertTrue(remove.waitForExistence(timeout: 6))
        workspaceShot("Beta2 Review", app)
        remove.tap()
        XCTAssertTrue(app.buttons["selection.remove.demo1"].exists)
        app.buttons["selection.done"].tap()
        clipWaitLabel(review, contains: "1", seconds: 6)
        for action in ["files.move", "files.trash"] {
            app.buttons[action].tap()
            let cancel = app.buttons["files.cancel"]
            XCTAssertTrue(cancel.waitForExistence(timeout: 6))
            cancel.tap()
            XCTAssertTrue(review.waitForExistence(timeout: 6))
            XCTAssertTrue(review.label.contains("1"))
        }
        app.buttons["library.filter.all"].tap()
        XCTAssertTrue(b.waitForExistence(timeout: 8))
        XCTAssertEqual(b.value as? String, "已选择")
        XCTAssertEqual(a.value as? String, "未选择")
        app.buttons["rotation.inline.cancel"].tap()
        XCTAssertTrue(app.buttons["rotation.inline.begin"].waitForExistence(timeout: 5))
        jump.tap()
        XCTAssertTrue(root.waitForExistence(timeout: 8))
    }
}

extension ZoetUITests {
    @MainActor func testV3LocalFolderJumpAndSearch() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_WORKSPACE_FIXTURE"] == "1" else { throw XCTSkip("Local QA only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-local-fixture", "--glide-ui-audit", "-appAppearance", "light"]
        app.launch()
        let child = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH %@", ":local:子目录/第二片段.mp4")).firstMatch
        let folder = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'folder.' AND label CONTAINS '子目录'")).firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 20))
        XCTAssertFalse(child.exists)
        folder.tap()
        XCTAssertTrue(child.waitForExistence(timeout: 8))
        app.buttons["directory.path"].tap()
        let jump = app.buttons["directory.jump.0"]
        XCTAssertTrue(jump.waitForExistence(timeout: 8))
        XCTAssertEqual(jump.label, "本地验证目录")
        workspaceShot("Beta2 Local Path", app)
        jump.tap()
        let parent = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH %@", ":local:本地片段.mp4")).firstMatch
        XCTAssertTrue(parent.waitForExistence(timeout: 10))
        if !app.textFields["library.search"].exists, app.buttons["library.search.open"].exists { app.buttons["library.search.open"].tap() }
        let search = app.textFields["library.search"]
        search.tap()
        search.typeText("mp4\n")
        XCTAssertTrue(child.waitForExistence(timeout: 8))
        XCTAssertTrue(parent.waitForExistence(timeout: 8))
        XCTAssertFalse(jump.exists)
    }
}

extension ZoetUITests {
    @MainActor func testJellyfinLegacyStartupAutomaticallyFallsBack() async throws {
        try await checkHLSStartup(manual: false)
    }

    @MainActor func testJellyfinManualStartupKeepsResumePosition() async throws {
        try await checkHLSStartup(manual: true)
    }

    @MainActor private func checkHLSStartup(manual: Bool) async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_FEED_FIXTURE"] == "1" else { throw XCTSkip("Loopback fixture only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-feed-warmup-ui", "--glide-resume-four", "--glide-v3-timing",
                               manual ? "--glide-startup-slow" : "--glide-startup-legacy",
                               "-controlsDelay", "60", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", ""]
        app.launch()
        let canvas = app.otherElements["player.canvas"].firstMatch
        let fallback = app.buttons["player.startup.switch"].firstMatch
        XCTAssertTrue(fallback.waitForExistence(timeout: 12))
        XCTAssertEqual(fallback.label, manual ? "切至 1080p" : "切至 720p")
        XCTAssertTrue(app.staticTexts["player.startup.elapsed"].exists)
        XCTAssertEqual(app.staticTexts["player.delivery"].firstMatch.label, manual ? "HLS 视频流" : "请求 1080p")
        XCTAssertEqual(app.staticTexts["player.elapsed"].firstMatch.label, "00:04")
        let stage = app.staticTexts["player.startup.stage"].firstMatch.label
        XCTAssertTrue(["等待视频分片", "正在缓冲"].contains(stage), stage)
        if manual { fallback.tap() }
        else { workspaceShot("HLS Startup", app) }
        clipWaitLabel(canvas, contains: "已显示画面", seconds: manual ? 10 : 20)
        XCTAssertTrue((canvas.value as? String)?.contains("opens=2;") == true, canvas.value as? String ?? "")
        XCTAssertFalse(fallback.exists)
        let title = canvas.label
        let (data, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8797/debug/metrics")!)
        let metrics = try JSONDecoder().decode([String: Int].self, from: data)
        let first = try XCTUnwrap(metrics.keys.first { key in
            key.hasPrefix("first-report/") && title.contains(String(key.dropFirst("first-report/".count)))
        })
        let id = String(first.dropFirst("first-report/".count))
        XCTAssertEqual(metrics[first], 40_000_000)
        let switchMS = try XCTUnwrap(metrics["switch-ms/" + id])
        print("GLIDE_HLS_STARTUP manual=\(manual) switchMS=\(switchMS)")
        if !manual {
            XCTAssertGreaterThanOrEqual(switchMS, 8_000)
            XCTAssertLessThan(switchMS, 20_000)
        }
        let sizes = Set(metrics.keys.filter { $0.hasPrefix("profile/" + id + "/") }.map { String($0.dropFirst(("profile/" + id + "/").count)) })
        XCTAssertEqual(sizes, manual ? ["autoxauto/h264", "1920x1080/h264"] : ["1080x1920/h264", "720x1280/h264"])
    }

    @MainActor func testFirstFrameTimeoutPreservesPosition() async throws {
        try await checkFirstFrameTimeout(resumeAndSeek: false)
    }

    @MainActor func testFirstFrameTimeoutAfterPausedSeek() async throws {
        try await checkFirstFrameTimeout(resumeAndSeek: true)
    }

    @MainActor private func checkFirstFrameTimeout(resumeAndSeek: Bool) async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_FEED_FIXTURE"] == "1" else { throw XCTSkip("Loopback fixture only") }
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launchArguments = ["--glide-feed-warmup-ui", "--glide-no-frame", "--glide-v3-timing",
                               "-controlsDelay", "60", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", ""]
        if resumeAndSeek { app.launchArguments += ["--glide-resume-four", "-seekInterval", "5"] }
        app.launch()
        let canvas = app.otherElements["player.canvas"].firstMatch
        let elapsed = app.staticTexts["player.elapsed"].firstMatch
        XCTAssertTrue(elapsed.waitForExistence(timeout: 10))
        try await Task.sleep(for: .seconds(3))
        XCTAssertEqual(elapsed.label, resumeAndSeek ? "00:04" : "00:00")
        let target = resumeAndSeek ? 9 : 0
        if resumeAndSeek {
            let toggle = app.buttons["player.toggle"].firstMatch
            toggle.tap()
            XCTAssertEqual(toggle.label, "播放")
            app.buttons["快进 5 秒"].firstMatch.tap()
            XCTAssertEqual(elapsed.label, "00:09")
            toggle.tap()
        }
        let preparing = canvas.value as? String ?? ""
        XCTAssertTrue(preparing.contains("opens=1;firstMS=-1;muted=true;"), preparing)
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 26)
        let recovered = canvas.value as? String ?? ""
        XCTAssertTrue(recovered.contains("opens=2;"), recovered)
        XCTAssertTrue(recovered.contains("muted=false;timeout=true;"), recovered)
        let start = String(format: "00:%02d", target)
        let advanced = String(format: "00:%02d", target + 3)
        XCTAssertTrue(elapsed.label >= start && elapsed.label < advanced, elapsed.label)
        let moving = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label >= %@", advanced), object: elapsed)
        XCTAssertEqual(XCTWaiter.wait(for: [moving], timeout: 6), .completed)
        let (data, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8797/debug/metrics")!)
        let metrics = try JSONDecoder().decode([String: Int].self, from: data)
        let title = canvas.label
        let ids = metrics.keys.compactMap { key -> String? in
            guard key.hasPrefix("first-report/no-frame-") else { return nil }
            let id = String(key.dropFirst("first-report/".count))
            return title.contains(id) ? id : nil
        }
        let id = try XCTUnwrap(ids.first)
        XCTAssertNil(metrics["direct-report/" + id])
        XCTAssertEqual(metrics["first-report/" + id], target * 10_000_000)
    }

    @MainActor func testPlaybackInfoSilentServerRecovers() async throws {
        try await checkLookupTimeout("stall")
    }

    @MainActor private func openAngles(_ second: String, longPress: Bool = false) throws -> XCUIApplication {
        guard ProcessInfo.processInfo.environment["GLIDE_ANGLE_FIXTURE"] == "1" else { throw XCTSkip("Loopback angles only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-angle-fixture", "-controlsDelay", "90", "-library.listView", "NO"]
        app.launch()
        let first = app.buttons["video.angle-a"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 12), app.debugDescription)
        if second == "angle-b" { workspaceShot("Angles compact library", app) }
        if longPress {
            first.press(forDuration: 1)
            app.buttons["angles.fromVideo"].firstMatch.tap()
        } else {
            app.buttons["rotation.inline.begin"].tap()
            first.tap()
            XCTAssertFalse(app.buttons["angles.play"].exists)
        }
        app.buttons["video." + second].firstMatch.tap()
        if !longPress {
            let play = app.buttons["angles.play"].firstMatch
            XCTAssertTrue(play.waitForExistence(timeout: 5), app.debugDescription)
            if second == "angle-b" { workspaceShot("Angles selection", app) }
            play.tap()
        }
        XCTAssertTrue(app.buttons["angles.close"].waitForExistence(timeout: 6))
        return app
    }

    @MainActor @discardableResult private func checkAngles(_ app: XCUIApplication, _ phase: String,
                                                         offset: Double = 0, audioB: Bool = false) throws -> Double {
        let elapsed = app.staticTexts["angles.elapsed"].firstMatch
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH %@", phase + ";"), object: elapsed)
        guard XCTWaiter.wait(for: [ready], timeout: 22) == .completed else {
            workspaceShot("Angles failure", app)
            XCTFail("Expected \(phase): \(app.debugDescription)")
            return 0
        }
        let fields = try XCTUnwrap(elapsed.value as? String).components(separatedBy: ";")
        print("GLIDE_ANGLES \(fields)")
        XCTAssertEqual(fields.count, 5)
        let a = try XCTUnwrap(Double(fields[1])), b = try XCTUnwrap(Double(fields[2]))
        XCTAssertEqual(b - a, offset, accuracy: 0.09)
        if phase == "playing" {
            XCTAssertEqual(fields[3], String(audioB))
            XCTAssertEqual(fields[4], String(!audioB))
        }
        return a
    }

    @MainActor func testDualAnglesPlaybackAndAlignment() async throws {
        let app = try openAngles("angle-b")
        let first = try checkAngles(app, "playing")
        let slider = app.descendants(matching: .any)["angles.timeline"]
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "angles.timeline").count, 1)
        XCTAssertEqual(app.staticTexts["angles.duration"].label, "00:36")
        workspaceShot("Angles portrait", app)
        let toggle = app.buttons["angles.toggle"]
        toggle.tap()
        let paused = try checkAngles(app, "paused")
        XCTAssertGreaterThan(paused, first)
        slider.movePlaybackThumb(to: 0.5)
        let mid = try checkAngles(app, "paused")
        XCTAssertEqual(mid, 18, accuracy: 1)
        // Leave time for the iPad rotation and layout pass before the next seek.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.45))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.45))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 1)
        XCTAssertEqual(try checkAngles(app, "paused"), 9.72, accuracy: 1)
        app.buttons["angles.calibrate"].tap()
        app.buttons["angles.later"].tap()
        try checkAngles(app, "paused", offset: 0.1)
        workspaceShot("Angles calibration", app)
        app.buttons["angles.calibrate"].tap()
        app.buttons["angles.audio.B"].tap()
        app.buttons["angles.swap"].tap()
        XCTAssertLessThan(app.buttons["angles.audio.B"].frame.midX, app.buttons["angles.audio.A"].frame.midX)
        toggle.tap()
        try checkAngles(app, "playing", offset: 0.1, audioB: true)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        // movePlaybackThumb derives its offset from the current track width.
        // During rotation UIKit can briefly expose a partially laid out track.
        var previousWidth = slider.frame.width
        var settled = false
        for _ in 0..<15 {
            try await Task.sleep(for: .milliseconds(150))
            let width = slider.frame.width
            if width > 120 && abs(previousWidth - width) < 1 {
                settled = true
                break
            }
            previousWidth = width
        }
        XCTAssertTrue(settled, "The shared track should settle before dragging")
        slider.movePlaybackThumb(to: 0.25)
        let moved = try checkAngles(app, "playing", offset: 0.1, audioB: true)
        XCTAssertEqual(moved, 9, accuracy: 3)
        let landscape = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        landscape.name = "Glide 2 Angles landscape"
        landscape.lifetime = .keepAlways
        add(landscape)
        XCTAssertGreaterThan(app.buttons["angles.audio.A"].frame.midX, app.buttons["angles.audio.B"].frame.midX)
        XCUIDevice.shared.press(.home)
        // Home can leave the outer display in the foreground. In that case
        // switch apps explicitly and verify a real transition before resuming.
        if !app.wait(for: .runningBackground, timeout: 2) && app.state == .runningForeground {
            XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
        }
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 3)
                      || app.wait(for: .runningBackgroundSuspended, timeout: 6),
                      "Unexpected state before resume: \(app.state.rawValue)")
        app.activate()
        try checkAngles(app, "paused", offset: 0.1)
        app.buttons["angles.close"].tap()
        XCTAssertTrue(app.buttons["rotation.inline.begin"].waitForExistence(timeout: 6))
    }

    @MainActor func testDualAnglesFailureClosesCleanly() throws {
        let app = try openAngles("angle-error", longPress: true)
        let error = app.staticTexts["angles.error"]
        XCTAssertTrue(error.waitForExistence(timeout: 8))
        XCTAssertTrue(error.label.contains("视角 B"))
        XCTAssertTrue(app.buttons["angles.retry"].exists)
        app.buttons["angles.close"].tap()
        XCTAssertTrue(app.buttons["rotation.inline.begin"].waitForExistence(timeout: 6))
    }

    @MainActor func testDualAnglesMixedHLSAndReplay() throws {
        let app = try openAngles("segmented")
        try checkAngles(app, "playing")
        XCTAssertEqual(app.staticTexts["angles.duration"].label, "00:18")
        app.descendants(matching: .any)["angles.timeline"].movePlaybackThumb(to: 0.85)
        try checkAngles(app, "ended")
        app.buttons["angles.toggle"].tap()
        XCTAssertLessThan(try checkAngles(app, "playing"), 5)
    }

    @MainActor func testCompactHomeVideoHeader() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_ANGLE_FIXTURE"] == "1" else { throw XCTSkip("Loopback angles only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-angle-fixture", "-appAppearance", "dark", "-library.listView", "NO"]
        app.launch()
        let first = app.buttons["video.angle-a"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 12))
        let top = first.frame.minY
        print("GLIDE_HEADER first=\(top) height=\(app.frame.height)")
        XCTAssertLessThan(top, 190)
        XCTAssertFalse(app.segmentedControls["library.contentView"].exists)
        XCTAssertTrue(app.buttons["directory.back"].exists)
        workspaceShot("Compact home", app)
        let open = app.buttons["library.search.open"].firstMatch
        XCTAssertTrue(open.isHittable)
        open.tap()
        let field = app.textFields["library.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        XCTAssertTrue(field.isHittable)
        workspaceShot("Compact search", app)
        app.buttons["library.search.cancel"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(open.waitForExistence(timeout: 3))
    }

    @MainActor private func openFolderFixture() throws -> XCUIApplication {
        guard ProcessInfo.processInfo.environment["GLIDE_ANGLE_FIXTURE"] == "1" else { throw XCTSkip("Loopback folders only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-angle-fixture", "--glide-folder-fixture", "-appAppearance", "dark",
                               "-controlsDelay", "90", "-library.listView", "NO", "-playbackMode", "sequential"]
        app.launch()
        let day = app.buttons["folder.day"]
        XCTAssertTrue(day.waitForExistence(timeout: 18))
        XCTAssertTrue(app.buttons["directory.play"].isHittable)
        XCTAssertFalse(app.segmentedControls["library.contentView"].exists)
        XCTAssertFalse(app.buttons["video.angle-a"].exists)
        return app
    }

    @MainActor func testAutomaticFolderNavigation() throws {
        let app = try openFolderFixture()
        let day = app.buttons["folder.day"]
        print("GLIDE_TREE first=\(day.frame.minY) height=\(app.frame.height)")
        workspaceShot("Folder first", app)
        app.buttons["folder.empty"].tap()
        XCTAssertTrue(app.buttons["管理媒体来源"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["folder.day"].exists)
        app.buttons["directory.back"].tap()
        XCTAssertTrue(day.waitForExistence(timeout: 7))
        day.tap()
        let child = app.buttons["folder.angles"]
        XCTAssertTrue(child.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["video.direct"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["video.angle-a"].exists)
        workspaceShot("Mixed folder", app)
        child.tap()
        XCTAssertTrue(app.buttons["video.angle-a"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["video.direct"].exists)
        XCTAssertFalse(app.buttons["folder.angles"].exists)
        workspaceShot("Leaf videos", app)
        app.buttons["directory.back"].tap()
        XCTAssertTrue(child.waitForExistence(timeout: 7))
        app.buttons["directory.path"].tap()
        let root = app.buttons["directory.jump.1"].firstMatch
        XCTAssertTrue(root.waitForExistence(timeout: 5))
        root.tap()
        XCTAssertTrue(day.waitForExistence(timeout: 7))
    }

    @MainActor func testParentPlaysAllPagesWithDirectOnlyPreference() throws {
        let app = try openFolderFixture()
        app.buttons["directory.play"].tap()
        let queue = app.buttons["player.queue"].firstMatch
        XCTAssertTrue(queue.waitForExistence(timeout: 15))
        let expanded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1 / 3"), object: queue)
        XCTAssertEqual(XCTWaiter.wait(for: [expanded], timeout: 14), .completed)
        queue.tap()
        for id in ["angle-a", "angle-b", "direct"] {
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'player.queue.' AND identifier ENDSWITH %@", id)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
        }
        workspaceShot("Recursive queue", app)
    }

    @MainActor func testPlaybackInfoTimeoutSurvivesBackground() async throws {
        try await checkLookupTimeout("timeout")
    }

    @MainActor func testSlowMasterHandsOffToPlayer() async throws {
        try await checkLookupTimeout("master")
    }

    @MainActor private func checkLookupTimeout(_ scenario: String) async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_FEED_FIXTURE"] == "1" else { throw XCTSkip("Loopback fixture only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-feed-warmup-ui", "--glide-resume-four", "--glide-v3-timing",
                               "--glide-retry-" + scenario, "-controlsDelay", "60",
                               "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", ""]
        app.launch()
        let canvas = app.otherElements["player.canvas"].firstMatch
        let stage = app.staticTexts["player.startup.stage"].firstMatch
        let master = scenario == "master", failed = scenario == "timeout"
        clipWaitLabel(stage, contains: master ? "读取播放列表" : "获取播放地址", seconds: 10)
        if !master { clipWaitLabel(stage, contains: "重新获取播放地址", seconds: 8) }
        XCTAssertFalse(app.buttons["player.startup.switch"].exists)
        if failed {
            let retry = app.buttons["重试"].firstMatch
            XCTAssertTrue(retry.waitForExistence(timeout: 11))
            XCTAssertTrue(app.staticTexts["player.error"].firstMatch.label.contains("获取播放地址超时"))
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
            app.activate()
            app.buttons["播放诊断"].firstMatch.tap()
            let json = app.staticTexts["diagnostic.json"].firstMatch
            XCTAssertTrue(json.waitForExistence(timeout: 5))
            let fields = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.label.utf8)) as? [String: Any])
            XCTAssertEqual(fields["state"] as? String, "播放失败")
            XCTAssertEqual(fields["sourceKind"] as? String, "jellyfin")
            XCTAssertEqual(fields["startupTimeoutReason"] as? String, "playback_info_retry")
            XCTAssertEqual(fields["errorCode"] as? Int, -1001)
            let times = try XCTUnwrap(fields["playbackInfoSeconds"] as? [Double])
            XCTAssertEqual(times.count, 2)
            XCTAssertEqual(times[0], 4, accuracy: 1)
            XCTAssertEqual(times[1], 8, accuracy: 1)
            print("GLIDE_LOOKUP timeout seconds=\(times) total=\(fields["startupElapsedSeconds"] ?? "")")
            app.buttons["完成"].firstMatch.tap()
            retry.tap()
        }
        clipWaitLabel(canvas, contains: "已显示画面", seconds: 12)
        let (data, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8797/debug/metrics")!)
        let metrics = try JSONDecoder().decode([String: Int].self, from: data)
        let title = canvas.label
        let first = try XCTUnwrap(metrics.keys.first { key in
            key.hasPrefix("first-report/" + scenario + "-") && title.contains(String(key.dropFirst("first-report/".count)))
        })
        let id = String(first.dropFirst("first-report/".count))
        XCTAssertEqual(metrics[first], 40_000_000)
        XCTAssertEqual(metrics["/Items/\(id)/PlaybackInfo"], master ? 1 : failed ? 3 : 2)
        if master {
            XCTAssertGreaterThanOrEqual(metrics["/hls/\(id)/master.m3u8"] ?? 0, 2)
        } else {
            let retryMS = try XCTUnwrap(metrics["lookup-ms/\(id)/2"])
            print("GLIDE_LOOKUP \(scenario) retryMS=\(retryMS)")
            XCTAssertGreaterThanOrEqual(retryMS, 4_000)
            XCTAssertLessThan(retryMS, 6_500)
        }
    }

    @MainActor func testV3PlaybackInfoReconnect() async throws {
        guard ProcessInfo.processInfo.environment["GLIDE_FEED_FIXTURE"] == "1" else { throw XCTSkip("Loopback fixture only") }
        continueAfterFailure = false
        func counts(_ prefix: String) async throws -> [String: Int] {
            let (data, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8797/debug/metrics")!)
            return try JSONDecoder().decode([String: Int].self, from: data)
                .filter { $0.key.contains("/Items/" + prefix) && $0.key.hasSuffix("/PlaybackInfo") }
        }
        let app = XCUIApplication()
        for scenario in ["once", "down"] {
            let prefix = scenario == "once" ? "retry-" : "down-"
            let previous = try await counts(prefix)
            app.launchArguments = ["--glide-feed-warmup-ui", "--glide-retry-" + scenario, "--glide-v3-timing",
                                   "-controlsDelay", "60", "-preferredAudioLanguage", "", "-preferredSubtitleLanguage", ""]
            app.launch()
            let canvas = app.otherElements["player.canvas"].firstMatch
            if scenario == "once" {
                clipWaitLabel(canvas, contains: "已显示画面", seconds: 25)
                XCTAssertTrue(canvas.label.contains(prefix))
                XCTAssertTrue((canvas.value as? String)?.contains("retried=true") == true)
                XCTAssertTrue((canvas.value as? String)?.contains("opens=1;") == true)
            } else {
                XCTAssertTrue(app.buttons["重试"].waitForExistence(timeout: 18))
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'HTTP 503'")).firstMatch.exists)
            }
            let latest = try await counts(prefix)
            XCTAssertEqual(latest.filter { previous[$0.key] == nil }.map(\.value), [2])
            app.terminate()
        }
    }

    @MainActor func testV3ContinuousPlaybackUnderPressure() throws {
        guard ProcessInfo.processInfo.environment["GLIDE_V2_FIXTURE"] == "1" else { throw XCTSkip("Isolated QA bundle only") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--glide-v3-soak", "-playbackMode", "sequential", "-localPlaybackEngine", "avPlayer"]
        app.launch()
        let canvas = app.otherElements["player.canvas"].firstMatch
        for index in 1...12 {
            clipWaitLabel(canvas, contains: "连续测试 \(index)，已显示画面", seconds: 28)
            let sample = canvas.value as? String ?? ""
            print("GLIDE_B3_SOAK \(index) \(sample)")
            XCTAssertTrue(sample.contains("opens=\(index);"))
            XCTAssertFalse(app.buttons["重试"].exists)
        }
        XCTAssertTrue((canvas.value as? String)?.contains("pressure=14;") == true)
    }
}
