import QtQuick
import QtQuick.Layouts
// Ventilación automática con los perfiles oficiales de Dell. Usa siempre lecturas reales, también si se está simulando.
Tarjeta {
    id: r
    property bool completa: false
    readonly property var a: v.auto.datos
    readonly property bool listo: v.auto.error === "" && Tema.hay(a.perfil)
    readonly property bool fuerte: a.perfil === "performance"
    readonly property var nombres: ({ performance: "Rendimiento", balanced: "Equilibrado", "power-saver": "Ahorro", "balanced-performance": "Equilibrado alto", custom: "Personalizado" })
    function tiempo(s) { return s < 60 ? s + " s" : s < 3600 ? Math.floor(s / 60) + " min " + s % 60 + " s" : Math.floor(s / 3600) + " h " + Math.floor(s % 3600 / 60) + " min" }
    titulo: "Ventilación automática"; nota: "Perfil oficial de Dell según la temperatura"
    trazo: listo && fuerte ? Tema.aviso : Tema.borde
    acciones: Interruptor {
        id: sw
        enabled: v.auto.error === ""; Accessible.name: "Ventilación automática"
        checked: r.a.auto === true
        onToggled: { v.auto.automatico(checked); checked = Qt.binding(() => r.a.auto === true) }
    }
    RowLayout {
        spacing: 10; Layout.fillWidth: true
        Etiqueta { texto: r.listo ? r.nombres[r.a.perfil] ?? r.a.perfil : "Sin datos"; icono: r.fuerte ? "ventilador" : r.listo ? "bien" : "aviso"; tono: !r.listo ? Tema.critico : r.fuerte ? Tema.aviso : Tema.bien }
        Text { visible: Tema.hay(r.a.rendimiento_s); text: "desde hace " + r.tiempo(r.a.rendimiento_s ?? 0); color: Tema.secundario; font.pixelSize: 13; Layout.fillWidth: true; elide: Text.ElideRight }
    }
    Text {
        Layout.fillWidth: true; wrapMode: Text.WordWrap; color: Tema.secundario; font.pixelSize: 13
        text: v.auto.error !== "" ? "El controlador no está disponible: " + v.auto.error + ". La Dell gestiona los ventiladores."
            : r.a.activo ? "Motivo: " + r.a.motivo + "."
            : r.a.espera ? r.a.espera + "."
            : r.a.auto ? "Vigilando. Actuará si el procesador promedia " + Tema.temp(r.a.umbrales.inicio) + "."
            : "Apagada. La Dell decide sola cuándo ventilar."
    }
    GridLayout {
        Layout.fillWidth: true; columns: r.completa && r.width > 640 ? 4 : 1; columnSpacing: 28; rowSpacing: 8
        Dato { marca: Tema.cpu; nombre: "Procesador"; valor: Tema.temp(r.a.tctl) }
        Dato { nombre: "Media de 10 s"; valor: Tema.temp(r.a.media) }
        Dato { nombre: "Ventilador del procesador"; valor: r.a.rpm ? r.a.rpm[0] === 0 ? "Sin lectura de giro" : Tema.rpm(r.a.rpm[0]) + " RPM" : "—" }
        Dato { nombre: "Ventilador de la gráfica"; valor: r.a.rpm ? r.a.rpm[1] === 0 ? "Sin lectura de giro" : Tema.rpm(r.a.rpm[1]) + " RPM" : "—" }
    }
    ColumnLayout {
        visible: r.completa; Layout.fillWidth: true; spacing: 8
        Text { text: "Elegir un perfil a mano"; color: Tema.texto; font.pixelSize: 14; font.weight: Font.DemiBold; Layout.topMargin: 6 }
        Flow {
            Layout.fillWidth: true; spacing: 10
            Repeater {
                model: ["power-saver", "balanced", "performance"].filter(x => (r.a.disponibles ?? []).includes(x))
                Boton {
                    required property string modelData
                    readonly property bool elegido: r.a.activo === "manual" ? r.a.pedido === modelData : !r.a.activo && r.a.servicio === modelData
                    text: r.nombres[modelData]; icono: elegido ? "bien" : ""; principal: elegido
                    Accessible.name: text + (elegido ? ", elegido" : "")
                    onClicked: v.auto.perfil(modelData)
                }
            }
        }
        Text { text: "Elegir a mano apaga la ventilación automática. Rendimiento y Ahorro duran mientras esta aplicación siga abierta. En esta Dell, Ahorro ventila igual que Equilibrado."; color: Tema.tenue; font.pixelSize: 12; wrapMode: Text.WordWrap; Layout.fillWidth: true }
    }
    Item { visible: !r.completa; Layout.fillHeight: true }
    Boton { visible: !r.completa; text: "Ajustes y registro"; icono: "ventilador"; onClicked: v.pagina = 3 }
}
