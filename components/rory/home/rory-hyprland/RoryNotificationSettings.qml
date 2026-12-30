pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

StudioSection {
    id: editor
    required property var studio
    readonly property var options: studio.notificationOptions
    title: "Notificaciones de RoryBar"
    expanded: false
    // The bell itself is shown or hidden from Studio › Barras › Iconos y módulos.
    property bool showBarIcon: true

    Repeater {
        model: [["showIcon","Mostrar campana"],["receive","Recibir con Rory si no hay otro proveedor"],
                ["quiet","No molestar (silenciar aviso visual)"],["groupByApp","Agrupar por aplicación"],
                ["showMedia","Mostrar tarjeta multimedia"],["animate","Animar apertura y cierre"]]
        delegate: StudioToggle {
            required property var modelData
            visible: modelData[0] !== "showIcon" || editor.showBarIcon
            text: modelData[1]
            checked: editor.options[modelData[0]]
            onToggled: editor.options[modelData[0]] = checked
        }
    }
    Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: "El receptor de Rory usa memoria de sesión. Si ya hay un proveedor, ese proveedor sigue recibiendo los avisos."
        color: S.of(palette).legacy ? "#dbc1cf" : S.of(palette).muted
    }
    Repeater {
        model: [["panelWidth","Ancho (px)",280,540],["maxHeight","Altura máxima (px)",220,1000],
                ["offset","Desplazamiento horizontal (px)",-150,150],["opacity","Opacidad",.55,1],
                ["openMs","Apertura (ms)",0,500],["closeMs","Cierre (ms)",0,500]]
        delegate: VisualizerSlider {
            required property var modelData
            Layout.fillWidth: true
            controller: editor.studio.roryCrimsonInputs
            label: modelData[1]; explanation: ""
            from: modelData[2]; to: modelData[3]
            decimals: modelData[0] === "opacity" ? 2 : 0
            value: editor.options[modelData[0]]
            onValueEdited: value => editor.options[modelData[0]] = value
        }
    }

    // ── Apartado de Rory Assistant (opcional; sin el asistente solo muestra su cabecera) ──
    readonly property var rory: studio.roryAssistantOptions
    Label {
        Layout.fillWidth: true
        Layout.topMargin: 10
        text: "Apartado de Rory"
        font.bold: true
        color: S.of(palette).legacy ? "#f1dbe5" : S.of(palette).text
    }
    Repeater {
        model: [["show","Mostrar el apartado de Rory"],["popups","Notificaciones emergentes"],["sound","Sonido de respaldo (el tono y el volumen se ajustan en el chat de Rory → Ventana)"],
                ["showContent","Mostrar el contenido de los mensajes"],["showEmotion","Mostrar el estado emocional"],
                ["animate","Animaciones emocionales"]]
        delegate: StudioToggle {
            required property var modelData
            objectName: "roryAssistant_" + modelData[0]
            text: modelData[1]
            checked: editor.rory[modelData[0]]
            onToggled: editor.rory[modelData[0]] = checked
        }
    }
    Repeater {
        model: [["animIntensity","Intensidad de las animaciones",0,1.5,2],["animSpeed","Velocidad de las animaciones",0.5,2,2],
                ["popupSeconds","Duración de las emergentes (s)",2,30,0]]
        delegate: VisualizerSlider {
            required property var modelData
            Layout.fillWidth: true
            controller: editor.studio.roryCrimsonInputs
            label: modelData[1]; explanation: ""
            from: modelData[2]; to: modelData[3]
            decimals: modelData[4]
            value: editor.rory[modelData[0]]
            onValueEdited: value => editor.rory[modelData[0]] = value
        }
    }
    Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: "Rory Assistant es un proyecto aparte: el escritorio solo lee su estado por un socket local. Las emergentes y el sonido respetan No molestar y la pantalla completa; nunca abren el chat ni toman el foco."
        color: S.of(palette).legacy ? "#dbc1cf" : S.of(palette).muted
    }
    StudioResetRow { text: "Restaurar los valores del apartado de Rory"; onConfirmed: editor.rory.restoreDefaults() }
}
