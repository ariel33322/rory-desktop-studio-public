import QtQuick
import Quickshell
import Quickshell.Io
import "flotantes"

// Instancia aislada: mismos componentes que shell.qml, con órdenes de prueba. No cambia el modo real.
ShellRoot {
    SystemState { id: estado }
    ModosEscritorio { id: modos }
    RoryOsd { id: osd; services: estado }
    SelectorVentanas { id: selector }
    Buscador { id: buscador; modos: modos; selector: selector; onAviso: (t, d) => osd.mostrar("aviso", t, -1, d) }
    IpcHandler {
        target: "prueba"
        function osdVer(tipo: string, nivel: real): void { osd.mostrar(tipo, tipo === "cine" ? "Modo cine" : "Volumen", nivel, nivel < 0 ? "Oculta barra, reloj y visualizador" : Math.round(nivel * 100) + " %", false) }
        function osdDato(): string { return JSON.stringify([osd.visto, osd.dato, osd.brillo]) }
        function abrir(q: string): void { buscador.abrir(false); buscador.consulta = q }
        function modos(): void { buscador.abrir(true) }
        function resultados(): string { return JSON.stringify(buscador.resultados.map(r => [r.tipo, r.nombre, r.detalle])) }
        function cerrar(): void { buscador.cerrar(); selector.cancelar() }
        function mover(n: int): void { selector.mover(n) }
        function elegir(): void { selector.elegir() }
        function selectorDato(): string { return JSON.stringify([selector.abierto, selector.indice, selector.lista.map(t => t.title)]) }
    }
}
