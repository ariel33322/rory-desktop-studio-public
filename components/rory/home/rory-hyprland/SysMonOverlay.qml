pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "StudioStyle.js" as S
import "decor"
import "monitor"

// Optional desktop overlay of Rory System Monitor: a small translucent panel
// on the Bottom layer (over the wallpaper, under the windows) that never takes
// clicks or focus. Enabled from the monitor's toolbar or its settings.
PanelWindow {
    id: overlay
    required property ShellScreen modelData
    required property var studio
    required property var service
    readonly property var cfg: service.settings
    readonly property var ui: S.tokens(studio.roryBarTheme)
    readonly property var snap: service.sample
    readonly property var metrics: cfg.overlayMetrics.split(",").filter(x => x)
    readonly property string corner: cfg.overlayCorner
    // Rory System Monitor Studio draws instead while it has a design (or is being edited).
    property bool replaced: false
    screen: modelData
    visible: cfg.overlayEnabled && modelData === studio.targetScreen && !replaced
    anchors {
        top: corner.startsWith("top")
        bottom: corner.startsWith("bottom")
        left: corner.endsWith("left")
        right: corner.endsWith("right")
    }
    margins {
        top: corner.startsWith("top") ? cfg.overlayMarginY : 0
        bottom: corner.startsWith("bottom") ? cfg.overlayMarginY : 0
        left: corner.endsWith("left") ? cfg.overlayMarginX : 0
        right: corner.endsWith("right") ? cfg.overlayMarginX : 0
    }
    implicitWidth: Math.ceil(panel.width * cfg.overlayScale)
    implicitHeight: Math.ceil(panel.height * cfg.overlayScale)
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: Region { width: 0; height: 0 }
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "rory-monitor-overlay"

    function tone(value, warn, crit) {
        const l = service.level(value, warn, crit)
        return l === "crit" ? cfg.colorCrit : l === "warn" ? cfg.colorWarn : l === "none" ? ui.faint : (cfg.colorOk || ui.accent)
    }

    Rectangle {
        id: panel
        width: 236
        height: column.implicitHeight + 20
        scale: overlay.cfg.overlayScale
        transformOrigin: Item.TopLeft
        radius: 12
        color: S.alpha(overlay.ui.bg, .78 * overlay.cfg.overlayOpacity)
        border.color: S.alpha(overlay.ui.borderStrong, overlay.cfg.overlayOpacity)
        opacity: Math.max(.35, overlay.cfg.overlayOpacity)
        DecorHost { anchors.fill: parent; component: "monitor"; theme: overlay.studio.roryBarTheme; pointerEnabled: false; open: overlay.visible }
        FrameProbe { surface: "overlay" }
        ColumnLayout {
            id: column
            x: 10; y: 10; width: parent.width - 20
            spacing: 6
            Text { text: overlay.snap ? "Rory · " + overlay.service.duration(overlay.snap.uptime) : "Rory · leyendo…"; color: overlay.ui.muted; font.pixelSize: 11 }
            Row {
                visible: overlay.metrics.includes("cpu")
                Layout.fillWidth: true
                spacing: 6
                Text { width: 64; text: "CPU"; color: overlay.ui.text; font.pixelSize: 12 }
                Text { width: 46; text: overlay.service.pct(overlay.snap?.cpu.total ?? null); color: overlay.tone(overlay.snap?.cpu.total ?? null, overlay.cfg.warnCpu, overlay.cfg.critCpu); font.pixelSize: 12; font.weight: Font.DemiBold }
                SysMonGraph { visible: overlay.cfg.overlayGraphs; width: 100; height: 18; service: overlay.service; keys: ["cpu"]; colors: [overlay.ui.accent]; grid: "transparent"; lineWidth: 1.2 }
            }
            Row {
                visible: overlay.metrics.includes("mem")
                spacing: 6
                Text { width: 64; text: "RAM"; color: overlay.ui.text; font.pixelSize: 12 }
                Text { width: 46; readonly property var v: overlay.snap ? overlay.snap.mem.used / overlay.snap.mem.total * 100 : null
                    text: overlay.service.pct(v); color: overlay.tone(v, overlay.cfg.warnMem, overlay.cfg.critMem); font.pixelSize: 12; font.weight: Font.DemiBold }
                SysMonGraph { visible: overlay.cfg.overlayGraphs; width: 100; height: 18; service: overlay.service; keys: ["mem"]; colors: [overlay.ui.accent2]; grid: "transparent"; lineWidth: 1.2 }
            }
            Repeater {
                model: overlay.metrics.includes("gpu") && overlay.snap ? overlay.snap.gpus : []
                Row {
                    required property var modelData
                    spacing: 6
                    Text { width: 64; text: modelData.kind === "integrated" ? "iGPU" : "dGPU"; color: overlay.ui.text; font.pixelSize: 12 }
                    Text { width: 46; text: modelData.state === "suspended" ? "reposo" : overlay.service.pct(modelData.util)
                        color: overlay.tone(modelData.util, overlay.cfg.warnGpu, overlay.cfg.critGpu); font.pixelSize: 12; font.weight: Font.DemiBold }
                    Text { text: modelData.temp ? modelData.temp + " °C" : ""; color: overlay.ui.muted; font.pixelSize: 11 }
                }
            }
            Row {
                visible: overlay.metrics.includes("temp")
                spacing: 6
                readonly property var t: overlay.snap ? overlay.service.cpuTemperature() : null
                Text { width: 64; text: "Temp."; color: overlay.ui.text; font.pixelSize: 12 }
                Text { width: 46; text: parent.t ? Math.round(parent.t.value) + " °C" : "N/D"; color: overlay.tone(parent.t ? parent.t.value : null, overlay.cfg.warnTemp, overlay.cfg.critTemp); font.pixelSize: 12; font.weight: Font.DemiBold }
                SysMonGraph { visible: overlay.cfg.overlayGraphs; width: 100; height: 18; service: overlay.service; keys: ["tempcpu"]; colors: [overlay.cfg.colorWarn]; grid: "transparent"; maximum: 0; minimumScale: 60; lineWidth: 1.2 }
            }
            Text {
                visible: overlay.metrics.includes("net")
                text: "Red  ↓ " + overlay.service.bytes(overlay.service.latest("rx"), true) + "  ↑ " + overlay.service.bytes(overlay.service.latest("tx"), true)
                color: overlay.ui.text; font.pixelSize: 12
            }
            Text {
                visible: overlay.metrics.includes("disk")
                text: "Disco  L " + overlay.service.bytes(overlay.service.latest("dread"), true) + "  E " + overlay.service.bytes(overlay.service.latest("dwrite"), true)
                color: overlay.ui.text; font.pixelSize: 12
            }
            Text {
                visible: overlay.metrics.includes("battery") && !!overlay.snap && overlay.snap.battery.length > 0
                readonly property var b: overlay.snap?.battery[0] ?? null
                text: b ? "Batería  " + b.capacity + " %" + (b.power ? " · " + b.power.toFixed(1) + " W" : "") : ""
                color: overlay.ui.text; font.pixelSize: 12
            }
            Text {
                visible: overlay.metrics.includes("rory")
                text: overlay.service.rory ? "Rory  " + overlay.service.rory.total.cpu.toFixed(1) + " % · " + overlay.service.bytes(overlay.service.rory.total.rss) : "Rory  (abre el monitor para medir)"
                color: overlay.ui.text; font.pixelSize: 12
            }
        }
    }
}
