pragma ComponentBehavior: Bound
import QtQuick

// Icono permanente de Rory en RoryBar (junto a la campana del sistema, independiente de ella).
// El sigilo toma el color del estado emocional real; contador de mensajes sin leer; punto cuando Rory tiene ganas
// de hablar. Animaciones discretas (ráfagas; tranquila permanece estable) que se suspenden con No molestar
// (barra o Rory), con pantalla completa y si el usuario desactiva las animaciones.
Item {
    id: icon
    property var link: null                  // RoryAssistantLink
    property var options: null               // ajustes del apartado de Rory
    property real size: 21
    property bool barQuiet: false
    property bool fullscreen: false
    property color idleInk: "#ff6676"
    property color badgeColor: "#ff6676"
    readonly property var info: link?.available ? link.info : null
    readonly property var emo: info?.emotion ?? null
    readonly property bool showEmotion: options?.showEmotion ?? true
    readonly property int unread: link?.unread ?? 0
    readonly property bool quiet: barQuiet || fullscreen || (info?.quiet?.length ?? 0) > 0
    implicitWidth: size
    implicitHeight: size

    RoryAssistantEmblem {
        id: emblem
        objectName: "roryBarEmblem"
        anchors.centerIn: parent
        width: icon.size; height: icon.size
        compact: true
        emotion: icon.emo && icon.showEmotion ? icon.emo.state : ""
        intensity: icon.emo ? icon.emo.intensity : 0
        ink: icon.idleInk
        animate: (icon.options?.animate ?? true) && !icon.quiet && !(icon.emo?.paused ?? false)
        gain: 0.8 * (icon.options?.animIntensity ?? 1)
        speed: icon.options?.animSpeed ?? 1
        cueEvery: 45000
        opacity: icon.info ? 1 : 0.55        // sin Rory Assistant: atenuado, pero siempre visible
    }
    Rectangle {                               // contador de sin leer
        objectName: "roryBarUnread"
        visible: icon.unread > 0
        x: icon.width / 2 + 3; y: icon.height / 2 - 13
        width: Math.max(13, count.implicitWidth + 6); height: 13; radius: 6.5
        color: icon.badgeColor
        Text { id: count; anchors.centerIn: parent; text: icon.unread > 9 ? "9+" : icon.unread; color: "#fff4f6"; font.pixelSize: 9; font.bold: true }
    }
    Rectangle {                               // Rory tiene ganas de hablar
        objectName: "roryBarWants"
        visible: icon.unread === 0 && !!icon.info?.wants_talk
        x: icon.width / 2 + 5; y: icon.height / 2 - 10
        width: 6; height: 6; radius: 3
        color: emblem.tint
        border.color: "#1a0d13"
    }
}
