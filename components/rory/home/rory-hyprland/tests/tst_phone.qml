pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "PhoneStyle.js" as Style
import "PhoneOrganizer.js" as Org

// Phone launcher: settings model (PhoneStyle.js) and app organization
// (PhoneOrganizer.js). Pure logic; no window, no real files of the user.
TestCase {
    name: "Phone"

    function test_defaults_reproduce_original_phone() {
        const d = Style.defaults()
        compare(d.width, 300); compare(d.height, 600); compare(d.radius, 38); compare(d.borderWidth, 3)
        compare(d.bezel, 4); compare(d.screenRadius, 34); compare(d.marginY, 12); compare(d.vAlign, "bottom")
        compare(d.columns, 4); compare(d.rows, 3); compare(d.tileSize, 50); compare(d.iconSize, 34)
        compare(d.gridTop, 161); compare(d.gridSide, 10); compare(d.dockSize, 4); compare(d.dockHeight, 72)
        compare(d.openMs, 590); compare(d.closeMs, 340); compare(d.openRotation, 180); compare(d.closeRotation, 24)
        compare(d.unlockMs, 360); compare(d.drawerMs, 210); compare(d.themeMode, "crimson")
        compare(d.iconEffect, "none"); compare(d.launchEffect, "none"); compare(d.launchTiming, "after")
        // Original colors, alpha included.
        compare(Style.color(d, "crimson", "frame"), "#ff111111")
        compare(Style.color(d, "crimson", "frameBorder"), "#ff650000")
        compare(Style.color(d, "crimson", "tile"), "#b8201720")
        compare(Style.color(d, "crimson", "dock"), "#bc09090c")
        compare(Style.color(d, "crimson", "drawer"), "#fc09090d")
        verify(Style.matchesPreset(d, "original"))
        // Original grid geometry: 272 px wide, 68 × 92 cells.
        compare((300 - 2 * d.bezel - 2 * d.gridSide) / d.columns, 68)
        compare(d.tileSize + d.labelSize + 32 + d.spacingY, 92)
        // Every key belongs to exactly one restore category (colors apart).
        const seen = new Set()
        for (const keys of Object.values(Style.categories)) for (const key of keys) {
            verify(!seen.has(key), "duplicate category key " + key)
            seen.add(key)
            verify(key in d, "unknown category key " + key)
        }
        for (const key of Object.keys(d)) if (key !== "colors") verify(seen.has(key), "key without category " + key)
        for (const key of Object.keys(Style.limits)) verify(key in d, "limit without setting " + key)
        for (const key of Object.keys(d)) if (typeof d[key] === "number") verify(key in Style.limits, "number without limits " + key)
        for (const theme of Style.themes) for (const key of Style.colorKeys)
            verify(/^#[0-9a-f]{8}$/.test(Style.originals[theme][key]), theme + "/" + key)
    }

    function test_read_is_tolerant_and_edit_is_strict() {
        compare(Style.parseDocument("").settings.width, 300)
        compare(Style.parseDocument("{broken").settings.width, 300)
        compare(Style.parseDocument("[]").studioTheme, "crimson")
        const doc = Style.parseDocument(JSON.stringify({studioTheme: "sakura", settings: {width: 340, radius: 999,
            tileShape: "triangle", colors: {sakura: {accent: "#00FF00", bogus: "#000000"}}, unknown: 1}}))
        compare(doc.studioTheme, "sakura")
        compare(doc.settings.width, 340)
        compare(doc.settings.radius, 38)
        compare(doc.settings.tileShape, "rounded")
        compare(doc.settings.colors.sakura.accent, "#00ff00")
        let failed = false
        try { Style.edit(Style.defaults(), {columns: 12}) } catch (_) { failed = true }
        verify(failed, "out of range is rejected")
        failed = false
        try { Style.edit(Style.defaults(), {colors: {crimson: {frame: "red"}}}) } catch (_) { failed = true }
        verify(failed, "colors must be #RRGGBB")
        failed = false
        try { Style.edit(Style.defaults(), {easing: "wobble"}) } catch (_) { failed = true }
        verify(failed, "unknown choices are rejected")
    }

    function test_custom_colors_keep_original_alpha() {
        const s = Style.edit(Style.defaults(), {colors: {crimson: {tile: "#123456"}, sakura: {}}})
        compare(Style.color(s, "crimson", "tile"), "#b8123456")
        compare(Style.color(s, "crimson", "tile", .5), "#5c123456")
        compare(Style.shownColor(s, "crimson", "tile"), "#123456")
        compare(Style.color(s, "sakura", "tile"), Style.originals.sakura.tile)
    }

    function test_reset_only_touches_its_category() {
        let s = Style.edit(Style.defaults(), {width: 400, openMs: 900, columns: 5, lockScreen: false,
            colors: {crimson: {frame: "#ffffff"}, sakura: {frame: "#eeeeee"}}})
        s = Style.reset(s, "general")
        compare(s.width, 300); compare(s.openMs, 900); compare(s.columns, 5); compare(s.lockScreen, false)
        s = Style.reset(s, "colors", "crimson")
        compare(s.colors.crimson.frame, undefined); compare(s.colors.sakura.frame, "#eeeeee")
        s = Style.preset(s, "playful")
        compare(s.easing, "back"); compare(s.columns, 5)
        verify(Style.matchesPreset(s, "playful"))
    }

    function test_theme_selection() {
        const d = Style.defaults()
        compare(Style.effectiveTheme(d, "sakura"), "crimson")
        compare(Style.effectiveTheme(Style.edit(d, {themeMode: "studio"}), "sakura"), "sakura")
        compare(Style.effectiveTheme(Style.edit(d, {themeMode: "studio"}), "nope"), "crimson")
        compare(Style.effectiveTheme(Style.edit(d, {themeMode: "sakura"}), "crimson"), "sakura")
        const raw = Style.serialize(Style.edit(d, {rows: 5}), "sakura")
        const back = Style.parseDocument(raw)
        compare(back.settings.rows, 5); compare(back.studioTheme, "sakura")
    }

    // ── Organization ──────────────────────────────────────────────────
    function app(id) { return {appId: id, appName: id.toUpperCase(), iconFile: ""} }

    function test_migrates_original_shortcuts() {
        // The user's real layout shape: apps in the last row only.
        const old = [{appName: "A", appId: "a", iconFile: "", cell: 11}, {appName: "B", appId: "b", iconFile: "", cell: 8}]
        const doc = Org.migrate(old)
        compare(doc.pages.length, 1)
        compare(doc.pages[0].length, 2)
        compare(doc.pages[0].find(item => item.appId === "a").cell, 11)
        compare(doc.dock.length, 4)
        compare(doc.dock[0].appId, "firefox")
        // A damaged file keeps the defaults, like the original reader.
        compare(Org.migrate([{appId: "x"}]).pages[0].length, 8)
        compare(Org.migrate("nope").pages[0].length, 8)
        compare(Org.defaults().pages[0].length, 8)
    }

    function test_arrange_never_loses_items() {
        const doc = Org.defaults()
        let pages = Org.arrange(doc, 12)
        compare(pages.length, 1)
        pages = Org.arrange(doc, 3)
        compare(pages.length, 3)
        compare(Org.flatten(pages).length, 8)
        // Shrinking is only a view: stored cells stay intact.
        compare(doc.pages[0][7].cell, 7)
        // Stored cell beyond the grid flows into a free cell.
        const odd = Org.normalize({pages: [[Object.assign({kind: "app", cell: 30}, app("z"))]]})
        compare(Org.arrange(odd, 12)[0][0].appId, "z")
    }

    function test_move_swap_and_new_page() {
        let doc = Org.defaults()
        doc = Org.move(doc, 12, 0, 0, 0, 1)
        compare(Org.arrange(doc, 12)[0][1].appId, "firefox")
        compare(Org.arrange(doc, 12)[0][0].appId, "org.kde.dolphin")
        doc = Org.move(doc, 12, 0, 1, 1, 5)
        compare(doc.pages.length, 2)
        compare(Org.arrange(doc, 12)[1][5].appId, "firefox")
        // Moving it back removes the now empty trailing page.
        doc = Org.move(doc, 12, 1, 5, 0, 11)
        compare(doc.pages.length, 1)
    }

    function test_folders() {
        let doc = Org.defaults()
        doc = Org.merge(doc, 12, 0, 1, 0, 0, "Trabajo")
        let first = Org.arrange(doc, 12)[0][0]
        compare(first.kind, "folder")
        compare(first.name, "Trabajo")
        compare(first.apps.map(a => a.appId).join(","), "firefox,org.kde.dolphin")
        compare(Org.arrange(doc, 12)[0][1], null)
        doc = Org.merge(doc, 12, 0, 2, 0, 0)
        first = Org.arrange(doc, 12)[0][0]
        compare(first.apps.length, 3)
        verify(Org.onHome(doc, "steam"))
        doc = Org.renameFolder(doc, 12, first.id, "  Juegos  ")
        compare(Org.arrange(doc, 12)[0][0].name, "Juegos")
        doc = Org.takeOut(doc, 12, first.id, "steam")
        compare(Org.arrange(doc, 12)[0][0].apps.length, 2)
        verify(Org.onHome(doc, "steam"))
        // Taking out the second to last app dissolves the folder in place.
        doc = Org.takeOut(doc, 12, first.id, "org.kde.dolphin")
        compare(Org.arrange(doc, 12)[0][0].kind, "app")
        compare(Org.arrange(doc, 12)[0][0].appId, "firefox")
        compare(Org.flatten(Org.arrange(doc, 12)).length, 8)
        // Dissolve keeps every app.
        doc = Org.merge(Org.merge(Org.defaults(), 12, 0, 1, 0, 0), 12, 0, 2, 0, 0)
        const id = Org.arrange(doc, 12)[0][0].id
        doc = Org.dissolve(doc, 12, id)
        compare(Org.flatten(Org.arrange(doc, 12)).length, 8)
        // A folder file with a single app reads back as an app.
        compare(Org.normalize({pages: [[{kind: "folder", cell: 0, name: "x", apps: [app("q")]}]]}).pages[0][0].kind, "app")
    }

    function test_add_remove_dock_favorites_usage() {
        let doc = Org.defaults()
        let result = Org.addApp(doc, 12, app("new"), 0)
        verify(result.added)
        compare(result.page, 0)
        doc = result.doc
        verify(!Org.addApp(doc, 12, app("new"), 0).added, "no duplicates on home")
        // Full grid: goes to a new page.
        result = Org.addApp(doc, 9, app("more"), 0)
        compare(result.page, 1)
        doc = Org.removeApp(doc, "new")
        verify(!Org.onHome(doc, "new"))
        verify(Org.pin(doc, app("x"), 4) === null, "dock full")
        doc = Org.unpin(doc, "firefox")
        doc = Org.pin(doc, app("x"), 4)
        compare(doc.dock[3].appId, "x")
        doc = Org.moveDock(doc, "x", -1)
        compare(doc.dock[2].appId, "x")
        doc = Org.toggleIn(doc, "favorites", "steam")
        verify(doc.favorites.includes("steam"))
        doc = Org.toggleIn(doc, "favorites", "steam")
        verify(!doc.favorites.includes("steam"))
        doc = Org.recordLaunch(doc, "a", 10)
        doc = Org.recordLaunch(doc, "b", 20)
        doc = Org.recordLaunch(doc, "a", 30)
        compare(doc.usage.a.count, 2)
        compare(Org.recent(doc, 5).join(","), "a,b")
        const back = Org.normalize(JSON.parse(JSON.stringify(doc)))
        compare(JSON.stringify(back), JSON.stringify(doc))
    }

    function test_search_score() {
        compare(Org.fold("Música"), "musica")
        verify(Org.score("fir", "Firefox", "") > Org.score("fox", "Firefox", ""))
        verify(Org.score("mus", "Música", "") > 0)
        verify(Org.score("web", "Firefox", "Navegador web") > 0)
        compare(Org.score("zzz", "Firefox", "Navegador web"), 0)
        verify(Org.score("set", "System Settings", "") > Org.score("tings", "System Settings", ""))
    }
}
