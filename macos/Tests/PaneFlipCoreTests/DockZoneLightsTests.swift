import CoreGraphics
import Testing
@testable import PaneFlipCore

struct DockZoneLightsTests {
    @Test func textHasTheAccentForBothLooksThenOneLinePerZone() {
        let lights = DockZoneLights(accentDark: (0.25, 0.5, 0.75), accentLight: (0, 0.5, 0.25),
                                   zones: [(zone: 1, visible: 0...1, focused: false, column: 0), (zone: 2, visible: 0.25...1, focused: true, column: 1), (zone: 3, visible: nil, focused: false, column: 1)], move: 0.15)

        #expect(lights.text == "accent 0.25 0.5 0.75 0.0 0.5 0.25\nmove 0.15\n1 1 0 0.0 1.0 0\n2 1 1 0.25 1.0 1\n3 0 0 0.0 0.0 1\n")
    }

    @Test func noZonesIsTheAccentLineOnly() {
        let lights = DockZoneLights(accentDark: (1, 0, 0), accentLight: (0, 1, 0), zones: [], move: 0.3)

        #expect(lights.text == "accent 1.0 0.0 0.0 0.0 1.0 0.0\nmove 0.3\n")
    }

    @Test func aZoneHalfInViewShowsHalfOfItsWidth() {
        let screen = CGRect(x: 0, y: 0, width: 100, height: 50)

        #expect(DockZoneLights.span(of: CGRect(x: 50, y: 0, width: 100, height: 50), in: screen) == 0...0.5)
        #expect(DockZoneLights.span(of: CGRect(x: -50, y: 0, width: 100, height: 50), in: screen) == 0.5...1)
        #expect(DockZoneLights.span(of: CGRect(x: 10, y: 0, width: 20, height: 50), in: screen) == 0...1)
        #expect(DockZoneLights.span(of: CGRect(x: 96, y: 0, width: 100, height: 50), in: screen) == nil)
        #expect(DockZoneLights.span(of: CGRect(x: 200, y: 0, width: 100, height: 50), in: screen) == nil)
    }

    @Test func zonesOneAboveTheOtherShareAColumn() {
        let wide = CGRect(x: 0, y: 0, width: 100, height: 100), top = CGRect(x: 110, y: 0, width: 100, height: 48), bottom = CGRect(x: 110, y: 52, width: 100, height: 48)
        let next = CGRect(x: 220, y: 0, width: 100, height: 100)

        #expect(DockZoneLights.columns(of: [wide, top, bottom, next]) == [0, 1, 1, 2])
        #expect(DockZoneLights.columns(of: []) == [])
    }

    @Test func aColumnInViewIsOnePartOfItsWidthForEveryZoneInIt() {
        let screen = CGRect(x: 0, y: 0, width: 150, height: 100)
        let top = CGRect(x: 110, y: 0, width: 100, height: 48), bottom = CGRect(x: 110, y: 52, width: 100, height: 48)

        #expect(DockZoneLights.span(of: top, in: screen) == 0...0.4)
        #expect(DockZoneLights.span(of: bottom, in: screen) == DockZoneLights.span(of: top, in: screen))
    }
}
