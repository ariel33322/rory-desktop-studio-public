pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

// Enlace OPCIONAL con Rory Assistant, un proyecto aparte, a través de su socket IPC local
// ($XDG_RUNTIME_DIR/rory-assistant/core.sock, JSON por líneas). El escritorio no incluye nada del asistente:
// ni código, ni datos, ni conversaciones. Si el asistente no está instalado o no está en marcha, `available` vale
// false, los reintentos se espacian hasta 30 s y el resto del escritorio funciona igual.
Item {
    id: link
    property bool active: true
    readonly property string endpoint: Quickshell.env("RORY_ASSISTANT_SOCK") || ((Quickshell.env("XDG_RUNTIME_DIR") || "") + "/rory-assistant/core.sock")
    property bool available: false
    // Último estado publicado por el asistente: name, emotion {state, label, intensity, trend, cause, since_s,
    // paused, secondary}, quiet [motivos], unread, last, history[], now
    property var info: null
    readonly property int unread: available && info ? (info.unread || 0) : 0
    property int retryMs: 2000
    property int nextId: 100
    property var pending: ({})
    signal notice(var item, bool popup)
    // Compañera de juego: {active, paused, looking, title, left_s…}. Lo que mira y lo que dice lo decide el asistente.
    property var game: null
    signal gameComment(string text)
    signal gameEnded(string why)

    function send(cmd, args, cb) {
        if (!wire.connected) return 0
        const id = ++nextId
        if (cb) pending[id] = cb
        wire.write(JSON.stringify(Object.assign({cmd: cmd, id: id}, args || {})) + "\n")
        wire.flush()
        return id
    }
    function openNotice(id) { send("notices.open", {msg: id}) }
    function openChat(conv, attach) {
        const args = {view: "chat"}
        if (conv) args.conv = conv
        if (attach && attach.length) args.attach = attach
        return send("desk.open", args)
    }
    function ask(texto, onError) {
        if (!available) { if (onError) onError("Su asistente está apagado"); return 0 }
        return send("chat.send", {text: texto}, res => {
            if (res && res.ok) openChat(res.result?.conv || 0)
            else if (onError) onError(res?.error || "Rory no pudo contestar")
        })
    }
    function openEmotion() { send("desk.open", {view: "emotion"}) }
    function markAllRead() { send("notices.read") }

    function receive(line) {
        let m
        try { m = JSON.parse(line) } catch (error) { return }
        if (m.id && pending[m.id]) {
            const cb = pending[m.id]
            delete pending[m.id]
            cb(m)
            return
        }
        if (m.id === 1) {
            if (m.ok && m.result && m.result.state) {
                info = m.result.state
                available = true
                send("game.state", {}, res => link.game = res && res.ok ? res.result : null)
            }
        } else if (m.ev === "desk.state") {
            info = m.state
            available = true
        } else if (m.ev === "desk.notice") {
            notice(m.item, !!m.popup)
        } else if (m.ev === "desk.game") {
            game = m
            if (!m.active && m.why) gameEnded(m.why)
        } else if (m.ev === "desk.game.comment") {
            if (m.show) gameComment(m.text)
        }
    }

    Socket {
        id: wire
        path: link.endpoint
        parser: SplitParser { onRead: line => link.receive(line) }
        onConnectionStateChanged: {
            if (connected) {
                reconnect.stop()
                link.retryMs = 2000
                write('{"cmd":"subscribe","role":"desk","id":1}\n')
                flush()
            } else {
                link.available = false
                link.game = null
                const p = link.pending
                link.pending = ({})
                for (const k in p) p[k]({ok: false, error: "Conexión interrumpida con Rory"})
                if (link.active && !reconnect.running) reconnect.start()
            }
        }
        onError: if (!connected && link.active && !reconnect.running) reconnect.start()
    }
    Timer {
        id: reconnect
        interval: link.retryMs
        onTriggered: {
            link.retryMs = Math.min(link.retryMs * 2, 30000)
            wire.connected = true
        }
    }
    onActiveChanged: {
        if (active) {
            wire.connected = true
        } else {
            reconnect.stop()
            wire.connected = false
            available = false
        }
    }
    Component.onCompleted: if (active) wire.connected = true
}
