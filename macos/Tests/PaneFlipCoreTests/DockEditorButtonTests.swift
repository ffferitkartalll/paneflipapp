import Testing
@testable import PaneFlipCore

struct DockEditorButtonTests {
    @Test func theFileNamesTheDisplayAndHasALineForEachButton() {
        let buttons = [DockEditorButton(code: -21, symbol: "arrow.uturn.backward", title: "Undo", isEnabled: false), .separator(-33),
                       DockEditorButton(code: -31, symbol: "checkmark", title: "Apply it")]
        #expect(DockEditorButton.text(buttons, display: "D1") == "D1\n-21 0 arrow.uturn.backward Undo\n-33 0 | \n-31 1 checkmark Apply it\n")
    }

    @Test func aToolsCodeIsNoScenesAndNoOtherButtons() {
        #expect(DockZoneGroups.editorToolIndex(DockZoneGroups.editorTool - 3) == 3)
        for code in [DockZoneGroups.quit, DockZoneGroups.settings, DockZoneGroups.scene, DockZoneGroups.scene - 3, 1] { #expect(DockZoneGroups.editorToolIndex(code) == nil) }
        #expect(DockZoneGroups.sceneIndex(DockZoneGroups.editorTool - 11) == nil)
    }
}
