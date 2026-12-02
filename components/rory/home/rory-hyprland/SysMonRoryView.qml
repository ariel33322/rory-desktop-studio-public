pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "StudioStyle.js" as S
import "decor"
import "monitor"

// Rory System Monitor › Rory Studio: what our own environment costs.
// Several modules share one Quickshell process, so their CPU is never split
// with invented numbers. Instead the view shows real, separable signals:
// per-process and per-thread CPU (GUI vs. render thread), frames presented by
// each surface, decoration activity, and an A/B impact analysis that pauses a
// component's decorations for a few seconds and measures the difference.
ColumnLayout {
    id: view
    required property var service
    required property var ui
    required property var levelColor
    spacing: 12

    readonly property var rory: service.rory
    readonly property var surfaceLabels: ({
        "rory-bar": "RoryBar", "taskbar": "Barra modular", "panels": "Paneles emergentes", "notifications": "Notificaciones",
        "control": "Centro de control", "studio": "Super+P", "studio-clock": "Editor del reloj", "studio-audio": "Editor del visualizador",
        "monitor": "Este monitor", "clock": "Reloj del escritorio", "wallpaper": "Fondo y visualizador", "overlay": "Superposición del monitor",
        "phone": "Teléfono"
    })
    readonly property var componentLabels: ({
        rorybar: "RoryBar", taskbar: "Barra modular", phone: "Teléfono", phoneLock: "Bloqueo del teléfono", control: "Centro de control",
        notifications: "Notificaciones", panels: "Paneles emergentes", monitor: "Monitor", studio: "Super+P y editores",
        clock: "Reloj", visualizer: "Visualizadores"
    })
    function groupColor(id) { return id === "hyprland" ? ui.muted : id === "cava" ? ui.accent2 : ui.accent }

    component Card: SysMonCard { Layout.fillWidth: true; ui: view.ui }
    component Line: RowLayout {
        id: line
        property string label: ""
        property string value: ""
        Layout.fillWidth: true
        Text { Layout.fillWidth: true; text: line.label; color: view.ui.muted; font.pixelSize: 12; elide: Text.ElideRight }
        Text { text: line.value; color: view.ui.strong; font.pixelSize: 12 }
    }

    Card {
        title: "Consumo combinado"
        note: view.rory ? view.rory.total.pids + " procesos, sin contar ninguno dos veces" : "midiendo…"
        RowLayout {
            Layout.fillWidth: true
            spacing: 16
            SysMonGauge {
                Layout.preferredWidth: 110; width: 110
                value: view.rory ? Math.min(100, view.rory.total.cpu) : null
                text: view.rory ? view.rory.total.cpu.toFixed(1) + "%" : "N/D"
                caption: view.rory ? view.service.bytes(view.rory.total.rss) : ""
                color: view.levelColor(value, 25, 50); track: view.ui.track; ink: view.ui.strong; muted: view.ui.muted
            }
            ColumnLayout {
                Layout.fillWidth: true
                SysMonGraph { Layout.fillWidth: true; Layout.preferredHeight: 80; service: view.service; keys: ["rory:rory", "rory:phone", "rory:cava"]
                    colors: [view.ui.accent, view.ui.text, view.ui.accent2]; maximum: 0; minimumScale: 5; fill: true; grid: S.alpha(view.ui.border, .5) }
                Text {
                    Layout.fillWidth: true
                    text: "% de un hilo de CPU (100 % = un núcleo lógico completo). Incluye Quickshell de Rory, el teléfono, CAVA, los servicios auxiliares y este muestreo; Hyprland se muestra aparte."
                    color: view.ui.faint; font.pixelSize: 11; wrapMode: Text.WordWrap
                }
            }
        }
    }

    Repeater {
        model: view.rory ? view.rory.groups : []
        Card {
            id: group
            required property var modelData
            title: modelData.label
            note: modelData.cpu.toFixed(2) + " % · " + view.service.bytes(modelData.rss) + (modelData.id === "hyprland" ? " · compositor, no forma parte de Rory" : "")
            SysMonMeter { Layout.fillWidth: true; value: Math.min(100, group.modelData.cpu * 4); color: view.groupColor(group.modelData.id); track: view.ui.track; barHeight: 5 }
            Repeater {
                model: group.modelData.procs
                ColumnLayout {
                    id: proc
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 3
                    Line { label: proc.modelData.role + "  (" + proc.modelData.pid + ")"; value: proc.modelData.cpu.toFixed(2) + " % · " + view.service.bytes(proc.modelData.rss) }
                    Flow {
                        Layout.fillWidth: true
                        visible: (proc.modelData.threads ?? []).length > 0
                        spacing: 6
                        Repeater {
                            model: proc.modelData.threads ?? []
                            StudioChip {
                                required property var modelData
                                text: modelData.name + " " + modelData.cpu.toFixed(2) + " %"
                                hint: modelData.name === "QSGRenderThread" ? "Hilo de renderizado: animaciones, decoraciones y redibujado"
                                    : modelData.name === "qs" || modelData.name === "quickshell" ? "Hilo principal: lógica QML, enlaces y eventos" : "Hilo auxiliar"
                            }
                        }
                    }
                }
            }
            SysMonGraph { Layout.fillWidth: true; Layout.preferredHeight: 46; service: view.service; keys: ["rory:" + group.modelData.id]
                colors: [view.groupColor(group.modelData.id)]; maximum: 0; minimumScale: 2; grid: "transparent" }
        }
    }

    Card {
        title: "Fotogramas por superficie"
        note: view.service.instrumenting ? "medición activa" : "activa la instrumentación en Ajustes"
        Text {
            Layout.fillWidth: true
            text: "Cada componente de Rory dibuja en su propia superficie Wayland. Una superficie en reposo no presenta fotogramas; las animaciones y decoraciones activas sí. Así se identifica qué componente está redibujando."
            color: view.ui.faint; font.pixelSize: 11; wrapMode: Text.WordWrap
        }
        Repeater {
            model: Object.keys(view.service.frameRates).sort((a, b) => view.service.frameRates[b] - view.service.frameRates[a])
            SysMonMeter {
                required property string modelData
                Layout.fillWidth: true
                label: view.surfaceLabels[modelData] ?? modelData
                value: Math.min(100, view.service.frameRates[modelData] / 60 * 100)
                detail: view.service.frameRates[modelData].toFixed(1) + " fps"
                color: view.levelColor(view.service.frameRates[modelData], 20, 45); track: view.ui.track; ink: view.ui.text; muted: view.ui.muted
            }
        }
        Text {
            Layout.fillWidth: true
            visible: view.service.instrumenting && Object.keys(view.service.frameRates).length === 0
            text: "Ninguna superficie de Rory se ha redibujado en el último intervalo, aparte de las que no se muestran aquí."
            color: view.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap
        }
        Line {
            visible: !!view.service.phoneStats
            label: "Teléfono (proceso propio)"
            value: view.service.phoneStats ? (view.service.phoneStats.visible ? view.service.phoneStats.fps.toFixed(1) + " fps" : "oculto") + " · "
                + view.service.phoneStats.layers + " capas decorativas" : ""
        }
    }

    Card {
        title: "Decoraciones activas"
        note: "Studio › Decoraciones"
        Repeater {
            model: Object.keys(view.service.decorStats)
            Line {
                required property string modelData
                readonly property var s: view.service.decorStats[modelData]
                label: (view.componentLabels[modelData] ?? modelData) + (s.hosts > 2 ? " (" + Math.round(s.hosts / 2) + " pantallas)" : "")
                value: s.layers + " capas · " + s.instances + " piezas · " + s.particles + " partículas" + (s.animating ? " · animando" : "")
            }
        }
        Text {
            Layout.fillWidth: true
            visible: Object.keys(view.service.decorStats).every(k => view.service.decorStats[k].layers === 0)
            text: "No hay decoraciones del sistema universal activas. Las decoraciones integradas (Crimson, Sakura) forman parte de cada componente."
            color: view.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap
        }
    }

    // ── A/B impact analysis ─────────────────────────────────────────────
    Card {
        id: impact
        title: "Análisis de impacto"
        note: running ? phaseText : results.length ? "último análisis" : ""
        property bool running: false
        property var queue: []
        property string target: ""
        property string phase: ""
        property var samplesOn: []
        property var samplesOff: []
        property var results: []
        readonly property int windowMs: 8000
        readonly property string phaseText: (view.componentLabels[target] ?? target) + " · " + (phase === "on" ? "con decoraciones" : "en pausa")
        readonly property var candidates: Object.keys(DecorBus.document.components).filter(id => DecorBus.document.components[id].layers.some(l => l.enabled))
        function start() {
            results = []
            queue = candidates.slice()
            running = queue.length > 0
            next()
        }
        function next() {
            if (target) DecorBus.suspend(target, false)
            if (!queue.length) { running = false; target = ""; phase = ""; return }
            target = queue.shift()
            samplesOn = []; samplesOff = []
            phase = "on"
            timer.restart()
        }
        function stop() { queue = []; if (target) DecorBus.suspend(target, false); running = false; target = ""; phase = "" }
        function mean(list, key) { return list.length ? list.reduce((a, s) => a + s[key], 0) / list.length : 0 }
        Timer {
            id: timer
            interval: impact.windowMs
            onTriggered: {
                if (impact.phase === "on") {
                    impact.phase = "off"
                    DecorBus.suspend(impact.target, true)
                    restart()
                } else {
                    const on = impact.samplesOn, off = impact.samplesOff
                    impact.results = impact.results.concat([{component: impact.target, cpuOn: impact.mean(on, "cpu"), cpuOff: impact.mean(off, "cpu"),
                        fpsOn: impact.mean(on, "fps"), fpsOff: impact.mean(off, "fps"), n: Math.min(on.length, off.length)}])
                    impact.next()
                }
            }
        }
        Connections {
            target: view.service
            enabled: impact.running
            function onRevisionChanged() {
                const g = view.rory?.groups.find(x => x.id === "rory")
                if (!g) return
                const fps = Object.values(view.service.frameRates).reduce((a, b) => a + b, 0)
                const sample = {cpu: g.cpu, fps: fps}
                if (impact.phase === "on") impact.samplesOn = impact.samplesOn.concat([sample])
                else if (impact.phase === "off") impact.samplesOff = impact.samplesOff.concat([sample])
            }
        }
        Component.onDestruction: stop()
        Text {
            Layout.fillWidth: true
            text: "Mide cada componente con decoraciones durante 8 s y después con ellas en pausa otros 8 s, y compara la CPU del proceso de Rory y los fotogramas. Las decoraciones vuelven solas al terminar; no se modifica ningún ajuste. Mantén el escritorio en reposo durante la medición."
            color: view.ui.faint; font.pixelSize: 11; wrapMode: Text.WordWrap
        }
        RowLayout {
            StudioButton { text: impact.running ? "Detener" : "Analizar " + impact.candidates.length + " componentes"; symbol: impact.running ? "close" : "play"
                kind: "primary"; enabled: impact.running || impact.candidates.length > 0; onClicked: impact.running ? impact.stop() : impact.start() }
            Text { visible: impact.candidates.length === 0 && !impact.running; text: "No hay decoraciones que analizar."; color: view.ui.muted; font.pixelSize: 12 }
        }
        Repeater {
            model: impact.results
            Line {
                required property var modelData
                label: view.componentLabels[modelData.component] ?? modelData.component
                value: (modelData.cpuOn - modelData.cpuOff >= 0 ? "+" : "") + (modelData.cpuOn - modelData.cpuOff).toFixed(2) + " % CPU · "
                    + (modelData.fpsOn - modelData.fpsOff >= 0 ? "+" : "") + (modelData.fpsOn - modelData.fpsOff).toFixed(1) + " fps"
                    + (modelData.n < 3 ? " · pocas muestras" : "")
            }
        }
    }
}
