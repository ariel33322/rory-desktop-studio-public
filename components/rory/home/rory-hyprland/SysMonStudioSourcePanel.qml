pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "SysMonStudio.js" as M
import "StudioStyle.js" as S

// Rory System Monitor Studio › Fuentes de datos: which measurement each
// indicator shows, and what this computer really provides.
ColumnLayout {
    id: panel
    required property var monitor
    readonly property var ui: S.of(palette)
    readonly property var e: monitor.primaryElement
    readonly property bool metricSelected: !!e && e.kind === "metric"
    readonly property var sample: monitor.sample
    readonly property var hello: monitor.service.hello
    readonly property var choices: metricSelected ? M.argChoices(e.metric, hello, sample) : []
    readonly property var res: metricSelected ? M.resolve(sample, e.metric, e.arg, monitor.ctx) : null
    spacing: 10
    function stateText(r) {
        if (!r) return ""
        return r.state === "ok" ? "Disponible" : r.state === "suspended" ? "GPU en reposo (no se consulta para no despertarla)"
            : r.state === "waiting" ? "Esperando la primera medición…" : "No disponible" + (r.note ? ": " + r.note : "")
    }

    Label {
        Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12
        visible: !panel.metricSelected
        text: "Selecciona un indicador para elegir su métrica. Las mediciones las hace un único proceso compartido; solo se leen los sensores que usa el diseño."
    }
    StudioSection {
        objectName: "monitorMetric"
        visible: panel.metricSelected
        title: "Métrica"
        summary: panel.metricSelected ? (M.metric(panel.e.metric) || {name: ""}).name : ""
        symbol: "gauge"
        Label { text: "Medición"; color: panel.ui.label }
        StudioCombo {
            objectName: "monitorMetricCombo"
            Layout.fillWidth: true
            model: M.METRICS.map(m => m.name)
            currentIndex: panel.metricSelected ? M.METRICS.findIndex(m => m.id === panel.e.metric) : -1
            onActivated: index => {
                const id = M.METRICS[index].id, first = M.argChoices(id, panel.hello, panel.sample)[0]
                panel.monitor.editStudio(d => { for (const x of d.elements) if (panel.monitor.selection.indexOf(x.id) >= 0 && x.kind === "metric") { x.metric = id; x.arg = first ? first.id : "" } }, "")
            }
        }
        Label { visible: panel.choices.length > 0; text: "Origen"; color: panel.ui.label }
        StudioCombo {
            objectName: "monitorArgCombo"
            visible: panel.choices.length > 0
            Layout.fillWidth: true
            model: panel.choices.map(c => c.name)
            currentIndex: panel.choices.findIndex(c => c.id === panel.e.arg)
            onActivated: index => panel.monitor.setElements(panel.monitor.selection, "arg", panel.choices[index].id, "")
        }
        Rectangle {
            Layout.fillWidth: true; implicitHeight: liveCol.implicitHeight + 16; radius: 8
            color: Qt.rgba(1, 1, 1, 0.04); border.color: Qt.rgba(1, 1, 1, 0.08)
            ColumnLayout {
                id: liveCol
                x: 8; y: 8; width: parent.width - 16; spacing: 2
                Label { color: panel.ui.strong; font.pixelSize: 18
                    text: panel.res ? M.valueText(M.format(panel.res, panel.e.metric, panel.e), panel.e) : "" }
                Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12; text: panel.stateText(panel.res) }
            }
        }
        StudioHint { text: "Cero, «no disponible» y «GPU en reposo» son estados distintos: nunca se muestra un valor que el sistema no da, ni se despierta la NVIDIA para leer sus sensores." }
    }

    StudioSection {
        objectName: "monitorSensors"
        title: "Sensores de este equipo"
        summary: panel.sample ? "Datos reales del sistema" : "Esperando datos…"
        symbol: "list"
        expanded: !panel.metricSelected
        Repeater {
            model: M.METRICS.filter(m => !m.arg || ["gpu", "battery", "fan", "disk"].indexOf(m.arg) >= 0)
            delegate: RowLayout {
                id: srow
                required property var modelData
                readonly property var options: modelData.arg ? M.argChoices(modelData.id, panel.hello, panel.sample) : [{id: "", name: ""}]
                readonly property var results: (options.length ? options : [{id: "", name: ""}]).map(o => ({o: o, r: M.resolve(panel.sample, modelData.id, o.id, panel.monitor.ctx)}))
                Layout.fillWidth: true; spacing: 6
                Label { Layout.preferredWidth: 220; elide: Text.ElideRight; color: panel.ui.label; font.pixelSize: 11; text: srow.modelData.name }
                Label {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; font.pixelSize: 11
                    color: srow.results.some(x => x.r.state === "ok") ? panel.ui.text : panel.ui.faint
                    text: srow.results.map(x => (x.o.name ? x.o.name.split(" (")[0] + ": " : "")
                        + (x.r.state === "ok" ? M.valueText(M.format(x.r, srow.modelData.id, null), null)
                           : x.r.state === "suspended" ? "en reposo" : x.r.state === "waiting" ? "…" : "no disponible")).join(" · ")
                }
            }
        }
    }

    StudioSection {
        objectName: "monitorTokens"
        title: "Valores dentro de textos"
        symbol: "sliders"
        expanded: false
        StudioHint { text: "En las decoraciones de texto escribe {métrica} o {métrica:origen}. Ejemplos: «CPU {cpu.total}», «↓ {net.rx:wlp3s0}», «{gpu.temp:card0|1}» (un decimal), «Batería {bat.percent}[ · {bat.time}]» (lo de los corchetes se oculta si falta)." }
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 11; font.family: "monospace"
            text: M.METRICS.map(m => m.id).join("  ") }
    }
}
