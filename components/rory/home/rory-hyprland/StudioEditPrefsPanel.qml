pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S
import "edit"

// Rory Desktop Studio · configuración común de guías, cuadrícula y ajuste magnético.
// Compartida por todos los editores (se guarda en .studio-settings.ini, categoría
// RoryStudioEdit). Las guías manuales nunca forman parte del diseño: solo se ven
// mientras se edita.
ColumnLayout {
    id: panel
    objectName: "studioEditPrefs"
    spacing: 8
    readonly property var ui: S.of(palette)
    readonly property var p: EditBus.prefs
    // Los deslizadores de Studio piden un controlador de transacciones: aquí cada
    // cambio se guarda al momento, sin historial.
    QtObject {
        id: inputs
        readonly property bool restoring: false
        function beginTransaction() {}
        function endTransaction() {}
        function setInputPending(source, pending) {}
    }
    Label { text: "Guías"; color: panel.ui.text; font.bold: true }
    GridLayout {
        Layout.fillWidth: true; columns: 2; columnSpacing: 10; rowSpacing: 2
        StudioToggle { objectName: "prefScreenGuides"; text: "Bordes y centro de pantalla"; checked: panel.p.screenGuides; onToggled: EditBus.setPref("screenGuides", checked) }
        StudioToggle { objectName: "prefItemGuides"; text: "Entre elementos"; checked: panel.p.itemGuides; onToggled: EditBus.setPref("itemGuides", checked) }
        StudioToggle { objectName: "prefCrossGuides"; text: "Entre componentes"; checked: panel.p.crossGuides; onToggled: EditBus.setPref("crossGuides", checked) }
        StudioToggle { objectName: "prefSpacing"; text: "Separaciones iguales"; checked: panel.p.spacing; onToggled: EditBus.setPref("spacing", checked) }
        StudioToggle { objectName: "prefDistances"; text: "Mostrar distancias"; checked: panel.p.distances; onToggled: EditBus.setPref("distances", checked) }
        StudioToggle { objectName: "prefManual"; text: "Guías manuales"; checked: panel.p.manualGuides; onToggled: EditBus.setPref("manualGuides", checked) }
    }
    StudioToggle { objectName: "prefSnap"; text: "Ajuste magnético (Alt lo desactiva mientras arrastras)"; checked: panel.p.snap; onToggled: EditBus.setPref("snap", checked) }
    VisualizerSlider { objectName: "prefThreshold"; Layout.fillWidth: true; label: "Distancia de ajuste"; explanation: "A cuántos píxeles empieza a atraer una guía."
        from: 1; to: 64; value: panel.p.threshold; suffix: " px"; controller: inputs; onValueEdited: v => EditBus.setPref("threshold", Math.round(v)) }
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        Label { text: "Color de las guías"; color: panel.ui.muted }
        Repeater {
            model: ["#ff5b9a", "#36d6ff", "#ffd166", "#7dff9a", "#ffffff"]
            delegate: Rectangle {
                required property string modelData
                width: 20; height: 20; radius: 10; color: modelData
                border.width: panel.p.guideColor.toLowerCase() === modelData ? 2 : 1
                border.color: panel.p.guideColor.toLowerCase() === modelData ? panel.ui.text : panel.ui.border
                MouseArea { anchors.fill: parent; onClicked: EditBus.setPref("guideColor", parent.modelData) }
            }
        }
    }
    VisualizerSlider { Layout.fillWidth: true; label: "Opacidad de las guías"; explanation: ""; from: 10; to: 100; value: Math.round(panel.p.guideOpacity * 100); suffix: " %"
        controller: inputs; onValueEdited: v => EditBus.setPref("guideOpacity", v / 100) }

    Label { text: "Cuadrícula"; color: panel.ui.text; font.bold: true }
    RowLayout {
        spacing: 12
        StudioToggle { objectName: "prefGridShow"; text: "Mostrar"; checked: panel.p.grid.show; onToggled: EditBus.setPref("grid.show", checked) }
        StudioToggle { objectName: "prefGridSnap"; text: "Ajustar a la cuadrícula"; checked: panel.p.grid.snap; onToggled: EditBus.setPref("grid.snap", checked) }
    }
    VisualizerSlider { objectName: "prefGridSize"; Layout.fillWidth: true; label: "Tamaño de celda"; explanation: ""; from: 4; to: 200; value: panel.p.grid.size; suffix: " px"
        controller: inputs; onValueEdited: v => EditBus.setPref("grid.size", Math.round(v)) }
    VisualizerSlider { Layout.fillWidth: true; label: "Opacidad de la cuadrícula"; explanation: ""; from: 2; to: 100; value: Math.round(panel.p.grid.opacity * 100); suffix: " %"
        controller: inputs; onValueEdited: v => EditBus.setPref("grid.opacity", v / 100) }
    RowLayout {
        Layout.fillWidth: true; spacing: 8
        Label { text: "Color de la cuadrícula"; color: panel.ui.muted }
        Repeater {
            model: ["#ff4f7d", "#36d6ff", "#ffffff", "#000000"]
            delegate: Rectangle {
                required property string modelData
                width: 20; height: 20; radius: 4; color: modelData
                border.width: panel.p.grid.color.toLowerCase() === modelData ? 2 : 1
                border.color: panel.p.grid.color.toLowerCase() === modelData ? panel.ui.text : panel.ui.border
                MouseArea { anchors.fill: parent; onClicked: EditBus.setPref("grid.color", parent.modelData) }
            }
        }
    }

    Label { text: "Guías manuales"; color: panel.ui.text; font.bold: true }
    RowLayout {
        Layout.fillWidth: true; spacing: 6
        StudioCombo { id: axis; objectName: "guideAxis"; model: ["Vertical (x)", "Horizontal (y)"]; Layout.preferredWidth: 150 }
        StudioField { id: pos; objectName: "guidePos"; Layout.fillWidth: true; placeholderText: "Coordenada en píxeles"; inputMethodHints: Qt.ImhFormattedNumbersOnly }
        StudioButton { objectName: "guideAdd"; text: "Añadir"; symbol: "plus"; enabled: pos.text !== "" && isFinite(Number(pos.text))
            onClicked: { EditBus.addGuide(axis.currentIndex === 0 ? "x" : "y", Number(pos.text)); pos.text = "" } }
    }
    Repeater {
        model: panel.p.guides
        delegate: RowLayout {
            id: row
            required property var modelData
            Layout.fillWidth: true; spacing: 6
            Label { text: row.modelData.axis === "x" ? "Vertical" : "Horizontal"; color: panel.ui.muted; Layout.preferredWidth: 80 }
            StudioField {
                Layout.fillWidth: true; text: String(row.modelData.pos); enabled: !row.modelData.locked
                onEditingFinished: if (isFinite(Number(text))) EditBus.editGuide(row.modelData.id, {pos: Math.round(Number(text))})
            }
            StudioToolButton { symbol: "lock"; text: row.modelData.locked ? "Desbloquear" : "Bloquear"; checkable: true; checked: row.modelData.locked
                Accessible.name: text; ToolTip.visible: hovered; ToolTip.text: text; onClicked: EditBus.editGuide(row.modelData.id, {locked: !row.modelData.locked}) }
            StudioToolButton { text: "🗑"; Accessible.name: "Eliminar la guía"; enabled: !row.modelData.locked; onClicked: EditBus.removeGuide(row.modelData.id) }
        }
    }
    StudioButton { text: "Restablecer la configuración de guías"; kind: "ghost"; onClicked: EditBus.resetPrefs() }
}
