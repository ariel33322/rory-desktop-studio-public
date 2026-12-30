// Banco de pruebas del apartado de Rory Assistant (sesión Wayland real, núcleo falso o aislado vía RORY_ASSISTANT_SOCK).
// Lo usa tests/test_rory_assistant_section.py; no forma parte del escritorio.
import QtQuick
import QtQuick.Layouts
import QtCore
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "RoryAssistantLook.js" as Look

ShellRoot {
    id: root
    Settings {
        id: opts
        location: "file://" + Quickshell.env("RORY_TEST_SETTINGS")
        category: "RoryAssistantSection"
        property bool show: true
        property bool popups: true
        property bool sound: false
        property bool showContent: true
        property bool showEmotion: true
        property bool animate: true
        property real animIntensity: 1
        property real animSpeed: 1
        property int popupSeconds: 6
        property bool collapsed: false
        function restoreDefaults() { show = true; popups = true; sound = false; showContent = true; showEmotion = true; animate = true; animIntensity = 1; animSpeed = 1; popupSeconds = 6; collapsed = false }
    }
    property bool barQuiet: false
    RoryAssistantLink { id: link }
    RoryAssistantNotifier { id: notifier; link: link; options: opts; barQuiet: root.barQuiet; soundFile: Quickshell.env("RORY_TEST_SOUND") || soundFile }
    PanelWindow {
        WlrLayershell.namespace: "rory-test-section"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; left: true }
        margins { top: 60; left: 40 }
        implicitWidth: 420
        implicitHeight: col.implicitHeight + 24
        color: "#120a10"
        ColumnLayout {
            id: col
            x: 12; y: 12; width: 396
            spacing: 10
            RoryAssistantSection { id: section; visible: !root.onlyIcon; Layout.fillWidth: true; link: link; options: opts; theme: "crimson" }
            GridLayout {                      // galería de los 9 estados (solo prueba visual de las animaciones)
                visible: root.gallery
                columns: 9; columnSpacing: 8
                Repeater {
                    id: galleryRep
                    model: ["tranquila", "alegre", "juguetona", "curiosa", "aburrida", "impaciente", "irritada", "enfadada", "cansada"]
                    delegate: ColumnLayout {
                        required property string modelData
                        RoryAssistantEmblem { id: e; objectName: "g_" + modelData; Layout.preferredWidth: 30; Layout.preferredHeight: 30
                            emotion: parent.modelData; intensity: root.galleryIntensity; cueEvery: 2500 }
                        Text { text: Look.look(parent.modelData).icon; color: Look.look(parent.modelData).color; Layout.alignment: Qt.AlignHCenter }
                    }
                }
            }
        }
    }
    PanelWindow {                             // icono de la barra + centro exclusivo de Rory (como en RoryBar)
        WlrLayershell.namespace: "rory-test-center"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; left: true }
        margins { top: 60; left: 480 }
        implicitWidth: 420
        implicitHeight: ccol.implicitHeight + 24
        color: "#120a10"
        ColumnLayout {
            id: ccol
            x: 12; y: 12; width: 396
            spacing: 10
            RowLayout {
                spacing: 14
                RoryAssistantBarIcon { id: barIcon; objectName: "barIcon"; link: link; options: opts; size: 21; barQuiet: root.barQuiet; fullscreen: root.fullscreen }
                Repeater {                    // galería compacta de los 9 estados en la barra
                    id: barGallery
                    model: root.gallery ? ["tranquila", "alegre", "juguetona", "curiosa", "aburrida", "impaciente", "irritada", "enfadada", "cansada"] : []
                    delegate: RoryAssistantEmblem { required property string modelData; width: 21; height: 21; compact: true
                        emotion: modelData; intensity: root.galleryIntensity; cueEvery: 2500; gain: 0.8 }
                }
            }
            RoryAssistantCenter { id: center; visible: !root.onlyIcon; Layout.fillWidth: true; link: link; options: opts; theme: "crimson" }
        }
    }
    property bool fullscreen: false
    property bool onlyIcon: false            // medición de CPU como en el escritorio: solo el icono permanente
    property bool gallery: false
    property real galleryIntensity: 80
    IpcHandler {
        target: "rorytest"
        function dump(): string {
            return JSON.stringify({available: link.available, unread: link.unread, emotion: link.info?.emotion?.state ?? "",
                last: link.info?.last?.id ?? null, popups: notifier.popups, collapsed: opts.collapsed, sound: opts.sound,
                popupSeconds: opts.popupSeconds, sectionHeight: section.height,
                iconUnread: barIcon.unread, iconBadge: barIcon.children[1].visible, iconWants: barIcon.children[2].visible,
                iconAnimate: barIcon.children[0].animate, iconTint: String(barIcon.children[0].tint), centerHeight: center.height,
                centerPending: center.children[1].pending.length, history: (link.info?.history ?? []).map(h => [h.id, h.read]), popupOpen: notifier.popupOpen, sounds: notifier.sounds})
        }
        function opt(key: string, value: string): void { opts[key] = value === "true" ? true : value === "false" ? false : Number(value) }
        function quiet(on: bool): void { root.barQuiet = on }
        function gallery(on: bool): void { root.gallery = on }
        function full(on: bool): void { root.fullscreen = on }
        function onlyIcon(on: bool): void { root.onlyIcon = on }
        function intensity(v: real): void { root.galleryIntensity = v }
        function open(id: int): void { link.openNotice(id) }
        function restore(): void { opts.restoreDefaults() }
        function probe(): string {
            const out = {}
            for (let i = 0; i < galleryRep.count; i++) {
                const col = galleryRep.itemAt(i), e = col.children[0]
                out[col.modelData] = {glow: e.glow, dx: e.dx, dy: e.dy, tilt: e.tilt, zoom: e.zoom, dim: e.dim, sparkle: e.sparkle, live: e.live}
            }
            return JSON.stringify(out)
        }
    }
}
