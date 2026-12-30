pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// Rory System Monitor › Ajustes. Saved in .studio-settings.ini [RorySystemMonitor].
ColumnLayout {
    id: page
    required property var service
    required property var studio
    readonly property var cfg: service.settings
    readonly property var ui: S.of(palette)
    spacing: 12

    component Num: VisualizerSlider {
        id: num
        required property string key
        Layout.fillWidth: true
        controller: page.studio.roryCrimsonInputs
        explanation: ""
        value: page.cfg[key]
        onValueEdited: v => page.cfg[num.key] = decimals > 0 ? v : Math.round(v)
    }
    component Toggle: StudioToggle {
        id: toggle
        required property string key
        checked: page.cfg[key]
        onToggled: page.cfg[toggle.key] = checked
    }

    StudioSection {
        title: "Actualización"; symbol: "refresh"; objectName: "monitorUpdate"
        summary: "Cada " + page.service.interval + " ms" + (page.cfg.followProfile && page.service.interval !== page.cfg.interval ? " (limitado por el perfil de rendimiento)" : "")
        Num { key: "interval"; label: "Intervalo de actualización"; from: 250; to: 10000; suffix: " ms"; step: 250 }
        Toggle { key: "followProfile"; text: "Respetar el intervalo mínimo del perfil de rendimiento" }
        Num { key: "historyLength"; label: "Puntos del historial en tiempo real"; from: 30; to: 600 }
        Toggle { key: "showPerThread"; text: "Mostrar una gráfica por cada hilo del procesador" }
        Toggle { key: "instrument"; text: "Medir los fotogramas de cada superficie de Rory (solo con la vista Rory Studio abierta)" }
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: page.ui.muted; font.pixelSize: 12
            text: "El muestreo se hace con un único proceso que lee /proc y /sys; solo existe mientras el monitor o su superposición están visibles." }
    }

    StudioSection {
        title: "Rory System Monitor Studio"; symbol: "sliders"; objectName: "monitorStudio"
        summary: page.service.designer && page.service.designer.active ? "Diseño propio en el escritorio" : "Monitor original"
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: page.ui.muted; font.pixelSize: 12
            text: "Distribuye los indicadores libremente sobre el escritorio, con representaciones, colores, animaciones y perfiles propios. Hasta el primer cambio, el monitor se ve exactamente como ahora." }
        RowLayout {
            StudioButton {
                objectName: "monitorStudioOpen"
                text: "Abrir el editor en el escritorio"; symbol: "sliders"; kind: "primary"
                enabled: !!page.service.designer
                onClicked: { page.service.designer.openEditor(page.studio.targetScreen, ""); page.studio.closeMonitor() }
            }
        }
    }

    StudioSection {
        title: "Superposición sobre el escritorio"; symbol: "overlay"; objectName: "monitorOverlay"
        summary: page.cfg.overlayEnabled ? "Activa · " + page.cfg.overlayCorner : "Desactivada"
        Toggle { key: "overlayEnabled"; text: "Mostrar la superposición" }
        StudioChoiceRow {
            title: "Posición"
            ids: ["top-left", "top-right", "bottom-left", "bottom-right"]
            labels: ["Arriba a la izquierda", "Arriba a la derecha", "Abajo a la izquierda", "Abajo a la derecha"]
            current: page.cfg.overlayCorner
            onChosen: v => page.cfg.overlayCorner = v
        }
        Label { text: "Métricas"; color: page.ui.label }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: [["cpu", "Procesador"], ["mem", "Memoria"], ["gpu", "GPU"], ["temp", "Temperatura"], ["net", "Red"], ["disk", "Discos"], ["battery", "Batería"], ["rory", "Rory"]]
                StudioToggle {
                    required property var modelData
                    readonly property var list: page.cfg.overlayMetrics.split(",").filter(x => x)
                    text: modelData[1]
                    Layout.fillWidth: false
                    implicitWidth: 140
                    checked: list.includes(modelData[0])
                    onToggled: {
                        const next = list.filter(x => x !== modelData[0])
                        if (checked) next.push(modelData[0])
                        page.cfg.overlayMetrics = next.join(",")
                    }
                }
            }
        }
        Toggle { key: "overlayGraphs"; text: "Incluir minigráficas" }
        Num { key: "overlayOpacity"; label: "Opacidad"; from: .2; to: 1; decimals: 2 }
        Num { key: "overlayScale"; label: "Escala"; from: .6; to: 1.8; decimals: 2 }
        Num { key: "overlayMarginX"; label: "Margen horizontal"; from: 0; to: 600; suffix: " px" }
        Num { key: "overlayMarginY"; label: "Margen vertical"; from: 0; to: 600; suffix: " px" }
    }

    StudioSection {
        title: "Colores de advertencia"; symbol: "palette"; objectName: "monitorWarnings"
        summary: "CPU " + page.cfg.warnCpu + "/" + page.cfg.critCpu + " % · temperatura " + page.cfg.warnTemp + "/" + page.cfg.critTemp + " °C"
        Num { key: "warnCpu"; label: "CPU: advertencia"; from: 10; to: 100; suffix: " %" }
        Num { key: "critCpu"; label: "CPU: crítico"; from: 10; to: 100; suffix: " %" }
        Num { key: "warnTemp"; label: "Temperatura: advertencia"; from: 30; to: 110; suffix: " °C" }
        Num { key: "critTemp"; label: "Temperatura: crítico"; from: 30; to: 120; suffix: " °C" }
        Num { key: "warnMem"; label: "Memoria: advertencia"; from: 10; to: 100; suffix: " %" }
        Num { key: "critMem"; label: "Memoria: crítico"; from: 10; to: 100; suffix: " %" }
        Num { key: "warnGpu"; label: "GPU: advertencia"; from: 10; to: 100; suffix: " %" }
        Num { key: "critGpu"; label: "GPU: crítico"; from: 10; to: 100; suffix: " %" }
        Repeater {
            model: [["colorOk", "Color normal (vacío = acento del tema)"], ["colorWarn", "Color de advertencia"], ["colorCrit", "Color crítico"]]
            ColumnLayout {
                id: colorRow
                required property var modelData
                Layout.fillWidth: true
                RowLayout {
                    Layout.fillWidth: true
                    Label { Layout.fillWidth: true; text: colorRow.modelData[1]; color: page.ui.label }
                    StudioButton { visible: colorRow.modelData[0] === "colorOk" && page.cfg.colorOk !== ""; text: "Usar el acento"; kind: "ghost"; onClicked: page.cfg.colorOk = "" }
                }
                StudioColorEditor {
                    Layout.fillWidth: true
                    controller: page.studio.roryCrimsonInputs
                    contextKey: "monitor/" + colorRow.modelData[0]
                    value: page.cfg[colorRow.modelData[0]] || page.ui.accent
                    onColorEdited: c => page.cfg[colorRow.modelData[0]] = c
                }
            }
        }
        StudioResetRow {
            text: "Restaurar umbrales y colores"
            onConfirmed: {
                page.cfg.warnCpu = 70; page.cfg.critCpu = 90; page.cfg.warnTemp = 75; page.cfg.critTemp = 90
                page.cfg.warnMem = 75; page.cfg.critMem = 90; page.cfg.warnGpu = 75; page.cfg.critGpu = 92
                page.cfg.colorOk = ""; page.cfg.colorWarn = "#f0b56e"; page.cfg.colorCrit = "#ff5b6e"
            }
        }
    }

    StudioSection {
        title: "Relacionado"; symbol: "link"; objectName: "monitorRelated"; expanded: true
        RowLayout {
            StudioButton { text: "Perfiles de rendimiento"; symbol: "gauge"; onClicked: page.studio.open("performance", page.studio.targetScreen) }
            StudioButton { text: "Decorar el monitor"; symbol: "flower"; onClicked: { page.studio.decorTarget = "monitor"; page.studio.open("decorations", page.studio.targetScreen) } }
        }
    }
}
