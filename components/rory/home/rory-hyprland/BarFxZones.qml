pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import "BarFx.js" as F

// Rory Bar Studio · fase 4 · zonas de activación de una barra oculta.
// Cada zona es una superficie layer-shell mínima, transparente, que solo recibe
// el puntero dentro de su forma (rectángulo, elipse o tiras de un polígono).
// No hay vigilancia global del puntero: solo se sabe que está DENTRO de una
// zona (es lo que permite Wayland). Por eso las zonas son finas por defecto
// (2 px en el borde) y solo existen mientras la barra las necesita.
// Durante la edición (categoría «Zonas de activación») se dibujan; en uso normal no.
Scope {
    id: zones
    required property var ctl                  // BarFxBar
    required property var screen
    property bool showing: false               // dibujarlas (edición)
    readonly property var vis: ctl.vis
    readonly property var list: {
        if (!ctl.fx) return []
        const own = ctl.fx.zones.filter(z => z.kind !== "bar")
        if (own.length || ctl.fx.zones.some(z => z.kind === "bar")) return own
        // Sin zonas propias: la implícita del modo.
        const bar = ctl.bar
        const m = ctl.mode
        if (m === "proximity") return [Object.assign(F.zoneDefaults("proximity"), {id: "implicit", distance: 40})]
        if (m === "hover") return [Object.assign(F.zoneDefaults("proximity"), {id: "implicit", distance: 1})]
        if (["autohide", "smart", "click"].indexOf(m) >= 0)
            return bar.placement === "edge" ? [Object.assign(F.zoneDefaults("edge", bar.edge), {id: "implicit", activation: m === "click" ? "click" : "hover"})]
                : [Object.assign(F.zoneDefaults("proximity"), {id: "implicit", distance: 24, activation: m === "click" ? "click" : "hover"})]
        return []
    }
    // Rectángulo (coordenadas del monitor) de una zona.
    function rectOf(z) {
        const sw = screen.width, sh = screen.height, r = ctl.screenRect
        switch (z.kind) {
        case "edge": {
            const along = z.edge === "top" || z.edge === "bottom" ? sw : sh
            const len = z.length > 0 ? Math.min(along, z.length) : along
            const p = Math.max(0, Math.min(along - len, (along - len) / 2 + z.offset))
            if (z.edge === "top") return {x: p, y: 0, width: len, height: z.size}
            if (z.edge === "bottom") return {x: p, y: sh - z.size, width: len, height: z.size}
            if (z.edge === "left") return {x: 0, y: p, width: z.size, height: len}
            return {x: sw - z.size, y: p, width: z.size, height: len}
        }
        case "corner": {
            const s = Math.max(6, z.size * 4)
            return {x: z.corner.indexOf("left") >= 0 ? 0 : sw - s, y: z.corner.indexOf("top") >= 0 ? 0 : sh - s, width: s, height: s}
        }
        case "proximity": {
            const d = z.distance
            const x = Math.max(0, r.x - d), y = Math.max(0, r.y - d)
            return {x: x, y: y, width: Math.min(sw, r.x + r.width + d) - x, height: Math.min(sh, r.y + r.height + d) - y}
        }
        case "custom": {
            const xs = z.points.map(p => p[0]), ys = z.points.map(p => p[1])
            const x = Math.max(0, Math.min.apply(null, xs)), y = Math.max(0, Math.min.apply(null, ys))
            return {x: x, y: y, width: Math.max(1, Math.min(sw, Math.max.apply(null, xs)) - x), height: Math.max(1, Math.min(sh, Math.max.apply(null, ys)) - y)}
        }
        default: return {x: Math.max(0, z.x), y: Math.max(0, z.y), width: Math.max(1, Math.min(sw - Math.max(0, z.x), z.width)), height: Math.max(1, Math.min(sh - Math.max(0, z.y), z.height))}
        }
    }
    // Polígono → tiras horizontales de 4 px dentro de la ventana de la zona.
    function strips(z, box) {
        const out = [], pts = z.points.map(p => [p[0] - box.x, p[1] - box.y])
        for (let y = 0; y < box.height; y += 4) {
            const yc = y + 2, xs = []
            for (let i = 0; i < pts.length; i++) {
                const a = pts[i], b = pts[(i + 1) % pts.length]
                if ((a[1] <= yc && b[1] > yc) || (b[1] <= yc && a[1] > yc)) xs.push(a[0] + (yc - a[1]) / (b[1] - a[1]) * (b[0] - a[0]))
            }
            xs.sort((p, q) => p - q)
            for (let i = 0; i + 1 < xs.length; i += 2) out.push({x: Math.floor(xs[i]), y: y, width: Math.max(1, Math.ceil(xs[i + 1] - xs[i])), height: 4})
        }
        return out.slice(0, 256)
    }
    Variants {
        model: zones.list
        PanelWindow {
            id: win
            required property var modelData
            readonly property var z: modelData
            readonly property var box: zones.rectOf(z)
            screen: zones.screen
            anchors { top: true; left: true }
            margins { left: Math.round(box.x); top: Math.round(box.y) }
            implicitWidth: Math.max(1, Math.round(box.width))
            implicitHeight: Math.max(1, Math.round(box.height))
            exclusionMode: ExclusionMode.Ignore
            color: zones.showing ? Qt.rgba(1, .36, .58, .22) : "transparent"
            WlrLayershell.namespace: "rory-bar-zone"
            WlrLayershell.layer: ctl.bar && ctl.bar.stacking === "top" ? WlrLayer.Overlay : WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            readonly property var stripRects: z.kind === "custom" ? zones.strips(z, box) : []
            Instantiator {
                id: stripRegions
                model: win.stripRects
                delegate: Region { required property var modelData; x: modelData.x; y: modelData.y; width: modelData.width; height: modelData.height }
                onObjectAdded: win.regionsChanged()
                onObjectRemoved: win.regionsChanged()
            }
            signal regionsChanged()
            property var regionList: []
            onRegionsChanged: { const r = []; for (let i = 0; i < stripRegions.count; i++) r.push(stripRegions.objectAt(i)); regionList = r }
            mask: Region {
                item: win.z.kind === "custom" ? null : area
                shape: win.z.kind === "circle" ? RegionShape.Ellipse : RegionShape.Rect
                regions: win.z.kind === "custom" ? win.regionList : []
            }
            Rectangle {   // contorno de la zona en edición
                anchors.fill: parent
                visible: zones.showing
                color: "transparent"; border.color: "#ff7fa8"; border.width: 1
                radius: win.z.kind === "circle" ? Math.min(width, height) / 2 : 0
            }
            Item {
                id: area
                anchors.fill: parent
                property real moved: 0
                property point last: Qt.point(-1, -1)
                HoverHandler {
                    id: hover
                    onHoveredChanged: {
                        if (hovered) { area.moved = 0; area.last = point.position; if (win.z.activation === "hover") dwell.restart() }
                        else { dwell.stop(); if (win.z.activation === "hover") zones.ctl.zone(false) }
                    }
                    onPointChanged: {
                        if (area.last.x >= 0) area.moved += Math.abs(point.position.x - area.last.x) + Math.abs(point.position.y - area.last.y)
                        area.last = point.position
                    }
                }
                TapHandler {
                    enabled: win.z.activation === "click"
                    onTapped: zones.ctl.zone(!zones.ctl.zoneHot)
                }
                Timer {
                    id: dwell
                    interval: Math.max(1, win.z.dwell)
                    onTriggered: {
                        if (!hover.hovered) return
                        if (area.moved < win.z.sensitivity) { restart(); return }
                        zones.ctl.zone(true)
                    }
                }
            }
        }
    }
}
