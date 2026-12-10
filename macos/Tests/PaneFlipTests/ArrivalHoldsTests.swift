import XCTest
import CoreGraphics
import PaneFlipCore

final class ArrivalHoldsTests: XCTestCase {
    private let zone = UUID()
    private let rect = CGRect(x: 0, y: 0, width: 500, height: 600), edge = CGRect(x: 999, y: 0, width: 500, height: 600)
    private let windows = FakeWindowSystem(), screens = FakeScreens(), apps = FakeApps(), holder = FakeArrivalHolder(), warps = FakeWindowWarps()
    private let reopens = FakeReopenWatcher()
    private let memory = StackMemory(store: MemoryDocumentStore())
    private let settings = AppSettings(storage: StubSettingsStorage())
    private var coordinator: StackCoordinator!
    private var holds: ArrivalHolds!
    private var allowed = true
    private var afterwards: [() -> Void] = []

    override func setUp() {
        coordinator = StackCoordinator(windows: windows, memory: memory, settings: settings, apps: apps)
        coordinator.apply(plan: [zone: PlannedZone(rect: rect, waitingLeft: edge, waitingRight: edge)])
        let screen = ScreenInfo(key: "1", name: "1", size: CGSize(width: 1000, height: 600), cocoaFrame: CGRect(x: 0, y: 0, width: 1000, height: 600),
                                cocoaVisibleFrame: CGRect(x: 0, y: 0, width: 1000, height: 600), axVisible: CGRect(x: 0, y: 0, width: 1000, height: 600))
        coordinator.slide = ZoneSlide(warps: warps, frames: { [windows] ids in windows.frames.filter { ids.contains($0.key) } }, screen: { _ in screen },
                                      metronome: { _, _ in }, isAllowed: { true })
        let restorer = WindowRestorer(windows: windows, apps: apps, screens: screens, memory: memory, coordinator: coordinator,
                                      availability: WindowAvailability(windows: windows, screens: screens), settings: settings)
        holds = ArrivalHolds(holder: holder, reopens: reopens, windows: windows, memory: memory, coordinator: coordinator, settings: settings, restorer: restorer,
                             isAllowed: { [unowned self] in allowed }, isHidden: { $0 == 1 }, afterSlide: { $0() },
                             later: { [unowned self] in afterwards.append($0) }, background: { $0() }, main: { $0() }, pause: {})
        memory.remember(zoneID: zone, bundleID: "app.a", title: "")
        apps.apps.append(AppInfo(pid: 1, bundleID: "app.a", name: "a"))
        windows.all = [10]
        windows.onScreen = [10]
        screens.spacesByWindow[10] = [1]
        windows.setFrameDirectly(CGRect(x: 200, y: 100, width: 300, height: 300), of: 10)
    }

    func testAnAppWithAZoneIsListedWithItsWaitingPlace() {
        holds.update()
        XCTAssertEqual(holder.places, ["app.a": edge.origin])

        allowed = false
        holds.update()
        XCTAssertEqual(holder.places, [:])
    }

    func testAHeldWindowSlidesFromTheWaitingPlaceIntoItsZone() {
        windows.windowsByPID[1] = [.fake(10, pid: 1)]
        holder.onArrival?(10, 1)

        XCTAssertEqual(windows.frames[10], rect, "sized and placed while it is still drawn at the edge")
        XCTAssertEqual(warps.last?.map(\.window), [10])
        XCTAssertEqual(warps.last?.first?.target.minX, edge.minX)
        XCTAssertEqual(holder.released, [])
    }

    func testAHiddenWindowIsHeldAtTheWaitingPlaceAndSlidesInWhenItIsBack() {
        windows.windowsByPID[1] = [.fake(10, pid: 1)]
        holds.left(.fake(10, pid: 1), zone: zone)
        XCTAssertEqual(holder.hidden, [10: edge.origin])
        XCTAssertEqual(windows.frames[10]?.origin, edge.origin, "it stands at the edge while out of sight")
        XCTAssertEqual(coordinator.windowHomes(frames: [zone: rect]).map(\.window), [10], "and is brought back if the app ends")

        holds.unhidden(1)
        coordinator.onArrivalMissed(10)   // one behind the app's front window is not slid, nor shown where it was
        XCTAssertEqual(warps.last?.first?.target.minX, edge.minX, "it slides from the waiting place")
        XCTAssertEqual(holder.hidden, [10: edge.origin], "held until the slide has it")
        XCTAssertEqual(holder.released, [])

        afterwards.forEach { $0() }
        XCTAssertEqual(holder.hidden, [:])
    }

    func testAWindowGoneForAnotherReasonIsNotHeld() {
        holds.left(.fake(10, pid: 2), zone: zone)
        XCTAssertEqual(holder.hidden, [:])
    }

    func testAMinimizedWindowAskedBackWaitsForTheFrontOneToLeave() {
        coordinator.snap(.fake(10, pid: 1), into: zone)
        windows.setFrameDirectly(rect, of: 10)
        windows.minimized.insert(11)
        holds.left(.fake(11, pid: 2), zone: zone)
        afterwards.forEach { $0() }
        XCTAssertEqual(holder.minimized, [11])

        holder.onRestoring?(11)
        XCTAssertEqual(warps.last?.map(\.window), [10])
        XCTAssertEqual(holder.restores, 1)
    }

    func testAClosedWindowComingBackIsHeld() {
        reopens.onReopen?(10)
        XCTAssertEqual(holder.taken, [10])
    }

    func testAWindowStillInItsZoneIsLetGoAtOnce() {
        coordinator.snap(.fake(10, pid: 1), into: zone)
        holder.onArrival?(10, 1)
        XCTAssertEqual(holder.released, [10])
    }

    func testAWindowTheAppNeverListsIsLetGo() {
        holder.onArrival?(10, 1)

        XCTAssertEqual(holder.released, [10])
        XCTAssertTrue(coordinator.arriving.isEmpty)
    }
}
