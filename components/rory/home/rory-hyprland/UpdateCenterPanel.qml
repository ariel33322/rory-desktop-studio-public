pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import "RoryTheme.js" as Theme

// Rory Update Center · panel de actualizaciones (página «updates» de los paneles
// de RoryBar y de las barras modulares, y vista principal en Studio).
// Todo pasa por el servicio único (UpdateService); este panel solo lo muestra.
// Cerrarlo no interrumpe nada: la transacción vive en su propia unidad de systemd.
Column {
    id: panel
    required property var service
    property string theme: "crimson"
    property bool wide: false                // Studio: más ancho, sin límite de filas visibles
    property bool showAuthPrompt: true        // Studio muestra la autorización junto al botón que la inició
    signal dismissed()
    signal openSettings()
    spacing: 8
    function tone(a, b) { return Theme.tone(theme, a, b) }
    readonly property color textColor: tone("#e1cbd0", "#F7C7DA")
    readonly property color strong: tone("#fff0f2", "#FFD0E1")
    readonly property color muted: tone("#a9949c", "#C694AF")
    readonly property color accent: tone("#ef3856", "#FF5B9A")
    readonly property color danger: "#ff7b8b"
    readonly property color ok: "#8fd6a3"
    readonly property color rowFill: tone("#1d1217", "#2a1622")
    readonly property color border: tone("#652032", "#69324D")
    readonly property var s: service
    readonly property var st: s ? s.state : ({})
    readonly property var tx: s ? s.tx : null
    readonly property var probe: s ? s.probeData : null

    // ------------------------------------------------------------ utilidades
    function bytes(n) {
        if (n === null || n === undefined) return "—"
        const u = ["B", "KiB", "MiB", "GiB"]
        let i = 0, v = n
        while (v >= 1024 && i < u.length - 1) { v /= 1024; i++ }
        return (i === 0 ? v : v.toFixed(v < 10 ? 1 : 0)) + " " + u[i]
    }
    function ago(t) {
        if (!t) return "nunca"
        const m = Math.round((Date.now() / 1000 - t) / 60)
        return m < 1 ? "hace un momento" : m < 60 ? "hace " + m + " min" : m < 1440 ? "hace " + Math.round(m / 60) + " h" : Qt.formatDateTime(new Date(t * 1000), "d MMM, HH:mm")
    }
    readonly property var sourceNames: ({repo: "Repositorios", flatpak: "Flatpak", aur: "AUR", firmware: "Firmware"})
    readonly property var categoryNames: ({system: "Sistema base", desktop: "Escritorio", libraries: "Bibliotecas", lib32: "32 bits", apps: "Aplicaciones",
        flatpak: "Flatpak", aur: "AUR", firmware: "Firmware"})
    function badge(u) {
        if (u.source === "repo") return u.official ? "Oficial · " + u.repo : "Adicional · " + u.repo
        if (u.source === "flatpak") return "Flatpak · " + u.origin + (u.installation === "user" ? " (usuario)" : "")
        return u.source === "aur" ? "AUR (comunidad)" : "Firmware · " + u.repo
    }

    component T: Text { width: parent ? parent.width : 100; color: panel.textColor; font.pixelSize: 12; wrapMode: Text.Wrap; textFormat: Text.PlainText }
    component L: Text { color: panel.textColor; font.pixelSize: 12; wrapMode: Text.Wrap; textFormat: Text.PlainText }
    component Btn: RoryButton { theme: panel.theme; textSize: 11 }
    component Box: Rectangle {
        default property alias body: inner.data
        width: parent ? parent.width : 100
        implicitHeight: inner.implicitHeight + 20
        radius: 9; color: panel.rowFill; border.color: panel.border
        Column { id: inner; x: 10; y: 10; width: parent.width - 20; spacing: 6 }
    }

    // ------------------------------------------------------------ estado
    Item {
        id: header
        width: parent.width
        implicitHeight: actions.implicitHeight
        z: 1
        readonly property Flickable viewport: {
            for (let item = panel.parent; item; item = item.parent)
                if (item instanceof Flickable) return item
            return null
        }
        readonly property real topOffset: {
            let offset = 0
            for (let item = panel; item && item !== viewport?.contentItem; item = item.parent)
                offset += item.y
            return offset
        }
        function reveal() {
            if (viewport && viewport.contentY > topOffset) viewport.contentY = topOffset
        }
        Rectangle {
            width: parent.width
            height: parent.height
            y: header.viewport ? Math.max(0, Math.min(header.viewport.contentY - header.topOffset, panel.height - height)) : 0
            color: y > 0 ? panel.rowFill : "transparent"
            MouseArea { anchors.fill: parent; enabled: parent.y > 0 }
            RowLayout {
                id: actions
                width: parent.width; spacing: 10
                UpdateIcon { status: panel.s ? panel.s.status : "unknown"; count: panel.s ? panel.s.count : 0; size: 30; ink: panel.accent; badgeColor: panel.accent; Layout.alignment: Qt.AlignVCenter }
                Column {
                    Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 2
                    T { objectName: "updateStatusLabel"; text: panel.s ? panel.s.statusLabel : "Servicio no disponible"; color: panel.strong; font.pixelSize: 16 }
                    T { text: (panel.st && panel.st.distro ? panel.st.distro.name + " · " : "") + "Última comprobación: " + panel.ago(panel.st ? panel.st.checkedAt : 0)
                            + (panel.st && panel.st.totalSize ? " · " + panel.bytes(panel.st.totalSize) + " por descargar" : ""); color: panel.muted; font.pixelSize: 11 }
                }
                Btn { objectName: "updateCheckButton"; text: panel.s && panel.s.checking ? "Comprobando…" : "Comprobar"; enabled: !!panel.s && !panel.s.checking && !panel.s.txRunning; onClicked: panel.s.check() }
                Btn { objectName: "updateStart"; text: "Actualizar"; selected: true
                    enabled: !!panel.s && panel.s.fresh && panel.s.selectedCount > 0 && !panel.s.txRunning && !panel.s.privilegedRunning && !!panel.probe && panel.probe.service.installed && !panel.probe.lock.locked
                    onClicked: { header.reveal(); panel.chosenMode = panel.s.authMode; panel.skipSnapshot = false; panel.confirming = true } }
            }
        }
    }
    T { visible: !!panel.s && panel.s.lastError !== ""; text: panel.s ? panel.s.lastError : ""; color: panel.danger }
    T { visible: !!panel.s && panel.s.notice !== ""; text: panel.s ? panel.s.notice : ""; color: panel.ok }
    Repeater {
        model: panel.st && panel.st.errors ? panel.st.errors : []
        T { required property var modelData; text: "⚠ " + modelData.message; color: panel.danger; font.pixelSize: 11 }
    }

    // ------------------------------------------------------------ avisos
    Box {
        objectName: "updateServiceMissing"
        visible: !!panel.probe && !panel.probe.service.installed
        T { text: "Para instalar actualizaciones hace falta el servicio de actualizaciones de Rory (una sola vez)."; color: panel.strong }
        T { text: "Es un programa pequeño con dueño root que solo sabe hacer una actualización completa del sistema, actualizar Flatpak, descargar paquetes y crear una instantánea. No admite órdenes libres. Comprobar actualizaciones no lo necesita."; color: panel.muted; font.pixelSize: 11 }
        Btn { objectName: "updateInstallService"; text: "Instalar el servicio…"; enabled: !!panel.s && !panel.s.privilegedRunning; onClicked: panel.s.installService() }
    }
    Box {
        visible: !!panel.probe && panel.probe.lock.locked
        T { text: panel.probe && panel.probe.lock.locked ? (panel.probe.lock.stale
                ? "Hay un bloqueo de pacman (/var/lib/pacman/db.lck) pero ningún gestor de paquetes en marcha. Puede ser de una actualización interrumpida: compruébalo y quítalo a mano. Rory nunca lo borra por su cuenta."
                : "Otro gestor de paquetes está trabajando (" + panel.probe.lock.by.join(", ") + "). Espera a que termine.") : ""; color: panel.danger }
    }
    Box {
        visible: !!panel.probe && !panel.probe.distro.supported
        T { text: "Distribución no compatible para los repositorios (" + (panel.probe ? panel.probe.distro.name : "") + "). Flatpak sigue disponible."; color: panel.danger }
    }

    // ------------------------------------------------------------ autenticación (en el propio panel)
    property bool confirming: false
    property string chosenMode: s ? s.authMode : "ask"
    property bool skipSnapshot: false
    Box {
        objectName: "updateConfirmBox"
        visible: panel.confirming && !!panel.s && !panel.s.authActive && !panel.s.privilegedRunning && !panel.s.txRunning
        T { text: "Actualizar " + panel.s.selectedCount + (panel.s.selectedCount === 1 ? " elemento" : " elementos") + " (" + panel.bytes(panel.s.selectedSize) + ")"; color: panel.strong; font.pixelSize: 14 }
        T { visible: panel.s.systemSelected && panel.s.repoItems.length > 0; text: "Se hará una actualización completa del sistema (pacman -Syu), como recomienda " + (panel.probe ? panel.probe.distro.name : "tu distribución") + "."; color: panel.muted; font.pixelSize: 11 }
        T { text: "Autorización"; color: panel.strong }
        Repeater {
            model: [{id: "ask", name: "Pedir la contraseña siempre"}, {id: "keep", name: "Recordar la autorización unos minutos (lo decide Polkit, unos 5)"},
                    {id: "auto", name: "Autorizar futuras actualizaciones sin contraseña (solo el servicio de actualizaciones; se puede revocar)"}]
            RowLayout {
                id: modeRow
                required property var modelData
                width: parent.width; spacing: 6
                RadioButton { objectName: "updateMode_" + modeRow.modelData.id; checked: panel.chosenMode === modeRow.modelData.id; onClicked: panel.chosenMode = modeRow.modelData.id }
                L { Layout.fillWidth: true; text: modeRow.modelData.name; font.pixelSize: 11
                    MouseArea { anchors.fill: parent; onClicked: panel.chosenMode = modeRow.modelData.id } }
            }
        }
        T { visible: panel.chosenMode !== "auto" && panel.s.autoAuthorized; text: "Al continuar se revocará el permiso permanente y se retirarán las autorizaciones temporales de Rory."; color: panel.muted }
        T { visible: !!panel.s.settings && panel.s.settings.rules.snapshot; text: "La instantánea de raíz puede excluir /home y Flatpak de usuario."; color: panel.muted }
        T { visible: panel.chosenMode === "auto" && !panel.s.autoAuthorized; text: "Se pedirá la contraseña una vez para instalar esta autorización. Desde entonces, la actualización (y solo ella) no pedirá contraseña, tampoco a las automatizaciones."; color: panel.muted; font.pixelSize: 11 }
        T { visible: !!panel.s.settings && panel.s.settings.rules.snapshot && !!panel.probe && !panel.probe.snapshots.configured
            text: "Activaste «crear una instantánea antes de actualizar», pero " + (panel.probe ? panel.probe.snapshots.detail : ""); color: panel.danger; font.pixelSize: 11 }
        RowLayout {
            visible: !!panel.s.settings && panel.s.settings.rules.snapshot && !!panel.probe && !panel.probe.snapshots.configured
            CheckBox { id: skipBox; objectName: "updateSkipSnapshot"; checked: panel.skipSnapshot; onToggled: panel.skipSnapshot = checked }
            L { text: "Actualizar esta vez sin instantánea"; font.pixelSize: 11; MouseArea { anchors.fill: parent; onClicked: panel.skipSnapshot = !panel.skipSnapshot } }
        }
        RowLayout {
            spacing: 6
            Btn { objectName: "updateConfirmStart"; text: "Continuar"; selected: true
                enabled: panel.s.fresh && !(panel.s.settings && panel.s.settings.rules.snapshot && panel.probe && !panel.probe.snapshots.configured && !panel.skipSnapshot)
                onClicked: { panel.confirming = false; panel.s.startUpdate(panel.chosenMode, panel.skipSnapshot) } }
            Btn { text: "Cancelar"; onClicked: panel.confirming = false }
        }
    }
    Box {
        objectName: "updateAuthBox"
        visible: panel.showAuthPrompt && !!panel.s && (panel.s.authActive || (panel.s.privilegedRunning && !panel.s.agentRegistered && !panel.s.testMode))
        T { text: "🔒 " + (panel.s && panel.s.flow ? panel.s.flow.message : "Confirma en el agente de Polkit del escritorio…"); color: panel.strong }
        T { visible: !!panel.s && !!panel.s.flow && panel.s.flow.actionId !== ""; text: "Acción: " + (panel.s && panel.s.flow ? panel.s.flow.actionId : ""); color: panel.muted; font.pixelSize: 10 }
        TextField {
            id: password
            objectName: "updatePassword"
            width: parent.width
            visible: !!panel.s && !panel.s.nativeDialogActive && !!panel.s.flow && panel.s.flow.isResponseRequired
            placeholderText: panel.s && panel.s.flow ? (panel.s.flow.inputPrompt || "Contraseña") : "Contraseña"
            placeholderTextColor: panel.muted
            echoMode: panel.s && panel.s.flow && panel.s.flow.responseVisible ? TextInput.Normal : TextInput.Password
            color: panel.strong
            background: Rectangle { radius: 7; color: "#120c10"; border.color: password.activeFocus ? panel.accent : panel.border }
            onAccepted: authorize.clicked()
            onVisibleChanged: { text = ""; if (visible) forceActiveFocus() }
        }
        T { visible: !!panel.s && !!panel.s.flow && panel.s.flow.supplementaryMessage !== ""; text: panel.s && panel.s.flow ? panel.s.flow.supplementaryMessage : ""
            color: panel.s && panel.s.flow && panel.s.flow.supplementaryIsError ? panel.danger : panel.muted; font.pixelSize: 11 }
        RowLayout {
            spacing: 6
            Btn { id: authorize; objectName: "updateAuthorize"; text: "Autorizar"; selected: true; enabled: password.text.length > 0
                onClicked: { const v = password.text; password.text = ""; panel.s.submitPassword(v) } }
            Btn { objectName: "updateAuthCancel"; text: "Cancelar"; onClicked: { password.text = ""; panel.s.cancelAuth() } }
        }
        T { text: "Rory no guarda tu contraseña."; color: panel.muted; font.pixelSize: 10 }
    }
    Box {
        objectName: "updateNativeAuthFallback"
        visible: panel.showAuthPrompt && !!panel.s && panel.s.nativeFallbackAvailable
        T { text: "El formulario integrado de Polkit no llegó a mostrar la solicitud."; color: panel.strong }
        T { text: panel.s ? panel.s.authError : ""; color: panel.muted }
        Btn { objectName: "updateUseNativePolkit"; text: "Usar diálogo nativo de Polkit"; selected: true; onClicked: panel.s.installServiceNative() }
    }
    T { visible: !!panel.s && panel.s.authError !== ""; text: panel.s ? panel.s.authError : ""; color: panel.danger; objectName: "updateAuthError" }

    // ------------------------------------------------------------ progreso
    property bool resultDismissed: false
    onTxChanged: if (s && s.txRunning) resultDismissed = false
    property bool logOpen: false
    onLogOpenChanged: if (s) s.logWanted += logOpen ? 1 : -1
    Component.onDestruction: if (logOpen && s) s.logWanted -= 1
    Box {
        objectName: "updateProgressBox"
        visible: !!panel.tx && (panel.s.txRunning || !panel.resultDismissed) && !!panel.tx.id
        RowLayout {
            width: parent.width
            L { Layout.fillWidth: true; objectName: "updatePhase"
                text: !panel.tx ? "" : panel.s.txRunning ? (panel.tx.phaseLabel || "En curso") : panel.tx.state === "done" ? "✓ Actualización terminada" : panel.tx.state === "cancelled" ? "Actualización cancelada" : panel.s.txStale ? "✗ La actualización se interrumpió" : "✗ La actualización no terminó"
                color: panel.tx && panel.tx.state === "failed" ? panel.danger : panel.strong; font.pixelSize: 14 }
            L { visible: !!panel.tx && panel.s.txRunning && panel.tx.percent !== null && panel.tx.percent !== undefined; text: panel.tx ? Math.round(panel.tx.percent) + " %" : ""; color: panel.strong }
        }
        ProgressBar {
            id: bar
            objectName: "updateProgressBar"
            width: parent.width
            visible: !!panel.tx && panel.s.txRunning
            indeterminate: !panel.tx || panel.tx.percent === null || panel.tx.percent === undefined
            from: 0; to: 100; value: panel.tx && panel.tx.percent ? panel.tx.percent : 0
            background: Rectangle { implicitHeight: 6; radius: 3; color: "#33222a" }
            contentItem: Item {
                id: track
                implicitHeight: 6
                Rectangle { visible: !bar.indeterminate; width: track.width * bar.visualPosition; height: track.height; radius: 3; color: panel.accent }
                Rectangle { id: runner; visible: bar.indeterminate; width: track.width * .3; height: track.height; radius: 3; color: panel.accent
                    SequentialAnimation on x { running: runner.visible; loops: Animation.Infinite
                        NumberAnimation { from: 0; to: track.width * .7; duration: 900; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 0; duration: 900; easing.type: Easing.InOutSine } } }
            }
        }
        T { visible: !!panel.tx && panel.s.txRunning && !!(panel.tx.bytesTotal || panel.tx.packagesTotal)
            text: !panel.tx ? "" : [panel.tx.phase === "download" && panel.tx.bytesTotal ? "Estimación: " + panel.bytes(panel.tx.bytesDone || 0) + " de " + panel.bytes(panel.tx.bytesTotal) : "",
                panel.tx.phase === "download" && panel.tx.speed ? panel.bytes(panel.tx.speed) + "/s" : "",
                panel.tx.packagesTotal ? (panel.tx.phase === "install" ? "quedan " + Math.max(0, panel.tx.packagesTotal - (panel.tx.packagesDone || 0)) + " de " + panel.tx.packagesTotal + " paquetes" : panel.tx.packagesTotal + " paquetes") : ""].filter(x => x).join(" · ")
            color: panel.muted; font.pixelSize: 11 }
        T { visible: !!panel.tx && panel.s.txRunning && !!panel.tx.current; text: panel.tx ? panel.tx.current || "" : ""; color: panel.muted; font.pixelSize: 10; elide: Text.ElideMiddle; wrapMode: Text.NoWrap }
        T { visible: !!panel.tx && !panel.s.txRunning && !!panel.tx.error; text: panel.tx ? panel.tx.error || "" : ""; color: panel.danger; objectName: "updateTxError" }
        T { visible: !!panel.s && (panel.s.txStale || panel.s.transactionUnconfirmed); objectName: "updateTxStale"; color: panel.danger
            text: "El proceso de la actualización dejó de responder (corte de energía, cierre forzado…). Comprueba el sistema con «pacman -Qkk» o desde una terminal antes de volver a actualizar; si queda /var/lib/pacman/db.lck sin ningún gestor en marcha, quítalo a mano." }
        T { visible: !!panel.s && panel.s.rebootRecommended; text: "Se actualizaron componentes del sistema (núcleo, controladores o bibliotecas base): se recomienda reiniciar cuando te venga bien."; color: panel.strong; objectName: "updateRebootHint" }
        T { visible: !!panel.tx && panel.s.txRunning && panel.tx.phase !== "download" && panel.tx.phase !== "sync"
            text: "Puedes cerrar este panel: la actualización sigue. No apagues el equipo (Rory lo impide mientras dura)."; color: panel.muted; font.pixelSize: 10 }
        RowLayout {
            spacing: 6
            Btn { objectName: "updateCancelTx"; visible: !!panel.tx && panel.s.txRunning; enabled: !!panel.tx && !!panel.tx.cancellable && !panel.s.privilegedRunning
                text: panel.tx && panel.tx.cancellable ? "Cancelar" : "No se puede cancelar ahora"
                onClicked: panel.s.cancelTransaction() }
            Btn { text: panel.logOpen ? "Ocultar el registro" : "Ver el registro"; objectName: "updateLogToggle"; onClicked: panel.logOpen = !panel.logOpen }
            Btn { visible: !!panel.tx && !panel.s.txRunning; text: "Cerrar"; onClicked: panel.resultDismissed = true }
            Btn { visible: !!panel.s && panel.s.rebootRecommended && !panel.confirmReboot; text: "Reiniciar…"; onClicked: panel.confirmReboot = true }
        }
        RowLayout {
            visible: panel.confirmReboot; spacing: 6
            L { Layout.fillWidth: true; text: "¿Reiniciar ahora? Guarda antes tu trabajo."; color: panel.strong }
            Btn { text: "Reiniciar"; onClicked: { panel.confirmReboot = false; Quickshell.execDetached(["systemctl", "reboot"]) } }
            Btn { text: "Todavía no"; onClicked: panel.confirmReboot = false }
        }
        Rectangle {
            visible: panel.logOpen
            width: parent.width; height: 180; radius: 6; color: "#0d090b"; border.color: panel.border
            ScrollView {
                id: logScroll
                anchors.fill: parent; anchors.margins: 6; clip: true
                TextArea {
                    objectName: "updateLog"
                    readOnly: true; wrapMode: TextEdit.WrapAnywhere; font.family: "monospace"; font.pixelSize: 10; color: "#d9c4ca"
                    text: panel.s ? panel.s.logText || "(sin registro)" : ""
                    background: null
                    onTextChanged: cursorPosition = length
                }
            }
        }
    }
    property bool confirmReboot: false

    // ------------------------------------------------------------ lista
    property string query: ""
    property string sourceFilter: "all"
    property string categoryFilter: "all"
    property string expanded: ""
    property var details: ({})
    property int shown: wide ? 400 : 60
    readonly property var allItems: s ? s.updates : []
    readonly property var sources: ["all"].concat(["repo", "flatpak", "aur", "firmware"].filter(x => allItems.some(u => u.source === x)))
    readonly property var categories: ["all"].concat(["system", "desktop", "libraries", "lib32", "apps"].filter(c => allItems.some(u => u.category === c && (sourceFilter === "all" || u.source === sourceFilter))))
    readonly property var filtered: {
        const q = query.trim().toLowerCase()
        return allItems.filter(u => (sourceFilter === "all" || u.source === sourceFilter) && (categoryFilter === "all" || u.category === categoryFilter)
            && (!q || (u.name + " " + (u.description || "") + " " + (u.displayName || "")).toLowerCase().indexOf(q) >= 0))
    }
    Column {
        width: parent.width; spacing: 6
        visible: panel.allItems.length > 0
        TextField {
            id: search
            objectName: "updateSearch"
            width: parent.width
            placeholderText: "Buscar paquetes…"
            placeholderTextColor: panel.muted
            color: panel.strong
            background: Rectangle { radius: 7; color: "#120c10"; border.color: search.activeFocus ? panel.accent : panel.border }
            onTextChanged: panel.query = text
        }
        Flow {
            width: parent.width; spacing: 4
            Repeater {
                model: panel.sources
                Btn { required property string modelData; objectName: "updateSource_" + modelData; text: modelData === "all" ? "Todo" : panel.sourceNames[modelData]
                    selected: panel.sourceFilter === modelData; onClicked: { panel.sourceFilter = modelData; panel.categoryFilter = "all" } }
            }
        }
        Flow {
            width: parent.width; spacing: 4
            visible: panel.categories.length > 2
            Repeater {
                model: panel.categories
                Btn { required property string modelData; text: modelData === "all" ? "Todas las categorías" : panel.categoryNames[modelData]; textSize: 10
                    selected: panel.categoryFilter === modelData; onClicked: panel.categoryFilter = modelData }
            }
        }
        RowLayout {
            width: parent.width
            CheckBox { id: selectAllBox; objectName: "updateSelectAll"; checked: panel.s.selectedCount === panel.s.count && panel.s.count > 0
                onToggled: panel.s.selectAll(checked) }
            L { text: "Seleccionar todo"; font.pixelSize: 11; MouseArea { anchors.fill: parent; onClicked: panel.s.selectAll(!selectAllBox.checked) } }
            Item { Layout.fillWidth: true }
            L { text: panel.filtered.length + " de " + panel.allItems.length; color: panel.muted; font.pixelSize: 10 }
        }
        Box {
            visible: panel.s.repoItems.length > 0 && (panel.sourceFilter === "all" || panel.sourceFilter === "repo")
            RowLayout {
                width: parent.width
                CheckBox { objectName: "updateSystemSelected"; checked: panel.s.systemSelected; onToggled: panel.s.systemSelected = checked }
                L { Layout.fillWidth: true; text: "Actualización del sistema: " + panel.s.repoItems.length + " paquetes de los repositorios"; color: panel.strong }
            }
            T { text: "En " + (panel.probe ? panel.probe.distro.name : "Arch y derivadas") + " los paquetes de los repositorios se actualizan todos juntos: instalar solo algunos (actualización parcial) puede romper el sistema, así que no se permite. Flatpak sí se elige una a una."; color: panel.muted; font.pixelSize: 10 }
        }
        Repeater {
            model: panel.filtered.slice(0, panel.shown)
            Rectangle {
                id: row
                required property var modelData
                readonly property var u: modelData
                readonly property bool open: panel.expanded === u.id
                width: parent.width
                implicitHeight: rowCol.implicitHeight + 12
                radius: 8; color: panel.rowFill; border.color: open ? panel.accent : "transparent"
                Column {
                    id: rowCol
                    x: 6; y: 6; width: parent.width - 12; spacing: 4
                    RowLayout {
                        width: parent.width; spacing: 4
                        CheckBox {
                            objectName: "updateSelect_" + row.u.id
                            enabled: row.u.installable && row.u.source === "flatpak"
                            checked: row.u.source === "repo" ? panel.s.systemSelected && row.u.installable : row.u.source === "flatpak" ? panel.s.flatpakSelected(row.u.id) : false
                            onToggled: if (row.u.source === "flatpak") panel.s.setFlatpakSelected(row.u.id, checked)
                            ToolTip.visible: hovered && !enabled; ToolTip.delay: 300
                            ToolTip.text: row.u.source === "repo" ? "Los paquetes de los repositorios van juntos (sin actualizaciones parciales)" : "No se instala desde aquí: consulta la información"
                        }
                        Column {
                            Layout.fillWidth: true; spacing: 1
                            T { text: (row.u.displayName && row.u.displayName !== row.u.name ? row.u.displayName + " · " : "") + row.u.name + (row.u.ignored ? "  (ignorado en pacman.conf)" : "") + (row.u.reboot ? "  ⟳" : "")
                                color: panel.strong; font.pixelSize: 12; elide: Text.ElideRight; wrapMode: Text.NoWrap }
                            T { text: (row.u.from || "?") + "  →  " + row.u.to + "   ·   " + panel.bytes(row.u.size) + "   ·   " + panel.badge(row.u); color: panel.muted; font.pixelSize: 10; elide: Text.ElideRight; wrapMode: Text.NoWrap }
                        }
                        RoryButton { theme: panel.theme; objectName: "updateInfo_" + row.u.id; text: "ⓘ"; flat: true; hint: "Información"; selected: row.open
                            onClicked: { panel.expanded = row.open ? "" : row.u.id; if (!row.open || panel.details[row.u.id]) return
                                panel.s.info(row.u.id, false, out => { const d = Object.assign({}, panel.details); d[row.u.id] = out || {error: "No disponible"}; panel.details = d }) } }
                    }
                    Column {
                        visible: row.open
                        width: parent.width; spacing: 3
                        readonly property var d: panel.details[row.u.id] || null
                        T { text: row.u.description || "Sin descripción."; font.pixelSize: 11 }
                        T { visible: !parent.d; text: "Cargando información…"; color: panel.muted; font.pixelSize: 10 }
                        T { visible: !!parent.d && !!parent.d.error; text: parent.d ? parent.d.error || "" : ""; color: panel.danger; font.pixelSize: 10 }
                        T { visible: !!parent.d && !!parent.d.depends; text: "Dependencias: " + (parent.d ? parent.d.depends : ""); color: panel.muted; font.pixelSize: 10 }
                        T { text: "Origen: " + panel.badge(row.u) + (row.u.source === "repo" && !row.u.official ? " — repositorio añadido a pacman.conf, no oficial de la distribución" : ""); color: panel.muted; font.pixelSize: 10 }
                        T { visible: !!parent.d && !!parent.d.packager; text: "Empaquetado por " + (parent.d ? parent.d.packager : "") + (parent.d && parent.d.buildDate ? " · " + parent.d.buildDate : ""); color: panel.muted; font.pixelSize: 10 }
                        T { visible: !!parent.d && !!parent.d.commitSubject; text: "Último cambio publicado: " + (parent.d ? parent.d.commitSubject : ""); color: panel.muted; font.pixelSize: 10 }
                        // Nunca se inventan notas de versión.
                        T { text: parent.d && parent.d.notesAvailable ? parent.d.notes : "Cambios de versión: esta fuente no publica notas para esta actualización. Consulta los enlaces oficiales."; color: panel.muted; font.pixelSize: 10 }
                        T { visible: row.u.source === "aur"; text: "Los paquetes del AUR los mantiene la comunidad y se compilan en tu equipo: Rory no los instala automáticamente. Revisa el PKGBUILD y actualízalos con tu herramienta del AUR."; color: panel.danger; font.pixelSize: 10 }
                        T { visible: row.u.source === "firmware"; text: "El firmware se instala con fwupd (por ejemplo, desde Discover o «fwupdmgr update»); Rory solo lo muestra."; color: panel.muted; font.pixelSize: 10 }
                        Repeater {
                            model: parent.d && parent.d.links ? parent.d.links : []
                            T { required property var modelData; textFormat: Text.PlainText; text: "↗ " + modelData.label + " · " + modelData.url; color: panel.accent; font.pixelSize: 10; font.underline: true
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (/^https?:\/\//i.test(parent.modelData.url)) Qt.openUrlExternally(parent.modelData.url) } }
                        }
                        // Seguridad: consulta bajo demanda al rastreador de Arch Linux (nunca se supone nada).
                        Btn { visible: row.u.source === "repo" && !!parent.d && !parent.d.security; text: "Consultar correcciones de seguridad"
                            onClicked: panel.s.info(row.u.id, true, out => { const d = Object.assign({}, panel.details); d[row.u.id] = out || d[row.u.id]; panel.details = d }) }
                        T { visible: !!parent.d && !!parent.d.security; color: panel.muted; font.pixelSize: 10
                            text: !parent.d || !parent.d.security ? "" : parent.d.security.fixes && parent.d.security.fixes.length
                                ? "Seguridad: corrige " + parent.d.security.fixes.map(f => f.name + " (" + (f.severity || "?") + ", " + (f.issues || []).join(", ") + ")").join("; ")
                                : parent.d.security.message }
                    }
                }
            }
        }
        Btn { visible: panel.filtered.length > panel.shown; text: "Mostrar " + Math.min(100, panel.filtered.length - panel.shown) + " más"; onClicked: panel.shown += 100 }
    }
    T { visible: !!panel.s && panel.s.status === "updated"; text: "No hay actualizaciones pendientes."; color: panel.ok; objectName: "updateNothing" }

    // ------------------------------------------------------------ acciones
    RowLayout {
        width: parent.width; spacing: 6
        Btn { objectName: "updateDownload"; text: "Solo descargar"; visible: !!panel.s && panel.s.repoItems.length > 0
            enabled: !!panel.s && panel.s.fresh && !panel.s.txRunning && !panel.s.privilegedRunning && !!panel.probe && panel.probe.service.installed && !panel.probe.lock.locked
            onClicked: panel.s.downloadOnly() }
        Item { Layout.fillWidth: true }
        Btn { visible: !panel.wide; text: "Ajustes"; onClicked: panel.openSettings() }
    }
    RowLayout {
        width: parent.width; spacing: 4
        visible: !!panel.s && !!panel.s.settings
        L { text: "Posponer las automáticas:"; color: panel.muted; font.pixelSize: 10 }
        Repeater {
            model: [{h: 1, n: "1 h"}, {h: 4, n: "4 h"}, {h: 24, n: "1 día"}, {h: 168, n: "1 semana"}]
            Btn { required property var modelData; text: modelData.n; textSize: 10; onClicked: panel.s.postpone(modelData.h) }
        }
        L { Layout.fillWidth: true; visible: !!panel.s && !!panel.s.settings && panel.s.settings.postponeUntil > Date.now() / 1000
            text: panel.s && panel.s.settings ? "hasta " + Qt.formatDateTime(new Date(panel.s.settings.postponeUntil * 1000), "d MMM HH:mm") : ""; color: panel.muted; font.pixelSize: 10 }
        Btn { visible: !!panel.s && !!panel.s.settings && panel.s.settings.postponeUntil > Date.now() / 1000; text: "Quitar"; textSize: 10; onClicked: panel.s.postpone(0) }
    }
    T { visible: !!panel.s && !!panel.s.settings && !!panel.s.settings.paused; text: "Automatizaciones en pausa (su configuración se conserva)."; color: panel.muted; font.pixelSize: 10 }
}
