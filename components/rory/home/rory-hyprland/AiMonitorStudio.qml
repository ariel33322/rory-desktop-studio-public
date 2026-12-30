pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import "StudioStyle.js" as S

// Studio › Monitoreo de IA. Preferencias operativas en ~/.config/rory-ai-monitor/settings.json (no dependen del fondo).
// El aspecto de los módulos de IA de las barras modulares se edita en Barras, por perfil (y por fondo), como cualquier
// otro módulo; aquí se configura el indicador de RoryBar y los valores por defecto.
ColumnLayout {
    id: editor
    objectName: "aiMonitorEditor"
    required property var studio
    readonly property var svc: studio.aiMonitor
    readonly property var cfg: svc.config
    readonly property var look: svc.look
    readonly property var ui: S.of(palette)
    property int tab: 0
    spacing: 12
    Component.onCompleted: { svc.panelOpen = true; svc.enqueue(["claude-link","status"]) }
    Component.onDestruction: svc.panelOpen = false

    readonly property QtObject sliderHost: QtObject { property bool restoring: false; function beginTransaction() {} function endTransaction() {} }
    component Note: Label { Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText; font.pixelSize: 13; color: editor.ui.muted }
    component Flag: StudioToggle {
        required property string key
        Layout.fillWidth: true
        checked: !!editor.cfg[key]
        onToggled: editor.svc.set(key, checked)
    }
    component LookFlag: StudioToggle {
        required property string key
        Layout.fillWidth: true
        checked: !!editor.look[key]
        onToggled: editor.svc.setLook(key, checked)
    }
    component Number: VisualizerSlider {
        id: num
        property string key: ""
        property bool inLook: false
        Layout.fillWidth: true
        controller: editor.sliderHost
        explanation: ""
        property real pendingValue: 0
        onValueEdited: v => { pendingValue = decimals ? Math.round(v * 100) / 100 : Math.round(v); commit.restart() }
        Timer { id: commit; interval: 400; onTriggered: if (num.key) num.inLook ? editor.svc.setLook(num.key, num.pendingValue) : editor.svc.set(num.key, num.pendingValue) }
    }
    component Choice: RowLayout {
        id: ch
        required property string key
        required property string title
        required property var values
        required property var names
        property bool inLook: true
        Layout.fillWidth: true
        Label { text: ch.title; color: editor.ui.text; Layout.preferredWidth: 190 }
        StudioCombo {
            Layout.fillWidth: true
            model: ch.names
            currentIndex: Math.max(0, ch.values.indexOf(ch.inLook ? editor.look[ch.key] : editor.cfg[ch.key]))
            onActivated: i => ch.inLook ? editor.svc.setLook(ch.key, ch.values[i]) : editor.svc.set(ch.key, ch.values[i])
        }
    }
    component ColorField: RowLayout {
        id: cf
        required property string key
        required property string title
        Layout.fillWidth: true
        Label { text: cf.title; color: editor.ui.text; Layout.preferredWidth: 190 }
        Rectangle { width: 22; height: 22; radius: 6; color: editor.look[cf.key] || "transparent"; border.color: editor.ui.border }
        StudioField {
            Layout.fillWidth: true
            objectName: "aiColor-" + cf.key
            text: editor.look[cf.key] || ""
            placeholderText: "#rrggbb"
            onEditingFinished: if (/^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(text) || (cf.key === "neonColor" && text === "")) { if (text !== editor.look[cf.key]) editor.svc.setLook(cf.key, text) } else text = editor.look[cf.key] || ""
        }
        Repeater {
            model: ["#f6b188", "#75dfce", "#a69bff", "#8fd18b", "#f0b56e", "#ff5b6e", "#ffffff"]
            Rectangle {
                required property string modelData
                width: 16; height: 16; radius: 8; color: modelData; border.color: editor.ui.border
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: editor.svc.setLook(cf.key, parent.modelData) }
            }
        }
    }

    StudioToggle {
        objectName: "aiMonitorEnabled"
        Layout.fillWidth: true
        text: "Monitorizar el consumo de IA (si está apagado no se consulta nada)"
        checked: !!editor.cfg.enabled
        onToggled: editor.svc.set("enabled", checked)
    }
    Note { visible: !!editor.svc.failure; color: "#ee7892"; text: editor.svc.failure }
    Note { visible: !!editor.svc.notice; color: editor.ui.text; text: editor.svc.notice }
    StudioTabs {
        objectName: "aiMonitorTabs"
        Layout.fillWidth: true
        model: [{id:"summary", title:"Resumen", symbol:"sparkle"}, {id:"providers", title:"Proveedores", symbol:"layers"},
                {id:"look", title:"Indicador", symbol:"palette"}, {id:"alerts", title:"Avisos", symbol:"bell"}, {id:"history", title:"Historial", symbol:"clock"}]
        currentIndex: editor.tab
        compactName: "aiMonitorTabSelector"
        compactWidth: 560
        onActivated: index => editor.tab = index
    }

    // ------------------------------------------------------------------ Resumen
    AiMonitorCard { visible: editor.tab === 0; service: editor.svc; settingsButton: false; Layout.fillWidth: true }

    // ------------------------------------------------------------------ Proveedores
    ColumnLayout {
        visible: editor.tab === 1; Layout.fillWidth: true; spacing: 10
        StudioSection {
            title: "Claude Code"; Layout.fillWidth: true; objectName: "aiSectionClaude"
            Flag { key: "claude"; text: "Monitorizar Claude Code" }
            Note {
                text: "Claude Code solo publica sus cuotas (5 horas y semanal) a través de su línea de estado documentada, mientras una sesión está abierta. "
                    + "Al cerrarla (Ctrl+C) Rory conserva la última lectura con su fecha y la marca como desactualizada. No existe una consulta documentada sin sesión."
            }
            Note {
                objectName: "aiClaudeLinkState"
                color: editor.svc.claudeLink.linked ? "#8fd18b" : editor.ui.text
                text: editor.svc.claudeLink.linked ? "Integración activa: todas las sesiones nuevas de Claude Code envían su línea de estado a Rory." + (editor.svc.claudeLink.chained ? " Tu línea de estado anterior sigue mostrándose (encadenada)." : "")
                    : "Integración no activa." + (editor.svc.claudeLink.other ? " Tienes otra línea de estado: se conservará y seguirá mostrándose." : "")
            }
            RowLayout {
                StudioButton {
                    objectName: "aiClaudeLink"
                    text: editor.svc.claudeLink.linked ? "Retirar la integración" : "Conectar Claude Code"
                    onClicked: editor.svc.linkClaude(!editor.svc.claudeLink.linked)
                }
                Note { text: "Modifica solo la clave statusLine de ~/.claude/settings.json (con copia de seguridad). Afecta a las sesiones nuevas." }
            }
        }
        StudioSection {
            title: "OpenAI Codex"; Layout.fillWidth: true; objectName: "aiSectionCodex"
            Flag { key: "codex"; text: "Monitorizar Codex" }
            Flag { key: "codexQuery"; text: "Consultar las cuotas con Codex App Server (account/rateLimits/read)" }
            Note {
                text: "Consulta documentada de solo lectura: abre un proceso de Codex unos segundos, pide las cuotas de tu cuenta y lo cierra. "
                    + "No envía mensajes al modelo ni gasta tokens. Funciona aunque no haya ninguna sesión de Codex abierta."
            }
            Number { key: "codexQueryInterval"; label: "Consultar cada"; from: 60; to: 3600; suffix: " s"; value: editor.cfg.codexQueryInterval || 300; visible: !!editor.cfg.codexQuery }
        }
        StudioSection {
            id: agyBox
            title: "Google Antigravity"; Layout.fillWidth: true; objectName: "aiSectionAntigravity"
            readonly property var info: editor.svc.info("antigravity")
            Flag { key: "antigravity"; text: "Monitorizar Google Antigravity" }
            Note { text: "agy usage --json consulta las cuotas por grupo de modelos. La conexión corresponde a la CLI. El panel muestra lo gastado, como en Claude Code y Codex. La barra resume la cuota más gastada de cada ventana." }
            Number { key: "antigravityInterval"; label: "Consultar cada"; from: 60; to: 3600; suffix: " s"; value: editor.cfg.antigravityInterval || 300; visible: !!editor.cfg.antigravity }
            Note {
                visible: !!editor.cfg.antigravity
                text: !agyBox.info ? "Sin lectura disponible" : editor.svc.antigravity.label
                    + " · Última lectura " + editor.svc.date(agyBox.info.conn.lastOk)
                    + " · Último intento " + editor.svc.date(agyBox.info.conn.lastTry)
                    + (agyBox.info.conn.error ? " · " + agyBox.info.conn.error : "")
            }
            StudioButton { visible: !!editor.cfg.antigravity && editor.svc.active; text: "Consultar ahora"; onClicked: editor.svc.refreshAntigravity() }
        }
        StudioSection {
            title: "Lectura"; Layout.fillWidth: true
            Number { key: "interval"; label: "Leer los datos locales cada"; from: 5; to: 600; suffix: " s"; value: editor.cfg.interval || 30 }
            Number { key: "stale"; label: "Marcar como desactualizada tras"; from: 1; to: 1440; suffix: " min"; value: editor.cfg.stale || 15 }
            Note { text: "Cada lectura es un proceso corto de Python; con el monitor desactivado no se ejecuta ninguno." }
        }
        StudioSection {
            title: "Próximos proveedores"; Layout.fillWidth: true; expanded: false
            Note { text: "Gemini CLI y Ollama están previstos en la arquitectura (registro de proveedores en ai-monitor/quotas.py), pero aún no tienen lector: no se muestran datos inventados." }
        }
    }

    // ------------------------------------------------------------------ Indicador
    ColumnLayout {
        visible: editor.tab === 2; Layout.fillWidth: true; spacing: 10
        Rectangle {
            Layout.fillWidth: true; implicitHeight: 64; radius: 14; color: "#191622"; border.color: editor.ui.border
            AiMonitorBadge { anchors.centerIn: parent; service: editor.svc; force: true; objectName: "aiLookPreview" }
            Label { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 6; text: "Vista previa con tus datos"; color: editor.ui.muted; font.pixelSize: 11 }
        }
        StudioSection {
            title: "RoryBar"; Layout.fillWidth: true
            Flag { key: "show"; text: "Mostrar el indicador en RoryBar" }
            Choice { key: "display"; title: "Proveedores"; inLook: false; values: ["both","claude","codex","antigravity"]; names: ["Todos los activos","Solo Claude Code","Solo Codex","Solo Antigravity"] }
            Note { text: "En las barras modulares añade los módulos «IA · Icono y barras» desde Barras › Biblioteca: cada barra guarda su propio aspecto en su perfil (y con él, en su fondo)." }
        }
        StudioSection {
            title: "Forma"; Layout.fillWidth: true
            Choice { key: "style"; title: "Representación"; values: ["bars","ring","week","icon","count","timer","weekTimer","bar","progress","context"]
                names: ["Icono y barras (recomendado)","Anillo de 5 horas","Anillo semanal","Solo icono","Contador de sesiones","Cuenta atrás de 5 horas","Cuenta atrás semanal","Barra de 5 horas","Avance del plan","Anillo de contexto"] }
            Choice { key: "orientation"; title: "Orientación de las barras"; values: ["vertical","horizontal"]; names: ["Verticales (una al lado de otra)","Horizontales (una encima de otra)"] }
            LookFlag { key: "showIcon"; text: "Icono del proveedor" }
            LookFlag { key: "showSession"; text: "Barra de la cuota de 5 horas" }
            LookFlag { key: "showWeek"; text: "Barra de la cuota semanal" }
            LookFlag { key: "showModels"; text: "Barras de cuotas adicionales por modelo (si el servicio las publica)" }
            Number { key: "iconSize"; inLook: true; label: "Tamaño del icono"; from: 10; to: 32; suffix: " px"; value: editor.look.iconSize ?? 16 }
            Number { key: "barLength"; inLook: true; label: "Largo de las barras"; from: 4; to: 48; suffix: " px"; value: editor.look.barLength ?? 16 }
            Number { key: "barThickness"; inLook: true; label: "Grosor de las barras"; from: 1; to: 12; suffix: " px"; value: editor.look.barThickness ?? 4 }
            Number { key: "gap"; inLook: true; label: "Separación entre barras"; from: 0; to: 12; suffix: " px"; value: editor.look.gap ?? 2 }
            Number { key: "spacing"; inLook: true; label: "Separación entre proveedores"; from: 0; to: 24; suffix: " px"; value: editor.look.spacing ?? 6 }
            Number { key: "radius"; inLook: true; label: "Redondeo"; from: 0; to: 12; suffix: " px"; value: editor.look.radius ?? 2 }
        }
        StudioSection {
            title: "Color"; Layout.fillWidth: true
            Choice { key: "colorMode"; title: "Modo de color"; values: ["usage","fixed","gradient"]; names: ["Según el consumo","Color fijo","Degradado"] }
            ColorField { key: "low"; title: "Consumo bajo"; visible: editor.look.colorMode === "usage" }
            ColorField { key: "mid"; title: "Consumo medio"; visible: editor.look.colorMode === "usage" }
            ColorField { key: "high"; title: "Consumo alto"; visible: editor.look.colorMode === "usage" }
            Number { key: "midAt"; inLook: true; visible: editor.look.colorMode === "usage"; label: "Medio desde"; from: 1; to: 100; suffix: " %"; value: editor.look.midAt ?? 75 }
            Number { key: "highAt"; inLook: true; visible: editor.look.colorMode === "usage"; label: "Alto desde"; from: 1; to: 100; suffix: " %"; value: editor.look.highAt ?? 90 }
            LookFlag { key: "perProvider"; text: "Un color por proveedor (iconos y modo fijo)" }
            ColorField { key: "claudeColor"; title: "Claude Code"; visible: editor.look.perProvider !== false }
            ColorField { key: "antigravityColor"; title: "Antigravity"; visible: editor.look.perProvider !== false }
            ColorField { key: "codexColor"; title: "Codex"; visible: editor.look.perProvider !== false }
            ColorField { key: "color"; title: editor.look.colorMode === "gradient" ? "Degradado: inicio" : "Color"; visible: editor.look.perProvider === false || editor.look.colorMode === "gradient" }
            ColorField { key: "color2"; title: "Degradado: final"; visible: editor.look.colorMode === "gradient" }
            ColorField { key: "track"; title: "Pista (fondo de la barra)" }
            Number { key: "trackOpacity"; inLook: true; decimals: 2; label: "Opacidad de la pista"; from: 0; to: 1; value: editor.look.trackOpacity ?? .18 }
        }
        StudioSection {
            title: "Efectos"; Layout.fillWidth: true
            Number { key: "opacity"; inLook: true; decimals: 2; label: "Opacidad"; from: 0.1; to: 1; value: editor.look.opacity ?? 1 }
            Number { key: "staleOpacity"; inLook: true; decimals: 2; label: "Opacidad de lecturas desactualizadas"; from: 0.1; to: 1; value: editor.look.staleOpacity ?? .45 }
            LookFlag { key: "outline"; text: "Contorno" }
            ColorField { key: "outlineColor"; title: "Color del contorno"; visible: !!editor.look.outline }
            Number { key: "outlineWidth"; inLook: true; decimals: 1; visible: !!editor.look.outline; label: "Grosor del contorno"; from: 0.5; to: 4; suffix: " px"; value: editor.look.outlineWidth ?? 1 }
            LookFlag { key: "neon"; text: "Efecto neón" }
            ColorField { key: "neonColor"; title: "Color del neón (vacío = el de la barra)"; visible: !!editor.look.neon }
            Number { key: "neonSize"; inLook: true; visible: !!editor.look.neon; label: "Intensidad del neón"; from: 1; to: 24; value: editor.look.neonSize ?? 6 }
            Flag { key: "animate"; text: "Animar el icono mientras la IA trabaja" }
        }
        StudioSection {
            title: "Panel (al hacer clic)"; Layout.fillWidth: true; objectName: "aiSectionPanel"
            Choice { key: "panelLayout"; title: "Disposición"; values: ["side","stack"]; names: ["Tarjetas una al lado de la otra","Tarjetas una encima de la otra"] }
            Choice { key: "panelColors"; title: "Colores"; values: ["theme","custom"]; names: ["Tema activo de Rory","Colores propios"] }
            ColorField { key: "panelCard"; title: "Fondo de las tarjetas"; visible: editor.look.panelColors === "custom" }
            ColorField { key: "panelText"; title: "Texto"; visible: editor.look.panelColors === "custom" }
            ColorField { key: "panelAccent"; title: "Acento y bordes"; visible: editor.look.panelColors === "custom" }
            ColorField { key: "claudeAccent"; title: "Nombre y tiempos · Claude Code" }
            ColorField { key: "antigravityAccent"; title: "Nombre y tiempos · Antigravity" }
            ColorField { key: "codexAccent"; title: "Nombre y tiempos · Codex" }
            Number { key: "panelBar"; inLook: true; label: "Grosor de las barras del panel"; from: 3; to: 14; suffix: " px"; value: editor.look.panelBar ?? 7 }
            Note { text: "Porcentajes y barras usan los colores de «Color» (según el consumo, fijo o degradado). El panel muestra todas las cuotas que publica cada servicio." }
        }
        StudioSection {
            title: "Iconos propios"; Layout.fillWidth: true
            Repeater {
                model: editor.svc.supported
                RowLayout {
                    id: iconRow
                    required property string modelData
                    Layout.fillWidth: true
                    Label { text: editor.svc.title(iconRow.modelData); color: editor.ui.text; Layout.preferredWidth: 190 }
                    Label { Layout.fillWidth: true; elide: Text.ElideMiddle; color: editor.ui.muted; text: editor.look[iconRow.modelData + "Icon"] || "Icono oficial incluido" }
                    StudioButton { text: "Elegir…"; onClicked: { iconDialog.provider = iconRow.modelData; iconDialog.open() } }
                    StudioButton { text: "Quitar"; visible: !!editor.look[iconRow.modelData + "Icon"]; onClicked: editor.svc.setLook(iconRow.modelData + "Icon", "") }
                }
            }
        }
    }

    // ------------------------------------------------------------------ Avisos
    ColumnLayout {
        visible: editor.tab === 3; Layout.fillWidth: true; spacing: 10
        Note { text: "Todos los avisos son opcionales y se muestran una sola vez por ventana de cuota. Solo se avisa con lecturas vigentes (nunca con datos desactualizados)." }
        Repeater {
            model: editor.svc.supported
            StudioSection {
                id: alertBox
                required property string modelData
                readonly property var a: (editor.cfg.alerts || {})[modelData] || ({})
                title: "Avisos · " + editor.svc.title(modelData)
                objectName: "aiAlerts-" + modelData
                Layout.fillWidth: true
                StudioToggle { Layout.fillWidth: true; text: "Al alcanzar los umbrales"; checked: !!alertBox.a.threshold; onToggled: editor.svc.setAlert(alertBox.modelData, "threshold", checked) }
                RowLayout {
                    visible: !!alertBox.a.threshold
                    Label { text: "Umbrales (%)"; color: editor.ui.text; Layout.preferredWidth: 190 }
                    StudioField {
                        Layout.fillWidth: true
                        objectName: "aiLevels-" + alertBox.modelData
                        text: (alertBox.a.levels || [50, 75, 90, 100]).join(", ")
                        placeholderText: "50, 75, 90, 100"
                        onEditingFinished: {
                            const v = text.split(/[ ,;]+/).filter(x => x !== "").map(Number)
                            if (v.length && v.length <= 8 && v.every(n => Number.isInteger(n) && n >= 1 && n <= 100)) editor.svc.setAlert(alertBox.modelData, "levels", v)
                            else text = (alertBox.a.levels || []).join(", ")
                        }
                    }
                }
                StudioToggle { Layout.fillWidth: true; text: "Cuando la cuota esté próxima a agotarse"; checked: !!alertBox.a.near; onToggled: editor.svc.setAlert(alertBox.modelData, "near", checked) }
                Number { visible: !!alertBox.a.near; label: "Próxima a agotarse desde"; from: 1; to: 100; suffix: " %"; value: alertBox.a.nearAt || 90
                    onValueEdited: v => editor.svc.setAlert(alertBox.modelData, "nearAt", Math.round(v)) }
                StudioToggle { Layout.fillWidth: true; text: "Cuando se agote"; checked: !!alertBox.a.empty; onToggled: editor.svc.setAlert(alertBox.modelData, "empty", checked) }
                StudioToggle { Layout.fillWidth: true; text: "Cuando se restablezca"; checked: !!alertBox.a.reset; onToggled: editor.svc.setAlert(alertBox.modelData, "reset", checked) }
                StudioToggle { Layout.fillWidth: true; text: "Cuando se pierda la conexión"; checked: !!alertBox.a.lost; onToggled: editor.svc.setAlert(alertBox.modelData, "lost", checked) }
                StudioToggle { Layout.fillWidth: true; text: "Cuando se recupere la conexión"; checked: !!alertBox.a.back; onToggled: editor.svc.setAlert(alertBox.modelData, "back", checked) }
                Note {
                    visible: alertBox.modelData === "claude"
                    text: "Conexión de Claude Code: se considera perdida si hay una sesión abierta pero su línea de estado deja de llegar. Cerrar una sesión no es una pérdida de conexión."
                }
            }
        }
        StudioSection {
            title: "Cómo se muestran"; Layout.fillWidth: true; expanded: false
            Repeater {
                model: ["threshold", "near", "empty", "reset", "lost", "back"]
                RowLayout {
                    id: how
                    required property string modelData
                    Layout.fillWidth: true
                    Label { text: editor.svc.names[how.modelData] || how.modelData; color: editor.ui.text; Layout.preferredWidth: 190 }
                    StudioCombo { model: ["Silencio","Mensaje","Completado","Campana"]; currentIndex: editor.cfg[how.modelData + "Tone"] || 0; onActivated: i => editor.svc.set(how.modelData + "Tone", i) }
                    StudioCombo { model: ["Rosa","Menta","Lavanda","Ámbar"]; currentIndex: editor.cfg[how.modelData + "Color"] || 0; onActivated: i => editor.svc.set(how.modelData + "Color", i) }
                }
            }
        }
        StudioSection {
            title: "Avisos de sesión (anteriores)"; Layout.fillWidth: true; expanded: false
            Repeater {
                model: ["done", "approval", "error", "context", "renew"]
                Flag { required property string modelData; key: modelData + "On"; text: editor.svc.names[modelData] || modelData }
            }
        }
    }

    // ------------------------------------------------------------------ Historial
    ColumnLayout {
        visible: editor.tab === 4; Layout.fillWidth: true; spacing: 8
        Flag { key: "history"; text: "Guardar el historial de consumo observado (30 días)" }
        Note { text: "Cada fila es una lectura real de una cuota (porcentaje de la suscripción), guardada solo cuando cambia. No incluye conversaciones ni proyectos." }
        StudioButton { objectName: "aiHistoryClear"; text: "Limpiar el historial"; onClicked: editor.svc.clearHistory() }
        Note { visible: !(editor.svc.snapshotAI.history || []).length; text: "Sin lecturas guardadas." }
        Repeater {
            model: editor.svc.snapshotAI.history || []
            RowLayout {
                id: hrow
                required property var modelData
                Layout.fillWidth: true
                Label { text: editor.svc.date(hrow.modelData.at); color: editor.ui.muted; Layout.preferredWidth: 150; font.pixelSize: 12 }
                Label { text: editor.svc.title(hrow.modelData.provider) + " · " + hrow.modelData.label; color: editor.ui.text; Layout.fillWidth: true; font.pixelSize: 12; wrapMode: Text.Wrap; textFormat: Text.PlainText }
                Rectangle {
                    Layout.preferredWidth: 90; implicitHeight: 6; radius: 3; color: "#423b51"
                    Rectangle { width: parent.width * Math.min(100, hrow.modelData.used) / 100; height: 6; radius: 3; color: editor.svc.usageColor(hrow.modelData.used, hrow.modelData.provider) }
                }
                Label { text: hrow.modelData.used + " %"; color: editor.ui.text; Layout.preferredWidth: 68; horizontalAlignment: Text.AlignRight; font.pixelSize: 12 }
            }
        }
    }

    FileDialog {
        id: iconDialog
        property string provider: "claude"
        title: "Icono propio para " + editor.svc.title(provider)
        nameFilters: ["Imágenes (*.svg *.png *.webp *.jpg *.jpeg)"]
        onAccepted: editor.svc.setLook(provider + "Icon", decodeURIComponent(selectedFile.toString().replace(/^file:\/\//, "")))
    }
}
