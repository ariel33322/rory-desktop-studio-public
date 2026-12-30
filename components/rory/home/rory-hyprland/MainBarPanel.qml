pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "StudioStyle.js" as S

// Studio › Barras › Barra principal › «Barra principal». Interruptor, qué motor la
// dibuja, restauración del diseño original, sustitución por barras modulares y
// relación con los perfiles. Todo lo demás (transformación, formas, recortes,
// apariencia, recursos, capas, módulos, comportamientos y animaciones) se edita con
// las mismas categorías y la misma edición sobre el escritorio que las barras modulares.
ColumnLayout {
    id: panel
    objectName: "mainBarPanel"
    required property var store
    required property var studio
    readonly property var ui: S.of(palette)
    readonly property var main: store.mainBar
    readonly property bool original: store.mainOriginal
    readonly property var replacements: store.bars.filter(b => b.enabled && b.placement === "edge" && b.edge === "top")
    signal categoryRequested(string id)
    spacing: 10

    StudioSection {
        title: "Barra principal"
        symbol: "topbar"
        objectName: "mainBarState"
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8
            StudioToggle {
                objectName: "mainBarEnabled"
                text: "Barra principal activa"
                enabled: !!panel.main
                checked: !!panel.main && panel.main.enabled
                onToggled: panel.store.setMainEnabled(checked)
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: panel.ui.muted
                font.pixelSize: S.type.body
                text: !panel.main ? "La barra principal aún no está disponible."
                    : !panel.main.enabled ? "Apagada: no se dibuja y conserva toda su configuración. Las notificaciones, los avisos y el chat de Rory, la conectividad y el audio siguen funcionando; puedes usarlos desde cualquier barra modular con los módulos de RoryBar o de «Notificaciones y Rory»."
                    : panel.original ? "Diseño original: la dibuja RoryBar tal como era, con todas sus funciones. Cualquier cambio con las herramientas de Rory Bar Studio (o al moverla sobre el escritorio) la pasa al motor modular; «Restaurar el diseño original» vuelve aquí."
                    : "Personalizada: la dibuja el motor modular con las partes nativas de RoryBar y los módulos que añadas."
            }
            StudioChip {
                text: !panel.main ? "" : !panel.main.enabled ? "Apagada" : panel.original ? "Motor: RoryBar original" : "Motor: Rory Bar Studio (modular)"
                showDot: true
                dot: !panel.main || !panel.main.enabled ? panel.ui.faint : panel.ui.accent
                visible: !!panel.main
            }
        }
    }
    StudioSection {
        title: "Restaurar"
        symbol: "history"
        objectName: "mainBarRestore"
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8
            Label {
                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: S.type.body
                text: "Vuelve a RoryBar original (con los ajustes de «Diseño original» que tengas ahora). El diseño modular se descarta; «Deshacer» lo recupera."
            }
            RowLayout {
                spacing: 8
                StudioButton {
                    objectName: "mainBarRestoreOriginal"
                    text: "Restaurar el diseño original"; symbol: "history"; kind: "primary"
                    enabled: !!panel.main && (!panel.original || !panel.main.enabled)
                    onClicked: panel.store.restoreMainOriginal(false)
                }
                StudioButton {
                    objectName: "mainBarRestoreFull"
                    text: "Restaurar también sus ajustes"
                    enabled: !!panel.main && panel.store.hasMainOriginalCopy
                    ToolTip.visible: hovered
                    ToolTip.text: "Además recupera los ajustes de «Diseño original» (colores, tamaños, animaciones, comportamiento) tal como estaban al integrar RoryBar en Rory Bar Studio."
                    onClicked: panel.store.restoreMainOriginal(true)
                }
            }
        }
    }
    StudioSection {
        title: "Sustituir por una barra modular"
        symbol: "taskbar"
        objectName: "mainBarReplace"
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8
            Label {
                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: S.type.body
                text: "Crea una barra modular con las mismas partes y servicios (chat y avisos de Rory, notificaciones, red, Bluetooth, audio, batería, reloj y energía) y apaga la barra principal. Los servicios son los mismos: no se duplica ningún proceso. Las partes de RoryBar también están en «Módulos» para cualquier barra."
            }
            RowLayout {
                spacing: 8
                StudioButton {
                    objectName: "mainBarReplaceButton"
                    text: "Crear barra sustituta"; symbol: "plus"
                    enabled: !!panel.main
                    onClicked: { const id = panel.store.replaceMainWithModular(); if (id) panel.studio.barsTarget = "modular" }
                }
                StudioButton {
                    text: "Ver barras modulares"; kind: "ghost"
                    onClicked: panel.studio.barsTarget = "modular"
                }
            }
            Label {
                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.faint; font.pixelSize: S.type.caption
                visible: !!panel.main && panel.main.enabled && panel.replacements.length > 0
                text: "Aviso: hay " + panel.replacements.length + (panel.replacements.length === 1 ? " barra modular encendida" : " barras modulares encendidas") + " en el borde superior además de la principal."
            }
        }
    }
    StudioSection {
        title: "Perfiles y fondos"
        symbol: "save"
        objectName: "mainBarProfiles"
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8
            Label {
                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.muted; font.pixelSize: S.type.body
                text: "La barra principal forma parte de cada perfil de barras (perfil actual: «" + (panel.store.layout ? panel.store.layout.name : "") + "»): su interruptor, su motor y su diseño modular se guardan, se exportan en .rorybar y se vinculan a fondos en «Fondos y perfiles», como las barras modulares."
            }
            StudioToggle {
                objectName: "mainBarKeepsStyle"
                text: "Este perfil recuerda sus propios ajustes del diseño original"
                checked: panel.store.mainKeepsStyle
                enabled: !!panel.main
                onToggled: panel.store.setMainKeepsStyle(checked)
            }
            Label {
                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: panel.ui.faint; font.pixelSize: S.type.caption
                text: panel.store.mainKeepsStyle ? "Al activar este perfil (por ejemplo, al cambiar de fondo) se aplican sus ajustes de «Diseño original»."
                    : "Sin marcar, todos los perfiles comparten los ajustes de «Diseño original» (como antes de la integración)."
            }
        }
    }
}
