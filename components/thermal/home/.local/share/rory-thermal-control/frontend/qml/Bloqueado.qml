import QtQuick
import QtQuick.Layouts
RowLayout {
    id: r
    property string motivo: "Se activará cuando el backend confirme que el equipo lo admite."
    Layout.fillWidth: true
    spacing: 12
    Boton { text: "Aplicar al equipo"; icono: "candado"; enabled: false }
    Text { text: r.motivo; color: Tema.tenue; font.pixelSize: 12; wrapMode: Text.WordWrap; Layout.fillWidth: true }
}
