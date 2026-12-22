import XCTest
@testable import PaneFlipCore

final class AppSettingsTests: XCTestCase {

    func testChangesPersist() {
        let storage = Storage()
        let settings = AppSettings(storage: storage)
        settings.values.gap = 12
        XCTAssertEqual(storage.saved?.gap, 12)
    }

    func testTheGapAndTheMarginAreTwentyPointsUntilChosen() {
        let values = SettingsValues()
        XCTAssertEqual(values.gap, 20)
        XCTAssertEqual(values.edgeMargin, 20)
    }

    func testTheAppIsNotUsedAsAnIslandUntilChosenAndTheChoiceIsAnnounced() {
        let settings = AppSettings(storage: Storage())
        XCTAssertFalse(settings.values.islandEnabled)
        var notified = 0
        settings.onIslandChanged = { notified += 1 }
        settings.values.islandEnabled = true
        settings.values.gap = 12
        XCTAssertEqual(notified, 1, "only a change of this setting is announced")
    }

    func testTurningOffTheDocksFocusedZoneBandIsAnnounced() {
        let settings = AppSettings(storage: Storage())
        XCTAssertTrue(settings.values.dockFocusedZoneLight)
        var notified = 0
        settings.onDockFocusedZoneLightChanged = { notified += 1 }
        settings.values.dockFocusedZoneLight = false
        settings.values.gap = 12
        XCTAssertEqual(notified, 1, "only a change of this setting is announced")
    }

    func testTheLanguageFollowsTheSystemUnlessChosen() {
        XCTAssertEqual(AppSettings(storage: Storage()).values.language, SettingsValues.systemLanguage)
    }

    func testALanguageChangeIsKnownAgainstTheOneTheAppStartedWith() {
        let storage = Storage()
        var stored = SettingsValues()
        stored.language = "en"
        storage.saved = stored
        let settings = AppSettings(storage: storage)
        XCTAssertEqual(settings.launchLanguage, "en")
        settings.values.language = SettingsValues.systemLanguage
        XCTAssertEqual(settings.launchLanguage, "en")
        XCTAssertNotEqual(settings.values.language, settings.launchLanguage)
    }

    func testScrollingThroughTheWindowsNeedsLeftOptionAndLeftControlUnlessChanged() {
        let storage = Storage()
        let settings = AppSettings(storage: storage)
        XCTAssertEqual(settings.values.windowScrollKeys.keys.map(\.code), [58, 59])
        settings.values.windowScrollKeys = .leftCommand
        XCTAssertEqual(storage.saved?.windowScrollKeys, .leftCommand)
    }

    func testSlidingToTheZonesBeyondTheEdgesNeedsTheModifiersOfTheKeyboardShortcutUnlessChanged() {
        let keys = AppSettings(storage: Storage()).values.stripScrollKeys.keys.map(\.code)
        XCTAssertEqual(keys, [55, 58, 59], "Command, Option and Control")
    }

    func testTheTrackpadSpeedIsTwoByDefaultAndKeptInItsRange() {
        XCTAssertEqual(AppSettings(storage: Storage()).values.trackpadSpeed, 2)
        let storage = Storage()
        var old = SettingsValues()
        old.trackpadSpeed = 40
        storage.saved = old
        XCTAssertEqual(AppSettings(storage: storage).values.trackpadSpeed, 8)
    }

    func testStoredValuesFromOlderLimitsAreBroughtIntoRange() {
        let storage = Storage()
        var old = SettingsValues()
        old.gap = 100
        old.minZoneSize = 100
        storage.saved = old
        let settings = AppSettings(storage: storage)
        XCTAssertEqual(settings.values.gap, 80)
        XCTAssertEqual(settings.values.minZoneSize, 240)
    }

    func testValuesSnapToTheStepGrid() {
        XCTAssertEqual(AppSettings.snapped(250, to: 240...320, step: 4), 252)
        XCTAssertEqual(AppSettings.snapped(321, to: 240...320, step: 4), 320)
    }

    func testSwitchingCapsLockMovesTheStandardShortcutsAndKeepsTheChosenOnes() {
        let settings = AppSettings(storage: Storage())
        let chosen = SnapTrigger(keys: [.init(code: 5, name: "G"), .init(code: 58, name: "Left Option")])
        settings.values.zoneUpShortcut = chosen

        settings.values.capsLockAsModifier = true
        XCTAssertEqual(KeyChord(settings.values.zoneWindowsShortcut), KeyChord(modifiers: [.capsLock], keyCode: 48))
        XCTAssertEqual(KeyChord(settings.values.sendToZoneKeys), KeyChord(modifiers: [.capsLock], keyCode: 46))
        XCTAssertEqual(settings.values.snapTrigger.keys.map(\.code), [KeyChord.capsLockKeyCode])
        XCTAssertEqual(settings.values.zoneUpShortcut, chosen)

        settings.values.zoneWindowsShortcut = SnapTrigger(keys: [.init(code: 79, name: "Caps Lock"), .init(code: 0, name: "A")])
        settings.values.capsLockAsModifier = false
        XCTAssertEqual(settings.values.zoneWindowsShortcut, .zoneWindows, "a shortcut on Caps Lock is no use without it")
        XCTAssertEqual(settings.values.sendToZoneKeys, .sendToZone)
        XCTAssertEqual(settings.values.snapTrigger, .windowSnap)
        XCTAssertEqual(settings.values.zoneUpShortcut, chosen)
    }

    func testTheShortcutThatEditsTheZoneEdgesIsCapsLockAloneOrControlAndOption() {
        let settings = AppSettings(storage: Storage())
        XCTAssertEqual(settings.values.zoneEdgeEditKeys.keys.map(\.code), [58, 59], "without Caps Lock as a modifier key")
        settings.values.capsLockAsModifier = true
        XCTAssertEqual(settings.values.zoneEdgeEditKeys.keys.map(\.code), [KeyChord.capsLockKeyCode], "with it, the key alone")
        let chosen = SnapTrigger(keys: [.init(code: 55, name: "Left Command"), .init(code: 58, name: "Left Option")])
        settings.values.zoneEdgeEditKeys = chosen
        settings.values.capsLockAsModifier = false
        XCTAssertEqual(settings.values.zoneEdgeEditKeys, chosen, "a shortcut the person chose stays")
    }
}
