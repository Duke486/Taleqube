import XCTest
import UIKit
import AppIntents

final class NavigationUITests: XCTestCase {
    @MainActor func testCloudSettingsEntryAndDefaults() throws {
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier:"app.anishelf.personal")
        app.launch()
        let settings = app.buttons["sidebar.settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout:20))
        if app.alerts["操作未完成"].buttons["好"].exists { app.alerts["操作未完成"].buttons["好"].tap() }
        settings.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout:5))
        let settingsList = app.descendants(matching:.any)["settings.root"].firstMatch
        let dataSection = app.staticTexts["数据"].firstMatch
        XCTAssertTrue(settingsList.waitForExistence(timeout:5),app.debugDescription)
        for _ in 0..<5 where !dataSection.exists { settingsList.swipeUp() }
        XCTAssertTrue(dataSection.exists,app.debugDescription)
        let cloud = app.staticTexts["云同步"].firstMatch
        for _ in 0..<4 where !cloud.isHittable { settingsList.swipeUp() }
        XCTAssertTrue(cloud.waitForExistence(timeout:5)); cloud.tap()
        XCTAssertTrue(app.navigationBars["云同步"].waitForExistence(timeout:5))
        let configured = app.buttons["连接设置"].firstMatch
        if configured.exists {
            XCTAssertTrue(app.buttons["立即同步"].exists)
            configured.tap()
        } else { app.buttons["手动设置同步"].tap() }
        XCTAssertTrue(app.textFields["Endpoint"].waitForExistence(timeout:15))
        XCTAssertTrue(app.secureTextFields["Secret Key"].exists)
        let connection = app.descendants(matching:.any)["cloud.connection"].firstMatch
        for _ in 0..<4 where !app.switches["TLS 证书验证"].exists { connection.swipeUp() }
        XCTAssertTrue(app.switches["TLS 证书验证"].exists)
        for _ in 0..<4 where !app.buttons["测试连接与读写"].isHittable { connection.swipeUp() }
        XCTAssertTrue(app.buttons["测试连接与读写"].waitForExistence(timeout:5))
        let screenshot = XCTAttachment(screenshot:app.screenshot())
        screenshot.name = "Cloud synchronization settings"; screenshot.lifetime = .keepAlways; add(screenshot)
    }

    @MainActor func testPhonePlatformEntries() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone navigation") }
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier:"app.anishelf.personal")
        app.launch()
        let library = app.tabBars.buttons["资料库"]
        XCTAssertTrue(library.waitForExistence(timeout:15))
        library.tap()
        for (source,title) in [("anilist","AniList"),("trakt","Trakt")] {
            let entry = app.buttons["library.platform." + source]
            XCTAssertTrue(entry.waitForExistence(timeout:5))
            XCTAssertTrue(entry.isHittable)
            entry.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout:5))
            app.navigationBars[title].buttons.firstMatch.tap()
        }
    }

    @MainActor func testPhoneDiscoveryFilterDrag() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone filter row") }
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier:"app.anishelf.personal")
        app.launch()
        let discover = app.tabBars.buttons["发现"]
        XCTAssertTrue(discover.waitForExistence(timeout:15))
        dismissStartupAlert(in:app)
        discover.tap()
        let source = app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","来源，")).firstMatch
        XCTAssertTrue(source.waitForExistence(timeout:10))
        let startY = source.frame.midY
        let center = source.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        for distance: CGFloat in [90,-60] {
            center.press(forDuration:0.05,thenDragTo:center.withOffset(CGVector(dx:0,dy:distance)),withVelocity:.slow,thenHoldForDuration:0.6)
            XCTAssertEqual(source.frame.midY,startY,accuracy:1)
        }
        let year = app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","年份，")).firstMatch
        XCTAssertTrue(year.isHittable)
        let startX = year.frame.minX
        let yearCenter = year.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        yearCenter.press(forDuration:0.05,thenDragTo:yearCenter.withOffset(CGVector(dx:-75,dy:0)),withVelocity:.slow,thenHoldForDuration:0)
        XCTAssertLessThan(year.frame.minX,startX - 10)
        XCTAssertEqual(year.frame.midY,startY,accuracy:1)
    }

    @MainActor func testOpeningWorkDetailRemainsVisible() throws {
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier:"app.anishelf.personal")
        app.launch()
        XCTAssertTrue(app.wait(for:.runningForeground,timeout:15))
        dismissStartupAlert(in:app)
        func openTab(_ title:String) {
            let sidebarItem = app.cells[title].firstMatch
            if sidebarItem.exists { sidebarItem.tap(); return }
            let tab = app.buttons.matching(NSPredicate(format:"label == %@",title)).firstMatch
            if !tab.exists {
                let toggle = app.buttons.matching(NSPredicate(format:"identifier IN %@",["ToggleSidebar","ToggleSideBar"])).firstMatch
                if toggle.exists { toggle.tap() }
            }
            if sidebarItem.exists { sidebarItem.tap() }
            else { tab.tap() }
        }
        openTab("资料库")
        let card = app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","work.open.")).firstMatch
        // An empty local library can still exercise the same detail sheet from a home recommendation.
        if !card.waitForExistence(timeout:4) { openTab("首页") }
        XCTAssertTrue(card.waitForExistence(timeout:20),"A work card must be available to exercise detail creation")
        card.tap()
        let close = app.buttons["关闭详情"]
        XCTAssertTrue(close.waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["简介"].firstMatch.waitForExistence(timeout:10),"Detail content must finish creating its view metadata")
        let disappeared = XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in
            app.state != .runningForeground || !close.exists
        },object:nil)
        disappeared.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for:[disappeared],timeout:6),.completed,"Detail must remain alive through metadata updates")
        let screenshot = XCTAttachment(screenshot:app.screenshot())
        screenshot.name = "Work detail opened"; screenshot.lifetime = .keepAlways; add(screenshot)
        let associations = app.segmentedControls.buttons["平台关联"].firstMatch
        XCTAssertTrue(associations.isHittable)
        associations.tap()
        let associationScreenshot = XCTAttachment(screenshot:app.screenshot())
        associationScreenshot.name = "Work platform associations"
        associationScreenshot.lifetime = .keepAlways
        add(associationScreenshot)
    }
    @MainActor func testPortraitLibraryFiltersAndSelection() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad portrait layout") }
        continueAfterFailure = false
        let device = XCUIDevice.shared
        let previous = device.orientation
        device.orientation = .portrait
        defer { device.orientation = previous.isPortrait || previous.isLandscape ? previous : .landscapeLeft }
        let app = XCUIApplication(bundleIdentifier:"app.anishelf.personal")
        app.launch()
        let sidebarLibrary = app.cells["资料库"].firstMatch
        let toggle = app.buttons.matching(NSPredicate(format:"identifier IN %@",["ToggleSidebar","ToggleSideBar"])).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout:15))
        dismissStartupAlert(in:app)
        if sidebarLibrary.exists { toggle.tap() }
        let library = app.buttons["资料库"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout:5))
        library.tap()
        let status = app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","状态，")).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout:8))
        status.tap()
        let allStatuses = app.descendants(matching:.any).matching(NSPredicate(format:"label == %@", "全部")).firstMatch
        if !allStatuses.waitForExistence(timeout:2) { status.tap() }
        XCTAssertTrue(allStatuses.waitForExistence(timeout:5))
        allStatuses.tap()
        let select = app.navigationBars.buttons["选择"].firstMatch
        if select.exists && select.isHittable {
            select.tap()
            let selectAll = app.buttons["全选"].firstMatch
            XCTAssertTrue(selectAll.exists)
            selectAll.tap()
            let delete = app.buttons["删除所选"].firstMatch
            XCTAssertTrue(delete.isHittable)
            delete.tap()
            let confirm = app.buttons["删除"].firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout:5))
            let cancel = app.buttons["取消"].firstMatch
            if cancel.exists { cancel.tap() }
            else { app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.35)).tap() }
            app.navigationBars.buttons["完成"].firstMatch.tap()
        }
        let screenshot = XCTAttachment(screenshot:app.screenshot())
        screenshot.name = "Portrait library filters"; screenshot.lifetime = .keepAlways; add(screenshot)
    }

    @MainActor func testNavigationRemainsUsableAcrossPlacements() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad sidebar navigation") }
        XCUIDevice.shared.orientation = .landscapeLeft
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier:"app.anishelf.personal")
        app.launch()
        XCTAssertTrue(app.wait(for:.runningForeground,timeout:15))
        XCTAssertTrue(app.scrollViews.firstMatch.waitForExistence(timeout:10),"Startup must render page content")
        dismissStartupAlert(in:app)
        let screenshot = XCTAttachment(screenshot:app.screenshot())
        screenshot.name = "Navigation initial"; screenshot.lifetime = .keepAlways; add(screenshot)
        // The system toggle stays at the leading edge of the native tab/sidebar.
        let toggles = app.buttons.matching(NSPredicate(format:"identifier == 'ToggleSidebar' OR identifier == 'ToggleSideBar'"))
        XCTAssertTrue(toggles.firstMatch.waitForExistence(timeout:10),app.debugDescription)
        let home = app.cells["首页"].firstMatch
        if !home.exists { toggles.firstMatch.tap() }
        XCTAssertTrue(home.waitForExistence(timeout:5))
        home.tap()
        let refresh = app.buttons["workspace.refresh"]
        XCTAssertTrue(refresh.waitForExistence(timeout:5),"The page toolbar must be hosted by the native navigation bar")
        let toolbarY = refresh.frame.midY
        toggles.firstMatch.tap()
        XCTAssertTrue(app.scrollViews.firstMatch.waitForExistence(timeout:5),"Changing placement must retain page content")
        XCTAssertTrue(refresh.waitForExistence(timeout:5))
        XCTAssertEqual(refresh.frame.midY,toolbarY,accuracy:2,"Sidebar collapse must not move the toolbar to a second row")
        XCTAssertEqual(app.navigationBars.buttons["sidebar.settings"].firstMatch.frame.midY,refresh.frame.midY,accuracy:2)
        XCTAssertEqual(app.navigationBars.buttons["sidebar.deliveries"].firstMatch.frame.midY,refresh.frame.midY,accuracy:2)
        let toggled = XCTAttachment(screenshot:app.screenshot())
        toggled.name = "Navigation toggled"; toggled.lifetime = .keepAlways; add(toggled)
        for title in ["首页","发现","资料库","AniList","Trakt"] {
            let item = app.buttons.matching(NSPredicate(format:"label == %@",title)).firstMatch
            XCTAssertTrue(item.waitForExistence(timeout:5),"Missing navigation: " + title + "\n" + app.debugDescription)
            XCTAssertTrue(item.isHittable,"Unreachable navigation: " + title)
            item.tap()
            XCTAssertTrue(app.scrollViews.firstMatch.waitForExistence(timeout:5),"Page content missing: " + title)
            if title == "发现" {
                let fallback = app.textFields["搜索作品"].firstMatch
                let search = fallback.exists ? fallback : app.searchFields.firstMatch
                if !search.exists || !search.isHittable {
                    let searchButton = app.navigationBars.buttons.matching(NSPredicate(format:"label CONTAINS[c] %@ OR label CONTAINS[c] %@","搜索","Search")).firstMatch
                    if searchButton.exists { searchButton.tap() }
                }
                XCTAssertTrue(search.waitForExistence(timeout:8),app.debugDescription)
                search.tap()
                search.typeText("test")
            }
        }
        toggles.firstMatch.tap()
        XCTAssertTrue(app.buttons["sidebar.settings"].waitForExistence(timeout:5))
        app.buttons["sidebar.settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout:5),app.debugDescription)
        app.buttons["完成"].firstMatch.tap()
    }

    @MainActor func testPlatformBatchDeleteConfirmation() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad platform tabs") }
        XCUIDevice.shared.orientation = .landscapeLeft
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier:"app.anishelf.personal")
        app.launch()
        let toggle = app.buttons.matching(NSPredicate(format:"identifier IN %@",["ToggleSidebar","ToggleSideBar"])).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout:15))
        dismissStartupAlert(in:app)
        let sidebar = app.cells["AniList"].firstMatch
        if sidebar.exists { sidebar.tap() }
        else { app.buttons["AniList"].firstMatch.tap() }
        let select = app.navigationBars.buttons["选择"].firstMatch
        XCTAssertTrue(select.waitForExistence(timeout:8))
        let firstWork = app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@","work.open.")).firstMatch
        guard firstWork.waitForExistence(timeout:8) else { throw XCTSkip("AniList fixture has no shelf records") }
        select.tap()
        app.buttons["全选"].firstMatch.tap()
        let delete = app.buttons["从此平台删除"].firstMatch
        XCTAssertTrue(delete.isHittable && delete.isEnabled)
        delete.tap()
        XCTAssertTrue(app.buttons["删除"].firstMatch.waitForExistence(timeout:5))
        let cancel = app.buttons["取消"].firstMatch
        if cancel.exists { cancel.tap() }
        else { app.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.35)).tap() }
        XCTAssertTrue(firstWork.exists)
    }

    @MainActor private func dismissStartupAlert(in app: XCUIApplication) {
        let acknowledge = app.alerts["操作未完成"].buttons["好"]
        if acknowledge.exists { acknowledge.tap() }
    }
}
