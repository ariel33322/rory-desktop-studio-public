pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Rory Update Center · servicio ÚNICO compartido por RoryBar, las barras
// modulares, los menús y Studio (shell.qml crea una sola instancia y la cuelga
// de SystemState.updates).
//
// - Lee el estado que escribe el motor de usuario (update/rory-update) y el de
//   la transacción que escribe el servicio privilegiado (/run/rory-update).
// - Las operaciones privilegiadas pasan SIEMPRE por pkexec y el servicio de
//   vocabulario cerrado. El agente se registra solo para el lanzador dedicado de pkexec.
// - Sin consumidores no hace nada caro: no comprueba nada por su cuenta (eso
//   es una automatización opcional, apagada de fábrica, con systemd).
Item {
    id: svc
    visible: false
    width: 0; height: 0

    // ------------------------------------------------------------ rutas
    readonly property bool testMode: Quickshell.env("RORY_UPDATE_TEST") === "1"
    readonly property string sysroot: Quickshell.env("RORY_UPDATE_SYSROOT") || ""
    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string configDir: (Quickshell.env("XDG_CONFIG_HOME") || home + "/.config") + "/rory-update"
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/rory-update"
    readonly property string runtimeDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/rory-update"
    readonly property string engine: Quickshell.shellPath("update/rory-update")
    readonly property string installer: Quickshell.shellPath("update/system/install.py")
    readonly property string helper: testMode ? Quickshell.shellPath("update/system/rory-update-helper") : "/usr/local/lib/rory-update/rory-update-helper"
    readonly property string helperKeep: "/usr/local/lib/rory-update/rory-update-helper-keep"
    readonly property string admin: testMode ? Quickshell.shellPath("update/system/rory-update-admin") : "/usr/local/lib/rory-update/rory-update-admin"
    readonly property string txPath: sysroot + "/run/rory-update/status.json"
    readonly property string txLogPath: sysroot + "/run/rory-update/transaction.log"

    signal settingsRequested()
    signal openRequested()                // abrir el panel (IPC o lista de un menú)            // «Ajustes» en el panel: shell.qml abre Studio › Actualizaciones
    // ------------------------------------------------------------ datos
    property var settings: null          // preferencias operativas (nunca visuales)
    property var state: ({})              // última comprobación
    property var probeData: null          // distribución, servicio, instantáneas, bloqueo, temporizadores
    property var tx: null                 // transacción del servicio privilegiado
    property var history: []
    property string historyError: ""
    property bool checking: false
    property string lastError: ""
    property string notice: ""
    onNoticeChanged: if (notice !== "") noticeClear.restart()
    Timer { id: noticeClear; interval: 10000; onTriggered: svc.notice = "" }
    property real bootTime: 0
    readonly property var updates: state && state.updates ? state.updates : []
    readonly property var installable: updates.filter(u => u.installable && !u.ignored)
    readonly property int count: installable.length
    // «running» con el latido parado más de 90 s = transacción interrumpida (el estado nunca se queda colgado).
    property real nowSec: Date.now() / 1000
    readonly property bool txStale: !!tx && tx.state === "running" && nowSec - (tx.updatedAt || 0) > 90
    readonly property bool txRunning: !!tx && tx.state === "running" && !txStale
    readonly property bool rebootRecommended: !!tx && !!tx.reboot && (tx.finishedAt || 0) > bootTime
    readonly property bool serviceInstalled: !!probeData && probeData.service.installed
    readonly property bool autoAuthorized: !!probeData && probeData.service.autoAuthorized
    readonly property string authMode: autoAuthorized ? "auto" : settings ? settings.auth.mode : "ask"
    // Estado visual único (icono, contador, módulos y menús).
    readonly property bool ignoredPending: updates.some(u => u.source === "repo" && u.ignored)
    readonly property bool stale: state.status === "stale" || (!!state.checkedAt && (nowSec - state.checkedAt > 86400 || !state.manifest || (!!settings && JSON.stringify(state.sources) !== JSON.stringify(settings.sources))))
    readonly property bool fresh: !checking && !stale && state.status === "idle" && !lastError
    readonly property string status: txRunning ? (tx.phase === "sync" || tx.phase === "download" || tx.phase === "starting" ? "downloading" : "installing")
        : checking || (state && state.status === "checking" && Date.now() / 1000 - (state.checkStartedAt || 0) < 600) ? "checking"
        : transactionUnconfirmed || txStale || (!!tx && tx.state === "failed") || state.status === "error" ? "error"
        : stale || state.status === "checking" ? "unknown"
        : rebootRecommended ? "reboot"
        : count > 0 ? "available"
        : ignoredPending ? "unknown"
        : state && state.checkedAt ? "updated" : "unknown"
    readonly property var statusNames: ({updated: "Sistema al día", available: "Actualizaciones disponibles", checking: "Comprobando",
        downloading: "Descargando", installing: "Instalando", error: "Error", reboot: "Reinicio recomendado", unknown: "Sin comprobar"})
    readonly property string statusLabel: status === "unknown" && stale ? "Información desactualizada" : status === "unknown" && ignoredPending ? "Paquetes excluidos pendientes" : status === "available" ? count + (count === 1 ? " actualización disponible" : " actualizaciones disponibles") : statusNames[status]
    // Datos para BarDataHub (módulos y menús): vocabulario cerrado.
    readonly property var barData: ({status: "ok", state: status, label: statusLabel, count: count, available: count > 0,
        busy: txRunning || checking, reboot: rebootRecommended, error: status === "error",
        progress: txRunning && tx.percent !== null && tx.percent !== undefined ? tx.percent : null,
        phase: txRunning ? (tx.phaseLabel || "") : "", size: state && state.totalSize ? state.totalSize : 0,
        checked: state && state.checkedAt ? new Date(state.checkedAt * 1000) : null})

    // ------------------------------------------------------------ archivos
    FileView { id: stateFile; path: svc.stateDir + "/state.json"; watchChanges: true; printErrors: false; blockLoading: false
        onLoaded: { try { svc.state = JSON.parse(text()) || {} } catch (e) {} }
        onFileChanged: reload() }
    FileView { id: settingsFile; path: svc.configDir + "/settings.json"; watchChanges: true; printErrors: false
        onLoaded: svc.loadSettings()
        onLoadFailed: svc.loadSettings()
        onFileChanged: reload() }
    FileView { id: txFile; path: svc.txPath; printErrors: false
        onLoaded: { try { const t = JSON.parse(text()); if (JSON.stringify(t) !== JSON.stringify(svc.tx)) svc.tx = t } catch (e) {} }
        onLoadFailed: if (svc.tx && svc.tx.state !== "running") svc.tx = null }
    FileView { id: uptimeFile; path: "/proc/uptime"; printErrors: false; blockLoading: true
        Component.onCompleted: { const up = parseFloat(text()); svc.bootTime = Number.isFinite(up) ? Date.now() / 1000 - up : 0 } }
    // La transacción se sigue de cerca solo mientras dura; si no, un vistazo cada 15 s a un archivo de /run (sin coste real).
    Timer { interval: svc.txRunning || svc.privilegedRunning ? 700 : 15000; running: true; repeat: true; triggeredOnStart: true; onTriggered: { svc.nowSec = Date.now() / 1000; txFile.reload() } }
    readonly property bool transactionUnconfirmed: !!probeData && !!probeData.interrupted && !txRunning && (!tx || tx.state !== "done")
    onTxRunningChanged: if (!txRunning && tx && (tx.state === "done" || tx.state === "failed" || tx.state === "cancelled")) { check(); refreshHistory() }

    function loadSettings() { run(["settings"], out => { if (out && out.sources) svc.settings = out }) }
    Component.onCompleted: { loadSettings(); probe() }

    // ------------------------------------------------------------ motor de usuario
    Component { id: procComponent
        Process {
            id: p
            property var done: null
            property bool raw: false
            stdout: StdioCollector { id: so }
            stderr: StdioCollector { id: se }
            onExited: code => {
                let out = null
                if (!p.raw) { try { out = JSON.parse(so.text) } catch (e) { out = null } }
                if (p.done) p.done(p.raw ? so.text : out, code, se.text)
                p.destroy()
            }
        }
    }
    function run(args, done, raw) {
        const p = procComponent.createObject(svc, {command: [svc.engine].concat(args), done: done || null, raw: !!raw})
        p.running = true
        return p
    }
    function probe(done) { run(["probe"], out => { if (out && out.distro) svc.probeData = out; if (done) done() }) }
    function check() {
        if (checking) return
        checking = true
        lastError = ""
        run(["check"], (out, code) => {
            svc.checking = false
            if (code !== 0 && !(out && out.busy)) svc.lastError = "No se pudo comprobar: " + ((out && out.error) || "error " + code)
            stateFile.reload()
            svc.probe()
        })
    }
    function info(id, security, done) { run(["info", id].concat(security ? ["--security"] : []), done) }
    function set(path, value, done) {
        run(["set", path, JSON.stringify(value)], out => {
            if (out && out.ok) { svc.settings = out.settings; svc.lastError = "" }
            else svc.lastError = out && out.error ? out.error : "No se pudo guardar el ajuste."
            if (done) done(out && out.ok)
            svc.probe()
        })
    }
    function resetSettings() { run(["reset"], () => { svc.loadSettings(); svc.probe() }) }
    function refreshHistory() { run(["history"], (out, code) => { svc.history = Array.isArray(out) ? out : []; svc.historyError = code === 0 ? "" : "No se pudo leer el historial." }) }
    function postpone(hours) { set("postponeUntil", hours > 0 ? Math.floor(Date.now() / 1000) + hours * 3600 : 0) }
    function setPaused(on) { set("paused", !!on) }

    // ------------------------------------------------------------ selección (vista)
    // Repositorios: todo o nada (Arch y derivadas no admiten actualizaciones parciales).
    property bool systemSelected: true
    property var flatpakSelection: ({})   // id → bool (por defecto, seleccionadas)
    function flatpakSelected(id) { return flatpakSelection[id] !== false }
    function setFlatpakSelected(id, on) { const n = Object.assign({}, flatpakSelection); n[id] = !!on; flatpakSelection = n }
    function selectAll(on) {
        systemSelected = !!on
        const n = {}
        for (const u of installable) if (u.source === "flatpak") n[u.id] = !!on
        flatpakSelection = n
    }
    readonly property var repoItems: installable.filter(u => u.source === "repo")
    readonly property var selectedFlatpaks: installable.filter(u => u.source === "flatpak" && flatpakSelected(u.id))
    readonly property int selectedCount: (systemSelected ? repoItems.length : 0) + selectedFlatpaks.length
    readonly property real selectedSize: (systemSelected ? repoItems : []).concat(selectedFlatpaks).reduce((a, u) => a + (u.size || 0), 0)

    // ------------------------------------------------------------ autorización (Polkit)
    // pending: {kind, args, path, done}; el agente se crea solo entonces.
    property var pending: null
    property bool privilegedRunning: false
    property string authError: ""
    property bool nativeFallbackAvailable: false
    property bool nativeDialogActive: false
    property bool integratedPromptSeen: false
    property var fallbackInstallRequest: null
    onAuthErrorChanged: if (authError !== "") authErrorClear.restart()
    Timer { id: authErrorClear; interval: 15000; onTriggered: svc.authError = "" }
    readonly property var flow: testMode ? (fakeFlow.active ? fakeFlow : null) : scopedFlow.active ? scopedFlow : null
    QtObject {
        id: scopedFlow
        property bool active: false
        property bool isCompleted: !active
        property bool isResponseRequired: active
        readonly property bool responseVisible: false
        readonly property string inputPrompt: "Contraseña"
        readonly property string message: "Autorizar la operación de Rory en Polkit"
        property string actionId: ""
        readonly property string supplementaryMessage: ""
        readonly property bool supplementaryIsError: false
        function submit(value) {
            if (!active || !svc.pending || !privProc.running || /[\r\n\x00]/.test(value)) return
            active = false
            privProc.write(value + "\n")
        }
        function cancelAuthenticationRequest() { submit("") }
    }
    readonly property bool authActive: !!flow && !flow.isCompleted
    readonly property bool agentRegistered: testMode || scopedFlow.active
    function privileged(kind, path, args, done, keep, backend) {
        if (privilegedRunning || pending) { authError = "Espera a que termine la autorización en curso."; if (done) done(false, null); return false }
        authError = ""
        nativeFallbackAvailable = false
        fallbackInstallRequest = null
        integratedPromptSeen = false
        pending = {kind: kind, path: path, args: args, done: done || null, keep: !!keep,
            backend: backend || "integrated"}
        launchPending()
        return true
    }
    function launchPending() {
        if (!pending) return
        privilegedRunning = true
        if (testMode) { fakeRun(); return }
        privProc.resultText = ""
        nativeDialogActive = pending.backend === "native"
        const direct = pending.path === "/usr/local/lib/rory-update/rory-update-auto"
        const launcher = direct ? ["/usr/bin/pkexec", "--disable-internal-agent"]
            : pending.backend === "native" ? ["/usr/bin/pkexec"]
            : ["/usr/lib/rory-update-bootstrap/rory-auth"]
        privProc.command = launcher.concat([pending.path],pending.args)
        privProc.running = true
    }
    Process {
        id: privProc
        property string resultText: ""
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                if (!svc.testMode && line.startsWith("ASK ") && svc.pending) {
                    const expected = svc.pending.kind === "install" ? "install" : svc.pending.kind === "manage" ? "manage" : svc.pending.path === svc.helperKeep ? "upgrade-keep" : "upgrade"
                    if (line !== "ASK org.rory.update." + expected) { privProc.write("\n"); return }
                    svc.integratedPromptSeen = true
                    scopedFlow.actionId = line.slice(4)
                    scopedFlow.active = true
                } else if (line === "END") scopedFlow.active = false
                else privProc.resultText = line
            }
        }
        stderr: StdioCollector { id: privErr }
        onExited: code => svc.finishPrivileged(code, privProc.resultText, privErr.text)
    }
    function finishPrivileged(code, outText, errText) {
        let out = null
        try { out = JSON.parse(outText.trim().split("\n").pop()) } catch (e) {}
        scopedFlow.active = false
        const p = pending
        pending = null
        privilegedRunning = false
        nativeDialogActive = false
        // pkexec: 126 = diálogo descartado; 127 = no se obtuvo autorización o no pudo ejecutarse.
        const integratedInstallAuthFailure = !testMode && !!p && p.kind === "install" && p.backend === "integrated"
            && (code === 126 || code === 127) && !(out && out.ok === true)
        nativeFallbackAvailable = integratedInstallAuthFailure
        fallbackInstallRequest = integratedInstallAuthFailure ? {path: p.path, args: p.args} : null
        if (code === 126 && !testMode && p && p.backend === "integrated" && !integratedPromptSeen)
            authError = "rory-auth terminó antes de mostrar el formulario (código 126; no llegó la solicitud ASK). Puedes reintentar con el diálogo nativo de Polkit."
        else if (code === 126) authError = "Autorización cancelada o diálogo descartado por Polkit (código 126). No se ha cambiado nada."
        else if (code === 127) authError = "Polkit no concedió la autorización o pkexec no pudo iniciar el programa (código 127)."
            + (errText.trim() ? " Detalle: " + errText.trim() : "")
        else if (code !== 0) authError = (out && out.error ? out.error : (errText.trim() || "La operación falló")) + " (código " + code + ")."
        else if (!out || out.ok !== true) authError = "El servicio no confirmó la operación."
        else authError = ""
        txFile.reload()
        probe()
        if (p && p.done) p.done(code === 0 && !!out && out.ok === true, out)
    }
    function installServiceNative() {
        if (!nativeFallbackAvailable || privilegedRunning || !fallbackInstallRequest) return false
        const request = fallbackInstallRequest
        nativeFallbackAvailable = false
        fallbackInstallRequest = null
        return privileged("install", request.path, request.args, null, false, "native")
    }
    function submitPassword(text) { if (flow && flow.isResponseRequired) flow.submit(text) }
    function cancelAuth() { if (flow) flow.cancelAuthenticationRequest() }

    // ------------------------------------------------------------ operaciones
    function helperFor(mode) {
        if (testMode) return helper
        const choice = mode || authMode
        return choice === "auto" ? "/usr/local/lib/rory-update/rory-update-auto" : choice === "keep" ? helperKeep : helper
    }
    // mode: ask (pedir siempre) · keep (recordar unos minutos) · auto (no volver a pedir; instala la regla con contraseña una vez).
    function startUpdate(mode, withoutSnapshot) {
        mode = mode || authMode
        if (autoAuthorized && mode !== "auto") { setAuthMode(mode, () => svc.startUpdate(mode, withoutSnapshot)); return }
        if (mode === "ask" && authMode === "keep") { setAuthMode(mode, () => svc.startUpdate(mode, withoutSnapshot)); return }
        if (ignoredPending && systemSelected && repoItems.length) { authError = "Hay paquetes excluidos. Revisa IgnorePkg antes de actualizar el sistema."; return }
        if (!fresh && !txRunning) { lastError = "Vuelve a comprobar antes de actualizar."; return }
        if (mode === "auto" && !autoAuthorized) {
            privileged("manage", admin, ["set-auto"], ok => { if (ok) svc.probe(() => { if (svc.autoAuthorized) svc.startUpdate("auto", withoutSnapshot); else svc.authError = "Permiso pendiente de confirmación. Vuelve a comprobar." }) })
            return
        }
        if ((mode === "ask" || mode === "keep") && settings && settings.auth.mode !== mode && !autoAuthorized) set("auth.mode", mode)
        const args = ["start", "--trigger", "manual"]
        if (systemSelected && repoItems.length) args.push("--system", "--manifest", state.manifest)
        for (const u of selectedFlatpaks) if (u.installation === "system") args.push("--flatpak", u.name + "//" + u.branch)
        if (settings && settings.rules.snapshot && !withoutSnapshot) args.push("--snapshot")
        if (args.indexOf("--system") >= 0 && settings && settings.rules.retryNetwork) args.push("--retry-network", "2")
        if (args.indexOf("--system") < 0 && args.indexOf("--flatpak") < 0) {
            if (args.indexOf("--snapshot") >= 0) args.push("--snapshot-only")
            else { userFlatpakUpdate("-", userRefs()); return }
        }
        const refs = userRefs()
        privileged("upgrade", helperFor(mode), args, (ok, out) => {
            if (ok && out.id) { txFile.reload(); svc.userFlatpakUpdate(out.id, refs) }
        }, mode === "keep", mode === "ask" ? "native" : undefined)
    }
    function downloadOnly() { privileged("upgrade", helperFor(), ["download", "--trigger", "manual"], null, authMode === "keep") }
    function cancelTransaction() { privileged("upgrade", helperFor(authMode === "auto" ? "ask" : authMode), ["cancel"], null, authMode === "keep") }
    function clearHistory() { privileged("upgrade", helperFor(authMode === "auto" ? "ask" : authMode), ["clear-history"], ok => { if (ok) svc.refreshHistory() }, authMode === "keep") }
    function installService() {
        if (testMode) { privileged("install", "python3", ["-I", installer]); return }
        if (!probeData || !probeData.service.bootstrap) { authError = "Primero instala el paquete firmado rory-update-bootstrap de una fuente de confianza."; return }
        privileged("install", "/usr/lib/rory-update-bootstrap/install.py", [])
    }
    function uninstallService() { privileged("manage", admin, ["uninstall"], ok => { if (ok) svc.revokeTemporary() }) }
    function setAuthMode(mode, done) {
        if (mode === "auto") {
            if (!autoAuthorized) privileged("manage", admin, ["set-auto"], ok => { if (ok) svc.probe() })
            return
        }
        const save = () => svc.set("auth.mode", mode, ok => { if (ok && done) done() })
        const finish = () => {
            if (mode === "ask" && (svc.authMode === "keep" || svc.autoAuthorized || svc.settings.auth.mode === "keep")) revokeTemporary(save)
            else save()
        }
        if (autoAuthorized || (probeData && probeData.service.uncertain)) {
            privileged(autoAuthorized ? "upgrade" : "manage", autoAuthorized ? helperFor("auto") : admin,
                [autoAuthorized ? "revoke-auto" : "unset-auto"], ok => {
                    if (!ok) return
                    svc.run(["verify-revoke"], out => {
                        if (!out || !out.ok) { svc.authError = "No se pudo confirmar la revocación."; svc.probe(); return }
                        svc.probe(() => { if (!svc.autoAuthorized) svc.revokeTemporary(save) })
                    })
                })
        } else finish()
    }
    function revokeTemporary(done) {
        if (revokeProc.running) return
        fakeKeepUntil = 0
        revokeProc.done = done || null
        revokeProc.running = true
    }
    Process {
        id: revokeProc
        property var done: null
        command: svc.testMode ? ["true"] : [svc.engine, "revoke-temporary"]
        onExited: code => {
            const callback = done
            done = null
            if (code !== 0) { svc.authError = "No se pudieron retirar las autorizaciones temporales."; return }
            svc.notice = "Autorizaciones temporales de Rory retiradas."
            if (callback) callback()
        }
    }
    // Flatpak del usuario: no necesitan privilegios.
    property bool userFlatpakRunning: false
    function userRefs() { return selectedFlatpaks.filter(u => u.installation === "user").map(u => u.name + "//" + u.branch) }
    function userFlatpakUpdate(expected, refs) {
        if (!refs.length || userFlatpakRunning) return
        userFlatpakRunning = true
        userFlatpak.command = ["systemd-run", "--user", "--quiet", "--collect", "--wait", "--unit=rory-update-user-flatpak", engine, "user-flatpak", expected].concat(refs)
        userFlatpak.running = true
    }
    Process { id: userFlatpak; onExited: code => { svc.userFlatpakRunning = false; svc.notice = code === 0 ? "Aplicaciones Flatpak del usuario actualizadas." : "Flatpak (usuario) terminó con errores."; svc.check() } }

    // ------------------------------------------------------------ registro de la transacción (bajo demanda)
    property string logText: ""
    property int logWanted: 0             // paneles con el registro desplegado
    FileView { id: logFile; path: svc.logWanted > 0 ? svc.txLogPath : ""; printErrors: false
        onLoaded: { const t = text(); svc.logText = t.length > 60000 ? t.slice(-60000) : t } }
    Timer { interval: 1000; repeat: true; running: svc.logWanted > 0 && svc.txRunning; triggeredOnStart: true; onTriggered: logFile.reload() }
    onLogWantedChanged: if (logWanted > 0) logFile.reload()

    // ------------------------------------------------------------ inactividad (regla «esperar a que esté inactivo»)
    // Solo con la regla activada. Publica el momento en que empezó la inactividad para el motor (systemd).
    IdleMonitor {
        id: idle
        enabled: !!svc.settings && svc.settings.rules.waitIdle.enabled && !svc.testMode
        timeout: 60
        respectInhibitors: true
        onIsIdleChanged: svc.publishIdle()
    }
    property real idleStart: 0
    Timer { interval: 15000; repeat: true; running: idle.enabled; triggeredOnStart: true; onTriggered: svc.publishIdle() }
    function publishIdle() {
        if (!idle.isIdle) idleStart = 0
        else if (!idleStart) idleStart = Math.floor(Date.now() / 1000) - 60
        idleWriter.command = ["sh", "-c", "mkdir -p \"$1\" && printf %s \"$2\" > \"$1/idle-since.tmp\" && mv \"$1/idle-since.tmp\" \"$1/idle-since\"", "sh",
            runtimeDir, idle.isIdle ? String(idleStart) : "active"]
        idleWriter.running = true
    }
    Process { id: idleWriter }

    // ------------------------------------------------------------ modo de prueba (autenticación simulada)
    // Sin Polkit ni pkexec: una contraseña fija («correcta»), la modalidad «recordar» guarda 300 s y la
    // modalidad automática se simula con el marcador del árbol de prueba. Nunca se usa fuera de las pruebas.
    property real fakeKeepUntil: 0
    QtObject {
        id: fakeFlow
        property bool active: false
        property string actionId: ""
        property string message: ""
        property string inputPrompt: "Contraseña:"
        property bool isResponseRequired: active
        property bool responseVisible: false
        property string supplementaryMessage: ""
        property bool supplementaryIsError: false
        property bool isCompleted: false
        property bool isSuccessful: false
        property bool isCancelled: false
        property int attempts: 0
        function submit(value) {
            attempts++
            if (value === "correcta") { isSuccessful = true; isCompleted = true; active = false
                if (svc.pending && svc.pending.keep) svc.fakeKeepUntil = Date.now() + 300000
                svc.fakeExec() }
            else { supplementaryMessage = "Contraseña incorrecta. Inténtalo de nuevo."; supplementaryIsError = true
                if (attempts >= 3) { isCancelled = true; isCompleted = true; active = false; svc.finishPrivileged(127, "", "Demasiados intentos") } }
        }
        function cancelAuthenticationRequest() { isCancelled = true; isCompleted = true; active = false; svc.finishPrivileged(126, "", "") }
    }
    function fakeRun() {
        const keep = !!pending.keep && Date.now() < fakeKeepUntil
        if ((autoAuthorized && pending.kind === "upgrade") || keep) { fakeExec(); return }
        fakeFlow.actionId = pending.kind === "install" ? "org.freedesktop.policykit.exec" : pending.kind === "manage" ? "org.rory.update.manage" : "org.rory.update.upgrade"
        fakeFlow.message = "Rory Update Center necesita tu autorización para actualizar el sistema"
        fakeFlow.attempts = 0; fakeFlow.supplementaryMessage = ""; fakeFlow.supplementaryIsError = false
        fakeFlow.isCompleted = false; fakeFlow.isSuccessful = false; fakeFlow.isCancelled = false
        fakeFlow.active = true
    }
    function fakeExec() {
        const p = pending
        privProc.resultText = ""
        privProc.command = (p.path === "python3" ? ["python3"] : ["python3", p.path]).concat(p.args)
        privProc.running = true
    }
}
