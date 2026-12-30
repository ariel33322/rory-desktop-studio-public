from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class PanelOwnershipContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.bar = (ROOT / "RoryBar.qml").read_text()
        cls.menu = (ROOT / "BarMenuHost.qml").read_text()
        cls.surface = (ROOT / "BarSurface.qml").read_text()
        cls.fxbar = (ROOT / "BarFxBar.qml").read_text()
        cls.ownership = (ROOT / "BarPanelOwnership.js").read_text()

    def test_menu_registers_its_source_surface_and_output(self):
        self.assertIn("readonly property var sourceSurface: surface", self.menu)
        self.assertIn("readonly property var sourceOutput: surface.output", self.menu)
        self.assertIn("readonly property bool sourceMainBar: surface.bar.main === true", self.menu)

    def test_only_a_visible_main_bar_menu_on_same_output_retains(self):
        self.assertIn("PanelOwnership.belongsToMainBar(registeredPanel?.visible, registeredPanel?.sourceOutput, registeredPanel?.sourceMainBar, modelData)", self.bar)
        self.assertIn("internalPanelOpen || crimsonOnOutput", self.bar)
        self.assertIn("deskHere || internalPanelOpen", self.bar)


    def test_modular_surface_registers_only_its_panels_and_menus(self):
        self.assertIn("PanelOwnership.ownsOpenPanel(menuMode,", self.surface)
        self.assertIn("services.panelOwner?.sourceSurface, surface", self.surface)
        self.assertIn("store.menuManager?.instances ?? [], barId, output.name", self.surface)
        self.assertIn("calendarOpen, centerOpen, popups", self.surface)
        self.assertIn("internalPanelOpen: !surface.menuMode && surface.ownsOpenPanel", self.surface)

    def test_visibility_engine_holds_and_releases_panel_claim(self):
        self.assertIn("property bool internalPanelOpen: false", self.fxbar)
        self.assertIn("PanelOwnership.panelHoldClaim(internalPanelOpen)", self.fxbar)
        self.assertIn("internalPanelOpen, engine ? engine.paused", self.fxbar)
        self.assertIn("function panelHoldClaim(open)", self.ownership)
        self.assertIn("prio: 110", self.ownership)

    def test_close_and_destruction_release_registered_owner(self):
        self.assertIn("if (services && services.panelOwner === menu) services.panelOwner = null", self.menu)
        self.assertIn("Component.onDestruction: if (services && services.panelOwner === menu) services.panelOwner = null", self.menu)


if __name__ == "__main__":
    unittest.main()
