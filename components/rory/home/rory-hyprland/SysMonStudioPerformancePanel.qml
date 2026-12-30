pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "SysMonStudio.js" as M
import "StudioStyle.js" as S

// Rory System Monitor Studio › Rendimiento: one shared collector, global and
// per-sensor intervals, history limit and frame rate.
ColumnLayout {
    id: panel
    required property var monitor
    readonly property var ui: S.of(palette)
    readonly property var doc: monitor.view
    readonly property var inputs: monitor.studio ? monitor.studio.roryCrimsonInputs : null
    readonly property var used: monitor.needCats
    spacing: 10

    StudioSection {
        objectName: "monitorSampling"
        title: "Mediciones"
        summary: "Cada " + (panel.monitor.interval / 1000).toFixed(panel.monitor.interval % 1000 ? 2 : 0) + " s · " + panel.used.length + " tipos de sensor en uso"
        symbol: "refresh"
        StudioHint { text: "Un único proceso mide para todos los indicadores y para el monitor original; cada medición se reutiliza en todas las representaciones. Los sensores que el diseño no muestra no se leen." }
        VisualizerSlider { objectName: "monitorBaseInterval"; Layout.fillWidth: true; controller: panel.inputs; explanation: ""; label: "Intervalo general"; from: 250; to: 10000; decimals: 0; suffix: " ms"
            value: panel.doc ? panel.doc.sampling.base : 1000; onValueEdited: v => panel.monitor.editStudio(d => { d.sampling.base = v }, "base") }
        StudioToggle { text: "Respetar el perfil de rendimiento de Rory Desktop Studio (nunca más rápido que él)"; checked: !!panel.doc && panel.doc.sampling.followProfile
            onToggled: panel.monitor.editStudio(d => { d.sampling.followProfile = checked }, "") }
        StudioCaption { text: "Intervalo por tipo de sensor" }
        Repeater {
            model: M.CATEGORIES
            delegate: VisualizerSlider {
                required property var modelData
                Layout.fillWidth: true; controller: panel.inputs; explanation: ""
                label: modelData.name + (panel.used.indexOf(modelData.id) >= 0 ? "" : " · sin uso, no se lee")
                from: 250; to: 60000; decimals: 0; suffix: " ms"
                value: panel.doc && panel.doc.sampling.rates[modelData.id] ? panel.doc.sampling.rates[modelData.id] : modelData.rate
                onValueEdited: v => { const id = modelData.id; panel.monitor.editStudio(d => { d.sampling.rates[id] = v }, "rate" + id) }
            }
        }
        StudioHint { text: "Ningún sensor se mide más rápido que el intervalo general. Mientras la ventana del Monitor del sistema está abierta, todo se mide a su ritmo habitual." }
    }

    StudioSection {
        objectName: "monitorLimits"
        title: "Historial y animaciones"
        symbol: "gauge"
        VisualizerSlider { Layout.fillWidth: true; controller: panel.inputs; explanation: ""; label: "Puntos máximos por gráfica"; from: 30; to: 3600; decimals: 0
            value: panel.monitor.maxHistory; onValueEdited: v => panel.monitor.editStudio(d => { d.sampling.maxHistory = v }, "maxh") }
        StudioChoiceRow {
            title: "Fluidez de las animaciones"
            ids: ["30", "60"]; labels: ["30 fps · ahorro", "60 fps · máxima"]
            current: panel.doc ? String(panel.doc.fps) : "30"
            onChosen: value => panel.monitor.editStudio(d => { d.fps = Number(value) }, "")
        }
        StudioHint { text: "Sin animaciones ni transiciones en curso el monitor no se redibuja: solo cambia lo que recibe una medición nueva. Las gráficas iguales comparten un mismo historial." }
    }

    StudioSection {
        objectName: "monitorUsage"
        title: "Estado actual"
        symbol: "list"
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.label; font.pixelSize: 12
            text: "Sensores leídos: " + (panel.used.length ? panel.used.map(c => (M.find(M.CATEGORIES, c) || {name: c}).name).join(", ") : "ninguno") }
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: 12
            text: "Elementos: " + (panel.doc ? panel.doc.elements.length : 0) + " · gráficas con historial: " + (panel.doc ? panel.doc.elements.filter(e => e.kind === "metric" && M.isHistory(e.view)).length : 0)
                + " · animaciones asignadas: " + (panel.doc ? panel.doc.assignments.filter(a => a.enabled).length : 0) }
        StudioHint { text: "La NVIDIA dedicada nunca se despierta para medirla: si está en reposo, se muestra «en reposo» sin consultarla." }
    }
}
