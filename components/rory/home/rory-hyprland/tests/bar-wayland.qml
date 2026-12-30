pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "BarEngine.js" as E
import "BarDemos.js" as Demos

// Rory Bar Studio · prueba en la sesión Wayland real, instancia AISLADA con un
// catálogo temporal (no toca la configuración del usuario). Se controla por IPC
// (qs ipc -p <dir>/shell.qml call barstest …) desde tests/run-bar-wayland.sh.
ShellRoot {
    id: root
    QtObject {
        id: links
        readonly property bool ready: true
        function taskbarProfile(url) { return "global" }
        function setTaskbarProfile(u, i) { return true }
    }
    QtObject { id: wallpaper; property string activeWallpaper: "file:///tmp/rory-bar-wayland.png" }
    QtObject { id: studio; property string page: "taskbars"; property string barsTarget: "modular"; property var roryCrimsonInputs: null }
    SystemState { id: services }
    CrimsonCoordinator { id: crimson; services: services }
    WindowCoverage { id: coverage }
    TaskbarStore { id: bars; storagePath: "file://" + Quickshell.shellPath(".taskbars.ini"); associations: links; wallpaperSettings: wallpaper; crimson: crimson }
    TaskbarHost { store: bars; studio: studio; services: services; coverage: coverage }
    IpcHandler {
        target: "barstest"
        function preset(id: string): string { return bars.createBar(id, id) }
        function clear(): void { bars.editWorking(list => list.splice(0, list.length)) }
        function setBar(name: string, path: string, value: string): bool {
            const b = bars.bars.find(x => x.name === name); if (!b) return false
            bars.selected = b.id
            let v = value; try { v = JSON.parse(value) } catch (e) {}
            return bars.setPath(b.id, path, v, "")
        }
        function surfaces(): string {
            return JSON.stringify(bars.surfaces.map(s => ({name: s.bar.name, layer: s.layerName, zone: s.exclusiveZone, inside: s.pointerInside,
                w: s.implicitWidth, h: s.implicitHeight, input: s.inputRects.length, bar: s.geo.bar, ml: s.margins.left, mt: s.margins.top, blur: s.barKey.indexOf("|blur") > 0})))
        }
        function count(): int { return bars.surfaces.length }
        // Fase 2: recursos propios en la biblioteca (aislada) y demostraciones.
        property var res: ({})
        function assets(dir: string): void {
            const files = ["bit-sticker.png", "orbe.gif", "rayas.png"]
            bars.library.importFiles(files.map(f => dir + "/" + f), (ok, map) => { const r = {}; for (const f of files) r[f] = map[dir + "/" + f] || ""; res = r })
        }
        function ready(): bool { return Object.keys(res).length === 3 }
        function demo(i: int): string {
            const p = Demos.profiles(res)[i]
            bars.editWorking(list => list.splice(0, list.length, ...p.bars))
            return p.name
        }
        function edit(on: bool): void { if (bars.bars.length) bars.select(bars.bars[0].id, []); bars.dragging = on }
        function pick(name: string, ids: string): bool { const b = bars.bars.find(x => x.name === name); if (!b) return false; bars.select(b.id, JSON.parse(ids)); return true }
        function layers(name: string): string { const b = bars.bars.find(x => x.name === name); return b ? JSON.stringify(b.layers.map(l => [l.id, l.kind, l.name])) : "" }
        function setNode(name: string, id: string, path: string, value: string): bool {
            const b = bars.bars.find(x => x.name === name); if (!b) return false
            bars.selected = b.id
            let v = value; try { v = JSON.parse(value) } catch (e) {}
            return bars.setPath(id, path, v, "")
        }
        function addCut(name: string, preset: string): string { const b = bars.bars.find(x => x.name === name); bars.select(b.id, []); return bars.addCut("", preset) }
        function rects(name: string): string { const s = bars.surfaces.find(x => x.bar.name === name); return s ? JSON.stringify({ml: s.margins.left, mt: s.margins.top, w: s.width, h: s.height, bx: s.barX, by: s.barY, r: s.inputRects}) : "" }
        function blurReady(): string { return JSON.stringify({ready: bars.blurRuleReady, error: bars.blurError, any: bars.anyBlur}) }
        function error(): string { return bars.error }
        function selection(): string { return JSON.stringify({sel: bars.selection, node: bars.selectedNode, undo: bars.undoStack.length}) }
        function node(name: string, id: string): string { const b = bars.bars.find(x => x.name === name); const n = b ? E.find(b, id) : null; return n ? JSON.stringify({x: n.x, y: n.y, w: n.width, h: n.height, r: n.rotation}) : "" }
    }
}
