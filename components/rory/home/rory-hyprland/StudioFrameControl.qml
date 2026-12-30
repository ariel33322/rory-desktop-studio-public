pragma ComponentBehavior: Bound
import QtQuick
import "StudioStyle.js" as S
import "edit"

// Rory Desktop Studio · geometría común de la ventana del editor. Todos los editores
// (reloj, visualizador, monitor, barras, menús, teléfono, fondos…) usan la misma
// posición y el mismo tamaño: al cambiar de uno a otro, Studio no se mueve. Se mueve
// arrastrando la cabecera y se redimensiona desde cualquier borde o esquina; se guarda
// en .studio-settings.ini ([RoryStudioEdit] frame) y siempre queda dentro de la pantalla.
//   card.x: frame.rect.x  · card.y: frame.rect.y  · card.width: frame.rect.w  · card.height: frame.rect.h
//   StudioHeader { dragTarget: card; onDragFinished: frame.commit() }
Item {
    id: frame
    required property Item card
    required property Item area                   // la ventana (pantalla) que contiene la tarjeta
    // Predeterminado común (sin geometría guardada): amplio y centrado.
    property var fallback: EditBus.defaultFrame(area.width, area.height)
    property real minimumY: 0                     // p. ej. bajo RoryBar mientras se edita en vivo
    property bool resizable: true
    readonly property real minW: Math.min(EditBus.frameMinW, area.width - 16)
    readonly property real minH: Math.min(EditBus.frameMinH, area.height - 16)
    property int activeHandles: 0
    readonly property bool resizing: activeHandles > 0
    readonly property var rect: {
        const r = EditBus.frameRect(Math.max(1, area.width), Math.max(1, area.height), fallback)
        if (r.y < minimumY) r.y = Math.min(minimumY, Math.max(0, area.height - r.h))
        return r
    }
    // Guarda la geometría que tiene ahora la tarjeta y vuelve a enlazarla.
    function commit() {
        EditBus.setFrame(card.x, card.y, card.width, card.height, area.width, area.height)
        card.x = Qt.binding(() => frame.rect.x)
        card.y = Qt.binding(() => frame.rect.y)
        card.width = Qt.binding(() => frame.rect.w)
        card.height = Qt.binding(() => frame.rect.h)
    }
    function restoreDefault() { EditBus.resetFrame(area.width, area.height) }

    // Tiradores: cuatro bordes y cuatro esquinas (dentro de la tarjeta, por encima del contenido).
    StudioResizeHandle { control: frame; objectName: "studioResizeLeft";        l: true;  cursorShape: Qt.SizeHorCursor }
    StudioResizeHandle { control: frame; objectName: "studioResizeRight";       r: true;  cursorShape: Qt.SizeHorCursor }
    StudioResizeHandle { control: frame; objectName: "studioResizeTop";         t: true;  cursorShape: Qt.SizeVerCursor }
    StudioResizeHandle { control: frame; objectName: "studioResizeBottom";      b: true;  cursorShape: Qt.SizeVerCursor }
    StudioResizeHandle { control: frame; objectName: "studioResizeTopLeft";     l: true; t: true; cursorShape: Qt.SizeFDiagCursor }
    StudioResizeHandle { control: frame; objectName: "studioResizeTopRight";    r: true; t: true; cursorShape: Qt.SizeBDiagCursor }
    StudioResizeHandle { control: frame; objectName: "studioResizeBottomLeft";  l: true; b: true; cursorShape: Qt.SizeBDiagCursor }
    StudioResizeHandle {
        control: frame; objectName: "studioResizeGrip"; r: true; b: true; cursorShape: Qt.SizeFDiagCursor
        StudioIcon { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 2; name: "resize"; size: 16; color: S.of(null).faint }
    }

}
