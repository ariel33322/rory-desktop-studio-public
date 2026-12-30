import QtQuick
import QtQuick.Shapes
Item {
    id: r
    property string nombre
    property color color: Tema.secundario
    implicitWidth: 20; implicitHeight: 20
    readonly property var trazos: ({
        panel: "M4 13A8 8 0 1 1 20 13M12 13L16 8M4 18H20",
        cpu: "M7 7H17V17H7ZM10 3V7M14 3V7M10 17V21M14 17V21M3 10H7M3 14H7M17 10H21M17 14H21",
        gpu: "M3 6H21V16H3ZM6 16V20M11 16V20M9 11A2.5 2.5 0 1 0 14 11A2.5 2.5 0 1 0 9 11M18 9V13",
        ventilador: "M12 10C8 7 9 3 13 3C16 4 15 8 13 10M14 12C18 10 21 13 20 16C18 19 15 16 13 14M11 13C11 18 7 20 5 17C4 14 7 12 10 12",
        curva: "M4 4V20H20M6 16L10 15L14 9L19 6",
        perfiles: "M4 6H20M4 12H20M4 18H20M8 4V8M16 10V14M10 16V20",
        reglas: "M13 3L5 13H11L10 21L19 10H13Z",
        historial: "M4 12A8 8 0 1 0 7 5.8M4 4V8H8M12 8V12L15 14",
        ajustes: "M9 12A3 3 0 1 0 15 12A3 3 0 1 0 9 12M12 3V6M12 18V21M3 12H6M18 12H21M5.6 5.6L7.8 7.8M16.2 16.2L18.4 18.4M5.6 18.4L7.8 16.2M16.2 7.8L18.4 5.6",
        escudo: "M12 3L20 6V12C20 17 16 20 12 21C8 20 4 17 4 12V6ZM9 12L11 14L15 10",
        candado: "M6 11H18V20H6ZM8.5 11V8A3.5 3.5 0 0 1 15.5 8V11",
        aviso: "M12 4L21 20H3ZM12 10V14M12 17V17.2",
        luna: "M19 14.5A8 8 0 1 1 9.5 5A6.5 6.5 0 0 0 19 14.5Z", pausa: "M9 6V18M15 6V18",
        bien: "M5 12L10 17L19 7", mas: "M12 5V19M5 12H19", quitar: "M6 6L18 18M18 6L6 18",
        copiar: "M8 8H20V20H8ZM4 16V4H16", basura: "M5 7H19M9 7V4H15V7M7 7L8 20H16L17 7",
        importar: "M12 4V15M7 10L12 15L17 10M4 20H20", exportar: "M12 15V4M7 9L12 4L17 9M4 20H20",
        deshacer: "M9 5L4 10L9 15M4 10H15A5 5 0 0 1 15 20H11", subir: "M6 15L12 9L18 15", bajar: "M6 9L12 15L18 9"
    })
    Shape {
        width: 24; height: 24
        scale: r.width / 24; transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: r.color; strokeWidth: 1.8; fillColor: "transparent"
            capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
            PathSvg { path: r.trazos[r.nombre] || "" }
        }
    }
}
