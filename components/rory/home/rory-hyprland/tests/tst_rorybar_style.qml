pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "RoryBarStyle.js" as Style
import "TaskbarModel.js" as Model
import "SakuraDecoration.js" as Sakura

Item {
    RoryBarSettings { id: settings; storagePath: Qt.resolvedUrl("test.ini") }

    TestCase {
        name: "RoryBarStyle"
        function test_defaults_reproduce_original_bar() {
            const d = Style.defaults()
            compare(d.height, 44); compare(d.sideMargin, 24); compare(d.padding, 42); compare(d.radius, 10)
            compare(d.openMs, 210); compare(d.closeMs, 160); compare(d.ornamentMs, 390); compare(d.hideDelay, 380)
            compare(d.sensor, 2); compare(d.iconSize, 21); compare(d.statusSpacing, 8); compare(d.autohide, true)
            compare(d.offset, 1); compare(d.fade, 0); compare(d.icons, "none")
            compare(JSON.stringify(d.order), JSON.stringify(Style.statusModules))
            // Original gradient stops are kept untouched when nothing is customized.
            compare(JSON.stringify(Style.stops("crimson", "", 1)), JSON.stringify(["#ea11090e", "#e80c090d", "#f012090e"]))
            compare(Style.stops("sakura", "", .5)[1], "#7425101e")
        }
        function test_read_is_tolerant_and_edit_is_strict() {
            compare(Style.read("").height, 44)
            const partial = Style.read(JSON.stringify({height: 50, radius: 999, order: ["network"], colors: {sakura: {icon: "#00ff00"}}}))
            compare(partial.height, 50)
            compare(partial.radius, 10)
            compare(partial.order.length, Style.statusModules.length)
            compare(partial.colors.sakura.icon, "#00ff00")
            let failed = false
            try { Style.edit(Style.defaults(), {actions: {battery: "mute"}}) } catch (_) { failed = true }
            verify(failed, "an action the module does not implement is rejected")
            failed = false
            try { Style.edit(Style.defaults(), {colors: {crimson: {background: "red"}}}) } catch (_) { failed = true }
            verify(failed, "colors must be #RRGGBB")
        }
        function test_reset_only_touches_its_category() {
            let s = Style.edit(Style.defaults(), {height: 56, openMs: 400, autohide: false, colors: {crimson: {text: "#ffffff"}, sakura: {text: "#eeeeee"}}})
            s = Style.reset(s, "appearance")
            compare(s.height, 44); compare(s.openMs, 400); compare(s.autohide, false)
            s = Style.reset(s, "colors", "crimson")
            compare(s.colors.crimson.text, undefined); compare(s.colors.sakura.text, "#eeeeee")
        }
        function test_settings_persist() {
            verify(settings.edit("hideDelay", 900), settings.error)
            verify(settings.editColor("sakura", "border", "#123456"), settings.error)
            verify(!settings.edit("hideDelay", -5))
            compare(settings.config.hideDelay, 900)
            verify(settings.applyPreset("soft"))
            compare(settings.config.icons, "fade")
            compare(settings.config.hideDelay, 900)
        }
        function test_restart() {
            // Second process: values written by test_settings_persist survive.
            compare(settings.config.hideDelay, 900)
            compare(settings.config.colors.sakura.border, "#123456")
            compare(settings.config.icons, "fade")
        }
        function test_old_documents_stay_compatible() {
            // Modular bars saved before the new animation keys.
            const legacy = Model.bar("vieja", "Anterior")
            for (const key of ["hoverColor", "easing", "entrance", "slide", "hoverScale"]) delete legacy[key]
            const catalog = Model.catalog()
            catalog.layouts[0].bars.push(legacy)
            const bar = Model.read(catalog).layouts[0].bars[0]
            compare(bar.easing, "cubic"); compare(bar.entrance, "fade"); compare(bar.hoverColor, "#604457")
            // Sakura settings saved before the new keys keep their values.
            const sakura = Sakura.read({count: 13, size: 1.25, wind: 2})
            compare(sakura.count, 13); compare(sakura.flowers, 1); compare(sakura.growMs, 470); compare(sakura.direction, 0)
        }
    }
}
