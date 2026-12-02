pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S
import "decor"
import "decor/DecorKit.js" as Kit

// Studio › Rendimiento: performance profiles for decorations, particles,
// ambient animations and the monitor graphs, plus automatic adaptations.
// Automatic changes are computed at runtime (DecorBus.perf) and are never
// written into the saved profile or into any visual preference.
ColumnLayout {
    id: editor
    objectName: "performanceEditor"
    required property var studio
    readonly property var ui: S.of(palette)
    readonly property var saved: DecorBus.document.performance
    readonly property var active: DecorBus.perf
    readonly property var custom: saved.custom
    spacing: 12

    function setPerf(fn) { DecorBus.edit(d => fn(d.performance)) }
    function setCustom(key, value) { setPerf(p => { if (p.profile !== "custom") { p.custom = Kit.copy(Kit.perfPresets[p.profile] ?? p.custom); p.profile = "custom" } p.custom[key] = value }) }

    component Num: VisualizerSlider {
        id: num
        required property string key
        Layout.fillWidth: true
        controller: editor.studio.roryCrimsonInputs
        explanation: ""
        value: editor.custom[key]
        onValueEdited: v => editor.setCustom(num.key, decimals > 0 ? v : Math.round(v))
    }
    component Flag: StudioToggle {
        id: flag
        required property string key
        checked: editor.custom[key]
        onToggled: editor.setCustom(flag.key, checked)
    }

    Text {
        Layout.fillWidth: true
        text: "Los perfiles limitan lo que cuesta dibujar Rory sin cambiar tus diseños. «Calidad» es el comportamiento original y el predeterminado."
        color: editor.ui.muted; font.pixelSize: S.type.body; wrapMode: Text.WordWrap
    }

    GridLayout {
        Layout.fillWidth: true
        columns: width > 640 ? 4 : 2
        columnSpacing: 8; rowSpacing: 8
        Repeater {
            model: Kit.profileIds
            delegate: AbstractButton {
                id: card
                required property string modelData
                required property int index
                readonly property bool chosen: editor.saved.profile === modelData
                readonly property bool effective: editor.active.profile === modelData
                objectName: "perfProfile_" + modelData
                Layout.fillWidth: true
                implicitHeight: 132
                hoverEnabled: true
                Accessible.name: Kit.profileLabels[index]
                onClicked: editor.setPerf(p => p.profile = card.modelData)
                background: Rectangle {
                    radius: 12
                    color: card.chosen ? editor.ui.selected : card.hovered ? editor.ui.hover : editor.ui.surface
                    border.color: card.chosen ? editor.ui.accent : editor.ui.border
                    border.width: card.chosen ? 2 : 1
                    Behavior on color { ColorAnimation { duration: S.fast } }
                }
                contentItem: ColumnLayout {
                    spacing: 4
                    RowLayout {
                        StudioIcon { name: ["battery", "gauge", "sparkle", "sliders"][card.index]; size: 18; color: card.chosen ? editor.ui.accent : editor.ui.muted }
                        Text { Layout.fillWidth: true; text: Kit.profileLabels[card.index]; color: editor.ui.strong; font.pixelSize: 14; font.weight: Font.DemiBold }
                    }
                    Text { Layout.fillWidth: true; Layout.fillHeight: true; text: Kit.profileDescriptions[card.modelData]; color: editor.ui.muted; font.pixelSize: 11; wrapMode: Text.WordWrap }
                    Text {
                        visible: card.effective && !card.chosen
                        text: "Activo ahora (" + editor.active.reasons.join(", ") + ")"
                        color: editor.ui.accent; font.pixelSize: 11
                    }
                }
            }
        }
    }

    // What is in force right now, including automatic adaptations.
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: state.implicitHeight + 24
        radius: 12
        color: editor.ui.field
        border.color: editor.ui.border
        ColumnLayout {
            id: state
            x: 12; y: 12; width: parent.width - 24
            spacing: 4
            RowLayout {
                StudioIcon { name: "info"; size: 15; color: editor.ui.accent }
                Text {
                    Layout.fillWidth: true
                    text: "En vigor: " + Kit.profileLabels[Kit.profileIds.indexOf(editor.active.profile)]
                        + (editor.active.reasons.length ? " · adaptado automáticamente (" + editor.active.reasons.join(", ") + ")" : "")
                        + (editor.active.pauseAll ? " · decoraciones en pausa" : "")
                    color: editor.ui.strong; font.pixelSize: 13; wrapMode: Text.WordWrap
                }
            }
            Text {
                Layout.fillWidth: true
                text: "Gráficas cada " + editor.active.graphInterval + " ms · hasta " + editor.active.particleLimit + " partículas por capa · calidad "
                    + Kit.qualityLabels[Kit.qualityIds.indexOf(editor.active.quality)].toLowerCase() + " · ambientales " + (editor.active.ambient ? "sí" : "no")
                    + " · audio " + (editor.active.audioReactive ? "sí" : "no") + " · sombras " + (editor.active.shadows ? "sí" : "no")
                    + (editor.active.frameCap ? " · máx. " + editor.active.frameCap + " fps en decoraciones" : "")
                color: editor.ui.muted; font.pixelSize: 12; wrapMode: Text.WordWrap
            }
            Text {
                Layout.fillWidth: true
                text: (DecorBus.onBattery ? "Funcionando con batería" : "Con corriente") + " · " + (DecorBus.fullscreen ? "hay una ventana en pantalla completa" : "sin pantalla completa")
                color: editor.ui.faint; font.pixelSize: 11
            }
        }
    }

    StudioSection {
        title: "Ajustes del perfil personalizado"; symbol: "sliders"; objectName: "perfCustom"
        summary: editor.saved.profile === "custom" ? "En uso" : "Al cambiar cualquier valor se pasa a «Personalizado» partiendo del perfil actual"
        Num { key: "graphInterval"; label: "Actualización mínima de las gráficas del monitor"; from: 250; to: 10000; step: 250; suffix: " ms" }
        Num { key: "particleLimit"; label: "Partículas máximas por capa"; from: 0; to: 120 }
        StudioChoiceRow { title: "Calidad de los efectos"; ids: Kit.qualityIds; labels: Kit.qualityLabels; current: editor.custom.quality; onChosen: v => editor.setCustom("quality", v) }
        Flag { key: "ambient"; text: "Animaciones ambientales (balanceo, titilar, flotar…)" }
        Flag { key: "shadows"; text: "Sombras y resplandores de las decoraciones" }
        Flag { key: "audioReactive"; text: "Reacción al audio" }
        Flag { key: "suspendHidden"; text: "Suspender las animaciones de los componentes ocultos" }
        Num { key: "legacyPetals"; label: "Pétalos Sakura integrados de RoryBar (proporción)"; from: 0; to: 1; decimals: 2 }
        StudioChoiceRow { title: "Límite de fotogramas de las decoraciones"; ids: ["0", "60", "30"]; labels: ["Sin límite (sincronizado con la pantalla)", "60 fps", "30 fps"]
            current: String(editor.custom.frameCap); onChosen: v => editor.setCustom("frameCap", Number(v)) }
    }

    StudioSection {
        title: "Adaptación automática"; symbol: "refresh"; objectName: "perfAuto"
        summary: "Temporal: nunca modifica tus preferencias"
        StudioChoiceRow { title: "Al funcionar con batería"; ids: Kit.autoBatteryIds; labels: Kit.autoBatteryLabels; current: editor.saved.auto.battery; comboWidth: 230
            onChosen: v => editor.setPerf(p => p.auto.battery = v) }
        StudioChoiceRow { title: "Con una ventana en pantalla completa"; ids: Kit.autoFullscreenIds; labels: Kit.autoFullscreenLabels; current: editor.saved.auto.fullscreen; comboWidth: 230
            onChosen: v => editor.setPerf(p => p.auto.fullscreen = v) }
        StudioToggle { text: "Detener las animaciones de lo que no se ve (barras ocultas, paneles cerrados)"; checked: editor.saved.auto.hidden; onToggled: editor.setPerf(p => p.auto.hidden = checked) }
        Label {
            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: editor.ui.muted; font.pixelSize: 12
            text: "Estas reglas solo afectan a las capas del sistema de decoraciones, a los pétalos integrados de RoryBar y al intervalo del monitor. Las animaciones propias de cada componente (apertura de paneles, transiciones) no cambian."
        }
    }

    RowLayout {
        StudioButton { text: "Abrir el monitor del sistema"; symbol: "chart"; onClicked: editor.studio.openMonitor(editor.studio.targetScreen) }
        StudioResetRow { Layout.fillWidth: true; text: "Restaurar el rendimiento predeterminado"; detail: "Perfil Calidad, sin cambios en batería, pausa ambiental en pantalla completa."
            onConfirmed: DecorBus.edit(d => d.performance = Kit.defaultPerformance()) }
    }
}
