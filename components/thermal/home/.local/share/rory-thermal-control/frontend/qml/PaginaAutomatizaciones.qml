import QtQuick
import QtQuick.Layouts
ColumnLayout {
    id: r
    spacing: Tema.hueco
    readonly property var tipos: [{ id: "aplicacion", n: "Se abre una aplicación" }, { id: "cargador", n: "Se conecta el cargador" }, { id: "bateria", n: "Pasa a batería" }, { id: "temperatura", n: "El procesador supera" }]
    function frase(x) { return x.tipo === "aplicacion" ? "Al abrir " + x.valor : x.tipo === "temperatura" ? "Si el procesador supera " + Tema.temp(x.valor) : tipos.find(t => t.id === x.tipo).n }
    Tarjeta {
        titulo: "Nueva regla"; nota: "Cuando ocurra esto, elegir este perfil"
        Flow {
            Layout.fillWidth: true; spacing: 10
            Lista { id: tipo; implicitWidth: 220; textRole: "n"; valueRole: "id"; model: r.tipos; Accessible.name: "Condición" }
            Campo { id: valor; visible: tipo.currentIndex === 0 || tipo.currentIndex === 3; numero: tipo.currentIndex === 3; sufijo: numero ? "°C" : ""; placeholderText: numero ? "80" : "blender"; Accessible.name: "Valor"; onEditingFinished: {} }
            Icono { nombre: "bajar"; rotation: -90; height: 34; width: 18 }
            Lista { id: perfil; textRole: "nombre"; valueRole: "id"; model: v.taller.perfiles; Accessible.name: "Perfil" }
            Boton { text: "Añadir regla"; icono: "mas"; principal: true; enabled: !valor.visible || valor.text.trim() !== ""; onClicked: v.taller.nuevaRegla(tipo.currentValue, valor.visible ? valor.text : "", perfil.currentValue) }
        }
    }
    Tarjeta {
        titulo: "Reglas"; nota: "Si coinciden varias, manda la que esté más arriba"
        Text { visible: !v.taller.reglas.length; text: "Todavía no hay reglas. Un buen comienzo: al abrir blender, usar «Render y juegos»."; color: Tema.tenue; font.pixelSize: 13; wrapMode: Text.WordWrap; Layout.fillWidth: true }
        Repeater {
            model: v.taller.reglas
            RowLayout {
                id: f
                required property var modelData
                required property int index
                Layout.fillWidth: true; spacing: 8
                Interruptor { checked: f.modelData.activa; onToggled: v.taller.activarRegla(f.index, checked); Accessible.name: "Regla activa" }
                Text { text: r.frase(f.modelData); color: f.modelData.activa ? Tema.texto : Tema.tenue; font.pixelSize: 14; Layout.fillWidth: true; elide: Text.ElideRight }
                Etiqueta { texto: v.taller.perfiles.find(p => p.id === f.modelData.perfil)?.nombre ?? "?" }
                Boton { icono: "subir"; ayuda: "Más prioridad"; enabled: f.index > 0; onClicked: v.taller.ordenarRegla(f.index, -1) }
                Boton { icono: "bajar"; ayuda: "Menos prioridad"; enabled: f.index < v.taller.reglas.length - 1; onClicked: v.taller.ordenarRegla(f.index, 1) }
                Boton { icono: "basura"; ayuda: "Eliminar regla"; onClicked: v.taller.quitarRegla(f.index) }
            }
        }
        Bloqueado { motivo: "Las reglas se guardan, pero todavía no se ejecutan. Harán falta el backend y tu autorización." }
    }
}
