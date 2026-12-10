import XCTest
import CoreGraphics
import PaneFlipCore

/// The size of the open island.
final class MenuBarIslandModelTests: XCTestCase {
    private func model() -> MenuBarIslandModel {
        let model = MenuBarIslandModel()
        model.barHeight = 24
        model.openZoom = 5
        model.glyph = ZoneGlyph(zones: [(UUID(), CGRect(x: 0, y: 0, width: 1000, height: 500))], screen: CGRect(x: 0, y: 0, width: 1000, height: 500),
                                screenSize: CGSize(width: 32, height: 16))
        return model
    }

    func testWithNoZoneChosenThereIsNoRowAndTheIslandIsAsTallAsItsPicture() {
        let model = model()
        XCTAssertEqual(model.pickingNoteHeight, 0)
        XCTAssertEqual(model.openSize, CGSize(width: max(32 * 5 + 24, model.cornerRowWidth), height: 52 + 16 * 5 + 12), "the row of buttons, the picture and the room round it")
    }

    func testTheCornerButtonsStandAtTheTwoEdgesOfTheIslandInTheRowAboveThePicture() {
        let model = model()
        XCTAssertEqual(model.cornerButtonsOpacity, 0, "not while the island is closed")
        model.expanded = true
        model.contentOpacity = 1
        XCTAssertEqual(model.cornerButtonsOpacity, 1)
        XCTAssertEqual(model.topHeight, 52, "the buttons with the room above and below them")
        let half = model.openSize.width / 2 - model.sideRoom
        let first = model.cornerButtonCentre(.editLayout), last = model.cornerButtonCentre(.quit)
        XCTAssertEqual(first.x - model.cornerButtonWidth(.editLayout) / 2, -half, accuracy: 0.001, "the first begins at the room of the left side")
        XCTAssertEqual(last.x + model.cornerButtonWidth(.quit) / 2, half, accuracy: 0.001, "the last ends at the room of the right side")
        XCTAssertEqual(last.y, model.topHeight / 2)
        let step = model.cornerGap
        let grid = model.cornerButtonCentre(.gridView)
        XCTAssertEqual(grid.x - model.cornerButtonWidth(.gridView) / 2 - (first.x + model.cornerButtonWidth(.editLayout) / 2), step, accuracy: 0.001, "the grid view button stands right of the first")
        XCTAssertEqual(last.x - model.cornerButtonWidth(.quit) / 2 - (model.cornerButtonCentre(.settings).x + model.cornerButtonWidth(.settings) / 2), step, accuracy: 0.001)
    }

    func testTheRowOfButtonsLeavesTheNotchItsWidthAndTheRoomOfTheIslandOnBothSides() {
        let model = model()
        let plain = model.cornerRowWidth
        model.notchWidth = 200
        XCTAssertGreaterThan(model.cornerRowWidth, plain + 200 - 1, "the notch lies between the two groups")
        let wide = IslandCornerAction.allCases.map { model.cornerButtonWidth($0) }
        // Two buttons on the left of the notch, two on its right.
        let groups = max(wide[0] + wide[1] + model.cornerGap, wide[2] + wide[3] + model.cornerGap)
        XCTAssertEqual(model.cornerRowWidth, 2 * groups + 200 + 2 * model.sideRoom + 2 * model.sideRoom, accuracy: 0.001)
    }

    func testTheButtonsShowTheirWordsOnlyWhileTheRowWithThemFitsThePictures() {
        let model = model()
        XCTAssertFalse(model.cornerShowsTitles)
        let symbol = MenuBarIslandModel.cornerSymbol + 2 * MenuBarIslandModel.cornerPadding
        for action in IslandCornerAction.allCases { XCTAssertEqual(model.cornerButtonWidth(action), symbol) }
        XCTAssertEqual(model.cornerRowWidth, 4 * symbol + 3 * model.cornerGap + 2 * model.sideRoom)
        model.openZoom = 100
        XCTAssertTrue(model.cornerShowsTitles)
        XCTAssertTrue(IslandCornerAction.allCases.allSatisfy { model.cornerButtonWidth($0) > symbol })
        XCTAssertLessThanOrEqual(model.cornerRowWidth, model.windowsSpan)
    }

    func testTheEditingNoticeGrowsByALineWhenAZoneEdgeWasMoved() {
        let model = model()
        model.notice = AttributedString("Zone edge editing is on.")
        model.noticeEditing = true
        let one = model.openSize.height
        model.noticeUndo = true
        XCTAssertEqual(model.openSize.height, one + MenuBarIslandModel.noticeButtonHeight + model.windowsGap)
        model.noticeEditing = false
        XCTAssertEqual(model.openSize.height, one, "only the editing notice has the second line")
    }

    func testANoticeIsOneLineUnderTheBarAndAtTheFootOfTheIslandOnceThePointerOpensIt() {
        let model = model()
        model.notice = AttributedString("Done")
        let line = model.noticeRowWidth + 2 * model.windowsGap
        XCTAssertEqual(model.openSize.width, max(line, 32 + 48), "no wider than the closed island unless the line needs more")
        XCTAssertEqual(model.openSize.height, 20 + 12 + 28 + 12, "the picture, a gap, the line and a gap")
        model.expanded = true
        XCTAssertEqual(model.noticeTop, 52 + 16 * 5 + 12, "under the picture")
        XCTAssertEqual(model.openSize.height, model.noticeTop + 28 + 12)
    }

    func testTheIslandForChoosingAZoneHasNoRowOfButtonsWhereThereIsNoNotch() {
        let model = model()
        model.expanded = true
        model.contentOpacity = 1
        XCTAssertEqual(model.topHeight, 52)
        model.pick(model.glyph.cells[0].id)
        XCTAssertEqual(model.topHeight, model.windowsGap, "only the room above the picture")
        XCTAssertEqual(model.cornerButtonsOpacity, 0)
        model.endPick()
        XCTAssertEqual(model.topHeight, model.windowsGap, "and not while it closes")
        model.openedByPointer()
        XCTAssertEqual(model.topHeight, 52, "the pointer opens it with its row again")
        model.pick(model.glyph.cells[0].id)
        model.notchWidth = 200
        XCTAssertEqual(model.topHeight, 52, "a notch hides the middle of the top: the island keeps its row")
        XCTAssertEqual(model.cornerButtonsOpacity, 0, "but it shows no buttons in it")
        model.openedByPointer()
        model.startChoosing()   // a window dragged onto the island
        XCTAssertEqual(model.cornerButtonsOpacity, 0)
        XCTAssertEqual(model.topHeight, 52)
    }

    func testAnIslandThatIsNotUsedAsOneIsOutOfSightUnlessOpenOrHoldingANotice() {
        let model = model()
        XCTAssertFalse(model.isHidden, "used as an island: always in sight")
        model.restsHidden = true
        XCTAssertTrue(model.isHidden)
        model.expanded = true
        XCTAssertFalse(model.isHidden, "open")
        model.expanded = false
        model.notice = AttributedString("Done")
        XCTAssertFalse(model.isHidden, "a notice")
    }

    func testAnIslandThatIsNotUsedAsOneIsAPopoverUnderTheMenuBarWithTheInkOfTheSystemsAppearance() {
        let model = model()
        model.notchWidth = 200
        XCTAssertEqual(model.drop, 0, "at the notch it hangs from the top of the screen")
        XCTAssertFalse(model.ink(for: .light).light, "and is black whatever the system's appearance")
        model.popover = true
        XCTAssertEqual(model.drop, 24, "right under the menu bar: the room for the arrow is the top of the panel")
        XCTAssertTrue(model.ink(for: .light).light, "dark ink on the light ground")
        XCTAssertFalse(model.ink(for: .dark).light)
        XCTAssertEqual(model.ink(for: .light).white, 0)
        XCTAssertEqual(model.ink(for: .dark).white, 1)
    }

    func testOnADisplayWithNoNotchTheIslandHasTheGroundAndInkOfTheSystemsAppearance() {
        let model = model()
        model.notchWidth = 200
        XCTAssertFalse(model.themed, "at a notch it is black, as the notch is")
        model.notchWidth = 0
        XCTAssertTrue(model.themed)
        XCTAssertEqual(model.drop, 0, "it still hangs from the top of the screen")
        XCTAssertTrue(model.ink(for: .light).light, "dark ink on the light ground")
        XCTAssertFalse(model.ink(for: .dark).light)
    }

    func testThePopoverHasRoomForItsArrowOnlyOnTheDisplayOfTheIcon() {
        let model = model()
        let panel = CGRect(x: 0, y: 0, width: 1000, height: 300)
        XCTAssertEqual(model.arrowBand, 0)
        model.popover = true
        XCTAssertEqual(model.arrowBand, 0, "the icon is not on this display")
        XCTAssertEqual(model.shapeTop(of: panel), 300)
        model.arrowX = 120
        XCTAssertEqual(model.arrowBand, MenuBarIslandModel.arrowSize.height)
        XCTAssertEqual(model.shapeTop(of: panel), 300 - MenuBarIslandModel.arrowSize.height, "the shape begins under the arrow")
        model.popover = false
        XCTAssertEqual(model.arrowBand, 0, "hanging from the top of the screen it has none")
    }

    func testAPopoverIsASpeckWhileItIsScaledDownAndFullSizeOtherwise() {
        let model = model()
        model.scaledDown = true
        XCTAssertEqual(model.popoverScale, 1, "the island at the notch is not scaled")
        model.popover = true
        XCTAssertLessThan(model.popoverScale, 0.1)
        model.scaledDown = false
        XCTAssertEqual(model.popoverScale, 1)
    }

    func testThePictureIsAsLargeAsWhenOpenForAPopoverAtRestButNotWhileItHoldsOnlyANotice() {
        let model = model()
        XCTAssertEqual(model.restingZoom, 1, "the island at the notch is small at rest")
        model.popover = true
        XCTAssertEqual(model.restingZoom, 5, "a popover is laid out open, and scaled in and out")
        model.notice = AttributedString("Done")
        XCTAssertEqual(model.restingZoom, 1, "a notice only: the picture is as at rest, or the line would lie over it")
        model.expanded = true
        XCTAssertEqual(model.restingZoom, 5)
    }

    func testAPopoverThatHoldsANoticeIsTheLineAloneWithNoPictureAboveIt() {
        let model = model()
        model.notice = AttributedString("Done")
        let island = model.openSize, islandTop = model.noticeTop
        XCTAssertFalse(model.noticeOnly, "the island at the notch keeps its picture")
        model.popover = true
        XCTAssertTrue(model.noticeOnly)
        XCTAssertEqual(model.noticeTop, model.windowsGap, "the line stands right under the room at the top")
        XCTAssertLessThan(model.noticeTop, islandTop)
        XCTAssertLessThan(model.openSize.height, island.height, "no room for the picture")
        XCTAssertEqual(model.openSize.height, model.noticeTop + MenuBarIslandModel.noticeButtonHeight + model.windowsGap)
        model.expanded = true
        XCTAssertFalse(model.noticeOnly, "open: the picture and the line under it")
    }

    func testWhileTheLayoutScrollsAPopoverShowsTheSmallPictureAlone() {
        let model = model()
        model.popover = true
        model.restsHidden = true
        XCTAssertTrue(model.isHidden)
        model.picturing = true
        XCTAssertFalse(model.isHidden, "in sight while the layout scrolls")
        XCTAssertFalse(model.isLaidOpen, "as the island is at rest, not open")
        XCTAssertEqual(model.restingZoom, 1)
        XCTAssertEqual(model.openSize, CGSize(width: 32 + 2 * MenuBarIslandView.margin, height: 24), "as large as the closed island")
        model.expanded = true
        XCTAssertFalse(model.pictureOnly, "open: the whole island")
    }

}
