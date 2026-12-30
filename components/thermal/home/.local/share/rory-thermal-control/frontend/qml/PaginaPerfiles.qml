import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
ColumnLayout {
    id: r
    spacing: Tema.hueco
    property string saliente
    FileDialog { id: abrir; nameFilters: ["Perfiles de Rory (*.json)"]; onAccepted: v.taller.importar(selectedFile) }
    FileDialog { id: guardar; fileMode: FileDialog.SaveFile; defaultSuffix: "json"; nameFilters: ["Perfiles de Rory (*.json)"]; onAccepted: v.taller.exportar(selectedFile, r.saliente) }
    Flow {
        Layout.fillWidth: true; spacing: 10
        Boton { text: "Nuevo perfil"; icono: "mas"; principal: true; onClicked: v.taller.crear() }
        Boton { text: "Importar"; icono: "importar"; onClicked: abrir.open() }
        Boton { text: "Exportar todos"; icono: "exportar"; onClicked: { r.saliente = ""; guardar.open() } }
        Boton { text: "Deshacer"; icono: "deshacer"; enabled: v.taller.puedeDeshacer; onClicked: v.taller.deshacer(); ayuda: "Ctrl+Z" }
    }
    GridLayout {
        Layout.fillWidth: true; columns: r.width > 1020 ? 3 : r.width > 660 ? 2 : 1; columnSpacing: Tema.hueco; rowSpacing: Tema.hueco; uniformCellWidths: true
        Repeater {
            model: v.taller.perfiles
            Tarjeta {
                id: t
                required property var modelData
                readonly property bool activo: v.taller.activo.id === modelData.id
                trazo: activo ? Tema.realce : Tema.borde
                Layout.fillHeight: true
                RowLayout {
                    Layout.fillWidth: true
                    Campo { valor: t.modelData.nombre; maximumLength: 40; font.pixelSize: 15; font.weight: Font.DemiBold; Layout.fillWidth: true; Accessible.name: "Nombre del perfil"; onConfirmado: x => v.taller.describir(t.modelData.id, "nombre", x) }
                    Etiqueta { visible: t.activo; texto: "Elegido"; icono: "bien"; tono: Tema.realce }
                }
                Canvas {
                    id: mini
                    Layout.fillWidth: true; implicitHeight: 84
                    property var cc: t.modelData.curvas
                    onCcChanged: requestPaint(); onWidthChanged: requestPaint()
                    onPaint: {
                        const c = getContext("2d"); c.reset(); c.fillStyle = Tema.campo; c.fillRect(0, 0, width, height)
                        c.lineWidth = 2; c.lineJoin = "round"
                        for (const [k, tono] of [["gpu", Tema.gpu], ["cpu", Tema.cpu]]) {
                            const P = cc[k].puntos, X = x => (x - 30) / 70 * width, Y = y => 6 + (1 - y / 100) * (height - 12)
                            c.strokeStyle = tono; c.beginPath(); c.moveTo(0, Y(P[0][1])); for (const p of P) c.lineTo(X(p[0]), Y(p[1])); c.lineTo(width, Y(P[P.length - 1][1])); c.stroke()
                        }
                    }
                }
                Row { spacing: 14
                    Repeater { model: [["Procesador", Tema.cpu], ["Gráfica", Tema.gpu]]
                        Row { required property var modelData; spacing: 6
                            Rectangle { width: 14; height: 3; color: modelData[1]; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: modelData[0]; color: Tema.secundario; font.pixelSize: 12 } } } }
                Campo { Layout.fillWidth: true; valor: t.modelData.descripcion; maximumLength: 160; placeholderText: "Descripción"; onConfirmado: x => v.taller.describir(t.modelData.id, "descripcion", x) }
                Campo { Layout.fillWidth: true; valor: t.modelData.apps.join(", "); placeholderText: "Aplicaciones, separadas por comas"; Accessible.name: "Aplicaciones asociadas"; onConfirmado: x => v.taller.apps(t.modelData.id, x) }
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    Boton { text: "Elegir"; visible: !t.activo; onClicked: v.taller.activar(t.modelData.id) }
                    Boton { text: "Curvas"; icono: "curva"; onClicked: { v.taller.activar(t.modelData.id); v.pagina = 4 } }
                    Item { Layout.fillWidth: true }
                    Boton { icono: "copiar"; ayuda: "Duplicar"; onClicked: v.taller.duplicar(t.modelData.id) }
                    Boton { icono: "exportar"; ayuda: "Exportar este perfil"; onClicked: { r.saliente = t.modelData.id; guardar.open() } }
                    Boton { icono: "basura"; ayuda: "Eliminar"; enabled: v.taller.perfiles.length > 1; onClicked: v.taller.borrar(t.modelData.id) }
                }
            }
        }
    }
}
