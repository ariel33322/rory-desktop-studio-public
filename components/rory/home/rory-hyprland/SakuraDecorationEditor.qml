pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "SakuraDecoration.js" as Sakura
import "StudioStyle.js" as S

// Studio › Barras › Barra principal › Decoración: the Sakura cherry branches
// and their falling petals. Settings keep their original storage.
ColumnLayout {
    id: editor
    required property var studio
    readonly property var config: studio.sakuraDecoration
    readonly property bool sakura: studio.roryBarTheme === "sakura"
    readonly property var ui: S.of(palette)
    spacing: 10
    function set(key, value) { studio.editSakuraDecoration(key, value) }

    StudioNotice {
        Layout.fillWidth: true
        visible: !editor.sakura
        symbol: "petal"
        title: "Las ramas de cerezo pertenecen al tema Sakura Pink"
        text: "Con Crimson Original la barra usa sus enredaderas florales, que se ajustan en Apariencia › Ornamentos. Puedes preparar aquí la decoración Sakura y verla al cambiar de tema."
        StudioButton { text: "Usar Sakura Pink"; symbol: "palette"; onClicked: editor.studio.globalBarTheme = "sakura" }
    }
    Label {
        Layout.fillWidth: true
        visible: editor.studio.sakuraDecorationError !== ""
        text: editor.studio.sakuraDecorationError
        color: editor.ui.danger
        wrapMode: Text.WordWrap
    }
    StudioCaption { text: "Esencial" }
    StudioToggle { text: "Ramas de cerezo (desactívalo para usar los adornos originales)"; checked: editor.config.enabled; onToggled: editor.set("enabled", checked) }
    StudioToggle { text: "Animar las ramas y los pétalos"; checked: editor.config.animation; onToggled: editor.set("animation", checked) }
    StudioButton {
        text: "Vista previa en RoryBar"
        symbol: "play"
        kind: "primary"
        enabled: editor.config.enabled && editor.sakura && !!editor.studio.targetScreen
        onClicked: editor.studio.previewSakuraDecoration()
    }
    Num { key: "count"; label: "Cantidad de pétalos" }
    Num { key: "opacity"; label: "Opacidad de las ramas"; decimals: 2 }

    StudioSection {
        objectName: "sakuraBranches"
        title: "Ramas y flores"
        symbol: "leaf"
        summary: "Tamaño, posición, cantidad de flores e intensidad del color"
        advanced: true
        expanded: false
        Num { key: "size"; label: "Tamaño de las ramas"; decimals: 2 }
        Num { key: "flowers"; label: "Cantidad de flores en las ramas"; decimals: 2 }
        Num { key: "intensity"; label: "Intensidad de los colores (1 = original)"; decimals: 2 }
        Num { key: "leftX"; label: "Rama izquierda · horizontal (px)" }
        Num { key: "leftY"; label: "Rama izquierda · vertical (px)" }
        Num { key: "rightX"; label: "Rama derecha · horizontal (px)" }
        Num { key: "rightY"; label: "Rama derecha · vertical (px)" }
        Reset { keys: ["size", "flowers", "intensity", "leftX", "leftY", "rightX", "rightY", "opacity"]; text: "Restaurar las ramas" }
    }
    StudioSection {
        objectName: "sakuraPetals"
        title: "Pétalos"
        symbol: "petal"
        summary: "Caída, dirección, tamaño, giro y oscilación"
        advanced: true
        expanded: false
        Num { key: "fall"; label: "Duración de la caída (ms; más alto = más lento)" }
        Num { key: "wind"; label: "Intensidad del viento"; decimals: 2 }
        Num { key: "direction"; label: "Dirección (−1 izquierda · 0 hacia fuera · 1 derecha)"; decimals: 2 }
        Num { key: "petalSize"; label: "Tamaño de los pétalos"; decimals: 2 }
        Num { key: "spin"; label: "Giro de los pétalos"; decimals: 2 }
        Num { key: "flutter"; label: "Oscilación de los pétalos"; decimals: 2 }
        Num { key: "stagger"; label: "Separación entre pétalos al caer"; decimals: 2 }
        Reset { keys: ["count", "fall", "wind", "direction", "petalSize", "spin", "flutter", "stagger"]; text: "Restaurar los pétalos" }
    }
    StudioSection {
        objectName: "sakuraMotion"
        title: "Movimiento de las ramas"
        symbol: "motion"
        summary: "Crecimiento y sacudida al aparecer"
        advanced: true
        expanded: false
        Num { key: "growMs"; label: "Duración del crecimiento (ms)" }
        Num { key: "shake"; label: "Intensidad de la sacudida"; decimals: 2 }
        StudioHint { text: "La animación solo se reproduce al aparecer la barra y se detiene sola." }
        Reset { keys: ["growMs", "shake"]; text: "Restaurar el movimiento" }
    }
    StudioResetRow {
        text: "Restaurar toda la decoración Sakura"
        detail: "Vuelven las ramas, los pétalos y su animación originales. Los demás ajustes de la barra no cambian."
        onConfirmed: editor.studio.resetSakuraDecoration(Object.keys(Sakura.defaults()))
    }

    component Num: VisualizerSlider {
        required property string key
        Layout.fillWidth: true
        controller: editor.studio.roryCrimsonInputs
        explanation: ""
        from: Sakura.limits[key][0]
        to: Sakura.limits[key][1]
        value: editor.config[key]
        onValueEdited: v => editor.set(key, decimals > 0 ? v : Math.round(v))
    }
    component Reset: StudioButton {
        required property var keys
        symbol: "refresh"
        kind: "ghost"
        onClicked: editor.studio.resetSakuraDecoration(keys)
    }
}
