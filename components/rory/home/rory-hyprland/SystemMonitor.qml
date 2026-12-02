pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "StudioStyle.js" as S
import "decor"
import "monitor"

// Rory System Monitor: full window (overview and detailed views) or compact
// card. Opened from RoryBar, the phone, Super+P (Studio) or IPC. Nothing is
// sampled or animated while it is closed.
PanelWindow {
    id: win
    required property ShellScreen modelData
    required property var studio
    required property var service
    readonly property var cfg: service.settings
    readonly property bool shown: studio.monitorOpen && modelData === studio.targetScreen
    readonly property bool compact: cfg.mode === "compact"
    readonly property string theme: studio.roryBarTheme
    readonly property var ui: S.tokens(theme)
    readonly property var snap: service.sample
    screen: modelData
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    visible: shown || card.reveal > .01
    WlrLayershell.namespace: "rory-system-monitor"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: shown && !compact ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    mask: Region { item: win.shown ? card : null; Region { item: win.shown && card.Overlay.overlay && card.Overlay.overlay.visible ? card.Overlay.overlay : null } }

    // Tab state lives in the settings so the monitor reopens where it was.
    readonly property var tabs: [
        {id: "overview", title: "Resumen", symbol: "chart"},
        {id: "cpu", title: "Procesador", symbol: "cpu"},
        {id: "gpu", title: "GPU", symbol: "sparkle"},
        {id: "memory", title: "Memoria y discos", symbol: "memory"},
        {id: "network", title: "Red", symbol: "network"},
        {id: "battery", title: "Batería", symbol: "battery"},
        {id: "processes", title: "Procesos", symbol: "list"},
        {id: "rory", title: "Rory Studio", symbol: "flower"},
        {id: "history", title: "Historial", symbol: "history"},
        {id: "settings", title: "Ajustes", symbol: "settings"}
    ]
    readonly property string tab: tabs.some(t => t.id === cfg.tab) ? cfg.tab : "overview"
    // The process scan only runs for the views that show it.
    Binding { target: win.service; property: "wantProcesses"; value: win.shown && !win.compact && (win.tab === "processes"); when: win.shown }
    Binding { target: win.service; property: "wantRory"; value: win.shown && !win.compact && (win.tab === "rory" || win.tab === "overview"); when: win.shown }

    function levelColor(value, warn, crit) {
        const l = service.level(value, warn, crit)
        return l === "crit" ? cfg.colorCrit : l === "warn" ? cfg.colorWarn : l === "none" ? ui.faint : (cfg.colorOk || ui.accent)
    }
    function gpuMain() {
        if (!snap) return null
        const active = snap.gpus.filter(g => g.util !== null && g.state === "active")
        return active.sort((a, b) => (b.util ?? 0) - (a.util ?? 0))[0] ?? snap.gpus[0] ?? null
    }
    function tempPct(t) { return t ? Math.min(100, t.value / (t.crit || 100) * 100) : null }

    StudioSurface {
        id: card
        theme: win.theme
        shown: win.shown
        probeName: "monitor"
        decorComponent: "monitor"
        readonly property real fullW: Math.min(win.width - 32, Math.max(720, win.cfg.fullWidth))
        readonly property real fullH: Math.min(win.height - 48, Math.max(480, win.cfg.fullHeight))
        width: win.compact ? 316 : fullW
        height: win.compact ? compactBody.implicitHeight + 24 : fullH
        x: win.compact ? (win.cfg.compactX >= 0 ? Math.min(win.width - width - 8, win.cfg.compactX) : win.width - width - 24) : (win.width - width) / 2
        y: win.compact ? (win.cfg.compactY >= 0 ? Math.min(win.height - height - 8, win.cfg.compactY) : 72) : (win.height - height) / 2
        Behavior on width { enabled: card.settled; NumberAnimation { duration: S.slow; easing.type: Easing.OutCubic } }
        Behavior on height { enabled: card.settled; NumberAnimation { duration: S.slow; easing.type: Easing.OutCubic } }

        // ── Compact card ───────────────────────────────────────────────
        ColumnLayout {
            id: compactBody
            visible: win.compact
            x: 12; y: 12; width: card.width - 24
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                MouseArea {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 26
                    cursorShape: Qt.SizeAllCursor
                    property point start
                    onPressed: e => start = Qt.point(e.x, e.y)
                    onPositionChanged: e => {
                        if (!pressed) return
                        win.cfg.compactX = Math.round(Math.max(0, Math.min(win.width - card.width, card.x + e.x - start.x)))
                        win.cfg.compactY = Math.round(Math.max(0, Math.min(win.height - card.height, card.y + e.y - start.y)))
                    }
                    RowLayout {
                        anchors.fill: parent
                        spacing: 6
                        StudioIcon { name: "chart"; size: 16; color: win.ui.accent }
                        Text { Layout.fillWidth: true; text: "Monitor"; color: win.ui.strong; font.pixelSize: 13; font.weight: Font.DemiBold }
                    }
                }
                StudioButton { iconOnly: true; symbol: "expand"; kind: "ghost"; text: "Modo completo"; onClicked: win.cfg.mode = "full" }
                StudioButton { iconOnly: true; symbol: "close"; kind: "ghost"; text: "Cerrar"; onClicked: win.studio.closeMonitor() }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: 4
                columnSpacing: 4
                SysMonGauge { Layout.fillWidth: true; Layout.preferredWidth: 64; width: 64; animate: DecorBus.perf.quality !== "low"; label: "CPU"; value: win.snap?.cpu.total ?? null
                    color: win.levelColor(value, win.cfg.warnCpu, win.cfg.critCpu); track: win.ui.track; ink: win.ui.strong; muted: win.ui.muted }
                SysMonGauge { Layout.fillWidth: true; Layout.preferredWidth: 64; width: 64; animate: DecorBus.perf.quality !== "low"; label: "RAM"
                    value: win.snap ? win.snap.mem.used / win.snap.mem.total * 100 : null
                    color: win.levelColor(value, win.cfg.warnMem, win.cfg.critMem); track: win.ui.track; ink: win.ui.strong; muted: win.ui.muted }
                SysMonGauge { Layout.fillWidth: true; Layout.preferredWidth: 64; width: 64; animate: DecorBus.perf.quality !== "low"; label: "GPU"; value: win.gpuMain()?.util ?? null
                    color: win.levelColor(value, win.cfg.warnGpu, win.cfg.critGpu); track: win.ui.track; ink: win.ui.strong; muted: win.ui.muted }
                SysMonGauge { Layout.fillWidth: true; Layout.preferredWidth: 64; width: 64; animate: DecorBus.perf.quality !== "low"; label: "Temp."
                    readonly property var t: win.snap ? win.service.cpuTemperature() : null
                    value: win.tempPct(t); text: t ? Math.round(t.value) + "°" : "N/D"
                    color: win.levelColor(t ? t.value : null, win.cfg.warnTemp, win.cfg.critTemp); track: win.ui.track; ink: win.ui.strong; muted: win.ui.muted }
            }
            SysMonGraph { Layout.fillWidth: true; Layout.preferredHeight: 56; service: win.service; keys: ["cpu", "mem"]; colors: [win.ui.accent, win.ui.muted]; grid: S.alpha(win.ui.border, .5) }
            RowLayout {
                Layout.fillWidth: true
                Text { Layout.fillWidth: true; text: "↓ " + win.service.bytes(win.service.latest("rx"), true); color: win.ui.text; font.pixelSize: 12 }
                Text { Layout.fillWidth: true; text: "↑ " + win.service.bytes(win.service.latest("tx"), true); color: win.ui.text; font.pixelSize: 12 }
                Text { text: win.snap ? "⏱ " + win.service.duration(win.snap.uptime) : ""; color: win.ui.muted; font.pixelSize: 11 }
            }
            Text { Layout.fillWidth: true; visible: win.service.error !== ""; text: win.service.error; color: win.ui.danger; font.pixelSize: 11; wrapMode: Text.WordWrap }
        }

        // ── Full window ────────────────────────────────────────────────
        ColumnLayout {
            visible: !win.compact
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10
            StudioHeader {
                Layout.fillWidth: true
                title: "Rory System Monitor"
                section: win.tabs.find(t => t.id === win.tab)?.title ?? ""
                symbol: "chart"
                showHome: true
                onHomeRequested: win.studio.home(win.modelData)
                onCloseRequested: win.studio.closeMonitor()
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                StudioTabs {
                    Layout.fillWidth: true
                    model: win.tabs
                    currentIndex: Math.max(0, win.tabs.findIndex(t => t.id === win.tab))
                    compactWidth: 900
                    onActivated: index => win.cfg.tab = win.tabs[index].id
                }
                StudioChip {
                    text: "Perfil: " + ({saver: "Ahorro", balanced: "Equilibrado", quality: "Calidad", custom: "Personalizado"})[DecorBus.perf.profile]
                        + (DecorBus.perf.reasons.length ? " · " + DecorBus.perf.reasons.join(", ") : "")
                    showDot: true; dot: win.ui.accent; interactive: true
                    hint: "Perfiles de rendimiento · clic para abrirlos en Studio"
                    onClicked: win.studio.open("performance", win.modelData)
                }
                StudioButton { iconOnly: true; symbol: "overlay"; kind: win.cfg.overlayEnabled ? "primary" : "ghost"; text: "Superposición sobre el escritorio"; onClicked: win.cfg.overlayEnabled = !win.cfg.overlayEnabled }
                StudioButton { iconOnly: true; symbol: "compress"; kind: "ghost"; text: "Modo compacto"; onClicked: win.cfg.mode = "compact" }
            }
            StudioNotice {
                Layout.fillWidth: true
                visible: win.service.error !== ""
                symbol: "info"
                title: "El muestreo no está disponible"
                text: win.service.error
            }
            ScrollView {
                id: scroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: availableWidth
                clip: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                Loader {
                    width: scroll.availableWidth
                    active: !win.compact && win.shown
                    sourceComponent: ({overview: overviewView, cpu: cpuView, gpu: gpuView, memory: memoryView, network: networkView,
                        battery: batteryView, processes: processView, rory: roryView, history: historyView, settings: settingsView})[win.tab]
                }
            }
        }
        // Resize from the bottom-right corner.
        MouseArea {
            visible: !win.compact
            width: 18; height: 18
            anchors.right: parent.right; anchors.bottom: parent.bottom
            cursorShape: Qt.SizeFDiagCursor
            property point start
            property size base
            onPressed: e => { start = mapToItem(null, e.x, e.y); base = Qt.size(card.width, card.height) }
            onPositionChanged: e => {
                if (!pressed) return
                const p = mapToItem(null, e.x, e.y)
                win.cfg.fullWidth = Math.round(Math.max(720, base.width + (p.x - start.x) * 2))
                win.cfg.fullHeight = Math.round(Math.max(480, base.height + (p.y - start.y) * 2))
            }
            StudioIcon { anchors.centerIn: parent; name: "resize"; size: 14; color: win.ui.faint }
        }
    }

    Shortcut { sequence: "Escape"; context: Qt.WindowShortcut; enabled: win.shown; onActivated: win.studio.closeMonitor() }

    // ── Shared pieces ───────────────────────────────────────────────────
    component Card: SysMonCard { Layout.fillWidth: true; ui: win.ui }
    component Line: RowLayout {
        id: line
        property string label: ""
        property string value: ""
        property color valueColor: win.ui.strong
        Layout.fillWidth: true
        Text { Layout.fillWidth: true; text: line.label; color: win.ui.muted; font.pixelSize: 12; elide: Text.ElideRight }
        Text { text: line.value; color: line.valueColor; font.pixelSize: 12; font.weight: Font.Medium; horizontalAlignment: Text.AlignRight }
    }
    component Meter: SysMonMeter { Layout.fillWidth: true; track: win.ui.track; ink: win.ui.text; muted: win.ui.muted }
    component Graph: SysMonGraph { Layout.fillWidth: true; Layout.preferredHeight: 90; service: win.service; grid: S.alpha(win.ui.border, .55) }
    component Gauge: SysMonGauge { Layout.preferredWidth: 118; width: 118; animate: DecorBus.perf.quality !== "low"; track: win.ui.track; ink: win.ui.strong; muted: win.ui.muted }
    component Waiting: Text {
        Layout.fillWidth: true
        visible: !win.snap
        text: win.service.running ? "Leyendo los sensores…" : "Monitor en pausa."
        color: win.ui.muted; font.pixelSize: 13
    }
    component Unavailable: Text { Layout.fillWidth: true; color: win.ui.faint; font.pixelSize: 12; wrapMode: Text.WordWrap }

    // ── Views ───────────────────────────────────────────────────────────
    Component {
        id: overviewView
        ColumnLayout {
            spacing: 12
            Waiting {}
            Flow {
                Layout.fillWidth: true
                spacing: 18
                Gauge { label: "Procesador"; value: win.snap?.cpu.total ?? null; caption: win.snap ? Math.round(win.service.latest("freq")) + " MHz" : ""
                    color: win.levelColor(value, win.cfg.warnCpu, win.cfg.critCpu) }
                Gauge { label: "Memoria"; value: win.snap ? win.snap.mem.used / win.snap.mem.total * 100 : null
                    caption: win.snap ? win.service.bytes(win.snap.mem.used) : ""; color: win.levelColor(value, win.cfg.warnMem, win.cfg.critMem) }
                Gauge { readonly property var g: win.gpuMain(); label: g ? "GPU " + (g.kind === "integrated" ? "integrada" : "dedicada") : "GPU"
                    value: g?.util ?? null; caption: g?.state === "suspended" ? "en reposo" : g?.freq ? g.freq + " MHz" : ""
                    color: win.levelColor(value, win.cfg.warnGpu, win.cfg.critGpu) }
                Gauge { readonly property var t: win.snap ? win.service.cpuTemperature() : null
                    label: "Temperatura CPU"; value: win.tempPct(t); text: t ? Math.round(t.value) + " °C" : "N/D"; caption: t?.crit ? "crít. " + t.crit + " °C" : ""
                    color: win.levelColor(t ? t.value : null, win.cfg.warnTemp, win.cfg.critTemp) }
                Gauge { readonly property var b: win.snap?.battery[0] ?? null
                    label: b ? "Batería" : "Batería no detectada"; value: b?.capacity ?? null
                    caption: b ? (b.status === "Discharging" ? (b.power !== null ? b.power.toFixed(1) + " W" : "descargando") : b.status === "Charging" ? "cargando" : "conectada") : ""
                    color: b && b.capacity <= 15 ? win.cfg.colorCrit : b && b.capacity <= 30 ? win.cfg.colorWarn : (win.cfg.colorOk || win.ui.accent) }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: width > 820 ? 2 : 1
                columnSpacing: 12; rowSpacing: 12
                Card {
                    title: "Procesador · historial"; note: win.snap ? win.service.pct(win.snap.cpu.total) : ""
                    Graph { keys: ["cpu"]; colors: [win.ui.accent] }
                }
                Card {
                    title: "Memoria"; note: win.snap ? win.service.bytes(win.snap.mem.used) + " de " + win.service.bytes(win.snap.mem.total) : ""
                    Graph { keys: ["mem", "swap"]; colors: [win.ui.accent2, win.ui.muted] }
                }
                Card {
                    title: "Red"; note: "↓ " + win.service.bytes(win.service.latest("rx"), true) + "  ↑ " + win.service.bytes(win.service.latest("tx"), true)
                    Graph { keys: ["rx", "tx"]; colors: [win.ui.accent, win.cfg.colorWarn]; maximum: 0; minimumScale: 32768 }
                }
                Card {
                    title: "Discos"; note: "L " + win.service.bytes(win.service.latest("dread"), true) + "  E " + win.service.bytes(win.service.latest("dwrite"), true)
                    Graph { keys: ["dread", "dwrite"]; colors: [win.ui.accent, win.cfg.colorWarn]; maximum: 0; minimumScale: 65536 }
                }
                Card {
                    title: "Rory Desktop Studio"; note: win.service.rory ? win.service.rory.total.cpu.toFixed(1) + " % CPU · " + win.service.bytes(win.service.rory.total.rss) : "midiendo…"
                    Graph { keys: ["rory"]; colors: [win.ui.accent]; maximum: 0; minimumScale: 5 }
                    StudioButton { text: "Ver el detalle por componente"; symbol: "chevron-right"; kind: "ghost"; onClicked: win.cfg.tab = "rory" }
                }
                Card {
                    title: "Sistema"
                    Line { label: "Tiempo de actividad"; value: win.snap ? win.service.duration(win.snap.uptime) : "—" }
                    Line { label: "Carga media (1/5/15 min)"; value: win.snap ? win.snap.cpu.load.map(v => v.toFixed(2)).join(" · ") : "—" }
                    Line { label: "Procesos"; value: win.service.procs ? String(win.service.procs.count) : "—" }
                    Line { label: "Intervalo de muestreo"; value: win.service.interval + " ms" }
                }
            }
        }
    }

    Component {
        id: cpuView
        ColumnLayout {
            spacing: 12
            Waiting {}
            Card {
                title: win.service.hello?.cpu.model ?? "Procesador"
                note: win.service.hello ? win.service.hello.cpu.cores + " núcleos · " + win.service.hello.cpu.threads + " hilos" : ""
                Graph { Layout.preferredHeight: 120; keys: ["cpu"]; colors: [win.ui.accent] }
                Line { label: "Uso total"; value: win.service.pct(win.snap?.cpu.total ?? null); valueColor: win.levelColor(win.snap?.cpu.total ?? null, win.cfg.warnCpu, win.cfg.critCpu) }
                Line { label: "Frecuencia media actual"; value: win.snap ? Math.round(win.service.latest("freq")) + " MHz" : "—" }
                Line { label: "Rango del procesador"; value: win.service.hello?.cpu.freqMin ? win.service.hello.cpu.freqMin + "–" + win.service.hello.cpu.freqMax + " MHz" : "No disponible" }
                Line { label: "Gobernador y controlador"; value: win.service.hello ? (win.service.hello.cpu.governor ?? "—") + " · " + (win.service.hello.cpu.driver ?? "—") : "—" }
                Line { label: "Presión de CPU (10 s)"; value: win.snap?.cpu.pressure !== undefined ? win.snap.cpu.pressure.toFixed(1) + " %" : "No disponible" }
            }
            Card {
                title: "Uso y frecuencia por hilo"
                GridLayout {
                    Layout.fillWidth: true
                    columns: width > 640 ? 2 : 1
                    columnSpacing: 14; rowSpacing: 10
                    Repeater {
                        model: win.snap ? win.snap.cpu.threads.length : 0
                        ColumnLayout {
                            required property int index
                            Layout.fillWidth: true
                            spacing: 2
                            Meter { label: "Hilo " + index; value: win.snap?.cpu.threads[index] ?? null
                                detail: win.service.pct(win.snap?.cpu.threads[index] ?? null) + (win.snap?.cpu.freq[index] ? " · " + win.snap.cpu.freq[index] + " MHz" : "")
                                color: win.levelColor(value, win.cfg.warnCpu, win.cfg.critCpu) }
                            id: threadCell
                            SysMonGraph { visible: win.cfg.showPerThread; Layout.fillWidth: true; Layout.preferredHeight: 34; service: win.service; keys: ["cpu" + threadCell.index]
                                colors: [win.ui.accent2]; grid: "transparent"; lineWidth: 1.2 }
                        }
                    }
                }
            }
            Card {
                title: "Temperaturas"; note: "hwmon"
                Repeater {
                    model: win.snap ? win.snap.temps : []
                    Meter {
                        required property var modelData
                        label: modelData.group + " · " + modelData.label
                        detail: modelData.value + " °C" + (modelData.crit ? " / " + modelData.crit + " °C" : "")
                        value: modelData.value / (modelData.crit || 100) * 100
                        color: win.levelColor(modelData.value, win.cfg.warnTemp, win.cfg.critTemp)
                    }
                }
                Unavailable { visible: !!win.snap && win.snap.temps.length === 0; text: "El sistema no expone sensores de temperatura (hwmon)." }
                Graph { keys: ["tempcpu"]; colors: [win.cfg.colorWarn]; maximum: 0; minimumScale: 60 }
            }
        }
    }

    Component {
        id: gpuView
        ColumnLayout {
            spacing: 12
            Waiting {}
            Unavailable { visible: !!win.snap && win.snap.gpus.length === 0; text: "No se detectaron GPU en /sys/class/drm." }
            Repeater {
                model: win.snap ? win.snap.gpus : []
                Card {
                    id: gpuCard
                    required property var modelData
                    readonly property var g: modelData
                    title: (g.name || g.vendor) + " · " + (g.kind === "integrated" ? "integrada" : "dedicada")
                    note: g.vendor + " · " + (g.driver || "sin controlador") + " · " + g.id
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 14
                        Gauge { value: gpuCard.g.util; label: "Utilización"; caption: gpuCard.g.state === "suspended" ? "en reposo" : ""
                            color: win.levelColor(gpuCard.g.util, win.cfg.warnGpu, win.cfg.critGpu) }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Line { label: "Estado"; value: ({active: "Activa", suspended: "En reposo (D3)", unavailable: "Sin métricas"})[gpuCard.g.state] ?? gpuCard.g.state }
                            Line { label: "Frecuencia"; value: gpuCard.g.freq ? gpuCard.g.freq + (gpuCard.g.freqMax ? " / " + gpuCard.g.freqMax : "") + " MHz" : "No disponible" }
                            Line { label: "Temperatura"; value: gpuCard.g.temp !== null && gpuCard.g.temp !== undefined ? gpuCard.g.temp + " °C" : "No disponible"
                                valueColor: win.levelColor(gpuCard.g.temp, win.cfg.warnTemp, win.cfg.critTemp) }
                            Line { label: "Consumo"; value: gpuCard.g.power !== null && gpuCard.g.power !== undefined ? gpuCard.g.power.toFixed(1) + " W" : "No informado" }
                            Line { label: "Origen del dato de uso"; value: gpuCard.g.utilSource ?? "No disponible" }
                        }
                    }
                    Meter { visible: !!gpuCard.g.memTotal; label: "VRAM"; value: gpuCard.g.memTotal ? gpuCard.g.memUsed / gpuCard.g.memTotal * 100 : null
                        detail: win.service.bytes(gpuCard.g.memUsed) + " usada · " + win.service.bytes(gpuCard.g.memTotal - (gpuCard.g.memUsed ?? 0)) + " libre de " + win.service.bytes(gpuCard.g.memTotal)
                        color: win.levelColor(value, win.cfg.warnMem, win.cfg.critMem) }
                    Unavailable { visible: gpuCard.g.note !== ""; text: gpuCard.g.note }
                    Graph { keys: ["gpu:" + gpuCard.g.id]; colors: [win.ui.accent] }
                }
            }
            Unavailable { text: "La GPU NVIDIA de los equipos híbridos solo se consulta (mediante NVML, sin ejecutar nvidia-smi) cuando el núcleo la marca como activa, para no despertarla. La utilización de Intel se estima con la residencia RC6 porque i915 no publica un porcentaje directo." }
        }
    }

    Component {
        id: memoryView
        ColumnLayout {
            spacing: 12
            Waiting {}
            Card {
                title: "Memoria RAM"; note: win.snap ? win.service.bytes(win.snap.mem.total) : ""
                Meter { label: "En uso"; value: win.snap ? win.snap.mem.used / win.snap.mem.total * 100 : null
                    detail: win.snap ? win.service.bytes(win.snap.mem.used) + " · disponible " + win.service.bytes(win.snap.mem.available) : ""
                    color: win.levelColor(value, win.cfg.warnMem, win.cfg.critMem) }
                Line { label: "Caché y búferes (recuperables)"; value: win.snap ? win.service.bytes(win.snap.mem.cached + win.snap.mem.buffers) : "—" }
                Meter { visible: !!win.snap && win.snap.mem.swapTotal > 0; label: "Swap"; value: win.snap && win.snap.mem.swapTotal ? win.snap.mem.swapUsed / win.snap.mem.swapTotal * 100 : null
                    detail: win.snap ? win.service.bytes(win.snap.mem.swapUsed) + " de " + win.service.bytes(win.snap.mem.swapTotal) : ""; color: win.ui.accent2 }
                Unavailable { visible: !!win.snap && win.snap.mem.swapTotal === 0; text: "No hay memoria de intercambio (swap) configurada." }
                Graph { keys: ["mem", "swap"]; colors: [win.ui.accent, win.ui.muted] }
            }
            Card {
                title: "Almacenamiento"
                Repeater {
                    model: win.snap ? win.snap.fs : []
                    Meter {
                        required property var modelData
                        label: modelData.mount + "  ·  " + modelData.type
                        value: modelData.used / modelData.total * 100
                        detail: win.service.bytes(modelData.used) + " usados · " + win.service.bytes(modelData.avail) + " libres de " + win.service.bytes(modelData.total)
                        color: win.levelColor(value, 85, 95)
                    }
                }
            }
            Card {
                title: "Lectura y escritura"
                Repeater {
                    model: win.snap ? win.snap.disks : []
                    Line { required property var modelData; label: modelData.name; value: "L " + win.service.bytes(modelData.read, true) + "   E " + win.service.bytes(modelData.write, true) }
                }
                Graph { keys: ["dread", "dwrite"]; colors: [win.ui.accent, win.cfg.colorWarn]; maximum: 0; minimumScale: 65536 }
            }
        }
    }

    Component {
        id: networkView
        ColumnLayout {
            spacing: 12
            Waiting {}
            Card {
                title: "Tráfico total"; note: "↓ descarga · ↑ subida"
                Graph { Layout.preferredHeight: 130; keys: ["rx", "tx"]; colors: [win.ui.accent, win.cfg.colorWarn]; maximum: 0; minimumScale: 32768 }
            }
            Repeater {
                model: win.snap ? win.snap.net : []
                Card {
                    required property var modelData
                    title: modelData.name; note: modelData.up ? "conectada" : "sin conexión"
                    Line { label: "Descarga"; value: win.service.bytes(modelData.rx, true) }
                    Line { label: "Subida"; value: win.service.bytes(modelData.tx, true) }
                    Line { label: "Recibido / enviado desde el arranque"; value: win.service.bytes(modelData.rxTotal) + " / " + win.service.bytes(modelData.txTotal) }
                }
            }
        }
    }

    Component {
        id: batteryView
        ColumnLayout {
            spacing: 12
            Waiting {}
            Unavailable { visible: !!win.snap && win.snap.battery.length === 0; text: "No se detectó ninguna batería." }
            Repeater {
                model: win.snap ? win.snap.battery : []
                Card {
                    id: batCard
                    required property var modelData
                    readonly property var b: modelData
                    title: "Batería " + b.name + (b.model ? " · " + b.model : "")
                    note: b.ac ? "corriente conectada" : "funcionando con batería"
                    Meter { label: ({Charging: "Cargando", Discharging: "Descargando", Full: "Carga completa", "Not charging": "Sin cargar"})[batCard.b.status] ?? batCard.b.status
                        value: batCard.b.capacity; detail: (batCard.b.capacity ?? "—") + " %"
                        color: batCard.b.capacity <= 15 ? win.cfg.colorCrit : batCard.b.capacity <= 30 ? win.cfg.colorWarn : (win.cfg.colorOk || win.ui.accent) }
                    Line { label: "Consumo instantáneo"; value: batCard.b.power !== null ? batCard.b.power.toFixed(2) + " W" + (batCard.b.power === 0 && batCard.b.ac ? " (con corriente)" : "") : "No informado" }
                    Line { label: "Tensión"; value: batCard.b.voltage ? batCard.b.voltage + " V" : "No informada" }
                    Line { label: "Salud (capacidad máxima / diseño)"; value: batCard.b.health !== null ? batCard.b.health + " %" : "No informada" }
                    Line { label: "Ciclos"; value: batCard.b.cycles ? String(batCard.b.cycles) : batCard.b.cycles === 0 ? "0 (el firmware puede no informarlos)" : "No informados" }
                    Line { label: "Temperatura"; value: batCard.b.temp !== null ? batCard.b.temp + " °C" : "El hardware no la proporciona" }
                    Line { label: "Autonomía estimada"; value: batCard.b.remaining ? win.service.duration(batCard.b.remaining) : "—" }
                    Graph { keys: ["batpower:" + batCard.b.name]; colors: [win.cfg.colorWarn]; maximum: 0; minimumScale: 5 }
                }
            }
        }
    }

    Component {
        id: processView
        ColumnLayout {
            spacing: 12
            Text { Layout.fillWidth: true; visible: !win.service.procs; text: "Midiendo procesos…"; color: win.ui.muted; font.pixelSize: 13 }
            Card {
                title: "Más CPU"; note: win.service.procs ? win.service.procs.count + " procesos" : ""
                Repeater {
                    model: win.service.procs ? win.service.procs.cpu : []
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 8
                        Text { Layout.preferredWidth: 60; text: modelData.pid; color: win.ui.faint; font.pixelSize: 11 }
                        Text { Layout.preferredWidth: 150; text: modelData.name; color: win.ui.strong; font.pixelSize: 12; elide: Text.ElideRight }
                        SysMonMeter { Layout.fillWidth: true; value: Math.min(100, modelData.cpu); color: win.levelColor(modelData.cpu, win.cfg.warnCpu, win.cfg.critCpu); track: win.ui.track; barHeight: 5 }
                        Text { Layout.preferredWidth: 64; horizontalAlignment: Text.AlignRight; text: modelData.cpu.toFixed(1) + " %"; color: win.ui.text; font.pixelSize: 12 }
                        Text { Layout.preferredWidth: 80; horizontalAlignment: Text.AlignRight; text: win.service.bytes(modelData.rss); color: win.ui.muted; font.pixelSize: 11 }
                    }
                }
            }
            Card {
                title: "Más memoria"
                Repeater {
                    model: win.service.procs ? win.service.procs.mem : []
                    Line { required property var modelData; label: modelData.name + "  (" + modelData.pid + ")"; value: win.service.bytes(modelData.rss) + " · " + modelData.cpu.toFixed(1) + " %" }
                }
            }
        }
    }

    Component {
        id: roryView
        SysMonRoryView { service: win.service; ui: win.ui; levelColor: (v, w, c) => win.levelColor(v, w, c) }
    }

    Component {
        id: historyView
        ColumnLayout {
            spacing: 12
            Text { Layout.fillWidth: true; text: "Historial de la sesión: un punto cada 10 muestras (≈ 1 hora a 1 s). Se borra al cerrar Rory."; color: win.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap }
            Card { title: "Temperatura del procesador (°C)"; Graph { Layout.preferredHeight: 110; longTerm: true; keys: ["tempcpu"]; colors: [win.cfg.colorWarn]; maximum: 0; minimumScale: 60 } }
            Card { title: "Uso del procesador y memoria (%)"; Graph { Layout.preferredHeight: 110; longTerm: true; keys: ["cpu", "mem"]; colors: [win.ui.accent, win.ui.muted] } }
            Repeater {
                model: win.snap ? win.snap.gpus.filter(g => g.temp !== null && g.temp !== undefined) : []
                Card { id: gpuTemp; required property var modelData; title: "Temperatura " + (modelData.name || modelData.id) + " (°C)"
                    Graph { Layout.preferredHeight: 90; longTerm: true; keys: ["gputemp:" + gpuTemp.modelData.id]; colors: [win.cfg.colorWarn]; maximum: 0; minimumScale: 60 } }
            }
            Repeater {
                model: win.snap ? win.snap.battery : []
                Card { id: batPower; required property var modelData; title: "Consumo de la batería " + modelData.name + " (W)"
                    Graph { Layout.preferredHeight: 90; longTerm: true; keys: ["batpower:" + batPower.modelData.name]; colors: [win.ui.accent2]; maximum: 0; minimumScale: 5 } }
            }
            Card { title: "Consumo de Rory Desktop Studio (% CPU)"; Graph { Layout.preferredHeight: 90; longTerm: true; keys: ["rory"]; colors: [win.ui.accent]; maximum: 0; minimumScale: 5 } }
            StudioButton { text: "Borrar el historial"; symbol: "trash"; kind: "ghost"; onClicked: win.service.clearHistory() }
        }
    }

    Component {
        id: settingsView
        SysMonSettingsView { service: win.service; studio: win.studio }
    }
}
