import QtQuick
import QtTest
import "../BarPanelOwnership.js" as Ownership
import "../BarFx.js" as Fx

TestCase {
    name: "BarPanelOwnership"
    QtObject { id: outputOne }
    QtObject { id: outputTwo }
    QtObject { id: mainBar; property bool main: true }
    QtObject { id: independentBar; property bool main: false }
    QtObject { id: mainSurface; property var output: outputOne; property var bar: mainBar }
    QtObject { id: otherOutputSurface; property var output: outputTwo; property var bar: mainBar }
    QtObject { id: independentSurface; property var output: outputOne; property var bar: independentBar }
    QtObject { id: panel; property bool visible: true; property var sourceSurface: mainSurface; property var sourceOutput: outputOne; property bool sourceMainBar: true }

    function test_visiblePanelFromSameMainBarRetains() {
        verify(Ownership.belongsToMainBar(panel.visible, panel.sourceOutput, panel.sourceMainBar, outputOne))
    }
    function test_closedPanelReleases() {
        panel.visible = false
        verify(!Ownership.belongsToMainBar(panel.visible, panel.sourceOutput, panel.sourceMainBar, outputOne))
        panel.visible = true
    }
    function test_otherOutputDoesNotRetain() {
        panel.sourceSurface = otherOutputSurface; panel.sourceOutput = otherOutputSurface.output
        verify(!Ownership.belongsToMainBar(panel.visible, panel.sourceOutput, panel.sourceMainBar, outputOne))
        panel.sourceSurface = mainSurface; panel.sourceOutput = mainSurface.output
    }
    function test_independentBarDoesNotRetain() {
        panel.sourceSurface = independentSurface; panel.sourceMainBar = false
        verify(!Ownership.belongsToMainBar(panel.visible, panel.sourceOutput, panel.sourceMainBar, outputOne))
        panel.sourceSurface = mainSurface; panel.sourceMainBar = true
    }
    function test_nativePanelMustBelongToExactSurface() {
        verify(Ownership.ownsOpenPanel(false, true, mainSurface, mainSurface, [], "rorybar", "eDP-1", false, false, 0))
        verify(!Ownership.ownsOpenPanel(false, true, otherOutputSurface, mainSurface, [], "rorybar", "eDP-1", false, false, 0))
        verify(!Ownership.ownsOpenPanel(false, true, independentSurface, mainSurface, [], "rorybar", "eDP-1", false, false, 0))
    }
    function test_customMenuRetainsOriginThroughClosing() {
        const closing = [{fromBar: "rorybar", output: "eDP-1", closing: true}]
        verify(Ownership.ownsOpenPanel(false, false, null, mainSurface, closing, "rorybar", "eDP-1", false, false, 0))
        verify(!Ownership.ownsOpenPanel(false, false, null, mainSurface, closing, "independent", "eDP-1", false, false, 0))
        verify(!Ownership.ownsOpenPanel(false, false, null, mainSurface, closing, "rorybar", "DP-1", false, false, 0))
        verify(!Ownership.ownsOpenPanel(true, false, null, mainSurface, closing, "rorybar", "eDP-1", false, false, 0))
    }
    function test_nativeCalendarCenterAndDropdownHoldSource() {
        verify(Ownership.ownsOpenPanel(false, false, null, mainSurface, [], "rorybar", "eDP-1", true, false, 0))
        verify(Ownership.ownsOpenPanel(false, false, null, mainSurface, [], "rorybar", "eDP-1", false, true, 0))
        verify(Ownership.ownsOpenPanel(false, false, null, mainSurface, [], "rorybar", "eDP-1", false, false, 1))
    }
    function test_panelClaimOverridesAutohideAndWindowException() {
        const claim = Ownership.panelHoldClaim(true)
        verify(claim && claim.show && claim.prio > 60)
        const winner = Fx.resolveClaims({base:{show:false,prio:0,seq:0}, pointer:{show:true,prio:50,seq:1}, exception:{show:false,prio:60,seq:2}, internalPanel:claim})
        verify(winner.show)
        compare(Ownership.panelHoldClaim(false), null)
    }

    function test_unregisteredSurfaceDoesNotRetain() {
        verify(!Ownership.belongsToMainBar(false, null, false, outputOne))
    }
}
