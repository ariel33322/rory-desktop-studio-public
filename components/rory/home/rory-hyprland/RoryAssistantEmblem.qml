pragma ComponentBehavior: Bound
import QtQuick
import "RoryAssistantLook.js" as Look

// Retrato o icono de Rory con un aura que reacciona al estado emocional REAL publicado por Rory Assistant.
// Las animaciones son ráfagas breves: al cambiar de estado, al hacerse visible y, mientras sigue visible, un
// recordatorio suave cada `cueEvery` ms. Nunca en bucle continuo y nunca con el emblema oculto.
Item {
    id: emblem
    property string emotion: ""            // tranquila, alegre, juguetona, curiosa, aburrida, impaciente, irritada, enfadada, cansada
    property real intensity: 50            // 0–100 (del sistema emocional)
    property bool animate: true
    property real gain: 1                  // intensidad visual (ajuste del usuario, 0–1.5)
    property real speed: 1                 // velocidad (ajuste del usuario, 0.5–2)
    property string portrait: ""           // imagen opcional que publica el asistente; si no, el sigilo
    property int cueEvery: 30000
    property bool compact: false           // icono de la barra: solo el sigilo, coloreado por la emoción
    property color ink: "#e8a0b2"
    readonly property color tint: Look.look(emotion).color
    readonly property real k: Math.max(0, Math.min(1.5, gain * (0.35 + 0.65 * Math.min(100, Math.max(0, intensity)) / 100)))
    readonly property int ms: Math.round(1000 / Math.max(0.5, Math.min(2, speed)))
    readonly property bool live: animate && visible && emotion !== "" && k > 0.01
    implicitWidth: 38
    implicitHeight: 38

    // valores que mueven las animaciones (en reposo: todo neutro)
    property real glow: 0.28
    property real dx: 0
    property real dy: 0
    property real tilt: 0
    property real zoom: 1
    property real dim: 1
    property real sparkle: 0

    Rectangle {                              // aura
        visible: !emblem.compact
        anchors.centerIn: parent
        width: parent.width + 6; height: width; radius: width / 2
        color: "transparent"
        border.width: 2
        border.color: emblem.tint
        opacity: Math.min(1, emblem.glow)
    }
    Rectangle {                              // halo suave (en compacto: el resplandor del icono)
        anchors.centerIn: parent
        width: parent.width + (emblem.compact ? 6 : 14); height: width; radius: width / 2
        color: emblem.tint
        opacity: Math.max(0, emblem.glow - 0.3) * (emblem.compact ? 0.55 : 0.35)
    }
    Item {
        id: face
        anchors.fill: parent
        transform: [
            Translate { x: emblem.dx; y: emblem.dy },
            Rotation { origin.x: face.width / 2; origin.y: face.height / 2; angle: emblem.tilt },
            Scale { origin.x: face.width / 2; origin.y: face.height / 2; xScale: emblem.zoom; yScale: emblem.zoom }
        ]
        opacity: emblem.dim
        Rectangle {
            anchors.fill: parent
            visible: !emblem.compact
            radius: width / 2
            color: "#1a0d13"
            border.color: Qt.darker(emblem.tint, 1.6)
            clip: true
            Image {
                id: portraitImage
                anchors.fill: parent
                visible: emblem.portrait !== "" && status === Image.Ready
                source: emblem.portrait ? "file://" + emblem.portrait : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: 128
                mipmap: true
            }
        }
        Canvas {                              // carita de gata: el símbolo de Rory Armidel (si no hay retrato)
            id: sigil
            anchors.fill: parent
            anchors.margins: emblem.compact ? 0 : parent.width * 0.16
            visible: emblem.compact || portraitImage.status !== Image.Ready
            property color ink: emblem.compact && emblem.emotion ? emblem.tint : emblem.ink
            onInkChanged: requestPaint()
            onPaint: {
                const c = getContext("2d")
                c.reset()
                c.scale(width / 32, height / 32)
                c.strokeStyle = ink; c.fillStyle = ink; c.lineWidth = 1.8; c.lineCap = "round"; c.lineJoin = "round"
                c.beginPath(); c.moveTo(6, 15); c.lineTo(6, 3.5); c.lineTo(13, 8.7); c.bezierCurveTo(15, 8.2, 17, 8.2, 19, 8.7); c.lineTo(26, 3.5); c.lineTo(26, 15)
                c.bezierCurveTo(27.4, 22, 22.4, 27.5, 16, 27.5); c.bezierCurveTo(9.6, 27.5, 4.6, 22, 6, 15); c.closePath(); c.stroke()
                c.beginPath(); c.moveTo(9.5, 16.5); c.bezierCurveTo(10.8, 18, 12.5, 18, 13.8, 16.5); c.moveTo(18.2, 16.5); c.bezierCurveTo(19.5, 18, 21.2, 18, 22.5, 16.5); c.stroke()
                c.beginPath(); c.moveTo(14.7, 21); c.lineTo(17.3, 21); c.lineTo(16, 22.6); c.closePath(); c.fill()
            }
        }
    }
    Repeater {                                // destellos
        model: 3
        delegate: Text {
            required property int index
            text: "✦"
            color: emblem.tint
            font.pixelSize: (emblem.compact ? 5 : 7) + index * 2
            x: [emblem.width * 0.86, emblem.width * -0.12, emblem.width * 0.72][index]
            y: [emblem.height * -0.1, emblem.height * 0.18, emblem.height * 0.84][index]
            opacity: emblem.sparkle * [1, 0.8, 0.6][index]
            scale: 0.6 + emblem.sparkle * 0.5
        }
    }

    function reset() {
        glow = 0.28; dx = 0; dy = 0; tilt = 0; zoom = 1; dim = 1; sparkle = 0
    }
    function stopAll() {
        for (const a of [aCuriosaCompacta, aTranquila, aAlegre, aJuguetona, aCuriosa, aAburrida, aImpaciente, aIrritada, aEnfadada, aCansada])
            a.stop()
        reset()
    }
    function cue() {
        if (!live) return
        stopAll()
        if (compact && emotion === "tranquila") return          // en la barra, tranquila permanece estable
        if (compact && emotion === "curiosa") { aCuriosaCompacta.start(); return }
        const a = ({tranquila: aTranquila, alegre: aAlegre, juguetona: aJuguetona, curiosa: aCuriosa, aburrida: aAburrida,
                    impaciente: aImpaciente, irritada: aIrritada, enfadada: aEnfadada, cansada: aCansada})[emotion]
        if (a) a.start()
    }
    onEmotionChanged: cue()
    onLiveChanged: live ? cue() : stopAll()
    Timer {
        interval: emblem.cueEvery
        repeat: true
        running: emblem.live
        onTriggered: emblem.cue()
    }

    // ── una ráfaga por estado (k: intensidad emocional × ajuste; ms: velocidad) ──
    SequentialAnimation {                    // curiosa en la barra: un pequeño destello
        id: aCuriosaCompacta
        NumberAnimation { target: emblem; property: "sparkle"; to: Math.min(1, 0.9 * emblem.k); duration: 220 * emblem.ms / 1000 }
        NumberAnimation { target: emblem; property: "sparkle"; to: 0; duration: 700 * emblem.ms / 1000 }
    }
    SequentialAnimation {                    // tranquila: respiración lenta del aura
        id: aTranquila
        NumberAnimation { target: emblem; property: "glow"; to: 0.28 + 0.3 * emblem.k; duration: 1400 * emblem.ms / 1000; easing.type: Easing.InOutSine }
        NumberAnimation { target: emblem; property: "glow"; to: 0.28; duration: 1600 * emblem.ms / 1000; easing.type: Easing.InOutSine }
    }
    SequentialAnimation {                    // alegre: brillo, pequeño salto y destellos
        id: aAlegre
        ParallelAnimation {
            NumberAnimation { target: emblem; property: "glow"; to: 0.5 + 0.5 * emblem.k; duration: 260 * emblem.ms / 1000 }
            NumberAnimation { target: emblem; property: "zoom"; to: 1 + 0.08 * emblem.k; duration: 220 * emblem.ms / 1000; easing.type: Easing.OutQuad }
            NumberAnimation { target: emblem; property: "sparkle"; to: Math.min(1, emblem.k); duration: 260 * emblem.ms / 1000 }
        }
        ParallelAnimation {
            NumberAnimation { target: emblem; property: "zoom"; to: 1; duration: 420 * emblem.ms / 1000; easing.type: Easing.OutBack }
            NumberAnimation { target: emblem; property: "sparkle"; to: 0; duration: 900 * emblem.ms / 1000 }
            NumberAnimation { target: emblem; property: "glow"; to: 0.28; duration: 1100 * emblem.ms / 1000 }
        }
    }
    SequentialAnimation {                    // juguetona: balanceo travieso y un destello
        id: aJuguetona
        NumberAnimation { target: emblem; property: "tilt"; to: -9 * emblem.k; duration: 160 * emblem.ms / 1000 }
        NumberAnimation { target: emblem; property: "tilt"; to: 9 * emblem.k; duration: 220 * emblem.ms / 1000 }
        NumberAnimation { target: emblem; property: "tilt"; to: -5 * emblem.k; duration: 200 * emblem.ms / 1000 }
        ParallelAnimation {
            NumberAnimation { target: emblem; property: "tilt"; to: 0; duration: 260 * emblem.ms / 1000; easing.type: Easing.OutBack }
            SequentialAnimation {
                NumberAnimation { target: emblem; property: "sparkle"; to: Math.min(1, 0.8 * emblem.k); duration: 180 * emblem.ms / 1000 }
                NumberAnimation { target: emblem; property: "sparkle"; to: 0; duration: 600 * emblem.ms / 1000 }
            }
        }
    }
    SequentialAnimation {                    // curiosa: inclina la cabeza, se queda mirando, vuelve
        id: aCuriosa
        ParallelAnimation {
            NumberAnimation { target: emblem; property: "tilt"; to: -12 * emblem.k; duration: 380 * emblem.ms / 1000; easing.type: Easing.OutCubic }
            NumberAnimation { target: emblem; property: "glow"; to: 0.4 + 0.35 * emblem.k; duration: 380 * emblem.ms / 1000 }
        }
        PauseAnimation { duration: 700 * emblem.ms / 1000 }
        ParallelAnimation {
            NumberAnimation { target: emblem; property: "tilt"; to: 0; duration: 520 * emblem.ms / 1000; easing.type: Easing.InOutCubic }
            NumberAnimation { target: emblem; property: "glow"; to: 0.28; duration: 700 * emblem.ms / 1000 }
        }
    }
    SequentialAnimation {                    // aburrida: se apaga y se hunde un poco, despacio
        id: aAburrida
        ParallelAnimation {
            NumberAnimation { target: emblem; property: "dim"; to: 1 - 0.3 * Math.min(1, emblem.k); duration: 1200 * emblem.ms / 1000; easing.type: Easing.InOutSine }
            NumberAnimation { target: emblem; property: "dy"; to: 2.5 * emblem.k; duration: 1200 * emblem.ms / 1000; easing.type: Easing.InOutSine }
            NumberAnimation { target: emblem; property: "glow"; to: 0.15; duration: 1200 * emblem.ms / 1000 }
        }
        PauseAnimation { duration: 600 * emblem.ms / 1000 }
        ParallelAnimation {
            NumberAnimation { target: emblem; property: "dim"; to: 1; duration: 1000 * emblem.ms / 1000 }
            NumberAnimation { target: emblem; property: "dy"; to: 0; duration: 1000 * emblem.ms / 1000 }
            NumberAnimation { target: emblem; property: "glow"; to: 0.28; duration: 1000 * emblem.ms / 1000 }
        }
    }
    SequentialAnimation {                    // impaciente: tres golpecitos rápidos
        id: aImpaciente
        loops: 3
        NumberAnimation { target: emblem; property: "dy"; to: -2.5 * emblem.k; duration: 90 * emblem.ms / 1000; easing.type: Easing.OutQuad }
        NumberAnimation { target: emblem; property: "dy"; to: 0; duration: 110 * emblem.ms / 1000; easing.type: Easing.InQuad }
        PauseAnimation { duration: 120 * emblem.ms / 1000 }
    }
    SequentialAnimation {                    // irritada: sacudida corta y destello del aura
        id: aIrritada
        ParallelAnimation {
            NumberAnimation { target: emblem; property: "glow"; to: 0.3 + 0.6 * emblem.k; duration: 120 * emblem.ms / 1000 }
            SequentialAnimation {
                NumberAnimation { target: emblem; property: "dx"; to: 2 * emblem.k; duration: 50 * emblem.ms / 1000 }
                NumberAnimation { target: emblem; property: "dx"; to: -2 * emblem.k; duration: 70 * emblem.ms / 1000 }
                NumberAnimation { target: emblem; property: "dx"; to: 1.2 * emblem.k; duration: 60 * emblem.ms / 1000 }
                NumberAnimation { target: emblem; property: "dx"; to: 0; duration: 60 * emblem.ms / 1000 }
            }
        }
        NumberAnimation { target: emblem; property: "glow"; to: 0.28; duration: 700 * emblem.ms / 1000 }
    }
    SequentialAnimation {                    // enfadada: sacudida más fuerte y dos destellos carmesí
        id: aEnfadada
        loops: 2
        ParallelAnimation {
            NumberAnimation { target: emblem; property: "glow"; to: 0.35 + 0.8 * emblem.k; duration: 110 * emblem.ms / 1000 }
            NumberAnimation { target: emblem; property: "zoom"; to: 1 + 0.04 * emblem.k; duration: 110 * emblem.ms / 1000 }
            SequentialAnimation {
                NumberAnimation { target: emblem; property: "dx"; to: 3.5 * emblem.k; duration: 45 * emblem.ms / 1000 }
                NumberAnimation { target: emblem; property: "dx"; to: -3.5 * emblem.k; duration: 70 * emblem.ms / 1000 }
                NumberAnimation { target: emblem; property: "dx"; to: 2 * emblem.k; duration: 60 * emblem.ms / 1000 }
                NumberAnimation { target: emblem; property: "dx"; to: 0; duration: 55 * emblem.ms / 1000 }
            }
        }
        ParallelAnimation {
            NumberAnimation { target: emblem; property: "glow"; to: 0.28; duration: 420 * emblem.ms / 1000 }
            NumberAnimation { target: emblem; property: "zoom"; to: 1; duration: 420 * emblem.ms / 1000 }
        }
    }
    SequentialAnimation {                    // cansada: se desvanece y cabecea lentamente
        id: aCansada
        ParallelAnimation {
            NumberAnimation { target: emblem; property: "dim"; to: 1 - 0.4 * Math.min(1, emblem.k); duration: 1500 * emblem.ms / 1000; easing.type: Easing.InOutSine }
            NumberAnimation { target: emblem; property: "dy"; to: 3 * emblem.k; duration: 1500 * emblem.ms / 1000; easing.type: Easing.InOutSine }
            NumberAnimation { target: emblem; property: "tilt"; to: 6 * emblem.k; duration: 1500 * emblem.ms / 1000; easing.type: Easing.InOutSine }
        }
        ParallelAnimation {
            NumberAnimation { target: emblem; property: "dim"; to: 1; duration: 1300 * emblem.ms / 1000 }
            NumberAnimation { target: emblem; property: "dy"; to: 0; duration: 1300 * emblem.ms / 1000 }
            NumberAnimation { target: emblem; property: "tilt"; to: 0; duration: 1300 * emblem.ms / 1000 }
        }
    }
}
