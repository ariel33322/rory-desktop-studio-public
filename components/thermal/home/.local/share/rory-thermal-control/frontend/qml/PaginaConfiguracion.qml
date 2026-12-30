import QtQuick
import QtQuick.Layouts
ColumnLayout {
    id: r
    spacing: Tema.hueco
    readonly property var a: v.taller.ajustes
    component Opcion: RowLayout {
        id: o
        property string nombre
        property string clave
        property var opciones: []
        Layout.fillWidth: true
        Text { text: o.nombre; color: Tema.texto; font.pixelSize: 14; Layout.fillWidth: true; wrapMode: Text.WordWrap }
        Lista { textRole: "n"; valueRole: "id"; model: o.opciones; currentIndex: o.opciones.findIndex(x => x.id === r.a[o.clave]); onActivated: v.taller.ajustar(o.clave, currentValue); Accessible.name: o.nombre }
    }
    Tarjeta {
        titulo: "Apariencia"
        Opcion { nombre: "Tema"; clave: "acento"; opciones: [{ id: "carmesi", n: "Gótico carmesí" }, { id: "rosa", n: "Rosa Rory" },{ id: "sakura", n: "Sakura" }] }
        Opcion { nombre: "Unidad de temperatura"; clave: "unidad"; opciones: [{ id: "C", n: "Celsius" }, { id: "F", n: "Fahrenheit" }] }
        Interruptor { text: "Animaciones"; checked: r.a.animaciones; onToggled: v.taller.ajustar("animaciones", checked) }
        Interruptor { text: "Diseño compacto"; checked: r.a.compacto; onToggled: v.taller.ajustar("compacto", checked) }
    }
    Tarjeta {
        titulo: "Datos"
        Opcion { nombre: "Actualizar cada"; clave: "intervalo"; opciones: [{ id: 1000, n: "1 segundo" }, { id: 2000, n: "2 segundos" }, { id: 5000, n: "5 segundos" }] }
        Interruptor { text: "Seguir midiendo con la ventana oculta"; enabled: !r.a.alertas; checked: r.a.segundo_plano || r.a.alertas; onToggled: v.taller.ajustar("segundo_plano", checked) }
        Text { text: r.a.alertas ? "Con los avisos de temperatura encendidos se mide siempre, también con la ventana oculta. Si la gráfica dedicada no trabaja, se consulta menos para que pueda dormirse." : "Apagado, el historial queda con huecos mientras la ventana no se ve."; color: Tema.tenue; font.pixelSize: 12; wrapMode: Text.WordWrap; Layout.fillWidth: true }
        Dato { nombre: "Origen"; valor: v.real ? "Este equipo, solo lectura" : "Simulación" }
        Dato { nombre: "Borradores guardados en"; nota: v.taller.ruta }
    }
}
