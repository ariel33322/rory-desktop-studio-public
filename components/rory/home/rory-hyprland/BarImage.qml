pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

// Rory Bar Studio · imagen de un recurso (PNG, JPG, SVG, WebP o GIF) con ajuste
// (contener, cubrir, estirar, repetir), recorte, coloración y, si es animada,
// reproducción controlada:
//   · velocidad, repetición continua o limitada, fotograma fijo y reinicio;
//   · se detiene si no se ve (playing = false desde quien la contiene);
//   · límite de frecuencia: por encima del límite avanza a saltos a esa
//     frecuencia, conservando la duración total de la animación.
// Las estáticas usan la caché compartida de Qt (la misma imagen se decodifica
// una vez para todos los elementos que la usan con el mismo tamaño).
Item {
    id: pic
    property url source: ""
    property string fit: "contain"           // contain | cover | stretch | tile
    property real tileScale: 1
    property var crop: ({x: 0, y: 0, width: 1, height: 1})
    property string tint: ""
    property real tintAmount: 0
    property real opacityValue: 1
    property bool smoothing: true
    property bool playing: true
    property var anim: ({playing: true, speed: 1, loops: 0, frame: 0, fps: 0})
    readonly property bool animated: /\.(?:gif|webp)$/i.test(String(source))
    readonly property Item media: loader.item as Item
    readonly property int frameCount: animated && media ? (media as AnimatedImage).frameCount : 1
    readonly property int status: media ? (media as Image).status : Image.Null
    readonly property size natural: media ? Qt.size((media as Image).implicitWidth, (media as Image).implicitHeight) : Qt.size(0, 0)
    property int loopsDone: 0
    property real nativeInterval: 0           // ms medidos entre fotogramas al reproducir
    property double lastFrameTime: 0
    function restart() { loopsDone = 0; if (animated && media) (media as AnimatedImage).currentFrame = 0 }
    enabled: false
    clip: fit !== "tile" || crop.width < 1 || crop.height < 1

    readonly property bool cropping: crop.x > 0 || crop.y > 0 || crop.width < 1 || crop.height < 1
    // Geometría de la imagen completa para que la zona recortada ocupe el ajuste pedido.
    readonly property rect layout: {
        const iw = Math.max(1, natural.width), ih = Math.max(1, natural.height)
        const cw = iw * crop.width, ch = ih * crop.height
        let sx = width / cw, sy = height / ch
        if (fit === "contain") sx = sy = Math.min(sx, sy)
        else if (fit === "cover") sx = sy = Math.max(sx, sy)
        const dw = cw * sx, dh = ch * sy
        const ox = (width - dw) / 2, oy = (height - dh) / 2
        return Qt.rect(ox - crop.x * iw * sx, oy - crop.y * ih * sy, iw * sx, ih * sy)
    }
    Item {
        id: holder
        anchors.fill: parent
        readonly property bool tinted: pic.tint !== "" && pic.tintAmount > 0
        visible: !tinted
        opacity: tinted ? 1 : pic.opacityValue
        Loader {
            id: loader
            x: pic.fit === "tile" ? 0 : pic.layout.x
            y: pic.fit === "tile" ? 0 : pic.layout.y
            width: pic.fit === "tile" ? pic.width : pic.layout.width
            height: pic.fit === "tile" ? pic.height : pic.layout.height
            active: String(pic.source) !== ""
            sourceComponent: pic.animated ? moving : still
        }
    }
    Component {
        id: still
        Image {
            source: pic.source
            asynchronous: true
            cache: true
            smooth: pic.smoothing
            mipmap: pic.smoothing
            fillMode: pic.fit === "tile" ? Image.Tile : Image.Stretch
            // Se decodifica al tamaño mostrado (no al original) salvo en mosaico.
            // (a partir del tamaño del elemento, no del propio, para no crear un ciclo).
            readonly property real wanted: Math.min(4096, Math.ceil(Math.max(pic.width, pic.height) * 1.5 / Math.max(.05, Math.min(pic.crop.width, pic.crop.height))))
            sourceSize: pic.fit === "tile" ? undefined : Qt.size(wanted, wanted)
            transform: Scale { xScale: pic.fit === "tile" ? pic.tileScale : 1; yScale: xScale }
        }
    }
    Component {
        id: moving
        AnimatedImage {
            id: movie
            source: pic.source
            asynchronous: true
            cache: frameCount * implicitWidth * implicitHeight < 2e7   // no guardar animaciones enormes en memoria
            smooth: pic.smoothing
            fillMode: pic.fit === "tile" ? Image.Tile : Image.Stretch
            readonly property bool limited: pic.anim.fps > 0 && pic.nativeInterval > 0 && 1000 / pic.nativeInterval * pic.anim.speed > pic.anim.fps
            readonly property bool finished: pic.anim.loops > 0 && pic.loopsDone >= pic.anim.loops
            playing: pic.playing && pic.anim.playing && !finished
            paused: limited
            speed: pic.anim.speed
            onFrameCountChanged: holdFrame()
            onCurrentFrameChanged: {
                const now = Date.now()
                if (!limited && pic.lastFrameTime > 0) { const d = (now - pic.lastFrameTime) * pic.anim.speed; if (d > 5 && d < 2000) pic.nativeInterval = pic.nativeInterval ? pic.nativeInterval * .8 + d * .2 : d }
                pic.lastFrameTime = now
                if (!limited && currentFrame === 0 && frameCount > 1 && playing) pic.loopsDone++
                if (finished) currentFrame = frameCount - 1
            }
            // Fotograma fijo en pausa: se aplica después del cambio de estado (al
            // detenerse, Qt vuelve al primer fotograma).
            function holdFrame() { if (!pic.anim.playing && frameCount > 0) currentFrame = Math.min(pic.anim.frame, frameCount - 1) }
            onPlayingChanged: if (!playing) Qt.callLater(holdFrame)
            Connections {
                target: pic
                function onAnimChanged() { Qt.callLater(movie.holdFrame) }
            }
            transform: Scale { xScale: pic.fit === "tile" ? pic.tileScale : 1; yScale: xScale }
            Timer {
                id: stepper
                property real acc: 0
                running: movie.limited && pic.playing && pic.anim.playing && !movie.finished
                interval: Math.max(8, 1000 / pic.anim.fps)
                repeat: true
                onTriggered: {
                    acc += interval * pic.anim.speed / Math.max(5, pic.nativeInterval)
                    const steps = Math.floor(acc)
                    if (steps < 1) return
                    acc -= steps
                    const next = movie.currentFrame + steps
                    if (next >= movie.frameCount) pic.loopsDone += Math.floor(next / movie.frameCount)
                    movie.currentFrame = movie.finished ? movie.frameCount - 1 : next % Math.max(1, movie.frameCount)
                }
            }
        }
    }
    Loader {
        anchors.fill: parent
        active: pic.tint !== "" && pic.tintAmount > 0
        sourceComponent: MultiEffect {
            source: holder
            colorization: pic.tintAmount
            colorizationColor: pic.tint
            opacity: pic.opacityValue
        }
    }
}
