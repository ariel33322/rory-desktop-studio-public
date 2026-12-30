pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// Studio › Actualizaciones (Rory Update Center). Preferencias OPERATIVAS: se guardan
// en ~/.config/rory-update/settings.json, aparte de los perfiles y fondos de Studio
// (cambiar de perfil o de fondo nunca toca permisos, reglas ni programaciones).
// El aspecto del icono y del módulo se personaliza en Barras (Rory Bar Studio) y
// en Menús (Rory Menu Studio), como cualquier otro módulo.
ColumnLayout {
    id: page
    objectName: "updatesEditor"
    required property var studio
    readonly property var svc: studio ? studio.updates : null
    readonly property var cfg: svc && svc.settings ? svc.settings : null
    readonly property var probe: svc ? svc.probeData : null
    readonly property var ui: S.of(palette)
    spacing: 12
    function set(path, value) { if (svc) svc.set(path, value) }
    function when(t) { return t ? Qt.formatDateTime(new Date(t * 1000), "d MMM yyyy, HH:mm") : "—" }
    readonly property QtObject sliderHost: QtObject {     // los deslizadores de Studio piden un controlador
        property bool restoring: false
        function beginTransaction() {}
        function endTransaction() {}
    }
    component Toggle: StudioToggle { Layout.fillWidth: true }
    component Hint: Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: page.ui.muted; font.pixelSize: S.type.caption }
    component Number: VisualizerSlider {
        id: num
        property string path: ""
        Layout.fillWidth: true
        controller: page.sliderHost
        explanation: ""
        onValueEdited: v => { pendingValue = Math.round(v); commit.restart() }
        property int pendingValue: 0
        Timer { id: commit; interval: 450; onTriggered: page.set(num.path, num.pendingValue) }
    }

    Label { Layout.fillWidth: true; visible: !page.svc; text: "Rory Update Center no está disponible en esta sesión."; color: page.ui.danger }
    Label { Layout.fillWidth: true; visible: !!page.svc && page.svc.lastError !== ""; text: page.svc ? page.svc.lastError : ""; color: page.ui.danger; wrapMode: Text.WordWrap }

    // ------------------------------------------------------------ actualizaciones
    StudioSection {
        objectName: "updatesList"
        title: "Actualizaciones"
        summary: page.svc ? page.svc.statusLabel : ""
        symbol: "download"
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: list.implicitHeight + 28
            radius: 12; color: "#f30e0c10"; border.color: "#a91836"
            UpdateCenterPanel {
                id: list
                x: 14; y: 14; width: parent.width - 28
                service: page.svc
                wide: true
                showAuthPrompt: false
                onOpenSettings: {}
            }
        }
    }

    // ------------------------------------------------------------ servicio y autorización
    StudioSection {
        objectName: "updatesService"
        title: "Servicio y autorización"
        summary: !page.probe ? "" : page.probe.service.uncertain ? "Autorización sin confirmar" : !page.probe.service.installed ? "Servicio sin instalar" : page.svc.autoAuthorized ? "Sin contraseña (autorizado)" : page.cfg && page.cfg.auth.mode === "keep" ? "Recordar unos minutos" : "Pedir siempre"
        symbol: "lock"
        Hint { text: "Las actualizaciones las instala un servicio privilegiado mínimo (con dueño root) que solo acepta un vocabulario cerrado: actualización completa del sistema, Flatpak, descargar, instantánea, cancelar antes de instalar y limpiar el historial. No admite órdenes, rutas ni scripts. La contraseña se pide aquí mismo, a través de Polkit; Rory nunca la guarda." }
        StudioNotice {
            Layout.fillWidth: true
            visible: !!page.probe && !page.probe.service.installed
            symbol: "info"
            title: "Servicio sin instalar"
            text: "Requiere rory-update-bootstrap firmado. Polkit autoriza copiar el servicio y su política. No cambia repositorios."
            StudioButton { objectName: "updatesInstallService"; text: "Instalar el servicio"; kind: "primary"; enabled: !page.svc.privilegedRunning; onClicked: page.svc.installService() }
        }
        StudioNotice {
            objectName: "updatesAuthPrompt"
            Layout.fillWidth: true
            visible: !!page.svc && (page.svc.authActive || (page.svc.privilegedRunning && !page.svc.agentRegistered && !page.svc.testMode))
            symbol: "lock"
            title: page.svc && page.svc.nativeDialogActive ? "Autenticación nativa de Polkit" : page.svc && page.svc.authActive ? "Autorizar en Polkit" : "Esperando al agente de Polkit…"
            text: page.svc && page.svc.nativeDialogActive ? "Completa o cancela el diálogo nativo de Polkit." : page.svc && page.svc.flow ? page.svc.flow.message : "La solicitud está activa. No cierres Rory Desktop Studio hasta responder o cancelar."
            TextField {
                id: updatesPassword
                objectName: "updatesPassword"
                width: parent.width
                visible: !!page.svc && !page.svc.nativeDialogActive && !!page.svc.flow && page.svc.flow.isResponseRequired
                placeholderText: "Contraseña"
                echoMode: TextInput.Password
                onAccepted: updatesAuthorize.clicked()
                onVisibleChanged: { text = ""; if (visible) forceActiveFocus() }
            }
            RowLayout {
                width: parent.width
                visible: !!page.svc && page.svc.authActive
                StudioButton {
                    id: updatesAuthorize
                    objectName: "updatesAuthorize"
                    text: "Autorizar"
                    kind: "primary"
                    enabled: updatesPassword.text.length > 0
                    onClicked: { const value = updatesPassword.text; updatesPassword.text = ""; page.svc.submitPassword(value) }
                }
                StudioButton {
                    objectName: "updatesAuthCancel"
                    text: "Cancelar"
                    kind: "ghost"
                    onClicked: { updatesPassword.text = ""; page.svc.cancelAuth() }
                }
            }
            Hint { text: "Rory no guarda la contraseña." }
        }
        StudioNotice {
            objectName: "updatesNativeFallback"
            Layout.fillWidth: true
            visible: !!page.svc && page.svc.nativeFallbackAvailable
            symbol: "lock"
            title: "El formulario integrado no pudo autorizar"
            text: page.svc ? page.svc.authError : ""
            StudioButton {
                objectName: "updatesUseNativePolkit"
                text: "Usar diálogo nativo de Polkit"
                kind: "primary"
                onClicked: page.svc.installServiceNative()
            }
        }
        Label { Layout.fillWidth: true; text: "Cuando pulses «Actualizar»:"; color: page.ui.text; visible: !!page.probe && page.probe.service.installed }
        Repeater {
            model: !!page.probe && page.probe.service.installed ? [
                {id: "ask", name: "Pedir la contraseña siempre", hint: "La opción más estricta (predeterminada)."},
                {id: "keep", name: "Recordar la autorización temporalmente", hint: "Polkit recuerda la autorización unos minutos (unos 5; lo decide Polkit). Se retira con «Revocar autorizaciones temporales»."},
                {id: "auto", name: "Autorizar futuras actualizaciones sin contraseña", hint: "Permite a cualquier proceso de tu cuenta en una sesión local activa iniciar descargas, actualizaciones e instantáneas sin contraseña. Es necesaria para instalar o descargar automáticamente. No concede ningún otro permiso de administrador."}] : []
            RowLayout {
                id: mode
                required property var modelData
                Layout.fillWidth: true
                RadioButton { objectName: "updatesAuth_" + mode.modelData.id; checked: page.svc.authMode === mode.modelData.id; enabled: !page.svc.privilegedRunning
                    onClicked: page.svc.setAuthMode(mode.modelData.id) }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 0
                    Label { Layout.fillWidth: true; text: mode.modelData.name; color: page.ui.text; wrapMode: Text.WordWrap }
                    Hint { text: mode.modelData.hint }
                }
            }
        }
        Label { Layout.fillWidth: true; objectName: "updatesAuthError"; visible: !!page.svc && page.svc.authError !== ""; text: page.svc ? page.svc.authError : ""; color: page.ui.danger; wrapMode: Text.WordWrap }
        Flow {
            Layout.fillWidth: true; spacing: 6
            visible: !!page.probe && page.probe.service.installed
            StudioButton { objectName: "updatesRevokeAuto"; text: "Revocar «sin contraseña»"; enabled: (page.svc.autoAuthorized || (!!page.probe && page.probe.service.uncertain)) && !page.svc.privilegedRunning; onClicked: page.svc.setAuthMode("ask") }
            StudioButton { objectName: "updatesRevokeTemp"; text: "Revocar autorizaciones temporales"; onClicked: page.svc.revokeTemporary() }
            StudioButton { objectName: "updatesUninstall"; text: "Desinstalar el servicio…"; kind: "danger"; onClicked: page.confirmUninstall = true }
        }
        Hint { visible: !!page.svc && page.svc.notice !== ""; text: page.svc ? page.svc.notice : "" }
        StudioNotice {
            Layout.fillWidth: true
            visible: page.confirmUninstall
            symbol: "trash"
            title: "Desinstalar el servicio"
            text: "Se quitan el servicio, la política y la regla «sin contraseña». Las automatizaciones dejarán de poder instalar. El historial se conserva."
            StudioButton { text: "Desinstalar"; kind: "danger"; onClicked: { page.confirmUninstall = false; page.svc.uninstallService() } }
            StudioButton { text: "Cancelar"; kind: "ghost"; onClicked: page.confirmUninstall = false }
        }
    }
    property bool confirmUninstall: false

    // ------------------------------------------------------------ automatización
    StudioSection {
        objectName: "updatesAutomation"
        title: "Automatización y programación"
        summary: !page.cfg ? "" : page.cfg.paused ? "En pausa" : (page.cfg.check.auto || page.cfg.download.auto || page.cfg.install.auto) ? "Activa" : "Desactivada (predeterminado)"
        symbol: "clock"
        Hint { text: "Todo está desactivado de fábrica. Las automatizaciones usan temporizadores de systemd del usuario: funcionan aunque la barra o este panel estén cerrados. Descargar o instalar automáticamente requiere la autorización «sin contraseña» (sin ella, solo se comprueba y se avisa)." }
        Toggle { objectName: "updatesAutoCheck"; text: "Comprobar automáticamente"; checked: !!page.cfg && page.cfg.check.auto; onToggled: page.set("check.auto", checked) }
        Number { path: "check.intervalHours"; visible: !!page.cfg && page.cfg.check.auto; label: "Cada"; from: 1; to: 72; suffix: " h"; value: page.cfg ? page.cfg.check.intervalHours : 6 }
        Toggle { objectName: "updatesAutoDownload"; text: "Descargar automáticamente (sin instalar)"; checked: !!page.cfg && page.cfg.download.auto; onToggled: page.set("download.auto", checked) }
        Toggle { objectName: "updatesAutoInstall"; text: "Instalar automáticamente"; checked: !!page.cfg && page.cfg.install.auto; onToggled: page.set("install.auto", checked) }
        Hint { visible: !!page.cfg && (page.cfg.download.auto || page.cfg.install.auto) && !page.svc.autoAuthorized; text: "⚠ Sin la autorización «sin contraseña», la descarga e instalación automáticas solo avisarán de que hay actualizaciones." }
        Toggle { objectName: "updatesSchedule"; text: "Solo en un horario (días y horas)"; checked: !!page.cfg && page.cfg.schedule.enabled; onToggled: page.set("schedule.enabled", checked) }
        Flow {
            Layout.fillWidth: true; spacing: 4
            visible: !!page.cfg && page.cfg.schedule.enabled
            Repeater {
                model: ["L", "M", "X", "J", "V", "S", "D"]
                StudioButton {
                    required property string modelData
                    required property int index
                    objectName: "updatesDay_" + (index + 1)
                    text: modelData
                    kind: page.cfg && page.cfg.schedule.days.indexOf(index + 1) >= 0 ? "primary" : "normal"
                    onClicked: { const d = page.cfg.schedule.days.slice(), at = d.indexOf(index + 1); if (at >= 0) { if (d.length > 1) d.splice(at, 1) } else d.push(index + 1); page.set("schedule.days", d) }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: !!page.cfg && page.cfg.schedule.enabled
            Label { text: "Horas (HH:MM, separadas por comas):"; color: page.ui.text }
            StudioField { id: times; objectName: "updatesTimes"; Layout.fillWidth: true; text: page.cfg ? page.cfg.schedule.times.join(", ") : ""
                onEditingFinished: page.set("schedule.times", text.split(",").map(t => t.trim()).filter(t => t)) }
        }
        Toggle { objectName: "updatesRetries"; text: "Reintentar si una actualización automática no se pudo hacer"; checked: !!page.cfg && page.cfg.retries.enabled; onToggled: page.set("retries.enabled", checked) }
        Number { path: "retries.count"; visible: !!page.cfg && page.cfg.retries.enabled; label: "Reintentos"; from: 1; to: 10; value: page.cfg ? page.cfg.retries.count : 2 }
        Number { path: "retries.delayMinutes"; visible: !!page.cfg && page.cfg.retries.enabled; label: "Espera entre reintentos"; from: 5; to: 720; suffix: " min"; value: page.cfg ? page.cfg.retries.delayMinutes : 30 }
        Toggle { objectName: "updatesPaused"; text: "Pausar todas las automatizaciones (se conserva su configuración)"; checked: !!page.cfg && page.cfg.paused; onToggled: page.set("paused", checked) }
        Hint { text: !page.probe ? "" : "Temporizadores: comprobación " + (page.probe.timers.check.active ? "activa" : "inactiva") + (page.probe.timers.check.next ? " (próxima: " + page.probe.timers.check.next + ")" : "")
            + " · programación " + (page.probe.timers.auto.active ? "activa" : "inactiva") + (page.probe.timers.auto.next ? " (próxima: " + page.probe.timers.auto.next + ")" : "") }
        Hint { visible: !!page.svc && !!page.svc.state && !!page.svc.state.automation; text: page.svc && page.svc.state && page.svc.state.automation ? "Última ejecución automática: " + page.when(page.svc.state.automation.lastRun) + " · " + (page.svc.state.automation.message || page.svc.state.automation.lastResult) : "" }
    }

    // ------------------------------------------------------------ reglas
    StudioSection {
        objectName: "updatesRules"
        title: "Reglas"
        summary: !page.cfg ? "" : "Todas desactivadas de fábrica"
        symbol: "shield"
        Hint { text: "Las reglas condicionan las actualizaciones AUTOMÁTICAS. Si activas varias, deben cumplirse TODAS a la vez: basta con que una no se cumpla para que la actualización espere. Entonces se reintenta (si activaste los reintentos) o se espera a la siguiente comprobación u horario, y la razón aparece aquí y en el panel. Cuando pulsas «Actualizar» decides tú, salvo la instantánea: si la activaste, también se exige." }
        Toggle { objectName: "updatesRuleAc"; text: "Actualizar solo conectado a la corriente"; checked: !!page.cfg && page.cfg.rules.acOnly; onToggled: page.set("rules.acOnly", checked) }
        Toggle { objectName: "updatesRuleBattery"; text: "Nivel mínimo de batería"; checked: !!page.cfg && page.cfg.rules.minBattery.enabled; onToggled: page.set("rules.minBattery.enabled", checked) }
        Number { path: "rules.minBattery.percent"; visible: !!page.cfg && page.cfg.rules.minBattery.enabled; label: "Batería mínima"; from: 5; to: 100; suffix: " %"; value: page.cfg ? page.cfg.rules.minBattery.percent : 50 }
        Toggle { objectName: "updatesRuleGames"; text: "No actualizar mientras se ejecutan videojuegos"; checked: !!page.cfg && page.cfg.rules.noGames; onToggled: page.set("rules.noGames", checked) }
        Hint { visible: !!page.cfg && page.cfg.rules.noGames; text: "Detecta juegos de Steam (SteamGameId), gamescope, Wine/Proton y GameMode activo." }
        Toggle { objectName: "updatesRuleFullscreen"; text: "No actualizar con una ventana a pantalla completa"; checked: !!page.cfg && page.cfg.rules.noFullscreen; onToggled: page.set("rules.noFullscreen", checked) }
        Toggle { objectName: "updatesRuleIdle"; text: "Esperar a que el equipo esté inactivo"; checked: !!page.cfg && page.cfg.rules.waitIdle.enabled; onToggled: page.set("rules.waitIdle.enabled", checked) }
        Number { path: "rules.waitIdle.minutes"; visible: !!page.cfg && page.cfg.rules.waitIdle.enabled; label: "Inactivo al menos"; from: 1; to: 240; suffix: " min"; value: page.cfg ? page.cfg.rules.waitIdle.minutes : 10 }
        Toggle { objectName: "updatesRuleSnapshot"; text: "Crear una instantánea antes de actualizar"; checked: !!page.cfg && page.cfg.rules.snapshot; onToggled: page.set("rules.snapshot", checked) }
        Hint { text: !page.probe ? "" : (page.probe.snapshots.configured ? "✓ " : "⚠ ") + page.probe.snapshots.detail
            + (page.probe.snapshots.autosnapHook ? " Además hay un gancho de pacman que ya intenta crear instantáneas en cada actualización (timeshift-autosnap o snap-pac)." : "")
            + (page.probe.snapshots.grubBtrfs ? " grub-btrfs está instalado: si hay instantáneas, aparecen en el menú de arranque." : "")
            + " Rory no restaura instantáneas: se restauran con la herramienta que las creó." }
        Toggle { objectName: "updatesRuleConfirm"; text: "Avisar antes de instalar (y esperar unos minutos)"; checked: !!page.cfg && page.cfg.rules.confirmBeforeInstall.enabled; onToggled: page.set("rules.confirmBeforeInstall.enabled", checked) }
        Number { path: "rules.confirmBeforeInstall.minutes"; visible: !!page.cfg && page.cfg.rules.confirmBeforeInstall.enabled; label: "Margen para posponer"; from: 1; to: 120; suffix: " min"; value: page.cfg ? page.cfg.rules.confirmBeforeInstall.minutes : 5 }
        Toggle { objectName: "updatesRuleRetryNet"; text: "Reintentar ante errores de conexión (hasta 2 veces, antes de instalar nada)"; checked: !!page.cfg && page.cfg.rules.retryNetwork; onToggled: page.set("rules.retryNetwork", checked) }
        Toggle { objectName: "updatesRuleRebootConsent"; text: "Doy mi consentimiento para que Rory pueda reiniciar el equipo tras una actualización"; checked: !!page.cfg && page.cfg.rules.autoReboot.consent; onToggled: page.set("rules.autoReboot.consent", checked) }
        Toggle { objectName: "updatesRuleReboot"; text: "Reiniciar automáticamente cuando se recomiende"; enabled: !!page.cfg && page.cfg.rules.autoReboot.consent; checked: !!page.cfg && page.cfg.rules.autoReboot.enabled; onToggled: page.set("rules.autoReboot.enabled", checked) }
        Hint { text: "Comprueba ventanas durante tres minutos, sesiones e inhibidores. Pausa o desactiva el reinicio para cancelar. Guarda antes el trabajo de terminal y procesos sin ventana." }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { objectName: "updatesRulesTest"; text: "Comprobar las reglas ahora"; onClicked: page.svc.run(["rules"], out => page.rulesNow = out) }
        }
        Hint { visible: !!page.rulesNow; text: !page.rulesNow ? "" : page.rulesNow.rules.length === 0 ? "No hay reglas activas." : page.rulesNow.ok ? "✓ Se cumplen todas las reglas activas." : page.rulesNow.explanation }
    }
    property var rulesNow: null

    // ------------------------------------------------------------ notificaciones y fuentes
    StudioSection {
        objectName: "updatesNotify"
        title: "Notificaciones y fuentes"
        symbol: "bell"
        Toggle { text: "Avisar cuando haya actualizaciones (comprobación automática)"; checked: !!page.cfg && page.cfg.notify.available; onToggled: page.set("notify.available", checked) }
        Toggle { text: "Avisar antes de una actualización automática"; checked: !!page.cfg && page.cfg.notify.before; onToggled: page.set("notify.before", checked) }
        Toggle { text: "Avisar durante la instalación automática"; checked: !!page.cfg && page.cfg.notify.during; onToggled: page.set("notify.during", checked) }
        Toggle { text: "Avisar al terminar"; checked: !!page.cfg && page.cfg.notify.after; onToggled: page.set("notify.after", checked) }
        Toggle { objectName: "updatesSilent"; text: "Modo silencioso (excepto errores graves, aviso previo obligatorio y reinicio)"; checked: !!page.cfg && page.cfg.silent; onToggled: page.set("silent", checked) }
        Label { Layout.fillWidth: true; text: "Qué se comprueba"; color: page.ui.text }
        Toggle { text: "Repositorios de la distribución (pacman)"; checked: !page.cfg || page.cfg.sources.repo; onToggled: page.set("sources.repo", checked) }
        Toggle { text: "Aplicaciones Flatpak"; enabled: !!page.probe && page.probe.flatpak; checked: !!page.cfg && page.cfg.sources.flatpak; onToggled: page.set("sources.flatpak", checked) }
        Toggle { objectName: "updatesSourceAur"; text: "Paquetes del AUR (solo aviso; consulta aur.archlinux.org)"; checked: !!page.cfg && page.cfg.sources.aur; onToggled: page.set("sources.aur", checked) }
        Toggle { text: "Firmware (fwupd, solo aviso)"; enabled: !!page.probe && page.probe.fwupd; checked: !!page.cfg && page.cfg.sources.firmware; onToggled: page.set("sources.firmware", checked) }
        Hint { text: "Rory no cambia repositorios ni instala herramientas adicionales. Los paquetes del AUR y el firmware se muestran para que decidas, pero se instalan con sus propias herramientas." }
    }

    // ------------------------------------------------------------ historial
    StudioSection {
        objectName: "updatesHistory"
        title: "Historial"
        summary: page.svc ? page.svc.history.length + " actualizaciones registradas" : ""
        symbol: "history"
        Component.onCompleted: if (page.svc) page.svc.refreshHistory()
        Hint { visible: !!page.svc && page.svc.history.length === 0; text: page.svc && page.svc.historyError ? page.svc.historyError : "Aún no hay actualizaciones hechas con Rory Update Center." }
        Repeater {
            model: page.svc ? page.svc.history.slice(0, 50) : []
            ColumnLayout {
                id: entry
                required property var modelData
                Layout.fillWidth: true; spacing: 2
                property bool open: false
                StudioButton {
                    Layout.fillWidth: true; alignLeft: true
                    text: page.when(entry.modelData.finishedAt) + " · " + ({ok: "✓ Correcta", failed: "✗ Con errores", cancelled: "Cancelada"})[entry.modelData.result]
                        + " · " + (entry.modelData.packages ? entry.modelData.packages.length : 0) + " cambios" + (entry.modelData.trigger === "auto" ? " · automática" : "")
                        + (entry.modelData.kind === "download" ? " · solo descarga" : "") + (entry.modelData.reboot ? " · reinicio recomendado" : "")
                    onClicked: entry.open = !entry.open
                }
                Hint { visible: entry.open && !!entry.modelData.error; text: entry.modelData.error || ""; color: page.ui.danger }
                Hint { visible: entry.open; text: entry.modelData.snapshot === true ? "Se creó una instantánea antes." : entry.modelData.snapshot === false ? "No se pudo crear la instantánea." : "Sin instantánea." }
                Label {
                    Layout.fillWidth: true; visible: entry.open; wrapMode: Text.WordWrap; color: page.ui.text; font.family: "monospace"; font.pixelSize: 11
                    text: (entry.modelData.packages || []).slice(0, 400).map(p => p.name + "  " + (p.from || "(nuevo)") + " → " + (p.to || "(eliminado)")).join("\n")
                }
            }
        }
        Flow {
            Layout.fillWidth: true; spacing: 6
            StudioButton { text: "Actualizar la lista"; onClicked: page.svc.refreshHistory() }
            StudioButton { objectName: "updatesClearHistory"; text: "Limpiar el historial"; kind: "danger"; enabled: !!page.svc && page.svc.history.length > 0 && !!page.probe && page.probe.service.installed; onClicked: page.svc.clearHistory() }
        }
    }
}
